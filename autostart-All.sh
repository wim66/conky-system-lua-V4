#!/bin/bash
# autostart-All.sh
# conky-system-lua V4.2 (improved)
# Starts all three Conky widgets and checks for repo updates.

set -euo pipefail

# Always run from the directory containing this script
cd "$(dirname "$0")"

# Kill any existing Conky instances
killall conky 2>/dev/null || true

# Start widgets with a short stagger so they don't race on the X connection
echo "Starting system widget..."
sh conky-system-lua-V4/autostart.sh
sleep 1

echo "Starting clock widget..."
sh conky-clock-lua-V1/autostart.sh
sleep 1

echo "Starting vnstat widget..."
sh conky-vnstat-lua/autostart.sh

exit 0
