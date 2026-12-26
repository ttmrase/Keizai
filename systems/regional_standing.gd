class_name RegionalStanding
extends RefCounted

## Works out, for each region, which guild carries weight there and which house
## holds it.
##
## A guild's standing in a region is its national power bent by whether the
## region's industry has any use for it: a mining valley lifts the artisans and
## ignores the farmers. That is what makes the map worth reading — the same
## country looks different from one town to the next.

## How much a matching industry counts for, relative to raw national power.
const AFFINITY_BONUS := 45.0
## How much being seated in the region itself counts for.
const SEAT_BONUS := 25.0
## How much less a family wants another county for each one it already holds.
const LAND_SATIETY := 26.0
## And how much less one it lost within living memory: only if nobody else is left.
const LOST_IT := 1000.0


## Every region, or with `due_only` those whose season it is (see Phase) and those
## nobody holds.
static func refresh_all(tick: int, due_only := false) -> void:
	for id in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		if not due_only or Phase.due(id, tick):
			s.dominant_guild_id = _dominant_guild(s)
			_verify_ruling_house(s, tick)
		elif not _is_held(s):
			_verify_ruling_house(s, tick)


static func _is_held(settlement: SettlementState) -> bool:
	var holder := GameState.get_organization(settlement.ruling_house_id)
	return holder != null and holder.is_active()


static func _dominant_guild(settlement: SettlementState) -> StringName:
	var best := &""
	var best_standing := -INF
	for guild in GameState.organizations_of_kind(Organization.OrgKind.GUILD):
		var standing := guild.power_score
		if Industry.favours(settlement.industry, guild.archetype_id):
			standing += AFFINITY_BONUS
		if guild.dynasty_seat_settlement_id == settlement.id:
			standing += SEAT_BONUS
		if standing > best_standing:
			best_standing = standing
			best = guild.org_id
	return best


## A region is held by a house. If that house has died out, the strongest house
## with a claim nearby takes it over — land does not go unheld for long.
static func _verify_ruling_house(settlement: SettlementState, tick: int) -> void:
	var holder := GameState.get_organization(settlement.ruling_house_id)
	if holder != null and holder.is_active():
		if not holder.held_settlement_ids.has(settlement.id):
			holder.held_settlement_ids.append(settlement.id)
		return

	# Where the realm cares about pedigree, a grand old family takes the vacant
	# county over a stronger upstart; where it does not, strength simply wins.
	var regard := HouseRank.regard_in_realm(HouseRank.dominant_realm())
	var best: Organization = null
	var best_claim := -INF
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		# A county is held by a noble family. A retainer takes one only by rising
		# out of that rank first, which is a different thing entirely.
		if house.standing != Organization.Standing.NOBLE:
			continue
		var claim: float = house.power_score + regard * float(house.rank_tier) * 18.0
		# A family already holding several counties is a less obvious candidate
		# for another one. Without this the strongest house takes every vacancy
		# in the same epoch and ends up holding the entire country, which is not
		# a feudal kingdom, it is one man with eight houses.
		claim -= float(house.held_settlement_ids.size()) * LAND_SATIETY
		if Retainers.lost_lately(house, settlement.id, tick):
			claim -= LOST_IT
		if claim > best_claim:
			best_claim = claim
			best = house
	# With no noble house left in the world the place stands without a lord, which
	# is told once, on the day it happens.
	if best != null or settlement.ruling_house_id != &"":
		_escheat(settlement, holder, best, tick)


## Puts on the record that a place whose lords have ended goes to another house,
## or to nobody. GameState.apply is what gives it to them.
static func _escheat(settlement: SettlementState, fallen: Organization, taker: Organization,
		tick: int) -> void:
	var facts := {
		"escheat": true,
		"settlement_ids": [String(settlement.id)],
		"from_house_id": String(fallen.org_id) if fallen != null else "",
	}
	# Written down with it, because the seat of a country moves with its people: who
	# was given a capital is news, and has to be the same news when read again.
	if CivilWar.capital_of(GameState.get_organization(settlement.controlling_org_id)) == settlement:
		facts["capital"] = true
	HistoryLog.emit_event(
		HistoryEvent.EventType.POWER_TRANSFER,
		tick,
		ChronicleText.escheat(taker, fallen, settlement, tick),
		facts,
		taker.org_id if taker != null else &"",
		taker.leader_person_id if taker != null else &"",
		_end_of(fallen))


## The entry a house's end is told in. It is a few lines back: land passes on at
## the same reckoning that finds the family gone.
static func _end_of(house: Organization) -> StringName:
	if house == null:
		return &""
	for i in range(HistoryLog.backbone.size() - 1, -1, -1):
		var e: HistoryEvent = HistoryLog.backbone[i]
		if e.tick < house.dissolved_tick:
			break
		if e.event_type == HistoryEvent.EventType.DISSOLVED and e.subject_org_id == house.org_id:
			return e.event_id
	return &""


## The head of the house holding this region, under the title its government uses.
static func local_ruler(settlement_id: StringName) -> Dictionary:
	var settlement: SettlementState = GameState.world.settlements.get(settlement_id)
	if settlement == null:
		return {}
	var house := GameState.get_organization(settlement.ruling_house_id)
	if house == null:
		return {}
	var head := GameState.get_current_leader(house.org_id)
	return {
		"house": house,
		"person": head,
		"title": PolityFormEvaluator.local_title_for(settlement_id),
	}
