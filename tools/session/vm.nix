{ pkgs, config, lib, ... }:
{
  imports = [ ./entry.nix ];
  formaTrial = { greeter = true; locker = true; };
  system.stateVersion = "26.05";
  networking.hostName = "forma-disposable";
  services.xserver.enable = true;
  services.xserver.windowManager.i3 = {
    enable = true;
    configFile = pkgs.writeText "forma-vm-i3" ''
      font pango:DejaVu Sans 11
      default_border pixel 2
      bindsym Mod4+1 workspace number 1
      bindsym Mod4+2 workspace number 2
      bindsym Mod4+Right focus right
      bindsym Mod4+Left focus left
      bindsym Mod4+l exec --no-startup-id ${if config.formaTrial.locker then "forma-lock" else "i3lock"}
      ${lib.optionalString config.formaTrial.locker "bindsym Mod4+p exec --no-startup-id env FORMA_PLAIN_LOCK=1 forma-lock"}
      exec --no-startup-id xterm -title Canvas -bg '#2b1833' -e sleep infinity
      exec --no-startup-id xterm -title Notes -bg '#1b3853' -e sleep infinity
      exec --no-startup-id ${pkgs.writeShellScript "states" ''
        # Only record state names and synthetic workspace/window IDs.
        export PATH=${pkgs.lib.makeBinPath [ pkgs.i3 pkgs.jq pkgs.procps pkgs.coreutils ]}
        while true; do
          ws=$(i3-msg -t get_workspaces | jq -r '.[]|select(.focused)|.num')
          active=$(i3-msg -t get_tree | jq -r '..|objects|select(.focused==true)|.window')
          state=open
          if pgrep -x i3lock >/dev/null; then state=lock; fi
          echo "$PPID $ws $active $state" > /tmp/shared/now
          mv /tmp/shared/now /tmp/shared/status
          sleep .5
        done
      ''}
    '';
  };
  services.displayManager.defaultSession = "none+i3";
  services.displayManager.sddm.enable = true;
  services.displayManager.sddm.wayland.enable = false;
  programs.i3lock.enable = true;
  users.users.trial = { isNormalUser = true; createHome = true;
    initialHashedPassword = let hash = builtins.getEnv "FORMA_TRIAL_HASH";
      in if hash == "" then "!" else hash; };
  environment.systemPackages = with pkgs; [ xterm xdotool xprop ];
  virtualisation = {
    memorySize = 3072;
    cores = 2;
    graphics = true;
    restrictNetwork = true;
    writableStore = false;
    resolution = { x = 1280; y = 800; };
  };
}
