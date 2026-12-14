from pathlib import Path
import os
import re
import sys
import tempfile

source = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(os.environ.get("XDG_CACHE_HOME", Path.home()/".cache"))/"m3/picom.conf"
block = Path(__file__).with_name("forma-dock-picom.block").read_text()
if not source.is_file():
    sys.exit(0) if len(sys.argv) == 1 else sys.exit("Missing test compositor configuration")
text = source.read_text()
clean = re.sub(r'^  # Begin Forma anchored Rofi\n.*?^  # End Forma anchored Rofi\n', '', text, flags=re.M | re.S)
pattern = r"""(  # лаунчер — как диалог M3: из центра с лёгким подъёмом\n  \{ match = ")class_g = 'Rofi'(?: && class_i != 'forma-dock' && class_i != 'forma-dock-still')?(";\n    animations = \()"""
m = list(re.finditer(pattern, clean))
if len(m) == 1:
    updated = clean[:m[0].start()] + block + clean[m[0].start():]
    updated = re.sub(pattern, r"\1class_g = 'Rofi' && class_i != 'forma-dock' && class_i != 'forma-dock-still'\2", updated)
elif len(sys.argv) > 1 and '/* FORMA_TEST_RULES */' in clean:
    updated = clean.replace('/* FORMA_TEST_RULES */', block + "/* FORMA_TEST_RULES */")
else:
    sys.exit("Unknown Rofi compositor template; configuration left untouched")
if updated != text:
    with tempfile.NamedTemporaryFile(mode="w",dir=source.parent,prefix=".forma-rofi.",delete=False) as handle:
        handle.write(updated); temp=Path(handle.name)
    temp.chmod(source.stat().st_mode & 0o777)
    temp.replace(source)
