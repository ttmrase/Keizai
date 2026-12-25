class_name Farewells
extends RefCounted

## 別れ — what is said when somebody or some house worth remembering is gone.
##
## Three kinds. 訃報 for somebody who died: one of the greats, or one the reader
## was watching. 治世の総評 for the head of a state, whether they died in the seat
## or lost it: how long, what became of the world meanwhile, who came after. 家の
## 墓碑 for a house: how long it stood, whom it gave the world, who was the last.
##
## Nothing is recorded for any of it. An ending is an event already; this reads
## the rest out of the record when the card is opened, so an old one can be read
## again and says what is known by then.
##
## A farewell is known by the event that ended it:
##   kind     &"reign" | &"person" | &"house"
##   event    StringName   the event
##   subject  StringName   who it is about: a person, or a house
##   org      StringName   for a reign, the state
##   tick     int
##   marked   bool         the world itself marks it (a ruler, a great, a house
##                         of the first day, one that ruled or held land)
##   pauses   bool         it stops the clock as a rupture does
##   fell     bool         for a reign, that it was not death that ended it

const REIGN := &"reign"
const PERSON := &"person"
const HOUSE := &"house"

## A family that has been out of the highest seat this long comes back to it.
const RETURN_YEARS := 30
## A change smaller than this is none to speak of.
const STEADY := 0.03


# ================================================================ whose, and when

## The farewell an event calls for, or {}. Asked of every event as it happens, so
## everything but the few that end something is let go at the first look.
static func due(e: HistoryEvent) -> Dictionary:
	match e.event_type:
		HistoryEvent.EventType.DEATH:
			var reign := _reign_ended_by(e, GameState.get_person(e.subject_person_id))
			if not reign.is_empty():
				reign["pauses"] = Watching.pauses_for_rulers() \
					or (Watching.pauses() and Watchlist.is_watched(e.subject_person_id))
				return reign
			var great := Greatness.is_great(e.subject_person_id)
			if great or Watchlist.is_watched(e.subject_person_id):
				return _entry(PERSON, e, e.subject_person_id, &"", great, great or Watching.pauses())
		HistoryEvent.EventType.SUCCESSION:
			var org := GameState.get_organization(e.subject_org_id)
			if org != null and org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
				return _reign_ended_by(e, GameState.get_person(StringName(e.payload.get("previous_leader_id", ""))))
		HistoryEvent.EventType.POWER_TRANSFER:
			if bool(e.payload.get("regime_change", false)):
				return _reign_ended_by(e, LifeIndex.last_head(e.subject_org_id))
		HistoryEvent.EventType.DISSOLVED:
			var org := GameState.get_organization(e.subject_org_id)
			if org == null:
				return {}
			if org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
				return _reign_ended_by(e, LifeIndex.last_head(org.org_id))
			if org.kind == Organization.OrgKind.HOUSE:
				var grand := _is_grand(org, e)
				if grand or org.is_noble() or Watchlist.is_watched(org.org_id):
					return _entry(HOUSE, e, org.org_id, &"", grand or org.is_noble(),
						grand or (Watchlist.is_watched(org.org_id) and Watching.pauses()))
	return {}


## A house of the first day, or one that gave a state its head.
static func _is_grand(house: Organization, e: HistoryEvent) -> bool:
	return HouseNaming.founded_uji(house) or bool(e.payload.get("once_ruled", false))


static func _reign_ended_by(e: HistoryEvent, ruler: NotableIndividual) -> Dictionary:
	if ruler == null:
		return {}
	for t in ruler.role_history:
		if t.end_event_id == e.event_id and _is_state(t.org_id):
			return _entry(REIGN, e, ruler.person_id, t.org_id, true, true)
	return {}


## Whether a farewell takes the screen as it happens: a ruler's end, a great
## house's, and whoever the reader chose to follow. Of any other the reader is told
## in the news bar, and can open it from there: to cover the screen for a family
## they never looked at would cost them years of the world while they read.
static func takes_the_screen(farewell: Dictionary) -> bool:
	return bool(farewell["pauses"]) or bool(farewell["fell"]) or Watchlist.is_watched(farewell["subject"])


static func _entry(kind: StringName, e: HistoryEvent, subject: StringName, org: StringName,
		marked: bool, pauses: bool) -> Dictionary:
	return {"kind": kind, "event": e.event_id, "subject": subject, "org": org, "tick": e.tick,
		"marked": marked, "pauses": pauses,
		"fell": kind == REIGN and e.event_type != HistoryEvent.EventType.DEATH}


## 追憶 — every farewell there has been in this world, the latest first: those the
## world marks, and those the reader was watching.
static func all() -> Array[Dictionary]:
	var found := {}
	for realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
		for entry: Array in GameState.tenures_of(realm.org_id):
			var t: RoleTenure = entry[1]
			var e := HistoryLog.find_event(t.end_event_id) if t.end_tick >= 0 else null
			if e != null:
				found[e.event_id] = _entry(REIGN, e, (entry[0] as NotableIndividual).person_id, realm.org_id, true, true)
	var gone: Array[StringName] = []
	for great in GameState.greats:
		gone.append(StringName(great["person_id"]))
	for entry in Watchlist.kept:
		gone.append(entry["id"])
	for id in gone:
		var p := GameState.get_person(id)
		if p != null and not p.is_alive() and not found.has(p.death_event_id):
			var e := HistoryLog.find_event(p.death_event_id)
			if e != null:
				found[e.event_id] = _entry(PERSON, e, id, &"", Greatness.is_great(id), false)
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false):
		if house.is_active():
			continue
		var e := _ending_of(house)
		if e != null and (_is_grand(house, e) or house.is_noble() or gone.has(house.org_id)):
			found[e.event_id] = _entry(HOUSE, e, house.org_id, &"", _is_grand(house, e) or house.is_noble(), false)
	var out: Array[Dictionary] = []
	out.assign(found.values())
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["tick"] > b["tick"] if a["tick"] != b["tick"] else String(a["event"]) < String(b["event"]))
	return out


static func _ending_of(house: Organization) -> HistoryEvent:
	var theirs := LifeIndex.events_of_house(house.org_id)
	for i in range(theirs.size() - 1, -1, -1):
		if theirs[i].event_type == HistoryEvent.EventType.DISSOLVED and theirs[i].subject_org_id == house.org_id:
			return theirs[i]
	return null


## The farewell to somebody or some house, if there was one and it can be read
## again: what the sheet of the dead offers. {} for everybody else.
static func of_subject(id: StringName) -> Dictionary:
	var person := GameState.get_person(id)
	var house := GameState.get_organization(id)
	if (person == null or person.is_alive()) and (house == null or house.is_active()):
		return {}
	var best := {}
	if person != null:
		for t in person.role_history:
			var e := HistoryLog.find_event(t.end_event_id) if _is_state(t.org_id) and t.end_tick >= 0 else null
			if e != null and (best.is_empty() or e.tick >= int(best["tick"])):
				best = _entry(REIGN, e, id, t.org_id, true, true)
		if best.is_empty():
			var e := HistoryLog.find_event(person.death_event_id)
			var great := Greatness.is_great(id)
			if e != null and (great or not Watchlist.kept_for(e.event_id).is_empty()):
				best = _entry(PERSON, e, id, &"", great, false)
		return best
	if house.kind != Organization.OrgKind.HOUSE:
		return {}
	var e := _ending_of(house)
	if e == null:
		return {}
	var marked := _is_grand(house, e) or house.is_noble()
	return _entry(HOUSE, e, id, &"", marked, false) \
		if marked or not Watchlist.kept_for(e.event_id).is_empty() else {}


# ==================================================================== the words

const LABELS := {REIGN: "治世の総評", PERSON: "訃報", HOUSE: "家の墓碑"}


## A farewell in full, written for a card:
##   label, title, epithet, span     what it is, whose, what they were called, when
##   word      String   the reign or the house in three or four characters, or ""
##   face      StringName, age int   whose likeness, at what age; or
##   arms      StringName            whose arms
##   prose     String   the life, or the end
##   facts     Array    [[label, words]]
##   after     Array    [{id, caption, text}]  who can be gone to from here
##   note      String   a thing worth saying aloud of whoever came next: a family
##                      back after centuries
##   watched   String   how long the reader had been watching, or ""
##   heir      StringName  who might be watched in their place, or &""
##   colour, glyph, focus            how to draw it and where it leads
static func read(farewell: Dictionary) -> Dictionary:
	var e := HistoryLog.find_event(farewell["event"])
	if e == null:
		return {}
	var out := {"label": LABELS[farewell["kind"]], "epithet": "", "word": "", "face": &"", "age": -1,
		"arms": &"", "prose": "", "facts": [], "after": [], "note": "", "watched": "", "heir": &"",
		"glyph": &"candle", "colour": Palette.TEXT_MUTED}
	match farewell["kind"]:
		REIGN:
			_read_reign(farewell, e, out)
		PERSON:
			_read_person(farewell, e, out)
		HOUSE:
			_read_house(farewell, e, out)
	var kept := Watchlist.kept_for(e.event_id)
	if not kept.is_empty():
		var years := _years(int(kept["since"]), e.tick)
		out["watched"] = "見守りはじめて%d年目の別れであった。" % years if years > 0 \
			else "見守りはじめて間もない別れであった。"
	out["heir"] = successor_of(farewell["subject"])
	return out


## The same in one line, for a list or for a card about something larger.
static func line_of(farewell: Dictionary) -> Dictionary:
	var subject: StringName = farewell["subject"]
	match farewell["kind"]:
		REIGN:
			var t := _tenure_of(farewell)
			var state := GameState.get_organization(farewell["org"])
			var p := GameState.get_person(subject)
			var over := "" if p.death_event_id == farewell["event"] else "　座を失う"
			return {"title": "%s%s" % [_seat_title(t, state), ChronicleText.named(p, _house_of(p, t))],
				"text": "%s%s" % [_reigned(t), over if over != "" else "　享年%d" % p.age_years(farewell["tick"])],
				"colour": Palette.POLITY}
		PERSON:
			var p := GameState.get_person(subject)
			return {"title": ChronicleText.named(p), "text": "享年%d" % p.age_years(farewell["tick"]),
				"colour": Palette.ACCENT if farewell["marked"] else Watching.COLOUR}
	var house := GameState.get_organization(subject)
	return {"title": house.formal_name(), "text": "%d年の家" % _years(house.founding_tick, house.dissolved_tick),
		"colour": Palette.HOUSE}


# ------------------------------------------------------------------- 治世の総評

static func _read_reign(farewell: Dictionary, e: HistoryEvent, out: Dictionary) -> void:
	var p := GameState.get_person(farewell["subject"])
	var state := GameState.get_organization(farewell["org"])
	var t := _tenure_of(farewell)
	var died := p.death_event_id == e.event_id
	out["label"] = "訃報　治世の総評" if died else "治世の総評"
	out["colour"] = Palette.POLITY
	out["glyph"] = &"crown"
	out["title"] = ChronicleText.named(p, _house_of(p, t))
	out["epithet"] = Biography.epithet_of(p.person_id)
	out["span"] = "%s　%s第%d代%s　%s" % [ChronicleText.year_label(ChronicleText.year_of(e.tick)), state.formal_name(),
		_place_in_roll(state, t), t.title, _reigned(t)]
	out["face"] = p.person_id
	# Not age_years, which for the dead is always the age they died at: whoever lost
	# the seat alive is drawn as they were then.
	out["age"] = SagaSheet.age_at(p, e.tick)
	out["prose"] = Biography.life_of(p.person_id)
	out["focus"] = {"tab": "lineage", "person": p.person_id}
	var told := _reign_facts(state, t)
	out["word"] = _reign_word(told, _years(t.start_tick, t.end_tick), e)
	out["facts"] = told["rows"]
	if not died:
		(out["facts"] as Array).push_front(["終わり", _how_it_fell(e, state)])
	var next := _who_followed(state, t)
	if not next.is_empty():
		var heir: NotableIndividual = next["person"]
		var kin := ChronicleText.kin(heir, p)
		out["after"].append({"id": heir.person_id, "caption": "次の国の長",
			"text": "%s%s" % [kin + "の" if kin != "" else "", ChronicleText.named(heir, next["house"])]})
		out["note"] = return_of(heir, next["tenure"])


## "在位26年", or that it was not one.
static func _reigned(t: RoleTenure) -> String:
	var years := _years(t.start_tick, t.end_tick)
	return "在位%d年" % years if years > 0 else "在位一年に満たず"


static func _seat_title(t: RoleTenure, state: Organization) -> String:
	return t.title if t.title != "" else state.leadership_title


static func _tenure_of(farewell: Dictionary) -> RoleTenure:
	for t in GameState.get_person(farewell["subject"]).role_history:
		if t.end_event_id == farewell["event"] and t.org_id == farewell["org"]:
			return t
	return null


static func _place_in_roll(state: Organization, t: RoleTenure) -> int:
	var roll := GameState.leader_roll(state.org_id)
	for i in roll.size():
		if roll[i]["tenure"] == t:
			return i + 1
	return 1


static func _how_it_fell(e: HistoryEvent, state: Organization) -> String:
	var name := EventNames.of_event(e)
	match e.event_type:
		HistoryEvent.EventType.POWER_TRANSFER:
			return "%sにより座を追われた" % (name if name != "" else "政変")
		HistoryEvent.EventType.DISSOLVED:
			# What brought a state down is written on what took its place.
			for other in LifeIndex.events_of_house(state.org_id):
				if other.tick == e.tick and other != e and EventNames.of_event(other) != "" and name == "":
					name = EventNames.of_event(other)
			return "%sで国が倒れ、座を失った" % name if name != "" else "国が倒れ、座を失った"
	return "存命のまま座を譲った"


## What the world was when a reign began and when it ended, and what happened in
## between: {rows: [[label, words]], and the counts `_reign_word` goes by}.
static func _reign_facts(state: Organization, t: RoleTenure) -> Dictionary:
	var rows: Array = []
	var out := {"rows": rows, "people": 1.0, "war_years": 0, "wars": 0, "quarrels": 0, "ruptures": 0}
	var before := _annal_at(t.start_tick)
	var after := _annal_at(t.end_tick)
	if not before.is_empty() and not after.is_empty() and before != after:
		out["people"] = float(after[Annals.POPULATION]) / maxf(1.0, float(before[Annals.POPULATION]))
		rows.append(["世の民", "%s人ほどのまま" % count_words(after[Annals.POPULATION])
			if absf(float(out["people"]) - 1.0) < STEADY
			else "%s人から%s人へ（%s）" % [count_words(before[Annals.POPULATION]),
				count_words(after[Annals.POPULATION]), _change(out["people"])]])
		rows.append(["世の富", _change(float(after[Annals.WEALTH]) / maxf(1.0, float(before[Annals.WEALTH])))])
	var lands_before := lands_of(state.org_id, t.start_tick, true)
	var lands_after := lands_of(state.org_id, t.end_tick, false)
	if lands_before != lands_after:
		rows.append(["国の地", "%d地方から%d地方へ" % [lands_before, lands_after]])
	var wars: Array[String] = []
	var facts := Timeline.facts()
	for war_id: String in facts["war_order"]:
		var war: Dictionary = facts["wars"][war_id]
		if not state.org_id in [war["a"], war["b"]] or int(war["start"]) > t.end_tick \
				or (int(war["end"]) >= 0 and int(war["end"]) < t.start_tick):
			continue
		var name := EventNames.of_id(StringName(war_id))
		wars.append(name if name != "" else "%sからの戦" % ChronicleText.year(war["start"]))
		out["war_years"] += _years(maxi(t.start_tick, war["start"]),
			t.end_tick if int(war["end"]) < 0 else mini(t.end_tick, war["end"])) + 1
	out["wars"] = wars.size()
	if not wars.is_empty():
		rows.append(["戦", "・".join(wars.slice(0, 2)) + ("ほか、合わせて%d度" % wars.size() if wars.size() > 2 else "")])
	var quarrels: Array[String] = []
	var named := ""
	for e in LifeIndex.events_of_house(state.org_id):
		if e.event_type != HistoryEvent.EventType.INTRIGUE or e.tick < t.start_tick or e.tick > t.end_tick \
				or String(e.payload.get("action", "")) != "resolve" or String(e.payload.get("outcome", "")) == "faded":
			continue
		quarrels.append(String(e.event_id))
		if named == "" or bool(e.payload.get("major", false)):
			named = EventNames.of_event(e) if EventNames.of_event(e) != "" else named
	out["quarrels"] = quarrels.size()
	if not quarrels.is_empty():
		rows.append(["政争", "%d度%s" % [quarrels.size(), "" if named == "" else
			("（%s）" if quarrels.size() == 1 else "（%sほか）") % named]])
	# What broke while they sat there. What ended the reign has a line of its own.
	var ruptures: Array[String] = []
	for e in LifeIndex.events_of_house(state.org_id):
		if e.event_type != HistoryEvent.EventType.INCIDENT or e.tick <= t.start_tick or e.tick > t.end_tick:
			continue
		out["ruptures"] += 1
		if e.tick < t.end_tick:
			var name := EventNames.of_event(e)
			ruptures.append(name if name != "" else Incidents.label_of(StringName(e.payload.get("incident_kind", ""))))
	if not ruptures.is_empty():
		rows.append(["変事", _some(ruptures, 2, "度")])
	var struck: Array[String] = []
	for fell: Array in facts["calamities"]:
		var def := ContentRegistry.get_disaster(fell[2])
		if def != null and not def.is_benevolent and int(fell[0]) >= t.start_tick and int(fell[0]) <= t.end_tick \
				and not struck.has(def.display_name):
			struck.append(def.display_name)
	if not struck.is_empty():
		rows.append(["災い", "・".join(struck)])
	return out


## What a reign would be called for short. Only where it was something: how it ended
## first, for a country that fell was not quiet, however still the years before.
static func _reign_word(told: Dictionary, years: int, ending: HistoryEvent) -> String:
	if ending.event_type == HistoryEvent.EventType.DISSOLVED:
		return "亡国の世"
	if ending.event_type == HistoryEvent.EventType.POWER_TRANSFER:
		return "覆された世"
	if years < 3:
		return "束の間の世"
	if int(told["war_years"]) >= 2 and int(told["war_years"]) * 3 >= years:
		return "戦の世"
	if float(told["people"]) <= 0.8:
		return "痩せゆく世"
	if int(told["quarrels"]) >= 3 and int(told["quarrels"]) * 10 >= years:
		return "政争の世"
	if float(told["people"]) >= 1.25:
		return "栄えの世"
	if int(told["ruptures"]) > 0:
		return "乱れた世"
	if int(told["wars"]) == 0 and int(told["quarrels"]) == 0 and years >= 15:
		return "静かな世"
	return "長き世" if years >= 40 else ""


## The five-yearly note nearest before a season, or [] where there is none within
## one stride: what was not written down is not guessed at. The first is written at
## the end of a world's first season, and stands for the day it began as well.
static func _annal_at(tick: int) -> Array:
	var world := GameState.world
	var best: Array = []
	for row: Array in world.annals:
		if int(row[Annals.TICK]) > tick:
			break
		best = row
	if best.is_empty() and tick <= 0 and not world.annals.is_empty() \
			and int(world.annals[0][Annals.TICK]) <= Annals.FIRST_STRIDE:
		return world.annals[0]
	return best if not best.is_empty() and tick - int(best[Annals.TICK]) <= world.annals_stride else []


## How many regions answered to a state in a season, followed through the record.
## `settled` counts what that very season gave and took; without it, what stood
## before the season's changes.
static func lands_of(state_id: StringName, tick: int, settled: bool) -> int:
	var owner: Dictionary[StringName, StringName] = {}
	for e in HistoryLog.backbone:
		if e.tick > tick or (e.tick == tick and not settled):
			break
		match e.event_type:
			HistoryEvent.EventType.FOUNDING, HistoryEvent.EventType.SCHISM:
				var born: Dictionary = e.payload.get("organization", {})
				if String(born.get("kind", "")) != "POLITICAL_SYSTEM":
					continue
				for id: Variant in born.get("governs_settlement_ids", []):
					owner[StringName(id)] = e.subject_org_id
				for id: Variant in e.payload.get("seceded_settlements", []):
					owner[StringName(id)] = e.subject_org_id
			HistoryEvent.EventType.POWER_TRANSFER:
				if e.payload.has("war_id"):
					if not bool(e.payload.get("estate", false)):
						for id: Variant in e.payload.get("settlement_ids", []):
							owner[StringName(id)] = e.subject_org_id
				elif String(e.payload.get("settlement_id", "")) != "":
					owner[StringName(e.payload["settlement_id"])] = e.subject_org_id
			HistoryEvent.EventType.DISSOLVED:
				var heir := StringName(e.payload.get("succeeded_by", ""))
				if heir != &"":
					for id: StringName in owner:
						if owner[id] == e.subject_org_id:
							owner[id] = heir
	return owner.values().count(state_id)


## Who took a body's seat after a tenure ended: {person, tenure, house}, or {}.
## Where a state ended with it, whoever first led what took its place.
static func _who_followed(state: Organization, t: RoleTenure) -> Dictionary:
	if state == null:
		return {}
	var seats: Array[StringName] = [state.org_id]
	var ending := HistoryLog.find_event(t.end_event_id)
	if ending != null and ending.event_type == HistoryEvent.EventType.DISSOLVED:
		seats.append(StringName(ending.payload.get("succeeded_by", "")))
	elif not state.is_active() and t.end_tick == state.dissolved_tick:
		for e in LifeIndex.events_of_house(state.org_id):
			if e.event_type == HistoryEvent.EventType.DISSOLVED:
				seats.append(StringName(e.payload.get("succeeded_by", "")))
	for seat in seats:
		for entry: Dictionary in GameState.leader_roll(seat):
			var next: RoleTenure = entry["tenure"]
			if next != t and (next.start_tick >= t.end_tick or next.end_tick < 0 or next.end_tick > t.end_tick):
				return {"person": entry["person"], "tenure": next, "house": _house_of(entry["person"], next)}
	return {}


## "テディニ家が366年ぶりに国の長に戻った。" — said when a family that once gave a
## state its head does so again after a lifetime or more. "" otherwise.
static func return_of(ruler: NotableIndividual, t: RoleTenure) -> String:
	var house := _house_of(ruler, t)
	if house == &"" or GameState.get_organization(house) == null:
		return ""
	var last := -1
	for realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
		for entry: Array in GameState.tenures_of(realm.org_id):
			var other: RoleTenure = entry[1]
			if other == t or other.start_tick > t.start_tick or _house_of(entry[0], other) != house:
				continue
			if other.end_tick < 0 or other.end_tick >= t.start_tick:
				return ""
			last = maxi(last, other.end_tick)
	var years := _years(last, t.start_tick)
	if last < 0 or years < RETURN_YEARS:
		return ""
	return "%sが%d年ぶりに国の長に戻った。" % [GameState.get_organization(house).formal_name(), years]


# ------------------------------------------------------------------------ 訃報

static func _read_person(farewell: Dictionary, e: HistoryEvent, out: Dictionary) -> void:
	var p := GameState.get_person(farewell["subject"])
	var greats := Greatness.entries_of(p.person_id)
	out["title"] = ChronicleText.named(p)
	out["epithet"] = Biography.epithet_of(p.person_id)
	out["span"] = "%s　%s〜%s　享年%d" % [ChronicleText.year_label(ChronicleText.year_of(e.tick)),
		ChronicleText.year(p.birth_tick), ChronicleText.year(p.death_tick), p.age_years(e.tick)]
	out["face"] = p.person_id
	out["age"] = p.age_years(e.tick)
	out["colour"] = Palette.ACCENT if not greats.is_empty() else Watching.COLOUR
	out["prose"] = Biography.life_of(p.person_id)
	out["focus"] = {"tab": "lineage", "person": p.person_id}
	for great in greats:
		out["facts"].append(["偉人", "%s「%s」" % [Greatness.field_label(great["field"]), great["title"]]])
	var left := _children_left(p)
	if not left.is_empty():
		out["facts"].append(["遺した子", "%d人" % left.size()])
	# Read again centuries on, it still says who came next and not who is there now.
	var q: NotableIndividual = null
	var seat := Biography._seat_at_the_end(p)
	var next := _who_followed(GameState.get_organization(seat.org_id), seat) if seat != null else {}
	if not next.is_empty():
		q = next["person"]
	elif not left.is_empty():
		q = left[0]
	if q != null:
		var kin := ChronicleText.kin(q, p)
		out["after"].append({"id": q.person_id, "caption": "跡を継いだ者" if not next.is_empty() else "遺した子",
			"text": "%s%s" % [kin + "の" if kin != "" else "", ChronicleText.named(q)]})


## The children somebody left behind them, the eldest first.
static func _children_left(p: NotableIndividual) -> Array[NotableIndividual]:
	var out: Array[NotableIndividual] = []
	for child in GameState.children_of(p.person_id, false):
		if child.birth_tick <= p.death_tick and (child.is_alive() or child.death_tick > p.death_tick):
			out.append(child)
	out.sort_custom(func(a: NotableIndividual, b: NotableIndividual) -> bool:
		return a.birth_tick < b.birth_tick if a.birth_tick != b.birth_tick else String(a.person_id) < String(b.person_id))
	return out


# -------------------------------------------------------------------- 家の墓碑

static func _read_house(farewell: Dictionary, e: HistoryEvent, out: Dictionary) -> void:
	var house := GameState.get_organization(farewell["subject"])
	var facts: Array = out["facts"]
	out["title"] = house.formal_name()
	out["span"] = "%s〜%s　%d年の家" % [ChronicleText.year(house.founding_tick),
		ChronicleText.year(house.dissolved_tick), _years(house.founding_tick, house.dissolved_tick)]
	out["arms"] = house.org_id
	out["colour"] = Palette.HOUSE
	out["glyph"] = &"banner"
	out["prose"] = e.description
	out["focus"] = {"tab": "lineage", "org": house.org_id}
	if HouseNaming.founded_uji(house):
		out["word"] = "建国の家"
	var heads := GameState.leader_roll(house.org_id).size()
	if heads > 0:
		facts.append(["当主", "%d代" % heads])
	var ruled: Array[String] = []
	for realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
		for entry: Dictionary in GameState.leader_roll(realm.org_id):
			if _house_of(entry["person"], entry["tenure"]) == house.org_id:
				var t: RoleTenure = entry["tenure"]
				ruled.append("%s%s（%s〜%s）" % [_seat_title(t, realm), (entry["person"] as NotableIndividual).given_name,
					ChronicleText.year_short(t.start_tick), ChronicleText.year_short(t.end_tick)])
	if not ruled.is_empty():
		facts.append(["国の長", _some(ruled, 3, "人")])
	var greats: Array[String] = []
	for great in Greatness.all():
		var p := GameState.get_person(StringName(great["person_id"]))
		if p != null and house.org_id in [p.house_org_id, p.birth_house_org_id]:
			greats.append("%s「%s」" % [p.given_name, great["title"]])
	if not greats.is_empty():
		facts.append(["偉人", _some(greats, 3, "人")])
	var lands: Array[String] = []
	var inheritors: Dictionary[StringName, Array] = {}     # house -> the places it had from this one
	for id: StringName in GameState.world.settlements:
		var place: String = (GameState.world.settlements[id] as SettlementState).display_name
		var to_the_end := house.held_settlement_ids.has(id)
		if to_the_end or LandRecord.lords_of(id).any(
				func(lord: Dictionary) -> bool: return lord["house"] == house.org_id):
			lands.append(place)
		var heir := lord_after(id, house) if to_the_end else &""
		if heir != &"":
			if not inheritors.has(heir):
				inheritors[heir] = []
			inheritors[heir].append(place)
	if not lands.is_empty():
		facts.append(["治めた地", _some(lands, 4, "地方")])
	var last := GameState.get_person(StringName(e.payload.get("last_person", "")))
	if last != null:
		out["face"] = last.person_id
		out["age"] = last.age_years(last.death_tick)
		out["after"].append({"id": last.person_id, "caption": "最後の一人",
			"text": "%s　享年%d" % [last.given_name, last.age_years(last.death_tick)]})
	for id: StringName in inheritors:
		var heir := GameState.get_organization(id)
		if heir != null:
			out["after"].append({"id": id, "caption": "%sを継いだ家" % "・".join(inheritors[id]),
				"text": heir.formal_name()})
	var branch := _living_branch(house)
	if branch != null and not inheritors.has(branch.org_id):
		out["after"].append({"id": branch.org_id, "caption": "血の残る分家", "text": branch.formal_name()})
	out["after"] = (out["after"] as Array).slice(0, 3)


## Who had a place next, after a house that held it to its own end; &"" while
## nobody has.
##
## Land left without an heir goes to the strongest house of the realm, and no entry
## says so. But nobody parts with land in silence: whoever had it next either lost it
## by an entry that names them, or ended still holding it, or has it now. So the
## first parting with the place after this house's end tells whose it had become.
static func lord_after(place: StringName, house: Organization) -> StringName:
	var ended := house.dissolved_tick
	var taken_at := -1
	var next := &""
	for e in HistoryLog.backbone:
		if e.tick < ended or e.event_type != HistoryEvent.EventType.POWER_TRANSFER \
				or e.subject_org_id == house.org_id or LandRecord._taken(e, String(place), &"").is_empty():
			continue
		var from := StringName(e.payload.get("from_house_id", ""))
		taken_at = e.tick
		# Taken from nobody: an old servant's house stepping into the empty place.
		next = from if from != &"" and from != house.org_id else e.subject_org_id
		break
	for other in GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false):
		if other != house and other.dissolved_tick > ended and other.held_settlement_ids.has(place) \
				and (taken_at < 0 or other.dissolved_tick <= taken_at):
			taken_at = other.dissolved_tick
			next = other.org_id
	if taken_at < 0:
		next = (GameState.world.settlements[place] as SettlementState).ruling_house_id
	return next if next != house.org_id else &""


static func _some(names: Array[String], shown: int, unit: String) -> String:
	return "・".join(names.slice(0, shown)) + ("ほか、合わせて%d%s" % [names.size(), unit] if names.size() > shown else "")


## The strongest house still standing that came out of this one, the nobles first.
static func _living_branch(house: Organization) -> Organization:
	var best: Organization = null
	var waiting: Array[StringName] = house.child_org_ids.duplicate()
	var guard := 0
	while not waiting.is_empty() and guard < 200:
		guard += 1
		var branch := GameState.get_organization(waiting.pop_front())
		if branch == null:
			continue
		waiting.append_array(branch.child_org_ids)
		if branch.is_active() and (best == null or _outranks(branch, best)):
			best = branch
	return best


static func _outranks(a: Organization, b: Organization) -> bool:
	if a.is_noble() != b.is_noble():
		return a.is_noble()
	return a.power_score > b.power_score if a.power_score != b.power_score else String(a.org_id) < String(b.org_id)


# ======================================================================= heirs

## Who stands where somebody stood, living and able to be watched in their turn:
## for a person whoever has their seat, or else a child, or else their house; for
## a house its strongest branch, or else whoever has its land. &"" if nobody.
static func successor_of(id: StringName) -> StringName:
	var p := GameState.get_person(id)
	if p != null:
		var seat: RoleTenure = null
		for t in p.role_history:
			if (p.is_alive() or t.end_event_id == p.death_event_id) \
					and (seat == null or Biography._rank_of_seat(t) >= Biography._rank_of_seat(seat)):
				seat = t
		if seat != null:
			var holder := GameState.get_current_leader(seat.org_id)
			if holder != null and holder.person_id != id and holder.is_alive():
				return holder.person_id
		var eldest: NotableIndividual = null
		for child in GameState.children_of(id, true):
			if eldest == null or child.birth_tick < eldest.birth_tick:
				eldest = child
		if eldest != null:
			return eldest.person_id
		return p.house_org_id if Watchlist.can_watch(p.house_org_id) else &""
	var house := GameState.get_organization(id)
	if house == null:
		return &""
	var branch := _living_branch(house)
	if branch != null:
		return branch.org_id
	var land: SettlementState = GameState.world.settlements.get(house.dynasty_seat_settlement_id)
	return land.ruling_house_id if land != null and land.ruling_house_id != id \
		and Watchlist.can_watch(land.ruling_house_id) else &""


# ======================================================================= shared

## The family somebody was of when they took a seat. A succession says so; one
## written before it did is read as the family they ended in.
static func _house_of(p: NotableIndividual, t: RoleTenure) -> StringName:
	var e := HistoryLog.find_event(t.start_event_id)
	if e != null and String(e.payload.get("house", "")) != "":
		return StringName(e.payload["house"])
	if e != null and e.event_type == HistoryEvent.EventType.FOUNDING and p.birth_house_org_id != &"":
		return p.birth_house_org_id
	return p.house_org_id


static func _is_state(org_id: StringName) -> bool:
	var org := GameState.get_organization(org_id)
	return org != null and org.kind == Organization.OrgKind.POLITICAL_SYSTEM


static func _years(from: int, to: int) -> int:
	return maxi(0, int((to - from) / SimConfig.TICKS_PER_YEAR))


## "1.1万", or a round number of a few thousand.
static func count_words(n: float) -> String:
	return "%.1f万" % (n / 10000.0) if n >= 10000.0 else "%d" % (int(roundf(n / 10.0)) * 10)


static func _change(ratio: float) -> String:
	var percent := int(roundf((ratio - 1.0) * 100.0))
	if absf(ratio - 1.0) < STEADY:
		return "ほぼ変わらず"
	if ratio >= 2.0:
		return "%.1f倍" % ratio
	return "%d%%%s" % [absi(percent), "増" if percent > 0 else "減"]
