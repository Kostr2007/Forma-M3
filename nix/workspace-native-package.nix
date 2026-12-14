{ lib, stdenv, cmake, python3, ninja, pkg-config, desktop-file-utils, glib, qtbase, qtdeclarative, wrapQtAppsHook, i3, libxcb }:

stdenv.mkDerivation {
  pname = "forma-workspace-panel";
  version = "0.2.0";
  src = ../workspace-native;

  nativeBuildInputs = [ cmake python3 ninja pkg-config desktop-file-utils wrapQtAppsHook ];
  buildInputs = [ glib qtbase qtdeclarative libxcb ];
  cmakeFlags = [ (lib.cmakeFeature "FORMA_AUDIO_RENDERER" "${../tools/workspace-audio/warm-seam.py}") ];
  qtWrapperArgs = [ "--prefix" "PATH" ":" (lib.makeBinPath [ i3 ]) ];

  postInstall = ''
    install -Dm755 ${../tools/m3-popup} "$out/libexec/forma/m3-popup"
    test -x "$out/bin/forma-workspace-panel"
    test -s "$out/share/icons/hicolor/scalable/apps/forma-workspace-panel.svg"
    desktop-file-validate "$out/share/applications/forma-workspace-panel.desktop"
  '';

  meta = {
    description = "Opt-in native Forma workspace and task switcher for i3";
    mainProgram = "forma-workspace-panel";
    platforms = lib.platforms.linux;
  };
}
