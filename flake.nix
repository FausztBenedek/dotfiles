{
  description = "Personal configuration";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs = { self, nixpkgs }:
    let
      lib = nixpkgs.lib;
      systems = [ "aarch64-darwin" "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      mkOptions = import ./nix/options.nix { inherit lib; };
    in
    {
      lib.mkOptions = local: mkOptions { defaults = ./defaults/options.toml; inherit local; };
      modules = import ./nix/modules.nix;

      checks = forAllSystems (pkgs:
        let options = self.lib.mkOptions { };
        in {
          # Defaults must evaluate, and every `enable` flag must be off (D13).
          defaults-all-off = pkgs.runCommand "defaults-all-off" { } (
            assert lib.all (section: !(section.enable or false)) (lib.attrValues options);
            "touch $out"
          );
        });
    };
}
