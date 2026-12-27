class_name Timeline
extends RefCounted

## 年表 — the whole of history as bands along one line of years: the states and
## who reigned in them, the wars, the calamities and ruptures, the faiths, the
## creeds, the greats, and the families that were noble while they were.
##
## Nothing of it is stored in the world. Most of it is already kept — a state
## knows when it was founded and when it fell, a person every seat they held —
## and the rest is read out of the record: once, and from then on only what is
## new (see RecordCursor). What is kept between readings is ids and seasons,
## never a name, so a house renamed yesterday is called by its new name here
## today.
##
## A band is a Dictionary:
##   group    StringName  one of GROUPS
##   lane     int         its row within the group; no two in a row overlap
##   start    int         tick (never before the founding)
##   end      int         tick, or -1 for what is still going on
##   subject  StringName  the organization, person or doctrine it is about
##                        (&"" for a calamity)
##   event    StringName  the event it began with, for finding it in the feed
##   colour   Color
##   label    String      what is written on it
##   short    String      the same where there is little room
##   title    String      its heading once chosen
##   detail   String      a line or two on what it was
##   marks    Array       [{tick, event, person}] moments inside it
## and, where they apply: `war` (a war's id), `glyph`, `good` (a blessing),
## `segments` (a state's forms of government: [{start, end, form}]).

const GROUPS: Array[StringName] = [&"state", &"rule", &"war", &"calamity", &"faith", &"creed",
	&"great", &"noble"]
const GROUP_LABELS := {
	&"state": "国", &"rule": "統べた家", &"war": "戦", &"calamity": "災厄と事件",
	&"faith": "信仰", &"creed": "国是", &"great": "偉人", &"noble": "貴族家",
}

## Everything else in the record is passed over at the first look: births,
## marriages and ordinary deaths are nine events in ten.
const _WANTED := {
	HistoryEvent.EventType.FOUNDING: true,
	HistoryEvent.EventType.SCHISM: true,
	HistoryEvent.EventType.DISSOLVED: true,
	HistoryEvent.EventType.POWER_TRANSFER: true,
	HistoryEvent.EventType.IDEOLOGY_SHIFT: true,
	HistoryEvent.EventType.CONFLICT_DECLARED: true,
	HistoryEvent.EventType.CONFLICT_RESOLVED: true,
	HistoryEvent.EventType.DISASTER_OCCURRED: true,
	HistoryEvent.EventType.INCIDENT: true,
	HistoryEvent.EventType.INTRIGUE: true,
	HistoryEvent.EventType.DOCTRINE: true,
	HistoryEvent.EventType.OFFICE: true,
}

## Two reigns of one house with more than this between them are two dynasties.
const DYNASTY_GAP := 5 * SimConfig.TICKS_PER_YEAR

static var _cursor := RecordCursor.new()
## What the record has said so far. See _nothing_read for what is in it.
static var _facts: Dictionary = {}


## What has been read out of the record, brought up to now.
static func facts() -> Dictionary:
	read_on()
	return _facts


## Whether the war this event opens was the first between its two sides, though it
## was fought to make one country of two (see EventNames.was_between).
static func is_first_war(declared: HistoryEvent) -> bool:
	return declared != null and declared.payload.get("war") is Dictionary and war_before(declared).is_empty()


## The last war the two sides of this one fought before it, by its id; empty if
## they never had.
static func war_before(declared: HistoryEvent) -> String:
	var sides: Dictionary = declared.payload["war"]
	var a := GameState.get_organization(StringName(sides.get("side_a", "")))
	var b := GameState.get_organization(StringName(sides.get("side_b", "")))
	var last := ""
	for war_id: String in facts()["war_order"]:
		if war_id == String(declared.event_id):
			break
		if EventNames.was_between(HistoryLog.find_event(StringName(war_id)), a, b):
			last = war_id
	return last


## Reads on from where it was left; false if `until` (Time.get_ticks_usec) came
## before the end of the record.
static func read_on(until := -1) -> bool:
	if _facts.is_empty() or not _cursor.stands():
		_facts = _nothing_read()
		_cursor.start_over()
	for i in range(_cursor.at(), HistoryLog.buffer.size()):
		var e: HistoryEvent = HistoryLog.buffer[i]
		if _WANTED.has(e.event_type):
			_read(e)
		if until >= 0 and i % 32 == 31 and Time.get_ticks_usec() >= until:
			_cursor.catch_up(i + 1)
			return false
	_cursor.catch_up()
	return true


static func _nothing_read() -> Dictionary:
	return {
		"forms": {},       # state -> [[tick, from_form, to_form], ...]
		"turns": {},       # state -> [[tick, event_id], ...] its regime overturned
		"wars": {},        # war -> {start, end, a, b, outcome}
		"war_order": [],
		"calamities": [],  # [tick, duration, definition_id, event_id]
		"ruptures": [],    # [tick, event_id]
		"noble": {},       # house -> [{start, end, event, by_war}, ...]
		"noble_order": [],
		"founded": {},     # organization -> the event that founded it
		"adopted": {},     # "doctrine|state|tick" -> event_id
		"affairs": {},     # the id of a quarrel or a war, or a great office of a
		                   # state (see seat_key) -> its events, in order
	}


static func _read(e: HistoryEvent) -> void:
	var p := e.payload
	match e.event_type:
		HistoryEvent.EventType.FOUNDING, HistoryEvent.EventType.SCHISM:
			var born: Dictionary = p.get("organization", {})
			var id := StringName(born.get("org_id", e.subject_org_id))
			_facts["founded"][id] = e.event_id
			if String(born.get("kind", "")) == "HOUSE" and String(born.get("standing", "NOBLE")) == "NOBLE":
				_open_noble(id, e)
		HistoryEvent.EventType.DISSOLVED:
			_close_noble(e.subject_org_id, e.tick)
		HistoryEvent.EventType.POWER_TRANSFER:
			if p.has("war_id"):
				_note_affair(String(p["war_id"]), e)
			if p.has("intrigue"):
				_note_affair(String(p["intrigue"]), e)
			if bool(p.get("regime_change", false)):
				_note(_facts["turns"], e.subject_org_id, [e.tick, e.event_id])
			if bool(p.get("house_rising", false)):
				_open_noble(e.subject_org_id, e)
			if bool(p.get("demote_source", false)):
				_close_noble(StringName(p.get("from_house_id", "")), e.tick, p.has("war_id"))
			if bool(p.get("lost_standing", false)):
				_close_noble(e.subject_org_id, e.tick)
		HistoryEvent.EventType.IDEOLOGY_SHIFT:
			if p.has("to_form"):
				_note(_facts["forms"], e.subject_org_id, [e.tick, StringName(p.get("from_form", "")),
					StringName(p["to_form"])])
		HistoryEvent.EventType.CONFLICT_DECLARED:
			if p.get("war") is Dictionary:
				var war: Dictionary = p["war"]
				_facts["wars"][String(e.event_id)] = {"start": e.tick, "end": -1,
					"a": StringName(war.get("side_a", "")), "b": StringName(war.get("side_b", "")),
					"outcome": ""}
				_facts["war_order"].append(String(e.event_id))
				_note_affair(String(e.event_id), e)
		HistoryEvent.EventType.CONFLICT_RESOLVED:
			# An older kind of quarrel, begun and settled in one line, names no war.
			var fought: Dictionary = _facts["wars"].get(String(p.get("war_id", "")), {})
			if not fought.is_empty():
				fought["end"] = e.tick
				fought["outcome"] = String(p.get("outcome", ""))
				_note_affair(String(p["war_id"]), e)
		HistoryEvent.EventType.DISASTER_OCCURRED:
			var fell: Dictionary = p.get("disaster", {})
			_facts["calamities"].append([e.tick, int(fell.get("duration_ticks", 0)),
				StringName(p.get("definition_id", "")), e.event_id])
		HistoryEvent.EventType.INCIDENT:
			_facts["ruptures"].append([e.tick, e.event_id])
		HistoryEvent.EventType.INTRIGUE:
			_note_affair(String(p.get("id", "")), e)
			if bool(p.get("major", false)):
				_facts["ruptures"].append([e.tick, e.event_id])
		HistoryEvent.EventType.DOCTRINE:
			if String(p.get("action", "")) == "adopted":
				_facts["adopted"]["%s|%s|%d" % [p.get("doctrine_id", ""), p.get("polity", ""), e.tick]] = e.event_id


		HistoryEvent.EventType.OFFICE:
			if String(p.get("action", "")) == "appoint":
				_note_affair(seat_key(p), e)


## What the appointments to one office of one state are kept under.
static func seat_key(payload: Dictionary) -> String:
	return "%s of %s" % [payload.get("office", ""), payload.get("polity", "")]


static func _note(table: Dictionary, key: StringName, entry: Array) -> void:
	if not table.has(key):
		table[key] = []
	(table[key] as Array).append(entry)


static func _note_affair(id: String, e: HistoryEvent) -> void:
	if id.is_empty():
		return
	if not _facts["affairs"].has(id):
		_facts["affairs"][id] = []
	(_facts["affairs"][id] as Array).append(e)


static func _open_noble(house_id: StringName, e: HistoryEvent) -> void:
	var spells: Array = _facts["noble"].get(house_id, [])
	if spells.is_empty():
		_facts["noble"][house_id] = spells
		_facts["noble_order"].append(house_id)
	elif int(spells.back()["end"]) < 0:
		return    # raised again without ever having been lowered
	spells.append({"start": maxi(0, e.tick), "end": -1, "event": e.event_id, "by_war": false})


static func _close_noble(house_id: StringName, tick: int, by_war := false) -> void:
	var spells: Array = _facts["noble"].get(house_id, [])
	if not spells.is_empty() and int(spells.back()["end"]) < 0:
		spells.back()["end"] = tick
		spells.back()["by_war"] = by_war


## The spells a family spent among the nobility. A war's judgement says it lowers
## a family even where some land was left to it and it kept its rank; where the
## family stands now (or stood when it ended) is what settles which it was.
static func noble_spells(house_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for spell: Dictionary in facts()["noble"].get(house_id, []):
		out.append(spell.duplicate())
	if out.is_empty():
		return out
	var last: Dictionary = out.back()
	var house := GameState.get_organization(house_id)
	if house != null and house.is_noble() and bool(last["by_war"]):
		last["end"] = house.dissolved_tick
	return out


## How many families were noble, from each change to the next: [[tick, count]...].
static func noble_counts() -> Array[Vector2i]:
	var steps: Dictionary[int, int] = {}
	for house_id: StringName in facts()["noble_order"]:
		for spell in noble_spells(house_id):
			steps[spell["start"]] = steps.get(spell["start"], 0) + 1
			if int(spell["end"]) >= 0:
				steps[spell["end"]] = steps.get(spell["end"], 0) - 1
	var ticks := steps.keys()
	ticks.sort()
	var out: Array[Vector2i] = []
	var standing := 0
	for tick: int in ticks:
		standing += steps[tick]
		out.append(Vector2i(tick, standing))
	return out


# ==================================================================== bands

## Everything there is to draw: {now, bands, lanes}, where `lanes` says how many
## rows each group takes. Read again whenever it is wanted current.
static func read() -> Dictionary:
	facts()
	var out: Array[Dictionary] = []
	var lanes := {}
	var states := _state_bands()
	lanes[&"state"] = _place_states(states)
	out.append_array(states)
	var rule: Array[Dictionary] = []
	for state in states:
		rule.append_array(_dynasties(state))
	lanes[&"rule"] = lanes[&"state"]
	out.append_array(rule)
	for entry: Array in [[&"war", _war_bands()], [&"calamity", _calamity_bands()],
			[&"faith", _faith_bands()], [&"creed", _creed_bands()], [&"great", _great_bands()],
			[&"noble", _noble_bands()]]:
		var bands: Array[Dictionary] = entry[1]
		lanes[entry[0]] = _pack(bands)
		out.append_array(bands)
	# What people did to each other stands under what fell on them all.
	var ruptures := _rupture_bands()
	for band in ruptures:
		band["lane"] = lanes[&"calamity"]
	if not ruptures.is_empty():
		lanes[&"calamity"] += 1
	out.append_array(ruptures)
	return {"now": SimClock.current_tick, "bands": out, "lanes": lanes}


static func _band(group: StringName, start: int, end: int, subject: StringName, event: StringName,
		colour: Color, label: String, detail := "") -> Dictionary:
	return {"group": group, "lane": 0, "start": maxi(0, start), "end": end if end < 0 else maxi(0, end),
		"subject": subject, "event": event, "colour": colour, "label": label, "short": label, "title": label,
		"detail": detail, "marks": []}


## Puts each band in the first row that is free by the time it begins, longest
## standing first; answers how many rows it took. A family back among the nobles
## takes its old row again if it can.
static func _pack(bands: Array[Dictionary]) -> int:
	bands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["start"] < b["start"] if a["start"] != b["start"] else String(a["event"]) < String(b["event"]))
	var free: Array[int] = []
	var was_in: Dictionary[StringName, int] = {}
	for band in bands:
		var lane := -1
		if was_in.has(band["subject"]) and free[was_in[band["subject"]]] <= int(band["start"]):
			lane = was_in[band["subject"]]
		var i := 0
		while lane < 0 and i < free.size():
			if free[i] <= int(band["start"]):
				lane = i
			i += 1
		if lane < 0:
			lane = free.size()
			free.append(0)
		free[lane] = _until(band)
		band["lane"] = lane
		if band["subject"] != &"":
			was_in[band["subject"]] = lane
	return free.size()


static func _until(band: Dictionary) -> int:
	return int(band["end"]) if int(band["end"]) >= 0 else 1 << 40


static func _years(start: int, end: int) -> String:
	return "%s〜%s" % [ChronicleText.year_label(ChronicleText.year_of(start)),
		ChronicleText.year(end) if end >= 0 else "今"]


static func _length(start: int, end: int) -> String:
	var years := int(((end if end >= 0 else SimClock.current_tick) - start) / SimConfig.TICKS_PER_YEAR)
	return "%d年%s" % [years, "続く" if end < 0 else "間"]


# ------------------------------------------------------------ states and rulers

static func _state_bands() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
		var band := _band(&"state", polity.founding_tick, polity.dissolved_tick, polity.org_id,
			_facts["founded"].get(polity.org_id, polity.origin_event_id), Heraldry.of_org(polity),
			polity.formal_name())
		band["segments"] = _forms_of(polity)
		for turn: Array in _facts["turns"].get(polity.org_id, []):
			band["marks"].append({"tick": turn[0], "event": turn[1], "person": &""})
		var forms: Array[String] = []
		for segment: Dictionary in band["segments"]:
			var form := ContentRegistry.get_polity_form(segment["form"])
			if form != null and (forms.is_empty() or forms.back() != form.display_name):
				forms.append(form.display_name)
		# What kind of state it was last says more, in little room, than the first
		# half of its name.
		if not forms.is_empty():
			band["short"] = forms.back()
		band["detail"] = "%s・%s%s" % [_years(polity.founding_tick, polity.dissolved_tick),
			_length(polity.founding_tick, polity.dissolved_tick),
			"\n%s" % " → ".join(forms) if not forms.is_empty() else ""]
		out.append(band)
	return out


## The forms of government a state went through. Only changes are on the record;
## before the first of them it was what that change was from.
static func _forms_of(polity: Organization) -> Array[Dictionary]:
	var changes: Array = _facts["forms"].get(polity.org_id, [])
	var form: StringName = changes[0][1] if not changes.is_empty() else polity.polity_form_id
	var from := maxi(0, polity.founding_tick)
	var out: Array[Dictionary] = []
	for change: Array in changes:
		if int(change[0]) > from:
			out.append({"start": from, "end": int(change[0]), "form": form})
		from = int(change[0])
		form = change[2]
	out.append({"start": from, "end": polity.dissolved_tick, "form": form})
	return out


## A state that replaced another carries on in its row, so that a country reads
## along one line through its revolutions; one that broke away takes another.
static func _place_states(states: Array[Dictionary]) -> int:
	states.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["start"] < b["start"] if a["start"] != b["start"] else String(a["subject"]) < String(b["subject"]))
	var free: Array[int] = []
	var so_far: Array[int] = []
	var row_of: Dictionary[StringName, int] = {}
	for band in states:
		var polity := GameState.get_organization(band["subject"])
		var lane := -1
		var wanted: int = row_of.get(polity.parent_org_id, -1)
		if wanted >= 0 and free[wanted] <= int(band["start"]):
			lane = wanted
		var i := 0
		while lane < 0 and i < free.size():
			if free[i] <= int(band["start"]):
				lane = i
			i += 1
		if lane < 0:
			lane = free.size()
			free.append(0)
			so_far.append(0)
		free[lane] = _until(band)
		# Every other one of a row is drawn a shade lighter.
		band["lighter"] = so_far[lane] % 2 == 1
		so_far[lane] += 1
		row_of[polity.org_id] = lane
		band["lane"] = lane
	return free.size()


## The reigns of one state in order: {person, start, end, house, event}.
static func reigns_of(polity_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Dictionary in GameState.leader_roll(polity_id):
		var person: NotableIndividual = entry["person"]
		var tenure: RoleTenure = entry["tenure"]
		out.append({"person": person.person_id, "start": maxi(0, tenure.start_tick), "end": tenure.end_tick,
			"house": _house_at(person, tenure), "event": tenure.start_event_id})
	return out


## The house somebody took a seat under: written on the succession since the
## text was given names of its own; before that, the house they are of now.
static func _house_at(person: NotableIndividual, tenure: RoleTenure) -> StringName:
	var e := HistoryLog.find_event(tenure.start_event_id)
	if e != null and String(e.payload.get("house", "")) != "":
		return StringName(e.payload["house"])
	return person.house_org_id


## Reigns of one house one after another are one band, with a mark at each time
## the crown passed on within it.
static func _dynasties(state: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var polity := GameState.get_organization(state["subject"])
	for reign in reigns_of(polity.org_id):
		var last: Dictionary = out.back() if not out.is_empty() else {}
		if not last.is_empty() and last["subject"] == reign["house"] \
				and int(reign["start"]) - _until(last) <= DYNASTY_GAP:
			last["end"] = reign["end"]
			last["marks"].append({"tick": reign["start"], "event": reign["event"], "person": reign["person"]})
			continue
		var house := GameState.get_organization(reign["house"])
		var band := _band(&"rule", reign["start"], reign["end"], reign["house"], reign["event"],
			Heraldry.of_org(house), house.formal_name() if house != null else "家なき者")
		band["marks"].append({"tick": reign["start"], "event": reign["event"], "person": reign["person"]})
		band["lane"] = state["lane"]
		if house != null:
			band["short"] = house.short_name()
		out.append(band)
	for band in out:
		var names: Array[String] = []
		for mark: Dictionary in band["marks"]:
			var ruler := GameState.get_person(mark["person"])
			if ruler != null:
				names.append(ruler.given_name)
		band["title"] = "%sの治世" % band["label"]
		band["detail"] = "%s・%d代（%s）\n%s" % [_years(band["start"], band["end"]), names.size(),
			polity.formal_name(), "、".join(names) if names.size() <= 6
				else "%s … %s" % ["、".join(names.slice(0, 4)), names.back()]]
	return out


# ----------------------------------------------------- wars, calamities, ruptures

static func _war_bands() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for war_id: String in _facts["war_order"]:
		var war: Dictionary = _facts["wars"][war_id]
		var a := GameState.get_organization(war["a"])
		var b := GameState.get_organization(war["b"])
		if a == null or b == null:
			continue
		var end := int(war["end"])
		if end < 0 and GameState.war_by_id(StringName(war_id)) == null:
			# Ended without a word on the record: with the first side to fall.
			for side: Organization in [a, b]:
				if side.dissolved_tick >= 0 and (end < 0 or side.dissolved_tick < end):
					end = side.dissolved_tick
			end = maxi(end, int(war["start"]))
		var band := _band(&"war", war["start"], end, war["a"], StringName(war_id), Palette.DANGER,
			event_name(HistoryLog.find_event(StringName(war_id)), "内戦"))
		band["war"] = StringName(war_id)
		band["detail"] = "%s・%s\n%s 対 %s%s" % [_years(band["start"], end), _length(band["start"], end),
			a.formal_name(), b.formal_name(),
			"　%s" % CivilWar.outcome_label(war["outcome"]) if war["outcome"] != "" else ""]
		out.append(band)
	return out


static func _calamity_bands() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Array in _facts["calamities"]:
		var def := ContentRegistry.get_disaster(entry[2])
		var end := int(entry[0]) + int(entry[1])
		var good: bool = def != null and def.is_benevolent
		var band := _band(&"calamity", entry[0], -1 if end > SimClock.current_tick else end, &"", entry[3],
			Palette.GOOD if good else Palette.HOUSE,
			event_name(HistoryLog.find_event(entry[3]), def.display_name if def != null else "災厄"))
		band["glyph"] = Glyph.DISASTER_GLYPHS.get(entry[2], &"sun")
		band["good"] = good
		band["detail"] = "%s　%s" % [_years(band["start"], band["end"]),
			"神の恵み" if good else "神の下した災い"]
		out.append(band)
	return out


static func _rupture_bands() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Array in _facts["ruptures"]:
		var e := HistoryLog.find_event(entry[1])
		if e == null:
			continue
		var news := NewsFeed.classify(e)
		var band := _band(&"calamity", e.tick, e.tick, NewsFeed.subject_of(e), e.event_id, Palette.DANGER,
			event_name(e, String(news.get("label", "事件"))), "%s　%s" % [ChronicleText.year(e.tick), e.description])
		band["glyph"] = news.get("glyph", &"flame")
		out.append(band)
	return out


## The name an event has been given in the record, or `otherwise`.
static func event_name(e: HistoryEvent, otherwise: String) -> String:
	var given := String(e.payload.get("event_name", "")) if e != null else ""
	return given if not given.is_empty() else otherwise


## The seasons a calamity lay on the world: [[start, end, is a blessing], ...].
static func calamity_spans() -> Array[Array]:
	var out: Array[Array] = []
	for entry: Array in facts()["calamities"]:
		var def := ContentRegistry.get_disaster(entry[2])
		out.append([int(entry[0]), int(entry[0]) + int(entry[1]), def != null and def.is_benevolent])
	return out


# -------------------------------------------- faiths, creeds, greats, noble houses

static func _faith_bands() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for faith in GameState.organizations_of_kind(Organization.OrgKind.RELIGION, false):
		var parent := GameState.get_organization(faith.parent_org_id)
		var band := _band(&"faith", faith.founding_tick, faith.dissolved_tick, faith.org_id,
			_facts["founded"].get(faith.org_id, faith.origin_event_id), Heraldry.of_org(faith), faith.formal_name())
		band["detail"] = "%s%s" % [_years(faith.founding_tick, faith.dissolved_tick),
			"　%sから分かれた" % parent.formal_name() if parent != null else "　世の初めからの祈り"]
		out.append(band)
	return out


static func _creed_bands() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var ids := GameState.doctrines.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	for i in ids.size():
		var d: Doctrine = GameState.doctrines[ids[i]]
		# Doctrines fly no colours of their own; they borrow the states' in turn.
		var colour := Heraldry.POLITY_TINCTURES[i % Heraldry.POLITY_TINCTURES.size()]
		for a: Dictionary in d.adoptions:
			var polity := GameState.get_organization(StringName(a.get("polity", "")))
			var start := int(a.get("start", 0))
			var band := _band(&"creed", start, int(a.get("end", -1)), d.doctrine_id,
				_facts["adopted"].get("%s|%s|%d" % [d.doctrine_id, a.get("polity", ""), start], d.origin_event_id),
				colour, d.name)
			band["detail"] = "%s　%sの国是" % [_years(start, band["end"]),
				polity.formal_name() if polity != null else "ある国"]
			out.append(band)
	return out


## One life each, however many fields somebody is remembered in.
static func _great_bands() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var of_person: Dictionary[StringName, Dictionary] = {}
	for entry in GameState.greats:
		var person := GameState.get_person(StringName(entry["person_id"]))
		if person == null:
			continue
		var words := "「%s」%s" % [entry["title"], Biography.as_it_turned_out(entry)]
		if of_person.has(person.person_id):
			of_person[person.person_id]["detail"] += "\n" + words
			continue
		var band := _band(&"great", person.birth_tick, person.death_tick, person.person_id,
			StringName(entry.get("event_id", "")), Palette.ACCENT, person.full_name, "%s〜%s\n%s" % [
				ChronicleText.year(person.birth_tick),
				ChronicleText.year(person.death_tick) if person.death_tick >= 0 else "今", words])
		band["short"] = person.given_name
		of_person[person.person_id] = band
		out.append(band)
	return out


static func _noble_bands() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for house_id: StringName in _facts["noble_order"]:
		var house := GameState.get_organization(house_id)
		if house == null:
			continue
		for spell in noble_spells(house_id):
			var band := _band(&"noble", spell["start"], spell["end"], house_id, spell["event"],
				Heraldry.of_org(house), house.formal_name())
			band["short"] = house.short_name()
			var fate := ""
			if int(spell["end"]) >= 0:
				fate = "　絶家" if int(spell["end"]) == house.dissolved_tick else "　貴族の座を失う"
			band["detail"] = "貴族の列に %s・%s%s" % [_years(band["start"], band["end"]),
				_length(band["start"], band["end"]), fate]
			out.append(band)
	return out


# ------------------------------------------------------------- finding a band

## Where on the page something is drawn: {event, group} of its latest band, as
## the 年表 is told to open on it, or {} if it has none.
static func band_of(subject: StringName) -> Dictionary:
	var known := facts()
	var event := &""
	var group := &""
	var org := GameState.get_organization(subject)
	var doctrine := Doctrines.get_doctrine(subject)
	if org != null:
		match org.kind:
			Organization.OrgKind.HOUSE:
				var spells := noble_spells(subject)
				if not spells.is_empty():
					event = spells.back()["event"]
					group = &"noble"
			Organization.OrgKind.POLITICAL_SYSTEM, Organization.OrgKind.RELIGION:
				event = known["founded"].get(subject, org.origin_event_id)
				group = &"state" if org.kind == Organization.OrgKind.POLITICAL_SYSTEM else &"faith"
	elif doctrine != null and not doctrine.adoptions.is_empty():
		var last: Dictionary = doctrine.adoptions.back()
		event = known["adopted"].get("%s|%s|%d" % [subject, last.get("polity", ""), int(last.get("start", 0))],
			doctrine.origin_event_id)
		group = &"creed"
	else:
		for entry in GameState.greats:
			if StringName(entry["person_id"]) == subject:
				event = StringName(entry.get("event_id", ""))
				group = &"great"
				break
	return {"event": event, "group": group} if event != &"" else {}
