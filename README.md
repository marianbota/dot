# Lightweight Terminal Distro

A minimal Linux desktop blueprint targeting low-resource machines (down to a
**Raspberry Pi Zero 2 W** on Raspberry Pi OS Lite 64-bit) as well as minimal
Debian `x86_64` / `arm64` installs:

- **`cage`** — minimal Wayland compositor hosting one fullscreen window (`-s`
  enabled for `Ctrl+Alt+F2..F6` VT switching).
- **`foot`** — lightweight Wayland-native terminal emulator (zero-OpenGL,
  CPU/pixman renderer) with **Sixel** graphics enabled and **JetBrainsMono
  Nerd Font Mono**.
- **`JetBrainsMono Nerd Font`** — installed system-wide to
  `/usr/local/share/fonts/nerd-fonts/JetBrainsMono/` for icons and glyphs in
  `tuios` and terminal apps.
- **`tuios`** — terminal window manager providing multiple panes/windows inside
  `foot` (avoiding `cage`'s single-window limit).
- **`keyd`** — kernel `evdev` daemon handling bare `Super` taps and
  `Super+<key>` chords uniformly across terminals.
- **`greetd` + `tuigreet`** — minimal username/password login screen (falls
  back to `agreety` when `tuigreet` is unavailable in `apt`).
- **`tbrowser`** — embedded headless Wayland compositor rendering unmodified
  browsers inside `tuios` panes (via Sixel / KGP).
- **`epiphany-browser`** — default PoC browser (with optional `chromium` or
  `firefox-esr`).
- **`cliamp`** (`https://www.cliamp.stream/`) — Winamp-inspired terminal music
  player (installed to `/usr/local/bin/cliamp` with `alsa-utils`).
- **`network-manager` + `bluez` + `bluetui`** — Wi-Fi/Ethernet and Bluetooth
  backends wired into custom `tuios` dock widgets.
- **`pipewire` + `wireplumber` + `pulsemixer`** — minimal audio stack (with
  `pipewire-alsa`, `pipewire-pulse`, and `libspa-0.2-bluetooth`) covering
  browser audio, `cliamp`, and Bluetooth headphones; skippable via
  `--skip-audio` for ALSA-only low-RAM builds.

## PoC Installation

On a fresh **Raspberry Pi OS Lite (64-bit)** or minimal **Debian** (`amd64` /
`arm64`) installation:

### Download and run standalone

```sh
curl -fsSLO https://raw.githubusercontent.com/marianbota/dot/main/install.sh
sudo bash install.sh
```

Or run directly via pipe:

```sh
curl -fsSL https://raw.githubusercontent.com/marianbota/dot/main/install.sh | sudo bash
```

### Or clone the repository

```sh
git clone https://github.com/marianbota/dot.git
cd dot
sudo ./install.sh
```

Preview actions without modifying the system or requiring root:

```sh
./install.sh --dry-run
```

Common options:

```sh
# Install a different browser (epiphany | chromium | firefox | all)
sudo ./install.sh --browser chromium

# Override tbrowser GitHub release version (default: 0.1.0)
sudo ./install.sh --tbrowser-version 0.1.0

# Install tbrowser from a local .deb instead of downloading
sudo ./install.sh --tbrowser-deb ./tbrowser_0.1.0_arm64.deb

# Fetch configs/dotfiles from a specific branch/tag when running standalone (default: main)
sudo bash install.sh --repo-ref main

# Target a specific user's home directory for dotfiles/ (default: $SUDO_USER)
sudo ./install.sh --user pi

# Skip components you already have installed
sudo ./install.sh --skip-tuios --skip-tbrowser --skip-cliamp --skip-bluetui --skip-audio --skip-font --skip-dotfiles
```

### Custom `tuios` dock components

[`dotfiles/.config/tuios/config.toml`](./dotfiles/.config/tuios/config.toml)
adds two interactive widgets to the right side of the `tuios` dock:

- **`custom/network`** (`network.sh` / `network-click.sh`) — shows Ethernet or
  Wi-Fi signal/SSID via `nmcli` (with `/sys/class/net` fallback).
  - **Left-click:** opens `nmtui` in a new `tuios` window.
  - **Middle-click:** toggles Wi-Fi radio on/off.
- **`custom/bluetooth`** (`bluetooth.sh` / `bluetooth-click.sh`) — shows
  Bluetooth adapter state and connected device(s) via `bluetoothctl`.
  - **Left-click:** opens `bluetui` (or `bluetoothctl` fallback) in a new
    `tuios` window.
  - **Middle-click:** toggles Bluetooth power on/off.
- **`custom/audio`** (`audio.sh` / `audio-click.sh`) — shows default output
  volume and mute state via `wpctl` (with `amixer` fallback).
  - **Left-click:** opens `pulsemixer` (or `alsamixer` fallback) in a new
    `tuios` window.
  - **Middle-click:** toggles mute.

> **Note:** Right-click anywhere on the `tuios` dock opens `tuios`'s built-in
> dock context menu before reaching custom components, so quick-toggles use
> middle-click.

### Custom user dotfiles (`dotfiles/`)

Drop any user configuration file under [`dotfiles/`](./dotfiles/) matching its
layout relative to `$HOME` (for example, `dotfiles/.config/tuios/config.toml`
or `dotfiles/.bashrc`). On every run, `install.sh` automatically mirrors and
atomically replaces those files into both `/etc/skel` and the target user's
`$HOME` (`$SUDO_USER`, or `--user <name>`), backing up any pre-existing file
once to `*.bak` and creating missing subdirectories owned by that user. This
works identically from a local clone or when running `install.sh` standalone.

### Re-running & Idempotency

[`install.sh`](./install.sh) is designed to be safely re-run over and over —
including from inside a live `cage` + `foot` + `tuios` session or after an
interrupted run — converging to the same state as a fresh install without
needing to re-flash an SD card. See
[`docs/installer-design.md`](./docs/installer-design.md) for the contract and
ownership boundaries.

After installation completes, reboot to launch the `greetd` login screen:

```sh
sudo reboot
```

Press `Ctrl+Alt+F2` at any time to switch to a fallback TTY.

## Session launch

Launched by `greetd` via `/usr/local/bin/tbrowser-session`:

```sh
cage -s -- foot tuios
```

## Layout

- [`install.sh`](./install.sh) — PoC installer for Raspberry Pi OS Lite
  (64-bit) and minimal Debian (`amd64` / `arm64`)
- [`scripts/tbrowser-session`](./scripts/tbrowser-session) — Wayland session
  wrapper launched by `greetd`
- [`dotfiles/.config/foot/foot.ini`](./dotfiles/.config/foot/foot.ini) — default
  `foot` config with Sixel enabled and `JetBrainsMono Nerd Font Mono` (deployed
  to `~/.config/foot/foot.ini` and `/etc/skel/.config/foot/foot.ini`)
- [`dotfiles/.config/tuios/`](./dotfiles/.config/tuios/) — `tuios` config and
  custom dock scripts for Wi-Fi/Ethernet, Bluetooth, and Audio
- [`dotfiles/`](./dotfiles/) — user dotfiles mirrored into `$HOME` and
  `/etc/skel` on every install run (`.gitkeep` is ignored)
- [`configs/keyd/default.conf`](./configs/keyd/default.conf) — `keyd` config
  providing bare `Super` tap and `Super+<key>` chords (`/etc/keyd/default.conf`)
- [`configs/greetd/config.toml`](./configs/greetd/config.toml) — template
  `greetd` config (`/etc/greetd/config.toml`)
- [`configs/ghostty/config`](./configs/ghostty/config) — optional `x86`
  Ghostty config reference for `~/.config/ghostty/config`
- [`docs/installer-design.md`](./docs/installer-design.md) — idempotency &
  reinstallability contract for `install.sh`
- [`docs/super-key-setup.md`](./docs/super-key-setup.md) — `Super` key design
  and key separation (`Super` → `tuios`, `Ctrl` → apps & `tbrowser`)
