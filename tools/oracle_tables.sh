#!/usr/bin/env bash
# Every number the oracle's tables and the docs quote, measured again on this tree.
#
#   tools/oracle_tables.sh OUT [-j JOBS] [--seeds=41,42,43,44,45,46] [--years=600] [parts...]
#
# Writes one file per part into OUT and prints them when all are done. Run it after
# anything changes in systems/ that bears on what is foretold, and compare:
#
#   plain      how often each kind is offered, what it pays, and how often it comes
#              true with hands off, by each part of its years (x0.4 is 急, x1.0 常,
#              x1.5 緩). Should be: nothing over 85% (but see ruptures); what is under 5%
#              is a kind that Levers.only_by_hand answers for; `hope` near ProphecyBook.WORTH where
#              the odds are not under a sixth.
#   hard       the same of 討伐, 普請 and 飢饉 with monsters held at 多い and the
#              harvest at three quarters: untouched worlds hardly know a beast abroad
#              or a hungry town.
#   steer      every offer that names a lever: hands off, dials only, dials and
#              calls, calls on the place only. Behind Levers.reach and
#              ProphecyBook.FORCED_BY_DIALS, and the prices of what only the god brings.
#   steer_hunt the same of 討伐, with monsters held at 多い. "About one in two, hands off
#              or with a call on the place: the call adds nothing that can be told
#              from chance" (68% of 22 hands off, 64% of 22 called, in the last count).
#   steer_build the same of 普請, every ten years over more seeds. "A town short of
#              stone and timber never builds of itself; with ore and wood raised about
#              seven in ten do in the years given" (`build by hand`).
#   steer_shut the same of 普請 with monsters at the most there can be: towns whose
#              roads they have shut, and whether fewer of them open the way.
#   steer_hunger the same of 飢饉, every thirty years over more seeds. "A fed town goes
#              hungry only if the harvest is lowered, and then about six times in ten;
#              by a drought called on the place" (`aimed`) "about one in five."
#   ruptures   暗殺, 王都制圧 and 破門 with hands off, over more seeds: too few in
#              plain to tell. Behind ProphecyBook.READY_COMES.
#   gods       might a century for a god of each habit. Should be: plain, quick and slow
#              about the same, near 90, farm and farm_plain under twice plain: over a
#              dozen seeds or more, for six may read 75 to 105 and the farm 1.3 to 2.4.
#   levers     each dial held high or low for thirty years, against the same world
#              left alone and the figures in Levers.PUSHED. (tools/Trials.tscn
#              --only=levers does the same for the world as a whole.)
#
# The parts with more seeds take 41 to 62, unless --seeds names some for all of them.
# JOBS (default 2) run at a time, each with a user:// of its own. steer, gods, levers
# and the three added sorts of steer are the long ones: allow an hour or two for all.
set -u
GODOT="${GODOT:-godot}"
command -v "$GODOT" >/dev/null 2>&1 || GODOT=/opt/godot/godot
OUT="${1:?where to write the tables}"; shift
JOBS=2; SEEDS=--seeds=41,42,43,44,45,46; MORE="--seeds=$(seq -s, 41 62)"; YEARS=--years=600
parts=()
while [ $# -gt 0 ]; do
	case "$1" in
		-j) JOBS="$2"; shift 2 ;;
		--seeds=*) SEEDS="$1"; MORE="$1"; shift ;;
		--years=*) YEARS="$1"; shift ;;
		*) parts+=("$1"); shift ;;
	esac
done
[ ${#parts[@]} -gt 0 ] || parts=(plain hard ruptures steer steer_hunt steer_build steer_shut steer_hunger gods levers)
mkdir -p "$OUT" && OUT="$(cd "$OUT" && pwd)" || exit 99
cd "$(dirname "$0")/.." || exit 99
measure() {
	local args=("$SEEDS" "$YEARS")
	case "$1" in
		ruptures|steer_build|steer_hunger) args=("$MORE" "$YEARS") ;;
	esac
	case "$1" in
		plain) ;;
		hard) args+=(--monsters=1.8 --harvest=0.75 --kinds=hunt,build,hunger) ;;
		steer) args+=(--steer) ;;
		steer_hunt) args+=(--steer --every=25 --monsters=1.8 --kinds=hunt) ;;
		steer_build) args+=(--steer --every=10 --kinds=build) ;;
		steer_shut) args+=(--steer --every=20 --monsters=3.0 --kinds=build) ;;
		steer_hunger) args+=(--steer --every=30 --kinds=hunger) ;;
		ruptures) args+=(--kinds=incident) ;;
		gods) args+=(--gods=plain,quick,slow,sworn,farm,farm_plain) ;;
		levers) args+=(--levers) ;;
		*) echo "no part called $1" >&2; return 1 ;;
	esac
	mkdir -p "$OUT/data/$1"
	XDG_DATA_HOME="$OUT/data/$1" "$GODOT" --headless --path . res://tools/OracleOdds.tscn -- "${args[@]}" > "$OUT/$1.txt" 2>&1
	local status=$?
	rm -rf "${OUT:?}/data/$1"
	return $status
}
export -f measure
export GODOT OUT SEEDS MORE YEARS
printf '%s\n' "${parts[@]}" | xargs -P "$JOBS" -I{} bash -c 'measure "$1"' _ {}
failed=$?
for part in "${parts[@]}"; do
	echo "=== $part"
	grep -v '^Godot Engine\|^$\|^seed .* done$' "$OUT/$part.txt"
done
exit "$failed"
