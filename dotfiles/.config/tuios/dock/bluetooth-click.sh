#!/usr/bin/env bash
# TUIOS custom dock click handler: Bluetooth.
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
    tuios refresh-dock custom/bluetooth ${SESSION_ARGS[@]+"${SESSION_ARGS[@]}"} >/dev/null 2>&1 || true
}

case "$BUTTON" in
    1|left)
        command -v tuios >/dev/null 2>&1 || { echo "tuios not found" >&2; exit 1; }
        if command -v rfkill >/dev/null 2>&1; then
            rfkill unblock bluetooth >/dev/null 2>&1 || true
        fi
        if command -v bluetui >/dev/null 2>&1; then
            tuios new-window bluetooth ${SESSION_ARGS[@]+"${SESSION_ARGS[@]}"} -- sh -c 'bluetui; tuios refresh-dock custom/bluetooth' >/dev/null
        elif command -v bluetoothctl >/dev/null 2>&1; then
            tuios new-window bluetooth ${SESSION_ARGS[@]+"${SESSION_ARGS[@]}"} -- sh -c 'bluetoothctl; tuios refresh-dock custom/bluetooth' >/dev/null
        else
            echo "Neither bluetui nor bluetoothctl found" >&2
            exit 1
        fi
        ;;
    2|middle|center|3|right)
        if command -v bluetoothctl >/dev/null 2>&1; then
            show_out="$(bluetoothctl show 2>/dev/null || true)"
            if grep -q 'Powered: yes' <<< "$show_out"; then
                bluetoothctl power off >/dev/null 2>&1 || true
            else
                if command -v rfkill >/dev/null 2>&1; then
                    rfkill unblock bluetooth >/dev/null 2>&1 || true
                fi
                bluetoothctl power on >/dev/null 2>&1 || true
            fi
        fi
        refresh_dock
        ;;
esac
