-- Run by start.sh and start.ps1 inside a started Neovim, after the plugins and parsers are
-- installed. Prints what is wrong to stderr and quits with status 1, or quits with 0.
--
--   EXPECTED_PROFILE  "core" or "full"
--   EXPECTED_PARSERS  parsers that must load, separated by spaces

local problems = {}
local function expect(condition, description)
	if not condition then
		table.insert(problems, description)
	end
end

local options = require("dotfiles.options")
expect(
	options.profile == vim.env.EXPECTED_PROFILE,
	"profile is " .. options.profile .. ", expected " .. tostring(vim.env.EXPECTED_PROFILE)
)

for parser in (vim.env.EXPECTED_PARSERS or ""):gmatch("%S+") do
	local loaded, error_message = pcall(vim.treesitter.language.add, parser)
	expect(loaded, "parser " .. parser .. " does not load: " .. tostring(error_message))
end

-- Highlighting starts for a file whose parser is installed ...
local scratch_dir = vim.fn.tempname()
vim.fn.mkdir(scratch_dir, "p")
local function open(file_name, text)
	local path = scratch_dir .. "/" .. file_name
	vim.fn.writefile({ text }, path)
	local opened, error_message = pcall(vim.cmd, "silent edit " .. vim.fn.fnameescape(path))
	expect(opened, "opening " .. file_name .. " fails: " .. tostring(error_message))
	return vim.api.nvim_get_current_buf()
end
local json_buffer = open("check.json", '{ "key": [1, 2] }')
expect(vim.treesitter.highlighter.active[json_buffer] ~= nil, "no tree-sitter highlighting in a json buffer")

-- ... and a file whose parser is missing opens quietly. A name no parser exists for.
open("check.unknown-language", "text")
vim.bo.filetype = "dotfiles-check-no-parser"
expect(vim.v.errmsg == "", "an error message after opening files: " .. vim.v.errmsg)

if #problems > 0 then
	io.stderr:write("check.lua:\n  " .. table.concat(problems, "\n  ") .. "\n")
	vim.cmd("cquit 1")
end
vim.cmd("quitall!")
