extends Spec

## 世界の書: that it is whole, in order and readable as plain text; that it can be
## written in frames, left half-way and opened again; that the god's part stands
## apart; and that a section somebody adds to it needs to know nothing of how it
## is bound.

func run() -> void:
	SimTestHarness.eventful_world(42, 400 * SimConfig.TICKS_PER_YEAR)
	var before := _state()
	var book := WorldBook.compile()
	_check_the_binding(book)
	_check_the_text(book)
	_check_the_houses(book)
	_check_the_reigns(book)
	_check_one_name_for_one_thing(book)
	_check_frames(book)
	check_eq(_state(), before, "writing the book should change nothing in the world")
	_check_a_section_of_ones_own()
	_check_the_gods_ledger()
	_check_the_lives()
	_check_a_world_just_begun()


func run_in_tree(tree: Node) -> void:
	await _check_the_reader(tree)
	finish()


func _state() -> String:
	return var_to_bytes([GameState.to_dict(), RngService.to_dict(), Oracle.to_dict(),
		HistoryLog.total_recorded]).hex_encode().sha256_text()


func _titles(book: WorldBook) -> Array:
	return book.sections.map(func(s: Dictionary) -> String: return s["title"])


func _check_the_binding(book: WorldBook) -> void:
	check(book.is_finished(), "it should come to an end")
	check_near(book.progress(), 1.0, 0.0001, "and know it")
	var titles := _titles(book)
	check_eq(titles[0], WorldCode.title_of(GameState.world), "it opens with the name of the world")
	for i in 8:
		check(String(titles[i + 1]).begins_with("第%d章　" % (i + 1)), "then the ages in order: %s" % titles[i + 1])
		check(String(titles[i + 1]).ends_with(EraBook.title_of(i)), "by their names")
	var order := ["列伝", "歴代の治世", "諸家の系譜", "国々の系譜", "地誌", "因縁の記", "神の記録", "奥付"]
	var last := 0
	for title: String in order:
		check(titles.has(title), "it has %s" % title)
		check(titles.find(title) > last, "in its place")
		last = titles.find(title)
	for section in book.sections:
		check_eq(section.get("apart", false), section["title"] == "神の記録", "only the god's part stands apart")
		check(not (section["paragraphs"] as Array).is_empty(), "%s says something" % section["title"])


func _check_the_text(book: WorldBook) -> void:
	var text := book.to_text()
	var untidy := RegEx.create_from_string("[0-9]\\.[0-9]|\\{|\\}|%[sd]|org_|per_|evt_|doc_|stl_|。。|、。|<null>|Callable|\\[|\\]")
	var found := untidy.search(text)
	check(found == null, "nothing but words: %s" % (text.substr(maxi(0, found.get_start() - 30), 80) if found != null else ""))
	check(text.contains(WorldCode.of_world()), "with the code to begin it again")
	check(text.contains("＊　＊　＊"), "and the god's part set off")
	for section in book.sections:
		check(text.contains(WorldBook.text_of(section)), "%s is in it as it would be copied alone" % section["title"])
	check(text.length() > 5000 and text.length() < 14000, "the length of a sitting (%d)" % text.length())
	# Every noble house of the first day has its fate in it.
	for uji in HouseNaming.all_uji():
		check(text.contains("◆ %s" % HouseNaming.uji_label(uji)), "%s is in the lineages" % HouseNaming.uji_label(uji))
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
		check(text.contains("%s　%d〜" % [polity.formal_name(), ChronicleText.year_of(polity.founding_tick)]),
			"so is %s" % polity.formal_name())
		# One that took another's place says so, and only one that did.
		var before := GameState.get_organization(polity.parent_org_id)
		if before != null:
			var mine: Array = WorldBook._state_lines().filter(func(l: String) -> bool:
				return l.begins_with("%s　%d〜" % [polity.formal_name(), ChronicleText.year_of(polity.founding_tick)]))
			check_eq(String(mine[0]).contains("に代わって興る"), before.dissolved_tick == polity.founding_tick,
				"%s after %s: %s" % [polity.formal_name(), before.formal_name(), mine[0]])


func _check_frames(whole: WorldBook) -> void:
	WorldMemory.forget()
	var book := WorldBook.new()
	var frames := 0
	var early := 0
	var far := 0.0
	var most := 0.0
	while not book.write_on(0):
		frames += 1
		if early == 0 and not book.sections.is_empty():
			early = frames
		check(book.progress() < 1.0, "not done until it is")
		check(book.progress() >= far, "and never further from it than before (%f, %f)" % [far, book.progress()])
		most = maxf(most, book.progress() - far)
		far = book.progress()
	check(most < 0.2 and far > 0.8, "it comes on steadily (%f at most, %f at the end)" % [most, far])
	check(frames > 60, "it is written in many small turns (%d)" % frames)
	check(early > 0 and early < frames, "and can be read from the front before it is finished")
	check_eq(book.to_text(), whole.to_text(), "written in turns it is the same book")
	# Left half-way there is nothing to put away.
	var left := WorldBook.new()
	for i in 20:
		left.write_on(0)
	left = null
	check_eq(WorldBook.compile().to_text(), whole.to_text(), "and one left half-written spoils no other")


## What the packages that add to the book rely on.
func _check_a_section_of_ones_own() -> void:
	var was := WorldBook.SECTIONS.duplicate()
	var plain := func(world: WorldState) -> Dictionary:
		return {"title": "逸話", "paragraphs": ["ある世の話（%d）。" % world.seed, ""]}
	var slow := func(_world: WorldState) -> Array:
		return [{"title": "治世", "under": "余録", "paragraphs": [
			func() -> Array: return [func() -> String: return "あとから書いた段。", {"note": "余白"}]]},
			{"title": "何もない", "paragraphs": [func() -> Array: return []]}, {}]
	WorldBook.SECTIONS.insert(3, plain)
	WorldBook.SECTIONS.insert(4, slow)
	var book := WorldBook.compile()
	WorldBook.SECTIONS = was
	var titles := _titles(book)
	check(titles.has("逸話") and titles.has("治世"), "both are bound in")
	check(titles.find("治世") == titles.find("逸話") + 1, "where they were put")
	check(titles.find("逸話") > titles.find("列伝"), "among the others")
	check(not titles.has("何もない"), "one with nothing to say is left out")
	var tale := book.sections[titles.find("逸話")]
	check_eq(tale["paragraphs"], ["ある世の話（%d）。" % GameState.world.seed], "an empty paragraph is no paragraph")
	check(book.to_text().contains("あとから書いた段。"), "and work put off twice is still done")
	check(book.to_text().contains("【余録】"), "under the part it belongs to")


## Whoever the world calls great is in it, headed anything or not, and what they are
## remembered for is told as it turned out.
func _check_the_lives() -> void:
	SimTestHarness.fresh_world(41)
	SimTestHarness.advance(140 * SimConfig.TICKS_PER_YEAR)
	var plain := GameState.people.values().filter(func(p: NotableIndividual) -> bool:
		return p.role_history.is_empty() and not p.is_alive() and not Greatness.is_great(p.person_id))
	var state := GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
	var who: NotableIndividual = plain[0]
	HistoryLog.emit_event(HistoryEvent.EventType.GREATNESS, SimClock.current_tick, "史に名を刻んだ。",
		{"field": "rule", "title": "ためしの父", "text": "国を開き、その国は120年を経てなお続いている。",
			"basis": [String(state.origin_event_id)]}, who.house_org_id, who.person_id)
	# And more of them than there is room for those who only have a name.
	for i in range(1, 9):
		HistoryLog.emit_event(HistoryEvent.EventType.GREATNESS, SimClock.current_tick, "史に名を刻んだ。",
			{"field": "arms", "title": "ためしの%d" % i, "text": "戦に勝った。", "basis": []}, plain[i].house_org_id, plain[i].person_id)
	SimTestHarness.advance(10 * SimConfig.TICKS_PER_YEAR)
	var text := WorldBook.compile().to_text()
	text = text.substr(text.find("■ 列伝"), text.find("■ 諸家") - text.find("■ 列伝"))
	check(GameState.greats.size() >= 9, "every one of them (%d)" % GameState.greats.size())
	for great: Dictionary in GameState.greats:
		check(text.contains("◆ %s　" % GameState.get_person(StringName(great["person_id"])).full_name),
			"%s has a life in it" % great["title"])
	var began := HistoryLog.find_event(state.origin_event_id)
	var whose := GameState.get_organization(began.subject_org_id)
	check(not text.contains("なお続いている"), "nothing is said to be so still that was only so then")
	check(text.contains("年を経たいまも続いている") if whose.is_active()
		else text.contains("なお続き、%sに倒れた" % ChronicleText.year(whose.dissolved_tick)), "but how it turned out: %s" % text)


## Whoever taught or ruled goes by the name they had then, as in the chapters, and is
## said to be the one who ended with another; a state that still holds a creed goes
## by the name it has now.
func _check_one_name_for_one_thing(book: WorldBook) -> void:
	var titles := _titles(book)
	var thought := WorldBook.text_of(book.sections[titles.find("思想の系譜")])
	var others := 0
	for d in Doctrines.all():
		var founder := d.founder()
		var born := HistoryLog.find_event(d.origin_event_id)
		if founder == null or born == null:
			continue
		var then := EraTale._styled(founder, Biography._house_before(founder, born))
		var said := WorldBook._doctrine(d)
		check(thought.contains(said), "%s is in it" % d.name)
		check(said.contains(then) and said.contains(founder.full_name), "by the name of the day and the last: %s" % said)
		check_eq(said.contains("のちの"), then != founder.full_name, "and two only where there were two: %s" % said)
		others += 1 if then != founder.full_name else 0
		for a: Dictionary in d.adoptions:
			if int(a.get("end", -1)) < 0:
				check(said.contains("%s（%d〜いま）" % [GameState.get_organization(StringName(a["polity"])).display_name,
					ChronicleText.year_of(int(a["start"]))]), "a state is called what it is called now: %s" % said)
	for reign in EraBook.reigns():
		var p := GameState.get_person(reign["person"])
		var crowned := EraTale._styled(p, reign["house"])
		others += 1 if crowned != p.full_name else 0
		check(crowned == p.full_name or WorldBook._named_as_ruler(p) != "", "%s is known by the name they ruled under" % p.full_name)
	print("    %d went by another name later" % others)
	check(WorldBook._title_words(GameState.world)[0].contains("など%sの地" % EraTale.many(GameState.world.settlements.size())), "places are counted")


## A house that gave the country its head is in the lineages though it never held
## land, and one too far down the tree to be set in says whose branch it is.
func _check_the_houses(book: WorldBook) -> void:
	var text := book.to_text()
	for reign in EraBook.reigns():
		var house := GameState.get_organization(reign["house"])
		var line := RegEx.create_from_string("(?m)(^|└ )%s(（.*の分家）)?　[0-9].*国の長" % house.short_name()).search(text)
		check(line != null, "%s, that ruled, is in the lineages" % house.short_name())
	var lines: Array[String] = []
	var above := Organization.new()
	above.display_name = "親家"
	above.founding_tick = 0
	var house := Organization.new()
	house.display_name = "子家"
	house.founding_tick = 0
	WorldBook._branch_lines(lines, house, {}, WorldBook.DEEPEST + 1, above)
	check(lines[0].contains("子家（親家の分家）"), "a deep branch says whose it is: %s" % lines[0])


## Every reign there has been, in the order they came, each with its years and how it
## ended; and nobody who only ruled a house.
func _check_the_reigns(book: WorldBook) -> void:
	var text := WorldBook.text_of(book.sections[_titles(book).find("歴代の治世")])
	var reigns := 0
	for state in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
		var roll := GameState.leader_roll(state.org_id)
		var at := text.find("◆ %s" % state.formal_name())
		check(at >= 0 or roll.is_empty(), "%s has a roll" % state.formal_name())
		for i in roll.size():
			reigns += 1
			var t: RoleTenure = roll[i]["tenure"]
			var next := text.find("第%d代　" % (i + 1), at)
			check(next > at, "number %d comes after the one before" % (i + 1))
			at = next
			var entry := text.substr(at).get_slice("\n\n", 0)
			check(entry.contains((roll[i]["person"] as NotableIndividual).given_name), "by name: %s" % entry)
			check(entry.contains("〜%s" % (ChronicleText.year(t.end_tick) if t.end_tick >= 0 else "いま")), "with the years: %s" % entry)
			check(entry.split("\n").size() == 2 and entry.length() <= 130, "in a line or two (%d): %s" % [entry.length(), entry])
			if t.end_tick < 0:
				check(entry.contains("いまも座に") or entry.contains("日が浅い"), "whoever has it still has it: %s" % entry)
				continue
			var ended := HistoryLog.find_event(t.end_event_id)
			check_eq(entry.contains("座を失った") or entry.contains("座を追われた") or entry.contains("座を譲った"),
				ended.event_type != HistoryEvent.EventType.DEATH, "how it ended: %s" % entry)
	check_eq(text.count("\n第"), reigns, "and no more than there were")


func _check_the_gods_ledger() -> void:
	var empty := "".join(WorldBook._prophecy_lines().filter(func(p: Variant) -> bool: return p is String))
	check(empty.contains("何ひとつ告げなかった"), "a silent god is said to have been silent")
	var town: StringName = GameState.world.settlements.keys()[0]
	GodPowerAPI.trigger_disaster(&"wildfire", town, 1.0)
	Oracle.record = [
		{"id": 2, "text": "10年のうちに、ためしが倒れる", "declared": 900, "resolved": 940, "state": "failed", "sworn": true},
		{"id": 1, "text": "20年のうちに、ためしが栄える", "declared": 800, "resolved": 860, "state": "fulfilled"}]
	var text := WorldBook.compile().to_text()
	Oracle.record = []
	var ledger := text.substr(text.find("■ 神の記録"))
	check(ledger.contains("200年　「20年のうちに、ためしが栄える」と告げた。215年、そのとおりになった。"), "a prophecy and how it fell")
	check(ledger.contains("225年　「10年のうちに、ためしが倒れる」と誓った。235年、果たされぬまま終わった。"), "an oath and how it broke")
	check(ledger.find("200年") < ledger.find("225年"), "oldest first")
	check(ledger.contains("%sに大火" % GameState.world.settlements[town].display_name), "a calamity and where it was sent")
	check(ledger.contains("世のすべてに干魃"), "or that it fell on all")
	check(not text.substr(0, text.find("■ 神の記録")).contains("ためしが栄える"), "and the world is not told of it")


func _check_a_world_just_begun() -> void:
	SimTestHarness.fresh_world(3)
	var book := WorldBook.compile()
	check(book.sections.size() >= 3, "even the first day makes a book")
	check(book.to_text().contains("いま始まったばかり"), "that says so")
	SimTestHarness.advance(5)
	check(WorldBook.compile().is_finished(), "and so does the first year")


## Opened, read from the front, a place kept, copied, closed half-way: and the
## clock stands while it is open.
func _check_the_reader(tree: Node) -> void:
	SimTestHarness.fresh_world(9)
	SimTestHarness.advance(120 * SimConfig.TICKS_PER_YEAR)
	var host := Control.new()
	host.size = Vector2(720, 1300)
	tree.add_child(host)
	SimClock.set_time_scale(1.0)
	var reader := BookReader.open(host)
	check_near(SimClock.time_scale, 0.0, 0.0001, "the clock stands while a book is open")
	reader._process(0.0)
	check(not reader.book.is_finished(), "it is not all written in one frame")
	check(reader._copy_book.disabled, "and cannot be copied whole yet")
	while not reader.book.is_finished():
		reader._process(0.0)
	reader._process(0.0)
	check(not reader._copy_book.disabled, "until it is")
	check(reader.sheet.body.get_child_count() > 0, "there is something on the page")
	check(reader.at == 0 and reader._onward != null and reader._onward.text.contains("第1章"),
		"and the way on at the foot of it, though the next was not written when it was laid out")
	check(not reader._progress.visible, "with nothing left to wait for")
	check(reader._back.disabled, "nothing comes before the first page")
	reader.turn_to(2)
	for i in 3:
		await tree.get_tree().process_frame
	reader.sheet._scroll.scroll_vertical = 40
	var down := reader.sheet.scrolled()
	reader.turn_to(-1)
	check(reader._copy_page.disabled, "the contents are no chapter")
	check_eq(reader._contents.text, "本文へ戻る", "the way back is named")
	reader._contents.pressed.emit()
	check_eq(reader.at, 2, "and leads back to the page left")
	for i in 4:
		await tree.get_tree().process_frame
	check_eq(reader.sheet.scrolled(), down, "where it was left")
	reader.turn_to(reader.book.sections.size() + 5)
	check_eq(reader.at, 2, "there is no page after the last")
	reader.sheet.close()
	for i in 40:
		await tree.get_tree().process_frame
		if not is_instance_valid(reader):
			break
	check_near(SimClock.time_scale, 1.0, 0.0001, "closed, the clock goes on as it was")
	SimClock.set_time_scale(0.0)
	var half := BookReader.open(host)
	half._process(0.0)
	half.sheet.close()
	await tree.get_tree().create_timer(0.4).timeout
	check(not is_instance_valid(half), "closed half-way it is simply gone")
	# Somebody asks for the next turning point with the book open: the shell shuts
	# every sheet, and the book's own shutting must not take the clock from the seek.
	SimClock.running = true
	SimClock.set_process(false)
	SimClock.set_time_scale(1.0)
	var sought := BookReader.open(host)
	SimClock.begin_seek(&"major")
	sought.sheet.close()
	await tree.get_tree().create_timer(0.4).timeout
	check(not is_instance_valid(sought), "the book is shut")
	check(SimClock.seeking, "and the seek goes on")
	SimClock.end_seek("found")
	check_near(SimClock.time_scale, 0.0, 0.0001, "and leaves the clock standing where it ended")
	# One that ends before the book has faded leaves it standing too.
	SimClock.set_time_scale(1.0)
	var brief := BookReader.open(host)
	SimClock.begin_seek(&"major")
	brief.sheet.close()
	SimClock.end_seek("found")
	await tree.get_tree().create_timer(0.4).timeout
	check_near(SimClock.time_scale, 0.0, 0.0001, "however soon that was")
	# Left for another screen, the book is shut and the clock goes on.
	SimClock.set_time_scale(1.0)
	var left := BookReader.open(host)
	host.hide()
	await tree.get_tree().create_timer(0.4).timeout
	check(not is_instance_valid(left), "a book nobody can see is shut")
	check_near(SimClock.time_scale, 1.0, 0.0001, "and the world runs on")
	SimClock.set_time_scale(0.0)
	SimClock.running = false
	SimClock.set_process(true)
	host.queue_free()
