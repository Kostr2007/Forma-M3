{ lib, pkgs, package }:
let
  cfg = {
    enable = false;
    workspacePilot.enable = false;
    native = {
      inherit package;
      allowNetworkControl = false;
      allowPowerActions = false;
      components = lib.genAttrs (import ./components.nix) (_: { enable = true; });
    };
  };
  forma = import ./options.nix { inherit lib pkgs cfg; };
  service = import ./i3-session.nix { inherit pkgs; executable = forma.sessionExecutable; };
  unit = pkgs.writeText "forma-native.service" (lib.generators.toINI { listsAsDuplicateKeys = true; } service);
in
pkgs.symlinkJoin {
  name = "forma-i3-session";
  paths = forma.packages;
  postBuild = ''
    install -Dm444 ${unit} "$out/lib/systemd/user/forma-native.service"
  '';
}
