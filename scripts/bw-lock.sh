# Source this file from your shell:  source "$HOME/.local/share/bw-lock.sh"
# Do NOT execute it directly: `unset BW_SESSION` would only affect a subshell.

_bw_session_file="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/bw-session"
rm -f "$_bw_session_file"
unset _bw_session_file
unset BW_SESSION
bw lock
