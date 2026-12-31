#!/bin/sh
# Runs the built odx over each pinned corpus project and compares the normalized result with the
# snapshot in tests/corpus/snapshots.
# Usage: run.sh [--update] [name ...]
# Exit 0: no drift. Exit 1: a snapshot differs or is missing. Exit 2: a project can't be run.
# ODX_CORPUS_DIR is where clones and runs live. It is kept outside the repo so that `odx check` on
# odx does not walk third-party sources. ODX_CORPUS_EXTRA names a second manifest of the same
# columns, for projects that stay local.
set -u

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
out=${OUT:-build}
case $out in /*) ;; *) out=$root/$out ;; esac
work=${ODX_CORPUS_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/odx-corpus}
odx=$out/odx
normalize=$out/normalize
limit_bytes=200000

update=0
if [ "${1:-}" = "--update" ]; then
	update=1
	shift
fi
wanted=" $* "

mkdir -p "$work/clones" "$work/run" "$work/new" "$work/local" "$here/snapshots"
tab=$(printf '\t')
status=0

# Runs a command with a time limit in its own process group.
limited() {
	secs=$1
	shift
	perl -e 'setpgrp(0, 0); alarm shift; exec @ARGV' "$secs" "$@"
}

fail() {
	echo "corpus: $*" >&2
	status=2
}

# Prints "rule total" lines of one snapshot, the header line skipped.
rule_totals() {
	tail -n +2 "$1" | awk '
		/"count":/ {
			match($0, /"rule":"[^"]*"/); r = substr($0, RSTART + 8, RLENGTH - 9)
			match($0, /"count":[0-9]+/); t[r] += substr($0, RSTART + 8, RLENGTH - 8); next
		}
		/"rule":/ {
			match($0, /"rule":"[^"]*"/); r = substr($0, RSTART + 8, RLENGTH - 9); t[r]++
		}
		END { for (r in t) print r, t[r] }' | LC_ALL=C sort
}

# Prints the rules whose totals differ between two snapshots.
rule_drift() {
	rule_totals "$1" >"$work/old.totals"
	rule_totals "$2" >"$work/new.totals"
	LC_ALL=C join -a1 -a2 -e 0 -o 0,1.2,2.2 "$work/old.totals" "$work/new.totals" |
		awk '$2 != $3 { printf "    %-28s %6d -> %6d (%+d)\n", $1, $2, $3, $3 - $2 }'
}

# Puts the pinned commit of a project into $work/clones/<name>.
fetch() {
	name=$1
	url=$2
	sha=$3
	dir=$work/clones/$name
	if [ -d "$dir/.git" ] && [ "$(git -C "$dir" rev-parse HEAD 2>/dev/null)" = "$sha" ]; then
		return 0
	fi
	rm -rf "$dir"
	mkdir -p "$dir"
	GIT_LFS_SKIP_SMUDGE=1 GIT_TERMINAL_PROMPT=0 limited 300 sh -c "
		git -C '$dir' init -q &&
		git -C '$dir' remote add origin '$url' &&
		git -C '$dir' fetch -q --depth 1 origin '$sha' &&
		git -C '$dir' checkout -q FETCH_HEAD" || return 1
	[ "$(git -C "$dir" rev-parse HEAD 2>/dev/null)" = "$sha" ]
}

# Prints a JSON array of the comma-separated items, or [] for "-".
json_list() {
	if [ "$1" = "-" ]; then
		printf '[]'
		return
	fi
	printf '%s' "$1" | awk -F, '{
		printf "["
		for (i = 1; i <= NF; i++) printf "%s\"%s\"", (i > 1 ? "," : ""), $i
		printf "]"
	}'
}

# Writes the odx.json a corpus run uses into the directory $1.
write_config() {
	pin=$(odin version | sed 's/^odin version //')
	{
		printf '{\n\t"version": 1,\n\t"odin": "%s"' "$pin"
		[ "$2" != "-" ] && printf ',\n\t"vendored": %s' "$(json_list "$2")"
		[ "$3" != "-" ] && printf ',\n\t"collections": %s' "$(json_list "$3")"
		[ "$4" != "-" ] && printf ',\n\t"defines": %s' "$(json_list "$4")"
		printf '\n}\n'
	} >"$1/odx.json"
}

# Runs one manifest row and compares its snapshot.
run_row() {
	name=$1 url=$2 sha=$3 role=$5 vendored=$7 collections=$8 defines=$9 mode=${10}
	case $url in
	local:*)
		dir=${url#local:}
		case $dir in /*) ;; *) dir=$root/$dir ;; esac
		if [ ! -d "$dir" ]; then
			echo "corpus: $name: $dir is missing, skipped" >&2
			return 0
		fi
		rm -rf "$work/run/$name"
		mkdir -p "$work/run/$name"
		rsync -a --exclude .git --exclude build --exclude dist "$dir/" "$work/run/$name/"
		dir=$work/run/$name
		if [ -f "$dir/odx.json" ]; then
			sed -i.bak 's/"version": *[0-9][0-9]*/"version": 1/' "$dir/odx.json"
			rm -f "$dir/odx.json.bak"
		fi
		;;
	*)
		fetch "$name" "$url" "$sha" || {
			fail "$name: can't fetch $sha from $url"
			return 0
		}
		rm -rf "$work/run/$name"
		mkdir -p "$work/run/$name"
		rsync -a --exclude .git "$work/clones/$name/" "$work/run/$name/"
		dir=$work/run/$name
		rm -f "$dir/odx.json" "$dir/odinfmt.json"
		write_config "$dir" "$vendored" "$collections" "$defines"
		;;
	esac

	raw=$work/new/$name.raw
	(cd "$dir" && limited 120 "$odx" check --json --pending >"$raw" 2>"$work/new/$name.err")
	rc=$?
	if [ "$rc" -ne 0 ] && [ "$rc" -ne 1 ]; then
		fail "$name: odx exited $rc: $(head -c 300 "$work/new/$name.err")"
		return 0
	fi
	flag=
	[ "$mode" = "counts" ] && flag=--counts
	new=$work/new/$name.jsonl
	"$normalize" "$raw" $flag >"$new" || {
		fail "$name: the result can't be normalized"
		return 0
	}
	"$normalize" "$raw" >"$work/new/$name.full.jsonl" || {
		fail "$name: the full result can't be normalized"
		return 0
	}
	size=$(wc -c <"$new" | tr -d ' ')
	if [ "$mode" = "full" ] && [ "$size" -gt "$limit_bytes" ]; then
		fail "$name: the snapshot is $size bytes; set its snapshot column to counts"
		return 0
	fi

	if [ "$role" = "private" ]; then
		snap=$work/local/$name.jsonl
	else
		snap=$here/snapshots/$name.jsonl
	fi
	if [ "$update" -eq 1 ]; then
		cp "$new" "$snap"
		echo "corpus: $name: wrote $(($(wc -l <"$new") - 1)) lines"
	elif [ ! -f "$snap" ]; then
		echo "corpus: $name: no snapshot; run with --update" >&2
		[ "$status" -eq 0 ] && status=1
	elif ! cmp -s "$snap" "$new"; then
		echo "corpus: $name: drift"
		if [ "$(head -n 1 "$snap")" != "$(head -n 1 "$new")" ]; then
			echo "    header: $(head -n 1 "$snap")"
			echo "         -> $(head -n 1 "$new")"
		fi
		rule_drift "$snap" "$new"
		[ "$status" -eq 0 ] && status=1
	fi
	errors=$(grep -o '"rule":"odin"' "$raw" | wc -l | tr -d ' ')
	[ "$errors" -gt 0 ] && echo "corpus: $name: $errors compiler errors, not compared"
	return 0
}

rows=$here/manifest.tsv
[ -n "${ODX_CORPUS_EXTRA:-}" ] && [ -f "$ODX_CORPUS_EXTRA" ] && rows="$rows $ODX_CORPUS_EXTRA"
for manifest in $rows; do
	grep -v '^#' "$manifest" >"$work/rows.tsv"
	while IFS=$tab read -r name url sha license role kind vendored coll defs mode; do
		[ -z "$name" ] && continue
		case "$wanted" in
		*" $name "* | "  ") ;;
		*) continue ;;
		esac
		run_row "$name" "$url" "$sha" "$license" "$role" "$kind" "$vendored" "$coll" "$defs" "$mode" </dev/null
	done <"$work/rows.tsv"
done
exit $status
