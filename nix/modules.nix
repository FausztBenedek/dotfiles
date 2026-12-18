# Modules for home-manager and NixOS, one per tool. They only deliver: the
# config is the native one in configs/ (D5).
#
#   nvimPackages  the packages of nvim/package.nix of the system, per system
#   nvimConfigDir configs/nvim, as a path
{ nvimPackages, nvimConfigDir }:
let
  # What each tool module needs from the options of defaults/options.toml.
  settingsFromOptions = options: {
    dotfiles.neovim = {
      enable = options.neovim.enable;
      configDir = options.neovim.config_dir;
    };
  };

  neovimOptions = { lib, ... }: {
    options.dotfiles.neovim = {
      enable = lib.mkEnableOption "Neovim with the tools and plugins of configs/nvim";
      configDir = lib.mkOption {
        type = lib.types.str;
        default = "";
        description = ''
          Checkout to link ~/.config/nvim to (home-manager), so that the
          config stays editable. Empty: a read-only copy from the store.
        '';
      };
    };
  };
in
{
  inherit settingsFromOptions;

  # Installs the plain package (tools and plugins, no config) and links the
  # config to ~/.config/nvim.
  homeModule = { config, lib, pkgs, ... }:
    let cfg = config.dotfiles.neovim;
    in {
      imports = [ neovimOptions ];
      config = lib.mkIf cfg.enable {
        home.packages = [ nvimPackages.${pkgs.stdenv.hostPlatform.system}.nvim ];
        xdg.configFile."nvim".source =
          if cfg.configDir != ""
          then config.lib.file.mkOutOfStoreSymlink cfg.configDir
          else nvimConfigDir;
      };
    };

  # Installs the standalone package system-wide, which brings its own copy of
  # the config (no per-user linking).
  nixosModule = { config, lib, pkgs, ... }:
    let cfg = config.dotfiles.neovim;
    in {
      imports = [ neovimOptions ];
      config = lib.mkIf cfg.enable {
        environment.systemPackages = [ nvimPackages.${pkgs.stdenv.hostPlatform.system}.default ];
      };
    };
}
