extends Spec

## 因縁: what passed between two houses read as one story — joined by what the
## record already links, told in order, ended when it ends — and the ways the
## reader comes to it.

var _host: Node


func run() -> void:
	_a_quarrel_that_became_two_houses()
	_the_houses_of_a_war()
	_a_thread_keeps_its_beginning()
	_threads_of_a_history()


## Two houses on opposite sides of a war are not at peace.
func _the_houses_of_a_war() -> void:
	SimTestHarness.fresh_world(6203)
	# Short of the first war it comes to by itself.
	SimTestHarness.advance(100)
	var polity := HouseRank.dominant_realm()
	var ruling := CivilWar.ruling_house_of(polity)
	var claimant: Organization = null
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.is_noble() and ruling != null and house.org_id != ruling.org_id:
			claimant = house
			break
	check(claimant != null, "somebody to fight the crown")
	if claimant == null:
		return
	var ids := polity.governs_settlement_ids.duplicate()
	CivilWar.split_country(polity, {"org": claimant, "ground": "実力"},
		{"loyal": ids.slice(0, ids.size() / 2), "rebel": ids.slice(ids.size() / 2), "share": 0.5,
			"forced": false}, PoliticalSystemAxes.LegitimacyBasis.HEREDITARY,
		PoliticalSystemAxes.DecisionStructure.AUTOCRATIC, {}, SimClock.current_tick)
	GameState.world.grudges = []
	Grudges._version += 1
	var saga := Sagas.between(ruling.org_id, claimant.org_id)
	check((saga["beats"] as Array).any(func(beat: Dictionary) -> bool: return beat["label"] == "開戦"),
		"the war is between them")
	check_eq(saga["ending"], "", "which is not over while it is fought")
	check(String(saga["state"]).contains(EventNames.of_id(CivilWar.wars()[0].war_id)),
		"and is how they stand: %s" % saga["state"])


## What a thread began with is still in it when nobody is left to resent it.
func _a_thread_keeps_its_beginning() -> void:
	SimTestHarness.eventful_world(42, 1080)
	Sagas._settle()
	var told := {}
	for g in Grudges.live():
		if String(g["holder"]) == String(g["target"]):
			continue    # somebody's own, for as long as they live
		var key := Sagas._key(StringName(g["holder"]), StringName(g["target"]))
		var recorded: Array = Sagas._pairs.get(key, []).map(func(e: HistoryEvent) -> StringName: return e.event_id)
		for cause: String in g["causes"]:
			check(recorded.has(StringName(cause)), "what is resented is on the record: %s, %s" % [key,
				HistoryLog.find_event(StringName(cause)).description])
		told[key] = Sagas.between(StringName(g["holder"]), StringName(g["target"]))["beats"].size()
	check_gt(told.size(), 3, "a world with grudges in it")
	SimTestHarness.advance(1320)
	var cold := 0
	for key: String in told:
		var pair := key.split("|")
		var saga := Sagas.between(StringName(pair[0]), StringName(pair[1]))
		if saga["heat"] == 0.0:
			cold += 1
		check((saga["beats"] as Array).size() >= int(told[key]), "nothing told is lost: %s" % saga["title"])
	check_gt(cold, 0, "and some of it is long over")


## A house torn over its headship, the loser's line leaving with the quarrel, and
## a grandchild answering it.
func _a_quarrel_that_became_two_houses() -> void:
	SimTestHarness.fresh_world(11)
	var tick := SimClock.current_tick
	var house: Organization = GameState.organizations_of_kind(Organization.OrgKind.HOUSE)[0]
	var blood: Array[NotableIndividual] = []
	for p in GameState.house_members(house.org_id):
		if p.is_adult(tick) and HouseNaming.is_of_the_blood(p, house):
			blood.append(p)
	check_gt(blood.size(), 1, "a house with two to quarrel")
	var winner := blood[0]
	var loser := blood[1]
	var dispute := HistoryLog.emit_event(HistoryEvent.EventType.SUCCESSION, tick, "争いがあった。",
		{"contested": true, "severity": "departure", "loser_id": String(loser.person_id),
			"house": String(house.org_id), "loser_house": String(house.org_id),
			EventNames.KEY: "ためしの争い"}, house.org_id, winner.person_id)
	check(Sagas.of_house(house.org_id).is_empty(), "a quarrel inside one house is not yet between two")
	var rule := SuccessionResolver._succession_schism_rule(house, null)
	var branch := SchismResolver.create_branch(house, rule, tick, loser, "ためしの争い")
	check(branch != null, "the loser founds a house")
	if branch == null:
		return
	var saga := Sagas.between(branch.org_id, house.org_id)
	var beats: Array[Dictionary] = saga["beats"]
	check_eq(beats.size(), 1, "the quarrel and the leaving are one thing told")
	check_eq(saga["a"], house.org_id, "the elder house comes first")
	check_eq(beats[0]["name"], "ためしの争い", "under its name")
	check(String(beats[0]["text"]).contains(branch.display_name), "with where it led")
	check_eq(beats[0]["side"], house.org_id, "the house that kept the seat had the better of it")
	check_eq((beats[0]["people"] as Array)[1]["house"], branch.org_id, "and the loser stood for the new one")
	check_eq((beats[0]["people"] as Array)[1]["of"], house.org_id, "though still of the old one that day")
	check(saga["ending"] == "" and saga["heat"] > 0.0, "it burns")
	check(String(saga["state"]).contains(branch.short_name()), "and says whose grudge it is")
	check(Sagas.of_house(house.org_id).is_empty(), "one blow is not a saga yet")

	# Answered, through the grudge it left.
	var motive := Grudges.between(branch.org_id, house.org_id)
	check_eq(EventNames.root_cause(StringName(motive["cause"])), dispute.event_id, "the grudge goes back to it")
	HistoryLog.emit_event(HistoryEvent.EventType.INTRIGUE, tick + 400, "仕返しをした。",
		{"action": "resolve", "id": "intrigue_test", "outcome": "won",
			"instigator": String(branch.org_id), "target": String(house.org_id),
			"instigator_person": String(loser.person_id), "target_person": String(winner.person_id),
			"motive_kind": motive["kind"], "motive_cause": motive["cause"],
			"motive_root_kind": motive["root_kind"], "motive_root_since": motive["root_since"],
			"falls": []}, branch.org_id, loser.person_id)
	saga = Sagas.between(house.org_id, branch.org_id)
	beats = saga["beats"]
	check_eq(beats.size(), 2, "the answer joins it")
	check_eq(beats[1]["side"], branch.org_id, "and went the other way")
	check(String(saga["summary"]).contains("政争は1度"), "the count is kept: %s" % saga["summary"])
	check_eq(Sagas.of_house(house.org_id).size(), 1, "now it is a saga")
	# The answer to the answer goes back to the first wrong, not only the last.
	var back := Grudges.between(house.org_id, branch.org_id)
	check_eq(EventNames.root_cause(StringName(back["cause"])), dispute.event_id,
		"however many answers there have been")

	# Both logs hold their own copies after a load; nothing is told twice.
	check(SaveManager.save_game(5) and SaveManager.load_game(5), "through a save")
	var again := Sagas.between(house.org_id, branch.org_id)
	check_eq((again["beats"] as Array).size(), 2, "a loaded world tells it the same")
	check_eq(again["title"], saga["title"], "under the same title")
	SaveManager.delete_save(5)

	# One house ends, and with it the grudge.
	var gone := GameState.get_organization(branch.org_id)
	HistoryLog.emit_event(HistoryEvent.EventType.DISSOLVED, SimClock.current_tick, "絶えた。", {}, gone.org_id)
	saga = Sagas.between(house.org_id, gone.org_id)
	check_eq(saga["heat"], 0.0, "nobody is left to resent")
	check(String(saga["ending"]).contains(gone.short_name()), "it ends with the house: %s" % saga["ending"])

	check((Sagas.between(house.org_id, house.org_id)["beats"] as Array).is_empty(), "no house has one with itself")
	check((Sagas.between(&"nobody", house.org_id)["beats"] as Array).is_empty(), "nor with nobody")


func _threads_of_a_history() -> void:
	SimTestHarness.eventful_world(42, 2400)
	var before := var_to_bytes([GameState.to_dict(), RngService.to_dict()]).hex_encode().sha256_text()
	var sagas := Sagas.top(8)
	check_gt(sagas.size(), 3, "six centuries leave more than a few")
	var joined := 0
	for saga in sagas:
		var beats: Array[Dictionary] = saga["beats"]
		check_gt(beats.size(), 1, "a saga is more than one thing")
		check(String(saga["title"]).contains("の因縁（"), "it has a title: %s" % saga["title"])
		check((saga["ending"] == "") or saga["heat"] == 0.0, "what still burns has not ended")
		check(saga["ending"] != "" or saga["state"] != "", "and either way it says how it stands")
		check(not (String(saga["summary"]) + saga["state"] + saga["ending"]).contains("%"), "no slot is left")
		var last := -999999
		var seen := {}
		for beat in beats:
			check(int(beat["tick"]) >= last, "in the order it happened")
			last = int(beat["tick"])
			var e: HistoryEvent = beat["event"]
			check(not seen.has(e.event_id), "each once")
			seen[e.event_id] = true
			check(beat["label"] != "" and beat["text"] != "", "and told")
			for one: Dictionary in beat["people"]:
				check(GameState.get_person(one["person"]) != null, "by people there were")
		# Every wrong a quarrel here answered is here too.
		for beat in beats:
			var cause := String((beat["event"] as HistoryEvent).payload.get("motive_cause", ""))
			if cause != "":
				joined += 1
				check(seen.has(StringName(cause)), "with what it answered: %s" % saga["title"])
	check_gt(joined, 2, "sagas are joined by what quarrels answered")
	check_eq(var_to_bytes([GameState.to_dict(), RngService.to_dict()]).hex_encode().sha256_text(), before,
		"reading them changes nothing")
	# Renamed with the clock stopped, a house has its new name in its story at once.
	var house := GameState.get_organization(sagas[0]["a"])
	check(NamingService.rename_organization(house.org_id, "ヌヌヌ家"), "a house can be renamed")
	check(String(Sagas.top(8)[0]["title"]).contains("ヌヌヌ家"), "and its story says so: %s" % Sagas.top(8)[0]["title"])
	for g in Grudges.live():
		check(not (Sagas.between(Grudges.holder_of(g), StringName(g["target"]))["beats"] as Array).is_empty(),
			"no living grudge is without a story")


# ----------------------------------------------------------------- the screens

func run_in_tree(host: Node) -> void:
	_host = host
	var shell: Control = load("res://ui/main/ObservationShell.tscn").instantiate()
	host.add_child(shell)
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(4)
	await _the_incidents_tab(shell)
	await _the_relations_field(shell)
	await _the_banner(shell)
	shell.queue_free()
	await _frames(2)
	finish()


func _frames(count: int) -> void:
	for i in count:
		await _host.get_tree().process_frame


func _open_sheet() -> Sheet:
	var open := _host.get_tree().get_nodes_in_group(Sheet.GROUP)
	return open.back() if not open.is_empty() else null


func _texts(node: Node) -> String:
	var out := ""
	for label in node.find_children("*", "Label", true, false):
		out += (label as Label).text + "\n"
	return out


## From one house to the other within the tree, the saga over the first goes, and the
## way back finds it again: once, and still remembered when the other has faded.
func _over_the_family_tree(shell: Control, a: StringName, b: StringName) -> void:
	shell.reveal({"tab": "lineage", "org": a})
	await _frames(6)
	var tree: Control = shell._screens["lineage"]
	tree._open_saga(a, b)
	shell.reveal({"tab": "lineage", "org": b})
	await _frames(20)
	check_eq(tree.current_focus().get("org", &""), b, "the tree is on the other house")
	check(_open_sheet() == null, "without the saga that lay over the first")
	tree._open_saga(b, a)
	shell.step_back()
	await _frames(40)
	check_eq(tree.current_focus().get("org", &""), a, "back on the first")
	check_eq(_host.get_tree().get_nodes_in_group(Sheet.GROUP).size(), 1, "with its saga open, once")
	check_eq(tree.current_focus().get("saga", []), [a, b], "and known to be")
	shell._on_dock("lineage")
	await _frames(20)


func _the_incidents_tab(shell: Control) -> void:
	# The oldest quarrel, which the page would not list on its own.
	var oldest: HistoryEvent = null
	for e: HistoryEvent in HistoryLog.backbone:
		if e.event_type == HistoryEvent.EventType.INTRIGUE and EventNames.of_event(e) != "":
			oldest = e
			break
	shell._on_dock("chronicle")
	await _frames(3)
	shell.reveal({"tab": "incidents", "event": oldest.event_id})
	await _frames(8)
	var page: Control = shell._screens["incidents"]
	var scroll: ScrollContainer = page.get_node("Scroll")
	var mark: Control = page._marks.get("event:%s" % oldest.event_id)
	check(mark != null and _texts(mark).contains(EventNames.of_event(oldest)),
		"an old quarrel followed here is listed, by name")
	if mark != null:
		check(absf(mark.global_position.y - scroll.global_position.y) < scroll.size.y * 0.5
			or scroll.scroll_vertical >= int(scroll.get_v_scroll_bar().max_value - scroll.size.y) - 1,
			"and scrolled to")
	check_eq(StringName(page.current_focus().get("event", &"")), oldest.event_id, "the page knows what it shows")
	for label in page.find_children("*", "Label", true, false):
		check((label as Label).get_theme_font_size("font_size") >= Palette.FONT_CAPTION,
			"no text too small to read: %s" % (label as Label).text)

	# Its saga, somebody in it, and back.
	page._open_saga(StringName(oldest.payload["instigator"]), StringName(oldest.payload["target"]))
	await _frames(3)
	var sheet := _open_sheet()
	check(sheet != null and _texts(sheet).contains(EventNames.of_event(oldest)), "its saga opens and tells it")
	var at := scroll.scroll_vertical
	page.reveal_requested.emit(StringName(oldest.payload["instigator_person"]))
	sheet.close()
	await _frames(20)
	check_eq(shell.current_tab(), "lineage", "a face in it leads to the family tree")
	shell.step_back()
	await _frames(8)
	check_eq(shell.current_tab(), "incidents", "and back leads here")
	check(absi(scroll.scroll_vertical - at) <= 2, "to the same place on the page")
	sheet = _open_sheet()
	check(sheet != null and _texts(sheet).contains(EventNames.of_event(oldest)), "with the saga open again")
	# Left by a road beside the sheet rather than through it, there is still one of it.
	shell._status.oracle_requested.emit()
	check(_open_sheet() == null, "leaving the screen puts the saga away")
	await _frames(20)
	shell.step_back()
	await _frames(8)
	check_eq(_host.get_tree().get_nodes_in_group(Sheet.GROUP).size(), 1, "and coming back opens it once")
	shell.go_back()
	await _frames(20)
	check(_open_sheet() == null, "which the back button closes")
	check(page.current_focus().get("saga", []) == [], "and the page forgets")
	await _over_the_family_tree(shell, StringName(oldest.payload["instigator"]), StringName(oldest.payload["target"]))
	shell._on_dock("incidents")
	await _frames(3)

	# What is happening or may be comes before what is over, and a card of what is
	# over is not made twice.
	await page.focus_on({"scroll": 0})
	var order := _texts(page)
	check(order.find("兆し") < order.find("因縁\n") and order.find("四つの破局") < order.find("因縁\n"),
		"what is brewing comes before old quarrels")
	check(order.find("いま\n") == 0 and order.find("因縁\n") < order.find("これまで\n"), "and what is over after that")
	var kept: Dictionary = page._kept.duplicate()
	page._rebuild()
	check_gt(kept.size(), 3, "there are cards of what is over")
	for key: String in kept:
		check(page._kept.get(key) == kept[key] and page._rows.is_ancestor_of(kept[key]),
			"which stay on the page as they are")

	# A house and a war that ended.
	var saga: Dictionary = Sagas.top(1)[0]
	await page.focus_on({"tab": "incidents", "org": saga["b"]})
	check(page._sought() != null, "a house is found on the page")
	for e: HistoryEvent in HistoryLog.backbone:
		if e.event_type == HistoryEvent.EventType.CONFLICT_DECLARED:
			await page.focus_on({"war": e.event_id})
			check(page._sought() != null and _texts(page._sought()).contains(EventNames.of_event(e)),
				"a war is found by its id, long after it ended")
			var split := GameState.get_organization(StringName(e.payload["war"]["side_b"]))
			await page.focus_on({"event": split.origin_event_id, "org": split.org_id})
			check(page._sought() != null, "and by the split that began it")
	await page.focus_on({"event": &"nothing", "org": &"nobody", "war": &"none"})
	check(page._sought() == null, "what is not there is let pass")


func _the_relations_field(shell: Control) -> void:
	shell._on_dock("relations")
	await _frames(4)
	var field: Control = shell._screens["relations"]
	var tried := false
	for g in Grudges.live():
		var holder := Grudges.holder_of(g)
		var target := StringName(g["target"])
		if not field._spots.has(holder) or not field._spots.has(target):
			continue
		for part: float in [0.5, 0.4, 0.6, 0.3, 0.7]:
			var at: Vector2 = (field._spots[holder] as Vector2).lerp(field._spots[target], part)
			var found: Array[StringName] = field._grudge_at(at)
			if found.has(holder) and found.has(target):
				tried = true
				field._on_tapped(at)
				await _frames(3)
				check(_open_sheet() != null and _texts(_open_sheet()).contains(
					Sagas.between(holder, target)["title"]), "a grudge's line opens its saga")
				_open_sheet().close()
				await _frames(20)
				break
		check(field._grudge_at(field._spots[holder]).is_empty(), "a family is still a family")
		field._on_tapped(field._spots[holder])
		await _frames(2)
		check_eq(field._selected_id, holder, "whose record opens")
		field._detail.set_chip(&"grudges")
		await _frames(2)
		var row: Button = null
		for button in field._detail._body.find_children("*", "Button", true, false):
			if row == null and _texts(button).contains(GameState.get_organization(target).formal_name()):
				row = button
		check(row != null, "with a row for whoever it resents")
		if row != null:
			row.pressed.emit()
			await _frames(2)
			check(_open_sheet() != null and _texts(_open_sheet()).contains(Sagas.between(holder, target)["title"]),
				"that opens the saga")
			_open_sheet().close()
			await _frames(20)
		if tried:
			break
	print("    a grudge's line was %s" % ("tapped" if tried else "nowhere clear of a family"))


func _the_banner(shell: Control) -> void:
	var item := {}
	for e: HistoryEvent in HistoryLog.backbone:
		if e.event_type == HistoryEvent.EventType.INCIDENT:
			item = NewsFeed.classify(e)
	check(not item.is_empty(), "the seed has a rupture")
	if item.is_empty():
		return
	shell._news._show_banner(item)
	await _frames(3)
	var told := _texts(shell._news._banner)
	check(told.contains(item["name"] + "\n"), "a rupture takes the screen under its name: %s" % told)
	check(told.contains("年　" + item["label"]), "with what it was above it")
	shell._news._follow_up(item)
	check_eq(_texts(shell._news._banner).count(item["name"]), told.count(item["name"]),
		"what follows does not say it again")
	shell._news._close_banner(0.0)
