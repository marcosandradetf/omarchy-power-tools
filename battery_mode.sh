#!/bin/bash

# Thresholds (T14 Gen 2 - ThinkPad)
EKO_STOP=85
EKO_START=75
FULL_STOP=100
FULL_START=96

# Get current threshold
CURRENT_THRESHOLD=$(cat /sys/class/power_supply/BAT0/charge_stop_threshold 2>/dev/null)

# Fallback if empty
if [ -z "$CURRENT_THRESHOLD" ]; then
    CURRENT_THRESHOLD=0
fi

# Function to display status for Waybar (JSON)
get_status() {
    if [ "$CURRENT_THRESHOLD" -eq "$EKO_STOP" ]; then
        # Eco icon (85%)
        echo '{"text": "󱊞", "tooltip": "Mode: Battery Protection (85%)\nClick to charge to 100%", "class": "eco"}'
    else
        # Full icon (100%)
        echo '{"text": "󱊣", "tooltip": "Mode: Full Charging (100%)\nClick to enable protection (85%)", "class": "full"}'
    fi
}

# Function to toggle mode
toggle_mode() {
    if [ "$CURRENT_THRESHOLD" -eq "$EKO_STOP" ]; then
        sudo tlp setcharge $FULL_START $FULL_STOP BAT0
        notify-send "Battery" "Mode: Full Charging (100%)" -i battery-full
    else
        sudo tlp setcharge $EKO_START $EKO_STOP BAT0
        notify-send "Battery" "Mode: Battery Protection (85%)" -i battery-good
    fi
}

# Handle arguments
case "$1" in
    --toggle)
        toggle_mode
        ;;
    *)
        get_status
        ;;
esac
