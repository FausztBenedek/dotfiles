{
  description = "Neovim with the tools and plugins its config needs";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  # Reads ../configs/nvim, so the flake root must be the repository: in a git
  # checkout `nix run ./nvim` works; in a copy without .git (the test box) use
  # `nix run .` or `nix run 'path:.?dir=nvim'`.
  outputs = { self, nixpkgs }:
    let
      lib = nixpkgs.lib;
      systems = [ "aarch64-darwin" "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (pkgs:
        let nvim = import ./package.nix { inherit pkgs; configDir = ../configs/nvim; };
        in { inherit nvim; default = nvim; });
    };
}
