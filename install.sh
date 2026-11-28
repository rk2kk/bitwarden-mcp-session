#!/bin/sh
# Non-destructive installer for bitwarden-mcp-session.
# Copies wrapper executables to ~/.local/bin (0700) and shell helpers to
# ~/.local/share (0644), without modifying ~/.bashrc or ~/.profile.
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)"
BIN_DIR="$HOME/.local/bin"
SHARE_DIR="$HOME/.local/share"

install -d -m 700 "$BIN_DIR"
install -d -m 755 "$SHARE_DIR"

install -m 700 "$SCRIPT_DIR/scripts/bw-with-session" "$BIN_DIR/bw-with-session"
install -m 700 "$SCRIPT_DIR/scripts/bw-sudo" "$BIN_DIR/bw-sudo"
install -m 644 "$SCRIPT_DIR/scripts/bw-unlock.sh" "$SHARE_DIR/bw-unlock.sh"
install -m 644 "$SCRIPT_DIR/scripts/bw-lock.sh" "$SHARE_DIR/bw-lock.sh"

cat <<'EOF'
Installed files:
  ~/.local/bin/bw-with-session (0700)
  ~/.local/bin/bw-sudo         (0700)
  ~/.local/share/bw-unlock.sh  (0644)
  ~/.local/share/bw-lock.sh    (0644)

Add the following two lines to your ~/.bashrc or ~/.profile:

  alias bw_unlock='source "$HOME/.local/share/bw-unlock.sh"'
  alias bw_lock='source "$HOME/.local/share/bw-lock.sh"'

Then configure your MCP client to set:
  BW_CLI_PATH=/home/<your-user>/.local/bin/bw-with-session
(Replace /home/<your-user> with your actual home directory path.)
EOF
