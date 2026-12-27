class_name DeedOdds
extends RefCounted

## How likely a deed is, for a god who would foretell one: read off the conditions
## and the chances in systems/deeds.gd, which decide whether there is one, and
## never copied from them. This is the one file that looks inside that one.
##
## What a passing calamity adds is left out: an offer is about the world as it
## stands, and a calamity is over before most prophecies are.

const NO_CALAMITY := {"here": {}, "raid": 0.0, "from": {}}
## Somebody older than this may well not live to do it.
const OLD := 60
## As sure as anything that hangs on one person can be called.
const SUREST := 0.95
## The share of those who could go after a beast that a year takes: dead, too old, gone
## to live elsewhere, or known for another's.
const HUNTERS_LOST := 0.03


static func _in_years(yearly: float, years: float) -> float:
	return minf(SUREST, 1.0 - pow(1.0 - clampf(yearly, 0.0, 1.0), maxf(0.0, years)))


## How many years a thing with this chance a year needs to stand at `share`.
static func years_for(yearly: float, share: float) -> float:
	return INF if yearly <= 0.0 else log(1.0 - share) / log(1.0 - minf(yearly, 0.99))


static func _place(id: StringName) -> SettlementState:
	return GameState.world.settlements.get(id)


# ---------------------------------------------------------------------- 討伐

## The beast abroad at a place, if it is one that people go after of themselves: one
## that was called down there draws nobody out once the call is over.
static func beast_of(s: SettlementState, tick: int) -> Dictionary:
	var beast := Deeds.beast_at(s, tick)
	return {} if bool(beast.get("called", false)) else beast


## Years until the beast at a place is forgotten, if nobody meets it again.
static func rumour_left(s: SettlementState, tick: int) -> int:
	var beast := Deeds.beast_at(s, tick)
	return 0 if beast.is_empty() else Deeds.BEAST_FORGOTTEN_YEARS \
		- ceili(float(tick - int(beast["last"])) / SimConfig.TICKS_PER_YEAR)


## Whether monsters press the place without any calamity: what the dial decides.
static func is_pressed(s: SettlementState) -> bool:
	return Deeds._monsters_press(s, NO_CALAMITY)


## Whoever could go out after it today.
static func hunters_of(s: SettlementState, tick: int) -> Array[NotableIndividual]:
	return Deeds._hunters_of(s, tick)


## A year's chance that somebody goes after a known beast. It is the same whether or
## not monsters press.
static func yearly_hunt() -> float:
	return minf(1.0, Deeds.BEAST_CHANCE * Deeds.KNOWN_BEAST)


## How often whoever goes is killed and the beast is not: less by one that strayed
## in where no others press.
static func falls_to_it(pressed: bool) -> float:
	return Deeds.HUNT_FELL * (1.0 if pressed else Deeds.LONE_BEAST)


## A year's chance that a known beast is brought down, while there is somebody to go.
static func yearly_kill(pressed := true) -> float:
	return yearly_hunt() * (1.0 - falls_to_it(pressed))


## The chance that a beast is brought down within so many years by those who could go
## today. Nobody goes twice, and years take some who never went, so where they are few
## the first may be the last.
static func of_hunt(s: SettlementState, tick: int, years: float) -> float:
	var hunters := hunters_of(s, tick).size()
	if beast_of(s, tick).is_empty() or hunters == 0:
		return 0.0
	var falls := falls_to_it(is_pressed(s))
	var killed := 0.0
	# How likely it is that the beast lives and so many of them are left.
	var left: Array[float] = []
	left.resize(hunters + 1)
	left[hunters] = 1.0
	for year in int(minf(years, rumour_left(s, tick))):
		for n in range(1, hunters + 1):
			var went := left[n] * yearly_hunt()
			killed += went * (1.0 - falls)
			var lost := (left[n] - went) * minf(1.0, HUNTERS_LOST * n)
			left[n - 1] += went * falls + lost
			left[n] -= went + lost
	return minf(SUREST, killed)


# ---------------------------------------------------------------------- 普請

## The lord of a place who would build there if there were the means: learned, not
## yet known for a work, with room for one and nothing built lately.
static func builder_of(s: SettlementState, tick: int) -> NotableIndividual:
	var lord := Deeds._lord_of(s, tick)
	if lord == null or not lord.has_tag(&"scholarly") or Deeds.has_done(lord, "build") \
			or not Deeds._has_room_to_build(s, tick) or not Deeds._is_rested(s, "build", tick):
		return null
	return lord


## What a town lacks of the means for one: "food", "wealth", "people", "road" and
## "material" — the conditions of Deeds, taken apart. None where it could be begun.
static func wants(s: SettlementState) -> Array[String]:
	var out: Array[String] = []
	if s.is_starving():
		out.append("food")
	if s.wealth < Deeds.RICH_WEALTH:
		out.append("wealth")
	if s.fullness() < Deeds.WELL_PEOPLED and not Industry.is_rich(s) \
			and float(Industry.wealth_rank(s) - 1) >= float(GameState.world.settlements.size()) * Deeds.RICH_SHARE:
		out.append("people")
	if Trade.cut_off(s.id) != "":
		out.append("road")
	if not Deeds._has_material(s):
		out.append("material")
	return out


## The chance as things stand; with `pushed`, once the god has seen to the means.
static func of_building(s: SettlementState, tick: int, years: float, pushed := false) -> float:
	var lord := builder_of(s, tick)
	if lord == null or not (pushed or wants(s).is_empty()):
		return 0.0
	return _in_years(Deeds.BUILD_CHANCE, minf(years, _years_in_the_seat(lord, tick)))


# ------------------------------------------------------------------ 飢えと領主

## What the lord of a place will do when hunger comes: "open", "hoard", or "" for
## one whose nature has no answer, or who has given it already. What was done under
## a hunger called down is not that answer (see Deeds._hunger): the town's own
## hunger is still answered once.
static func answer_of(s: SettlementState, tick: int) -> String:
	var lord := Deeds._lord_of(s, tick)
	if lord == null or has_answered(lord) or not Deeds._is_rested(s, "hunger", tick, true):
		return ""
	return Deeds._by_trait(lord, Deeds.BY_TRAIT_IN_HUNGER)


static func lord_of(s: SettlementState, tick: int) -> NotableIndividual:
	return Deeds._lord_of(s, tick)


## Whether a place could go hungry: it is, or its store is running down, or it lives
## on what others grow.
static func could_hunger(s: SettlementState) -> bool:
	return s.is_starving() or s.years_of_store() < INF or not s.feeds_itself()


## The chance that the lord answers a hunger that is there, or that a god brings by
## leaving no harvest at all: it comes when the store is eaten. No such thing can be
## said of a fed town left alone: one whose store is running down mostly finds its feet.
static func of_hunger(s: SettlementState, tick: int, years: float) -> float:
	if answer_of(s, tick) == "":
		return 0.0
	var wait := 0.0 if s.is_starving() else s.food_seasons() / SimConfig.TICKS_PER_YEAR
	var left := minf(years, _years_in_the_seat(lord_of(s, tick), tick))
	return _in_years(Deeds.HUNGER_CHANCE, left - wait)


## Whether it has already happened, or can never happen again, to this one: of
## itself, for what a lord does under a call is not the last of it.
static func has_answered(p: NotableIndividual) -> bool:
	return Deeds.has_done(p, "open", true) or Deeds.has_done(p, "hoard", true)


## About how long somebody of this age still sits where they sit.
static func _years_in_the_seat(p: NotableIndividual, tick: int) -> float:
	return maxf(3.0, 0.7 * float(75 - p.age_years(tick)))
