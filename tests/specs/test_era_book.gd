extends Spec

## The history book: that a chapter tells what weighed most rather than what came
## first, that it is called after it and never twice the same, that everything it
## says is on the record, and that reading it is all it does.

const YEARS := 600


func run() -> void:
	var before := _a_history()
	var chapters := EraBook.chapters()
	chapters.reverse()
	_check_prose(chapters)
	_check_titles(chapters)
	_check_moments(chapters)
	_check_what_is_told(chapters)
	_check_land(chapters)
	check_eq(_state(), before, "reading the book should change nothing in the world")
	_check_it_is_always_the_same_book(chapters)
	_check_reading_in_pieces(chapters)
	_check_a_rupture_names_its_age()
	_check_a_state_called_as_it_was()
	_check_counting()
	_check_a_quiet_age()
	_check_an_old_record()


func run_in_tree(host: Node) -> void:
	await _check_the_screen(host)
	finish()


## A record from before things had names, or said who led whom, is still told.
func _check_an_old_record() -> void:
	SimTestHarness.eventful_world(7, 300 * SimConfig.TICKS_PER_YEAR)
	for e in HistoryLog.buffer:
		for key: String in ["event_name", "house", "claimant_leader_id", "claimant_org_id", "falls", "motive_cause",
				"motive_since", "motive_root_since", "battles", "attainted", "last_person", "once_ruled", "cause"]:
			e.payload.erase(key)
	GameState.world.annals = []
	WorldMemory.forget()
	var chapters := EraBook.chapters()
	chapters.reverse()
	for c in chapters:
		var text := "".join(c["lines"])
		check(not text.is_empty() and not text.contains("（）") and not text.contains("{"), "still told: %s" % text)
	check(WorldBook.compile().to_text().length() > 3000, "and still makes a book")


## The 時代 page: the way into the book, then a card for every chapter, the newest
## first, put there over as many frames as it takes.
func _check_the_screen(host: Node) -> void:
	SimTestHarness.fresh_world(11)
	SimTestHarness.advance(320 * SimConfig.TICKS_PER_YEAR)
	var page: Control = load("res://ui/screens/ChronicleView.tscn").instantiate()
	host.add_child(page)
	page.open_mode(&"eras")
	check(page._next_chapter >= 0, "a history nobody has read yet is not written in one frame")
	check(LifeIndex._read < HistoryLog.buffer.size(), "nor even read in one")
	for i in 60:
		await host.get_tree().process_frame
	check_eq(page._next_chapter, -1, "but it all comes")
	check_eq(page._list.get_child_count(), EraBook.current_index() + 2, "a card for each chapter under the book's")
	for row in page.find_children("*", "HBoxContainer", true, false):
		if (row as Control).gui_input.get_connections().any(func(c: Dictionary) -> bool:
				return (c["callable"] as Callable).get_method() == &"_on_entry_input"):
			check((row as Control).size.y >= Palette.TOUCH_MIN, "a moment is large enough for a thumb (%d)" % (row as Control).size.y)
	page.open_mode(&"eras")
	check_eq(page._next_chapter, -1, "and is there at once the next time")
	var reader: BookReader = page.open_book()
	check(reader.is_inside_tree(), "the book opens from here")
	reader.sheet.close()
	page.queue_free()
	await host.get_tree().process_frame
	await _check_the_news_of_it(host)


## The news that a chapter has closed does not hold the season up: just after a load
## it waits until the record has been read, and is told all the same.
func _check_the_news_of_it(host: Node) -> void:
	var news := NewsFeed.new()
	host.add_child(news)
	var told: Array[Dictionary] = []
	news.chapter_closed.connect(func(c: Dictionary) -> void: told.append(c))
	WorldMemory.forget()
	var closed := 6 * EraBook.CHAPTER_TICKS
	news._on_tick(closed)
	check(told.is_empty(), "nobody waits for a whole record to be read")
	for i in 90:
		if not told.is_empty():
			break
		await host.get_tree().process_frame
	check_eq(told.size(), 1, "and it is told once")
	if not told.is_empty():
		check_eq(told[0]["number"], 6, "of the chapter that closed")
	news._on_tick(closed)
	check_eq(told.size(), 2, "and at once when all of it has been read")
	news.queue_free()


func _a_history() -> String:
	SimTestHarness.eventful_world(7, YEARS * SimConfig.TICKS_PER_YEAR)
	return _state()


func _state() -> String:
	return var_to_bytes([GameState.to_dict(), RngService.to_dict(), HistoryLog.total_recorded]).hex_encode().sha256_text()


func _check_prose(chapters: Array[Dictionary]) -> void:
	check_eq(chapters.size(), YEARS / EraBook.CHAPTER_YEARS + 1, "a chapter for every fifty years, and one begun")
	var untidy := RegEx.create_from_string("[0-9]\\.[0-9]|\\{|\\}|%[sd]|org_|per_|evt_|doc_|stl_|[A-Za-z]{3,}|。。|、。|、、|<null>")
	for c in chapters:
		var text := "\n".join(c["lines"])
		check(untidy.search(text) == null, "chapter %d should read as prose: %s" % [c["number"], text])
		for line: String in c["lines"]:
			check(line.ends_with("。"), "every paragraph ends: %s" % line)
		if not c["complete"]:
			continue
		check(text.length() >= 180, "chapter %d is told, not noted (%d)" % [c["number"], text.length()])
		check(text.length() <= 800, "and read in under a minute (%d)" % text.length())
		check((c["lines"] as Array).size() >= 3, "in paragraphs")
		check(String(c["gist"]).ends_with("。") and String(c["gist"]).length() <= 130,
			"with a sentence for the headline: %s" % c["gist"])


func _check_titles(chapters: Array[Dictionary]) -> void:
	var seen := {}
	for c in chapters:
		check(not seen.has(c["title"]), "no two chapters are both called %s" % c["title"])
		seen[c["title"]] = true
		check(TimelineCanvas.THEME_COLOURS.has(c["theme"]), "the 年表 has a colour for %s" % c["theme"])
		# What it is called after is in it.
		var named: StringName = EraBook._titles[c["index"]][3]
		var name := EventNames.of_event(HistoryLog.find_event(named))
		if c["complete"] and name != "" and String(c["title"]).contains(name):
			check("".join(c["lines"]).contains(name), "%s should tell of what it is called after" % c["title"])
		if named != &"":
			check((c["moments"] as Array).any(func(e: HistoryEvent) -> bool: return e.event_id == named),
				"and have it among its moments: %s" % c["title"])
		var heading := EraBook.heading(c["index"])
		for key: String in heading:
			check_eq(heading[key], c[key], "a chapter can be named without being told (%s)" % key)


func _check_moments(chapters: Array[Dictionary]) -> void:
	for c in chapters:
		var moments: Array = c["moments"]
		check(moments.size() <= EraBook.MAX_MOMENTS, "a handful at most")
		var least := 1 << 20
		var last := -1
		for e: HistoryEvent in moments:
			check_eq(int(e.tick / EraBook.CHAPTER_TICKS), int(c["index"]), "of this chapter")
			check(e.tick >= last, "in the order they happened")
			last = e.tick
			least = mini(least, EraBook.weight_of(e, EraBook._sort_of(e)))
			check(EraTale.brief(e).length() <= 60 and not EraTale.brief(e).is_empty(), "briefly: %s" % EraTale.brief(e))
		# A quarrel nobody lost by is less than one somebody did.
		var lost := 0
		var drawn := 1 << 20
		for e: HistoryEvent in EraBook.noted()[c["index"]]["quarrel"]:
			if bool(e.payload.get("major", false)):
				continue
			var weight := EraBook.weight_of(e, "quarrel")
			if String(e.payload.get("outcome", "")) == "stalemate":
				drawn = weight
			elif EventNames.of_event(e) != "":
				lost = weight
		check(lost == 0 or drawn == 1 << 20 or drawn < lost, "a drawn quarrel weighs less (%d, %d)" % [drawn, lost])
		# Whatever fell in it is among them, however late in it that was.
		for e: HistoryEvent in EraBook.noted()[c["index"]]["refounded"]:
			check(moments.any(func(m: HistoryEvent) -> bool: return m.tick == e.tick),
				"the fall of a country is one of the moments of its age (%s)" % ChronicleText.year(e.tick))


## A country's fall is told with who did it, what it was called, and who was
## there afterwards.
func _check_what_is_told(chapters: Array[Dictionary]) -> void:
	var falls := 0
	for c in chapters:
		var text := "".join(c["lines"])
		for sort: String in ["refounded", "war"]:
			for e: HistoryEvent in EraBook.noted()[c["index"]][sort]:
				falls += 1
				check(text.contains(EventNames.of_event(e)), "%s is told by its name" % EventNames.of_event(e))
				var by := GameState.get_organization(StringName(e.payload.get("claimant_org_id", "")))
				if by != null:
					check(text.contains(by.short_name()), "with who did it: %s" % by.short_name())
		for e: HistoryEvent in EraBook.noted()[c["index"]]["war"]:
			var head := EraTale._first_of(StringName((e.payload["war"] as Dictionary).get("side_b", "")))
			if not head.is_empty() and int(e.payload["war"].get("start", e.tick)) <= int(head["start"]):
				check(text.contains(GameState.get_person(head["person"]).given_name), "and who was first to head the half that broke away")
		for e: HistoryEvent in EraBook.noted()[c["index"]]["refounded"]:
			var heir := GameState.get_organization(e.subject_org_id)
			check(text.contains(heir.display_name), "and what came of it: %s" % heir.display_name)
			var first := EraTale._first_of(heir.org_id)
			if not first.is_empty() and int(first["start"]) < (int(c["index"]) + 1) * EraBook.CHAPTER_TICKS:
				check(text.contains(GameState.get_person(first["person"]).given_name), "and under whom")
	check(falls >= 2, "this world should have seen countries fall (%d)" % falls)


	_check_who_is_met(chapters)


## Nobody is thrown out of a seat the reader never saw them take, and the count of
## the houses of the first day never drops by one nobody was told of.
func _check_who_is_met(chapters: Array[Dictionary]) -> void:
	var ended := 0
	for c in chapters:
		var text := "".join(c["lines"])
		for e: HistoryEvent in EraBook.noted()[c["index"]]["refounded"]:
			var old := StringName((e.payload["organization"] as Dictionary).get("parent_org_id", ""))
			var fallen := EraTale._reign_at(old, e.tick)
			if fallen.is_empty() or int(fallen["start"]) < int(c["index"]) * EraBook.CHAPTER_TICKS:
				continue
			var name := GameState.get_person(fallen["person"]).given_name
			var deposed := text.find(name + "は座を追われ")
			if deposed >= 0:
				check(text.substr(0, deposed).contains(ChronicleText.year(fallen["start"])) \
					or text.find(name) < deposed, "%s is met before being thrown out: %s" % [name, text])
		for e: HistoryEvent in EraBook.noted()[c["index"]]["house_end"]:
			var house := GameState.get_organization(e.subject_org_id)
			if HouseNaming.founded_uji(house):
				ended += 1
				check(text.contains("%s（%s）" % [house.short_name(), ChronicleText.year(e.tick)]),
					"the end of %s is told" % house.short_name())
		check(text.length() <= 800 or not c["complete"], "and there is still an end to it")
	check(ended >= 3, "this world should have seen old houses end (%d)" % ended)


## The land a chapter says changed hands is land the record gave to somebody.
func _check_land(chapters: Array[Dictionary]) -> void:
	for id: StringName in GameState.world.settlements:
		var told := LandRecord.lords_of(id)
		for held: Array in EraBook.lords(id):
			check(told.any(func(l: Dictionary) -> bool: return l["house"] == held[1] and int(l["tick"]) == int(held[0])),
				"%s of %s in %s is on the record" % [held[1], id, ChronicleText.year(held[0])])
	var changed := chapters.filter(func(c: Dictionary) -> bool: return "".join(c["lines"]).contains("主を替えた土地"))
	check(changed.size() >= 4, "the land changed hands in most ages (%d)" % changed.size())


func _told(chapters: Array[Dictionary]) -> Array:
	return chapters.map(func(c: Dictionary) -> Array: return [c["title"], c["lines"]])


func _check_it_is_always_the_same_book(chapters: Array[Dictionary]) -> void:
	var was := _told(chapters)
	WorldMemory.forget()
	var again := EraBook.chapters()
	again.reverse()
	check_eq(_told(again), was, "written afresh it is the same book")
	# A chapter that is over does not change because the world goes on.
	SimTestHarness.advance(30 * SimConfig.TICKS_PER_YEAR)
	var later := EraBook.chapters()
	later.reverse()
	WorldMemory.forget()
	var fresh := EraBook.chapters()
	fresh.reverse()
	check_eq(_told(later), _told(fresh), "what was kept is what would be written")


func _check_reading_in_pieces(chapters: Array[Dictionary]) -> void:
	SimTestHarness.fresh_world(11)
	SimTestHarness.advance(120 * SimConfig.TICKS_PER_YEAR)
	var whole := _told(EraBook.chapters())
	WorldMemory.forget()
	var pieces := 0
	while not EraBook.read_on(0):
		pieces += 1
	check(pieces > 10, "the record can be read a little at a time (%d)" % pieces)
	check_eq(_told(EraBook.chapters()), whole, "to the same end")
	check(whole != _told(chapters), "and another world is another book")


## One murder is what an age is remembered by only once it is over; a war or a
## fallen country is from the day it happens.
func _check_a_rupture_names_its_age() -> void:
	SimTestHarness.fresh_world(5)
	SimTestHarness.advance(60 * SimConfig.TICKS_PER_YEAR)
	var polity := GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
	var ruler := GameState.get_current_leader(polity.org_id)
	var e := HistoryEvent.new()
	e.event_id = &"evt_try"
	e.event_type = HistoryEvent.EventType.INCIDENT
	e.tick = SimClock.current_tick
	e.subject_org_id = polity.org_id
	e.payload = {"incident_kind": "assassination", "victim_person_id": String(ruler.person_id),
		"body_org_id": String(polity.org_id), "accused_house_id": "", "event_name": "ためしの変"}
	e.description = "国の長が殺された。"
	HistoryLog.buffer.append(e)
	HistoryLog.total_recorded += 1
	check(EraBook.title_of(1) != "ためしの変の時代", "not while there is more of it to come")
	SimClock.current_tick = 2 * EraBook.CHAPTER_TICKS
	check_eq(EraBook.title_of(1), "ためしの変の時代", "an age is remembered by its rupture")
	check("".join(EraBook.chapter(1)["lines"]).contains("ためしの変"), "and tells of it")


## A state goes on under another name once its order has been overturned. What was
## written of it before that stays as it was, kept or written afresh.
func _check_a_state_called_as_it_was() -> void:
	SimTestHarness.fresh_world(5)
	SimTestHarness.advance(110 * SimConfig.TICKS_PER_YEAR)
	var state := GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
	var winner := GameState.organizations_of_kind(Organization.OrgKind.FACTION)[0]
	var was := state.display_name
	var kept: Array = [EraBook.chapter(0)["lines"], EraBook.chapter(1)["lines"]]
	check("".join(kept[1]).contains(was), "the state is named: %s" % [kept[1]])
	var tick := SimClock.current_tick
	HistoryLog.emit_event(HistoryEvent.EventType.POWER_TRANSFER, tick,
		ChronicleText.overturn(state, winner, "議会", GameState.get_current_leader(state.org_id), false),
		{"regime_change": true, "legitimacy_basis": "theocratic", "decision_structure": "assembly",
			"axis_shift": {"secular_theocratic": 1.0, "militarism_pacifism": 1.0, "centralization": -1.0},
			"depose_ruler": false, "claimant_org_id": String(winner.org_id), "ground": "議会"}, state.org_id)
	check(state.display_name != was, "it has another name now: %s" % state.display_name)
	SimTestHarness.advance(4)
	check_eq([EraBook.chapter(0)["lines"], EraBook.chapter(1)["lines"]], kept, "what was kept of its youth is as it was")
	WorldMemory.forget()
	check_eq([EraBook.chapter(0)["lines"], EraBook.chapter(1)["lines"]], kept, "and so is what is written afresh")
	check_eq(EraBook.state_name(state, tick), was, "it had its old name on the day")
	check_eq(EraBook.state_name(state, tick + 1), state.display_name, "and its new one after")


## つ counts to nine.
func _check_counting() -> void:
	check_eq(EraTale.many(9) + "の地", "9つの地", "nine things")
	check_eq(EraTale.many(10) + "の地", "10の地", "and ten")


## An age on whose every page nothing happened still says who had the country.
func _check_a_quiet_age() -> void:
	SimTestHarness.fresh_world(5)
	var first := EraBook.chapter(0)
	check(not (first["lines"] as Array).is_empty(), "the first day has something to say")
	check(String(first["lines"][0]).begins_with("開闢の年"), "and says it first: %s" % [first["lines"]])
	check_eq(EraBook.chapter(3), {}, "a chapter not begun is no chapter")
	check_eq(EraBook.chapter(-1), {}, "nor is one before the beginning")
