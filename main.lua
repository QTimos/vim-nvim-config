local Helpers = require "helpers"
_G.Helpers = Helpers

-- Getting the os and architecture
local os_name, arch_name, os_info = Helpers.get_os()
local is_win   = (os_name == "Windows")
local is_mac   = (os_name == "Mac")
local is_linux = (os_name == "Linux")
local is_bsd   = (os_name == "BSD")
local SYS = {
	os        = os_name,
	arch      = arch_name,
	host_arch = os_info.host_arch,
	ptr_bits  = os_info.ptr_bits,
	endian    = os_info.endian,
	is_win    = is_win,
	is_mac    = is_mac,
	is_linux  = is_linux,
	is_bsd    = is_bsd,
	is_wsl    = os_info.is_wsl,
	is_unix   = (is_linux or is_mac or is_bsd),
	exe_ext   = is_win and ".exe" or "",
	lib_ext   = is_win and ".dll" or (is_mac and ".dylib" or ".so"),
	path_sep  = is_win and ";" or ":",
	dir_sep   = is_win and "\\" or "/",
}
_G.SYS = SYS

-- Bin directory for all external tools
local BinDir = Helpers.norm_path(vim.fn.stdpath("config") .. "/bin")
Helpers.mkdir_p(BinDir)
_G.BinDir = BinDir

local vim_globals_and_options = require "vim_globals_and_options"
vim_globals_and_options.setup()

local file_skeletons = require "file_skeletons"
vim.keymap.set("n", "<Leader> <Esc>", function() --KEYMAP: Insert file type spesific skeleton
		file_skeletons.insert_for_current_buf()
end, Helpers.get_keymap_set_opts("Insert filetype skeleton"))

local ft_header = require "ft_header"
vim.keymap.set("n", "<Leader><Esc>", function() --KEYMAP: Insert 42 Header
	ft_header.insert_or_update()
end, Helpers.get_keymap_set_opts("Insert 42 header"))

local file_tree = require "file_tree"
file_tree.setup()
vim.keymap.set("n", "<Leader>ft", function() --KEYMAP: Open file tree
	file_tree.open_file_tree()
end, Helpers.get_keymap_set_opts("Open file tree"))

local terminal = require "terminal"
terminal.setup()
vim.keymap.set("n", "<Leader>man", function() --KEYMAP: Open terminal with manpage for word under cursor
	local cword = vim.fn.expand('<cword>')
	if cword == "" then return end
	vim.fn.jobstart("man -w "..cword, {
		on_exit = function(_, exit_code)
			if exit_code == 0 then
				vim.schedule(function()
					terminal.toggle("man " .. cword)
				end)
			else
				vim.schedule(function()
					vim.api.nvim_echo({{ "No manual entry for " .. cword, "ErrorMsg" }}, true, {})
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
					terminal.toggle("python3 -c \"help(" .. cword .. ")\"")
				end)
			else
				vim.schedule(function()
					vim.api.nvim_echo({{ "No Python help found for " .. cword, "ErrorMsg" }}, true, {})
				end)
			end
		end
	})
end, Helpers.get_keymap_set_opts("Open terminal with pydocs for word under cursor", { noremap = true }))


local midnight_nexus = require "midnight_nexus"
midnight_nexus.color_scheme()
