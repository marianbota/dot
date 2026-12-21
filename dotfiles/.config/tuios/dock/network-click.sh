#!/usr/bin/env bash
# TUIOS custom dock click handler: Wi-Fi / Ethernet.

BUTTON="${TUIOS_CLICK_BUTTON:-left}"
SESSION_ARGS=()
if [[ -n "${TUIOS_SESSION:-}" ]]; then
    SESSION_ARGS=(-s "$TUIOS_SESSION")
fi

refresh_dock() {
    command -v tuios >/dev/null 2>&1 || return 0
    tuios refresh-dock custom/network "${SESSION_ARGS[@]}" >/dev/null 2>&1 || true
}

case "$BUTTON" in
    left)
        if command -v tuios >/dev/null 2>&1 && command -v nmtui >/dev/null 2>&1; then
            tuios new-window network "${SESSION_ARGS[@]}" -- sh -c 'nmtui; tuios refresh-dock custom/network' >/dev/null 2>&1 || true
        fi
        ;;
    right)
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
    middle|center)
        if command -v nmcli >/dev/null 2>&1; then
            nmcli device wifi rescan >/dev/null 2>&1 || true
        fi
        refresh_dock
        ;;
esac

exit 0
