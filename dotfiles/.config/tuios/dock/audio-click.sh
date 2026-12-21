#!/usr/bin/env bash
# TUIOS custom dock click handler: Audio.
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
    tuios refresh-dock custom/audio ${SESSION_ARGS[@]+"${SESSION_ARGS[@]}"} >/dev/null 2>&1 || true
}

case "$BUTTON" in
    1|left)
        command -v tuios >/dev/null 2>&1 || { echo "tuios not found" >&2; exit 1; }
        if command -v pulsemixer >/dev/null 2>&1; then
            tuios new-window audio ${SESSION_ARGS[@]+"${SESSION_ARGS[@]}"} -- sh -c 'pulsemixer; tuios refresh-dock custom/audio' >/dev/null
        elif command -v alsamixer >/dev/null 2>&1; then
            tuios new-window audio ${SESSION_ARGS[@]+"${SESSION_ARGS[@]}"} -- sh -c 'alsamixer; tuios refresh-dock custom/audio' >/dev/null
        else
            echo "Neither pulsemixer nor alsamixer found" >&2
            exit 1
        fi
        ;;
    2|middle|center|3|right)
        if command -v wpctl >/dev/null 2>&1 && wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle >/dev/null 2>&1; then
            :
        elif command -v amixer >/dev/null 2>&1; then
            amixer set Master toggle >/dev/null 2>&1 || true
        fi
        refresh_dock
        ;;
esac
