#!/usr/bin/env bash
# TUIOS custom dock click handler: Wi-Fi / Ethernet.
# Note: tuios passes TUIOS_CLICK_BUTTON as a Bubble Tea v2 MouseButton int
# (1=left, 2=middle, 3=right). Right-click on the dock opens tuios's context menu.

set -euo pipefail

BUTTON="${TUIOS_CLICK_BUTTON:-1}"
SESSION_ARGS=()
if [[ -n "${TUIOS_SESSION:-}" ]]; then
    SESSION_ARGS=(-s "$TUIOS_SESSION")
fi

refresh_dock() {
    command -v tuios >/dev/null 2>&1 || return 0
    tuios refresh-dock custom/network ${SESSION_ARGS[@]+"${SESSION_ARGS[@]}"} >/dev/null 2>&1 || true
}

case "$BUTTON" in
    1|left)
        command -v tuios >/dev/null 2>&1 || { echo "tuios not found" >&2; exit 1; }
        command -v nmtui >/dev/null 2>&1 || { echo "nmtui not found" >&2; exit 1; }
        tuios new-window network ${SESSION_ARGS[@]+"${SESSION_ARGS[@]}"} -- sh -c 'nmtui; tuios refresh-dock custom/network' >/dev/null
        ;;
    2|middle|center|3|right)
        if command -v nmcli >/dev/null 2>&1; then
            wifi_state="$(nmcli radio wifi 2>/dev/null || true)"
            if [[ "$wifi_state" == "enabled" ]]; then
                nmcli radio wifi off >/dev/null 2>&1 || true
            else
                if command -v rfkill >/dev/null 2>&1; then
                    rfkill unblock wifi >/dev/null 2>&1 || true
                fi
                nmcli radio wifi on >/dev/null 2>&1 || true
            fi
        fi
        refresh_dock
        ;;
esac
