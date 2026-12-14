#!/usr/bin/env bash
# Build and inspect only. Never boot a VM, send input or start a locker.
set -euo pipefail
out=$(realpath -m "$1")
mkdir -p "$out"
unset FORMA_TRIAL_HASH
nix build --offline --no-write-lock-file --impure --out-link "$out/vm" --expr '
  let f = builtins.getFlake (toString ./.);
  in (f.inputs.nixpkgs.lib.nixosSystem {
    system="x86_64-linux";
    modules=[(f.inputs.nixpkgs.outPath + "/nixos/modules/virtualisation/qemu-vm.nix") ./tools/session/vm.nix];
  }).config.system.build.vm'
system=$(sed -n 's,.* init=\(/nix/store/[^ /]*-nixos-system-[^ /]*\)/init.*,\1,p' "$out"/vm/bin/run-*)
test -d "$system/sw"
theme="$system/sw/share/sddm/themes/forma"
conf=("$system"/etc/sddm.conf.d/*)
grep -qx 'Current=forma' "${conf[@]}"
grep -qx 'ThemeDir=/run/current-system/sw/share/sddm/themes' "${conf[@]}"
sessions=$(sed -n 's,^SessionDir=\(.*/xsessions\)$,\1,p' "${conf[@]}")
test -e "$sessions/none+i3.desktop"
diff -r tools/session/greeter "$theme"
test -x "$system/sw/bin/forma-lock"
test -x "$system/sw/bin/i3lock"
grep -Fq "$(readlink "$system/sw/bin/i3lock")" "$system/sw/bin/forma-lock"
{
  realpath "$out/vm" "$system" "$theme" "$sessions/none+i3.desktop" "$system/sw/bin/forma-lock" "$system/sw/bin/i3lock"
  grep -hE '^(Current=|ThemeDir=)' "${conf[@]}"
} | tee "$out/guest-paths.txt"
