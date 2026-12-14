{ config, lib, pkgs, ... }:
let
  forma = import ./options.nix { inherit lib pkgs; cfg = config.programs.forma-m3; };
in
{
  options.programs.forma-m3 = forma.options;
  config.environment.systemPackages = forma.packages;
}
