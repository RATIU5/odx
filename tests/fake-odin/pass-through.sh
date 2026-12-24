# Sourced by each fake-odin/<mode>/odin. Every command but `check` goes to the real compiler, so
# odx's version and root probes pass. Control returns to the mode script only for `check`.
fakes=$(cd "$(dirname "$0")/.." && pwd -P)
real=
IFS=:
for dir in $PATH; do
	dir=$(cd "${dir:-.}" 2>/dev/null && pwd -P) || continue
	# Skip every fake, not only this one, so two fakes on PATH can't exec each other forever.
	case $dir/ in "$fakes"/*) continue ;; esac
	if [ -f "$dir/odin" ] && [ -x "$dir/odin" ]; then
		real=$dir/odin
		break
	fi
done
unset IFS
if [ -z "$real" ]; then
	echo "fake-odin: no real odin on PATH" >&2
	exit 127
fi
if [ "${1-}" != check ]; then
	exec "$real" "$@"
fi

clean_check() {
	for arg in "$@"; do
		case $arg in
		-export-semantics-file:*)
			echo '{"version":1,"files":[],"types":[],"entities":[],"exported":[]}' >"${arg#-export-semantics-file:}"
			;;
		esac
	done
	exit 0
}
