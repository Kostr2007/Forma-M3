{ config, lib, pkgs, ... }:
let
  forma = import ./options.nix { inherit lib pkgs; cfg = config.programs.forma-m3; };
  session = import ./i3-session.nix {
    inherit pkgs;
    executable = forma.sessionExecutable;
    dock = config.programs.forma-m3.native.i3Session.panel == "dock";
  };
in
{
  options.programs.forma-m3 = forma.options // {
    native = forma.options.native // {
      i3Session.enable = lib.mkEnableOption "the resident Forma service in the user's i3 session";
      i3Session.panel = lib.mkOption {
        type = lib.types.enum [ "pilot" "dock" ];
        default = "pilot";
        description = "Use the existing anchor pilot or the managed top dock in a staged i3 session.";
      };
    };
  };
  config = {
    home.packages = forma.packages;
    systemd.user.services.forma-native = lib.mkIf
      (config.programs.forma-m3.native.i3Session.enable && forma.sessionExecutable != null) session;
  };
}
