class_name Levers
extends RefCounted

## Which of the god's own tools reach a prophecy, and which way to push them.
##
## A lever is {"kind": "dial" | "calamity", "id": StringName, "dir": +1 | -1}.
## Nothing here is a power: it reads the same authored tables the simulation
## runs on — what feeds a body's influence, what a rule about splits or
## revelations waits for — and says which dial or calamity those hang from. Where
## the outcome is people's own business (a throne, a quarrel, a creed) there is
## no lever, and the list is empty.

const DIAL := "dial"
const CALAMITY := "calamity"
## As many as fit on a card and in a head.
const MOST := 4

const DIAL_NAMES := {&"ore": "鉱石", &"wood": "木材", &"harvest": "収穫", &"monster": "魔物"}
## The WorldState field each dial sets.
const DIAL_FIELDS := {&"ore": &"ore_supply_rate", &"wood": &"wood_supply_rate",
	&"harvest": &"harvest_rate_modifier", &"monster": &"monster_spawn_rate"}

## Fields yield so much more than their people eat that a harvest under this share of
## the ordinary is short of it, with a tenth over for what the mines are sent.
const LEAN_HARVEST := 1.1 * SimConfig.FOOD_CONSUMPTION_PER_CAPITA / SimConfig.FOOD_YIELD_PER_CAPITA
## Any fewer monsters than this, and fewer still would help nobody.
const SOMETHING_TO_FEAR := 0.05

const FAMINE: Array[Array] = [[DIAL, &"harvest", -1], [DIAL, &"monster", 1], [CALAMITY, &"drought", 1]]


## How far the god's tools carry a prophecy. EASY is what seldom comes of itself and
## what tools/oracle_odds.gd found the levers to bring about two times in three or
## better; PARTLY is where they help, and the rest is chance and people.
enum Reach { NONE, PARTLY, EASY }
const REACH_WORDS := {
	Reach.NONE: "人しだい——理は届かない",
	Reach.PARTLY: "理は届くが、あとは人しだい",
	Reach.EASY: "理が届きやすい",
}


static func of(p: Dictionary) -> Array[Dictionary]:
	var raw: Array[Array] = []
	match String(p["kind"]):
		ProphecyBook.HEGEMONY:
			var org := GameState.get_organization(StringName(p["target"]))
			if org != null:
				for swing in swings_toward(org).slice(0, 2):
					raw.append_array(swing["levers"])
		ProphecyBook.BRANCH:
			var org := GameState.get_organization(StringName(p["target"]))
			if org != null and org.kind != Organization.OrgKind.HOUSE:
				for state in splits_open_to(org).slice(0, 1):
					raw.append_array(_for_rule(state))
		ProphecyBook.NEW_FAITH:
			for state in revelations_open().slice(0, 2):
				raw.append_array(_for_rule(state))
		ProphecyBook.INCIDENT:
			match StringName(p["target"]):
				Incidents.KIND_UPRISING:
					raw = FAMINE
				Incidents.KIND_ASSASSINATION:
					# Only a feud that has gone far enough waits for the people as well.
					var nearest := Incidents._nearest_to_killing()
					if not nearest.is_empty() and nearest["bitter"] and float(nearest["share"]) < 1.0:
						raw = FAMINE
				Incidents.KIND_CAPITAL_SEIZURE:
					if gates_wait_for_the_people():
						raw = [[DIAL, &"monster", 1], [DIAL, &"harvest", -1],
							[CALAMITY, &"monster_incursion", 1], [CALAMITY, &"drought", 1]]
		ProphecyBook.REGIME, ProphecyBook.FALL:
			raw = FAMINE
		ProphecyBook.GROWTH, ProphecyBook.LONGEVITY:
			# Plenty helps only where the harvest is what is short, and quiet only where
			# there is something to fear. The famous feel a famine later than the poor do.
			if GameState.world.global_harvest_modifier < (LEAN_HARVEST if String(p["kind"]) == ProphecyBook.GROWTH
					else SimConfig.FAMINE_REACHES_THE_GREAT):
				raw.append_array([[DIAL, &"harvest", 1], [CALAMITY, &"bountiful_harvest", 1]])
			if GameState.world.global_monster_threat_level > SOMETHING_TO_FEAR:
				raw.append([DIAL, &"monster", -1])
		ProphecyBook.DECLINE, ProphecyBook.EXTINCTION:
			raw = [[DIAL, &"harvest", -1], [DIAL, &"monster", 1], [CALAMITY, &"plague", 1],
				[CALAMITY, &"drought", 1]]
		ProphecyBook.HUNT:
			# Where there is anybody to go: a call sends them after it, and, if they go of
			# themselves, more come back where few press. More of them bring nobody out.
			var s := ProphecyBook.place_of(p)
			if s != null and not DeedOdds.hunters_of(s, SimClock.current_tick).is_empty():
				if DeedOdds.is_pressed(s) and not DeedOdds.beast_of(s, SimClock.current_tick).is_empty():
					raw.append([DIAL, &"monster", -1])
				raw.append([CALAMITY, &"monster_incursion", 1])
		ProphecyBook.HUNGER:
			# Not a drought on the place: a lord may answer that before anybody starves.
			raw = [[DIAL, &"harvest", -1]]
		ProphecyBook.BUILD:
			raw = for_means_to_build(ProphecyBook.place_of(p))
	var out := _tidy(raw)
	# A prophecy about one place is served by a call on that place.
	var place := ProphecyBook.place_of(p)
	if place != null:
		for lever in out:
			if lever["kind"] == CALAMITY:
				lever["place"] = place.id
	return out


## What brings a town the means to build, where stone and timber or a road that
## monsters shut are all it lacks. One that has the means waits only for its lord, and
## nothing hurries that; one too poor or too small waits for generations.
static func for_means_to_build(s: SettlementState) -> Array[Array]:
	var out: Array[Array] = []
	for want in DeedOdds.wants(s) if s != null else ([] as Array[String]):
		if want == "material":
			out.append_array([[DIAL, &"ore", 1], [DIAL, &"wood", 1], [CALAMITY, &"mineral_strike", 1],
				[CALAMITY, &"blessed_grove", 1]])
		elif want == "road" and Trade.cut_off(s.id) == Trade.MONSTERS:
			out.push_front([DIAL, &"monster", -1])
		else:
			return []
	return out


## Whether the anger of the people is what a seizure of the capital still lacks.
## The dials bring that and nothing else of it: not somebody strong enough to try,
## nor a crown weak enough to fall.
static func gates_wait_for_the_people() -> bool:
	var realm := HouseRank.dominant_realm()
	if realm == null:
		return false
	var anger := WorldStateQuery.get_value(&"org.governed.avg_unrest", realm) / Incidents.SEIZURE_UNREST
	if anger >= 1.0 or anger > Incidents.SEIZURE_LEGITIMACY / maxf(0.01, realm.legitimacy):
		return false
	var strongest := 0.0
	for kind: Organization.OrgKind in [Organization.OrgKind.GUILD, Organization.OrgKind.FACTION]:
		for org in GameState.organizations_of_kind(kind):
			if is_instance_valid(org.ideology) \
					and org.ideology.get_axis(&"militarism_pacifism") >= Incidents.SEIZURE_MILITARISM:
				strongest = maxf(strongest, org.power_score)
	return strongest / maxf(1.0, realm.power_score * Incidents.SEIZURE_STRENGTH) > anger


static func reach(p: Dictionary) -> Reach:
	if of(p).is_empty():
		return Reach.NONE
	match String(p["kind"]):
		ProphecyBook.NEW_FAITH, ProphecyBook.DECLINE:
			return Reach.EASY
		ProphecyBook.INCIDENT:
			return Reach.EASY if StringName(p["target"]) == Incidents.KIND_UPRISING else Reach.PARTLY
		ProphecyBook.BUILD:
			# There are levers only where a town lacks the means, and then it lacks
			# nothing else: a learned lord is there already.
			return Reach.EASY
	return Reach.PARTLY


## Whether nothing would come of a prophecy but for the god: as good as never, for a
## god who leaves the dials alone. A hunger comes of itself only where it is already.
static func only_by_hand(p: Dictionary) -> bool:
	if reach(p) == Reach.EASY:
		return true
	var place := ProphecyBook.place_of(p)
	return String(p["kind"]) == ProphecyBook.HUNGER and place != null and not place.is_starving()


## The lever of `levers` that is this tool, or {} if none is.
static func find(levers: Array[Dictionary], kind: String, id: StringName) -> Dictionary:
	for lever in levers:
		if lever["kind"] == kind and lever["id"] == id:
			return lever
	return {}


static func words(lever: Dictionary) -> String:
	if lever["kind"] == DIAL:
		return "%s %s" % [DIAL_NAMES[lever["id"]], "▲" if int(lever["dir"]) > 0 else "▼"]
	var def := ContentRegistry.get_disaster(lever["id"])
	var name := def.display_name if def != null else String(lever["id"])
	return "この地に%s" % name if lever.has("place") else name


## One of each tool, the most telling first; never the same dial both ways.
## Dials stand before calamities, since turning one costs nothing.
static func _tidy(raw: Array[Array]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for kind: String in [DIAL, CALAMITY]:
		var taken := 0
		for entry in raw:
			if entry[0] != kind or taken >= MOST / 2 or not find(out, kind, entry[1]).is_empty():
				continue
			out.append({"kind": kind, "id": entry[1], "dir": entry[2]})
			taken += 1
	return out


## What a dial held low or high for a generation makes of each reading of the world,
## and what a calamity does while it is felt: multiplied by the first number, then
## the second added. Rough on purpose, and only ever used to tell which way of
## turning helps whom.
## (Measured by tools/oracle_odds.gd --levers, between a young world and a grown one;
## to be measured again when what the dials do is changed.)
const PUSHED: Array[Dictionary] = [
	{"levers": [[DIAL, &"ore", 1], [CALAMITY, &"mineral_strike", 1]],
		"moves": {&"global_ore": [7.0, 300.0], &"global_wealth": [1.55, 0.0], &"world.settlements.avg_wealth": [1.55, 0.0],
			&"org.governed.avg_wealth": [1.55, 0.0], &"trade_volume": [2.4, 0.0]}},
	{"levers": [[DIAL, &"ore", -1]],
		"moves": {&"global_ore": [0.0, 0.0], &"global_wealth": [0.76, 0.0], &"world.settlements.avg_wealth": [0.76, 0.0],
			&"org.governed.avg_wealth": [0.76, 0.0], &"trade_volume": [0.55, 0.0]}},
	{"levers": [[DIAL, &"wood", 1], [CALAMITY, &"blessed_grove", 1]],
		"moves": {&"global_wood": [3.0, 300.0], &"global_wealth": [1.5, 0.0], &"world.settlements.avg_wealth": [1.5, 0.0],
			&"org.governed.avg_wealth": [1.5, 0.0], &"trade_volume": [1.9, 0.0]}},
	{"levers": [[DIAL, &"wood", -1], [CALAMITY, &"wildfire", 1]],
		"moves": {&"global_wood": [0.0, 0.0], &"global_wealth": [0.75, 0.0], &"world.settlements.avg_wealth": [0.75, 0.0],
			&"org.governed.avg_wealth": [0.75, 0.0], &"trade_volume": [0.5, 0.0]}},
	{"levers": [[DIAL, &"harvest", 1], [CALAMITY, &"bountiful_harvest", 1]],
		"moves": {&"global_harvest_modifier": [0.0, 2.0], &"world.settlements.starving_fraction": [0.0, 0.0]},
		# Plenty does nothing for a land that is fed.
		"where_lean": {&"global_population": [3.2, 0.0], &"world.settlements.avg_unrest": [0.45, 0.0]}},
	{"levers": [[DIAL, &"harvest", -1], [CALAMITY, &"drought", 1]],
		"moves": {&"global_harvest_modifier": [0.0, 0.35], &"global_population": [0.3, 0.0],
			&"global_ore": [0.65, 0.0], &"global_wood": [0.7, 0.0],
			&"global_wealth": [0.68, 0.0], &"world.settlements.avg_wealth": [0.68, 0.0], &"org.governed.avg_wealth": [0.68, 0.0],
			&"trade_volume": [0.17, 0.0], &"world.settlements.avg_unrest": [0.0, 0.6], &"world.settlements.max_unrest": [0.0, 0.75],
			&"world.settlements.starving_fraction": [0.0, 1.0]}},
	# In a grown country the threat hardly stirs, however many are sent: what they
	# do is shut the roads.
	{"levers": [[DIAL, &"monster", 1]],
		"moves": {&"global_monster_threat_level": [1.0, 0.1], &"global_wealth": [0.83, 0.0],
			&"world.settlements.avg_wealth": [0.83, 0.0], &"org.governed.avg_wealth": [0.83, 0.0], &"trade_volume": [0.02, 0.0]}},
	{"levers": [[DIAL, &"monster", -1]],
		"moves": {},
		"where_thick": {&"global_monster_threat_level": [0.0, 0.0], &"trade_volume": [1.0, 165.0]}},
	# No dial does what the memory of a calamity does.
	{"levers": [[CALAMITY, &"monster_incursion", 1], [CALAMITY, &"drought", 1]],
		"moves": {&"global_monster_threat_level": [1.0, 0.2], &"peak_disaster_magnitude": [0.0, 1.0],
			&"recent_disaster_pressure": [1.0, 1.0]}},
]
## Points of influence a dial has to be worth before it is named.
const WORTH_NAMING := 2.0


## The ways of turning the dials that would bring a body nearer the head of the
## world — by feeding it, or by starving whoever stands there — best first:
## [{levers, worth}]. A body already fed to the full gains nothing by more.
static func swings_toward(org: Organization) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ranked := PowerCalculator.ranked(-1)
	if ranked.is_empty() or ranked[0] == org:
		return out
	for push in PUSHED:
		var moves: Dictionary = push["moves"]
		if push.has("where_thick") and DeedOdds.is_pressed(null):
			moves = moves.merged(push["where_thick"])
		if push.has("where_lean") and GameState.world.global_harvest_modifier < LEAN_HARVEST:
			moves = moves.merged(push["where_lean"])
		var worth := _moved_by(org, moves) - _moved_by(ranked[0], moves)
		if worth >= WORTH_NAMING:
			out.append({"levers": push["levers"], "worth": worth})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["worth"] > b["worth"])
	return out


static func _moved_by(org: Organization, moves: Dictionary) -> float:
	var profile := ContentRegistry.get_power_profile(org.archetype_id)
	if profile == null:
		return 0.0
	var moved := 0.0
	for driver in profile.drivers:
		if not moves.has(driver.world_var_path):
			continue
		var now := WorldStateQuery.get_value(driver.world_var_path, org)
		var by: Array = moves[driver.world_var_path]
		moved += driver.evaluate(now * float(by[0]) + float(by[1])) - driver.evaluate(now)
	return moved


## What the conditions of a rule that still fall short hang from.
static func _for_rule(state: Dictionary) -> Array[Array]:
	var rule: TriggerRule = state["rule"]
	var out: Array[Array] = []
	for c in rule.conditions:
		out.append_array(_for_reading(c.world_var_path, c.op != RuleCondition.Op.LESS_THAN))
	return out


## The tools that raise (or lower) one reading of the world.
static func _for_reading(path: StringName, up: bool) -> Array[Array]:
	var way := 1 if up else -1
	match path:
		&"global_ore":
			return [[DIAL, &"ore", 1], [CALAMITY, &"mineral_strike", 1]] if up else [[DIAL, &"ore", -1]]
		&"global_wood":
			return [[DIAL, &"wood", way], [CALAMITY, &"blessed_grove" if up else &"wildfire", 1]]
		&"global_harvest_modifier":
			return [[DIAL, &"harvest", way], [CALAMITY, &"bountiful_harvest" if up else &"drought", 1]]
		&"global_monster_threat_level", &"peak_disaster_magnitude":
			if not up:
				return [[DIAL, &"monster", -1]]
			return [[DIAL, &"monster", 1], [CALAMITY, &"monster_incursion", 1]]
		&"recent_disaster_pressure":
			return [[CALAMITY, &"drought", 1], [CALAMITY, &"wildfire", 1]] if up else []
		&"world.settlements.avg_unrest", &"world.settlements.max_unrest", \
		&"world.settlements.starving_fraction":
			return [[DIAL, &"harvest", -way], [DIAL, &"monster", way]]
		&"global_population":
			return [[DIAL, &"harvest", way]]
		&"global_wealth", &"world.settlements.avg_wealth", &"org.governed.avg_wealth", &"trade_volume":
			return [[DIAL, &"ore", way], [DIAL, &"wood", way]]
		&"org.self.ideology_drift":
			# Ideals follow circumstances, so what stirs them is a change of them:
			# away from however things stand.
			return [[DIAL, &"monster", -1 if GameState.world.monsters_high() else 1]]
	return []


# -------------------------------------------------- what the rules wait for

## The kinds of revelation the world has not had yet (each faith is founded only
## once while it lives), with how near each stands: [{rule, near, short}], the
## nearest first.
static func revelations_open() -> Array[Dictionary]:
	var best := {}
	for faith in GameState.organizations_of_kind(Organization.OrgKind.RELIGION):
		for state in splits_open_to(faith):
			var rule: TriggerRule = state["rule"]
			if rule.schism_kind != &"revelation":
				continue
			if not best.has(rule.rule_id) or float(best[rule.rule_id]["near"]) < float(state["near"]):
				best[rule.rule_id] = state
	var out: Array[Dictionary] = []
	for id: StringName in best:
		out.append(best[id])
	out.sort_custom(_nearer)
	return out


## The splits a body could still undergo, read off the authored rules the way the
## rules engine applies them, with how near its conditions are to being met and
## which of them is furthest off.
static func splits_open_to(org: Organization) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for rule in ContentRegistry.rules():
		if rule.rule_type != TriggerRule.RuleType.SCHISM or rule.applies_to_kind != org.kind:
			continue
		if not rule.applies_to_archetypes.is_empty() and not rule.applies_to_archetypes.has(org.archetype_id):
			continue
		if org.member_count < rule.min_parent_members:
			continue
		if SimClock.current_tick - int(org.last_fired_tick.get(rule.rule_id, -999999)) < rule.cooldown_ticks:
			continue
		if rule.max_instances_of_archetype > 0 and rule.branch_archetype_id != &"" \
				and WorldStateQuery.get_value(StringName("count.archetype.%s" % rule.branch_archetype_id)) \
				>= float(rule.max_instances_of_archetype):
			continue
		var near := 1.0
		var short: RuleCondition = null
		for c in rule.conditions:
			var share := _share_met(c, org)
			if share < near or short == null:
				near = share
				short = c
		out.append({"rule": rule, "near": near, "short": short})
	out.sort_custom(_nearer)
	return out


static func _nearer(a: Dictionary, b: Dictionary) -> bool:
	if not is_equal_approx(a["near"], b["near"]):
		return a["near"] > b["near"]
	return String((a["rule"] as TriggerRule).rule_id) < String((b["rule"] as TriggerRule).rule_id)


## How much of a condition is met, 0 to 1.
static func _share_met(c: RuleCondition, org: Organization) -> float:
	if RuleConditionEvaluator.holds(c, org):
		return 1.0
	var value := WorldStateQuery.get_value(c.world_var_path, org)
	match c.op:
		RuleCondition.Op.GREATER_THAN:
			return clampf(value / c.threshold, 0.0, 0.99) if c.threshold > 0.0 else 0.0
		RuleCondition.Op.LESS_THAN:
			return clampf(c.threshold / value, 0.0, 0.99) if value > 0.0 else 0.0
	return 0.0
