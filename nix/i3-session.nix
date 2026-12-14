{ pkgs, executable, dock ? false }:
let
  stop = pkgs.writeShellScript "forma-native-stop" ''
    [ -n "''${MAINPID:-}" ] || exit 0
    "${executable}" --quit
    for attempt in {1..40}; do
      kill -0 "$MAINPID" 2>/dev/null || exit 0
      ${pkgs.coreutils}/bin/sleep .05
    done
  '';
  fallback = pkgs.writeShellScript "forma-i3-bar-fallback" ''
    # An intentional restart must leave the top edge free for the next dock.
    [ "''${SERVICE_RESULT:-success}" != success ] || exit 0
    if ${pkgs.systemd}/bin/systemctl --user --quiet is-active i3-session.target && command -v m3-bar >/dev/null; then
      exec m3-bar
    fi
  '';
in
{
  Unit = {
    Description = "Forma desktop for i3/X11";
    PartOf = [ "i3-session.target" ];
    After = [ "graphical-session-pre.target" ];
    ConditionEnvironment = [ "DISPLAY" "XDG_SESSION_TYPE=x11" ];
    StartLimitIntervalSec = 30;
    StartLimitBurst = 3;
  };
  Service = {
    ExecStart = "${executable} --resident${pkgs.lib.optionalString dock " --bar"}";
    ExecStop = stop;
    Restart = if dock then "no" else "on-failure";
    RestartSec = 2;
    # GIO can launch applications into this cgroup. Only terminate Forma.
    KillMode = "process";
    TimeoutStopSec = 4;
  } // pkgs.lib.optionalAttrs dock { ExecStopPost = fallback; };
  Install.WantedBy = [ "i3-session.target" ];
}
