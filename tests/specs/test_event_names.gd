extends Spec

## Named events: what a history is retold by gets a name of its own as it is
## recorded, everything that refers back to it says that name, and giving it one
## changes nothing that happens.

const SLOT := 6


func run() -> void:
	_coining()
	_each_kind_of_name()
	_cast_out_and_recognised()
	_a_war_and_its_battles()
	_a_history()
	_a_record_without_names()
	_the_same_names_after_a_load()
	finish()


## Something on the record under a name, for the names to be counted against.
func _record_named(name: String) -> HistoryEvent:
	return HistoryLog.emit_event(HistoryEvent.EventType.INCIDENT, SimClock.current_tick, "",
		{EventNames.KEY: name})


func _coining() -> void:
	SimTestHarness.fresh_world(7)
	var before := _streams()
	check_eq(EventNames.coin(["", "レス岬の乱", "ハズの乱"]), "レス岬の乱", "the best that is not empty")
	_record_named("レス岬の乱")
	check_eq(EventNames.coin(["レス岬の乱", "ハズの乱"]), "ハズの乱", "another word before a number")
	_record_named("ハズの乱")
	check_eq(EventNames.coin(["レス岬の乱", "ハズの乱"]), "第二次レス岬の乱", "then the second of the first")
	_record_named("第二次レス岬の乱")
	check_eq(EventNames.coin(["レス岬の乱"]), "第三次レス岬の乱", "and the third")
	check_eq(EventNames.again("第二次レス岬の乱"), "第三次レス岬の乱", "a second one is followed by a third")
	check_eq(EventNames.coin(["とても長く名付けられた岬の町の乱", "ロドの乱"]), "ロドの乱",
		"a name too long to say is passed over")
	check_eq(EventNames.coin(["とても長く名付けられた岬の町の乱"]), "とても長く名付けられた岬の町の乱",
		"unless there is no other")
	check_eq(EventNames.coin(["", ""]), "", "out of nothing comes nothing")
	check_eq(EventNames._kanji(10) + EventNames._kanji(14) + EventNames._kanji(20)
		+ EventNames._kanji(35) + EventNames._kanji(120), "十十四二十三十五120", "numbers are written out")
	check(before == _streams(), "no name is drawn from a random stream")

	# Another world has used none of them.
	SimTestHarness.fresh_world(7)
	check_eq(EventNames.coin(["レス岬の乱"]), "レス岬の乱", "another world starts with every name free")


## Every kind there is, including the ones a history seldom gets to, and what the
## same thing is called when it happens again.
func _each_kind_of_name() -> void:
	SimTestHarness.fresh_world(7)
	var polity := HouseRank.dominant_realm()
	var capital := CivilWar.capital_of(polity).display_name
	var houses := GameState.organizations_of_kind(Organization.OrgKind.HOUSE)
	var a := houses[0]
	var b := houses[1]
	var pa := GameState.get_current_leader(a.org_id)
	var pb := GameState.get_current_leader(b.org_id)
	var name_a := HouseNaming.surname_of(a.org_id)
	var name_b := HouseNaming.surname_of(b.org_id)

	var first := EventNames.intrigue(a, b, pa, pb, "stalemate", false, false, false)
	check(first.ends_with("政争") and first.contains(name_a) and first.contains(name_b), "both are in it: %s" % first)
	check_eq(EventNames.intrigue(b, a, pb, pa, "stalemate", false, false, false), first,
		"the same two make the same name whoever began it")
	_record_named(first)
	check_eq(EventNames.intrigue(b, a, pb, pa, "stalemate", false, false, false), "第二次" + first,
		"and are counted when they are at it again")

	check_eq(EventNames.intrigue(a, b, pa, pb, "won", false, false, false), name_b + "排斥事件", "driven back")
	_record_named(name_b + "排斥事件")
	check_eq(EventNames.intrigue(a, b, pa, pb, "won", false, false, false), pb.given_name + "排斥事件",
		"nobody is said to have lost a seat who kept it")
	_record_named(pb.given_name + "排斥事件")
	check_eq(EventNames.intrigue(a, b, pa, pb, "won", false, false, false), "第二次%s排斥事件" % name_b, "nor then")
	check_eq(EventNames.intrigue(a, b, pa, pb, "won", true, false, false), name_b + "失脚事件", "one who did, is")
	check_eq(EventNames.intrigue(a, b, pa, pb, "won", true, true, false), name_b + "の獄", "made to stand down")
	check_eq(EventNames.intrigue(a, b, pa, pb, "won", true, true, true), name_b + "の大獄", "the top of the country")
	check_eq(EventNames.intrigue(a, b, pa, pb, "backfired", true, true, true), name_a + "の陰謀", "found out")
	check_eq(EventNames.intrigue(a, b, pa, pb, "faded", false, false, false), "", "came to nothing")

	for ground: String in ["実力", "武力", "民衆", "信仰", "議会"]:
		var fell := EventNames.regime_change(polity, a, ground)
		check_eq(fell, capital + {"実力": "の変", "武力": "の兵変", "民衆": "革命", "信仰": "神権革命",
			"議会": "の政変"}[ground], "a fall by %s" % ground)
		_record_named(fell)
		check_eq(EventNames.regime_change(polity, b, ground), "第二次" + fell, "and the second is the second")
	check_eq(EventNames.assassination(pa, polity), pa.given_name + "暗殺事件", "a head of state, where one fell before")
	check_eq(EventNames.assassination(pa, a), pa.given_name + "暗殺事件", "anybody else by name")
	check_eq(EventNames.excommunication(a), name_a + "破門事件", "an excommunication")
	check_eq(EventNames.capital_seizure(CivilWar.capital_of(polity)), "第二次%sの兵変" % capital, "a capital taken")
	check_eq(EventNames.uprising(CivilWar.capital_of(polity)), capital + "の大一揆", "a rising")
	var creed := Doctrine.new()
	creed.name = "ためし主義"
	check_eq(EventNames.suppression(creed, null, "jailed"), "ためし主義禁圧", "a teaching forbidden")
	check_eq(EventNames.suppression(creed, pa, "jailed"), pa.given_name + "の獄", "its teacher jailed")
	check_eq(EventNames.suppression(creed, pa, "exiled"), pa.given_name + "追放事件", "or driven out")
	check(not EventNames.stamped({}, "").has(EventNames.KEY), "nothing is stamped with no name")


## Thrown out of the family over a quarrel with a name, and thought too good to
## waste: the house they are given is told as part of it.
func _cast_out_and_recognised() -> void:
	SimTestHarness.fresh_world(7)
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		for person in GameState.house_members(house.org_id):
			if not person.is_adult(SimClock.current_tick) or person.person_id == house.leader_person_id:
				continue
			if Aftermath.settle_outcast(person, house, &"disinheritance", SimClock.current_tick,
					"ためし騒動") != Aftermath.NEW_HOUSE:
				continue
			var founded := GameState.get_organization(person.house_org_id)
			var origin := HistoryLog.find_event(founded.origin_event_id)
			check_eq(EventNames.of_event(origin), "ためし騒動", "the house they founded has the name")
			check_eq(HousePartition.branch_reason(origin), "廃嫡ののちの独立——ためし騒動", "and says why it left")
			return
	check(false, "nobody in this world was worth recognising")


func _streams() -> Dictionary:
	var out := {}
	for name: StringName in RngService._streams:
		out[name] = RngService._streams[name].state
	return out


## A country divided on purpose, fought over to the end, and fought over again.
func _a_war_and_its_battles() -> void:
	SimTestHarness.fresh_world(6203)
	# Short of the first war it comes to by itself.
	SimTestHarness.advance(100)
	var polity := HouseRank.dominant_realm()
	var claimant: Organization = GameState.organizations_of_kind(Organization.OrgKind.FACTION)[0]
	var ids := polity.governs_settlement_ids.duplicate()
	CivilWar.split_country(polity, {"org": claimant, "ground": "議会"},
		{"loyal": ids.slice(0, ids.size() / 2), "rebel": ids.slice(ids.size() / 2), "share": 0.5,
			"forced": false}, PoliticalSystemAxes.LegitimacyBasis.ELECTED,
		PoliticalSystemAxes.DecisionStructure.ASSEMBLY, {}, SimClock.current_tick)
	var war: WarState = CivilWar.wars()[0]
	var name := EventNames.of_id(war.war_id)
	check(name.ends_with("戦役") or name.ends_with("の乱"), "a war has a name: %s" % name)
	var split := GameState.get_organization(war.side_b)
	check_eq(EventNames.of_id(split.origin_event_id), name, "the split that began it goes by the same")
	var item := NewsFeed.classify(HistoryLog.find_event(war.war_id))
	check_eq(item["name"], name, "and so does the news of it")
	check_eq(item["label"], "開戦", "which still says what kind of thing it is")
	check(Portents.current(SimClock.current_tick).any(func(p: Dictionary) -> bool:
		return String(p["title"]).contains(name)), "what is brewing calls it by name")

	# A town renamed afterwards does not rename what happened there.
	for id in GameState.world.settlements:
		(GameState.world.settlements[id] as SettlementState).display_name = "新" + String(id).right(3)
	check_eq(EventNames.of_id(war.war_id), name, "a name outlives the map it was taken from")

	var a := GameState.get_organization(war.side_a)
	var b := GameState.get_organization(war.side_b)
	check_eq(EventNames.renewed_war(b, a), "第二次" + name, "fought again, it is the second of it")

	var guard := 0
	var fights: Array = []
	while not CivilWar.wars().is_empty() and guard < 200:
		SimTestHarness.advance(4)
		guard += 4
		if not CivilWar.wars().is_empty():
			fights = war.battles.duplicate()
	for fought: Dictionary in fights:
		check(EventNames.of_battle(war.war_id, fought).ends_with("の戦い"), "a battle has a name")
	var battles := {}
	var ending: HistoryEvent = null
	for e: HistoryEvent in HistoryLog.backbone:
		if e.payload.has("battle"):
			var called := EventNames.of_event(e)
			check(not battles.has(called), "and no two the same: %s" % called)
			battles[called] = true
			check(e.description.begins_with(called), "the line on it says it: %s" % e.description)
		if e.event_type == HistoryEvent.EventType.CONFLICT_RESOLVED:
			ending = e
		if bool(e.payload.get("estate", false)):
			check_eq(EventNames.of_id(e.event_id), name, "land taken after a war answers with the war")
	check(ending != null, "the war ends")
	if ending == null:
		return
	check_eq(EventNames.of_event(ending), name, "under the name it began with")
	check(ending.description.contains(name), "and says so: %s" % ending.description)
	for g: Dictionary in GameState.world.grudges:
		if g["kind"] == "estate":
			check(Grudges.why_label(g).contains(name), "an estate lost to it is resented by its name")
			check(ChronicleText._dated_why(g).contains(name + "の後、所領を"),
				"and told so: %s" % ChronicleText._dated_why(g))
	# A citation is kept plain, and told by name.
	var general := GameState.get_current_leader(ending.subject_org_id)
	if general == null or not Greatness.entries_of(general.person_id).is_empty():
		# Whoever won it may have been cited for it already; somebody who has not been.
		general = GameState.living_people().filter(func(p: NotableIndividual) -> bool:
			return Greatness.entries_of(p.person_id).is_empty())[0]
	var years := int(ending.payload["years"])
	Greatness._recognise(general, "arms", "試しの将", "敵を破る%d年の戦を勝ちに導いた。" % years,
		[ending.event_id], SimClock.current_tick)
	check_eq(GameState.greats[-1]["text"], "敵を破る%d年の戦を勝ちに導いた。" % years, "what is kept is plain")
	check_eq(Greatness.entries_of(general.person_id)[-1]["text"], "敵を破って%sを勝ちに導いた。"
		% ChronicleText.war_span(years, name), "what is read names the war")
	check(HistoryLog.backbone[-1].description.contains(name), "and so does the chronicle")

	var merits := HistoryLog.backbone.filter(func(e: HistoryEvent) -> bool:
		return String(e.payload.get("action", "")) == "merit")
	for e: HistoryEvent in merits:
		check(e.description.contains(name), "a commander's record names it: %s" % e.description)
	var book := EraBook.chapter(int(war.start_tick / EraBook.CHAPTER_TICKS))
	check(("%s%s" % [book["title"], book["lines"]]).contains(name), "and so does the history book")


## Whether a quarrel over a seat sent somebody off to found a house: most only leave.
func _has_a_quarrel_made_a_house() -> bool:
	var quarrels := {}
	for e: HistoryEvent in HistoryLog.backbone:
		if e.event_type == HistoryEvent.EventType.SUCCESSION and EventNames.of_event(e) != "":
			quarrels["%d|%s" % [e.tick, e.subject_org_id]] = true
		elif String(e.payload.get("schism_kind", "")) in ["succession", "recognition"] \
				and quarrels.has("%d|%s" % [e.tick, e.parent_org_id]):
			return true
	return false


## Three hundred hard years, and as many more as it takes to see a house founded in
## a quarrel, read for every name in them. There are worlds in which none ever is.
func _a_history() -> void:
	for world_seed in range(42, 47):
		SimTestHarness.fresh_world(world_seed)
		GodPowerAPI.set_monster_spawn_rate(2.2)
		SimTestHarness.advance(200 * SimConfig.TICKS_PER_YEAR)
		GodPowerAPI.set_harvest_modifier(0.35)
		SimTestHarness.advance(100 * SimConfig.TICKS_PER_YEAR)
		while not _has_a_quarrel_made_a_house() and SimClock.year() < 600:
			SimTestHarness.advance(50 * SimConfig.TICKS_PER_YEAR)
		if _has_a_quarrel_made_a_house():
			break

	var by_name := {}
	var cited := 0
	var branched := 0
	var quarrel: HistoryEvent = null
	for e: HistoryEvent in HistoryLog.backbone:
		var name := EventNames.of_event(e)
		var p := e.payload
		check(name != "" or not p.has(EventNames.KEY), "having the key is having a name")
		if p.has("intrigue"):
			check_eq(EventNames.of_id(e.event_id), EventNames.of_intrigue(String(p["intrigue"])),
				"what a quarrel cost goes by the quarrel's name")
		if name != "" and e.event_type == HistoryEvent.EventType.SUCCESSION:
			quarrel = e
		elif quarrel != null and quarrel.tick == e.tick and e.event_type == HistoryEvent.EventType.SCHISM \
				and String(p.get("schism_kind", "")) in ["succession", "recognition"] \
				and e.parent_org_id == quarrel.subject_org_id:
			branched += 1
			check_eq(name, EventNames.of_event(quarrel), "a house that came of a quarrel has its name")
		if name != "":
			var ticks: Array = by_name.get(name, [])
			# The end of a war goes by the name the war was given when it began.
			if e.event_type == HistoryEvent.EventType.CONFLICT_RESOLVED and p.has("war_id"):
				check_eq(name, EventNames.of_id(StringName(p["war_id"])), "a war ends under its own name")
			elif not ticks.has(e.tick):
				ticks.append(e.tick)
			by_name[name] = ticks
			for broken: String in ["{", "%", "某", "?", "null", "・・"]:
				check(not name.contains(broken), "a name is whole: %s" % name)
			check(name.length() <= 16, "and short enough to say: %s" % name)
			check(not name.begins_with("・") and not name.begins_with("の"), "nothing is missing: %s" % name)
		match e.event_type:
			HistoryEvent.EventType.INCIDENT:
				check(name != "", "every rupture has a name")
			HistoryEvent.EventType.SUCCESSION:
				if String(p.get("severity", "retirement")) == "retirement":
					check_eq(name, "", "somebody who stood aside made no history")
				else:
					check(String(p.get("loser_house", "")) != "", "whose house lost it is written down")
			HistoryEvent.EventType.SCHISM:
				if String(p.get("schism_kind", "")) == "refounding":
					check(name != "", "every fallen regime has a name")
				elif String(p.get("schism_kind", "")) == "elopement":
					check_eq(name, "", "an elopement has none")
			HistoryEvent.EventType.INTRIGUE:
				if String(p.get("action", "")) != "resolve":
					continue
				check_eq(name != "", String(p.get("outcome", "")) != "faded",
					"a quarrel that came to something has a name, one that did not has none")
				check_eq(EventNames.of_intrigue(String(p["id"])), name, "found by the quarrel's own id too")
				var older := EventNames.of_id(StringName(p.get("motive_cause", "")))
				if older != "":
					cited += 1
					check(e.description.contains(older) or e.description.contains("に始まる"),
						"what it answered is named: %s" % e.description)
	for name: String in by_name:
		check_eq((by_name[name] as Array).size(), 1, "%s is one thing" % name)
	check_gt(branched, 0, "some quarrel made a house")
	check_gt(by_name.size(), 20, "a hard age has names in it")
	check(by_name.size() * 300 < 80 * SimClock.year(), "and not one for everything (%d in %d years)" % [by_name.size(), SimClock.year()])
	check_gt(cited, 0, "some quarrel answers something with a name")
	print("    %d names in %d years; %d quarrels citing one" % [by_name.size(), SimClock.year(), cited])

	# A cadet house says which quarrel it came of.
	var told := 0
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false):
		var origin := HistoryLog.find_event(house.origin_event_id)
		if origin != null and EventNames.of_event(origin) != "":
			told += 1
			check(String(HousePartition.origin_story(house)["label"]).ends_with(
				"——" + EventNames.of_event(origin)), "why it left has a name")
	check_gt(told, 0, "some cadet house came of a quarrel with a name")


## A world recorded before there were names: the plain wording, and it goes on.
func _a_record_without_names() -> void:
	SimTestHarness.eventful_world(42, 800)
	for e: HistoryEvent in HistoryLog.buffer + HistoryLog.backbone:
		e.payload.erase(EventNames.KEY)
		e.payload.erase("loser_house")
	WorldMemory.forget()
	for e: HistoryEvent in HistoryLog.backbone:
		check_eq(EventNames.of_id(e.event_id), "", "nothing is named after the fact")
	for g: Dictionary in GameState.world.grudges:
		check_eq(Grudges.why_label(g), "%sの%sから" % [ChronicleText.year(int(g["since"])),
			Grudges.kind_label(g["kind"])], "a grudge is told the way it was")
	check_eq(EventNames.of_battle(&"none", {"tick": 1, "settlement_id": GameState.world.settlements.keys()[0]}),
		CivilWar.battle_name(GameState.world.settlements.keys()[0]), "and so is a battle")
	check_eq(ChronicleText.war_over(7, ""), "7年の戦が終わった。", "and a war")
	check(not EraBook.chapters().is_empty(), "the history book can still be written")
	var record := HistoryLog.backbone.size()
	SimTestHarness.advance(600)
	var named := 0
	for e: HistoryEvent in HistoryLog.backbone.slice(record):
		if EventNames.of_event(e) != "":
			named += 1
	check_gt(named, 0, "what happens from now on is named")


func _names_since(tick: int) -> Array:
	var out: Array = []
	for e: HistoryEvent in HistoryLog.backbone:
		if e.tick > tick:
			out.append("%d %s %s" % [e.tick, EventNames.of_event(e), e.description])
	return out


func _the_same_names_after_a_load() -> void:
	SimTestHarness.eventful_world(43, 800)
	check(SaveManager.save_game(SLOT), "saving")
	var at := SimClock.current_tick
	SimTestHarness.advance(400)
	var straight := _names_since(at)
	check(SaveManager.load_game(SLOT), "loading")
	SimTestHarness.advance(400)
	check(_names_since(at) == straight, "a loaded world names what follows the same")
	SaveManager.delete_save(SLOT)
