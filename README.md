# Omarchy Power Tools 🔋

A set of surgical power management scripts designed for **Omarchy Linux** (Hyprland-based) on mobile hardware like the ThinkPad T14 Gen 2.

These tools go beyond simple brightness control, manipulating CPU/GPU power limits, offlining cores, and dynamic UI throttling to maximize battery life.

## Features

### 1. `power_manager.sh` (The Daemon)
A background daemon that monitors AC/Battery status and triggers aggressive profile switching:
- **CPU & GPU Throttling:** Uses `ryzenadj` to cap TDP and `cpufreq` to disable Turbo Boost.
- **Core Offlining:** Dynamically disables CPU threads (`cpu6`, `cpu7`) on battery.
- **Dynamic UI (Hyprland):** Disables animations, blur, shadows, and transparency the moment you unplug.
- **Waybar Optimization:** Automatically increases polling intervals for system modules to reduce CPU wakeups.
- **Network & Peripherals:** Hard-caps WiFi TX power, disables Ethernet, and turns off ThinkPad status LEDs.
- **Ghostty Integration:** Injects absolute black backgrounds into the terminal to save power.

### 2. `battery_mode.sh` (Charge Thresholds)
A simple utility to toggle charging thresholds for battery longevity:
- **Eco Mode (85%):** Limits charging to preserve battery chemistry.
- **Full Mode (100%):** Allows full charging for long trips.
- Designed to be integrated with **Waybar** as a custom module with JSON output support.

## Installation & Dependencies

Ensure you have the following installed:
- `tlp`
- `ryzenadj`
- `brightnessctl`
- `hyprland`
- `waybar`
- `ghostty`
- `perl` (for on-the-fly config patching)

### Setup
1. Clone the repo.
2. Make scripts executable: `chmod +x *.sh`.
3. Launch `power_manager.sh` at startup (e.g., via Hyprland's `exec-once`).
4. (Optional) Add `battery_mode.sh` to your Waybar configuration.

## Usage
Simply run `./power_manager.sh`. It will fork and manage your profiles automatically.

Use `./battery_mode.sh --toggle` to switch between 85% and 100% charging limits.

---
*Created for the Omarchy Linux community. Let's hit that 10-hour SOT.*
