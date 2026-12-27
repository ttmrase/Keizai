extends Spec

## Names and ideologies are assembled from composable parts rather than picked
## from a fixed list of regime types, so this checks the assembly rather than any
## particular output.

func run() -> void:
	_check_names_are_never_blank()
	_check_axes_compose_into_a_name()
	_check_branch_ideology_is_independent()
	_check_names_stay_distinct()
	_check_a_taken_name_finds_another()
	_check_parents_are_grown()
	_check_names_avoid_unfortunate_words()
	_check_ideology_drifts_with_the_world()
	finish()


func _check_names_are_never_blank() -> void:
	for world_seed in [1, 77, 4096, 90210]:
		SimTestHarness.fresh_world(world_seed)
		for org in GameState.active_organizations():
			check(not org.display_name.strip_edges().is_empty(),
				"seed %d produced an organization with no name" % world_seed)
			check(not org.display_name.contains("{"),
				"%s has an unresolved naming slot" % org.display_name)
			check(not org.description.contains("{"),
				"%s has an unresolved slot in its description" % org.display_name)


func _check_names_avoid_unfortunate_words() -> void:
	SimTestHarness.fresh_world(42)
	var drawn := 0
	for i in 4000:
		for name: String in [NameGenerator.given_name("f"), NameGenerator.given_name("m"),
				NameGenerator.family_stem(), NameGenerator.place_name()]:
			drawn += 1
			for pair: String in NameGenerator.UNFORTUNATE:
				check(not name.contains(pair), "%s should not have been given as a name" % name)
	check_eq(drawn, 16000, "every kind of name should have been drawn")
	check_eq(NameGenerator.respelt("エロ"), "エレ", "an unfortunate pair should be respelt")
	check_eq(NameGenerator.respelt("エラ"), "エラ", "and nothing else touched")


func _check_axes_compose_into_a_name() -> void:
	SimTestHarness.fresh_world(555)
	var polity := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	polity.ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.HEREDITARY
	polity.ideology.decision_structure = PoliticalSystemAxes.DecisionStructure.AUTOCRATIC
	polity.ideology.set_axis(&"tradition_reform", -0.8)
	polity.ideology.set_axis(&"militarism_pacifism", 0.7)
	polity.ideology.set_axis(&"isolationism_commerce", -0.6)

	var named := PoliticalSystemGenerator.name_and_describe(polity)
	check(named["display_name"].contains("世襲"), "a hereditary basis should show in the name")
	check(named["display_name"].contains("専制"), "an autocratic structure should show in the name")
	check(named["display_name"].contains("守旧"), "a strongly traditionalist axis should colour the name")
	check(named["description"].contains("軍国主義"), "a militarist axis should be listed")
	check(named["description"].contains("鎖国"), "an isolationist axis should be listed")

	# Changing one axis must change the description, or the axes are decorative.
	polity.ideology.set_axis(&"militarism_pacifism", -0.7)
	var pacific := PoliticalSystemGenerator.name_and_describe(polity)
	check(pacific["description"].contains("平和主義"),
		"flipping the militarism axis should flip how it is described")


func _check_branch_ideology_is_independent() -> void:
	SimTestHarness.fresh_world(556)
	var parent := GameState.root_of_kind(Organization.OrgKind.GUILD)
	var branch_axes := PoliticalSystemGenerator.generate_branch_axes(parent,
		{"tradition_reform": 0.6})
	var parent_before := parent.ideology.get_axis(&"tradition_reform")

	branch_axes.set_axis(&"tradition_reform", 1.0)
	check_near(parent.ideology.get_axis(&"tradition_reform"), parent_before, 0.0001,
		"editing a branch's ideology must not reach back into its parent's")


func _check_names_stay_distinct() -> void:
	SimTestHarness.eventful_world(557, 3500)
	var seen := {}
	for org in GameState.organizations.values():
		check(not seen.has(org.display_name),
			"two organizations are both called '%s'" % org.display_name)
		seen[org.display_name] = true


## The same state risen again and again, and houses all drawing one name.
func _check_a_taken_name_finds_another() -> void:
	SimTestHarness.fresh_world(559)
	var naming := RngService.stream(&"naming").state
	var state := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	var house := GameState.root_of_kind(Organization.OrgKind.HOUSE)
	for pair: Array in [[state, "世俗の実力主義評議制"], [house, "ナド家"]]:
		var kind: Organization = pair[0]
		var seen := {}
		for i in 16:
			var next := Organization.new()
			next.org_id = StringName("spare_%d_%d" % [kind.kind, i])
			next.kind = kind.kind
			next.leader_person_id = kind.leader_person_id
			next.display_name = PoliticalSystemGenerator._ensure_unique(pair[1], next, {"place": "ホレ野"})
			GameState.organizations[next.org_id] = next
			check(not seen.has(next.display_name), "no two are called %s" % next.display_name)
			seen[next.display_name] = true
			check(not next.display_name.contains("(") and next.display_name.ends_with(
				"家" if kind == house else pair[1]), "%s reads as a name" % next.display_name)
			check(kind != house or not next.display_name.contains("の"),
				"a surname has no place in it (%s)" % next.display_name)
	check_eq(RngService.stream(&"naming").state, naming, "and nothing named afterwards is changed by it")


## Nobody was a parent before they were grown, nor bore a child in the seasons
## after the last.
func _check_parents_are_grown() -> void:
	for world_seed: int in [41, 42, 43, 44]:
		SimTestHarness.fresh_world(world_seed)
		var founders := GameState.people.size()
		if world_seed == 42:
			SimTestHarness.advance(400)
		var births := {}
		for id: StringName in GameState.people:
			var p: NotableIndividual = GameState.people[id]
			for parent_id: StringName in [p.father_id, p.mother_id]:
				var parent := GameState.get_person(parent_id)
				check(parent == null or parent.age_years(p.birth_tick) >= SimConfig.ADULT_AGE_YEARS,
					"seed %d: %s had a parent of an age to be one" % [world_seed, p.full_name])
			if p.birth_tick <= 0 or p.mother_id == &"":
				continue
			check(p.birth_tick - int(births.get(p.mother_id, -99)) > Demography.SEASONS_BETWEEN_BIRTHS,
				"seed %d: %s came some while after the one before" % [world_seed, p.full_name])
			births[p.mother_id] = p.birth_tick
		check(world_seed != 42 or GameState.people.size() > founders + 100, "and there were births to look at")


func _check_ideology_drifts_with_the_world() -> void:
	SimTestHarness.fresh_world(558)
	var polity := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	polity.ideology.set_axis(&"militarism_pacifism", -0.8)
	var before := polity.ideology.get_axis(&"militarism_pacifism")

	GodPowerAPI.set_monster_spawn_rate(3.0)
	SimTestHarness.advance(1200)

	check_gt(polity.ideology.get_axis(&"militarism_pacifism") - before, 0.15,
		"a world full of monsters should push a regime toward militarism over time")
