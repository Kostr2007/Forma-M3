let
  root = ../..;
  flake = builtins.getFlake ("path:" + toString root);
  pkgs = import flake.inputs.nixpkgs { system = builtins.currentSystem; };
in
pkgs.stdenv.mkDerivation {
  pname = "forma-catalog-core-test";
  version = "1";
  src = pkgs.lib.fileset.toSource {
    inherit root;
    fileset = pkgs.lib.fileset.unions [
      ./CMakeLists.txt ./test.cpp
      ../../launcher/catalog.cpp ../../launcher/catalog.h ../../launcher/fixtures
    ];
  };
  cmakeDir = "../tests/catalog-core";
  nativeBuildInputs = [ pkgs.cmake pkgs.ninja ];
  buildInputs = [ pkgs.qt6Packages.qtbase ];
  dontWrapQtApps = true;
  doCheck = true;
  checkPhase = "ctest --output-on-failure";
}
