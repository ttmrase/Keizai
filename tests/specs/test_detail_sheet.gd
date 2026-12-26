extends Spec

## The sheet a record is read on, and the 系譜 tab around it: every kind of thing
## has something on every chip it shows, the sheet can be pulled to each of its
## heights with a finger, a family can be walked by its faces, and no chart of a
## person is wider than can be read.

var _host: Node
var _viewport: SubViewport
var _screen: Control


func run_in_tree(host: Node) -> void:
	_host = host
	ContentRegistry.ensure_loaded()
	SimTestHarness.eventful_world(42, 2000)
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(720, 1240)
	_viewport.gui_embed_subwindows = true
	_host.add_child(_viewport)
	_screen = (load("res://ui/screens/LineageView.tscn") as PackedScene).instantiate()
	_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_viewport.add_child(_screen)
	await _frames(4)

	_every_chip_has_something_to_say()
	await _three_heights()
	await _pulled_by_a_finger()
	await _nothing_is_out_of_reach()
	await _a_family_is_walked_by_its_faces()
	await _the_sheet_stays_up_from_face_to_face()
	await _back_undoes_one_thing()
	await _search_says_what_it_found()
	await _the_hall_is_come_back_to()
	_a_persons_chart_can_be_read()
	await _a_familys_chart_can_be_read()
	await _the_charts_say_what_they_are()

	_viewport.queue_free()
	await _frames(2)
	finish()


# ------------------------------------------------------------------ the sections

func _every_chip_has_something_to_say() -> void:
	var people := GenealogySource.new()
	var houses := OrganizationLineageSource.new()
	houses.root_kinds = [Organization.OrgKind.HOUSE]
	var bodies := OrganizationLineageSource.new()
	var thoughts := DoctrineLineageSource.new()
	var asked := 0
	var wrong: Array[String] = []
	var chips := {}
	var ids: Array = GameState.people.keys()
	for i in range(0, ids.size(), 9):
		asked += _ask(people, ids[i], wrong, chips)
	for org: Organization in GameState.organizations.values():
		asked += _ask(houses if org.kind == Organization.OrgKind.HOUSE else bodies, org.org_id, wrong, chips)
	for d in Doctrines.all():
		asked += _ask(thoughts, d.doctrine_id, wrong, chips)
	check_gt(float(asked), 1000.0, "there should be sections to look at")
	check_eq(wrong.slice(0, 5), [] as Array[String], "no chip should open on nothing")
	for chip: String in ["伝", "概要", "経歴", "家格の根拠", "遺恨"]:
		check(chips.has(chip), "somebody or something should have the chip %s" % chip)


func _ask(source: LineageSource, id: StringName, wrong: Array[String], chips: Dictionary) -> int:
	var sections := source.sections(id)
	if sections.is_empty():
		wrong.append("%s has nothing" % id)
	if source.title(id) == "" or source.standing(id) == "":
		wrong.append("%s has no name or no standing" % id)
	for section in sections:
		chips[section["chip"]] = true
		var blocks: Variant = section["blocks"]
		if blocks is Callable:
			blocks = (blocks as Callable).call()
		if (blocks as Array).is_empty():
			wrong.append("%s: %s is empty" % [id, section["chip"]])
		for block: Dictionary in blocks:
			var kind := String(block.get("kind", "text"))
			var what: Variant = block.get("text" if kind in ["text", "prose"] else kind)
			if what == null or (what is String and what == "") or (what is Array and (what as Array).is_empty()):
				wrong.append("%s: %s / %s is empty" % [id, section["chip"], block.get("heading", "")])
			if kind == "links":
				for link: Dictionary in what:
					if String(link["text"]) == "":
						wrong.append("%s: a link without a name" % id)
	return sections.size()


# -------------------------------------------------------------------- the sheet

func _sheet() -> DetailSheet:
	return _screen._detail


func _ruler() -> StringName:
	return HouseRank.dominant_realm().leader_person_id


func _three_heights() -> void:
	_screen.reveal(_ruler())
	await _frames(3)
	var sheet := _sheet()
	check(sheet.visible, "opening somebody brings the sheet up")
	check_eq(sheet.stage, DetailSheet.Stage.PEEK, "low, so that the chart is still there")
	check_near(sheet.size.y, DetailSheet.PEEK_HEIGHT, 1.0, "as low as it says")
	check_eq(sheet.chip, &"life", "and open at their life")
	var before := sheet.size.y
	for stage: int in [DetailSheet.Stage.HALF, DetailSheet.Stage.FULL]:
		sheet._raise.pressed.emit()
		await _wait(0.3)
		check_eq(sheet.stage, stage, "the button takes it up one height")
		check_gt(sheet.size.y, before + 100.0, "which is higher")
		before = sheet.size.y
	check(sheet.get_global_rect().position.y >= Palette.TOUCH_MIN, "the row of views stays above it")
	check(not (_screen.get_node("Top/SearchRow") as Control).is_visible_in_tree(),
		"and what belongs to the chart is put away")
	sheet._raise.pressed.emit()
	await _wait(0.3)
	check_eq(sheet.stage, DetailSheet.Stage.PEEK, "and from the top it comes down again")
	check((_screen.get_node("Top/SearchRow") as Control).is_visible_in_tree(), "with the search back")

	# The tab being shown again, as it is on every change of screen, is not a
	# reason to lose the reader's place.
	sheet.set_stage(DetailSheet.Stage.FULL)
	sheet.set_chip(&"career")
	await _wait(0.3)
	_screen.on_shown()
	await _frames(3)
	check_eq([sheet.stage, sheet.chip], [DetailSheet.Stage.FULL, &"career"], "being shown again keeps the place")
	sheet.set_chip(&"life")
	sheet.set_stage(DetailSheet.Stage.PEEK)
	await _wait(0.3)


## Real touches, as a phone sends them: the drag, and the mouse made up from it.
func _pulled_by_a_finger() -> void:
	var sheet := _sheet()
	await _pull(-330.0)
	check_eq(sheet.stage, DetailSheet.Stage.HALF, "pulled up by its head it stays half way")
	await _pull(-500.0)
	check_eq(sheet.stage, DetailSheet.Stage.FULL, "and further, all the way")
	await _pull(800.0)
	check_eq(sheet.stage, DetailSheet.Stage.PEEK, "pulled down it is low again")
	await _pull(-6.0)
	check_eq(sheet.stage, DetailSheet.Stage.PEEK, "a finger that only trembled moved nothing")
	check_near(sheet.size.y, DetailSheet.PEEK_HEIGHT, 1.0, "at all")
	await _pull(260.0)
	check(not sheet.visible, "pulled off the bottom it is put away")
	check_eq(_screen._graph.selected_id, &"", "and nobody is picked out any more")


func _pull(by: float) -> void:
	var from := _sheet()._title.get_global_rect().get_center()
	_touch(from, true)
	await _frames(1)
	var at := from
	for i in 10:
		at.y += by / 10.0
		var drag := InputEventScreenDrag.new()
		drag.index = 0
		drag.position = at
		drag.relative = Vector2(0, by / 10.0)
		_viewport.push_input(drag, true)
		await _frames(1)
	_touch(at, false)
	await _wait(0.3)


func _touch(at: Vector2, pressed: bool) -> void:
	var touch := InputEventScreenTouch.new()
	touch.index = 0
	touch.position = at
	touch.pressed = pressed
	_viewport.push_input(touch, true)


## Every button that can be seen can be pressed, at every height, and is large
## enough for a finger.
func _nothing_is_out_of_reach() -> void:
	var house: StringName = &""
	for h in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if h.is_noble():
			house = h.org_id
	for id: StringName in [_ruler(), house, HouseRank.dominant_realm().org_id]:
		_screen.reveal(id)
		await _frames(3)
		for stage: int in [DetailSheet.Stage.PEEK, DetailSheet.Stage.HALF, DetailSheet.Stage.FULL]:
			_sheet().set_stage(stage)
			await _wait(0.3)
			var seen := 0
			for node in _screen.find_children("*", "Button", true, false):
				var button := node as Button
				if not _in_sight(button):
					continue
				seen += 1
				var hit := _hit_at(button.get_global_rect().get_center())
				check(hit != null and (hit == button or button.is_ancestor_of(hit)),
					"%s at height %d: '%s' should be reachable" % [id, stage, button.text])
				check(button.size.y >= Palette.TOUCH_MIN and button.size.x >= Palette.TOUCH_MIN,
					"'%s' should be large enough to touch: %s" % [button.text, button.size])
			check_gt(float(seen), 8.0, "there should be buttons in sight")
	_sheet().set_stage(DetailSheet.Stage.PEEK)


func _in_sight(control: Control) -> bool:
	if not control.is_visible_in_tree() or control is ScrollBar:
		return false
	var centre := control.get_global_rect().get_center()
	if not Rect2(0, 0, 720, 1240).has_point(centre):
		return false
	# Not behind the sheet, which is over the chart by design.
	if _sheet().visible and not _sheet().is_ancestor_of(control) and _sheet().get_global_rect().has_point(centre):
		return false
	var parent := control.get_parent()
	while parent is Control:
		if parent is ScrollContainer and not (parent as Control).get_global_rect().has_point(centre):
			return false
		parent = parent.get_parent()
	return true


func _hit_at(point: Vector2) -> Control:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	_viewport.push_input(motion, true)
	return _viewport.gui_get_hovered_control()


# ------------------------------------------------------------- walking a family

func _a_family_is_walked_by_its_faces() -> void:
	var start := &""
	for id: StringName in GameState.people:
		var p := GameState.get_person(id)
		if not p.children_ids.is_empty() and GameState.get_person(p.father_id) != null:
			start = id
	_screen.reveal(start)
	var sheet := _sheet()
	sheet.set_stage(DetailSheet.Stage.HALF)
	sheet.set_chip(&"about")
	await _wait(0.3)
	var kin: Array = _screen._people_source.kin(start)
	var p := GameState.get_person(start)
	check_eq(kin[0]["id"], p.father_id, "the father's face comes first")
	check_eq(kin[0]["caption"], "父", "and says so")
	for child_id in p.children_ids:
		check(kin.any(func(one: Dictionary) -> bool: return one["id"] == child_id), "every child is there")
	(sheet._kin.get_child(0) as Button).pressed.emit()
	await _frames(3)
	check_eq(sheet.subject_id, p.father_id, "a face opens whose it is")
	check_eq([sheet.stage, sheet.chip], [DetailSheet.Stage.HALF, &"about"], "at the same height and chip")
	check_eq(_screen._graph.selected_id, p.father_id, "and the chart goes with it")
	check_eq(_screen.current_focus()["person"], p.father_id, "which is what the shell is told")

	# Being brought back by the shell restores how it was read.
	var focus: Dictionary = _screen.current_focus()
	_screen.reveal(start)
	sheet.set_stage(DetailSheet.Stage.PEEK)
	await _wait(0.3)
	_screen.focus_on(focus)
	await _wait(0.3)
	check_eq([sheet.subject_id, sheet.stage, sheet.chip], [p.father_id, DetailSheet.Stage.HALF, &"about"],
		"coming back restores who, how high and which chip")
	# What it does not know it lets pass.
	_screen.focus_on({"tab": "lineage", "settlement": &"stl_01"})
	_screen.focus_on({"tab": "lineage", "person": &"per_nobody"})
	check_eq(sheet.subject_id, p.father_id, "a focus on nothing here changes nothing")


## Every step once closed the sheet, brought it back low and pulled it up again,
## with the chart of every head there ever was laid out in between.
func _the_sheet_stays_up_from_face_to_face() -> void:
	var sheet := _sheet()
	var closed := [0]
	var count := func() -> void: closed[0] += 1
	sheet.closed.connect(count)
	for stage: int in [DetailSheet.Stage.HALF, DetailSheet.Stage.FULL]:
		_screen.reveal(_ruler())
		sheet.set_stage(stage)
		await _wait(0.3)
		var top := sheet.offset_top
		for step in 3:
			var from := sheet.subject_id
			(sheet._kin.get_children().filter(func(c: Node) -> bool: return not c.is_queued_for_deletion())[0] as Button) \
				.pressed.emit()
			check(sheet.subject_id != from, "a face opens somebody else")
			for frame in 6:
				check_near(sheet.offset_top, top, 1.0, "and the sheet does not move while it does")
				await _frames(1)
		check(_screen._graph.is_kin_focus(), "on their own chart")
	# To a house and back, by the rows and buttons that name one.
	_screen.focus_on({"tab": "lineage", "org": GameState.get_person(sheet.subject_id).house_org_id,
		"stage": DetailSheet.Stage.HALF})
	check_eq(closed[0], 0, "nor is it ever closed")
	sheet.closed.disconnect(count)
	# Somebody named elsewhere is shown on the chart, however high the sheet was left.
	sheet.set_stage(DetailSheet.Stage.FULL)
	await _wait(0.3)
	_screen.focus_on({"tab": "lineage", "person": _ruler()})
	await _wait(0.3)
	check_eq(sheet.stage, DetailSheet.Stage.PEEK, "a follow from another screen opens low")
	# Leaving somebody's chart is to the heads of houses, not to everybody.
	_screen._show_house_tree(GameState.organizations_of_kind(Organization.OrgKind.HOUSE)[0].org_id)
	_screen._toggle_scope()
	_screen.reveal(_ruler())
	_screen._jump_to_root()
	check(_screen._graph.spine_mode, "the world's chart is of the heads, whatever a family's was set to")


func _back_undoes_one_thing() -> void:
	_screen.reveal(_ruler())
	_sheet().set_stage(DetailSheet.Stage.FULL)
	await _wait(0.3)
	_screen._offer_names()
	check(_screen.go_back(true) and not _screen._results.visible, "back closes a list first, whatever is kept")
	check(not _screen.go_back(true), "a record that was followed to is the shell's to leave")
	check(_screen.go_back(false) and _sheet().visible, "then it lowers the sheet")
	check_eq(_sheet().stage, DetailSheet.Stage.PEEK, "all the way")
	check(_screen.go_back(false) and not _sheet().visible, "then closes it")
	check(not _screen.go_back(false), "and has nothing more to undo")
	check_eq(_screen.current_focus(), {}, "nor anything to say it is showing")


# ------------------------------------------------------------- finding somebody

func _search_says_what_it_found() -> void:
	_screen._show_all_people()
	await _frames(2)
	var ruler := GameState.get_person(_ruler())
	_screen._run_search(ruler.given_name)
	check(_screen._results.visible, "a search opens its list")
	check(_rows().any(func(b: Button) -> bool: return _words_of(b).contains(ruler.full_name)), "with whoever was meant")
	_screen._run_search("だれでもない者")
	check(_screen._results.visible and _rows().is_empty(), "a search that finds nobody still answers")
	check(_words_of(_screen._results_list).contains("見つからない"), "by saying so")
	_screen._search.text = ""
	_screen._run_search("")
	check_gt(float(_rows().size()), 3.0, "with nothing typed, the names a reader is after are offered")

	# A house in service is not on the chart as it opens; chosen, it must be.
	# (Whoever was followed on the way here may have been of such a house, which
	# lays them all out.)
	_screen._house_source.include_retainers = false
	_screen._show_houses()
	var servant: Organization = null
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.RETAINER:
			servant = house
	check(servant != null, "there should be a house in service")
	check(not _screen._graph._positions.has(servant.org_id), "which the chart leaves out")
	_screen._run_search(servant.display_name)
	_rows()[0].pressed.emit()
	await _frames(3)
	check(_screen._graph._positions.has(servant.org_id), "until it is looked for")
	check(not _screen._results.visible and _sheet().visible, "and then it is open")
	_screen._house_source.include_retainers = false

	# By what somebody was called.
	_screen._show_all_people()
	for id: StringName in GameState.people:
		var called := Biography.epithet_of(id)
		if called != "":
			check(_screen._people_source.search(called).has(id), "「%s」 should be found by that name" % called)
			break


func _rows() -> Array:
	return _screen._results_list.get_children().filter(func(c: Node) -> bool: return c is Button)


func _words_of(node: Node) -> String:
	var out := ""
	if node is Label:
		out += (node as Label).text
	for child in node.get_children():
		out += _words_of(child)
	return out


func _the_hall_is_come_back_to() -> void:
	if Greatness.all().is_empty():
		return
	_screen._show_greats()
	await _frames(3)
	check(_screen._hall.visible, "the hall should be showing")
	var words := _words_of(_screen._hall_rows)
	for entry in Greatness.all():
		check(words.contains(Biography.as_it_turned_out(entry)), "each remembered as their own record tells it")
	check(not words.contains("なお続いている") and not words.contains("なお根付いている"),
		"and nothing said to be so still that was only so then")
	var who := StringName(Greatness.all()[0]["person_id"])
	_screen.reveal(who)
	_screen._from_hall = true
	await _frames(2)
	check(_screen.go_back(false), "back closes the record")
	check(_screen._hall.visible, "and is in the hall again")


# ----------------------------------------------------------------- the charts

func _a_persons_chart_can_be_read() -> void:
	var source := GenealogySource.new()
	var most := 0
	var total := 0
	var asked := 0
	var ids: Array = GameState.people.keys()
	for i in range(0, ids.size(), 7):
		var rows := LineageGraphView.kin_scope(source, ids[i])
		most = maxi(most, rows.size())
		total += rows.size()
		asked += 1
		var p := GameState.get_person(ids[i])
		check(rows.has(ids[i]), "somebody stands on their own chart")
		for child_id in p.children_ids:
			check(rows.has(child_id) and int(rows[child_id]) > int(rows[ids[i]]), "over their children")
		for parent_id: StringName in [p.father_id, p.mother_id]:
			if GameState.get_person(parent_id) != null:
				check(rows.has(parent_id) and int(rows[parent_id]) < int(rows[ids[i]]), "and under their parents")
	check(most <= 140, "nobody's chart should hold more than can be read: %d" % most)
	check(float(total) / asked < 70.0, "and most far less: %.0f" % (float(total) / asked))

	# Taken back along the line it reaches the source, a few cards at a time.
	var latest: StringName = ids[-1]
	var view := LineageGraphView.new()
	view.size = Vector2(720, 900)
	view.source = source
	view.focus_on_kin(latest)
	var cards := view._positions.size()
	var presses := 0
	view.selected_id = &""
	while view.can_reach_back() and presses < 40:
		var top := latest
		for step in view._kin_line:
			top = source.line_parent(top)
		view.reach_back()
		check(Rect2(Vector2.ZERO, view.size).encloses(Rect2(view.to_screen(view._positions[top]), view._card * view.view_zoom)),
			"whoever stood at the top is brought to where they can be seen")
		view._light_the_line()
		var lit := {}
		for i: int in view._lit:
			lit[view._edges[i][1]] = view._edges[i][0]
		var up := latest
		for step in view._kin_line:
			var above := source.line_parent(up)
			if above == &"":
				break
			check(lit.has(up) and (lit[up] == above or view._partner_of.get(lit[up], &"") == above),
				"the line that is followed back is the one that is lit, though nobody is picked out")
			up = above
		presses += 1
		check(view._positions.size() - cards <= LineageGraphView.KIN_STEP * 3, "each press adds a few cards")
		cards = view._positions.size()
	check_gt(float(presses), 2.0, "somebody born late has a long line")
	check(presses < 40, "which has a beginning")
	var walk := latest
	while source.line_parent(walk) != &"":
		walk = source.line_parent(walk)
	check(view._positions.has(walk), "and the chart gets there")
	view.free()


## One family's chart with its households: a few heads at a time, never wide.
func _a_familys_chart_can_be_read() -> void:
	var count := {}
	for id: StringName in GameState.people:
		var home := GameState.get_person(id).house_org_id
		count[home] = int(count.get(home, 0)) + 1
	var houses := GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false).filter(
		func(h: Organization) -> bool: return int(count.get(h.org_id, 0)) > 0 and not GameState.leader_roll(h.org_id).is_empty())
	houses.sort_custom(func(a: Organization, b: Organization) -> bool:
		return count[a.org_id] > count[b.org_id] if count[a.org_id] != count[b.org_id] else String(a.org_id) < String(b.org_id))
	# (How large the largest is depends on the course this seed's world took.)
	check_gt(float(count[houses[0].org_id]), 120.0, "there should be a great family")
	var graph: LineageGraphView = _screen._graph
	for house: Organization in houses.slice(0, 12):
		_screen._show_house_tree(house.org_id)
		if not _screen._is_wide():
			_screen._toggle_scope()
		var tree: HouseGenealogySource = _screen._house_tree_source
		var most := 0
		var head := GameState.get_current_leader(house.org_id)
		if head != null and head.house_org_id == house.org_id:
			check(graph._positions.has(head.person_id), "%s: whoever leads it is there" % house.display_name)
			for child_id in head.children_ids:
				if GameState.get_person(child_id).house_org_id == house.org_id:
					check(graph._positions.has(child_id), "with their children")
		check(graph._positions.size() <= 40, "%s opens with few: %d" % [house.display_name, graph._positions.size()])
		check(graph._bounds.size.x <= 720.0 * 6, "%s is not wide: %.0f" % [house.display_name, graph._bounds.size.x])
		while _screen._reach_button.visible and most < 40:
			var before := graph._positions.size()
			_screen._reach_button.pressed.emit()
			check(graph._positions.size() > before, "each press goes further back")
			most += 1
		check(most < 40, "until there is no further")
		check_eq(tree._all_heads().filter(func(id: StringName) -> bool: return not graph._positions.has(id)), [],
			"and then every head is there")
		# With every head drawn most are four or five screens across; now and then a
		# family of twenty heads who all married out of the way comes to ten or so.
		check(graph._bounds.size.x <= 720.0 * 12, "%s still is not wide: %.0f" % [house.display_name, graph._bounds.size.x])
		_screen._toggle_scope()
	_screen._show_all_people()
	await _frames(2)


func _the_charts_say_what_they_are() -> void:
	_screen._show_institutions()
	await _frames(2)
	var words: Array = _screen._graph._headings.map(func(h: Array) -> String: return h[0])
	check_eq(words, ["政体", "ギルド", "派閥", "信仰"], "each tree of institutions says what it is a tree of")
	_screen._show_houses()
	await _frames(2)
	check(_screen._graph._headings.is_empty(), "the one tree of the houses needs no heading")
	if not Doctrines.all().is_empty():
		_screen._show_doctrines()
		await _frames(2)
		var legend: String = _screen._focus_note.text
		for d in Doctrines.all():
			check(legend.contains(Doctrines.derivation_label(d.derivation)), "every way a thought was born is in the legend")
			check(legend.contains((DoctrineLineageSource.DERIVATION_COLOURS[d.derivation] as Color).to_html(false)),
				"with the colour of its line")
	# What a card says has to fit beside its shield and its fold button.
	var font := _screen.get_theme_default_font()
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		var text: String = _screen._house_source.sublabel(house.org_id)
		check(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x <= 336.0 - 98.0 - 46.0,
			"'%s' should fit its card" % text)


func _frames(count: int) -> void:
	for i in count:
		await _host.get_tree().process_frame


func _wait(seconds: float) -> void:
	await _host.get_tree().create_timer(seconds).timeout
