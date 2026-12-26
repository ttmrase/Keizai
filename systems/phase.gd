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

## Whether it is this one's turn. Whatever is due at a longer period is also due
## at any shorter one that divides it, so the slow questions are asked in a season
## in which the quick ones have just been answered.
static func due(id: StringName, tick: int, period: int = SimConfig.POWER_RECALC_EPOCH_TICKS) -> bool:
	return (tick + hash(id)) % period == 0


## The houses to look at: all of them, or those whose season it is.
static func houses(tick: int, due_only: bool) -> Array[Organization]:
	return GameState.houses_due(tick) if due_only \
		else GameState.organizations_of_kind(Organization.OrgKind.HOUSE)


static func is_due(org: Organization, tick: int, due_only: bool) -> bool:
	return not due_only or due(org.org_id, tick)
