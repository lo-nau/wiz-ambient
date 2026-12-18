# wiz-ambient

Ambient-light automation daemon, CLI, and [Omarchy](https://omarchy.org/) shell bar widget for controlling local WiZ smart bulbs and plugs over UDP — using your laptop's built-in IIO ambient light sensor.

## Features

- **Zero external dependencies:** Pure Python 3 standard library CLI & daemon (`bin/wiz-ambient`) talking directly to WiZ devices over local UDP port `38899`.
- **Bulbs & plugs:** Auto-detects bulbs vs. smart plugs (`getSystemConfig`) and omits `dimming` for plugs.
- **Feedback-compensated hysteresis:** Uses a rolling median of lux readings, measures `light_delta` 5 seconds after switching lights on to subtract the bulbs' own light from the room estimate, and enforces a minimum on-time (`min_on_minutes`) to prevent oscillation.
- **Lid & display aware:** Checks `hyprctl monitors all -j` and automatically pauses when the laptop's internal display is disabled, asleep (`dpmsStatus: false`), or closed.
- **Quiet hours:** Automatically pauses overnight (`23:00–07:00` by default) so waking your laptop late at night won't turn lights back on after a bedtime automation turns them off.
- **Manual hold & iOS app friendly:** Edge-triggered zone transitions avoid fighting the WiZ app; manual switches pause automation for `manual_hold_minutes` (60 min default).
- **Omarchy bar widget (`lo.wiz-ambient`):**
  - Live icon states: auto on/off, manual on/off, quiet hours moon-bulb, and offline alert.
  - **Left-click:** Opens a keyboard-focusable popup card with current lux, estimated room lux, a **Sensitivity** slider, a **Quiet hours** toggle, inline click-to-rename for each device, per-device **On / Off** buttons, and **All on / All off / Auto** controls.
  - **Right-click:** Toggles Auto mode on/off.
- **Firewall-friendly discovery:** Broadcasts `getPilot` on the LAN and falls back to a fast `/24` unicast sweep when a host firewall (`ufw`) drops broadcast replies, plus automatic IP recovery by MAC if DHCP leases change.

## Installation

### Full install (daemon + systemd user service + Omarchy bar widget)

```bash
git clone https://github.com/lo-nau/wiz-ambient.git
cd wiz-ambient
./install.sh
```

Then discover your WiZ devices on the local network:

```bash
wiz-ambient discover
```

> **Note:** Make sure **Allow local communication** is enabled in the WiZ mobile app (**Settings → Security / Privacy**) and that your router does not have **2.4 GHz AP/client isolation** enabled (WiZ devices connect over 2.4 GHz Wi‑Fi).

### Bar widget only (via Omarchy plugin manager)

```bash
omarchy plugin add https://github.com/lo-nau/wiz-ambient --enable
```

If you install via `omarchy plugin add`, copy `bin/wiz-ambient` to `~/.local/bin/wiz-ambient` and `systemd/wiz-ambient.service` to `~/.config/systemd/user/` (or run `./install.sh` from `~/.config/omarchy/plugins/lo.wiz-ambient`).

## CLI Usage

```bash
wiz-ambient discover                      # Scan LAN and save devices to config.json
wiz-ambient lux                           # Print current ambient light sensor reading (lux)
wiz-ambient status [--json]               # Show automation, quiet hours, and device status
wiz-ambient on | off | toggle             # Control all enabled devices (starts manual hold)
wiz-ambient device <mac|name> on|off|toggle  # Control a single device
wiz-ambient rename <mac|name> "<new>"     # Rename a device (preserved across rediscovery)
wiz-ambient auto on|off|toggle            # Toggle automatic mode (turning on clears manual hold)
wiz-ambient sensitivity <lux> [--off-above <lux>]  # Adjust turn-on / turn-off thresholds
wiz-ambient quiet on|off|toggle           # Toggle quiet hours
wiz-ambient quiet set 23:00 07:00         # Set quiet hours window (24-hour HH:MM)
```

## Configuration

Settings are stored in `~/.config/wiz-ambient/config.json` (see [`config.example.json`](config.example.json)):

| Key | Default | Description |
| --- | --- | --- |
| `on_below` | `40` | Turn lights on when estimated ambient light drops below this lux |
| `off_above` | `250` | Turn lights off when estimated ambient light rises above this lux |
| `poll_seconds` | `10` | Sensor poll interval in seconds |
| `sustain_samples` | `6` | Rolling window size for median lux smoothing |
| `min_on_minutes` | `10` | Minimum minutes lights stay on before auto turn-off |
| `manual_hold_minutes` | `60` | Pause duration after manual on/off/toggle actions |
| `bulb_dimming` | `80` | Brightness (`10`–`100`) sent to bulbs when turned on (omitted for plugs) |
| `internal_monitor` | auto | Hyprland internal display name (e.g. `eDP-1`) checked for lid/DPMS pause |
| `quiet_hours_enabled` | `true` | Pause automatic switching during quiet hours |
| `quiet_hours_start` | `"23:00"` | Quiet hours start time (`HH:MM`, local time) |
| `quiet_hours_end` | `"07:00"` | Quiet hours end time (`HH:MM`, local time) |

Runtime state and control files live in `~/.local/state/wiz-ambient/` (`state.json` and `control.json`).

## Service Logs

```bash
systemctl --user status wiz-ambient.service
journalctl --user -u wiz-ambient.service -f
```

## License

MIT
