#!/usr/bin/env bash
# TUIOS custom dock component: Audio volume / mute status.
# Contract: always exit 0 and print exactly one line (SGR ANSI colors allowed).

CYAN='\033[36m'
YELLOW='\033[33m'
DIM='\033[2m'
RESET='\033[0m'

print_volume() {
    local pct="$1"
    local icon="󰕾"
    local color="$CYAN"

    if (( pct <= 0 )); then
        icon="󰖁"
    elif (( pct <= 32 )); then
        icon="󰕿"
    elif (( pct <= 65 )); then
        icon="󰖀"
    fi

    if (( pct > 100 )); then
        color="$YELLOW"
    fi

    printf '%b%s %d%%%b\n' "$color" "$icon" "$pct" "$RESET"
}

if command -v wpctl >/dev/null 2>&1; then
    wp_out="$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || true)"
    if [[ "$wp_out" =~ ^Volume:\ ([0-9.]+)(\ \[MUTED\])? ]]; then
        vol_float="${BASH_REMATCH[1]}"
        is_muted="${BASH_REMATCH[2]}"
        if [[ -n "$is_muted" ]]; then
            printf '%b󰖁 mute%b\n' "$DIM$YELLOW" "$RESET"
            exit 0
        fi
        pct="$(awk -v v="$vol_float" 'BEGIN { printf "%d", (v * 100) + 0.5 }')"
        print_volume "$pct"
        exit 0
    fi
fi

# Fallback when wpctl is unavailable or PipeWire is not running.
if command -v amixer >/dev/null 2>&1; then
    am_out="$(amixer sget Master 2>/dev/null || true)"
    if [[ -n "$am_out" ]]; then
        if grep -q '\[off\]' <<< "$am_out"; then
            printf '%b󰖁 mute%b\n' "$DIM$YELLOW" "$RESET"
            exit 0
        fi
        pct="$(grep -oE '\[[0-9]+%\]' <<< "$am_out" | head -n 1 | tr -d '[]%' || true)"
        if [[ "$pct" =~ ^[0-9]+$ ]]; then
            print_volume "$pct"
            exit 0
        fi
    fi
fi

printf '%b󰖁 no audio%b\n' "$DIM" "$RESET"
exit 0
