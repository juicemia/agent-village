#!/usr/bin/env bash
# Install agent-village as a per-user macOS LaunchAgent that runs at login.
# Prompts for VILLAGE_MODE / VILLAGE_HUB / VILLAGE_TOKEN and writes them to
# ~/.agent-village/env (chmod 600). The plist itself contains no secrets.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

LABEL="com.agent-village"
PLIST_PATH="$HOME/Library/LaunchAgents/$LABEL.plist"
ENV_DIR="$HOME/.agent-village"
ENV_FILE="$ENV_DIR/env"
LOG_DIR="$HOME/Library/Logs"
LOG_OUT="$LOG_DIR/agent-village.out.log"
LOG_ERR="$LOG_DIR/agent-village.err.log"
LAUNCH_SCRIPT="$SCRIPT_DIR/launch-village.sh"
TEMPLATE="$SCRIPT_DIR/com.agent-village.plist.template"

FORCE=0
for arg in "$@"; do
    case "$arg" in
        --force|-f)
            FORCE=1
            ;;
        -h|--help)
            cat <<EOF
Install agent-village as a macOS LaunchAgent.

Usage: $0 [--force]

  --force, -f    Overwrite ~/.agent-village/env if it already exists.

Uninstall with: $SCRIPT_DIR/uninstall-launchd.sh
EOF
            exit 0
            ;;
        *)
            echo "Unknown argument: $arg" >&2
            exit 2
            ;;
    esac
done

if [ "$(uname)" != "Darwin" ]; then
    echo "Error: this installer is macOS-only (uname is $(uname))." >&2
    exit 1
fi

if [ ! -f "$LAUNCH_SCRIPT" ]; then
    echo "Error: $LAUNCH_SCRIPT not found." >&2
    exit 1
fi
if [ ! -f "$TEMPLATE" ]; then
    echo "Error: $TEMPLATE not found." >&2
    exit 1
fi
chmod +x "$LAUNCH_SCRIPT"

ask() {
    local prompt="$1" default="${2:-}" reply
    if [ -n "$default" ]; then
        printf "%s [%s]: " "$prompt" "$default" >&2
    else
        printf "%s: " "$prompt" >&2
    fi
    IFS= read -r reply </dev/tty
    if [ -z "$reply" ] && [ -n "$default" ]; then
        reply="$default"
    fi
    printf '%s\n' "$reply"
}

ask_secret() {
    local prompt="$1" reply
    printf "%s: " "$prompt" >&2
    stty -echo </dev/tty
    IFS= read -r reply </dev/tty
    stty echo </dev/tty
    printf '\n' >&2
    printf '%s\n' "$reply"
}

ask_yn() {
    local prompt="$1" default="${2:-N}" reply hint
    case "$default" in
        Y|y) hint="Y/n" ;;
        *)   hint="y/N" ;;
    esac
    while true; do
        printf "%s [%s]: " "$prompt" "$hint" >&2
        IFS= read -r reply </dev/tty
        reply="${reply:-$default}"
        case "$reply" in
            y|Y|yes|YES) return 0 ;;
            n|N|no|NO)   return 1 ;;
            *) printf "  Please answer y or n.\n" >&2 ;;
        esac
    done
}

write_env_file=1
if [ -f "$ENV_FILE" ] && [ "$FORCE" -ne 1 ]; then
    echo "Found existing $ENV_FILE — keeping it. Re-run with --force to replace."
    write_env_file=0
fi

if [ "$write_env_file" -eq 1 ]; then
    echo
    echo "agent-village launchd installer"
    echo "==============================="
    echo

    MODE=""
    while [ -z "$MODE" ]; do
        candidate="$(ask "Mode (publish or hub)" "publish")"
        case "$candidate" in
            publish|hub) MODE="$candidate" ;;
            *) echo "  Please type 'publish' or 'hub'." ;;
        esac
    done

    HUB=""
    if [ "$MODE" = "publish" ]; then
        HUB="$(ask "Hub URL (e.g., http://hub.local:7777)" "")"
        if [ -z "$HUB" ]; then
            echo "Error: VILLAGE_HUB is required in publish mode." >&2
            exit 1
        fi
    fi

    TOKEN=""
    if [ "$MODE" = "hub" ]; then
        if ask_yn "Generate a fresh shared token?" "Y"; then
            if ! command -v openssl >/dev/null 2>&1; then
                echo "Error: openssl not found; cannot generate a token." >&2
                exit 1
            fi
            TOKEN="$(openssl rand -hex 32)"
            echo "  Generated token (share with publishers): $TOKEN"
        else
            TOKEN="$(ask_secret "Shared token")"
        fi
    else
        TOKEN="$(ask_secret "Shared token (from the hub operator)")"
    fi
    if [ -z "$TOKEN" ]; then
        echo "Error: VILLAGE_TOKEN is required." >&2
        exit 1
    fi

    REDACT=""
    if ask_yn "Hide your prompt text from other villagers?" "N"; then
        REDACT="1"
    fi

    PORT_OVERRIDE=""
    if ask_yn "Override the default port (7777)?" "N"; then
        PORT_OVERRIDE="$(ask "PORT" "7777")"
    fi

    mkdir -p "$ENV_DIR"
    chmod 700 "$ENV_DIR"
    umask 077
    {
        printf '# Written by scripts/install-launchd.sh on %s.\n' "$(date)"
        printf '# Edit this file, then reload with:\n'
        printf '#   launchctl kickstart -k gui/$(id -u)/%s\n' "$LABEL"
        printf 'VILLAGE_MODE=%s\n' "$MODE"
        if [ -n "$HUB" ]; then
            printf 'VILLAGE_HUB=%s\n' "$HUB"
        fi
        printf 'VILLAGE_TOKEN=%s\n' "$TOKEN"
        if [ -n "$REDACT" ]; then
            printf 'VILLAGE_REDACT_PROMPTS=%s\n' "$REDACT"
        fi
        if [ -n "$PORT_OVERRIDE" ]; then
            printf 'PORT=%s\n' "$PORT_OVERRIDE"
        fi
    } > "$ENV_FILE"
    chmod 600 "$ENV_FILE"
    echo
    echo "Wrote $ENV_FILE (chmod 600)."
fi

mkdir -p "$LOG_DIR"
mkdir -p "$(dirname "$PLIST_PATH")"
sed \
    -e "s|{{LAUNCH_SCRIPT}}|$LAUNCH_SCRIPT|g" \
    -e "s|{{LOG_OUT}}|$LOG_OUT|g" \
    -e "s|{{LOG_ERR}}|$LOG_ERR|g" \
    "$TEMPLATE" > "$PLIST_PATH"
echo "Wrote $PLIST_PATH."

DOMAIN="gui/$(id -u)"
SERVICE="$DOMAIN/$LABEL"

if launchctl print "$SERVICE" >/dev/null 2>&1; then
    launchctl bootout "$SERVICE" >/dev/null 2>&1 || true
fi

LOAD_METHOD="bootstrap"
if ! launchctl bootstrap "$DOMAIN" "$PLIST_PATH" 2>/dev/null; then
    launchctl load "$PLIST_PATH"
    LOAD_METHOD="load"
fi
launchctl kickstart "$SERVICE" >/dev/null 2>&1 || true

echo
echo "Loaded $SERVICE (via launchctl $LOAD_METHOD)."
echo
echo "Next steps:"
echo "  Logs:      tail -f \"$LOG_OUT\" \"$LOG_ERR\""
echo "  Status:    launchctl print $SERVICE"
echo "  Restart:   launchctl kickstart -k $SERVICE"
echo "  Uninstall: $SCRIPT_DIR/uninstall-launchd.sh"
