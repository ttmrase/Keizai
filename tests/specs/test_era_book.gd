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
	_check_the_greats_of_their_year()
	_check_land(chapters)
	_check_deeds(chapters)
	check_eq(_state(), before, "reading the book should change nothing in the world")
	_check_it_is_always_the_same_book(chapters)
	_check_reading_in_pieces(chapters)
	_check_a_rupture_names_its_age()
	_check_a_state_called_as_it_was()
	_check_a_deed_names_a_quiet_age()
	_check_a_truce_before_it_is_broken()
	_check_whose_first_crown()
	_check_counting()
	_check_a_quiet_age()
	_check_an_old_record()
	_check_an_accession_is_told_once()


func run_in_tree(host: Node) -> void:
	await _check_the_screen(host)
	finish()


## Whoever takes the seat in the season a chapter opens with is told of among its
## reigns, so the opening is about whom they took it from.
func _check_an_accession_is_told_once() -> void:
	SimTestHarness.eventful_world(42, 600 * SimConfig.TICKS_PER_YEAR)
	var tried := 0
	for reign in EraBook.reigns():
		var start := int(reign["start"])
		if start < EraBook.CHAPTER_TICKS:
			continue
		var index := int(start / EraBook.CHAPTER_TICKS)
		var v := EraTale._voice(index, EraBook.noted()[index], true)
		v.from = start
		var before := EraTale._reign_at(reign["state"], start)
		var opening := EraTale._say_scene(v)
		check(not v.known.has(reign["person"]) or before.get("person", &"") == reign["person"],
			"not told in the opening and again in the list: %s" % opening)
		if not before.is_empty() and v.known.has(before["person"]):
			tried += 1
	check_gt(tried, 3, "openings on whoever had the seat until then")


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
	await _check_only_what_changed(host)
	await _check_the_shell_reads_ahead(host)


func _all_there(page: Control) -> void:
	for i in 400:
		if page._next_chapter < 0:
			break
		await page.get_tree().process_frame


## The words of every card on the page, the newest first.
func _cards(page: Control) -> Array[String]:
	var out: Array[String] = []
	for card in page._list.get_children():
		var text := ""
		for label in card.find_children("*", "Label", true, false):
			text += (label as Label).text + "\n"
		out.append(text)
	return out


## Every ten years the page is brought up to date, and only what is told differently
## is written again: the chapter still going on, the one that has just closed, and all
## of them when something in them has been given another name.
func _check_only_what_changed(host: Node) -> void:
	var decade := 10 * SimConfig.TICKS_PER_YEAR
	var page: Control = load("res://ui/screens/ChronicleView.tscn").instantiate()
	host.add_child(page)
	page.open_mode(&"eras")
	await _all_there(page)
	await host.get_tree().process_frame
	page._scroll.scroll_vertical = 900
	await host.get_tree().process_frame
	var at: int = page._scroll.scroll_vertical
	check_gt(at, 0, "there is something to read down")
	var made := [0]
	var count := func(node: Node) -> void:
		if node.get_parent() == page._list:
			made[0] += 1
	host.get_tree().node_added.connect(count)
	for decades in 8:
		var before: Array = page._list.get_children()
		var chapters := EraBook.current_index()
		made[0] = 0
		SimTestHarness.advance(decade)
		await _all_there(page)
		await host.get_tree().process_frame
		var closed := EraBook.current_index() - chapters
		check_eq(made[0], 1 + closed, "in ten years the chapter being written, and one that has closed, get a card")
		var after: Array = page._list.get_children()
		check_eq(after.size(), before.size() + closed, "a card for each chapter")
		for i in range(2, before.size()):
			check(after[i + closed] == before[i], "what was over stands as it was")
		check_eq(page._scroll.scroll_vertical, at, "and the reader where they were")
	# Kept or written afresh, the page says the same.
	var kept := _cards(page)
	var fresh: Control = load("res://ui/screens/ChronicleView.tscn").instantiate()
	host.add_child(fresh)
	fresh.open_mode(&"eras")
	await _all_there(fresh)
	check_eq(_cards(fresh), kept, "a page kept for eighty years should read as one written now")
	fresh.queue_free()
	# Another name for a house is another telling of everything that names it.
	made[0] = 0
	var house := GameState.organizations_of_kind(Organization.OrgKind.HOUSE)[0]
	for one in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if kept.any(func(text: String) -> bool: return text.contains(one.short_name())):
			house = one
	check(NamingService.rename_organization(house.org_id, "ナナシ"), "a house can be named")
	page._rebuild()
	await _all_there(page)
	check_eq(made[0], EraBook.current_index() + 1, "every card is written again after a naming")
	check("".join(_cards(page)).contains("ナナシ"), "and says the new name")
	host.get_tree().node_added.disconnect(count)
	# Another world leaves nothing of this one on the page.
	SimTestHarness.fresh_world(12)
	SimTestHarness.advance(60 * SimConfig.TICKS_PER_YEAR)
	page._rebuild()
	await _all_there(page)
	check_eq(page._list.get_child_count(), 3, "another world has its own chapters and no more")
	page.queue_free()


## The shell reads a long record through before any page asks for it, a little a frame;
## starts over if the world changes meanwhile; and changes nothing by it.
func _check_the_shell_reads_ahead(host: Node) -> void:
	var state := {}
	for ahead: bool in [false, true]:
		SimTestHarness.fresh_world(11)
		SimTestHarness.advance(120 * SimConfig.TICKS_PER_YEAR)
		WorldMemory.forget()
		var shell: Control = null
		if ahead:
			var before := _state()
			shell = load("res://ui/main/ObservationShell.tscn").instantiate()
			host.add_child(shell)
			await host.get_tree().process_frame
			await host.get_tree().process_frame
			check(not shell._record_read, "a record is not read in one frame")
			for i in 400:
				if shell._record_read:
					break
				await host.get_tree().process_frame
			check(shell._record_read, "but it is all read")
			check_eq(LifeIndex._read, HistoryLog.buffer.size(), "the lives in it")
			check_eq(ChroniclePage._turning_cursor.at(), HistoryLog.buffer.size(), "and its turning points")
			check_eq(shell._read_in.keys(), ["map"], "no page's scripts are read while the world is on the screen")
			check_eq(_state(), before, "nothing in the world is changed by it")
		SimTestHarness.advance(40 * SimConfig.TICKS_PER_YEAR)
		var lines := PackedStringArray()
		for e in HistoryLog.buffer:
			lines.append("%s %d %s" % [e.event_id, e.tick, e.description])
		state[ahead] = _state() + "\n".join(lines).sha256_text()
		if shell == null:
			continue
		# Half-way through, another world is there.
		WorldMemory.forget()
		shell._record_read = false
		await host.get_tree().process_frame
		SimTestHarness.fresh_world(12)
		SimTestHarness.advance(60 * SimConfig.TICKS_PER_YEAR)
		check(not shell._record_read, "another world is another record")
		for i in 400:
			if shell._record_read:
				break
			await host.get_tree().process_frame
		check_eq(LifeIndex._read, HistoryLog.buffer.size(), "read to its own end")
		# Under the title there is time for the pages themselves.
		shell.visible = false
		shell._next_page_in = 0.0
		await host.get_tree().process_frame
		await host.get_tree().process_frame
		check_eq(shell._read_in.keys(), ["map", "chronicle"],
			"under the title they are read in, one at a time, from the first not there yet")
		shell._read_a_page_in(1.0)
		shell._read_a_page_in(1.0)
		check_eq(shell._read_in.size(), 2, "the long frame one was read in is not the pause after it")
		shell.show_tab("relations")
		check(shell._read_in.has("relations"), "one a tap came to first is there as well")
		shell.queue_free()
		await host.get_tree().process_frame
	check_eq(state[true], state[false], "a world read ahead has the history it would have had")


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
			for end: HistoryEvent in EraBook.noted()[c["index"]]["peace_made"]:
				if String(end.payload["war_id"]) == String(e.event_id):
					check((c["told"] as Dictionary).has(end.event_id), "a war told to its end is not listed again after the chapter")
		for e: HistoryEvent in EraBook.noted()[c["index"]]["refounded"]:
			var heir := GameState.get_organization(e.subject_org_id)
			check(text.contains(heir.display_name), "and what came of it: %s" % heir.display_name)
			var first := EraTale._first_of(heir.org_id)
			if not first.is_empty() and int(first["start"]) < (int(c["index"]) + 1) * EraBook.CHAPTER_TICKS:
				check(text.contains(GameState.get_person(first["person"]).given_name), "and under whom")
	check(falls >= 2, "this world should have seen countries fall (%d)" % falls)


	_check_who_is_met(chapters)


## Somebody called great is said to have died the year they did, and not to have died
## at all if they had not.
func _check_the_greats_of_their_year() -> void:
	var great := HistoryEvent.new()
	great.event_type = HistoryEvent.EventType.GREATNESS
	great.payload = {"title": "ためしの君"}
	var tried := 0
	for p: NotableIndividual in GameState.people.values():
		# Late in a year, so that the judgement falls in the next.
		if p.death_tick < 400 or p.death_tick % SimConfig.TICKS_PER_YEAR != SimConfig.TICKS_PER_YEAR - 1 or tried >= 5:
			continue
		tried += 1
		great.subject_person_id = p.person_id
		var index := int(p.death_tick / EraBook.CHAPTER_TICKS)
		great.tick = p.death_tick + 2
		var said := EraTale._great(EraTale._voice(index, EraBook.noted()[index], true), great)
		check(said.begins_with("%sに没した" % ChronicleText.year(p.death_tick)), "the year of the death: %s" % said)
		great.tick = p.death_tick - 8
		said = EraTale._great(EraTale._voice(index, EraBook.noted()[index], true), great)
		check(said.begins_with("%s、" % ChronicleText.year(great.tick)) and not said.contains("没"), "called so alive: %s" % said)
		great.tick = p.death_tick + 40
		said = EraTale._great(EraTale._voice(index, EraBook.noted()[index], true), great)
		check(said.begins_with("没後10年を経た%s" % ChronicleText.year(great.tick)), "or long afterwards: %s" % said)
	check_eq(tried, 5, "there are dead enough to try it on")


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


## What people did is in the book, in its own place, and says what the record says.
func _check_deeds(chapters: Array[Dictionary]) -> void:
	var told := 0
	var ages := 0
	for c in chapters:
		var here: Array = EraBook.noted()[c["index"]]["deed"]
		var text := "".join(c["lines"])
		var any := false
		for e: HistoryEvent in here:
			check(not EraTale.brief(e).is_empty() and EraTale.brief(e).length() <= 60, "in a line: %s" % EraTale.brief(e))
			if not (c["told"] as Dictionary).has(e.event_id):
				continue
			told += 1
			any = true
			var p := e.payload
			var place: String = GameState.world.settlements[StringName(p["settlement_id"])].display_name
			check(text.contains(place), "with where it was: %s" % text)
			if p.has("beast"):
				check(text.contains(ChronicleText.beast_short(p["beast"])), "and which beast: %s" % text)
			if DeedTales.is_slaying(e) or p.has("landmark"):
				check(text.contains(GameState.get_person(e.subject_person_id).given_name), "and who did it: %s" % text)
			if DeedTales.is_slaying(e):
				# Whoever went before them is counted, and nobody who did not.
				var taken := DeedTales.toll(DeedTales.before(e))
				var fallen: Array = taken["fallen"]
				if fallen.size() in [1, 2]:
					for f: HistoryEvent in fallen:
						check(text.contains(GameState.get_person(f.subject_person_id).given_name), "with who had fallen to it: %s" % text)
				for village: String in (taken["villages"] as Array) if (taken["villages"] as Array).size() <= 2 else []:
					check(text.contains(village), "and what it had destroyed: %s" % text)
		ages += 1 if any else 0
		# It opens with what it would have opened with had nobody done anything.
		var without := (EraBook.noted()[c["index"]] as Dictionary).duplicate()
		without["deed"] = [] as Array[HistoryEvent]
		var named: StringName = EraBook._titles[c["index"]][3]
		var bare := EraTale.tell(c["index"], without, c["complete"], named)
		check_eq(c["lines"][0], bare["paragraphs"][0], "a deed is never what an age opens with")
		for id: StringName in bare["told"]:
			check((c["told"] as Dictionary).has(id), "nor does it take the room of anything else")
		var beside := (c["moments"] as Array).filter(func(e: HistoryEvent) -> bool: return e.event_type == HistoryEvent.EventType.DEED)
		var others := EraBook._moments(without, named)
		check(beside.size() <= 1 or others.size() + beside.size() <= EraBook.MAX_MOMENTS, "one of its moments at most, where there are others")
		for sort: String in ["war", "refounded", "seceded", "overturned"]:
			for e: HistoryEvent in EraBook.noted()[c["index"]][sort]:
				check((c["told"] as Dictionary).has(e.event_id), "nor does it push out what shook the country")
	print("    %d deeds told of in %d of %d ages" % [told, ages, chapters.size()])
	check(ages >= 1, "monsters and hunger should have left something in the book (%d ages)" % ages)


## An age in which nothing else happened is called after what was built in it or the
## beast that was ended; one that saw a state fall is not. And a state overturned is
## called once by the name it goes on under.
func _check_a_deed_names_a_quiet_age() -> void:
	SimTestHarness.fresh_world(5)
	SimTestHarness.advance(60 * SimConfig.TICKS_PER_YEAR)
	var town: SettlementState = GameState.world.settlements.values()[0]
	var lord := GameState.get_current_leader(town.ruling_house_id)
	for told_of: String in ["quiet", "fall", "after a tower"]:
		var quiet := told_of != "fall"
		WorldMemory.forget()
		var age := EraBook._nothing_noted()
		SimClock.current_tick = 2 * EraBook.CHAPTER_TICKS
		EraBook.read_on()
		EraBook._noted[1] = age
		EraBook._settle()
		var e := HistoryEvent.new()
		e.event_id = &"evt_try"
		e.event_type = HistoryEvent.EventType.DEED
		e.tick = EraBook.CHAPTER_TICKS + 12
		e.subject_org_id = lord.house_org_id
		e.subject_person_id = lord.person_id
		e.payload = {"kind": "build", "settlement_id": String(town.id), "seat": "head", "thing": "bridge", "landmark": "ためし橋",
			"event_name": "ためし橋"}
		e.description = "橋が架かった。"
		HistoryLog._by_id[e.event_id] = e
		age["deed"].append(e)
		if not quiet:
			var fall := HistoryEvent.new()
			fall.event_id = &"evt_fall"
			fall.event_type = HistoryEvent.EventType.INCIDENT
			fall.tick = e.tick + 4
			fall.subject_org_id = GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0].org_id
			fall.payload = {"incident_kind": "uprising", "worst_settlement": String(town.id), "event_name": "ためしの一揆"}
			fall.description = "民が立ち上がった。"
			HistoryLog._by_id[fall.event_id] = fall
			age["incident"].append(fall)
		EraBook._titles[0] = ["ためしの長き治世", "peace", true, &""] if told_of != "after a tower" \
			else ["ためしの塔の建った頃", "bounty", true, e.event_id]
		# With nobody long on the throne in it, and a new faith besides.
		EraBook._reigns = EraBook.reigns().filter(func(r: Dictionary) -> bool: return int(r["start"]) == 0)
		EraBook._reigns[0]["end"] = 1
		var faith := HistoryEvent.new()
		faith.event_id = &"evt_faith"
		faith.event_type = HistoryEvent.EventType.SCHISM
		faith.tick = e.tick + 8
		faith.subject_org_id = GameState.organizations_of_kind(Organization.OrgKind.RELIGION)[0].org_id
		faith.payload = {"schism_kind": "revelation"}
		faith.description = "教えが分かれた。"
		HistoryLog._by_id[faith.event_id] = faith
		age["faith"].append(faith)
		var offers := EraBook._offers(1)
		check(offers.any(func(o: Array) -> bool: return o[1] == "ためし橋の架かった頃"), "what was built is offered: %s" % [offers])
		check_eq(EraBook.title_of(1) == "ためしの一揆の時代", not quiet, "a rising names its age before a bridge does: %s" % EraBook.title_of(1))
		if told_of != "fall":
			check_eq(EraBook.title_of(1) == "ためし橋の架かった頃", told_of == "quiet",
				"a bridge names an age, but not the one after a tower's: %s" % EraBook.title_of(1))
		var text := "".join(EraBook.chapter(1)["lines"])
		check(text.contains("ためし橋") and text.contains(lord.given_name), "and either way it is told of: %s" % text)
		HistoryLog._by_id.erase(&"evt_try")
		HistoryLog._by_id.erase(&"evt_fall")
		HistoryLog._by_id.erase(&"evt_faith")
	WorldMemory.forget()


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
	var told := "".join(EraBook.chapter(2)["lines"])
	check_eq(told.count("以後、この国は%sと呼ばれる。" % state.display_name), 1, "and that is said once: %s" % told)


## An age that opens with a truce being broken tells first of the truce, and of nobody
## else's war; and no body is known by what the chapter has yet to tell of it.
func _check_a_truce_before_it_is_broken() -> void:
	SimTestHarness.fresh_world(5)
	EraBook.read_on()
	var wars: Dictionary = Timeline.facts()["wars"]
	var stories: Array[Dictionary] = []
	for entry: Array in [["evt_again", 90, 100.0, "a", "b", ""], ["evt_truce", 40, 80.0, "b", "a", "evt_first"],
			["evt_other", 50, 80.0, "a", "c", "evt_third"], ["evt_last", 95, 80.0, "a", "b", "evt_fourth"]]:
		var e := HistoryEvent.new()
		e.event_id = StringName(entry[0])
		e.tick = entry[1]
		e.event_type = HistoryEvent.EventType.CONFLICT_RESOLVED if entry[5] != "" else HistoryEvent.EventType.CONFLICT_DECLARED
		e.payload = {"war_id": entry[5]} if entry[5] != "" else {"war": {}}
		HistoryLog._by_id[e.event_id] = e
		wars[entry[5] if entry[5] != "" else entry[0]] = {"start": 0, "end": e.tick, "a": StringName(entry[3]), "b": StringName(entry[4]), "outcome": ""}
		EraTale._offer(stories, EraTale.DEEDS, e.tick, entry[2], Callable(), [e] as Array[HistoryEvent])
	EraTale._open_with(stories)
	check_eq(stories.map(func(s: Dictionary) -> int: return s["part"]),
		[EraTale.OPENING, EraTale.OPENING, EraTale.DEEDS, EraTale.DEEDS], "the truce comes with its breaking, and nothing else does")
	var guild := GameState.organizations_of_kind(Organization.OrgKind.FACTION)[0]
	var fall := HistoryEvent.new()
	fall.event_id = &"evt_fall"
	fall.event_type = HistoryEvent.EventType.CONFLICT_DECLARED
	fall.tick = 20
	fall.payload = {"claimant_org_id": String(guild.org_id), "war": {}}
	EraBook._noted[0]["war"].append(fall)
	var v := EraTale._voice(0, EraBook._noted[0], true)
	check_eq(EraTale._toppled_before(v, guild.org_id, 60), "", "not known by what is still to be told")
	v.broken[fall.event_id] = true
	check(EraTale._toppled_before(v, guild.org_id, 60) != "", "but by what has been")
	EraBook._noted.append(EraBook._nothing_noted())
	check(EraTale._toppled_before(EraTale._voice(1, {}, true), guild.org_id, 260) != "", "in this chapter or an earlier one")
	for id: StringName in [&"evt_again", &"evt_truce", &"evt_other", &"evt_last"]:
		HistoryLog._by_id.erase(id)
	WorldMemory.forget()


## A house whose member already had the seat, having married into it while they ruled,
## does not give the country its head for the first time.
func _check_whose_first_crown() -> void:
	for joined: bool in [false, true]:
		SimTestHarness.fresh_world(5)
		SimTestHarness.advance(60 * SimConfig.TICKS_PER_YEAR)
		var state := GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
		var ruler := GameState.get_current_leader(state.org_id)
		var ended := EraBook.reigns().map(func(r: Dictionary) -> StringName: return GameState.get_person(r["person"]).house_org_id)
		var heir: NotableIndividual = null
		for p in GameState.living_people():
			if heir == null and p.house_org_id != &"" and not ended.has(p.house_org_id) 					and EraBook.years_on_top(p.house_org_id, SimClock.current_tick) == 0:
				heir = p
		var house := GameState.get_organization(heir.house_org_id)
		if joined:
			HouseNaming.adopt_into_house(ruler, house.org_id)
			HistoryLog.emit_event(HistoryEvent.EventType.POWER_TRANSFER, SimClock.current_tick, "引き取られた。",
				{"shelter": true, "person_fate": "taken_in"}, house.org_id, ruler.person_id)
		SimClock.current_tick += 1
		HistoryLog.emit_event(HistoryEvent.EventType.SUCCESSION, SimClock.current_tick, "国の長が替わった。",
			{"previous_leader_id": String(ruler.person_id), "house": String(house.org_id)}, state.org_id, heir.person_id)
		var reign: Dictionary = EraBook.reigns()[-1]
		check_eq(reign["person"], heir.person_id, "somebody new has the seat")
		check_eq(EraTale._first_crown(reign), not joined, "whether %s ever had it" % house.short_name())
		var index := EraBook.current_index()
		var said := EraTale._say_one_reign(EraTale._voice(index, EraBook.noted()[index], true), reign, "")
		if joined:
			check(not said.contains("移った") and not said.contains("初めて"), "it is not said to have passed to them: %s" % said)
			check(said.contains("同じ家の者") or said.contains("先代の"), "but what the two were to each other: %s" % said)
		else:
			check(said.contains("初めて") or said.contains("先代の"), "but a first time is said to be one: %s" % said)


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
