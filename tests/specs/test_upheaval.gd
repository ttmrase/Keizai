extends Spec

## What faith is worth to everybody who is not a priest, the ruptures that need
## several unlikely things at once, and a state falling rather than being amended.

func run() -> void:
	_check_faith_is_worth_nothing_where_all_agree()
	_check_a_divided_world_takes_sides()
	_check_a_region_at_odds_with_its_lord_is_unruly()
	_check_a_faith_can_claim_the_state()
	_check_a_changed_basis_founds_a_new_state()
	_check_a_reform_keeps_the_same_state()
	_check_a_fallen_state_is_remembered_by_its_successor()
	_check_ruptures_need_everything_at_once()
	_check_what_is_said_of_a_killing_is_what_happens()
	_check_an_uprising_ends_the_regime()
	_check_a_rupture_says_what_followed()
	finish()


## A world with one faith has no religious politics: agreeing costs nothing when
## there is nothing to disagree about.
func _check_faith_is_worth_nothing_where_all_agree() -> void:
	SimTestHarness.fresh_world(6101)
	var faith := Religion.root()
	check(faith != null, "the world should open on one faith")
	for id in GameState.world.settlements:
		GameState.world.settlements[id].religion_id = faith.org_id
	Religion.refresh_all(SimClock.current_tick)

	check_near(Religion.division(), 0.0, 0.01, "one faith everywhere is no division")
	check_near(Religion.reach_of(faith), 1.0, 0.01, "and it reaches all of it")
	var houses := GameState.organizations_of_kind(Organization.OrgKind.HOUSE)
	check_gt(float(houses.size()), 1.0, "there should be families to compare")
	check_near(Religion.alignment(houses[0], houses[1]), 0.0, 0.01,
		"sharing the only faith there is says nothing about two families")
	for id in GameState.world.settlements:
		check_near(Religion.friction_in(GameState.world.settlements[id]), 0.0, 0.01,
			"and nowhere is at odds with anybody about it")


## Split the world and the same reading turns into the loudest fact about it.
func _check_a_divided_world_takes_sides() -> void:
	SimTestHarness.fresh_world(6102)
	var faiths := _two_faiths()
	if faiths.is_empty():
		return
	var a: Organization = faiths[0]
	var b: Organization = faiths[1]

	var half := true
	for id in GameState.world.settlements:
		GameState.world.settlements[id].religion_id = a.org_id if half else b.org_id
		half = not half
	Religion.refresh_all(SimClock.current_tick)
	check_gt(Religion.division(), 0.5, "a world split down the middle is divided")

	var same_a: Organization = null
	var same_b: Organization = null
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing != Organization.Standing.NOBLE:
			continue
		house.faith_id = a.org_id if same_a == null else b.org_id
		if same_a == null:
			same_a = house
		elif same_b == null:
			same_b = house
	if same_a == null or same_b == null:
		check(false, "the world should have two great families")
		return
	var third: Organization = null
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.NOBLE \
				and house.org_id != same_a.org_id and house.org_id != same_b.org_id:
			house.faith_id = a.org_id
			third = house
			break
	if third == null:
		return
	check_gt(Religion.alignment(same_a, third), 0.3,
		"two families of the same faith are on the same side of something")
	check_gt(0.0 - Religion.alignment(same_a, same_b), 0.3,
		"and two of different faiths are not")


## The link that makes a revelation cost a country something.
func _check_a_region_at_odds_with_its_lord_is_unruly() -> void:
	SimTestHarness.fresh_world(6103)
	var faiths := _two_faiths()
	if faiths.is_empty():
		return
	var held: SettlementState = null
	var lord: Organization = null
	for id in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		var house := GameState.get_organization(s.ruling_house_id)
		if house != null:
			held = s
			lord = house
			break
	if held == null or lord == null:
		check(false, "some region should have a family set over it")
		return

	# Split the world so faith is worth something, then set the region against
	# the family holding it.
	var half := true
	for id in GameState.world.settlements:
		GameState.world.settlements[id].religion_id = faiths[0].org_id if half \
			else faiths[1].org_id
		half = not half
	Religion._settle_followings(GameState.organizations_of_kind(Organization.OrgKind.RELIGION))

	lord.faith_id = held.religion_id
	check_near(Religion.friction_in(held), Religion.friction_in(held), 0.001, "read twice the same")
	var at_peace := Religion.friction_in(held)
	lord.faith_id = faiths[0].org_id if held.religion_id == faiths[1].org_id \
		else faiths[1].org_id
	var at_odds := Religion.friction_in(held)
	check_gt(at_odds - at_peace, 0.2,
		"a region set under a family of another faith is at odds with it")


## A faith most of the world holds, with a priesthood to speak for it, is a claim
## on the country and not only on the temple.
func _check_a_faith_can_claim_the_state() -> void:
	SimTestHarness.fresh_world(6104)
	var realm := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	var faiths := _two_faiths()
	if faiths.is_empty() or realm == null:
		return
	var faith: Organization = faiths[0]

	# Almost everywhere, but no priesthood: the altar has nobody to speak at it.
	for id in GameState.world.settlements:
		GameState.world.settlements[id].religion_id = faith.org_id
	Religion.refresh_all(SimClock.current_tick)
	faith.leader_person_id = &""
	realm.ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.HEREDITARY
	check(RegimeShift._altar_claim(realm).is_empty(),
		"a faith with no seat claims nothing")

	# Give it one, and the claim is there.
	for p in GameState.living_people():
		if p.current_tenure() == null:
			faith.leader_person_id = p.person_id
			break
	faith.power_score = maxf(faith.power_score, realm.power_score)
	var claim := RegimeShift._altar_claim(realm)
	check(not claim.is_empty(), "a faith holding the country has a claim on it")
	if claim.is_empty():
		return
	check_eq(claim["ground"], "信仰", "and presses it as a faith")
	check_eq(claim["basis"], PoliticalSystemAxes.LegitimacyBasis.THEOCRATIC,
		"what it wants is a country founded on the faith")

	# Except from a country already founded on it.
	realm.ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.THEOCRATIC
	check(RegimeShift._altar_claim(realm).is_empty(),
		"a theocracy is not overthrown in the name of theocracy")


## What a country rests on changing is a different country.
func _check_a_changed_basis_founds_a_new_state() -> void:
	SimTestHarness.fresh_world(6105)
	var realm := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	realm.ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.HEREDITARY
	var before := GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size()
	var ground := realm.governs_settlement_ids.size()
	check_gt(float(ground), 0.0, "the state should govern something to hand on")
	var voice := _some_faction()
	if voice == null:
		return

	_with_no_war_in_it()
	RegimeShift.force_overturn(realm, {
		"org": voice,
		"ground": "民衆",
		"hold": 1.0,
		"basis": PoliticalSystemAxes.LegitimacyBasis.ELECTED,
		"structure": PoliticalSystemAxes.DecisionStructure.ASSEMBLY,
	}, SimClock.current_tick)

	check(not realm.is_active(), "the state that rested on blood has ended")
	var heir := HouseRank.dominant_realm()
	check(heir != null and heir.org_id != realm.org_id, "and a successor stands in its place")
	if heir == null:
		return
	check_eq(GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size(),
		before, "one country, one state at a time")
	check_eq(heir.parent_org_id, realm.org_id,
		"the successor records what it was founded out of")
	check_eq(heir.ideology.legitimacy_basis, PoliticalSystemAxes.LegitimacyBasis.ELECTED,
		"and rests on something else")
	check_eq(heir.governs_settlement_ids.size(), ground,
		"a successor takes the whole country, not a piece of it")
	check(realm.governs_settlement_ids.is_empty(), "and the fallen state governs nothing")
	check(GenealogyValidator.traces_to_root(heir.org_id),
		"however far it has come, it still traces to the first state in the world")


## How a country decides changing is the same country under new arrangements.
func _check_a_reform_keeps_the_same_state() -> void:
	SimTestHarness.fresh_world(6106)
	var realm := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	realm.ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.ELECTED
	realm.ideology.decision_structure = PoliticalSystemAxes.DecisionStructure.AUTOCRATIC
	var voice := _some_faction()
	if voice == null:
		return

	_with_no_war_in_it()
	RegimeShift.force_overturn(realm, {
		"org": voice,
		"ground": "議会",
		"hold": 1.0,
		"basis": PoliticalSystemAxes.LegitimacyBasis.ELECTED,
		"structure": PoliticalSystemAxes.DecisionStructure.ASSEMBLY,
	}, SimClock.current_tick)

	check(realm.is_active(), "a chamber reorganizing itself does not end the country")
	check_eq(realm.ideology.decision_structure,
		PoliticalSystemAxes.DecisionStructure.ASSEMBLY, "it decides differently now")
	check_eq(GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size(), 1,
		"and there is still one state")


## Whoever a fallen state turned out carries it into everything it became.
func _check_a_fallen_state_is_remembered_by_its_successor() -> void:
	SimTestHarness.fresh_world(6107)
	var realm := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	realm.ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.HEREDITARY
	var monarch := GameState.get_current_leader(realm.org_id)
	check(monarch != null, "the kingdom should have a king to depose")
	if monarch == null:
		return
	var voice := _some_faction()
	if voice == null:
		return

	_with_no_war_in_it()
	RegimeShift.force_overturn(realm, {
		"org": voice,
		"ground": "民衆",
		"hold": 1.0,
		"basis": PoliticalSystemAxes.LegitimacyBasis.ELECTED,
		"structure": PoliticalSystemAxes.DecisionStructure.ASSEMBLY,
	}, SimClock.current_tick)

	check(monarch.was_deposed_from(realm.org_id), "the king was turned out of his own state")
	var heir := HouseRank.dominant_realm()
	if heir == null:
		return
	var tick := SimClock.current_tick
	var tainted := SuccessionResolver._claim_weight(monarch, heir, tick, null)
	monarch.deposed_from.clear()
	var untainted := SuccessionResolver._claim_weight(monarch, heir, tick, null)
	check(tainted < untainted * 0.5,
		"a republic founded on a king's ruin has not forgotten who the king was")


## Every rupture wants two or three unlikely things at once. Take one away and
## nothing happens, which is what makes it a rupture rather than weather.
func _check_ruptures_need_everything_at_once() -> void:
	SimTestHarness.fresh_world(6108)
	var tick := SimClock.current_tick
	# A world at peace, all of one faith, with nobody armed: none of them.
	for id in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		s.unrest = 0.0
		s.religion_id = Religion.root().org_id
	Religion.refresh_all(tick)
	GameState.world.global_unrest = 0.0

	check(not Incidents._try_uprising(tick), "a contented country does not rise")
	check(not Incidents._try_assassination(tick), "and nobody is killed in it")
	check(not Incidents._try_capital_seizure(tick), "and no gate is opened")
	check(not Incidents._try_excommunication(tick),
		"and a world of one faith has nobody to cut out of it")

	for entry in Incidents.pressures():
		check(float(entry["pressure"]) < 1.0,
			"%s should not read as ready in a world at peace" % entry["label"])
		check(not String(entry["missing"]).is_empty(),
			"%s should say what is holding it back" % entry["label"])


## What 事件 says of 暗殺 agrees with the rule: it stands ready exactly when the
## rule would fire, a grudge and an office counted, and otherwise names what the
## two houses lack.
func _check_what_is_said_of_a_killing_is_what_happens() -> void:
	SimTestHarness.fresh_world(6108)
	SimTestHarness.advance(240)
	# Whatever this country has been through so far, it is rested from.
	for kind: StringName in Incidents.KIND_LABELS:
		GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).last_fired_tick.erase(Incidents._key(kind))
	var tick := SimClock.current_tick
	var seated: Organization = null
	var unseated: Organization = null
	var nobles: Array[Organization] = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		house.house_relations = {}
		if house.standing != Organization.Standing.NOBLE:
			continue
		nobles.append(house)
		if GameState.offices_of_house(house.org_id).is_empty():
			unseated = house
		else:
			seated = house
	check(seated != null and nobles.size() > 1, "there are houses with an office and without")
	var hater := nobles[0] if nobles[0] != seated else nobles[1]
	GameState.world.grudges = []
	Grudges._version += 1
	GameState.world.global_unrest = 0.6

	# The worst enmity there is, of somebody who has done them no wrong.
	hater.house_relations[seated.org_id] = -1.0
	var said := _said_of_a_killing()
	check(String(said["missing"]).contains(hater.short_name()) and String(said["missing"]).contains("恨みはない"),
		"dislike is not enough: %s" % said["state"])
	check(float(said["ready"]) <= Incidents.LACKING, "nor reads as nearly so")
	check(not Incidents._try_assassination(tick), "and nobody dies of it")

	if unseated != null:
		var other := seated if unseated == hater else hater
		other.house_relations[unseated.org_id] = -0.95
		_wrong(other, unseated, tick)
		var land := unseated.held_settlement_ids
		unseated.held_settlement_ids = [] as Array[StringName]
		said = _said_of_a_killing()
		check(float(said["ready"]) <= Incidents.LACKING,
			"a house with neither office nor land has nobody worth it: %s" % said["state"])
		check(String(said["missing"]).contains("座も所領も持たない"), "and that is what is said, not that nobody hates it")
		check(not Incidents._try_assassination(tick), "and is left alone")
		unseated.held_settlement_ids = land
		other.house_relations.erase(unseated.org_id)
		GameState.world.grudges = []

	# Something unforgiven, and next to no enmity over it.
	hater.house_relations[seated.org_id] = 0.4
	_wrong(hater, seated, tick)
	said = _said_of_a_killing()
	check(String(said["missing"]).contains("刃を向けるほどではない"), "nor is a wrong alone: %s" % said["state"])
	check(not Incidents._try_assassination(tick), "and nobody dies of that")
	# It is seen coming, in a country with nothing else the matter with it.
	GameState.world.global_unrest = 0.0
	var before := -1.0
	for step in 40:
		hater.house_relations[seated.org_id] = 0.4 - step * 0.01
		said = _said_of_a_killing()
		check(float(said["ready"]) >= before, "the deeper the feud, the higher it reads")
		before = float(said["ready"])
	check(before >= 0.9 and before < 1.0, "and at the last step short of blood it says so: %s" % said["state"])
	check(not Incidents._try_assassination(tick), "though nobody is dead yet")
	hater.house_relations[seated.org_id] = -0.01
	check_eq(_said_of_a_killing()["ready"], 1.0, "one more and it is ready, calm or not")
	# And just deep enough, where it takes the country as well.
	hater.house_relations[seated.org_id] = 0.05
	GameState.world.global_unrest = 0.1
	said = _said_of_a_killing()
	check(String(said["missing"]).contains("静かな世でも起きる"), "it names the other way there: %s" % said["state"])
	check(String(said["missing"]).contains("世が静かすぎる"), "in a calm country it waits on the country: %s" % said["state"])
	GameState.world.global_unrest = 0.6
	said = _said_of_a_killing()
	check(said["missing"] == "" and float(said["ready"]) >= 1.0, "then it is ready: %s" % said["state"])
	check(Incidents._try_assassination(tick), "and it happens")
	# Afterwards: years while there are years, and never a year too many.
	said = _said_of_a_killing()
	check(String(said["barred"]).contains("年は起きない"), "it will not come again soon")
	var ledger := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	for past: int in [Incidents.KIND_COOLDOWN - 230, Incidents.KIND_COOLDOWN - 90, 60]:
		ledger.last_fired_tick[Incidents._key(Incidents.KIND_ASSASSINATION)] = tick - past
		var open := Incidents.open_again(Incidents.KIND_ASSASSINATION)
		check(open - tick + past <= Incidents.KIND_COOLDOWN
			and open - tick + past > Incidents.KIND_COOLDOWN - Incidents.KIND_COOLDOWN_SPREAD,
			"the rest after one is a long lifetime, more or less")
		check(not Incidents._kind_ready(Incidents.KIND_ASSASSINATION, open - 1)
			and Incidents._kind_ready(Incidents.KIND_ASSASSINATION, open), "and ends when it is said to")
		for left: int in [1, 4, 5, 9]:
			SimClock.current_tick = open - left
			said = _said_of_a_killing()
			check(String(said["barred"]).contains("まもなく") if left <= 4
				else String(said["barred"]).contains("あと%d年" % (left / 4)), "%d seasons left: %s" % [left, said["barred"]])
	SimClock.current_tick = tick


func _wrong(holder: Organization, target: Organization, tick: int) -> void:
	var wrong := HistoryEvent.new()
	wrong.tick = tick
	Grudges._add(holder.org_id, target.org_id, &"", &"", 1.0, wrong, "succession", "")


func _said_of_a_killing() -> Dictionary:
	for entry: Dictionary in Incidents.pressures():
		if entry["kind"] == Incidents.KIND_ASSASSINATION:
			return entry
	return {}


## And when everything is true at once, the country ends.
func _check_an_uprising_ends_the_regime() -> void:
	SimTestHarness.fresh_world(6109)
	var realm := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	realm.ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.HEREDITARY
	var tick := SimClock.current_tick
	for id in GameState.world.settlements:
		GameState.world.settlements[id].unrest = 1.0
	GameState.world.global_unrest = 1.0
	SocialTies.refresh_all(tick)

	check(Incidents._try_uprising(tick), "a country entirely in revolt rises")
	var incidents := 0
	for e in HistoryLog.buffer:
		if e.event_type == HistoryEvent.EventType.INCIDENT:
			incidents += 1
			check(e.is_lineage_critical, "a rupture is never compacted away")
			check_eq(String(e.payload.get("incident_kind", "")), String(Incidents.KIND_UPRISING),
				"and says which rupture it was")
	check_eq(incidents, 1, "one rupture, recorded once")

	# It happened, so it does not happen again next season.
	check(not Incidents._try_uprising(tick + 1), "and not again the following year")
	check(not realm.is_active(), "the regime it rose against is gone")


# ------------------------------------------------------------------- helpers

## These are about a state that falls whole. One that would sooner divide is
## test_war's business; a country that has only just finished a war does not.
func _with_no_war_in_it() -> void:
	CivilWar._note_war_end(SimClock.current_tick)


## Two faiths in a world that opens with one. The second is branched off the
## first the way the world would branch it.
func _two_faiths() -> Array[Organization]:
	var root := Religion.root()
	if root == null:
		check(false, "the world should open on a faith")
		return []
	var rule := TriggerRule.new()
	rule.rule_id = &"test_faith"
	rule.rule_type = TriggerRule.RuleType.SCHISM
	rule.schism_kind = &"revelation"
	rule.applies_to_kind = Organization.OrgKind.RELIGION
	rule.inherited_member_fraction = Vector2(0.2, 0.3)
	rule.branch_leadership_title = "祭主"
	var branch := SchismResolver.create_branch(root, rule, SimClock.current_tick)
	if branch == null:
		check(false, "the world should have room for a second faith")
		return []
	return [root, branch]


func _some_faction() -> Organization:
	var factions := GameState.organizations_of_kind(Organization.OrgKind.FACTION)
	if factions.is_empty():
		check(false, "the world should have a body of opinion")
		return null
	return factions[0]


## The headline is written before the overturn, and has to agree with it: a state
## that keeps most of the country has not changed hands without a drop of blood.
func _check_a_rupture_says_what_followed() -> void:
	for uprising: bool in [false, true]:
		for divided: bool in [false, true]:
			SimTestHarness.fresh_world(6120)
			SimTestHarness.advance(200)
			var tick := SimClock.current_tick
			var realm := HouseRank.dominant_realm()
			realm.ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.HEREDITARY
			for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
				house.house_relations = {}
			# Two towns past bearing it are enough to make a side; the rest stand by a
			# crown they still believe in, or by nobody.
			var towns: Array = GameState.world.settlements.values()
			realm.legitimacy = 1.0 if divided and uprising else 0.5
			for s: SettlementState in towns:
				s.unrest = 0.65
			if not divided:
				_with_no_war_in_it()
			elif not CivilWar.wars().is_empty() or not CivilWar._may_start_war(realm, tick):
				check(false, "the country should be free to divide")
				continue
			var army: Organization = GameState.organizations_of_kind(Organization.OrgKind.GUILD)[0]
			army.power_score = 1000.0
			army.ideology.set_axis(&"militarism_pacifism", 1.0)
			var from := HistoryLog.buffer.size()
			check(Incidents._try_uprising(tick) if uprising else Incidents._try_capital_seizure(tick), "it happens")
			var said := ""
			var split := false
			for i in range(from, HistoryLog.buffer.size()):
				var e: HistoryEvent = HistoryLog.buffer[i]
				if e.event_type == HistoryEvent.EventType.INCIDENT:
					said = e.description
				split = split or e.event_type == HistoryEvent.EventType.CONFLICT_DECLARED
			check_eq(split, divided, "the country divides or falls whole as set up (uprising %s)" % uprising)
			check_eq(said.contains("誰も血を流さずに") or said.contains("どこにも届かない"), not split, said)
			check_eq(said.contains("従いはしなかった") or said.contains("国は二つに裂けた"), split, said)
	# Nobody to speak for the crowd: the state it rose against is still there, and said to be.
	var realm := HouseRank.dominant_realm()
	check(ChronicleText.risen(realm, "東", false, false).contains("なお立っている"), "a rising with no voice ends nothing")
