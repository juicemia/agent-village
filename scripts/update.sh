#!/usr/bin/env bash
# Pull the latest agent-village code and restart the LaunchAgent so it picks
# up the new server.js. Warns if the plist template changed (which requires
# re-running install-launchd.sh) and is a no-op for the launchctl step if
# the agent isn't installed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

LABEL="com.agent-village"
PLIST_PATH="$HOME/Library/LaunchAgents/$LABEL.plist"
TEMPLATE="$SCRIPT_DIR/com.agent-village.plist.template"
LAUNCH_SCRIPT="$SCRIPT_DIR/launch-village.sh"
LOG_OUT="$HOME/Library/Logs/agent-village.out.log"
LOG_ERR="$HOME/Library/Logs/agent-village.err.log"
SERVICE="gui/$(id -u)/$LABEL"

cd "$REPO_DIR"

echo "Pulling latest in $REPO_DIR..."
git pull --ff-only

if [ -f "$PLIST_PATH" ] && [ -f "$TEMPLATE" ]; then
    rendered="$(mktemp)"
    trap 'rm -f "$rendered"' EXIT
    sed \
        -e "s|{{LAUNCH_SCRIPT}}|$LAUNCH_SCRIPT|g" \
        -e "s|{{LOG_OUT}}|$LOG_OUT|g" \
        -e "s|{{LOG_ERR}}|$LOG_ERR|g" \
        "$TEMPLATE" > "$rendered"
    if ! diff -q "$rendered" "$PLIST_PATH" >/dev/null 2>&1; then
        echo
        echo "Note: the plist template changed since you installed."
        echo "      Re-run $SCRIPT_DIR/install-launchd.sh to apply the new plist."
    fi
fi

if launchctl print "$SERVICE" >/dev/null 2>&1; then
    echo "Restarting $SERVICE..."
    launchctl kickstart -k "$SERVICE"
    echo "Done."
else
    echo "Note: $SERVICE is not loaded — run $SCRIPT_DIR/install-launchd.sh to install."
fi
