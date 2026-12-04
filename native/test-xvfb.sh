#!/usr/bin/env bash
# Runs strictly on a private, authenticated Xvfb display. Never uses the host session bus.
set -euo pipefail
app=$(realpath "${1:?Usage: native/test-xvfb.sh APP OUTPUT-DIR}")
out=$(realpath -m "${2:?Provide a new output directory}")
mkdir "$out"
tmp=$(mktemp -d)
xp= wp= ap=
trap 'for p in "$ap" "$wp" "$xp"; do if [ -n "$p" ]; then kill "$p" 2>/dev/null || true; wait "$p" 2>/dev/null || true; fi; done; rm -rf "$tmp"' EXIT
old=${DISPLAY:-}
for n in $(seq 171 224); do
    if [[ ":$n" != "$old" && ! -S /tmp/.X11-unix/X$n && ! -f /tmp/.X$n-lock ]]; then
        export DISPLAY=:$n
        break
    fi
done
[[ ${DISPLAY:-} != "$old" ]]
export XAUTHORITY="$tmp/authority"
export DBUS_SESSION_BUS_ADDRESS="unix:path=$tmp/no-bus"
export HOME="$tmp/home" XDG_RUNTIME_DIR="$tmp/runtime" XDG_CONFIG_HOME="$tmp/config"
export QT_QPA_PLATFORM=xcb QT_QUICK_BACKEND=software QT_FORCE_STDERR_LOGGING=1
unset WAYLAND_DISPLAY I3SOCK QT_LOGGING_RULES
mkdir -m 700 "$HOME" "$XDG_RUNTIME_DIR" "$XDG_CONFIG_HOME"
cookie=$(od -An -tx1 -N16 /dev/urandom | tr -d ' \n')
touch "$XAUTHORITY"; chmod 600 "$XAUTHORITY"
xauth -f "$XAUTHORITY" add "$DISPLAY" MIT-MAGIC-COOKIE-1 "$cookie"
Xvfb "$DISPLAY" -screen 0 1280x800x24 -nolisten tcp -auth "$XAUTHORITY" >"$out/xvfb.log" 2>&1 & xp=$!
ready=0
for _ in $(seq 1 50); do
    kill -0 "$xp"
    if xwininfo -root >/dev/null 2>&1; then ready=1; break; fi
    sleep .05
done
[[ "$ready" == 1 ]]
printf 'font pango:monospace 8\nfloating_modifier Mod4\n' >"$tmp/i3"
i3 -c "$tmp/i3" >"$out/i3.log" 2>&1 & wp=$!
for _ in $(seq 1 50); do
    kill -0 "$wp"
    if i3-msg -t get_version >/dev/null 2>&1; then break; fi
    sleep .05
done
i3-msg -t get_version >/dev/null
for tile in power restart sleep lock; do
    for direction in forward reverse; do
        flags=()
        [[ $direction != reverse ]] || flags+=(--backward)
        for t in 0 33 67 100 167 250; do
            name="$out/$tile-$direction-$t"
            timeout 8s "$app" --frame "$t" --action "$tile" "${flags[@]}" --output "$name.png" >"$name.txt" 2>&1
        done
    done
done
timeout 8s "$app" --reduced --frame 33 --output "$out/reduced.png" >"$out/reduced.txt" 2>&1

"$app" --preview >"$out/keyboard.log" 2>&1 & ap=$!
id=$(timeout 8s xdotool search --sync --onlyvisible --name 'Forma M3' | head -n1)
timeout 4s xdotool windowactivate --sync "$id"
xdotool key Right F8
xdotool keydown Return; sleep .65; xdotool keyup Return
xdotool key F8
xdotool key Escape; sleep .29; xdotool key F8
xdotool key --delay 25 Return Escape; sleep .29; xdotool key F8
xdotool key Return; sleep .3; xdotool key Tab Return; sleep .3; xdotool key F8
xdotool key Escape
for _ in $(seq 1 30); do kill -0 "$ap" 2>/dev/null || break; sleep .03; done
! kill -0 "$ap" 2>/dev/null
wait "$ap"; ap=
python3 - "$out" <<'PY'
import json
from pathlib import Path
import sys
d=Path(sys.argv[1])
for p in sorted(d.glob("*-*-*.txt")):
    tile,direction,time = p.stem.split("-")
    t=int(time)
    lines = p.read_text().splitlines()
    assert len(lines)==1, (p,lines)
    x=json.loads(lines[0])
    assert x["mock"]==""
    assert x["pose"]["y"] + x["pose"]["h"] <= x["decisionY"]-10, (p,x)
    assert x["active"]==("back" if direction=="forward" else tile), (p,x)
    assert x["carrying"] == (t<250)
    assert (d/(p.stem+".png")).stat().st_size>10000, p
    if x["pose"]["w"]<=110: assert x["labelOpacity"]==0, (p,x)
assert len(list(d.glob("*-*-*.png")))==48
assert not json.loads((d/"reduced.txt").read_text())["carrying"]
logs = (d/"keyboard.log").read_text().splitlines()
states = [json.loads(l.removeprefix("qml: forma-state:")) for l in logs if l.startswith("qml: forma-state:")]
assert [(x["view"],x["active"],x["mock"]) for x in states] == [
  ("power","restart",""),("confirm","back",""),("power","restart",""),
  ("power","restart",""),("power","restart","restart"),
], logs
assert sum(l=="qml: preview-only:restart" for l in logs)==1, logs
print("PASS: 48 PNGs, reduced motion, arrow/focus, held Enter, Escape, rapid reversal, single mock action and close")
PY
