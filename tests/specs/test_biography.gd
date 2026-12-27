extends Spec

## The lives, the epithets and the houses' histories are readings of the record:
## they say what it says, the same way every time, and change nothing.

const SEED := 42
const TICKS := 2400


func run() -> void:
	SimTestHarness.eventful_world(SEED, TICKS)
	var before := [JSON.stringify(GameState.to_dict()).sha256_text(),
		JSON.stringify(RngService.to_dict()), HistoryLog.total_recorded]
	_check_the_index_finds_what_a_search_finds("after 600 years")
	_check_every_payload_key_is_known()
	_check_lives_are_prose()
	_check_lives_say_what_the_record_says()
	_check_kin_are_introduced()
	_check_nobody_is_left_in_another_house()
	_check_one_successor()
	_check_epithets()
	_check_which_deeds_give_a_name()
	_check_houses()
	_check_who_is_a_branch()
	_check_the_same_words_twice()
	check_eq([JSON.stringify(GameState.to_dict()).sha256_text(),
		JSON.stringify(RngService.to_dict()), HistoryLog.total_recorded], before,
		"reading everybody's life should leave the world as it was")
	_check_epithets_stay()
	_check_the_index_keeps_up()
	_check_an_old_record_can_be_read()
	_check_a_new_name_is_used()
	_check_a_renamed_place_is_in_the_epithet()
	_check_a_lost_war_is_told()
	_check_causes_of_death()
	_check_the_first_houses_are_no_branches()
	_check_old_judgements_count_as_new_ones()
	finish()


# ----------------------------------------------------------------- the index

func _check_the_index_finds_what_a_search_finds(when: String) -> void:
	var people := {}
	var bodies := {}
	for e in HistoryLog.buffer:
		for id in LifeIndex.people_in(e):
			if not people.has(id):
				people[id] = []
			people[id].append(e.event_id)
		for id in LifeIndex.bodies_in(e):
			bodies[id] = int(bodies.get(id, 0)) + 1
	var wrong := 0
	for id: StringName in GameState.people:
		var found: Array = LifeIndex.events_of_person(id).map(func(e: HistoryEvent) -> StringName: return e.event_id)
		wrong += 0 if found == people.get(id, []) else 1
	check_eq(wrong, 0, "the index of people should hold what a search of the record finds, %s" % when)
	wrong = 0
	for org: Organization in GameState.organizations.values():
		wrong += 0 if LifeIndex.events_of_house(org.org_id).size() == int(bodies.get(org.org_id, 0)) else 1
	check_eq(wrong, 0, "and so should the index of houses, %s" % when)


## A key that names somebody and is not read is a thing missing from a life.
func _check_every_payload_key_is_known() -> void:
	var missing := {}
	for e in HistoryLog.buffer:
		var people := LifeIndex.people_in(e)
		var bodies := LifeIndex.bodies_in(e)
		for key: String in e.payload:
			var value: Variant = e.payload[key]
			if value is String and String(value).begins_with("per_") and not people.has(StringName(value)):
				missing[key] = true
			if value is String and String(value).begins_with("org_") and not bodies.has(StringName(value)):
				missing[key] = true
	# The faith is on the event as its own kind of thing, and a body's own 氏 is
	# not something that happened to the family it is named for.
	for known: String in ["faith_id", "from_faith", "uji", "faction"]:
		missing.erase(known)
	check_eq(missing.keys(), [], "every payload key that names a person or a body should be indexed")


# ----------------------------------------------------------------- the lives

func _check_lives_are_prose() -> void:
	var held := 0
	var bad: Array[String] = []
	var longest := 0
	var droning := 0
	var total := 0
	for id: StringName in GameState.people:
		var p := GameState.get_person(id)
		var text := Biography.life_of(id)
		if not p.role_history.is_empty() or not p.office_history.is_empty():
			held += 1
			longest = maxi(longest, text.length())
			total += text.length()
			droning += 1 if Biography.drones(text) else 0
		if text == "" or not text.ends_with("。") or _has_leftovers(text):
			bad.append("%s: %s" % [id, text])
	check_gt(float(held), 300.0, "there should be lives to read")
	check_eq(droning, 0, "no life should end three sentences running in the same words")
	check_eq(bad.slice(0, 3), [], "every life should be whole sentences with nothing left unfilled")
	check(longest <= Biography.LIFE_LENGTH + 90, "a life should not run on: the longest is %d" % longest)
	check_gt(float(total) / held, 110.0, "a life of somebody who held a seat should say something")


## Somebody is called by a bare name only once a life has said who they are.
func _check_kin_are_introduced() -> void:
	var strangers: Array[String] = []
	for id: StringName in GameState.people:
		var p := GameState.get_person(id)
		var text := Biography.life_of(id)
		for m in Biography.moments_of(p):
			if m["kind"] != "seat" or m["previous"] not in [p.father_id, p.mother_id] or m["previous"] == &"":
				continue
			var parent := GameState.get_person(m["previous"])
			var at := _named_at(text, parent.given_name)
			# "家長ホドの長男", "ネシ家のホドの長男" or "父ホド".
			if at > 0 and not (text[at - 1] in ["父", "母"] or text.substr(at + parent.given_name.length(), 1) == "の"):
				strangers.append(text)
	check_eq(strangers.slice(0, 3), [] as Array[String], "a parent should be introduced before being called by name")


## Where somebody is first called by their given name: not in the name of a house or a
## 氏 that is spelt like it (「イル家の家長イル」), nor inside a longer one.
func _named_at(text: String, given: String) -> int:
	var at := text.find(given)
	while at >= 0:
		var before := text.substr(at - 1, 1) if at > 0 else ""
		var after := text.substr(at + given.length(), 1)
		if not after in ["家", "氏"] and not _is_kana(before) and not _is_kana(after):
			return at
		at = text.find(given, at + 1)
	return -1


func _is_kana(letter: String) -> bool:
	return letter != "" and letter != "・" and letter.unicode_at(0) >= 0x30a1 and letter.unicode_at(0) <= 0x30fc


func _has_leftovers(text: String) -> bool:
	for mark: String in ["{", "}", "[", "]", "|", "%s", "%d", "?", "。。", "、、", "、。", "。、", "per_", "org_",
			"evt_", "<null>", "名の伝わらぬ", "今は亡き"]:
		if text.contains(mark):
			return true
	return false


func _check_lives_say_what_the_record_says() -> void:
	var living_dead := 0
	var unnamed := 0
	var contests := 0
	var quiet_ends := 0
	var padded := 0
	var wrong_age: Array[String] = []
	for id: StringName in GameState.people:
		var p := GameState.get_person(id)
		var text := Biography.life_of(id)
		if p.is_alive():
			for word: String in ["で没した", "世を去った。", "生涯であった", "年没。", "生涯を閉じた"]:
				# Of themselves, that is: a child may well have gone before them.
				if text.contains(word) and not text.contains("先に世を去った"):
					living_dead += 1
			if p.age_years(SimClock.current_tick) > 0 and not text.contains("%d歳" % p.age_years(SimClock.current_tick)):
				wrong_age.append(text)
		elif text.length() > 0 and not text.contains("%d歳" % p.age_years(0)) \
				and p.age_years(0) >= 1:
			wrong_age.append(text)
		var e := HistoryLog.find_event(p.death_event_id)
		if _ended_quietly(e, p, text):
			quiet_ends += 1
		if p.role_history.is_empty() and p.office_history.is_empty() \
				and text.length() > Biography.PLAIN_LENGTH + 40:
			padded += 1
		# The heaviest thing in most lives is the seat; a contest over it names the
		# one who lost, if the life has room for the contest at all.
		for m in Biography.moments_of(p):
			if m["kind"] == "seat" and m["loser"] != &"" and Biography._is_state(m["org"]):
				contests += 1
				if not text.contains(GameState.get_person(m["loser"]).given_name):
					unnamed += 1
	check_eq(living_dead, 0, "nobody alive should be told as dead")
	check_eq(wrong_age, [] as Array[String], "the age somebody died at, or is, should be in their life")
	check_eq(quiet_ends, 0, "somebody put to death, fallen or murdered should not be told as dying in bed")
	check_eq(padded, 0, "somebody who held nothing should be told briefly")
	check_eq(unnamed, 0, "a throne won in a contest should name the loser (%d of them)" % contests)


## The words every violent end must be told in, by the mark its event carries.
const VIOLENT := {"assassinated": ["凶刃", "何者かの手"], "killed_in_battle": ["戦場に散った", "討ち死に", "戦場である"],
	"executed": ["処刑"]}


func _ended_quietly(e: HistoryEvent, p: NotableIndividual, text: String) -> bool:
	if e == null or (p.role_history.is_empty() and p.office_history.is_empty()):
		return false
	for how: String in VIOLENT:
		if bool(e.payload.get(how, false)) and not (VIOLENT[how] as Array).any(
				func(word: String) -> bool: return text.contains(word)):
			return true
	return false


## A ruler who lost a war and was put to death for it, whom this once told as dying
## in office of nothing in particular. One world in a few has one in its first
## centuries; the first that does is read.
func _check_a_lost_war_is_told() -> void:
	var executed := 0
	for world_seed in range(42, 62):
		SimTestHarness.fresh_world(world_seed)
		SimTestHarness.advance(1000)
		executed = _executed_and_told()
		if executed > 0:
			break
	check_gt(float(executed), 0.0, "there should have been a war to lose")


func _executed_and_told() -> int:
	var executed := 0
	for e in HistoryLog.buffer:
		if e.event_type != HistoryEvent.EventType.DEATH or e.payload.is_empty():
			continue
		var p := GameState.get_person(e.subject_person_id)
		check(not _ended_quietly(e, p, Biography.life_of(p.person_id)), "%s did not die in bed" % p.full_name)
		if bool(e.payload.get("executed", false)):
			executed += 1
			var text := Biography.life_of(p.person_id)
			check(text.contains("敗れて") or text.contains("滅んだ"), "that the war was lost is told: %s" % text)
			check_eq(Biography.annals_of(p)[-1]["text"], "戦に敗れて捕らえられ、処刑される", "and the 経歴 ends with it")
	return executed


## The house in somebody's name is one their life has explained.
func _check_nobody_is_left_in_another_house() -> void:
	var unexplained: Array[String] = []
	var moved := 0
	for id: StringName in GameState.people:
		var p := GameState.get_person(id)
		var house := GameState.get_organization(p.house_org_id)
		if house == null or not (p.role_history.is_empty() and p.office_history.is_empty()):
			continue
		# Those who never moved too: a parent may have headed another house than theirs.
		moved += 1 if p.house_org_id != p.birth_house_org_id else 0
		if not Biography.life_of(id).contains(house.display_name):
			unexplained.append("%s: %s" % [p.full_name, Biography.life_of(id)])
	check_gt(float(moved), 100.0, "there should be people who changed house")
	check_eq(unexplained.slice(0, 3), [] as Array[String], "a life should come to the house it ended in (%d do not)" % unexplained.size())


## A vacancy filled years later records a second successor; a life names one.
func _check_one_successor() -> void:
	for id: StringName in GameState.people:
		var p := GameState.get_person(id)
		var moments := Biography.moments_of(p)
		var told := moments.filter(func(m: Dictionary) -> bool:
			return m["kind"] == "succeeded" and Biography._weight(p, m, moments) > 0.0)
		check(told.size() <= 1, "%s should be succeeded once" % p.full_name)


# -------------------------------------------------------------- the epithets

func _check_epithets() -> void:
	var held := 0
	var called := 0
	var children := 0
	var by_word := {}
	for id: StringName in GameState.people:
		var p := GameState.get_person(id)
		var word := Biography.epithet_word(id)
		if p.role_history.is_empty() and p.office_history.is_empty():
			check(word == "" or not p.deeds.is_empty(), "nobody who held nothing should have an epithet but by a deed")
			continue
		held += 1
		if word == "":
			continue
		called += 1
		by_word[word] = int(by_word.get(word, 0)) + 1
		check_eq(Biography.epithet_of(id), word + p.given_name, "an epithet goes before the name")
		if p.age_years(SimClock.current_tick) < SimConfig.ADULT_AGE_YEARS:
			children += 1
	check_eq(children, 0, "no child should be given one")
	var share := float(called) / held
	print("    %d of %d have an epithet: %.1f%%" % [called, held, share * 100.0])
	check(share > 0.08 and share < 0.17, "between one in ten and one in six should have an epithet: %.1f%%" % (share * 100.0))
	var most := 0
	for word: String in by_word:
		most = maxi(most, by_word[word])
	check(most < called * 0.3, "and no single one should be most of them: %s" % by_word)


## Most deeds are told of and give no name. Those that do are the ones DeedTales says:
## held here against the record, whoever did them.
func _check_which_deeds_give_a_name() -> void:
	var named := 0
	var plain := 0
	for e in HistoryLog.buffer:
		if e.event_type != HistoryEvent.EventType.DEED or e.subject_person_id == &"":
			continue
		var word := DeedTales.epithet_for(e.payload.merged({"event": String(e.event_id)}))
		if word == "":
			plain += 1
		else:
			named += 1
		var p := e.payload
		match String(p["kind"]):
			"hunt":
				# Everything of that beast written before this, found by reading it all.
				var harmed := HistoryLog.buffer.any(func(other: HistoryEvent) -> bool:
					return other.event_type == HistoryEvent.EventType.DEED and other.tick < e.tick \
						and other.payload.get("beast", "") == p["beast"] and other.payload.get("settlement_id") == p["settlement_id"] \
						and int(other.payload["beast_since"]) == int(p["beast_since"]) \
						and (other.payload.has("village") or bool(other.payload.get("dead", false))))
				check_eq(word != "", harmed and String(p["outcome"]) in ["slain", "both"],
					"a name for ending a beast that had taken somebody, and for no other hunt: %s" % e.description)
			"build":
				check(word != "", "what stands under a name gives one")
			"stay":
				check_eq(word != "", bool(p.get("dead", false)), "staying with the sick, if it was the end")
			"flee":
				check_eq(word != "", bool(p.get("capital", false)), "leaving them, if it was the capital")
	print("    %d deeds gave a name and %d did not" % [named, plain])
	check(named > 0 and plain > named, "most deeds should give no name")


## Once earned, kept: played on, everybody is still called what they were.
func _check_epithets_stay() -> void:
	var called := {}
	for id: StringName in GameState.people:
		var word := Biography.epithet_word(id)
		if word != "":
			called[id] = word
	for step in 3:
		SimTestHarness.advance(80)
		var changed := 0
		for id: StringName in called:
			changed += 0 if Biography.epithet_word(id) == called[id] else 1
		check_eq(changed, 0, "an epithet should not be lost or changed by what comes after")


# ---------------------------------------------------------------- the houses

func _check_houses() -> void:
	var bad: Array[String] = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false):
		var parts := Biography.of_house(house.org_id)
		var headings: Array[String] = []
		for part in parts:
			headings.append(part["heading"])
			if part["text"] == "" or not String(part["text"]).ends_with("。") or _has_leftovers(part["text"]):
				bad.append("%s %s: %s" % [house.display_name, part["heading"], part["text"]])
		check(headings.size() >= 3 and headings[0] == "興り", "a house's history begins with its beginning")
		check_eq(headings[-1], "いま" if house.is_active() else "断絶", "and ends where it stands")
		if not house.is_active():
			check(String(parts[-1]["text"]).contains(ChronicleText.year(house.dissolved_tick)), "with the year it ended")
		var parent := GameState.get_organization(house.parent_org_id)
		var origin := HistoryLog.find_event(house.origin_event_id)
		if parent != null and origin.event_type == HistoryEvent.EventType.SCHISM:
			check(String(parts[0]["text"]).contains(parent.display_name), "a branch names the house it left")
	check_eq(bad.slice(0, 3), [], "every paragraph should be whole")


## A branch is a house of the same 氏 that left this one. What else hangs from a house
## in the record, so that the lineage has one root, is not told as one.
func _check_who_is_a_branch() -> void:
	var found := 0
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false):
		var left := 0
		for m in Biography.moments_of_house(house.org_id):
			if m["kind"] == "branch":
				left += 1
				var branch := GameState.get_organization(m["org"])
				check(branch.uji_id == house.uji_id and branch.founding_tick > 0,
					"%s is no branch of %s" % [branch.formal_name(), house.formal_name()])
			elif m["kind"] == "founded" and m["parent"] != &"":
				check_eq(GameState.get_organization(m["parent"]).uji_id, house.uji_id, "a house comes out of its own 氏")
		var there := 0
		for id in house.child_org_ids:
			var child := GameState.get_organization(id)
			there += 1 if HistoryLog.find_event(child.origin_event_id).event_type == HistoryEvent.EventType.SCHISM else 0
		check_eq(left, there, "every house that left %s is told" % house.formal_name())
		found += left
	check_gt(float(found), 20.0, "there should be branches to tell of")


func _check_the_first_houses_are_no_branches() -> void:
	for world_seed: int in [7, 23, 61, 77, 108]:
		SimTestHarness.fresh_world(world_seed)
		var source := OrganizationLineageSource.new()
		for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
			var told := ""
			for part in Biography.of_house(house.org_id):
				told += part["text"]
			for row in Biography.annals_of_house(house.org_id):
				told += row["text"]
			for block: Dictionary in source._about_house(house):
				told += "%s%s" % [block.get("heading", ""), block.get("text", "")]
			check(not told.contains("分か") and not told.contains("分派") and not told.contains("分家") and not told.contains("本家"),
				"on the first day no house has come out of another: %s" % told)


## A save keeps the ground a great was judged on as it was written that day.
func _check_old_judgements_count_as_new_ones() -> void:
	var said := "その教えは国是となり、そこから%sの思想が生まれた。"
	for pair: Array in [["4", "4つ"], ["9", "9つ"], ["4つ", "4つ"], ["12", "12"]]:
		var great := {"text": said % pair[0], "basis": []}
		check_eq(Biography.as_it_turned_out(great), said % pair[1], "what is read of %s doctrines" % pair[0])
		check_eq(great["text"], said % pair[0], "the record itself is left as it was")


func _check_the_same_words_twice() -> void:
	var first := {}
	for id: StringName in GameState.people:
		first[id] = Biography.life_of(id)
	Biography.forget()
	LifeIndex.forget()
	var ids: Array = GameState.people.keys()
	ids.reverse()
	var changed := 0
	for id: StringName in ids:
		changed += 0 if Biography.life_of(id) == first[id] else 1
	check_eq(changed, 0, "a life should be told in the same words whoever was read before it")
	# And not all in the same shape.
	var openings := {}
	for id: StringName in ids:
		var text: String = first[id]
		openings[text.substr(text.length() - 6)] = true
	check_gt(float(openings.size()), 60.0, "lives should not all end alike")


# ------------------------------------------------------------- keeping up

func _check_the_index_keeps_up() -> void:
	_check_the_index_finds_what_a_search_finds("sixty years on")
	SaveManager.save_game(1)
	check(SaveManager.load_game(1), "the world should load")
	_check_the_index_finds_what_a_search_finds("after a load")
	SimTestHarness.advance(200)
	check_gt(float(HistoryLog.compact(SimClock.current_tick)), 0.0, "old years should be folded away")
	_check_the_index_finds_what_a_search_finds("after old years were folded")
	var bad: Array[String] = []
	for id: StringName in GameState.people:
		var text := Biography.life_of(id)
		if text == "" or _has_leftovers(text):
			bad.append("%s: %s" % [id, text])
	check_eq(bad.slice(0, 3), [], "lives should still read whole with the small events of old gone")
	var other := GameState.people.keys()[5] as StringName
	SimTestHarness.fresh_world(99)
	check(LifeIndex.events_of_person(other).size() < 4, "another world should begin its own index")


## A world saved before events said which house, what cause and who was the last.
func _check_an_old_record_can_be_read() -> void:
	SimTestHarness.eventful_world(41, 1600)
	for e in HistoryLog.buffer:
		if e.event_type in [HistoryEvent.EventType.SUCCESSION, HistoryEvent.EventType.DEATH, HistoryEvent.EventType.DISSOLVED]:
			for key: String in ["house", "cause", "service", "founding_house", "once_ruled", "last_person"]:
				e.payload.erase(key)
	Biography.forget()
	LifeIndex.forget()
	var bad: Array[String] = []
	for id: StringName in GameState.people:
		if Biography.life_of(id) == "" or _has_leftovers(Biography.life_of(id)):
			bad.append(Biography.life_of(id))
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false):
		for part in Biography.of_house(house.org_id):
			if part["text"] == "" or _has_leftovers(part["text"]) or String(part["text"]).contains("他家に"):
				bad.append(part["text"])
	check_eq(bad.slice(0, 3), [], "an old record should read whole, and claim nothing it does not say")
	_check_the_dead_joined_nothing()


## Such a world's splits renamed the dead with the living, into houses founded
## after them.
func _check_the_dead_joined_nothing() -> void:
	var seen := 0
	for e in HistoryLog.backbone.duplicate():
		var founded: Dictionary = e.payload.get("organization", {})
		if e.event_type != HistoryEvent.EventType.SCHISM or String(founded.get("kind", "")) != "HOUSE":
			continue
		var house := GameState.get_organization(StringName(founded["org_id"]))
		for p in GameState.house_members(house.parent_org_id, false):
			if p.is_alive() or p.death_tick >= house.founding_tick or p.birth_house_org_id != p.house_org_id \
					or not p.role_history.is_empty() or not p.spouse_ids.is_empty() or p.father_id == &"":
				continue
			(e.payload["moved_person_ids"] as Array).append(String(p.person_id))
			p.house_org_id = house.org_id
			seen += 1
			LifeIndex.forget()
			Biography.forget()
			var life := Biography.life_of(p.person_id)
			check(not life.contains("の者となった") and not life.contains("に従って") and not life.contains("に移った"),
				"somebody dead joined no house: %s" % life)
			break
		if seen >= 5:
			break
	check_gt(seen, 0, "a house should have branched after one of its own had died")


func _check_a_new_name_is_used() -> void:
	# One that founded its 氏, which goes by its name: in a young world all of the first
	# still stand, and centuries on there may be none.
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(40)
	var founders := GameState.organizations_of_kind(Organization.OrgKind.HOUSE).filter(
		func(h: Organization) -> bool: return h.uji_id == h.org_id)
	check(not founders.is_empty(), "a young world should have its first houses")
	if founders.is_empty():
		return
	var house: Organization = founders[0]
	var head := house.leader_person_id
	Biography.life_of(head)
	check(NamingService.rename_organization(house.org_id, "カワラ家"), "the house should take a new name")
	check(Biography.life_of(head).contains("カワラ家"), "and its people's lives use it at once")
	check(Biography.of_house(house.org_id)[0]["text"].contains("カワラ氏"), "as its own history does")


## "ザギ野を奪った": the place may be named anew long after its taker is dead.
func _check_a_renamed_place_is_in_the_epithet() -> void:
	SimTestHarness.eventful_world(SEED, TICKS)
	var found := false
	for id: StringName in GameState.people:
		var word := Biography.epithet_word(id)
		if found or not word.ends_with("を奪った") or word == "都を奪った":
			continue
		for place: SettlementState in GameState.world.settlements.values():
			if word != "%sを奪った" % place.display_name:
				continue
			found = true
			check(NamingService.rename_settlement(place.id, "サクラ谷"), "the place should take a new name")
			check_eq(Biography.epithet_word(id), "サクラ谷を奪った", "and so should the epithet, at once")
			check(not Biography.life_of(id).contains(word), "with nothing of the old one in the life")
			break
	check(found, "somebody should be known for a place they took")


# -------------------------------------------------------------- the causes

func _check_causes_of_death() -> void:
	SimTestHarness.fresh_world(7)
	GodPowerAPI.trigger_disaster(&"plague", &"", 1.5)
	SimTestHarness.advance(60)
	GodPowerAPI.set_harvest_modifier(0.2)
	SimTestHarness.advance(600)
	var deaths := 0
	var causes := {}
	for e in HistoryLog.buffer:
		if e.event_type != HistoryEvent.EventType.DEATH or not e.payload.has("age"):
			continue
		deaths += 1
		var cause := String(e.payload.get("cause", ""))
		if cause == "":
			continue
		causes[cause] = int(causes.get(cause, 0)) + 1
		check(int(e.payload["age"]) < Demography.OLD_AGE, "the old die of being old")
		check(e.description.begins_with(ChronicleText.death_times(cause, e.tick, e.subject_person_id))
			and ChronicleText.death_times(cause, e.tick, e.subject_person_id) != "", "and the sentence says so")
	check(causes.has("famine"), "a long famine should be named in some deaths: %s" % causes)
	var named := 0
	for cause: String in causes:
		named += int(causes[cause])
	check(named < deaths * 0.5, "but most deaths are not the times' doing: %d of %d" % [named, deaths])
