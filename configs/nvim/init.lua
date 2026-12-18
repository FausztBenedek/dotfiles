-- To build nvim:
--
-- (the nix shell command does not work for some reason?)
-- nix-shell -p cmake gettext libtool automake ninja
-- make CMAKE_BUILD_TYPE=RelWithDebInfo  CMAKE_C_COMPILER=/opt/homebrew/opt/llvm/bin/clang  CMAKE_CXX_COMPILER=clang++=/opt/homebrew/opt/llvm/bin/clang++
-- sudo make install
--
-- And then to run it:
--
-- XDG_CONFIG_HOME=$(pwd)/config XDG_DATA_HOME=$(pwd)/data build/bin/nvim

if vim.fn.has("nvim-0.12") == 0 then
	vim.notify(
		"This config needs Neovim 0.12 or newer (this is " .. tostring(vim.version()) .. "); nothing is configured.",
		vim.log.levels.WARN
	)
	return
end

local dotfiles_options = require("dotfiles.options")
local is_full_profile = dotfiles_options.profile == "full"

------ OPTIONS ------
vim.g.mapleader = " "

-- line numbers
vim.opt.relativenumber = true -- show relative line numbers
vim.opt.number = true -- shows absolute line number on cursor line (when relative number is on)

-- tabs & indentation
vim.opt.tabstop = 2 -- 2 spaces for tabs (prettier default)
vim.opt.shiftwidth = 2 -- 2 spaces for indent width
vim.opt.expandtab = true -- expand tab to spaces
vim.opt.autoindent = true -- copy indent-- Create an autocommand group

vim.opt.wrap = false
vim.opt.ignorecase = true -- ignore case when searching
vim.opt.smartcase = true -- if you include mixed case in your search, assumes you want case-sensitive

vim.opt.diffopt = {
	"internal",
	"vertical",
	"algorithm:histogram",
	"hiddenoff",
	"iwhite",
	"filler",
	"closeoff",
	"indent-heuristic",
	"inline:word",
	"linematch:60",
}
vim.opt.splitright = true -- split vertical window to the right
vim.opt.splitbelow = true -- split horizontal window to the bottom

-- turn off swapfile
vim.opt.swapfile = false

-- Highlight the current line where the cursor is currently
vim.opt.cursorline = true
vim.opt.clipboard:append("unnamedplus") -- use system clipboard as default register

------ CORE KEYMAPS ------
vim.keymap.set(
	"n",
	"<leader><leader><leader>",
	":<c-u>source<CR>",
	{ noremap = true, silent = true, desc = "Sourcing the configuration" }
) -- Disables highlight
vim.keymap.set("n", "<Esc>", ":<c-u>nohlsearch<CR>", { noremap = true, silent = true }) -- Disables highlight
vim.keymap.set("n", "<C-q>", ":<c-u>q<CR>", { noremap = true, silent = true })
vim.keymap.set("n", "<C-b>", ":<c-u>Bdelete<CR>", { noremap = true, silent = true })
vim.keymap.set("t", "<C-t>", "<C-\\><C-n>", { noremap = false, silent = true })
vim.keymap.set("t", "<C-q>", "<C-\\><C-n>:<c-u>q!<cr>", { noremap = false, silent = true })
vim.keymap.set("t", "<C-b>", "<C-\\><C-n>:<c-u>bd!<cr>", { noremap = false, silent = true })
vim.keymap.set("n", "<C-t>", ":<c-u>25 sp | term<cr>i", { noremap = false, silent = true })

vim.keymap.set("n", "<C-n>", ":<c-u>tabn<cr>", { noremap = true, silent = true })
vim.keymap.set("n", "<C-p>", ":<c-u>tabp<cr>", { noremap = true, silent = true })

vim.keymap.set("n", "<C-w><C-h>", "<C-w>H", { noremap = true, silent = true })
vim.keymap.set("n", "<C-w><C-j>", "<C-w>J", { noremap = true, silent = true })
vim.keymap.set("n", "<C-w><C-k>", "<C-w>K", { noremap = true, silent = true })
vim.keymap.set("n", "<C-w><C-l>", "<C-w>L", { noremap = true, silent = true })

vim.keymap.set("n", "<C-S-h>", "2<C-w><", { noremap = true, silent = true })
vim.keymap.set("n", "<C-S-j>", "2<C-w>+", { noremap = true, silent = true })
vim.keymap.set("n", "<C-S-k>", "2<C-w>-", { noremap = true, silent = true })
vim.keymap.set("n", "<C-S-l>", "2<C-w>>", { noremap = true, silent = true })

vim.keymap.set("n", "<C-h>", "<C-w>h", { noremap = true, silent = true })
vim.keymap.set("n", "<C-j>", "<C-w>j", { noremap = true, silent = true })
vim.keymap.set("n", "<C-k>", "<C-w>k", { noremap = true, silent = true })
vim.keymap.set("n", "<C-l>", "<C-w>l", { noremap = true, silent = true })
vim.keymap.set("n", "<D-l>", "<C-w>l", { noremap = true, silent = true })

vim.keymap.set("t", "<C-w>", "<C-\\><C-n>", { noremap = true, silent = true })
vim.keymap.set("t", "<C-n>", "<C-\\><C-n>:tabn<cr>", { noremap = true, silent = true })
vim.keymap.set("t", "<C-p>", "<C-\\><C-n>:tabp<cr>", { noremap = true, silent = true })
vim.keymap.set("t", "<C-h>", "<C-\\><C-n><C-w>h", { noremap = true, silent = true })
vim.keymap.set("t", "<C-j>", "<C-\\><C-n><C-w>j", { noremap = true, silent = true })
vim.keymap.set("t", "<C-k>", "<C-\\><C-n><C-w>k", { noremap = true, silent = true })
vim.keymap.set("t", "<C-l>", "<C-\\><C-n><C-w>l", { noremap = true, silent = true })

vim.keymap.set("n", "<C-d>", "mJA;<esc>`J", { noremap = true, silent = true })
vim.keymap.set("n", "<C-,>", "mJA,<esc>`J", { noremap = true, silent = true })
vim.keymap.set("i", "<C-d>", "<esc>mJA;<esc>`J", { noremap = true, silent = true })
vim.keymap.set("i", "<C-,>", "<esc>mJA,<esc>`J", { noremap = true, silent = true })

vim.keymap.set(
	"n",
	"<leader>sfj",
	":<c-u>set filetype=json<cr>:<c-u>set modifiable<cr>",
	{ noremap = true, silent = true, desc = ":set filetype=json" }
)
vim.keymap.set(
	"n",
	"<leader>sfx",
	":<c-u>set filetype=xml<cr>:<c-u>set modifiable<cr>",
	{ noremap = true, silent = true, desc = ":set filetype=xml" }
)
vim.keymap.set(
	"n",
	"<leader>sfl",
	":<c-u>set filetype=log<cr>",
	{ noremap = true, silent = true, desc = ":set filetype=log" }
)
vim.keymap.set(
	"n",
	"<leader>sfm",
	":<c-u>set filetype=markdown<cr>:<c-u>set modifiable<cr>",
	{ noremap = true, silent = true, desc = ":set filetype=markdown" }
)

local function transform_visual_selection(cmd)
	local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
	vim.api.nvim_feedkeys(esc, "x", false) -- '< means previous, and not necessarily current selection, so exiting to normal mode sets the mark in '<
	local start_pos = vim.fn.getpos("'<")
	local end_pos = vim.fn.getpos("'>")
	local start_line, start_col = start_pos[2], start_pos[3]
	local end_line, end_col = end_pos[2], end_pos[3]
	local lines = vim.api.nvim_buf_get_text(0, start_line - 1, start_col - 1, end_line - 1, end_col, {})
	local input = table.concat(lines, "\n")
	local output = vim.fn.system(cmd, input)
	local replacement = vim.split(output:gsub("\n$", ""), "\n")
	vim.api.nvim_buf_set_text(0, start_line - 1, start_col - 1, end_line - 1, end_col, replacement)
end

vim.keymap.set("v", "<leader>ue", function()
	transform_visual_selection({
		"python3",
		"-c",
		"import sys, urllib.parse; print(urllib.parse.quote(sys.stdin.read().strip()))",
	})
end, { desc = "URL encode selection" })

vim.keymap.set("v", "<leader>ud", function()
	transform_visual_selection({
		"python3",
		"-c",
		"import sys, urllib.parse; print(urllib.parse.unquote(sys.stdin.read().strip()))",
	})
end, { desc = "URL decode selection" })

vim.keymap.set("n", "<leader>yP", function()
	local raw

	-- Prefer Oil dir when in an Oil buffer
	local ok, oil = pcall(require, "oil")
	if ok then
		raw = oil.get_current_dir()
	end

	-- Fallback: current buffer full path (dir + filename)
	if not raw then
		local bufname = vim.api.nvim_buf_get_name(0)
		if bufname ~= "" then
			raw = vim.fn.fnamemodify(bufname, ":p") -- full path including filename
		end
	end

	if not raw then
		vim.notify("No path available", vim.log.levels.WARN)
		return
	end

	-- Escape for shell usage (handles spaces, quotes, etc.)
	local escaped = vim.fn.shellescape(raw)

	vim.fn.setreg("+", escaped)
	vim.notify("Copied: " .. escaped)
end, { desc = "Copy current full path" })

vim.keymap.set("n", "<leader>yp", function()
	local filepath = vim.api.nvim_buf_get_name(0)
	if filepath == "" then
		vim.notify("No file available", vim.log.levels.WARN)
		return
	end

	filepath = vim.fn.fnamemodify(filepath, ":p")
	local base = vim.fn.getcwd()
	local relative = vim.fs.relpath(base, filepath)

	if not relative or relative == "../" or relative:match("^%.%./") then
		local dir = vim.fs.dirname(filepath)
		while dir do
			if vim.fn.isdirectory(dir .. "/.git") == 1 then
				base = dir
				break
			end
			local parent = vim.fs.dirname(dir)
			if parent == dir then
				break
			end
			dir = parent
		end
		relative = vim.fs.relpath(base, filepath)
	end

	vim.fn.setreg("+", relative or filepath)
	vim.notify("Copied: " .. (relative or filepath))
end, { desc = "Copy file path relative to pwd or git root" })

vim.keymap.set("n", "<leader>yf", function()
	local filename = vim.fn.expand("%:t")
	if filename == "" then
		vim.notify("No file available", vim.log.levels.WARN)
		return
	end
	vim.fn.setreg("+", filename)
	vim.notify("Copied: " .. filename)
end, { desc = "Copy file name" })

vim.keymap.set("n", "<leader>yj", function()
	local ok, navic = pcall(require, "nvim-navic")

	if not ok or not navic.is_available() then
		vim.notify("No JSON path available", vim.log.levels.WARN)
		return
	end

	local path = navic.get_location()

	-- copy to system clipboard
	vim.fn.setreg("+", path)

	vim.notify("Copied JSON path: " .. path)
end, { desc = "Copy JSON path to clipboard" })

local function find_nix_importers()
	local filename = vim.fn.expand("%:t")
	if filename == "" then
		vim.notify("No file in current buffer", vim.log.levels.WARN)
		return
	end

	-- Escape the dot so rg treats it as a literal in the regex
	local pattern = "import.*/" .. filename:gsub("%.", "\\.")

	local output = vim.fn.systemlist({ "rg", "--vimgrep", "--type", "nix", pattern })

	if #output == 0 then
		vim.notify("No importers found for " .. filename, vim.log.levels.INFO)
		return
	end

	-- Parse rg's vimgrep format:  path:line:col:text
	local items = {}
	for _, line in ipairs(output) do
		local file, lnum, col, text = line:match("^(.-):(%d+):(%d+):(.*)$")
		if file then
			table.insert(items, {
				filename = file,
				lnum = tonumber(lnum),
				col = tonumber(col),
				text = text,
			})
		end
	end

	vim.fn.setqflist({}, "r", { title = "Importers of " .. filename, items = items })
	vim.cmd("copen")
end

vim.api.nvim_create_autocmd("FileType", {
	group = vim.api.nvim_create_augroup("NixTools", { clear = true }),
	pattern = "nix",
	callback = function()
		vim.keymap.set("n", "gsf", find_nix_importers, {
			buffer = true,
			desc = "Find nix files that import this one",
		})
	end,
})

-- English keyboard similarity maps
if dotfiles_options.hungarian_keys then
	vim.api.nvim_set_keymap("n", "ú", "]", { noremap = false, silent = true }) -- must remain nvim_set_keymap, other does not work
	vim.api.nvim_set_keymap("n", "ő", "[", { noremap = false, silent = true })
end
vim.keymap.set("n", "-", "/", { noremap = false, silent = true })
vim.keymap.set("n", "<C-y>", ":<c-u>normal! <cr>", { noremap = false, silent = true }) -- <C-a> (the original increment) is mapped on the system level to enter the tiling windon manager mode

------ PLUGINS ------
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazypath) then
	vim.fn.system({
		"git",
		"clone",
		"--filter=blob:none",
		"https://github.com/folke/lazy.nvim.git",
		"--branch=stable", -- latest stable release
		lazypath,
	})
end
vim.opt.rtp:prepend(lazypath)

-- Each profile has its own lockfile: lazy drops the plugins a profile does not use from it.
-- A config in a read-only place (the copy in the nix store) cannot write its lockfile, so the lockfile
-- is seeded into the state directory once and lazy writes there.
local lockfile = vim.fn.stdpath("config") .. (is_full_profile and "/lazy-lock.json" or "/lazy-lock-core.json")
local lockfile_is_writable = vim.fn.filewritable(lockfile) == 1
	or (vim.fn.filereadable(lockfile) == 0 and vim.fn.filewritable(vim.fn.stdpath("config")) == 2)
if not lockfile_is_writable then
	local state_lockfile = vim.fn.stdpath("state") .. "/lazy-lock.json"
	if vim.fn.filereadable(state_lockfile) == 0 and vim.fn.filereadable(lockfile) == 1 then
		vim.fn.mkdir(vim.fn.stdpath("state"), "p")
		vim.fn.writefile(vim.fn.readfile(lockfile), state_lockfile)
	end
	lockfile = state_lockfile
end
local opts = { lockfile = lockfile }
-- With the nix packages, the parsers and nvim-treesitter come from nix. Without them, lazy installs
-- nvim-treesitter (see the plugin list below) and the parsers are built on first start.
local treesitter_from_nix = vim.env.TREESITTER_PARSERS ~= nil and vim.env.TREESITTER_PARSERS ~= ""
-- Make nvim-treesitter Lua modules (loaded from nix) visible before lazy's cache loader runs
if vim.env.NIX_MANAGED_NEOVIM_PLUGINS then
	package.path = vim.env.NIX_MANAGED_NEOVIM_PLUGINS
		.. "/lua/?.lua;"
		.. vim.env.NIX_MANAGED_NEOVIM_PLUGINS
		.. "/lua/?/init.lua;"
		.. package.path
end
local plugins = {
	-- Theme
	{ "https://github.com/projekt0n/github-nvim-theme" },
	{ "https://github.com/nvim-lualine/lualine.nvim" },
	-- Plugins that are just added (no setup function needed)
	{ "https://github.com/itchyny/vim-qfedit" },
	{ "https://github.com/tpope/vim-surround" },
	{ "https://github.com/folke/which-key.nvim" },
	{ "https://github.com/tpope/vim-repeat" },
	{ "https://github.com/famiu/bufdelete.nvim" },
	{ "https://github.com/junegunn/vim-peekaboo" },
	{ "https://github.com/nvim-lua/plenary.nvim" }, -- neotest and buffer_manager depend on this
	{ "https://github.com/nvim-mini/mini.icons" }, -- oil.nvim depends on this
	{ "https://github.com/nvim-tree/nvim-web-devicons" }, -- oil.nvim depends on this
	{ "https://github.com/norcalli/nvim-colorizer.lua" },
	{
		"https://github.com/carderne/pi-nvim",
		config = function()
			require("pi-nvim").setup({ set_default_keymaps = false })
		end,
		keys = {
			{ "<leader>ps", "<cmd>PiSendSelection<cr><cr>", mode = "v", desc = "Send selection to Pi" },
			{ "<leader>pb", "<cmd>PiSendBuffer<cr><cr>", mode = "n", desc = "Send buffer to Pi" },
		},
	},

	-- Plugins needing configuration (at least a setup function)
	{ "https://github.com/chiedo/vim-case-convert" },
	{ "https://github.com/lukas-reineke/indent-blankline.nvim" },
	{ "https://github.com/nvim-mini/mini.pick" },
	{ "https://github.com/stevearc/oil.nvim" },
	{ "https://github.com/windwp/nvim-autopairs" },
	{ "https://github.com/justinmk/vim-sneak" },
	{ "https://github.com/machakann/vim-highlightedyank" },
	{ "https://github.com/j-morano/buffer_manager.nvim" },
	{ "https://github.com/SmiteshP/nvim-navic" },

	--formatter-setup
	{ "https://github.com/mhartington/formatter.nvim" },

	-- git-setup
	{ "https://github.com/tpope/vim-fugitive" },
	{ "https://github.com/lewis6991/gitsigns.nvim" },
	{ "https://github.com/sindrets/diffview.nvim" },

	--runner-setup
	{ "https://github.com/stevearc/overseer.nvim.git" },
}

-- nvim-treesitter is installed by nix when TREESITTER_PARSERS is set. The plugin does not support lazy-loading.
if not treesitter_from_nix then
	table.insert(plugins, { "nvim-treesitter/nvim-treesitter", branch = "main", lazy = false, build = ":TSUpdate" })
end

-- Language servers, completion, debugging, tests, markdown preview and Java/Kotlin: full profile (nix) only.
if is_full_profile then
	vim.list_extend(plugins, {
		-- Live Markdown preview in the browser (including Mermaid diagrams).
		{
			name = "markdown-preview.nvim",
			dir = vim.env.MARKDOWN_PREVIEW_PATH,
			ft = { "markdown" },
			cmd = { "MarkdownPreview", "MarkdownPreviewStop", "MarkdownPreviewToggle" },
			keys = {
				{ "<leader>mp", "<cmd>MarkdownPreviewToggle<cr>", desc = "Toggle Markdown preview", ft = "markdown" },
			},
			init = function()
				vim.g.mkdp_auto_start = 0
				vim.g.mkdp_auto_close = 1
				vim.g.mkdp_filetypes = { "markdown" }
			end,
		},

		--lsp-setup
		{ "https://github.com/neovim/nvim-lspconfig" },
		{
			-- Installed from nix, and the environment variable is also filled by the wrapper
			name = "blink.cmp",
			dir = vim.env.BLINK_CMP_PATH,
		},

		--test-setup
		{ "https://github.com/antoinemadec/FixCursorHold.nvim" },
		{ "https://github.com/nvim-neotest/nvim-nio" },
		{ "https://github.com/nvim-neotest/neotest" },
		{ "https://github.com/nvim-neotest/neotest-python" },

		--dap-setup
		{ "https://github.com/mfussenegger/nvim-dap" },
		{ "https://github.com/mfussenegger/nvim-dap-python" },
		{ "https://github.com/rcarriga/nvim-dap-ui" },
		{ "https://github.com/theHamsta/nvim-dap-virtual-text" },
	})

	-- Java and Kotlin through JetBrains' intellij-server. Must load at startup (no ft lazy-loading),
	-- the project import starts from the build file before any source file is open.
	-- The first start asks for region, EULA and usage statistics (set accept_eula/region/data_sharing to skip).
	if dotfiles_options.java then
		table.insert(plugins, {
			"JetBrains/intellij-lsp.nvim",
			dependencies = { "mfussenegger/nvim-dap" },
			opts = {
				-- The default <leader> maps would shadow overseer, dap and hover maps in Java/Kotlin buffers
				keymaps = { prefix = "," },
				-- Keep the colorscheme configured in this file instead of the bundled islands-dark
				colorscheme = false,
			},
		})
	end
end

require("lazy").setup(plugins, opts)

------ THEME ------
require("github-theme").setup({})
vim.cmd("colorscheme github_light_high_contrast")

-- Diff highlights: keep syntax fg, only tint the background
vim.api.nvim_set_hl(0, "DiffAdd", { bg = "#d4f5d4" })
vim.api.nvim_set_hl(0, "DiffDelete", { bg = "#ffd4d4" })
vim.api.nvim_set_hl(0, "DiffChange", { bg = "#fff0c4" })
vim.api.nvim_set_hl(0, "DiffText", { bg = "#ffd166", bold = true })
vim.api.nvim_set_hl(0, "DiffTextAdd", { bg = "#d4f5d4", bold = true })

-- Set background transparent
vim.api.nvim_set_hl(0, "Normal", { ctermbg = "NONE", bg = "NONE" })

-- https://github.com/nvim-lualine/lualine.nvim
require("lualine").setup({
	tabline = {
		lualine_a = {
			{
				"tabs",
				mode = 1, -- 0 = tab number, 1 = tab name, 2 = number + name
				max_length = vim.o.columns,
				use_mode_colors = true,
			},
		},
	},
})
-- Rename current tab (empty argument clears the name)
vim.keymap.set("n", "<leader>tr", ":LualineRenameTab ", { noremap = true, desc = "Rename tab" })

-- https://github.com/chiedo/vim-case-convert
vim.keymap.set("v", ",vc-", ":CamelToHyphen<CR>a", { noremap = false, silent = true, desc = "CamelToDash" })
vim.keymap.set("v", ",vc_", ":CamelToSnake<CR>a", { noremap = false, silent = true, desc = "CamelToSnake" })
vim.keymap.set("v", ",v-c", ":HyphenToCamel<CR>a", { noremap = false, silent = true, desc = "DashToCamel" })
vim.keymap.set("v", ",v-_", ":HyphenToSnake<CR>a", { noremap = false, silent = true, desc = "DashToSnake" })
vim.keymap.set("v", ",v_c", ":SnakeToCamel<CR>a", { noremap = false, silent = true, desc = "SnakeToCamel" })
vim.keymap.set("v", ",v_-", ":SnakeToHyphen<CR>a", { noremap = false, silent = true, desc = "SnakeToDash" })

-- https://github.com/lukas-reineke/indent-blankline.nvim
local hooks = require("ibl.hooks")
hooks.register(hooks.type.HIGHLIGHT_SETUP, function()
	-- create the highlight groups in the highlight setup hook, so they are reset
	-- every time the colorscheme changes
	vim.api.nvim_set_hl(0, "Indent1", { fg = "#51AFED" })
	vim.api.nvim_set_hl(0, "Indent2", { fg = "#3EB1BB" })
	vim.api.nvim_set_hl(0, "Indent3", { fg = "#3EBBA5" })
end)
require("ibl").setup({
	indent = {
		char = "┊",
		highlight = {
			"Indent1",
			"Indent2",
			"Indent3",
		},
	},
})

-- https://github.com/nvim-mini/mini.pick
require("mini.pick").setup({
	window = {
		config = function()
			local height = math.floor(0.9 * vim.o.lines)
			local width = math.floor(0.9 * vim.o.columns)
			return {
				anchor = "NW",
				height = height,
				width = width,
				row = math.floor(0.5 * (vim.o.lines - height)),
				col = math.floor(0.5 * (vim.o.columns - width)),
			}
		end,
	},
})
vim.keymap.set("n", "<leader>ff", function()
	require("mini.pick").builtin.files()
end, { noremap = false, silent = true, desc = "CamelToDash" })
vim.keymap.set("n", "<leader>fb", function()
	require("mini.pick").builtin.buffers()
end, { noremap = false, silent = true, desc = "CamelToDash" })
vim.keymap.set("n", "<leader>fs", function()
	require("mini.pick").builtin.grep()
end, { noremap = false, silent = true, desc = "CamelToDash" })

-- https://github.com/nvim-treesitter/nvim-treesitter
-- The languages are listed in treesitter-languages.json, which the nix packages read as well.
local treesitter_languages =
	vim.json.decode(table.concat(vim.fn.readfile(vim.fn.stdpath("config") .. "/treesitter-languages.json"), "\n"))

if treesitter_from_nix then
	-- The new nvim-treesitter main branch puts shared query files (html_tags, ecma, jsx, dtd)
	-- under runtime/queries/ instead of queries/. Add that subdir so inherited queries are found.
	vim.opt.runtimepath:prepend(vim.env.TREESITTER_PARSERS .. "/runtime")
	vim.g.ts_install = false
	require("nvim-treesitter").setup({
		-- Directory to install parsers and queries to
		install_dir = vim.env.TREESITTER_PARSERS,
		highlight = { enable = true },
		indent = { enable = true },
	})
else
	-- Parsers are built in the background; the FileType autocmd below only starts what is installed.
	-- Needs the tree-sitter CLI, a C compiler, curl and tar (see nvim/tools.toml).
	local installed, error_message = pcall(function()
		require("nvim-treesitter").setup({})
		require("nvim-treesitter").install(treesitter_languages)
	end)
	if not installed then
		vim.notify("nvim-treesitter: " .. tostring(error_message), vim.log.levels.WARN)
	end
end
vim.opt.foldlevelstart = 99 -- open all folds when a buffer is opened
vim.api.nvim_create_autocmd("FileType", {
	pattern = treesitter_languages,
	callback = function(args)
		-- A parser that is not installed (yet) is not an error
		local language = vim.treesitter.language.get_lang(vim.bo[args.buf].filetype) or vim.bo[args.buf].filetype
		if not pcall(vim.treesitter.language.add, language) then
			return
		end
		vim.treesitter.start()
		-- Treesitter-based folding (window-local options)
		vim.wo[0][0].foldmethod = "expr"
		vim.wo[0][0].foldexpr = "v:lua.vim.treesitter.foldexpr()"
	end,
})

-- https://github.com/stevearc/oil.nvim
require("oil").setup({
	default_file_explorer = true,
	keymaps = {
		["<C-v>"] = { "actions.select", opts = { vertical = true } },
		["<C-s>"] = { "actions.select", opts = { horizontal = true } },
		["<C-h>"] = false,
		["<C-l>"] = false,
	},
})
vim.keymap.set("n", "<c-e><c-e>", function()
	-- Using a callback, because vim.fn.getcwd() might change after startup
	vim.cmd("Oil " .. vim.fn.getcwd())
end, { noremap = true, silent = true })
vim.keymap.set("n", "<c-e><c-f>", ":<c-u>Oil<cr>", { noremap = true, silent = true })

-- https://github.com/windwp/nvim-autopairs
require("nvim-autopairs").setup({})

-- https://github.com/justinmk/vim-sneak
if dotfiles_options.hungarian_keys then
	vim.keymap.set({ "n", "x", "o" }, "ű", "<Plug>Sneak_s", { noremap = true, silent = true })
	vim.keymap.set({ "n", "x", "o" }, "Ű", "<Plug>Sneak_S", { noremap = true, silent = true })
end
vim.keymap.set({ "n", "x", "o" }, "f", "<Plug>Sneak_f", { noremap = true, silent = true })
vim.keymap.set({ "n", "x", "o" }, "F", "<Plug>Sneak_F", { noremap = true, silent = true })
vim.keymap.set({ "n", "x", "o" }, "t", "<Plug>Sneak_t", { noremap = true, silent = true })
vim.keymap.set({ "n", "x", "o" }, "T", "<Plug>Sneak_T", { noremap = true, silent = true })

-- After lazy, sneak started map `s` even if I remapped it to disable, like the docs said. After setting and removing the issue is solved
vim.keymap.set({ "n", "x", "o" }, "s", "<Plug>Sneak_s", { noremap = true, silent = true })
vim.keymap.set({ "n", "o" }, "S", "<Plug>Sneak_S", { noremap = true, silent = true })
-- remove Sneak's default maps after load
vim.keymap.del({ "n", "x", "o" }, "s")
vim.keymap.del({ "n", "o" }, "S")

-- https://github.com/machakann/vim-highlightedyank
vim.g.highlightedyank_highlight_duration = 300

-- https://github.com/j-morano/buffer_manager.nvim
require("buffer_manager").setup({
	width = 0.9,
	height = 0.9,
	show_indicators = "before",
	select_menu_item_commands = {
		v = {
			key = "<C-v>",
			command = "vsplit",
		},
		h = {
			key = "<C-s>",
			command = "split",
		},
	},
})
vim.keymap.set("n", "<leader>bb", function()
	require("buffer_manager.ui").toggle_quick_menu()
end, { noremap = true, silent = true, desc = "Toggle buffer manager menu" })
vim.keymap.set("n", "<leader>bs", function()
	require("buffer_manager.ui").save_menu_to_file()
end, { noremap = true, silent = true, desc = "Save buffer list to file" })
vim.keymap.set("n", "<leader>bl", function()
	require("buffer_manager.ui").save_menu_to_file()
end, { noremap = true, silent = true, desc = "Load buffer list from file" })

-- https://github.com/SmiteshP/nvim-navic
require("nvim-navic").setup({
	icons = {
		enabled = false,
	},
	lsp = {
		auto_attach = false,
		preference = nil,
	},
	separator = ".",
	depth_limit_indicator = "..",
	format_text = function(text)
		print(text)
		return text:gsub("%.(%d+)", "[%1]")
	end,
})
function _G.navic_path()
	local navic = require("nvim-navic")

	if not navic.is_available() then
		return ""
	end

	local path = navic.get_location()
	path = path:gsub("%.(%d+)", "[%1]")

	return path
end
vim.api.nvim_create_autocmd({ "BufWinEnter", "WinEnter" }, {
	callback = function(args)
		local bufnr = args.buf
		if vim.bo[bufnr].filetype == "json" or vim.bo[bufnr].filetype == "yaml" then
			vim.api.nvim_set_option_value("winbar", "%{%v:lua.navic_path()%}", {
				scope = "local",
				win = 0,
			})
		else
			vim.api.nvim_set_option_value("winbar", "", {
				scope = "local",
				win = 0,
			})
		end
	end,
})

require("hacky.incremental-selection")
require("hacky.change-cwd")
require("ide.git-setup")
require("ide.formatter-setup")
require("ide.runner-setup")
if is_full_profile then
	require("ide.lsp-setup")
	require("ide.dap-setup")
	require("ide.test-setup") -- Depends on runner-setup (neotest uses overseer) and dap-setup (debug strategy)
end
