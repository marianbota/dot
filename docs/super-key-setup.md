# Distro Blueprint: `Super` Key Setup (`cage` + `foot` + `tuios` + `keyd`)

## Why `Super` needs a dedicated layer in a terminal WM

1. On typical desktops (Hyprland, GNOME, KDE), the compositor intercepts
   `Super` before the terminal sees it. Under **`cage`**, there are no `Super`
   bindings, so `Super` passes straight through to the terminal.
2. Legacy terminal byte streams cannot encode `Super+<key>` or a bare tap of
   `Super` alone.
3. Even with Kitty Keyboard Protocol, most TUI frameworks do not enable
   modifier-only reporting (flag `8`) for bare `Super` taps.
4. Lightweight terminals like **`foot`** do not provide custom `send_text`
   keybind macros, so handling both bare taps and chords inside **`keyd`**
   (kernel `evdev`) keeps the ergonomics terminal-agnostic while leaving `Ctrl`
   untouched for apps and `tbrowser`.

## 1. Primary setup: `/etc/keyd/default.conf` (terminal-agnostic)

Starter file: [`configs/keyd/default.conf`](../configs/keyd/default.conf)

```ini
[ids]
*

[main]
# Tap Super alone -> enter tuios Window Mode (Ctrl+B)
# Hold Super + key -> direct tuios Window Mode chords
leftmeta = overload(tuios_nav, C-b)

[tuios_nav]
n = macro(C-b n)
w = macro(C-b w)
z = macro(C-b z)
p = C-p
space = macro(esc space)
tab = macro(C-b tab)
1 = macro(C-b 1)
2 = macro(C-b 2)
3 = macro(C-b 3)
4 = macro(C-b 4)
5 = macro(C-b 5)
6 = macro(C-b 6)
7 = macro(C-b 7)
8 = macro(C-b 8)
9 = macro(C-b 9)
```

> **Important:** Keep `[tuios_nav]` as a plain layer (do not use
> `[tuios_nav:M]`), otherwise `keyd` holds the `Meta` modifier while emitting
> the macros.

> **Tip:** Once you customize `tuios config edit`, change `tuios`'s prefix from
> `Ctrl+B` to an unused chord like `Ctrl+\` (`\x1c`), then replace `C-b` with
> `C-\` above so `Ctrl+B` stays free for Vim, Bash, and browsers.

## 2. Optional `x86` alternative: Ghostty `keybind` macros

On `x86` hardware with Desktop OpenGL 4.3+, if you opt to run Ghostty instead
of `foot`, you can keep `leftmeta = overload(meta, C-b)` in `keyd` and map the
chords directly in `~/.config/ghostty/config`.

Reference file: [`configs/ghostty/config`](../configs/ghostty/config)

```ini
# Direct Hyprland-style chords -> tuios Window Mode commands
keybind = super+n=text:\x02n
keybind = super+w=text:\x02w
keybind = super+z=text:\x02z
keybind = super+p=text:\x10
keybind = super+space=text:\x1b 
keybind = super+tab=text:\x02\t
keybind = super+1=text:\x021
keybind = super+2=text:\x022
keybind = super+3=text:\x023
keybind = super+4=text:\x024
keybind = super+5=text:\x025
keybind = super+6=text:\x026
keybind = super+7=text:\x027
keybind = super+8=text:\x028
keybind = super+9=text:\x029
```

## Key separation

- **Tap `Super`** → toggles `tuios` Window Mode.
- **Hold `Super + 1..9 / n / w / z / tab / space / p`** → single-chord
  window management via `keyd` (or Ghostty on the optional `x86` setup).
- **`Ctrl + ...`** → forwarded untouched to terminal apps and **tbrowser**
  (`Ctrl+L`, `Ctrl+T`, `Ctrl+W`, `Ctrl+C`, `Ctrl+V`, `Ctrl+R`, `Ctrl+Q`).
