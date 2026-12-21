#!/usr/bin/env bash
# TUIOS custom dock component: Wi-Fi / Ethernet status.
# Contract: always exit 0 and print exactly one line (SGR ANSI colors allowed).

GREEN='\033[32m'
YELLOW='\033[33m'
RED='\033[31m'
DIM='\033[2m'
RESET='\033[0m'

print_wifi() {
    local label="$1"
    local signal="${2:-}"
    local icon="󰤨"

    if [[ "$signal" =~ ^[0-9]+$ ]]; then
        if (( signal >= 75 )); then
            icon="󰤨"
        elif (( signal >= 50 )); then
            icon="󰤥"
        elif (( signal >= 25 )); then
            icon="󰤢"
        else
            icon="󰤟"
        fi
    fi

    printf '%b%s %s%b\n' "$GREEN" "$icon" "$label" "$RESET"
}

if command -v nmcli >/dev/null 2>&1; then
    STATUS_OUT="$(nmcli -t -f TYPE,STATE,CONNECTION,DEVICE device status 2>/dev/null || true)"
    if [[ -n "$STATUS_OUT" ]]; then
        eth_label=""
        wifi_label=""

        while IFS=: read -r dev_type dev_state dev_conn dev_name; do
            if [[ "$dev_type" == "ethernet" && "$dev_state" == "connected" && -z "$eth_label" ]]; then
                eth_label="${dev_conn:-$dev_name}"
            elif [[ "$dev_type" == "wifi" && "$dev_state" == "connected" && -z "$wifi_label" ]]; then
                wifi_label="${dev_conn:-$dev_name}"
            fi
        done <<< "$STATUS_OUT"

        if [[ -n "$eth_label" ]]; then
            printf '%b󰈀 %s%b\n' "$GREEN" "$eth_label" "$RESET"
            exit 0
        fi

        if [[ -n "$wifi_label" ]]; then
            wifi_ssid=""
            wifi_signal=""
            wifi_line="$(nmcli -t -f IN-USE,SSID,SIGNAL device wifi list --rescan no 2>/dev/null | grep '^\*:' | head -n 1 || true)"
            if [[ -n "$wifi_line" ]]; then
                rest="${wifi_line#*:}"
                wifi_signal="${rest##*:}"
                wifi_ssid="${rest%:*}"
                wifi_ssid="${wifi_ssid//\\:/:}"
            fi
            print_wifi "${wifi_ssid:-$wifi_label}" "$wifi_signal"
            exit 0
        fi

        wifi_radio="$(nmcli radio wifi 2>/dev/null || true)"
        if [[ "$wifi_radio" == "disabled" ]]; then
            printf '%b󰤭 off%b\n' "$DIM$YELLOW" "$RESET"
            exit 0
        fi

        printf '%b󰤮 offline%b\n' "$RED" "$RESET"
        exit 0
    fi
fi

# Fallback when nmcli is unavailable or NetworkManager is not running.
for state_file in /sys/class/net/*/operstate; do
    [[ -r "$state_file" ]] || continue
    iface="${state_file#/sys/class/net/}"
    iface="${iface%/operstate}"
    [[ "$iface" == "lo" ]] && continue
    state="$(tr -d '[:space:]' < "$state_file" 2>/dev/null || true)"
    if [[ "$state" == "up" ]]; then
        if [[ -d "/sys/class/net/${iface}/wireless" ]]; then
            printf '%b󰖩 %s%b\n' "$GREEN" "$iface" "$RESET"
        else
            printf '%b󰈀 %s%b\n' "$GREEN" "$iface" "$RESET"
        fi
        exit 0
    fi
done

printf '%b󰤮 offline%b\n' "$RED" "$RESET"
exit 0
