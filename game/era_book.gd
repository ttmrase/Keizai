class_name EraBook
extends RefCounted

## The chronicle read as a history book: fifty-year chapters, each told.
##
## A thousand years of births and deaths is a record, not a story. What makes it
## one is that somebody says who ruled, what brought them down and who had the
## land afterwards. So each chapter opens with the largest thing that happened in
## it and what that came out of, goes on to the rest in the order it happened,
## and closes with whose the land was by the end; and it is called after the
## thing or the person it will be remembered by.
##
## Everything said here is on the record, and it is said from the record as it
## stands: nothing is saved, nothing is drawn from a random stream, and the same
## history always gives the same book. This file keeps what each half-century
## holds and chooses among it; the sentences are EraTale's.
##
## A chapter is a Dictionary:
##   index, number, start_year, end_year, births, deaths
##   complete  bool           false for the one still being written
##   title     String         never the same twice in one world
##   theme     String         what sort of thing it is called after (the colours of
##                            TimelineCanvas.THEME_COLOURS go by it)
##   lines     Array[String]  the paragraphs, the opening first
##   gist      String         the first sentence that says something happened
##   moments   Array[HistoryEvent]  the weightiest, in the order they happened
##   told      Dictionary     the ids of the events the paragraphs tell of

const CHAPTER_YEARS := 50
const CHAPTER_TICKS := CHAPTER_YEARS * SimConfig.TICKS_PER_YEAR
const MAX_MOMENTS := 6

## What a half-century holds, by the sort of thing it is. See _sort_of.
const SORTS: Array[String] = ["war", "peace_made", "battle", "refounded", "seceded", "overturned", "incident",
	"quarrel", "branch", "house_end", "rising", "hereditary", "born", "adopted", "suppressed", "faith",
	"body", "great", "calamity", "deed", "crowned"]

const _DEAD_OF := {"plague": "plague", "famine": "drought", "monsters": "monster_incursion"}

## What the record holds of each half-century so far: {births, deaths, dead_of,
## and a list of events under each of SORTS}. Read once, then added to.
static var _cursor := RecordCursor.new()
static var _noted: Array[Dictionary] = []
## How often a house or a place has been given another name.
static var _renamings := 0
## The chapters as written and what they are called, by index. One that is over
## stays as it is — people are called there what they were called then — until
## somebody renames a thing it may have named; the one still being written is
## written again whenever something has happened.
static var _cache: Dictionary = {}
## index -> [title, theme, whether the chapter was over, the event it is called after]
static var _titles: Dictionary = {}
static var _names_at: Array = []
static var _cache_at: Array = []
static var _reigns: Array[Dictionary] = []


static func current_index() -> int:
	return int(SimClock.current_tick / CHAPTER_TICKS)


## Whether a chapter can be had without the work of writing it.
static func is_written(index: int) -> bool:
	_settle()
	return _cache.has(index)


## Reads on through everything a chapter is written from, here and in the indexes it
## asks; false if `until` came first. Just after a long world is opened this is a
## third of a second of work, so whoever is on a screen or in the clock's way takes
## it in turns and only then asks for a chapter.
static func make_ready(until: int) -> bool:
	return HistoryLog.read_ids(until) and names_ready(until) and LifeIndex.read_on(until) and Sagas.read_on(until)


## The same for what a chapter is only called, which takes much less.
static func names_ready(until: int) -> bool:
	return EventNames.read_on(until) and read_on(until) and Timeline.read_on(until)


## What a chapter is called and the years it covers, without the telling of it.
static func heading(index: int) -> Dictionary:
	var title := title_of(index)
	return {"index": index, "number": index + 1, "start_year": index * CHAPTER_YEARS,
		"end_year": (index + 1) * CHAPTER_YEARS, "title": title, "theme": _titles[index][1],
		"complete": index < current_index()}


## Every chapter so far, the one still being written first.
static func chapters() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for i in range(current_index(), -1, -1):
		out.append(chapter(i))
	return out


static func chapter(index: int) -> Dictionary:
	if index < 0 or index > current_index():
		return {}
	read_on()
	_settle()
	if not _cache.has(index):
		_cache[index] = _write(index)
	return _cache[index]


# =================================================================== reading

## Reads the record on from where it was left; false if `until` (in ticks of
## Time.get_ticks_usec) came first. Whoever wants it all at once leaves it out.
static func read_on(until := -1) -> bool:
	if not LandRecord.read_on(until):
		return false
	if not _cursor.stands():
		_noted = []
		_renamings = 0
		_cursor.start_over()
	while _noted.size() <= current_index():
		_noted.append(_nothing_noted())
	var buffer := HistoryLog.buffer
	for i in range(_cursor.at(), buffer.size()):
		_note(buffer[i])
		if until >= 0 and i % 32 == 31 and Time.get_ticks_usec() >= until:
			_cursor.catch_up(i + 1)
			return false
	_cursor.catch_up()
	return true


static func _nothing_noted() -> Dictionary:
	var out := {"births": 0, "deaths": 0, "dead_of": {}}
	for sort in SORTS:
		out[sort] = [] as Array[HistoryEvent]
	return out


static func _note(e: HistoryEvent) -> void:
	# The founders were born before there was anything to write.
	if e.tick < 0:
		return
	var index := int(e.tick / CHAPTER_TICKS)
	while _noted.size() <= index:
		_noted.append(_nothing_noted())
	var age := _noted[index]
	match e.event_type:
		HistoryEvent.EventType.BIRTH:
			age["births"] += 1
			return
		HistoryEvent.EventType.MARRIAGE:
			return
		HistoryEvent.EventType.RENAMED:
			_renamings += 1
			return
		HistoryEvent.EventType.DEATH:
			age["deaths"] += 1
			var cause: String = _DEAD_OF.get(String(e.payload.get("cause", "")), "")
			if cause != "":
				age["dead_of"][cause] = int(age["dead_of"].get(cause, 0)) + 1
			return
	var sort := _sort_of(e)
	if sort != "":
		(age[sort] as Array[HistoryEvent]).append(e)


static func _sort_of(e: HistoryEvent) -> String:
	var p := e.payload
	match e.event_type:
		HistoryEvent.EventType.SUCCESSION:
			var org := GameState.get_organization(e.subject_org_id)
			return "crowned" if org != null and org.kind == Organization.OrgKind.POLITICAL_SYSTEM else ""
		HistoryEvent.EventType.CONFLICT_DECLARED:
			return "war" if p.has("war") else ""
		HistoryEvent.EventType.CONFLICT_RESOLVED:
			return "peace_made" if p.has("war_id") else ""
		HistoryEvent.EventType.INCIDENT:
			return "incident"
		HistoryEvent.EventType.POWER_TRANSFER:
			if p.has("battle"):
				return "battle"
			if bool(p.get("regime_change", false)):
				return "overturned"
			return "rising" if bool(p.get("house_rising", false)) else ""
		HistoryEvent.EventType.SCHISM:
			match String(p.get("schism_kind", "")):
				"refounding":
					return "refounded"
				"revelation":
					return "faith"
				"civil_war":
					return ""      # told by the war it began
			var org := GameState.get_organization(e.subject_org_id)
			if org == null:
				return ""
			if org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
				return "seceded"
			if org.kind != Organization.OrgKind.HOUSE:
				return "body"
			return "branch" if String((p.get("organization", {}) as Dictionary).get("standing", "NOBLE")) == "NOBLE" else ""
		HistoryEvent.EventType.DISSOLVED:
			var org := GameState.get_organization(e.subject_org_id)
			if org == null or org.kind != Organization.OrgKind.HOUSE:
				return ""
			return "house_end" if org.is_noble() or bool(p.get("once_ruled", false)) \
				or HouseNaming.founded_uji(org) else ""
		HistoryEvent.EventType.OFFICE:
			return "hereditary" if String(p.get("action", "")) == "hereditary" \
				and String(p.get("house", "")) != "" else ""
		HistoryEvent.EventType.INTRIGUE:
			return "quarrel" if String(p.get("action", "")) == "resolve" \
				and String(p.get("outcome", "")) != "faded" else ""
		HistoryEvent.EventType.DOCTRINE:
			var action := String(p.get("action", ""))
			return action if action in ["born", "adopted", "suppressed"] else ""
		HistoryEvent.EventType.GREATNESS:
			return "great"
		HistoryEvent.EventType.DISASTER_OCCURRED:
			return "calamity"
		HistoryEvent.EventType.DEED:
			return "deed"
	return ""


## What each half-century holds, the first first: see _noted.
static func noted() -> Array[Dictionary]:
	read_on()
	return _noted


static func _settle() -> void:
	var now := [HistoryLog.total_recorded, SimClock.current_tick]
	if _names_at != [GameState.world.get_instance_id(), _renamings]:
		_names_at = [GameState.world.get_instance_id(), _renamings]
		_cache = {}
		_titles = {}
		_cache_at = []
	if now == _cache_at:
		return
	_cache_at = now
	_reigns = []
	# Written while it was not over yet, or in a world since put back to then.
	for i: int in _cache.keys():
		if not bool(_cache[i]["complete"]):
			_cache.erase(i)
	for i: int in _titles.keys():
		if not bool(_titles[i][2]):
			_titles.erase(i)


## Everybody who ever headed a state, in the order they came to it:
## {state, person, start, end, house, event, title}.
static func reigns() -> Array[Dictionary]:
	_settle()
	if _reigns.is_empty():
		for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
			for reign in Timeline.reigns_of(polity.org_id):
				reign["state"] = polity.org_id
				_reigns.append(reign)
		_reigns.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return a["start"] < b["start"] if a["start"] != b["start"] else String(a["event"]) < String(b["event"]))
	return _reigns


## Who has held a place, as LandRecord tells it: [[tick, house, whom from], ...],
## the first of them first. A change nobody can date is left out, and so are the
## times without a lord.
static func lords(place: StringName) -> Array:
	var out: Array = []
	var before := &""
	for lord in LandRecord.lords_of(place):
		if int(lord["tick"]) >= 0 and lord["house"] != &"":
			out.append([lord["tick"], lord["house"], before])
		if lord["house"] != &"":
			before = lord["house"]
	return out


# =================================================================== writing

static func _write(index: int) -> Dictionary:
	var age := _noted[index]
	var out := heading(index)
	var namesake: StringName = _titles[index][3]
	var tale := EraTale.tell(index, age, out["complete"], namesake)
	out.merge({"lines": tale["paragraphs"], "gist": tale["gist"], "told": tale["told"],
		"moments": _moments(age, namesake), "births": age["births"], "deaths": age["deaths"]})
	return out


## What a state was called in a given season. A state whose order is overturned goes
## on under another name, and the only place the old one is written down is the line
## that tells of it. (One the reader gave it is its name throughout, as with a house.)
static func state_name(org: Organization, tick: int) -> String:
	for turn: Array in Timeline.facts()["turns"].get(org.org_id, []):
		if int(turn[0]) >= tick:
			var e := HistoryLog.find_event(turn[1])
			var said := e.description.get_slice("で政変が起きた", 0) if e != null else ""
			if said != "" and said != e.description:
				return said
	return org.display_name


# -------------------------------------------------------------------- moments

## The half-dozen things that weighed most, in the order they happened, and what
## the chapter is called after among them whatever it weighed. Several lines of one
## affair in one season are one moment.
static func _moments(age: Dictionary, namesake: StringName) -> Array[HistoryEvent]:
	var weighed: Array = []
	for sort in SORTS:
		for e: HistoryEvent in age[sort]:
			var weight := weight_of(e, sort) + consequence(e, sort) * 0.1
			if e.event_id == namesake and not e.description.is_empty():
				weight = 1000.0
			# Whoever was first to head a new state is told with the state.
			if sort == "crowned" and weight < 1000.0 and (age["refounded"] + age["seceded"] + age["war"]).any(
					func(f: HistoryEvent) -> bool: return e.tick - f.tick in [0, 1]):
				continue
			if weight > 0:
				weighed.append([weight, e])
	weighed.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] > b[0] if a[0] != b[0] else ChroniclePage._before(a[1], b[1]))
	# One deed has a place among them; more only where nothing else is left to fill it.
	var more: Array = weighed.filter(func(entry: Array) -> bool: return entry[1].event_type == HistoryEvent.EventType.DEED).slice(1)
	weighed = weighed.filter(func(entry: Array) -> bool: return not more.has(entry)) + more
	var out: Array[HistoryEvent] = []
	var told := {}
	for entry: Array in weighed:
		var e: HistoryEvent = entry[1]
		var name := EventNames.of_event(e)
		var affair := "%d:%s" % [e.tick, name if name != "" else String(e.event_id)]
		# A teaching can be hunted all through an age: once is enough to say so.
		if e.event_type == HistoryEvent.EventType.DOCTRINE and String(e.payload.get("action", "")) == "suppressed":
			affair = "suppressed:%s" % e.payload.get("doctrine_id", "")
		if told.has(affair):
			continue
		told[affair] = true
		out.append(e)
		if out.size() >= MAX_MOMENTS:
			break
	out.sort_custom(func(a: HistoryEvent, b: HistoryEvent) -> bool: return ChroniclePage._before(a, b))
	return out


## How much of an age an event is, by what the news made of it and by how rarely
## the like is seen.
static func weight_of(e: HistoryEvent, sort: String) -> int:
	if e.description.is_empty():
		return 0
	if sort == "deed":
		return DeedTales.weight(e)
	var out := 0
	match int(NewsFeed.classify(e)["weight"]):
		NewsFeed.Weight.MAJOR:
			out = 60
		NewsFeed.Weight.NOTABLE:
			out = 20
	if out > 0 and ChroniclePage.is_turning(e):
		out += 20
	if EventNames.of_event(e) != "":
		out += 10
	match sort:
		"war", "refounded", "seceded":
			out += 20
		"peace_made", "overturned", "incident":
			out += 12
		"adopted", "suppressed":
			out += 6
		"battle", "calamity", "crowned":
			out -= 8
		"body":
			out -= 12
		"house_end":
			if out >= 60:
				out -= 22    # there were many great houses; there are few wars
		"quarrel":
			if not String(e.payload.get("outcome", "")) in ["won", "backfired"]:
				out -= 14    # nobody lost by it
	return out


## Among things of one kind, which came to the most, 0 to 9: what a tie between two
## of them is settled by, rather than by which came first or how it is spelt. Only
## what had come of it by the end of its own chapter is counted: an age that is over
## is not judged again for what happens later.
static func consequence(e: HistoryEvent, sort: String) -> float:
	var p := e.payload
	var end := mini((int(e.tick / CHAPTER_TICKS) + 1) * CHAPTER_TICKS, SimClock.current_tick)
	match sort:
		"quarrel":
			return minf(9.0, EraTale._worth_telling(e) * 0.13)
		"rising", "branch":
			# Whom it was done to, and what became of whoever did it.
			var other := GameState.get_organization(StringName(p.get("from_house_id", "") if sort == "rising"
				else (p.get("organization", {}) as Dictionary).get("parent_org_id", "")))
			var out := 0.0
			if other != null:
				out += minf(2.0, EraTale._years(other.founding_tick, e.tick) / 100.0)
				out += 3.0 if years_on_top(other.org_id, e.tick) > 0 else 0.0
				out += 1.0 if HouseNaming.founded_uji(other) else 0.0
			return out + (3.0 if years_on_top(e.subject_org_id, end) > 0 else 0.0)
		"house_end":
			return minf(9.0, EraTale._years(GameState.get_organization(e.subject_org_id).founding_tick, e.tick) / 100.0
				+ years_on_top(e.subject_org_id, e.tick) / 20.0)
		"crowned":
			for reign in reigns():
				if reign["event"] == e.event_id:
					return minf(9.0, EraTale._years(reign["start"], EraTale._end_of(reign, end)) / 8.0)
		"calamity":
			return 0.0 if p.has("target_settlement_id") else 5.0
	return 0.0


## How many years a house had had the headship of a state by a given season, in all.
static func years_on_top(house: StringName, tick: int) -> int:
	var ticks := 0
	for reign in reigns():
		if reign["house"] == house and int(reign["start"]) < tick:
			ticks += EraTale._end_of(reign, tick) - int(reign["start"])
	return int(ticks / SimConfig.TICKS_PER_YEAR)


# --------------------------------------------------------------------- titles

## What a chapter is called. Asked of a later one, every one before it is named
## first: no two may be called the same.
static func title_of(index: int) -> String:
	read_on()
	_settle()
	for i in index + 1:
		if not _titles.has(i):
			_titles[i] = _named(i)
	return _titles[index][0]


static func _named(index: int) -> Array:
	var offers := _offers(index)
	var complete := index < current_index()
	# Three long reigns running are three chapters nobody can tell apart: where
	# another thing would do nearly as well, it is called after that.
	var before := _shape_of(_titles[index - 1][0]) if index > 0 else ""
	for offer: Array in offers:
		if float(offer[0]) < 60.0 and _shape_of(offer[1]) == before:
			offer[0] = float(offer[0]) - 10.0
	# And the more ages have been called after whoever sat on the throne, the less it
	# says to call this one so, if anybody did a thing in it that has a name.
	if offers.any(_is_a_deed):
		var sat := 0
		for i in index:
			sat += 1 if _titles[i][1] == "peace" else 0
		for offer: Array in offers:
			if offer[2] == "peace":
				offer[0] = float(offer[0]) - minf(16.0, sat * 4.0)
		# Nor does it to call one more after a bridge.
		var after_deeds := 0
		for i in index:
			after_deeds += 1 if _is_a_deed(_titles[i]) else 0
		for offer: Array in offers:
			if _is_a_deed(offer):
				offer[0] = float(offer[0]) - minf(16.0, after_deeds * 4.0)
	offers.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] > b[0] if a[0] != b[0] else String(a[1]) < String(b[1]))
	var used := {}
	for i in index:
		used[_titles[i][0]] = true
	for offer: Array in offers:
		if not used.has(offer[1]):
			return [offer[1], offer[2], complete, offer[3] if offer.size() > 3 else &""]
	var again := 2
	while used.has("%s・%s" % [offers[0][1], EventNames._kanji(again)]):
		again += 1
	return ["%s・%s" % [offers[0][1], EventNames._kanji(again)], offers[0][2], complete,
		offers[0][3] if offers[0].size() > 3 else &""]


## Of an offer, or of what a chapter was called in the end: both keep the event last.
static func _is_a_deed(offer: Array) -> bool:
	var e := HistoryLog.find_event(offer[3]) if offer.size() > 3 else null
	return e != null and e.event_type == HistoryEvent.EventType.DEED


## The words a title is made with, whoever it names.
static func _shape_of(title: String) -> String:
	for words: String in ["た頃", "治世", "の世", "の乱の時代", "排斥事件の時代", "暗殺事件の時代", "の終わり", "の芽吹き", "の興り"]:
		if title.ends_with(words):
			return words
	return title


## The things a chapter could be called after: [weight, title, theme, and the event
## it is, if it is one]. A war or a
## fallen country names its age from the day it happens. One murder or one rising
## is only what an age is remembered by once the age is over.
static func _offers(index: int) -> Array:
	var age := _noted[index]
	var complete := index < current_index()
	var from := index * CHAPTER_TICKS
	var until := from + CHAPTER_TICKS
	var out: Array = []
	for e: HistoryEvent in age["war"]:
		out.append([100, _age_of(EventNames.of_event(e), "国の割れた時代"), "war", e.event_id])
	for e: HistoryEvent in age["refounded"]:
		out.append([90, _age_of(EventNames.of_event(e), "国の改まる時代"), "fall", e.event_id])
	for e: HistoryEvent in age["seceded"]:
		out.append([70, _age_of(EventNames.of_event(e), "国の分かれる時代"), "fall", e.event_id])
	for e: HistoryEvent in age["peace_made"]:
		var name := EventNames.of_event(e)
		out.append([50, "%sの終わる時代" % name if name != "" else "戦の終わる時代", "war", e.event_id])
	for sort: String in ["overturned", "incident"]:
		for e: HistoryEvent in age[sort]:
			var crown := e.subject_org_id != &"" and String(e.payload.get("incident_kind", "")) != "assassination" \
				or _heads_a_state(e.payload.get("body_org_id", ""))
			out.append([(75 if crown else 40) if complete else 0,
				_age_of(EventNames.of_event(e), "動乱の時代"), "turmoil", e.event_id])
	for e: HistoryEvent in age["quarrel"]:
		if bool(e.payload.get("major", false)) and complete:
			out.append([47 + consequence(e, "quarrel") * 0.1, _age_of(EventNames.of_event(e), "政争の時代"), "turmoil", e.event_id])
	for e: HistoryEvent in age["hereditary"]:
		var house := GameState.get_organization(StringName(e.payload.get("house", "")))
		if String(e.payload.get("office", "")) == "regent" and house != null:
			out.append([44, "%s摂政の時代" % house.short_name(), "fall", e.event_id])
	for e: HistoryEvent in age["branch"]:
		var name := EventNames.of_event(e)
		var parent := GameState.get_organization(e.parent_org_id)
		if name != "" and complete and parent != null:
			out.append([(28 if HouseNaming.founded_uji(parent) else 24) + consequence(e, "branch") * 0.1, _age_of(name, ""), "division", e.event_id])
	for e: HistoryEvent in age["rising"]:
		if EventNames.of_event(e) != "" and complete:
			# A household turning on its lords is seldom more than one valley's news.
			out.append([26 + consequence(e, "rising") * 0.4, _age_of(EventNames.of_event(e), ""), "division", e.event_id])
	for e: HistoryEvent in age["house_end"]:
		var house := GameState.get_organization(e.subject_org_id)
		if int(NewsFeed.classify(e)["weight"]) == NewsFeed.Weight.MAJOR:
			var on_top := years_on_top(house.org_id, e.tick)
			out.append([(28 + minf(6.0, on_top / 10.0) if on_top >= EraTale.RULED_LONG else 0.0)
				+ (3 if HouseNaming.founded_uji(house) else 0), "%sの終わり" % house.short_name(), "decline", e.event_id])
	_name_after_thoughts(out, age, until)
	for e: HistoryEvent in age["faith"]:
		out.append([27, "%sの興り" % _name_of(e), "faith", e.event_id])
	for e: HistoryEvent in age["calamity"]:
		var def := ContentRegistry.get_disaster(StringName(e.payload.get("definition_id", "")))
		if def != null and not e.payload.has("target_settlement_id"):
			out.append([18 if def.is_benevolent else (52 if EraTale.laid_waste(age, from, until) else 33),
				{"bountiful_harvest": "黄金の実りの時代", "blessed_grove": "祝福の森の時代",
					"mineral_strike": "大鉱脈の時代"}.get(String(def.definition_id), "%sの時代" % def.display_name),
				"bounty" if def.is_benevolent else String(def.definition_id), e.event_id])
	_name_after_rulers(out, from, until)
	if complete:
		_name_after_deeds(out, age)
	if index == 0:
		out.append([45, "建国の時代", "dawn"])
	var calm: Array[String] = ["凪の時代", "泰平の世", "静かな半世紀", "穏やかな半世紀"]
	out.append([1, calm[(absi(hash(GameState.world.seed)) + index) % calm.size()], "peace"])
	return out


## Late in a chapter somebody writes a book: that is the next one's business. A
## country taking a doctrine for its own is always this one's.
static func _name_after_thoughts(out: Array, age: Dictionary, until: int) -> void:
	for e: HistoryEvent in age["adopted"]:
		out.append([38, "%sの時代" % _doctrine_name(e), "thought", e.event_id])
	for e: HistoryEvent in age["born"]:
		if until - e.tick >= int(CHAPTER_TICKS * 0.3):
			# The first anybody ever wrote is an age's work; the fifth is one more.
			var d := Doctrines.get_doctrine(StringName(e.payload.get("doctrine_id", "")))
			out.append([36 if d != null and d.derivation == "root" else 31, "%sの芽吹き" % _doctrine_name(e), "thought", e.event_id])


## An otherwise quiet age is remembered by what somebody built in it, or by a beast:
## the one that was ended after a generation of it, or the one nobody could end. Better
## than one more long reign, and less than anything that shook the country.
static func _name_after_deeds(out: Array, age: Dictionary) -> void:
	var beasts := {}                 # the last entry of each beast -> its toll in this age
	for e: HistoryEvent in age["deed"]:
		if e.payload.has("landmark"):
			out.append([37, "%sの%sた頃" % [e.payload["landmark"], DeedTales.STOOD_UP.get(String(e.payload.get("thing", "")), "築かれ")],
				"bounty", e.event_id])
		if not DeedTales.is_of_a_beast(e):
			continue
		var lost := 1 if e.payload.has("village") or DeedTales.is_death(e) else 0
		for other: HistoryEvent in beasts.keys():
			if DeedTales.is_same_beast(other, e):
				lost += int(beasts[other])
				beasts.erase(other)
		beasts[e] = lost
	for e: HistoryEvent in beasts:
		if DeedTales.is_slaying(e):
			var years := EraTale._years(int(e.payload.get("beast_since", e.tick)), e.tick)
			if years >= DeedTales.LONG and DeedTales.worth_of_ending(e) >= 22.0:
				out.append([32, "%sの討たれた頃" % e.payload["beast"], "monster_incursion", e.event_id])
		elif int(beasts[e]) >= 3:
			out.append([31, "%sの時代" % e.payload["beast"], "monster_incursion", e.event_id])


## A long reign is an age by itself, and so is one family's hold on the crown.
static func _name_after_rulers(out: Array, from: int, until: int) -> void:
	var held: Dictionary[StringName, int] = {}
	var heads: Dictionary[StringName, int] = {}
	var now := mini(until, SimClock.current_tick)
	for reign in reigns():
		var end := EraTale._end_of(reign, now)
		var span := end - maxi(int(reign["start"]), from)
		if span <= 0 or int(reign["start"]) >= now:
			continue
		var years := int(span / SimConfig.TICKS_PER_YEAR)
		held[reign["house"]] = held.get(reign["house"], 0) + years
		heads[reign["house"]] = heads.get(reign["house"], 0) + 1
		if years >= 18:
			var person := GameState.get_person(reign["person"])
			var whole := int((end - int(reign["start"])) / SimConfig.TICKS_PER_YEAR)
			out.append([16 + int(years * 0.6),
				("%sの長き治世" if whole >= 40 else "%sの治世") % person.given_name, "peace"])
	for house_id in held:
		var house := GameState.get_organization(house_id)
		if house != null and heads[house_id] >= 2 and held[house_id] >= 30:
			out.append([20 + int(held[house_id] * 0.5), "%sの世" % house.short_name(), "peace"])


static func _age_of(name: String, otherwise: String) -> String:
	return "%sの時代" % name if name != "" else otherwise


static func _heads_a_state(body_id: Variant) -> bool:
	var org := GameState.get_organization(StringName(str(body_id)))
	return org != null and org.kind == Organization.OrgKind.POLITICAL_SYSTEM


static func _name_of(e: HistoryEvent) -> String:
	var org := GameState.get_organization(e.subject_org_id)
	return org.formal_name() if org != null else "名も残らぬもの"


static func _doctrine_name(e: HistoryEvent) -> String:
	var d := Doctrines.get_doctrine(StringName(e.payload.get("doctrine_id", "")))
	return d.name if d != null else "新しい思想"
