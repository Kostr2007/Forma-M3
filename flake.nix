{
  description = "Forma M3 · Material You desktop for NixOS and i3/X11";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  inputs.rofi-material-you = {
    url = "github:Kostr2007/Rofi-Material-You";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { nixpkgs, rofi-material-you, ... }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forSystems = nixpkgs.lib.genAttrs systems;
      pkgsFor = system: nixpkgs.legacyPackages.${system};
      module = import ./nix/module.nix;
      homeModule = import ./nix/home-module.nix;
    in
    {
      nixosModules.default = module;
      homeManagerModules.default = homeModule;

      packages = forSystems (system:
        let
          pkgs = pkgsFor system;
          package = pkgs.callPackage ./nix/package.nix { };
          workspace = pkgs.qt6Packages.callPackage ./nix/workspace-native-package.nix { };
        in {
          default = package;
          forma-m3 = package;
          forma-power-preview = pkgs.qt6Packages.callPackage ./nix/native-package.nix { };
          forma-launcher-preview = pkgs.qt6Packages.callPackage ./nix/launcher-package.nix { };
          forma-workspace-panel = workspace;
          demo = pkgs.writeShellScriptBin "forma-demo" ''
            exec ${workspace}/bin/forma-workspace-panel --standalone --anchor \
              --components workspaces,overview,shelf,quickSettings,layouts,power "$@"
          '';
          forma-rofi = import ./tools/rofi-dock/rofi.nix {
            pkgs = pkgs.extend rofi-material-you.overlays.default;
          };
          forma-sddm = pkgs.runCommand "forma-sddm-theme" { } ''
            mkdir -p "$out/share/sddm/themes"
            d="$out/share/sddm/themes/forma"
            mkdir -p "$d"
            cp ${./tools/session/greeter}/* "$d/"
            ln -s /var/lib/m3-sddm/theme.conf.user "$d/theme.conf.user"
          '';
          forma-lock = pkgs.i3lock-color.overrideAttrs (old: {
            patches = (old.patches or []) ++ [ ./tools/session/material.patch ];
          });
          forma-cursor = pkgs.callPackage ./nix/cursor.nix { };
          forma-i3-session = pkgs.callPackage ./nix/i3-user-pilot.nix { package = workspace; };
        });

      checks = forSystems (system:
        let
          pkgs = pkgsFor system;
          package = pkgs.callPackage ./nix/package.nix { };
          evaluate = selectedModule: packagePath: settings:
            let
              evaluated = nixpkgs.lib.evalModules {
                specialArgs = { inherit pkgs; };
                modules = [
                  selectedModule
                  ({ lib, ... }: {
                    options = (lib.setAttrByPath packagePath (lib.mkOption {
                      type = lib.types.listOf lib.types.package;
                      default = [ ];
                    })) // {
                      systemd.user.services = lib.mkOption {
                        type = lib.types.attrsOf lib.types.anything;
                        default = { };
                      };
                    };
                    config.programs.forma-m3 = settings;
                  })
                ];
              };
            in nixpkgs.lib.getAttrFromPath packagePath evaluated.config;
          systemEvaluate = evaluate module [ "environment" "systemPackages" ];
          homeEvaluate = evaluate homeModule [ "home" "packages" ];
          packagePaths = map (x: x.drvPath);
          fixture = pkgs.runCommand "forma-native-wrapper-fixture" { } ''
            install -Dm444 ${./workspace-native/forma-workspace-panel.svg} \
              "$out/share/icons/hicolor/scalable/apps/forma-workspace-panel.svg"
            mkdir -p "$out/bin"
            cat > "$out/bin/forma-workspace-panel" <<'EOF'
            #!${pkgs.runtimeShell}
            printf '%s\n' "$@"
            EOF
            chmod +x "$out/bin/forma-workspace-panel"
          '';
          allComponents = systemEvaluate {
            native.package = fixture;
            native.components = nixpkgs.lib.genAttrs [
              "workspaces" "shelf" "quickSettings" "layouts" "overview" "power"
              "calendar" "network" "sound" "notifications" "controls"
            ] (_: { enable = true; });
          };
          layoutOnly = homeEvaluate {
            native.package = fixture;
            native.components.layouts.enable = true;
          };
          legacy = systemEvaluate {
            native.package = fixture;
            workspacePilot.enable = true;
          };
          actionOptIn = homeEvaluate {
            native.package = fixture;
            native.components.quickSettings.enable = true;
            native.components.power.enable = true;
            native.allowNetworkControl = true;
            native.allowPowerActions = true;
          };
        in {
          preview =
            assert systemEvaluate { } == [ ];
            assert homeEvaluate { } == [ ];
            assert packagePaths (systemEvaluate { enable = true; }) == [ package.drvPath ];
            assert packagePaths (homeEvaluate { enable = true; }) == [ package.drvPath ];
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
          native-modules =
            assert packagePaths legacy == packagePaths (homeEvaluate {
              native.package = fixture;
              native.components.workspaces.enable = true;
            });
            pkgs.runCommand "forma-native-modules-check" { } ''
              check_flags() {
                executable="$1"
                shift
                printf '%s\n' "$@" --anchor --probe > expected
                "$executable" --anchor --probe > actual
                diff -u expected actual
              }
              check_flags ${builtins.head allComponents}/bin/forma-native \
                --components workspaces,shelf,quickSettings,layouts,overview,power,calendar,network,sound,notifications,controls
              check_flags ${builtins.head layoutOnly}/bin/forma-native --components layouts
              test ! -e ${builtins.head layoutOnly}/bin/forma-workspace-panel
              check_flags ${builtins.head legacy}/bin/forma-workspace-panel --components workspaces
              check_flags ${builtins.head actionOptIn}/bin/forma-native --components quickSettings,power \
                --allow-network-control --allow-power-actions
              touch "$out"
            '';
        });
    };
}
