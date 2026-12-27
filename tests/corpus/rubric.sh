#!/bin/sh
# Writes tests/corpus/rubric/<rule>.md for every rule from `odx explain`, or with --check compares
# them and exits 1 when one differs or is missing. The compiler rule `odin` has no rubric, because
# a snapshot leaves its findings out.
# Usage: rubric.sh [--check]
set -u

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
out=${OUT:-build}
case $out in /*) ;; *) out=$root/$out ;; esac
odx=$out/odx
mkdir -p "$here/rubric"

check=0
[ "${1:-}" = "--check" ] && check=1
status=0
for rule in $("$odx" rules | awk '$1 != "odin" { print $1 }'); do
	file=$here/rubric/$rule.md
	text=$("$odx" explain "$rule")
	if [ "$check" -eq 1 ]; then
		if [ "$(cat "$file" 2>/dev/null)" != "$text" ]; then
			echo "rubric: $rule.md differs from 'odx explain $rule'; run tests/corpus/rubric.sh" >&2
			status=1
		fi
	else
		printf '%s\n' "$text" >"$file"
	fi
done
exit $status
