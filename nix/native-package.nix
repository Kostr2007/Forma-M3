{ lib, stdenv, cmake, ninja, qtbase, qtdeclarative, wrapQtAppsHook }:

stdenv.mkDerivation {
  pname = "forma-power-preview";
  version = "0.1.0-alpha";
  src = lib.fileset.toSource {
    root = ../native;
    fileset = lib.fileset.unions [
      ../native/CMakeLists.txt
      ../native/Power.qml
      ../native/main.cpp
    ];
  };

  nativeBuildInputs = [ cmake ninja wrapQtAppsHook ];
  buildInputs = [ qtbase qtdeclarative ];

  meta = {
    description = "No-op Qt preview of the Forma M3 power dialog";
    mainProgram = "forma-power-preview";
    platforms = lib.platforms.linux;
  };
}
