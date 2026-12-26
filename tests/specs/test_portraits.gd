extends Spec

## Faces: worked out from the world's seed and a person's parents, never saved,
## the same however and whenever they are asked for — and a family's.

const SLOT := 9


func run() -> void:
	_check_faces_do_not_depend_on_who_was_asked_first()
	_check_alleles_come_from_the_parents()
	_check_children_look_like_their_parents()
	_check_a_save_brings_the_same_faces_back()
	_check_reading_changes_nothing()
	_check_every_face_can_be_drawn()
	_check_headgear()
	_check_a_new_state_does_not_crown_its_founder()
	_check_a_cap_shows_against_the_ground()
	_check_a_house_risen_from_service_is_on_the_chart()
	_check_the_dead_are_shown_in_their_time()
	_check_the_chart_draws_only_what_is_seen()
	_check_damaged_records_come_to_an_end()
	_check_the_hash_has_not_moved()


## Making portraits is spread over frames: a chart opened on people nobody has
## looked at yet must neither make them all at once nor redraw without end.
func run_in_tree(host: Node) -> void:
	SimTestHarness.fresh_world(5154)
	SimTestHarness.advance(400)
	Portrait.forget()
	var view := LineageGraphView.new()
	view.source = GenealogySource.new()
	view.portrait_budget_usec = 1         # one new portrait to a redraw
	view.size = Vector2(720, 1130)
	host.add_child(view)
	view.rebuild()
	var living := GameState.living_people()
	view.opening_id = living[living.size() - 1].person_id
	view.frame_opening()
	var frames := 0
	var most := 0
	while frames < 200:
		var before := Portrait.built
		await host.get_tree().process_frame
		most = maxi(most, Portrait.built - before)
		frames += 1
		if frames > 3 and not view._portraits_owed:
			break
	check_gt(float(view.drawn_cards), 4.0, "the chart should have drawn somebody")
	check(view.drawn_cards < view._positions.size() / 2, "but not everybody there is")
	check(most <= 2, "a redraw should make no more portraits than it has time for (made %d)" % most)
	check(not view._portraits_owed, "and in the end nobody is left without a face")
	check(frames >= view.drawn_cards / 2, "having taken a frame or so for each")
	view.queue_free()
	await _check_the_tab_opens_on_somebody(host)
	finish()


## Whatever a chart is meant to open on has to be a card on it, or it opens on
## the ruins of the first century instead.
func _check_the_tab_opens_on_somebody(host: Node) -> void:
	var strongest := _raise_a_house_from_service()
	var scene: PackedScene = load("res://ui/screens/LineageView.tscn")
	var screen: Control = scene.instantiate()
	host.add_child(screen)
	screen.set_deferred(&"size", Vector2(720, 1300))
	for i in 3:
		await host.get_tree().process_frame
	var graph: LineageGraphView = screen._graph
	for show: String in ["_show_institutions", "_show_houses", "_show_all_people"]:
		screen.call(show)
		for wider in 2:
			await host.get_tree().process_frame
			check(graph._positions.has(graph.opening_id),
				"%s: whoever the chart opens on is on the chart" % show)
			if show == "_show_houses":
				check_eq(graph.opening_id, strongest, "and it is the strongest house")
			var card := Rect2(graph.to_screen(graph._positions.get(graph.opening_id, Vector2.INF)),
				graph._card * graph.view_zoom)
			check(card.intersects(Rect2(Vector2.ZERO, graph.size)), "%s: and on the screen" % show)
			if screen._scope_button.visible:
				screen._toggle_scope()
	screen.queue_free()


## Hangs the strongest great house from a family in service, as a house that rose
## out of one does. Returns it.
func _raise_a_house_from_service() -> StringName:
	var strongest: Organization = null
	var servant: Organization = null
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.RETAINER:
			if servant == null and house.child_org_ids.is_empty():
				servant = house
		elif house.parent_org_id != &"" and (strongest == null
				or house.power_score > strongest.power_score):
			strongest = house
	# Above those in service too, for the chart is asked with them on it as well.
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house != strongest:
			strongest.power_score = maxf(strongest.power_score, house.power_score + 1.0)
	# Not from one of its own line, or the two would be each other's forebears.
	GameState.get_organization(strongest.parent_org_id).child_org_ids.erase(strongest.org_id)
	GameState.get_organization(servant.parent_org_id).child_org_ids.erase(servant.org_id)
	var root := GameState.root_of_kind(Organization.OrgKind.HOUSE)
	root.child_org_ids.append(servant.org_id)
	servant.parent_org_id = root.org_id
	servant.child_org_ids.append(strongest.org_id)
	strongest.parent_org_id = servant.org_id
	return strongest.org_id


func _ids() -> Array:
	var ids: Array = GameState.people.keys()
	ids.sort_custom(func(a, b): return String(a) < String(b))
	return ids


func _check_faces_do_not_depend_on_who_was_asked_first() -> void:
	SimTestHarness.fresh_world(5151)
	SimTestHarness.advance(1600)          # four centuries
	var ids := _ids()
	check_gt(float(ids.size()), 300.0, "there should be generations to compare")
	Lineaments.forget()
	var oldest_first := {}
	for id: StringName in ids:
		oldest_first[id] = Lineaments.genes_of(id)
	Lineaments.forget()
	ids.reverse()
	var same := true
	for id: StringName in ids:
		same = same and Lineaments.genes_of(id) == oldest_first[id]
	check(same, "the youngest asked first gives the same faces as the oldest asked first")
	var kinds := {}
	for id: StringName in ids:
		kinds[oldest_first[id]] = true
	check_gt(float(kinds.size()), ids.size() * 0.99, "nobody shares a face with a stranger")
	Lineaments.forget()
	var world_seed := GameState.world.seed
	GameState.world.seed = world_seed + 1
	check(Lineaments.genes_of(ids[0]) != oldest_first[ids[0]],
		"the same id in another world is somebody else")
	GameState.world.seed = world_seed


func _check_alleles_come_from_the_parents() -> void:
	var taken := 0
	var strange := 0
	var from_first := 0
	for id: StringName in _ids():
		var p := GameState.get_person(id)
		if GameState.get_person(p.father_id) == null or GameState.get_person(p.mother_id) == null:
			continue
		var mine := Lineaments.genes_of(id)
		var father := Lineaments.genes_of(p.father_id)
		var mother := Lineaments.genes_of(p.mother_id)
		for g in Lineaments.GENES.size():
			for side in 2:
				var parent := father if side == 0 else mother
				var allele := mine[g * 2 + side]
				taken += 1
				if allele != parent[g * 2] and allele != parent[g * 2 + 1]:
					strange += 1
				elif allele == parent[g * 2] and parent[g * 2] != parent[g * 2 + 1]:
					from_first += 1
	check_gt(float(taken), 5000.0, "there should be enough births to count")
	# One gene in forty is miscopied, on one side of the pair.
	check_near(float(strange) / float(taken), 0.5 / Lineaments.MUTATION_ONE_IN, 0.004,
		"an allele neither parent had should be a rare miscopy")
	check(strange > 0, "but it does happen")
	check_near(float(from_first) / float(taken), 0.5, 0.06,
		"a parent passes on either of their two alleles as often")


## What somebody would compare looking at two faces.
func _distance(a: StringName, b: StringName) -> float:
	var f := Lineaments.features_of(a)
	var g := Lineaments.features_of(b)
	var total := 0.0
	for gene in Lineaments.GENES:
		var gap: float = float(f[gene]) - float(g[gene])
		total += gap * gap * (4.0 if gene == &"skin" else 1.0)
	return sqrt(total) + (0.5 if f[&"hair"] != g[&"hair"] else 0.0)


func _check_children_look_like_their_parents() -> void:
	var ids := _ids()
	var kin := 0.0
	var others := 0.0
	var siblings := 0.0
	var pairs := 0
	var sibling_pairs := 0
	var closer := 0
	for i in ids.size():
		var p := GameState.get_person(ids[i])
		if GameState.get_person(p.father_id) == null or GameState.get_person(p.mother_id) == null:
			continue
		# Anybody at all — of any age of the world, either sex, now and then a
		# cousin — chosen by position and not by luck.
		var stranger := GameState.get_person(ids[(i * 31 + 17) % ids.size()])
		if stranger.person_id in [p.person_id, p.father_id, p.mother_id]:
			continue
		var near := (_distance(p.person_id, p.father_id) + _distance(p.person_id, p.mother_id)) * 0.5
		var far := _distance(p.person_id, stranger.person_id)
		kin += near
		others += far
		pairs += 1
		if near < far:
			closer += 1
		for other in GameState.get_person(p.father_id).children_ids:
			if String(other) > String(p.person_id):
				siblings += _distance(p.person_id, other)
				sibling_pairs += 1
				check(Lineaments.genes_of(other) != Lineaments.genes_of(p.person_id),
					"a brother is like his brother, not the same as him")
	kin /= pairs
	others /= pairs
	siblings /= maxi(1, sibling_pairs)
	print("    likeness: parent %.2f, sibling %.2f, stranger %.2f; closer to parents %d%%"
		% [kin, siblings, others, 100 * closer / pairs])
	check(kin < others * 0.86, "children should be measurably nearer their parents than strangers"
		+ " (%.2f against %.2f)" % [kin, others])
	check(siblings < others * 0.86, "and so should brothers and sisters")
	check_gt(float(closer) / pairs, 0.68, "for most people, not only on average")

	# Skin is what is seen first and from furthest, so it blends: hardly any child
	# is two of the six tones darker or fairer than both its parents.
	var astray := 0
	for id: StringName in ids:
		var p := GameState.get_person(id)
		if GameState.get_person(p.father_id) == null or GameState.get_person(p.mother_id) == null:
			continue
		var tone: float = Lineaments.features_of(id)[&"skin"]
		var his: float = Lineaments.features_of(p.father_id)[&"skin"]
		var hers: float = Lineaments.features_of(p.mother_id)[&"skin"]
		if maxf(minf(his, hers) - tone, tone - maxf(his, hers)) > 0.4:
			astray += 1
	check(float(astray) / pairs < 0.012, "a child's skin is not far from both parents' (%d of %d)"
		% [astray, pairs])

	# The first couples are written down under one name but are not kin.
	var couples := 0
	var shared := 0
	for id: StringName in ids:
		var p := GameState.get_person(id)
		if not p.is_founder_generation or p.sex != "m" or p.spouse_ids.is_empty():
			continue
		var his := Lineaments.genes_of(id)
		var hers := Lineaments.genes_of(p.spouse_ids[0])
		couples += 1
		for g in Lineaments.GENES.size():
			if his[g * 2 + 1] == hers[g * 2 + 1]:
				shared += 1
	check_gt(float(couples), 3.0, "there are founding couples to compare")
	check(shared <= couples, "a founder and his wife do not have a family's look in common")


func _check_a_save_brings_the_same_faces_back() -> void:
	var before := {}
	for id: StringName in _ids():
		before[id] = Lineaments.genes_of(id)
	check(SaveManager.save_game(SLOT), "saving should succeed")
	WorldGenerator.generate(3)
	check(SaveManager.load_game(SLOT), "loading should succeed")
	var same := true
	for id: StringName in before:
		same = same and Lineaments.genes_of(id) == before[id]
	check(same, "a reloaded world has the same faces, though none was saved")
	SaveManager.delete_save(SLOT)


func _check_reading_changes_nothing() -> void:
	var before := var_to_str(GameState.to_dict())
	var rng := var_to_str(RngService.to_dict())
	for id: StringName in _ids():
		var p := GameState.get_person(id)
		Lineaments.features_of(id)
		Portrait.headgear_of(p)
		Portrait.shown_age(p)
	for id: StringName in _ids().slice(0, 40):
		Portrait.mesh_of(GameState.get_person(id), 72.0)
	check(var_to_str(GameState.to_dict()) == before, "looking at people changes nothing about them")
	check(var_to_str(RngService.to_dict()) == rng, "and draws no lots")


## A curve that crosses itself cannot be filled, and would leave a hole where
## somebody's face or hair should be.
func _check_every_face_can_be_drawn() -> void:
	var spoiled := Portrait.spoiled
	var ids := _ids()
	var made := 0
	var seen := spoiled
	for i in range(0, ids.size(), 5):
		var p := GameState.get_person(ids[i])
		for age: int in [1, 8, 16, 30, 52, 80]:
			for gear: StringName in [&"", Portrait.GEAR_ORDER[(i / 5 + age) % 5]]:
				var mesh := Portrait._build(p, age, gear, Portrait._houses_of(p), age > 50, 160.0)
				if Portrait.spoiled > seen:
					seen = Portrait.spoiled
					check(false, "%s aged %d wearing '%s' could not all be filled" % [p.person_id, age, gear])
				check(mesh.get_surface_count() == 1, "%s at %d should be drawn" % [p.person_id, age])
				made += 1
	check_gt(float(made), 500.0, "enough faces should have been tried")
	check_eq(Portrait.spoiled - spoiled, 0, "every shape of every face should fill")
	Portrait.forget()
	var made_before := Portrait.built
	var one := GameState.get_person(ids[0])
	var first := Portrait.mesh_of(one, 50.0)
	check(Portrait.mesh_of(one, 52.0) == first and Portrait.built == made_before + 1,
		"the same person at about the same size is worked out once")
	check(Portrait.has_any(one) and not Portrait.has_any(GameState.get_person(ids[1])),
		"and it is known who has a picture to show")


func _seat(p: NotableIndividual, org: Organization, title: String, from: int, to: int) -> void:
	var t := RoleTenure.new()
	t.org_id = org.org_id
	t.title = title
	t.start_tick = from
	t.end_tick = to
	p.role_history.append(t)


func _office(p: NotableIndividual, office: String, polity: Organization, from: int, to: int) -> void:
	p.office_history.append({"office": office, "polity": String(polity.org_id),
		"house": String(p.house_org_id), "start": from, "end": to})


func _check_headgear() -> void:
	SimTestHarness.fresh_world(5152)
	var state := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	var faith := GameState.root_of_kind(Organization.OrgKind.RELIGION)
	var house := GameState.root_of_kind(Organization.OrgKind.HOUSE)
	var monarch := GameState.get_current_leader(state.org_id)
	check(monarch != null, "a new world has a ruler")
	if monarch != null:
		check_eq(Portrait.headgear_of(monarch), &"crown", "the sitting ruler wears the crown")

	var hunters := Organization.new()
	hunters.org_id = &"org_test_hunters"
	hunters.kind = Organization.OrgKind.GUILD
	hunters.archetype_id = &"monster_hunters_guild"
	GameState.organizations[hunters.org_id] = hunters

	var p := NotableIndividual.new()
	p.person_id = &"p_test_sitter"
	p.birth_tick = -40 * SimConfig.TICKS_PER_YEAR
	check_eq(Portrait.headgear_of(p), &"", "somebody who is nobody goes bareheaded")
	_seat(p, house, "家長", 10, -1)
	check_eq(Portrait.headgear_of(p), &"", "so does the head of a house")
	_office(p, "treasurer", state, 20, 30)
	check_eq(Portrait.headgear_of(p), &"", "the living put off a cap with the office")
	_office(p, "treasurer", state, 40, -1)
	check_eq(Portrait.headgear_of(p), &"cap", "a great officer wears the cap")
	_seat(p, hunters, "団長", 40, -1)
	check_eq(Portrait.headgear_of(p), &"helm", "whoever leads the hunters wears a helm")
	p.role_history.pop_back()
	_office(p, "general", state, 41, -1)
	check_eq(Portrait.headgear_of(p), &"helm", "so does a commander, over the officer's cap")
	_seat(p, faith, "祭主", 42, -1)
	check_eq(Portrait.headgear_of(p), &"mitre", "the head of a faith wears its headdress")
	_seat(p, state, "総統", 44, -1)
	check_eq(Portrait.headgear_of(p), &"circlet", "a ruler who is not a king wears the circlet")
	_seat(p, state, "国王", 46, 48)
	check_eq(Portrait.headgear_of(p), &"circlet", "a crown laid down is not worn")
	p.death_tick = 60
	check_eq(Portrait.headgear_of(p), &"crown", "but the dead keep the highest they ever held")
	check_eq(Portrait.headgear_of(p, 20), &"", "and as a youth they had none of it")
	check_eq(Portrait.headgear_of(null), &"", "nobody at all wears nothing")
	GameState.organizations.erase(hunters.org_id)


## A new state's seat is called 君主 until its government is first read, and its
## founder's tenure keeps the word. That is not a crown.
func _check_a_new_state_does_not_crown_its_founder() -> void:
	SimTestHarness.fresh_world(5152)
	var root := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	var state := Organization.new()
	state.org_id = &"org_test_state"
	state.kind = Organization.OrgKind.POLITICAL_SYSTEM
	state.leadership_title = "総統"
	GameState.organizations[state.org_id] = state
	var made: Array[NotableIndividual] = []
	for i in 3:
		var p := NotableIndividual.new()
		p.person_id = StringName("p_test_founder_%d" % i)
		p.birth_tick = -40 * SimConfig.TICKS_PER_YEAR
		GameState.people[p.person_id] = p
		made.append(p)
	Portrait.forget()
	_seat(made[0], state, "君主", 10, 20)
	check_eq(Portrait.headgear_of(made[0]), &"", "alive and out of the seat, bareheaded")
	made[0].death_tick = 30
	check_eq(Portrait.headgear_of(made[0]), &"circlet", "the founder of a junta wears no crown")
	_seat(made[1], state, "総統", 20, 40)
	Portrait.forget()
	state.leadership_title = "国王"
	_seat(made[2], state, "国王", 40, -1)
	check_eq(Portrait.headgear_of(made[0]), &"circlet", "nor once a king has followed the junta")
	check_eq(Portrait.headgear_of(made[2]), &"crown", "who does wear one")
	made[1].role_history[0].title = "国王"
	Portrait.forget()
	check_eq(Portrait.headgear_of(made[0]), &"crown", "the founder of a kingdom is a king")
	made[1].role_history[0].title = "教皇"
	Portrait.forget()
	check_eq(Portrait.headgear_of(made[0]), &"mitre", "and of a theocracy, its priest")
	for p in made:
		GameState.people.erase(p.person_id)
	GameState.organizations.erase(state.org_id)
	check(root != null, "the world's own state is untouched")
	Portrait.forget()


## Most officers serve the house they were born to, whose colour is the ground
## behind them.
func _check_a_cap_shows_against_the_ground() -> void:
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		var ground := Heraldry.of_org(house).darkened(0.52).get_luminance()
		check_gt(Portrait.CAP_CLOTH.get_luminance() - ground, 0.15,
			"the cap is lighter than the ground of %s" % house.display_name)


func _check_a_house_risen_from_service_is_on_the_chart() -> void:
	SimTestHarness.fresh_world(5154)
	var strongest := _raise_a_house_from_service()
	var source := OrganizationLineageSource.new()
	source.root_kinds = [Organization.OrgKind.HOUSE]
	var view := LineageGraphView.new()
	view.source = source
	view.size = Vector2(720, 1130)
	view.rebuild()
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		check_eq(view._positions.has(house.org_id), house.standing != Organization.Standing.RETAINER,
			"%s is on the chart unless it is in service" % house.display_name)
	var root := GameState.root_of_kind(Organization.OrgKind.HOUSE).org_id
	check_eq(source.parents(strongest), [root] as Array[StringName],
		"a house risen from service hangs from the nearest house that is shown")
	view.focus_on(strongest)
	check(view._positions.has(strongest), "and can be looked at on its own")
	source.include_retainers = true
	check(source.parents(strongest)[0] != root, "with those in service shown, from the one it left")
	view.free()


func _check_the_dead_are_shown_in_their_time() -> void:
	SimTestHarness.fresh_world(5151)
	SimTestHarness.advance(900)
	for id: StringName in _ids():
		var p := GameState.get_person(id)
		var shown := Portrait.shown_age(p)
		if p.is_alive():
			check_eq(shown, p.age_years(SimClock.current_tick), "the living are shown as they are")
		else:
			check(shown >= 0 and shown <= p.age_years(SimClock.current_tick),
				"nobody is shown older than they lived to be")
	var state := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	var king := NotableIndividual.new()
	king.person_id = &"p_test_king"
	king.birth_tick = 0
	king.death_tick = 80 * SimConfig.TICKS_PER_YEAR
	_seat(king, state, "国王", 40 * SimConfig.TICKS_PER_YEAR, 60 * SimConfig.TICKS_PER_YEAR)
	check_eq(Portrait.shown_age(king), 50, "a dead king is remembered in the middle of his reign")


## Before faces were put on it the chart drew every card it had, on or off the
## screen, at every step of a drag.
func _check_the_chart_draws_only_what_is_seen() -> void:
	var view := LineageGraphView.new()
	view.source = GenealogySource.new()
	view.size = Vector2(720, 1130)
	view.rebuild()
	var banded := 0
	for row: int in view._cards_in:
		banded += view._cards_in[row].size()
	check_eq(banded, view._positions.size(), "every card is in one band and only one")
	var lines := {}
	for cell: Vector2i in view._lines_in:
		for i: int in view._lines_in[cell]:
			lines[i] = true
	check_eq(lines.size(), view._edges.size(), "every line is found from somewhere")
	for i in view._edges.size():
		check(view._positions[view._edges[i][1]].y > view._positions[view._edges[i][0]].y,
			"a child is drawn below the parent they hang from")
	_check_lines_keep_apart(view, "everybody")
	view.spine_mode = true
	view.rebuild()
	_check_lines_keep_apart(view, "the heads of houses")
	view.spine_mode = false
	view.rebuild()

	# What a redraw looks at is what is on the screen and its surroundings, not a
	# whole generation. Checked against a plain count of what is there.
	for zoom: float in [0.9, 0.35, 0.2]:
		for part: float in [0.1, 0.5, 0.9]:
			view.view_zoom = zoom
			view.view_offset = view.size * 0.5 - (view._bounds.position + view._bounds.size * part) * zoom
			var screen := Rect2(view.to_world(Vector2.ZERO), view.size / zoom)
			var found := {}
			for row in range(view._band(screen.position.y), view._band(screen.end.y) + 1):
				var between := view._cards_between(row, screen.position.x, screen.end.x)
				check(between.size() <= int(screen.size.x / view._card.x) + 2,
					"no more of a row is looked at than fits across the screen")
				for id: StringName in between:
					found[id] = true
			for id: StringName in view._positions:
				if Rect2(view._positions[id], view._card).intersects(screen):
					check(found.has(id), "and nobody on the screen is missed")

	# It opens on whoever it is told to, at a size that can be read.
	var living := GameState.living_people()
	var subject := living[living.size() - 1].person_id
	view.opening_id = subject
	view.frame_opening()
	check_eq(view.view_zoom, LineageGraphView.READABLE_ZOOM, "opens at reading size")
	check(18.0 * view.view_zoom >= 16.0, "where the smallest line is legible")
	check(view._card.y * view.view_zoom >= LineageGraphView.TOUCH_SIDE, "and a card is a fair target")
	var at: Vector2 = view.to_screen(view._positions[subject])
	check(Rect2(Vector2(-140, 0), view.size + Vector2(140, 0)).has_point(at),
		"with its subject on the screen")

	# A tap on the edge of a card drawn small still finds it.
	view.view_zoom = 0.3
	check_eq(view._card_at(view._positions[subject] + view._card * 0.5), subject,
		"a tap in the middle of a card finds it")
	check_eq(view._card_at(view._positions[subject] + Vector2(view._card.x * 0.5, -30.0)), subject,
		"a tap just above a small card is a tap on it")

	# Relaying the chart leaves the reader where they were.
	view.view_zoom = 0.9
	view.center_on_node(subject)
	var before: Vector2 = view.to_screen(view._positions[subject])
	view._laid_out_in = []          # as if a season had passed
	view.rebuild_in_place()
	check(before.distance_to(view.to_screen(view._positions[subject])) < 1.0,
		"coming back to the chart does not lose the place")

	# Whoever is picked out has their line lit, up to its source.
	view.selected_id = subject
	view._light_the_line()
	var p := GameState.get_person(subject)
	if GameState.get_person(p.father_id) != null:
		check(not view._lit.is_empty(), "somebody with parents has a line to light")
	for i: int in view._lit:
		check(i >= 0 and i < view._edges.size(), "and it is made of lines on the chart")
	# One person's own chart, whose rows are found from the bottom up.
	for p2: NotableIndividual in [living[0], living[living.size() / 2], living[living.size() - 1]]:
		view.focus_on_kin(p2.person_id)
		for edge: Array in view._edges:
			check(view._positions[edge[1]].y > view._positions[edge[0]].y,
				"on a person's own chart too, a child is below their parent")
		_check_lines_keep_apart(view, "a person's own chart")
	view.free()


## No line runs over the card of somebody it has nothing to do with, and no two
## families' lines lie on one another, level or upright: either would make
## strangers look like kin.
func _check_lines_keep_apart(view: LineageGraphView, chart: String) -> void:
	var behind := 0
	var pieces := {}         # what may touch: [across, from, to, family]
	for path in view._paths:
		for k in range(1, path.size()):
			var a := path[k - 1].min(path[k])
			var b := path[k - 1].max(path[k])
			var level := is_equal_approx(a.y, b.y)
			for row in range(view._band(a.y), view._band(b.y - 0.5) + 1):
				if level and a.y > row * LineageGraphView.ROW_HEIGHT + view._card.y:
					continue            # in the gap below the cards
				for id: StringName in view._cards_between(row, a.x, b.x):
					if Rect2(view._positions[id], view._card).grow(-1.0).intersects(Rect2(a, b - a).grow(0.5)):
						behind += 1
			var key := "L%d" % view._band(a.y) if level else "U%d" % int(a.x / 40.0)
			if not pieces.has(key):
				pieces[key] = []
			pieces[key].append([a.y, a.x, b.x, path[0]] if level else [a.x, a.y, b.y, path[0]])
	check_eq(behind, 0, "%s: lines pass between the cards on their way, not behind them" % chart)
	var merged := 0
	for key: String in pieces:
		var list: Array = pieces[key]
		list.sort_custom(func(a: Array, b: Array) -> bool: return a[1] < b[1])
		for i in list.size():
			for j in range(i + 1, list.size()):
				if list[j][1] > list[i][2] - 2.0:
					break
				if list[i][3] != list[j][3] and absf(list[i][0] - list[j][0]) < 1.5:
					merged += 1
	check_eq(merged, 0, "%s: no two families' lines lie on one another" % chart)


func _check_damaged_records_come_to_an_end() -> void:
	SimTestHarness.fresh_world(5153)
	var made: Array[NotableIndividual] = []
	for i in 4:
		var p := NotableIndividual.new()
		p.person_id = StringName("p_test_%d" % i)
		GameState.people[p.person_id] = p
		made.append(p)
	made[0].father_id = made[1].person_id
	made[1].father_id = made[0].person_id          # each the other's father
	made[2].father_id = made[2].person_id          # his own
	made[3].father_id = &"p_nobody"                 # one lost, one known
	made[3].mother_id = GameState.living_people()[0].person_id
	for p in made:
		check_eq(Lineaments.genes_of(p.person_id).size(), Lineaments.GENES.size() * 2,
			"%s still has a face" % p.person_id)
		check(Portrait.mesh_of(p, 72.0) != null, "which can be drawn, though they have no house")
	var mother := Lineaments.genes_of(made[3].mother_id)
	var hers := 0
	for g in Lineaments.GENES.size():
		var b := Lineaments.genes_of(made[3].person_id)[g * 2 + 1]
		if b == mother[g * 2] or b == mother[g * 2 + 1]:
			hers += 1
	check_gt(float(hers), Lineaments.GENES.size() - 4.0, "the known parent is still taken after")
	check(Lineaments.genes_of(&"p_nobody").is_empty(), "somebody who is not there has no face")
	check(Lineaments.features_of(&"p_nobody").is_empty(), "nor features")
	for p in made:
		GameState.people.erase(p.person_id)
	Lineaments.forget()
	Portrait.forget()


## What is hashed is a promise to every world already being played. If this
## fails, everybody in them has just been given somebody else's face: put the
## old way of drawing genes back. New genes go at the end and move nothing here.
func _check_the_hash_has_not_moved() -> void:
	check_eq(Lineaments._mix(1), PINNED_MIX, "the mixing of bits has not changed")
	var world := GameState.world.seed
	GameState.world.seed = 77
	var p := NotableIndividual.new()
	p.person_id = &"p_pinned"
	p.birth_house_org_id = &"org_pinned"
	GameState.people[p.person_id] = p
	Lineaments.forget()
	check_eq(Lineaments.genes_of(p.person_id).slice(0, 34).hex_encode(), PINNED_GENES,
		"the first seventeen genes of a founder have not changed")
	var child := NotableIndividual.new()
	child.person_id = &"p_pinned_child"
	child.father_id = p.person_id
	child.mother_id = p.person_id
	GameState.people[child.person_id] = child
	check_eq(Lineaments.genes_of(child.person_id).slice(0, 34).hex_encode(), PINNED_CHILD,
		"nor has the way a child takes them")
	GameState.people.erase(p.person_id)
	GameState.people.erase(child.person_id)
	GameState.world.seed = world
	Lineaments.forget()


const PINNED_MIX := 1364076727
const PINNED_GENES := "989ab12e57219645abe8fb5d9ef22c4c13db4f77022021273d5963795a8722b8027a"
const PINNED_CHILD := "9a9a2e2e57579696e8e8fb5df2f22c2cdbdb4f4f020221273d3d63795a87b822027a"
