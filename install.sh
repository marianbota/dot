#!/usr/bin/env bash
set -euo pipefail

# INVARIANT: This installer must remain strictly idempotent and safe to re-run
# (including from a live session or after an interrupted run). Re-running must
# converge to the same system state as a fresh install. See docs/installer-design.md.

SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

REPO_ARCHIVE_BASE="${REPO_ARCHIVE_BASE:-https://github.com/marianbota/dot/archive}"
REPO_REF="${REPO_REF:-main}"
NERD_FONT_NAME="JetBrainsMono"
NERD_FONT_URL="${NERD_FONT_URL:-https://github.com/ryanoasis/nerd-fonts/releases/latest/download/${NERD_FONT_NAME}.tar.xz}"
CLIAMP_URL=""
BLUETUI_URL=""

BROWSER="epiphany"
TBROWSER_VERSION="0.1.0"
TBROWSER_DEB=""
TARGET_USER=""
SKIP_TUIOS=false
SKIP_TBROWSER=false
SKIP_CLIAMP=false
SKIP_BLUETUI=false
SKIP_AUDIO=false
SKIP_FONT=false
SKIP_DOTFILES=false
DRY_RUN=false

log() {
    printf '[info] %s\n' "$*"
}

warn() {
    printf '[warn] %s\n' "$*" >&2
}

die() {
    printf '[error] %s\n' "$*" >&2
    exit 1
}

usage() {
    cat <<'EOF'
Usage: sudo ./install.sh [OPTIONS]

Install the minimal Debian/Raspberry Pi OS Lite terminal desktop stack:
  cage + foot (Sixel) + tuios + keyd + greetd (tuigreet/agreety) + tbrowser + cliamp + bluetui

Options:
  --browser <choice>          Browser to install: epiphany, chromium, firefox, all
                              (default: epiphany)
  --tbrowser-version <ver>    tbrowser GitHub release version without leading 'v'
                              (default: 0.1.0)
  --tbrowser-deb <path>       Install tbrowser from a local .deb file instead of
                              downloading from GitHub Releases
  --user <name>               Target user whose home directory receives dotfiles/
                              (default: $SUDO_USER when run with sudo)
  --skip-tuios                Skip installing tuios
  --skip-tbrowser             Skip installing tbrowser
  --skip-cliamp               Skip installing cliamp
  --skip-bluetui              Skip installing bluetui
  --skip-audio                Skip PipeWire audio stack and pulsemixer (ALSA only)
  --skip-font                 Skip installing JetBrainsMono Nerd Font
  --skip-dotfiles             Skip mirroring dotfiles/ to $HOME and /etc/skel
  --repo-ref <ref>            Git branch or tag to fetch repo archive from when run
                              standalone (default: main)
  --dry-run                   Print planned actions without modifying the system
                              (does not require root)
  -h, --help                  Show this help message and exit
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --browser)
            [[ $# -ge 2 ]] || die "Missing value for --browser"
            BROWSER="$2"
            shift 2
            ;;
        --tbrowser-version)
            [[ $# -ge 2 ]] || die "Missing value for --tbrowser-version"
            TBROWSER_VERSION="$2"
            shift 2
            ;;
        --tbrowser-deb)
            [[ $# -ge 2 ]] || die "Missing value for --tbrowser-deb"
            TBROWSER_DEB="$2"
            shift 2
            ;;
        --user)
            [[ $# -ge 2 ]] || die "Missing value for --user"
            TARGET_USER="$2"
            shift 2
            ;;
        --skip-tuios)
            SKIP_TUIOS=true
            shift
            ;;
        --skip-tbrowser)
            SKIP_TBROWSER=true
            shift
            ;;
        --skip-cliamp)
            SKIP_CLIAMP=true
            shift
            ;;
        --skip-bluetui)
            SKIP_BLUETUI=true
            shift
            ;;
        --skip-audio)
            SKIP_AUDIO=true
            shift
            ;;
        --skip-font)
            SKIP_FONT=true
            shift
            ;;
        --skip-dotfiles)
            SKIP_DOTFILES=true
            shift
            ;;
        --repo-ref)
            [[ $# -ge 2 ]] || die "Missing value for --repo-ref"
            REPO_REF="$2"
            shift 2
            ;;
        --dry-run)
            DRY_RUN=true
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "Unknown option: $1 (try --help)"
            ;;
    esac
done

case "$BROWSER" in
    epiphany|chromium|firefox|all)
        ;;
    *)
        die "Invalid --browser value: '$BROWSER' (expected: epiphany, chromium, firefox, or all)"
        ;;
esac

# Strip an accidental leading 'v' on --tbrowser-version.
TBROWSER_VERSION="${TBROWSER_VERSION#v}"
[[ -n "$TBROWSER_VERSION" ]] || die "--tbrowser-version cannot be empty"

if [[ -n "$TBROWSER_DEB" ]]; then
    [[ -f "$TBROWSER_DEB" ]] || die "Local tbrowser .deb not found: $TBROWSER_DEB"
    # Ensure apt-get treats it as a file path rather than a package name.
    if [[ "$TBROWSER_DEB" != /* ]]; then
        TBROWSER_DEB="$(cd "$(dirname "$TBROWSER_DEB")" && pwd)/$(basename "$TBROWSER_DEB")"
    fi
fi

if [[ "$DRY_RUN" != true && "$EUID" -ne 0 ]]; then
    die "Please run as root (e.g., sudo ./install.sh), or pass --dry-run to preview actions."
fi

# Resolve target user for dotfiles/ deployment (defaults to $SUDO_USER, or current user in non-root --dry-run).
if [[ -z "$TARGET_USER" ]]; then
    if [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]]; then
        TARGET_USER="$SUDO_USER"
    elif [[ "$DRY_RUN" == true && "$EUID" -ne 0 ]]; then
        TARGET_USER="$(id -un)"
    fi
fi

TARGET_HOME=""
TARGET_GROUP=""
if [[ -n "$TARGET_USER" ]]; then
    PASSWD_ENTRY="$(getent passwd "$TARGET_USER" || true)"
    [[ -n "$PASSWD_ENTRY" ]] || die "Target user not found: '$TARGET_USER'"
    TARGET_HOME="$(cut -d: -f6 <<< "$PASSWD_ENTRY")"
    [[ -n "$TARGET_HOME" && "$TARGET_HOME" == /* ]] || die "Target user '$TARGET_USER' has no valid home directory."
    TARGET_GROUP="$(id -gn "$TARGET_USER")"
elif [[ "$SKIP_DOTFILES" != true ]]; then
    warn "No non-root target user resolved (set --user <name> or run via sudo); dotfiles/ will be deployed to /etc/skel only."
fi

# Detect architecture (amd64 / arm64).
detect_arch() {
    if command -v dpkg >/dev/null 2>&1; then
        dpkg --print-architecture
        return
    fi

    local machine
    machine="$(uname -m)"
    case "$machine" in
        x86_64)  printf 'amd64\n' ;;
        aarch64) printf 'arm64\n' ;;
        arm64)   printf 'arm64\n' ;;
        *)       printf '%s\n' "$machine" ;;
    esac
}

ARCH="$(detect_arch)"
case "$ARCH" in
    amd64|arm64)
        ;;
    *)
        die "Unsupported architecture: '$ARCH' (only amd64 and arm64 are supported)"
        ;;
esac

CLIAMP_URL="${CLIAMP_URL:-https://github.com/bjarneo/cliamp/releases/latest/download/cliamp-linux-${ARCH}}"
case "$ARCH" in
    amd64) BLUETUI_ARCH="x86_64" ;;
    arm64) BLUETUI_ARCH="aarch64" ;;
esac
BLUETUI_URL="${BLUETUI_URL:-https://github.com/pythops/bluetui/releases/latest/download/bluetui-${BLUETUI_ARCH}-linux-musl}"

# Detect Debian / Debian-derivative OS.
IS_DEBIAN=false
OS_PRETTY="unknown"
if [[ -r /etc/os-release ]]; then
    # shellcheck source=/dev/null
    . /etc/os-release
    OS_PRETTY="${PRETTY_NAME:-${ID:-unknown}}"
    if [[ "${ID:-}" == "debian" ]] || [[ " ${ID_LIKE:-} " == *" debian "* ]]; then
        IS_DEBIAN=true
    fi
fi

if [[ "$IS_DEBIAN" != true ]]; then
    if [[ "$DRY_RUN" == true ]]; then
        warn "Non-Debian OS detected ($OS_PRETTY); continuing because --dry-run is enabled."
    else
        die "This installer targets Debian / Raspberry Pi OS (detected: $OS_PRETTY)."
    fi
fi

# Detect Raspberry Pi hardware.
IS_RPI=false
RPI_MODEL=""
if [[ -r /proc/device-tree/model ]]; then
    RPI_MODEL="$(tr -d '\0' < /proc/device-tree/model)"
    if [[ "$RPI_MODEL" == *"Raspberry Pi"* ]]; then
        IS_RPI=true
    fi
fi

# Prefer disk-backed /var/tmp over /tmp, which Debian 13 (Trixie) mounts as
# RAM-backed tmpfs (~200 MB on a 512 MB Raspberry Pi Zero 2 W).
if [[ -d /var/tmp && -w /var/tmp ]]; then
    TMP_DIR="$(mktemp -d /var/tmp/tbrowser-install.XXXXXX)"
else
    TMP_DIR="$(mktemp -d)"
fi
chmod 0755 "$TMP_DIR"
export TMPDIR="$TMP_DIR"
trap 'rm -rf "$TMP_DIR"' EXIT

run_cmd() {
    if [[ "$DRY_RUN" == true ]]; then
        printf '[dry-run]'
        local arg
        for arg in "$@"; do
            printf ' %q' "$arg"
        done
        printf '\n'
    else
        "$@"
    fi
}

apt_install() {
    run_cmd env DEBIAN_FRONTEND=noninteractive apt-get install -y \
        --no-install-recommends \
        -o Dpkg::Options::=--force-confdef \
        -o Dpkg::Options::=--force-confold \
        "$@"
}

apt_has_package() {
    local pkg="$1"
    if [[ "$IS_DEBIAN" == true ]] && command -v apt-cache >/dev/null 2>&1; then
        apt-cache show "$pkg" >/dev/null 2>&1
        return $?
    fi
    return 0
}

REPO_SRC=""
prepare_repo_source() {
    if [[ -n "$SCRIPT_DIR" && -d "$SCRIPT_DIR/configs" && -d "$SCRIPT_DIR/scripts" ]]; then
        REPO_SRC="$SCRIPT_DIR"
        return
    fi

    local archive_url="${REPO_ARCHIVE_BASE}/${REPO_REF}.tar.gz"
    local archive_path="${TMP_DIR}/repo.tar.gz"
    REPO_SRC="${TMP_DIR}/repo"
    log "Fetching repository archive: $archive_url"
    run_cmd curl -fsSL -o "$archive_path" "$archive_url"
    run_cmd mkdir -p "$REPO_SRC"
    run_cmd tar -xzf "$archive_path" --strip-components=1 -C "$REPO_SRC"
}

ensure_dir_owned() {
    local base_dir="$1"
    local target_dir="$2"
    local owner="${3:-}"
    local group="${4:-}"
    local install_owner_args=()

    if [[ -n "$owner" && -n "$group" ]]; then
        install_owner_args=(-o "$owner" -g "$group")
    fi

    if [[ ! -d "$base_dir" ]]; then
        run_cmd install -d -m 0755 "${install_owner_args[@]}" "$base_dir"
    fi

    if [[ "$target_dir" == "$base_dir" ]]; then
        return
    fi

    local rel_dir="${target_dir#"$base_dir"/}"
    if [[ "$rel_dir" == "$target_dir" ]]; then
        run_cmd install -d -m 0755 "${install_owner_args[@]}" "$target_dir"
        return
    fi

    local cur="$base_dir"
    local part
    local -a parts=()
    IFS='/' read -ra parts <<< "$rel_dir"
    for part in "${parts[@]}"; do
        [[ -n "$part" ]] || continue
        cur="${cur}/${part}"
        if [[ ! -d "$cur" ]]; then
            run_cmd install -d -m 0755 "${install_owner_args[@]}" "$cur"
        fi
    done
}

install_atomic() {
    local src="$1"
    local dest="$2"
    local mode="$3"
    local owner="${4:-}"
    local group="${5:-}"
    local dest_dir tmp_dest
    local install_owner_args=()

    if [[ -n "$owner" && -n "$group" ]]; then
        install_owner_args=(-o "$owner" -g "$group")
    fi

    dest_dir="$(dirname "$dest")"
    tmp_dest="${dest_dir}/.$(basename "$dest").tmp.$$"

    run_cmd install -d -m 0755 "${install_owner_args[@]}" "$dest_dir"
    run_cmd install -m "$mode" "${install_owner_args[@]}" "$src" "$tmp_dest"
    run_cmd mv -f "$tmp_dest" "$dest"
}

install_file_with_backup() {
    local src="$1"
    local dest="$2"
    local mode="$3"
    local owner="${4:-}"
    local group="${5:-}"
    local base_dir="${6:-}"
    local dest_dir
    dest_dir="$(dirname "$dest")"

    if [[ -n "$base_dir" ]]; then
        ensure_dir_owned "$base_dir" "$dest_dir" "$owner" "$group"
    elif [[ ! -d "$dest_dir" ]]; then
        if [[ -n "$owner" && -n "$group" ]]; then
            run_cmd install -d -m 0755 -o "$owner" -g "$group" "$dest_dir"
        else
            run_cmd install -d -m 0755 "$dest_dir"
        fi
    fi

    if [[ "$DRY_RUN" == true ]]; then
        if [[ -e "$dest" || -L "$dest" ]] && { [[ ! -f "$src" || -L "$dest" ]] || ! cmp -s "$src" "$dest"; }; then
            log "Would back up existing $dest -> ${dest}.bak (if different)"
        fi
        install_atomic "$src" "$dest" "$mode" "$owner" "$group"
        return
    fi

    if [[ -e "$dest" || -L "$dest" ]] && { [[ -L "$dest" ]] || ! cmp -s "$src" "$dest"; }; then
        if [[ ! -e "${dest}.bak" && ! -L "${dest}.bak" ]]; then
            cp -a "$dest" "${dest}.bak"
            log "Backed up existing $dest -> ${dest}.bak"
        fi
    fi
    install_atomic "$src" "$dest" "$mode" "$owner" "$group"
}

deploy_dotfiles_tree() {
    local src_dir="$1"
    local dest_root="$2"
    local owner="${3:-}"
    local group="${4:-}"

    if [[ ! -d "$src_dir" ]]; then
        if [[ "$DRY_RUN" == true ]]; then
            log "Would mirror dotfiles from $src_dir -> $dest_root once repo archive is extracted."
        else
            log "No dotfiles/ directory found in repo source; skipping."
        fi
        return
    fi

    local -a dotfile_items=()
    mapfile -d '' -t dotfile_items < <(LC_ALL=C find "$src_dir" \( -type f -o -type l \) ! -name '.gitkeep' -print0 | LC_ALL=C sort -z)

    if [[ "${#dotfile_items[@]}" -eq 0 ]]; then
        log "No user dotfiles found under $src_dir (skipping $dest_root)."
        return
    fi

    local item rel dest dest_parent mode link_target
    for item in "${dotfile_items[@]}"; do
        rel="${item#"$src_dir"/}"
        dest="${dest_root}/${rel}"
        dest_parent="$(dirname "$dest")"
        ensure_dir_owned "$dest_root" "$dest_parent" "$owner" "$group"

        if [[ -L "$item" ]]; then
            link_target="$(readlink "$item")"
            if [[ -e "$dest" || -L "$dest" ]]; then
                if [[ ! -L "$dest" ]] || [[ "$(readlink "$dest")" != "$link_target" ]]; then
                    if [[ ! -e "${dest}.bak" && ! -L "${dest}.bak" ]]; then
                        if [[ "$DRY_RUN" == true ]]; then
                            log "Would back up existing $dest -> ${dest}.bak"
                        else
                            cp -a "$dest" "${dest}.bak"
                            log "Backed up existing $dest -> ${dest}.bak"
                        fi
                    fi
                fi
            fi
            run_cmd ln -sfn "$link_target" "$dest"
            if [[ -n "$owner" && -n "$group" ]]; then
                run_cmd chown -h "${owner}:${group}" "$dest"
            fi
        else
            mode="0644"
            if [[ -x "$item" ]]; then
                mode="0755"
            fi
            install_file_with_backup "$item" "$dest" "$mode" "$owner" "$group" "$dest_root"
        fi
    done
}

log "Platform: $OS_PRETTY | arch=$ARCH | rpi=$IS_RPI | browser=$BROWSER | dry-run=$DRY_RUN"
if [[ "$IS_RPI" == true ]]; then
    log "Detected hardware: $RPI_MODEL"
fi

# 1. Base APT packages (intentionally omits seatd so greetd + systemd-logind manage seats cleanly)
log "Step 1/12: Recovering dpkg state, updating package index, and installing base packages..."
run_cmd env DEBIAN_FRONTEND=noninteractive dpkg --configure -a
run_cmd env DEBIAN_FRONTEND=noninteractive apt-get update
BASE_PACKAGES=(
    ca-certificates
    curl
    tar
    xz-utils
    fontconfig
    alsa-utils
    network-manager
    bluez
    rfkill
    cage
    foot
    foot-terminfo
    greetd
    libpam-systemd
    dbus-user-session
    libegl1
    libgles2
    libegl-mesa0
    libgl1-mesa-dri
    fonts-dejavu-core
    xdg-utils
)
apt_install "${BASE_PACKAGES[@]}"

# 2. Greeter selection (tuigreet preferred; agreety bundled with greetd as fallback)
log "Step 2/12: Installing login greeter..."
USE_TUIGREET=false
if apt_has_package tuigreet; then
    USE_TUIGREET=true
    apt_install tuigreet
else
    log "Package 'tuigreet' not found in apt; falling back to 'agreety' (bundled with greetd)."
fi

# 3. Browser installation
log "Step 3/12: Installing browser selection ($BROWSER)..."
BROWSER_PACKAGES=()
case "$BROWSER" in
    epiphany)
        BROWSER_PACKAGES=(epiphany-browser glib-networking gsettings-desktop-schemas)
        ;;
    chromium)
        BROWSER_PACKAGES=(chromium)
        ;;
    firefox)
        BROWSER_PACKAGES=(firefox-esr)
        ;;
    all)
        BROWSER_PACKAGES=(epiphany-browser glib-networking gsettings-desktop-schemas chromium firefox-esr)
        ;;
esac
apt_install "${BROWSER_PACKAGES[@]}"

# 4. Audio stack (minimal PipeWire + WirePlumber + Bluetooth audio + pulsemixer)
if [[ "$SKIP_AUDIO" == true ]]; then
    log "Step 4/12: Skipping PipeWire audio stack (--skip-audio; ALSA only)."
else
    log "Step 4/12: Installing PipeWire audio stack..."
    AUDIO_PACKAGES=(
        pipewire
        pipewire-alsa
        pipewire-pulse
        wireplumber
        libspa-0.2-bluetooth
        pulsemixer
    )
    apt_install "${AUDIO_PACKAGES[@]}"
fi

# 5. keyd installation (apt package on Debian Trixie+; source build fallback for Bookworm)
log "Step 5/12: Installing keyd..."
if apt_has_package keyd; then
    apt_install keyd
else
    log "Package 'keyd' not found in apt; building from source..."
    apt_install build-essential git
    run_cmd git clone --depth 1 https://github.com/rvaiya/keyd.git "$TMP_DIR/keyd"
    run_cmd make -C "$TMP_DIR/keyd"
    if [[ "$DRY_RUN" == true ]]; then
        log "Would stop keyd.service if active before make install."
    elif systemctl is-active --quiet keyd.service 2>/dev/null; then
        systemctl stop keyd.service
    fi
    run_cmd make -C "$TMP_DIR/keyd" install
    run_cmd systemctl daemon-reload
fi

# 6. tuios installation
if [[ "$SKIP_TUIOS" == true ]]; then
    log "Step 6/12: Skipping tuios (--skip-tuios)."
else
    log "Step 6/12: Installing tuios..."
    TUIOS_INSTALLER="$TMP_DIR/tuios-install.sh"
    run_cmd curl -fsSL https://raw.githubusercontent.com/Gaurav-Gosain/tuios/main/install.sh -o "$TUIOS_INSTALLER"
    run_cmd bash "$TUIOS_INSTALLER"
    if [[ "$DRY_RUN" != true ]]; then
        if [[ -x /usr/local/bin/tuios ]]; then
            :
        elif [[ -x /root/.local/bin/tuios ]]; then
            install_atomic /root/.local/bin/tuios /usr/local/bin/tuios 0755
        else
            die "tuios installation completed, but /usr/local/bin/tuios was not found or is not executable."
        fi
    fi
    run_cmd rm -f "$TUIOS_INSTALLER"
fi

# 7. tbrowser installation
if [[ "$SKIP_TBROWSER" == true ]]; then
    log "Step 7/12: Skipping tbrowser (--skip-tbrowser)."
else
    log "Step 7/12: Installing tbrowser..."
    if [[ -n "$TBROWSER_DEB" ]]; then
        DEB_PATH="$TBROWSER_DEB"
        log "Using local tbrowser package: $DEB_PATH"
    else
        TBROWSER_URL="https://github.com/marianbota/tbrowser/releases/download/v${TBROWSER_VERSION}/tbrowser_${TBROWSER_VERSION}_${ARCH}.deb"
        DEB_PATH="$TMP_DIR/tbrowser_${TBROWSER_VERSION}_${ARCH}.deb"
        log "Downloading $TBROWSER_URL"
        run_cmd curl -fsSL -o "$DEB_PATH" "$TBROWSER_URL"
        run_cmd chmod 0644 "$DEB_PATH"
    fi
    apt_install --reinstall --allow-downgrades "$DEB_PATH"
    if [[ -z "$TBROWSER_DEB" ]]; then
        run_cmd rm -f "$DEB_PATH"
    fi
fi

# 8. cliamp installation
if [[ "$SKIP_CLIAMP" == true ]]; then
    log "Step 8/12: Skipping cliamp (--skip-cliamp)."
else
    log "Step 8/12: Installing cliamp..."
    CLIAMP_BIN="$TMP_DIR/cliamp-linux-${ARCH}"
    log "Downloading $CLIAMP_URL"
    run_cmd curl -fsSL -o "$CLIAMP_BIN" "$CLIAMP_URL"
    if [[ "$DRY_RUN" != true && ! -s "$CLIAMP_BIN" ]]; then
        die "Downloaded cliamp binary is missing or empty: $CLIAMP_BIN"
    fi
    install_atomic "$CLIAMP_BIN" /usr/local/bin/cliamp 0755
    run_cmd rm -f "$CLIAMP_BIN"
fi

# 9. bluetui installation
if [[ "$SKIP_BLUETUI" == true ]]; then
    log "Step 9/12: Skipping bluetui (--skip-bluetui)."
else
    log "Step 9/12: Installing bluetui..."
    BLUETUI_BIN="$TMP_DIR/bluetui"
    log "Downloading $BLUETUI_URL"
    run_cmd curl -fsSL -o "$BLUETUI_BIN" "$BLUETUI_URL"
    if [[ "$DRY_RUN" != true && ! -s "$BLUETUI_BIN" ]]; then
        die "Downloaded bluetui binary is missing or empty: $BLUETUI_BIN"
    fi
    install_atomic "$BLUETUI_BIN" /usr/local/bin/bluetui 0755
    run_cmd rm -f "$BLUETUI_BIN"
fi

# 10. JetBrainsMono Nerd Font installation
if [[ "$SKIP_FONT" == true ]]; then
    log "Step 10/12: Skipping Nerd Font (--skip-font)."
else
    log "Step 10/12: Installing ${NERD_FONT_NAME} Nerd Font..."
    FONT_ARCHIVE="$TMP_DIR/${NERD_FONT_NAME}.tar.xz"
    FONT_STAGE="$TMP_DIR/nerd-font-stage"
    FONT_DEST="/usr/local/share/fonts/nerd-fonts/${NERD_FONT_NAME}"
    run_cmd mkdir -p "$FONT_STAGE"
    run_cmd curl -fsSL -o "$FONT_ARCHIVE" "$NERD_FONT_URL"
    if [[ "$DRY_RUN" == true ]]; then
        run_cmd tar -xJf "$FONT_ARCHIVE" -C "$FONT_STAGE" --wildcards --no-anchored 'JetBrainsMonoNerdFontMono-*.ttf'
    else
        if ! tar -xJf "$FONT_ARCHIVE" -C "$FONT_STAGE" --wildcards --no-anchored 'JetBrainsMonoNerdFontMono-*.ttf'; then
            warn "Pattern 'JetBrainsMonoNerdFontMono-*.ttf' not found in archive; extracting all fonts."
            tar -xJf "$FONT_ARCHIVE" -C "$FONT_STAGE"
        fi
    fi
    run_cmd rm -rf "$FONT_DEST"
    run_cmd install -d -m 0755 "$FONT_DEST"
    if [[ "$DRY_RUN" == true ]]; then
        run_cmd find "$FONT_STAGE" -type f '(' -iname '*.ttf' -o -iname '*.otf' ')' -exec install -m 0644 -t "$FONT_DEST" '{}' '+'
    else
        mapfile -d '' -t font_files < <(find "$FONT_STAGE" -type f \( -iname '*.ttf' -o -iname '*.otf' \) -print0)
        [[ "${#font_files[@]}" -gt 0 ]] || die "No .ttf/.otf font files found in $FONT_ARCHIVE"
        install -m 0644 -t "$FONT_DEST" "${font_files[@]}"
    fi
    run_cmd rm -rf "$FONT_ARCHIVE" "$FONT_STAGE"
    run_cmd fc-cache -f /usr/local/share/fonts
fi

# 11. Deploy system configuration files, session wrapper, and user dotfiles
log "Step 11/12: Deploying configuration files, session launcher, and dotfiles..."
prepare_repo_source

install_file_with_backup "$REPO_SRC/configs/keyd/default.conf" /etc/keyd/default.conf 0644
install_file_with_backup "$REPO_SRC/configs/udev/61-tbrowser-rfkill.rules" /etc/udev/rules.d/61-tbrowser-rfkill.rules 0644
install_file_with_backup "$REPO_SRC/scripts/tbrowser-session" /usr/local/bin/tbrowser-session 0755

# Detect the system user created by Debian's greetd package (_greetd by default).
GREETD_USER="_greetd"
if [[ "$DRY_RUN" == true ]]; then
    if id -u _greetd >/dev/null 2>&1; then
        GREETD_USER="_greetd"
    elif id -u greeter >/dev/null 2>&1; then
        GREETD_USER="greeter"
    fi
else
    if id -u _greetd >/dev/null 2>&1; then
        GREETD_USER="_greetd"
    elif id -u greeter >/dev/null 2>&1; then
        GREETD_USER="greeter"
    else
        log "Creating system user '_greetd' for greetd..."
        useradd -r -s /usr/sbin/nologin _greetd
        GREETD_USER="_greetd"
    fi
fi

if [[ "$USE_TUIGREET" == true ]]; then
    GREETER_CMD="tuigreet --time --remember --greeting 'Tbrowser Distro' --cmd /usr/local/bin/tbrowser-session"
    run_cmd install -d -m 0750 -o "$GREETD_USER" -g "$GREETD_USER" /var/cache/tuigreet
    run_cmd chown -R "${GREETD_USER}:${GREETD_USER}" /var/cache/tuigreet
else
    GREETER_CMD="agreety --cmd /usr/local/bin/tbrowser-session"
fi

GREETD_CONFIG_TMP="$TMP_DIR/greetd-config.toml"
cat > "$GREETD_CONFIG_TMP" <<EOF
[terminal]
vt = 1

[default_session]
command = "${GREETER_CMD}"
user = "${GREETD_USER}"
EOF
install_file_with_backup "$GREETD_CONFIG_TMP" /etc/greetd/config.toml 0644

if [[ "$SKIP_DOTFILES" == true ]]; then
    log "Skipping user dotfiles (--skip-dotfiles)."
else
    deploy_dotfiles_tree "$REPO_SRC/dotfiles" /etc/skel root root
    if [[ -n "$TARGET_USER" ]]; then
        deploy_dotfiles_tree "$REPO_SRC/dotfiles" "$TARGET_HOME" "$TARGET_USER" "$TARGET_GROUP"
    fi
fi

# 12. Configure systemd services and user groups (do NOT start greetd or restart NetworkManager now)
log "Step 12/12: Enabling systemd services and user groups..."
run_cmd systemctl daemon-reload
run_cmd systemctl enable keyd.service
run_cmd systemctl restart keyd.service

for svc in NetworkManager.service bluetooth.service; do
    if [[ "$DRY_RUN" == true ]]; then
        log "Would enable $svc if present (without restarting NetworkManager)."
    elif systemctl list-unit-files "$svc" --no-legend 2>/dev/null | grep -q "^${svc}"; then
        systemctl enable "$svc"
        if [[ "$svc" == "bluetooth.service" ]]; then
            systemctl start bluetooth.service >/dev/null 2>&1 || true
        fi
    fi
done

if [[ "$DRY_RUN" == true ]]; then
    log "Would reload udev rules for /dev/rfkill and run 'rfkill unblock bluetooth'."
else
    if command -v udevadm >/dev/null 2>&1; then
        udevadm control --reload-rules >/dev/null 2>&1 || true
        udevadm trigger --subsystem-match=misc --sysname-match=rfkill >/dev/null 2>&1 || true
    fi
    if command -v rfkill >/dev/null 2>&1; then
        rfkill unblock bluetooth >/dev/null 2>&1 || true
    fi
fi

if [[ "$SKIP_AUDIO" != true ]]; then
    for user_unit in pipewire.socket pipewire-pulse.socket wireplumber.service; do
        if [[ "$DRY_RUN" == true ]]; then
            log "Would enable global user unit $user_unit if present."
        elif systemctl --global list-unit-files "$user_unit" --no-legend 2>/dev/null | grep -q "^${user_unit}"; then
            systemctl --global enable "$user_unit"
        fi
    done
fi

if [[ -n "$TARGET_USER" ]]; then
    for grp in netdev bluetooth audio; do
        if [[ "$DRY_RUN" == true ]]; then
            log "Would add $TARGET_USER to group '$grp' if group exists."
        elif getent group "$grp" >/dev/null 2>&1; then
            usermod -aG "$grp" "$TARGET_USER"
        fi
    done
fi

for dm in gdm3 lightdm sddm; do
    if [[ "$DRY_RUN" == true ]]; then
        log "Would disable ${dm}.service if enabled."
    elif systemctl is-enabled --quiet "${dm}.service" 2>/dev/null; then
        log "Disabling conflicting display manager: ${dm}.service"
        systemctl disable "${dm}.service"
    fi
done

run_cmd systemctl disable getty@tty1.service

AUTOLOGIN_CONF="/etc/systemd/system/getty@tty1.service.d/autologin.conf"
if [[ -f "$AUTOLOGIN_CONF" ]]; then
    warn "Found TTY1 console autologin override at $AUTOLOGIN_CONF; moving aside to ${AUTOLOGIN_CONF}.bak so greetd owns VT1."
    run_cmd mv "$AUTOLOGIN_CONF" "${AUTOLOGIN_CONF}.bak"
fi

run_cmd systemctl enable greetd.service
run_cmd systemctl set-default graphical.target

# Post-install Raspberry Pi and low-RAM checks
if [[ "$IS_RPI" == true ]]; then
    CONFIG_TXT=""
    if [[ -r /boot/firmware/config.txt ]]; then
        CONFIG_TXT="/boot/firmware/config.txt"
    elif [[ -r /boot/config.txt ]]; then
        CONFIG_TXT="/boot/config.txt"
    fi

    if [[ -n "$CONFIG_TXT" ]]; then
        if ! grep -Eq '^[[:space:]]*dtoverlay=vc4-kms-v3d' "$CONFIG_TXT"; then
            warn "No active 'dtoverlay=vc4-kms-v3d' found in $CONFIG_TXT. Enable KMS graphics via raspi-config or edit $CONFIG_TXT before rebooting."
        else
            log "Verified KMS driver (vc4-kms-v3d) is enabled in $CONFIG_TXT."
        fi
    fi
fi

if [[ -r /proc/meminfo ]]; then
    MEM_TOTAL_KB="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)"
    if [[ -n "$MEM_TOTAL_KB" && "$MEM_TOTAL_KB" -lt 1048576 ]]; then
        SWAP_ACTIVE=""
        if command -v swapon >/dev/null 2>&1; then
            SWAP_ACTIVE="$(swapon --show --noheadings --bytes 2>/dev/null || true)"
        fi
        if [[ -z "$SWAP_ACTIVE" ]]; then
            warn "Low RAM detected ($((MEM_TOTAL_KB / 1024)) MiB) and no active swap found. Consider enabling swap/zram (e.g., 512-1024 MiB) before running a browser."
        else
            SWAP_TOTAL_BYTES="$(awk '{sum += $3} END {print sum+0}' <<< "$SWAP_ACTIVE")"
            if [[ "$SWAP_TOTAL_BYTES" -lt 536870912 ]]; then
                warn "Low RAM detected ($((MEM_TOTAL_KB / 1024)) MiB) with small swap ($((SWAP_TOTAL_BYTES / 1048576)) MiB). Consider increasing swap/zram for browser stability."
            fi
        fi
    fi
fi

log "Installation complete!"
log "  Greeter: $([[ "$USE_TUIGREET" == true ]] && echo "tuigreet" || echo "agreety") (user: $GREETD_USER)"
log "  Session: /usr/local/bin/tbrowser-session (cage -s -- foot tuios)"
log "  Browser: $BROWSER"
log "  Audio: $([[ "$SKIP_AUDIO" == true ]] && echo "ALSA only (--skip-audio)" || echo "PipeWire + WirePlumber + pulsemixer")"
log "  Cliamp: $([[ "$SKIP_CLIAMP" == true ]] && echo "skipped" || echo "/usr/local/bin/cliamp")"
log "  Bluetui: $([[ "$SKIP_BLUETUI" == true ]] && echo "skipped" || echo "/usr/local/bin/bluetui")"
log "  Font: $([[ "$SKIP_FONT" == true ]] && echo "skipped" || echo "${NERD_FONT_NAME} Nerd Font")"
if [[ "$SKIP_DOTFILES" == true ]]; then
    log "  Dotfiles: skipped"
elif [[ -n "$TARGET_USER" ]]; then
    log "  Dotfiles: /etc/skel + $TARGET_HOME ($TARGET_USER)"
else
    log "  Dotfiles: /etc/skel only (no target user specified)"
fi
log "Reboot to start the login screen: sudo reboot"
log "Tip: Press Ctrl+Alt+F2 at any time to switch to a fallback TTY."
