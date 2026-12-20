#!/usr/bin/env bash
# test-style-pre-commit: the style pre-commit hook
# (../style-pre-commit.sh) in throwaway git repositories, with real git.
# As the git module does, it is built with nxs-treefmt and nxs-lint (the
# treefmt and nxs-lint on PATH, as `checks/run hooks` gives them, or TREEFMT
# and NXS_LINT) and a forge and group, and put in git's template, so each
# new repository gets it in .git/hooks.
#
# Needs: bash, coreutils, findutils, diffutils, git, grep, sed,
# nxs-treefmt, nxs-lint.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
sandbox="$(mktemp -d)"
trap 'rm -rf "$sandbox"' EXIT

treefmt="${TREEFMT:-$(command -v treefmt || true)}"
# Another treefmt (a home's older nixfmt-tree, say) knows only Nix, and
# would fail these cases for the wrong reason.
case "$(readlink -f "$treefmt" 2>/dev/null)" in
	*-nxs-treefmt-*) ;;
	*)
		echo "test-style-pre-commit: needs nxs-treefmt (TREEFMT, or the treefmt on PATH); found: ${treefmt:-none}" >&2
		exit 1
		;;
esac
nxs_lint="${NXS_LINT:-$(command -v nxs-lint || true)}"
case "$(readlink -f "$nxs_lint" 2>/dev/null)" in
	*-nxs-lint/bin/nxs-lint) ;;
	*)
		echo "test-style-pre-commit: needs nxs-lint (NXS_LINT, or the nxs-lint on PATH); found: ${nxs_lint:-none}" >&2
		exit 1
		;;
esac
forge=forge.example.lan
template="$sandbox/template"
mkdir -p "$template/hooks"
sed -e "s|@treefmt@|$treefmt|" -e "s|@lint@|$nxs_lint|" -e "s|@forge@|$forge|" -e "s|@group@|example-group|" \
	"$(dirname "$here")/style-pre-commit.sh" >"$template/hooks/pre-commit"
chmod +x "$template/hooks/pre-commit"
# Beside it, as in a home: a stand-in for gitlint's commit-msg hook, which
# wants a Conventional Commits title.
cat >"$template/hooks/commit-msg" <<'EOF'
#!/bin/sh
head -n 1 "$1" | grep -qE '^[a-z]+(\(.+\))?!?: .+' \
  || { echo "gitlint: title is not a Conventional Commit" >&2; exit 1; }
EOF
chmod +x "$template/hooks/commit-msg"

# git with none of this machine's config (this machine's own template or hooks
# would change what runs), and the template as the git module sets it.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_COUNT=2
export GIT_CONFIG_KEY_0=init.templateDir GIT_CONFIG_VALUE_0="$template"
export GIT_CONFIG_KEY_1=init.defaultBranch GIT_CONFIG_VALUE_1=main
export GIT_AUTHOR_NAME=tester GIT_AUTHOR_EMAIL=tester@example.lan
export GIT_COMMITTER_NAME=tester GIT_COMMITTER_EMAIL=tester@example.lan

passed=0 failed=0
ok() {
	passed=$((passed + 1))
	echo "ok   - $1"
}
bad() {
	failed=$((failed + 1))
	echo "FAIL - $1" >&2
}

formatted='{ greeting = "hello"; }'
unformatted='{ greeting    =   "hello"; }'

# new_repo <name> [<remote url>]: a new repository, which has the hook
# from the template, whose origin is on the forge's group unless a
# remote is given; and cd into it.
new_repo() {
	repo="$sandbox/$1"
	git init -q "$repo"
	cd "$repo"
	git remote add origin "${2:-ssh://git@$forge/example-group/nix-homes/$1.git}"
}

# try_commit [<git commit option>...]: commit what is staged; status and out
# say how it went. The linters color their reports even when not on a
# terminal; out has the colors taken out, so the cases can match words.
try_commit() {
	status=0
	out="$(git commit -q -m "fix: a change" "$@" 2>&1)" || status=$?
	# shellcheck disable=SC2001 # a pattern, which ${var//} can't take
	out="$(sed 's/\x1b\[[0-9;]*m//g' <<<"$out")"
}

# no_commit: true when the repository still has no commit.
no_commit() {
	! git rev-parse -q --verify HEAD >/dev/null
}

new_repo formatted
echo "$formatted" >home.nix
git add home.nix
try_commit
if [ "$status" -eq 0 ]; then
	ok "a formatted .nix file commits"
else
	bad "formatted (exit $status): $out"
fi

new_repo unformatted
echo "$unformatted" >home.nix
git add home.nix
try_commit
if [ "$status" -eq 1 ] && grep -qxF "  home.nix" <<<"$out" && grep -qF "Run treefmt" <<<"$out" && [ "$(cat home.nix)" = "$unformatted" ] \
	&& ! git rev-parse -q --verify HEAD >/dev/null; then
	ok "an unformatted one is refused, named, and left as it was"
else
	bad "unformatted (exit $status): $out"
fi
try_commit --no-verify
if [ "$status" -eq 0 ]; then
	ok "git commit --no-verify skips the check"
else
	bad "no-verify (exit $status): $out"
fi

new_repo staged-copy
echo "$formatted" >home.nix
git add home.nix
echo "$unformatted" >home.nix
try_commit
if [ "$status" -eq 0 ]; then
	ok "what is staged is checked, not the working copy"
else
	bad "staged copy (exit $status): $out"
fi

new_repo hardware
mkdir -p hosts/lycan-9
echo "$unformatted" >hosts/lycan-9/hardware-configuration.nix
echo "$formatted" >"hosts/lycan-9/my settings.nix"
git add hosts
try_commit
if [ "$status" -eq 0 ]; then
	ok "a host's hardware-configuration.nix is left out, and a name with a space is read whole"
else
	bad "hardware (exit $status): $out"
fi

new_repo broken
echo '{ greeting = ; }' >home.nix
git add home.nix
try_commit
if [ "$status" -eq 1 ] && grep -qF "home.nix" <<<"$out" && grep -qF "couldn't format" <<<"$out"; then
	ok "Nix that doesn't parse is refused too, with what nixfmt said"
else
	bad "broken (exit $status): $out"
fi

new_repo other-files
echo "$unformatted" >notes.txt
echo "$formatted" >kept.nix
git add notes.txt kept.nix
git commit -q -m "feat: first"
git rm -q kept.nix
try_commit
if [ "$status" -eq 0 ]; then
	ok "files no formatter takes, and deleted ones, aren't checked"
else
	bad "other files (exit $status): $out"
fi

new_repo python
printf 'def greet( name ):\n    return "hello "+name\n' >greet.py
git add greet.py
try_commit
if [ "$status" -eq 1 ] && grep -qxF "  greet.py" <<<"$out"; then
	ok "an unformatted Python file is refused"
else
	bad "python (exit $status): $out"
fi

new_repo shell
printf '#!/usr/bin/env sh\nif true\nthen\n    echo hi\nfi\n' >hello.sh
printf '#!/usr/bin/env sh\nif true; then\n\techo hi\nfi\n' >tidy.sh
git add hello.sh tidy.sh
try_commit
if [ "$status" -eq 1 ] && grep -qxF "  hello.sh" <<<"$out" && ! grep -qF "tidy.sh" <<<"$out"; then
	ok "an unformatted shell script is refused; a formatted one isn't named"
else
	bad "shell (exit $status): $out"
fi

# The lint (nxs-lint): each linter's finding, staged, refuses the commit.
long="$(printf 'x%.0s' $(seq 1 130))"

new_repo lint-statix
echo '{ a = (1); }' >parens.nix
git add parens.nix
try_commit
if [ "$status" -eq 1 ] && grep -qF "useless_parens" <<<"$out" && grep -qF "parens.nix" <<<"$out" \
	&& grep -qF "nxs-lint found" <<<"$out" && grep -qF -- "--no-verify" <<<"$out" && no_commit; then
	ok "a staged statix finding refuses the commit, and says how to skip the check"
else
	bad "statix (exit $status): $out"
fi

new_repo lint-taste
printf '{\n  a.b = 1;\n  a.c = 2;\n  a.d = 3;\n}\n' >repeated.nix
printf '{ ... }:\n{ }\n' >home.nix
git add repeated.nix home.nix
try_commit
if [ "$status" -eq 0 ]; then
	ok "statix's repeated_keys and empty_pattern (a home's { ... }:) are allowed"
else
	bad "taste lints (exit $status): $out"
fi

new_repo lint-deadnix
printf '{ pkgs, ... }:\n{ }\n' >module.nix
git add module.nix
try_commit
if [ "$status" -eq 1 ] && grep -qF "Unused lambda pattern: pkgs" <<<"$out" && no_commit; then
	ok "a staged deadnix finding (an unused module argument) refuses the commit"
else
	bad "deadnix (exit $status): $out"
fi

new_repo lint-shellcheck
# shellcheck disable=SC2016 # the script's text: an unquoted $1, on purpose
printf '#!/usr/bin/env sh\necho $1\n' >greet.sh
git add greet.sh
try_commit
if [ "$status" -eq 1 ] && grep -qF "SC2086" <<<"$out" && no_commit; then
	ok "a staged shellcheck finding refuses the commit"
else
	bad "shellcheck (exit $status): $out"
fi

new_repo lint-ruff
mkdir -p other
printf 'import os\n\nNAME = "%s"\n' "$long" >other/loose.py
git add other
try_commit
if [ "$status" -eq 1 ] && grep -qF "F401" <<<"$out" && grep -qF "E501" <<<"$out" && no_commit; then
	ok "ruff's findings refuse the commit, in any folder"
else
	bad "ruff (exit $status): $out"
fi

new_repo lint-shebang
printf '#!/bin/sh\necho hi\n' >fixed.sh
printf '#!/bin/bash\necho hi\n' >fixed.bash
git add fixed.sh fixed.bash
try_commit
if [ "$status" -eq 1 ] && grep -qF "fixed.sh: the shebang is #!/bin/sh" <<<"$out" \
	&& grep -qF "fixed.bash: the shebang is #!/bin/bash" <<<"$out" && no_commit; then
	ok "a shebang other than #!/usr/bin/env is refused"
else
	bad "shebang (exit $status): $out"
fi

new_repo lint-script-body
printf '# shellcheck disable=SC2148\necho hi\n' >escaped.sh
git add escaped.sh
try_commit
if [ "$status" -eq 0 ]; then
	ok "a script body a Nix module wraps passes with no shebang, when it says so"
else
	bad "escaped body (exit $status): $out"
fi
printf 'echo hi\n' >bare.sh
git add bare.sh
try_commit
if [ "$status" -eq 1 ] && grep -qF "SC2148" <<<"$out"; then
	ok "and is refused when it doesn't"
else
	bad "bare body (exit $status): $out"
fi

new_repo lint-and-format
echo "$unformatted" >home.nix
echo '{ a = (1); }' >parens.nix
git add home.nix parens.nix
try_commit
if [ "$status" -eq 1 ] && grep -qxF "  home.nix" <<<"$out" && grep -qF "useless_parens" <<<"$out"; then
	ok "a formatting slip and a lint finding are reported together"
else
	bad "both kinds (exit $status): $out"
fi

new_repo lint-staged-copy
echo '{ a = 1; }' >parens.nix
git add parens.nix
echo '{ a = (1); }' >parens.nix
try_commit
if [ "$status" -eq 0 ]; then
	ok "a finding only in the working copy, not staged, doesn't stop the commit"
else
	bad "lint unstaged (exit $status): $out"
fi
new_repo lint-staged-finding
echo '{ a = (1); }' >parens.nix
git add parens.nix
echo '{ a = 1; }' >parens.nix
try_commit
if [ "$status" -eq 1 ] && grep -qF "useless_parens" <<<"$out" && no_commit; then
	ok "a staged finding stops it, even when the working copy is fixed"
else
	bad "lint staged (exit $status): $out"
fi

new_repo lint-untouched
echo '{ a = (1); }' >old.nix
git add old.nix
git commit -q --no-verify -m "feat: before the lint"
echo '{ b = 2; }' >new.nix
git add new.nix
try_commit
if [ "$status" -eq 0 ]; then
	ok "an old finding in a file the commit doesn't touch doesn't stop it"
else
	bad "untouched (exit $status): $out"
fi

new_repo lint-hardware
mkdir -p hosts/lycan-9
printf '{ pkgs, ... }:\n{ }\n' >hosts/lycan-9/hardware-configuration.nix
git add hosts
try_commit
if [ "$status" -eq 0 ]; then
	ok "a host's hardware-configuration.nix isn't linted"
else
	bad "lint hardware (exit $status): $out"
fi

new_repo unstaged-elsewhere
echo "$formatted" >home.nix
echo "$formatted" >other.nix
git add home.nix other.nix
git commit -q -m "feat: first"
echo "$unformatted" >other.nix
echo '{ greeting = "hi"; }' >home.nix
git add home.nix
try_commit
if [ "$status" -eq 0 ] && [ "$(cat other.nix)" = "$unformatted" ]; then
	ok "an unstaged edit in another file neither stops the commit nor is changed"
else
	bad "unstaged elsewhere (exit $status): $out"
fi

new_repo link
echo "$unformatted" >"$sandbox/outside.nix"
ln -s "$sandbox/outside.nix" linked.nix
git add linked.nix
try_commit
if [ "$status" -eq 0 ] && [ "$(cat "$sandbox/outside.nix")" = "$unformatted" ]; then
	ok "a link is neither followed nor formatted"
else
	bad "link (exit $status): $out"
fi

# remote_case <name> <url> <wanted status> <what>: an unformatted file
# committed in a clone whose origin is <url>.
remote_case() {
	new_repo "$1" "$2"
	echo "$unformatted" >home.nix
	git add home.nix
	try_commit
	if [ "$status" -eq "$3" ]; then
		ok "$4"
	else
		bad "$1 (exit $status, wanted $3): $out"
	fi
}
remote_case scp-form "git@$forge:example-group/nix-space.git" 1 "user@host:group/... is the forge's group too"
remote_case port-form "ssh://git@$forge:22/example-group/nix-space.git" 1 "and so is ssh://user@host:port/group/..."
remote_case https-form "https://$forge/example-group/nix-space.git" 1 "and https://host/group/..."
remote_case elsewhere "https://codeberg.org/someone/project.git" 0 "a clone from elsewhere keeps its own style: the hook steps aside"
remote_case other-group "ssh://git@$forge/someone/example-group/x.git" 0 "and so does another group on the forge, even one with example-group in its path"
new_repo no-remote
git remote remove origin
echo "$unformatted" >home.nix
git add home.nix
try_commit
if [ "$status" -eq 0 ]; then
	ok "a repository with no remote yet isn't checked"
else
	bad "no remote (exit $status): $out"
fi
new_repo second-remote "https://codeberg.org/someone/fork.git"
git remote add forge "ssh://git@$forge/example-group/nix-space.git"
echo "$unformatted" >home.nix
git add home.nix
try_commit
if [ "$status" -eq 1 ]; then
	ok "any remote on the forge's group will do, not only origin"
else
	bad "second remote (exit $status): $out"
fi

new_repo both-hooks
echo "$formatted" >home.nix
git add home.nix
status=0
out="$(git commit -q -m "a change" 2>&1)" || status=$?
if [ "$status" -eq 1 ] && grep -qF "Conventional Commit" <<<"$out"; then
	try_commit
	if [ "$status" -eq 0 ]; then
		ok "gitlint's commit-msg hook still runs beside it, in the same clone"
	else
		bad "both hooks, good title (exit $status): $out"
	fi
else
	bad "both hooks, bad title (exit $status): $out"
fi

echo
echo "test-style-pre-commit: $passed passed, $failed failed."
[ "$failed" -eq 0 ]
