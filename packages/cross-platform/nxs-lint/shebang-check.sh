# shellcheck disable=SC2148
# shebang-check <file>...: a file that starts with #! must start with
# #!/usr/bin/env. env finds the interpreter on PATH, which works
# on every system we run, where a fixed path like /bin/bash may not. A
# file with no shebang is a script body a Nix module wraps; it passes.
status=0
for file in "$@"; do
	IFS= read -r first_line <"$file" || true
	case "$first_line" in
		'#!/usr/bin/env '*) ;;
		'#!'*)
			printf '%s: the shebang is %s; use #!/usr/bin/env <interpreter>\n' "$file" "$first_line"
			status=1
			;;
	esac
done
exit "$status"
