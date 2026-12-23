# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

cachy-mode switches an AMD X3D + NVIDIA workstation between Gaming and Dev mode: X3D CCD preference, power profile, GPU user services, and an optional remote Compose app (the "companion"). It is a Bash CLI plus Plasma 6 widgets in QML. There is no build step.

## Commands

```bash
bash tests/gate-test.sh    # all tests; stub commands in a throwaway HOME, no change to the machine
shellcheck -S warning bin/cachy-mode install.sh tests/gate-test.sh    # clean at this level
/usr/lib/qt6/bin/qmllint plasmoid/contents/ui/main.qml    # "Unqualified access" warnings are existing noise
./install.sh               # install or upgrade; restarts plasmashell
kpackagetool6 -t Plasma/Applet -u plasmoid-mini    # install.sh does not cover this widget; use -i the first time
```

The test file has no filter for a single test. Each `check "name" 'expression'` runs in order and depends on the state that earlier checks leave.

These act on the real desktop: `cachy-mode gaming` and `dev` stop or start services and the remote companion, and `install.sh` stops plasmashell and edits its config. Use the tests to verify CLI changes.

`~/.local/bin/cachy-mode` and `cachy-mode-auto.service` are symlinks into this checkout, so a CLI edit is live at once (restart `cachy-mode-auto.service` to update the running watcher). Widgets are copied packages: QML edits need a reinstall and a plasmashell restart.

## Architecture

`bin/cachy-mode` holds all the logic. Everything else calls it:

- **`plasmoid/`** (`me.lsdmt.cachymode`): the tray widget. It polls `status --json` and runs CLI subcommands. The JSON object at the end of `cmd_status` is its API; change both together.
- **`plasmoid-mini/`** (`me.lsdmt.cachymini`): a one-row panel widget. It does not use `status --json`: it reads the `mode` state file directly and gets VRAM/RAM from ksystemstats, to keep polling cheap. A change to the state file path or format breaks it.
- **`systemd/cachy-mode-auto.service`**: runs `cachy-mode watch`, the Steam game poll loop.
- **Gate drop-ins**: `install.sh` writes a `cachy-mode-gate.conf` with `ExecCondition=… cachy-mode gate %n` for each unit in `UNITS`, and removes gates for units no longer listed. Exit 1 makes systemd skip the start without a failure. Run `install.sh` again after `UNITS` changes.

User config is `${XDG_CONFIG_HOME:-~/.config}/cachy-mode/config`, sourced as Bash by both the CLI and `install.sh`.

### Rules that the code depends on

- State is always in `~/.local/state/cachy-mode/` and ignores `XDG_STATE_HOME`, because systemd, the widgets, and shells must agree on the path.
- `gaming` and `dev` write `mode` before they call `systemctl`. The gate reads that file, so the reverse order would let a unit start in Gaming or block it in Dev.
- `gaming` stops the companion before it checks the ComfyUI queue, so the companion cannot add a job after the check. If the queue has jobs, the switch exits 3 and restores the companion. Only `--force` overrides this.
- An `off.NAME` state file marks a unit (`NAME.service`) or `companion` that was turned off by hand. `dev` skips it and the gate refuses it, so only a manual "on" starts it.
- `auto_trigger` is 1 only when the watcher made the switch. The watcher returns to Dev only in that case, after three polls without a game.
- Mode switches and `companion on|off` take the `flock` in the state directory (exit 4 on timeout).
- `status` must stay fast: it returns the cached companion state and refreshes it over ssh in the background. `companion_probe` uses the state file's inode to avoid overwriting a newer toggle, so write state through `put` (temp file + rename).
- Missing hardware or tools (X3D driver, `nvidia-smi`, power profiles) must degrade to a log line or default value, not a failure.
- The X3D write uses `sudo -n tee`; the command must match `examples/sudoers-cachy-mode`.
- The system tray gives all its popups one saved size and ignores a widget's `Layout` hints. The tray widget therefore resizes its own window while it shows, and restores the height before Plasma saves it.
- `install.sh` stops plasmashell around the package swap, because a running shell drops tray entries whose package briefly disappears.
