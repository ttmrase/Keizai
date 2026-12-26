class_name Watching
extends RefCounted

## What watching somebody brings the reader: which events are about them, what is
## worth a headline that otherwise would not be, how they are doing in a word,
## and who else might be worth following. All of it is reading.

## The mark of the watched, wherever they are drawn. Not the gold of what the god
## has foretold.
const COLOUR := Color("a9dce3")

## In a family of twenty-five somebody marries or dies every year. News of the
## ones far from the head of it comes no more often than this for one house.
const SLIGHT_GAP := 5 * SimConfig.TICKS_PER_YEAR
## With this few left, everybody in the house is close.
const FEW := 3
const PAUSE_KEY := "pause_for_watched"
const RULERS_KEY := "pause_for_rulers"
## The fastest the clock can run and still stop for a ruler nobody is following. Two
## seasons a second bring one in about half a minute; the step above that, every
## quarter of one, which is no longer watching a world but closing cards.
const RULERS_UP_TO := 2.0


## Whether the clock is to stop for the end of the merely watched. Off until the
## reader asks for it.
static func pauses() -> bool:
	return bool(UiSettings.get_value(PAUSE_KEY, false))


static func set_pauses(on: bool) -> void:
	UiSettings.set_value(PAUSE_KEY, on)


## Whether the clock, as fast as it is running now, stops for a ruler whose time ends.
## Until the reader says otherwise it does at the slower speeds; at the fastest the
## news bar tells it, and the card opens from there. Once they have chosen always or
## never, that holds at every speed. A ruler who falls comes with the rupture that
## brought it about.
static func pauses_for_rulers() -> bool:
	var chosen: Variant = rulers_choice()
	return chosen if chosen is bool else SimClock.time_scale <= RULERS_UP_TO


## What the reader has asked for: true (always), false (never), or null while it is left
## to the speed.
static func rulers_choice() -> Variant:
	var chosen: Variant = UiSettings.get_value(RULERS_KEY, "")
	return chosen if chosen is bool else null


## Takes what `rulers_choice` gives.
static func set_pauses_for_rulers(choice: Variant) -> void:
	UiSettings.set_value(RULERS_KEY, choice)


# ================================================================== the news

## Whose news an event is, of those being watched: {id, near}, or {}. `near` says
## whether it is something they would be asked about by name — their own doing,
## or their closest — rather than a cousin's wedding.
static func whose(e: HistoryEvent) -> Dictionary:
	if Watchlist.entries.is_empty():
		return {}
	var people: Array[StringName] = LifeIndex.people_in(e)
	for entry in Watchlist.entries:
		var person := GameState.get_person(entry["id"])
		if person != null and (people.has(person.person_id) or _is_kin_dying(e, person)):
			return {"id": person.person_id, "near": true}
	var bodies: Array[StringName] = LifeIndex.bodies_in(e)
	for id in _houses_of_those_in(e):
		if not bodies.has(id):
			bodies.append(id)
	for entry in Watchlist.entries:
		var house := GameState.get_organization(entry["id"])
		if house != null and bodies.has(house.org_id):
			return {"id": house.org_id, "near": _is_near(e, house)}
	return {}


## A child, a parent, or whoever they were married to.
static func _is_kin_dying(e: HistoryEvent, person: NotableIndividual) -> bool:
	if e.event_type != HistoryEvent.EventType.DEATH or not person.is_alive():
		return false
	var dead := e.subject_person_id
	return dead == person.father_id or dead == person.mother_id \
		or person.children_ids.has(dead) or person.spouse_ids.has(dead)


## The families of the people an event is about, where it names only the people.
static func _houses_of_those_in(e: HistoryEvent) -> Array[StringName]:
	var out: Array[StringName] = []
	match e.event_type:
		HistoryEvent.EventType.MARRIAGE:
			# One of the two has already moved to the other's house by now, and it
			# is news in the one that was left as well.
			for id in e.related_person_ids:
				var p := GameState.get_person(id)
				if p == null:
					continue
				out.append(p.house_org_id)
				if Watchlist.is_watched(p.birth_house_org_id) and p.birth_house_org_id != p.house_org_id \
						and Biography._house_before(p, e) == p.birth_house_org_id:
					out.append(p.birth_house_org_id)
		HistoryEvent.EventType.IDEOLOGY_SHIFT:
			pass
		_:
			var subject := GameState.get_person(e.subject_person_id)
			if subject != null:
				out.append(subject.house_org_id)
	return out


static func _is_near(e: HistoryEvent, house: Organization) -> bool:
	match e.event_type:
		HistoryEvent.EventType.BIRTH:
			var child := GameState.get_person(e.subject_person_id)
			return child != null and (_is_head_or_child(GameState.get_person(child.father_id), house, e)
				or _is_head_or_child(GameState.get_person(child.mother_id), house, e) or _is_few(house))
		HistoryEvent.EventType.MARRIAGE:
			for id in e.related_person_ids:
				if _is_head_or_child(GameState.get_person(id), house, e):
					return true
			return _is_few(house)
		HistoryEvent.EventType.DEATH:
			var dead := GameState.get_person(e.subject_person_id)
			if dead == null or bool(e.payload.get("assassinated", false)) \
					or bool(e.payload.get("killed_in_battle", false)) or bool(e.payload.get("executed", false)):
				return true
			var head := GameState.get_current_leader(house.org_id)
			return _is_head_or_child(dead, house, e) or _is_few(house) \
				or (head != null and head.spouse_ids.has(dead.person_id))
	return true


static func _is_few(house: Organization) -> bool:
	return GameState.house_members(house.org_id).size() <= FEW


## The head, or a child of the head. Whoever led it until this very event counts:
## by the time a death is heard of, the seat is already empty.
static func _is_head_or_child(p: NotableIndividual, house: Organization, e: HistoryEvent) -> bool:
	if p == null:
		return false
	for one: NotableIndividual in [p, GameState.get_person(p.father_id), GameState.get_person(p.mother_id)]:
		if one == null:
			continue
		for t in one.role_history:
			if t.org_id == house.org_id and (t.is_current() or t.end_event_id == e.event_id):
				return true
	return false


## Marks a headline as being about somebody watched, and raises to one what the
## news would have passed over. `told` remembers, for each house, when its last
## slight news was given; it is the caller's to keep.
static func mark(e: HistoryEvent, item: Dictionary, told: Dictionary = {}) -> Dictionary:
	var about := whose(e)
	if about.is_empty():
		return item
	var id: StringName = about["id"]
	var near: bool = about["near"]
	if e.event_type == HistoryEvent.EventType.DEED:
		_of_theirs(e, item)
	if int(item["weight"]) == NewsFeed.Weight.NONE:
		item = _raised(e, id)
		if int(item["weight"]) == NewsFeed.Weight.NONE:
			return item
		if not near:
			if e.event_type == HistoryEvent.EventType.BIRTH \
					or e.tick - int(told.get(id, -SLIGHT_GAP)) < SLIGHT_GAP:
				return {"weight": NewsFeed.Weight.NONE}
			told[id] = e.tick
	item["watched"] = id
	item["slight"] = not near
	return item


## A deed, told as news of those it is about: whether it is to their credit or not is
## what whoever follows them asks first. What was done is in the line under it, and the
## article it leads to has what came before.
static func _of_theirs(e: HistoryEvent, item: Dictionary) -> void:
	var look := Glyph.deed_look(e.payload)
	item["glyph"] = look["glyph"]
	item["colour"] = look["colour"]
	item["tab"] = "chronicle"
	item["label"] = deed_label(e.payload)


static func deed_label(payload: Dictionary) -> String:
	match String(payload.get("kind", "")):
		"hunt":
			return "武勲" if String(payload.get("outcome", "")) != "fell" else "魔物に倒れる"
		"harm":
			return "領地の災い"
		"open", "stay":
			return "善行"
		"hoard", "flee":
			return "悪評"
	return "事績"


## The quiet entries of the record that are news of somebody watched.
static func _raised(e: HistoryEvent, id: StringName) -> Dictionary:
	var none := {"weight": NewsFeed.Weight.NONE}
	if e.description.strip_edges().is_empty():
		return none
	var told: Array = []       # label, colour, glyph, screen
	match e.event_type:
		HistoryEvent.EventType.BIRTH:
			told = ["誕生", Palette.GOOD, &"people", "lineage"]
		HistoryEvent.EventType.MARRIAGE:
			told = ["婚姻", Palette.HOUSE, &"rings", "lineage"]
		HistoryEvent.EventType.DEATH:
			told = ["訃報", Palette.TEXT_MUTED.lightened(0.15), &"candle", "lineage"]
		HistoryEvent.EventType.SUCCESSION:
			var org := GameState.get_organization(e.subject_org_id)
			told = ["代替わり" if org != null and org.kind == Organization.OrgKind.HOUSE else "就任",
				Palette.HOUSE, &"crown", "lineage"]
		HistoryEvent.EventType.SCHISM:
			told = ["分家", Palette.HOUSE, &"tree", "lineage"]
		HistoryEvent.EventType.DISSOLVED:
			if e.subject_org_id == id:
				told = ["断絶", Palette.TEXT_MUTED, &"banner", "lineage"]
		HistoryEvent.EventType.OFFICE:
			match String(e.payload.get("action", "")):
				"appoint":
					told = ["任官", Palette.POLITY, &"seal", "power"]
				"vacate":
					told = ["退任", Palette.POLITY, &"seal", "power"]
				"hereditary":
					told = ["家職", Palette.ACCENT, &"seal", "power"]
				"uji_chief":
					told = ["氏の長者", Palette.HOUSE, &"banner", "lineage"]
				"merit":
					told = ["武功", Palette.ACCENT, &"swords", "lineage"]
		HistoryEvent.EventType.INTRIGUE:
			match String(e.payload.get("action", "")):
				"begin":
					told = ["政争", Palette.HOUSE, &"dagger", "incidents"]
				"resolve":
					told = ["政争の終わり", Palette.HOUSE, &"dagger", "incidents"]
		HistoryEvent.EventType.POWER_TRANSFER:
			if bool(e.payload.get("escheat", false)):
				# To the house that ended it is what it left; to whoever else is watched —
				# the house that has it now, or the head of that house — it is a gain.
				told = ["遺領" if String(id) == String(e.payload.get("from_house_id", "")) else "加増",
					Palette.HOUSE, &"banner", "map"]
			elif e.payload.has("person_fate"):
				told = ["その後", Palette.TEXT_MUTED, &"people", "chronicle"]
		HistoryEvent.EventType.FOUNDING, HistoryEvent.EventType.IDEOLOGY_SHIFT, \
				HistoryEvent.EventType.RENAMED, HistoryEvent.EventType.EPOCH_SUMMARY, \
				HistoryEvent.EventType.CONFLICT_DECLARED, HistoryEvent.EventType.CONFLICT_RESOLVED, \
				HistoryEvent.EventType.DOCTRINE:
			pass
		_:
			# A kind of entry this does not know, about one of them: still theirs.
			if e.subject_person_id == id or e.subject_org_id == id \
					or GameState.get_person(e.subject_person_id) != null:
				told = ["知らせ", Palette.HOUSE, &"scroll", "lineage"]
	if told.is_empty():
		return none
	return NewsFeed._item(e, NewsFeed.Weight.NOTABLE, told[0], told[1], told[2], told[3])


# =============================================================== how they are

const PLAIN := 0
const UNEASY := 1
const GONE := 2


## How somebody or some house is doing, in a word or two: [text, one of the
## above]. The most pressing thing there is to say.
static func state_of(id: StringName) -> Array:
	var tick := SimClock.current_tick
	var person := GameState.get_person(id)
	if person != null:
		var age := person.age_years(tick)
		if not person.is_alive():
			return ["享年%d" % age, GONE]
		for state: Dictionary in Intrigue.active():
			if String(id) in [String(state.get("instigator_person", "")), String(state.get("target_person", ""))]:
				return ["政争中", UNEASY]
		return ["%d歳" % age, PLAIN]
	var house := GameState.get_organization(id)
	if house == null:
		return ["", GONE]
	if not house.is_active():
		return ["%s絶" % ChronicleText.year_short(house.dissolved_tick), GONE]
	var left := GameState.house_members(id).size()
	if left <= FEW:
		return ["あと%d人" % left, UNEASY]
	if not Intrigue.involving(id).is_empty():
		return ["政争中", UNEASY]
	var realm := CivilWar.realm_of_house(house)
	if realm != &"" and CivilWar.is_at_war(realm):
		return ["戦の中", UNEASY]
	var head := GameState.get_current_leader(id)
	if head == null:
		return ["当主なし", UNEASY]
	return ["当主%d歳" % head.age_years(tick),
		PLAIN if head.is_adult(tick) else UNEASY]


## The name there is room for on a chip.
static func short_name_of(id: StringName) -> String:
	var person := GameState.get_person(id)
	if person != null:
		return person.given_name
	var org := GameState.get_organization(id)
	return org.short_name() if org != null else ""


# =============================================================== worth watching

const OFFERS := 5
## Of one kind of reason no more than this, or a restless age offers nothing but
## new lords.
const OF_ONE_KIND := 2
## A family raised this lately is on its way up; a name earned this lately is news.
const LATELY := 20 * SimConfig.TICKS_PER_YEAR


## Those who might be worth following now: [{id, why, kind, weight}], each with the
## reason in a few words. An offer and nothing more — nobody is ever put on the
## list but by the reader.
static func offers() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var tick := SimClock.current_tick
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if not house.is_noble():
			continue
		var living := GameState.house_members(house.org_id)
		var head := GameState.get_current_leader(house.org_id)
		var blood := living.filter(func(p: NotableIndividual) -> bool:
			return HouseNaming.is_of_the_blood(p, house)).size()
		if blood <= 1:
			_offer(out, house.org_id, "血を継ぐ者は、あと一人" if blood == 1 else "血を継ぐ者が、もういない", &"last", 5.0)
		elif head != null and not head.is_adult(tick):
			_offer(out, house.org_id, "当主の%sはまだ%d歳" % [head.given_name, head.age_years(tick)], &"child", 4.0)
		elif house.founding_tick > 0:
			var rose := _last_rising(house, tick)
			if rose >= 0:
				_offer(out, house.org_id, "%sに身を起こした、新興の家" % ChronicleText.year(rose), &"risen",
					2.0 + 0.9 * float(rose) / maxf(1.0, tick))
	for realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		var ruler := GameState.get_current_leader(realm.org_id)
		if ruler != null and not ruler.is_adult(tick):
			_offer(out, ruler.person_id, "%d歳で%sの%s" % [ruler.age_years(tick), realm.formal_name(),
				realm.leadership_title], &"child_ruler", 5.5)
	for p in GameState.living_people():
		if p.role_history.is_empty() and p.office_history.is_empty():
			continue
		var word := Biography.epithet_word(p.person_id)
		if word == "":
			continue
		for claim: Array in Biography.epithet_claims(p):
			if claim[0] == word and tick - int(claim[1]) <= LATELY:
				_offer(out, p.person_id, "「%s%s」と呼ばれはじめた" % [word, p.given_name], &"named",
					3.0 + 0.9 * float(claim[1]) / maxf(1.0, tick))
				break
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["weight"] > b["weight"] if a["weight"] != b["weight"] else String(a["id"]) < String(b["id"]))
	var kinds := {}
	var few: Array[Dictionary] = []
	for offer in out:
		var kind: StringName = offer["kind"]
		kinds[kind] = int(kinds.get(kind, 0)) + 1
		if int(kinds[kind]) <= OF_ONE_KIND and few.size() < OFFERS:
			few.append(offer)
	return few


static func _offer(out: Array[Dictionary], id: StringName, why: String, kind: StringName,
		weight: float) -> void:
	if not Watchlist.is_watched(id):
		out.append({"id": id, "why": why, "kind": kind, "weight": weight})


## When a family was last raised among the nobility, if lately; -1 if not.
static func _last_rising(house: Organization, tick: int) -> int:
	var theirs := LifeIndex.events_of_house(house.org_id)
	for i in range(theirs.size() - 1, -1, -1):
		var e := theirs[i]
		if tick - e.tick > LATELY:
			break
		if e.subject_org_id == house.org_id and bool(e.payload.get("house_rising", false)):
			return e.tick
	return -1
