#!/usr/bin/env bash
# TUIOS custom dock click handler: Bluetooth.

BUTTON="${TUIOS_CLICK_BUTTON:-left}"
SESSION_ARGS=()
if [[ -n "${TUIOS_SESSION:-}" ]]; then
    SESSION_ARGS=(-s "$TUIOS_SESSION")
fi

refresh_dock() {
    command -v tuios >/dev/null 2>&1 || return 0
    tuios refresh-dock custom/bluetooth "${SESSION_ARGS[@]}" >/dev/null 2>&1 || true
}

case "$BUTTON" in
    left)
        if command -v tuios >/dev/null 2>&1; then
            if command -v bluetui >/dev/null 2>&1; then
                tuios new-window bluetooth "${SESSION_ARGS[@]}" -- sh -c 'bluetui; tuios refresh-dock custom/bluetooth' >/dev/null 2>&1 || true
            elif command -v bluetoothctl >/dev/null 2>&1; then
                tuios new-window bluetooth "${SESSION_ARGS[@]}" -- sh -c 'bluetoothctl; tuios refresh-dock custom/bluetooth' >/dev/null 2>&1 || true
            fi
        fi
        ;;
    right)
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

exit 0
