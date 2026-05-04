#!/usr/bin/env bash
# Uninstall the agent-village LaunchAgent. Leaves ~/.agent-village/env in
# place (it may be wanted for foreground runs); prints a hint if it exists.
set -euo pipefail

LABEL="com.agent-village"
PLIST_PATH="$HOME/Library/LaunchAgents/$LABEL.plist"
ENV_FILE="$HOME/.agent-village/env"
DOMAIN="gui/$(id -u)"
SERVICE="$DOMAIN/$LABEL"

if launchctl print "$SERVICE" >/dev/null 2>&1; then
    if ! launchctl bootout "$SERVICE" 2>/dev/null; then
        launchctl unload "$PLIST_PATH" 2>/dev/null || true
    fi
    echo "Unloaded $SERVICE."
else
    echo "$SERVICE was not loaded."
fi

if [ -f "$PLIST_PATH" ]; then
    rm "$PLIST_PATH"
    echo "Removed $PLIST_PATH."
fi

if [ -f "$ENV_FILE" ]; then
    echo
    echo "Note: $ENV_FILE still exists (it may contain VILLAGE_TOKEN)."
    echo "      Delete it with: rm '$ENV_FILE'"
fi
