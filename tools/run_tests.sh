#!/usr/bin/env bash
# Runs the headless specs one process each, a few at a time.
#
#   tools/run_tests.sh                 # every spec, 3 at a time
#   tools/run_tests.sh -j 4 war uji    # just these, 4 at a time
#   tools/run_tests.sh --fast          # the specs that finish in about a minute
#
# One process per spec is the point: a single process running all of them takes
# hours and shares static state between worlds. Each spec also gets its own
# user:// directory (XDG_DATA_HOME), so specs that save a game cannot trip over
# each other or over a game being played on this machine. Logs go to $OUT
# (default /tmp/keizai-tests): <spec>.log each, and summary.txt with
# "<spec> exit N". Exit status is the number of specs that did not pass.
set -u
JOBS=3
OUT="${OUT:-/tmp/keizai-tests}"
GODOT="${GODOT:-godot}"
command -v "$GODOT" >/dev/null 2>&1 || GODOT=/opt/godot/godot
FAST="smoke god_power_boundary power_calculator upheaval disasters oracle touch reachable save_roundtrip shelf determinism indexes regional"
specs=()
while [ $# -gt 0 ]; do
	case "$1" in
		-j) JOBS="$2"; shift 2 ;;
		-o) OUT="$2"; shift 2 ;;
		--fast) read -r -a specs <<< "$FAST"; shift ;;
		*) specs+=("$1"); shift ;;
	esac
done
cd "$(dirname "$0")/.." || exit 99
if [ ${#specs[@]} -eq 0 ]; then
	for f in tests/specs/test_*.gd; do
		name="$(basename "$f" .gd)"
		specs+=("${name#test_}")
	done
fi
mkdir -p "$OUT"
: > "$OUT/summary.txt"
# The first import of a fresh checkout fails on the font and succeeds the second time.
"$GODOT" --headless --path . --import >/dev/null 2>&1
"$GODOT" --headless --path . --import >/dev/null 2>&1
printf '%s\n' "${specs[@]}" | xargs -P "$JOBS" -I{} sh -c \
	"rm -rf '$OUT/data/{}'; mkdir -p '$OUT/data/{}'; XDG_DATA_HOME='$OUT/data/{}' timeout 3600 '$GODOT' --headless --path . res://tests/TestRunner.tscn -- --spec={} > '$OUT/{}.log' 2>&1; echo \"{} exit \$?\" >> '$OUT/summary.txt'; rm -rf '$OUT/data/{}'"
failed=$(grep -cv ' exit 0$' "$OUT/summary.txt")
grep -h -E '^\s+(PASS|FAIL)|^\s+- ' "$OUT"/*.log 2>/dev/null | sed 's/^/  /'
echo "$(grep -c ' exit 0$' "$OUT/summary.txt") passed, $failed failed (logs in $OUT)"
exit "$failed"
