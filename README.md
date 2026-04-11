# Omarchy Power Tools 🔋

A set of surgical power management scripts designed for **Omarchy Linux** (Hyprland-based) on mobile hardware like the ThinkPad T14 Gen 2.

These tools go beyond simple brightness control, manipulating CPU/GPU power limits, offlining cores, and dynamic UI throttling to maximize battery life.

## Features

### 1. `power_manager.sh` (The Daemon)
A background daemon that monitors AC/Battery status and triggers aggressive profile switching:
- **CPU & GPU Throttling:** Uses `ryzenadj` to cap TDP (10W STAPM / 8W slow) and `cpufreq` to disable Turbo Boost and cap max frequency.
- **Core Offlining:** Dynamically disables CPU threads (`cpu6`, `cpu7`) on battery to reduce idle leakage.
- **Monitor Downclocking:** Automatically switches the display refresh rate from **120Hz to 60Hz** via `hyprctl` to save significant GPU/Display Controller power.
- **Dynamic UI (Hyprland):** Disables animations, blur, shadows, and transparency the moment you unplug. Forces all windows to 100% opacity.
- **Waybar Optimization (Polling Triage):** Uses `perl` to hot-patch your Waybar config on the fly, increasing polling intervals (CPU, Battery, Network) from 2s to 30-60s to minimize CPU wakeups.
- **NVMe & GPU Tuning:** Triggers `fix-nvme-aspm` for SSD power states and forces the Radeon GPU into a `low` performance power profile.
- **Stealth Mode (LED Blackout):** Controls ThinkPad-specific hardware to turn off the red lid logo LED and the power button LED.
- **Kernel & Audio Tweaks:** Disables NMI watchdog, reduces VM swappiness to 10, and sets a 10s power-save timeout for the Intel HD Audio codec.
- **Network & Peripherals:** Hard-caps WiFi TX power, disables Ethernet (`enp4s0`), and enables USB autosuspend for all devices.
- **Ghostty Integration:** Injects absolute black backgrounds (`#000000`) and zero transparency into the Ghostty terminal to maximize efficiency.

### 2. `battery_mode.sh` (Charge Thresholds)
A simple utility to toggle charging thresholds for battery longevity:
- **Eco Mode (85%):** Limits charging to preserve battery chemistry for long-term health.
- **Full Mode (100%):** Allows full charging for when you need maximum mobility.
- Designed to be integrated with **Waybar** as a custom module with JSON output support (icons, tooltips, and CSS classes).

## Installation & Dependencies

Ensure you have the following installed:
- `tlp`
- `ryzenadj`
- `brightnessctl`
- `hyprland`
- `waybar`
- `ghostty`
- `perl` (for on-the-fly config patching)
- `notify-send` (for status updates)

### Setup
1. Clone the repo.
2. Make scripts executable: `chmod +x *.sh`.
3. Launch `power_manager.sh` at startup (e.g., via Hyprland's `exec-once`).
4. (Optional) Add `battery_mode.sh` to your Waybar configuration as a custom module.

## Usage
Simply run `./power_manager.sh`. It will fork and manage your profiles automatically.

Use `./battery_mode.sh --toggle` to switch between 85% and 100% charging limits.

---
*Created for the Omarchy Linux community. Let's hit that 10-hour SOT.*
