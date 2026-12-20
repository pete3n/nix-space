#!/usr/bin/env sh
# style-pre-commit: refuse a commit whose staged files nxs-treefmt would
# change, or in which nxs-lint finds a mistake (Nix, Python, shell), so a
# slip is caught at the desk, not by nix-space's CI after a push. The git
# module (nixSpace.programs.git.styleHook) installs
# it as the pre-commit hook in the git template, beside gitlint's
# commit-msg hook, so every new clone has it; git-hooks-install puts it in
# an existing one. Built with the paths of the very treefmt and nxs-lint
# CI runs, and the forge and group it guards.
#
# It checks only clones of the forge's group (nix-space and the homes that
# use it): a project from elsewhere keeps its own style, and the hook steps
# aside.
#
# It only checks; it never changes a file. It judges what is staged, not
# the working copy, so a file staged in part is judged by what will be
# committed, and unstaged edits elsewhere don't matter. Only staged files
# are linted, so an old finding in a file nobody touched doesn't stop a
# commit. treefmt and nxs-lint decide which files they take and which they
# leave out (a host's hardware-configuration.nix), so the hook follows
# their settings. Both checks run, so one commit shows every problem.
# `git commit --no-verify` skips it for one commit.
#
# POSIX sh: git runs hooks with sh, and desks' shells are bash or zsh.

treefmt="@treefmt@"
lint="@lint@"
forge="@forge@"
group="@group@"

# ours <url>: whether a remote's address is in the forge's group, in any
# of the forms git takes: ssh://user@host/..., ssh://host:port/...,
# user@host:..., https://host/...
ours() {
	case "$1" in
		*"@$forge:$group/"* | *"@$forge/$group/"* | *"://$forge/$group/"*) return 0 ;;
		*"@$forge:"[0-9]*"/$group/"* | *"://$forge:"[0-9]*"/$group/"*) return 0 ;;
	esac
	return 1
}

# Any remote will do: a clone may call the forge something other than
# origin. A clone with no remote yet is no one's yet, and isn't checked.
guarded="$(git config --get-regexp '^remote\..*\.url$' | while read -r _key url; do
	ours "$url" && echo yes
done)"
[ -n "$guarded" ] || exit 0

# The files that will be in the commit: added, copied, changed or renamed
# (a deleted file has nothing to check), one per line.
staged="$(git diff --cached --name-only --diff-filter=ACMR)"
[ -n "$staged" ] || exit 0

work="$(mktemp -d)" || exit 1
trap 'rm -rf "$work"' EXIT

# The staged copies, written out of the index into a folder of their own;
# treefmt formats a second copy, and the two are compared after. nxs-lint
# then reads the second copy. A link
# could point treefmt at a file outside the copy, so links are dropped:
# there is no text in a link to format.
git diff --cached -z --name-only --diff-filter=ACMR \
	| git checkout-index -z --stdin --prefix="$work/staged/" || exit 1
find "$work/staged" -type l -exec rm -f {} +
cp -R "$work/staged" "$work/formatted"

# Set when either check refuses the commit. Both run either way.
refused=""

if ! "$treefmt" --no-cache --walk filesystem --tree-root "$work/formatted" >"$work/format.log" 2>&1; then
	# A formatter couldn't read a file (Nix or Python that doesn't parse,
	# say): show what it said.
	cat >&2 "$work/format.log"
	cat >&2 <<EOF

pre-commit: treefmt couldn't format the staged files (above).
EOF
	refused=yes
else
	unformatted=""
	# One name per line, read whole, so a name with spaces stays one name.
	while IFS= read -r file; do
		[ -f "$work/staged/$file" ] || continue
		if ! cmp -s "$work/staged/$file" "$work/formatted/$file"; then
			unformatted="$unformatted
  $file"
		fi
	done <<EOF
$staged
EOF
	if [ -n "$unformatted" ]; then
		cat >&2 <<EOF

pre-commit: these staged files aren't formatted as treefmt formats them
(nix-space's CI refuses such a commit):$unformatted
Run treefmt at the top of the clone, and git add them.
EOF
		refused=yes
	fi
fi

# The lint reads the formatted copy: what the files will be once treefmt
# has run, so a line ruff format would wrap isn't reported as too long.
if ! "$lint" --walk filesystem --tree-root "$work/formatted" >"$work/lint.log" 2>&1; then
	# The findings, without treefmt's own count of the files it handed out,
	# which reads as if something had been formatted.
	grep -v -E '^(traversed|emitted|formatted) [0-9]+ files|^Error: failed to finalise formatting' \
		"$work/lint.log" >&2
	cat >&2 <<EOF

pre-commit: nxs-lint found mistakes in the staged files (above;
nix-space's CI refuses such a commit). Fix them, or suppress one on its
line with a comment saying why, and git add them.
EOF
	refused=yes
fi

[ -n "$refused" ] || exit 0
cat >&2 <<EOF
Then commit again. git commit --no-verify skips this check once.
EOF
exit 1
