class_name Sagas
extends RefCounted

## 因縁 — what has passed between two houses, read as one story.
##
## The chronicle tells a disputed succession in 473, a fall at court in 478 and
## another in 617 as three things that happened. They are one: the grudge the
## first of them left was carried by grandchildren into the last. The record
## already says so — a quarrel names the wrong it answers, a cadet line takes
## its founder's quarrel with it — and this follows those links and lays the
## whole of it out, oldest first, for each pair of houses that has one.
##
## It is a reading. Nothing here is saved, nothing is written, and no family
## knows it has a saga.

## A pair of houses is a saga once this much has happened between them.
const LEAST := 2
## What an old quarrel is still worth beside a live one, when they are listed.
const EMBERS := 0.12
## And how much more one is worth while the two are at it, in the field or at court.
const UNDER_WAY := 1.0

const _LABELS := {
	"unfit_heir": "跡目不当", "elopement": "駆け落ち", "recognition": "廃嫡",
	"revolt": "主家への反逆", "inheritance": "主家を継ぐ", "patronage": "所領の召し上げ",
}


# =================================================================== reading

## The sagas most worth opening: how much still burns, times how much there is.
static func top(limit: int = 5) -> Array[Dictionary]:
	return _best(&"", limit)


## Every saga a house has a part in, the same way round.
static func of_house(house_id: StringName, limit: int = 8) -> Array[Dictionary]:
	return _best(house_id, limit)


## The threads with the most in them, burning or burnt out, for a book of what was:
## [a, b] for each, to be told by between().
static func longest(limit: int) -> Array[Array]:
	_settle()
	var ranked: Array = []
	for key: String in _pairs:
		var weight := _recorded_weight(key)
		if weight > LEAST:
			var beats: Array = _pairs[key]
			ranked.append([weight, (beats[-1] as HistoryEvent).tick - (beats[0] as HistoryEvent).tick, key])
	ranked.sort_custom(func(x: Array, y: Array) -> bool:
		if x[0] != y[0]:
			return x[0] > y[0]
		return x[1] > y[1] if x[1] != y[1] else String(x[2]) < String(y[2]))
	var out: Array[Array] = []
	for entry: Array in ranked.slice(0, limit):
		var pair: PackedStringArray = String(entry[2]).split("|")
		out.append([StringName(pair[0]), StringName(pair[1])])
	return out


## Every pair is weighed, which costs one look at a sum each, and only the ones
## asked for are told. Asked again of an unchanged world, the answer is the same.
static func _best(house_id: StringName, limit: int) -> Array[Dictionary]:
	_settle()
	# A renaming is an entry in the record and nothing else that is looked at here.
	var now := [_seen, _last, HistoryLog.total_recorded, Grudges._version, GameState.world.grudges.size(),
		SimClock.current_tick, Intrigue.active().size(), CivilWar.wars().size()]
	if now != _asked_at:
		_asked_at = now
		_asked = {}
	var question := "%s|%d" % [house_id, limit]
	if not _asked.has(question):
		_asked[question] = _find_best(house_id, limit)
	var out: Array[Dictionary] = []
	out.assign(_asked[question])
	return out


static func _find_best(house_id: StringName, limit: int) -> Array[Dictionary]:
	var resented := {}
	for g in Grudges.live():
		resented[_key(Grudges.holder_of(g), StringName(g["target"]))] = true
	var stirring := {}
	for state: Dictionary in Intrigue.active():
		stirring[_key(StringName(state["instigator"]), StringName(state["target"]))] = true
	for war in CivilWar.wars():
		var houses := _houses_of(war)
		if houses.size() == 2:
			stirring[_key(houses[0], houses[1])] = true
	var keys := {}
	keys.merge(_pairs)
	keys.merge(resented)
	var ranked: Array = []
	for key: String in keys:
		var pair := key.split("|")
		var a := StringName(pair[0])
		var b := StringName(pair[1])
		if house_id != &"" and house_id != a and house_id != b:
			continue
		# What nobody resents is what is on the record, summed as it was read.
		var weight := _weight(_beats_of(a, b)) if resented.has(key) else _recorded_weight(key)
		if weight >= LEAST:
			var live := heat(a, b) + (UNDER_WAY if stirring.has(key) else 0.0)
			ranked.append([(EMBERS + live) * float(weight), key, a, b])
	ranked.sort_custom(func(x: Array, y: Array) -> bool:
		return x[0] > y[0] if not is_equal_approx(x[0], y[0]) else String(x[1]) < String(y[1]))
	var out: Array[Dictionary] = []
	for entry: Array in ranked.slice(0, limit):
		out.append(between(entry[2], entry[3]))
	return out


## How much either still holds against the other.
static func heat(a: StringName, b: StringName) -> float:
	return maxf(Grudges.toward(a, b), Grudges.toward(b, a))


## The whole of what lies between two houses, whichever way round they are given.
##   a, b       the houses, the elder first
##   title      「テラ家とバド家の因縁（473年〜）」
##   beats      oldest first, each {event, tick, label, name, text, glyph, people,
##              side} — `people` as {person, house} with `house` the side they are
##              on here, and `of` the one they still belonged to if it was another;
##              `side` the house it went well for ("" for neither)
##   heat       0 when nobody resents anybody any more
##   summary, state, ending   sentences: how long and how often, how it stands,
##              and how it ended ("" while it has not)
## `beats` is empty when there is nothing.
static func between(x: StringName, y: StringName) -> Dictionary:
	var a := GameState.get_organization(x)
	var b := GameState.get_organization(y)
	if a == null or b == null or x == y:
		return {"a": x, "b": y, "title": "", "beats": [] as Array[Dictionary], "heat": 0.0,
			"summary": "", "state": "", "ending": ""}
	if b.founding_tick < a.founding_tick \
			or (b.founding_tick == a.founding_tick and String(b.org_id) < String(a.org_id)):
		var swap := a
		a = b
		b = swap
	var beats: Array[Dictionary] = []
	for e: HistoryEvent in _beats_of(a.org_id, b.org_id):
		# Somebody losing a seat and founding a house over it is one thing told.
		if e.event_type == HistoryEvent.EventType.SCHISM and not beats.is_empty() \
				and int(beats[-1]["tick"]) == e.tick \
				and (beats[-1]["event"] as HistoryEvent).event_type == HistoryEvent.EventType.SUCCESSION:
			beats[-1]["text"] += "\n" + e.description
			continue
		# Two houses married into each other can hand the land back and forth every
		# few years without a hard word: told once, with what came of it.
		if _by_blood(e) and not beats.is_empty() and _by_blood(beats[-1]["event"]):
			beats[-1]["text"] += "\n%sには、同じようにして%sが主家となった。" % [ChronicleText.year(e.tick),
				GameState.get_organization(e.subject_org_id).short_name()]
			beats[-1]["side"] = e.subject_org_id
			continue
		beats.append(_beat(e, a, b))
	var out := {"a": a.org_id, "b": b.org_id, "beats": beats, "heat": heat(a.org_id, b.org_id),
		"summary": _summary(a, b, beats), "state": _state(a, b), "ending": _ending(a, b, beats)}
	var span := "%s〜" % ChronicleText.year(int(beats[0]["tick"])) if not beats.is_empty() else ""
	if not beats.is_empty() and out["ending"] != "":
		var last := ChronicleText.year(int(beats[-1]["tick"]))
		span = span + last if last + "〜" != span else last
	out["title"] = "%sと%sの因縁%s" % [a.short_name(), b.short_name(),
		"（%s）" % span if span != "" else ""]
	return out


# ------------------------------------------------------- what joins two houses

## Read off the backbone as it grows: "a|b" (in order of id) -> [HistoryEvent],
## and the quarrels inside each house whose loser has not left it yet.
static var _world: WorldState = null
static var _seen := 0
static var _last: StringName = &""
static var _pairs: Dictionary[String, Array] = {}
static var _within: Dictionary[StringName, Array] = {}
## The order of heirs each country last kept, to see who a new one put behind whom.
static var _heirs: Dictionary[StringName, Array] = {}
## What each pair adds up to, until something is added to it.
static var _weights: Dictionary[String, int] = {}
## The last answers given, and what the world was like then.
static var _asked: Dictionary = {}
static var _asked_at: Array = []


## Reads on from where it was left; false if `until` (Time.get_ticks_usec) came
## before the end of the record.
static func read_on(until: int) -> bool:
	_settle(until)
	return _seen >= HistoryLog.backbone.size()


static func _settle(until := -1) -> void:
	var record := HistoryLog.backbone
	if _world != GameState.world or record.size() < _seen \
			or (_seen > 0 and record[_seen - 1].event_id != _last):
		_world = GameState.world
		_seen = 0
		_pairs = {}
		_within = {}
		_heirs = {}
		_weights = {}
		_asked = {}
		_asked_at = []
	var upto := record.size()
	for i in range(_seen, record.size()):
		_read(record[i])
		if until >= 0 and i % 32 == 31 and Time.get_ticks_usec() >= until:
			upto = i + 1
			break
	_seen = upto
	_last = record[_seen - 1].event_id if _seen > 0 else &""


static func _key(a: StringName, b: StringName) -> String:
	return "%s|%s" % [a, b] if String(a) < String(b) else "%s|%s" % [b, a]


static func _is_house(id: StringName) -> bool:
	var org := GameState.get_organization(id)
	return org != null and org.kind == Organization.OrgKind.HOUSE


static func _note(a: StringName, b: StringName, e: HistoryEvent) -> void:
	if a == b or e == null or not _is_house(a) or not _is_house(b):
		return
	var key := _key(a, b)
	if not _pairs.has(key):
		_pairs[key] = []
	_put(_pairs[key], e)
	_weights.erase(key)


## Into its place in time, once. By id: after a load the two logs hold their own
## copies of the same event.
static func _put(beats: Array, e: HistoryEvent) -> void:
	for other: HistoryEvent in beats:
		if other.event_id == e.event_id:
			return
	var at := beats.size()
	while at > 0 and (beats[at - 1] as HistoryEvent).tick > e.tick:
		at -= 1
	beats.insert(at, e)


static func _read(e: HistoryEvent) -> void:
	var p := e.payload
	match e.event_type:
		HistoryEvent.EventType.SUCCESSION:
			if bool(p.get("contested", false)):
				_read_dispute(e)
		HistoryEvent.EventType.SCHISM:
			_read_branch(e)
		HistoryEvent.EventType.DEATH:
			if bool(p.get("assassinated", false)):
				_note(_house_of_the_dead(e), StringName(p.get("accused_house_id", "")), e)
		HistoryEvent.EventType.OFFICE:
			if String(p.get("action", "")) == "vacate" and String(p.get("reason", "")) == "replaced":
				_note(StringName(p.get("house", "")), StringName(p.get("successor_house", "")), e)
			elif String(p.get("action", "")) == "heirs":
				_read_heirs(e)
		HistoryEvent.EventType.INCIDENT:
			if String(p.get("incident_kind", "")) == "excommunication":
				_note(StringName(p.get("target_house_id", "")),
					_house_of_head(StringName(p.get("faith_id", "")), e.tick), e)
		HistoryEvent.EventType.POWER_TRANSFER:
			if bool(p.get("estate", false)) or bool(p.get("house_rising", false)):
				_note(StringName(p.get("from_house_id", "")), e.subject_org_id, e)
			elif bool(p.get("stripped", false)) and not p.has("intrigue"):
				_note(StringName(p.get("granted_by", "")), e.subject_org_id, e)
		HistoryEvent.EventType.CONFLICT_DECLARED, HistoryEvent.EventType.CONFLICT_RESOLVED:
			var opening := e if p.has("war") else HistoryLog.find_event(StringName(p.get("war_id", "")))
			if opening != null and opening.payload.get("war") is Dictionary:
				var war: Dictionary = opening.payload["war"]
				_note(StringName(war.get("house_a", "")), StringName(war.get("house_b", "")), e)
		HistoryEvent.EventType.INTRIGUE:
			if String(p.get("action", "")) != "resolve" or String(p.get("outcome", "")) == "faded":
				return
			var a := StringName(p.get("instigator", ""))
			var b := StringName(p.get("target", ""))
			for older in _what_it_answers(StringName(p.get("motive_cause", ""))):
				_note(a, b, older)
			_note(a, b, e)


## A seat somebody would not give up, whether they ended by leaving or by standing
## aside. Between two houses it is theirs at once; between two of one house — for
## its own headship or for a guild's — it waits for the loser's line to become a
## house of its own.
static func _read_dispute(e: HistoryEvent) -> void:
	var org := GameState.get_organization(e.subject_org_id)
	var winner := GameState.get_person(e.subject_person_id)
	var loser := GameState.get_person(StringName(e.payload.get("loser_id", "")))
	if org == null or winner == null or loser == null:
		return
	var inside := org.kind == Organization.OrgKind.HOUSE
	# Not written down before events had names; then it is where they are now.
	var won := StringName(e.payload.get("house", org.org_id if inside else winner.house_org_id))
	var lost := StringName(e.payload.get("loser_house", org.org_id if inside else loser.house_org_id))
	if won != lost:
		_note(won, lost, e)
	else:
		if not _within.has(won):
			_within[won] = []
		_within[won].append([loser.person_id, e])


## Families put behind others in the order of heirs, as Grudges reckons it. What a
## quarrel at court cost somebody is told as the quarrel.
static func _read_heirs(e: HistoryEvent) -> void:
	var polity := StringName(e.payload.get("polity", ""))
	var old: Array = _heirs.get(polity, [])
	var now: Array = e.payload.get("houses", [])
	_heirs[polity] = now
	if e.payload.has("intrigue"):
		return
	for i in old.size():
		var at := now.find(old[i])
		for j in at if at >= 0 else now.size():
			var was := old.find(now[j])
			if was < 0 or was > i:
				_note(StringName(String(old[i])), StringName(String(now[j])), e)


## The house of whoever held a seat in a given season.
static func _house_of_head(org_id: StringName, tick: int) -> StringName:
	var house := &""
	for entry: Dictionary in GameState.leader_roll(org_id):
		var t: RoleTenure = entry["tenure"]
		if t.start_tick <= tick and (t.end_tick < 0 or t.end_tick >= tick):
			house = (entry["person"] as NotableIndividual).house_org_id
	return house


## A cadet line. If it is the line of somebody who lost a quarrel in the house,
## the quarrel is now between the two (as Grudges has it); if it left over a wrong
## of its own, that is where the two begin.
static func _read_branch(e: HistoryEvent) -> void:
	var branch := GameState.get_organization(e.subject_org_id)
	if branch == null or branch.kind != Organization.OrgKind.HOUSE or branch.parent_org_id == &"":
		return
	var line: Array[NotableIndividual] = []
	for raw: String in e.payload.get("moved_person_ids", []):
		var p := GameState.get_person(StringName(raw))
		if p != null:
			line.append(p)
	var still: Array = []
	var carried := false
	for entry: Array in _within.get(branch.parent_org_id, []):
		if line.any(func(p: NotableIndividual) -> bool:
				return Grudges._descends_from(p, StringName(entry[0]))):
			_note(branch.parent_org_id, branch.org_id, entry[1])
			carried = true
		else:
			still.append(entry)
	_within[branch.parent_org_id] = still
	if carried or _LABELS.has(String(e.payload.get("schism_kind", ""))):
		_note(branch.parent_org_id, branch.org_id, e)


static func _house_of_the_dead(e: HistoryEvent) -> StringName:
	var person := GameState.get_person(e.subject_person_id)
	return StringName(e.payload.get("house", person.house_org_id if person != null else &""))


## The wrong a quarrel answers, the one that answered, and so on to the first.
static func _what_it_answers(cause: StringName) -> Array[HistoryEvent]:
	var out: Array[HistoryEvent] = []
	var e := HistoryLog.find_event(cause)
	while e != null and not out.has(e):
		out.append(e)
		e = HistoryLog.find_event(StringName(e.payload.get("motive_cause", ""))) \
			if e.event_type == HistoryEvent.EventType.INTRIGUE else null
	return out


## What happened between two houses. The record says nearly all of it; what a live
## grudge adds is a wrong somebody took with them into the house that took them in,
## which is that house's for as long as they are there to resent it.
static func _beats_of(a: StringName, b: StringName) -> Array:
	_settle()
	var out: Array = (_pairs.get(_key(a, b), []) as Array).duplicate()
	for g: Dictionary in GameState.world.grudges:
		var holder := Grudges.holder_of(g)
		var target := StringName(g["target"])
		if not (holder == a and target == b or holder == b and target == a) \
				or Grudges.strength_of(g) < Grudges.FORGOTTEN:
			continue
		for cause: String in g["causes"]:
			for e in _what_it_answers(StringName(cause)):
				_put(out, e)
	return out


static func _recorded_weight(key: String) -> int:
	if not _weights.has(key):
		_weights[key] = _weight(_pairs[key])
	return _weights[key]


## How much of a feud these make. A line that left over a marriage is where one may
## begin, a lordship passing by blood is a turn in one, and somebody standing aside
## or falling behind is a slight; none of them makes one — unless the slight is
## one a quarrel afterwards answered.
static func _weight(beats: Array) -> int:
	var answered := {}
	for e: HistoryEvent in beats:
		if e.event_type == HistoryEvent.EventType.INTRIGUE:
			answered[StringName(e.payload.get("motive_cause", ""))] = true
	var out := 0
	for e: HistoryEvent in beats:
		if not (e.event_type == HistoryEvent.EventType.SCHISM or _by_blood(e)
				or (_is_slight(e) and not answered.has(e.event_id))):
			out += 1
	return out


static func _is_slight(e: HistoryEvent) -> bool:
	return (e.event_type == HistoryEvent.EventType.SUCCESSION
			and String(e.payload.get("severity", "retirement")) == "retirement") \
		or (e.event_type == HistoryEvent.EventType.OFFICE and String(e.payload.get("action", "")) == "heirs")


static func _by_blood(e: HistoryEvent) -> bool:
	return e.event_type == HistoryEvent.EventType.POWER_TRANSFER \
		and String(e.payload.get("reason", "")) == "inheritance"


# =================================================================== telling

static func _beat(e: HistoryEvent, a: Organization, b: Organization) -> Dictionary:
	var p := e.payload
	var label := ""
	var glyph := &"dagger"
	var side := &""
	var people: Array[Dictionary] = []
	match e.event_type:
		HistoryEvent.EventType.SUCCESSION:
			var org := GameState.get_organization(e.subject_org_id)
			label = Grudges.kind_label("succession" if org != null
				and org.kind == Organization.OrgKind.HOUSE else "seat")
			glyph = &"crown"
			var loser := StringName(p.get("loser_id", ""))
			var inside := org != null and org.kind == Organization.OrgKind.HOUSE
			var won := StringName(p.get("house", org.org_id if inside else _now_of(e.subject_person_id)))
			var lost := StringName(p.get("loser_house", won if inside else _now_of(loser)))
			var theirs := _side_of(loser, lost, a, b)
			var of := theirs
			if won == lost:
				# Two of one house: the loser's line is the one that left it, later on.
				theirs = b.org_id if won == a.org_id else a.org_id
				of = won
			side = a.org_id if theirs == b.org_id else b.org_id
			people = [{"person": e.subject_person_id, "house": side}, {"person": loser, "house": theirs, "of": of}]
		HistoryEvent.EventType.SCHISM:
			label = _LABELS.get(String(p.get("schism_kind", "")), "分家")
			glyph = &"split"
			people = [{"person": e.subject_person_id, "house": e.subject_org_id}]
		HistoryEvent.EventType.DEATH:
			label = "暗殺"
			var dead := _house_of_the_dead(e)
			side = StringName(p.get("accused_house_id", ""))
			people = [{"person": e.subject_person_id, "house": dead}]
		HistoryEvent.EventType.OFFICE:
			glyph = &"seal"
			if String(p.get("action", "")) == "vacate":
				label = Grudges.kind_label("displaced")
				side = StringName(p.get("successor_house", ""))
				people = [{"person": e.subject_person_id, "house": StringName(p.get("house", ""))}]
			else:
				label = Grudges.kind_label("heirs")
		HistoryEvent.EventType.POWER_TRANSFER:
			glyph = &"banner"
			if bool(p.get("stripped", false)):
				label = Grudges.kind_label("stripped")
				side = b.org_id if e.subject_org_id == a.org_id else a.org_id
			else:
				label = _LABELS.get(String(p.get("reason", "")), Grudges.kind_label("estate"))
				side = e.subject_org_id
			people = [{"person": e.subject_person_id, "house": e.subject_org_id}]
		HistoryEvent.EventType.CONFLICT_DECLARED:
			label = "開戦"
			glyph = &"swords"
		HistoryEvent.EventType.CONFLICT_RESOLVED:
			label = CivilWar.outcome_label(String(p.get("outcome", "")))
			glyph = &"swords"
		HistoryEvent.EventType.INCIDENT:
			label = Incidents.label_of(StringName(p.get("incident_kind", "")))
			glyph = &"flame"
		HistoryEvent.EventType.INTRIGUE:
			var outcome := String(p.get("outcome", ""))
			label = "政争　" + Intrigue.outcome_label(outcome)
			var first := StringName(p.get("instigator", ""))
			var other := StringName(p.get("target", ""))
			side = first if outcome == "won" else (other if outcome == "backfired" else &"")
			people = [{"person": StringName(p.get("instigator_person", "")), "house": first},
				{"person": StringName(p.get("target_person", "")), "house": other}]
	var known: Array[Dictionary] = []
	for one in people:
		if GameState.get_person(one["person"]) != null:
			known.append(one)
	return {"event": e, "tick": e.tick, "label": label, "name": EventNames.of_event(e),
		"text": e.description, "glyph": glyph, "people": known, "side": side}


## Which of the two somebody stood for: the house the record says, or failing
## that the one they have come to belong to.
static func _side_of(person_id: StringName, then: StringName, a: Organization,
		b: Organization) -> StringName:
	for id: StringName in [then, _now_of(person_id)]:
		if id == a.org_id or id == b.org_id:
			return id
	return b.org_id


static func _now_of(person_id: StringName) -> StringName:
	var person := GameState.get_person(person_id)
	return person.house_org_id if person != null else &""


## 「144年にわたり、6つの出来事が両家を隔てた。政争は3度、テラ家の1勝・バド家の2勝。
## その間にテラ家は5人、バド家は4人の当主が立った。」
static func _summary(a: Organization, b: Organization, beats: Array[Dictionary]) -> String:
	var times := beats.size()
	var won := {a.org_id: 0, b.org_id: 0}
	var quarrels := 0
	for beat in beats:
		var e: HistoryEvent = beat["event"]
		if e.event_type == HistoryEvent.EventType.INTRIGUE:
			quarrels += 1
			if won.has(beat["side"]):
				won[beat["side"]] += 1
	if beats.is_empty():
		return ""
	var from := int(beats[0]["tick"])
	var to := int(beats[-1]["tick"])
	var years := ChronicleText.year_of(to) - ChronicleText.year_of(from)
	var parts: Array[String] = []
	if times >= 2 and years >= 1:
		parts.append("%d年にわたり、%d%s出来事が両家を隔てた。" % [years, times,
			"つの" if times < 10 else "の"])
	if quarrels > 0:
		var drawn: int = quarrels - int(won[a.org_id]) - int(won[b.org_id])
		var score: Array[String] = []
		for house: Organization in [a, b]:
			if int(won[house.org_id]) > 0:
				score.append("%sの%d勝" % [house.short_name(), won[house.org_id]])
		if drawn > 0:
			score.append("痛み分け%d" % drawn)
		parts.append("政争は%d度、%s。" % [quarrels, "・".join(score)])
	if years >= 40:
		var heads_a := _heads(a, from, to)
		var heads_b := _heads(b, from, to)
		if heads_a >= 2 and heads_b >= 2:
			parts.append("その間に%sは%d人、%sは%d人の当主が立った。" % [a.short_name(), heads_a,
				b.short_name(), heads_b])
	return "".join(parts)


static func _heads(house: Organization, from: int, to: int) -> int:
	var seen := {}
	for entry: Dictionary in GameState.leader_roll(house.org_id):
		var t: RoleTenure = entry["tenure"]
		if t.start_tick <= to and (t.end_tick < 0 or t.end_tick >= from):
			seen[(entry["person"] as NotableIndividual).person_id] = true
	return seen.size()


## How it stands today, for one that is not over.
static func _state(a: Organization, b: Organization) -> String:
	var lines: Array[String] = []
	var state := Intrigue.involving(a.org_id)
	if not state.is_empty() and (StringName(state["target"]) == b.org_id
			or StringName(state["instigator"]) == b.org_id):
		var mover := a if StringName(state["instigator"]) == a.org_id else b
		lines.append("いま、%sが%sを狙って動いている。" % [mover.short_name(),
			(b if mover == a else a).short_name()])
	var war := _war_between(a.org_id, b.org_id)
	if war != null:
		var name := EventNames.of_id(war.war_id)
		lines.append("いま、両家は%sの敵と味方に分かれている。" % (name if name != "" else "戦"))
	var ways: Array = [[a, b], [b, a]]
	if Grudges.toward(b.org_id, a.org_id) > Grudges.toward(a.org_id, b.org_id):
		ways.reverse()
	for way: Array in ways:
		var holder: Organization = way[0]
		var target: Organization = way[1]
		var strength := Grudges.toward(holder.org_id, target.org_id)
		if strength <= 0.0:
			continue
		var g := Grudges.between(holder.org_id, target.org_id)
		var generations := int(g.get("generations", 0))
		lines.append("%sは%sに%sを抱いている%s。" % [holder.short_name(), target.short_name(),
			Grudges.depth_label(strength),
			"（当主%d代に受け継がれて）" % generations if generations > 0 else ""])
	return "\n".join(lines)


## The war under way that two houses began on opposite sides of, if there is one.
static func _war_between(a: StringName, b: StringName) -> WarState:
	for war in CivilWar.wars():
		var houses := _houses_of(war)
		if a != b and houses.has(a) and houses.has(b):
			return war
	return null


## The house behind each side of a war as it was declared.
static func _houses_of(war: WarState) -> Array[StringName]:
	var out: Array[StringName] = []
	var opening := HistoryLog.find_event(war.war_id)
	if opening != null and opening.payload.get("war") is Dictionary:
		for side: String in ["house_a", "house_b"]:
			var id := StringName(opening.payload["war"].get(side, ""))
			if _is_house(id):
				out.append(id)
	return out


## How it ended: with one of them, with both, or because nobody minded any more.
static func _ending(a: Organization, b: Organization, beats: Array[Dictionary]) -> String:
	if beats.is_empty():
		return ""
	if not a.is_active() or not b.is_active():
		var first := a
		var second := b
		if a.is_active() or (not b.is_active() and b.dissolved_tick < a.dissolved_tick):
			first = b
			second = a
		if second.is_active():
			return "%s、%sが絶え、恨みは相手を失った。" % [ChronicleText.year(first.dissolved_tick),
				first.short_name()]
		if ChronicleText.year_of(first.dissolved_tick) == ChronicleText.year_of(second.dissolved_tick):
			return "%s、%sと%sはともに絶え、因縁もそこで尽きた。" % [
				ChronicleText.year(first.dissolved_tick), first.short_name(), second.short_name()]
		return "%sに%sが、%sに%sが絶えた。覚えている者は、もう誰もいない。" % [
			ChronicleText.year(first.dissolved_tick), first.short_name(),
			ChronicleText.year(second.dissolved_tick), second.short_name()]
	if heat(a.org_id, b.org_id) > 0.0:
		return ""
	if not Intrigue.involving(a.org_id).is_empty() \
			and Intrigue.involving(a.org_id) == Intrigue.involving(b.org_id):
		return ""
	if _war_between(a.org_id, b.org_id) != null:
		return ""
	var quiet := ChronicleText.year_of(SimClock.current_tick) - ChronicleText.year_of(int(beats[-1]["tick"]))
	if quiet < 1:
		return "恨みはもう残っていない。"
	return "それから%d年、恨みは薄れ、両家のあいだはいま穏やかである。" % quiet
