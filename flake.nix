{
  description = "Nix packages, modules, templates and a hermetic builder for the Blood programming language";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = {
    self,
    nixpkgs,
  }: let
    inherit (nixpkgs) lib;
    systems = ["x86_64-linux" "aarch64-linux" "aarch64-darwin"];
    forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    bloodPackages = pkgs: import ./pkgs {inherit lib pkgs;};
  in {
    packages = forAllSystems (pkgs: let
      packages = bloodPackages pkgs;
    in {
      inherit (packages) blood blood-nvim blood-skill blood-skill-nix blood-ui blood-vscode blood-zed bproto tree-sitter-blood update;
      default = packages.blood;
    });

    legacyPackages = forAllSystems (pkgs: let
      inherit (bloodPackages pkgs) bloodByAttribute bloodReleases blood-nightly selectBlood mkDevShell;
      withSmoke = blood:
        blood
        // {
          tests.smoke = pkgs.callPackage ./checks/opt-in-compiler.nix {inherit blood mkDevShell;};
        };
    in
      bloodByAttribute
      // {
        inherit bloodReleases;
        blood-source = withSmoke (selectBlood {fromSource = true;});
        blood-nightly = withSmoke blood-nightly;
      }
      // lib.optionalAttrs (pkgs.stdenv.hostPlatform.system == "x86_64-linux") {
        blood-ddc = pkgs.callPackage ./checks/ddc.nix {
          armLibc = nixpkgs.legacyPackages.aarch64-linux.glibc;
          inherit (bloodPackages pkgs) blood;
          release = pkgs.callPackage ./pkgs/release.nix {};
        };
      });

    apps = forAllSystems (pkgs: let
      app = package: {
        type = "app";
        program = lib.getExe package;
        meta = {inherit (package.meta) description;};
      };
      packages = self.packages.${pkgs.stdenv.hostPlatform.system};
    in {
      default = app packages.blood;
      blood = app packages.blood;
      bproto = app packages.bproto;
      update = app packages.update;
    });

    lib = forAllSystems (pkgs: {
      inherit (bloodPackages pkgs) buildBloodPackage fetchBloodDeps mkDevShell selectBlood;
    });

    overlays.default = final: _prev: let
      packages = bloodPackages final;
    in
      packages.bloodByAttribute
      // {
        inherit (packages) blood blood-nvim blood-skill blood-skill-nix blood-ui blood-vscode blood-zed bloodReleases bproto buildBloodPackage fetchBloodDeps tree-sitter-blood;
      };

    nixosModules.default = lib.modules.importApply ./modules/system.nix self;
    darwinModules.default = lib.modules.importApply ./modules/system.nix self;
    homeManagerModules.default = lib.modules.importApply ./modules/home-manager.nix self;

    devShells = forAllSystems (pkgs: {
      default = self.lib.${pkgs.stdenv.hostPlatform.system}.mkDevShell {};
      ci = pkgs.callPackage ./checks/ci-shell.nix {
        inherit (self.packages.${pkgs.stdenv.hostPlatform.system}) tree-sitter-blood;
      };
    });

    checks = forAllSystems (pkgs: import ./checks {inherit self nixpkgs pkgs;});

    formatter = forAllSystems (pkgs:
      pkgs.writeShellApplication {
        name = "alejandra";
        text = ''
          if [ "$#" -eq 0 ]; then
            set -- .
          fi
          exec ${lib.getExe pkgs.alejandra} "$@"
        '';
        meta.description = "Format the given Nix files, or the current directory without arguments";
      });

    templates = {
      default = self.templates.app;
      app = {
        path = ./templates/app;
        description = "Blood program with a hermetic Nix build, tests and a dev shell";
      };
      lib = {
        path = ./templates/lib;
        description = "Blood library with Nix-run checks and a dev shell";
      };
      workspace = {
        path = ./templates/workspace;
        description = "Blood workspace with a program, a library and a dev shell";
      };
    };
  };
}
