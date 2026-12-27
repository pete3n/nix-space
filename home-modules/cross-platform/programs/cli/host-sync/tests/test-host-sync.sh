#!/usr/bin/env bash
# test-host-sync: host-sync (../host-sync.sh) driving real unison between two
# local directories, standing in for this machine and a remote host.
#
# A real unison, not a stub, because the bug this guards against was a
# mismatch with unison's own rules: --push passed "-nodeletion=2", and unison
# only accepts a root's full name there. A stub would have accepted anything.
#
# Needs: bash, coreutils, unison (on PATH).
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

# Fresh replicas and a fresh unison state directory per case, with each side
# holding one file the other lacks.
reset_replicas() {
	rm -rf "$sandbox/local" "$sandbox/remote" "$sandbox/unison"
	mkdir -p "$sandbox/local/Projects" "$sandbox/remote/Projects" "$sandbox/unison"
	echo local >"$sandbox/local/Projects/local-only"
	echo remote >"$sandbox/remote/Projects/remote-only"
	cat >"$sandbox/unison/fakehost.prf" <<-EOF
		root = $sandbox/local
		root = $sandbox/remote
		path = Projects
		auto = true
		batch = true
	EOF
}

run_host_sync() {
	UNISON="$sandbox/unison" bash "$script" fakehost "$@" >"$sandbox/out" 2>&1 || {
		cat "$sandbox/out" >&2
		return 1
	}
}

# --push: this machine's file reaches the remote; the remote's file does not
# come back.
reset_replicas
if run_host_sync --push; then
	[ -f "$sandbox/remote/Projects/local-only" ] || fail "--push did not copy local-only to the remote"
	[ ! -e "$sandbox/local/Projects/remote-only" ] || fail "--push copied remote-only to this machine"
else
	fail "--push exited non-zero"
fi

# --pull: the reverse.
reset_replicas
if run_host_sync --pull; then
	[ -f "$sandbox/local/Projects/remote-only" ] || fail "--pull did not copy remote-only to this machine"
	[ ! -e "$sandbox/remote/Projects/local-only" ] || fail "--pull copied local-only to the remote"
else
	fail "--pull exited non-zero"
fi

# Two-way: both files end up on both sides.
reset_replicas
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
