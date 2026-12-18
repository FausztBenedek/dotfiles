{
  description = "Personal configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Sub-flake (D16): can be run on its own, `nix run github:<owner>/<repo>?dir=nvim`.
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
        nvimConfigDir = ./configs/nvim;
      };

      # The options of the configurations below, which exist to prove that the
      # modules work: the example that turns everything on, never a machine's
      # local file (D12). The path to a checkout is of a machine, so the test
      # configurations use the copy from the store.
      testOptions = lib.recursiveUpdate
        (self.lib.mkOptions (builtins.fromTOML (builtins.readFile ./tools/example-configs/options.example.toml)))
        { neovim.config_dir = ""; };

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
              then { username = "test"; homeDirectory = "/Users/test"; stateVersion = "25.11"; }
              else { username = "root"; homeDirectory = "/root"; stateVersion = "25.11"; };
          }
        ] ++ extraModules;
      };
    in
    {
      lib.mkOptions = local: mkOptions { defaults = ./defaults/options.toml; inherit local; };
      lib.settingsFromOptions = modules.settingsFromOptions;
      lib.testOptions = testOptions;

      homeModules.default = modules.homeModule;
      nixosModules.default = modules.nixosModule;

      packages = forAllSystems (pkgs: {
        inherit (nvim.packages.${pkgs.stdenv.hostPlatform.system}) default nvim;
      });
      apps = nvim.apps;

      # Configurations for tests (D14: generic names). Not anybody's machine.
      homeConfigurations.test = mkHomeConfiguration nixpkgs.legacyPackages.x86_64-linux [ ];
      nixosConfigurations.test = lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          modules.nixosModule
          (modules.settingsFromOptions testOptions)
          {
            # Enough to evaluate; this is no bootable system.
            boot.loader.grub.enable = false;
            fileSystems."/" = { device = "none"; fsType = "tmpfs"; };
            system.stateVersion = "25.11";
          }
        ];
      };

      checks = forAllSystems (pkgs:
        let
          options = self.lib.mkOptions { };
          system = pkgs.stdenv.hostPlatform.system;
        in
        {
          # Defaults must evaluate, and every `enable` flag must be off (D13).
          defaults-all-off = pkgs.runCommand "defaults-all-off" { } (
            assert lib.all (section: !(section.enable or false)) (lib.attrValues options);
            "touch $out"
          );

          neovim = nvim.packages.${system}.default;
          neovim-plain = nvim.packages.${system}.nvim;
          home-test = (mkHomeConfiguration pkgs [ ]).activationPackage;
          # The config linked out of the store, as on a machine with a checkout.
          home-test-linked = (mkHomeConfiguration pkgs [
            { dotfiles.neovim.configDir = lib.mkForce "/path/to/checkout/configs/nvim"; }
          ]).activationPackage;
        } // lib.optionalAttrs (system == "x86_64-linux") {
          # Platform independent, so it runs on one system only (AGENTS.md).
          stylua = pkgs.runCommand "stylua" { nativeBuildInputs = [ pkgs.stylua ]; } ''
            stylua --check ${./configs/nvim}
            touch $out
          '';

          # Evaluated completely, but not built: a whole system is too big for a check.
          nixos-test = pkgs.runCommand "nixos-test" { } ''
            echo ${builtins.unsafeDiscardStringContext self.nixosConfigurations.test.config.system.build.toplevel.drvPath}
            touch $out
          '';
        });
    };
}
