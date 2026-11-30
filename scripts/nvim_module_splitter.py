import re
import sys
from pathlib import Path

release_dir = "release"


def split_lua(src):
    """Yield (kind, start, end) with kind in {'code', 'string', 'comment'}."""
    segments = []
    i, n = 0, len(src)
    code_start = 0

    while i < n:
        c = src[i]
        seg_kind, seg_end = None, None

        if c == '-' and i + 1 < n and src[i + 1] == '-':
            j = i + 2
            if j < n and src[j] == '[':
                k, eq = j + 1, 0
                while k < n and src[k] == '=':
                    eq += 1
                    k += 1
                if k < n and src[k] == '[':
                    close = ']' + '=' * eq + ']'
                    idx = src.find(close, k + 1)
                    seg_end = n if idx == -1 else idx + len(close)
                    seg_kind = 'comment'
            if seg_kind is None:
                nl = src.find('\n', j)
                seg_end = n if nl == -1 else nl
                seg_kind = 'comment'

        elif c == '"' or c == "'":
            j = i + 1
            while j < n:
                if src[j] == '\\':
                    j += 2
                    continue
                if src[j] == c:
                    j += 1
                    break
                if src[j] == '\n':
                    break
                j += 1
            seg_kind, seg_end = 'string', j

        elif c == '[':
            k, eq = i + 1, 0
            while k < n and src[k] == '=':
                eq += 1
                k += 1
            if k < n and src[k] == '[':
                close = ']' + '=' * eq + ']'
                idx = src.find(close, k + 1)
                seg_end = n if idx == -1 else idx + len(close)
                seg_kind = 'string'

        if seg_kind is not None:
            if code_start < i:
                segments.append(('code', code_start, i))
            segments.append((seg_kind, i, seg_end))
            i = seg_end
            code_start = i
        else:
            i += 1

    if code_start < n:
        segments.append(('code', code_start, n))
    return segments


def find_markers(src, segments, pattern):
    out = []
    for kind, s, e in segments:
        if kind != 'comment':
            continue
        m = pattern.fullmatch(src[s:e])
        if m:
            out.append((s, e, m))
    return out


def _comment_in_string(text, pos):
    """Heuristic: is `pos` inside a "..." or '...' literal within a comment body?"""
    dq = sq = 0
    i = 0
    while i < pos:
        c = text[i]
        if c == '\\':
            i += 2
            continue
        if c == '"':
            dq += 1
        elif c == "'":
            sq += 1
        i += 1
    return (dq % 2 == 1) or (sq % 2 == 1)


def rename_refs(src, mapping, include_comments=False):
    """Rename bare identifier references `old -> new` (mapping).

    - Never touches strings/comments (unless `include_comments`).
    - Never touches field/method accesses (`x.Name`, `x:Name`).
    - Never touches table-constructor keys (`{ Name = 1 }`).
    - `"a"..Name` IS a reference (the `..` is an operator, not a field access).

    When `include_comments` is True, also rewrites module references inside
    comments that look like commented-out code (Name followed by `.`, `[`,
    `(`, or `:`).  Strings inside those comments are still left alone, and
    bare-prose references ("see Name for details") are not rewritten.
    """
    if not mapping:
        return src, set()
    segs = split_lua(src)
    names = sorted(mapping, key=len, reverse=True)
    name_alt = "|".join(map(re.escape, names))
    used = set()
    renames = []  # (start, end, replacement)

    # ---- pass 1: code references (aggressive) ----
    masked = ''.join(
        src[s:e] if k == 'code' else re.sub(r'[^\n]', ' ', src[s:e])
        for k, s, e in segs
    )
    code_pat = re.compile(
        r"(?<!:)(?<!(?<!\.)\.)\b(" + name_alt + r")\b"
    )
    for m in code_pat.finditer(masked):
        prev = masked[max(0, m.start() - 200):m.start()].rstrip()[-1:]
        if prev in ('{', ',', ';') and re.match(r'\s*=(?!=)', masked[m.end():m.end() + 40]):
            continue  # table constructor key
        renames.append((m.start(), m.end(), mapping[m.group(1)]))
        used.add(m.group(1))

    # ---- pass 2: commented-out code (conservative) ----
    if include_comments:
        comment_pat = re.compile(
            r"(?<![.:])\b(" + name_alt + r")(?=\s*[.\[:(])"
        )
        for kind, s, e in segs:
            if kind != 'comment':
                continue
            text = src[s:e]
            for m in comment_pat.finditer(text):
                if _comment_in_string(text, m.start()):
                    continue
                renames.append((s + m.start(), s + m.end(), mapping[m.group(1)]))
                used.add(m.group(1))

    if not renames:
        return src, used

    renames.sort()
    out, last = [], 0
    for start, end, repl in renames:
        if start < last:
            continue  # overlap guard (shouldn't happen)
        out.append(src[last:start])
        out.append(repl)
        last = end
    out.append(src[last:])
    return ''.join(out), used


def warn_shadowing(src, names, label, line_offset=0, skip_local_decl=()):
    """Warn when a module name is also declared as a local / parameter / loop var.

    The renamer is regex based (not scope aware), so such scopes get renamed too.
    """
    segs = split_lua(src)
    masked = ''.join(
        src[s:e] if k == 'code' else re.sub(r'[^\n]', ' ', src[s:e])
        for k, s, e in segs
    )
    decls = [
        (r"\blocal\s+(?:function\s+)?(?:[A-Za-z_]\w*\s*,\s*)*{n}\b", True),
        (r"\bfunction\b[^()]*\([^)]*\b{n}\b[^)]*\)", False),
        (r"\bfor\s+(?:[A-Za-z_]\w*\s*,\s*)*{n}\b(?:\s*,\s*\w+)*\s*(?:=|\bin\b)", False),
    ]
    for n in names:
        for rx, is_local in decls:
            if is_local and n in skip_local_decl:
                continue
            for m in re.finditer(rx.format(n=re.escape(n)), masked):
                line = line_offset + masked.count('\n', 0, m.start()) + 1
                print(
                    f"warning: {label}: '{n}' is also declared as a local/parameter "
                    f"(line {line}); references in that scope will be renamed too.",
                    file=sys.stderr,
                )


def split_lua_bundle(input_file: str, requires: bool = True) -> None:
    input_path = Path(input_file)
    release_path = Path(release_dir)
    lua_out_dir = release_path / "lua"

    content = input_path.read_text(encoding="utf-8")
    # (read first: a bad input path must not wipe a previous release)
    lua_out_dir.mkdir(parents=True, exist_ok=True)
    for old in lua_out_dir.glob("*.lua"):  # drop stale modules from earlier runs
        old.unlink()
    segments = split_lua(content)

    header_matches = find_markers(
        content, segments, re.compile(r"--\s+([A-Za-z0-9_.-]+)\.lua\s*")
    )
    at_matches = find_markers(content, segments, re.compile(r"--\s*@#\s*"))
    slash_matches = find_markers(content, segments, re.compile(r"--\s*//\s*"))

    # ---- Extract modules ------------------------------------------------
    modules = []
    for i, (h_start, h_end, h_match) in enumerate(header_matches):
        stem = h_match.group(1)
        next_start = (
            header_matches[i + 1][0] if i + 1 < len(header_matches) else len(content)
        )
        end_entry = next(
            (m for m in at_matches if h_end <= m[0] < next_start), None
        )
        if end_entry is None:
            hint = ""
            if i + 1 < len(header_matches):
                hint = (
                    f" (the next module header '-- {header_matches[i + 1][2].group(1)}.lua' "
                    "was reached first; a comment that is exactly '-- NAME.lua' inside a "
                    "module body is read as a module header)"
                )
            raise ValueError(f"Module '{stem}' has no terminating '-- @#'{hint}.")
        end_start, _end_end, _ = end_entry
        body = content[h_end:end_start]
        body_segments = split_lua(body)

        name = None
        for kind, s, e in body_segments:
            if kind != 'code':
                continue
            m = re.search(r"\blocal\s+([A-Za-z0-9_]+)\s*=\s*\{", body[s:e])
            if m:
                name = m.group(1)
                break
        if name is None:
            raise ValueError(
                f"Module '{stem}' does not declare 'local <Name> = {{'."
            )

        modules.append({
            "stem": stem, "name": name, "body": body,
            "span": (h_start, end_start), "line0": content.count("\n", 0, h_end),
        })

    for key, what in (("stem", "file name"), ("name", "module name")):
        seen = {}
        for m in modules:
            if m[key] in seen:
                raise ValueError(
                    f"Duplicate {what} '{m[key]}' (modules '{seen[m[key]]}' and '{m['stem']}')."
                )
            seen[m[key]] = m["stem"]

    name_to_stem = {m["name"]: m["stem"] for m in modules}

    # ---- Extract -- // blocks -------------------------------------------
    if len(slash_matches) % 2 != 0:
        raise ValueError("Unbalanced '-- //' markers in input.")

    for s_start, _s_end, _ in slash_matches:
        for m in modules:
            if m["span"][0] <= s_start < m["span"][1]:
                raise ValueError(
                    f"'-- //' marker inside module '{m['stem']}' (line "
                    f"{content.count(chr(10), 0, s_start) + 1}); setup blocks must come "
                    "after its '-- @#'."
                )

    blocks = []
    for i in range(0, len(slash_matches), 2):
        open_start, open_end, _ = slash_matches[i]
        close_start, _close_end, _ = slash_matches[i + 1]
        body = content[open_end:close_start].strip()
        blocks.append({"pos": open_start, "body": body})
    blocks.sort(key=lambda b: b["pos"])

    # ---- Write per-module files -----------------------------------------
    for m in modules:
        stem, name, body = m["stem"], m["name"], m["body"]
        warn_shadowing(body, name_to_stem, f"{stem}.lua", m["line0"], skip_local_decl=(name,))

        mapping = {n: s for n, s in name_to_stem.items() if n != name}
        mapping[name] = "M"
        new_body, used = rename_refs(body, mapping)
        new_body = new_body.strip()
        required = [s for n, s in name_to_stem.items() if n != name and n in used]

        header = ""
        if required:
            header = (
                "\n".join(f'local {s} = require("{s}")' for s in required)
                + "\n\n"
            )

        # the module may already end with its own `return <Name>` (now `return M`)
        tail_code = ''.join(
            new_body[s:e] for k, s, e in split_lua(new_body) if k == 'code'
        ).rstrip()
        ret = "" if re.search(r"\breturn\s+M\s*;?$", tail_code) else "\n\nreturn M"

        (lua_out_dir / f"{stem}.lua").write_text(
            header + new_body + ret + "\n", encoding="utf-8"
        )

    # ---- Write init.lua (blocks only, no requires) ----------------------
    init_sections = []
    init_used = set()
    for blk in blocks:
        section, used = rename_refs(blk["body"], name_to_stem, include_comments=True)
        init_used |= used
        section = section.strip()
        if section:
            init_sections.append(section)
    n_blocks = len(init_sections)

    if requires and init_used:
        # one `local <stem> = require("<stem>")` per module the blocks actually use
        init_sections.insert(0, "\n".join(
            f'local {st} = require("{st}")'
            for n, st in name_to_stem.items() if n in init_used
        ))

    init_text = "\n\n".join(init_sections)
    if init_text:
        init_text += "\n"
    (release_path / "init.lua").write_text(init_text, encoding="utf-8")

    print(
        f"Done! {len(modules)} module(s) to '{lua_out_dir}', "
        f"{n_blocks} block(s) to '{release_path}/init.lua'."
    )


def main(argv):
    args = [a for a in argv[1:] if a != "--no-requires"]
    if len(args) != 1:
        print(
            "usage: python nvim_module_splitter.py [--no-requires] path/to/bundle.lua\n"
            "  --no-requires  do not put `local <stem> = require(...)` lines at the top of\n"
            "                 release/init.lua (then the stems must already be globals)",
            file=sys.stderr,
        )
        return 2
    try:
        split_lua_bundle(args[0], requires="--no-requires" not in argv[1:])
    except (OSError, ValueError) as err:
        print(f"error: {err}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
