#!/usr/bin/env bash
# TUIOS custom dock component: Bluetooth status.
# Contract: always exit 0 and print exactly one line (SGR ANSI colors allowed).

CYAN='\033[36m'
BLUE='\033[34m'
DIM='\033[2m'
RESET='\033[0m'

if ! command -v bluetoothctl >/dev/null 2>&1; then
    printf '%b󰂲 no bt%b\n' "$DIM" "$RESET"
    exit 0
fi

SHOW_OUT="$(bluetoothctl show 2>/dev/null || true)"
if [[ -z "$SHOW_OUT" ]]; then
    printf '%b󰂲 no bt%b\n' "$DIM" "$RESET"
    exit 0
fi

if ! grep -q 'Powered: yes' <<< "$SHOW_OUT"; then
    printf '%b󰂲 off%b\n' "$DIM" "$RESET"
    exit 0
fi

CONNECTED_NAMES=()
if CONN_OUT="$(bluetoothctl devices Connected 2>/dev/null)"; then
    while read -r prefix mac name; do
        [[ "$prefix" == "Device" && -n "$mac" ]] || continue
        CONNECTED_NAMES+=("${name:-$mac}")
    done <<< "$CONN_OUT"
else
    DEV_OUT="$(bluetoothctl devices 2>/dev/null || true)"
    while read -r prefix mac name; do
        [[ "$prefix" == "Device" && -n "$mac" ]] || continue
        info_out="$(bluetoothctl info "$mac" 2>/dev/null || true)"
        if grep -q 'Connected: yes' <<< "$info_out"; then
            CONNECTED_NAMES+=("${name:-$mac}")
        fi
    done <<< "$DEV_OUT"
fi

COUNT="${#CONNECTED_NAMES[@]}"
if (( COUNT == 1 )); then
    printf '%b󰂱 %s%b\n' "$BLUE" "${CONNECTED_NAMES[0]}" "$RESET"
elif (( COUNT > 1 )); then
    printf '%b󰂱 %s +%d%b\n' "$BLUE" "${CONNECTED_NAMES[0]}" "$((COUNT - 1))" "$RESET"
else
    printf '%b󰂯 on%b\n' "$CYAN" "$RESET"
fi

exit 0
