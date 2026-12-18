#!/usr/bin/env bash
# Install/upgrade cachy-mode: CLI symlink, user unit, Plasma widget pinned in the
# system tray. Idempotent. plasmashell is stopped around the package swap:
# a running shell drops tray entries whose package briefly disappears.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
ID=me.lsdmt.cachymode
RC=~/.config/plasma-org.kde.plasma.desktop-appletsrc

unit_dir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
mkdir -p ~/.local/bin "$unit_dir"
ln -sfn "$here/bin/cachy-mode" ~/.local/bin/cachy-mode
ln -sfn "$here/systemd/cachy-mode-auto.service" "$unit_dir/cachy-mode-auto.service"

# Gate each unit in UNITS: in Gaming mode it cannot start (boot, scripts, agents).
# New gates are written first; then a unit taken out of UNITS loses its old gate.
UNITS=()
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/cachy-mode/config"
# shellcheck source=/dev/null
[[ -f $CONFIG ]] && source "$CONFIG"
gated=" ${UNITS[*]%.service} "
for u in $gated; do # temp file + rename: a gate is never empty or half written
  gate="$unit_dir/$u.service.d/cachy-mode-gate.conf"
  mkdir -p "${gate%/*}"
  tmp=$(mktemp "$gate.XXXXXX")
  printf '%s\n' '# Written by cachy-mode install.sh: in Gaming mode this unit does not start.' \
    '[Service]' 'ExecCondition=/usr/bin/env HOME=%h PATH=/usr/bin:/bin %h/.local/bin/cachy-mode gate %n' >"$tmp"
  mv -f "$tmp" "$gate"
done
for f in "$unit_dir"/*.d/cachy-mode-gate.conf; do
  [[ -e $f ]] || continue
  u=$(basename "$(dirname "$f")" .service.d)
  [[ $gated == *" $u "* ]] || rm -f "$f"
done
systemctl --user daemon-reload

systemctl --user stop plasma-plasmashell
cp -a "$RC" "$RC.bak-cachymode"
kpackagetool6 -t Plasma/Applet -u "$here/plasmoid" 2>/dev/null || kpackagetool6 -t Plasma/Applet -i "$here/plasmoid"

# The system tray lives in an applet whose group holds plugin=org.kde.plasma.systemtray
tray=$(grep -B8 '^plugin=org.kde.plasma.systemtray$' "$RC" | grep -oP '^\[Containments\]\[\K[0-9]+\]\[Applets\]\[[0-9]+(?=\]$)' | tail -1 || true)
if [[ -n $tray ]]; then
  G=(--file "$RC" --group Containments --group "${tray%%]*}" --group Applets --group "${tray##*[}" --group General)
  for k in extraItems shownItems; do
    cur=$(kreadconfig6 "${G[@]}" --key "$k")
    [[ ",$cur," == *",$ID,"* ]] || kwriteconfig6 "${G[@]}" --key "$k" "${cur:+$cur,}$ID"
  done
else
  echo "warning: system tray not found; add Cachy Mode via System Tray settings → Entries" >&2
fi
systemctl --user start plasma-plasmashell
echo "Installed cachy-mode (tray: ${tray:-not found})."
