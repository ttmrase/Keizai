extends Spec

## Every name is a way to whoever it names.
##
## Each screen has a sheet or a page of its own full of names, and each name says
## it leads somewhere. Here every one of them is followed, as a finger would, from
## every screen at the size of a phone: it has to lead to whoever it shows (the
## face on it, the name on it, what the row was made for — not merely wherever its
## handler says), land on that screen with that thing open, and one press of back
## has to return the reader to where they stood. A press that does nothing at all
## is a dead link.

## How many links of one sort are followed from one page: the same sort goes
## through the same code.
const OF_A_SORT := 2
## What lies under the shell on a phone.
const PHONE := Vector2i(720, 1400)

var _host: Node
var _viewport: SubViewport
var _shell: Control
var _walked := {}
## The sheets whose every link was come to.
var _followed := {}
var _errors := ScriptErrors.new()


## A walk that dies on a script error stops where it is and lets the spec go on, so
## the links it had yet to follow would pass for followed.
class ScriptErrors extends Logger:
	var said: Array[String] = []

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ErrorType.ERROR_TYPE_SCRIPT:
			said.append("%s:%d %s" % [file, line, rationale if not rationale.is_empty() else code])


func run_in_tree(host: Node) -> void:
	_host = host
	OS.add_logger(_errors)
	ContentRegistry.ensure_loaded()
	SimTestHarness.eventful_world(42, 1200)
	SimClock.set_time_scale(0.0)
	PowerHistory.sample(SimClock.current_tick)
	_shell = load("res://ui/main/ObservationShell.tscn").instantiate()
	_viewport = SubViewport.new()
	_viewport.size = PHONE
	_viewport.gui_embed_subwindows = true
	host.add_child(_viewport)
	_viewport.add_child(_shell)
	_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(4)
	check_eq(Vector2i(_shell.size), PHONE, "the screens are laid out as on a phone")
	_a_quarrel_begins()
	_a_country_has_a_creed()

	_the_dead_have_colours_of_their_own()
	_marriages_are_moves_that_happened()
	await _from_the_tree()
	await _from_the_field()
	await _names_keep_apart()
	await _a_family_is_moved_clear()
	await _the_whole_field_comes_back()
	await _a_finger_finds_a_family()
	await _from_the_ranking()
	await _from_the_map()
	await _from_the_strip_and_the_legend()
	await _from_the_chronicle()
	await _from_the_ages()
	await _from_the_book()
	await _from_the_farewells()
	await _from_what_was_heard()
	await _from_a_story()
	await _from_the_incidents()
	_the_mark_says_what_is_shown()
	await _what_brews_leads_somewhere()
	await _stories_reopen()
	await _a_war_is_news_at_once()
	await _a_war_on_the_timeline()
	await _from_the_headlines()
	await _nothing_is_too_small()

	for tab: String in ["map", "chronicle", "lineage", "relations", "power", "incidents"]:
		check((_walked.get(tab, {}) as Dictionary).size() > 0, "%s should lead somewhere" % tab)
		print("    from %s: %s" % [tab, ", ".join(PackedStringArray(_walked.get(tab, {}).keys()))])
	# The kinds that once went unfollowed without anybody noticing.
	for kind: Array in [["map", "map:settlement"], ["map", "chronicle:settlement+event"], ["map", "lineage:person"],
			["farewell", "map:settlement"], ["farewell", "lineage:person"], ["saga", "chronicle:event"], ["saga", "lineage:person"],
			["lineage", "incidents:org/1"], ["relations", "incidents:org/1"], ["power", "lineage:doctrine"],
			["incidents", "map:settlement+war"], ["chronicle", "incidents:war+event"]]:
		check((_walked.get(kind[0], {}) as Dictionary).has(kind[1]), "%s → %s was followed" % kind)
	for page: Dictionary in WatchSheet.PAGES:
		check(_followed.has("heard:%s" % page["id"]), "the page %s was walked to its end" % page["id"])
	_viewport.queue_free()
	await _frames(2)
	OS.remove_logger(_errors)
	check_eq(_errors.said, [] as Array[String], "nothing broke on the way")
	finish()


# --------------------------------------------------------------------- the walk

## Follows what can be pressed under `where` on a screen that `set_up` has laid
## out, a few of every sort.
func _walk(tab: String, set_up: Callable, where: Callable) -> void:
	await set_up.call()
	await _frames(6)
	var began := Time.get_ticks_msec()
	var count := _links(where.call()).size()
	var sorts := {}
	for i in count:
		var links := _links(where.call())
		if i >= links.size():
			break
		var screen: Control = _shell._screens[tab]
		var said: Array = []
		var wanted := _promised(links[i])
		var words := _words_on(links[i])
		var looked := _looks(screen)
		var listen := func(target: Variant) -> void: said.append(target)
		# Asked first, without going: most of a page is links of the same sort.
		screen.reveal_requested.disconnect(_shell.reveal)
		screen.reveal_requested.connect(listen)
		_press(links[i])
		screen.reveal_requested.disconnect(listen)
		screen.reveal_requested.connect(_shell.reveal)
		if said.is_empty():
			# A fold, a sheet: put back as it was, if it was that. What shows somebody,
			# or says it leads somewhere, has to have led there or opened their story.
			var sheet := _open_sheet()
			if wanted.has("saga"):
				var pair: Array = wanted["saga"]
				check(sheet != null and _texts(sheet).contains(Sagas.between(pair[0], pair[1])["title"]),
					"%s: '%s' opens the story of the two" % [tab, words])
			elif not wanted.is_empty():
				check(false, "%s: '%s' leads nowhere" % [tab, words])
			else:
				await _frames(1)
				check(sheet != null or _looks(screen) != looked, "%s: '%s' does nothing" % [tab, words])
			if _open_sheet() != null or _looks(screen) != looked:
				_shut_sheets()
				await set_up.call()
				await _frames(4)
			continue
		var target: Dictionary = _shell._as_focus(said[0])
		var sort := _sort_of(target)
		sorts[sort] = int(sorts.get(sort, 0)) + 1
		if sorts[sort] > OF_A_SORT:
			continue
		for key: String in wanted:
			if not key in ["stage", "chip", "tab"]:
				check_eq(String(target.get(key, "")), String(wanted[key]), "%s: '%s' leads to the %s it shows" % [tab, words, key])
		check(_is_the_place(target, words), "%s: '%s' leads to the place it names (%s)" % [tab, words, target])
		if wanted.is_empty():
			check(_is_spoken_of(target, words), "%s: '%s' says where it leads (%s)" % [tab, words, target])
		var from: Dictionary = _shell._here()
		var trail: int = _shell._trail.size()
		_shell.reveal(said[0])
		await _frames(10)
		var name := "%s → %s (%s)" % [tab, sort, target]
		check_eq(_shell.current_tab(), String(target["tab"]), "%s opens its screen" % name)
		_check_landed(target, name)
		if _shell._trail.size() > trail:
			_shell.go_back()
			await _frames(12)
			check_eq(_shell.current_tab(), tab, "%s: back returns" % name)
			check_eq(_shell._trail.size(), trail, "%s: in one press" % name)
			var here: Dictionary = _shell._here()
			check(not _shell._names_something(from) or _shell._same_subject(from, here),
				"%s: to what was open (%s, was %s)" % [name, here, from])
		_walked.get_or_add(tab, {})[sort] = true
		_shut_sheets()
		await set_up.call()
		await _frames(6)
	print("      %s: %d links, %d sorts, %.1f s" % [tab, count, sorts.size(), (Time.get_ticks_msec() - began) / 1000.0])


## Whom or what a control shows, as a focus, read off the control itself: what a
## row was made for, or whose face it is. {} if it shows nobody in particular.
func _promised(control: Control) -> Dictionary:
	if control.has_meta(&"leads_to"):
		var to: Variant = control.get_meta(&"leads_to")
		return to if to is Dictionary else {Ways.key_of(to): to}
	if control is PortraitIcon:
		return {"person": (control as PortraitIcon).person_id}
	var faces := control.find_children("*", "PortraitIcon", true, false)
	if control is Button and faces.size() == 1:
		return {"person": (faces[0] as PortraitIcon).person_id}
	# A button that says which screen it leads to leads there for what is open.
	var here: Dictionary = _shell._here()
	if control is Button and (control as Button).text == "家を見る":
		return {"org": GameState.get_person(here["person"]).house_org_id}
	if control is Button and WAYS.has((control as Button).text):
		if here.get("mode", &"") == &"timeline":
			var subject: StringName = _shell._screens["chronicle"]._timeline.canvas.chosen["subject"]
			return {Ways.key_of(subject): subject}
		for key: String in ["person", "org", "doctrine"]:
			if here.has(key):
				return {key: here[key]}
	return {}


const WAYS := ["系譜で見る", "関係で見る", "年代記で読む", "年表で見る", "勢力で見る"]


func _words_on(control: Control) -> String:
	if control is Chip:
		return (control as Chip).word
	return ((control as Button).text if control is Button else "") + _texts(control).replace("\n", "／")


## Whether the words on a link have in them the name of whoever it leads to.
func _is_spoken_of(target: Dictionary, words: String) -> bool:
	var person := GameState.get_person(StringName(target.get("person", "")))
	if person != null:
		return words.contains(person.given_name)
	var org := GameState.get_organization(StringName(target.get("org", "")))
	if org != null and not target.has("event") and not target.has("uji"):
		return words.contains(org.short_name()) or words.contains(org.display_name) \
			or (org.uji_id != &"" and words.contains(HouseNaming.uji_label(org.uji_id))) \
			or BY_READING.any(func(word: String) -> bool: return words.contains(word))
	var doctrine := Doctrines.get_doctrine(StringName(target.get("doctrine", "")))
	return doctrine == null or words.contains(doctrine.name)


## Whether a link that opens a town, and has the name of one on it, has that one's.
func _is_the_place(target: Dictionary, words: String) -> bool:
	var place: SettlementState = GameState.world.settlements.get(StringName(target.get("settlement", "")))
	return place == null or words.contains(place.display_name) \
		or not GameState.world.settlements.values().any(func(s: SettlementState) -> bool: return words.contains(s.display_name))


## Links that are about a state of things rather than about whoever they open.
const BY_READING: Array[String] = ["破門", "暗殺", "王都制圧", "民衆蜂起", "魔物", "国が割れかねない", "跡目の順位", "摂政位",
	"国の長の座"]


## What a screen shows, to tell whether a press changed anything.
func _looks(screen: Control) -> int:
	# What the buttons say counts too: 「見守る」 answers a press by turning into
	# 「見守っている」, and leads nowhere by design.
	var said := ""
	for button in screen.find_children("*", "Button", true, false):
		said += (button as Button).text + "\n"
	return hash([_texts(screen), said, screen.find_children("*", "Control", true, false).size(), screen.current_focus()])


func _sort_of(target: Dictionary) -> String:
	var keys: Array[String] = []
	for key: String in ["mode", "uji", "person", "org", "doctrine", "settlement", "war", "event", "rupture", "overlay"]:
		if target.has(key):
			keys.append(key)
	var org := GameState.get_organization(StringName(target.get("org", "")))
	return "%s:%s%s" % [target["tab"], "+".join(PackedStringArray(keys)),
		"/%d" % org.kind if org != null else ""]


func _check_landed(target: Dictionary, name: String) -> void:
	var screen: Control = _shell._screens[target["tab"]]
	if not screen.has_method("current_focus"):
		return
	var shows: Dictionary = screen.current_focus()
	if bool(target.get("uji", false)) and target["tab"] == "lineage":
		check_eq(screen._house_source.uji_filter, StringName(target["org"]), "%s on that 氏" % name)
	elif target["tab"] == "map" and not target.has("settlement"):
		check(target.has("overlay") or shows.has("settlement"), "%s on some place" % name)
	elif target["tab"] == "incidents" and target.size() > 1:
		check(screen._sought() != null, "%s on its row or card" % name)
	elif _shell._names_something(target):
		check(_shell._same_subject(target, shows), "%s on what it named (%s)" % [name, shows])


## What a finger could press under a node, in order.
func _links(node: Node) -> Array[Control]:
	var out: Array[Control] = []
	if node == null:
		return out
	for child in node.get_children():
		var control := child as Control
		if control == null or not control.visible or control.is_queued_for_deletion():
			continue
		if control is Button:
			# A pill that takes no touch is a word, not a button.
			if not control.text in ["名を改める", "改名", "閉じる", "この地に下す"] \
					and control.mouse_filter != Control.MOUSE_FILTER_IGNORE:
				out.append(control)
			continue
		if not control is ScrollContainer and not control is RichTextLabel and control.gui_input.get_connections().size() > 0 \
				and control.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			out.append(control)
		out.append_array(_links(control))
	return out


func _press(control: Control) -> void:
	if control is Button:
		(control as Button).pressed.emit()
		return
	for down: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = Vector2(20, 20)
		event.global_position = control.global_position + Vector2(20, 20)
		control.gui_input.emit(event)


# ------------------------------------------------------------------ the screens

func _on_tab(tab: String, focus: Dictionary) -> Callable:
	return func() -> void:
		if _shell.current_tab() != tab:
			_shell._on_dock(tab)
		_shell._forget_trail()
		await _frames(2)
		await _shell._screens[tab].focus_on(focus)


func _from_the_tree() -> void:
	var house := _embroiled()
	var ruler := GameState.get_current_leader(HouseRank.dominant_realm().org_id)
	var state := HouseRank.dominant_realm()
	var great := &""
	for entry in Greatness.all():
		great = StringName(entry["person_id"])
	var subjects: Array = [["org", house.org_id], ["person", ruler.person_id], ["org", state.org_id]]
	if great != &"":
		subjects.append(["person", great])
	if not Doctrines.all().is_empty():
		subjects.append(["doctrine", Doctrines.all()[0].doctrine_id])
	for one: Array in subjects:
		var chips: Array[StringName] = [&"about"]
		if one[1] == house.org_id:
			chips.append(&"grudges")
		for chip in chips:
			await _walk("lineage", _on_tab("lineage", {one[0]: one[1], "chip": chip, "stage": DetailSheet.Stage.FULL}),
				func() -> Node: return _shell._screens["lineage"]._detail._body)
		await _walk("lineage", _on_tab("lineage", {one[0]: one[1], "stage": DetailSheet.Stage.HALF}),
			func() -> Node: return _shell._screens["lineage"]._detail._actions)

	# A grudge is a row that opens the story, not a text with names in it.
	await _on_tab("lineage", {"org": house.org_id, "chip": &"grudges", "stage": DetailSheet.Stage.FULL}).call()
	await _frames(6)
	var sheet: DetailSheet = _shell._screens["lineage"]._detail
	var other := _resented_by(house)
	var row: Control = null
	for link in _links(sheet._body):
		if row == null and _promised(link).has("saga") and _texts(link).contains(other.formal_name()):
			row = link
	check(row != null, "whoever is resented has a row")
	if row != null:
		_press(row)
		await _frames(3)
		check(_open_sheet() != null and _texts(_open_sheet()).contains(
			Sagas.between(house.org_id, other.org_id)["title"]), "which opens what lies between the two")
		_open_sheet().close()
		await _frames(20)
	# And the ways offered are those that find something there.
	check(_ways_to(ruler.person_id).has("年代記で読む"), "a life can be read in the chronicle")
	check(_ways_to(state.org_id).has("年表で見る"), "a country stands on the 年表")
	for org: Organization in GameState.organizations.values():
		if org.kind == Organization.OrgKind.HOUSE and not org.is_active():
			check(not _ways_to(org.org_id).has("関係で見る"), "a family that is gone has no place on the field")
			break


func _ways_to(id: StringName) -> Array:
	return Ways.of(id, "lineage").map(func(way: Dictionary) -> String: return way["text"])


## The quarrel is under way before anything is walked, so that the row that says
## so is there to be followed.
func _a_quarrel_begins() -> void:
	var house := _embroiled()
	GameState.world.intrigues = []
	Intrigue._begin(HouseRank.dominant_realm(), house, _resented_by(house), GameState.get_current_leader(house.org_id),
		SimClock.current_tick, RngService.stream(&"intrigue"))
	check_eq(Intrigue.active().size(), 1, "there is a quarrel to read")


func _a_country_has_a_creed() -> void:
	var realm := HouseRank.dominant_realm()
	if Doctrines.creed_of(realm) == null and not Doctrines.all().is_empty():
		Doctrines._adopt(realm, Doctrines.all()[0], SimClock.current_tick, "")
	check(Doctrines.creed_of(realm) != null, "there is a creed to read")


## The 婚姻 chip lists people who went to another house by marrying, each once:
## nobody who left with a branch of their own family, and as 「いま続く」 only those
## of whom both live.
func _marriages_are_moves_that_happened() -> void:
	var rows := 0
	var twice := 0
	var brought := 0
	var behind := 0
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		var founded := HistoryLog.find_event(house.origin_event_id)
		var left_with: Array = founded.payload.get("moved_person_ids", []) if founded != null else []
		var lasting := {}
		var said := {}
		for block in HouseTies.marriages(house):
			if block.get("heading", "") == "縁組で結ばれた家":
				for link: Dictionary in block["links"]:
					said[link["id"]] = int((link["sub"] as String).get_slice("いま続く縁組", 1)) \
						if (link["sub"] as String).begins_with("いま続く縁組") else 0
				continue
			if not block.has("links"):
				continue
			var inward: bool = block["heading"] == "この家に入った者"
			var seen := {}
			for link: Dictionary in block["links"]:
				rows += 1
				var mover := GameState.get_person(link["id"])
				check(not seen.has(mover.person_id), "%s is listed once" % mover.full_name)
				seen[mover.person_id] = true
				var other := mover.birth_house_org_id if inward else mover.house_org_id
				check(other != house.org_id, "%s went from one house to another" % mover.full_name)
				check(not inward or not left_with.has(String(mover.person_id)) or other != house.parent_org_id,
					"%s did not marry into the house they founded" % mover.full_name)
				# Whoever they went to was of that house already: they did not move as well.
				var into := GameState.get_organization(mover.house_org_id)
				var spouses := mover.spouse_ids.map(func(id: StringName) -> NotableIndividual: return GameState.get_person(id))
				check(spouses.any(func(one: NotableIndividual) -> bool: return HouseNaming.is_of_the_blood(one, into) or _moved_by(mover, one) != &""),
					"%s married somebody of that house" % mover.full_name)
				check(int(link["tick"]) >= into.founding_tick, "%s was not of that house before it was founded" % mover.full_name)
				twice += int((link["sub"] as String).contains("再婚"))
				if mover.is_alive() and Demography.living_spouse(mover) != null:
					lasting[other] = int(lasting.get(other, 0)) + 1
		for other: StringName in said:
			check(said[other] <= int(lasting.get(other, 0)), "marriages that go on have two living in them")
		# Nobody is left out: whoever a match brought here, whether the partner was born
		# to the house or had married into it themselves.
		var listed: Array = HouseTies.marriages(house).filter(func(block: Dictionary) -> bool:
			return block.get("heading", "") == "この家に入った者").map(func(block: Dictionary) -> Array:
				return block["links"].map(func(link: Dictionary) -> StringName: return link["id"]))
		for p in GameState.house_members(house.org_id):
			for id in p.spouse_ids:
				if p.birth_house_org_id != &"" and p.birth_house_org_id != house.org_id and not HouseTies._belongs(p, house) \
						and _moved_by(p, GameState.get_person(id)) == house.org_id:
					brought += 1
					var partner := GameState.get_person(id)
					behind += int(not HouseTies._belongs(partner, house))
					check(not listed.is_empty() and listed[0].has(p.person_id), "%s married into %s" % [p.full_name, house.formal_name()])
	check_gt(rows, 50, "there are marriages to read")
	check_gt(brought, 20, "and people brought by them")
	print("    %d brought into a house by a match, %d of them behind somebody who had married in" % [brought, behind])
	print("    %d rows of marriages, %d of them of somebody who married again" % [rows, twice])


## The house a match took somebody to, by the record; &"" if they stayed where they were.
func _moved_by(mover: NotableIndividual, partner: NotableIndividual) -> StringName:
	for e in LifeIndex.events_of_person(mover.person_id):
		if e.event_type == HistoryEvent.EventType.MARRIAGE and e.related_person_ids.has(partner.person_id):
			var before := Biography._house_before(mover, e)
			var after := Biography._goes_to(mover, partner, before, Biography._house_before(partner, e), e.tick)
			return after if after != before else &""
	return &""


func _from_the_field() -> void:
	var house := _embroiled()
	for chip: StringName in [&"standing", &"marriages", &"grudges", &"sagas"]:
		await _walk("relations", _on_tab("relations", {"org": house.org_id, "chip": chip, "stage": DetailSheet.Stage.FULL}),
			func() -> Node: return _shell._screens["relations"]._detail._body)
	await _walk("relations", _on_tab("relations", {"org": house.org_id, "stage": DetailSheet.Stage.HALF}),
		func() -> Node: return _shell._screens["relations"]._detail._actions)
	await _walk("relations", _on_tab("relations", {"org": house.org_id, "stage": DetailSheet.Stage.HALF}),
		func() -> Node: return _shell._screens["relations"]._detail._kin)
	var field: Control = _shell._screens["relations"]
	await _on_tab("relations", {"person": house.leader_person_id}).call()
	check_eq(field._selected_id, house.org_id, "somebody is found by their family")
	field._detail.set_stage(DetailSheet.Stage.HALF)
	check(field.go_back(false) and field._detail.stage == DetailSheet.Stage.PEEK, "back lowers the sheet")
	check(field.go_back(false) and not field._detail.visible, "then closes it")
	check(not field.go_back(false), "and has nothing more to undo")
	field.focus_on({"org": &"nobody"})
	check_eq(field.current_focus(), {}, "nobody is let pass")
	# The lineage sheet and this one say it in the same words.
	var there: Array = OrganizationLineageSource.new()._about_house(house)
	for block in HouseTies.service(house):
		check(there.has(block), "whom a family serves is said once, for both sheets")


## Names on the field do not lie on each other or on anybody else's arms, near or
## far, whoever is chosen.
func _names_keep_apart() -> void:
	var field: Control = _shell._screens["relations"]
	field._detail.close()
	field._frame()
	var nobles := 0
	for id: StringName in field._spots:
		nobles += int(GameState.get_organization(id).is_noble())
	check_gt(nobles, 3, "there are great houses on the field")
	for zoom: float in [field._canvas.view_zoom, 0.5, 0.9, 1.3]:
		for chosen: StringName in [&"", _embroiled().org_id]:
			field._canvas.view_zoom = zoom
			field._selected_id = chosen
			field._settle_lit()
			field._place_names()
			var named := 0
			for i in field._labels.size():
				var a: Dictionary = field._labels[i]
				named += int(GameState.get_organization(a["id"]).is_noble())
				for line: Array in a["lines"]:
					check(line[1] >= Palette.FONT_CAPTION, "a name on the field is large enough to read")
				for j in range(i + 1, field._labels.size()):
					var b: Dictionary = field._labels[j]
					check(not Rect2(a["at"], a["size"]).intersects(Rect2(b["at"], b["size"])),
						"%s and %s are apart at %.2f" % [a["id"], b["id"], zoom])
			check_gt(named, nobles * 0.7, "most of the great houses are named at %.2f" % zoom)
			if chosen != &"":
				check(field._labels.any(func(l: Dictionary) -> bool: return l["id"] == chosen), "and always the chosen one")
	field._selected_id = &""
	field._settle_lit()


## Whoever is chosen ends up between the legend and the sheet, with their ties —
## all of them over a low sheet; over a higher one as many as can be read, the
## nearest first.
func _a_family_is_moved_clear() -> void:
	var field: Control = _shell._screens["relations"]
	await _on_tab("relations", {}).call()
	for chosen in _great_houses():
		for stage: int in [DetailSheet.Stage.PEEK, DetailSheet.Stage.HALF]:
			field.focus_on({"org": chosen, "stage": stage})
			await _wait(0.4)
			# But for one whose nearest tie is a long way off: it is shown with that tie.
			check(field._canvas.view_zoom >= 0.4 or (field._in_sight() as Array).size() == 2,
				"%s is looked at from near enough to read (%.2f)" % [chosen, field._canvas.view_zoom])
			check(field._labels.any(func(l: Dictionary) -> bool: return l["id"] == chosen), "%s has its name" % chosen)
			var clear: Rect2 = field._clear_part()
			var kept: Array = field._in_sight()
			check(kept[0] == chosen and (stage == DetailSheet.Stage.HALF or kept.size() == field._lit.size()),
				"%s is in sight, with all its ties over a low sheet" % chosen)
			check(kept.size() > 1 or field._lit.size() == 1, "and never without any")
			for id: StringName in kept:
				check(clear.has_point(field._canvas.to_screen(field._spots[id])),
					"%s should be in the clear with the sheet at %d" % [id, stage])
	field._detail.close()


func _great_houses() -> Array[StringName]:
	var out: Array[StringName] = []
	for id: StringName in _shell._screens["relations"]._spots:
		if GameState.get_organization(id).is_noble():
			out.append(id)
	return out


## With the sheet away the field has the room again; one the reader has moved by
## hand is left alone until they touch empty ground.
func _the_whole_field_comes_back() -> void:
	var field: Control = _shell._screens["relations"]
	var chosen := _embroiled().org_id
	var empty := Vector2(-4000, -4000)
	for way: String in ["cross", "back", "ground"]:
		field.focus_on({"org": chosen, "stage": DetailSheet.Stage.HALF})
		await _wait(0.4)
		match way:
			"cross":
				field._detail.close()
			"back":
				field.go_back(false)
				await _wait(0.4)
				field.go_back(false)
			"ground":
				field._on_tapped(empty)
		await _wait(0.4)
		check(not field._detail.visible and _shows_the_whole(field), "the whole field comes back (%s)" % way)
	field.focus_on({"org": chosen, "stage": DetailSheet.Stage.HALF})
	await _wait(0.4)
	field._canvas._pan_by(Vector2(70, 40))
	var left: Vector2 = field._canvas.view_offset
	field._detail.close()
	await _wait(0.4)
	check_eq(field._canvas.view_offset, left, "a view moved by hand stays where it was left")
	field._on_tapped(empty)
	await _wait(0.4)
	check(_shows_the_whole(field), "until empty ground is touched")


func _shows_the_whole(field: Control) -> bool:
	var box: Rect2 = field._bounds_of(field._spots.keys())
	var on_screen := Rect2(field._canvas.to_screen(box.position), box.size * field._canvas.view_zoom)
	var clear: Rect2 = field._clear_part()
	return clear.encloses(on_screen) and (on_screen.size.x > clear.size.x - 110.0 or on_screen.size.y > clear.size.y - 110.0)


## However far out the view is, a finger beside a family means the family, and not
## a line that runs to it.
func _a_finger_finds_a_family() -> void:
	var field: Control = _shell._screens["relations"]
	var tried := 0
	for chosen in _great_houses():
		field.focus_on({"org": chosen, "stage": DetailSheet.Stage.HALF})
		await _wait(0.4)
		var zoom: float = field._canvas.view_zoom
		var at: Vector2 = field._spots[chosen]
		for id: StringName in field._spots:
			if id == chosen or not field._lit.has(id):
				continue
			var toward := (at - field._spots[id] as Vector2).normalized()
			var touched: Vector2 = field._spots[id] + toward * 20.0 / zoom
			# Where another family is nearer to the finger, that one is meant.
			if field._spots.keys().any(func(other: StringName) -> bool:
					return other != id and (field._spots[other] as Vector2).distance_to(touched) * zoom <= 20.0):
				continue
			tried += 1
			check_eq(field._house_at(touched), id, "%s is touched beside it, from %.2f" % [id, zoom])
			check(field._grudge_at(touched).is_empty(), "and no line")
	check_gt(tried, 10, "families were touched")
	field._detail.close()
	await _wait(0.4)


func _from_the_ranking() -> void:
	var opened := func() -> Node:
		for child in _shell._screens["power"]._list.get_children():
			if child is PanelContainer and _links(child).size() > 1:
				return child
		return null
	var house := _embroiled()
	var guild := GameState.organizations_of_kind(Organization.OrgKind.GUILD)[0]
	var faith := GameState.organizations_of_kind(Organization.OrgKind.RELIGION)[0]
	for org: Organization in [house, guild, faith]:
		await _walk("power", _on_tab("power", {"filter": org.kind, "org": org.org_id}), opened)
	var state := HouseRank.dominant_realm()
	await _walk("power", func() -> void:
		_shell._screens["power"]._turned.clear()
		await _on_tab("power", {"filter": -1, "org": state.org_id, "card": true}).call(), opened)
	var uji := HouseNaming.uji_house(house).org_id
	await _walk("power", func() -> void:
		await _on_tab("power", {"filter": -2}).call()
		_shell._screens["power"]._expanded = uji
		_shell._screens["power"]._rebuild(), opened)

	# Sent here for a body the page was not showing, it shows it.
	var power: Control = _shell._screens["power"]
	await power.focus_on({"filter": Organization.OrgKind.GUILD})
	await power.focus_on({"org": house.org_id})
	check(power._marks.has(house.org_id) and power._expanded == house.org_id, "a family is found among the guilds")
	check(power.go_back(false) and power._expanded == &"", "back folds it again")
	check(not power.go_back(false), "and then has nothing to undo")
	# In the order of who is rising.
	for id in PowerHistory._series:
		var line := PackedFloat32Array([1, 1, 1, 1, 1, 1])
		line[5] = float(absi(hash(String(id)) % 40))
		PowerHistory._series[id] = line
	power._expanded = &""
	power._growing = true
	power._rebuild()
	var before := INF
	for org_id: StringName in power._marks:
		if GameState.get_organization(org_id).kind == Organization.OrgKind.POLITICAL_SYSTEM:
			continue
		var by := PowerHistory.change(org_id)
		check(by <= before, "whoever has grown most comes first")
		before = by
	power._growing = false


## Every row of the sheet of a place, drawn up to the top with all its lords told:
## what stands there, the beast and who fell to it, the roads, the lost villages.
func _from_the_map() -> void:
	var sheet: RegionSheet = _shell._screens["map"]._detail
	GodPowerAPI.set_monster_spawn_rate(2.2)
	for id: StringName in [_a_storied_place(), GameState.world.settlements.keys()[0]]:
		var opened := func() -> void:
			await _on_tab("map", {"settlement": id, "height": RegionSheet.Height.FULL}).call()
			sheet._unfolded = ["events", "lords", "losses"] as Array[String]
			sheet._stale = true
			sheet.refresh()
		await opened.call()
		await _walk("map", opened, func() -> Node: return sheet._body)
		var s: SettlementState = GameState.world.settlements[id]
		# And each row that names something leads to that very thing.
		for l: Dictionary in s.landmarks:
			await _row_leads(opened, sheet._body, String(l["name"]), {"person": StringName(l["person"])})
		for e in LandRecord.losses_of(id).slice(0, RegionSheet.LOSSES_SHOWN):
			await _row_leads(opened, sheet._body, "失われた%s" % e.payload["village"] if e.payload.has("village") else
				"%s　%s" % [ChronicleText.year(e.tick), e.payload["beast"]], {"event": e.event_id})
		for road in Trade.roads_of(id):
			var other: SettlementState = GameState.world.settlements[road["b"] if road["a"] == id else road["a"]]
			await _row_leads(opened, sheet._body, other.display_name + "\n", {"settlement": other.id})
		for lord in LandRecord.lords_of(id):
			await _row_leads(opened, sheet._body, RegionSheet.lord_line(lord, lord == LandRecord.lords_of(id).back()),
				{"org": lord["house"]})
		var beast := LandRecord.beast_abroad(s)
		if not beast.is_empty():
			await _row_leads(opened, sheet._body, "荒らしている", {"event": StringName(beast["event"])})
			for person: Variant in beast["fell"]:
				await _row_leads(opened, sheet._body, GameState.get_person(StringName(str(person))).full_name,
					{"person": StringName(str(person))})


## A row with these words in it opens what it is about.
func _row_leads(open: Callable, body: Control, words: String, to: Dictionary) -> void:
	await open.call()
	await _frames(2)
	var rows := _links(body).filter(func(link: Control) -> bool: return _texts(link).contains(words))
	check(not rows.is_empty(), "there is a row for '%s'" % words.strip_edges())
	if rows.is_empty():
		return
	var screen: Control = _shell._screens["map"]
	var said: Array = []
	var listen := func(target: Variant) -> void: said.append(target)
	screen.reveal_requested.disconnect(_shell.reveal)
	screen.reveal_requested.connect(listen)
	_press(rows.back())
	screen.reveal_requested.disconnect(listen)
	screen.reveal_requested.connect(_shell.reveal)
	check(not said.is_empty(), "'%s' leads somewhere" % words.strip_edges())
	for target: Variant in said:
		for key: String in to:
			check_eq(String(_shell._as_focus(target).get(key, "")), String(to[key]), "'%s' leads to its %s" % [words.strip_edges(), key])


## The place with most to tell, given whatever this world did not give it: a beast
## still abroad that somebody went after and did not come back from.
func _a_storied_place() -> StringName:
	var best: SettlementState = null
	var most := -1
	for s: SettlementState in GameState.world.settlements.values():
		var tales := s.landmarks.size() * 4 + LandRecord.losses_of(s.id).size()
		if tales > most:
			most = tales
			best = s
	check(not best.landmarks.is_empty(), "something was built in this world")
	var dead := GameState.get_organization(best.ruling_house_id)
	var hunter: NotableIndividual = null
	for p: NotableIndividual in GameState.people.values():
		if not p.is_alive() and p.house_org_id == dead.org_id:
			hunter = p
	var told: Array[HistoryEvent] = HistoryLog.buffer.filter(func(e: HistoryEvent) -> bool: return e.event_type == HistoryEvent.EventType.DEED)
	best.beast = {"name": "黒き獣", "since": SimClock.current_tick - 40, "last": SimClock.current_tick,
		"event": String(told.back().event_id), "fell": [String(hunter.person_id)], "called": false}
	return best.id


## The line of what is brewing at the head of the map, the list behind it, and the
## names in the legend.
func _from_the_strip_and_the_legend() -> void:
	await _on_tab("map", {}).call()
	var map: Control = _shell._screens["map"]
	map._close_detail()
	var strip: PortentStrip = map._portents
	strip.refresh()    # the quarrel this walk begins came after it was last read
	for i in strip._items.size() + 1:
		_shell._on_dock("map")
		await _frames(3)
		var item: Dictionary = strip._items[mini(i, strip._items.size() - 1)]
		if i < strip._items.size():
			strip._index = i
			strip._show()
			_press(strip)
		else:
			# The last of them again, out of the list.
			var sheet := strip.open_list(map)
			await _frames(3)
			var rows := sheet.body.get_children().filter(func(row: Node) -> bool: return _texts(row).contains(item["title"]))
			_press(rows[0])
		await _frames(10)
		var focus := Portents.focus_of(item)
		var name := "the strip's '%s'" % item["title"]
		check_eq(_shell.current_tab(), String(focus["tab"]), "%s opens its screen" % name)
		if focus["tab"] == "map":
			check_eq(map._overlay, 1 if focus.get("overlay", "") == "faith" else 3, "%s asks the map its question" % name)
			map._close_detail()
			continue
		if focus["tab"] != "god":
			_check_landed(focus, name)
		await _back_leads_to("map", name)

	map._on_overlay(0)
	for overlay: int in [0, 1, 2]:
		map._on_overlay(overlay)
		await _frames(2)
		var pills := _links(map._legend)
		if pills.is_empty():
			continue
		_press(pills[0])
		await _frames(2)
		var key: StringName = map._lit
		check(key != &"", "a name in the legend is lit on the map")
		_press(_links(map._legend)[0])
		await _frames(10)
		_check_landed({"tab": "lineage", "org": key}, "the legend's %s" % key)
		await _back_leads_to("map", "the legend")


func _back_leads_to(tab: String, name: String) -> void:
	_shell.go_back()
	await _frames(12)
	check(_shell.current_tab() == tab and _shell._trail.is_empty(), "%s: one press of back returns" % name)


func _from_the_chronicle() -> void:
	await _walk("chronicle", func() -> void:
		_shell._on_dock("chronicle")
		await _frames(2)
		_shell._screens["chronicle"].open_mode(&"turning"),
		func() -> Node: return _shell._screens["chronicle"]._list)
	for id: StringName in [HouseRank.dominant_realm().org_id, _embroiled().org_id]:
		var band := Timeline.band_of(id)
		await _walk("chronicle", _on_tab("chronicle", {"mode": &"timeline", "band": band["event"], "group": band["group"]}),
			func() -> Node: return _shell._screens["chronicle"]._timeline._record)


## Follows every row of a sheet that lies over the shell itself, two of a sort. Such
## a sheet goes where it leads at once, so each is pressed, looked after, and the way
## back taken. What only opens another sheet, or changes this one, may do that.
func _walk_over(kind: String, open: Callable) -> void:
	_shut_sheets()
	_shell._on_dock("map")
	_shell._forget_trail()
	await _frames(4)
	var kept: Array[Dictionary] = Watchlist.entries.duplicate(true)
	var body: Control = open.call()
	await _frames(4)
	var count := _links(body).size()
	check_gt(count, 0, "there is something to press in %s" % kind)
	var sorts := {}
	for i in count:
		if not is_instance_valid(body) or not body.is_inside_tree() or _open_sheet() == null:
			body = open.call()
			await _frames(3)
		var links := _links(body)
		if i >= links.size():
			break
		var link := links[i]
		var words := _words_on(link)
		var wanted := _promised(link)
		var sort: String = link.get_class() + (str(wanted.keys()) if not wanted.is_empty() else (words if link is Button else ""))
		sorts[sort] = int(sorts.get(sort, 0)) + 1
		if sorts[sort] > OF_A_SORT and link is Button:
			continue
		var looked := _state_of(body)
		# Asked before: a press may lay the page out anew, and the pill with it.
		var chosen := link is Button and (link as Button).toggle_mode and _is_chosen(kind, words)
		_press(link)
		await _frames(8)
		var went: bool = _shell.current_tab() != "map" or _shell._names_something(_shell._here())
		var name := "%s: '%s'" % [kind, words]
		if went:
			var here: Dictionary = _shell._here()
			for key: String in wanted:
				if key != "tab":
					check_eq(String(here.get(key, "")), String(wanted[key]), "%s leads to the %s it shows" % [name, key])
			if wanted.is_empty():
				# What it opens may show somebody beside what was named: the state, and who
				# heads it.
				check(["person", "org", "doctrine", "event", "settlement"].any(func(key: String) -> bool:
					return here.has(key) and _is_spoken_of({key: here[key]}, words))
					or here["tab"] == "god" and words.contains("史録"), "%s says where it leads (%s)" % [name, here])
			_walked.get_or_add(kind, {})[_sort_of(here)] = true
			check(_open_sheet() == null, "%s puts the sheet away" % name)
			_shut_sheets()
			_shell.go_back()
			await _frames(10)
			check_eq(_shell.current_tab(), "map", "%s: back returns" % name)
			_shell._screens["map"]._close_detail()
			_shell._on_dock("map")
			_shell._forget_trail()
			await _frames(2)
			continue
		check(wanted.is_empty(), "%s leads nowhere" % name)
		check(_state_of(body) != looked or chosen, "%s does nothing" % name)
		_shut_sheets()
		if Watchlist.entries != kept:
			Watchlist.entries = kept.duplicate(true)
		await _frames(3)
	_shut_sheets()
	await _frames(3)
	_followed[kind] = true
	print("      %s: %d links" % [kind, count])


## The pill of what is on the page already, or of how a switch already stands.
func _is_chosen(kind: String, words: String) -> bool:
	if kind == "heard:watched":
		for entry: Array in WatchSheet.RULERS:
			if entry[1] == words and entry[0] == Watching.rulers_choice():
				return true
	return kind == "heard:memory" and words == WatchSheet.KINDS[0][1]


## Whatever a press on a sheet may change: what is on it, what lies over it, a
## switch, or who is watched.
func _state_of(body: Control) -> int:
	var on := ""
	if is_instance_valid(body) and body.is_inside_tree():
		on = _texts(body)
		for button in body.find_children("*", "Button", true, false):
			on += (button as Button).text
	return hash([on, _host.get_tree().get_nodes_in_group(Sheet.GROUP).size(), Watching.pauses(), Watching.pauses_for_rulers(),
		Watchlist.entries])


## One card of each kind of farewell: whoever came next, the last of a house, and
## the land it left, which opens on the map.
func _from_the_farewells() -> void:
	var by_kind := {}
	for farewell in Farewells.all():
		var said := Farewells.read(farewell)
		var best: Array = by_kind.get(farewell["kind"], [-1])
		var leads: int = (said["after"] as Array).size() \
			+ 4 * int((said["after"] as Array).any(func(one: Dictionary) -> bool: return one.has("focus")))
		if leads > int(best[0]):
			by_kind[farewell["kind"]] = [leads, farewell]
	check(by_kind.has(Farewells.REIGN) and by_kind.has(Farewells.HOUSE), "rulers and houses have gone")
	for kind: StringName in by_kind:
		var farewell: Dictionary = by_kind[kind][1]
		for one: Dictionary in Farewells.read(farewell)["after"]:
			if one.has("focus"):
				var place: StringName = one["focus"]["settlement"]
				check((one["caption"] as String).contains((GameState.world.settlements[place] as SettlementState).display_name),
					"the land it opens is named: %s" % one["caption"])
				check_eq(one["id"], LandRecord.heir_to(place, farewell["subject"]), "and whoever had it next")
		await _walk_over("farewell", func() -> Control: return FarewellSheet.open(_shell, farewell).body)


## 見聞: the news, whoever is watched — one of them gone — and 追憶.
func _from_what_was_heard() -> void:
	Watchlist.watch(_embroiled().org_id)
	Watchlist.watch(HouseRank.dominant_realm().leader_person_id)
	for page: Dictionary in WatchSheet.PAGES:
		await _walk_over("heard:%s" % page["id"], func() -> Control: return WatchSheet.open(_shell, page["id"])._sheet.body)
	for entry: Dictionary in Watchlist.entries.duplicate():
		Watchlist.unwatch(entry["id"])


## The moments under a chapter, on the page of ages.
func _from_the_ages() -> void:
	var chronicle: Control = _shell._screens["chronicle"]
	await _walk("chronicle", func() -> void:
		_shell._on_dock("chronicle")
		await _frames(2)
		chronicle.open_mode(&"eras")
		for i in 600:
			if chronicle._next_chapter < 0:
				break
			await _frames(1),
		func() -> Node: return chronicle._list)
	check_gt(chronicle._list.find_children("*", "HBoxContainer", true, false).filter(func(row: Control) -> bool:
		return row.gui_input.get_connections().size() > 0).size(), 5, "there were moments to follow")


## The contents of 世界の書: every line opens its own page, and the arrows turn it.
func _from_the_book() -> void:
	var reader := (_shell._screens["chronicle"] as Control).call("open_book") as BookReader
	for i in 2000:
		if reader.book.is_finished() and reader._to_lay.is_empty():
			break
		await _frames(1)
	check(reader.book.is_finished(), "the book is written")
	reader.turn_to(-1)
	var titles := reader.book.sections.map(func(s: Dictionary) -> String: return s["title"])
	check_eq(_links(reader.sheet.body).size(), titles.size(), "every section has its line")
	for i in titles.size():
		reader.turn_to(-1)
		await _frames(1)
		var line := _links(reader.sheet.body)[i] as Button
		check(line.text.contains(titles[i]), "%s is in the contents" % titles[i])
		_press(line)
		await _frames(1)
		check_eq(reader.at, i, "its line opens %s" % titles[i])
		check(_texts(reader.sheet.body).contains(titles[i]), "at its page")
	var last := reader.at
	_press(reader._back)
	check_eq(reader.at, last - 1, "‹ turns back")
	_press(reader._on)
	check_eq(reader.at, last, "› turns on")
	reader.sheet.close()
	await _frames(20)


## What passed between two houses: each entry opens its article, and each face the
## person.
func _from_a_story() -> void:
	var house := _embroiled()
	var other := _resented_by(house)
	var pair := [house.org_id, other.org_id]
	var beats: Array = Sagas.between(pair[0], pair[1])["beats"]
	var open := func() -> void: await _on_tab("relations", {"org": house.org_id, "saga": pair}).call()
	_shut_sheets()
	await _wait(0.3)
	await open.call()
	await _frames(4)
	check(_texts(_open_sheet()).contains(Sagas.between(pair[0], pair[1])["title"]), "the story lies open")
	var entries := 0
	var faces := 0
	var count := _links(_open_sheet().body).size()
	for i in count:
		_shut_sheets()
		# A story is put away over a few frames; asked for again before then it is lost.
		await _wait(0.3)
		await open.call()
		await _frames(4)
		var link := _links(_open_sheet().body)[i]
		var wanted := _promised(link)
		var words := _words_on(link)
		if wanted.has("event"):
			entries += 1
		else:
			faces += 1
		if (entries if wanted.has("event") else faces) > 4:
			continue
		_press(link)
		await _wait(0.4)
		var here: Dictionary = _shell._here()
		if wanted.has("event"):
			check_eq(_shell.current_tab(), "chronicle", "'%s' opens in the chronicle" % words)
			check_eq(String(here.get("event", "")), String(wanted["event"]), "at its article")
			var article := HistoryLog.find_event(StringName(here.get("event", "")))
			check(article != null and words.contains(ChronicleText.year(article.tick)), "'%s': of the year it says" % words)
		else:
			check(_shell.current_tab() == "lineage" and _is_spoken_of(here, words), "'%s' leads to them (%s)" % [words, here])
		_walked.get_or_add("saga", {})["chronicle:event" if wanted.has("event") else _sort_of(here)] = true
		_shell.go_back()
		await _frames(12)
		check(_shell.current_tab() == "relations" and _open_sheet() != null, "'%s': and back to the story" % words)
	check_eq(entries, beats.size(), "every entry of a story can be opened")
	_shut_sheets()
	await _wait(0.3)


## The dock is marked by what the 事件 page shows, not by the figure behind the terms
## of a prophecy: something ripe that nothing bars.
func _the_mark_says_what_is_shown() -> void:
	_shell._sync_badges()
	var close := Incidents.pressures().any(func(entry: Dictionary) -> bool:
		return entry["ready"] >= _shell.BADGE_PRESSURE and entry["barred"] == "")
	for i in _shell.TABS.size():
		if _shell.TABS[i]["id"] == "incidents":
			check_eq((_shell._dock.get_child(i)).badge, close, "the mark on 事件")


func _from_the_incidents() -> void:
	await _walk("incidents", _on_tab("incidents", {"scroll": 0}),
		func() -> Node: return _shell._screens["incidents"]._rows)
	# In words: no figure with a sign before it is left on the page.
	var signed := RegEx.create_from_string("[+±-]\\d")
	var page: Control = _shell._screens["incidents"]
	for label in page.find_children("*", "Label", true, false):
		check(signed.search((label as Label).text) == null, "no signed figure: %s" % (label as Label).text)
	var said := _texts(page)
	check(said.contains("仕掛けた側") and said.contains("守る側"), "a quarrel says which side is which")
	for entry: Dictionary in Incidents.pressures():
		check(entry["state"] != "", "every rupture says how it stands")
		check(entry["ready"] >= 1.0 or entry["missing"] != "", "what is short is named while anything is")
		check(entry["ready"] < 1.0 or entry["missing"] == "", "and nothing is when nothing is")
	# A story that is over is told among what is over.
	var over := false
	for child in page._rows.get_children():
		over = over or _texts(child).begins_with("これまで")
		if child is PanelContainer and _texts(child).contains("の因縁"):
			check_eq(_texts(child).contains("終わった因縁"), over, "ended or not, in its half: %s" % _texts(child))


## Every portent that says to go somewhere can be gone to.
func _what_brews_leads_somewhere() -> void:
	var worst: SettlementState = GameState.world.settlements.values()[0]
	worst.unrest = 0.95
	for item in Portents.current(SimClock.current_tick, 100):
		var focus := Portents.focus_of(item)
		_shell._on_dock("god" if focus["tab"] != "god" else "map")
		await _frames(3)
		_shell.reveal(focus)
		await _frames(10)
		check_eq(_shell.current_tab(), String(focus["tab"]), "'%s' opens its screen" % item["title"])
		if focus["tab"] != "god":
			_check_landed(focus, "'%s'" % item["title"])
		if focus.get("settlement", &"") == worst.id:
			check_eq(_shell._screens["map"]._overlay, 3, "a restless land is shown by its unrest")
	_shell._forget_trail()


## A saga left by one of its faces is open again on the way back, on whichever
## screen it was opened.
func _stories_reopen() -> void:
	var house := _embroiled()
	var other := _resented_by(house)
	for tab: String in ["lineage", "relations", "incidents"]:
		await _on_tab(tab, {"org": house.org_id, "saga": [house.org_id, other.org_id]}).call()
		await _frames(4)
		var sheet := _open_sheet()
		check(sheet != null, "a saga opens over %s" % tab)
		if sheet == null:
			continue
		var pressed := false
		for link in _links(sheet.body):
			if not pressed and GameState.get_organization(house.org_id) != null:
				# The two houses come first; what is under them that is no entry is a face.
				if _links(sheet.body).find(link) >= 2 and not _promised(link).has("event"):
					_press(link)
					pressed = true
		await _frames(20)
		check(pressed and _shell.current_tab() == "lineage" and _shell._here().has("person"), "a face in it leads to them")
		_shell.go_back()
		await _frames(12)
		check_eq(_shell.current_tab(), tab, "back leads to %s" % tab)
		check(_open_sheet() != null, "with the saga open")
		if _open_sheet() != null:
			_open_sheet().close()
		await _wait(0.3)


## With the tab open, a war that begins is on it without waiting for anything.
func _a_war_is_news_at_once() -> void:
	await _on_tab("incidents", {"scroll": 0}).call()
	var polity := HouseRank.dominant_realm()
	var claimant := GameState.organizations_of_kind(Organization.OrgKind.FACTION)[0]
	var ids := polity.governs_settlement_ids.duplicate()
	CivilWar.split_country(polity, {"org": claimant, "ground": "議会"},
		{"loyal": ids.slice(0, ids.size() / 2), "rebel": ids.slice(ids.size() / 2), "share": 0.5, "forced": false},
		PoliticalSystemAxes.LegitimacyBasis.ELECTED, PoliticalSystemAxes.DecisionStructure.ASSEMBLY, {},
		SimClock.current_tick)
	_shell._news._close_banner(0.0)
	_shell._news._clear()
	await _frames(4)
	var war: WarState = CivilWar.wars()[0]
	var page: Control = _shell._screens["incidents"]
	check(page._marks.has("war:%s" % war.war_id), "the war has its card")
	CivilWar._battle(war, GameState.get_organization(war.side_a), GameState.get_organization(war.side_b), 0.0,
		SimClock.current_tick)
	check(not war.battles.is_empty(), "and a battle in it")
	_shell._news._close_banner(0.0)
	_shell._news._clear()
	await _walk("incidents", _on_tab("incidents", {"war": war.war_id}),
		func() -> Node: return page._marks.get("war:%s" % war.war_id))


func _a_war_on_the_timeline() -> void:
	for band: Dictionary in Timeline.read()["bands"]:
		if band.has("war"):
			await _walk("chronicle", _on_tab("chronicle", {"mode": &"timeline", "band": band["event"], "group": band["group"]}),
				func() -> Node: return _shell._screens["chronicle"]._timeline._record)
			return
	check(false, "the war has a band")


## 「詳しく見る」 on the card of one event of every kind that has one.
func _from_the_headlines() -> void:
	var seen := {}
	for i in range(HistoryLog.backbone.size() - 1, -1, -1):
		var item := NewsFeed.classify(HistoryLog.backbone[i])
		if int(item["weight"]) < NewsFeed.Weight.NOTABLE or seen.has(item["label"]):
			continue
		seen[item["label"]] = true
		_shell._on_dock("god")
		await _frames(2)
		_shell._news._show_banner(item)
		await _frames(2)
		var name := "the headline %s '%s'" % [item["label"], item["text"]]
		var go: Array = _shell._news._banner.find_children("*", "Button", true, false).filter(
			func(button: Button) -> bool: return button.text == "詳しく見る")
		check_eq(go.size(), 1, "%s leads somewhere" % name)
		if go.is_empty():
			continue
		_press(go[0])
		await _wait(0.3)
		var focus := NewsFeed.focus_of(item)
		check_eq(_shell.current_tab(), String(focus["tab"]), "%s opens its screen" % name)
		# 勢力 has nobody on it who is long dead; news of them is read the day it comes.
		var who := GameState.get_person(StringName(focus.get("person", "")))
		if focus["tab"] != "power" or who == null or who.is_alive():
			_check_landed(focus, name)
		await _back_leads_to("god", name)
	check_gt(seen.size(), 5, "there were headlines of several kinds")
	print("    headlines: %s" % ", ".join(PackedStringArray(seen.keys())))


func _nothing_is_too_small() -> void:
	var house := _embroiled()
	await _on_tab("relations", {"org": house.org_id, "stage": DetailSheet.Stage.HALF}).call()
	await _on_tab("power", {"filter": -1, "org": house.org_id}).call()
	for tab: String in ["relations", "power", "incidents"]:
		var screen: Control = _shell._screens[tab]
		for label in screen.find_children("*", "Label", true, false):
			check((label as Label).get_theme_font_size("font_size") >= Palette.FONT_CAPTION,
				"%s: no text too small to read: %s" % [tab, (label as Label).text])
		for button in screen.find_children("*", "Button", true, false):
			check((button as Button).custom_minimum_size.y >= Palette.TOUCH_MIN,
				"%s: '%s' is large enough to touch" % [tab, (button as Button).text])


## Families that are gone are told apart by colour like any others, and take
## nothing from the living.
func _the_dead_have_colours_of_their_own() -> void:
	Heraldry._assigned = {}
	var dead := {}
	var living := {}
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false):
		var by: Dictionary = living if house.is_active() else dead
		by[Heraldry.of_org(house)] = int(by.get(Heraldry.of_org(house), 0)) + 1
	var gone := 0
	for colour: Color in dead:
		gone += dead[colour]
	check_gt(gone, 5, "families have died out")
	check_eq(dead.size(), mini(gone, Heraldry.HOUSE_TINCTURES.size()), "and are not all of one colour")
	var most := 0
	var least := 1 << 20
	for colour: Color in living:
		most = maxi(most, living[colour])
		least = mini(least, living[colour])
	check(most - least <= 1, "the living share the colours evenly")


# ----------------------------------------------------------------------- helpers

## The great house with most to say for itself: one that resents somebody.
var _found: Organization


func _embroiled() -> Organization:
	if _found != null and _found.is_active():
		return _found
	for g in Grudges.live():
		var house := GameState.get_organization(Grudges.holder_of(g))
		if house.is_noble() and GameState.get_organization(StringName(g["target"])).is_active():
			_found = house
			break
	check(_found != null, "a great house with a grudge")
	return _found


func _resented_by(house: Organization) -> Organization:
	return GameState.get_organization(StringName(Grudges.held_by(house.org_id)[0]["target"]))


func _shut_sheets() -> void:
	for sheet in _host.get_tree().get_nodes_in_group(Sheet.GROUP):
		(sheet as Sheet).close()


func _open_sheet() -> Sheet:
	var open := _host.get_tree().get_nodes_in_group(Sheet.GROUP)
	return open.back() if not open.is_empty() else null


func _texts(node: Node) -> String:
	var out := ""
	for label in node.find_children("*", "Label", true, false):
		out += (label as Label).text + "\n"
	return out


func _frames(count: int) -> void:
	for i in count:
		await _host.get_tree().process_frame


func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await _host.get_tree().process_frame
