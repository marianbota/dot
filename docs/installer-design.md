# Installer Design: Idempotency & Reinstallability Contract

## Core Rule

Re-running [`install.sh`](../install.sh) on an already-configured machine must
converge to the **same system state as a fresh install** — including after
config updates, version changes, or an interrupted previous run — so testing
changes never requires re-flashing an SD card.

## Rules Every Future Change Must Follow

1. **Overwrite whole managed files; never append (`>>`).**
   Deploy every managed config and script atomically via `install_atomic` /
   `install_file_with_backup` (write to a temp file in the destination
   directory, then `mv -f` into place).

2. **Preserve pre-distro originals once.**
   `install_file_with_backup` creates `<dest>.bak` only when `<dest>.bak` does
   not already exist, so repeated runs never overwrite the original backup.

3. **Force package and binary convergence.**
   - `.deb` installs (such as `tbrowser`) pass `--reinstall --allow-downgrades`
     so a rebuilt same-version package or older `--tbrowser-version` always
     applies.
   - Upstream `tuios/install.sh` ignores `INSTALL_DIR` and installs directly
     into `/usr/local/bin/tuios` (with an atomic fallback copy if placed under
     `/root/.local/bin/tuios`); managed configs, scripts, and dotfiles are
     replaced atomically via `install_atomic` (`mv -f`) to avoid `ETXTBSY`
     ("Text file busy").
   - `cliamp` is downloaded from GitHub Releases and installed atomically to
     `/usr/local/bin/cliamp` via `install_atomic` (`mv -f`).
   - `bluetui` is downloaded from GitHub Releases and installed atomically to
     `/usr/local/bin/bluetui` via `install_atomic` (`mv -f`).
   - Source-built daemons (such as `keyd` on Bookworm) stop their service
     before `make install` and reload systemd units afterward.
   - Nerd Font installs replace `/usr/local/share/fonts/nerd-fonts/JetBrainsMono/`
     cleanly and rebuild the font cache via `fc-cache -f /usr/local/share/fonts`.
     Staging uses disk-backed `/var/tmp` (with `TMPDIR` exported) instead of
     RAM-backed `/tmp`, and Step 10 extracts `JetBrainsMonoNerdFontMono-*.ttf`
     (with full-archive fallback) plus removes downloaded artifacts after each
     step so 512 MB boards like the Raspberry Pi Zero 2 W never exhaust `tmpfs`.

4. **Recover from interrupted runs and stay non-interactive.**
   Run `dpkg --configure -a` before `apt-get update`, and pass
   `-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold` to
   `apt-get install` so re-runs never stall on dpkg prompts.

5. **Keep it safe to run from a live session.**
   Never run `systemctl start` or `systemctl restart` on `greetd.service` or
   `NetworkManager.service` during installation (so live desktop and SSH
   sessions stay connected); only `enable` them and set
   `systemctl set-default graphical.target`. PipeWire/WirePlumber user units are
   enabled globally (`systemctl --global enable`), never started inside root's
   session.

6. **Keep an explicit ownership boundary.**
   System paths managed by `install.sh`:
   - `/etc/keyd/default.conf`
   - `/etc/udev/rules.d/61-tbrowser-rfkill.rules`
   - `/etc/greetd/config.toml`
   - `/usr/local/bin/tbrowser-session`
   - `/usr/local/bin/tuios`
   - `/usr/local/bin/cliamp`
   - `/usr/local/bin/bluetui`
   - `/usr/local/share/fonts/nerd-fonts/JetBrainsMono/`
   - `/var/cache/tuigreet` (ownership enforced recursively for the greeter user)
   - `/etc/skel/<dotfile>` (mirrored from `dotfiles/` for newly created users)

   User dotfiles managed by `install.sh`:
   - Every regular file or symlink placed under `dotfiles/` in the repository
     (excluding `.gitkeep`) is mirrored into both `/etc/skel` and the target
     user's `$HOME` (`$SUDO_USER` when invoked with `sudo`, or `--user <name>`).
     This includes `dotfiles/.config/foot/foot.ini`, deployed to
     `~/.config/foot/foot.ini` and `/etc/skel/.config/foot/foot.ini` (instead
     of modifying `/etc/xdg/foot/foot.ini`), and `dotfiles/.config/tuios/`
     (`config.toml` and `dock/*.sh` for `custom/network`, `custom/bluetooth`,
     and `custom/audio`).
   - Existing files are backed up once to `*.bak` and then atomically replaced
     on every re-run; any newly created parent directories under `$HOME` are
     owned by the target user.
   - Files in `$HOME` that are not present in `dotfiles/` are left untouched.

7. **Browser switching note.**
   Switching `--browser` installs the newly requested browser without purging
   previously installed browsers; remove unused browsers manually via `apt` if
   disk space is tight.

## Verification Checklist for Installer Changes

- `bash -n install.sh && sh -n scripts/tbrowser-session`
- `./install.sh --dry-run` (local repo mode)
- `cp install.sh /tmp/test-dot-install.sh && bash /tmp/test-dot-install.sh --dry-run && rm -f /tmp/test-dot-install.sh` (standalone mode)
- `bash -s -- --dry-run < install.sh` (piped stdin mode)
- Run `sudo bash install.sh` **twice** on a target device (including once from
  inside a live `cage` + `foot` + `tuios` session) and reboot to verify clean
  convergence.
