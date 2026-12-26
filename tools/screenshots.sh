#!/usr/bin/env bash
# Draws every screen of the running game to PNG files, at phone size.
#
#   tools/screenshots.sh /tmp/shots            # the usual world (seed 20260908, 650 years)
#   tools/screenshots.sh /tmp/shots --seed=42 --ticks=3600
#
# Needs xvfb. The world is fast-forwarded once and kept in a user:// directory
# of its own ($KEIZAI_DATA, default /tmp/keizai-shots-data), so a second run
# takes a minute instead of several, and nothing touches a game being played on
# this machine. To start from a world somebody else already fast-forwarded, set
# KEIZAI_SHOT_SEED to their $KEIZAI_DATA and it is copied in first. Leaves with 1
# if anything broke on the way, after printing what.
set -u
OUT="${1:?usage: tools/screenshots.sh OUTDIR [--seed=N] [--ticks=N]}"
shift
GODOT="${GODOT:-godot}"
command -v "$GODOT" >/dev/null 2>&1 || GODOT=/opt/godot/godot
DATA="${KEIZAI_DATA:-/tmp/keizai-shots-data}"
if [ ! -d "$DATA" ] && [ -n "${KEIZAI_SHOT_SEED:-}" ] && [ -d "$KEIZAI_SHOT_SEED" ]; then
	mkdir -p "$(dirname "$DATA")" && cp -r "$KEIZAI_SHOT_SEED" "$DATA"
fi
mkdir -p "$DATA" "$OUT"
cd "$(dirname "$0")/.." || exit 99
"$GODOT" --headless --path . --import >/dev/null 2>&1
"$GODOT" --headless --path . --import >/dev/null 2>&1
ticks="--ticks=2600"
for a in "$@"; do case "$a" in --ticks=*) ticks="";; esac; done
XDG_DATA_HOME="$DATA" xvfb-run -a --server-args="-screen 0 720x1600x24" \
	"$GODOT" --path . --resolution 720x1600 res://tools/Screenshot.tscn -- \
	--phone --cache --out="$OUT" $ticks "$@" > "$OUT/screenshots.log" 2>&1
status=$?
# A script error stops the part it happened in and nothing else, and Godot still
# leaves with 0: whatever that part had yet to draw is simply missing.
if grep -qE "SCRIPT ERROR|Parse Error" "$OUT/screenshots.log"; then
	grep -E "SCRIPT ERROR|Parse Error" -A4 "$OUT/screenshots.log" | head -40
	[ "$status" -ne 0 ] || status=1
fi
echo "$(ls "$OUT"/*.png 2>/dev/null | wc -l) screenshots in $OUT (log: $OUT/screenshots.log)"
exit $status
