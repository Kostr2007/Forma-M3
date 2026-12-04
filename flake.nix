{
  description = "Forma M3: opt-in Material 3 Expressive desktop preview";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { nixpkgs, ... }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forSystems = nixpkgs.lib.genAttrs systems;
      pkgsFor = system: nixpkgs.legacyPackages.${system};
      module = import ./nix/module.nix;
    in
    {
      nixosModules.default = module;

      packages = forSystems (system:
        let
          pkgs = pkgsFor system;
          package = pkgs.callPackage ./nix/package.nix { };
        in {
          default = package;
          forma-m3 = package;
          forma-power-preview = pkgs.qt6Packages.callPackage ./nix/native-package.nix { };
          forma-launcher-preview = pkgs.qt6Packages.callPackage ./nix/launcher-package.nix { };
        });

      checks = forSystems (system:
        let
          pkgs = pkgsFor system;
          package = pkgs.callPackage ./nix/package.nix { };
          evaluate = enable: (nixpkgs.lib.evalModules {
            specialArgs = { inherit pkgs; };
            modules = [
              module
              ({ lib, ... }: {
                options.environment.systemPackages = lib.mkOption {
                  type = lib.types.listOf lib.types.package;
                  default = [ ];
                };
                config.programs.forma-m3.enable = enable;
              })
            ];
          }).config;
        in {
          preview =
            assert (evaluate false).environment.systemPackages == [ ];
            assert map (x: x.drvPath) (evaluate true).environment.systemPackages == [ package.drvPath ];
            pkgs.runCommand "forma-m3-preview-check" { nativeBuildInputs = [ pkgs.desktop-file-utils ]; } ''
              entry="$("${package}/bin/forma-m3" --print-path)"
              test "$entry" = "${package}/share/forma-m3/index.html"
              test -s "$entry"
              workspace="$("${package}/bin/forma-m3" --workspace-path)"
              test "$workspace" = "${package}/share/forma-m3/workspace.html"
              test -s "$workspace"
              desktop-file-validate "${package}/share/applications/forma-m3.desktop"
              "${package}/bin/forma-m3" --help >/dev/null
              if "${package}/bin/forma-m3" --invalid >/dev/null 2>&1; then
                echo "forma-m3 accepted an invalid switch" >&2
                exit 1
              fi
              touch "$out"
            '';
        });
    };
}
