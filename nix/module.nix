{ config, lib, pkgs, ... }:
let
  cfg = config.programs.forma-m3;
in
{
  options.programs.forma-m3 = {
    enable = lib.mkEnableOption "the standalone Forma M3 desktop preview";
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ./package.nix { };
      defaultText = lib.literalExpression "pkgs.callPackage ./package.nix { }";
      description = "Package providing the standalone Forma M3 preview.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];
  };
}
