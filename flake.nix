{
  description = "Personal configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Sub-flake (D16): has its own lock, so it can be updated on its own.
    nvim = {
      url = "path:./nvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, home-manager, nvim }:
    let
      lib = nixpkgs.lib;
      systems = [ "aarch64-darwin" "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      mkOptions = import ./nix/options.nix { inherit lib; };
      modules = import ./nix/modules.nix {
        nvimPackages = nvim.packages;
      };

      # The options of the `home-test` check, which exists to prove that the
      # modules work: the example that turns everything on, never a machine's
      # local file (D12).
      testOptions = mkOptions {
        defaults = ./defaults/options.toml;
        local = builtins.fromTOML (builtins.readFile ./tools/example-configs/options.example.toml);
      };

      # On Linux the user is root, which is who the test box logs in as, so
      # that the configuration can be activated there.
      mkHomeConfiguration = pkgs: extraModules: home-manager.lib.homeManagerConfiguration {
        inherit pkgs;
        modules = [
          modules.homeModule
          (modules.settingsFromOptions testOptions)
          {
            home =
              if pkgs.stdenv.hostPlatform.isDarwin
              then { username = "benedekfauszt"; homeDirectory = "/Users/benedekfauszt"; stateVersion = "25.11"; }
              else { username = "root"; homeDirectory = "/root"; stateVersion = "25.11"; };
          }
        ] ++ extraModules;
      };
    in
    {
      lib.mkOptions = local: mkOptions { defaults = ./defaults/options.toml; inherit local; };
      lib.settingsFromOptions = modules.settingsFromOptions;

      homeModules.default = modules.homeModule;

      checks = forAllSystems (pkgs:
        let
          options = self.lib.mkOptions { };
          system = pkgs.stdenv.hostPlatform.system;
        in
        {
          # Defaults must evaluate completely, and every `enable` flag must be off (D13).
          defaults-all-off = pkgs.runCommand "defaults-all-off" { } (
            assert lib.all (section: !(section.enable or false)) (lib.attrValues options);
            builtins.deepSeq options "touch $out"
          );

          neovim = nvim.packages.${system}.nvim;

          # The configuration for the EC2 test box (D14: a role, not a machine);
          # tools/ec2.sh activates this package there.
          home-test = (mkHomeConfiguration pkgs [ ]).activationPackage;
        } // lib.optionalAttrs (system == "x86_64-linux") {
          # Platform independent, so it runs on one system only (AGENTS.md).
          stylua = pkgs.runCommand "stylua" { nativeBuildInputs = [ pkgs.stylua ]; } ''
            stylua --check ${./configs/nvim}
            touch $out
          '';
        });
    };
}
