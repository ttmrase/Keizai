extends Spec

## The 年表 says what the record says: every state and faith once, for exactly as
## long as it stood; every reign, war, calamity and creed at its own years; and
## the same whether it was read as history happened or all at once afterwards.

const SLOT := 9


func run() -> void:
	for world_seed: int in [42, 1207]:
		_check_a_world(world_seed)
	_check_nobles_through_time()
	_check_read_as_it_happens()
	_check_reading_changes_nothing()
	_check_told_by_hand()
	_check_compacted()
	SaveManager.delete_save(SLOT)
	finish()


func _of(read: Dictionary, group: StringName) -> Array:
	return (read["bands"] as Array).filter(func(b: Dictionary) -> bool: return b["group"] == group)


func _check_a_world(world_seed: int) -> void:
	SimTestHarness.eventful_world(world_seed, 2400)
	var read := Timeline.read()
	var now := SimClock.current_tick
	check_eq(read["now"], now, "a reading should say when it was made")

	for entry: Array in [[&"state", Organization.OrgKind.POLITICAL_SYSTEM], [&"faith", Organization.OrgKind.RELIGION]]:
		var bodies := GameState.organizations_of_kind(entry[1], false)
		var bands := _of(read, entry[0])
		check_eq(bands.size(), bodies.size(), "every %s should have one band" % entry[0])
		for band: Dictionary in bands:
			var org := GameState.get_organization(band["subject"])
			check_eq(band["start"], maxi(0, org.founding_tick), "%s should begin when it was founded" % org.display_name)
			check_eq(band["end"], org.dissolved_tick, "and end when it ended")

	# Nothing overlaps in a row, nothing is outside its group's rows or its time.
	var rows := {}
	for band: Dictionary in read["bands"]:
		var lane := int(band["lane"])
		check(lane >= 0 and lane < int(read["lanes"][band["group"]]), "%s should be in a row of its group" % band["label"])
		check(int(band["start"]) >= 0 and int(band["start"]) <= now, "%s should begin within history" % band["label"])
		check(int(band["end"]) < 0 or int(band["end"]) >= int(band["start"]), "%s should not end before it begins" % band["label"])
		check(not String(band["label"]).is_empty() and not String(band["detail"]).is_empty(), "a band should say what it is")
		var key := "%s/%d" % [band["group"], lane]
		if not rows.has(key):
			rows[key] = []
		rows[key].append(band)
		_check_leads_somewhere(band)
	for key: String in rows:
		if key.begins_with("calamity"):
			continue    # ruptures are moments, and share one row however close they fall
		var row: Array = rows[key]
		row.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return a["start"] < b["start"] if a["start"] != b["start"] else Timeline._until(a) < Timeline._until(b))
		for i in range(1, row.size()):
			check(Timeline._until(row[i - 1]) <= int(row[i]["start"]), "%s and %s overlap in %s"
				% [row[i - 1]["label"], row[i]["label"], key])

	# Reigns: in order, one at a time, inside the life of their state.
	for state: Dictionary in _of(read, &"state"):
		var last := -1
		for reign in Timeline.reigns_of(state["subject"]):
			check(int(reign["start"]) >= last, "reigns should follow one another")
			check(int(reign["start"]) >= int(state["start"]), "and begin after the state does")
			check(int(reign["end"]) >= 0 or int(state["end"]) < 0, "nobody should reign over a state that is gone")
			last = int(reign["end"]) if int(reign["end"]) >= 0 else now
		var at := int(state["start"])
		for segment: Dictionary in state["segments"]:
			check_eq(segment["start"], at, "the forms of a state should follow without a gap")
			at = int(segment["end"])
		check_eq(at, state["end"], "to the end of it")
		# It is called by its form for short; one that fell before its first reckoning
		# never came to have one, and goes by the name it had.
		var had_form: bool = (state["segments"] as Array).any(func(segment: Dictionary) -> bool: return segment["form"] != &"")
		check(not String(state["short"]).is_empty() and (String(state["short"]).length() <= 6 or not had_form),
			"a state should have a short name: %s" % state["short"])
		check(had_form or (int(state["end"]) >= 0 and int(state["end"]) - int(state["start"]) <= SimConfig.POWER_RECALC_EPOCH_TICKS),
			"and any that lasted a form: %s" % state["label"])
	var last_ruler := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	check(last_ruler != null and not _of(read, &"rule").is_empty(), "somebody should have reigned")
	check_eq(_of(read, &"war").size(), HistoryLog.backbone.filter(func(e: HistoryEvent) -> bool:
		return e.event_type == HistoryEvent.EventType.CONFLICT_DECLARED and e.payload.has("war")).size(),
		"every war should have a band")
	var lives := _of(read, &"great")
	for entry in GameState.greats:
		var words := Biography.as_it_turned_out(entry)
		check(lives.any(func(b: Dictionary) -> bool:
			return b["subject"] == StringName(entry["person_id"]) and String(b["detail"]).contains(words)),
			"a great should be remembered as their life tells it: %s" % words)
	for life: Dictionary in lives:
		check(not String(life["detail"]).contains("なお続いている") and not String(life["detail"]).contains("なお根付いている"),
			"and nothing said to be so still that was only so then: %s" % life["detail"])
	check_eq(_of(read, &"war").filter(func(b: Dictionary) -> bool: return int(b["end"]) < 0).size(),
		GameState.world.wars.size(), "open while it is being fought and no longer")
	check_eq(_of(read, &"calamity").filter(func(b: Dictionary) -> bool: return b.has("good")).size(), 2,
		"both calamities of this world should be on it")


## Tapping a band must never lead nowhere.
func _check_leads_somewhere(band: Dictionary) -> void:
	var id: StringName = band["subject"]
	if id != &"":
		check(GameState.get_organization(id) != null or GameState.get_person(id) != null
			or Doctrines.get_doctrine(id) != null, "%s should be about somebody" % band["label"])
	check(HistoryLog.find_event(band["event"]) != null, "%s should begin with an event (%s)" % [band["label"], band["event"]])
	for mark: Dictionary in band["marks"]:
		check(int(mark["tick"]) >= int(band["start"]) and int(mark["tick"]) <= Timeline._until(band),
			"a mark should fall inside its band")


## The families called noble are the ones that are, at every quarter century.
func _check_nobles_through_time() -> void:
	for world_seed: int in [43, 88, 301]:
		SimTestHarness.fresh_world(world_seed)
		GodPowerAPI.set_monster_spawn_rate(1.8)
		for i in 16:
			SimTestHarness.advance(100)
			var standing: Array[String] = []
			for house_id: StringName in Timeline.facts()["noble_order"]:
				var spells := Timeline.noble_spells(house_id)
				if int(spells.back()["end"]) < 0:
					standing.append(String(house_id))
			var truly: Array[String] = []
			for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
				if house.is_noble():
					truly.append(String(house.org_id))
			standing.sort()
			truly.sort()
			check_eq(standing, truly, "the noble houses in year %d of world %d" % [SimClock.year(), world_seed])
			var counts := Timeline.noble_counts()
			check_eq(counts.back().y, truly.size(), "and their number")


func _check_read_as_it_happens() -> void:
	SimTestHarness.fresh_world(73)
	GodPowerAPI.set_monster_spawn_rate(2.2)
	for i in 20:
		SimTestHarness.advance(61)
		Timeline.read()
	var gradually := var_to_bytes(_plain(Timeline.read()))
	Timeline._facts = {}
	check(var_to_bytes(_plain(Timeline.read())) == gradually, "a reading kept up should equal one made at once")
	SaveManager.save_game(SLOT)
	SimTestHarness.fresh_world(5)
	check(var_to_bytes(_plain(Timeline.read())) != gradually, "another world should have another 年表")
	SaveManager.load_game(SLOT)
	check(var_to_bytes(_plain(Timeline.read())) == gradually, "and a loaded one the 年表 it was saved with")


## All but the colours: those are handed out as houses are first seen, which is
## Heraldry's affair and not the same after a load.
func _plain(read: Dictionary) -> Array:
	return [read["now"], read["lanes"], (read["bands"] as Array).map(func(b: Dictionary) -> Dictionary:
		var out := b.duplicate()
		out.erase("colour")
		return out)]


func _check_reading_changes_nothing() -> void:
	SimTestHarness.eventful_world(74, 600)
	var before := var_to_bytes([GameState.to_dict(), RngService.to_dict()])
	Timeline.read()
	Timeline.noble_counts()
	check(var_to_bytes([GameState.to_dict(), RngService.to_dict()]) == before, "reading should leave the world as it was")


## A history written by hand, where every year is known.
func _check_told_by_hand() -> void:
	SimTestHarness.fresh_world(75)
	var realm := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	var houses := GameState.organizations_of_kind(Organization.OrgKind.HOUSE)
	var first := realm.to_dict()

	# A regime overturned, a change of form, and then the state refounded.
	HistoryLog.emit_event(HistoryEvent.EventType.IDEOLOGY_SHIFT, 30, "形が変わった。",
		{"from_form": "kingdom", "to_form": "theocracy"}, realm.org_id)
	HistoryLog.emit_event(HistoryEvent.EventType.POWER_TRANSFER, 40, "体制が覆った。",
		{"regime_change": true}, realm.org_id)
	first["org_id"] = "org_heir"
	first["parent_org_id"] = String(realm.org_id)
	first["founding_tick"] = 60
	first["leader_person_id"] = ""
	HistoryLog.emit_event(HistoryEvent.EventType.SCHISM, 60, "国が改まった。",
		{"organization": first.duplicate(true), "schism_kind": "refounding"}, &"org_heir")
	HistoryLog.emit_event(HistoryEvent.EventType.DISSOLVED, 60, "国が終わった。",
		{"succeeded_by": "org_heir"}, realm.org_id)
	# A breakaway while the heir still stands.
	first["org_id"] = "org_rebel"
	first["parent_org_id"] = "org_heir"
	first["founding_tick"] = 80
	HistoryLog.emit_event(HistoryEvent.EventType.SCHISM, 80, "国が割れた。",
		{"organization": first, "schism_kind": "civil_war"}, &"org_rebel")
	# A war, fought out, and an old quarrel that was never one.
	var war := HistoryLog.emit_event(HistoryEvent.EventType.CONFLICT_DECLARED, 80, "戦が始まった。",
		{"war": {"side_a": "org_heir", "side_b": "org_rebel", "cause": "split"}, "event_name": "試しの乱"}, &"org_heir")
	HistoryLog.emit_event(HistoryEvent.EventType.CONFLICT_RESOLVED, 90, "いさかいが収まった。", {"winner": "x"}, &"org_heir")
	HistoryLog.emit_event(HistoryEvent.EventType.CONFLICT_RESOLVED, 104, "戦が終わった。",
		{"war_id": String(war.event_id), "outcome": "peace"}, &"org_heir")
	# One house reigns twice running, then another.
	for entry: Array in [[62, houses[1]], [70, houses[1]], [90, houses[2]]]:
		var heir: NotableIndividual = GameState.house_members((entry[1] as Organization).org_id)[0 if entry[0] != 70 else 1]
		HistoryLog.emit_event(HistoryEvent.EventType.SUCCESSION, entry[0], "継いだ。",
			{"previous_leader_id": String(GameState.get_organization(&"org_heir").leader_person_id),
			"house": String((entry[1] as Organization).org_id)}, &"org_heir", heir.person_id)
	# A creed taken up and let go.
	var d := Doctrine.new()
	d.doctrine_id = &"doc_t"
	d.name = "試し論"
	GameState.doctrines[d.doctrine_id] = d
	HistoryLog.emit_event(HistoryEvent.EventType.DOCTRINE, 100, "掲げた。",
		{"action": "adopted", "doctrine_id": "doc_t", "polity": "org_heir"}, &"org_heir")
	HistoryLog.emit_event(HistoryEvent.EventType.DOCTRINE, 110, "外した。",
		{"action": "abandoned", "doctrine_id": "doc_t", "polity": "org_heir"}, &"org_heir")
	SimClock.current_tick = 120

	var read := Timeline.read()
	var states := {}
	for band: Dictionary in _of(read, &"state"):
		states[band["subject"]] = band
	check_eq(states[realm.org_id]["end"], 60, "the first state ended when it was replaced")
	check_eq(states[realm.org_id]["marks"].map(func(m: Dictionary) -> int: return m["tick"]), [40],
		"with a mark where its regime was overturned")
	check_eq(states[realm.org_id]["segments"], [{"start": 0, "end": 30, "form": &"kingdom"},
		{"start": 30, "end": 60, "form": &"theocracy"}], "and its two forms")
	check_eq(states[&"org_heir"]["lane"], states[realm.org_id]["lane"], "the state that replaced it carries on its row")
	check(states[&"org_heir"]["lighter"] != states[realm.org_id]["lighter"], "told apart from it by its shade")
	check(states[&"org_rebel"]["lane"] != states[&"org_heir"]["lane"], "the one that broke away has its own")
	var wars := _of(read, &"war")
	check_eq(wars.size(), 1, "the old quarrel is not a war")
	check_eq([wars[0]["start"], wars[0]["end"], wars[0]["war"]], [80, 104, war.event_id], "the war is where it was fought")
	check_eq(wars[0]["label"], "試しの乱", "and goes by the name it was given")
	var rule := _of(read, &"rule").filter(func(b: Dictionary) -> bool: return int(b["start"]) >= 60)
	check_eq(rule.size(), 2, "two reigns of one house are one dynasty")
	check_eq([rule[0]["subject"], rule[0]["start"], rule[0]["end"], rule[0]["marks"].size()],
		[houses[1].org_id, 62, 90, 2], "from its first ruler to its last")
	check_eq([rule[1]["subject"], rule[1]["start"], rule[1]["end"]], [houses[2].org_id, 90, -1], "and then the next")
	var creeds := _of(read, &"creed")
	check_eq([creeds[0]["start"], creeds[0]["end"], creeds[0]["label"]], [100, 110, "試し論"], "the creed while it was held")

	# Somebody moving house afterwards does not move their reign with them.
	var ruler := GameState.get_person(rule[1]["marks"][0]["person"])
	ruler.house_org_id = houses[3].org_id
	check_eq(_of(Timeline.read(), &"rule").back()["subject"], houses[2].org_id, "a reign stays the house's it was taken under")
	(HistoryLog.find_event(rule[1]["event"]).payload as Dictionary).erase("house")
	check_eq(_of(Timeline.read(), &"rule").back()["subject"], houses[3].org_id,
		"an old record that does not say falls back on the house they are of")
	# A name changed is changed everywhere at once.
	houses[1].display_name = "カイメイ家"
	var renamed: Dictionary = _of(Timeline.read(), &"rule").filter(func(b: Dictionary) -> bool: return int(b["start"]) == 62)[0]
	check(String(renamed["label"]).contains("カイメイ"), "a renamed house should be called by its new name")


## Were the log ever compacted, the 年表 would be read again from what is left.
func _check_compacted() -> void:
	SimTestHarness.eventful_world(76, 2300)
	var before := Timeline.read()
	var length := HistoryLog.buffer.size()
	HistoryLog.compact(SimClock.current_tick)
	check(HistoryLog.buffer.size() < length, "the log should have been cut")
	SimTestHarness.advance(40)
	var after := Timeline.read()
	for group: StringName in [&"war", &"great", &"creed"]:
		check(_of(after, group).size() >= _of(before, group).size(), "%s should survive a compaction" % group)
	var gradually := var_to_bytes(_plain(after))
	Timeline._facts = {}
	check(var_to_bytes(_plain(Timeline.read())) == gradually, "and be what a first reading would find")
