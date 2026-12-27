class_name Phase
extends RefCounted

## When each house, town and state does its reckoning.
##
## Power, rank, service, ties and the rest are looked at again only every so
## often. Done for everybody in the same season, a country has its news every
## two and a half years and none between, and the reader sees the clock instead of
## the people. So each does it in a season of its own, told from its id: the same
## in every replay, spread evenly because ids are handed out in order, and
## nothing to save.
##
## Ids are the same in every world, so whatever is told from one is told from the
## world's seed as well: otherwise the houses of two worlds rise, and their
## countries break, in the same seasons. Ask `due` or `wait_of` and it is.
##
## Never ask with the id of an entry in the record. Those are one count of
## everything written down, and what a reader does is written down as well: a town
## renamed would move every war after it to another season.

const SEED_STEP := 37


## Whether it is this one's turn. Whatever is due at a longer period is also due
## at any shorter one that divides it, so the slow questions are asked in a season
## in which the quick ones have just been answered.
static func due(id: StringName, tick: int, period: int = SimConfig.POWER_RECALC_EPOCH_TICKS) -> bool:
	return (tick + hash(id) + shift()) % period == 0


## How far this world's calendar is turned against another's. The step shares no
## factor with any period in use, so seeds side by side are seasons apart at the
## short ones and years apart at the long.
static func shift() -> int:
	return GameState.world.seed * SEED_STEP


## Which of `turns` equal parts of everybody has its turn: whoever's id hashes to it.
static func turn_at(tick: int, turns: int) -> int:
	return posmod(-tick - shift(), turns)


## A length of time of a thing's own, from 0 up to `spread` seasons: how long after
## one thing the next of its kind may come. `what` names both, with the season the
## first of them happened, so that each wait differs from the one before it.
static func wait_of(what: String, spread: int) -> int:
	return hash("%d|%s" % [GameState.world.seed, what]) % spread


## The houses to look at: all of them, or those whose season it is.
static func houses(tick: int, due_only: bool) -> Array[Organization]:
	return GameState.houses_due(tick) if due_only \
		else GameState.organizations_of_kind(Organization.OrgKind.HOUSE)


static func is_due(org: Organization, tick: int, due_only: bool) -> bool:
	return not due_only or due(org.org_id, tick)
