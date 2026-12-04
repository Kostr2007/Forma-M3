{ lib, stdenv, cmake, ninja, qtbase, qtdeclarative, wrapQtAppsHook }:

stdenv.mkDerivation {
  pname = "forma-launcher-preview";
  version = "0.3.1-alpha";
  src = ../launcher;
  nativeBuildInputs = [ cmake ninja wrapQtAppsHook ];
  buildInputs = [ qtbase qtdeclarative ];
  postInstall = ''
    test -x "$out/bin/forma-launcher-preview"
  '';
  meta = {
    description = "Fixture-only Qt preview of the Forma M3 app launcher";
    mainProgram = "forma-launcher-preview";
    platforms = lib.platforms.linux;
  };
}
