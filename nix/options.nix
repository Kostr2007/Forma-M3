{ lib, pkgs, cfg }:
let
  componentNames = import ./components.nix;
  enabled = lib.filter (name:
    cfg.native.components.${name}.enable || (name == "workspaces" && cfg.workspacePilot.enable)
  ) componentNames;
  flags = lib.concatStringsSep " " (
    [ "--components" (lib.concatStringsSep "," enabled) ]
    ++ lib.optional (cfg.native.allowNetworkControl && builtins.elem "quickSettings" enabled)
      "--allow-network-control"
    ++ lib.optional (cfg.native.allowPowerActions && builtins.elem "power" enabled)
      "--allow-power-actions"
  );
  icon = "share/icons/hicolor/scalable/apps/forma-workspace-panel.svg";
  desktopItem = pkgs.makeDesktopItem {
    name = "forma-native";
    desktopName = "Forma";
    comment = "Open the configured Forma surfaces for i3";
    exec = "forma-native --anchor";
    tryExec = "forma-native";
    icon = "forma-workspace-panel";
    categories = [ "Utility" "System" ];
    terminal = false;
    startupNotify = false;
  };
  configured = pkgs.runCommand "forma-native" {
    nativeBuildInputs = [ pkgs.makeWrapper pkgs.desktop-file-utils ];
    meta = {
      description = "Forma with the enabled native components";
      mainProgram = "forma-native";
    };
  } ''
    mkdir -p "$out/bin"
    makeWrapper "${cfg.native.package}/bin/forma-workspace-panel" "$out/bin/forma-native" \
      --add-flags "${flags}"
    ${lib.optionalString (builtins.elem "workspaces" enabled) ''
      ln -s forma-native "$out/bin/forma-workspace-panel"
    ''}
    install -Dm444 "${cfg.native.package}/${icon}" "$out/${icon}"
    install -Dm444 "${desktopItem}/share/applications/forma-native.desktop" \
      "$out/share/applications/forma-native.desktop"
    desktop-file-validate "$out/share/applications/forma-native.desktop"
  '';
in
{
  options = {
    enable = lib.mkEnableOption "the standalone Forma M3 HTML preview";
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ./package.nix { };
      defaultText = lib.literalExpression "pkgs.callPackage ./package.nix { }";
      description = "Package providing the standalone Forma M3 HTML preview.";
    };
    workspacePilot.enable = lib.mkEnableOption "the native workspace component (compatibility option)";
    native = {
      allowNetworkControl = lib.mkEnableOption "real network changes from Forma quick settings";
      allowPowerActions = lib.mkEnableOption "real actions from the Forma power confirmation";
      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.qt6Packages.callPackage ./workspace-native-package.nix { };
        defaultText = lib.literalExpression "pkgs.qt6Packages.callPackage ./workspace-native-package.nix { }";
        description = "Package providing the native Forma executable.";
      };
      components = lib.genAttrs componentNames (name: {
        enable = lib.mkEnableOption "the native Forma ${name} component";
      });
    };
  };
  packages = lib.optional cfg.enable cfg.package ++ lib.optional (enabled != [ ]) configured;
  sessionExecutable = if enabled == [ ] then null else "${configured}/bin/forma-native";
}
