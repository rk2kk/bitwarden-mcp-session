# Source this file from your shell:  source "$HOME/.local/share/bw-unlock.sh"
# Do NOT execute it directly: the export would be lost in a subshell.

if ! _bw_session="$(bw unlock --raw)" || [ -z "$_bw_session" ]; then
  echo "bw unlock failed" >&2
  unset _bw_session
  return 1 2>/dev/null || exit 1
fi

export BW_SESSION="$_bw_session"
unset _bw_session

_bw_runtime_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
_bw_session_file="$_bw_runtime_dir/bw-session"
if ! mkdir -p -m 700 "$_bw_runtime_dir" 2>/dev/null || ! (
  umask 077
  printf '%s' "$BW_SESSION" > "$_bw_session_file" && chmod 600 "$_bw_session_file"
); then
  echo "Failed to write Bitwarden session file: $_bw_session_file" >&2
  unset _bw_runtime_dir _bw_session_file
  return 1 2>/dev/null || exit 1
fi
unset _bw_runtime_dir _bw_session_file

bw status
