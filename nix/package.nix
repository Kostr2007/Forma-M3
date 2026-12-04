{ lib, stdenvNoCC, makeDesktopItem, xdg-utils }:
let
  desktopEntry = makeDesktopItem {
    name = "forma-m3";
    desktopName = "Forma M3 — предпросмотр";
    comment = "Открыть изолированный макет рабочего стола Material 3 Expressive";
    exec = "forma-m3";
    terminal = false;
    categories = [ "Utility" ];
    icon = "preferences-desktop-theme";
  };
in
stdenvNoCC.mkDerivation {
  pname = "forma-m3";
  version = "0.4.0-alpha";
  src = ../prototype;
  dontBuild = true;
  installPhase = ''
    runHook preInstall
    test -s index.html
    test -s workspace.html
    test -s workspace-sound.js
    mkdir -p "$out/bin" "$out/share/forma-m3" "$out/share/applications"
    cp -R . "$out/share/forma-m3"
    ln -s "${desktopEntry}/share/applications/forma-m3.desktop" "$out/share/applications/forma-m3.desktop"
    substitute ${./forma-m3.sh} "$out/bin/forma-m3" \
      --replace-fail '@shell@' "${stdenvNoCC.shell}" \
      --replace-fail '@out@' "$out" \
      --replace-fail '@xdgOpen@' "${xdg-utils}/bin/xdg-open"
    chmod +x "$out/bin/forma-m3"
    runHook postInstall
  '';
  meta = {
    description = "Standalone interactive preview for the Forma M3 desktop";
    mainProgram = "forma-m3";
    platforms = lib.platforms.linux;
  };
}
