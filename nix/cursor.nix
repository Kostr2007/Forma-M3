{ runCommand, python3, librsvg }:
runCommand "forma-cursor" {
  nativeBuildInputs = [ (python3.withPackages (p: [ p.pillow ])) librsvg ];
} ''
  python3 ${../tools/cursor/render.py} "$out/share/icons"
''
