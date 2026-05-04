#!/usr/bin/env bash
# Wrapper that launchd execs. Sources ~/.agent-village/env, finds a node
# binary in the very minimal PATH that LaunchAgents inherit, then runs the
# repo's server.js. Run it directly to test outside of launchd.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="${VILLAGE_ENV_FILE:-$HOME/.agent-village/env}"

if [ -f "$ENV_FILE" ]; then
    set -a
    # shellcheck source=/dev/null
    . "$ENV_FILE"
    set +a
fi

resolve_node() {
    if [ -n "${VILLAGE_NODE_BIN:-}" ] && [ -x "$VILLAGE_NODE_BIN" ]; then
        echo "$VILLAGE_NODE_BIN"
        return 0
    fi
    if command -v node >/dev/null 2>&1; then
        command -v node
        return 0
    fi
    local nvm_dir="${NVM_DIR:-$HOME/.nvm}"
    if [ -s "$nvm_dir/nvm.sh" ]; then
        # nvm.sh references unset vars; relax -u while sourcing.
        set +u
        # shellcheck source=/dev/null
        . "$nvm_dir/nvm.sh" >/dev/null 2>&1 || true
        set -u
        if command -v node >/dev/null 2>&1; then
            command -v node
            return 0
        fi
    fi
    local candidate
    for candidate in /opt/homebrew/bin/node /usr/local/bin/node; do
        if [ -x "$candidate" ]; then
            echo "$candidate"
            return 0
        fi
    done
    return 1
}

if ! NODE="$(resolve_node)"; then
    echo "launch-village.sh: cannot find a node executable." >&2
    echo "Set VILLAGE_NODE_BIN in $ENV_FILE to the absolute path of node." >&2
    exit 127
fi

cd "$REPO_DIR"
exec "$NODE" "$REPO_DIR/server.js"
