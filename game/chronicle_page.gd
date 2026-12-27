class_name ChroniclePage
extends RefCounted

## What one page of the chronicle says, before anything is drawn.
##
## The record is a list of single events; a reader wants a history. So between
## the two, three things happen here. The turning points can be asked for alone.
## The births, marriages and unremarked deaths of a year are gathered into one
## line that opens. And the lines that came of one affair in one season — the
## fall of a house and who took its land, a quarrel and what it cost the loser —
## are put under the event they came of, instead of standing beside it as though
## they had nothing to do with each other.
##
## Read-only, and in one direction: newest first, stopping at the end of the
## year that fills the page.
##
## A page is asked for with a query, every key optional:
##   turning  bool        only the turning points
##   kind     StringName  one of KINDS
##   org      StringName  only what concerns this house (or guild, or state)...
##   uji      bool        ...or, with this, any house of the 氏 it founded
##   person   StringName  only what concerns this person
##   from     int         nothing before this tick
##   until    int         nothing after it
##   as_of    int         nothing recorded since HistoryLog.total_recorded was
##                        this: the page as it stood then
##
## and comes back as rows:
##   {row: "year", year}
##   {row: "card", event, news, members}   members: what came of it, in order
##   {row: "line", event}
##   {row: "fold", id, title, glyph, events}

const KINDS := [
	{"id": &"reign", "label": "継承", "glyph": &"crown"},
	{"id": &"strife", "label": "戦と政変", "glyph": &"swords"},
	{"id": &"branch", "label": "分派・断絶", "glyph": &"split"},
	{"id": &"court", "label": "政争・要職", "glyph": &"dagger"},
	{"id": &"thought", "label": "思想・信仰", "glyph": &"scroll"},
	{"id": &"rank", "label": "偉人・家格", "glyph": &"laurel"},
	{"id": &"deeds", "label": "逸話", "glyph": &"beast"},
	# These are never the hinge of anything (the news does not stop for them), so
	# they are not offered among the turning points.
	{"id": &"heaven", "label": "災厄と恵み", "glyph": &"drought", "quiet": true},
	{"id": &"life", "label": "誕生・婚姻・死", "glyph": &"candle", "quiet": true},
	# The households in service generate most of the births, marriages and deaths
	# in the world. Left in the main feed they bury everything else.
	{"id": &"service", "label": "側近家", "glyph": &"people", "quiet": true},
]

## A year with a single birth in it just says so.
const FOLD_FROM := 2

## Nine events in ten, and none of them ever a turning point (test_chronicle
## holds this against the news): not worth asking the news about each.
const _NEVER_TURNING := {
	HistoryEvent.EventType.BIRTH: true,
	HistoryEvent.EventType.MARRIAGE: true,
	HistoryEvent.EventType.DEATH: true,
	HistoryEvent.EventType.IDEOLOGY_SHIFT: true,
}

static var _turning_cursor := RecordCursor.new()
## Places in the record of the turning points, oldest first.
static var _turning: Array[int] = []


# =============================================================== turning points

## Whether an event belongs among the turning points: what the news would stop
## the clock for, and the first day, which every history opens with.
static func is_turning(e: HistoryEvent) -> bool:
	if _NEVER_TURNING.has(e.event_type):
		return false
	if e.event_type == HistoryEvent.EventType.FOUNDING:
		return _is_first_day(e)
	return NewsFeed.is_turning_point(NewsFeed.classify(e))


static func _is_first_day(e: HistoryEvent) -> bool:
	return e.event_type == HistoryEvent.EventType.FOUNDING \
		and String(e.payload.get("organization", {}).get("kind", "")) == "POLITICAL_SYSTEM"


static func _turning_places() -> Array[int]:
	read_on()
	return _turning


## Reads on from where it was left; false if `until` (Time.get_ticks_usec) came
## before the end of the record.
static func read_on(until := -1) -> bool:
	if not _turning_cursor.stands():
		_turning = []
		_turning_cursor.start_over()
	for i in range(_turning_cursor.at(), HistoryLog.buffer.size()):
		var e: HistoryEvent = HistoryLog.buffer[i]
		if not _NEVER_TURNING.has(e.event_type) and is_turning(e):
			_turning.append(i)
		if until >= 0 and i % 32 == 31 and Time.get_ticks_usec() >= until:
			_turning_cursor.catch_up(i + 1)
			return false
	_turning_cursor.catch_up()
	return true


## How an event is announced: as the news would, but by its own name if the
## record has given it one. `name` is that name, or "".
static func news_of(e: HistoryEvent) -> Dictionary:
	var news := NewsFeed.classify(e)
	if int(news["weight"]) == NewsFeed.Weight.NONE and _is_first_day(e):
		news = {"weight": NewsFeed.Weight.MAJOR, "label": "建国", "colour": Palette.POLITY,
			"glyph": &"crown", "tab": "chronicle", "subject": e.subject_org_id}
	news["name"] = String(e.payload.get("event_name", ""))
	return news


# ==================================================================== matching

static func matches(e: HistoryEvent, query: Dictionary) -> bool:
	if e.description.strip_edges().is_empty():
		return false
	if e.tick > int(query.get("until", e.tick)) or e.tick < int(query.get("from", e.tick)):
		return false
	var kind := StringName(query.get("kind", &""))
	if kind != &"" and kind != &"service" and not is_of_kind(e, kind):
		return false
	var org := StringName(query.get("org", &""))
	var person := StringName(query.get("person", &""))
	if person != &"":
		if not concerns_person(e, person):
			return false
	elif org != &"":
		if not concerns_org(e, org, bool(query.get("uji", false))):
			return false
	# Following one family or one person is its own page: the households in
	# service are part of it rather than set aside.
	elif Retainers.is_service_household_event(e) != (kind == &"service"):
		return false
	return not bool(query.get("turning", false)) or is_turning(e)


static func is_of_kind(e: HistoryEvent, kind: StringName) -> bool:
	var p := e.payload
	match e.event_type:
		HistoryEvent.EventType.SUCCESSION:
			return kind == &"reign"
		HistoryEvent.EventType.BIRTH, HistoryEvent.EventType.MARRIAGE:
			return kind == &"life"
		HistoryEvent.EventType.DEATH:
			return kind == &"life" or kind == &"strife" and (bool(p.get("killed_in_battle", false))
				or bool(p.get("executed", false)) or bool(p.get("assassinated", false)))
		HistoryEvent.EventType.SCHISM:
			match String(p.get("schism_kind", "")):
				"refounding", "civil_war":
					return kind == &"strife" or kind == &"branch"
				"revelation":
					return kind == &"thought" or kind == &"branch"
			return kind == &"branch"
		HistoryEvent.EventType.FOUNDING, HistoryEvent.EventType.DISSOLVED:
			return kind == &"branch"
		HistoryEvent.EventType.INCIDENT, HistoryEvent.EventType.CONFLICT_DECLARED, \
				HistoryEvent.EventType.CONFLICT_RESOLVED:
			return kind == &"strife"
		HistoryEvent.EventType.POWER_TRANSFER:
			return kind == (&"strife" if p.has("war_id") or bool(p.get("regime_change", false)) else &"rank")
		HistoryEvent.EventType.OFFICE, HistoryEvent.EventType.INTRIGUE:
			return kind == &"court"
		HistoryEvent.EventType.DOCTRINE:
			return kind == &"thought"
		HistoryEvent.EventType.GREATNESS:
			return kind == &"rank"
		HistoryEvent.EventType.DEED:
			return kind == &"deeds"
		HistoryEvent.EventType.IDEOLOGY_SHIFT:
			if p.has("to_tier") or p.has("to_character"):
				return kind == &"rank"
			return kind == (&"strife" if p.has("to_form") else &"thought")
		HistoryEvent.EventType.DISASTER_OCCURRED:
			return kind == &"heaven"
	return false


## Every way a record names a body it touches besides the one it is about.
const _ORG_KEYS: Array[String] = ["from_house_id", "to_house_id", "granted_by", "liege_house_id", "house",
	"instigator", "target", "accused_house_id", "target_house_id", "polity", "from_org_id", "claimant_org_id",
	"succeeded_by", "winner", "loser", "side_a", "side_b", "defector_house_id", "faith", "faith_id",
	"faction", "army_org_id", "body_org_id", "patron_house"]


## Whether this is news about a particular body — a family above all: something
## that happened to the house itself, or to somebody who belongs to it. With
## `uji`, any family of the 氏 it founded.
static func concerns_org(e: HistoryEvent, org_id: StringName, uji := false) -> bool:
	if _is_followed(e.subject_org_id, org_id, uji):
		return true
	if _belongs(e.subject_person_id, org_id, uji):
		return true
	for id in e.related_person_ids:
		if _belongs(id, org_id, uji):
			return true
	if _names_org(e.payload, org_id, uji):
		return true
	if e.payload.get("war") is Dictionary and _names_org(e.payload["war"], org_id, uji):
		return true
	# A cadet house leaving is news for the family it left.
	var born: Dictionary = e.payload.get("organization", {})
	return _is_followed(StringName(born.get("parent_org_id", "")), org_id, uji)


static func _names_org(payload: Dictionary, org_id: StringName, uji: bool) -> bool:
	for key in _ORG_KEYS:
		var named: Variant = payload.get(key)
		if named is String and _is_followed(StringName(named), org_id, uji):
			return true
	return false


static func _is_followed(org_id: StringName, house_id: StringName, uji: bool) -> bool:
	if org_id == &"":
		return false
	if not uji:
		return org_id == house_id
	var org := GameState.get_organization(org_id)
	return org != null and org.kind == Organization.OrgKind.HOUSE and org.uji_id == house_id


static func _belongs(person_id: StringName, house_id: StringName, uji: bool) -> bool:
	var p := GameState.get_person(person_id)
	return p != null and _is_followed(p.house_org_id, house_id, uji)


static func concerns_person(e: HistoryEvent, person_id: StringName) -> bool:
	if e.subject_person_id == person_id or e.related_person_ids.has(person_id):
		return true
	var id := String(person_id)
	for key: String in ["loser_id", "previous_leader_id", "person", "claimant_leader_id", "last_person", "left_person",
			"instigator_person", "target_person", "victim_person_id", "winner_ruler_id", "avenged"]:
		var named: Variant = e.payload.get(key, "")
		if named is String and named == id:
			return true
	return false


# =================================================================== the page

## The newest `length` rows (or a few more: a year is never cut) that answer the
## query, and whether there is anything older.
static func read(query: Dictionary, length: int) -> Dictionary:
	var rows: Array[Dictionary] = []
	var alone := StringName(query.get("org", &"")) != &"" or StringName(query.get("person", &"")) != &""
	var folding := not bool(query.get("turning", false)) and not alone \
		and StringName(query.get("kind", &"")) == &""
	var places := _turning_places() if bool(query.get("turning", false)) else ([] as Array[int])
	var at := _last_place(places, query)
	var before: Array[HistoryEvent] = []
	var year := 0
	var season: Array[HistoryEvent] = []
	var routine: Array[HistoryEvent] = []
	var opened := false
	var more := false
	while at >= 0:
		var e: HistoryEvent = HistoryLog.buffer[places[at] if not places.is_empty() else at]
		at -= 1
		if e.tick < int(query.get("from", e.tick)) and e.tick >= 0:
			break
		if not matches(e, query):
			continue
		# The founders' own lives are written among the lines of the first day.
		if e.tick < 0:
			before.append(e)
			continue
		var its_year := ChronicleText.year_of(e.tick)
		if opened and its_year != year:
			_settle_season(rows, season, routine, query, folding)
			_settle_year(rows, year, routine)
			if rows.size() >= length:
				more = true
				break
			opened = false
		elif not season.is_empty() and season[0].tick != e.tick:
			_settle_season(rows, season, routine, query, folding)
		if not opened:
			opened = true
			year = its_year
			rows.append({"row": "year", "year": year})
		season.append(e)
	if opened and not more:
		_settle_season(rows, season, routine, query, folding)
		_settle_year(rows, year, routine)
	if not more and not before.is_empty():
		_settle_before(rows, before, folding)
	return {"rows": rows, "more": more}


## Whether rows as `read` gives them tell of an event anywhere.
static func tells_of(rows: Array, event_id: StringName) -> bool:
	for row: Dictionary in rows:
		var told: Array = row.get("members", []) + row.get("events", [])
		if row.has("event"):
			told.append(row["event"])
		for e: HistoryEvent in told:
			if e.event_id == event_id:
				return true
	return false


## The place in the record of the first event recorded after it held `as_of`.
## Counted from its end, which is where the record is never cut.
static func place_after(as_of: int) -> int:
	return maxi(0, HistoryLog.buffer.size() - maxi(0, HistoryLog.total_recorded - as_of))


## Where to begin reading back from: the last event not after `until`, of those
## the page is to know about.
static func _last_place(places: Array[int], query: Dictionary) -> int:
	var size := places.size() if bool(query.get("turning", false)) else HistoryLog.buffer.size()
	if not query.has("until") and not query.has("as_of"):
		return size - 1
	var until := maxi(0, int(query.get("until", 1 << 40)))
	var known := place_after(int(query["as_of"])) if query.has("as_of") else HistoryLog.buffer.size()
	var low := 0
	var high := size
	while low < high:
		var middle := (low + high) >> 1
		var place := places[middle] if not places.is_empty() else middle
		if place < known and HistoryLog.buffer[place].tick <= until:
			low = middle + 1
		else:
			high = middle
	return low - 1


## Writes one season down and empties it. `season` is newest first, as it was read.
static func _settle_season(rows: Array[Dictionary], season: Array[HistoryEvent],
		routine: Array[HistoryEvent], query: Dictionary, folding: bool) -> void:
	if season.is_empty():
		return
	season.reverse()
	var heads := season.filter(func(e: HistoryEvent) -> bool:
		return int(news_of(e)["weight"]) != NewsFeed.Weight.NONE)
	var affairs: Array[Dictionary] = []
	var placed := {}
	if not heads.is_empty():
		# What came of a turning point is told with it even where it is not one.
		var told := season
		if bool(query.get("turning", false)) or StringName(query.get("kind", &"")) != &"":
			told = _whole_season(season[0], query)
		affairs = affairs_of(told)
		for affair in affairs:
			placed[affair["event"].event_id] = true
			for member: HistoryEvent in affair["members"]:
				placed[member.event_id] = true
	var out: Array[Dictionary] = []
	for affair in affairs:
		# Brought in with the season, but not what was asked for.
		if season.has(affair["event"]) or (affair["members"] as Array).any(
				func(m: HistoryEvent) -> bool: return season.has(m)):
			out.append(affair)
	var founded: Array[HistoryEvent] = []
	var chiefs: Array[HistoryEvent] = []
	for e in season:
		if placed.has(e.event_id):
			continue
		if folding and is_routine(e):
			routine.append(e)
		elif folding and e.tick == 0 and _founds_a_house(e):
			founded.append(e)
		elif folding and String(e.payload.get("action", "")) == "uji_chief":
			chiefs.append(e)
		else:
			out.append({"row": "line", "event": e})
	out.append_array(_founding_folds(founded))
	if chiefs.size() > FOLD_FROM:
		out.append({"row": "fold", "id": "chiefs:%d" % chiefs[0].tick, "glyph": &"banner", "events": chiefs,
			"title": "%dの氏の長者が定まった" % chiefs.size()})
	else:
		for e in chiefs:
			out.append({"row": "line", "event": e})
	# Newest first, like everything else; the lines of one season keep the order
	# they were written in only within an affair.
	out.reverse()
	rows.append_array(out)
	season.clear()


static func _settle_year(rows: Array[Dictionary], year: int, routine: Array[HistoryEvent]) -> void:
	if routine.size() >= FOLD_FROM:
		var events := routine.duplicate()
		events.sort_custom(func(a: HistoryEvent, b: HistoryEvent) -> bool: return _before(b, a))
		rows.append({"row": "fold", "id": "year:%d" % year, "title": tally(events), "glyph": &"candle",
			"events": events})
	else:
		for e in routine:
			rows.append({"row": "line", "event": e})
	routine.clear()


static func _settle_before(rows: Array[Dictionary], before: Array[HistoryEvent], folding: bool) -> void:
	before.sort_custom(func(a: HistoryEvent, b: HistoryEvent) -> bool: return _before(b, a))
	rows.append({"row": "year", "year": ChronicleText.year_of(before[0].tick) if before.size() == 1 else -99999})
	if folding and before.size() >= FOLD_FROM:
		rows.append({"row": "fold", "id": "before", "title": "建国に立ち会った者たち　%s" % tally(before),
			"glyph": &"people", "events": before})
		return
	for e in before:
		rows.append({"row": "line", "event": e})


## The order things were written in, by the numbers of their ids.
static func _before(a: HistoryEvent, b: HistoryEvent) -> bool:
	if a.tick != b.tick:
		return a.tick < b.tick
	var x := String(a.event_id)
	var y := String(b.event_id)
	return x < y if x.length() == y.length() else x.length() < y.length()


## Births, marriages, and the deaths of people who never held a seat: the hum of
## any year. A death by somebody's hand is never one of them.
static func is_routine(e: HistoryEvent) -> bool:
	match e.event_type:
		HistoryEvent.EventType.BIRTH, HistoryEvent.EventType.MARRIAGE:
			return true
		HistoryEvent.EventType.DEATH:
			if int(NewsFeed.classify(e)["weight"]) != NewsFeed.Weight.NONE \
					or bool(e.payload.get("assassinated", false)):
				return false
			var person := GameState.get_person(e.subject_person_id)
			return person == null or not person.ever_held_office()
	return false


## "誕生3・婚姻2・死没1"
static func tally(events: Array) -> String:
	var counts := {"誕生": 0, "婚姻": 0, "死没": 0}
	for e: HistoryEvent in events:
		match e.event_type:
			HistoryEvent.EventType.BIRTH:
				counts["誕生"] += 1
			HistoryEvent.EventType.MARRIAGE:
				counts["婚姻"] += 1
			HistoryEvent.EventType.DEATH:
				counts["死没"] += 1
	var parts: Array[String] = []
	for word: String in counts:
		if counts[word] > 0:
			parts.append("%s%d" % [word, counts[word]])
	return "・".join(parts)


static func _founds_a_house(e: HistoryEvent) -> bool:
	return e.event_type == HistoryEvent.EventType.FOUNDING \
		and String(e.payload.get("organization", {}).get("kind", "")) == "HOUSE"


## The first day's houses, a line for each 氏.
static func _founding_folds(founded: Array[HistoryEvent]) -> Array[Dictionary]:
	var order: Array[StringName] = []
	var by_uji: Dictionary[StringName, Array] = {}
	for e in founded:
		var house := GameState.get_organization(e.subject_org_id)
		var uji: StringName = house.uji_id if house != null else e.subject_org_id
		if not by_uji.has(uji):
			by_uji[uji] = []
			order.append(uji)
		by_uji[uji].append(e)
	var out: Array[Dictionary] = []
	for uji in order:
		var events: Array = by_uji[uji]
		if events.size() < FOLD_FROM:
			out.append({"row": "line", "event": events[0]})
			continue
		var root := GameState.get_organization(uji)
		out.append({"row": "fold", "id": "uji:%s" % uji, "glyph": &"banner", "events": events,
			"title": "%sと、仕える%d家が立った" % [root.formal_name() if root != null else "ある家",
				events.size() - 1]})
	return out


# =================================================================== affairs

## Everything the feed could show of the season an event fell in, in order.
static func _whole_season(e: HistoryEvent, query: Dictionary) -> Array[HistoryEvent]:
	var out: Array[HistoryEvent] = []
	var alone := {"org": query.get("org", &""), "uji": query.get("uji", false), "person": query.get("person", &"")}
	var log := HistoryLog.buffer
	var until := {"until": e.tick}
	if query.has("as_of"):
		until["as_of"] = query["as_of"]
	for i in range(_last_place([] as Array[int], until), -1, -1):
		if log[i].tick != e.tick:
			break
		if matches(log[i], alone):
			out.append(log[i])
	out.reverse()
	return out


## The affairs of one season: each a headline with everything of the same season
## that belongs to it, as a card's row. Lines that belong to none are left out.
static func affairs_of(season: Array[HistoryEvent]) -> Array[Dictionary]:
	var group: Array[int] = []
	for i in season.size():
		group.append(i)
	for i in season.size():
		if _never_an_echo(season[i]):
			continue
		for j in range(i + 1, season.size()):
			if group[i] != group[j] and _of_one_affair(season[i], season[j]):
				var kept := mini(group[i], group[j])
				var dropped := maxi(group[i], group[j])
				for k in season.size():
					if group[k] == dropped:
						group[k] = kept
	var out: Array[Dictionary] = []
	for g in season.size():
		var together: Array[HistoryEvent] = []
		for i in season.size():
			if group[i] == g:
				together.append(season[i])
		if together.is_empty():
			continue
		var head: HistoryEvent = null
		for e in together:
			if int(news_of(e)["weight"]) != NewsFeed.Weight.NONE and (head == null or _leads(e, head)):
				head = e
		if head == null:
			continue
		together.erase(head)
		out.append({"row": "card", "event": head, "news": news_of(head), "members": together})
	return out


static func _never_an_echo(e: HistoryEvent) -> bool:
	return e.event_type == HistoryEvent.EventType.BIRTH


## Which of two events of one affair it is told as: the one with a name of its
## own, then the larger, then the one a century would be explained by, then the
## one that came first.
static func _leads(e: HistoryEvent, other: HistoryEvent) -> bool:
	return _precedence(e) > _precedence(other)


static func _precedence(e: HistoryEvent) -> int:
	return (4 if e.payload.has("event_name") else 0) + int(news_of(e)["weight"]) * 2 \
		+ (1 if is_turning(e) else 0)


## Whether two things of the same season are parts of one. `a` is the earlier.
static func _of_one_affair(a: HistoryEvent, b: HistoryEvent) -> bool:
	if b.event_type == HistoryEvent.EventType.BIRTH:
		return false
	# Written down as having come of it, or of the same thing in the same season.
	if b.origin_event_id == a.event_id and a.event_id != &"":
		return true
	for key: Callable in [_quarrel_of, _war_of, _doctrine_of]:
		var id: String = key.call(a)
		if not id.is_empty() and id == key.call(b):
			return true
	return _echoes(a, b) or _echoes(b, a)


static func _quarrel_of(e: HistoryEvent) -> String:
	return String(e.payload.get("id", "")) if e.event_type == HistoryEvent.EventType.INTRIGUE \
		else str(e.payload.get("intrigue", ""))


static func _war_of(e: HistoryEvent) -> String:
	return String(e.event_id) if e.event_type == HistoryEvent.EventType.CONFLICT_DECLARED \
		else String(e.payload.get("war_id", ""))


static func _doctrine_of(e: HistoryEvent) -> String:
	return String(e.payload.get("doctrine_id", "")) if e.event_type == HistoryEvent.EventType.DOCTRINE else ""


## Whether `b` is something `a` brought with it, by what the two say.
static func _echoes(a: HistoryEvent, b: HistoryEvent) -> bool:
	match a.event_type:
		HistoryEvent.EventType.DISSOLVED:
			# Who died last of a house, who took its land, whose service its
			# servants went into. Those lines do not say which house by its id, but
			# they do by its name.
			if b.event_type == HistoryEvent.EventType.DEATH:
				return String(b.subject_person_id) == String(a.payload.get("last_person", "?"))
			if b.event_type == HistoryEvent.EventType.DOCTRINE:
				return StringName(b.payload.get("polity", "")) == a.subject_org_id
			var gone := GameState.get_organization(a.subject_org_id)
			return b.event_type == HistoryEvent.EventType.POWER_TRANSFER and gone != null \
				and gone.kind == Organization.OrgKind.HOUSE and b.description.contains(gone.formal_name())
		HistoryEvent.EventType.SCHISM:
			var born: Dictionary = a.payload.get("organization", {})
			match String(a.payload.get("schism_kind", "")):
				"refounding":
					# The state it replaced, and what became of whoever ruled that.
					return b.event_type == HistoryEvent.EventType.DISSOLVED \
						and String(b.payload.get("succeeded_by", "")) == String(a.subject_org_id) \
						or b.event_type == HistoryEvent.EventType.POWER_TRANSFER and b.payload.has("person_fate") \
						or b.event_type == HistoryEvent.EventType.POWER_TRANSFER \
						and String(b.payload.get("reason", "")) == "patronage" \
						or b.event_type == HistoryEvent.EventType.INCIDENT \
						and String(b.subject_org_id) == String(born.get("parent_org_id", ""))
				"civil_war":
					return b.event_type == HistoryEvent.EventType.CONFLICT_DECLARED \
						and String((b.payload.get("war", {}) as Dictionary).get("side_b", "")) == String(a.subject_org_id) \
						or b.event_type == HistoryEvent.EventType.INCIDENT \
						and String(b.subject_org_id) == String(born.get("parent_org_id", ""))
				"succession_dispute":
					return b.event_type == HistoryEvent.EventType.SUCCESSION \
						and String(b.subject_org_id) == String(born.get("parent_org_id", ""))
				"elopement":
					return b.event_type == HistoryEvent.EventType.MARRIAGE and bool(b.payload.get("cast_out", false)) \
						and b.related_person_ids.has(StringName(born.get("leader_person_id", "")))
		HistoryEvent.EventType.INCIDENT:
			if b.event_type == HistoryEvent.EventType.DEATH:
				return a.subject_person_id != &"" and a.subject_person_id == b.subject_person_id
			return b.event_type == HistoryEvent.EventType.POWER_TRANSFER \
				and bool(b.payload.get("regime_change", false)) and a.subject_org_id == b.subject_org_id
		HistoryEvent.EventType.POWER_TRANSFER:
			return bool(a.payload.get("regime_change", false)) \
				and b.event_type == HistoryEvent.EventType.POWER_TRANSFER \
				and (b.payload.has("person_fate") or String(b.payload.get("reason", "")) == "patronage")
		HistoryEvent.EventType.GREATNESS:
			return b.event_type == HistoryEvent.EventType.DEATH and a.subject_person_id == b.subject_person_id
	return false
