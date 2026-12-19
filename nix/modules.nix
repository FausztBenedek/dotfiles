# Modules for home-manager, one per tool. They only deliver: the
# config is the native one in configs/ (D5).
#
#   nvimPackages  the packages of nvim/package.nix of the system, per system
{ nvimPackages }:
let
  # What each tool module needs from the options of defaults/options.toml.
  settingsFromOptions = options: {
    dotfiles.neovim.enable = options.neovim.enable;
  };

  neovimOptions = { lib, ... }: {
    options.dotfiles.neovim = {
      enable = lib.mkEnableOption "Neovim with the tools and plugins of configs/nvim";
    };
  };
in
{
  inherit settingsFromOptions;

  # Installs the package (tools and plugins, no config) and links
  # ~/.config/nvim to configs/nvim of the checkout, which is expected at
  # ~/.config/dotfiles, so that the config stays editable.
  homeModule = { config, lib, pkgs, ... }:
    {
      imports = [ neovimOptions ];
      config = lib.mkIf config.dotfiles.neovim.enable {
        home.packages = [ nvimPackages.${pkgs.stdenv.hostPlatform.system}.nvim ];
        xdg.configFile."nvim".source =
          config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.config/dotfiles/configs/nvim";
      };
    };
}
