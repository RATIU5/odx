#!/bin/sh
# Prints each rule's held-out verdict counts, its real share, the 95 percent Clopper-Pearson lower
# bound and whether it meets the bar.
# Usage: precision.sh
set -u

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
out=${OUT:-build}
case $out in /*) ;; *) out=$root/$out ;; esac
work=${ODX_CORPUS_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/odx-corpus}

exec "$out/ledger" precision "$here/manifest.tsv" "$work/new" "$here/ledger.tsv" "$here/rubric"
