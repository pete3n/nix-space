#!/usr/bin/env bash
# test-host-sync: host-sync (../host-sync.sh) driving real unison between two
# local directories, standing in for this machine and a remote host.
#
# A real unison, not a stub, because the bug this guards against was a
# mismatch with unison's own rules: --push passed "-nodeletion=2", and unison
# only accepts a root's full name there. A stub would have accepted anything.
#
# Needs: bash, coreutils (timeout), unison (on PATH).
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
sandbox="$(mktemp -d)"
trap 'rm -rf "$sandbox"' EXIT

command -v unison >/dev/null || {
	echo "test-host-sync: needs unison on PATH" >&2
	exit 1
}

failures=0
fail() {
	printf 'FAIL: %s\n' "$1" >&2
	failures=$((failures + 1))
}

# Builds host-sync the way host-sync.nix does: a generated header (hosts and
# roots) in front of the script. "fakehost" has a local directory as its
# "remote" root, so no ssh is needed.
script="$sandbox/host-sync"
{
	printf 'KNOWN_HOSTS="fakehost"\nSSH_TIMEOUT="5"\nCHECK_REACHABLE="0"\n'
	printf 'LOCAL_ROOT=%q\n' "$sandbox/local"
	# shellcheck disable=SC2016 # ${1} belongs to the generated function, not here.
	printf 'remote_root() { case "${1}" in fakehost) printf %%s\\\\n %q ;; esac; }\n' "$sandbox/remote"
	cat "$(dirname "$here")/host-sync.sh"
} >"$script"

# Fresh replicas and unison state per case. A first two-way sync records a
# shared starting point, then each side changes: one new file each, and one
# file edited on BOTH sides (a true conflict).
#
# The profile has no "batch": host-sync itself must keep a push or pull from
# asking questions. stdin is empty, so a prompt fails the case rather than
# hanging it.
reset_replicas() {
	rm -rf "$sandbox/local" "$sandbox/remote" "$sandbox/unison"
	mkdir -p "$sandbox/local/Projects" "$sandbox/remote/Projects" "$sandbox/unison"
	echo base >"$sandbox/local/Projects/both-edited"
	cat >"$sandbox/unison/fakehost.prf" <<-EOF
		root = $sandbox/local
		root = $sandbox/remote
		path = Projects
		auto = true
	EOF
	UNISON="$sandbox/unison" unison fakehost -batch >/dev/null 2>&1
	echo local >"$sandbox/local/Projects/local-only"
	echo remote >"$sandbox/remote/Projects/remote-only"
	echo local-edit >"$sandbox/local/Projects/both-edited"
	echo remote-edit >"$sandbox/remote/Projects/both-edited"
}

run_host_sync() {
	UNISON="$sandbox/unison" timeout 60 bash "$script" fakehost "$@" </dev/null >"$sandbox/out" 2>&1 || {
		cat "$sandbox/out" >&2
		return 1
	}
}

# --push: this machine's changes reach the remote, the conflict goes this
# machine's way, and nothing comes back.
reset_replicas
if run_host_sync --push; then
	[ -f "$sandbox/remote/Projects/local-only" ] || fail "--push did not copy local-only to the remote"
	[ ! -e "$sandbox/local/Projects/remote-only" ] || fail "--push copied remote-only to this machine"
	[ -f "$sandbox/remote/Projects/remote-only" ] || fail "--push deleted the remote's own new file"
	[ "$(cat "$sandbox/remote/Projects/both-edited")" = local-edit ] || fail "--push did not send this machine's edit of a conflicting file"
	[ "$(cat "$sandbox/local/Projects/both-edited")" = local-edit ] || fail "--push changed this machine's copy of a conflicting file"
else
	fail "--push exited non-zero (or asked a question)"
fi

# --pull: the reverse.
reset_replicas
if run_host_sync --pull; then
	[ -f "$sandbox/local/Projects/remote-only" ] || fail "--pull did not copy remote-only to this machine"
	[ ! -e "$sandbox/remote/Projects/local-only" ] || fail "--pull copied local-only to the remote"
	[ -f "$sandbox/local/Projects/local-only" ] || fail "--pull deleted this machine's own new file"
	[ "$(cat "$sandbox/local/Projects/both-edited")" = remote-edit ] || fail "--pull did not take the remote's edit of a conflicting file"
	[ "$(cat "$sandbox/remote/Projects/both-edited")" = remote-edit ] || fail "--pull changed the remote's copy of a conflicting file"
else
	fail "--pull exited non-zero (or asked a question)"
fi

# Two-way: both new files end up on both sides. A two-way sync is meant to
# ask about conflicts, so this case removes the conflict (both sides made the
# same edit) and opts into batch in the profile.
reset_replicas
echo remote-edit >"$sandbox/local/Projects/both-edited"
echo "batch = true" >>"$sandbox/unison/fakehost.prf"
if run_host_sync; then
	[ -f "$sandbox/remote/Projects/local-only" ] || fail "two-way sync did not copy local-only"
	[ -f "$sandbox/local/Projects/remote-only" ] || fail "two-way sync did not copy remote-only"
else
	fail "two-way sync exited non-zero"
fi

if [ "$failures" -gt 0 ]; then
	printf '%d failure(s)\n' "$failures" >&2
	exit 1
fi
echo "test-host-sync: all cases passed"
