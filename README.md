# cachy-mode

A one-click **Gaming ⇄ Dev** switch for AMD X3D + NVIDIA workstations running KDE Plasma 6.
It's built on CachyOS but works on any Arch-like distro. It lives in the system tray.

<p align="center"><img src="docs/screenshot.png" width="420" alt="cachy-mode widget"></p>

Dual-CCD X3D chips (7950X3D, 9950X3D, …) are fastest in games when the scheduler prefers the
**V-cache CCD**, and fastest at compiling and AI work when it prefers the **frequency CCD**. A GPU shared
with ComfyUI or local LLM servers also needs its VRAM freed before a heavy game. cachy-mode does both in one click:

| | Gaming | Dev |
|---|---|---|
| `amd_x3d_mode` | `cache` (V-cache CCD) | `frequency` |
| Power profile | performance | balanced |
| Your GPU services (systemd user units) | stopped, and cannot start | started |
| Companion (optional remote Compose app) | stopped | started |

- **Auto-switch** (optional): switches to Gaming while a Steam game runs and back when it exits.
  It only reverts switches it made itself.
- **Companion** (optional): a Docker Compose app on another host that uses this GPU (for example a bot that
  sends ComfyUI jobs). It follows the mode, and the widget has a switch to turn it on or off by hand.
- **Off stays off:** a service or companion that you turn off by hand stays off, through mode switches and reboots, until you turn it on.
- **Fails closed:** Gaming mode refuses while ComfyUI has queued jobs. The widget offers **Force** for that case.
- **Stays off in Gaming:** `install.sh` gives each service an `ExecCondition=` drop-in (`cachy-mode-gate.conf`).
  While the mode is Gaming, systemd skips every start: at boot, from a script, or from `systemctl --user start`.
- **Live stats:** CPU and GPU load charts, temperatures, the apps that use the most RAM, and every process that holds VRAM. **Free VRAM** makes ComfyUI unload its models and stay up.

## Requirements

- Linux ≥ 6.13 with the `amd_x3d_vcache` driver (dual-CCD X3D CPU). Without it, only the power profile and services switch.
- KDE Plasma 6, `power-profiles-daemon`, `jq`, `curl`, `libnotify`, `procps-ng`. `nvidia-smi` is optional (GPU stats).

## Install

```bash
git clone https://github.com/seanGSISG/cachy-mode ~/projects/cachy-mode
cd ~/projects/cachy-mode
./install.sh          # CLI → ~/.local/bin, user unit, tray widget (restarts plasmashell)
```

Writing the X3D mode needs root. Allow just that one write without a password:

```bash
sudo install -m 0440 examples/sudoers-cachy-mode /etc/sudoers.d/cachy-mode && sudo visudo -c
```

Choose which services to stop for gaming (optional; by default none are stopped):

```bash
mkdir -p ~/.config/cachy-mode && cp examples/config ~/.config/cachy-mode/config && $EDITOR ~/.config/cachy-mode/config
```

Run `./install.sh` again after you change `UNITS`, so the gates match.

## CLI

```
cachy-mode gaming [--force]   # switch to Gaming
cachy-mode dev                # switch to Dev
cachy-mode status [--json]    # what the widget reads
cachy-mode auto on|off        # Steam auto-switch (cachy-mode-auto.service)
cachy-mode companion on|off|status  # the remote Compose app (COMPANION_HOST in the config)
cachy-mode unit NAME on|off [--force]  # one service from UNITS; off lasts until you turn it on
cachy-mode free               # ComfyUI unloads its models and stays up
cachy-mode gate [UNIT]       # exit 1 in Gaming mode, or for a unit turned off by hand (the units' ExecCondition)
```

State lives in `~/.local/state/cachy-mode/` (a fixed path, so systemd and your shell agree). Re-run `./install.sh` to upgrade.
`bash tests/gate-test.sh` tests the gate with stub commands; it changes nothing on the machine.

## Uninstall

```bash
cachy-mode auto off
kpackagetool6 -t Plasma/Applet -r me.lsdmt.cachymode
unit_dir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
rm -f ~/.local/bin/cachy-mode "$unit_dir/cachy-mode-auto.service" "$unit_dir"/*.d/cachy-mode-gate.conf
systemctl --user daemon-reload
sudo rm -f /etc/sudoers.d/cachy-mode
```

## License

MIT
