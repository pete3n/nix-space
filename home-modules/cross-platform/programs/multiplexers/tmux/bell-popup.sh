# shellcheck disable=SC2148
# pass popup requests to the outer terminal for notifications.
# Usage: tmux-bell-popup.sh <pane id>
set -euo pipefail

pane_dir=$(tmux display-message -p -t "$1" '#{b:pane_current_path}')
# Drop odd characters so a folder name cannot send its own terminal codes.
project_name=$(printf '%s' "$pane_dir" | tr -cd 'A-Za-z0-9._ -')

tmux list-clients -F '#{client_tty}' | while IFS= read -r client_tty; do
	printf '\033]777;notify;%s;Waiting for input\007' "${project_name:-tmux}" >"$client_tty" || true
done
