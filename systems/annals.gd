class_name Annals
extends RefCounted

## 年ごとの記し — how the world was doing, noted down every five years.
##
## Who ruled, fought, was born and died can be read back out of the record, but
## how many people there were and how restless they had been cannot: those
## numbers move every season, belong to no event, and are gone the moment they
## change. So a few of them are written into a small table as time goes by, for
## the graph under the 年表. It is a memory and nothing more — no rule reads it,
## no dice are thrown for it — and it stays small however old the world is: when
## it fills up, every other line is dropped and it goes on half as often.
##
## A world saved before the table existed starts it from the season it is next
## played, and what came before stays unknown: it is not made up afterwards.
##
## The monsters are noted as every gauge reads them (Wilds.of_the_world). A row
## written before the gauges agreed holds only what threatened the people as a
## whole, which a grown country kept at nothing; it is left as it was written.

## The columns of a row in WorldState.annals.
enum { TICK, POPULATION, UNREST, WEALTH, THREAT, FAITH, TRADE, COLUMNS }
## How many of them a row had when the table was new: a row that short is whole,
## and what it never knew of is nothing.
const FIRST_COLUMNS := FAITH + 1

const FIRST_STRIDE := 5 * SimConfig.TICKS_PER_YEAR
## Two and a half thousand years at the first stride.
const MAX_ROWS := 480


## Called at the end of every season; writes on one in twenty.
static func step(tick: int) -> void:
	var world := GameState.world
	if tick % world.annals_stride != 0 and not world.annals.is_empty():
		return
	_record(world, tick)


static func _record(world: WorldState, tick: int) -> void:
	world.annals.append([tick, roundf(world.global_population), snappedf(world.global_unrest, 0.001),
		roundf(world.global_wealth), snappedf(Wilds.of_the_world(tick), 0.001),
		snappedf(world.faith_concentration, 0.001), snappedf(world.trade_volume, 0.1)])
	if world.annals.size() > MAX_ROWS:
		_thin(world)


## Half as many lines, spread evenly over the same years. The first line and the
## latest are kept whatever year they fell in.
static func _thin(world: WorldState) -> void:
	world.annals_stride *= 2
	var kept: Array = []
	for i in world.annals.size():
		var row: Array = world.annals[i]
		if i == 0 or i == world.annals.size() - 1 or int(row[TICK]) % world.annals_stride == 0:
			kept.append(row)
	world.annals = kept


## A saved table made fit to use again: JSON hands every number back as a float,
## and a row that is not one is left out.
static func settled(rows: Variant) -> Array:
	var out: Array = []
	if not rows is Array:
		return out
	for entry: Variant in rows:
		if not entry is Array or (entry as Array).size() < FIRST_COLUMNS:
			continue
		var row: Array = [int(entry[TICK])]
		for column in range(TICK + 1, COLUMNS):
			row.append(float(entry[column]) if column < (entry as Array).size() else 0.0)
		out.append(row)
	return out
