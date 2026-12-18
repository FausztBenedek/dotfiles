{
  description = "Neovim with the tools and plugins its config needs";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { self, nixpkgs }:
    let
      lib = nixpkgs.lib;
      systems = [ "aarch64-darwin" "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      packages = forAllSystems (pkgs: import ./package.nix {
        inherit pkgs;
        configDir = ../configs/nvim;
      });
    in
    {
      packages = packages;
      apps = forAllSystems (pkgs: {
        default = {
          type = "app";
          program = "${packages.${pkgs.stdenv.hostPlatform.system}.default}/bin/nvim";
        };
      });
    };
}
