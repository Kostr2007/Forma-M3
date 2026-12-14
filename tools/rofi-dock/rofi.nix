{ pkgs }:
pkgs.rofi-material-you-unwrapped.overrideAttrs (old: {
  pname = "rofi-forma-dock";
  patches = (old.patches or []) ++ [ ./forma-rofi.patch ];
})
