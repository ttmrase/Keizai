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


## A year's chance that a known beast is brought down. Somebody goes after it
## whether or not monsters press; fewer fall to one that strayed in alone.
static func yearly_kill(pressed := true) -> float:
	return minf(1.0, Deeds.BEAST_CHANCE * Deeds.KNOWN_BEAST) \
		* (1.0 - Deeds.HUNT_FELL * (1.0 if pressed else Deeds.LONE_BEAST))


## The chance as things stand; with `pushed`, if the god sees to it that monsters press.
static func of_hunt(s: SettlementState, tick: int, years: float, pushed := false) -> float:
	if beast_of(s, tick).is_empty() or hunters_of(s, tick).is_empty():
		return 0.0
	return _in_years(yearly_kill(pushed or is_pressed(s)), minf(years, rumour_left(s, tick)))


# ---------------------------------------------------------------------- 普請

## The lord of a place who would build there if there were the means: learned, not
## yet known for a work, with room for one and nothing built lately.
static func builder_of(s: SettlementState, tick: int) -> NotableIndividual:
	var lord := Deeds._lord_of(s, tick)
	if lord == null or not lord.has_tag(&"scholarly") or Deeds.has_done(lord, "build") \
			or not Deeds._has_room_to_build(s, tick) or not Deeds._is_rested(s, "build", tick):
		return null
	return lord


static func is_rich(s: SettlementState) -> bool:
	return Deeds._prospers(s)


static func has_material(s: SettlementState) -> bool:
	return Deeds._has_material(s)


static func of_building(s: SettlementState, tick: int, years: float, pushed := false) -> float:
	var lord := builder_of(s, tick)
	if lord == null or not (pushed or (is_rich(s) and has_material(s))):
		return 0.0
	return _in_years(Deeds.BUILD_CHANCE, minf(years, _years_in_the_seat(lord, tick)))


# ------------------------------------------------------------------ 飢えと領主

## What the lord of a place will do when hunger comes: "open", "hoard", or "" for
## one whose nature has no answer, or who has given it already.
static func answer_of(s: SettlementState, tick: int) -> String:
	var lord := Deeds._lord_of(s, tick)
	if lord == null or Deeds.has_done(lord, "open") or Deeds.has_done(lord, "hoard") \
			or not Deeds._is_rested(s, "hunger", tick):
		return ""
	return Deeds._by_trait(lord, Deeds.BY_TRAIT_IN_HUNGER)


static func lord_of(s: SettlementState, tick: int) -> NotableIndividual:
	return Deeds._lord_of(s, tick)


## Whether a place could go hungry: it is, or its store is running down, or it lives
## on what others grow.
static func could_hunger(s: SettlementState) -> bool:
	return s.is_starving() or s.years_of_store() < INF or not s.feeds_itself()


## `pushed` is with no harvest at all: hunger comes when the store is eaten.
static func of_hunger(s: SettlementState, tick: int, years: float, pushed := false) -> float:
	if answer_of(s, tick) == "":
		return 0.0
	var wait := 0.0 if s.is_starving() else (s.food_seasons() / SimConfig.TICKS_PER_YEAR if pushed
		else s.years_of_store())
	var left := minf(years, _years_in_the_seat(lord_of(s, tick), tick))
	return _in_years(Deeds.HUNGER_CHANCE, left - wait)


## Whether it has already happened, or can never happen again, to this one.
static func has_answered(p: NotableIndividual) -> bool:
	return Deeds.has_done(p, "open") or Deeds.has_done(p, "hoard")


## About how long somebody of this age still sits where they sit.
static func _years_in_the_seat(p: NotableIndividual, tick: int) -> float:
	return maxf(3.0, 0.7 * float(75 - p.age_years(tick)))
