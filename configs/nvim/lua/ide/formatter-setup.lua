require("formatter").setup({
	-- https://github.com/mhartington/formatter.nvim/tree/master/lua/formatter
	filetype = {
		nix = {
			-- nixpkgs-fmt
			function()
				return {
					exe = "nixpkgs-fmt",
					args = { "--" },
					stdin = true,
				}
			end,
		},
		json = {
			require("formatter.filetypes.json").fixjson,
		},
		markdown = {
			function()
				return {
					exe = "mdformat",
					args = { "--wrap 80", "--number", "-" },
					stdin = true,
				}
			end,
		},
		xml = {
			function()
				return {
					exe = "xmllint",
					args = { "--format", "-" },
					stdin = true,
				}
			end,
		},
		html = {
			require("formatter.filetypes.html").prettier,
		},
		svg = {
			require("formatter.filetypes.xml").xmllint,
		},
		lua = {
			-- "formatter.filetypes.lua" defines default configurations for the
			-- "lua" filetype
			require("formatter.filetypes.lua").stylua,
		},
		terraform = {
			require("formatter.filetypes.terraform").terraformfmt,
		},
		typescript = {
			require("formatter.defaults.prettier"),
		},
		javascript = {
			require("formatter.defaults.prettier"),
		},
		vue = {
			require("formatter.defaults.prettier"),
		},
		svelte = {
			require("formatter.defaults.prettier"),
		},
		python = {
			require("formatter.filetypes.python").ruff,
		},
		java = {
			function()
				return {
					exe = "palantir-java-format",
					args = { "--palantir", "-" },
					stdin = true,
				}
			end,
		},
		typst = {
			function()
				return {
					exe = "typstyle",
					stdin = true,
				}
			end,
		},
		rust = {
			require("formatter.filetypes.rust").rustfmt,
		},
		toml = { -- align_entries was not an available option, so had to do it manually
			function()
				return {
					exe = "taplo",
					args = {
						"fmt",
						"--option align_entries=true",
						"-",
					},
					stdin = true,
				}
			end,
		},
		sh = {
			function()
				return {
					exe = "shfmt",
					stdin = true,
				}
			end,
		},
	},
})

-- Key mapping to manually trigger formatting
vim.api.nvim_set_keymap(
	"n",
	"<leader>ll",
	":<c-u>Format<CR>",
	{ noremap = true, silent = true, desc = "Formats the buffer's content" }
)

-- Java: format only the selected lines. formatter.nvim would pipe just the
-- selection to the formatter, which cannot parse a fragment, so send the whole
-- buffer and restrict the formatter with --lines instead.
local function java_format_lines(first, last)
	if vim.fn.executable("palantir-java-format") == 0 then
		vim.notify("palantir-java-format is not on PATH", vim.log.levels.ERROR)
		return
	end
	local buf = vim.api.nvim_get_current_buf()
	local input = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n"

	-- Import cleanup always covers the whole file, so turn it off to keep the edit within the range.
	local cmd = {
		"palantir-java-format",
		"--palantir",
		"--skip-removing-unused-imports",
		"--skip-sorting-imports",
		"--lines",
		first .. ":" .. last,
		"-",
	}
	local result = vim.system(cmd, { stdin = input, text = true }):wait()
	if result.code ~= 0 then
		vim.notify(result.stderr, vim.log.levels.ERROR)
		return
	end

	local view = vim.fn.winsaveview()
	local output = vim.split(result.stdout, "\n", { trimempty = true })
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, output)
	vim.fn.winrestview(view)
end

vim.keymap.set("x", "<leader>ll", function()
	local first, last = vim.fn.line("v"), vim.fn.line(".")
	if first > last then
		first, last = last, first
	end
	vim.cmd("normal! \27") -- leave visual mode so the range is usable

	if vim.bo.filetype == "java" then
		java_format_lines(first, last)
	else
		vim.cmd(first .. "," .. last .. "Format")
	end
end, { silent = true, desc = "Formats selected content" })
