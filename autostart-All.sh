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

# ── Git update check ────────────────────────────────────────────────────────
sleep 5

if [ ! -d .git ]; then
    notify-send -a Conky "Git Update Check" "Not a git repository" -u critical
    exit 0
fi

# Ensure remote uses HTTPS (not SSH, which needs a key)
REMOTE_URL=$(git remote get-url origin 2>/dev/null || echo "")
if [[ "$REMOTE_URL" == git@github.com:* ]]; then
    HTTPS_URL="https://github.com/${REMOTE_URL#git@github.com:}"
    git remote set-url origin "$HTTPS_URL"
fi

# Fetch and compare
git fetch origin --quiet

BRANCH=$(git rev-parse --abbrev-ref HEAD)
LOCAL=$(git rev-parse HEAD)
REMOTE=$(git rev-parse "origin/$BRANCH" 2>/dev/null || echo "")

if [ -z "$REMOTE" ]; then
    echo "Could not determine remote commit; skipping update check."
    exit 0
fi

if [ "$LOCAL" = "$REMOTE" ]; then
    notify-send -a Conky "Git Update Check" "conky-system-lua-V4 is up-to-date" -u low
else
    notify-send -a Conky "Git Update Check" \
        "Updates available for conky-system-lua-V4\nRun 'git pull' to download." -u critical
    # Play a bell sound if a suitable player is available
    if command -v paplay &>/dev/null; then
        paplay /usr/share/sounds/freedesktop/stereo/bell.oga 2>/dev/null || true
    elif command -v aplay &>/dev/null; then
        aplay /usr/share/sounds/alsa/Noise.wav 2>/dev/null || true
    fi
fi

exit 0
