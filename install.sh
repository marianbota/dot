#!/usr/bin/env bash
set -euo pipefail

# INVARIANT: This installer must remain strictly idempotent and safe to re-run
# (including from a live session or after an interrupted run). Re-running must
# converge to the same system state as a fresh install. See docs/installer-design.md.

SCRIPT_DIR=""
if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi

REPO_RAW_BASE="${REPO_RAW_BASE:-https://raw.githubusercontent.com/marianbota/dot}"
REPO_REF="${REPO_REF:-main}"

BROWSER="epiphany"
TBROWSER_VERSION="0.1.0"
TBROWSER_DEB=""
SKIP_TUIOS=false
SKIP_TBROWSER=false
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
  cage + foot (Sixel) + tuios + keyd + greetd (tuigreet/agreety) + tbrowser

Options:
  --browser <choice>          Browser to install: epiphany, chromium, firefox, all
                              (default: epiphany)
  --tbrowser-version <ver>    tbrowser GitHub release version without leading 'v'
                              (default: 0.1.0)
  --tbrowser-deb <path>       Install tbrowser from a local .deb file instead of
                              downloading from GitHub Releases
  --skip-tuios                Skip installing tuios
  --skip-tbrowser             Skip installing tbrowser
  --repo-ref <ref>            Git branch or tag to fetch configs from when run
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
        --skip-tuios)
            SKIP_TUIOS=true
            shift
            ;;
        --skip-tbrowser)
            SKIP_TBROWSER=true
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

TMP_DIR="$(mktemp -d)"
chmod 0755 "$TMP_DIR"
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

FETCHED_FILE=""
fetch_repo_file() {
    local rel_path="$1"
    if [[ -n "$SCRIPT_DIR" && -f "$SCRIPT_DIR/$rel_path" ]]; then
        FETCHED_FILE="$SCRIPT_DIR/$rel_path"
        return
    fi

    local url="${REPO_RAW_BASE}/${REPO_REF}/${rel_path}"
    local dest="${TMP_DIR}/repo/${rel_path}"
    log "Fetching $url"
    run_cmd mkdir -p "$(dirname "$dest")"
    run_cmd curl -fsSL -o "$dest" "$url"
    FETCHED_FILE="$dest"
}

install_atomic() {
    local src="$1"
    local dest="$2"
    local mode="$3"
    local dest_dir tmp_dest
    dest_dir="$(dirname "$dest")"
    tmp_dest="${dest_dir}/.$(basename "$dest").tmp.$$"

    run_cmd install -d -m 0755 "$dest_dir"
    run_cmd install -m "$mode" "$src" "$tmp_dest"
    run_cmd mv -f "$tmp_dest" "$dest"
}

install_file_with_backup() {
    local src="$1"
    local dest="$2"
    local mode="$3"
    local dest_dir
    dest_dir="$(dirname "$dest")"

    if [[ "$DRY_RUN" == true ]]; then
        if [[ -e "$dest" ]] && { [[ ! -f "$src" ]] || ! cmp -s "$src" "$dest"; }; then
            log "Would back up existing $dest -> ${dest}.bak (if different)"
        fi
        install_atomic "$src" "$dest" "$mode"
        return
    fi

    install -d -m 0755 "$dest_dir"
    if [[ -e "$dest" ]] && ! cmp -s "$src" "$dest"; then
        if [[ ! -e "${dest}.bak" ]]; then
            cp -a "$dest" "${dest}.bak"
            log "Backed up existing $dest -> ${dest}.bak"
        fi
    fi
    install_atomic "$src" "$dest" "$mode"
}

log "Platform: $OS_PRETTY | arch=$ARCH | rpi=$IS_RPI | browser=$BROWSER | dry-run=$DRY_RUN"
if [[ "$IS_RPI" == true ]]; then
    log "Detected hardware: $RPI_MODEL"
fi

# 1. Base APT packages (intentionally omits seatd so greetd + systemd-logind manage seats cleanly)
log "Step 1/8: Recovering dpkg state, updating package index, and installing base packages..."
run_cmd env DEBIAN_FRONTEND=noninteractive dpkg --configure -a
run_cmd env DEBIAN_FRONTEND=noninteractive apt-get update
BASE_PACKAGES=(
    ca-certificates
    curl
    tar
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
log "Step 2/8: Installing login greeter..."
USE_TUIGREET=false
if apt_has_package tuigreet; then
    USE_TUIGREET=true
    apt_install tuigreet
else
    log "Package 'tuigreet' not found in apt; falling back to 'agreety' (bundled with greetd)."
fi

# 3. Browser installation
log "Step 3/8: Installing browser selection ($BROWSER)..."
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

# 4. keyd installation (apt package on Debian Trixie+; source build fallback for Bookworm)
log "Step 4/8: Installing keyd..."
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

# 5. tuios installation
if [[ "$SKIP_TUIOS" == true ]]; then
    log "Step 5/8: Skipping tuios (--skip-tuios)."
else
    log "Step 5/8: Installing tuios..."
    TUIOS_INSTALLER="$TMP_DIR/tuios-install.sh"
    TUIOS_STAGE_DIR="$TMP_DIR/tuios-bin"
    run_cmd mkdir -p "$TUIOS_STAGE_DIR"
    run_cmd curl -fsSL https://raw.githubusercontent.com/Gaurav-Gosain/tuios/main/install.sh -o "$TUIOS_INSTALLER"
    run_cmd env INSTALL_DIR="$TUIOS_STAGE_DIR" bash "$TUIOS_INSTALLER"
    if [[ "$DRY_RUN" != true && ! -x "$TUIOS_STAGE_DIR/tuios" ]]; then
        die "tuios installation completed, but $TUIOS_STAGE_DIR/tuios was not found or is not executable."
    fi
    install_atomic "$TUIOS_STAGE_DIR/tuios" /usr/local/bin/tuios 0755
fi

# 6. tbrowser installation
if [[ "$SKIP_TBROWSER" == true ]]; then
    log "Step 6/8: Skipping tbrowser (--skip-tbrowser)."
else
    log "Step 6/8: Installing tbrowser..."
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
fi

# 7. Deploy configuration files and session wrapper
log "Step 7/8: Deploying configuration files and session launcher..."
fetch_repo_file "configs/foot/foot.ini"
install_file_with_backup "$FETCHED_FILE" /etc/xdg/foot/foot.ini 0644

fetch_repo_file "configs/keyd/default.conf"
install_file_with_backup "$FETCHED_FILE" /etc/keyd/default.conf 0644

fetch_repo_file "scripts/tbrowser-session"
install_file_with_backup "$FETCHED_FILE" /usr/local/bin/tbrowser-session 0755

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

# 8. Configure systemd services (do NOT start greetd now so active TTY sessions stay alive)
log "Step 8/8: Enabling systemd services..."
run_cmd systemctl daemon-reload
run_cmd systemctl enable keyd.service
run_cmd systemctl restart keyd.service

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
log "Reboot to start the login screen: sudo reboot"
log "Tip: Press Ctrl+Alt+F2 at any time to switch to a fallback TTY."
