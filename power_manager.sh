#!/bin/bash

# Atomowy lock — mkdir jest atomowe, nie ma race condition
LOCKDIR="/tmp/power_manager.lock"
PIDFILE="$LOCKDIR/pid"
if mkdir "$LOCKDIR" 2>/dev/null; then
    echo $$ > "$PIDFILE"
    trap 'rm -rf "$LOCKDIR"' EXIT
else
    OLD_PID=$(cat "$PIDFILE" 2>/dev/null)
    if kill -0 "$OLD_PID" 2>/dev/null; then
        echo "Już działa (PID $OLD_PID)"
        exit 0
    fi
    # Stary lock bez żywego procesu — przejmujemy
    rm -rf "$LOCKDIR"
    mkdir "$LOCKDIR"
    echo $$ > "$PIDFILE"
    trap 'rm -rf "$LOCKDIR"' EXIT
fi

# Konfiguracja Monitora i Jasności (Zsynchronizowana z Twoim monitors.conf)
MONITOR="eDP-1"
BRIGHTNESS_BAT=65
BRIGHTNESS_AC=100
REFRESH_BAT=60
REFRESH_AC=120
SCALE=1.33332 

# Ścieżka do statusu zasilania
AC_STATUS_PATH="/sys/class/power_supply/AC/online"

# Funkcja ustawiająca profil Energooszczędny
set_battery_profile() {
    echo "Przełączanie na profil BATERIA (Eko)..."
    
    # 0. Ustawienie platform_profile (Master Switch) i EPP
    echo "low-power" | sudo tee /sys/firmware/acpi/platform_profile
    if [ -d "/sys/devices/system/cpu/cpu0/cpufreq" ]; then
        echo "powersave" | sudo tee /sys/firmware/acpi/platform_profile
        echo "powersave" | sudo tee /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor
        if ls /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference 1>/dev/null 2>&1; then
            echo "power" | sudo tee /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference
        fi
    fi

    # 1. Wyłączenie Turbo Boost + cap na bazową częstotliwość (2.6GHz)
    echo 0 | sudo tee /sys/devices/system/cpu/cpufreq/boost
    for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_max_freq; do
        echo 2600000 | sudo tee "$cpu"
    done

    # 1b. RyzenAdj — TDP limit 10W (STAPM/fast), 8W (slow), max temp 80°C
    sudo ryzenadj --stapm-limit=10000 --fast-limit=10000 --slow-limit=8000 --tctl-temp=80

    # 2. GPU Radeon — tryb niskiego poboru
    echo "low" | sudo tee /sys/class/drm/card1/device/power_dpm_force_performance_level 2>/dev/null

    # 3. Jasność ekranu
    brightnessctl set ${BRIGHTNESS_BAT}%

    # 4. LEDy ThinkPada — wyłączenie
    sudo sh -c 'echo 0 > /sys/class/leds/tpacpi::lid_logo_dot/brightness' 2>/dev/null
    sudo sh -c 'echo 0 > /sys/class/leds/tpacpi::power/brightness' 2>/dev/null

    # 5. USB autosuspend
    for usb in /sys/bus/usb/devices/*/power/control; do
        echo "auto" | sudo tee "$usb" 2>/dev/null
    done

    # 6. Wyłączenie Ethernet (jeśli na WiFi)
    sudo ip link set enp4s0 down 2>/dev/null

    # 6b. WiFi power save + obniżenie TX power
    sudo iw dev wlan0 set power_save on 2>/dev/null
    sudo iw dev wlan0 set txpower fixed 1800 2>/dev/null

    # 6c. NMI watchdog — wyłączenie (mniej wakeups)
    sudo sh -c 'echo 0 > /proc/sys/kernel/nmi_watchdog' 2>/dev/null

    # 6d. Offlinowanie 2 wątków CPU (cpu6, cpu7)
    echo 0 | sudo tee /sys/devices/system/cpu/cpu6/online 2>/dev/null
    echo 0 | sudo tee /sys/devices/system/cpu/cpu7/online 2>/dev/null

    # 6e. Audio codec — dłuższy power save timeout
    sudo sh -c 'echo 10 > /sys/module/snd_hda_intel/parameters/power_save' 2>/dev/null

    # 6f. VM — mniej swapowania
    sudo sh -c 'echo 10 > /proc/sys/vm/swappiness' 2>/dev/null
    
    # 7. Monitor: 60Hz
    hyprctl keyword monitor ${MONITOR},2560x1440@${REFRESH_BAT},0x0,${SCALE}

    # 8. Optymalizacja UI - Hyprland 0.54+ (windowrulev2 deprecated)
    hyprctl keyword animations:enabled 0
    hyprctl keyword decoration:blur:enabled 0
    hyprctl keyword decoration:shadow:enabled 0
    hyprctl keyword decoration:active_opacity 1.0
    hyprctl keyword decoration:inactive_opacity 1.0

    # Wymuszenie pełnej nieprzezroczystości na wszystkich oknach (nowa składnia match:class)
    hyprctl keyword windowrule 'opacity 1.0 override 1.0 override,match:class ^(.*)$'

    # 8b. Czarne tło - wyłączamy swaybg (domyślne tło Hyprlanda = czarne)
    pkill swaybg || true

    # 9. Ghostty Power Fix - Wymuszamy absolutną czerń i brak przezroczystości
    cat <<EOF > /home/kompot/.config/ghostty/power.conf
background = #000000
background-opacity = 1.0
background-blur = false
EOF
    # Touch na głównym pliku wymusza przeładowanie configu
    touch /home/kompot/.config/ghostty/config

    # 10. Waybar — spowolnienie pollingu (mniej wakeups)
    WAYBAR_CONF="/home/kompot/.config/waybar/config.jsonc"
    [ ! -f "${WAYBAR_CONF}.ac-backup" ] && cp -f "$WAYBAR_CONF" "${WAYBAR_CONF}.ac-backup"
    perl -0777 -i -pe '
        s/("cpu":\s*\{[^}]*"interval":\s*)2/${1}30/;
        s/("custom\/temperature":\s*\{[^}]*"interval":\s*)2/${1}30/;
        s/("network":\s*\{[^}]*"interval":\s*)3/${1}30/;
        s/("memory":\s*\{[^}]*"interval":\s*)5/${1}60/;
        s/("battery":\s*\{[^}]*"interval":\s*)5/${1}30/;
    ' "$WAYBAR_CONF"
    pkill waybar; sleep 1; waybar &
    disown

    # 11. Usługi
    sudo tlp bat
    sudo systemctl stop auto-cpufreq
    sudo systemctl start fix-nvme-aspm
}

set_ac_profile() {
    echo "Przełączanie na profil ZASILACZ (Sok)..."
    
    # 0. Ustawienie platform_profile i EPP
    echo "balanced" | sudo tee /sys/firmware/acpi/platform_profile
    if [ -d "/sys/devices/system/cpu/cpu0/cpufreq" ]; then
        echo "powersave" | sudo tee /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor
        if ls /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference 1>/dev/null 2>&1; then
            echo "balance_performance" | sudo tee /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference
        fi
    fi

    # 1. Włączenie Turbo Boost + przywrócenie pełnego zakresu freq
    echo 1 | sudo tee /sys/devices/system/cpu/cpufreq/boost
    for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_max_freq; do
        echo 4071699 | sudo tee "$cpu"
    done

    # 1b. RyzenAdj — przywrócenie domyślnych limitów TDP (25W STAPM, 35W fast, 25W slow)
    sudo ryzenadj --stapm-limit=25000 --fast-limit=35000 --slow-limit=25000 --tctl-temp=95

    # 2. GPU Radeon — przywrócenie auto
    echo "auto" | sudo tee /sys/class/drm/card1/device/power_dpm_force_performance_level 2>/dev/null

    # 3. Jasność ekranu
    brightnessctl set ${BRIGHTNESS_AC}%

    # 4. LEDy ThinkPada — przywrócenie
    sudo sh -c 'echo 1 > /sys/class/leds/tpacpi::power/brightness' 2>/dev/null

    # 5. USB autosuspend — przywrócenie on
    for usb in /sys/bus/usb/devices/*/power/control; do
        echo "on" | sudo tee "$usb" 2>/dev/null
    done

    # 6. Przywrócenie Ethernet
    sudo ip link set enp4s0 up 2>/dev/null

    # 6b. WiFi power save — wyłączenie + przywrócenie TX power
    sudo iw dev wlan0 set power_save off 2>/dev/null
    sudo iw dev wlan0 set txpower auto 2>/dev/null

    # 6c. NMI watchdog — przywrócenie
    sudo sh -c 'echo 1 > /proc/sys/kernel/nmi_watchdog' 2>/dev/null

    # 6d. Przywrócenie wątków CPU
    echo 1 | sudo tee /sys/devices/system/cpu/cpu6/online 2>/dev/null
    echo 1 | sudo tee /sys/devices/system/cpu/cpu7/online 2>/dev/null

    # 6e. Audio codec — domyślny timeout
    sudo sh -c 'echo 1 > /sys/module/snd_hda_intel/parameters/power_save' 2>/dev/null

    # 6f. VM — domyślny swappiness
    sudo sh -c 'echo 60 > /proc/sys/vm/swappiness' 2>/dev/null

    # 7. Monitor: 120Hz
    hyprctl keyword monitor ${MONITOR},2560x1440@${REFRESH_AC},0x0,${SCALE}
    
    # 8. Przywrócenie UI — jawne keywords zamiast reload (reload re-odpala exec-once!)
    hyprctl keyword animations:enabled 1
    hyprctl keyword decoration:blur:enabled 1
    hyprctl keyword decoration:shadow:enabled 1
    hyprctl keyword decoration:active_opacity 1.0
    hyprctl keyword decoration:inactive_opacity 0.95
    hyprctl keyword decoration:rounding 8

    # 8b. Przywrócenie tapety
    pkill swaybg 2>/dev/null
    swaybg -i ~/.config/omarchy/current/background -m fill &
    disown
    
    # 9. Ghostty Power Restore
    echo "# AC - Restore defaults" > /home/kompot/.config/ghostty/power.conf
    echo "background-opacity = 0.95" >> /home/kompot/.config/ghostty/power.conf
    echo "background-blur = true" >> /home/kompot/.config/ghostty/power.conf
    touch /home/kompot/.config/ghostty/config

    # 10. Waybar — przywrócenie oryginalnych interwałów
    WAYBAR_CONF="/home/kompot/.config/waybar/config.jsonc"
    if [ -f "${WAYBAR_CONF}.ac-backup" ]; then
        cp -f "${WAYBAR_CONF}.ac-backup" "$WAYBAR_CONF"
        rm -f "${WAYBAR_CONF}.ac-backup"
    fi
    pkill waybar; sleep 1; waybar &
    disown

    # 11. Usługi
    sudo tlp ac
    sudo systemctl stop auto-cpufreq
}

# Główna pętla demona
LAST_STATE=-1

while true; do
    if [ -f "$AC_STATUS_PATH" ]; then
        CURRENT_STATE=$(cat "$AC_STATUS_PATH")
        
        if [ "$CURRENT_STATE" != "$LAST_STATE" ]; then
            if [ "$CURRENT_STATE" -eq 0 ]; then
                set_battery_profile
            else
                set_ac_profile
            fi
            LAST_STATE=$CURRENT_STATE
        fi
    fi
    sleep 5
done
