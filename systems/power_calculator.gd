class_name PowerCalculator
extends RefCounted

## Scores every organization's influence from world conditions.
##
## Nothing here knows what a monster hunter or a merchant is. Each archetype's
## PowerProfile names the world variables that feed it and how heavily, so a new
## kind of institution is a new .tres file — the reason "monsters are common, so
## the hunters gain power" is one instance of a general rule rather than a
## special case.
##
## The per-driver contributions are kept on the organization so the dashboard can
## show *why* someone is powerful, and they sum exactly to the pre-clamp score.

const BASE_KEY := &"base"
const MEMBERSHIP_KEY := &"membership"
const LEADERSHIP_KEY := &"leadership"
const PEDIGREE_KEY := &"pedigree"
const CHARACTER_KEY := &"character"
const REALM_SUPPORT_KEY := &"realm_support"
const WAR_KEY := &"war_fortune"
## Points of power a body's whole fortune in war is worth.
const WAR_FORTUNE_POINTS := 40.0

## What each trait is worth to the organization a person leads. Two guilds with
## identical world conditions would otherwise always score identically; who is
## actually in charge is the thing that legitimately differs between them.
const TRAIT_VALUE := {
	&"ambitious": 4.0,
	&"just": 5.0,
	&"scholarly": 3.5,
	&"martial": 3.0,
	&"pious": 2.5,
	&"cautious": 2.0,
	&"greedy": -2.0,
}


## Everybody at once, or with `due_only` those whose season it is (see Phase).
static func recalculate_all(tick: int, due_only := false) -> void:
	var total_suppression := 0.0
	var turn := Phase.houses(tick, due_only)
	for house in turn:
		var profile := ContentRegistry.get_power_profile(house.archetype_id)
		if profile != null:
			calculate(house, profile)
	var bodies := GameState.active_bodies()
	for org in bodies:
		var profile := ContentRegistry.get_power_profile(org.archetype_id)
		if profile == null:
			continue
		# Whoever has only just come to be is weighed at once, and again in its turn:
		# a faith nobody has yet heard of would find nobody to believe it.
		if Phase.is_due(org, tick, due_only) or org.founding_tick >= tick - 1:
			calculate(org, profile)
		total_suppression += org.power_score * profile.monster_suppression_factor
	# Whoever hunts monsters holds them down — which then erodes the very threat
	# that made them powerful. That negative feedback is intentional.
	GameState.world.monster_suppression = total_suppression
	_settle_membership(turn, bodies, tick, due_only)


## Membership follows influence: organizations people have reason to join grow,
## irrelevant ones wither, and one that withers past saving dies out. Its record
## stays in the lineage tree — a dead branch is still part of the history.
static func _settle_membership(houses: Array[Organization], bodies: Array[Organization], tick: int,
		due_only: bool) -> void:
	# A house is not a share of the population — it is a family, and its size is
	# however many of it are currently alive. That is also what makes a house able
	# to die out, which a share-based figure never could.
	for house in houses:
		house.member_count = GameState.house_members(house.org_id).size()

	var population: float = GameState.world.global_population
	var power_by_kind := {}
	for org in bodies:
		power_by_kind[org.kind] = float(power_by_kind.get(org.kind, 0.0)) + maxf(1.0, org.power_score)

	for org in bodies:
		if not Phase.is_due(org, tick, due_only):
			continue
		# A faith's following is how much of the world holds it, which Religion has
		# already counted. Nothing here should overwrite that with a share of a
		# membership roll it does not have.
		if org.kind != Organization.OrgKind.RELIGION:
			var share: float = maxf(1.0, org.power_score) / maxf(1.0, float(power_by_kind[org.kind]))
			var target: float = population * float(SimConfig.MEMBERSHIP_SHARE.get(org.kind, 0.05)) * share
			var step: float = maxf(1.0, target * SimConfig.MEMBERSHIP_ADJUST_FRACTION)
			org.member_count = int(move_toward(float(org.member_count), target, step))

		# A state at war is ended by the war, not by its rolls.
		if not org.is_root() \
				and org.member_count < SimConfig.ORG_DISSOLVE_MEMBERS \
				and not CivilWar.is_at_war(org.org_id):
			_dissolve(org, tick)
	if not due_only:
		end_the_empty(tick)


## A house ends when the last of its people dies or leaves, in that season — even the first
## house in the world, which is why this is the one dissolution a root is not
## spared. Its record stays in the lineage tree; it simply has no more members.
static func end_the_empty(tick: int) -> void:
	for id in GameState.take_thinned():
		var house := GameState.get_organization(id)
		if house != null and house.is_active() and not GameState.has_living_members(id):
			house.member_count = 0
			_dissolve(house, tick)


static func _dissolve(org: Organization, tick: int) -> void:
	var facts := ChronicleText.house_end_facts(org, tick)
	HistoryLog.emit_event(
		HistoryEvent.EventType.DISSOLVED,
		tick,
		ChronicleText.dissolution(org, facts, tick),
		facts,
		org.org_id,
		org.leader_person_id,
		org.origin_event_id)


static func calculate(org: Organization, profile: PowerProfile) -> float:
	var drivers: Dictionary[StringName, float] = {}
	var score := profile.base_score
	drivers[BASE_KEY] = profile.base_score

	for driver in profile.drivers:
		var raw := WorldStateQuery.get_value(driver.world_var_path, org)
		var contribution := driver.evaluate(raw)
		drivers[driver.world_var_path] = contribution
		score += contribution

	if profile.membership_weight > 0.0:
		var member_term: float = profile.membership_weight \
			* clampf(float(org.member_count) / 500.0, 0.0, 1.0) * 40.0
		drivers[MEMBERSHIP_KEY] = member_term
		score += member_term

	var leader_term := _leadership_bonus(org)
	if leader_term != 0.0:
		drivers[LEADERSHIP_KEY] = leader_term
		score += leader_term

	var pedigree_term := _pedigree_bonus(org, profile)
	if pedigree_term != 0.0:
		drivers[PEDIGREE_KEY] = pedigree_term
		score += pedigree_term

	if org.kind == Organization.OrgKind.HOUSE:
		var character_term := HouseCharacter.power_bonus(org)
		if character_term != 0.0:
			drivers[CHARACTER_KEY] = character_term
			score += character_term
	elif org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
		# A crown standing on houses of courtiers is a different proposition from
		# the same crown standing on houses that would rather it left.
		var support_term := HouseCharacter.realm_support(org) * 22.0
		if support_term != 0.0:
			drivers[REALM_SUPPORT_KEY] = support_term
			score += support_term

	# The side it backed in the last war, won or lost.
	if not is_zero_approx(org.fortune):
		var war_term := org.fortune * WAR_FORTUNE_POINTS
		drivers[WAR_KEY] = war_term
		score += war_term

	org.power_drivers = drivers
	org.power_score = clampf(score, 0.0, profile.max_score)
	return org.power_score


## What the current leader is worth. An experienced holder of the seat counts for
## more than someone who took it last season.
static func _leadership_bonus(org: Organization) -> float:
	var leader := GameState.get_current_leader(org.org_id)
	if leader == null:
		return -3.0     # a vacant seat is a weakness in itself
	var bonus := 0.0
	for tag in leader.personality_tags:
		bonus += float(TRAIT_VALUE.get(tag, 0.0))
	var tenure := leader.current_tenure()
	if tenure != null:
		var years: float = float(SimClock.current_tick - tenure.start_tick) / SimConfig.TICKS_PER_YEAR
		bonus += clampf(years / 25.0, 0.0, 1.0) * 4.0
	return bonus


## What the family behind this body is worth to it. A trading house or a temple
## gains from a well-born officer and says so; a hunters' lodge gains nothing
## from one. And under a republic almost nobody gains much, however grand the
## name — which is the whole point of 家格 being weighted rather than absolute.
static func _pedigree_bonus(org: Organization, profile: PowerProfile) -> float:
	if profile.rank_sensitivity <= 0.0:
		return 0.0
	var standing := 0.0
	if org.kind == Organization.OrgKind.HOUSE:
		standing = HouseRank.precedence(org)
	elif org.patron_house_id != &"":
		standing = HouseRank.precedence(GameState.get_organization(org.patron_house_id))
	else:
		standing = HouseRank.precedence_of_person(GameState.get_current_leader(org.org_id))
	if standing <= 0.0:
		return 0.0
	var regard := HouseRank.regard_in_realm(HouseRank.dominant_realm())
	return profile.rank_sensitivity * regard * standing * 2.0


## Ranked snapshot for the dashboard.
static func ranked(kind_filter: int = -1) -> Array[Organization]:
	var out: Array[Organization] = []
	for org in GameState.active_organizations():
		if kind_filter >= 0 and org.kind != kind_filter:
			continue
		out.append(org)
	out.sort_custom(func(a, b): return a.power_score > b.power_score)
	return out


## The single strongest contributor to an organization's score, for compact UI.
static func top_driver(org: Organization) -> StringName:
	var best := &""
	var best_value := -INF
	for key in org.power_drivers:
		if key == BASE_KEY:
			continue
		if org.power_drivers[key] > best_value:
			best_value = org.power_drivers[key]
			best = key
	return best
