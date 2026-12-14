#!/usr/bin/env bash
# One sequential run in fresh output directories. Never use a live display or greeter.
set -euo pipefail
cd "$(dirname "$0")/../.."
export PYTHONDONTWRITEBYTECODE=1 OPENBLAS_NUM_THREADS=1
export PIPEWIRE_REMOTE=forma-fixture-only PULSE_SERVER=unix:/no-pulse DBUS_SYSTEM_BUS_ADDRESS=unix:path=/no-system
py=${PYTHON:-python3}
rofi=${ROFI:-$(command -v rofi)}
base=${BASE_PANEL:-}
dest=$(realpath -m "${1:?Pass a new evidence directory}")
mkdir -m 700 "$dest"
panel=$(nix build --offline --no-write-lock-file --out-link "$dest/panel" .#forma-workspace-panel --print-out-paths)
cursor=$(nix build --offline --no-write-lock-file --out-link "$dest/cursors" .#forma-cursor --print-out-paths)
app="$panel/bin/forma-workspace-panel"
picom="$PWD/tests/grouped/picom.conf"
printf '%s\n' "$(git rev-parse HEAD)" "$panel" "$cursor" > "$dest/build.txt"
test -x "$rofi"
run_case() {
  local script=$1 label=$2
  shift 2
  echo "Running $label"
  "$py" "tests/grouped/$script.py" "$app" "$dest/$label" "$picom" "$@"
}
"$py" tests/forma-sound-x11.py "$app" "$dest/distance" "$picom" edges
if [[ -n "$base" ]]; then
  "$py" tests/grouped/settings.py "$base" "$dest/pre" "$picom" 365 dark reduced before
fi
run_case settings light 1440
run_case settings dark 1440 dark
run_case settings narrow 365 dark reduced
run_case settings still 365 reduced
run_case cursor phinger 1440 /run/current-system/sw/share/icons phinger-cursors-dark "$rofi"
run_case cursor cursor 1440 "$cursor/share/icons" Forma "$rofi"
run_case entry wide 1440
run_case entry small 365 dark reduced
echo "Completed $dest"
