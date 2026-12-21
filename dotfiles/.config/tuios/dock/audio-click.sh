#!/usr/bin/env bash
# TUIOS custom dock click handler: Audio.

BUTTON="${TUIOS_CLICK_BUTTON:-left}"
SESSION_ARGS=()
if [[ -n "${TUIOS_SESSION:-}" ]]; then
    SESSION_ARGS=(-s "$TUIOS_SESSION")
fi

refresh_dock() {
    command -v tuios >/dev/null 2>&1 || return 0
    tuios refresh-dock custom/audio "${SESSION_ARGS[@]}" >/dev/null 2>&1 || true
}

case "$BUTTON" in
    left)
        if command -v tuios >/dev/null 2>&1; then
            if command -v pulsemixer >/dev/null 2>&1; then
                tuios new-window audio "${SESSION_ARGS[@]}" -- sh -c 'pulsemixer; tuios refresh-dock custom/audio' >/dev/null 2>&1 || true
            elif command -v alsamixer >/dev/null 2>&1; then
                tuios new-window audio "${SESSION_ARGS[@]}" -- sh -c 'alsamixer; tuios refresh-dock custom/audio' >/dev/null 2>&1 || true
            fi
        fi
        ;;
    right)
        if command -v wpctl >/dev/null 2>&1 && wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle >/dev/null 2>&1; then
            :
        elif command -v amixer >/dev/null 2>&1; then
            amixer set Master toggle >/dev/null 2>&1 || true
        fi
        refresh_dock
        ;;
esac

exit 0
