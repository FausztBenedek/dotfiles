# The two Neovim packages, as a function of a nixpkgs set. Used by the sub-flake
# in this directory (own nixpkgs pin) and by the root flake.
#
#   default  standalone: tools on PATH, nix-managed plugins, and XDG_CONFIG_HOME
#            pointing at a copy of configs/nvim in the store. For `nix run` on a
#            machine without a checkout, and for the NixOS module.
#   nvim     plain wrapper: tools on PATH and nix-managed plugins, no config.
#            For the home-manager module, which links ~/.config/nvim to the
#            checkout, so the config stays editable.
#
# Both select the full profile (DOTFILES_NVIM_PROFILE=full, see
# configs/nvim/lua/dotfiles/options.lua).
{ pkgs, configDir }:
let
  inherit (pkgs) lib;

  tools = builtins.fromTOML (builtins.readFile ./tools.toml);
  isWanted = tool:
    tool ? nix && ((tool.only or "") != "linux" || pkgs.stdenv.hostPlatform.isLinux);
  toolPackages = map (tool: pkgs.${tool.nix}) (lib.filter isWanted (lib.attrValues tools));

  # The same list the Lua config installs parsers from without nix.
  treesitterLanguages =
    builtins.fromJSON (builtins.readFile (configDir + "/treesitter-languages.json"));

  nixManagedPlugins = pkgs.symlinkJoin {
    name = "nix-managed-neovim-plugins";
    paths = [ pkgs.vimPlugins.nvim-treesitter ];
  };
  treesitterParsers = pkgs.symlinkJoin {
    name = "ts-parsers";
    paths = [ pkgs.vimPlugins.nvim-treesitter ]
      ++ map (language: pkgs.vimPlugins.nvim-treesitter-parsers.${language}) treesitterLanguages;
  };

  # The interpreter that runs `-m debugpy.adapter`. Deliberately NOT in the tool list:
  # that list goes on PATH, where it would shadow the user's own python3 with one that
  # has no project dependencies. Debugged code runs under the project's own venv.
  # Pinned to 3.14 to match the venvs in use, so pydevd's compiled speedups load.
  debugpyPython = pkgs.python314.withPackages (ps: [ ps.debugpy ]);

  # No build for x86_64-darwin: null there.
  palantirJavaFormat = pkgs.callPackage ./palantir-java-format.nix { };

  # Tools without a package of their own in tools.toml, kept explicit.
  specialPackages = [ pkgs.vimPlugins.blink-cmp ]
    ++ lib.optional (palantirJavaFormat != null) palantirJavaFormat;

  configHome = pkgs.runCommand "nvim-config-home" { } ''
    mkdir -p $out
    ln -s ${configDir} $out/nvim
  '';

  mkNeovim = { name, withConfig }:
    let
      wrapperArguments = [
        "--set DOTFILES_NVIM_PROFILE full"
        "--set MARKDOWN_PREVIEW_PATH ${pkgs.vimPlugins.markdown-preview-nvim}"
        "--set BLINK_CMP_PATH ${pkgs.vimPlugins.blink-cmp}"
        "--set TREESITTER_PARSERS ${treesitterParsers}"
        "--set NIX_MANAGED_NEOVIM_PLUGINS ${nixManagedPlugins}"
        "--set DEBUGPY_PYTHON ${debugpyPython}/bin/python"
        "--prefix PATH : ${lib.makeBinPath (toolPackages ++ specialPackages)}"
      ] ++ lib.optional withConfig "--set XDG_CONFIG_HOME ${configHome}";
    in
    pkgs.symlinkJoin {
      inherit name;
      nativeBuildInputs = [ pkgs.makeWrapper ];
      paths = [ pkgs.neovim ];
      postBuild = "wrapProgram $out/bin/nvim ${lib.concatStringsSep " " wrapperArguments}";
    };
in
{
  default = mkNeovim { name = "neovim-standalone"; withConfig = true; };
  nvim = mkNeovim { name = "neovim"; withConfig = false; };
}
