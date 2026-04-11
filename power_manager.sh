#!/bin/bash

# Atomic lock — mkdir is atomic, preventing race conditions
LOCKDIR="/tmp/power_manager.lock"
PIDFILE="$LOCKDIR/pid"
if mkdir "$LOCKDIR" 2>/dev/null; then
    echo $$ > "$PIDFILE"
    trap 'rm -rf "$LOCKDIR"' EXIT
else
    OLD_PID=$(cat "$PIDFILE" 2>/dev/null)
    if kill -0 "$OLD_PID" 2>/dev/null; then
        echo "Already running (PID $OLD_PID)"
        exit 0
    fi
    # Stale lock without a living process — taking over
    rm -rf "$LOCKDIR"
    mkdir "$LOCKDIR"
    echo $$ > "$PIDFILE"
    trap 'rm -rf "$LOCKDIR"' EXIT
fi

# Monitor and Brightness Configuration (Synced with your monitors.conf)
MONITOR="eDP-1"
BRIGHTNESS_BAT=65
BRIGHTNESS_AC=100
REFRESH_BAT=60
REFRESH_AC=120
SCALE=1.33332 

# Path to power status
AC_STATUS_PATH="/sys/class/power_supply/AC/online"

# Function to set Power Saving profile
set_battery_profile() {
    echo "Switching to BATTERY profile (Eco)..."
    
    # 0. Set platform_profile (Master Switch) and EPP
    echo "low-power" | sudo tee /sys/firmware/acpi/platform_profile
    if [ -d "/sys/devices/system/cpu/cpu0/cpufreq" ]; then
        echo "powersave" | sudo tee /sys/firmware/acpi/platform_profile
        echo "powersave" | sudo tee /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor
        if ls /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference 1>/dev/null 2>&1; then
            echo "power" | sudo tee /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference
        fi
    fi

    # 1. Disable Turbo Boost + cap at base frequency (2.6GHz)
    echo 0 | sudo tee /sys/devices/system/cpu/cpufreq/boost
    for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_max_freq; do
        echo 2600000 | sudo tee "$cpu"
    done

    # 1b. RyzenAdj — TDP limit 10W (STAPM/fast), 8W (slow), max temp 80°C
    sudo ryzenadj --stapm-limit=10000 --fast-limit=10000 --slow-limit=8000 --tctl-temp=80

    # 2. Radeon GPU — low power mode
    echo "low" | sudo tee /sys/class/drm/card1/device/power_dpm_force_performance_level 2>/dev/null

    # 3. Screen brightness
    brightnessctl set ${BRIGHTNESS_BAT}%

    # 4. ThinkPad LEDs — disable
    sudo sh -c 'echo 0 > /sys/class/leds/tpacpi::lid_logo_dot/brightness' 2>/dev/null
    sudo sh -c 'echo 0 > /sys/class/leds/tpacpi::power/brightness' 2>/dev/null

    # 5. USB autosuspend
    for usb in /sys/bus/usb/devices/*/power/control; do
        echo "auto" | sudo tee "$usb" 2>/dev/null
    done

    # 6. Disable Ethernet (if on WiFi)
    sudo ip link set enp4s0 down 2>/dev/null

    # 6b. WiFi power save + lower TX power
    sudo iw dev wlan0 set power_save on 2>/dev/null
    sudo iw dev wlan0 set txpower fixed 1800 2>/dev/null

    # 6c. NMI watchdog — disable (fewer wakeups)
    sudo sh -c 'echo 0 > /proc/sys/kernel/nmi_watchdog' 2>/dev/null

    # 6d. Offlining 2 CPU threads (cpu6, cpu7)
    echo 0 | sudo tee /sys/devices/system/cpu/cpu6/online 2>/dev/null
    echo 0 | sudo tee /sys/devices/system/cpu/cpu7/online 2>/dev/null

    # 6e. Audio codec — longer power save timeout
    sudo sh -c 'echo 10 > /sys/module/snd_hda_intel/parameters/power_save' 2>/dev/null

    # 6f. VM — less swapping
    sudo sh -c 'echo 10 > /proc/sys/vm/swappiness' 2>/dev/null
    
    # 7. Monitor: 60Hz
    hyprctl keyword monitor ${MONITOR},2560x1440@${REFRESH_BAT},0x0,${SCALE}

    # 8. UI Optimization - Hyprland 0.54+ (windowrulev2 deprecated)
    hyprctl keyword animations:enabled 0
    hyprctl keyword decoration:blur:enabled 0
    hyprctl keyword decoration:shadow:enabled 0
    hyprctl keyword decoration:active_opacity 1.0
    hyprctl keyword decoration:inactive_opacity 1.0

    # Force full opacity on all windows (new match:class syntax)
    hyprctl keyword windowrule 'opacity 1.0 override 1.0 override,match:class ^(.*)$'

    # 8b. Black background - disabling swaybg (default Hyprland background = black)
    pkill swaybg || true

    # 9. Ghostty Power Fix - Forcing absolute black and no transparency
    cat <<EOF > /home/kompot/.config/ghostty/power.conf
background = #000000
background-opacity = 1.0
background-blur = false
EOF
    # Touch main file to force config reload
    touch /home/kompot/.config/ghostty/config

    # 10. Waybar — slow down polling (fewer wakeups)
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

    # 11. Services
    sudo tlp bat
    sudo systemctl stop auto-cpufreq
    sudo systemctl start fix-nvme-aspm
}

set_ac_profile() {
    echo "Switching to AC profile (Juice)..."
    
    # 0. Set platform_profile and EPP
    echo "balanced" | sudo tee /sys/firmware/acpi/platform_profile
    if [ -d "/sys/devices/system/cpu/cpu0/cpufreq" ]; then
        echo "powersave" | sudo tee /sys/firmware/acpi/platform_profile
        echo "powersave" | sudo tee /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor
        if ls /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference 1>/dev/null 2>&1; then
            echo "balance_performance" | sudo tee /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference
        fi
    fi

    # 1. Enable Turbo Boost + restore full freq range
    echo 1 | sudo tee /sys/devices/system/cpu/cpufreq/boost
    for cpu in /sys/devices/system/cpu/cpu*/cpufreq/scaling_max_freq; do
        echo 4071699 | sudo tee "$cpu"
    done

    # 1b. RyzenAdj — restore default TDP limits (25W STAPM, 35W fast, 25W slow)
    sudo ryzenadj --stapm-limit=25000 --fast-limit=35000 --slow-limit=25000 --tctl-temp=95

    # 2. Radeon GPU — restore auto
    echo "auto" | sudo tee /sys/class/drm/card1/device/power_dpm_force_performance_level 2>/dev/null

    # 3. Screen brightness
    brightnessctl set ${BRIGHTNESS_AC}%

    # 4. ThinkPad LEDs — restore
    sudo sh -c 'echo 1 > /sys/class/leds/tpacpi::power/brightness' 2>/dev/null

    # 5. USB autosuspend — restore on
    for usb in /sys/bus/usb/devices/*/power/control; do
        echo "on" | sudo tee "$usb" 2>/dev/null
    done

    # 6. Restore Ethernet
    sudo ip link set enp4s0 up 2>/dev/null

    # 6b. WiFi power save — disable + restore TX power
    sudo iw dev wlan0 set power_save off 2>/dev/null
    sudo iw dev wlan0 set txpower auto 2>/dev/null

    # 6c. NMI watchdog — restore
    sudo sh -c 'echo 1 > /proc/sys/kernel/nmi_watchdog' 2>/dev/null

    # 6d. Restore CPU threads
    echo 1 | sudo tee /sys/devices/system/cpu/cpu6/online 2>/dev/null
    echo 1 | sudo tee /sys/devices/system/cpu/cpu7/online 2>/dev/null

    # 6e. Audio codec — default timeout
    sudo sh -c 'echo 1 > /sys/module/snd_hda_intel/parameters/power_save' 2>/dev/null

    # 6f. VM — default swappiness
    sudo sh -c 'echo 60 > /proc/sys/vm/swappiness' 2>/dev/null

    # 7. Monitor: 120Hz
    hyprctl keyword monitor ${MONITOR},2560x1440@${REFRESH_AC},0x0,${SCALE}
    
    # 8. UI Restoration — explicit keywords instead of reload (reload re-triggers exec-once!)
    hyprctl keyword animations:enabled 1
    hyprctl keyword decoration:blur:enabled 1
    hyprctl keyword decoration:shadow:enabled 1
    hyprctl keyword decoration:active_opacity 1.0
    hyprctl keyword decoration:inactive_opacity 0.95
    hyprctl keyword decoration:rounding 8

    # 8b. Wallpaper restoration
    pkill swaybg 2>/dev/null
    swaybg -i ~/.config/omarchy/current/background -m fill &
    disown
    
    # 9. Ghostty Power Restore
    echo "# AC - Restore defaults" > /home/kompot/.config/ghostty/power.conf
    echo "background-opacity = 0.95" >> /home/kompot/.config/ghostty/power.conf
    echo "background-blur = true" >> /home/kompot/.config/ghostty/power.conf
    touch /home/kompot/.config/ghostty/config

    # 10. Waybar — restore original intervals
    WAYBAR_CONF="/home/kompot/.config/waybar/config.jsonc"
    if [ -f "${WAYBAR_CONF}.ac-backup" ]; then
        cp -f "${WAYBAR_CONF}.ac-backup" "$WAYBAR_CONF"
        rm -f "${WAYBAR_CONF}.ac-backup"
    fi
    pkill waybar; sleep 1; waybar &
    disown

    # 11. Services
    sudo tlp ac
    sudo systemctl stop auto-cpufreq
}

# Main daemon loop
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
