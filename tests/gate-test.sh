#!/usr/bin/env bash
# Tests the Gaming-mode gate: install.sh writes one ExecCondition drop-in per unit in UNITS
# (and removes stale ones), `cachy-mode gate` refuses in Gaming only, and `gaming`/`dev` save
# the mode before they call systemctl. Runs in a throwaway HOME with stub commands, so it
# changes nothing on the machine. Usage: bash tests/gate-test.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/stub" "$T/home/.config/cachy-mode" "$T/home/.config/systemd/user/old.service.d"

# systemctl records the saved mode at the moment it runs; the other stubs only record the call
printf '#!/bin/sh\necho "systemctl $* mode=$(cat %s/home/.local/state/cachy-mode/mode 2>/dev/null)" >>"%s/calls"\n' "$T" "$T" >"$T/stub/systemctl"
for c in powerprofilesctl notify-send kpackagetool6 kreadconfig6 kwriteconfig6 curl sudo; do
  printf '#!/bin/sh\necho "%s $*" >>"%s/calls"\n' "$c" "$T" >"$T/stub/$c"
done
chmod +x "$T"/stub/*
# A stub that cannot run (noexec TMPDIR) would fall through to the real sudo or powerprofilesctl: stop first.
for s in "$T"/stub/*; do "$s" probe >/dev/null 2>&1 || { echo "cannot run test stub $s" >&2; exit 1; }; done
: >"$T/calls"
echo 'UNITS=(comfyui comfyui-mcp.service)' >"$T/home/.config/cachy-mode/config"
echo old >"$T/home/.config/systemd/user/old.service.d/cachy-mode-gate.conf"
touch "$T/home/.config/plasma-org.kde.plasma.desktop-appletsrc"

E=(env -i "HOME=$T/home" "PATH=$T/stub:/usr/bin:/bin")
# shellcheck disable=SC2034 # D and M are used inside the check strings
D=$T/home/.config/systemd/user
# shellcheck disable=SC2034
M=$T/home/.local/state/cachy-mode/mode
fails=0
check() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }
gate() { "${E[@]}" "$R/bin/cachy-mode" gate comfyui.service 2>/dev/null; }

check "install.sh succeeds" '"${E[@]}" bash "$R/install.sh" >"$T/install.log" 2>&1'
check "gates written for both units" '[[ -f $D/comfyui.service.d/cachy-mode-gate.conf && -f $D/comfyui-mcp.service.d/cachy-mode-gate.conf ]]'
check "stale gate removed" '[[ ! -e $D/old.service.d/cachy-mode-gate.conf ]]'
check "ExecCondition line" 'grep -qx "ExecCondition=/usr/bin/env HOME=%h PATH=/usr/bin:/bin %h/.local/bin/cachy-mode gate %n" "$D/comfyui.service.d/cachy-mode-gate.conf"'
# With no saved mode, the mode comes from the host's X3D setting: cache means Gaming.
x3d=$(compgen -G '/sys/bus/platform/drivers/amd_x3d_vcache/*/amd_x3d_mode' | head -1 || true)
if [[ -n $x3d && $(cat "$x3d") == cache ]]; then
  check "first run on an X3D host set to cache: gate refuses" 'gate; [[ $? == 1 ]]'
else
  check "first run (no saved mode): gate opens" 'gate'
fi
echo 'UNITS=(comfyui)' >"$T/home/.config/cachy-mode/config"
check "re-install succeeds" '"${E[@]}" bash "$R/install.sh" >"$T/install.log" 2>&1'
check "no temp files left" '! compgen -G "$D/*.d/cachy-mode-gate.conf.*" >/dev/null'
check "re-install keeps the listed gate, drops the unlisted one" '[[ -f $D/comfyui.service.d/cachy-mode-gate.conf && ! -e $D/comfyui-mcp.service.d/cachy-mode-gate.conf ]]'
echo 'UNITS=(comfyui comfyui-mcp.service)' >"$T/home/.config/cachy-mode/config"

: >"$T/calls"; "${E[@]}" "$R/bin/cachy-mode" gaming >/dev/null 2>&1
check "gaming saved" '[[ $(cat "$M") == gaming ]]'
check "gaming saves mode, then stops units" 'grep -qx "systemctl --user stop comfyui comfyui-mcp.service mode=gaming" "$T/calls"'
check "gate exits 1 in gaming" 'gate; [[ $? == 1 ]]'

: >"$T/calls"; "${E[@]}" "$R/bin/cachy-mode" dev >/dev/null 2>&1
check "dev saved" '[[ $(cat "$M") == dev ]]'
check "dev saves mode, then starts units" 'grep -qx "systemctl --user start comfyui comfyui-mcp.service mode=dev" "$T/calls"'
check "gate open in dev" 'gate'

unit() { : >"$T/calls"; "${E[@]}" "$R/bin/cachy-mode" unit "$@" >/dev/null 2>&1; }
check "unit off stops only that unit" 'unit comfyui off && grep -q "^systemctl --user stop comfyui mode=dev" "$T/calls" && ! grep -q "stop.*mcp" "$T/calls"'
check "unit on starts it, with or without .service" 'unit comfyui-mcp on && grep -q "^systemctl --user start comfyui-mcp.service mode=dev" "$T/calls"'
check "unit refuses a name not in UNITS" 'unit sshd off; [[ $? == 2 ]] && ! grep -q "^systemctl" "$T/calls"'
printf '#!/bin/sh\necho \x27{"queue_running":[1],"queue_pending":[]}\x27\n' >"$T/stub/curl"
check "unit off refuses while ComfyUI has jobs" 'unit comfyui off; [[ $? == 3 ]] && ! grep -q "^systemctl" "$T/calls"'
check "unit off --force stops it anyway" 'unit comfyui off --force && grep -q "^systemctl --user stop comfyui " "$T/calls"'
: >"$T/calls"; "${E[@]}" "$R/bin/cachy-mode" dev >/dev/null 2>&1
check "dev leaves a unit that was turned off by hand" 'grep -q "^systemctl --user start comfyui-mcp.service mode=dev" "$T/calls"'
check "gate refuses a unit that was turned off by hand" 'gate; [[ $? == 1 ]]'
check "unit on opens the gate again" 'unit comfyui on && gate'
printf '#!/bin/sh\nexit 7\n' >"$T/stub/curl"
"${E[@]}" "$R/bin/cachy-mode" gaming >/dev/null 2>&1
check "unit on refuses in Gaming" 'unit comfyui on; [[ $? == 1 ]] && ! grep -q "^systemctl" "$T/calls"'
: >"$T/calls"; "${E[@]}" "$R/bin/cachy-mode" dev >/dev/null 2>&1
check "dev clears the start limit before it starts" '[[ $(grep -E "^systemctl --user (reset-failed|start) " "$T/calls" | head -1) == "systemctl --user reset-failed comfyui comfyui-mcp.service mode=dev" ]]'

# XDG_CONFIG_HOME: config is read from there and the gates go under it, including stale-gate removal
X=$T/xdg; mkdir -p "$X/cachy-mode" "$X/systemd/user/old.service.d"
echo 'UNITS=(comfyui)' >"$X/cachy-mode/config"; echo old >"$X/systemd/user/old.service.d/cachy-mode-gate.conf"
check "install.sh succeeds with XDG_CONFIG_HOME" '"${E[@]}" "XDG_CONFIG_HOME=$X" bash "$R/install.sh" >"$T/install.log" 2>&1'
check "XDG: gate written, stale gate removed" '[[ -f $X/systemd/user/comfyui.service.d/cachy-mode-gate.conf && ! -e $X/systemd/user/old.service.d/cachy-mode-gate.conf ]]'

check "state ignores XDG_STATE_HOME" '"${E[@]}" "XDG_STATE_HOME=$T/elsewhere" "$R/bin/cachy-mode" gaming >/dev/null 2>&1; [[ $(cat "$M") == gaming && ! -e $T/elsewhere ]]'

echo "failures: $fails"
exit "$fails"
