-- helpers.lua
local Helpers = {
	GITHUB_API = "https://api.github.com/",
	GITHUB_DL = "https://github.com/",
	unpack = table.unpack or unpack,  ---@diagnostic disable-line: deprecated
	jit_comp = jit,  ---@diagnostic disable-line: undefined-global
}

local UTF8_PATS = {
	"[%z\1-\127]",
	"[\194-\223][\128-\191]",
	"[\224-\239][\128-\191][\128-\191]",
	"[\240-\244][\128-\191][\128-\191][\128-\191]",
}
local function iter_utf8_or_bytes(str)
	local i, len = 1, #str
	return function()
		if i > len then return nil end
		for _, pat in ipairs(UTF8_PATS) do
			local s, e = str:find("^" .. pat, i)
			if s then
				i = e + 1
				return str:sub(s, e)
			end
		end
		local b = str:sub(i, i)
		i = i + 1
		return b
	end
end
function Helpers.get_os()
	if Helpers._os_cache then
		return Helpers._os_cache.os, Helpers._os_cache.arch, Helpers._os_cache
	end
	local raw_os, raw_arch, raw_release, raw_version = "", "", "", ""
	local uv = vim and (vim.uv or vim.loop)
	if uv and uv.os_uname then
		local uname = uv.os_uname()
		raw_os = uname.sysname or ""
		raw_arch = uname.machine or ""
		raw_release = uname.release or ""
		raw_version = uname.version or ""
	end
	if Helpers.jit_comp then
		if raw_os == "" then raw_os = Helpers.jit_comp.os or "" end
		if raw_arch == "" then raw_arch = Helpers.jit_comp.arch or "" end
	end
	if raw_os == "" then
		local sep = package and package.config and package.config:sub(1, 1)
		if sep == "\\" or (os and os.getenv and (os.getenv("WINDIR") or os.getenv("COMSPEC"))) then
			raw_os = "windows"
		elseif os and os.getenv and os.getenv("OSTYPE") then
			raw_os = os.getenv("OSTYPE") or ""
		else
			local cpath = package and package.cpath or ""
			if cpath:match("%.dll") then raw_os = "windows"
			elseif cpath:match("%.dylib") then raw_os = "mac"
			elseif cpath:match("%.so") then raw_os = "linux" end
		end
	end
	if raw_arch == "" and os and os.getenv then
		raw_arch = os.getenv("PROCESSOR_ARCHITEW6432")
			or os.getenv("PROCESSOR_ARCHITECTURE")
			or os.getenv("HOSTTYPE")
			or ""
	end
	local norm_os   = raw_os:lower()
	local norm_arch = raw_arch:lower()
	local exact_os = {
		windows = "Windows", windows_nt = "Windows", win32 = "Windows", win64 = "Windows",
		linux = "Linux",
		darwin = "Mac", mac = "Mac", macos = "Mac", osx = "Mac",
		freebsd = "BSD", openbsd = "BSD", netbsd = "BSD",
		sunos = "Solaris",
	}
	local exact_arch = {
		x86_64 = "x86_64", ["x86-64"] = "x86_64", amd64 = "x86_64", x64 = "x86_64",
		i386 = "x86", i486 = "x86", i586 = "x86", i686 = "x86", x86 = "x86",
		aarch64 = "arm64", arm64 = "arm64",
		arm = "arm",
		ppc64 = "ppc64", ppc64le = "ppc64le",
		riscv64 = "riscv64",
	}
	local os_name   = exact_os[norm_os]
	local arch_name = exact_arch[norm_arch]
	if not os_name and norm_os ~= "" then
		local os_patterns = {
			{ pat = "^windows", val = "Windows" },
			{ pat = "^mingw", val = "Windows" },
			{ pat = "^cygwin", val = "Windows" },
			{ pat = "^msys", val = "Windows" },
			{ pat = "bsd$", val = "BSD" },
		}
		for _, rule in ipairs(os_patterns) do
			if norm_os:match(rule.pat) then
				os_name = rule.val
				break
			end
		end
	end
	if not arch_name and norm_arch ~= "" then
		local arch_patterns = {
			{ pat = "^aarch64", val = "arm64" },
			{ pat = "^arm64", val = "arm64" },
			{ pat = "^armv", val = "arm" },
			{ pat = "^ppc64", val = "ppc64" },
			{ pat = "power", val = "powerpc" },
			{ pat = "^mips", val = "mips" },
		}
		for _, rule in ipairs(arch_patterns) do
			if norm_arch:match(rule.pat) then
				arch_name = rule.val
				break
			end
		end
	end
	os_name   = os_name or "unknown"
	arch_name = arch_name or "unknown"
	local is_wsl = false
	if os_name == "Linux" then
		local rel = raw_release:lower()
		if rel:find("microsoft", 1, true) or rel:find("wsl", 1, true) or (os and os.getenv and os.getenv("WSL_DISTRO_NAME")) then
			is_wsl = true
		end
	end
	local ptr_bits, endian = nil, nil
	local ok_ffi, ffi = pcall(require, "ffi")
	if ok_ffi and ffi then
		ptr_bits = ffi.sizeof("void*") * 8
		endian   = ffi.abi("le") and "little" or "big"
		if arch_name == "unknown" then
			arch_name = (ptr_bits == 64) and "64bit_unknown" or "32bit_unknown"
		end
	end
	local host_arch = arch_name
	if os_name == "Mac" and arch_name == "x86_64" and raw_version:find("RELEASE_ARM64", 1, true) then
		host_arch = "arm64"
	elseif os_name == "Windows" and arch_name == "x86_64" and os and os.getenv then
		local proc_id = (os.getenv("PROCESSOR_IDENTIFIER") or ""):lower()
		if proc_id:find("arm", 1, true) then
			host_arch = "arm64"
		end
	end
	Helpers._os_cache = {
		os = os_name,
		arch = arch_name,
		host_arch = host_arch,
		is_wsl = is_wsl,
		ptr_bits = ptr_bits,
		endian = endian,
	}
	return Helpers._os_cache.os, Helpers._os_cache.arch, Helpers._os_cache
end
function Helpers.print_module_functions(module)
	if type(module) ~= "table" then
		print("Error: Expected a table (module), got " .. type(module))
		return
	end
	local func_names = {}
	for k, v in pairs(module) do
		if type(v) == "function" then
			table.insert(func_names, k)
		end
	end
	table.sort(func_names, function(a, b)
		return tostring(a) < tostring(b)
	end)
	print("=== Module Functions ===")
	if #func_names == 0 then
		print("(No functions found)")
		return
	end
	for _, name in ipairs(func_names) do
		print(string.format("%-25s | %s", tostring(name), tostring(module[name])))
	end
	print("========================")
end
function Helpers.get_keymap_set_opts(desc, extra_opts)
	local opts = {
		silent = true,
	}
	if desc and #desc > 0 then
		opts.desc = desc
	end
	if extra_opts then
		opts = vim.tbl_extend("force", opts, extra_opts)
	end
	return opts
end
function Helpers.split(str, sep)
	if str == nil then return {} end
	local parts = {}
	if sep == nil then
		for word in str:gmatch("%S+") do
			parts[#parts + 1] = word
		end
		return parts
	end
	if sep == "" then
		for i = 1, #str do
			parts[#parts + 1] = str:sub(i, i)
		end
		return parts
	end
	local start_idx = 1
	local sep_len = #sep
	while true do
		local match_start = str:find(sep, start_idx, true)
		if not match_start then
			parts[#parts + 1] = str:sub(start_idx)
			break
		end
		parts[#parts + 1] = str:sub(start_idx, match_start - 1)
		start_idx = match_start + sep_len
	end
	return parts
end
function Helpers.substitute(str, from, to, flag)
	if str == nil then return nil end
	if not from or #from == 0 then return str end
	to = to or ""
	local res = {}
	local start_idx = 1
	local from_len = #from
	local global = (flag == "g")
	while true do
		local match_start = str:find(from, start_idx, true)
		if not match_start then
			res[#res + 1] = str:sub(start_idx)
			break
		end
		res[#res + 1] = str:sub(start_idx, match_start - 1)
		res[#res + 1] = to
		start_idx = match_start + from_len
		if not global then
			res[#res + 1] = str:sub(start_idx)
			break
		end
	end
	return table.concat(res)
end
function Helpers.replace_char(str, chars, to, flag)
	if str == nil then return nil end
	if not chars or #chars == 0 then return str end
	to = to or ""
	local lookup = {}
	for cp in iter_utf8_or_bytes(chars) do
		lookup[cp] = true
	end
	local res = {}
	local global = (flag == "g")
	local replaced = false
	for cp in iter_utf8_or_bytes(str) do
		if (global or not replaced) and lookup[cp] then
			res[#res + 1] = to
			replaced = true
		else
			res[#res + 1] = cp
		end
	end
	return table.concat(res)
end
function Helpers.contains(str, sub)
	if str == nil or sub == nil then return false end
	return str:find(sub, 1, true) ~= nil
end
function Helpers.index_of(list, value)
	for i, v in ipairs(list) do
		if v == value then
			return i
		end
	end
	return nil
end
function Helpers.in_list(value, list)
	return Helpers.index_of(list, value) ~= nil
end
function Helpers.get_hl(group, attr, fallback)
	local _hl = vim.api.nvim_get_hl(0, { name = group, link = false })
	local color = _hl[attr]
	return color and string.format("#%06x", color) or fallback
end
function Helpers.with_job_progress(title, start_fn)
	local width = 20
	local bar_len = math.min(5, width)
	local pos = 0
	local dir = 1
	local finished = false
	local timer = vim.uv.new_timer()
	local function cleanup(clear_echo)
		if finished then return end
		finished = true
		if timer and not timer:is_closing() then
			timer:stop()
			timer:close()
		end
		if clear_echo then
			vim.api.nvim_echo({ { "", "None" } }, false, {}) ---@diagnostic disable-line: redundant-parameter
		end
	end
	local function render()
		if finished then return end
		local left = string.rep("-", pos)
		local block = string.rep("#", bar_len)
		local right = string.rep("-", math.max(0, width - bar_len - pos))
		local msg = string.format("%s [%s%s%s]", title, left, block, right)
		local max_cols = math.max(1, (vim.o.columns or 80) - 12)
		if #msg > max_cols then
			msg = msg:sub(1, max_cols)
		end
		vim.api.nvim_echo({ { msg, "None" } }, false, {}) ---@diagnostic disable-line: redundant-parameter
		pos = pos + dir
		if pos + bar_len >= width or pos <= 0 then
			dir = -dir
		end
	end
	local function done(final_msg, level)
		vim.schedule(function()
			cleanup(final_msg == nil)
			if final_msg then
				vim.notify(final_msg, level or vim.log.levels.INFO)
			end
		end)
	end
	timer:start(0, 80, vim.schedule_wrap(render))
	local ok, err = pcall(start_fn, done)
	if not ok then
		cleanup(false)
		vim.notify(string.format("%s failed: %s", title, tostring(err)), vim.log.levels.ERROR)
	end
end
local function is_windows_host()
	local sys = rawget(_G, "SYS")
	if type(sys) == "table" and sys.is_win ~= nil then return sys.is_win end
	return Helpers.get_os() == "Windows"
end
Helpers.is_windows_host = is_windows_host
local function is_root_path(norm)
	if norm == "/"
		or norm:match("^[A-Za-z]:/?$") ~= nil
		or norm:match("^//[%?%.]/?$") ~= nil
		or norm:match("^//[%?%.]/[A-Za-z]:/?$") ~= nil
		or norm:match("^//%?/UNC/?$") ~= nil
		or norm:match("^//%?/UNC/[^/]+/?$") ~= nil
		or norm:match("^//%?/UNC/[^/]+/[^/]+/?$") ~= nil
		or norm:match("^//%?/GLOBALROOT") ~= nil
		or norm:match("^//[^/]+/?$") ~= nil
		or norm:match("^//[^/]+/[^/]+/?$") ~= nil then
		return true
	end
	if norm:match("^//%./") ~= nil and norm:match("^//%./[A-Za-z]:/") == nil then
		return true
	end
	return false
end
function Helpers.join_path(...)
	local args = {}
	for i = 1, select("#", ...) do
		local v = select(i, ...)
		if v and v ~= "" then
			args[#args + 1] = v
		end
	end
	if #args == 0 then return "" end
	return Helpers.norm_path(vim.fs.joinpath(Helpers.unpack(args)))
end
function Helpers.resolve_path(path)
	local norm = Helpers.norm_path(path)
	if norm == "" then return "" end
	local real = vim.uv.fs_realpath(norm)
	return real and Helpers.norm_path(real) or norm
end
function Helpers.is_valid_filename(name)
	if not name or name == "" or name == "." or name == ".." or name:find("%z") or name:find("/", 1, true) then
		return false, "Invalid name."
	end
	if is_windows_host() then
		if name:find("\\", 1, true) or name:match('[<>:"|?*\1-\31]') or name:match("[%s%.]+$") then
			return false, "Invalid Windows filename characters, separator, or trailing dot/space."
		end
		local base = name:lower():match("^([^%.]+)")
		if base and (base == "con" or base == "prn" or base == "aux" or base == "nul"
			or base:match("^com[0-9]$") or base:match("^lpt[0-9]$")) then
			return false, "Reserved Windows device name: " .. name
		end
	end
	return true
end
function Helpers.stat(path)
	if not path or path == "" then return nil end
	return vim.uv.fs_stat(path)
end
function Helpers.is_dir(path)
	local st = Helpers.stat(path)
	return st ~= nil and st.type == "directory"
end
function Helpers.exists(path)
	return Helpers.stat(path) ~= nil
end
function Helpers.mkdir_p(path)
	local norm = Helpers.norm_path(path)
	if norm == "" then return false, "Empty path." end
	if Helpers.is_dir(norm) then return true end
	if is_root_path(norm) then
		return false, "Root path unavailable: " .. norm
	end
	local parent = Helpers.norm_path(vim.fs.dirname(norm))
	if parent ~= "" and parent ~= norm then
		local ok, err = Helpers.mkdir_p(parent)
		if not ok then return false, err end
	end
	local ok, err = vim.uv.fs_mkdir(norm, 493) -- 0755
	if not ok and not Helpers.is_dir(norm) then
		return false, err
	end
	return true
end
function Helpers.rm_rf(path)
	local norm = Helpers.norm_path(path)
	if norm == "" then return false, "Empty path." end
	if is_root_path(norm) then
		return false, "Refusing to remove root path: " .. norm
	end
	local lst = vim.uv.fs_lstat(norm)
	if not lst then return true end
	local win = is_windows_host()
	if lst.type ~= "directory" then
		if win then
			pcall(vim.uv.fs_chmod, norm, 438) -- 0666
		end
		local ok, err = vim.uv.fs_unlink(norm)
		if not ok and win and lst.type == "link" then
			return vim.uv.fs_rmdir(norm)
		end
		return ok, err
	end
	pcall(vim.uv.fs_chmod, norm, win and 511 or 493)
	local req, scan_err = vim.uv.fs_scandir(norm)
	if not req then
		pcall(vim.uv.fs_chmod, norm, 493) -- 0755
		req, scan_err = vim.uv.fs_scandir(norm)
		if not req then return false, scan_err end
	end
	while true do
		local name = vim.uv.fs_scandir_next(req)
		if not name then break end
		local ok, err = Helpers.rm_rf(Helpers.join_path(norm, name))
		if not ok then return false, err end
	end
	pcall(vim.uv.fs_chmod, norm, win and 511 or 493)
	return vim.uv.fs_rmdir(norm)
end
function Helpers.norm_path(path)
	if type(path) ~= "string" or path == "" then return "" end
	local p = vim.fs.normalize(path)
	if p:match("^/+$") then
		return "/"
	end
	if p:match("^[A-Za-z]:$") or p:match("^//[%?%.]/[A-Za-z]:$") then
		return p .. "/"
	end
	if p == "/"
		or p:match("^[A-Za-z]:/$")
		or p:match("^//[%?%.]/[A-Za-z]:/$") then
		return p
	end
	return (p:gsub("/+$", ""))
end
function Helpers.touch(path)
	local norm = Helpers.norm_path(path)
	if norm == "" then return false, "Empty path." end
	if is_root_path(norm) then
		return false, "Cannot touch root path: " .. norm
	end
	local sec, usec = vim.uv.gettimeofday()
	if not sec then return false, usec end
	local now = sec + (usec / 1e6)
	if Helpers.stat(norm) ~= nil then
		local ok, err = vim.uv.fs_utime(norm, now, now)
		if not ok then return false, err end
		return true
	end
	local parent = Helpers.norm_path(vim.fs.dirname(norm))
	if parent ~= "" and not Helpers.is_dir(parent) then
		local ok, err = Helpers.mkdir_p(parent)
		if not ok then return false, err end
	end
	local fd, err = vim.uv.fs_open(norm, "a", 420) -- 0644
	if not fd then return false, err end
	pcall(vim.uv.fs_futime, fd, now, now)
	vim.uv.fs_close(fd)
	return true
end
function Helpers.is_list(tbl)
	if type(tbl) ~= "table" then return false end
	if vim and vim.islist then
		return vim.islist(tbl)
	end
	local count = 0
	local k = next(tbl)
	while k ~= nil do
		if type(k) ~= "number" or k < 1 or k % 1 ~= 0 then
			return false
		end
		count = count + 1
		k = next(tbl, k)
	end
	for i = 1, count do
		if rawget(tbl, i) == nil then
			return false
		end
	end
	return true
end
local function safe_tostring(val)
	local ok, str = pcall(tostring, val)
	str = ok and str or ("<" .. type(val) .. ">")
	return (str:gsub("%z", "\\000"))
end
local function safe_quote(str)
	return (string.format("%q", str):gsub("%z", "\\000"))
end
function Helpers.print_list(list, indent, visited)
	indent = math.max(0, indent or 0)
	if type(list) ~= "table" then
		print(string.rep("  ", indent) .. safe_tostring(list))
		return
	end
	visited = visited or {}
	if visited[list] then
		print(string.rep("  ", indent) .. "<cycle>")
		return
	end
	visited[list] = true
	if indent == 0 then
		print("[")
	end
	for index, value in ipairs(list) do
		local item_padding = string.rep("  ", indent + 1)
		if type(value) == "table" then
			print(item_padding .. "[" .. index .. "] = {")
			Helpers.print_table(value, indent + 2, visited)
			print(item_padding .. "}")
		elseif type(value) == "string" then
			print(item_padding .. safe_quote(value))
		else
			print(item_padding .. safe_tostring(value))
		end
	end
	if indent == 0 then
		print("]")
	end
	visited[list] = nil
end
function Helpers.print_table(table_obj, indent, visited)
	indent = math.max(0, indent or 0)
	visited = visited or {}
	local padding = string.rep("  ", indent)
	if type(table_obj) ~= "table" then
		print(padding .. safe_tostring(table_obj))
		return
	end
	if visited[table_obj] then
		print(padding .. "<cycle>")
		return
	end
	visited[table_obj] = true
	if Helpers.is_list(table_obj) and next(table_obj) ~= nil then
		for _, value in ipairs(table_obj) do
			if type(value) == "table" then
				print(padding .. "{")
				Helpers.print_table(value, indent + 1, visited)
				print(padding .. "}")
			elseif type(value) == "string" then
				print(padding .. safe_quote(value))
			else
				print(padding .. safe_tostring(value))
			end
		end
		visited[table_obj] = nil
		return
	end
	local empty = true
	for key, value in pairs(table_obj) do
		empty = false
		local formatted_key = type(key) == "string"
			and ("[" .. safe_quote(key) .. "]")
			or ("[" .. safe_tostring(key) .. "]")
		if type(value) == "table" then
			print(padding .. formatted_key .. " = {")
			Helpers.print_table(value, indent + 1, visited)
			print(padding .. "}")
		elseif type(value) == "string" then
			print(padding .. formatted_key .. " = " .. safe_quote(value))
		else
			print(padding .. formatted_key .. " = " .. safe_tostring(value))
		end
	end
	if indent == 0 and empty then
		print("{}")
	end
	visited[table_obj] = nil
end
local function dedent(s)
	return ("\n" .. s):gsub("\n    ", "\n"):sub(2)
end
local function ps_quote(s)
	return "'" .. (tostring(s):gsub("'", "''")) .. "'"
end
local function tail(s, mode)
	mode = mode or {}
	s = vim.trim(s or "")
	local lines = vim.split(s, "\n", { plain = true, trimempty = true })
	local line
	if mode.prefer_traceback and s:find("Traceback", 1, true) then
		line = lines[#lines]
	elseif mode.prefer_last then
		line = lines[#lines] or lines[1]
	else
		line = lines[1]
	end
	line = line or ""
	return #line > 300 and (line:sub(1, 300) .. "...") or line
end
local function run_process(cmd, opts, on_done)
	opts = opts or {}
	local tail_mode = opts.tail_mode == "last" and { prefer_last = true } or { prefer_traceback = true }
	local ok, spawn_err = pcall(vim.system, cmd,
		{ text = true, stdin = opts.stdin, timeout = opts.timeout_ms },
		vim.schedule_wrap(function(res)
			if res.code == 0 then return on_done(nil) end
			local why
			if res.code == nil or (res.signal or 0) ~= 0 then
				why = "timed out"
			else
				why = string.format("exit %d: %s", res.code, tail(res.stderr, tail_mode))
			end
			on_done(why)
		end))
	if not ok then
		on_done("spawn failed (" .. tail(tostring(spawn_err), tail_mode) .. ")")
	end
end
function Helpers._filter_tiers(tiers, allowed)
	if not allowed then return tiers end
	local set = {}
	for _, n in ipairs(allowed) do set[n] = true end
	local out = {}
	for _, t in ipairs(tiers) do
		if set[t.name] then out[#out + 1] = t end
	end
	return out
end
local function run_tiers(tiers, label, runtime_opts, done)
	runtime_opts = runtime_opts or {}
	local errors = {}
	local function run(i)
		local tier = tiers[i]
		if not tier then
			return done(string.format("all %s failed:\n  %s", label, table.concat(errors, "\n  ")))
		end
		local reported = false
		local function record_failure_and_advance(err)
			errors[#errors + 1] = tier.name .. ": " .. err
			if runtime_opts.on_fail then runtime_opts.on_fail() end
			run(i + 1)
		end
		local function on_done(err)
			if reported then return end
			reported = true
			if err ~= nil then return record_failure_and_advance(err) end
			if runtime_opts.finish then
				local ok, ferr = pcall(runtime_opts.finish)
				if not ok then
					return record_failure_and_advance(
						"finish() failed: " .. tail(tostring(ferr), { prefer_traceback = true }))
				end
				return
			end
			done(nil)
		end
		local skip = tier.start(on_done)
		if skip then
			reported = true
			record_failure_and_advance("skipped (" .. skip .. ")")
		end
	end
	vim.schedule(function() run(1) end)
end
function Helpers.download_from_url(url, opts, cb)
	local DEFAULT_USER_AGENT = "nvim-download.lua (+https://github.com/QTimos/vim-nvim-config)"
	local PY_SCRIPT = dedent([[
    import sys, json, urllib.request, urllib.error
    url, out, timeout = sys.argv[1], sys.argv[2], float(sys.argv[3])
    headers = dict(json.load(sys.stdin))
    class Https(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, req, fp, code, msg, hdrs, newurl):
            if not newurl.lower().startswith("https://"):
                raise urllib.error.URLError("refusing non-https redirect: " + newurl)
            return urllib.request.HTTPRedirectHandler.redirect_request(
                self, req, fp, code, msg, hdrs, newurl)
    opener = urllib.request.build_opener(Https)
    req = urllib.request.Request(url, headers=headers)
    with opener.open(req, timeout=timeout) as r, open(out, "wb") as f:
        while True:
            chunk = r.read(65536)
            if not chunk:
                break
            f.write(chunk)
	]])
	if type(cb) ~= "function" then
		error("download_from_url: cb must be a function", 2)
	end
	opts = opts or {}
	local timeout_ms = opts.timeout or 30000
	local secs = math.max(1, math.floor(timeout_ms / 1000))
	local outpath = opts.outpath
	if outpath == "" then outpath = nil end
	local want_string = outpath == nil
	local part_path = outpath and (outpath .. ".part") or vim.fn.tempname()
	local called = false
	local function done(err, body)
		if called then return end
		called = true
		if err or want_string then pcall(vim.uv.fs_unlink, part_path) end
		if err then
			cb(err)
		elseif want_string then
			cb(nil, body)
		else
			cb(nil, outpath)
		end
	end
	local function fail_async(msg)
		vim.schedule(function() done(msg) end)
	end
	local allow_http = opts.allow_loopback_http == true
		or (opts.allow_loopback_http == nil and Helpers.allow_loopback_http == true)
	local is_loopback_http = type(url) == "string"
		and (url:lower():match("^http://127%.0%.0%.1[:/]") ~= nil or url:lower():match("^http://localhost[:/]") ~= nil)
	if type(url) ~= "string" or not (url:lower():match("^https://") or (allow_http and is_loopback_http)) then
		return fail_async("only https:// URLs are supported: " .. tostring(url))
	end
	local headers = opts.headers or {}
	do
		local has_ua = false
		for k in pairs(headers) do
			if type(k) == "string" and k:lower() == "user-agent" then
				has_ua = true
				break
			end
		end
		if not has_ua then
			headers = vim.tbl_extend("force", headers, { ["User-Agent"] = opts.user_agent or DEFAULT_USER_AGENT })
		end
	end
	local hdr = {}
	for k, v in pairs(headers) do
		k, v = tostring(k), tostring(v)
		if k == "" or k:find("[:\r\n]") or v:find("[\r\n]") then
			return fail_async("invalid header: " .. k)
		end
		hdr[#hdr + 1] = { k, v }
	end
	table.sort(hdr, function(a, b) return a[1] < b[1] end)
	local native_headers = {}
	for _, h in ipairs(hdr) do native_headers[h[1]] = h[2] end
	local parent = vim.fn.fnamemodify(part_path, ":h")
	if vim.fn.isdirectory(parent) == 0 then
		pcall(vim.fn.mkdir, parent, "p")
		if vim.fn.isdirectory(parent) == 0 then
			return fail_async("Cannot create directory: " .. parent)
		end
	end
	local function read_file(path, max_bytes)
		local f = io.open(path, "rb")
		if not f then return nil, "cannot read downloaded file" end
		local data = max_bytes and (f:read(max_bytes) or "") or (f:read("*a") or "")
		f:close()
		return data
	end
	local function looks_like_error_page(head)
		local lower = vim.trim(head):lower()
		return lower:sub(1, 1) == "<" or lower:find("^<!doctype") ~= nil or lower:find("^<html") ~= nil
	end
	local function validate_payload(full_data_or_nil, path)
		local data = full_data_or_nil
		local need_full = opts.verify and opts.verify.sha256 ~= nil
		if data == nil and need_full then
			local d, err = read_file(path)
			if not d then return err end
			data = d
		end
		local head
		if data ~= nil then
			head = data:sub(1, 512)
		else
			local h, err = read_file(path, 512)
			if not h then return err end
			head = h
		end
		if looks_like_error_page(head) then
			return "downloaded content looks like an HTML error page, not the expected payload"
		end
		if opts.min_size then
			local size
			if data ~= nil then
				size = #data
			else
				local ok, stat = pcall(vim.uv.fs_stat, path)
				size = ok and stat and stat.size or nil
			end
			if size and size < opts.min_size then
				return string.format(
					"downloaded content is only %d bytes (expected at least %d) - likely an error response",
					size, opts.min_size)
			end
		end
		if need_full then
			local ok, actual = pcall(vim.fn.sha256, data)
			if not ok or type(actual) ~= "string" then
				return "cannot verify checksum: vim.fn.sha256() is unavailable in this Neovim build"
			end
			if actual:lower() ~= opts.verify.sha256:lower() then
				return string.format("checksum mismatch: expected sha256 %s, got %s", opts.verify.sha256, actual)
			end
		end
		return nil
	end
	local function finish()
		if want_string then
			local data, err = read_file(part_path)
			if not data then return done(err) end
			local verr = validate_payload(data, part_path)
			if verr then return done(verr) end
			return done(nil, data)
		end
		local verr = validate_payload(nil, part_path)
		if verr then return done(verr) end
		local ok, err = vim.uv.fs_rename(part_path, outpath)
		if not ok then
			return done("cannot move download into place: " .. tostring(err))
		end
		done(nil)
	end
	local tiers = {}
	local function add(name, start) tiers[#tiers + 1] = { name = name, start = start } end
	add("curl", function(on_done)
		local bin = vim.fn.exepath("curl")
		if bin == "" then return "not found" end
		local cmd = {
			bin, "-fsSL",
			"--proto", (allow_http and is_loopback_http) and "=https,http" or "=https", "--proto-redir", "=https",
			"--connect-timeout", tostring(math.min(15, secs)),
			"--max-time", tostring(secs),
		}
		for _, h in ipairs(hdr) do
			vim.list_extend(cmd, { "-H", h[1] .. ": " .. h[2] })
		end
		vim.list_extend(cmd, { "-o", part_path, url })
		run_process(cmd, { timeout_ms = timeout_ms + 1000 }, on_done)
	end)
	add("wget", function(on_done)
		local bin = vim.fn.exepath("wget")
		if bin == "" then return "not found" end
		local cmd = { bin, "-q", "-T", tostring(secs) }
		if not (allow_http and is_loopback_http) then
			cmd[#cmd + 1] = "--https-only"
		end
		for _, h in ipairs(hdr) do
			vim.list_extend(cmd, { "--header", h[1] .. ": " .. h[2] })
		end
		vim.list_extend(cmd, { "-O", part_path, url })
		run_process(cmd, { timeout_ms = timeout_ms + 1000 }, on_done)
	end)
	add("fetch", function(on_done)
		local bin = vim.fn.exepath("fetch")
		if bin == "" then return "not found" end
		if #hdr > 0 then return "cannot send custom headers" end
		run_process({ bin, "-q", "-T", tostring(secs), "-o", part_path, url },
			{ timeout_ms = timeout_ms + 1000 }, on_done)
	end)
	if vim.fn.has("win32") == 1 then
		add("powershell", function(on_done)
			local bin = vim.fn.exepath("powershell.exe")
			if bin == "" then bin = vim.fn.exepath("pwsh") end
			if bin == "" then return "not found" end
			local parts = {
				"$ErrorActionPreference='Stop'",
				"$ProgressPreference='SilentlyContinue'",
				"try{[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12}catch{}",
				"$h=@{}",
			}
			local ua = ""
			for _, h in ipairs(hdr) do
				if h[1]:lower() == "user-agent" then
					ua = " -UserAgent " .. ps_quote(h[2])
				else
					parts[#parts + 1] = string.format("$h[%s]=%s", ps_quote(h[1]), ps_quote(h[2]))
				end
			end
			parts[#parts + 1] = string.format(
				"Invoke-WebRequest -Uri %s -Headers $h%s -OutFile %s -UseBasicParsing -TimeoutSec %d",
				ps_quote(url), ua, ps_quote(part_path), secs)
			run_process({ bin, "-NoProfile", "-NonInteractive", "-Command", table.concat(parts, ";") },
				{ timeout_ms = timeout_ms + 1000 }, on_done)
		end)
	end
	add("python", function(on_done)
		local bin = Helpers.find_python()
		if not bin then return "not found" end
		run_process({ bin, "-c", PY_SCRIPT, url, part_path, tostring(secs) },
			{ timeout_ms = timeout_ms + 1000, stdin = vim.json.encode(hdr) }, on_done)
	end)
	add("vim.net.request", function(on_done)
		if not (vim.net and vim.net.request) then return "not available" end
		if opts.headers and next(opts.headers) ~= nil then return "cannot send custom headers" end
		local settled = false
		local function finish_once(err)
			if settled then return end
			settled = true
			on_done(err)
		end
		local ok, job_or_err = pcall(vim.net.request, url, {
			headers = native_headers,
			outpath = part_path,
		}, vim.schedule_wrap(function(err, res)
			if err then
				finish_once(string.format("status %s: %s", res and res.status or "?", tostring(err)))
			elseif res and type(res.status) == "number" and res.status >= 400 then
				finish_once(string.format("status %d", res.status))
			else
				finish_once(nil)
			end
		end))
		if not ok then return "spawn failed (" .. tail(tostring(job_or_err), { prefer_traceback = true }) .. ")" end
		local job = job_or_err
		local timer = vim.uv.new_timer()
		if timer then
			timer:start(timeout_ms, 0, vim.schedule_wrap(function()
				pcall(function() timer:stop(); timer:close() end)
				if not settled then
					pcall(function() if job and job.close then job:close() end end)
					finish_once("timed out")
				end
			end))
		end
	end)
	tiers = Helpers._filter_tiers(tiers, opts.tiers)
	run_tiers(tiers, "downloaders", {
		finish = finish,
		on_fail = function() pcall(vim.uv.fs_unlink, part_path) end,
	}, done)
end
function Helpers.extract_archive(archive_path, dest_dir, opts, cb)
	if type(cb) ~= "function" then
		error("extract_archive: cb must be a function", 2)
	end
	opts = opts or {}
	local called = false
	local function done(err)
		if called then return end
		called = true
		cb(err)
	end
	local function fail_async(msg)
		vim.schedule(function() done(msg) end)
	end
	if vim.fn.filereadable(archive_path) == 0 then
		return fail_async("archive not found: " .. archive_path)
	end
	local function detect_format(path)
		local lower = path:lower()
		local patterns = {
			{ "%.tar%.gz$", "tar.gz" }, { "%.tgz$", "tar.gz" },
			{ "%.tar%.xz$", "tar.xz" }, { "%.txz$", "tar.xz" },
			{ "%.tar%.bz2$", "tar.bz2" }, { "%.tbz2?$", "tar.bz2" },
			{ "%.tar$", "tar" },
			{ "%.zip$", "zip" },
			{ "%.gz$", "gz" }, { "%.xz$", "xz" }, { "%.bz2$", "bz2" },
		}
		for _, p in ipairs(patterns) do
			if lower:match(p[1]) then return p[2] end
		end
		return nil
	end
	local format = opts.format or detect_format(archive_path)
	if not format then
		return fail_async("cannot determine archive format for: " .. archive_path)
	end
	pcall(vim.fn.mkdir, dest_dir, "p")
	if vim.fn.isdirectory(dest_dir) == 0 then
		return fail_async("cannot create destination directory: " .. dest_dir)
	end
	local timeout_ms = opts.timeout or 60000
	local PY_EXTRACT = dedent([[
    import sys, os, zipfile, tarfile, gzip, bz2, lzma, shutil
    src, dest, fmt = sys.argv[1], sys.argv[2], sys.argv[3]
    os.makedirs(dest, exist_ok=True)
    dest_real = os.path.realpath(dest)

    def safe_target(name):
        target = os.path.realpath(os.path.join(dest, name))
        if target != dest_real and not target.startswith(dest_real + os.sep):
            raise SystemExit("refusing to extract outside destination: " + name)

    if fmt == "zip":
        with zipfile.ZipFile(src) as z:
            for info in z.infolist():
                safe_target(info.filename)
            z.extractall(dest)
            for info in z.infolist():
                mode = (info.external_attr >> 16) & 0o777
                if mode and not info.is_dir() and os.name != "nt":
                    os.chmod(os.path.join(dest, info.filename), mode)
    elif fmt in ("tar", "tar.gz", "tar.xz", "tar.bz2"):
        with tarfile.open(src, "r:*") as t:
            for member in t.getmembers():
                safe_target(member.name)
            try:
                t.extractall(dest, filter="data")
            except TypeError:
                t.extractall(dest)
    elif fmt in ("gz", "xz", "bz2"):
        opener = {"gz": gzip.open, "xz": lzma.open, "bz2": bz2.open}[fmt]
        base = os.path.basename(src)
        for suf in (".gz", ".xz", ".bz2"):
            if base.lower().endswith(suf):
                base = base[: -len(suf)]
                break
        out_path = os.path.join(dest, base or "output")
        with opener(src, "rb") as fin, open(out_path, "wb") as fout:
            shutil.copyfileobj(fin, fout)
    else:
        raise SystemExit("unsupported format: " + fmt)
	]])
	local tiers = {}
	local function add(name, start) tiers[#tiers + 1] = { name = name, start = start } end
	local run_opts = { timeout_ms = timeout_ms, tail_mode = "last" }
	local COMPRESSORS = { gz = "gzip", xz = "xz", bz2 = "bzip2" }
	local function run_seq(cmds, cleanup, on_done)
		local function step(i)
			if i > #cmds then
				cleanup()
				return on_done(nil)
			end
			run_process(cmds[i], run_opts, function(err)
				if err then
					cleanup()
					return on_done(err)
				end
				step(i + 1)
			end)
		end
		step(1)
	end
	if format == "zip" then
		add("unzip", function(on_done)
			local bin = vim.fn.exepath("unzip")
			if bin == "" then return "not found" end
			run_process({ bin, "-o", "-q", archive_path, "-d", dest_dir }, run_opts, on_done)
		end)
		add("tar", function(on_done)
			local bin = vim.fn.exepath("tar")
			if bin == "" then return "not found" end
			run_process({ bin, "-xf", archive_path, "-C", dest_dir }, run_opts, on_done)
		end)
		if vim.fn.has("win32") == 1 then
			add("powershell", function(on_done)
				local bin = vim.fn.exepath("powershell.exe")
				if bin == "" then bin = vim.fn.exepath("pwsh") end
				if bin == "" then return "not found" end
				local cmd = string.format(
					"$ErrorActionPreference='Stop'; Expand-Archive -Path %s -DestinationPath %s -Force",
					ps_quote(archive_path), ps_quote(dest_dir))
				run_process({ bin, "-NoProfile", "-NonInteractive", "-Command", cmd }, run_opts, on_done)
			end)
		end
	elseif format:match("^tar") then
		add("tar", function(on_done)
			local bin = vim.fn.exepath("tar")
			if bin == "" then return "not found" end
			run_process({ bin, "-xf", archive_path, "-C", dest_dir }, run_opts, on_done)
		end)
		local comp = format:match("^tar%.(%w+)$")
		if comp and COMPRESSORS[comp] then
			add(COMPRESSORS[comp] .. "+tar", function(on_done)
				local tool = vim.fn.exepath(COMPRESSORS[comp])
				local tar = vim.fn.exepath("tar")
				if tool == "" or tar == "" then return "not found" end
				local tmp = Helpers.join_path(dest_dir, "__extract_tmp.tar." .. comp)
				local tmp_tar = Helpers.join_path(dest_dir, "__extract_tmp.tar")
				local ok_cp, cp_err = vim.uv.fs_copyfile(archive_path, tmp)
				if not ok_cp then return "cannot stage archive: " .. tostring(cp_err) end
				run_seq({
					{ tool, "-d", "-f", tmp },
					{ tar, "-xf", tmp_tar, "-C", dest_dir },
				}, function()
					pcall(vim.uv.fs_unlink, tmp)
					pcall(vim.uv.fs_unlink, tmp_tar)
				end, on_done)
			end)
		end
	elseif COMPRESSORS[format] then
		add(COMPRESSORS[format], function(on_done)
			local tool = vim.fn.exepath(COMPRESSORS[format])
			if tool == "" then return "not found" end
			local base = vim.fs.basename(archive_path):gsub("%." .. format .. "$", "")
			if base == "" then base = "output" end
			local tmp = Helpers.join_path(dest_dir, base .. "." .. format)
			pcall(vim.uv.fs_unlink, Helpers.join_path(dest_dir, base))
			local ok_cp, cp_err = vim.uv.fs_copyfile(archive_path, tmp)
			if not ok_cp then return "cannot stage archive: " .. tostring(cp_err) end
			run_seq({ { tool, "-d", "-f", tmp } }, function() pcall(vim.uv.fs_unlink, tmp) end, on_done)
		end)
	end
	add("python", function(on_done)
		local bin = Helpers.find_python()
		if not bin then return "not found" end
		run_process({ bin, "-c", PY_EXTRACT, archive_path, dest_dir, format }, run_opts, on_done)
	end)
	tiers = Helpers._filter_tiers(tiers, opts.tiers)
	run_tiers(tiers, "extractors", nil, done)
end
function Helpers.path_sep()
	return is_windows_host() and ";" or ":"
end
function Helpers.is_regular_file(path)
	local st = Helpers.stat(path)
	return st ~= nil and st.type == "file"
end
function Helpers.is_executable_file(path)
	if type(path) ~= "string" or path == "" then
		return false
	end
	local norm = Helpers.norm_path(path)
	local st = Helpers.stat(norm)
	if not st or st.type ~= "file" or (st.size and st.size == 0) then
		return false
	end
	if vim.fn.executable(norm) == 1 then
		return true
	end
	if not is_windows_host() and st.mode then
		local owner_exec = math.floor(st.mode / 64) % 2 == 1
		local group_exec = math.floor(st.mode / 8) % 2 == 1
		local other_exec = st.mode % 2 == 1
		return owner_exec or group_exec or other_exec
	end
	return false
end
function Helpers.get_bin_dir()
	local bin_dir = Helpers.norm_path(Helpers.BinDir or Helpers.join_path(vim.fn.stdpath("config"), "bin"))
	Helpers.mkdir_p(bin_dir)
	return bin_dir
end
function Helpers.path_has(path_str, dir, opts)
	opts = opts or {}
	local sep = opts.sep or Helpers.path_sep()
	local ci = opts.case_insensitive
	if ci == nil then ci = is_windows_host() end
	local want = Helpers.norm_path(dir)
	if ci then want = want:lower() end
	for _, entry in ipairs(Helpers.split(path_str or "", sep)) do
		if entry ~= "" then
			local e = Helpers.norm_path(entry)
			if ci then e = e:lower() end
			if e == want then return true end
		end
	end
	return false
end
function Helpers.ensure_on_path(dir)
	local current = vim.env.PATH or ""
	if Helpers.path_has(current, dir) then
		return false
	end
	local d = Helpers.norm_path(dir)
	local sep = Helpers.path_sep()
	vim.env.PATH = (current == "") and d or (d .. sep .. current)
	return true
end
function Helpers.env_prepend_path(dir)
	local key = "PATH"
	local current = ""
	for k, v in pairs(vim.fn.environ()) do
		if k:lower() == "path" then
			key, current = k, v
			break
		end
	end
	local d = Helpers.norm_path(dir)
	return { [key] = (current == "") and d or (d .. Helpers.path_sep() .. current) }
end
function Helpers.find_in_tree(dir, name, depth)
	depth = depth or 0
	if depth > 8 then
		return nil
	end
	local direct = Helpers.join_path(dir, name)
	if Helpers.is_regular_file(direct) then
		return direct
	end
	local in_bin = Helpers.join_path(dir, "bin", name)
	if Helpers.is_regular_file(in_bin) then
		return in_bin
	end
	local req = vim.uv.fs_scandir(dir)
	if not req then
		return nil
	end
	while true do
		local entry, entry_type = vim.uv.fs_scandir_next(req)
		if not entry then
			break
		end
		if entry:sub(1, 1) ~= "." and entry_type ~= "link" and entry_type ~= "file" then
			local child = Helpers.join_path(dir, entry)
			if entry_type == "directory" or Helpers.is_dir(child) then
				local found = Helpers.find_in_tree(child, name, depth + 1)
				if found then
					return found
				end
			end
		end
	end
	return nil
end
function Helpers.find_single_subdir(root)
	local req = vim.uv.fs_scandir(root)
	if not req then
		return root
	end
	local subdirs = {}
	while true do
		local name, entry_type = vim.uv.fs_scandir_next(req)
		if not name then
			break
		end
		if name:sub(1, 1) ~= "." then
			local child = Helpers.join_path(root, name)
			if entry_type == "directory" or Helpers.is_dir(child) then
				subdirs[#subdirs + 1] = child
			else
				return root
			end
		end
	end
	return #subdirs == 1 and subdirs[1] or root
end
local function move_contents(src_dir, dst_dir)
	local ok_mk, mk_err = Helpers.mkdir_p(dst_dir)
	if not ok_mk then
		return false, mk_err
	end
	local req = vim.uv.fs_scandir(src_dir)
	if not req then
		return false, "Cannot scan " .. src_dir
	end
	while true do
		local name, entry_type = vim.uv.fs_scandir_next(req)
		if not name then
			break
		end
		local s = Helpers.join_path(src_dir, name)
		local d = Helpers.join_path(dst_dir, name)
		if entry_type == "link" then
			pcall(vim.uv.fs_unlink, d)
			local ok_ren = vim.uv.fs_rename(s, d)
			if not ok_ren then
				local target = vim.uv.fs_readlink(s)
				local ok_ln = target and vim.uv.fs_symlink(target, d)
				if not ok_ln then
					return false, "Cannot move symlink " .. s
				end
				pcall(vim.uv.fs_unlink, s)
			end
		elseif entry_type == "directory" then
			local ok, err = move_contents(s, d)
			if not ok then
				return false, err
			end
		else
			pcall(vim.uv.fs_unlink, d)
			local ok_ren = vim.uv.fs_rename(s, d)
			if not ok_ren then
				local ok_cp, cp_err = vim.uv.fs_copyfile(s, d)
				if not ok_cp then
					return false, cp_err
				end
				pcall(vim.uv.fs_unlink, s)
			end
		end
	end
	return true
end
function Helpers.move_tree(src, dst)
	Helpers.rm_rf(dst)
	local parent = Helpers.norm_path(vim.fs.dirname(Helpers.norm_path(dst)))
	if parent ~= "" then
		Helpers.mkdir_p(parent)
	end
	if vim.uv.fs_rename(src, dst) then
		return true
	end
	return move_contents(src, dst)
end
local ARCH_ALIASES = {
	x86_64 = "x86_64", ["x86-64"] = "x86_64", amd64 = "x86_64", x64 = "x86_64",
	arm64 = "arm64", aarch64 = "arm64",
	x86 = "x86", i386 = "x86", i486 = "x86", i586 = "x86", i686 = "x86", ia32 = "x86",
	arm = "arm", ppc64 = "ppc64", ppc64le = "ppc64le", riscv64 = "riscv64", s390x = "s390x",
}
function Helpers.normalize_arch(raw)
	if type(raw) ~= "string" then return nil end
	return ARCH_ALIASES[raw:lower()]
end
function Helpers.detect_libc(root)
	root = root or ""
	local function any(patterns)
		for _, pat in ipairs(patterns) do
			if vim.fn.glob(root .. pat) ~= "" then return true end
		end
		return false
	end
	local has_musl = any({ "/lib/ld-musl-*", "/usr/lib/ld-musl-*", "/lib64/ld-musl-*" })
	local has_glibc = any({
		"/lib64/ld-linux-*", "/lib/ld-linux-*", "/usr/lib64/ld-linux-*", "/usr/lib/ld-linux-*",
		"/lib/*-linux-gnu/ld-linux-*", "/lib/*-linux-gnu/libc.so.6", "/lib64/libc.so.6",
	})
	if has_musl and not has_glibc then return "musl" end
	return "glibc"
end
local libc_cache
function Helpers.get_platform(override)
	override = override or {}
	local os_name, arch_name, info = Helpers.get_os()
	local os_ = override.os or os_name
	local raw = override.arch or (info and info.host_arch) or arch_name
	local p = {
		os = os_,
		raw_arch = raw,
		arch = Helpers.normalize_arch(raw),
		is_win = os_ == "Windows",
		is_mac = os_ == "Mac",
		is_linux = os_ == "Linux",
		is_bsd = os_ == "BSD",
	}
	p.exe = p.is_win and ".exe" or ""
	if p.is_linux then
		p.libc = override.libc
		if not p.libc then
			if not libc_cache then libc_cache = Helpers.detect_libc() end
			p.libc = libc_cache
		end
	end
	if p.is_bsd then
		p.bsd = override.bsd
		if not p.bsd then
			local ok_u, uname = pcall(vim.uv.os_uname)
			local sysname = (ok_u and uname and uname.sysname or ""):lower()
			if sysname:find("openbsd", 1, true) then p.bsd = "openbsd"
			elseif sysname:find("netbsd", 1, true) then p.bsd = "netbsd"
			else p.bsd = "freebsd" end
		end
	end
	return p
end
function Helpers.verify_binary(exe, args, opts, cb)
	opts = opts or {}
	local cmd = { exe }
	vim.list_extend(cmd, args or { "--version" })
	local ok, err = pcall(vim.system, cmd, { text = true, timeout = opts.timeout or 15000 },
		vim.schedule_wrap(function(res)
			local out = (res.stdout or "") .. (res.stderr or "")
			if res.code ~= 0 then
				cb(false, string.format("exit %s: %s", tostring(res.code), vim.trim(out):sub(1, 300)))
			elseif opts.expect and not Helpers.contains(out, opts.expect) then
				cb(false, "unexpected output: " .. vim.trim(out):sub(1, 300))
			else
				cb(true, vim.trim(out):sub(1, 300))
			end
		end))
	if not ok then
		vim.schedule(function()
			cb(false, "cannot execute (wrong architecture/libc?): " .. tostring(err))
		end)
	end
end
local function is_python_stub(path)
	return is_windows_host() and path:lower():find("windowsapps", 1, true) ~= nil
end
local python_cache = {}
function Helpers.find_python(opts)
	opts = opts or {}
	local candidates = opts.candidates
		or (is_windows_host() and { "python", "python3" } or { "python3", "python" })
	local key = table.concat(candidates, "|") .. "@" .. (vim.env.PATH or "")
	if not opts.fresh and python_cache[key] ~= nil then
		return python_cache[key] or nil
	end
	local found = nil
	for _, name in ipairs(candidates) do
		local exe = vim.fn.exepath(name)
		if exe ~= "" and not is_python_stub(exe) then
			local ok, res = pcall(function()
				return vim.system({ exe, "-c", "import sys; sys.stdout.write('ok')" }, { text = true, timeout = 5000 }):wait(6000)
			end)
			if ok and res and res.code == 0 and res.stdout == "ok" then
				found = exe
				break
			end
		end
	end
	python_cache[key] = found or false
	return found
end
function Helpers.find_c_compiler(platform, opts)
	opts = opts or {}
	local os_name = type(platform) == "table" and platform.os or platform or Helpers.get_os()
	local candidates = opts.candidates
		or (os_name == "Windows" and { "gcc", "clang", "cc", "cl" } or { "cc", "gcc", "clang" })
	for _, name in ipairs(candidates) do
		local exe = vim.fn.exepath(name)
		if exe ~= "" and vim.fn.executable(exe) == 1 then
			local usable = true
			if name ~= "cl" and opts.verify ~= false then
				local ok, res = pcall(function()
					return vim.system({ exe, "--version" }, { text = true, timeout = 5000 }):wait(6000)
				end)
				usable = ok and res ~= nil and res.code == 0
			end
			if usable then
				return Helpers.norm_path(exe), name
			end
		end
	end
	return nil, nil
end
local EMBEDDED_ASSET_LIMIT = 30
function Helpers.github_asset_is_safe(asset)
	return type(asset) == "table"
		and type(asset.name) == "string"
		and asset.name:match("^[%w%._%-]+$") ~= nil
		and asset.name:find("..", 1, true) == nil
		and type(asset.browser_download_url) == "string"
		and asset.browser_download_url:sub(1, #Helpers.GITHUB_DL) == Helpers.GITHUB_DL
end
function Helpers.pick_best_asset(assets, rank_fn)
	local best, best_rank
	if type(assets) ~= "table" then return nil end
	for _, asset in ipairs(assets) do
		if Helpers.github_asset_is_safe(asset) then
			local ok, r = pcall(rank_fn, asset.name)
			if ok and type(r) == "number" and (not best_rank or r < best_rank) then
				best, best_rank = asset, r
			end
		end
	end
	return best
end
function Helpers.github_api_get(url, cb)
	Helpers.download_from_url(url, {
		headers = {
			Accept = "application/vnd.github+json",
			["User-Agent"] = "Neovim-Bootstrap",
		},
		timeout = 30000,
		allow_loopback_http = Helpers.allow_loopback_http,
	}, vim.schedule_wrap(function(dl_err, body)
		if dl_err then
			local hint = ""
			if tostring(dl_err):find("40[39]") or tostring(dl_err):find("429") then
				hint = " (GitHub API rate limit? unauthenticated requests are limited to 60/hour per IP)"
			end
			cb(nil, tostring(dl_err) .. hint)
			return
		end
		local ok_json, data = pcall(vim.json.decode, body or "")
		if not ok_json or type(data) ~= "table" then
			cb(nil, "Invalid JSON metadata from GitHub")
			return
		end
		cb(data, nil)
	end))
end
function Helpers.github_find_asset(opts, cb)
	local fetch = opts.fetch or Helpers.github_api_get
	local per_query = opts.per_query or 4
	local per_page = opts.assets_per_page or 100
	local max_pages = opts.max_asset_pages or 5
	local source_idx, last_err, any_ok = 0, nil, false
	local next_source
	local function page_assets(rel, page, done_page)
		local url = string.format("%s?per_page=%d&page=%d", rel.assets_url, per_page, page)
		fetch(url, function(list, err)
			if type(list) ~= "table" then
				last_err = err
				done_page(nil)
				return
			end
			local found = Helpers.pick_best_asset(list, opts.rank)
			if found then
				done_page(found)
			elseif #list >= per_page and page < max_pages then
				page_assets(rel, page + 1, done_page)
			else
				done_page(nil)
			end
		end)
	end
	local function try_release(releases, idx)
		if idx > #releases then
			next_source()
			return
		end
		local rel = releases[idx]
		if type(rel) ~= "table" or rel.draft == true or type(rel.assets) ~= "table" then
			try_release(releases, idx + 1)
			return
		end
		local found = Helpers.pick_best_asset(rel.assets, opts.rank)
		if found then
			cb(found)
			return
		end
		if #rel.assets >= EMBEDDED_ASSET_LIMIT
			and type(rel.assets_url) == "string"
			and rel.assets_url:sub(1, #Helpers.GITHUB_API) == Helpers.GITHUB_API
		then
			page_assets(rel, 1, function(paged)
				if paged then
					cb(paged)
				else
					try_release(releases, idx + 1)
				end
			end)
			return
		end
		try_release(releases, idx + 1)
	end
	next_source = function()
		source_idx = source_idx + 1
		local repo = opts.repos[source_idx]
		if not repo then
			if any_ok or not last_err then
				cb(nil, opts.not_found or ("No matching release asset in " .. table.concat(opts.repos, ", ") .. " for this OS/arch"))
			else
				cb(nil, last_err)
			end
			return
		end
		local url = opts.latest
			and string.format("%srepos/%s/releases/latest", Helpers.GITHUB_API, repo)
			or string.format("%srepos/%s/releases?per_page=%d", Helpers.GITHUB_API, repo, per_query)
		fetch(url, function(data, err)
			if type(data) ~= "table" then
				last_err = err
				next_source()
				return
			end
			any_ok = true
			if data.assets then
				data = { data }
			end
			try_release(data, 1)
		end)
	end
	next_source()
end
local function linux_pkg_prefix()
	if Helpers.exists("/etc/alpine-release") then
		return "apk add"
	elseif Helpers.exists("/etc/arch-release") then
		return "sudo pacman -S --noconfirm"
	elseif Helpers.exists("/etc/debian_version") then
		return "sudo apt update && sudo apt install -y"
	elseif Helpers.exists("/etc/fedora-release") or Helpers.exists("/etc/redhat-release") then
		return "sudo dnf install -y"
	elseif Helpers.exists("/etc/SuSE-release") or Helpers.exists("/etc/os-release") then
		local f = io.open("/etc/os-release", "r")
		if f then
			local content = f:read("*a") or ""
			f:close()
			local lower = content:lower()
			if lower:find("alpine", 1, true) then return "apk add" end
			if lower:find("arch", 1, true) or lower:find("manjaro", 1, true) then return "sudo pacman -S --noconfirm" end
			if lower:find("debian", 1, true) or lower:find("ubuntu", 1, true) then return "sudo apt update && sudo apt install -y" end
			if lower:find("fedora", 1, true) or lower:find("rhel", 1, true) or lower:find("rocky", 1, true) or lower:find("alma", 1, true) then
				return "sudo dnf install -y"
			end
			if lower:find("opensuse", 1, true) or lower:find("sles", 1, true) then return "sudo zypper install -y" end
			if lower:find("void", 1, true) then return "sudo xbps-install -Sy" end
		end
	end
	return nil
end
local function bsd_pkg_cmd(plat, freebsd_pkg, openbsd_pkg, netbsd_pkg)
	if plat.bsd == "openbsd" then
		return "doas pkg_add " .. openbsd_pkg
	elseif plat.bsd == "netbsd" then
		return "pkgin -y install " .. netbsd_pkg
	end
	return "pkg install -y " .. freebsd_pkg
end
function Helpers.manual_install_guide(tool, plat)
	local p = plat or Helpers.get_platform()
	local prefix = p.is_linux and linux_pkg_prefix() or nil
	if tool == "ctags" then
		if p.is_win then
			return "Install Universal Ctags on Windows via `winget install UniversalCtags.UniversalCtags`, `scoop install universal-ctags`, or `choco install universal-ctags`."
		elseif p.is_mac then
			return "Install Universal Ctags on macOS via `brew install universal-ctags`."
		elseif p.is_bsd then
			return "Install Universal Ctags on " .. (p.bsd or "BSD") .. " via `" .. bsd_pkg_cmd(p, "universal-ctags", "ctags", "universal-ctags") .. "`."
		elseif p.is_linux then
			if prefix then
				local pkg = prefix:find("pacman", 1, true) and "ctags" or "universal-ctags"
				return "Install Universal Ctags on Linux via `" .. prefix .. " " .. pkg .. "`."
			end
			return "Install Universal Ctags via your Linux distribution's package manager (package `universal-ctags` or `ctags`)."
		end
		return "Install Universal Ctags for " .. tostring(p.os) .. "/" .. tostring(p.arch or p.raw_arch) .. " using your system package manager or build from source."
	end
	if tool == "imagemagick" then
		if p.is_win then
			return "Install ImageMagick on Windows via `winget install ImageMagick.ImageMagick`, `scoop install imagemagick`, or `choco install imagemagick`."
		elseif p.is_mac then
			return "Install ImageMagick on macOS via `brew install imagemagick`."
		elseif p.is_bsd then
			return "Install ImageMagick on " .. (p.bsd or "BSD") .. " via `" .. bsd_pkg_cmd(p, "ImageMagick7", "ImageMagick", "ImageMagick") .. "`."
		elseif p.is_linux then
			if prefix then
				return "Install ImageMagick on Linux via `" .. prefix .. " imagemagick`."
			end
			return "Install ImageMagick via your Linux distribution's package manager (package `imagemagick`)."
		end
		return "Install ImageMagick for " .. tostring(p.os) .. "/" .. tostring(p.arch or p.raw_arch) .. " using your system package manager."
	end
	if tool == "rust-analyzer" then
		if p.is_bsd then
			return "Install `rust-analyzer` on " .. (p.bsd or "BSD") .. " via `rustup component add rust-analyzer` or `" .. bsd_pkg_cmd(p, "rust-analyzer", "rust-analyzer", "rust-analyzer") .. "`."
		elseif p.is_win then
			return "Install `rust-analyzer` on Windows via `rustup component add rust-analyzer`, `winget install Rustlang.RustAnalyzer`, or `scoop install rust-analyzer`."
		elseif p.is_mac then
			return "Install `rust-analyzer` on macOS via `rustup component add rust-analyzer` or `brew install rust-analyzer`."
		elseif p.is_linux then
			local base = prefix and (" via `" .. prefix .. " rust-analyzer` or") or " via"
			return "Install `rust-analyzer` on Linux" .. base .. " `rustup component add rust-analyzer`."
		end
		return "Install `rust-analyzer` via `rustup component add rust-analyzer` or build from source."
	end
	if tool == "clangd" then
		if p.is_win then
			return "Install `clangd` on Windows via `winget install LLVM.LLVM`, `scoop install llvm`, or `choco install llvm`."
		elseif p.is_mac then
			return "Install `clangd` on macOS via `brew install llvm` (or Xcode Command Line Tools)."
		elseif p.is_bsd then
			return "Install `clangd` on " .. (p.bsd or "BSD") .. " via `" .. bsd_pkg_cmd(p, "llvm", "llvm", "clang") .. "`."
		elseif p.is_linux then
			if prefix then
				local pkg = prefix:find("apt", 1, true) and "clangd" or "clang"
				return "Install `clangd` on Linux via `" .. prefix .. " " .. pkg .. "`."
			end
			return "Install `clangd` via your Linux distribution's package manager (`clangd` or `llvm`/`clang`)."
		end
		return "Install `clangd` using your system package manager or LLVM release binaries."
	end
	if tool == "lua-language-server" or tool == "lua_ls" then
		if p.is_win then
			return "Install `lua-language-server` on Windows via `winget install LuaLS.lua-language-server`, `scoop install lua-language-server`, or `choco install lua-language-server`."
		elseif p.is_mac then
			return "Install `lua-language-server` on macOS via `brew install lua-language-server`."
		elseif p.is_bsd then
			return "Install `lua-language-server` on " .. (p.bsd or "BSD") .. " via `" .. bsd_pkg_cmd(p, "lua-language-server", "lua-language-server", "lua-language-server") .. "`."
		elseif p.is_linux then
			if prefix then
				return "Install `lua-language-server` on Linux via `" .. prefix .. " lua-language-server`."
			end
			return "Install `lua-language-server` via your Linux package manager or from LuaLS releases on GitHub."
		end
		return "Install `lua-language-server` via your package manager or LuaLS GitHub releases."
	end
	if tool == "gopls" then
		if p.is_win then
			return "Install Go (`winget install GoLang.Go` or `scoop install go`), then run `go install golang.org/x/tools/gopls@latest`."
		elseif p.is_mac then
			return "Install `gopls` on macOS via `brew install gopls` (or install Go with `brew install go` and run `go install golang.org/x/tools/gopls@latest`)."
		elseif p.is_bsd then
			return "Install Go on " .. (p.bsd or "BSD") .. " via `" .. bsd_pkg_cmd(p, "go", "go", "go") .. "` and run `go install golang.org/x/tools/gopls@latest`."
		elseif p.is_linux then
			local base = prefix and ("Install Go via `" .. prefix .. " golang` (or `go`), then run ") or "Install Go, then run "
			return base .. "`go install golang.org/x/tools/gopls@latest`."
		end
		return "Install Go and run `go install golang.org/x/tools/gopls@latest`."
	end
	if tool == "pyright" then
		if p.is_win then
			return "Install Node.js (`winget install OpenJS.NodeJS.LTS` or `scoop install nodejs-lts`), then run `npm install -g pyright` (or `pip install pyright`)."
		elseif p.is_mac then
			return "Install `pyright` on macOS via `brew install pyright` (or install Node.js and run `npm install -g pyright`)."
		elseif p.is_bsd then
			return "Install Node.js on " .. (p.bsd or "BSD") .. " via `" .. bsd_pkg_cmd(p, "node", "node", "nodejs") .. "` and run `npm install -g pyright`."
		elseif p.is_linux then
			local base = prefix and ("Install Node.js/npm via `" .. prefix .. " nodejs npm` (or `nodejs`), then run ") or "Install Node.js/npm, then run "
			return base .. "`npm install -g pyright` (or `pip install pyright`)."
		end
		return "Install Node.js/npm and run `npm install -g pyright`."
	end
	if tool == "tree-sitter" or tool == "c_compiler" then
		if p.is_win then
			return "Install a C compiler on Windows via `winget install LLVM.LLVM` (or `winget install BrechtSanders.WinLibs.POSIX.UCRT` / Visual Studio Build Tools) so tree-sitter grammars can compile."
		elseif p.is_mac then
			return "Install Xcode Command Line Tools (`xcode-select --install`) or `brew install llvm` so tree-sitter grammars can compile."
		elseif p.is_bsd then
			return "Install a C compiler on " .. (p.bsd or "BSD") .. " via `" .. bsd_pkg_cmd(p, "gcc", "gcc", "gcc") .. "`."
		elseif p.is_linux then
			if prefix then
				local pkg = prefix:find("apt", 1, true) and "build-essential" or "gcc"
				return "Install a C compiler on Linux via `" .. prefix .. " " .. pkg .. "` so tree-sitter grammars can compile."
			end
			return "Install a C compiler (`gcc` or `clang`) via your Linux distribution's package manager."
		end
		return "Install a C compiler (`gcc` or `clang`) for " .. tostring(p.os) .. "/" .. tostring(p.arch or p.raw_arch) .. "."
	end
	return "Install `" .. tostring(tool) .. "` using your system package manager for " .. tostring(p.os) .. "/" .. tostring(p.arch or p.raw_arch) .. "."
end
local function sys_setup()
	local os_name, arch_name, os_info = Helpers.get_os()
	local is_win = (os_name == "Windows")
	local is_mac = (os_name == "Mac")
	local is_linux = (os_name == "Linux")
	local is_bsd = (os_name == "BSD")
	local SYS = {
		os = os_name,
		arch = arch_name,
		host_arch = os_info.host_arch,
		ptr_bits = os_info.ptr_bits,
		endian = os_info.endian,
		is_win = is_win,
		is_mac = is_mac,
		is_linux = is_linux,
		is_bsd = is_bsd,
		is_wsl = os_info.is_wsl,
		is_unix = (is_linux or is_mac or is_bsd),
		exe_ext = is_win and ".exe" or "",
		lib_ext = is_win and ".dll" or (is_mac and ".dylib" or ".so"),
		path_sep = is_win and ";" or ":",
		dir_sep = is_win and "\\" or "/",
	}
	return SYS
end
Helpers.SYS = sys_setup()
local BinDir = Helpers.norm_path(vim.fn.stdpath("config") .. "/bin")
Helpers.mkdir_p(BinDir)
Helpers.BinDir = BinDir
-- @#
-- //
_G.Helpers = Helpers
-- //


-- options.lua
local Options = {
	hl = vim.hl or vim.highlight
}
function Options.setup()
	vim.g.mapleader = " "
	vim.g.localleader = " "
	vim.g.markdown_syntax_conceal = 1
	vim.g.netrw_list_hide = '^\\.\\.\\=/\\=$,^\\..*'
	vim.g.netrw_hide = 0
	vim.g.netrw_sizestyle = "b"
	vim.g.netrw_timefmt = "%Y-%m-%d %H:%Options:%S"

	-- General settings
	vim.opt.modelines = 0
	vim.opt.number = true
	vim.opt.relativenumber = true
	vim.opt.swapfile = false
	vim.opt.showcmd = true
	vim.opt.mouse = "a"
	vim.opt.pumheight = 10
	vim.opt.cmdheight = 1
	vim.opt.termguicolors = true
	vim.opt.showmode = true
	vim.opt.updatetime = 100
	vim.opt.timeoutlen = 300
	vim.opt.undofile = true

	-- Folds & indentation
	vim.opt.tabstop = 4
	vim.opt.shiftwidth = 4
	vim.opt.softtabstop = 4
	vim.opt.foldmethod = "syntax"
	vim.opt.foldlevelstart = 99
	vim.opt.foldcolumn = "1"
	vim.opt.cursorline = true
	vim.opt.colorcolumn = "80"
	vim.opt.list = true
	vim.opt.listchars = { tab = "»-", trail = "·", extends = "›", precedes = "‹" }

	-- Colorscheme settings
	Options.hl.priorities.semantic_tokens = 0
end
-- @#
-- //
Options.setup()
-- //


-- midnight_nexus.lua
local MidnightNexus = {
	highlight = vim.api.nvim_set_hl,
	colors = {
		bg = "#0F111A",
		bg_alt = "#171B26",
		bg_dark = "#0A0C14",
		fg = "#C0CAF5",
		fg_dark = "#A9B1D6",
		grey = "#3B4261",
		red = "#F7768E",
		green = "#9ECE6A",
		yellow = "#E0AF68",
		blue = "#7AA2F7",
		magenta = "#BB9AF7",
		cyan = "#7DCFFF",
		orange = "#FFB86C",
		pink = "#F5C2E7",
		selection = "#2A3A5A",
	}
}
function MidnightNexus.color_scheme()
	vim.cmd("highlight clear")
	if vim.fn.exists("syntax_on") then
		vim.cmd("syntax reset")
	end
	vim.o.termguicolors = true
	vim.g.colors_name = "midnightnexus"

	-- Terminal
	vim.g.terminal_color_0 = MidnightNexus.colors.bg
	vim.g.terminal_color_1 = MidnightNexus.colors.red
	vim.g.terminal_color_2 = MidnightNexus.colors.green
	vim.g.terminal_color_3 = MidnightNexus.colors.yellow
	vim.g.terminal_color_4 = MidnightNexus.colors.blue
	vim.g.terminal_color_5 = MidnightNexus.colors.magenta
	vim.g.terminal_color_6 = MidnightNexus.colors.cyan
	vim.g.terminal_color_7 = MidnightNexus.colors.fg
	vim.g.terminal_color_8 = MidnightNexus.colors.grey
	vim.g.terminal_color_9 = MidnightNexus.colors.red
	vim.g.terminal_color_10 = MidnightNexus.colors.green
	vim.g.terminal_color_11 = MidnightNexus.colors.yellow
	vim.g.terminal_color_12 = MidnightNexus.colors.blue
	vim.g.terminal_color_13 = MidnightNexus.colors.magenta
	vim.g.terminal_color_14 = MidnightNexus.colors.cyan
	vim.g.terminal_color_15 = MidnightNexus.colors.fg

	-- Base
	MidnightNexus.highlight(0, "Normal",       { fg = MidnightNexus.colors.fg, bg = MidnightNexus.colors.bg })
	MidnightNexus.highlight(0, "NormalFloat",  { fg = MidnightNexus.colors.fg, bg = MidnightNexus.colors.bg_alt })
	MidnightNexus.highlight(0, "FloatBorder",  { fg = MidnightNexus.colors.blue, bg = MidnightNexus.colors.bg_alt })
	MidnightNexus.highlight(0, "Comment",      { fg = MidnightNexus.colors.grey, italic = true })

	-- Legacy Syntax
	MidnightNexus.highlight(0, "Constant", { fg = MidnightNexus.colors.cyan })
	MidnightNexus.highlight(0, "String", { fg = MidnightNexus.colors.green })
	MidnightNexus.highlight(0, "Character", { fg = MidnightNexus.colors.green })
	MidnightNexus.highlight(0, "Number", { fg = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "Boolean", { fg = MidnightNexus.colors.red })
	MidnightNexus.highlight(0, "Float", { fg = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "Identifier", { fg = MidnightNexus.colors.fg })
	MidnightNexus.highlight(0, "Function", { fg = MidnightNexus.colors.blue })
	MidnightNexus.highlight(0, "Statement", { fg = MidnightNexus.colors.magenta, bold = true })
	MidnightNexus.highlight(0, "Conditional", { fg = MidnightNexus.colors.magenta, bold = true })
	MidnightNexus.highlight(0, "Repeat", { fg = MidnightNexus.colors.magenta, bold = true })
	MidnightNexus.highlight(0, "Label", { fg = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "Operator", { fg = MidnightNexus.colors.magenta })
	MidnightNexus.highlight(0, "Keyword", { fg = MidnightNexus.colors.magenta, bold = true })
	MidnightNexus.highlight(0, "Exception", { fg = MidnightNexus.colors.red, bold = true })
	MidnightNexus.highlight(0, "PreProc", { fg = MidnightNexus.colors.orange })
	MidnightNexus.highlight(0, "Include", { fg = MidnightNexus.colors.magenta })
	MidnightNexus.highlight(0, "Define", { fg = MidnightNexus.colors.magenta })
	MidnightNexus.highlight(0, "Macro", { fg = MidnightNexus.colors.orange })
	MidnightNexus.highlight(0, "PreCondit", { fg = MidnightNexus.colors.orange })
	MidnightNexus.highlight(0, "Type", { fg = MidnightNexus.colors.yellow, bold = true })
	MidnightNexus.highlight(0, "StorageClass", { fg = MidnightNexus.colors.magenta })
	MidnightNexus.highlight(0, "Structure", { fg = MidnightNexus.colors.magenta })
	MidnightNexus.highlight(0, "Typedef", { fg = MidnightNexus.colors.magenta })
	MidnightNexus.highlight(0, "Special", { fg = MidnightNexus.colors.orange })
	MidnightNexus.highlight(0, "SpecialChar", { fg = MidnightNexus.colors.red })
	MidnightNexus.highlight(0, "Tag", { fg = MidnightNexus.colors.red })
	MidnightNexus.highlight(0, "Delimiter", { fg = MidnightNexus.colors.fg })
	MidnightNexus.highlight(0, "SpecialComment", { fg = MidnightNexus.colors.grey })
	MidnightNexus.highlight(0, "Debug", { fg = MidnightNexus.colors.red })

	-- UI
	MidnightNexus.highlight(0, "CursorLine",   { underline = true, bg = MidnightNexus.colors.bg_alt })
	MidnightNexus.highlight(0, "CursorColumn", { bg = MidnightNexus.colors.bg_alt })
	MidnightNexus.highlight(0, "ColorColumn",  { bg = MidnightNexus.colors.bg_alt })
	MidnightNexus.highlight(0, "CursorLineNr", { fg = MidnightNexus.colors.yellow, bg = MidnightNexus.colors.bg, bold = true, })
	MidnightNexus.highlight(0, "LineNr", { fg = MidnightNexus.colors.grey, bg = MidnightNexus.colors.bg, })
	MidnightNexus.highlight(0, "SignColumn", { fg = MidnightNexus.colors.grey, bg = MidnightNexus.colors.bg, })
	MidnightNexus.highlight(0, "StatusLine", { fg = MidnightNexus.colors.fg, bg = MidnightNexus.colors.bg_alt, })
	MidnightNexus.highlight(0, "StatusLineNC", { fg = MidnightNexus.colors.grey, bg = MidnightNexus.colors.bg, })
	MidnightNexus.highlight(0, "WinSeparator", { fg = MidnightNexus.colors.grey, bg = MidnightNexus.colors.bg, })
	MidnightNexus.highlight(0, "VertSplit", { fg = MidnightNexus.colors.grey, bg = MidnightNexus.colors.bg, })
	MidnightNexus.highlight(0, "Title", { fg = MidnightNexus.colors.blue, bold = true, })
	MidnightNexus.highlight(0, "Directory", { fg = MidnightNexus.colors.blue, })

	-- Popup Menu
	MidnightNexus.highlight(0, "Pmenu", { fg = MidnightNexus.colors.fg, bg = MidnightNexus.colors.bg_alt, })
	MidnightNexus.highlight(0, "PmenuSel", { fg = MidnightNexus.colors.bg, bg = MidnightNexus.colors.blue, bold = true, })
	MidnightNexus.highlight(0, "PmenuSbar", { bg = MidnightNexus.colors.grey, })
	MidnightNexus.highlight(0, "PmenuThumb", { bg = MidnightNexus.colors.fg, })

	-- Search
	MidnightNexus.highlight(0, "Search", { fg = MidnightNexus.colors.bg, bg = MidnightNexus.colors.yellow, })
	MidnightNexus.highlight(0, "IncSearch", { fg = MidnightNexus.colors.bg, bg = MidnightNexus.colors.orange, bold = true, })
	MidnightNexus.highlight(0, "CurSearch", { fg = MidnightNexus.colors.bg, bg = MidnightNexus.colors.orange, bold = true, })

	-- Visual
	MidnightNexus.highlight(0, "Visual", { bg = MidnightNexus.colors.selection, })
	MidnightNexus.highlight(0, "VisualNOS", { bg = MidnightNexus.colors.bg_alt, })
	MidnightNexus.highlight(0, "MatchParen", { fg = MidnightNexus.colors.bg, bg = MidnightNexus.colors.cyan, bold = true, })

	-- Messages
	MidnightNexus.highlight(0, "Error", { fg = MidnightNexus.colors.red, bold = true, })
	MidnightNexus.highlight(0, "ErrorMsg", { fg = MidnightNexus.colors.red, bold = true, })
	MidnightNexus.highlight(0, "WarningMsg", { fg = MidnightNexus.colors.yellow, })
	MidnightNexus.highlight(0, "MoreMsg", { fg = MidnightNexus.colors.green, })
	MidnightNexus.highlight(0, "Question", { fg = MidnightNexus.colors.magenta, })
	MidnightNexus.highlight(0, "ModeMsg", { fg = MidnightNexus.colors.magenta, })
	MidnightNexus.highlight(0, "Todo", { fg = MidnightNexus.colors.yellow, bold = true, })

	-- Folding
	MidnightNexus.highlight(0, "Folded", { fg = MidnightNexus.colors.grey, bg = MidnightNexus.colors.bg_alt, })
	MidnightNexus.highlight(0, "FoldColumn", { fg = MidnightNexus.colors.grey, bg = MidnightNexus.colors.bg, })

	-- Diff
	MidnightNexus.highlight(0, "DiffAdd", { fg = MidnightNexus.colors.green, bg = MidnightNexus.colors.bg_dark, })
	MidnightNexus.highlight(0, "DiffDelete", { fg = MidnightNexus.colors.red, bg = MidnightNexus.colors.bg_dark, })
	MidnightNexus.highlight(0, "DiffChange", { fg = MidnightNexus.colors.yellow, bg = MidnightNexus.colors.bg_dark, })
	MidnightNexus.highlight(0, "DiffText", { fg = MidnightNexus.colors.blue, bg = MidnightNexus.colors.bg_dark, })

	-- Diagnostics
	MidnightNexus.highlight(0, "DiagnosticError", { fg = MidnightNexus.colors.red, })
	MidnightNexus.highlight(0, "DiagnosticWarn", { fg = MidnightNexus.colors.yellow, })
	MidnightNexus.highlight(0, "DiagnosticInfo", { fg = MidnightNexus.colors.blue, })
	MidnightNexus.highlight(0, "DiagnosticHint", { fg = MidnightNexus.colors.cyan, })
	MidnightNexus.highlight(0, "DiagnosticOk", { fg = MidnightNexus.colors.green, })
	MidnightNexus.highlight(0, "DiagnosticUnderlineError", { undercurl = true, sp = MidnightNexus.colors.red, })
	MidnightNexus.highlight(0, "DiagnosticUnderlineWarn", { undercurl = true, sp = MidnightNexus.colors.yellow, })
	MidnightNexus.highlight(0, "DiagnosticUnderlineInfo", { undercurl = true, sp = MidnightNexus.colors.blue, })
	MidnightNexus.highlight(0, "DiagnosticUnderlineHint", { undercurl = true, sp = MidnightNexus.colors.cyan, })

	-- Tree-sitter
	-- Comments
	MidnightNexus.highlight(0, "@comment", { fg = MidnightNexus.colors.grey, italic = true })
	-- Variables
	MidnightNexus.highlight(0, "@variable", { fg = MidnightNexus.colors.fg })
	MidnightNexus.highlight(0, "@variable.builtin", { fg = MidnightNexus.colors.red })
	MidnightNexus.highlight(0, "@variable.member", { fg = MidnightNexus.colors.cyan })
	-- Parameters
	MidnightNexus.highlight(0, "@parameter", { fg = MidnightNexus.colors.pink })
	MidnightNexus.highlight(0, "@parameter.reference", { fg = MidnightNexus.colors.pink })
	-- Properties / Fields
	MidnightNexus.highlight(0, "@property", { fg = MidnightNexus.colors.cyan })
	MidnightNexus.highlight(0, "@field", { fg = MidnightNexus.colors.cyan })
	-- Constants
	MidnightNexus.highlight(0, "@constant", { fg = MidnightNexus.colors.cyan })
	MidnightNexus.highlight(0, "@constant.builtin", { fg = MidnightNexus.colors.red })
	MidnightNexus.highlight(0, "@constant.macro", { fg = MidnightNexus.colors.magenta })
	-- Strings
	MidnightNexus.highlight(0, "@string", { fg = MidnightNexus.colors.green })
	MidnightNexus.highlight(0, "@string.documentation", { fg = MidnightNexus.colors.green })
	MidnightNexus.highlight(0, "@string.escape", { fg = MidnightNexus.colors.red })
	MidnightNexus.highlight(0, "@string.regex", { fg = MidnightNexus.colors.orange })
	MidnightNexus.highlight(0, "@string.special", { fg = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "@string.special.symbol", { fg = MidnightNexus.colors.yellow })
	-- Numbers
	MidnightNexus.highlight(0, "@number", { fg = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "@float", { fg = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "@boolean", { fg = MidnightNexus.colors.red })
	-- Types
	MidnightNexus.highlight(0, "@type", { fg = MidnightNexus.colors.yellow, bold = true })
	MidnightNexus.highlight(0, "@type.builtin", { fg = MidnightNexus.colors.yellow, bold = true })
	MidnightNexus.highlight(0, "@type.definition", { fg = MidnightNexus.colors.yellow, bold = true })
	MidnightNexus.highlight(0, "@constructor", { fg = MidnightNexus.colors.yellow })
	-- Functions
	MidnightNexus.highlight(0, "@function", { fg = MidnightNexus.colors.blue })
	MidnightNexus.highlight(0, "@function.method", { fg = MidnightNexus.colors.blue })
	MidnightNexus.highlight(0, "@function.call", { fg = MidnightNexus.colors.pink })
	MidnightNexus.highlight(0, "@function.method.call", { fg = MidnightNexus.colors.green })
	MidnightNexus.highlight(0, "@function.builtin", { fg = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "@function.macro", { fg = MidnightNexus.colors.orange })
	-- Keywords
	MidnightNexus.highlight(0, "@keyword", { fg = MidnightNexus.colors.magenta, bold = true })
	MidnightNexus.highlight(0, "@keyword.function", { fg = MidnightNexus.colors.magenta, bold = true })
	MidnightNexus.highlight(0, "@keyword.return", { fg = MidnightNexus.colors.magenta, bold = true })
	MidnightNexus.highlight(0, "@keyword.import", { fg = MidnightNexus.colors.magenta })
	MidnightNexus.highlight(0, "@keyword.operator", { fg = MidnightNexus.colors.magenta })
	MidnightNexus.highlight(0, "@keyword.repeat", { fg = MidnightNexus.colors.magenta })
	MidnightNexus.highlight(0, "@keyword.conditional", { fg = MidnightNexus.colors.magenta })
	MidnightNexus.highlight(0, "@keyword.exception", { fg = MidnightNexus.colors.red, bold = true })
	-- Operators
	MidnightNexus.highlight(0, "@operator", { fg = MidnightNexus.colors.magenta })
	-- Punctuation
	MidnightNexus.highlight(0, "@punctuation", { fg = MidnightNexus.colors.fg })
	MidnightNexus.highlight(0, "@punctuation.bracket", { fg = MidnightNexus.colors.fg })
	MidnightNexus.highlight(0, "@punctuation.delimiter", { fg = MidnightNexus.colors.fg })
	MidnightNexus.highlight(0, "@punctuation.special", { fg = MidnightNexus.colors.yellow })
	-- Modules
	MidnightNexus.highlight(0, "@module", { fg = MidnightNexus.colors.blue })
	MidnightNexus.highlight(0, "@module.builtin", { fg = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "@namespace", { fg = MidnightNexus.colors.blue })
	-- Attributes
	MidnightNexus.highlight(0, "@attribute", { fg = MidnightNexus.colors.magenta })
	-- Labels
	MidnightNexus.highlight(0, "@label", { fg = MidnightNexus.colors.orange })
	-- Tags
	MidnightNexus.highlight(0, "@tag", { fg = MidnightNexus.colors.red })
	MidnightNexus.highlight(0, "@tag.attribute", { fg = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "@tag.delimiter", { fg = MidnightNexus.colors.grey })

	-- LSP Semantic Tokens
	MidnightNexus.highlight(0, "@lsp.type.class", { link = "@type" })
	MidnightNexus.highlight(0, "@lsp.type.enum", { link = "@type" })
	MidnightNexus.highlight(0, "@lsp.type.interface", { link = "@type" })
	MidnightNexus.highlight(0, "@lsp.type.struct", { link = "@type" })
	MidnightNexus.highlight(0, "@lsp.type.type", { link = "@type" })
	MidnightNexus.highlight(0, "@lsp.type.typeParameter", { fg = MidnightNexus.colors.orange })
	MidnightNexus.highlight(0, "@lsp.type.function", { link = "@function" })
	MidnightNexus.highlight(0, "@lsp.type.method", { link = "@function.method" })
	MidnightNexus.highlight(0, "@lsp.type.parameter", { link = "@parameter" })
	MidnightNexus.highlight(0, "@lsp.type.property", { link = "@property" })
	MidnightNexus.highlight(0, "@lsp.type.variable", { link = "@variable" })
	MidnightNexus.highlight(0, "@lsp.type.namespace", { link = "@namespace" })
	MidnightNexus.highlight(0, "@lsp.type.keyword", { link = "@keyword" })
	MidnightNexus.highlight(0, "@lsp.type.enumMember", { fg = MidnightNexus.colors.cyan })

	-- Markdown
	MidnightNexus.highlight(0, "markdownH1", { fg = MidnightNexus.colors.red, bold = true })
	MidnightNexus.highlight(0, "markdownH2", { fg = MidnightNexus.colors.magenta, bold = true })
	MidnightNexus.highlight(0, "markdownH3", { fg = MidnightNexus.colors.pink, bold = true })
	MidnightNexus.highlight(0, "markdownH4", { fg = MidnightNexus.colors.green, bold = true })
	MidnightNexus.highlight(0, "markdownH5", { fg = MidnightNexus.colors.cyan, bold = true })
	MidnightNexus.highlight(0, "markdownH6", { fg = MidnightNexus.colors.orange, bold = true })
	MidnightNexus.highlight(0, "markdownHeadingDelimiter", { fg = MidnightNexus.colors.grey })
	MidnightNexus.highlight(0, "markdownBold", { fg = MidnightNexus.colors.orange, bold = true })
	MidnightNexus.highlight(0, "markdownItalic", { fg = MidnightNexus.colors.yellow, italic = true })
	MidnightNexus.highlight(0, "markdownCode", { fg = MidnightNexus.colors.green })
	MidnightNexus.highlight(0, "markdownCodeBlock", { fg = MidnightNexus.colors.green })
	MidnightNexus.highlight(0, "markdownLinkText", { fg = MidnightNexus.colors.blue, underline = true })
	MidnightNexus.highlight(0, "markdownUrl", { fg = MidnightNexus.colors.blue, underline = true })
	MidnightNexus.highlight(0, "markdownListMarker", { fg = MidnightNexus.colors.magenta })
	MidnightNexus.highlight(0, "markdownBlockquote", { fg = MidnightNexus.colors.grey, italic = true })

	-- Vim
	MidnightNexus.highlight(0, "vimCommand", { fg = MidnightNexus.colors.magenta, bold = true })
	MidnightNexus.highlight(0, "vimVar", { fg = MidnightNexus.colors.cyan })
	MidnightNexus.highlight(0, "vimFunctionScope", { fg = MidnightNexus.colors.cyan, bold = true })
	MidnightNexus.highlight(0, "vimVarScope", { fg = MidnightNexus.colors.cyan, bold = true })
	MidnightNexus.highlight(0, "vimDefName", { fg = MidnightNexus.colors.blue })
	MidnightNexus.highlight(0, "vim9UserFunc", { fg = MidnightNexus.colors.blue })
	MidnightNexus.highlight(0, "vimFuncName", { fg = MidnightNexus.colors.pink })
	MidnightNexus.highlight(0, "vimFunction", { fg = MidnightNexus.colors.pink })
	MidnightNexus.highlight(0, "vimFuncParam", { fg = MidnightNexus.colors.pink })
	MidnightNexus.highlight(0, "vimComment", { fg = MidnightNexus.colors.grey, italic = true })
	MidnightNexus.highlight(0, "vimLet", { fg = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "vimFBVar", { fg = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "vimHiGroup", { fg = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "vimHiGuiFgBg", { fg = MidnightNexus.colors.blue })
	MidnightNexus.highlight(0, "vimHiGui", { fg = MidnightNexus.colors.blue })
	MidnightNexus.highlight(0, "vimHiKeyList", { fg = MidnightNexus.colors.magenta })
	MidnightNexus.highlight(0, "vimHiGuiRgb", { fg = MidnightNexus.colors.green })
	MidnightNexus.highlight(0, "vimHiAttrib", { fg = MidnightNexus.colors.green })
	MidnightNexus.highlight(0, "vimOptionVarName", { fg = MidnightNexus.colors.green })
	MidnightNexus.highlight(0, "vimOptionVar", { fg = MidnightNexus.colors.green, bold = true })
	MidnightNexus.highlight(0, "vimHiCTerm", { fg = MidnightNexus.colors.blue })
	MidnightNexus.highlight(0, "CursorIM", { fg = MidnightNexus.colors.bg, bg = MidnightNexus.colors.pink })
	MidnightNexus.highlight(0, "ToolbarLine", { bg = MidnightNexus.colors.bg_alt })
	MidnightNexus.highlight(0, "ToolbarButton", { fg = MidnightNexus.colors.fg, bg = MidnightNexus.colors.grey, bold = true })
	MidnightNexus.highlight(0, "StatusLineTerm", { fg = MidnightNexus.colors.fg, bg = MidnightNexus.colors.bg_alt })
	MidnightNexus.highlight(0, "StatusLineTermNC", { fg = MidnightNexus.colors.grey, bg = MidnightNexus.colors.bg })
	MidnightNexus.highlight(0, "SpellBad", { undercurl = true, sp = MidnightNexus.colors.red })
	MidnightNexus.highlight(0, "SpellCap", { undercurl = true, sp = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "SpellRare", { undercurl = true, sp = MidnightNexus.colors.cyan })
	MidnightNexus.highlight(0, "SpellLocal", { undercurl = true, sp = MidnightNexus.colors.green })

	-- Misc
	MidnightNexus.highlight(0, "WinBar", { fg = MidnightNexus.colors.fg, bg = MidnightNexus.colors.bg })
	MidnightNexus.highlight(0, "WinBarNC", { fg = MidnightNexus.colors.grey, bg = MidnightNexus.colors.bg })
	MidnightNexus.highlight(0, "EndOfBuffer", { fg = MidnightNexus.colors.bg })
	MidnightNexus.highlight(0, "Conceal", { fg = MidnightNexus.colors.grey })
	MidnightNexus.highlight(0, "Whitespace", { fg = MidnightNexus.colors.grey })
	MidnightNexus.highlight(0, "NonText", { fg = MidnightNexus.colors.grey })
	MidnightNexus.highlight(0, "SpecialKey", { fg = MidnightNexus.colors.grey })
	MidnightNexus.highlight(0, "QuickFixLine", { bg = MidnightNexus.colors.bg_alt })
	MidnightNexus.highlight(0, "WildMenu", { fg = MidnightNexus.colors.bg, bg = MidnightNexus.colors.blue })
	MidnightNexus.highlight(0, "Cursor", { fg = MidnightNexus.colors.bg, bg = MidnightNexus.colors.fg })
	MidnightNexus.highlight(0, "lCursor", { fg = MidnightNexus.colors.bg, bg = MidnightNexus.colors.fg })
	MidnightNexus.highlight(0, "TermCursor", { fg = MidnightNexus.colors.bg, bg = MidnightNexus.colors.green })

	-- Netrw
	MidnightNexus.highlight(0, "NetrwSize", { fg = MidnightNexus.colors.yellow })
	MidnightNexus.highlight(0, "NetrwConnector", { fg = MidnightNexus.colors.blue, link = "Comment", default = true })
	MidnightNexus.highlight(0, "netrwDir", { fg = MidnightNexus.colors.cyan, bold = true })
	MidnightNexus.highlight(0, "netrwExe", { fg = MidnightNexus.colors.red })
	MidnightNexus.highlight(0, "netrwSymLink", { fg = MidnightNexus.colors.magenta, italic = true })
	MidnightNexus.highlight(0, "netrwClassify", { fg = MidnightNexus.colors.grey })
	vim.api.nvim_exec_autocmds("ColorScheme", {
		modeline = false
	})
end
function MidnightNexus.setup()
	vim.api.nvim_create_user_command("MidnightNexus", function()
		MidnightNexus.color_scheme()
	end, {})
	MidnightNexus.color_scheme()
end
-- @#
-- //
MidnightNexus.setup()
-- //


-- file_skeletons.lua
local Skeletons = {
	ext_map = {
		c = "c",
		h = "h",
		cpp = "cpp",
		cc = "cpp",
		cxx = "cpp",
		hpp = "hpp",
		hh = "hpp",
		hxx = "hpp",
		py = "python",
		css = "css",
		html = "html",
		htm = "html",
		rs = "rust",
		go = "go",
		lua = "lua",
		vim = "vim",
	},
}
function Skeletons.make_header_guard(file_name, fallback_name)
	local base = (file_name ~= "" and vim.fs.basename(file_name)) or fallback_name
	return base:upper():gsub("[^A-Z0-9]", "_")
end
Skeletons.templates = {
	c = {
		cursor_pos = { 7, 1 },
		lines = {
			"#include <stdio.h>",
			"#include <stdlib.h>",
			"",
			"",
			"int main(int argc, char **argv)",
			"{",
			"\t",
			"\treturn (0);",
			"}",
		},
	},
	cpp = {
		cursor_pos = { 5, 1 },
		lines = {
			"#include <iostream>",
			"",
			"int main(int argc, char **argv)",
			"{",
			"\t",
			"\treturn 0;",
			"}",
		},
	},
	h = function(file_name)
		local guard = Skeletons.make_header_guard(file_name, "HEADER_H")
		return {
			cursor_pos = { 4, 0 },
			lines = {
				"#ifndef " .. guard,
				"# define " .. guard,
				"",
				"",
				"#endif",
			},
		}
	end,
	hpp = function(file_name)
		local guard = Skeletons.make_header_guard(file_name, "HEADER_HPP")
		return {
			cursor_pos = { 4, 0 },
			lines = {
				"#ifndef " .. guard,
				"#define " .. guard,
				"",
				"",
				"#endif // " .. guard,
			},
		}
	end,
	rust = {
		cursor_pos = { 2, 1 },
		lines = {
			"fn main() {",
			"\t",
			"}",
		},
	},
	go = {
		cursor_pos = { 6, 1 },
		lines = {
			"package main",
			"",
			'import "fmt"',
			"",
			"func main() {",
			"\t",
			'\t_ = fmt.Sprint("")',
			"}",
		},
	},
	lua = {
		cursor_pos = { 4, 1 },
		lines = {
			"local M = {}",
			"",
			"function M.setup()",
			"\t",
			"end",
			"",
			"return M",
		},
	},
	vim = {
		cursor_pos = { 3, 0 },
		lines = {
			'" Vim script',
			"scriptencoding utf-8",
			"",
			"",
		},
	},
	python = {
		cursor_pos = { 4, 4 },
		lines = {
			"",
			"",
			"def main() -> None:",
			"    raise NotImplementedError()",
			"",
			"",
			'if __name__ == "__main__":',
			"    main()",
		},
	},
	css = {
		cursor_pos = { 2, 12 },
		lines = {
			":root {",
			"\t--primary: ;",
			"\t--secondary: ;",
			"\t--bg-body: ;",
			"\t--text-main: ;",
			"\t--font-body: ;",
			"\t--font-heading: ;",
			"\t--radius: ;",
			"\t--container-width: ;",
			"}",
			"",
			"*, *::before, *::after {",
			"\tbox-sizing: border-box;",
			"}",
			"",
			"* {",
			"\tmargin: 0;",
			"\tpadding: 0;",
			"}",
			"",
			"html {",
			"\t-webkit-text-size-adjust: none;",
			"\ttext-size-adjust: none;",
			"\tscroll-behavior: smooth;",
			"\theight: 100%;",
			"}",
			"",
			"body {",
			"\tmin-height: 100vh;",
			"\tline-height: 1.5;",
			"\t-webkit-font-smoothing: antialiased;",
			"\t-moz-osx-font-smoothing: grayscale;",
			"\ttext-rendering: optimizeSpeed;",
			"}",
			"",
			"img, picture, video, canvas, svg {",
			"\tdisplay: block;",
			"\tmax-width: 100%;",
			"\theight: auto;",
			"}",
			"",
			"input, button, textarea, select {",
			"\tfont: inherit;",
			"}",
			"",
			"ul, ol {",
			"\tlist-style: none;",
			"}",
			"",
			'button, [type="button"], [type="submit"] {',
			"\tcursor: pointer;",
			"}",
			"",
			"@media (prefers-reduced-motion: reduce) {",
			"\t*, *::before, *::after {",
			"\t\tanimation-duration: 0.01ms !important;",
			"\t\tanimation-iteration-count: 1 !important;",
			"\t\ttransition-duration: 0.01ms !important;",
			"\t\tscroll-behavior: auto !important;",
			"\t}",
			"}",
		},
	},
	html = {
		cursor_pos = { 9, 1 },
		lines = {
			"<!DOCTYPE html>",
			'<html lang="en">',
			"<head>",
			'\t<meta charset="UTF-8">',
			'\t<meta name="viewport" content="width=device-width, initial-scale=1.0">',
			"\t<title>Page Title</title>",
			"</head>",
			"<body>",
			"\t",
			"</body>",
			"</html>",
		},
	},
}
function Skeletons.get_template(bufnr, file_name)
	local lower_name = file_name:lower()
	local ext = vim.fn.fnamemodify(lower_name, ":e")
	local mapped_ext = Skeletons.ext_map[ext]
	local key = (mapped_ext == "h" or mapped_ext == "hpp") and mapped_ext or nil
	if not key then
		local ft = vim.bo[bufnr].filetype
		key = (ft and ft ~= "" and Skeletons.templates[ft]) and ft or mapped_ext
	end
	local tpl = key and Skeletons.templates[key] or nil
	if type(tpl) == "function" then
		return tpl(file_name), key
	end
	return tpl, key or vim.bo[bufnr].filetype
end
function Skeletons.is_buffer_empty(bufnr)
	if vim.api.nvim_buf_line_count(bufnr) ~= 1 then
		return false
	end
	local first_line = vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1]
	return first_line == nil or first_line == ""
end
function Skeletons.insert_for_current_buf()
	local bufnr = vim.api.nvim_get_current_buf()
	if not vim.bo[bufnr].modifiable then
		vim.notify("Buffer is not modifiable.", vim.log.levels.ERROR)
		return
	end
	if not Skeletons.is_buffer_empty(bufnr) then
		vim.notify("Buffer is not empty; skipping skeleton.", vim.log.levels.WARN)
		return
	end
	local file_name = vim.api.nvim_buf_get_name(bufnr)
	local tpl, key = Skeletons.get_template(bufnr, file_name)
	if not tpl then
		local display_key = (key and key ~= "") and key or "none"
		vim.notify(("No skeleton defined for '%s'."):format(display_key), vim.log.levels.WARN)
		return
	end
	vim.api.nvim_buf_set_lines(bufnr, 0, 1, false, tpl.lines)
	if tpl.cursor_pos then
		local row, col = tpl.cursor_pos[1], tpl.cursor_pos[2]
		local line = tpl.lines[row] or ""
		if col >= #line then
			vim.api.nvim_win_set_cursor(0, { row, 0 })
			vim.cmd("startinsert!")
		else
			vim.api.nvim_win_set_cursor(0, { row, col })
			vim.cmd("startinsert")
		end
	end
end
-- @#
-- //
vim.keymap.set("n", "<Leader> <Esc>", function() --KEYMAP: Insert file type spesific skeleton
		Skeletons.insert_for_current_buf()
end, Helpers.get_keymap_set_opts("Insert filetype skeleton"))
-- //


-- ft_header.lua
local Header42 = {
	user = "hdyani",
	mail_domain = "marvin@42.fr",
	comments = {
		c = { left = "/*", right = "*/" },
		cpp = { left = "/*", right = "*/" },
		objc = { left = "/*", right = "*/" },
		objcpp = { left = "/*", right = "*/" },
		java = { left = "/*", right = "*/" },
		javascript = { left = "/*", right = "*/" },
		typescript = { left = "/*", right = "*/" },
		css = { left = "/*", right = "*/" },
		scss = { left = "/*", right = "*/" },
		rust = { left = "/*", right = "*/" },
		go = { left = "/*", right = "*/" },
		php = { left = "/*", right = "*/" },
		make = { left = "#",  right = "#"  },
		cmake = { left = "#",  right = "#"  },
		sh = { left = "#",  right = "#"  },
		bash = { left = "#",  right = "#"  },
		zsh = { left = "#",  right = "#"  },
		python = { left = "#",  right = "#"  },
		ruby = { left = "#",  right = "#"  },
		perl = { left = "#",  right = "#"  },
		yaml = { left = "#",  right = "#"  },
		toml = { left = "#",  right = "#"  },
		dockerfile = { left = "#",  right = "#"  },
		lua = { left = "--", right = "--" },
		sql = { left = "--", right = "--" },
		haskell = { left = "--", right = "--" },
		vim = { left = '"',  right = '"'  },
		tex = { left = "%",  right = "%"  },
		lisp = { left = ";;", right = ";;" },
	},
	unpack = table.unpack or unpack,  ---@diagnostic disable-line: deprecated
}
function Header42.get_comment_delims(bufnr, file_name)
	local ft = vim.bo[bufnr].filetype
	local pair = (ft and ft ~= "") and Header42.comments[ft] or nil
	if pair then
		return pair.left, pair.right
	end
	local lower_name = file_name:lower()
	if lower_name == "makefile" or lower_name == "gnumakefile" or lower_name:match("%.mk$") or lower_name == "dockerfile" or lower_name == "cmakelists.txt" then
		return "#", "#"
	end
	local ext = vim.fn.fnamemodify(lower_name, ":e")
	local ext_map = {
		c = "c", h = "c",
		cpp = "cpp", hpp = "cpp", cc = "cpp", hh = "cpp", cxx = "cpp", hxx = "cpp",
		m = "objc", mm = "objcpp",
		py = "python", sh = "sh", bash = "bash", zsh = "zsh",
		lua = "lua", vim = "vim", rs = "rust", go = "go",
		js = "javascript", ts = "typescript", java = "java",
	}
	local mapped_ft = ext_map[ext]
	local mapped_pair = mapped_ft and Header42.comments[mapped_ft] or nil
	if mapped_pair then
		return mapped_pair.left, mapped_pair.right
	end
	return nil, nil
end
function Header42.wrap_line(inner, left, right)
	local left_pad = left .. string.rep(" ", 5 - #left)
	local right_pad = string.rep(" ", 5 - #right) .. right
	return left_pad .. inner .. right_pad
end
function Header42.border_line(left, right)
	local left_pad = left .. " "
	local right_pad = " " .. right
	local stars = string.rep("*", 80 - #left_pad - #right_pad)
	return left_pad .. stars .. right_pad
end
function Header42.get_user()
	if Header42.user and Header42.user ~= "" then
		return Header42.user
	end
	local uv = vim.uv or vim.loop
	if uv and uv.os_get_passwd then
		local ok, passwd = pcall(uv.os_get_passwd)
		if ok and passwd and passwd.username and passwd.username ~= "" then
			return passwd.username
		end
	end
	return os.getenv("USER") or os.getenv("USERNAME") or "marvin"
end
function Header42.format_time(sec)
	return os.date("%Y/%m/%d %H:%M:%S", sec or os.time())
end
function Header42.get_file_times(path, use_now_for_update)
	local now = os.time()
	local created_sec = now
	local updated_sec = now
	if path and path ~= "" then
		local uv = vim.uv or vim.loop
		local stat = uv.fs_stat(path)
		if stat then
			created_sec = (stat.birthtime and stat.birthtime.sec and stat.birthtime.sec > 0)
				and stat.birthtime.sec
				or (stat.ctime and stat.ctime.sec)
				or (stat.mtime and stat.mtime.sec)
				or now
			updated_sec = use_now_for_update
				and now
				or ((stat.mtime and stat.mtime.sec) or now)
		end
	end
	return "Created: " .. Header42.format_time(created_sec) .. " by ", "Updated: " .. Header42.format_time(updated_sec) .. " by "
end
function Header42.pad_username(user_name, base_spaces)
	if #user_name > 9 then
		return user_name:sub(1, 8), string.rep(" ", math.max(1, base_spaces))
	end
	return user_name, string.rep(" ", math.max(1, base_spaces + (9 - #user_name)))
end
function Header42.get_filename_line(file_name, left, right)
	local name = (#file_name > 41) and file_name:sub(1, 40) or file_name
	local spaces = string.rep(" ", 10 + (41 - #name))
	return Header42.wrap_line(name .. spaces .. ":+:      :+:    :+:", left, right)
end
function Header42.get_mail_line(user_name, left, right)
	local domain = Header42.mail_domain or "marvin@42.fr"
	if #domain > 30 then
		domain = domain:sub(1, 30)
	end
	local base_spaces = 19 + (12 - #domain)
	local name, spaces = Header42.pad_username(user_name, base_spaces)
	return Header42.wrap_line("By: " .. name .. " <" .. domain .. ">" .. spaces .. "+#+  +:+       +#+     ", left, right)
end
function Header42.get_created_line(user_name, created_prefix, left, right)
	local name, spaces = Header42.pad_username(user_name, 9)
	return Header42.wrap_line(created_prefix .. name .. spaces .. "#+#    #+#          ", left, right)
end
function Header42.get_updated_line(user_name, updated_prefix, left, right)
	local name, spaces = Header42.pad_username(user_name, 8)
	return Header42.wrap_line(updated_prefix .. name .. spaces .. "###   ########.fr    ", left, right)
end
function Header42.has_header(bufnr)
	if vim.api.nvim_buf_line_count(bufnr) < 11 then
		return false
	end
	local mail_line = vim.fn.getbufline(bufnr, 6)
	local created_line = vim.fn.getbufline(bufnr, 8)
	local updated_line = vim.fn.getbufline(bufnr, 9)
	local m = Header42.unpack(mail_line)
	local c = Header42.unpack(created_line)
	local u = Header42.unpack(updated_line)
	return (m and m:find("By:", 1, true) ~= nil)
		and (c and c:find("Created:", 1, true) ~= nil)
		and (u and u:find("Updated:", 1, true) ~= nil)
end
function Header42.update(bufnr, force)
	bufnr = bufnr or vim.api.nvim_get_current_buf()
	if not force and not vim.bo[bufnr].modified then
		return
	end
	if not Header42.has_header(bufnr) then
		return
	end
	local buf_path = vim.api.nvim_buf_get_name(bufnr)
	if buf_path == "" then
		return
	end
	local uv = vim.uv or vim.loop
	local full_path = uv.fs_realpath(buf_path) or buf_path
	local file_name = vim.fs.basename(full_path)
	local left, right = Header42.get_comment_delims(bufnr, file_name)
	if not left or not right then
		return
	end
	local _, updated_prefix = Header42.get_file_times(full_path, true)
	local user_name = Header42.get_user()
	local filename_line = Header42.get_filename_line(file_name, left, right)
	local updated_line = Header42.get_updated_line(user_name, updated_prefix, left, right)
	vim.api.nvim_buf_set_lines(bufnr, 3, 4, false, { filename_line })
	vim.api.nvim_buf_set_lines(bufnr, 8, 9, false, { updated_line })
end
function Header42.insert_or_update()
	local bufnr = vim.api.nvim_get_current_buf()
	local buf_path = vim.api.nvim_buf_get_name(bufnr)
	if buf_path == "" then
		vim.notify("Buffer has no filename!", vim.log.levels.WARN)
		return
	end
	local uv = vim.uv or vim.loop
	local full_path = uv.fs_realpath(buf_path) or buf_path
	local file_name = vim.fs.basename(full_path)
	local left, right = Header42.get_comment_delims(bufnr, file_name)
	if not left or not right then
		vim.notify("Unsupported filetype for 42 header: " .. file_name, vim.log.levels.WARN)
		return
	end
	if Header42.has_header(bufnr) then
		Header42.update(bufnr, true)
		return
	end
	local created_prefix, updated_prefix = Header42.get_file_times(full_path, true)
	local user_name = Header42.get_user()
	local lines = {
		Header42.border_line(left, right),
		Header42.wrap_line(string.rep(" ", 70), left, right),
		Header42.wrap_line(string.rep(" ", 53) .. ":::      ::::::::", left, right),
		Header42.get_filename_line(file_name, left, right),
		Header42.wrap_line(string.rep(" ", 49) .. "+:+ +:+         +:+  ", left, right),
		Header42.get_mail_line(user_name, left, right),
		Header42.wrap_line(string.rep(" ", 45) .. "+#+#+#+#+#+   +#+        ", left, right),
		Header42.get_created_line(user_name, created_prefix, left, right),
		Header42.get_updated_line(user_name, updated_prefix, left, right),
		Header42.wrap_line(string.rep(" ", 70), left, right),
		Header42.border_line(left, right),
		"",
	}
	vim.api.nvim_buf_set_lines(bufnr, 0, 0, false, lines)
end
function Header42.setup()
	local header42_group = vim.api.nvim_create_augroup("Header42AutoUpdate", { clear = true })
	vim.api.nvim_create_autocmd("BufWritePre", {
		group = header42_group,
		pattern = "*",
		callback = function(args)
			Header42.update(args.buf, false)
		end,
	})
end
-- @#
-- //
Header42.setup()
vim.keymap.set("n", "<Leader><Esc>", function() --KEYMAP: Insert 42 Header
	Header42.insert_or_update()
end, Helpers.get_keymap_set_opts("Insert 42 header"))
-- //


-- file_tree.lua
local FileTree = {
	cr_orig = nil,
	x_orig = nil,
	ns = vim.api.nvim_create_namespace("netrw_connectors"),
	has_inline = vim.fn.has("nvim-0.10") == 1,
	is_win = Helpers.is_windows_host(),
	unpack = table.unpack or unpack,  ---@diagnostic disable-line: deprecated
}

local yanked_paths = {}
local cut_paths = {}
local watchers = {}
local refresh_timer = nil
local is_refreshing = false
local pending_refresh = false
vim.g.netrw_liststyle = 3
vim.g.netrw_banner = 0
vim.g.netrw_keepdir = 0
vim.g.netrw_browse_split = 4
vim.g.netrw_sort_by = "name"
vim.g.netrw_hide = 1
if not vim.g.netrw_list_hide or vim.g.netrw_list_hide == "" then
	vim.g.netrw_list_hide = [[\%(^\|\s\)\.\S\+]]
end
vim.g.netrw_localrmdir = FileTree.is_win and "rmdir /s /q" or "rm -rf"
local function clean_target_path(raw_path)
	if type(raw_path) ~= "string" or raw_path == "" then return nil end
	local norm = Helpers.norm_path(raw_path)
	if not norm or norm == "" then return nil end
	return norm
end
local function path_eq(a, b)
	if not a or not b then return false end
	if FileTree.is_win then
		return a:lower() == b:lower()
	end
	return a == b
end
local function is_same_or_descendant(candidate, ancestor)
	if not candidate or not ancestor then return false end
	if FileTree.is_win then
		candidate = candidate:lower()
		ancestor = ancestor:lower()
	end
	if candidate == ancestor then return true end
	local prefix = ancestor:match("^/+$") and "/" or (ancestor .. "/")
	return candidate:sub(1, #prefix) == prefix
end
local function exit_visual_mode()
	local mode = vim.api.nvim_get_mode().mode
	if mode == "v" or mode == "V" or mode == "\22" then
		pcall(vim.api.nvim_feedkeys, "\x1b", "n", false)
	end
end
local function drain_typeahead()
	for _ = 1, 100 do
		local c = vim.fn.getchar(0)
		if c == 0 or c == "" then break end
	end
end
function FileTree.target_width()
	return math.max(15, math.floor(vim.o.columns * 0.15))
end
function FileTree.lock_width(win)
	win = win or FileTree.is_tree_open()
	if not win or not vim.api.nvim_win_is_valid(win) then return end
	vim.wo[win].winfixwidth = true
	if #vim.api.nvim_tabpage_list_wins(0) > 1 then
		local wanted = FileTree.target_width()
		if vim.api.nvim_win_get_width(win) ~= wanted then
			pcall(vim.api.nvim_win_set_width, win, wanted)
		end
	end
end
local function validate_relative_subpath(rel_path)
	local cleaned = rel_path:gsub("^[/\\]+", ""):gsub("[/\\]+$", "")
	if cleaned == "" then
		return false, "Path cannot consist solely of slashes."
	end
	for seg in cleaned:gmatch("[^/\\]+") do
		local ok, err = Helpers.is_valid_filename(seg)
		if not ok then
			return false, err
		end
	end
	return true
end
function FileTree.is_tree_open()
	for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		local buf = vim.api.nvim_win_get_buf(win)
		if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == "netrw" then
			return win
		end
	end
	return nil
end
function FileTree.turn_off_banner(netrw_win)
	if vim.g.netrw_banner == 0 then return end
	vim.g.netrw_banner = 0
	if not netrw_win or not vim.api.nvim_win_is_valid(netrw_win) then return end
	local buf = vim.api.nvim_win_get_buf(netrw_win)
	if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == "netrw" then
		vim.api.nvim_win_call(netrw_win, function()
			pcall(vim.fn["netrw#Explore"], 0, false, 0, "")
		end)
	end
end
function FileTree.get_root()
	local raw = vim.w.netrw_treetop or vim.b.netrw_curdir
	local cleaned = clean_target_path(raw)
	if cleaned then
		return Helpers.resolve_path(cleaned) or cleaned
	end
	return nil
end
local function close_uv_handle(handle)
	if not handle then return end
	pcall(function()
		if not handle:is_closing() then
			handle:stop()
			handle:close()
		end
	end)
end
local function stop_watchers()
	close_uv_handle(refresh_timer)
	refresh_timer = nil
	for dir, handle in pairs(watchers) do
		close_uv_handle(handle)
		watchers[dir] = nil
	end
end
local function schedule_debounced_refresh(delay_ms)
	delay_ms = delay_ms or 80
	if not refresh_timer then
		refresh_timer = vim.uv.new_timer()
	end
	if not refresh_timer then return end
	pcall(function()
		refresh_timer:stop()
		refresh_timer:start(delay_ms, 0, vim.schedule_wrap(function()
			if FileTree.is_tree_open() then
				FileTree.refresh()
			end
		end))
	end)
end
local function should_skip_watch_dir(dir_path)
	local base = vim.fs.basename(dir_path)
	if not base then return false end
	local lower = FileTree.is_win and base:lower() or base
	return lower == ".git" or lower == "node_modules" or lower == ".cache"
end
local function watch_directory(dir_path)
	local norm = clean_target_path(dir_path)
	if not norm or norm == "" or watchers[norm] or should_skip_watch_dir(norm) then return end
	if not Helpers.is_dir(norm) then return end
	local handle = vim.uv.new_fs_event()
	if not handle then return end
	local ok = pcall(function()
		handle:start(norm, {}, function(err)
			if err then return end
			schedule_debounced_refresh(80)
		end)
	end)
	if ok then
		watchers[norm] = handle
	else
		close_uv_handle(handle)
	end
end
local function collect_watched_dirs(buf)
	local dirs = {}
	local root = FileTree.get_root()
	if root then
		dirs[#dirs + 1] = root
	end
	if buf and vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == "netrw" then
		local line_count = vim.api.nvim_buf_line_count(buf)
		for lnum = 1, line_count do
			local line = table.concat(vim.api.nvim_buf_get_lines(buf, lnum - 1, lnum, false))
			local p = clean_target_path(FileTree.get_fullpath_under_cursor(lnum, false))
			if p and Helpers.is_dir(p) and (line:match("/%s*$") or line:match("/%s+%-+>") or lnum == 1) then
				dirs[#dirs + 1] = p
			end
		end
	end
	return dirs
end
local function sync_watchers(buf)
	local desired = {}
	for _, d in ipairs(collect_watched_dirs(buf)) do
		local norm = clean_target_path(d)
		if norm and not should_skip_watch_dir(norm) then
			desired[norm] = true
		end
	end
	for existing, handle in pairs(watchers) do
		if not desired[existing] then
			close_uv_handle(handle)
			watchers[existing] = nil
		end
	end
	for norm in pairs(desired) do
		watch_directory(norm)
	end
end
local function parse_tree_line(line)
	local depth_str = "| "
	local classify = (vim.g.netrw_classify == nil or vim.g.netrw_classify ~= 0)
	local d = 0
	local rest = line
	while rest:sub(1, #depth_str) == depth_str do
		d = d + 1
		rest = rest:sub(#depth_str + 1)
	end
	rest = rest:gsub("%s*%-+>.*$", "")
	if classify then
		rest = rest:gsub("[/@%*=|]%s*$", "")
	end
	return d, rest
end
local function is_line_expanded(buf, lnum)
	local line_count = vim.api.nvim_buf_line_count(buf)
	if lnum < 1 or lnum >= line_count then
		return false
	end
	local line = table.concat(vim.api.nvim_buf_get_lines(buf, lnum - 1, lnum, false))
	local next_line = table.concat(vim.api.nvim_buf_get_lines(buf, lnum, lnum + 1, false))
	local cur_depth = select(1, parse_tree_line(line))
	local next_depth = select(1, parse_tree_line(next_line))
	return next_depth > cur_depth
end
local function collect_expanded_paths(buf, root)
	local expanded = {}
	if not buf or not vim.api.nvim_buf_is_valid(buf) or not root then
		return expanded
	end
	local line_count = vim.api.nvim_buf_line_count(buf)
	for lnum = 1, line_count - 1 do
		if is_line_expanded(buf, lnum) then
			local full = clean_target_path(FileTree.get_fullpath_under_cursor(lnum, false))
			if full and Helpers.is_dir(full) then
				expanded[#expanded + 1] = full
			end
		end
	end
	return expanded
end
local function cleanup_spurious_empty_wins(tree_win)
	for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		if w ~= tree_win and vim.api.nvim_win_is_valid(w) then
			local b = vim.api.nvim_win_get_buf(w)
			if vim.api.nvim_buf_is_valid(b) then
				local name = vim.api.nvim_buf_get_name(b)
				local ft = vim.bo[b].filetype
				local bt = vim.bo[b].buftype
				local lines = vim.api.nvim_buf_get_lines(b, 0, -1, false)
				local empty_unnamed = (name == "" and ft == "" and bt == "" and #lines == 1 and lines[1] == "")
				if empty_unnamed and #vim.api.nvim_tabpage_list_wins(0) > 1 then
					pcall(vim.api.nvim_win_close, w, true)
				end
			end
		end
	end
end
local function clear_netrw_window_vars(win)
	if not win or not vim.api.nvim_win_is_valid(win) then return end
	for k in pairs(vim.fn.getwinvar(win, "")) do
		if type(k) == "string" and k:match("^netrw_") then
			pcall(vim.api.nvim_win_del_var, win, k)
		end
	end
end
local function wipe_netrw_buffers(keep_buf)
	for _, b in ipairs(vim.api.nvim_list_bufs()) do
		if b ~= keep_buf and vim.api.nvim_buf_is_valid(b) and vim.bo[b].filetype == "netrw" then
			pcall(vim.api.nvim_buf_delete, b, { force = true })
		end
	end
end
local function trigger_toggle_sync(tree_win)
	if not tree_win or not vim.api.nvim_win_is_valid(tree_win) then return end
	local wins_before = {}
	for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		wins_before[w] = true
	end
	vim.api.nvim_win_call(tree_win, function()
		if FileTree.cr_orig and type(FileTree.cr_orig.callback) == "function" then ---@diagnostic disable-line: undefined-field
			pcall(FileTree.cr_orig.callback) ---@diagnostic disable-line: undefined-field
		elseif FileTree.cr_orig and type(FileTree.cr_orig.rhs) == "string" and FileTree.cr_orig.rhs ~= "" then ---@diagnostic disable-line: undefined-field
			local keys = vim.api.nvim_replace_termcodes(FileTree.cr_orig.rhs, true, false, true) ---@diagnostic disable-line: undefined-field
			local cmd = (FileTree.cr_orig.noremap == 1) and "normal! " or "normal " ---@diagnostic disable-line: undefined-field
			pcall(vim.cmd, cmd .. keys)
		else
			local keys = vim.api.nvim_replace_termcodes("<Plug>NetrwLocalBrowseCheck", true, false, true)
			pcall(vim.cmd, "normal " .. keys)
		end
	end)
	for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		if not wins_before[w] and w ~= tree_win and vim.api.nvim_win_is_valid(w) then
			pcall(vim.api.nvim_win_close, w, true)
		end
	end
	cleanup_spurious_empty_wins(tree_win)
	if vim.api.nvim_win_is_valid(tree_win) then
		pcall(vim.api.nvim_set_current_win, tree_win)
	end
end
local function reopen_expanded_dirs(tree_win, buf, target_paths)
	if not target_paths or #target_paths == 0 then return end
	local sorted = {}
	for _, p in ipairs(target_paths) do
		local norm = clean_target_path(p)
		if norm and Helpers.is_dir(norm) then
			sorted[#sorted + 1] = norm
		end
	end
	table.sort(sorted, function(a, b) return #a < #b end)
	for _, target in ipairs(sorted) do
		buf = vim.api.nvim_win_get_buf(tree_win)
		local line_count = vim.api.nvim_buf_line_count(buf)
		for lnum = 2, line_count do
			local full = clean_target_path(FileTree.get_fullpath_under_cursor(lnum, false))
			if full and path_eq(full, target) then
				if not is_line_expanded(buf, lnum) then
					pcall(vim.api.nvim_win_set_cursor, tree_win, { lnum, 0 })
					trigger_toggle_sync(tree_win)
				end
				break
			end
		end
	end
end
function FileTree.refresh(target_dir)
	if is_refreshing then
		pending_refresh = true
		return
	end
	local tree_win = FileTree.is_tree_open()
	if not tree_win then
		local cur_win = vim.api.nvim_get_current_win()
		if cur_win and vim.api.nvim_win_is_valid(cur_win) then
			local cur_buf = vim.api.nvim_win_get_buf(cur_win)
			if vim.api.nvim_buf_is_valid(cur_buf) and vim.bo[cur_buf].filetype == "netrw" then
				tree_win = cur_win
			end
		end
	end
	if not tree_win or not vim.api.nvim_win_is_valid(tree_win) then return end
	is_refreshing = true
	pending_refresh = false
	local ok, err = pcall(function()
		vim.api.nvim_win_call(tree_win, function()
			local buf = vim.api.nvim_win_get_buf(tree_win)
			local raw_root = target_dir or vim.w.netrw_treetop or vim.b.netrw_curdir
			local root = clean_target_path(raw_root)
			if root then
				root = Helpers.resolve_path(root) or root
			end
			if not root or root == "" then return end
			local cursor = vim.api.nvim_win_get_cursor(tree_win)
			local saved_line, saved_col = cursor[1], cursor[2]
			local prev_expanded = collect_expanded_paths(buf, root)
			local orig_fastbrowse = vim.g.netrw_fastbrowse
			vim.g.netrw_fastbrowse = 0
			clear_netrw_window_vars(tree_win)
			wipe_netrw_buffers(buf)
			vim.w.netrw_treetop = root
			vim.b.netrw_curdir = root
			pcall(vim.fn["netrw#Explore"], 0, false, 0, root)
			buf = vim.api.nvim_win_get_buf(tree_win)
			reopen_expanded_dirs(tree_win, buf, prev_expanded)
			vim.g.netrw_fastbrowse = orig_fastbrowse
			cleanup_spurious_empty_wins(tree_win)
			buf = vim.api.nvim_win_get_buf(tree_win)
			local last_line = vim.api.nvim_buf_line_count(buf)
			local target_line = math.max(1, math.min(saved_line, last_line))
			pcall(vim.api.nvim_win_set_cursor, tree_win, { target_line, saved_col })
			sync_watchers(buf)
		end)
	end)
	is_refreshing = false
	if not ok then
		vim.notify("Refresh failed: " .. tostring(err), vim.log.levels.WARN)
	elseif pending_refresh then
		pending_refresh = false
		vim.schedule(function()
			if FileTree.is_tree_open() then
				FileTree.refresh()
			end
		end)
	end
end
function FileTree.toggle_hidden_files()
	if not vim.g.netrw_list_hide or vim.g.netrw_list_hide == "" then
		vim.g.netrw_list_hide = [[\%(^\|\s\)\.\S\+]]
	end
	vim.g.netrw_hide = (vim.g.netrw_hide == 1) and 0 or 1
	FileTree.refresh()
end
function FileTree.get_fullpath_under_cursor(target_lnum, resolve)
	if resolve == nil then resolve = true end
	local base_dir = FileTree.get_root()
	if not base_dir then return nil end
	local depth_str = "| "
	local classify = (vim.g.netrw_classify == nil or vim.g.netrw_classify ~= 0)
	local function depth_and_name(line)
		local d = 0
		local rest = line
		while rest:sub(1, #depth_str) == depth_str do
			d = d + 1
			rest = rest:sub(#depth_str + 1)
		end
		rest = rest:gsub("%s*%-+>.*$", "")
		if classify then
			rest = rest:gsub("[/@%*=|]%s*$", "")
		end
		return d, rest
	end
	local lnum = target_lnum or select(1, FileTree.unpack(vim.api.nvim_win_get_cursor(0)))
	local line_str = table.concat(vim.api.nvim_buf_get_lines(0, lnum - 1, lnum, false))
	local cur_depth, name = depth_and_name(line_str)
	local raw_path
	if name == ".." then
		raw_path = Helpers.join_path(base_dir, "..")
	elseif name == "" or cur_depth == 0 then
		raw_path = base_dir
	else
		local parts = { name }
		local want_depth = cur_depth
		while want_depth > 1 and lnum > 1 do
			lnum = lnum - 1
			local prev_line = table.concat(vim.api.nvim_buf_get_lines(0, lnum - 1, lnum, false))
			local d, n = depth_and_name(prev_line)
			if d < want_depth and d > 0 then
				table.insert(parts, 1, n)
				want_depth = d
			end
		end
		raw_path = Helpers.join_path(base_dir, table.concat(parts, "/"))
	end
	return resolve and clean_target_path(Helpers.resolve_path(raw_path)) or clean_target_path(raw_path)
end
local function is_protected_path(path)
	local root = FileTree.get_root()
	local norm_p = clean_target_path(path)
	if not norm_p or not root then return true end
	local parent = clean_target_path(Helpers.join_path(root, ".."))
	local res_p = clean_target_path(Helpers.resolve_path(norm_p))
	local res_root = clean_target_path(Helpers.resolve_path(root))
	return path_eq(norm_p, root)
		or (parent ~= nil and path_eq(norm_p, parent))
		or (res_p ~= nil and res_root ~= nil and path_eq(res_p, res_root))
end
local function get_visual_paths()
	local start_line = vim.fn.line("v")
	local end_line = vim.fn.line(".")
	if start_line > end_line then start_line, end_line = end_line, start_line end
	local paths = {}
	local seen = {}
	for lnum = start_line, end_line do
		local p = clean_target_path(FileTree.get_fullpath_under_cursor(lnum, false))
		if p and not seen[p] and not is_protected_path(p) then
			seen[p] = true
			paths[#paths + 1] = p
		end
	end
	return paths
end
local function format_shell_cmd(template, target_path)
	local norm = clean_target_path(target_path) or target_path
	local base = vim.fs.basename(norm) or norm
	local quoted_path = vim.fn.shellescape(norm)
	local quoted_base = vim.fn.shellescape(base)
	local cmd = template
	local had_path_placeholder = false
	if Helpers.contains(cmd, "{path}") then
		cmd = Helpers.substitute(cmd, "{path}", quoted_path, "g")
		had_path_placeholder = true
	end
	if Helpers.contains(cmd, "{}") then
		cmd = Helpers.substitute(cmd, "{}", quoted_path, "g")
		had_path_placeholder = true
	end
	if Helpers.contains(cmd, "{name}") then
		cmd = Helpers.substitute(cmd, "{name}", quoted_base, "g")
	end
	if not had_path_placeholder then
		cmd = cmd .. " " .. quoted_path
	end
	return cmd
end
local function build_shell_argv(full_cmd)
	if FileTree.is_win then
		return { "cmd.exe", "/c", full_cmd }
	end
	return { "sh", "-c", full_cmd }
end
local function run_command_on_paths(paths, prompt_text)
	if #paths == 0 then
		vim.notify("No items selected.", vim.log.levels.WARN)
		return
	end
	vim.cmd("echohl Question")
	local cmd_template = vim.fn.input(prompt_text)
	vim.cmd("echohl None")
	if not cmd_template or cmd_template:match("^%s*$") then return end
	local cwd = FileTree.get_root() or vim.uv.cwd()
	local any_failed = false
	for _, p in ipairs(paths) do
		local full_cmd = format_shell_cmd(cmd_template, p)
		local ok_sys, res = pcall(function()
			return vim.system(build_shell_argv(full_cmd), { cwd = cwd }):wait()
		end)
		if not ok_sys or not res then
			any_failed = true
			vim.notify(("Failed to start command on %s: %s"):format(vim.fs.basename(p), tostring(res)), vim.log.levels.WARN)
		else
			if res.stdout and res.stdout ~= "" then
				vim.notify(vim.trim(res.stdout), vim.log.levels.INFO)
			end
			if res.stderr and res.stderr ~= "" then
				vim.notify(vim.trim(res.stderr), vim.log.levels.WARN)
			end
			if res.code ~= 0 then
				any_failed = true
				vim.notify(("Command failed (exit %d) on %s"):format(res.code, vim.fs.basename(p)), vim.log.levels.WARN)
			end
		end
	end
	if not any_failed then
		vim.notify(("Applied command to %d item(s)."):format(#paths), vim.log.levels.INFO)
	end
	FileTree.refresh()
end
function FileTree.run_cmd_under_cursor()
	local path = clean_target_path(FileTree.get_fullpath_under_cursor(nil, false))
	if not path or is_protected_path(path) then
		vim.notify("Cannot run command on tree root or parent directory.", vim.log.levels.WARN)
		return
	end
	if not Helpers.exists(path) then
		vim.notify("Path does not exist: " .. path, vim.log.levels.WARN)
		return
	end
	run_command_on_paths({ path }, ("Command on %s: "):format(vim.fs.basename(path)))
end
function FileTree.run_cmd_selected()
	local paths = get_visual_paths()
	local valid = {}
	for _, p in ipairs(paths) do
		if Helpers.exists(p) then
			valid[#valid + 1] = p
		end
	end
	exit_visual_mode()
	vim.schedule(function()
		drain_typeahead()
		run_command_on_paths(valid, ("Command on %d item(s): "):format(#valid))
	end)
end
local function copy_entry_recursive(src, dst)
	local src_norm = clean_target_path(src)
	local dst_norm = clean_target_path(dst)
	if not src_norm or not dst_norm then
		return false, "Invalid source or destination path."
	end
	if Helpers.exists(dst_norm) then
		return false, "Target already exists: " .. vim.fs.basename(dst_norm)
	end
	if Helpers.is_dir(src_norm) then
		local src_resolved = clean_target_path(Helpers.resolve_path(src_norm)) or src_norm
		local dst_parent_resolved = clean_target_path(Helpers.resolve_path(vim.fs.dirname(dst_norm))) or dst_norm
		if is_same_or_descendant(dst_parent_resolved, src_resolved) then
			return false, "Cannot copy directory into itself: " .. vim.fs.basename(src_norm)
		end
		local ok_dir, dir_err = Helpers.mkdir_p(dst_norm)
		if not ok_dir then
			return false, tostring(dir_err)
		end
		local handle, scan_err = vim.uv.fs_scandir(src_norm)
		if not handle then
			return false, tostring(scan_err)
		end
		while true do
			local name = vim.uv.fs_scandir_next(handle)
			if not name then break end
			local ok_child, child_err = copy_entry_recursive(
				Helpers.join_path(src_norm, name),
				Helpers.join_path(dst_norm, name)
			)
			if not ok_child then
				return false, child_err
			end
		end
		return true
	end
	local parent = clean_target_path(vim.fs.dirname(dst_norm))
	if parent and parent ~= "" and not Helpers.is_dir(parent) then
		local ok_parent, parent_err = Helpers.mkdir_p(parent)
		if not ok_parent then
			return false, tostring(parent_err)
		end
	end
	local ok_copy, copy_err = vim.uv.fs_copyfile(src_norm, dst_norm)
	if not ok_copy then
		return false, tostring(copy_err)
	end
	return true
end
local function filter_nested_paths(paths)
	local result = {}
	for _, p in ipairs(paths) do
		local nested = false
		for _, other in ipairs(paths) do
			if not path_eq(p, other) and is_same_or_descendant(p, other) then
				nested = true
				break
			end
		end
		if not nested then result[#result + 1] = p end
	end
	return result
end
local function move_entry(src, dst)
	local src_norm = clean_target_path(src)
	local dst_norm = clean_target_path(dst)
	if not src_norm or not dst_norm then
		return false, "Invalid source or destination path."
	end
	if Helpers.exists(dst_norm) then
		return false, "Target already exists: " .. vim.fs.basename(dst_norm)
	end
	if Helpers.is_dir(src_norm) then
		local src_resolved = clean_target_path(Helpers.resolve_path(src_norm)) or src_norm
		local dst_parent_resolved = clean_target_path(Helpers.resolve_path(vim.fs.dirname(dst_norm))) or dst_norm
		if is_same_or_descendant(dst_parent_resolved, src_resolved) then
			return false, "Cannot move directory into itself: " .. vim.fs.basename(src_norm)
		end
	end
	local parent = clean_target_path(vim.fs.dirname(dst_norm))
	if parent and parent ~= "" and not Helpers.is_dir(parent) then
		local ok, err = Helpers.mkdir_p(parent)
		if not ok then return false, tostring(err) end
	end
	local ok, rename_err = vim.uv.fs_rename(src_norm, dst_norm)
	if ok then return true end
	local ok_copy, copy_err = copy_entry_recursive(src_norm, dst_norm)
	if not ok_copy then
		return false, ("rename failed (%s), copy failed: %s"):format(tostring(rename_err), tostring(copy_err))
	end
	local ok_rm, rm_err = Helpers.rm_rf(src_norm)
	if not ok_rm then
		return false, "moved but source cleanup failed: " .. tostring(rm_err)
	end
	return true
end
function FileTree.yank_under_cursor()
	local path = clean_target_path(FileTree.get_fullpath_under_cursor(nil, false))
	if not path or is_protected_path(path) then
		vim.notify("Cannot yank tree root or parent directory.", vim.log.levels.WARN)
		return
	end
	if not Helpers.exists(path) then
		vim.notify("Path does not exist: " .. path, vim.log.levels.WARN)
		return
	end
	yanked_paths = { path }
	cut_paths = {}
	vim.notify(("Yanked 1 item: %s"):format(vim.fs.basename(path)), vim.log.levels.INFO)
end
function FileTree.yank_selected()
	local paths = get_visual_paths()
	if #paths == 0 then
		vim.notify("No yankable items selected.", vim.log.levels.WARN)
		return
	end
	local valid = {}
	for _, p in ipairs(paths) do
		if Helpers.exists(p) then
			valid[#valid + 1] = p
		end
	end
	if #valid == 0 then
		vim.notify("No existing items selected.", vim.log.levels.WARN)
		return
	end
	yanked_paths = valid
	cut_paths = {}
	exit_visual_mode()
	vim.notify(("Yanked %d item(s)."):format(#valid), vim.log.levels.INFO)
end
function FileTree.cut_under_cursor()
	local path = clean_target_path(FileTree.get_fullpath_under_cursor(nil, false))
	if not path or is_protected_path(path) then
		vim.notify("Cannot cut tree root or parent directory.", vim.log.levels.WARN)
		return
	end
	if not Helpers.exists(path) then
		vim.notify("Path does not exist: " .. path, vim.log.levels.WARN)
		return
	end
	cut_paths = { path }
	yanked_paths = {}
	vim.notify(("Cut 1 item: %s"):format(vim.fs.basename(path)), vim.log.levels.INFO)
end
function FileTree.cut_selected()
	local paths = get_visual_paths()
	if #paths == 0 then
		vim.notify("No cuttable items selected.", vim.log.levels.WARN)
		return
	end
	local valid = {}
	for _, p in ipairs(paths) do
		if Helpers.exists(p) then
			valid[#valid + 1] = p
		end
	end
	if #valid == 0 then
		vim.notify("No existing items selected.", vim.log.levels.WARN)
		return
	end
	cut_paths = valid
	yanked_paths = {}
	exit_visual_mode()
	vim.notify(("Cut %d item(s)."):format(#valid), vim.log.levels.INFO)
end
function FileTree.paste_under_cursor()
	local is_move = #cut_paths > 0
	local paths = is_move and cut_paths or yanked_paths
	if #paths == 0 then
		vim.notify("Nothing to paste.", vim.log.levels.WARN)
		return
	end
	local dest_dir
	local row = select(1, FileTree.unpack(vim.api.nvim_win_get_cursor(0)))
	if row == 1 then
		dest_dir = FileTree.get_root()
	else
		local target = clean_target_path(FileTree.get_fullpath_under_cursor(nil, false))
		if target and vim.fs.basename(target) == ".." then
			dest_dir = clean_target_path(vim.fs.dirname(Helpers.resolve_path(target)))
		elseif target and Helpers.is_dir(target) then
			dest_dir = target
		elseif target then
			dest_dir = clean_target_path(vim.fs.dirname(target))
		else
			dest_dir = FileTree.get_root()
		end
	end
	if not dest_dir or dest_dir == "" then
		vim.notify("Cannot determine destination directory.", vim.log.levels.WARN)
		return
	end
	local filtered = is_move and filter_nested_paths(paths) or paths
	local pasted, skipped = 0, 0
	for _, src in ipairs(filtered) do
		if Helpers.exists(src) then
			if is_move and path_eq(clean_target_path(vim.fs.dirname(src)), dest_dir) then
				skipped = skipped + 1
			else
				local dst = Helpers.join_path(dest_dir, vim.fs.basename(src))
				local ok, err
				if is_move then
					ok, err = move_entry(src, dst)
				else
					ok, err = copy_entry_recursive(src, dst)
				end
				if ok then
					pasted = pasted + 1
				else
					vim.notify("Paste failed: " .. tostring(err), vim.log.levels.WARN)
				end
			end
		end
	end
	if is_move then
		cut_paths = {}
	end
	if pasted > 0 or skipped > 0 then
		local verb = is_move and "FileTreeoved" or "Copied"
		local msg = ("%s %d item(s)"):format(verb, pasted)
		if skipped > 0 then
			msg = msg .. (" - skipped %d already in place"):format(skipped)
		end
		vim.notify(msg, vim.log.levels.INFO)
		FileTree.refresh()
	end
end
function FileTree.enter_directory_under_cursor()
	local target = clean_target_path(FileTree.get_fullpath_under_cursor())
	if not target or not Helpers.is_dir(target) then return end
	stop_watchers()
	local tree_win = vim.api.nvim_get_current_win()
	vim.api.nvim_win_call(tree_win, function()
		vim.w.netrw_treetop = target
		FileTree.refresh(target)
	end)
	sync_watchers(vim.api.nvim_win_get_buf(tree_win))
end
function FileTree.open_file_tree()
	vim.g.netrw_banner = 0
	vim.g.netrw_liststyle = 3
	vim.g.netrw_winsize = 15
	vim.g.netrw_keepdir = 0
	vim.g.netrw_browse_split = 4
	vim.g.netrw_sort_by = "name"
	local win = FileTree.is_tree_open()
	if win ~= nil then
		vim.api.nvim_set_current_win(win)
		sync_watchers(vim.api.nvim_win_get_buf(win))
		return
	end
	local buf_path = vim.api.nvim_buf_get_name(0)
	local raw_start = (buf_path ~= "" and Helpers.exists(buf_path))
		and (Helpers.is_dir(buf_path) and buf_path or vim.fs.dirname(buf_path))
		or vim.uv.cwd()
		or vim.uv.os_homedir()
		or "."
	local start_dir = clean_target_path(raw_start)
	if start_dir then
		start_dir = Helpers.resolve_path(start_dir) or start_dir
	end
	clear_netrw_window_vars(vim.api.nvim_get_current_win())
	vim.cmd("Lexplore " .. vim.fn.fnameescape(start_dir or "."))
	local opened_win = FileTree.is_tree_open()
	if opened_win then
		cleanup_spurious_empty_wins(opened_win)
		FileTree.lock_width(opened_win)
		sync_watchers(vim.api.nvim_win_get_buf(opened_win))
	end
end
function FileTree.open_under_cursor_split()
	local full_path = clean_target_path(FileTree.get_fullpath_under_cursor())
	local root_norm = FileTree.get_root()
	if not full_path or path_eq(full_path, root_norm) then return end
	if Helpers.is_dir(full_path) then
		trigger_toggle_sync(vim.api.nvim_get_current_win())
		sync_watchers(vim.api.nvim_get_current_buf())
		return
	end
	local netrw_win = vim.api.nvim_get_current_win()
	local right_winnr = vim.fn.winnr("l")
	if right_winnr ~= vim.fn.winnr() then
		local right_winid = vim.fn.win_getid(right_winnr)
		local right_buf = vim.api.nvim_win_get_buf(right_winid)
		if vim.bo[right_buf].buftype == "" then
			vim.api.nvim_set_current_win(right_winid)
			local ok, err = pcall(vim.cmd, "edit " .. vim.fn.fnameescape(full_path))
			if not ok then
				vim.notify("Cannot open file: " .. tostring(err), vim.log.levels.WARN)
			end
			return
		end
	end
	FileTree.turn_off_banner(netrw_win)
	vim.cmd("rightbelow vsplit " .. vim.fn.fnameescape(full_path))
	local proportional_width = math.max(15, math.floor(vim.o.columns * 0.15))
	vim.api.nvim_win_set_width(netrw_win, proportional_width)
end
function FileTree.open_under_cursor_only()
	local full_path = clean_target_path(FileTree.get_fullpath_under_cursor())
	local root_norm = FileTree.get_root()
	if not full_path or path_eq(full_path, root_norm) then return end
	if Helpers.is_dir(full_path) then
		FileTree.enter_directory_under_cursor()
		return
	end
	local ok = pcall(vim.cmd, "silent only")
	if not ok or #vim.api.nvim_tabpage_list_wins(0) > 1 then
		vim.notify("Cannot close other windows (unsaved changes).", vim.log.levels.WARN)
		return
	end
	vim.cmd("edit " .. vim.fn.fnameescape(full_path))
end
function FileTree.open_under_cursor_vsplit()
	local full_path = clean_target_path(FileTree.get_fullpath_under_cursor())
	local root_norm = FileTree.get_root()
	if not full_path or path_eq(full_path, root_norm) then return end
	if Helpers.is_dir(full_path) then
		trigger_toggle_sync(vim.api.nvim_get_current_win())
		sync_watchers(vim.api.nvim_get_current_buf())
		return
	end
	local netrw_win = vim.api.nvim_get_current_win()
	local was_single = (#vim.api.nvim_tabpage_list_wins(0) == 1)
	vim.cmd("silent botright vsplit " .. vim.fn.fnameescape(full_path))
	if was_single and vim.api.nvim_win_is_valid(netrw_win) then
		local proportional_width = math.max(15, math.floor(vim.o.columns * 0.15))
		vim.api.nvim_win_set_width(netrw_win, proportional_width)
	end
end
function FileTree.create_entry()
	vim.cmd("echohl Question")
	local f_name = vim.fn.input("\nInput name (directories must end with / or \\): ", "", "file")
	vim.cmd("echohl None")
	if not f_name or f_name:match("^%s*$") then
		vim.notify("File or directory name must not be empty.", vim.log.levels.WARN)
		return
	end
	local is_dir_req = f_name:match("[/\\]$") ~= nil
	local valid, v_err = validate_relative_subpath(f_name)
	if not valid then
		vim.notify(v_err, vim.log.levels.WARN)
		return
	end
	local directory
	local row = select(1, FileTree.unpack(vim.api.nvim_win_get_cursor(0)))
	if row == 1 then
		directory = FileTree.get_root()
	else
		local target = clean_target_path(FileTree.get_fullpath_under_cursor(nil, false))
		if target and Helpers.is_dir(target) then
			directory = target
		elseif target then
			directory = clean_target_path(vim.fs.dirname(target))
		end
	end
	directory = clean_target_path(directory) or FileTree.get_root()
	if not directory or directory == "" then
		vim.notify("Cannot determine target directory.", vim.log.levels.WARN)
		return
	end
	local clean_rel = f_name:gsub("^[/\\]+", ""):gsub("[/\\]+$", "")
	local full_path = clean_target_path(Helpers.join_path(directory, clean_rel))
	if not full_path or Helpers.exists(full_path) then
		vim.notify("File or directory already exists: " .. clean_rel, vim.log.levels.WARN)
		return
	end
	local ok, err = is_dir_req and Helpers.mkdir_p(full_path) or Helpers.touch(full_path) ---@diagnostic disable-line: unbalanced-assignments
	if not ok then
		vim.notify("Create failed: " .. tostring(err), vim.log.levels.ERROR)
		return
	end
	FileTree.refresh()
end
function FileTree.delete_under_cursor()
	local path = clean_target_path(FileTree.get_fullpath_under_cursor(nil, false))
	if not path or is_protected_path(path) then
		vim.notify("Cannot delete tree root or parent directory.", vim.log.levels.WARN)
		return
	end
	vim.cmd("echohl Question")
	local confirm = vim.fn.input(("Delete %s? (y/n): "):format(vim.fs.basename(path)))
	vim.cmd("echohl None")
	if confirm == "y" then
		if Helpers.exists(path) then
			local ok, err = Helpers.rm_rf(path)
			if not ok then
				vim.notify("Delete failed: " .. tostring(err), vim.log.levels.ERROR)
			end
		end
		FileTree.refresh()
	end
end
function FileTree.delete_selected()
	local paths = get_visual_paths()
	if #paths == 0 then
		vim.notify("No deletable items selected.", vim.log.levels.WARN)
		return
	end
	exit_visual_mode()
	vim.schedule(function()
		drain_typeahead()
		vim.cmd("echohl Question")
		local confirm = vim.fn.input(("Delete %d item(s)? (y/n): "):format(#paths))
		vim.cmd("echohl None")
		if confirm ~= "y" then return end
		for _, p in ipairs(paths) do
			local norm_p = clean_target_path(p)
			if norm_p and Helpers.exists(norm_p) then
				local ok, err = Helpers.rm_rf(norm_p)
				if not ok then
					vim.notify("Delete failed: " .. tostring(err), vim.log.levels.ERROR)
				end
			end
		end
		FileTree.refresh()
	end)
end
function FileTree.rename_entry()
	local old_path = clean_target_path(FileTree.get_fullpath_under_cursor(nil, false))
	if not old_path or is_protected_path(old_path) then
		vim.notify("Cannot rename tree root or parent directory.", vim.log.levels.WARN)
		return
	end
	local old_name = vim.fs.basename(old_path)
	local directory = clean_target_path(vim.fs.dirname(old_path))
	if not directory then
		vim.notify("Cannot determine parent directory.", vim.log.levels.WARN)
		return
	end
	vim.cmd("echohl Question")
	local new_name = vim.fn.input("Rename to: ", old_name, "file")
	vim.cmd("echohl None")
	if not new_name or new_name:match("^%s*$") or new_name == old_name then return end
	local valid, v_err = validate_relative_subpath(new_name)
	if not valid then
		vim.notify(v_err, vim.log.levels.WARN)
		return
	end
	local clean_new = new_name:gsub("^[/\\]+", ""):gsub("[/\\]+$", "")
	local new_path = clean_target_path(Helpers.join_path(directory, clean_new))
	if not new_path then return end
	if Helpers.exists(new_path) then
		vim.notify("Target already exists: " .. clean_new, vim.log.levels.WARN)
		return
	end
	local new_parent = clean_target_path(vim.fs.dirname(new_path))
	if new_parent and new_parent ~= "" and not Helpers.is_dir(new_parent) then
		Helpers.mkdir_p(new_parent)
	end
	local ok, err = vim.uv.fs_rename(old_path, new_path)
	if not ok then
		vim.notify("Rename failed: " .. tostring(err), vim.log.levels.ERROR)
		return
	end
	FileTree.refresh()
end
function FileTree.cd_to_current_file()
	if vim.bo.buftype ~= "" or vim.bo.filetype == "netrw" or vim.fn.win_gettype() ~= "" then return end
	local file_name = vim.api.nvim_buf_get_name(0)
	if file_name == "" or Helpers.is_dir(file_name) or not Helpers.exists(file_name) then return end
	local dir = clean_target_path(Helpers.resolve_path(vim.fs.dirname(file_name)))
	if dir and dir ~= "" and Helpers.is_dir(dir) then
		pcall(vim.api.nvim_set_current_dir, dir)
	end
end
function FileTree.netrw_operations_setup()
	local netrw_maps_augroup = vim.api.nvim_create_augroup("NetrwFileTreeaps", { clear = true })
	vim.api.nvim_create_autocmd("FileType", {
		group = netrw_maps_augroup,
		pattern = "netrw",
		callback = function(ev)
			vim.cmd([[cnoreabbrev <buffer> <expr> w (getcmdtype() ==# ':' && getcmdline() ==# 'w') ? '' : 'w']])
			if not FileTree.cr_orig or vim.tbl_isempty(FileTree.cr_orig) then
				local mapped = vim.fn.maparg("<CR>", "n", false, true)
				if mapped and not vim.tbl_isempty(mapped) then
					FileTree.cr_orig = mapped
				end
			end
			if not FileTree.x_orig or vim.tbl_isempty(FileTree.x_orig) then
				local mapped = vim.fn.maparg("x", "n", false, true)
				if mapped and not vim.tbl_isempty(mapped) then
					FileTree.x_orig = mapped
				end
			end
			vim.opt_local.colorcolumn = "0"
			vim.opt_local.statusline = "%!v:lua.StatusLineRender(2)"
			sync_watchers(ev.buf)
			local opts = { buffer = ev.buf, silent = true }
			local unmap_keys = { "<CR>", "<Space>", "<C-l>", "<C-h>", "<C-k>", "<C-j>", "%", "o", "d", "D", "R", "v", "i", "I", "s", "y", "p", "P", "!", "x" }
			for _, lhs in ipairs(unmap_keys) do
				pcall(vim.keymap.del, "n", lhs, opts)
			end
			pcall(vim.keymap.del, "v", "y", opts)
			pcall(vim.keymap.del, "v", "x", opts)
			pcall(vim.keymap.del, "v", "!", opts)
			vim.keymap.set("n", "s", function()
				local sort_modes = { name = "time", time = "size", size = "exten", exten = "name" }
				local current = vim.b.netrw_sort_by or vim.g.netrw_sort_by or "name"
				local next_mode = sort_modes[current] or "name"
				vim.g.netrw_sort_by = next_mode
				vim.b.netrw_sort_by = next_mode
				FileTree.refresh()
			end, opts)
			vim.keymap.set("n", "<CR>", FileTree.open_under_cursor_split, opts)
			vim.keymap.set("n", "<Leader><CR>", FileTree.open_under_cursor_only, opts)
			vim.keymap.set("n", "<Leader>s<CR>", FileTree.open_under_cursor_vsplit, opts)
			vim.keymap.set("n", "%", FileTree.create_entry, { buffer = ev.buf, silent = true, nowait = true })
			vim.keymap.set("n", "r", FileTree.rename_entry, opts)
			vim.keymap.set("n", "<C-l>", "<C-w>l", opts)
			vim.keymap.set("n", "<C-h>", "<C-w>h", opts)
			vim.keymap.set("n", "<C-k>", "<C-w>k", opts)
			vim.keymap.set("n", "<C-j>", "<C-w>j", opts)
			vim.keymap.set("n", "i", FileTree.toggle_hidden_files, opts)
			vim.keymap.set("n", "d", FileTree.delete_under_cursor, opts)
			vim.keymap.set("v", "d", FileTree.delete_selected, opts)
			vim.keymap.set("n", "y", FileTree.yank_under_cursor, opts)
			vim.keymap.set("v", "y", FileTree.yank_selected, opts)
			vim.keymap.set("n", "x", FileTree.cut_under_cursor, opts)
			vim.keymap.set("v", "x", FileTree.cut_selected, opts)
			vim.keymap.set("n", "p", FileTree.paste_under_cursor, opts)
			vim.keymap.set("n", "!", FileTree.run_cmd_under_cursor, opts)
			vim.keymap.set("v", "!", FileTree.run_cmd_selected, opts)
			vim.keymap.set("n", "<Leader>x", function()
				if FileTree.x_orig and not vim.tbl_isempty(FileTree.x_orig) then
					if type(FileTree.x_orig.callback) == "function" then ---@diagnostic disable-line: undefined-field
						pcall(FileTree.x_orig.callback) ---@diagnostic disable-line: undefined-field
					elseif type(FileTree.x_orig.rhs) == "string" and FileTree.x_orig.rhs ~= "" then ---@diagnostic disable-line: undefined-field
						local keys = vim.api.nvim_replace_termcodes(FileTree.x_orig.rhs, true, false, true) ---@diagnostic disable-line: undefined-field
						local cmd = (FileTree.x_orig.noremap == 1) and "normal! " or "normal " ---@diagnostic disable-line: undefined-field
						pcall(vim.cmd, cmd .. keys)
					end
				else
					pcall(vim.cmd, "silent! call netrw#SpecialOpen()")
				end
			end, { buffer = ev.buf, silent = true, nowait = true })
		end,
	})
	vim.api.nvim_create_autocmd("BufWipeout", {
		group = netrw_maps_augroup,
		pattern = "*",
		callback = function(ev)
			if vim.api.nvim_buf_is_valid(ev.buf) and vim.bo[ev.buf].filetype == "netrw" and not FileTree.is_tree_open() then
				stop_watchers()
			end
		end,
	})
	vim.api.nvim_create_autocmd("VimLeavePre", {
		group = netrw_maps_augroup,
		callback = stop_watchers,
	})
	vim.api.nvim_create_autocmd("FocusGained", {
		group = netrw_maps_augroup,
		callback = function()
			if FileTree.is_tree_open() then
				schedule_debounced_refresh(50)
			end
		end,
	})
	local cd_to_file_augroup = vim.api.nvim_create_augroup("CdToFile", { clear = true })
	vim.api.nvim_create_autocmd("BufEnter", {
		group = cd_to_file_augroup,
		pattern = "*",
		callback = FileTree.cd_to_current_file,
	})
	vim.api.nvim_create_autocmd({ "WinResized", "VimResized" }, {
		group = netrw_maps_augroup,
		callback = function()
			FileTree.lock_width()
		end,
	})
end
local function read_netrw_var(buf, key)
	local bval = vim.b[buf][key]
	if bval ~= nil and bval ~= vim.NIL then
		return bval
	end
	local gval = vim.g[key]
	if gval ~= nil and gval ~= vim.NIL then
		return gval
	end
	return nil
end
local function set_netrw_hl()
end
local function parse_netrw_line(line, depth_str)
	local depth = 0
	local rest = line
	local step = #depth_str
	while step > 0 and rest:sub(1, step) == depth_str do
		depth = depth + 1
		rest = rest:sub(step + 1)
	end
	local name = rest:gsub("^%d+/?%s*", "")
	name = name:gsub("%s*%->.*$", "")
	local classify = vim.g.netrw_classify
	if classify == nil or classify == vim.NIL or classify ~= 0 then
		name = name:gsub("[/@%*=|]+%s*$", "")
	else
		name = name:gsub("/%s*$", "")
	end
	return depth, name
end
local function is_netrw_banner(line)
	return line:match('^"[ =]') ~= nil
end
local function format_size(bytes)
	local n = tonumber(bytes)
	if not n or n < 0 then return "" end
	local units = { "B", "K", "FileTree", "G", "T" }
	local i = 1
	while n >= 1024 and i < #units do
		n = n / 1024
		i = i + 1
	end
	if i == 1 then
		return string.format("%d%s", n, units[i])
	end
	return string.format("%.1f%s", n, units[i])
end
local function format_time(epoch)
	if not epoch or epoch < 0 then return "" end
	local ok, formatted = pcall(os.date, "%Y-%m-%d %H:%FileTree", epoch)
	return (ok and type(formatted) == "string") and formatted or ""
end
local function get_buf_base_dir(buf, is_tree)
	if is_tree then
		for _, win in ipairs(vim.api.nvim_list_wins()) do
			if vim.api.nvim_win_get_buf(win) == buf and vim.w[win] then
				local treetop = vim.w[win].netrw_treetop
				if treetop ~= nil and treetop ~= vim.NIL and treetop ~= "" then
					return treetop
				end
			end
		end
	end
	local curdir = vim.b[buf].netrw_curdir
	if curdir ~= nil and curdir ~= vim.NIL and curdir ~= "" then
		return curdir
	end
	return nil
end
local function ensure_window_conceal(buf)
	for _, win in ipairs(vim.api.nvim_list_wins()) do
		if vim.api.nvim_win_get_buf(win) == buf then
			vim.wo[win].conceallevel = 2
			vim.wo[win].concealcursor = "nvc"
		end
	end
end
function FileTree.render(buf)
	if not vim.api.nvim_buf_is_valid(buf) then return end
	if vim.bo[buf].filetype ~= "netrw" then return end
	vim.api.nvim_buf_clear_namespace(buf, FileTree.ns, 0, -1)
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local count = #lines
	if count == 0 then return end
	local raw_depth = read_netrw_var(buf, "netrw_treedepthstring")
	local depth_str = (type(raw_depth) == "string" and raw_depth ~= "") and raw_depth or "| "
	local depth_step = #depth_str
	local depths = {}
	local names = {}
	local has_tree_lines = false
	for i = 1, count do
		local d, name = parse_netrw_line(lines[i], depth_str)
		depths[i] = d
		names[i] = name
		if d > 0 then has_tree_lines = true end
	end
	local is_last = {}
	local active_depth = {}
	for i = count, 1, -1 do
		local d = depths[i]
		for k, _ in pairs(active_depth) do
			if k > d then
				active_depth[k] = nil
			end
		end
		if d > 0 then
			is_last[i] = not active_depth[d]
			active_depth[d] = true
		end
	end
	local sort_mode = tostring(read_netrw_var(buf, "netrw_sort_by") or "name"):lower()
	local is_size = sort_mode:sub(1, 1) == "s"
	local is_time = sort_mode:sub(1, 1) == "t"
	local liststyle = tonumber(read_netrw_var(buf, "netrw_liststyle")) or 0
	local is_tree = (liststyle == 3) or has_tree_lines
	local base_dir = get_buf_base_dir(buf, is_tree)
	local show_meta = (is_size or is_time)
		and base_dir ~= nil
		and (liststyle == 0 or liststyle == 3)
	local branch_stack = {}
	local dir_stack = {}
	local uv = vim.uv or vim.loop
	local virt_pos = FileTree.has_inline and "inline" or "overlay"
	local conceal_val = FileTree.has_inline and "" or nil
	local leaf_last = FileTree.has_inline and "╰▸ " or "╰─"
	local leaf_mid = FileTree.has_inline and "├▸ " or "├─"
	for i = 1, count do
		local line = lines[i]
		local d = depths[i]
		local name = names[i]
		if d > 0 then
			local prefix_parts = {}
			for k = 1, d - 1 do
				prefix_parts[k] = branch_stack[k] and "│ " or "  "
			end
			prefix_parts[d] = is_last[i] and leaf_last or leaf_mid
			branch_stack[d] = not is_last[i]
			vim.api.nvim_buf_set_extmark(buf, FileTree.ns, i - 1, 0, {
				end_col = math.min(d * depth_step, #line),
				conceal = conceal_val,
				virt_text = { { table.concat(prefix_parts), "NetrwConnector" } },
				virt_text_pos = virt_pos,
				strict = false,
			})
			for k = 1, d - 1 do
				if dir_stack[k] == nil then
					dir_stack[k] = ""
				end
			end
			dir_stack[d] = name
			for k = d + 1, #dir_stack do
				dir_stack[k] = nil
			end
		else
			branch_stack = {}
			dir_stack = {}
		end
		if show_meta and not is_netrw_banner(line) and name ~= "" and name ~= "." and name ~= ".." then
			local full_path = nil
			if d > 0 then
				full_path = Helpers.join_path(base_dir, FileTree.unpack(dir_stack, 1, d))
			elseif is_tree then
				full_path = Helpers.norm_path(base_dir)
			else
				full_path = Helpers.join_path(base_dir, name)
			end
			if full_path and full_path ~= "" then
				local st = Helpers.stat(full_path) or (uv and uv.fs_lstat and uv.fs_lstat(full_path))
				if st then
					local formatted = ""
					if is_size and st.type == "file" then
						formatted = "  " .. format_size(st.size)
					elseif is_time and st.mtime then
						formatted = "  " .. format_time(st.mtime.sec)
					end
					if formatted ~= "" then
						vim.api.nvim_buf_set_extmark(buf, FileTree.ns, i - 1, 0, {
							virt_text = { { formatted, "NetrwSize" } },
							virt_text_pos = "eol",
							strict = false,
						})
					end
				end
			end
		end
	end
end
function FileTree.render_all()
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "netrw" then
			FileTree.render(buf)
		end
	end
end
function FileTree.netrw_syntax_setup()
	local group = vim.api.nvim_create_augroup("NetrwSyntax", { clear = true })
	set_netrw_hl()
	vim.api.nvim_create_autocmd("ColorScheme", {
		group = group,
		pattern = "*",
		callback = set_netrw_hl,
	})
	vim.api.nvim_create_autocmd({ "FileType", "BufWinEnter", "BufEnter", "TextChanged" }, {
		group = group,
		pattern = "*",
		callback = function(args)
			if vim.bo[args.buf].filetype == "netrw" then
				ensure_window_conceal(args.buf)
				FileTree.render(args.buf)
			end
		end,
	})
	vim.api.nvim_create_autocmd({ "FocusGained", "WinResized", "VimResized" }, {
		group = group,
		pattern = "*",
		callback = FileTree.render_all,
	})
end
function FileTree.setup()
	FileTree.netrw_operations_setup()
	FileTree.netrw_syntax_setup()
end
-- @#
-- //
FileTree.setup()
FileTree.debug = true
vim.keymap.set("n", "<Leader>ft", function() --KEYMAP: Open file tree
	FileTree.open_file_tree()
end, Helpers.get_keymap_set_opts("Open file tree"))
-- //


-- terminal.lua
local Terminal = {
	defaults = {
		width = 0.8,
		height = 0.8,
		border = {
			{ "╭", "FloatBorder" },
			{ "─", "FloatBorder" },
			{ "╮", "FloatBorder" },
			{ "│", "FloatBorder" },
			{ "╯", "FloatBorder" },
			{ "─", "FloatBorder" },
			{ "╰", "FloatBorder" },
			{ "│", "FloatBorder" },
		},
		winblend = 0,
		winhighlight = "Normal:Normal,FloatBorder:FloatBorder",
		shell = nil,
		toggle_keymap = "<Leader>ter",
		kill_keymap = "<Leader>q",
		terminal_mappings = true,
		title = "Floating Terminal",
		title_pos = "center",
	},
	config = {},
	registry = {},
	oneshot = {},
	_deferred_ops = {},
	_active_toggle_keymap = nil,
}
local is_list = vim.islist or vim.tbl_islist
function Terminal.sanitize_title(title)
	local raw = (title ~= nil and title ~= "") and tostring(title) or tostring(Terminal.config.title or "Floating Terminal")
	return (raw:gsub("[%z\1-\31\127]+", " "))
end
function Terminal.valid_title_pos()
	local pos = Terminal.config.title_pos
	if pos == "left" or pos == "center" or pos == "right" then
		return pos
	end
	return "center"
end
function Terminal.is_valid_cmd(cmd)
	if type(cmd) == "string" then
		return vim.trim(cmd) ~= ""
	end
	if type(cmd) == "table" and is_list(cmd) and #cmd > 0 then
		for i = 1, #cmd do
			if type(rawget(cmd, i)) ~= "string" then
				return false
			end
		end
		local exe = rawget(cmd, 1)
		return type(exe) == "string" and vim.trim(exe) ~= ""
	end
	return false
end
function Terminal.is_job_alive(job_id)
	if not job_id or job_id <= 0 then
		return false
	end
	local ok, status = pcall(vim.fn.jobwait, { job_id }, 0)
	if not ok or type(status) ~= "table" then
		return false
	end
	return rawget(status, 1) == -1
end
function Terminal.run_when_safe(fn)
	if vim.fn.getcmdwintype() == "" then
		fn()
		return
	end
	Terminal._deferred_ops[#Terminal._deferred_ops + 1] = fn
end
function Terminal.flush_deferred_ops()
	if #Terminal._deferred_ops == 0 or vim.fn.getcmdwintype() ~= "" then
		return
	end
	local ops = Terminal._deferred_ops
	Terminal._deferred_ops = {}
	for _, fn in ipairs(ops) do
		pcall(fn)
	end
end
function Terminal.get_restore_win()
	local cur = vim.api.nvim_get_current_win()
	if vim.api.nvim_win_is_valid(cur) and vim.api.nvim_win_get_config(cur).relative == "" then
		return cur
	end
	for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
		if vim.api.nvim_win_is_valid(w) and vim.api.nvim_win_get_config(w).relative == "" then
			return w
		end
	end
	return cur
end
function Terminal.get_key()
	local cur = vim.api.nvim_get_current_buf()
	if not vim.api.nvim_buf_is_valid(cur) then
		return cur
	end
	if vim.bo[cur].buftype == "terminal" then
		local src = vim.b[cur].source_buf
		if src and vim.api.nvim_buf_is_valid(src) then
			return src
		end
	end
	return cur
end
function Terminal.resolve_cwd(source_buf)
	if source_buf and vim.api.nvim_buf_is_valid(source_buf) then
		local name = vim.api.nvim_buf_get_name(source_buf)
		if name ~= "" and not name:match("^[a-zA-Z][a-zA-Z0-9+.-]*://") then
			local norm = Helpers.norm_path(name)
			if norm ~= "" and norm ~= "." then
				if Helpers.is_dir(norm) then
					return Helpers.resolve_path(vim.fn.fnamemodify(norm, ":p"))
				end
				local dir = Helpers.norm_path(vim.fs.dirname(norm))
				if dir ~= "" and dir ~= "." and Helpers.is_dir(dir) then
					return Helpers.resolve_path(vim.fn.fnamemodify(dir, ":p"))
				end
			end
		end
	end
	local cwd = Helpers.norm_path(vim.uv.cwd() or vim.fn.getcwd())
	if cwd ~= "" and Helpers.is_dir(cwd) then
		return cwd
	end
	return Helpers.norm_path(vim.uv.os_homedir() or vim.fn.expand("~"))
end
function Terminal.resolve_shell()
	local sh = Terminal.config.shell
	if type(sh) == "function" then
		local ok, res = pcall(sh)
		sh = ok and res or nil
	end
	if type(sh) == "string" then
		sh = vim.trim(sh)
	end
	if Terminal.is_valid_cmd(sh) then
		if type(sh) == "table" then
			local copy = vim.deepcopy(sh)
			rawset(copy, 1, vim.trim(rawget(copy, 1)))
			return copy
		end
		return sh
	end
	if Helpers.get_os() == "Windows" then
		for _, ps in ipairs({ "pwsh", "pwsh.exe" }) do
			if vim.fn.executable(ps) == 1 then
				local resolved = vim.fn.exepath(ps)
				return { resolved ~= "" and resolved or ps, "-NoLogo" }
			end
		end
		for _, ps in ipairs({ "powershell", "powershell.exe" }) do
			if vim.fn.executable(ps) == 1 then
				local resolved = vim.fn.exepath(ps)
				return { resolved ~= "" and resolved or ps, "-NoLogo" }
			end
		end
		local comspec = vim.trim(vim.env.COMSPEC or "")
		if comspec ~= "" and vim.fn.executable(comspec) == 1 then
			return comspec
		end
		return "cmd.exe"
	end
	local env_sh = vim.trim(vim.env.SHELL or "")
	if #env_sh >= 2 and ((env_sh:sub(1, 1) == '"' and env_sh:sub(-1) == '"') or (env_sh:sub(1, 1) == "'" and env_sh:sub(-1) == "'")) then
		env_sh = vim.trim(env_sh:sub(2, -2))
	end
	if env_sh ~= "" then
		if env_sh:sub(1, 1) == "~" then
			env_sh = vim.fn.expand(env_sh)
		end
		if vim.fn.executable(env_sh) == 1 and not env_sh:match("[/\\]nologin$") and not env_sh:match("[/\\]false$") then
			local resolved = vim.fn.exepath(env_sh)
			return resolved ~= "" and resolved or env_sh
		end
	end
	for _, candidate in ipairs({ "zsh", "bash", "sh" }) do
		if vim.fn.executable(candidate) == 1 then
			local resolved = vim.fn.exepath(candidate)
			return resolved ~= "" and resolved or candidate
		end
	end
	return "/bin/sh"
end
function Terminal.compute_geometry()
	local columns = math.max(1, vim.o.columns)
	local tab_offset = (vim.o.showtabline == 2 or (vim.o.showtabline == 1 and #vim.api.nvim_list_tabpages() > 1)) and 1 or 0
	local avail_lines = math.max(1, vim.o.lines - vim.o.cmdheight - tab_offset)
	local b = Terminal.config.border
	local pad = 2
	if b == nil or b == "none" or b == "" or (type(b) == "table" and #b == 0) then
		pad = 0
	elseif b == "shadow" then
		pad = 1
	end
	if columns <= pad or avail_lines <= pad then
		b = "none"
		pad = 0
	end
	local w_ratio = tonumber(Terminal.config.width)
	if not w_ratio or w_ratio ~= w_ratio then
		w_ratio = 0.8
	end
	w_ratio = math.min(1.0, math.max(0.05, w_ratio))
	local h_ratio = tonumber(Terminal.config.height)
	if not h_ratio or h_ratio ~= h_ratio then
		h_ratio = 0.8
	end
	h_ratio = math.min(1.0, math.max(0.05, h_ratio))
	local max_w = math.max(1, columns - pad)
	local max_h = math.max(1, avail_lines - pad)
	local width = math.min(max_w, math.max(1, math.floor(columns * w_ratio)))
	local height = math.min(max_h, math.max(1, math.floor(avail_lines * h_ratio)))
	local row = tab_offset + math.max(0, math.floor((avail_lines - height - pad) / 2))
	local col = math.max(0, math.floor((columns - width - pad) / 2))
	return {
		width = width,
		height = height,
		row = row,
		col = col,
		pad = pad,
		border = b,
	}
end
function Terminal.close_window(win, prev_win)
	Terminal.run_when_safe(function()
		local was_focused = win and vim.api.nvim_win_is_valid(win) and vim.api.nvim_get_current_win() == win
		if win and vim.api.nvim_win_is_valid(win) then
			pcall(vim.api.nvim_win_close, win, true)
		end
		if was_focused and prev_win and prev_win ~= win and vim.api.nvim_win_is_valid(prev_win) then
			if vim.api.nvim_win_get_tabpage(prev_win) == vim.api.nvim_get_current_tabpage() then
				pcall(vim.api.nvim_set_current_win, prev_win)
			end
		end
	end)
end
function Terminal.delete_buffer(buf)
	Terminal.run_when_safe(function()
		if buf and vim.api.nvim_buf_is_valid(buf) then
			pcall(vim.api.nvim_buf_delete, buf, { force = true })
		end
	end)
end
function Terminal.spawn_pty(buf, cmd, cwd, on_exit)
	local opts = {
		cwd = cwd,
		on_exit = on_exit,
	}
	if vim.fn.has("nvim-0.11") == 1 then
		opts.term = true
		local ok, job_id = pcall(vim.fn.jobstart, cmd, opts)
		return ok and job_id or -1
	end
	local ok, job_id = pcall(vim.api.nvim_buf_call, buf, function()
		return vim.fn.termopen(cmd, opts)
	end)
	return ok and job_id or -1
end
function Terminal.create_floating_window(buf, custom_title)
	local geom = Terminal.compute_geometry()
	local clean_title = Terminal.sanitize_title(custom_title)
	if vim.api.nvim_buf_is_valid(buf) then
		vim.b[buf]._term_custom_title = custom_title and clean_title or nil
	end
	local win_opts = {
		relative = "editor",
		row = geom.row,
		col = geom.col,
		width = geom.width,
		height = geom.height,
		style = "minimal",
		border = geom.border,
	}
	if geom.pad > 0 and geom.border ~= "shadow" and geom.width >= 4 then
		win_opts.title = clean_title
		win_opts.title_pos = Terminal.valid_title_pos()
	end
	local ok, win = pcall(vim.api.nvim_open_win, buf, true, win_opts)
	if not ok or not win or not vim.api.nvim_win_is_valid(win) then
		ok, win = pcall(vim.api.nvim_open_win, buf, true, {
			relative = "editor",
			row = geom.row,
			col = geom.col,
			width = geom.width,
			height = geom.height,
			style = "minimal",
			border = geom.pad > 0 and "single" or "none",
		})
	end
	if not ok or not win or not vim.api.nvim_win_is_valid(win) then
		ok, win = pcall(vim.api.nvim_open_win, buf, true, {
			relative = "editor",
			row = 0,
			col = 0,
			width = 1,
			height = 1,
			style = "minimal",
			border = "none",
		})
		if not ok or not win or not vim.api.nvim_win_is_valid(win) then
			return nil
		end
	end
	vim.wo[win].winblend = math.min(100, math.max(0, tonumber(Terminal.config.winblend) or 0))
	vim.wo[win].cursorline = true
	vim.wo[win].number = false
	vim.wo[win].relativenumber = false
	vim.wo[win].signcolumn = "no"
	vim.wo[win].foldcolumn = "0"
	vim.wo[win].winhighlight = Terminal.config.winhighlight
	return win
end
function Terminal.bind_buffer_keymaps(buf, persistent)
	if not vim.api.nvim_buf_is_valid(buf) then
		return
	end
	local prev = vim.b[buf]._term_keys
	if prev then
		if prev.toggle then
			pcall(vim.keymap.del, "t", prev.toggle, { buffer = buf })
			pcall(vim.keymap.del, "n", prev.toggle, { buffer = buf })
		end
		if prev.kill then
			pcall(vim.keymap.del, "t", prev.kill, { buffer = buf })
			pcall(vim.keymap.del, "n", prev.kill, { buffer = buf })
		end
		if prev.esc then
			pcall(vim.keymap.del, "t", "<Esc>", { buffer = buf })
		end
		if prev.quit then
			pcall(vim.keymap.del, "n", "q", { buffer = buf })
		end
		vim.b[buf]._term_keys = nil
	end
	if not Terminal.config.terminal_mappings then
		return
	end
	local opts = { buffer = buf, noremap = true, silent = true }
	vim.keymap.set("t", "<Esc>", "<C-\\><C-n>", opts)
	if persistent then
		local tk = Terminal.config.toggle_keymap
		local kk = Terminal.config.kill_keymap
		local mapped_toggle = nil
		local mapped_kill = nil
		if type(tk) == "string" and tk ~= "" then
			vim.keymap.set({ "t", "n" }, tk, function()
				Terminal.toggle()
			end, opts)
			mapped_toggle = tk
		end
		if type(kk) == "string" and kk ~= "" then
			vim.keymap.set({ "t", "n" }, kk, function()
				Terminal.kill()
			end, opts)
			mapped_kill = kk
		end
		vim.b[buf]._term_keys = {
			esc = true,
			toggle = mapped_toggle,
			kill = mapped_kill,
		}
	else
		vim.keymap.set("n", "q", function()
			for w, item in pairs(Terminal.oneshot) do
				if item.buf == buf then
					Terminal.cleanup_oneshot(w, false, false)
					return
				end
			end
			Terminal.delete_buffer(buf)
		end, opts)
		vim.b[buf]._term_keys = { esc = true, quit = true }
	end
end
function Terminal.cleanup_oneshot(win, defer_buf_delete, skip_ui)
	local item = Terminal.oneshot[win]
	if not item then
		return
	end
	Terminal.oneshot[win] = nil
	if not item.exited and item.job_id and item.job_id > 0 then
		pcall(vim.fn.jobstop, item.job_id)
	end
	if skip_ui then
		return
	end
	if defer_buf_delete then
		vim.schedule(function()
			Terminal.close_window(win, item.prev_win)
			Terminal.delete_buffer(item.buf)
		end)
	else
		Terminal.close_window(win, item.prev_win)
		Terminal.delete_buffer(item.buf)
	end
end
function Terminal.close_all_floats()
	for _, w in ipairs(vim.tbl_keys(Terminal.oneshot)) do
		Terminal.cleanup_oneshot(w, false, false)
	end
	local cur_tab = vim.api.nvim_get_current_tabpage()
	for _, e in pairs(Terminal.registry) do
		if e.win and vim.api.nvim_win_is_valid(e.win) then
			local w = e.win
			local win_tab = vim.api.nvim_win_get_tabpage(w)
			local restore = e.prev_win
			Terminal.close_window(w, win_tab == cur_tab and restore or nil)
			if not vim.api.nvim_win_is_valid(w) then
				e.win = nil
				e.prev_win = nil
			end
		end
	end
end
function Terminal.toggle(cmd, close_on_exit)
	if vim.fn.getcmdwintype() ~= "" then
		vim.notify("Cannot toggle terminal from command-line window", vim.log.levels.WARN)
		return
	end
	if cmd ~= nil then
		if not Terminal.is_valid_cmd(cmd) then
			vim.notify("Terminal command must be a non-empty string or list of strings", vim.log.levels.WARN)
			return
		end
		local key = Terminal.get_key()
		Terminal.close_all_floats()
		local prev_win = Terminal.get_restore_win()
		local cwd = Terminal.resolve_cwd(key)
		local buf = vim.api.nvim_create_buf(false, true)
		vim.bo[buf].buflisted = false
		vim.b[buf].source_buf = key
		local raw_title = type(cmd) == "table" and vim.trim(table.concat(cmd, " ")) or vim.trim(cmd)
		local title = Terminal.sanitize_title(raw_title)
		local win = Terminal.create_floating_window(buf, title)
		if not win then
			Terminal.delete_buffer(buf)
			vim.notify("Failed to open terminal window", vim.log.levels.ERROR)
			return
		end
		local job_id = Terminal.spawn_pty(buf, cmd, cwd, function(_, exit_code)
			vim.schedule(function()
				local item = Terminal.oneshot[win]
				if not item or item.buf ~= buf then
					return
				end
				item.exited = true
				if close_on_exit then
					Terminal.cleanup_oneshot(win, false, false)
					return
				end
				if win and vim.api.nvim_win_is_valid(win) then
					local done_title = Terminal.sanitize_title(string.format("[%d] %s", exit_code or 0, title))
					if vim.api.nvim_buf_is_valid(buf) then
						vim.b[buf]._term_custom_title = done_title
					end
					Terminal.run_when_safe(function()
						local cur = Terminal.oneshot[win]
						if not cur or cur.buf ~= buf or not vim.api.nvim_win_is_valid(win) then
							return
						end
						local geom = Terminal.compute_geometry()
						if geom.pad > 0 and geom.border ~= "shadow" and geom.width >= 4 then
							pcall(vim.api.nvim_win_set_config, win, {
								border = geom.border,
								title = done_title,
								title_pos = Terminal.valid_title_pos(),
							})
						end
					end)
					if vim.api.nvim_get_current_win() == win then
						pcall(vim.cmd, "stopinsert")
					end
				end
			end)
		end)
		if job_id <= 0 then
			Terminal.close_window(win, prev_win)
			Terminal.delete_buffer(buf)
			vim.notify("Failed to run command: " .. title, vim.log.levels.ERROR)
			return
		end
		Terminal.oneshot[win] = { buf = buf, job_id = job_id, prev_win = prev_win, exited = false }
		Terminal.bind_buffer_keymaps(buf, false)
		pcall(vim.cmd, "startinsert")
		return
	end
	local key = Terminal.get_key()
	local entry = Terminal.registry[key]
	local cur_tab = vim.api.nvim_get_current_tabpage()
	if entry and entry.win and vim.api.nvim_win_is_valid(entry.win) then
		local w = entry.win
		local win_tab = vim.api.nvim_win_get_tabpage(w)
		local restore = entry.prev_win
		Terminal.close_window(w, win_tab == cur_tab and restore or nil)
		if not vim.api.nvim_win_is_valid(w) then
			entry.win = nil
			entry.prev_win = nil
		end
		if win_tab == cur_tab then
			return
		end
	end
	Terminal.close_all_floats()
	local prev_win = Terminal.get_restore_win()
	if entry
		and entry.buf
		and vim.api.nvim_buf_is_valid(entry.buf)
		and vim.api.nvim_buf_is_loaded(entry.buf)
		and Terminal.is_job_alive(entry.job_id)
	then
		local existing_win = vim.fn.bufwinid(entry.buf)
		if existing_win ~= -1 and vim.api.nvim_win_is_valid(existing_win) then
			if vim.api.nvim_win_get_config(existing_win).relative ~= "" then
				entry.prev_win = (prev_win ~= existing_win) and prev_win or nil
				entry.win = existing_win
			else
				entry.prev_win = nil
				entry.win = nil
			end
			pcall(vim.api.nvim_set_current_win, existing_win)
			pcall(vim.cmd, "startinsert")
			return
		end
		local win = Terminal.create_floating_window(entry.buf, vim.b[entry.buf]._term_custom_title)
		if not win then
			vim.notify("Failed to open terminal window", vim.log.levels.ERROR)
			return
		end
		entry.prev_win = (prev_win ~= win) and prev_win or nil
		entry.win = win
		pcall(vim.cmd, "startinsert")
		return
	end
	if entry then
		Terminal.kill_by_key(key, false, false)
	end
	local cwd = Terminal.resolve_cwd(key)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].buflisted = false
	vim.b[buf].source_buf = key
	local win = Terminal.create_floating_window(buf)
	if not win then
		Terminal.delete_buffer(buf)
		vim.notify("Failed to open terminal window", vim.log.levels.ERROR)
		return
	end
	local job_id = Terminal.spawn_pty(buf, Terminal.resolve_shell(), cwd, function()
		vim.schedule(function()
			local current = Terminal.registry[key]
			local restore = nil
			local open_win = nil
			if current and current.buf == buf then
				restore = current.prev_win
				open_win = current.win
				Terminal.registry[key] = nil
			end
			Terminal.close_window(open_win, restore)
			Terminal.delete_buffer(buf)
		end)
	end)
	if job_id <= 0 then
		Terminal.close_window(win, prev_win)
		Terminal.delete_buffer(buf)
		vim.notify("Failed to start terminal shell", vim.log.levels.ERROR)
		return
	end
	Terminal.bind_buffer_keymaps(buf, true)
	Terminal.registry[key] = {
		buf = buf,
		win = win,
		prev_win = (prev_win ~= win) and prev_win or nil,
		job_id = job_id,
	}
	pcall(vim.cmd, "startinsert")
end
function Terminal.kill_by_key(key, defer_teardown, skip_ui)
	local entry = Terminal.registry[key]
	if not entry then
		return
	end
	Terminal.registry[key] = nil
	if entry.job_id and entry.job_id > 0 then
		pcall(vim.fn.jobstop, entry.job_id)
	end
	if skip_ui then
		return
	end
	if defer_teardown then
		vim.schedule(function()
			Terminal.close_window(entry.win, entry.prev_win)
			Terminal.delete_buffer(entry.buf)
		end)
	else
		Terminal.close_window(entry.win, entry.prev_win)
		Terminal.delete_buffer(entry.buf)
	end
end
function Terminal.kill()
	local cur_win = vim.api.nvim_get_current_win()
	if Terminal.oneshot[cur_win] then
		Terminal.cleanup_oneshot(cur_win, false, false)
		return
	end
	Terminal.kill_by_key(Terminal.get_key(), false, false)
end
function Terminal.reposition_open_windows()
	Terminal.run_when_safe(function()
		local geom = Terminal.compute_geometry()
		local blend = math.min(100, math.max(0, tonumber(Terminal.config.winblend) or 0))
		local function apply_resize(win, buf)
			if not (win and vim.api.nvim_win_is_valid(win)) then
				return
			end
			local cfg = {
				relative = "editor",
				row = geom.row,
				col = geom.col,
				width = geom.width,
				height = geom.height,
				border = geom.border,
			}
			if geom.pad > 0 and geom.border ~= "shadow" then
				if geom.width >= 4 and buf and vim.api.nvim_buf_is_valid(buf) then
					cfg.title = vim.b[buf]._term_custom_title or Terminal.sanitize_title(nil)
					cfg.title_pos = Terminal.valid_title_pos()
				else
					cfg.title = ""
				end
			end
			pcall(vim.api.nvim_win_set_config, win, cfg)
			vim.wo[win].winblend = blend
			vim.wo[win].winhighlight = Terminal.config.winhighlight
		end
		for _, e in pairs(Terminal.registry) do
			apply_resize(e.win, e.buf)
		end
		for w, item in pairs(Terminal.oneshot) do
			apply_resize(w, item.buf)
		end
	end)
end
function Terminal.setup(opts)
	Terminal.config = vim.tbl_deep_extend("force", {}, Terminal.defaults, opts or {})
	if opts and opts.border ~= nil then
		Terminal.config.border = vim.deepcopy(opts.border)
	end
	local augroup = vim.api.nvim_create_augroup("TermOps", { clear = true })
	vim.api.nvim_create_autocmd("CmdwinLeave", {
		group = augroup,
		pattern = "*",
		callback = function()
			vim.schedule(Terminal.flush_deferred_ops)
		end,
	})
	vim.api.nvim_create_autocmd("WinEnter", {
		group = augroup,
		pattern = "*",
		callback = function()
			if next(Terminal.oneshot) == nil then
				return
			end
			local cur_win = vim.api.nvim_get_current_win()
			local item = Terminal.oneshot[cur_win]
			if item and item.exited then
				pcall(vim.cmd, "stopinsert")
			end
		end,
	})
	vim.api.nvim_create_autocmd("WinClosed", {
		group = augroup,
		pattern = "*",
		callback = function(ev)
			local closed_win = tonumber(ev.match)
			if not closed_win then
				return
			end
			if Terminal.oneshot[closed_win] then
				Terminal.cleanup_oneshot(closed_win, true, false)
			end
			for _, e in pairs(Terminal.registry) do
				if e.win == closed_win then
					e.win = nil
				end
				if e.prev_win == closed_win then
					e.prev_win = nil
				end
			end
		end,
	})
	vim.api.nvim_create_autocmd("VimResized", {
		group = augroup,
		pattern = "*",
		callback = function()
			Terminal.reposition_open_windows()
		end,
	})
	vim.api.nvim_create_autocmd("BufWipeout", {
		group = augroup,
		pattern = "*",
		callback = function(ev)
			if Terminal.registry[ev.buf] then
				Terminal.kill_by_key(ev.buf, true, false)
			end
			local stale_keys = {}
			for k, e in pairs(Terminal.registry) do
				if e.buf == ev.buf then
					stale_keys[#stale_keys + 1] = k
				end
			end
			for _, k in ipairs(stale_keys) do
				Terminal.kill_by_key(k, true, false)
			end
			local stale_wins = {}
			for w, item in pairs(Terminal.oneshot) do
				if item.buf == ev.buf then
					stale_wins[#stale_wins + 1] = w
				end
			end
			for _, w in ipairs(stale_wins) do
				Terminal.cleanup_oneshot(w, true, false)
			end
		end,
	})
	vim.api.nvim_create_autocmd("VimLeavePre", {
		group = augroup,
		pattern = "*",
		callback = function()
			Terminal._deferred_ops = {}
			for _, k in ipairs(vim.tbl_keys(Terminal.registry)) do
				Terminal.kill_by_key(k, false, true)
			end
			for _, w in ipairs(vim.tbl_keys(Terminal.oneshot)) do
				Terminal.cleanup_oneshot(w, false, true)
			end
		end,
	})
	if Terminal._active_toggle_keymap and Terminal._active_toggle_keymap ~= Terminal.config.toggle_keymap then
		pcall(vim.keymap.del, "n", Terminal._active_toggle_keymap)
	end
	Terminal._active_toggle_keymap = nil
	if type(Terminal.config.toggle_keymap) == "string" and Terminal.config.toggle_keymap ~= "" then
		Terminal._active_toggle_keymap = Terminal.config.toggle_keymap
		vim.keymap.set("n", Terminal.config.toggle_keymap, function()
			Terminal.toggle(nil)
		end, { noremap = true, silent = true, desc = "Toggle floating terminal" })
	end
	for _, e in pairs(Terminal.registry) do
		if e.buf and vim.api.nvim_buf_is_valid(e.buf) then
			Terminal.bind_buffer_keymaps(e.buf, true)
		end
	end
	for _, item in pairs(Terminal.oneshot) do
		if item.buf and vim.api.nvim_buf_is_valid(item.buf) then
			Terminal.bind_buffer_keymaps(item.buf, false)
		end
	end
	Terminal.reposition_open_windows()
end
-- @#
-- //
Terminal.setup()
vim.keymap.set("n", "<Leader>man", function() --KEYMAP: Open terminal with manpage for word under cursor
	local cword = vim.fn.expand('<cword>')
	if cword == "" then return end
	vim.fn.jobstart("man -w "..cword, {
		on_exit = function(_, exit_code)
			if exit_code == 0 then
				vim.schedule(function()
					Terminal.toggle("man " .. cword)
				end)
			else
				vim.schedule(function()
					vim.api.nvim_echo({{ "No manual entry for " .. cword, "ErrorMsg" }}, true, {}) ---@diagnostic disable-line: redundant-parameter
				end)
			end
		end
	})
end, Helpers.get_keymap_set_opts("Open terminal with manpage for word under cursor", { noremap = true }))
vim.keymap.set("n", "<Leader>help", function() --KEYMAP: Open terminal with pydocs for word under cursor
	local cword = vim.fn.expand('<cword>')
	if cword == "" then return end
	local check_cmd = string.format("python3 -c \"import pydoc; pydoc.render_doc('%s')\"", cword)
	vim.fn.jobstart(check_cmd, {
		on_exit = function(_, exit_code)
			if exit_code == 0 then
				vim.schedule(function()
					Terminal.toggle("python3 -c \"help(" .. cword .. ")\"")
				end)
			else
				vim.schedule(function()
					vim.api.nvim_echo({{ "No Python help found for " .. cword, "ErrorMsg" }}, true, {}) ---@diagnostic disable-line: redundant-parameter
				end)
			end
		end
	})
end, Helpers.get_keymap_set_opts("Open terminal with pydocs for word under cursor", { noremap = true }))
-- //


-- ctags.lua
local Ctags = {
	hooks = { fetch = nil, allow_loopback_http = false },
}

local NIGHTLY_REPO = "universal-ctags/ctags-nightly-build"
local WIN32_REPO = "universal-ctags/ctags-win32"
local CTAGS_UNIX_ARCH_SLUGS = {
	x86_64 = { x86_64 = true, amd64 = true },
	arm64 = { arm64 = true, aarch64 = true },
	ppc64le = { ppc64le = true },
	riscv64 = { riscv64 = true },
}
function Ctags.asset_ranker(p)
	if p.is_win then
		local win_arch = (p.arch == "x86") and "x86" or "x64"
		local arch_suffix = "-" .. win_arch
		return { WIN32_REPO, NIGHTLY_REPO }, function(name)
			if type(name) ~= "string" then
				return nil
			end
			local base = name:match("^(.+)%.zip$")
			if not base then
				return nil
			end
			base = base:gsub("%.release$", "")
			local lower = base:lower()
			if lower:find("debug", 1, true) or lower:find("clang", 1, true) then
				return nil
			end
			if not lower:match("^u?ctags") then
				return nil
			end
			if base:sub(-#arch_suffix) ~= arch_suffix then
				return nil
			end
			return 1
		end
	end
	local os_slugs
	if p.is_linux then
		os_slugs = { linux = true }
	elseif p.is_mac then
		os_slugs = { macos = true, darwin = true }
	elseif p.is_bsd then
		os_slugs = { [p.bsd or "freebsd"] = true }
	end
	local arch_slugs = CTAGS_UNIX_ARCH_SLUGS[p.arch or ""]
	if not os_slugs or not arch_slugs then
		return nil, string.format("Unsupported platform for ctags bootstrap: %s (%s)", tostring(p.os), tostring(p.arch or p.raw_arch))
	end
	return { NIGHTLY_REPO }, function(name)
		if type(name) ~= "string" then
			return nil
		end
		local base, comp = name:match("^(.+)%.tar%.([xg]z)$")
		if not base then
			return nil
		end
		base = base:gsub("%.release$", "")
		if base:find("debug", 1, true) or base:find("%.pkg$") then
			return nil
		end
		local rest = base:match("^uctags%-%d[%w%.]*%-(.+)$")
		if not rest then
			return nil
		end
		local parts = {}
		for part in rest:gmatch("[^%-]+") do
			parts[#parts + 1] = part
		end
		local os_part, arch_part
		if #parts == 2 then
			os_part, arch_part = parts[1], parts[2]
		elseif #parts == 3 and parts[2]:match("^%d[%d%.]*$") then
			os_part, arch_part = parts[1], parts[3]
		else
			return nil
		end
		if not os_slugs[os_part] or not arch_slugs[arch_part] then
			return nil
		end
		return comp == "gz" and 1 or 2
	end
end
local universal_cache = {}
function Ctags.reset_cache()
	universal_cache = {}
end
function Ctags.is_universal_ctags(path)
	if universal_cache[path] ~= nil then
		return universal_cache[path]
	end
	local ok, res = pcall(function()
		return vim.system({ path, "--version" }, { text = true, timeout = 5000 }):wait(6000)
	end)
	local is_uc = ok and res ~= nil and res.code == 0
		and Helpers.contains((res.stdout or "") .. (res.stderr or ""), "Universal Ctags")
	universal_cache[path] = is_uc and true or false
	return universal_cache[path]
end
local function ctags_names()
	return Helpers.is_windows_host() and { "ctags.exe", "uctags.exe" } or { "ctags", "uctags", "universal-ctags" }
end
local function managed_ctags_path()
	return Helpers.join_path(Helpers.get_bin_dir(), Helpers.is_windows_host() and "ctags.exe" or "ctags")
end
local function find_system_ctags()
	local managed = managed_ctags_path()
	if Helpers.is_executable_file(managed) and Ctags.is_universal_ctags(managed) then
		return managed
	end
	local seen = {}
	local function consider(path)
		local norm = Helpers.norm_path(path)
		if seen[norm] then
			return nil
		end
		seen[norm] = true
		if Helpers.is_executable_file(norm) and Ctags.is_universal_ctags(norm) then
			return norm
		end
	end
	for _, bin_name in ipairs(ctags_names()) do
		local exepath = vim.fn.exepath(bin_name)
		if exepath ~= "" then
			local ok = consider(exepath)
			if ok then
				return ok
			end
		end
	end
	local sep = Helpers.path_sep()
	for _, dir in ipairs(Helpers.split(vim.env.PATH or "", sep)) do
		if dir ~= "" then
			for _, bin_name in ipairs(ctags_names()) do
				local ok = consider(Helpers.join_path(dir, bin_name))
				if ok then
					return ok
				end
			end
		end
	end
	return nil
end
local function resolve_ctags_sync()
	return find_system_ctags()
end
Ctags.resolve_ctags_sync = resolve_ctags_sync
local bootstrap_in_progress = false
local bootstrap_waiters = {}
function Ctags._reset_state()
	bootstrap_in_progress = false
	bootstrap_waiters = {}
end
function Ctags.bootstrap_ctags(on_complete)
	local finish_cb = type(on_complete) == "function" and on_complete or function() end
	local finished = false
	local function finish(result)
		if finished then
			return result
		end
		finished = true
		bootstrap_in_progress = false
		local waiters = bootstrap_waiters
		bootstrap_waiters = {}
		pcall(finish_cb, result)
		for _, cb in ipairs(waiters) do
			pcall(cb, result)
		end
		return result
	end
	if bootstrap_in_progress then
		vim.notify("Ctags bootstrap is already in progress.", vim.log.levels.WARN)
		bootstrap_waiters[#bootstrap_waiters + 1] = finish_cb
		return "running"
	end
	bootstrap_in_progress = true
	local DOWNLOAD_TIMEOUT_MS = 5 * 60 * 1000
	local EXTRACT_TIMEOUT_MS = 2 * 60 * 1000
	local MIN_ARCHIVE_BYTES = 100 * 1024
	local p = Helpers.get_platform()
	local repos, rank_asset = Ctags.asset_ranker(p)
	if not repos then
		vim.notify(tostring(rank_asset) .. "\n" .. Helpers.manual_install_guide("ctags", p), vim.log.levels.ERROR)
		finish(nil)
		return nil
	end
	local bin_name = "ctags" .. p.exe
	local bin_dir = Helpers.get_bin_dir()
	local stage_dir = Helpers.join_path(bin_dir, "_ctags_stage")
	local final_bin = Helpers.join_path(bin_dir, bin_name)
	local new_bin = Helpers.join_path(bin_dir, "ctags.new" .. p.exe)
	local old_bin = Helpers.join_path(bin_dir, "ctags.old" .. p.exe)
	Helpers.with_job_progress("Bootstrapping Universal Ctags", function(done)
		local function fail(msg)
			if finished then
				return
			end
			pcall(Helpers.rm_rf, stage_dir)
			pcall(vim.uv.fs_unlink, new_bin)
			pcall(done, tostring(msg) .. "\n" .. Helpers.manual_install_guide("ctags", p), vim.log.levels.ERROR)
			finish(nil)
		end
		local function step(fn)
			return vim.schedule_wrap(function(...)
				if finished then
					return
				end
				local ok, err = pcall(fn, ...)
				if not ok then
					fail("Unexpected error while bootstrapping ctags: " .. tostring(err))
				end
			end)
		end
		local function install(asset)
			local asset_name = asset.name
			Helpers.rm_rf(stage_dir)
			local ok_mk, mk_err = Helpers.mkdir_p(stage_dir)
			if not ok_mk then
				fail("Failed to create staging directory: " .. tostring(mk_err))
				return
			end
			local archive_path = Helpers.join_path(stage_dir, asset_name)
			local extract_dir = Helpers.join_path(stage_dir, "out")
			local ok_ex, ex_err = Helpers.mkdir_p(extract_dir)
			if not ok_ex then
				fail("Failed to create extraction directory: " .. tostring(ex_err))
				return
			end
			Helpers.download_from_url(asset.browser_download_url, {
				outpath = archive_path,
				timeout = DOWNLOAD_TIMEOUT_MS,
				min_size = MIN_ARCHIVE_BYTES,
				allow_loopback_http = Ctags.hooks.allow_loopback_http or nil,
			}, step(function(dl_err)
				if dl_err then
					fail("Failed to download " .. asset_name .. ": " .. tostring(dl_err))
					return
				end
				Helpers.extract_archive(archive_path, extract_dir, { timeout = EXTRACT_TIMEOUT_MS }, step(function(ext_err)
					if ext_err then
						fail("Failed to extract " .. asset_name .. ": " .. tostring(ext_err))
						return
					end
					local extracted_bin = Helpers.find_in_tree(extract_dir, bin_name)
					if not extracted_bin then
						fail("Could not find " .. bin_name .. " inside extracted archive.")
						return
					end
					local ok_bin_dir, bin_dir_err = Helpers.mkdir_p(bin_dir)
					if not ok_bin_dir then
						fail("Failed to create bin directory: " .. tostring(bin_dir_err))
						return
					end
					pcall(vim.uv.fs_unlink, new_bin)
					local ok_copy, copy_err = vim.uv.fs_copyfile(extracted_bin, new_bin)
					Helpers.rm_rf(stage_dir)
					if not ok_copy then
						fail("Failed to install ctags binary: " .. tostring(copy_err))
						return
					end
					if not p.is_win then
						pcall(vim.uv.fs_chmod, new_bin, 493) -- 0755
					end
					Helpers.verify_binary(new_bin, { "--version" }, { expect = "Universal Ctags" }, step(function(ok_ver, detail)
						if not ok_ver then
							fail("Installed ctags binary failed verification: " .. tostring(detail))
							return
						end
						pcall(vim.uv.fs_unlink, old_bin)
						local had_existing = Helpers.exists(final_bin)
						if had_existing then
							if p.is_win then
								pcall(vim.uv.fs_chmod, final_bin, 438) -- 0666
							end
							local ok_bak = vim.uv.fs_rename(final_bin, old_bin)
							if not ok_bak then
								pcall(vim.uv.fs_unlink, final_bin)
							end
						end
						local ok_mv, mv_err = vim.uv.fs_rename(new_bin, final_bin)
						if not ok_mv then
							if had_existing and Helpers.exists(old_bin) then
								pcall(vim.uv.fs_rename, old_bin, final_bin)
							end
							fail("Failed to replace existing ctags binary: " .. tostring(mv_err))
							return
						end
						pcall(vim.uv.fs_unlink, old_bin)
						Ctags.reset_cache()
						Helpers.ensure_on_path(bin_dir)
						finish(final_bin)
						pcall(done, "Universal Ctags installed to " .. final_bin, vim.log.levels.INFO)
					end))
				end))
			end))
		end
		local ok_start, start_err = pcall(Helpers.github_find_asset, {
			repos = repos,
			rank = rank_asset,
			latest = false,
			per_query = 4,
			fetch = Ctags.hooks.fetch,
			not_found = "No prebuilt Universal Ctags asset found for this OS/arch.",
		}, function(asset, err)
			if not asset then
				fail(err or "No prebuilt Universal Ctags asset found for this OS/arch.")
				return
			end
			install(asset)
		end)
		if not ok_start then
			fail("Unexpected error while bootstrapping ctags: " .. tostring(start_err))
		end
	end)
	return nil
end
---@param on_ready fun(bin: string|nil)
function Ctags.ensure_ctags(on_ready)
	local cb = type(on_ready) == "function" and on_ready or function() end
	local existing = resolve_ctags_sync()
	if existing then
		cb(existing)
		return
	end
	Ctags.bootstrap_ctags(function(bootstrapped_bin)
		if bootstrapped_bin and Helpers.is_executable_file(bootstrapped_bin) then
			cb(Helpers.norm_path(bootstrapped_bin))
		else
			cb(resolve_ctags_sync())
		end
	end)
end
function Ctags.parse_include_dirs(text, exists)
	exists = exists or Helpers.is_dir
	local include_dirs, seen, in_includes = {}, {}, false
	for _, line in ipairs(Helpers.split(text or "", "\n")) do
		line = line:gsub("\r$", "")
		if line:find("#include <...>", 1, true) then
			in_includes = true
		elseif in_includes then
			if line:find("End of search list", 1, true) or not line:match("^%s") then
				break
			end
			local cleaned = vim.trim(line):gsub("%s*%(framework directory%)$", "")
			local dir = Helpers.norm_path(cleaned)
			if dir ~= "" and not seen[dir] and exists(dir) then
				seen[dir] = true
				include_dirs[#include_dirs + 1] = dir
			end
		end
	end
	return include_dirs
end
function Ctags.parse_msvc_include(value, exists)
	exists = exists or Helpers.is_dir
	local include_dirs, seen = {}, {}
	for _, raw_dir in ipairs(Helpers.split(value or "", ";")) do
		local dir = Helpers.norm_path(vim.trim(raw_dir))
		if dir ~= "" and not seen[dir] and exists(dir) then
			seen[dir] = true
			include_dirs[#include_dirs + 1] = dir
		end
	end
	return include_dirs
end
local function get_target_dir()
	local buf_path = vim.api.nvim_buf_get_name(0)
	if buf_path ~= "" then
		local buf_dir = vim.fs.dirname(buf_path)
		if buf_dir and buf_dir ~= "" and Helpers.is_dir(buf_dir) then
			return Helpers.norm_path(buf_dir)
		end
	end
	return Helpers.norm_path(vim.fn.getcwd())
end
local function run_ctags_passes(ctags_bin, cwd, primary_args, append_args, done)
	local cmd1 = { ctags_bin }
	vim.list_extend(cmd1, primary_args)
	local ok1, err1 = pcall(vim.system, cmd1, { cwd = cwd, text = true }, vim.schedule_wrap(function(res1)
		if res1.code ~= 0 then
			local msg = vim.trim((res1.stderr or "") .. " " .. (res1.stdout or ""))
			done(false, "Failed to generate tags" .. (msg ~= "" and (": " .. msg) or "."))
			return
		end
		if not append_args then
			done(true, nil)
			return
		end
		local cmd2 = { ctags_bin }
		vim.list_extend(cmd2, append_args)
		local ok2, err2 = pcall(vim.system, cmd2, { cwd = cwd, text = true }, vim.schedule_wrap(function(res2)
			if res2.code ~= 0 then
				local msg = vim.trim((res2.stderr or "") .. " " .. (res2.stdout or ""))
				done(false, "Failed to generate library/include tags" .. (msg ~= "" and (": " .. msg) or "."))
				return
			end
			done(true, nil)
		end))
		if not ok2 then
			done(false, "Failed to spawn ctags append pass: " .. tostring(err2))
		end
	end))
	if not ok1 then
		done(false, "Failed to spawn ctags: " .. tostring(err1))
	end
end
function Ctags.ctags()
	local ctags = resolve_ctags_sync()
	if not ctags then
		vim.notify(
			"Ctags not found; run :CtagsBootstrap or install manually.\n" .. Helpers.manual_install_guide("ctags", Helpers.get_platform()),
			vim.log.levels.WARN
		)
		return
	end
	local compiler_exe, compiler_name = Helpers.find_c_compiler()
	if not compiler_exe then
		vim.notify(
			"No C compiler found to detect include paths.\n" .. Helpers.manual_install_guide("c_compiler", Helpers.get_platform()),
			vim.log.levels.ERROR
		)
		return
	end
	local target_dir = get_target_dir()
	local function build_tags(include_dirs)
		Helpers.with_job_progress("Generating C Ctags", function(done)
			local primary = { "-R", "--languages=C", "--c-kinds=+p", target_dir }
			local secondary = nil
			if #include_dirs > 0 then
				secondary = { "-R", "--language-force=C", "--c-kinds=+p", "-a" }
				vim.list_extend(secondary, include_dirs)
			end
			run_ctags_passes(ctags, target_dir, primary, secondary, function(ok, err)
				if ok then
					done("C tags generated in " .. target_dir, vim.log.levels.INFO)
				else
					done(err, vim.log.levels.ERROR)
				end
			end)
		end)
	end
	if compiler_name == "cl" then
		build_tags(Ctags.parse_msvc_include(vim.env.INCLUDE))
		return
	end
	local ok_spawn, spawn_err = pcall(vim.system, { compiler_exe, "-E", "-v", "-x", "c", "-" },
		{ stdin = "", text = true, env = { LC_ALL = "C", LANG = "C" } },
		vim.schedule_wrap(function(res)
			build_tags(Ctags.parse_include_dirs((res.stdout or "") .. "\n" .. (res.stderr or "")))
		end))
	if not ok_spawn then
		vim.notify("Failed to run compiler probe: " .. tostring(spawn_err), vim.log.levels.ERROR)
	end
end
function Ctags.pytags()
	local ctags = resolve_ctags_sync()
	if not ctags then
		vim.notify(
			"Ctags not found; run :CtagsBootstrap or install manually.\n" .. Helpers.manual_install_guide("ctags", Helpers.get_platform()),
			vim.log.levels.WARN
		)
		return
	end
	local python = Helpers.find_python()
	if not python then
		vim.notify("Python executable not found on PATH.", vim.log.levels.ERROR)
		return
	end
	local target_dir = get_target_dir()
	local ok_spawn, spawn_err = pcall(
		vim.system,
		{ python, "-c", "import sys; print('\\n'.join(p for p in sys.path if p))" },
		{ text = true },
		vim.schedule_wrap(function(res)
			if res.code ~= 0 then
				vim.notify("Failed to query Python sys.path.", vim.log.levels.ERROR)
				return
			end
			local include_dirs = {}
			local seen = {}
			for _, line in ipairs(Helpers.split(res.stdout or "", "\n")) do
				local dir = Helpers.norm_path(vim.trim(line))
				if dir ~= "" and dir ~= target_dir and not seen[dir] and Helpers.is_dir(dir) then
					seen[dir] = true
					include_dirs[#include_dirs + 1] = dir
				end
			end
			if #include_dirs == 0 then
				vim.notify("No Python library include paths found.", vim.log.levels.WARN)
				return
			end
			Helpers.with_job_progress("Generating Python Ctags", function(done)
				local primary = { "-R", "--languages=Python", "--python-kinds=+cfmi", target_dir }
				local secondary = { "-R", "--languages=Python", "--python-kinds=+cfmi", "-a" }
				vim.list_extend(secondary, include_dirs)
				run_ctags_passes(ctags, target_dir, primary, secondary, function(ok, err)
					if ok then
						done("Python tags generated in " .. target_dir, vim.log.levels.INFO)
					else
						done(err, vim.log.levels.ERROR)
					end
				end)
			end)
		end)
	)
	if not ok_spawn then
		vim.notify("Failed to query Python sys.path: " .. tostring(spawn_err), vim.log.levels.ERROR)
	end
end
function Ctags.setup()
	local bin_dir = Helpers.get_bin_dir()
	Helpers.ensure_on_path(bin_dir)
	vim.api.nvim_create_user_command("CtagsBootstrap", function()
		Ctags.bootstrap_ctags()
	end, {})
	vim.api.nvim_create_user_command("Cctags", function()
		Ctags.ctags()
	end, {})
	vim.api.nvim_create_user_command("Pyctags", function()
		Ctags.pytags()
	end, {})
end
-- @#
-- //
Ctags.setup()
-- //


-- syntax_highlighting.lua
local SyntaxHighlight = {
	os_name = Helpers.SYS.os,
}

local function is_regular_file(path)
	return Helpers.is_regular_file(path)
end
local function parser_ext_for_os(os_name)
	if os_name == "Windows" then
		return ".dll"
	elseif os_name == "Mac" then
		return ".dylib"
	end
	return ".so"
end
local function find_archive_root(extract_root)
	if Helpers.is_dir(Helpers.join_path(extract_root, "src"))
		or Helpers.is_dir(Helpers.join_path(extract_root, "tree-sitter-markdown"))
	then
		return extract_root
	end
	local req = vim.uv.fs_scandir(extract_root)
	if not req then
		return nil
	end
	while true do
		local name, entry_type = vim.uv.fs_scandir_next(req)
		if not name then
			break
		end
		local child = Helpers.join_path(extract_root, name)
		if entry_type == "directory" or Helpers.is_dir(child) then
			if Helpers.is_dir(Helpers.join_path(child, "src"))
				or Helpers.is_dir(Helpers.join_path(child, "tree-sitter-markdown"))
			then
				return child
			end
		end
	end
	return nil
end
SyntaxHighlight.find_archive_root = find_archive_root
SyntaxHighlight.parser_ext_for_os = parser_ext_for_os
function SyntaxHighlight.build_compile_cmd(p, opts)
	local parser_c = Helpers.join_path(opts.src_dir, "src", "parser.c")
	local scanner_c = Helpers.join_path(opts.src_dir, "src", "scanner.c")
	local inc_dir = Helpers.join_path(opts.src_dir, "src")
	local cmd
	if opts.compiler_name == "cl" then
		local stage = (opts.stage_dir or vim.fs.dirname(opts.out_lib)):gsub("/", "\\")
		cmd = {
			opts.compiler_exe,
			"/nologo",
			"/O2",
			"/MD",
			"/LD",
			"/I" .. inc_dir,
			"/Fo" .. stage .. "\\",
			parser_c,
		}
		if opts.has_scanner then
			cmd[#cmd + 1] = scanner_c
		end
		cmd[#cmd + 1] = "/Fe:" .. opts.out_lib
		return cmd, opts.stage_dir
	end
	cmd = { opts.compiler_exe, "-O2", "-shared" }
	if not p.is_win then
		cmd[#cmd + 1] = "-fPIC"
	end
	cmd[#cmd + 1] = "-I" .. inc_dir
	cmd[#cmd + 1] = parser_c
	if opts.has_scanner then
		cmd[#cmd + 1] = scanner_c
	end
	if p.is_mac then
		cmd[#cmd + 1] = "-undefined"
		cmd[#cmd + 1] = "dynamic_lookup"
	end
	cmd[#cmd + 1] = "-o"
	cmd[#cmd + 1] = opts.out_lib
	return cmd, nil
end
local function compile_ts_library(compiler_exe, compiler_name, p, src_dir, out_lib, stage_dir, on_done)
	local parser_c = Helpers.join_path(src_dir, "src", "parser.c")
	if not is_regular_file(parser_c) then
		on_done(false, "Missing src/parser.c in " .. src_dir)
		return
	end
	local cmd, cwd = SyntaxHighlight.build_compile_cmd(p, {
		compiler_exe = compiler_exe,
		compiler_name = compiler_name,
		src_dir = src_dir,
		out_lib = out_lib,
		has_scanner = is_regular_file(Helpers.join_path(src_dir, "src", "scanner.c")),
		stage_dir = stage_dir,
	})
	local ok_comp, comp_err = pcall(vim.system, cmd, { text = true, timeout = 120000, cwd = cwd }, vim.schedule_wrap(function(res)
		if res.code ~= 0 or not is_regular_file(out_lib) then
			on_done(false, "Compiler failed (" .. tostring(res.code) .. "): " .. vim.trim((res.stderr or "") .. (res.stdout or "")))
			return
		end
		on_done(true, nil)
	end))
	if not ok_comp then
		on_done(false, "Failed to spawn compiler: " .. tostring(comp_err))
	end
end
SyntaxHighlight.hooks = { allow_loopback_http = false }
local ts_building = {}
local ts_failed = {}
local ts_waiters = {}
function SyntaxHighlight.reset_failures()
	ts_failed = {}
end
function SyntaxHighlight._reset_state()
	ts_building, ts_failed, ts_waiters = {}, {}, {}
end
local TS_GRAMMAR_SPECS = {
	python = {
		url = "https://github.com/tree-sitter/tree-sitter-python/archive/refs/heads/master.tar.gz",
		targets = {
			{ lang = "python", subdir = "" },
		},
	},
	rust = {
		url = "https://github.com/tree-sitter/tree-sitter-rust/archive/refs/heads/master.tar.gz",
		targets = {
			{ lang = "rust", subdir = "" },
		},
	},
	markdown = {
		url = "https://github.com/tree-sitter-grammars/tree-sitter-markdown/archive/refs/heads/split_parser.tar.gz",
		targets = {
			{ lang = "markdown", subdir = "tree-sitter-markdown" },
			{ lang = "markdown_inline", subdir = "tree-sitter-markdown-inline" },
		},
	},
}
SyntaxHighlight.TS_GRAMMAR_SPECS = TS_GRAMMAR_SPECS
function SyntaxHighlight.ts_add(lang, opts)
	local ok, res, err = pcall(vim.treesitter.language.add, lang, opts)
	if not ok then
		return false, tostring(res)
	end
	if res == nil and err ~= nil then
		return false, tostring(err)
	end
	return true, nil
end
function SyntaxHighlight.has_bundled_parser(lang)
	return (SyntaxHighlight.ts_add(lang))
end
function SyntaxHighlight.bootstrap_parser(spec_name, on_done)
	local cb = type(on_done) == "function" and on_done or function() end
	local p = Helpers.get_platform()
	local guide = Helpers.manual_install_guide("tree-sitter", p)
	local spec = TS_GRAMMAR_SPECS[spec_name]
	if not spec then
		cb(false, "Unsupported tree-sitter grammar: " .. tostring(spec_name) .. "\n" .. guide) ---@diagnostic disable-line: redundant-parameter
		return
	end
	if ts_building[spec_name] then
		ts_waiters[spec_name][#ts_waiters[spec_name] + 1] = cb
		return
	end
	if ts_failed[spec_name] then
		cb(false, ts_failed[spec_name] .. " (not retrying this session; restart Neovim or call require('syntax_highlighting').reset_failures())") ---@diagnostic disable-line: redundant-parameter
		return
	end
	ts_building[spec_name] = true
	ts_waiters[spec_name] = { cb }
	local function finish(ok, err)
		ts_building[spec_name] = false
		local full_err = err
		if not ok and err ~= nil then
			local err_str = tostring(err)
			full_err = err_str:find(guide, 1, true) and err_str or (err_str .. "\n" .. guide)
			ts_failed[spec_name] = full_err
		end
		local waiters = ts_waiters[spec_name] or {}
		ts_waiters[spec_name] = {}
		for _, fn in ipairs(waiters) do
			pcall(fn, ok, full_err)
		end
	end
	local os_name = p.os
	local compiler_exe, compiler_name = Helpers.find_c_compiler(p)
	if not compiler_exe then
		finish(false, "No C compiler found to build tree-sitter-" .. spec_name .. ".")
		return
	end
	local bin_dir = Helpers.get_bin_dir()
	local ext = parser_ext_for_os(os_name)
	local cache_root = Helpers.join_path(bin_dir, "_ts_" .. spec_name .. "_stage")
	local archive_path = Helpers.join_path(cache_root, "tree-sitter-" .. spec_name .. ".tar.gz")
	local extract_dir = Helpers.join_path(cache_root, "src")
	Helpers.rm_rf(cache_root)
	local ok_mk, mk_err = Helpers.mkdir_p(extract_dir)
	if not ok_mk then
		finish(false, "Failed to create build directory: " .. tostring(mk_err))
		return
	end
	Helpers.download_from_url(spec.url, {
		outpath = archive_path,
		timeout = 120000,
		min_size = 1024,
		allow_loopback_http = SyntaxHighlight.hooks.allow_loopback_http or nil,
	}, vim.schedule_wrap(function(dl_err)
		if dl_err then
			Helpers.rm_rf(cache_root)
			finish(false, "Failed to download tree-sitter-" .. spec_name .. ": " .. tostring(dl_err))
			return
		end
		Helpers.extract_archive(archive_path, extract_dir, { timeout = 120000 }, vim.schedule_wrap(function(ext_err)
			if ext_err then
				Helpers.rm_rf(cache_root)
				finish(false, "Failed to extract tree-sitter-" .. spec_name .. ": " .. tostring(ext_err))
				return
			end
			local repo_root = find_archive_root(extract_dir)
			if not repo_root then
				Helpers.rm_rf(cache_root)
				finish(false, "Could not locate grammar source in tree-sitter-" .. spec_name .. " archive.")
				return
			end
			local function build_next(idx)
				local target = spec.targets[idx]
				if not target then
					Helpers.rm_rf(cache_root)
					finish(true, nil)
					return
				end
				local src_dir = (target.subdir ~= "") and Helpers.join_path(repo_root, target.subdir) or repo_root
				local staged_lib = Helpers.join_path(cache_root, target.lang .. ext)
				local final_lib = Helpers.join_path(bin_dir, target.lang .. ext)
				local old_lib = Helpers.join_path(bin_dir, target.lang .. ".old" .. ext)
				compile_ts_library(compiler_exe, compiler_name, p, src_dir, staged_lib, cache_root, function(ok_build, build_err)
					if not ok_build then
						Helpers.rm_rf(cache_root)
						finish(false, build_err)
						return
					end
					pcall(vim.uv.fs_unlink, old_lib)
					if Helpers.exists(final_lib) then
						local ok_bak = vim.uv.fs_rename(final_lib, old_lib)
						if not ok_bak then
							pcall(vim.uv.fs_unlink, final_lib)
						end
					end
					local ok_copy, copy_err = vim.uv.fs_copyfile(staged_lib, final_lib)
					if not ok_copy then
						if Helpers.exists(old_lib) then
							pcall(vim.uv.fs_rename, old_lib, final_lib)
						end
						Helpers.rm_rf(cache_root)
						finish(false, "Failed to install " .. target.lang .. " parser: " .. tostring(copy_err))
						return
					end
					pcall(vim.uv.fs_unlink, old_lib)
					build_next(idx + 1)
				end)
			end
			build_next(1)
		end))
	end))
end
local PYTHON_HIGHLIGHT_QUERY = [[
	((identifier) @constant.builtin (#any-of? @constant.builtin "__name__" "__main__" "__init__"))
	((call
	  function: (identifier) @function.builtin)
	 (#match?
	   @function.builtin
	   "^(abs|all|any|ascii|bin|bool|breakpoint|bytearray|bytes|callable|chr|classmethod|compile|complex|delattr|dict|dir|divmod|enumerate|eval|exec|filter|float|format|frozenset|getattr|globals|hasattr|hash|help|hex|id|input|int|isinstance|issubclass|iter|len|list|locals|map|max|memoryview|min|next|object|oct|open|ord|pow|print|property|range|repr|reversed|round|set|setattr|slice|sorted|staticmethod|str|sum|super|tuple|type|vars|zip|__import__)$"))
	(function_definition name: (identifier) @function.method)
	(call function: (attribute attribute: (identifier) @function.call))
	(call function: (identifier) @function.call)
	(decorator) @function.call
	(decorator (identifier) @function.call)
	((identifier) @constructor (#match? @constructor "^[A-Z]"))
	((identifier) @constant (#match? @constant "^[A-Z][A-Z_]*$"))
	(attribute attribute: (identifier) @property)
	(type (identifier) @type)
	[ (none) (true) (false) ] @constant.builtin
	[ (integer) (float) ] @number
	(comment) @comment
	(string) @string
	(escape_sequence) @escape
	(interpolation "{" @punctuation.special "}" @punctuation.special) @embedded
	[
	  "-" "-=" "!=" "*" "**" "**=" "*=" "/" "//" "//=" "/=" "&" "&=" "%" "%="
	  "^" "^=" "+" "->" "+=" "<" "<<" "<<=" "<=" "<>" "=" ":=" "==" ">" ">="
	  ">>" ">>=" "|" "|=" "~" "@=" "and" "in" "is" "not" "or" "is not" "not in"
	 ] @operator
	[
	  "as" "assert" "async" "await" "break" "class" "continue" "def" "del" "elif"
	  "else" "except" "exec" "finally" "for" "from" "global" "if" "import" "lambda"
	  "nonlocal" "pass" "print" "raise" "return" "try" "while" "with" "yield" "match" "case"
	] @keyword
]]
local RUST_HIGHLIGHT_QUERY = [[
	(type_identifier) @type
	(primitive_type) @type.builtin
	(field_identifier) @property
	((identifier) @constant
	 (#match? @constant "^[A-Z][A-Z\d_]+$"))
	((identifier) @constructor
	 (#match? @constructor "^[A-Z]"))
	((scoped_identifier
	  path: (identifier) @type)
	 (#match? @type "^[A-Z]"))
	((scoped_identifier
	  path: (scoped_identifier
		name: (identifier) @type))
	 (#match? @type "^[A-Z]"))
	((scoped_type_identifier
	  path: (identifier) @type)
	 (#match? @type "^[A-Z]"))
	((scoped_type_identifier
	  path: (scoped_identifier
		name: (identifier) @type))
	 (#match? @type "^[A-Z]"))
	(struct_pattern
	  type: (scoped_type_identifier
		name: (type_identifier) @constructor))
	(call_expression
	  function: (identifier) @function.call)
	(call_expression
	  function: (field_expression
		field: (field_identifier) @function.call))
	(call_expression
	  function: (scoped_identifier
		"::"
		name: (identifier) @function.call))
	(generic_function
	  function: (identifier) @function.call)
	(generic_function
	  function: (scoped_identifier
		name: (identifier) @function.call))
	(generic_function
	  function: (field_expression
		field: (field_identifier) @function.call))
	(macro_invocation
	  macro: (identifier) @function.macro
	  "!" @function.macro)
	(function_item (identifier) @function)
	(function_signature_item (identifier) @function)
	(line_comment) @comment
	(block_comment) @comment
	(line_comment (doc_comment)) @comment.documentation
	(block_comment (doc_comment)) @comment.documentation
	"(" @punctuation.bracket
	")" @punctuation.bracket
	"[" @punctuation.bracket
	"]" @punctuation.bracket
	"{" @punctuation.bracket
	"}" @punctuation.bracket
	(type_arguments
	  "<" @punctuation.bracket
	  ">" @punctuation.bracket)
	(type_parameters
	  "<" @punctuation.bracket
	  ">" @punctuation.bracket)
	"::" @punctuation.delimiter
	":" @punctuation.delimiter
	"." @punctuation.delimiter
	"," @punctuation.delimiter
	";" @punctuation.delimiter
	(parameter (identifier) @variable.parameter)
	(lifetime (identifier) @label)
	[
	  "as" "async" "await" "break" "const" "continue" "default"
	  "dyn" "else" "enum" "extern" "fn" "for" "gen" "if" "impl"
	  "in" "let" "loop" "macro_rules!" "match" "mod" "move" "pub"
	  "raw" "ref" "return" "static" "struct" "trait" "type"
	  "union" "unsafe" "use" "where" "while" "yield"
	] @keyword
	(crate) @keyword
	(mutable_specifier) @keyword
	(use_list (self) @keyword)
	(scoped_use_list (self) @keyword)
	(scoped_identifier (self) @keyword)
	(super) @keyword
	(self) @variable.builtin
	(char_literal) @string
	(string_literal) @string
	(raw_string_literal) @string
	(boolean_literal) @constant.builtin
	(integer_literal) @constant.builtin
	(float_literal) @constant.builtin
	(escape_sequence) @escape
	(attribute_item) @attribute
	(inner_attribute_item) @attribute
	[
	  "+" "-" "*" "/" "%" "=" "==" "!=" "<" ">" "<=" ">="
	  "&&" "||" "!" "&" "|" "^" "<<" ">>"
	  "+=" "-=" "*=" "/=" "%=" "&=" "|=" "^=" "<<=" ">>="
	  "->" ".." "..."
	] @operator
	"*" @operator
	"&" @operator
	"'" @operator
]]
local MARKDOWN_HIGHLIGHT_QUERY = [[
	(atx_heading (atx_h1_marker)) @markup.heading.1
	(atx_heading (atx_h2_marker)) @markup.heading.2
	(atx_heading (atx_h3_marker)) @markup.heading.3
	(atx_heading (atx_h4_marker)) @markup.heading.4
	(atx_heading (atx_h5_marker)) @markup.heading.5
	(atx_heading (atx_h6_marker)) @markup.heading.6
	(fenced_code_block) @markup.raw.block
	(block_quote) @markup.quote
	(thematic_break) @punctuation.special
	(list_marker_minus) @punctuation.special
	(list_marker_plus) @punctuation.special
	(list_marker_star) @punctuation.special
]]
local MARKDOWN_INJECTION_QUERY = [[
	[(inline) (pipe_table_cell)] @injection.content
	(#set! injection.language "markdown_inline")
]]
local MARKDOWN_INLINE_HIGHLIGHT_QUERY = [[
	(strong_emphasis) @markup.strong
	(emphasis) @markup.italic
	(strikethrough) @markup.strikethrough
	(code_span) @markup.raw
	(link_text) @markup.link.label
	(link_destination) @markup.link.url
	(uri_autolink) @markup.link.url
]]
local MD_CONCEAL_BLOCK_QUERY = [[
	(atx_heading (atx_h1_marker) @h)
	(atx_heading (atx_h2_marker) @h)
	(atx_heading (atx_h3_marker) @h)
	(atx_heading (atx_h4_marker) @h)
	(atx_heading (atx_h5_marker) @h)
	(atx_heading (atx_h6_marker) @h)
	(thematic_break) @line
	(fenced_code_block (fenced_code_block_delimiter) @code_fence)
]]
local MD_CONCEAL_INLINE_QUERY = [[
	(strong_emphasis) @strong
	(emphasis) @em
	(code_span) @code
]]
SyntaxHighlight.queries = {
	python = PYTHON_HIGHLIGHT_QUERY,
	rust = RUST_HIGHLIGHT_QUERY,
	markdown_highlights = MARKDOWN_HIGHLIGHT_QUERY,
	markdown_injections = MARKDOWN_INJECTION_QUERY,
	markdown_inline_highlights = MARKDOWN_INLINE_HIGHLIGHT_QUERY,
	md_conceal_block = MD_CONCEAL_BLOCK_QUERY,
	md_conceal_inline = MD_CONCEAL_INLINE_QUERY,
}
local md_conceal_ns = vim.api.nvim_create_namespace("mdview_conceal")
local cached_md_block_query = nil
local cached_md_inline_query = nil
local function apply_markdown_highlights()
	local highlight = vim.api.nvim_set_hl
	local colors = {
		bg = Helpers.get_hl("Normal", "bg", "#0F111A"),
		bg_alt = Helpers.get_hl("CursorLine", "bg", "#171B26"),
		bg_dark = Helpers.get_hl("NormalFloat", "bg", "#0A0C14"),
		fg = Helpers.get_hl("Normal", "fg", "#C0CAF5"),
		fg_dark = Helpers.get_hl("Comment", "fg", "#A9B1D6"),
		grey = Helpers.get_hl("LineNr", "fg", "#3B4261"),
		red = Helpers.get_hl("Error", "fg", "#F7768E"),
		green = Helpers.get_hl("String", "fg", "#9ECE6A"),
		yellow = Helpers.get_hl("DiagnosticWarn", "fg", "#E0AF68"),
		blue = Helpers.get_hl("Function", "fg", "#7AA2F7"),
		magenta = Helpers.get_hl("Keyword", "fg", "#BB9AF7"),
		cyan = Helpers.get_hl("Special", "fg", "#7DCFFF"),
		orange = Helpers.get_hl("Constant", "fg", "#FFB86C"),
		pink = Helpers.get_hl("@property", "fg", "#F5C2E7"),
		selection = Helpers.get_hl("Visual", "bg", "#2A3A5A"),
	}
	highlight(0, "@markup.heading.1", { fg = colors.red, bold = true })
	highlight(0, "@markup.heading.2", { fg = colors.magenta, bold = true })
	highlight(0, "@markup.heading.3", { fg = colors.pink, bold = true })
	highlight(0, "@markup.heading.4", { fg = colors.green, bold = true })
	highlight(0, "@markup.heading.5", { fg = colors.cyan, bold = true })
	highlight(0, "@markup.heading.6", { fg = colors.orange, bold = true })
	highlight(0, "@markup.strong", { fg = colors.orange, bold = true })
	highlight(0, "@markup.italic", { fg = colors.yellow, italic = true })
	highlight(0, "@markup.raw", { fg = colors.green, bg = colors.bg_alt })
	highlight(0, "@markup.raw.block", { fg = colors.green, bg = colors.bg_alt })
	highlight(0, "@markup.quote", { fg = colors.grey, italic = true })
	highlight(0, "@markup.link.label", { fg = colors.blue, underline = true })
	highlight(0, "@markup.link.url", { fg = colors.grey })
end
local function apply_conceal(buf)
	if not buf or buf == 0 then
		buf = vim.api.nvim_get_current_buf()
	end
	if not vim.api.nvim_buf_is_valid(buf) then
		return
	end
	local ok_parser, parser = pcall(vim.treesitter.get_parser, buf, "markdown")
	if not ok_parser or not parser then
		return
	end
	if not cached_md_block_query then
		local ok_bq, bq = pcall(vim.treesitter.query.parse, "markdown", MD_CONCEAL_BLOCK_QUERY)
		if not ok_bq then
			return
		end
		cached_md_block_query = bq
	end
	if not cached_md_inline_query then
		local ok_iq, iq = pcall(vim.treesitter.query.parse, "markdown_inline", MD_CONCEAL_INLINE_QUERY)
		if not ok_iq then
			return
		end
		cached_md_inline_query = iq
	end
	pcall(function()
		parser:parse(true)
	end)
	vim.api.nvim_buf_clear_namespace(buf, md_conceal_ns, 0, -1)
	local win = vim.fn.bufwinid(buf)
	local win_width = (win ~= -1) and vim.api.nvim_win_get_width(win) or vim.api.nvim_win_get_width(0)
	local line_width = math.max(1, win_width - 6)
	local dynamic_line = string.rep("─", line_width)
	local line_count = vim.api.nvim_buf_line_count(buf)
	parser:for_each_tree(function(tree, ltree)
		local lang = ltree:lang()
		if lang == "markdown" then
			for id, node in cached_md_block_query:iter_captures(tree:root(), buf) do
				local name = cached_md_block_query.captures[id]
				local sr, sc, _, ec = node:range()
				if sr < line_count then
					local line_text = vim.api.nvim_buf_get_lines(buf, sr, sr + 1, false)[1] or ""
					local line_len = #line_text
					if name == "h" then
						local end_col = math.min(ec + 1, line_len)
						if sc < end_col then
							pcall(vim.api.nvim_buf_set_extmark, buf, md_conceal_ns, sr, sc, {
								end_col = end_col,
								conceal = "",
							})
						end
					elseif name == "code_fence" then
						local backticks_end = sc
						local ch = line_text:sub(sc + 1, sc + 1)
						if ch == "`" or ch == "~" then
							while line_text:sub(backticks_end + 1, backticks_end + 1) == ch do
								backticks_end = backticks_end + 1
							end
						end
						if sc < backticks_end then
							pcall(vim.api.nvim_buf_set_extmark, buf, md_conceal_ns, sr, sc, {
								end_col = backticks_end,
								conceal = "",
							})
						end
					elseif name == "line" then
						local actual_ec = #(line_text:gsub("%s+$", ""))
						if sc < actual_ec then
							pcall(vim.api.nvim_buf_set_extmark, buf, md_conceal_ns, sr, sc, {
								end_col = actual_ec,
								conceal = "",
								virt_text = { { dynamic_line, "Comment" } },
								virt_text_pos = "inline",
							})
						end
					end
				end
			end
		elseif lang == "markdown_inline" then
			for id, node in cached_md_inline_query:iter_captures(tree:root(), buf) do
				local name = cached_md_inline_query.captures[id]
				local sr, sc, er, ec = node:range()
				if (name == "strong" or name == "em") and sr < line_count and er < line_count then
					local delim = (name == "strong") and 2 or 1
					local start_line = vim.api.nvim_buf_get_lines(buf, sr, sr + 1, false)[1] or ""
					local end_line = vim.api.nvim_buf_get_lines(buf, er, er + 1, false)[1] or ""
					local open_end = math.min(sc + delim, #start_line)
					local close_start = math.max(0, ec - delim)
					local close_end = math.min(ec, #end_line)
					if sc < open_end then
						pcall(vim.api.nvim_buf_set_extmark, buf, md_conceal_ns, sr, sc, {
							end_col = open_end,
							conceal = "",
						})
					end
					if close_start < close_end then
						pcall(vim.api.nvim_buf_set_extmark, buf, md_conceal_ns, er, close_start, {
							end_col = close_end,
							conceal = "",
						})
					end
				end
			end
		end
	end)
end
local function setup_compiled_language(group_name, lang, display_name, query_string)
	local augroup = vim.api.nvim_create_augroup(group_name, { clear = true })
	vim.api.nvim_create_autocmd("FileType", {
		group = augroup,
		pattern = lang,
		callback = function()
			vim.opt_local.expandtab = true
			local parser = Helpers.join_path(Helpers.get_bin_dir(), lang .. parser_ext_for_os(SyntaxHighlight.os_name))
			pcall(vim.treesitter.query.set, lang, "highlights", query_string)
			local function attach_all_buffers()
				local ok_add, add_err = SyntaxHighlight.ts_add(lang, { path = parser })
				if not ok_add then
					vim.notify(
						"[Bootstrap] Cannot load " .. lang .. " parser: " .. tostring(add_err) .. "\n" .. Helpers.manual_install_guide("tree-sitter", Helpers.get_platform()),
						vim.log.levels.WARN
					)
					return
				end
				for _, buf in ipairs(vim.api.nvim_list_bufs()) do
					if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == lang then
						pcall(vim.treesitter.start, buf, lang)
					end
				end
			end
			if is_regular_file(parser) then
				attach_all_buffers()
				return
			end
			vim.notify("[Bootstrap] Building tree-sitter-" .. lang .. " parser...", vim.log.levels.INFO)
			SyntaxHighlight.bootstrap_parser(lang, function(ok, err)
				if ok then
					vim.notify("[Bootstrap] " .. display_name .. " parser compiled and loaded!", vim.log.levels.INFO)
					attach_all_buffers()
				else
					vim.notify("[Bootstrap] " .. tostring(err), vim.log.levels.WARN)
				end
			end)
		end,
	})
end
local function setup_markdown_syntax()
	local augroup = vim.api.nvim_create_augroup("MDSyntax", { clear = true })
	vim.api.nvim_create_autocmd("ColorScheme", {
		group = augroup,
		callback = apply_markdown_highlights,
	})
	vim.api.nvim_create_autocmd("FileType", {
		group = augroup,
		pattern = "markdown",
		callback = function()
			vim.opt_local.textwidth = 100
			vim.opt_local.wrap = true
			vim.opt_local.linebreak = true
			vim.opt_local.conceallevel = 2
			vim.opt_local.concealcursor = "nc"
			vim.opt_local.list = false
			vim.opt_local.colorcolumn = ""
			vim.opt_local.spelllang = "en"
			apply_markdown_highlights()
			pcall(vim.treesitter.query.set, "markdown", "highlights", MARKDOWN_HIGHLIGHT_QUERY)
			pcall(vim.treesitter.query.set, "markdown", "injections", MARKDOWN_INJECTION_QUERY)
			pcall(vim.treesitter.query.set, "markdown_inline", "highlights", MARKDOWN_INLINE_HIGHLIGHT_QUERY)
			local ext = parser_ext_for_os(SyntaxHighlight.os_name)
			local bin_dir = Helpers.get_bin_dir()
			local md_parser = Helpers.join_path(bin_dir, "markdown" .. ext)
			local mdi_parser = Helpers.join_path(bin_dir, "markdown_inline" .. ext)
			local function attach_all_markdown_buffers()
				local ok_md, md_err = SyntaxHighlight.ts_add("markdown", { path = md_parser })
				local ok_mdi, mdi_err = SyntaxHighlight.ts_add("markdown_inline", { path = mdi_parser })
				if not (ok_md and ok_mdi) then
					vim.notify(
						"[Bootstrap] Cannot load markdown parsers: " .. tostring(md_err or mdi_err) .. "\n" .. Helpers.manual_install_guide("tree-sitter", Helpers.get_platform()),
						vim.log.levels.WARN
					)
					return
				end
				for _, buf in ipairs(vim.api.nvim_list_bufs()) do
					if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == "markdown" then
						pcall(vim.treesitter.start, buf, "markdown")
						apply_conceal(buf)
					end
				end
			end
			if is_regular_file(md_parser) and is_regular_file(mdi_parser) then
				attach_all_markdown_buffers()
				return
			end
			if SyntaxHighlight.has_bundled_parser("markdown") and SyntaxHighlight.has_bundled_parser("markdown_inline") then
				for _, buf in ipairs(vim.api.nvim_list_bufs()) do
					if vim.api.nvim_buf_is_valid(buf) and vim.bo[buf].filetype == "markdown" then
						pcall(vim.treesitter.start, buf, "markdown")
						apply_conceal(buf)
					end
				end
				return
			end
			vim.notify("[Bootstrap] Building tree-sitter-markdown parsers...", vim.log.levels.INFO)
			SyntaxHighlight.bootstrap_parser("markdown", function(ok, err)
				if ok then
					vim.notify("[Bootstrap] Markdown parsers compiled and loaded!", vim.log.levels.INFO)
					attach_all_markdown_buffers()
				else
					vim.notify("[Bootstrap] " .. tostring(err), vim.log.levels.WARN)
				end
			end)
		end,
	})
	vim.api.nvim_create_autocmd("BufEnter", {
		group = augroup,
		pattern = "*",
		callback = function(ev)
			if vim.bo[ev.buf].filetype == "markdown" then
				apply_conceal(ev.buf)
			end
		end,
	})
	vim.api.nvim_create_autocmd({ "WinResized", "VimResized" }, {
		group = augroup,
		pattern = "*",
		callback = function()
			for _, buf in ipairs(vim.api.nvim_list_bufs()) do
				if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "markdown" then
					apply_conceal(buf)
				end
			end
		end,
	})
	vim.api.nvim_create_autocmd({ "TextChanged", "InsertLeave" }, {
		group = augroup,
		pattern = "*",
		callback = function(ev)
			if vim.bo[ev.buf].filetype == "markdown" then
				apply_conceal(ev.buf)
			end
		end,
	})
end
function SyntaxHighlight.setup()
	Helpers.get_bin_dir()
	local c_syntax_augroup = vim.api.nvim_create_augroup("CSyntax", { clear = true })
	vim.api.nvim_create_autocmd("FileType", {
		group = c_syntax_augroup,
		pattern = "c",
		callback = function(args)
			pcall(vim.treesitter.start, args.buf, "c")
		end,
	})
	setup_compiled_language("PYSyntax", "python", "Python", PYTHON_HIGHLIGHT_QUERY)
	setup_compiled_language("RSSyntax", "rust", "Rust", RUST_HIGHLIGHT_QUERY)
	setup_markdown_syntax()
end
-- @#
-- //
SyntaxHighlight.setup()
-- //


-- auto_pairs.lua
local AutoPairs = {}

function AutoPairs.setup()
	local auto_pairs_augroup = vim.api.nvim_create_augroup("Pairs", { clear = true })
	vim.api.nvim_create_autocmd({"FileType"}, {
		group = auto_pairs_augroup,
		pattern = { "c", "python", "lua", "vim", "rust", "go" },
		callback = function()
			vim.keymap.set("i", "(", "()<Left>", { buffer = 0, silent = true })
			vim.keymap.set("i", "[", "[]<Left>", { buffer = 0, silent = true })
			vim.keymap.set("i", "{", "{}<Left>", { buffer = 0, silent = true })
			vim.keymap.set("i", "\"", "\"\"<Left>", { buffer = 0, silent = true })
			vim.keymap.set("i", "'", "''<Left>", { buffer = 0, silent = true })
			vim.keymap.set("i", ")", "getline('.')[col('.')-1] == ')' ? '<Right>' : ')'", { buffer = 0, expr = true, silent = true, replace_keycodes = false })
			vim.keymap.set("i", "]", "getline('.')[col('.')-1] == ']' ? '<Right>' : ']'", { buffer = 0, expr = true, silent = true, replace_keycodes = false })
			vim.keymap.set("i", "}", "getline('.')[col('.')-1] == '}' ? '<Right>' : '}'", { buffer = 0, expr = true, silent = true, replace_keycodes = false })
			vim.keymap.set("i", "<BS>", function()
				local line = vim.fn.getline('.')
				local col = vim.fn.col('.')
				local pair = string.sub(line, col - 1, col)
				local pairs = { ['""']=true, ["''"]=true, ['()']=true, ['[]']=true, ['{}']=true }
				if pairs[pair] then
					return "<BS><Del>"
				else
					return "<BS>"
				end
			end, { buffer = 0, expr = true, silent = true })
		end
	})
	vim.api.nvim_create_autocmd({"BufEnter"}, {
		pattern = "*",
		group = auto_pairs_augroup,
		callback = function()
			local file_type = vim.bo[0].filetype
			if Helpers.in_list(file_type, { "c", "python", "lua", "vim", "rust", "go" }) then
				vim.opt.colorcolumn = "80"
			end
		end
	})
end
-- @#
-- //
AutoPairs.setup()
-- //


-- lsp.lua
local Lsp = {
	GITHUB_API = Helpers.GITHUB_API,
	GITHUB_DL = Helpers.GITHUB_DL,
	NODE_VERSION = "v22.14.0",
	NODE_DIST = "https://nodejs.org/dist",
	hooks = { fetch = nil, allow_loopback_http = false, dump_dir = nil },
	unpack = table.unpack or unpack,  ---@diagnostic disable-line: deprecated
}

local function dl_opts(extra)
	extra = extra or {}
	extra.allow_loopback_http = Lsp.hooks.allow_loopback_http or nil
	return extra
end
local function dump_install_plan(server_name, lines)
	local dump_dir = Lsp.hooks.dump_dir or Helpers.join_path(vim.fn.stdpath("config"), ".cmd_dumps")
	if not Helpers.mkdir_p(dump_dir) then
		return
	end
	local current_date = Helpers.replace_char(tostring(os.date("%Y-%m-%d_%H-%M-%S")), " :", "_", "g")
	local dump_path = Helpers.join_path(dump_dir, server_name .. "InstallPlan_" .. current_date .. ".txt")
	local content = "Cross-platform install plan for server '" .. server_name .. "':\n\t"
		.. table.concat(lines, "\n\t") .. "\n"
	local fh = io.open(dump_path, "w")
	if fh then
		fh:write(content)
		fh:close()
	end
end
local function find_github_release_asset(repo, match_fn, cb)
	Helpers.github_find_asset({
		repos = { repo },
		latest = true,
		rank = match_fn,
		fetch = Lsp.hooks.fetch,
		not_found = "No matching release asset in " .. repo .. " for current OS/arch",
	}, cb)
end
local function unsupported(what, p, hint, guide_tool)
	local base = string.format("No prebuilt %s for %s/%s%s%s", what, tostring(p.os), tostring(p.arch or p.raw_arch),
		p.libc == "musl" and " (musl)" or "", hint and ("; " .. hint) or "")
	local guide = Helpers.manual_install_guide(guide_tool or what, p)
	return base .. (guide ~= "" and ("\n" .. guide) or "")
end
function Lsp.rust_analyzer_asset(p)
	local triple
	if p.is_win then
		triple = ({ x86_64 = "x86_64-pc-windows-msvc", arm64 = "aarch64-pc-windows-msvc", x86 = "i686-pc-windows-msvc" })[p.arch or ""]
	elseif p.is_mac then
		triple = ({ x86_64 = "x86_64-apple-darwin", arm64 = "aarch64-apple-darwin" })[p.arch or ""]
	elseif p.is_linux and p.libc == "musl" then
		triple = ({ x86_64 = "x86_64-unknown-linux-musl" })[p.arch or ""]
	elseif p.is_linux then
		triple = ({
			x86_64 = "x86_64-unknown-linux-gnu",
			arm64 = "aarch64-unknown-linux-gnu",
			arm = "arm-unknown-linux-gnueabihf",
		})[p.arch or ""]
	end
	if not triple then
		return nil, unsupported("rust-analyzer", p, nil, "rust-analyzer")
	end
	return "rust-analyzer-" .. triple .. (p.is_win and ".zip" or ".gz"), nil, triple
end
function Lsp.clangd_ranker(p)
	local os_slug = p.is_win and "windows" or p.is_mac and "mac" or p.is_linux and "linux" or nil
	if not os_slug then
		return nil, unsupported("clangd", p, nil, "clangd")
	end
	if p.is_linux and p.libc == "musl" then
		return nil, unsupported("clangd", p, "the official builds are glibc-only", "clangd")
	end
	if p.arch ~= "x86_64" and p.arch ~= "arm64" then
		return nil, unsupported("clangd", p, "no 32-bit/exotic builds are published", "clangd")
	end
	return function(name)
		local lower = name:lower()
		if not lower:match("^clangd%-" .. os_slug .. "%-.*%.zip$") then
			return nil
		end
		local is_arm = lower:find("arm64", 1, true) or lower:find("aarch64", 1, true)
		if p.arch == "arm64" then
			if is_arm then
				return 1
			end
			return (p.is_mac or p.is_win) and 2 or nil
		end
		return is_arm and nil or 1
	end
end
function Lsp.lua_ls_suffix(p)
	local os_slug = p.is_win and "win32" or p.is_mac and "darwin" or p.is_linux and "linux" or nil
	if not os_slug then
		return nil, unsupported("lua-language-server", p, nil, "lua-language-server")
	end
	local arch_slug
	if p.arch == "x86_64" then
		arch_slug = "x64"
	elseif p.arch == "arm64" then
		arch_slug = (p.is_win) and "x64" or "arm64"
	elseif p.arch == "x86" and p.is_win then
		arch_slug = "ia32"
	end
	if not arch_slug then
		return nil, unsupported("lua-language-server", p, nil, "lua-language-server")
	end
	local musl = (p.is_linux and p.libc == "musl") and "-musl" or ""
	return string.format("-%s-%s%s.%s", os_slug, arch_slug, musl, p.is_win and "zip" or "tar.gz")
end
function Lsp.node_target(p)
	local slug, ext
	if p.is_win then
		slug = ({ x86_64 = "win-x64", arm64 = "win-arm64", x86 = "win-x86" })[p.arch or ""]
		ext = ".zip"
	elseif p.is_mac then
		slug = ({ x86_64 = "darwin-x64", arm64 = "darwin-arm64" })[p.arch or ""]
		ext = ".tar.gz"
	elseif p.is_linux then
		if p.libc == "musl" then
			return nil, unsupported("Node.js", p, "official Node builds are glibc-only", "pyright")
		end
		slug = ({ x86_64 = "linux-x64", arm64 = "linux-arm64", ppc64le = "linux-ppc64le" })[p.arch or ""]
		ext = ".tar.xz"
	end
	if not slug then
		return nil, unsupported("Node.js", p, nil, "pyright")
	end
	local folder = string.format("node-%s-%s", Lsp.NODE_VERSION, slug)
	return {
		slug = slug,
		ext = ext,
		folder = folder,
		url = string.format("%s/%s/%s%s", Lsp.NODE_DIST, Lsp.NODE_VERSION, folder, ext),
	}
end
local function install_from_github_release(spec, bin_dir, p, done)
	find_github_release_asset(spec.repo, spec.rank, function(asset, find_err)
		if not asset then
			done(false, find_err)
			return
		end
		local stage_dir = Helpers.join_path(bin_dir, spec.stage_name)
		local archive_path = Helpers.join_path(stage_dir, asset.name)
		local extract_dir = Helpers.join_path(stage_dir, "out")
		local dist_dir = Helpers.join_path(bin_dir, spec.dist_name)
		local final_bin = Helpers.join_path(dist_dir, Lsp.unpack(spec.rel_bin))
		local function fail(msg)
			Helpers.rm_rf(stage_dir)
			done(false, msg)
		end
		Helpers.rm_rf(stage_dir)
		Helpers.mkdir_p(extract_dir)
		Helpers.download_from_url(asset.browser_download_url, dl_opts({
			outpath = archive_path,
			timeout = 300000,
			min_size = spec.min_size,
		}), vim.schedule_wrap(function(dl_err)
			if dl_err then
				return fail("Download failed: " .. tostring(dl_err))
			end
			Helpers.extract_archive(archive_path, extract_dir, { timeout = spec.extract_timeout }, vim.schedule_wrap(function(ext_err)
				if ext_err then
					return fail("Extraction failed: " .. tostring(ext_err))
				end
				if spec.place == "file" then
					local extracted = Helpers.find_in_tree(extract_dir, spec.bin_name)
					for _, raw in ipairs(spec.raw_names or {}) do
						if not extracted and Helpers.is_regular_file(Helpers.join_path(extract_dir, raw)) then
							extracted = Helpers.join_path(extract_dir, raw)
						end
					end
					if not extracted then
						return fail("Binary not found inside " .. spec.label .. " archive")
					end
					Helpers.rm_rf(dist_dir)
					Helpers.mkdir_p(dist_dir)
					local ok_cp, cp_err = vim.uv.fs_copyfile(extracted, final_bin)
					if not ok_cp then
						return fail("Install failed: " .. tostring(cp_err))
					end
				else
					local top_dir = Helpers.find_single_subdir(extract_dir)
					local ok_mv, mv_err = Helpers.move_tree(top_dir, dist_dir)
					if not ok_mv then
						return fail("Failed to place " .. spec.label .. " files: " .. tostring(mv_err))
					end
				end
				Helpers.rm_rf(stage_dir)
				if not Helpers.is_regular_file(final_bin) then
					return done(false, spec.label .. " binary missing after extract")
				end
				if not p.is_win then
					pcall(vim.uv.fs_chmod, final_bin, 493) -- 0755
				end
				Helpers.verify_binary(final_bin, { "--version" }, nil, function(ok, detail)
					if not ok then
						Helpers.rm_rf(dist_dir)
						done(false, spec.label .. " was installed but does not run on this system: " .. detail)
						return
					end
					done(true, nil)
				end)
			end))
		end))
	end)
end
local function install_rust_analyzer(bin_dir, done)
	local p = Helpers.get_platform()
	local expected_name, err, triple = Lsp.rust_analyzer_asset(p)
	if not expected_name then
		done(false, err)
		return
	end
	dump_install_plan("rust-analyzer", {
		"Query GitHub API: rust-lang/rust-analyzer -> " .. expected_name,
		"Download archive via Helpers.download_from_url",
		"Extract via Helpers.extract_archive into " .. Helpers.join_path(bin_dir, "rust-analyzer_dist"),
	})
	local bin_name = "rust-analyzer" .. p.exe
	install_from_github_release({
		label = "rust-analyzer",
		repo = "rust-lang/rust-analyzer",
		rank = function(name) return (name == expected_name) and 1 or nil end,
		stage_name = "_ra_stage",
		dist_name = "rust-analyzer_dist",
		min_size = 1024 * 100,
		extract_timeout = 120000,
		place = "file",
		bin_name = bin_name,
		rel_bin = { bin_name },
		raw_names = { "rust-analyzer-" .. triple },
	}, bin_dir, p, done)
end
local function install_clangd(bin_dir, done)
	local p = Helpers.get_platform()
	local rank, err = Lsp.clangd_ranker(p)
	if not rank then
		done(false, err)
		return
	end
	dump_install_plan("clangd", {
		"Query GitHub API: clangd/clangd (os=" .. p.os .. ", arch=" .. tostring(p.arch) .. ")",
		"Download zip archive via Helpers.download_from_url",
		"Extract via Helpers.extract_archive into " .. Helpers.join_path(bin_dir, "clangd_dist"),
	})
	install_from_github_release({
		label = "clangd",
		repo = "clangd/clangd",
		rank = rank,
		stage_name = "_clangd_stage",
		dist_name = "clangd_dist",
		min_size = 1024 * 1024,
		extract_timeout = 180000,
		place = "tree",
		bin_name = "clangd" .. p.exe,
		rel_bin = { "bin", "clangd" .. p.exe },
	}, bin_dir, p, done)
end
local function install_lua_ls(bin_dir, done)
	local p = Helpers.get_platform()
	local suffix, err = Lsp.lua_ls_suffix(p)
	if not suffix then
		done(false, err)
		return
	end
	dump_install_plan("lua_ls", {
		"Query GitHub API: LuaLS/lua-language-server (*" .. suffix .. ")",
		"Download prebuilt archive via Helpers.download_from_url",
		"Extract via Helpers.extract_archive into " .. Helpers.join_path(bin_dir, "lua-language-server-dist"),
	})
	install_from_github_release({
		label = "lua-language-server",
		repo = "LuaLS/lua-language-server",
		rank = function(name) return (name:lower():sub(-#suffix) == suffix) and 1 or nil end,
		stage_name = "_luals_stage",
		dist_name = "lua-language-server-dist",
		min_size = 1024 * 500,
		extract_timeout = 180000,
		place = "tree",
		bin_name = "lua-language-server" .. p.exe,
		rel_bin = { "bin", "lua-language-server" .. p.exe },
	}, bin_dir, p, done)
end
local function install_gopls(bin_dir, done)
	local p = Helpers.get_platform()
	local go_exe = vim.fn.exepath("go")
	if go_exe == "" or vim.fn.executable(go_exe) == 0 then
		done(false, "Go toolchain ('go') not found on PATH.")
		return
	end
	local final_bin = Helpers.join_path(bin_dir, "gopls" .. p.exe)
	dump_install_plan("gopls", {
		"Run: " .. go_exe .. " install golang.org/x/tools/gopls@latest (with GOBIN=" .. bin_dir .. ")",
	})
	local ok_sp, sp_err = pcall(vim.system, { go_exe, "install", "golang.org/x/tools/gopls@latest" }, {
		env = { GOBIN = bin_dir },
		text = true,
		timeout = 300000,
	}, vim.schedule_wrap(function(res)
		if res.code ~= 0 or not Helpers.is_regular_file(final_bin) then
			done(false, "go install failed (" .. tostring(res.code) .. "): " .. vim.trim(res.stderr or ""))
			return
		end
		done(true, nil)
	end))
	if not ok_sp then
		done(false, "Failed to spawn go: " .. tostring(sp_err))
	end
end
local function node_dist_dir(bin_dir)
	return Helpers.join_path(bin_dir, "node_dist")
end
local function bundled_node_bin_dir(bin_dir, p)
	local d = node_dist_dir(bin_dir)
	return p.is_win and d or Helpers.join_path(d, "bin")
end
local function bundled_node_exe(bin_dir, p)
	local exe = Helpers.join_path(bundled_node_bin_dir(bin_dir, p), p.is_win and "node.exe" or "node")
	return Helpers.is_regular_file(exe) and exe or nil
end
local function pyright_entry(bin_dir)
	return Helpers.join_path(bin_dir, "node_modules", "pyright", "langserver.index.js")
end
local function pyright_shim(bin_dir, p)
	return Helpers.join_path(bin_dir, "node_modules", ".bin", p.is_win and "pyright-langserver.cmd" or "pyright-langserver")
end
local function install_pyright(bin_dir, done)
	local p = Helpers.get_platform()
	local npm_exe = vim.fn.exepath(p.is_win and "npm.cmd" or "npm")
	if npm_exe == "" then
		npm_exe = vim.fn.exepath("npm")
	end
	local function run_npm_install(npm_bin, node_bin_dir)
		local env = node_bin_dir and Helpers.env_prepend_path(node_bin_dir) or nil
		local ok_sp, sp_err = pcall(
			vim.system,
			{ npm_bin, "install", "--no-save", "--no-audit", "--no-fund", "--prefix", bin_dir, "pyright" },
			{ env = env, text = true, timeout = 300000 },
			vim.schedule_wrap(function(res)
				if res.code ~= 0 then
					done(false, "npm install pyright failed: " .. vim.trim(res.stderr or ""))
					return
				end
				if not (Helpers.is_regular_file(pyright_entry(bin_dir)) or Helpers.is_regular_file(pyright_shim(bin_dir, p))) then
					done(false, "pyright-langserver not found after npm install")
					return
				end
				done(true, nil)
			end)
		)
		if not ok_sp then
			done(false, "Failed to spawn npm: " .. tostring(sp_err))
		end
	end
	if npm_exe ~= "" and vim.fn.executable(npm_exe) == 1 and vim.fn.executable("node") == 1 then
		dump_install_plan("pyright", {
			"Use system npm: " .. npm_exe .. " install --no-save --prefix " .. bin_dir .. " pyright",
		})
		run_npm_install(Helpers.norm_path(npm_exe), nil)
		return
	end
	local target, terr = Lsp.node_target(p)
	if not target then
		done(false, terr)
		return
	end
	local stage_dir = Helpers.join_path(bin_dir, "_node_stage")
	local archive_path = Helpers.join_path(stage_dir, target.folder .. target.ext)
	local extract_dir = Helpers.join_path(stage_dir, "out")
	dump_install_plan("pyright", {
		"Download Node.js runtime: " .. target.url,
		"Extract via Helpers.extract_archive, keep in " .. node_dist_dir(bin_dir),
		"Install pyright into " .. bin_dir .. " using bundled npm",
	})
	Helpers.rm_rf(stage_dir)
	Helpers.mkdir_p(extract_dir)
	Helpers.download_from_url(target.url, dl_opts({
		outpath = archive_path,
		timeout = 300000,
		min_size = 1024 * 1024 * 5,
	}), vim.schedule_wrap(function(dl_err)
		if dl_err then
			Helpers.rm_rf(stage_dir)
			done(false, "Failed to download Node.js: " .. tostring(dl_err))
			return
		end
		Helpers.extract_archive(archive_path, extract_dir, { timeout = 180000 }, vim.schedule_wrap(function(ext_err)
			if ext_err then
				Helpers.rm_rf(stage_dir)
				done(false, "Failed to extract Node.js: " .. tostring(ext_err))
				return
			end
			local top_dir = Helpers.find_single_subdir(extract_dir)
			local ok_mv, mv_err = Helpers.move_tree(top_dir, node_dist_dir(bin_dir))
			Helpers.rm_rf(stage_dir)
			if not ok_mv then
				done(false, "Failed to place Node.js: " .. tostring(mv_err))
				return
			end
			local node_bin_dir = bundled_node_bin_dir(bin_dir, p)
			local bundled_npm = Helpers.join_path(node_bin_dir, p.is_win and "npm.cmd" or "npm")
			if not Helpers.is_regular_file(bundled_npm) or not bundled_node_exe(bin_dir, p) then
				Helpers.rm_rf(node_dist_dir(bin_dir))
				done(false, "node/npm not found inside extracted Node.js archive")
				return
			end
			run_npm_install(bundled_npm, node_bin_dir)
		end))
	end))
end
function Lsp.build_servers_table()
	local bin_dir = Helpers.get_bin_dir()
	local p = Helpers.get_platform()
	local ra_local = Helpers.join_path(bin_dir, "rust-analyzer_dist", "rust-analyzer" .. p.exe)
	local clangd_local = Helpers.join_path(bin_dir, "clangd_dist", "bin", "clangd" .. p.exe)
	local gopls_local = Helpers.join_path(bin_dir, "gopls" .. p.exe)
	local luals_local = Helpers.join_path(bin_dir, "lua-language-server-dist", "bin", "lua-language-server" .. p.exe)
	local function resolve_cmd(local_bin, sys_name, extra_args)
		local exe = nil
		if Helpers.is_executable_file(local_bin) then
			exe = local_bin
		else
			local sys = vim.fn.exepath(sys_name)
			if sys ~= "" and vim.fn.executable(sys) == 1 then
				exe = Helpers.norm_path(sys)
			end
		end
		if not exe then
			return nil
		end
		local cmd = { exe }
		if extra_args then
			vim.list_extend(cmd, extra_args)
		end
		return cmd
	end
	return {
		python = {
			name = "pyright",
			get_cmd = function()
				local entry = pyright_entry(bin_dir)
				if Helpers.is_regular_file(entry) then
					local node = bundled_node_exe(bin_dir, p)
					if not node then
						local sys_node = vim.fn.exepath("node")
						node = (sys_node ~= "" and vim.fn.executable(sys_node) == 1) and Helpers.norm_path(sys_node) or nil
					end
					if node then
						return { node, entry, "--stdio" }
					end
				end
				local shim = pyright_shim(bin_dir, p)
				if Helpers.is_executable_file(shim) and (bundled_node_exe(bin_dir, p) or vim.fn.executable("node") == 1) then
					return { shim, "--stdio" }
				end
				local sys = vim.fn.exepath("pyright-langserver")
				if sys ~= "" and vim.fn.executable(sys) == 1 then
					return { Helpers.norm_path(sys), "--stdio" }
				end
				return nil
			end,
			install = install_pyright,
			filetypes = { "python" },
			root_markers = { "pyproject.toml", "setup.py", "requirements.txt", ".git" },
		},
		rust = {
			name = "rust-analyzer",
			get_cmd = function()
				return resolve_cmd(ra_local, "rust-analyzer")
			end,
			install = install_rust_analyzer,
			filetypes = { "rust" },
			root_markers = { "Cargo.toml", ".git" },
		},
		c = {
			name = "clangd",
			get_cmd = function()
				return resolve_cmd(clangd_local, "clangd")
			end,
			install = install_clangd,
			filetypes = { "c", "cpp" },
			root_markers = { "compile_commands.json", "compile_flags.txt", ".git" },
		},
		go = {
			name = "gopls",
			get_cmd = function()
				return resolve_cmd(gopls_local, "gopls")
			end,
			install = install_gopls,
			filetypes = { "go" },
			root_markers = { "go.mod", ".git" },
		},
		lua = {
			name = "lua_ls",
			get_cmd = function()
				return resolve_cmd(luals_local, "lua-language-server")
			end,
			install = install_lua_ls,
			filetypes = { "lua" },
			root_markers = { ".luarc.json", ".luarc.jsonc", ".git" },
			settings = {
				Lua = {
					workspace = {
						ignoreDir = { "bin" },
					},
					diagnostics = {
						globals = { "vim" },
					},
				},
			},
		},
	}
end
local installing_servers = {}
local failed_servers = {}
local server_waiters = {}
function Lsp.reset_failures()
	failed_servers = {}
end
function Lsp._reset_state()
	installing_servers, failed_servers, server_waiters = {}, {}, {}
end
function Lsp.start_for_buffer(server, cmd, bufnr)
	if not vim.api.nvim_buf_is_valid(bufnr) then
		return
	end
	local buf_name = vim.api.nvim_buf_get_name(bufnr)
	local fallback_dir = (buf_name ~= "" and Helpers.is_dir(vim.fs.dirname(buf_name)))
		and Helpers.norm_path(vim.fs.dirname(buf_name))
		or Helpers.norm_path(vim.fn.getcwd())
	local root_dir = vim.fs.root(bufnr, server.root_markers) or fallback_dir
	vim.lsp.start({
		name = server.name,
		cmd = cmd,
		root_dir = root_dir,
		settings = server.settings,
	}, { bufnr = bufnr })
end
function Lsp.bootstrap_and_start(server, bufnr)
	local existing_cmd = server.get_cmd()
	if existing_cmd then
		Lsp.start_for_buffer(server, existing_cmd, bufnr)
		return
	end
	local p = Helpers.get_platform()
	if not server.install then
		vim.notify(
			"[Bootstrap] " .. server.name .. " not found and has no auto-install.\n" .. Helpers.manual_install_guide(server.name, p),
			vim.log.levels.WARN
		)
		return
	end
	if failed_servers[server.name] then
		return
	end
	if installing_servers[server.name] then
		server_waiters[server.name][#server_waiters[server.name] + 1] = bufnr
		return
	end
	installing_servers[server.name] = true
	server_waiters[server.name] = { bufnr }
	local bin_dir = Helpers.get_bin_dir()
	Helpers.with_job_progress("[Bootstrap] Installing " .. server.name, function(done)
		server.install(bin_dir, function(ok, err)
			installing_servers[server.name] = false
			local waiters = server_waiters[server.name] or {}
			server_waiters[server.name] = {}
			local guide = Helpers.manual_install_guide(server.name, p)
			if ok then
				local cmd = server.get_cmd()
				if cmd then
					done("[Bootstrap] " .. server.name .. " installed", vim.log.levels.INFO)
					for _, target_buf in ipairs(waiters) do
						Lsp.start_for_buffer(server, cmd, target_buf)
					end
				else
					failed_servers[server.name] = true
					done("[Bootstrap] " .. server.name .. " installed but its launcher could not be resolved.\n" .. guide, vim.log.levels.ERROR)
				end
			else
				failed_servers[server.name] = true
				local err_str = tostring(err)
				local suffix = err_str:find(guide, 1, true) and "" or ("\n" .. guide)
				done("[Bootstrap] Failed to install " .. server.name .. ": " .. err_str .. suffix, vim.log.levels.ERROR)
			end
		end)
	end)
end
function Lsp.setup()
	local bin_dir = Helpers.get_bin_dir()
	Helpers.ensure_on_path(bin_dir)
	local servers = Lsp.build_servers_table()
	local lsp_augroup = vim.api.nvim_create_augroup("LSPBootstrap", { clear = true })
	vim.api.nvim_create_autocmd("FileType", {
		group = lsp_augroup,
		pattern = { "python", "c", "cpp", "lua", "rust", "go" },
		callback = function(args)
			local ft = vim.bo[args.buf].filetype
			local key = (ft == "cpp") and "c" or ft
			local server = servers[key]
			if server then
				Lsp.bootstrap_and_start(server, args.buf)
			end
		end,
	})
	vim.api.nvim_create_user_command("LspBootstrapRetry", function()
		Lsp.reset_failures()
		local ft = vim.bo.filetype
		local server = servers[(ft == "cpp") and "c" or ft]
		if server then
			Lsp.bootstrap_and_start(server, vim.api.nvim_get_current_buf())
		end
	end, { desc = "Retry a failed LSP server bootstrap for the current buffer" })
	if vim.fn.has("nvim-0.11") ~= 1 or not vim.lsp.completion then
		return
	end
	vim.api.nvim_create_autocmd("LspAttach", {
		group = lsp_augroup,
		pattern = "*",
		callback = function(args)
			local client = vim.lsp.get_client_by_id(args.data.client_id)
			if not (client and client:supports_method("textDocument/completion")) then
				return
			end
			vim.lsp.completion.enable(true, client.id, args.buf, { autotrigger = false })
		end,
	})
end
-- @#
-- //
Lsp.setup()
vim.keymap.set("i", "<C-n>", function()
	if vim.fn.pumvisible() == 1 then
		return "<C-n>"
	end
	vim.lsp.completion.get()
	return ""
end, Helpers.get_keymap_set_opts("Next completion", { expr = true }))
vim.keymap.set("i", "<Tab>", function()
	return vim.fn.pumvisible() == 1 and "<C-n>" or "<Tab>"
end, Helpers.get_keymap_set_opts("Next completion", { expr = true }))
vim.keymap.set("i", "<S-Tab>", function()
	return vim.fn.pumvisible() == 1 and "<C-p>" or "<S-Tab>"
end, Helpers.get_keymap_set_opts("Previous completion", { expr = true }))
vim.keymap.set("i", "<CR>", function()
	return vim.fn.pumvisible() == 1 and "<C-y>" or "<CR>"
end, Helpers.get_keymap_set_opts("Aplly completion", { expr = true }))
-- //


-- status_line.lua
local StatusLine = {
	highlight = vim.api.nvim_set_hl
}

function StatusLine.status_line_render(flag)
	local sort_modes = {
		name = "\u{f15d} ",
		time = "\u{f017} ",
		size = "\u{f0a0} ",
		exten = "\u{f1c9} ",
		default = "\u{f0dc} ",
	}
	if flag == 2 then
		local name = vim.fn.expand("%:t")
		local focused = vim.g.statusline_winid == vim.api.nvim_get_current_win()
		if not focused then
			return "  "..name
	end
		local netrw_line = string.format("%%#%s# 󰙅 Netrw %%*", "MyStlReplace")
		local prompt = string.format("%%#%s# Sorted by:%%*", "MyNetrwSort")
		local current_sort = vim.g.netrw_sort_by
		local sort = string.format("%%#%s# "..current_sort.." %s %%*", "MyStlVisual", sort_modes[current_sort])
		return table.concat({
			netrw_line,
			"%=",
			prompt,
			sort,
		})
	end
	local mode_names = {
	  n = "NORMAL", i = "INSERT", v = "VISUAL", V = "V-LINE", ic = "I-COMPLETION",
	  ["\22"] = "V-BLOCK", c = "COMMAND", R = "REPLACE", t = "TERMINAL" , nt = "N-TERMINAL" }
	local mode_hl = {
	  n = "MyStlNormal", i = "MyStlInsert", v = "MyStlVisual", V = "MyStlVisual", ic = "MyStlICompletion",
	  ["\22"] = "MyStlVisual", c = "MyStlCommand", R = "MyStlReplace", t = "MyStlTerminal", nt = "MyStlTerminal" }
	local file_types = { lua = "", vim = "", python = "",
		py = "", c = "", h = "", cpp = "",
		hpp = "", cc = "", cxx = "", java = "",
		javascript = "", js = "", typescript = "", ts = "",
		jsx = "", tsx = "", html = "", css = "",
		scss = "", json = "", yaml = "", yml = "",
		toml = "", xml = "󰗀", sh = "", bash = "",
		zsh = "", fish = "󰈺", make = "", makefile = "",
		cmake = "", go = "", rust = "", rs = "",
		php = "", ruby = "", perl = "", swift = "",
		kotlin = "", dart = "", r = "󰟔", julia = "",
		sql = "", dockerfile = "󰡨", docker = "󰡨", gitconfig  = "󰊢",
		gitignore = "󰊢", gitattributes = "󰊢", markdown = "", md = "",
		tex = "󰙩", txt = "󰈙", conf = "", config = "",
		ini = "", log = "󰌱", csv = "󰈛", tsv = "󰈛",
		pdf = "", zip = "󰗄", tar = "󰗄", gz = "󰗄",
		xz = "󰗄", mp3 = "󰎆", wav = "󰎆", flac = "󰎆",
		mp4 = "󰈫", mkv = "󰈫", avi = "󰈫", png = "󰸭",
		jpg = "󰸭", jpeg = "󰸭", gif = "󰵸", svg = "󰜡",
		lock = "󰌾", default = "󰈚" }
	local mode_icons = { n  = "", i  = "", v  = "󰈈", V  = "󰈈", ["\22"] = "󰈈",
	  c  = "", r  = "󰑕", R  = "󰑕", nt = "", t  = "", ic = "" }
	local m = vim.api.nvim_get_mode().mode
	local mode_comp = string.format("%%#%s#  %s %%*", mode_hl[m] or "MyStlNormal", mode_names[m] or m)..string.format("%%#%s#%s  %%*", mode_hl[m] or "MyStlNormal", mode_icons[m])
	local name = vim.fn.expand("%:t")
	if name == "" then name = "[No Name]" end
	local file_comp = vim.bo.modified and (name.." [+]") or name
	local file_type = string.format("%%#%s#  %s %s  %%*", "MyStlFileType", file_types[vim.bo.filetype] or file_types.default, vim.bo.filetype)
	local file_lines = string.format("%%#%s#  %s %%*", "MyStlFileLines", vim.fn.line(".")..":"..vim.fn.col(".").." ")
	local focused = vim.g.statusline_winid == vim.api.nvim_get_current_win()
	if not focused then
		return "  "..file_comp
	end
	return table.concat({
		mode_comp, " ", file_comp,
		"%=",
		file_type,
		file_lines
	})
end
function StatusLine.setup()
	local function setup_colors()
		local colors = {
			bg = Helpers.get_hl("Normal", "bg", "#0F111A"),
			bg_alt = Helpers.get_hl("CursorLine", "bg", "#171B26"),
			bg_dark = Helpers.get_hl("NormalFloat", "bg", "#0A0C14"),
			fg = Helpers.get_hl("Normal", "fg", "#C0CAF5"),
			fg_dark = Helpers.get_hl("Comment", "fg", "#A9B1D6"),
			grey = Helpers.get_hl("LineNr", "fg", "#3B4261"),
			red = Helpers.get_hl("Error", "fg", "#F7768E"),
			green = Helpers.get_hl("String", "fg", "#9ECE6A"),
			yellow = Helpers.get_hl("DiagnosticWarn", "fg", "#E0AF68"),
			blue = Helpers.get_hl("Function", "fg", "#7AA2F7"),
			magenta = Helpers.get_hl("Keyword", "fg", "#BB9AF7"),
			cyan = Helpers.get_hl("Special", "fg", "#7DCFFF"),
			orange = Helpers.get_hl("Constant", "fg", "#FFB86C"),
			pink = Helpers.get_hl("@property", "fg", "#F5C2E7"),
			selection = Helpers.get_hl("Visual", "bg", "#2A3A5A"),
		}
		StatusLine.highlight(0, "MyStlNormal", { bg = colors.cyan, fg = colors.bg, bold = true })
		StatusLine.highlight(0, "MyStlInsert", { bg = colors.yellow, fg = colors.bg, italic = true, bold = true })
		StatusLine.highlight(0, "MyStlVisual", { bg = colors.pink, fg = colors.bg, italic = true })
		StatusLine.highlight(0, "MyStlCommand", { bg = colors.red, fg = colors.bg, bold = true })
		StatusLine.highlight(0, "MyStlReplace", { bg = colors.magenta, fg = colors.bg, bold = true })
		StatusLine.highlight(0, "MyStlICompletion", { bg = colors.green, fg = colors.bg, bold = true })
		StatusLine.highlight(0, "MyStlTerminal", { bg = colors.fg_dark, fg = colors.bg, bold = true, italic = true })
		StatusLine.highlight(0, "MyStlFileType", { bg = colors.pink, fg = colors.bg, bold = true, italic = true })
		StatusLine.highlight(0, "MyStlFileLines", { bg = colors.bg_alt, fg = colors.red, bold = true, italic = true })
		StatusLine.highlight(0, "MyNetrwSort", { bg = colors.pink, fg = colors.bg, bold = true })
		vim.o.laststatus = 2
		vim.g.c_syntax_for_h = 1
	end
	local status_line_augroup = vim.api.nvim_create_augroup("StatusLine", { clear = true })
	vim.api.nvim_create_autocmd({"BufEnter", "ColorScheme"}, {
		group = status_line_augroup,
		pattern = "*",
		callback = function()
			local file_type = vim.bo[0].filetype
			_G.StatusLineRender = StatusLine.status_line_render
			if file_type == "netrw" then
				vim.o.statusline = "%!v:lua.StatusLineRender(2)"
			else
				vim.o.statusline = "%!v:lua.StatusLineRender(1)"
			end
			setup_colors()
		end
	})
end
-- @#
-- //
StatusLine.setup()
-- //


-- file_preview.lua
local FilePreview = {
	PREVIEW_ON = false,
	PREVIEW_WIN = nil
}

function FilePreview.create_preview_window(buf)
	local width = math.floor(vim.o.columns * 0.8)
	local height = math.floor(vim.o.lines * 0.8)
	local opts = {
		relative = "editor",
		row = math.floor((vim.o.lines - vim.o.cmdheight - height)/2),
		col = math.floor((vim.o.columns - width)/2),
		width = width,
		height = height,
		style = "minimal",
		border = {
			{ "╭", "FloatBorder" },
			{ "─", "FloatBorder" },
			{ "╮", "FloatBorder" },
			{ "│", "FloatBorder" },
			{ "╯", "FloatBorder" },
			{ "─", "FloatBorder" },
			{ "╰", "FloatBorder" },
			{ "│", "FloatBorder" },
		},
		title = "File Preview",
		title_pos = "center",
		focusable = false,
	}
	local win = vim.api.nvim_open_win(buf, false, opts)
	vim.wo[win].winblend = 0
	vim.wo[win].winhighlight = "Normal:Normal,FloatBorder:FloatBorder"
	return win
end
function FilePreview.preview()
	if FilePreview.PREVIEW_WIN and vim.api.nvim_win_is_valid(FilePreview.PREVIEW_WIN) then
		vim.api.nvim_win_close(FilePreview.PREVIEW_WIN, true)
		FilePreview.PREVIEW_WIN = nil
	end
	local cwin = vim.api.nvim_get_current_win()
	local cbuf = vim.api.nvim_get_current_buf()
	local filetype = vim.bo[cbuf].filetype
	if vim.api.nvim_win_is_valid(cwin) then
		local filename = FileTree.get_fullpath_under_cursor()
		if Helpers.is_dir(filename) then
			return
		end
		if filename ~= nil and string.sub(filename, -1) ~= '/' and vim.fn.filereadable(filename) and filetype == "netrw" then
			local buf = vim.api.nvim_create_buf(false, true)
			local file_type = vim.filetype.match({ filename = filename })
			local content = vim.fn.readfile(filename)
			local success, _ = pcall(vim.api.nvim_buf_set_lines, buf, 0, -1, false, content)
			if not success then return end
			vim.bo[buf].filetype = file_type
			FilePreview.PREVIEW_WIN = FilePreview.create_preview_window(buf)
		end
	end
end
function FilePreview.setup()
	local file_preview_augroup = vim.api.nvim_create_augroup("FilePreview", { clear = true })
	vim.api.nvim_create_autocmd("CursorMoved", {
		group = file_preview_augroup,
		pattern = "*",
		callback = function()
			if FilePreview.PREVIEW_ON then
				FilePreview.preview()
			end
		end
	})
	vim.api.nvim_create_autocmd("BufEnter", {
		group = file_preview_augroup,
		pattern = "*",
		callback = function ()
			local file_type = vim.bo.filetype
			if file_type ~= "netrw" then
				if FilePreview.PREVIEW_ON then
					vim.api.nvim_win_close(FilePreview.PREVIEW_WIN, true)
					FilePreview.PREVIEW_WIN = nil
					FilePreview.PREVIEW_ON = false
				end
			end
		end
	})
end
-- @#
-- //
FilePreview.setup()
vim.keymap.set("n", "<Leader>pr", function()
	FilePreview.PREVIEW_ON = not FilePreview.PREVIEW_ON
	if FilePreview.PREVIEW_ON then
		FilePreview.preview()
	end
	if not FilePreview.PREVIEW_ON and FilePreview.PREVIEW_WIN and vim.api.nvim_win_is_valid(FilePreview.PREVIEW_WIN) then
		vim.api.nvim_win_close(FilePreview.PREVIEW_WIN, true)
		FilePreview.PREVIEW_WIN = nil
	end
end, Helpers.get_keymap_set_opts("Toggle file preview of file under cursor"))
-- //


-- md_image_loading.lua
local MdImageLoading = {}

local IMAGEMAGICK_REPOS = {
	"ImageMagick/ImageMagick",
	"ImageMagick/Dependencies",
}
local function has_imagemagick(bin_dir)
	local local_magick = Helpers.join_path(bin_dir, "magick" .. (Helpers.is_windows_host() and ".exe" or ""))
	return vim.fn.executable("magick") == 1
		or vim.fn.executable("convert") == 1
		or Helpers.is_executable_file(local_magick)
		or Helpers.is_executable_file(Helpers.join_path(bin_dir, "magick"))
end
function MdImageLoading.imagemagick_asset_ranker(p)
	if not p or p.is_win then
		return nil, "Unsupported platform for ImageMagick bootstrap"
	end
	local arch = p.arch
	if arch ~= "x86_64" and arch ~= "arm64" then
		return nil, string.format("Unsupported architecture for ImageMagick bootstrap: %s", tostring(arch or p.raw_arch))
	end
	local function arch_matches(lower)
		if arch == "x86_64" then
			return lower:find("x86_64", 1, true) ~= nil or lower:find("amd64", 1, true) ~= nil
		end
		return lower:find("arm64", 1, true) ~= nil or lower:find("aarch64", 1, true) ~= nil
	end
	if p.is_linux then
		return function(name)
			if type(name) ~= "string" then return nil end
			local lower = name:lower()
			if not lower:match("%.appimage$") or not arch_matches(lower) then
				return nil
			end
			if arch == "x86_64" then
				return lower:find("gcc", 1, true) and 1 or 2
			end
			return 1
		end
	end
	if p.is_mac or p.is_bsd then
		return function(name)
			if type(name) ~= "string" then return nil end
			local lower = name:lower()
			local is_archive = lower:match("%.tar%.gz$")
				or lower:match("%.tgz$")
				or lower:match("%.tar%.xz$")
				or lower:match("%.txz$")
				or lower:match("%.tar%.bz2$")
				or lower:match("%.zip$")
			if not is_archive or not arch_matches(lower) then
				return nil
			end
			local os_match = false
			if p.is_mac then
				os_match = lower:find("macos", 1, true) ~= nil
					or lower:find("darwin", 1, true) ~= nil
					or lower:find("apple", 1, true) ~= nil
			elseif p.is_bsd then
				os_match = lower:find("bsd", 1, true) ~= nil
					or (p.bsd and lower:find(p.bsd, 1, true) ~= nil)
			end
			if not os_match then
				return nil
			end
			return lower:find("static", 1, true) and 1 or 2
		end
	end
	return nil, string.format("Unsupported OS for ImageMagick bootstrap: %s", tostring(p.os))
end
local function notify_pkg_fallback(plat)
	local p = plat or Helpers.get_platform()
	local guide = Helpers.manual_install_guide("imagemagick", p)
	vim.notify("[Bootstrap] ImageMagick not found (needed for non-PNG images).\n" .. guide, vim.log.levels.WARN)
end
local function install_from_github(plat, bin_dir, rank_asset)
	local local_magick = Helpers.join_path(bin_dir, "magick")
	local stage_dir = Helpers.join_path(vim.fn.stdpath("cache"), "_magick_stage")
	local guide = Helpers.manual_install_guide("imagemagick", plat)
	Helpers.with_job_progress("[Bootstrap] ImageMagick", function(done)
		Helpers.github_find_asset({
			repos = IMAGEMAGICK_REPOS,
			latest = true,
			rank = rank_asset,
		}, function(asset, find_err)
			local url = asset and asset.browser_download_url
			if not url and plat.is_linux and plat.arch == "x86_64" then
				url = "https://github.com/ImageMagick/ImageMagick/releases/download/7.1.2-35/ImageMagick-7.1.2-35-gcc-x86_64.AppImage"
			end
			if not url then
				return done("[Bootstrap] ImageMagick release asset unavailable: " .. tostring(find_err) .. "\n" .. guide, vim.log.levels.WARN)
			end
			local function finalize_binary(candidate_exe, cleanup_dir)
				pcall(vim.uv.fs_chmod, candidate_exe, 493) -- 0755
				Helpers.verify_binary(candidate_exe, { "--version" }, { expect = "ImageMagick" }, function(ok, ver_err)
					if ok then
						done("[Bootstrap] ImageMagick installed successfully!")
					else
						if cleanup_dir then
							Helpers.rm_rf(cleanup_dir)
						end
						Helpers.rm_rf(local_magick)
						done("[Bootstrap] ImageMagick binary unusable (" .. tostring(ver_err) .. ").\n" .. guide, vim.log.levels.WARN)
					end
				end)
			end
			if plat.is_linux and (asset and asset.name or url):lower():match("%.appimage$") then
				Helpers.download_from_url(url, { outpath = local_magick, timeout = 60000 }, function(dl_err)
					if dl_err then
						return done("[Bootstrap] ImageMagick download failed: " .. tostring(dl_err) .. "\n" .. guide, vim.log.levels.ERROR)
					end
					finalize_binary(local_magick, nil)
				end)
				return
			end
			Helpers.rm_rf(stage_dir)
			Helpers.mkdir_p(stage_dir)
			local dl_name = (asset and asset.name) or "magick_archive.tar.gz"
			local archive_path = Helpers.join_path(stage_dir, dl_name)
			local extract_dir = Helpers.join_path(stage_dir, "out")
			Helpers.mkdir_p(extract_dir)
			Helpers.download_from_url(url, { outpath = archive_path, timeout = 120000 }, function(dl_err)
				if dl_err then
					Helpers.rm_rf(stage_dir)
					return done("[Bootstrap] ImageMagick download failed: " .. tostring(dl_err) .. "\n" .. guide, vim.log.levels.WARN)
				end
				Helpers.extract_archive(archive_path, extract_dir, { timeout = 120000 }, function(ext_err)
					if ext_err then
						Helpers.rm_rf(stage_dir)
						return done("[Bootstrap] ImageMagick extract failed: " .. tostring(ext_err) .. "\n" .. guide, vim.log.levels.WARN)
					end
					local extracted_bin = Helpers.find_in_tree(extract_dir, "magick")
						or Helpers.find_in_tree(extract_dir, "convert")
					if not extracted_bin then
						Helpers.rm_rf(stage_dir)
						return done("[Bootstrap] No magick/convert binary found in archive.\n" .. guide, vim.log.levels.WARN)
					end
					local bundle_dir = Helpers.join_path(bin_dir, "imagemagick_dist")
					local top_dir = Helpers.find_single_subdir(extract_dir)
					Helpers.rm_rf(bundle_dir)
					if Helpers.move_tree(top_dir, bundle_dir) then
						local bundled_bin = Helpers.find_in_tree(bundle_dir, "magick")
							or Helpers.find_in_tree(bundle_dir, "convert")
						Helpers.rm_rf(stage_dir)
						if bundled_bin then
							pcall(vim.uv.fs_chmod, bundled_bin, 493) -- 0755
							pcall(vim.uv.fs_unlink, local_magick)
							if not vim.uv.fs_symlink(bundled_bin, local_magick) then
								vim.uv.fs_copyfile(bundled_bin, local_magick)
							end
							finalize_binary(local_magick, bundle_dir)
							return
						end
					end
					Helpers.rm_rf(bundle_dir)
					pcall(vim.uv.fs_unlink, local_magick)
					local ok_cp, cp_err = vim.uv.fs_copyfile(extracted_bin, local_magick)
					Helpers.rm_rf(stage_dir)
					if not ok_cp then
						return done("[Bootstrap] Failed to place ImageMagick binary: " .. tostring(cp_err) .. "\n" .. guide, vim.log.levels.WARN)
					end
					finalize_binary(local_magick, nil)
				end)
			end)
		end)
	end)
end
local function ensure_imagemagick(bin_dir)
	if has_imagemagick(bin_dir) then
		return true
	end
	local plat = Helpers.get_platform()
	local rank_asset = MdImageLoading.imagemagick_asset_ranker(plat)
	if not rank_asset then
		notify_pkg_fallback(plat)
		return false
	end
	if plat.is_mac and vim.fn.executable("brew") == 1 then
		Helpers.with_job_progress("[Bootstrap] ImageMagick (brew)", function(done)
			local ok_sp, sp_err = pcall(vim.system, { "brew", "install", "imagemagick" }, { ---@diagnostic disable-line: unused-local
				text = true,
				timeout = 300000,
			}, vim.schedule_wrap(function(res)
				if res.code == 0 and has_imagemagick(bin_dir) then
					return done("[Bootstrap] ImageMagick installed via Homebrew!")
				end
				done(nil)
				install_from_github(plat, bin_dir, rank_asset)
			end))
			if not ok_sp then
				done(nil)
				install_from_github(plat, bin_dir, rank_asset)
			end
		end)
		return false
	end
	install_from_github(plat, bin_dir, rank_asset)
	return false
end
function MdImageLoading.setup()
	if Helpers.is_windows_host() then
		return
	end
	local bin_dir = Helpers.get_bin_dir()
	Helpers.ensure_on_path(bin_dir)
	vim.schedule(function()
		ensure_imagemagick(bin_dir)
	end)
	local is_kitty = vim.env.KITTY_WINDOW_ID ~= nil or (vim.env.TERM or ""):lower():find("kitty") ~= nil
	if not is_kitty then
		return
	end
	local ns = vim.api.nvim_create_namespace("load_image_kitty")
	local uv = vim.uv or vim.loop
	local function write(data)
		if not data or data == "" then return end
		vim.fn.chansend(2, data)
	end
	local image_ids = {}
	local next_id = 1
	local transmitted = {}
	local pending_downloads = {}
	local cache_dir = Helpers.join_path(vim.fn.stdpath("cache"), "markdown_images")
	Helpers.mkdir_p(cache_dir)
	local function ensure_hl(id)
		local name = "KittyImg" .. id
		if vim.fn.hlexists(name) == 0 then
			local r = math.floor(id / 65536) % 256
			local g = math.floor(id / 256) % 256
			local b = id % 256
			vim.api.nvim_set_hl(0, name, {
				fg = string.format("#%02x%02x%02x", r, g, b),
				bg = "NONE",
			})
		end
		return name
	end
	local function fetch_remote_image(url, on_ready)
		if not url or url == "" then return nil end
		local clean_url = url:match("^([^?#]+)") or url
		local ext = clean_url:match("%.([%w]+)$")
		if not ext or #ext > 4 then ext = "png" end
		local hash = vim.fn.sha256(url)
		local local_path = Helpers.join_path(cache_dir, string.format("%s.%s", hash, ext))
		if Helpers.is_regular_file(local_path) then
			return local_path
		end
		if not pending_downloads[url] then
			pending_downloads[url] = true
			Helpers.download_from_url(url, {
				outpath = local_path,
				timeout = 30000,
				allow_loopback_http = Helpers.allow_loopback_http,
			}, function(err)
				pending_downloads[url] = nil
				if err then
					vim.notify("[load_image_kitty] Failed to download image: " .. tostring(err), vim.log.levels.WARN)
					return
				end
				if Helpers.is_regular_file(local_path) and on_ready then
					vim.schedule(on_ready)
				end
			end)
		end
		return nil
	end
	local function prepare_image(path)
		local ext = path:sub(-4):lower()
		if ext == ".png" then return path end
		local tmp_path = Helpers.join_path(cache_dir, "converted_" .. vim.fn.sha256(path) .. ".png")
		if not Helpers.is_regular_file(tmp_path) then
			local magick = vim.fn.executable("magick") == 1 and "magick"
				or (vim.fn.executable("convert") == 1 and "convert" or nil)
			if magick then
				vim.fn.system({ magick, path, tmp_path })
			else
				return nil
			end
		end
		return tmp_path
	end
	local ROWCOL_DIACRITICS = {
		0x0305, 0x030D, 0x030E, 0x0310, 0x0312, 0x033D, 0x033E, 0x033F, 0x0346, 0x034A, 0x034B, 0x034C,
		0x0350, 0x0351, 0x0352, 0x0357, 0x035B, 0x0363, 0x0364, 0x0365, 0x0366, 0x0367, 0x0368, 0x0369,
		0x036A, 0x036B, 0x036C, 0x036D, 0x036E, 0x036F, 0x0483, 0x0484, 0x0485, 0x0486, 0x0487, 0x0592,
		0x0593, 0x0594, 0x0595, 0x0597, 0x0598, 0x0599, 0x059C, 0x059D, 0x059E, 0x059F, 0x05A0, 0x05A1,
		0x05A8, 0x05A9, 0x05AB, 0x05AC, 0x05AF, 0x05C4, 0x0610, 0x0611, 0x0612, 0x0613, 0x0614, 0x0615,
		0x0616, 0x0617, 0x0657, 0x0658, 0x0659, 0x065A, 0x065B, 0x065D, 0x065E, 0x06D6, 0x06D7, 0x06D8,
		0x06D9, 0x06DA, 0x06DB, 0x06DC, 0x06DF, 0x06E0, 0x06E1, 0x06E2, 0x06E4, 0x06E7, 0x06E8, 0x06EB,
		0x06EC, 0x0730, 0x0732, 0x0733, 0x0735, 0x0736, 0x073A, 0x073D, 0x073F, 0x0740, 0x0741, 0x0743,
		0x0745, 0x0747, 0x0749, 0x074A, 0x07EB, 0x07EC, 0x07ED, 0x07EE, 0x07EF, 0x07F0, 0x07F1, 0x07F3,
		0x0816, 0x0817, 0x0818, 0x0819, 0x081B, 0x081C, 0x081D, 0x081E, 0x081F, 0x0820, 0x0821, 0x0822,
		0x0823, 0x0825, 0x0826, 0x0827, 0x0829, 0x082A, 0x082B, 0x082C, 0x082D, 0x0951, 0x0953, 0x0954,
		0x0F82, 0x0F83, 0x0F86, 0x0F87, 0x135D, 0x135E, 0x135F, 0x17DD, 0x193A, 0x1A17, 0x1A75, 0x1A76,
		0x1A77, 0x1A78, 0x1A79, 0x1A7A, 0x1A7B, 0x1A7C, 0x1B6B, 0x1B6D, 0x1B6E, 0x1B6F, 0x1B70, 0x1B71,
		0x1B72, 0x1B73, 0x1CD0, 0x1CD1, 0x1CD2, 0x1CDA, 0x1CDB, 0x1CE0, 0x1DC0, 0x1DC1, 0x1DC3, 0x1DC4,
		0x1DC5, 0x1DC6, 0x1DC7, 0x1DC8, 0x1DC9, 0x1DCB, 0x1DCC, 0x1DD1, 0x1DD2, 0x1DD3, 0x1DD4, 0x1DD5,
		0x1DD6, 0x1DD7, 0x1DD8, 0x1DD9, 0x1DDA, 0x1DDB, 0x1DDC, 0x1DDD, 0x1DDE, 0x1DDF, 0x1DE0, 0x1DE1,
		0x1DE2, 0x1DE3, 0x1DE4, 0x1DE5, 0x1DE6, 0x1DFE, 0x20D0, 0x20D1, 0x20D4, 0x20D5, 0x20D6, 0x20D7,
		0x20DB, 0x20DC, 0x20E1, 0x20E7, 0x20E9, 0x20F0, 0x2CEF, 0x2CF0, 0x2CF1, 0x2DE0, 0x2DE1, 0x2DE2,
		0x2DE3, 0x2DE4, 0x2DE5, 0x2DE6, 0x2DE7, 0x2DE8, 0x2DE9, 0x2DEA, 0x2DEB, 0x2DEC, 0x2DED, 0x2DEE,
		0x2DEF, 0x2DF0, 0x2DF1, 0x2DF2, 0x2DF3, 0x2DF4, 0x2DF5, 0x2DF6, 0x2DF7, 0x2DF8, 0x2DF9, 0x2DFA,
		0x2DFB, 0x2DFC, 0x2DFD, 0x2DFE, 0x2DFF, 0xA66F, 0xA67C, 0xA67D, 0xA6F0, 0xA6F1, 0xA8E0, 0xA8E1,
		0xA8E2, 0xA8E3, 0xA8E4, 0xA8E5, 0xA8E6, 0xA8E7, 0xA8E8, 0xA8E9, 0xA8EA, 0xA8EB, 0xA8EC, 0xA8ED,
		0xA8EE, 0xA8EF, 0xA8F0, 0xA8F1, 0xAAB0, 0xAAB2, 0xAAB3, 0xAAB7, 0xAAB8, 0xAABE, 0xAABF, 0xAAC1,
		0xFE20, 0xFE21, 0xFE22, 0xFE23, 0xFE24, 0xFE25, 0xFE26, 0x10A0F, 0x10A38, 0x1D185, 0x1D186, 0x1D187,
		0x1D188, 0x1D189, 0x1D1AA, 0x1D1AB, 0x1D1AC, 0x1D1AD, 0x1D242, 0x1D243, 0x1D244,
	}
	local function diacritic(n)
		return vim.fn.nr2char(ROWCOL_DIACRITICS[(n % #ROWCOL_DIACRITICS) + 1], true)
	end
	local PH = "\xF4\x8E\xBB\xAE"
	local function get_image_dimensions(path)
		local f = io.open(path, "rb")
		if not f then return nil, nil end
		local header = f:read(24)
		if not header or #header < 24 then f:close(); return nil, nil end
		if header:sub(2, 4) == "PNG" then
			f:close()
			local w = string.byte(header, 17) * 16777216 + string.byte(header, 18) * 65536 + string.byte(header, 19) * 256 + string.byte(header, 20)
			local h = string.byte(header, 21) * 16777216 + string.byte(header, 22) * 65536 + string.byte(header, 23) * 256 + string.byte(header, 24)
			return w, h
		end
		if string.byte(header, 1) == 0xFF and string.byte(header, 2) == 0xD8 then
			f:seek("set", 2)
			local data = f:read("*a")
			f:close()
			local i = 1
			while i < #data - 8 do
				if string.byte(data, i) ~= 0xFF then
					i = i + 1
				else
					local marker = string.byte(data, i + 1)
					if marker == 0xC0 or marker == 0xC1 or marker == 0xC2 or marker == 0xC3 then
						local h = string.byte(data, i + 5) * 256 + string.byte(data, i + 6)
						local w = string.byte(data, i + 7) * 256 + string.byte(data, i + 8)
						return w, h
					elseif marker == 0xD9 or marker == 0xDA then
						break
					else
						local len = string.byte(data, i + 2) * 256 + string.byte(data, i + 3)
						i = i + 2 + len
					end
				end
			end
			return nil, nil
		end
		f:close()
		return nil, nil
	end
	local function transmit(id, path, cols, rows)
		local key = id .. ":" .. cols .. "x" .. rows
		if transmitted[key] then return end
		local abs_path = Helpers.resolve_path(path)
		local b64 = vim.base64.encode(abs_path):gsub("%-", "+"):gsub("_", "/")
		local chunks = {}
		for i = 1, #b64, 4096 do
			table.insert(chunks, b64:sub(i, i + 4095))
		end
		for i, chunk in ipairs(chunks) do
			local ctrl
			if i == 1 then
				ctrl = string.format("a=t,f=100,t=f,i=%d,q=2,U=1,C=1,m=%d", id, (#chunks > 1 and 1 or 0))
			else
				ctrl = string.format("m=%d", (i == #chunks) and 0 or 1)
			end
			write("\x1b_G" .. ctrl .. ";" .. chunk .. "\x1b\\")
			uv.sleep(1)
		end
		transmitted[key] = true
		local control_p = string.format("a=p,i=%d,p=%d,c=%d,r=%d,q=2,U=1,C=1", id, id, cols, rows)
		write("\x1b_G" .. control_p .. "\x1b\\")
	end
	local function refresh(buf)
		if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].filetype ~= "markdown" then return end
		vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
		local win = vim.fn.bufwinid(buf)
		if win == -1 then return end
		local win_info = vim.fn.getwininfo(win)[1]
		if not win_info then return end
		local available_width = win_info.width - win_info.textoff
		local max_cols = math.max(10, available_width - 2)
		local max_rows = 20
		local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
		local total_lines = #lines
		for i, line in ipairs(lines) do
			local target_path = nil
			local local_p = line:match('%-%-%s*LOAD_IMAGE%s*=%s*"([^"]+)"%s*%-%-')
			if local_p then
				if local_p:match("^https?://") then
					target_path = fetch_remote_image(local_p, function()
						pcall(refresh, buf)
					end)
				else
					target_path = Helpers.resolve_path(vim.fn.expand(local_p))
				end
			end
			if target_path and Helpers.is_regular_file(target_path) then
				local id = image_ids[target_path]
				if not id then
					id = next_id
					next_id = next_id + 1
					image_ids[target_path] = id
				end
				local hl_name = ensure_hl(id)
				local w, h = get_image_dimensions(target_path)
				local cols, rows
				if w and h and w > 0 and h > 0 then
					local aspect = w / h
					rows = math.floor(max_cols / (aspect * 2))
					if rows > max_rows then rows = max_rows end
					cols = math.floor(rows * aspect * 2)
					if cols > max_cols then
						cols = max_cols
						rows = math.floor(cols / (aspect * 2))
					end
				else
					cols = max_cols
					rows = max_rows
				end
				cols, rows = math.max(1, cols), math.max(1, rows)
				local png_path = prepare_image(target_path)
				if png_path and Helpers.is_regular_file(png_path) then
					transmit(id, png_path, cols, rows)
					local virt = {}
					for r = 0, rows - 1 do
						local row_d = diacritic(r)
						local cells = {}
						for c = 0, cols - 1 do
							cells[#cells + 1] = PH .. row_d .. diacritic(c)
						end
						virt[#virt + 1] = { { table.concat(cells), hl_name } }
					end
					vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 0, { end_col = #line, conceal = "" })
					local draw_above = (i >= total_lines)
					vim.api.nvim_buf_set_extmark(buf, ns, i - 1, 0, {
						virt_lines = virt,
						virt_lines_above = draw_above,
					})
				end
			end
		end
	end
	local group = vim.api.nvim_create_augroup("LoadImageKitty", { clear = true })
	vim.api.nvim_create_autocmd(
		{ "BufReadPost", "BufEnter", "BufWritePost", "TextChanged", "InsertLeave" },
		{
			group = group,
			pattern = { "*.md", "*.markdown" },
			callback = function(ev)
				vim.schedule(function() pcall(refresh, ev.buf) end)
			end,
		}
	)
end
-- @#
-- //
MdImageLoading.setup()
-- //


-- (W.I.P)
-- cursor_animate.lua
local CursorAnimate = {
	OLDCURPOS = nil,
	NEWCURPOS = nil,
	FLOATWIN = nil,
	FLOATBUF = nil,
	TIMER = nil
}

local function screen_pos(win, pos)
	local ok, sp = pcall(vim.fn.screenpos, win, pos[1], pos[2] + 1)
	if not ok or sp.row == 0 then
		return nil
	end
	return { row = sp.row, col = sp.col }
end
local function char_under(pos)
	local line = vim.fn.getline(pos[1])
	local col = pos[2] + 1
	local ch = vim.fn.strcharpart(line, vim.fn.charidx(line, col - 1), 1)
	if ch == "" then
		ch = " "
	end
	return ch
end
local function ensure_float()
	if CursorAnimate.FLOATBUF == nil or not vim.api.nvim_buf_is_valid(CursorAnimate.FLOATBUF) then
		CursorAnimate.FLOATBUF = vim.api.nvim_create_buf(false, true)
	end
	if CursorAnimate.FLOATWIN == nil or not vim.api.nvim_win_is_valid(CursorAnimate.FLOATWIN) then
		CursorAnimate.FLOATWIN = vim.api.nvim_open_win(CursorAnimate.FLOATBUF, false, {
			relative = "editor",
			row = 0,
			col = 0,
			width = 1,
			height = 1,
			style = "minimal",
			focusable = false,
			zindex = 200,
		})
		vim.api.nvim_set_hl(0, "AnimCursor", { reverse = true })
		vim.wo[CursorAnimate.FLOATWIN].winhighlight = "Normal:AnimCursor"
	end
end
function CursorAnimate.cursor_animate()
	local win = vim.api.nvim_get_current_win()
	local cur = vim.api.nvim_win_get_cursor(0)
	if CursorAnimate.OLDCURPOS == nil then
		CursorAnimate.OLDCURPOS = cur
		return
	end
	CursorAnimate.NEWCURPOS = cur
	local from = screen_pos(win, CursorAnimate.OLDCURPOS)
	local to = screen_pos(win, CursorAnimate.NEWCURPOS)
	if from and to and (from.row ~= to.row or from.col ~= to.col) then
		ensure_float()
		vim.api.nvim_buf_set_lines(CursorAnimate.FLOATBUF, 0, -1, false, { char_under(CursorAnimate.NEWCURPOS) })
		if CursorAnimate.TIMER then
			CursorAnimate.TIMER:stop() ---@diagnostic disable-line: undefined-field
			CursorAnimate.TIMER:close() ---@diagnostic disable-line: undefined-field
			CursorAnimate.TIMER = nil
		end
		local steps = 6
		local i = 0
		CursorAnimate.TIMER = vim.uv.new_timer()
		CursorAnimate.TIMER:start(0, 16, vim.schedule_wrap(function() ---@diagnostic disable-line: undefined-field
			i = i + 1
			local t = i / steps
			local row = math.floor(from.row + (to.row - from.row) * t + 0.5)
			local col = math.floor(from.col + (to.col - from.col) * t + 0.5)
			if CursorAnimate.FLOATWIN and vim.api.nvim_win_is_valid(CursorAnimate.FLOATWIN) then
			vim.api.nvim_win_set_config(CursorAnimate.FLOATWIN, {
					relative = "editor",
					row = row - 1,
					col = col - 1,
				})
			end
			if i >= steps then
				if CursorAnimate.TIMER == nil then return end
				CursorAnimate.TIMER:stop() ---@diagnostic disable-line: undefined-field
				CursorAnimate.TIMER:close() ---@diagnostic disable-line: undefined-field
				CursorAnimate.TIMER = nil
			end
		end))
	end
	CursorAnimate.OLDCURPOS = CursorAnimate.NEWCURPOS
end
function CursorAnimate.setup()
	local cursor_animate_augroup = vim.api.nvim_create_augroup("CurAnim", { clear = true })
	vim.api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
		group = cursor_animate_augroup,
		pattern = "*",
		callback = function()
			CursorAnimate.cursor_animate()
		end
	})
end
-- @#
-- //
-- CursorAnimate.setup()
-- //


-- //
-- Toggle search highlight
vim.opt.hlsearch = false
local function toggle_hlsearch()
	vim.opt.hlsearch = not vim.opt.hlsearch:get()  ---@diagnostic disable-line: undefined-field
end
vim.keymap.set("n", "<Leader>h", toggle_hlsearch, Helpers.get_keymap_set_opts("Toggle search highlight"))
-- //


-- //
-- Keymaps
vim.keymap.set("n", "<C-l>", "<C-w>l", Helpers.get_keymap_set_opts("Move to right window"))
vim.keymap.set("n", "<C-h>", "<C-w>h", Helpers.get_keymap_set_opts("Move to left window"))
vim.keymap.set("n", "<C-k>", "<C-w>k", Helpers.get_keymap_set_opts("Move to upper window"))
vim.keymap.set("n", "<C-j>", "<C-w>j", Helpers.get_keymap_set_opts("Move to lower window"))
vim.keymap.set("n", "<Leader>n", ":next<CR>", Helpers.get_keymap_set_opts("Next file in arglist"))
vim.keymap.set("n", "<Leader>p", ":prev<CR>", Helpers.get_keymap_set_opts("Previous file in arglist"))
vim.keymap.set("n", "<Leader>bf", ":let g:netrw_banner = 1<CR>:Ex<CR>", Helpers.get_keymap_set_opts("Open netrw file explorer with banner"))
vim.keymap.set("n", "<Leader>sc", ":so ~/.config/nvim/init.lua <CR>", Helpers.get_keymap_set_opts("Source init.lua"))
vim.keymap.set("n", "<Leader>o", ":only<CR>", Helpers.get_keymap_set_opts("Close other windows"))

vim.keymap.set("n", "<Leader>q", "<C-\\><C-n>:q!<CR>", Helpers.get_keymap_set_opts("Force quit current window"))
vim.keymap.set({ "n", "v" }, "<Leader>y", '"+y', Helpers.get_keymap_set_opts("Yank to system clipboard"))
vim.keymap.set("n", "<CR>", "za", Helpers.get_keymap_set_opts("Toggle fold under cursor"))
vim.keymap.set({ "n", "v" }, "<Leader>qa", ":qa!<CR>", Helpers.get_keymap_set_opts("Force quit all windows"))
vim.keymap.set("t", "<Leader>qa", "<C-\\><C-n>:qa!<CR>", Helpers.get_keymap_set_opts("Force quit all windows from terminal"))

vim.keymap.set("n", "<Leader>s", ":%s/\\<<C-r><C-w>\\>//gI<Left><Left><Left>", Helpers.get_keymap_set_opts("Substitute word under cursor in buffer"))
vim.keymap.set("x", "<leader>s", [["vy:%s/\V<C-r>=escape(@v, '/\')<CR>//g<Left><Left>]], Helpers.get_keymap_set_opts("Substitute visual selection in buffer"))
vim.keymap.set("n", "<Leader>S", ":s/\\<<C-r><C-w>\\>//gI<Left><Left><Left>", Helpers.get_keymap_set_opts("Substitute word under cursor on line"))
vim.keymap.set("x", "<leader>S", [["vy:s/\V<C-r>=escape(@v, '/\')<CR>//<Left><Left>]], Helpers.get_keymap_set_opts("Substitute visual selection on line"))


local function visual_wrap(left, right)
	return function()
		local m = vim.api.nvim_get_mode().mode
		local map = {
			v = "c"..left..'<C-r>"'..right.."<Esc>",
			V = [[:s/\%V.*\%V/]]..left.."&"..right..[[/g<CR>]],
			["\22"] = "c"..left..'<C-r>"'..right.."<Esc>",
		}
		return map[m]
	end
end
vim.keymap.set("n", '<Leader>"', ':s/\\<<C-r><C-w>\\>/"<C-r><C-w>"/ <CR>', Helpers.get_keymap_set_opts('Wrap word under cursor in double quotes'))
vim.keymap.set("x", '<leader>"', visual_wrap('"', '"'), Helpers.get_keymap_set_opts('Wrap visual selection in double quotes', { expr = true }))
vim.keymap.set("n", "<Leader>'", ":s/\\<<C-r><C-w>\\>/'<C-r><C-w>'/ <CR>", Helpers.get_keymap_set_opts("Wrap word under cursor in single quotes"))
vim.keymap.set("x", "<leader>'", visual_wrap("'", "'"), Helpers.get_keymap_set_opts("Wrap visual selection in single quotes", { expr = true }))
vim.keymap.set("n", "<Leader>{", ":s/\\<<C-r><C-w>\\>/{<C-r><C-w>}/ <CR>", Helpers.get_keymap_set_opts("Wrap word under cursor in curly braces"))
vim.keymap.set("x", "<leader>{", visual_wrap("{", "}"), Helpers.get_keymap_set_opts("Wrap visual selection in curly braces", { expr = true }))
vim.keymap.set("n", "<Leader>}", ":s/\\<<C-r><C-w>\\>/{<C-r><C-w>}/ <CR>", Helpers.get_keymap_set_opts("Wrap word under cursor in curly braces"))
vim.keymap.set("x", "<leader>}", visual_wrap("{", "}"), Helpers.get_keymap_set_opts("Wrap visual selection in curly braces", { expr = true }))
vim.keymap.set("n", "<Leader>(", ":s/\\<<C-r><C-w>\\>/(<C-r><C-w>)/ <CR>", Helpers.get_keymap_set_opts("Wrap word under cursor in parentheses"))
vim.keymap.set("x", "<leader>(", visual_wrap("(", ")"), Helpers.get_keymap_set_opts("Wrap visual selection in parentheses", { expr = true }))
vim.keymap.set("n", "<Leader>)", ":s/\\<<C-r><C-w>\\>/(<C-r><C-w>)/ <CR>", Helpers.get_keymap_set_opts("Wrap word under cursor in parentheses"))
vim.keymap.set("x", "<leader>)", visual_wrap("(", ")"), Helpers.get_keymap_set_opts("Wrap visual selection in parentheses", { expr = true }))
vim.keymap.set("n", "<Leader>[", ":s/\\<<C-r><C-w>\\>/[<C-r><C-w>]/ <CR>", Helpers.get_keymap_set_opts("Wrap word under cursor in square brackets"))
vim.keymap.set("x", "<leader>[", visual_wrap("[", "]"), Helpers.get_keymap_set_opts("Wrap visual selection in square brackets", { expr = true }))
vim.keymap.set("n", "<Leader>]", ":s/\\<<C-r><C-w>\\>/[<C-r><C-w>]/ <CR>", Helpers.get_keymap_set_opts("Wrap word under cursor in square brackets"))
vim.keymap.set("x", "<leader>]", visual_wrap("[", "]"), Helpers.get_keymap_set_opts("Wrap visual selection in square brackets", { expr = true }))
-- //
