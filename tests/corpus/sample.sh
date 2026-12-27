#!/bin/sh
# Prints the review sample, one finding per line, tab-separated: project, rule, key, path:line and
# message. Findings already in the ledger are left out.
# Usage: sample.sh [role] [rule|-] [limit] [seed]
set -u

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
out=${OUT:-build}
case $out in /*) ;; *) out=$root/$out ;; esac
work=${ODX_CORPUS_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/odx-corpus}

exec "$out/ledger" sample "$here/manifest.tsv" "$work/new" "$here/ledger.tsv" \
	"${1:-held-out}" "${2:--}" "${3:-30}" "${4:-odx-corpus-1}"
