-- Options of this config that only exist for Neovim. They are not part of
-- defaults/options.toml: that file holds what every tool needs, and everything
-- off by default (DESIGN.md).
--
-- Defaults are below. A machine can override them in an untracked file,
-- `~/.config/dotfiles-local/nvim.lua`, that returns a table:
--
--   return { java = false, hungarian_keys = false }
--
-- The directory can be moved with DOTFILES_LOCAL_DIR, as for the bootstrap.
local options = {
	-- Not an option of the machine file. "full" is set by the nix packages
	-- (LSP, completion, debugging, tests, markdown preview, Java and Kotlin
	-- come with them); without nix the profile is "core".
	profile = vim.env.DOTFILES_NVIM_PROFILE == "full" and "full" or "core",
	-- Java and Kotlin through intellij-lsp.nvim (full profile only)
	java = true,
	-- Maps for the Hungarian keyboard layout (ú ő ű Ű)
	hungarian_keys = true,
}

local local_dir = vim.env.DOTFILES_LOCAL_DIR
if not local_dir or local_dir == "" then
	local_dir = vim.fn.expand("~/.config/dotfiles-local")
end
local local_file = local_dir .. "/nvim.lua"

if (vim.uv or vim.loop).fs_stat(local_file) then
	local loaded, machine_options = pcall(dofile, local_file)
	if not loaded or type(machine_options) ~= "table" then
		vim.notify(local_file .. " must return a table: " .. tostring(machine_options), vim.log.levels.WARN)
	else
		for name, value in pairs(machine_options) do
			if name == "profile" or options[name] == nil then
				vim.notify(local_file .. ": unknown option '" .. name .. "'", vim.log.levels.WARN)
			else
				options[name] = value
			end
		end
	end
end

return options
