# shellcheck disable=SC2148
# Sync a home directory with another host, using unison.
#
# Unison is bidirectional by default: it reconciles both sides and propagates
# each change to the other. --push and --pull restrict that to one direction.
set -eu

host=""
push=0
pull=0
preview=0
path=""

usage() {
	cat <<-EOF
		Usage: host-sync <host> [options]

		Sync the configured paths under ~ with <host> over ssh.
		With no options, changes flow both ways and conflicts prompt.

		Options:
		  --push          copy this machine's changes to <host> without
		                  asking; nothing here is changed. A file changed on
		                  both sides gets this machine's version.
		  --pull          the reverse: copy <host>'s changes here without
		                  asking; nothing on <host> is changed.
		  --preview       step through every change interactively; nothing
		                  is applied unless you accept it
		  --path <path>   sync only <path> (relative to ~), not every path
		  -h, --help      show this help

		Examples:
		  host-sync black8
		  host-sync black8 --push
		  host-sync black8 --pull --path Projects/notes

		Configured hosts:
	EOF
	for known_host in ${KNOWN_HOSTS}; do
		printf '  %s\n' "${known_host}"
	done
}

# Errors go to stderr with a one-line hint, not the whole help text, so the
# actual problem is the last thing on screen.
die() {
	printf 'host-sync: %s\n' "${1}" >&2
	printf "Run 'host-sync --help' for usage.\n" >&2
	exit 1
}

while [ "$#" -gt 0 ]; do
	case "${1}" in
		--push) push=1 ;;
		--pull) pull=1 ;;
		--preview) preview=1 ;;
		--path)
			[ "$#" -ge 2 ] || die "--path needs a value, e.g. --path Projects/notes"
			shift
			path="${1}"
			;;
		--path=*) path="${1#--path=}" ;;
		--help | -h)
			usage
			exit 0
			;;
		-*) die "unknown option: ${1}" ;;
		*)
			if [ -z "${host}" ]; then
				host="${1}"
			else
				die "only one host at a time (got '${host}' and '${1}')"
			fi
			;;
	esac
	shift
done

[ -n "${host}" ] || die "no host given; pick one of: ${KNOWN_HOSTS}"

if [ "${push}" = "1" ] && [ "${pull}" = "1" ]; then
	die "--push and --pull cannot be combined; use neither for a two-way sync"
fi

# Check the host is one we have a profile for. Unison would otherwise fail
# with a profile-not-found error that does not say the name was wrong.
known=0
for known_host in ${KNOWN_HOSTS}; do
	[ "${known_host}" = "${host}" ] && known=1
done

[ "${known}" = "1" ] || die "no profile for host '${host}'; pick one of: ${KNOWN_HOSTS}"

# ssh, not a port check.
#
# `nc -z host 22` says the port is open, which is not the question — a host
# with sshd running and your key rejected passes that and then fails inside
# unison, where the error is buried in its output.
[ "${CHECK_REACHABLE}" = "1" ] && {
	printf 'Checking %s...\n' "${host}" >&2
	if ! ssh -o ConnectTimeout="${SSH_TIMEOUT}" -o BatchMode=yes "${host}" true 2>/dev/null; then
		printf 'host-sync: cannot reach %s over ssh\n' "${host}" >&2
		printf '  The host may be down, or your key may not be accepted there.\n' >&2
		printf '  Try: ssh %s true\n' "${host}" >&2
		exit 1
	fi
}

set -- "${host}"

if [ "${preview}" = "1" ]; then
	# -testserver only connects and exits: it is a reachability check, which
	# the previous version offered as --dry-run.
	#
	# Unison has no dry-run. What it does have is its interactive mode: with
	# auto and batch off it lists every difference and asks. Answering nothing
	# and quitting is the preview.
	set -- "$@" -auto=false -batch=false
fi

# -nocreation, -nodeletion and -noupdate each name a replica that unison must
# NOT write to. So a push protects the LOCAL root (remote changes are skipped
# rather than copied here), and a pull protects the remote one.
#
# Unison only accepts a root's full string here, not its position: "=2" fails
# with "is not uniquely identifying one of the current roots".
if [ "${push}" = "1" ]; then
	protected_root="${LOCAL_ROOT}"
elif [ "${pull}" = "1" ]; then
	protected_root="$(remote_root "${host}")"
else
	protected_root=""
fi

# Say the direction up front. Unison's own "Connected [A -> B]" banner lists
# the roots in alphabetical order, not the way files will flow, so a push
# from silver16 to black8 shows "black8 -> silver16". The arrows in unison's
# change list (---->, <----) are the real direction.
this_host="$(uname -n)"
if [ "${push}" = "1" ]; then
	printf 'host-sync: push %s -> %s (changes on %s are skipped)\n' "${this_host}" "${host}" "${host}" >&2
elif [ "${pull}" = "1" ]; then
	printf 'host-sync: pull %s -> %s (changes on %s are skipped)\n' "${host}" "${this_host}" "${this_host}" >&2
else
	printf 'host-sync: two-way sync %s <-> %s\n' "${this_host}" "${host}" >&2
fi
printf "  (ignore the order in unison's \"Connected [...]\" line; it is alphabetical)\n" >&2

if [ -n "${protected_root}" ]; then
	set -- "$@" \
		-nocreation "${protected_root}" \
		-nodeletion "${protected_root}" \
		-noupdate "${protected_root}" \
		-prefer "${protected_root}"

	# Unison turns every change the flags above block into a conflict, and it
	# asks about each conflict unless it runs in batch mode. A push or pull has
	# already picked the direction, so there is nothing to ask:
	#   - blocked changes (black8's own edits, on a push) are skipped quietly;
	#   - a file edited on BOTH sides goes the way of the push or pull, via
	#     -prefer above, instead of being skipped.
	# --preview stays interactive, since asking is its whole job.
	[ "${preview}" = "1" ] || set -- "$@" -batch
fi

[ -n "${path}" ] && set -- "$@" -path "${path}"

[ -n "${protected_root}" ] || exec unison "$@"

# Unison exits 1 when it skipped anything. In a push or pull, skipping the
# protected side's changes is the point, so that is success. 2 and 3 are real
# failures and pass through.
status=0
unison "$@" || status=$?
if [ "${status}" = "1" ]; then
	printf 'host-sync: changes on %s were left alone, as asked.\n' "${protected_root}" >&2
	exit 0
fi
exit "${status}"
