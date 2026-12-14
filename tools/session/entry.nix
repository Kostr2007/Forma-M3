{ pkgs, lib, config, ... }:
let
  theme = pkgs.runCommand "forma-greeter" {} ''
    mkdir -p "$out/share/sddm/themes"
    cp -R ${./greeter} "$out/share/sddm/themes/forma"
  '';
  locker = pkgs.i3lock-color.overrideAttrs (old: {
    patches = (old.patches or []) ++ [ ./material.patch ];
  });
  start = pkgs.writeShellScriptBin "forma-lock" ''
    set -eu
    # The unstyled path stays in i3lock; never release an existing lock.
    if [[ ! -r "${./lock-style}" || "''${FORMA_PLAIN_LOCK:-0}" == 1 ]]; then
      unset M3_LOCK_SCREEN
      exec ${locker}/bin/i3lock --nofork --color=1c191f
    fi
    exec ${pkgs.bash}/bin/bash ${./lock-style} ${locker}/bin/i3lock
  '';
in {
  options.formaTrial = {
    greeter = lib.mkEnableOption "the unverified Forma theme in a disposable SDDM guest";
    locker = lib.mkEnableOption "the unverified Forma i3lock drawing in a disposable guest";
  };
  config = lib.mkMerge [
    (lib.mkIf config.formaTrial.greeter {
      services.displayManager.sddm = {
        theme = "forma";
      };
      # SDDM resolves ThemeDir under the system profile, outside Qt's plugin paths.
      environment.systemPackages = [ theme ];
      fonts.packages = [ pkgs.material-symbols pkgs.dejavu_fonts ];
    })
    (lib.mkIf config.formaTrial.locker {
      environment.systemPackages = [ start ];
      programs.i3lock.package = locker;
      fonts.packages = [ pkgs.dejavu_fonts ];
    })
  ];
}
