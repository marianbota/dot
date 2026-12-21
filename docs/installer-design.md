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
   - Binaries that may currently be running (such as `tuios`) are staged in a
     temporary directory and replaced atomically (`mv -f`) to avoid `ETXTBSY`
     ("Text file busy").
   - Source-built daemons (such as `keyd` on Bookworm) stop their service
     before `make install` and reload systemd units afterward.

4. **Recover from interrupted runs and stay non-interactive.**
   Run `dpkg --configure -a` before `apt-get update`, and pass
   `-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold` to
   `apt-get install` so re-runs never stall on dpkg prompts.

5. **Keep it safe to run from a live session.**
   Never run `systemctl start` or `systemctl restart` on `greetd.service`
   during installation; only `enable` it and set
   `systemctl set-default graphical.target`.

6. **Keep an explicit ownership boundary.**
   System paths managed by `install.sh`:
   - `/etc/xdg/foot/foot.ini`
   - `/etc/keyd/default.conf`
   - `/etc/greetd/config.toml`
   - `/usr/local/bin/tbrowser-session`
   - `/usr/local/bin/tuios`
   - `/var/cache/tuigreet` (ownership enforced recursively for the greeter user)

   User-level files under `$HOME` (for example, `~/.config/foot/foot.ini`) are
   intentionally left untouched and will override `/etc/xdg/*` if created
   manually.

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
