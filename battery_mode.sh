#!/bin/bash

# Progi (T14 Gen 2 - ThinkPad)
EKO_STOP=85
EKO_START=75
FULL_STOP=100
FULL_START=96

# Pobranie aktualnego progu
CURRENT_THRESHOLD=$(cat /sys/class/power_supply/BAT0/charge_stop_threshold 2>/dev/null)

# Fallback jeśli puste
if [ -z "$CURRENT_THRESHOLD" ]; then
    CURRENT_THRESHOLD=0
fi

# Funkcja wyświetlająca status dla Waybara (JSON)
get_status() {
    if [ "$CURRENT_THRESHOLD" -eq "$EKO_STOP" ]; then
        # Tylko ikona 85% (Eco)
        echo '{"text": "󱊞", "tooltip": "Tryb: Ochrona Baterii (85%)\nKliknij, aby naładować do 100%", "class": "eco"}'
    else
        # Tylko ikona 100% (Full)
        echo '{"text": "󱊣", "tooltip": "Tryb: Pełne Ładowanie (100%)\nKliknij, aby włączyć ochronę (85%)", "class": "full"}'
    fi
}

# Funkcja przełączająca tryb
toggle_mode() {
    if [ "$CURRENT_THRESHOLD" -eq "$EKO_STOP" ]; then
        sudo tlp setcharge $FULL_START $FULL_STOP BAT0
        notify-send "Bateria" "Tryb: Pełne ładowanie (100%)" -i battery-full
    else
        sudo tlp setcharge $EKO_START $EKO_STOP BAT0
        notify-send "Bateria" "Tryb: Ochrona baterii (85%)" -i battery-good
    fi
}

# Obsługa argumentów
case "$1" in
    --toggle)
        toggle_mode
        ;;
    *)
        get_status
        ;;
esac
