extends Spec

## The chronicle has to read like a history: it says who and why, it does not
## contradict itself, it does not say one thing three hundred times in the same
## words — and none of that may change what happens.


func run() -> void:
	_years()
	_names()
	_crowns_and_houses()
	_court_and_capital()
	_summaries()
	_a_history()
	_words_change_nothing()
	_lands_lost()
	_creed_that_outlives_its_state()
	_news()
	finish()


func _years() -> void:
	check_eq(ChronicleText.year(0), "0年", "the founding is year 0")
	check_eq(ChronicleText.year(7), "1年", "the last season of year 1 is still year 1")
	check_eq(ChronicleText.year(-1), "開闢前1年", "the season before the founding is before it")
	check_eq(ChronicleText.year(-4), "開闢前1年", "and so is the year it belongs to")
	check_eq(ChronicleText.year(-132), "開闢前33年", "a year before the founding is never negative")
	check_eq(SimClock.format_tick(-132), "開闢前33年春", "and the dated form agrees")
	check_eq(SimClock.format_tick(11), "2年冬", "as it does after the founding")
	for type: int in HistoryEvent.TYPE_NAMES:
		var word := ChronicleText.type_label(HistoryEvent.TYPE_NAMES[type])
		check(word.to_utf8_buffer().size() > word.length(),
			"%s has a Japanese word" % HistoryEvent.TYPE_NAMES[type])


func _names() -> void:
	SimTestHarness.fresh_world(7)
	var houses := GameState.organizations_of_kind(Organization.OrgKind.HOUSE)
	var home: Organization = houses[0]
	var other: Organization = houses[1]
	var third: Organization = houses[2]
	var person: NotableIndividual = GameState.house_members(home.org_id).back()
	check_eq(ChronicleText.named(person), person.full_name, "a name that says it all is left alone")
	HouseNaming.adopt_into_house(person, other.org_id)
	check_eq(ChronicleText.named(person), "%s（%sの出）" % [person.full_name, home.formal_name()],
		"somebody who married out carries where they came from")
	check(ChronicleText.named(person, third.org_id).ends_with("（もと%s）" % third.formal_name()),
		"or the house they held the seat under, when it was neither")
	check(ChronicleText.named(person, home.org_id).ends_with("（%sの出）" % home.formal_name()),
		"but not twice when that was the house they were born to")

	var one: NotableIndividual = GameState.living_people()[0]
	var two: NotableIndividual = GameState.living_people()[1]
	one.given_name = "ただ一人の名"
	ChronicleText.forget_names()    # it was written down under the old one
	check_eq(ChronicleText.given(one), "ただ一人の名", "a name nobody shares stands alone")
	two.given_name = one.given_name
	ChronicleText.forget_names()
	check_eq(ChronicleText.given(one), one.full_name, "one that two living people share says the house")
	two.death_tick = 0
	check_eq(ChronicleText.given(one), "ただ一人の名", "the dead do not count")

	var father: NotableIndividual = GameState.get_person(
		GameState.organizations_of_kind(Organization.OrgKind.HOUSE)[3].leader_person_id)
	var children := GameState.children_of(father.person_id)
	check(ChronicleText.kin(children[0], father) in ["息子", "娘"], "a child is called one")
	check_eq(ChronicleText.kin(father, children[0]), "父", "and a father")
	check(ChronicleText.kin(children[0], children[1]) in ["兄", "姉", "弟", "妹"], "and a sibling")
	check_eq(ChronicleText.kin(father, one), "", "and a stranger is called nothing")


## Who a ruler was to the last one, and which family the crown is in.
func _crowns_and_houses() -> void:
	SimTestHarness.fresh_world(7)
	var polity: Organization = GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
	polity.ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.ELECTED
	var king := GameState.get_current_leader(polity.org_id)
	var home := GameState.get_organization(king.house_org_id)
	var others := GameState.organizations_of_kind(Organization.OrgKind.HOUSE).filter(
		func(h: Organization) -> bool: return h != home)
	var married: Organization = others[0]
	var heir: NotableIndividual = null
	for p in GameState.living_people():
		if ChronicleText.kin(p, king) in ["息子", "娘"]:
			heir = p
	check(heir != null, "the king has a child")
	# He marries into another house during the reign and his child is born to it.
	HouseNaming.adopt_into_house(king, married.org_id)
	HouseNaming.adopt_into_house(heir, married.org_id)
	var stranger: NotableIndividual = null
	for p in GameState.house_members((others[1] as Organization).org_id):
		if ChronicleText.kin(p, king) == "":
			stranger = p
	for tick in 24:
		var text := ChronicleText.succession(polity, heir, king, false, 3, tick)
		check(not text.contains("移った"), "a crown does not leave the family it is in: %s" % text)
		check(text.contains("先代の%sに当たる" % ChronicleText.kin(heir, king)),
			"and an elected child is still called one: %s" % text)
		text = ChronicleText.succession(polity, stranger, king, false, 3, tick)
		check(text.contains("国の長は%sから%sに移った" % [married.formal_name(),
			(others[1] as Organization).formal_name()]), "one that does, does: %s" % text)
		if text.contains(king.given_name):
			check(text.contains(king.full_name), "a line that does not say whose family names it: %s" % text)

		# The house ends; its cadet lines and its blood may well not.
		text = ChronicleText.dissolution(home, {"founding_house": true,
			"last_person": String(king.person_id)}, 400 + tick)
		check(not text.contains("血"), "the end of a house is not the end of its blood: %s" % text)
	check(ChronicleText.dissolution(home, {}, home.founding_tick + 1).contains("一年に満たず"),
		"a house of no age says so")

	# Every line that says who is on the throne says where they came from.
	var note := "（%sの出）" % home.formal_name()
	check(ChronicleText.ruler(polity, king).ends_with(note), "a ruler carries their origin")
	check(ChronicleText._regency(polity, {"polity": "", "office": "", "who": ""}, "老君", 0).contains(note),
		"in a regency")
	var state := {"instigator": String(home.org_id), "target": String(married.org_id),
		"instigator_person": "", "target_person": ""}
	check(ChronicleText.intrigue_goes(heir, state, married, {"favour": 1.0}, polity, 0).contains(note),
		"at court")
	polity.ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.HEREDITARY
	check(ChronicleText._crown_of(married).contains(note), "and in an honour")
	for tick in 12:
		var text := ChronicleText.intrigue_goes(heir, state, married, {"defence": -1.0}, polity, tick)
		check(not text.contains("守る側"), "what protects a family is not that it is protected: %s" % text)


func _court_and_capital() -> void:
	SimTestHarness.fresh_world(7)
	var tick := SimClock.current_tick
	var polity: Organization = GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
	var houses := GameState.organizations_of_kind(Organization.OrgKind.HOUSE)
	var a: Organization = houses[1]
	var b: Organization = houses[2]
	var pa := GameState.get_current_leader(a.org_id)
	Offices._appoint(polity, "marshal", pa, a, tick)
	var plan := {"office": "marshal", "retired": String(pa.person_id)}
	var named := Intrigue._losses_text(plan, polity, a, b, null, tick)
	check(named.contains(pa.full_name), "whoever loses a seat is named")
	var again := Intrigue._losses_text(plan, polity, a, b, pa, tick)
	check(not again.contains(pa.full_name) and again.contains(pa.given_name),
		"but not in full twice in one sentence: %s" % again)

	# A grudge older than the house that acts on it was inherited.
	var founded := a.founding_tick
	a.founding_tick = 40
	Grudges._add(a.org_id, b.org_id, &"", &"", 1.0, HistoryLog.buffer.back(), "estate",
		"戦の後、所領を%sに与えられた" % b.formal_name())
	(GameState.world.grudges.back() as Dictionary)["since"] = 20
	var why := ChronicleText._what_turned(a, b, tick)
	check(why.ends_with("恨みを継ぐ") and not why.contains("戦の後、"), "an older grudge is inherited: %s" % why)
	a.founding_tick = founded
	check(ChronicleText._what_turned(a, b, tick).ends_with("恨みを抱く"), "its own is held")

	# An army in the capital, through the incident itself.
	polity.ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.HEREDITARY
	polity.legitimacy = 0.0
	for id in GameState.world.settlements:
		(GameState.world.settlements[id] as SettlementState).unrest = 1.0
	var army: Organization = GameState.organizations_of_kind(Organization.OrgKind.GUILD)[0]
	army.ideology.set_axis(&"militarism_pacifism", 1.0)
	army.power_score = polity.power_score * 10.0 + 100.0
	var from := HistoryLog.buffer.size()
	check(Incidents._try_capital_seizure(tick), "an army stronger than the state takes the capital")
	var told := ""
	for e: HistoryEvent in HistoryLog.buffer.slice(from):
		if String(e.payload.get("incident_kind", "")) == String(Incidents.KIND_CAPITAL_SEIZURE):
			told = e.description
	check(told.contains(ChronicleText.led_by(army)) and told.contains("制圧した"),
		"the capital falls to somebody named: %s" % told)
	check(not told.contains("押さえた"), "which is said once")


## Old years folded twice still count what was in them.
func _summaries() -> void:
	SimTestHarness.fresh_world(7)
	var count := func() -> int:
		var n := 0
		for e: HistoryEvent in HistoryLog.buffer:
			if e.event_type == HistoryEvent.EventType.EPOCH_SUMMARY:
				check(not e.description.contains("出来事"), "a summary says of what: %s" % e.description)
				n += int(e.payload["count"])
		return n
	for i in 3:
		HistoryLog.emit_event(HistoryEvent.EventType.RESOURCE_SHOCK, i, "", {}, &"", &"")
	var first := HistoryLog.compact(SimConfig.HISTORY_HOT_WINDOW_TICKS + 2)
	check(first >= 2, "old events are folded")
	check_eq(count.call(), first, "and counted")
	var second := HistoryLog.compact(SimConfig.HISTORY_HOT_WINDOW_TICKS + 4)
	check_gt(second, 0, "more are folded later")
	check_eq(count.call(), first + second, "without losing the first ones")


## A hundred and sixty hard years read line by line: of seed 41 and, for as long as
## something is still wanting, of the seeds after it. Between them they must hold a
## fallen regime, a match a family would not have, a seat somebody stood aside from
## and one fought over; which world holds which moves whenever the rules do.
func _a_history() -> void:
	var met := {"refoundings": 0, "elopements": 0, "retired": 0, "fought": 0}
	for world_seed: int in range(41, 47):
		var seen := _read_a_history(world_seed)
		for what: String in met:
			met[what] = int(met[what]) + int(seen[what])
		if int(met.values().min()) > 0:
			break
	check_gt(int(met["refoundings"]), 0, "some seed has a fallen regime to read")
	check_gt(int(met["elopements"]), 0, "and a match its family would not have")
	check_gt(int(met["retired"]), 0, "and seats somebody stood aside from")
	check_gt(int(met["fought"]), 0, "and seats fought over")


func _read_a_history(world_seed: int) -> Dictionary:
	SimTestHarness.fresh_world(world_seed)
	GodPowerAPI.set_monster_spawn_rate(2.2)
	SimTestHarness.advance(160 * SimConfig.TICKS_PER_YEAR)

	var lines := {}
	var refoundings := 0
	var elopements := 0
	var retired := 0
	var fought := 0
	var risings := {}
	for e: HistoryEvent in HistoryLog.buffer:
		var text := e.description
		check(not text.contains("{") and not text.contains("%s"), "no unfilled slot: %s" % text)
		for broken: String in ["争わずに", "血はすでに", "人を失い、絶えた", "を頂く家は絶えた", "直子",
				"家格を狙って", "-"]:
			check(not text.contains(broken), "'%s' is not said any more: %s" % [broken, text])
		if text != "":
			lines[text] = int(lines.get(text, 0)) + 1
		match e.event_type:
			HistoryEvent.EventType.SCHISM:
				var kind := String(e.payload.get("schism_kind", ""))
				if kind == "refounding":
					refoundings += 1
					_check_refounding(e)
				elif kind == "elopement":
					elopements += 1
					_check_elopement(e)
			HistoryEvent.EventType.SUCCESSION:
				check(String(e.payload.get("house", "")) != "" or
					GameState.get_person(e.subject_person_id).house_org_id == &"",
					"a succession keeps the house the seat was taken under")
				match String(e.payload.get("severity", "")):
					"retirement":
						retired += 1
						check(not text.contains("争"), "somebody who stood aside did not fight: %s" % text)
					"departure", "disinheritance":
						fought += 1
						check(text.contains("争") or text.contains("割れ") or text.contains("廃嫡"),
							"a real quarrel is called one: %s" % text)
			HistoryEvent.EventType.POWER_TRANSFER:
				if String(e.payload.get("reason", "")) == "revolt":
					var place: SettlementState = GameState.world.settlements[
						StringName(e.payload["seized_settlement"])]
					check(text.contains(place.display_name), "a seizure says what was seized")
			HistoryEvent.EventType.IDEOLOGY_SHIFT:
				if e.payload.has("from_tier"):
					risings[_shape_of(text)] = true
	check_gt(risings.size(), 7, "a change of rank is told in many ways")
	var most := 0
	var worst := ""
	for text: String in lines:
		if int(lines[text]) > most:
			most = int(lines[text])
			worst = text
	check(most <= 3, "no sentence is repeated to death in 160 years (worst %d times: %s)" % [most, worst])

	# The register of names is kept up by births alone, and must agree with a count.
	check_eq(ChronicleText._names_people, GameState.people.size(),
		"no birth went past the register of names")
	var bearers := {}
	for p in GameState.living_people():
		bearers[p.given_name] = int(bearers.get(p.given_name, 0)) + 1
	for p in GameState.living_people():
		check_eq(ChronicleText.given(p), p.full_name if int(bearers[p.given_name]) > 1 else p.given_name,
			"a name stands alone exactly when nobody else alive bears it")
	return {"refoundings": refoundings, "elopements": elopements, "retired": retired, "fought": fought}


## A sentence with every name and number taken out of it.
func _shape_of(text: String) -> String:
	var names := RegEx.create_from_string("[ァ-ヴー・]+|[0-9]+")
	return names.sub(text, "@", true)


func _check_refounding(e: HistoryEvent) -> void:
	var leader := GameState.get_person(StringName(e.payload["claimant_leader_id"]))
	var side := GameState.get_organization(StringName(e.payload["claimant_org_id"]))
	var old := GameState.get_organization(GameState.get_organization(e.subject_org_id).parent_org_id)
	check(leader != null and e.description.contains(leader.given_name),
		"whoever brought a regime down is named as it falls: %s" % e.description)
	check(e.description.contains(side.formal_name()), "and so is the side they led")
	check(e.description.contains(old.formal_name()), "and what they brought down")
	check(e.description.contains("握った") or e.description.contains("背にした")
		or e.description.contains("集めた") or e.description.contains("押さえた"),
		"and on what ground: %s" % e.description)
	var roll := GameState.leader_roll(old.org_id)
	var last: NotableIndividual = roll.back()["person"]
	check(e.description.contains(last.given_name)
		or (last.death_tick == e.tick and e.description.contains("長のいない国")),
		"and who lost the seat, or that its last had just died")


func _check_elopement(e: HistoryEvent) -> void:
	for other: HistoryEvent in HistoryLog.buffer:
		if other.event_type != HistoryEvent.EventType.MARRIAGE or other.tick != e.tick \
				or not other.related_person_ids.has(e.subject_person_id):
			continue
		for id in other.related_person_ids:
			check(e.description.contains(GameState.get_person(id).given_name),
				"an elopement names both of them: %s" % e.description)
		return
	check(false, "an elopement is followed by its marriage")


## The same world is told in the same words, and telling it draws nothing.
func _words_change_nothing() -> void:
	var before := _stream_states()
	var house: Organization = GameState.organizations_of_kind(Organization.OrgKind.HOUSE)[0]
	var tick := SimClock.current_tick
	var head := GameState.get_current_leader(house.org_id)
	var told: Array[String] = []
	for i in 2:
		told.append("|".join([ChronicleText.rank_change(house, 0, tick),
			ChronicleText.dissolution(house, ChronicleText.house_end_facts(house, tick), tick),
			ChronicleText.succession(house, head, null, true, 1, tick),
			ChronicleText.death(head, 60, tick)]))
	check_eq(told[0], told[1], "one event is always told the same way")
	check(before == _stream_states(), "and choosing the words draws from no random stream")
	var seen := {}
	for t in 60:
		seen[ChronicleText.variant(4, t, house.org_id)] = true
	check_eq(seen.size(), 4, "every shape gets used")
	check_eq(ChronicleText.variant(1, tick, house.org_id), 0, "one shape is no choice")


func _stream_states() -> Dictionary:
	var out := {}
	for name: StringName in RngService._streams:
		out[name] = RngService._streams[name].state
	return out


## When a family last lost a place is read off the record once and added to. Asked all
## through a long world, and after another has taken its place, it must be what going
## back through the whole record finds.
func _lands_lost() -> void:
	SimTestHarness.fresh_world(42)
	var lost := 0
	for stage in 8:
		SimTestHarness.advance(300)
		lost = _compare_losses("tick %d" % SimClock.current_tick)
	check_gt(float(lost), 5.0, "families lose land in six hundred years")
	SimTestHarness.fresh_world(43)
	SimTestHarness.advance(400)
	_compare_losses("the next world")


func _compare_losses(when: String) -> int:
	var found := 0
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false):
		for place: StringName in GameState.world.settlements:
			var walked := _lost_by_walking(house.org_id, place)
			found += 1 if walked >= 0 else 0
			if ChronicleText._last_lost(house.org_id, place) != walked:
				check(false, "%s: when %s last lost %s" % [when, house.org_id, place])
	check_eq(ChronicleText._last_lost(&"org_none", &"stl_01"), -1, "%s: nobody lost nothing" % when)
	return found


func _lost_by_walking(house_id: StringName, place: StringName) -> int:
	for i in range(HistoryLog.backbone.size() - 1, -1, -1):
		var e: HistoryEvent = HistoryLog.backbone[i]
		if e.event_type != HistoryEvent.EventType.POWER_TRANSFER \
				or StringName(e.payload.get("from_house_id", "")) != house_id:
			continue
		var lands: Array = e.payload.get("settlement_ids", e.payload.get("lost_settlements", []))
		if StringName(e.payload.get("seized_settlement", "")) == place or lands.has(String(place)):
			return e.tick
	return -1


## A creed the fallen state held and the new one takes up in the same season.
func _creed_that_outlives_its_state() -> void:
	SimTestHarness.fresh_world(11)
	var old: Organization = GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
	var guild: Organization = GameState.organizations_of_kind(Organization.OrgKind.GUILD)[0]
	var tick := SimClock.current_tick
	var d := Doctrine.new()
	d.doctrine_id = &"doc_test"
	d.name = "共和主義"
	d.home_polity_id = old.org_id
	GameState.doctrines[d.doctrine_id] = d
	Doctrines._adopt(old, d, tick, "")
	# A country that has only just finished a war falls whole, and does not divide.
	CivilWar._note_war_end(tick)
	RegimeShift.force_overturn(old, {"org": guild, "ground": "実力", "hold": 1.0,
		"basis": PoliticalSystemAxes.LegitimacyBasis.WEALTH_BASED}, tick)
	var heir: Organization = GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
	check(heir.org_id != old.org_id, "the old state has a successor")
	Doctrines._settle_fallen(tick)
	var loss: HistoryEvent = HistoryLog.buffer.back()
	check_eq(String(loss.payload.get("reason", "")), "fell", "the creed falls with the state")
	check(loss.description.contains(d.name), "which is told")
	Doctrines._adopt(heir, d, tick, "新しい体制は")
	var kept: HistoryEvent = HistoryLog.buffer.back()
	check_eq(loss.description, "", "until the successor takes it up again")
	check(HistoryLog.backbone.has(loss), "the loss itself stays in the record")
	check(kept.description.contains("残った") and kept.description.contains(d.name),
		"and one line says it outlived the state: %s" % kept.description)
	check_eq(heir.doctrine_id, d.doctrine_id, "it is the creed of the new state")

	# Books: a title already given to a book on the same doctrine is not reused.
	d.thinkers = [{"work": "『共和精義』"}, {"work": "『続共和論』"}]
	check_eq(Doctrines._untaken_work(d, "『共和問答』"), "『共和問答』", "a fresh title is kept")
	check_eq(Doctrines._untaken_work(d, "『共和精義』"), "『共和新論』", "a used one gives way")


# ===================================================================== news

func _news() -> void:
	SimTestHarness.fresh_world(5)
	var polity: Organization = GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0]
	var king := GameState.get_current_leader(polity.org_id)
	var royal := GameState.get_organization(king.house_org_id)
	var tick := SimClock.current_tick
	var officer: NotableIndividual = null
	var plain: NotableIndividual = null
	for p in GameState.living_people():
		if not Retainers.serves(p):
			continue
		if officer == null and p.is_adult(tick):
			officer = p
		elif officer != null and p.house_org_id != officer.house_org_id:
			plain = p
			break
	Offices._appoint(polity, "marshal", officer, GameState.get_organization(officer.house_org_id), tick)
	Demography._record_death(officer, tick, 50)
	var e: HistoryEvent = HistoryLog.buffer.back()
	check(not Retainers.is_service_household_event(e),
		"a great officer's death is not a household matter, whatever household it was")
	check(e.description.contains("元帥"), "and says what they were: %s" % e.description)
	Demography._record_death(plain, tick, 50)
	check(Retainers.is_service_household_event(HistoryLog.buffer.back()), "a servant's still is")

	Demography._record_death(king, tick, 60)
	e = HistoryLog.buffer.back()
	royal.standing = Organization.Standing.RETAINER
	check(not Retainers.is_service_household_event(e),
		"a king's death stays in the chronicle after his house has fallen into service")
	check_eq(NewsFeed.classify(e)["weight"], NewsFeed.Weight.NOTABLE, "and is a headline")
	check(e.description.contains("一年に満たなかった"), "a reign of no length says so: %s" % e.description)
	e.payload.erase("service")
	check(not Retainers.is_service_household_event(e), "in an old save too")

	# And somebody who ruled once is remembered for it, whatever became of them.
	var once: NotableIndividual = GameState.living_people().filter(func(p: NotableIndividual) -> bool:
		return p.current_tenure() == null and p.is_adult(tick))[0]
	var seat := RoleTenure.new()
	seat.org_id = polity.org_id
	seat.title = "国王"
	seat.end_tick = tick
	once.role_history.append(seat)
	Demography._record_death(once, tick, 60)
	e = HistoryLog.buffer.back()
	check(e.description.contains("かつて%sの国王であった" % polity.formal_name()),
		"a fallen ruler's death says who they had been: %s" % e.description)

	# The end of a house of the first day is a rupture even at its lowest.
	var servant: Organization = null
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if not HouseNaming.founded_uji(house) and house.org_id != royal.org_id:
			servant = house
	check_eq(NewsFeed.classify(_ending(royal, {}))["weight"], NewsFeed.Weight.MAJOR,
		"a founding house ends as a great moment")
	check_eq(NewsFeed.classify(_ending(servant, {}))["weight"], NewsFeed.Weight.NONE,
		"a household in service does not")
	check_eq(NewsFeed.classify(_ending(servant, {"once_ruled": true}))["weight"], NewsFeed.Weight.MAJOR,
		"unless it once gave a state its head")
	var facts := ChronicleText.house_end_facts(royal, tick)
	check(bool(facts["founding_house"]) and bool(facts["once_ruled"]),
		"which is worked out as it ends")
	check(not bool(ChronicleText.house_end_facts(servant, tick)["once_ruled"]), "for those it is true of")

	# What follows from an affair ranks below it.
	for echo: Array in [
			[HistoryEvent.EventType.POWER_TRANSFER, {"house_fate": "changed_liege"}, "a household's new master"],
			[HistoryEvent.EventType.POWER_TRANSFER, {"honour": true, "stripped": true, "intrigue": "x"},
				"an honour lost in a quarrel"],
			[HistoryEvent.EventType.OFFICE, {"action": "blemish", "kind": "intrigue"}, "the mark it leaves"],
			[HistoryEvent.EventType.OFFICE, {"action": "heirs", "reordered": true, "intrigue": "x"},
				"a place in the order lost by it"]]:
		var event := HistoryEvent.new()
		event.event_type = echo[0]
		event.payload = echo[1]
		event.subject_org_id = servant.org_id
		check_eq(NewsFeed.classify(event)["weight"], NewsFeed.Weight.NONE, "%s is quiet" % echo[2])
	var quarrel := HistoryEvent.new()
	quarrel.event_type = HistoryEvent.EventType.INTRIGUE
	quarrel.payload = {"action": "resolve", "outcome": "won"}
	check_eq(NewsFeed.classify(quarrel)["weight"], NewsFeed.Weight.NOTABLE, "the quarrel itself is news")


func _ending(house: Organization, payload: Dictionary) -> HistoryEvent:
	var e := HistoryEvent.new()
	e.event_type = HistoryEvent.EventType.DISSOLVED
	e.subject_org_id = house.org_id
	e.payload = payload
	return e
