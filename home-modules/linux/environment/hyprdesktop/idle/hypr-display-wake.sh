# shellcheck disable=SC2148
# Turns the displays back on, safely.
#
# Usage: hypr-display-wake [settle-seconds]
#
# Two Hyprland behaviours make a plain `dpms enable` unreliable:
#
# - It fails while Hyprland's VT is not in front. During suspend the kernel
#   moves the console to VT 63, so an enable sent then is rejected with
#   "Session inactive". Hyprland retries once and gives up.
# - After that failure Hyprland still records the display as on, so every
#   later enable is skipped and the screen stays dark.
#
# So: wait until Hyprland's VT is in front, then turn the displays off and on.
# The "off" resets Hyprland's record so the "on" is really carried out.
#
# settle-seconds is an extra pause once the VT is in front. After a resume,
# logind hands the display back a moment after the VT switch; without the
# pause the enable can still land before Hyprland has it.

settle_seconds="${1:-0}"
max_wait_seconds=10

log() {
	printf 'hypr-display-wake: %s\n' "$*" >&2
}

# hyprctl lists every running Hyprland. Pick the one this session belongs to,
# so a second Hyprland on another VT is not mistaken for ours.
hypr_pid="$(hyprctl instances -j 2>/dev/null \
	| jq -r --arg sig "${HYPRLAND_INSTANCE_SIGNATURE:-}" '.[] | select(.instance == $sig) | .pid')"
hypr_tty=""
if [ -n "${hypr_pid}" ]; then
	hypr_tty="$(ps -o tty= -p "${hypr_pid}" | tr -d ' ')"
fi

if [ -z "${hypr_tty}" ] || [ "${hypr_tty}" = "?" ]; then
	# Without a VT to watch, fall back to a fixed pause. Better than sending
	# the enable straight away, which is the case that fails.
	log "cannot find Hyprland's VT; waiting ${max_wait_seconds}s instead"
	sleep "${max_wait_seconds}"
else
	waited_tenths=0
	until [ "$(cat /sys/class/tty/tty0/active)" = "${hypr_tty}" ]; do
		if [ "${waited_tenths}" -ge "$((max_wait_seconds * 10))" ]; then
			# Sending the enable now would fail and leave the display stuck
			# again. Leave it alone; the next idle wake-up will try again.
			log "${hypr_tty} not in front after ${max_wait_seconds}s; leaving display state alone"
			exit 0
		fi
		sleep 0.1
		waited_tenths=$((waited_tenths + 1))
	done
fi

sleep "${settle_seconds}"
hyprctl dispatch 'hl.dsp.dpms({ action = "disable" })' >/dev/null
hyprctl dispatch 'hl.dsp.dpms({ action = "enable" })'
