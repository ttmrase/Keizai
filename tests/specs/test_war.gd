extends Spec

## 戦争: a country that splits instead of falling, the war that follows, and
## what its ending does to everyone in it.

const SLOT := 7


func run() -> void:
	_check_no_split_without_friends()
	_check_forced_wars()
	_check_mid_war_round_trip()
	_check_determinism()
	_check_how_the_country_stood()
	_check_first_war_is_no_renewal()
	_check_nobody_commands_both_sides()
	_check_long_run()
	finish()


# ------------------------------------------------------------------ helpers

## Every region belongs to exactly one living state, and that state lists it.
func _check_regions(context: String) -> void:
	var listed := {}
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		for id in polity.governs_settlement_ids:
			listed[id] = int(listed.get(id, 0)) + 1
	for id in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		var holder := GameState.get_organization(s.controlling_org_id)
		check(holder != null and holder.is_active()
			and holder.kind == Organization.OrgKind.POLITICAL_SYSTEM,
			"%s: %s should answer to a living state" % [context, s.display_name])
		check_eq(int(listed.get(id, 0)), 1,
			"%s: %s should be listed by exactly one state" % [context, s.display_name])
		if holder != null:
			check(holder.governs_settlement_ids.has(id),
				"%s: the state %s answers to should list it" % [context, s.display_name])


func _check_one_root(context: String) -> void:
	var roots := 0
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
		if polity.is_root():
			roots += 1
		check(GenealogyValidator.traces_to_root(polity.org_id),
			"%s: %s should trace to the first state" % [context, polity.display_name])
	check_eq(roots, 1, "%s: states have one root" % context)


## Starts a war in a fresh world by dividing its state down the middle.
func _start_war(world_seed: int) -> WarState:
	# Long enough for its bodies to have a standing, and short of the first war most
	# worlds come to by themselves; one that has divided already gives way to another.
	for other in 8:
		SimTestHarness.fresh_world(world_seed + other * 1000)
		SimTestHarness.advance(100)
		if GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size() == 1:
			break
	check_eq(GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size(), 1,
		"seed %d: one state to divide" % world_seed)
	var polity := HouseRank.dominant_realm()
	var claimant_org: Organization = null
	for faction in GameState.organizations_of_kind(Organization.OrgKind.FACTION):
		if claimant_org == null or faction.power_score > claimant_org.power_score:
			claimant_org = faction
	var ids := polity.governs_settlement_ids.duplicate()
	var loyal: Array = []
	var rebel: Array = []
	for i in ids.size():
		(loyal if i < ids.size() / 2 else rebel).append(ids[i])
	var axis := {}
	for a in PoliticalSystemAxes.AXIS_NAMES:
		axis[String(a)] = claimant_org.ideology.get_axis(a)
	CivilWar.split_country(polity, {"org": claimant_org, "ground": "議会"},
		{"loyal": loyal, "rebel": rebel, "share": 0.5, "forced": false},
		PoliticalSystemAxes.LegitimacyBasis.ELECTED,
		PoliticalSystemAxes.DecisionStructure.ASSEMBLY, {}, SimClock.current_tick)
	return CivilWar.wars()[0] if not CivilWar.wars().is_empty() else null


func _resolution_of(war_id: StringName) -> HistoryEvent:
	for e in HistoryLog.backbone:
		if e.event_type == HistoryEvent.EventType.CONFLICT_RESOLVED \
				and StringName(e.payload.get("war_id", "")) == war_id:
			return e
	return null


# ------------------------------------------------------------------- checks

## A regime with nobody left behind it falls whole, exactly as before.
func _check_no_split_without_friends() -> void:
	SimTestHarness.fresh_world(6101)
	SimTestHarness.advance(100)
	var polity := HouseRank.dominant_realm()
	polity.legitimacy = 0.0
	for id in GameState.world.settlements:
		GameState.world.settlements[id].unrest = 1.0
	var voice := SocialTies.largest_bloc(polity)
	check(voice != null, "a bloc to speak for the street")
	if voice == null:
		return
	var claimant := {"org": voice, "ground": "民衆", "hold": 1.0,
		"basis": PoliticalSystemAxes.LegitimacyBasis.ELECTED,
		"structure": PoliticalSystemAxes.DecisionStructure.ASSEMBLY}
	var plan := CivilWar.plan_split(polity, claimant, SimClock.current_tick)
	check(not bool(plan.get("splits", true)),
		"a country all of whose regions are burning does not split (share %.2f)" % float(plan.get("share", 0.0)))
	var before := GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size()
	RegimeShift.force_overturn(polity, claimant, SimClock.current_tick)
	check(CivilWar.wars().is_empty(), "and no war follows")
	check_eq(GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size(), before,
		"the country falls whole: still one state")
	check(not polity.is_active() or polity.ideology.legitimacy_basis
		== PoliticalSystemAxes.LegitimacyBasis.ELECTED,
		"and the old regime is replaced as it always was")
	_check_regions("after a whole fall")


## Wars started on purpose in several worlds: they always end, the map always
## adds up, and the ending moves land, rank and seats.
func _check_forced_wars() -> void:
	var outcomes := {}
	for world_seed in [6201, 6202, 6203, 6204, 6205]:
		var war := _start_war(world_seed)
		check(war != null, "seed %d: the split should start a war" % world_seed)
		if war == null:
			continue
		var war_id := war.war_id
		_check_regions("seed %d at the split" % world_seed)
		_check_one_root("seed %d at the split" % world_seed)
		check_eq(GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size(), 2,
			"seed %d: two states stand where one stood" % world_seed)

		var honour_before := {}
		for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
			honour_before[house.org_id] = house.honour
		var land_before := {}
		for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
			land_before[house.org_id] = house.held_settlement_ids.size()

		var guard := 0
		while not CivilWar.wars().is_empty() and guard < (CivilWar.MAX_YEARS + 3) * 4:
			# As each house stood the season the war ended: a crown gives and takes
			# honours while a war runs, and that is not the ending's doing.
			for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
				honour_before[house.org_id] = house.honour
			SimTestHarness.advance(1)
			guard += 1
			_check_regions("seed %d during the war" % world_seed)
		check(CivilWar.wars().is_empty(), "seed %d: the war must end" % world_seed)
		var ending := _resolution_of(war_id)
		check(ending != null, "seed %d: the ending is in the permanent record" % world_seed)
		if ending == null:
			continue
		var years := int(ending.payload.get("years", -1))
		check(years >= CivilWar.MIN_YEARS or int(ending.payload.get("battles", 0)) > 0
			or String(ending.payload.get("outcome", "")) != "peace",
			"seed %d: a peace takes at least the minimum years" % world_seed)
		check(years <= CivilWar.MAX_YEARS + 1, "seed %d: no war outlasts the limit" % world_seed)
		var outcome := String(ending.payload.get("outcome", ""))
		outcomes[outcome] = int(outcomes.get(outcome, 0)) + 1
		_check_one_root("seed %d after the war" % world_seed)
		_check_regions("seed %d after the war" % world_seed)

		if outcome == "peace":
			check_eq(GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size(), 2,
				"seed %d: a peace leaves two states" % world_seed)
			continue
		check_eq(GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size(), 1,
			"seed %d: a victory leaves one state" % world_seed)
		var loser := GameState.get_organization(StringName(ending.payload.get("loser", "")))
		check(loser != null and not loser.is_active(), "seed %d: the losing state ends" % world_seed)
		var attainted: Array = ending.payload.get("attainted", [])
		check(not attainted.is_empty(), "seed %d: somebody answers for the losing cause" % world_seed)
		for raw_id in attainted:
			var house := GameState.get_organization(StringName(raw_id))
			if house == null or not house.is_active():
				continue
			check(house.honour < float(honour_before.get(house.org_id, 0.0)),
				"seed %d: %s, attainted, stands lower" % [world_seed, house.display_name])
			# Read off the record of the ending, not the map a few seasons on: a
			# family stripped of everything can inherit somebody else's seat by
			# blood before the test next looks, and that is a later story.
			var stripped := 0
			for ev in HistoryLog.backbone:
				if ev.tick == ending.tick and bool(ev.payload.get("estate", false)) \
						and StringName(ev.payload.get("from_house_id", "")) == house.org_id:
					stripped += 1
			check(house.held_settlement_ids.size() == 0 or stripped > 0
				or house.held_settlement_ids.size() < int(land_before.get(house.org_id, 0)),
				"seed %d: %s, attainted, has lost its land" % [world_seed, house.display_name])
		for raw_id in ending.payload.get("rewarded", []):
			var house := GameState.get_organization(StringName(raw_id))
			if house != null:
				check(house.honour > float(honour_before.get(house.org_id, 0.0)) - 0.05,
					"seed %d: %s, rewarded, stands higher" % [world_seed, house.display_name])
		# The bodies that backed the losers carry it into their power and seats.
		PowerCalculator.recalculate_all(SimClock.current_tick)
		var marked := 0
		for kind in [Organization.OrgKind.GUILD, Organization.OrgKind.FACTION]:
			for org in GameState.organizations_of_kind(kind):
				if org.power_drivers.has(PowerCalculator.WAR_KEY):
					marked += 1
		check_gt(float(marked), 0.0, "seed %d: the war leaves its mark on the guilds and factions" % world_seed)
	print("    forced wars ended: %s" % [outcomes])


func _check_mid_war_round_trip() -> void:
	var war := _start_war(6301)
	check(war != null, "a war to save in the middle of")
	if war == null:
		return
	SimTestHarness.advance(12)
	if CivilWar.wars().is_empty():
		return
	var before := GameState.to_dict()
	var wars_before: Array = before["world"]["wars"]
	check(SaveManager.save_game(SLOT), "saving mid-war")
	WorldGenerator.generate(1)
	check(SaveManager.load_game(SLOT), "loading mid-war")
	var after := GameState.to_dict()
	var wars_after: Array = after["world"]["wars"]
	check_eq(wars_after.size(), wars_before.size(), "the war survives a save")
	if wars_after.size() == wars_before.size() and not wars_after.is_empty():
		var a: Dictionary = wars_before[0]
		var b: Dictionary = wars_after[0]
		for key in ["war_id", "side_a", "side_b", "start_tick", "cause", "house_a", "house_b"]:
			check_eq(b[key], a[key], "war.%s survives a save" % key)
		for key in ["front", "exhaustion_a", "exhaustion_b"]:
			check_near(float(b[key]), float(a[key]), 0.0001, "war.%s survives a save" % key)
		check_eq((b["battles"] as Array).size(), (a["battles"] as Array).size(), "battles survive a save")
	# And it goes on to the same end either way.
	var guard := 0
	while not CivilWar.wars().is_empty() and guard < 200:
		SimTestHarness.advance(4)
		guard += 4
	check(CivilWar.wars().is_empty(), "a loaded war still ends")
	SaveManager.delete_save(SLOT)


func _check_determinism() -> void:
	var endings: Array[String] = []
	for attempt in 2:
		var war := _start_war(6401)
		if war == null:
			endings.append("none")
			continue
		var war_id := war.war_id
		var guard := 0
		while not CivilWar.wars().is_empty() and guard < 200:
			SimTestHarness.advance(4)
			guard += 4
		var ending := _resolution_of(war_id)
		endings.append("%d|%s" % [ending.tick, ending.description] if ending != null else "open")
	check_eq(endings[1], endings[0], "the same world fights the same war to the same end")


## A region of a state walks out of it, without a war, and is a state itself.
func _secede(parent: Organization) -> Organization:
	var child := Organization.new()
	child.org_id = GameState.mint_org_id()
	child.kind = Organization.OrgKind.POLITICAL_SYSTEM
	child.archetype_id = parent.archetype_id
	child.parent_org_id = parent.org_id
	child.founding_tick = SimClock.current_tick
	child.ideology = parent.ideology.clone()
	child.ideology_baseline = child.ideology.clone()
	child.leadership_title = parent.leadership_title
	child.display_name = "離れ国"
	child.governs_settlement_ids = [parent.governs_settlement_ids.back()] as Array[StringName]
	HistoryLog.emit_event(HistoryEvent.EventType.SCHISM, SimClock.current_tick, "離れ国が分かれた。",
		{"organization": child.to_dict(), "schism_kind": "secession",
			"seceded_settlements": Organization._names_to_strings(child.governs_settlement_ids)},
		child.org_id, &"", parent.origin_event_id)
	return GameState.get_organization(child.org_id)


func _voice() -> EraTale.Voice:
	var v := EraTale._voice(0, EraBook._nothing_noted(), false)
	v.now = SimClock.current_tick
	v.at = SimClock.current_tick
	return v


## Two sides are the whole country only where no third state stands.
func _check_how_the_country_stood() -> void:
	for third in [false, true]:
		for end: String in ["a", "b", "", "renewal"]:
			var war := _start_war(6201)
			if war == null:
				continue
			var a := GameState.get_organization(war.side_a)
			var b := GameState.get_organization(war.side_b)
			var context := "ending '%s' with%s a third state" % [end, "" if third else "out"]
			if third:
				var c := _secede(a)
				var v := _voice()
				v.index = 1
				v.from = SimClock.current_tick + 1
				var scene := EraTale._say_scene(v)
				check(scene.contains("戦を続け") and not scene.contains("分かれて戦った"),
					"a chapter opens with who is fighting and who is not: %s" % scene)
				check(scene.find(c.display_name) > scene.find("戦を続け"), "the third apart: %s" % scene)
			if end == "renewal":
				war.cause = "renewal"
			CivilWar._conclude(war, "a" if end == "renewal" else end, SimClock.current_tick)
			var ending := _resolution_of(war.war_id)
			var told := EraTale._war_ends(_voice(), ending)
			for said: String in [ending.description, told, "、".join(ending.payload["aftermath"])]:
				for claim: String in ["国を取り戻した", "国を手にした", "ふたたび一つに", "国は二つのまま", "国は%sと" % a.formal_name()]:
					check(not third or not said.contains(claim), "%s: %s" % [context, said])
			if not third:
				var claim: String = {"a": "国を取り戻した", "b": "国を手にした", "": "国は二つのまま",
					"renewal": "ふたたび一つに"}[end]
				check(ending.description.contains(claim) and told.contains(claim), "%s: %s" % [context, told])
			if end == "renewal":
				check_eq(ending.payload["outcome"], "annexation" if third else "reunification", context)
			check_eq((a if end == "b" else b).is_active(), end == "", "%s: whether the beaten side stands" % context)


## 「ふたたび」 is for two that have fought: a state that walked out in peace has not
## fought the one it left, whatever wars that one had before.
func _check_first_war_is_no_renewal() -> void:
	var war := _start_war(6202)
	if war == null:
		return
	var a := GameState.get_organization(war.side_a)
	var b := GameState.get_organization(war.side_b)
	CivilWar._conclude(war, "", SimClock.current_tick)
	SimTestHarness.advance(4)
	var c := _secede(b)
	SimTestHarness.advance(4)
	var renewals: Array[Array] = []
	for pair: Array in [[b, c, true], [a, b, false], [a, b, false]]:
		CivilWar._declare_renewal(pair[0], pair[1], SimClock.current_tick)
		var declared := HistoryLog.find_event(CivilWar.wars().back().war_id)
		var first: bool = pair[2]
		check_eq(Timeline.is_first_war(declared), first, "whether these two have fought before")
		check_eq(EventNames.of_event(declared).contains("次"), not first, "and what the war is called")
		var told := EraTale._war(_voice(), declared)
		for said: String in [declared.description, told, EraTale.brief(declared)]:
			check_eq(said.contains("休戦"), not first, "a truce ends only where there was one: %s" % said)
		check_eq(NewsFeed.classify(declared)["label"], "開戦" if first else "再戦", "and the news says the same")
		renewals.append([declared, first])
		CivilWar._conclude(CivilWar.wars().back(), "", SimClock.current_tick)
	# And what led to each is asked once all are on the record: the war before it
	# between the same two, not their forebears' and not one fought since.
	var last := war.war_id
	for renewal: Array in renewals:
		var declared: HistoryEvent = renewal[0]
		var first: bool = renewal[1]
		var led := CauseThread.of(declared)
		var ends := led.filter(func(l: Dictionary) -> bool: return l["why"] == "先の戦の結末").map(
			func(l: Dictionary) -> String: return String((l["event"] as HistoryEvent).payload["war_id"]))
		check_eq(led.any(func(l: Dictionary) -> bool: return l["why"] == "この戦の始まり"), not first,
			"a first war comes of no war before it")
		check(ends.is_empty() if first else ends.has(String(last)), "the last war of the two led to this one: %s" % [ends])
		if not first:
			last = declared.event_id


## The general of one side comes to the other side's throne: he puts the command
## down, and neither he nor his family is among the beaten when his side wins.
func _check_nobody_commands_both_sides() -> void:
	var crossed := 0
	for world_seed in [6201, 6203, 6204]:
		var war := _start_war(world_seed)
		if war == null:
			continue
		var a := GameState.get_organization(war.side_a)
		var b := GameState.get_organization(war.side_b)
		var held: Dictionary = a.offices.get("general", {})
		if held.is_empty():
			continue
		crossed += 1
		var general := GameState.get_person(StringName(held["person"]))
		var house := GameState.get_organization(general.house_org_id)
		var blemishes := house.blemishes.size()
		HistoryLog.emit_event(HistoryEvent.EventType.SUCCESSION, SimClock.current_tick, "敵方の座を継いだ。",
			{"title": b.leadership_title, "previous_leader_id": String(b.leader_person_id)}, b.org_id, general.person_id)
		CivilWar.step(SimClock.current_tick)
		check(StringName(a.offices.get("general", {}).get("person", "")) != general.person_id,
			"seed %d: nobody commands the armies of one side from the throne of the other" % world_seed)
		var record: Dictionary = general.office_history.back()
		check_eq(record.get("why", ""), "other_side", "it is in the record why")
		if not CivilWar.wars().has(war):
			continue
		CivilWar._conclude(war, "b", SimClock.current_tick)
		var ending := _resolution_of(war.war_id)
		check_eq(ending.payload["winner_ruler_id"], String(general.person_id), "he won it")
		for list: String in ["attainted", "reduced"]:
			check(not (ending.payload[list] as Array).has(String(house.org_id)),
				"seed %d: the winner's own house is not %s" % [world_seed, list])
		check_eq(house.blemishes.size(), blemishes, "seed %d: nor marked for the defeat" % world_seed)
		check(not house.merits.any(func(m: Dictionary) -> bool:
			return m.get("war_id", "") == String(war.war_id) and m.get("result", "") == "defeat"), "nor is he a beaten general")
	check_gt(float(crossed), 0.0, "somebody crossed over")


## A long hard world: whatever wars it has, the map always adds up, the state
## lineage keeps one root, and every war ends within the limit.
func _check_long_run() -> void:
	SimTestHarness.fresh_world(6501)
	var wars_seen := {}
	for round_index in 8:
		GodPowerAPI.set_monster_spawn_rate(2.4 if round_index % 2 == 0 else 0.6)
		GodPowerAPI.set_harvest_modifier(0.35 if round_index % 2 == 0 else 1.2)
		if round_index % 2 == 0:
			GodPowerAPI.trigger_disaster(&"plague", &"", 1.3)
		for step in 25:
			SimTestHarness.advance(40)
			_check_regions("long run")
			for war in CivilWar.wars():
				wars_seen[war.war_id] = war.start_tick
				check(war.years(SimClock.current_tick) <= CivilWar.MAX_YEARS + 1,
					"a war in the long run outlasted the limit")
				check(GameState.get_organization(war.side_a).is_active()
					and GameState.get_organization(war.side_b).is_active(),
					"both sides of a war under way are living states")
	_check_one_root("long run")
	for war_id in wars_seen:
		if CivilWar.war_of(war_id) == null and not CivilWar.wars().any(func(w): return w.war_id == war_id):
			check(_resolution_of(war_id) != null, "every war that ended says how")
	print("    long run: %d wars in %d years" % [wars_seen.size(), SimClock.year()])
