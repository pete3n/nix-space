# shellcheck disable=SC2148
# statix-each <config> <file>...: statix check on each file. treefmt hands
# a linter many files at once, but statix check takes only one. Every file
# is checked, so one run shows every finding, and it fails if any had one.
config="$1"
shift
status=0
for file in "$@"; do
	statix check --config "$config" "$file" || status=1
done
exit "$status"
