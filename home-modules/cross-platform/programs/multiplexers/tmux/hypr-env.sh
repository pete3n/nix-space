# shellcheck disable=SC2148
# Refresh the Hyprland instance a tmux shell points at, on every prompt.
#
# A shell copies its environment once, at start. tmux outlives Hyprland, so
# after Hyprland restarts, every shell already open in tmux still holds the
# old HYPRLAND_INSTANCE_SIGNATURE, and hyprctl fails with
# "Couldn't connect to .../.socket.sock. (4)" because that socket is gone.
#
# update-environment (set in tmux.conf) makes tmux record the new value when
# a client from the new Hyprland attaches. This hook copies it from tmux
# into the shell, but only when the current one is dead, so a healthy prompt
# costs one file test rather than a tmux round trip.
#
# Shell-specific hooks. The function body is common; only the registration
# differs: bash appends to PROMPT_COMMAND, zsh to precmd_functions.
_ns_tmux_hypr_env() {
	[ -n "${TMUX:-}" ] || return 0

	_ns_he_hypr_dir="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr"

	# No Hyprland on this machine, e.g. attached over ssh to a headless box.
	[ -d "${_ns_he_hypr_dir}" ] || return 0

	# The instance this shell knows about is still alive.
	[ -S "${_ns_he_hypr_dir}/${HYPRLAND_INSTANCE_SIGNATURE:-}/.socket.sock" ] && return 0

	for _ns_he_name in HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY; do
		# Prints NAME=value when tmux has it, or -NAME when it was removed.
		_ns_he_line="$(tmux show-environment "${_ns_he_name}" 2>/dev/null)" || continue
		case "${_ns_he_line}" in
			"${_ns_he_name}="*) export "${_ns_he_line?}" ;;
		esac
	done
}
