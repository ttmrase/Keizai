class_name LandRecord
extends RefCounted

## 土地の物語 — what the record holds about one place: who has been lord of it,
## how each of them came by it, and what has happened there.
##
## Houses rise, split and die, and after a few centuries there are a hundred of
## them with names that run together. The places stay. So the longest story this
## world can tell is a place's, and this reads it out of the chronicle.
##
## It only says what was written down. When a family dies out and nobody who
## served it is left to take its land, the strongest house of the realm simply
## has it from then on, and no chronicler noted the day; such a change is given
## as one that left no record, never with a date or a reason made up for it.

## How a house came by a place.
const HOW_LABELS := {
	"founding": "開闢より",
	"revolt": "奪取",
	"inheritance": "血筋",
	"succession_of_service": "継承",
	"patronage": "恩賞",
	"estate": "戦後の加増",
	"unrecorded": "経緯の記録なし",
}

## The longest a place stands without a lord, in seasons: whoever is to have it
## is settled at the next reckoning or the one after.
const UNHELD_AT_MOST := 2 * SimConfig.POWER_RECALC_EPOCH_TICKS

## Kinds of entry that are never about a place.
const _OF_PEOPLE := {
	HistoryEvent.EventType.BIRTH: true, HistoryEvent.EventType.MARRIAGE: true,
	HistoryEvent.EventType.DEATH: true, HistoryEvent.EventType.DISSOLVED: true,
	HistoryEvent.EventType.OFFICE: true, HistoryEvent.EventType.INTRIGUE: true,
	HistoryEvent.EventType.GREATNESS: true, HistoryEvent.EventType.DOCTRINE: true,
	HistoryEvent.EventType.EPOCH_SUMMARY: true,
}

const _PLACE_KEYS: Array[String] = ["target_settlement_id", "seized_settlement", "settlement",
	"worst_settlement", "settlement_id"]
const _PLACES_KEYS: Array[String] = ["settlement_ids", "lost_settlements", "seceded_settlements"]


## The one place an event happened at, going by what was written with it, or
## nothing: a war is not anywhere, and neither is a drought over the whole world.
static func place_of(e: HistoryEvent) -> StringName:
	for key in _PLACE_KEYS:
		var id := StringName(e.payload.get(key, ""))
		if id != &"" and GameState.world.settlements.has(id):
			return id
	if e.payload.get("battle") is Dictionary:
		var field := StringName(e.payload["battle"].get("settlement_id", ""))
		if GameState.world.settlements.has(field):
			return field
	return &""


## Whether an event is part of this place's own history.
static func touches(e: HistoryEvent, settlement_id: StringName) -> bool:
	var id := String(settlement_id)
	for key in _PLACE_KEYS:
		if String(e.payload.get(key, "")) == id:
			return true
	for key in _PLACES_KEYS:
		if e.payload.get(key) is Array and (e.payload[key] as Array).has(id):
			return true
	if e.payload.get("battle") is Dictionary:
		return String(e.payload["battle"].get("settlement_id", "")) == id
	return e.event_type == HistoryEvent.EventType.RENAMED and String(e.payload.get("subject", "")) == id


## The last few things to have happened at a place, newest first: what befell
## the land itself, and its lord's house changing heads while it held it.
static func events_at(settlement_id: StringName, limit: int) -> Array[HistoryEvent]:
	var out: Array[HistoryEvent] = []
	var s: SettlementState = GameState.world.settlements.get(settlement_id)
	if s == null:
		return out
	var lord := s.ruling_house_id
	for i in range(HistoryLog.buffer.size() - 1, -1, -1):
		var e: HistoryEvent = HistoryLog.buffer[i]
		if _OF_PEOPLE.has(e.event_type):
			continue
		var own := touches(e, settlement_id)
		if not own and not (lord != &"" and e.subject_org_id == lord
				and e.event_type == HistoryEvent.EventType.SUCCESSION):
			continue
		if e.description.is_empty():
			continue
		out.append(e)
		if out.size() >= limit:
			break
		# Before this house had the place, its successions were another land's.
		if own and e.event_type == HistoryEvent.EventType.POWER_TRANSFER and e.subject_org_id == lord:
			lord = &""
	return out


## What monsters did to a place when nobody stood up to them, newest first.
static func losses_of(settlement_id: StringName) -> Array[HistoryEvent]:
	var out: Array[HistoryEvent] = []
	for i in range(HistoryLog.buffer.size() - 1, -1, -1):
		var e: HistoryEvent = HistoryLog.buffer[i]
		if e.event_type == HistoryEvent.EventType.DEED and String(e.payload.get("kind", "")) == "harm" \
				and String(e.payload.get("settlement_id", "")) == String(settlement_id):
			out.append(e)
	return out


## Every house known to have held a place, in order. Each is
##   house   StringName  who; empty for one the record does not name
##   how     String      a key of HOW_LABELS
##   from    StringName  whom they had it from, when that is written
##   tick    int         when; -1 when the record does not say
##   until   int         when it passed to the next; -1 when unknown, or still theirs
##   event   StringName  the entry it is told in, if any
##   heads   int         how many heads of the house held it, the first included
static func lords_of(settlement_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var s: SettlementState = GameState.world.settlements.get(settlement_id)
	if s == null:
		return out
	var id := String(settlement_id)
	for e in HistoryLog.backbone:
		# Six centuries are thousands of entries, and most are of other kinds.
		if e.event_type != HistoryEvent.EventType.SUCCESSION \
				and e.event_type != HistoryEvent.EventType.POWER_TRANSFER \
				and e.event_type != HistoryEvent.EventType.FOUNDING:
			continue
		var holder: StringName = out.back()["house"] if not out.is_empty() else &""
		match e.event_type:
			HistoryEvent.EventType.FOUNDING:
				if e.tick > 0 or not e.payload.has("organization"):
					continue
				var house: Dictionary = e.payload["organization"]
				if (house.get("held_settlement_ids", []) as Array).has(id):
					_add(out, e.subject_org_id, "founding", &"", e)
			HistoryEvent.EventType.SUCCESSION:
				if holder != &"" and e.subject_org_id == holder:
					out.back()["heads"] = int(out.back()["heads"]) + 1
			HistoryEvent.EventType.POWER_TRANSFER:
				var how := _taken(e, id, holder)
				if how.is_empty():
					continue
				var from := StringName(e.payload.get("from_house_id", ""))
				_bridge(out, from, e)
				_add(out, e.subject_org_id, how, from, e)
	# Whoever has it now, when nothing in the record gave it to them.
	if s.ruling_house_id != &"" and (out.is_empty() or out.back()["house"] != s.ruling_house_id):
		_add_unrecorded(out, s.ruling_house_id)
	return out


## Whether this entry gave the place to its subject, and how; empty if not.
static func _taken(e: HistoryEvent, id: String, holder: StringName) -> String:
	if bool(e.payload.get("estate", false)):
		return "estate" if (e.payload.get("settlement_ids", []) as Array).has(id) else ""
	if not bool(e.payload.get("house_rising", false)):
		return ""
	var reason := String(e.payload.get("reason", ""))
	if not HOW_LABELS.has(reason):
		reason = "unrecorded"
	if String(e.payload.get("seized_settlement", "")) == id:
		return reason
	# A house put down into another's service leaves it everything it held.
	if not bool(e.payload.get("demote_source", false)):
		return ""
	if e.payload.has("lost_settlements"):
		return reason if (e.payload["lost_settlements"] as Array).has(id) else ""
	return reason if holder != &"" and StringName(e.payload.get("from_house_id", "")) == holder else ""


## When the next entry has the place in other hands than the last one left it in,
## it changed hands in between without a word.
static func _bridge(out: Array[Dictionary], from: StringName, e: HistoryEvent) -> void:
	if out.is_empty():
		return
	var last: StringName = out.back()["house"]
	if from != &"":
		if last != from:
			_add_unrecorded(out, from)
		return
	# Land a dead family left behind: the entry gives its name only in words.
	var fallen := &""
	for other in GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false):
		if _just_ended(other, e.tick) and other.org_id != e.subject_org_id \
				and e.description.contains(other.formal_name()):
			fallen = other.org_id
	if fallen != &"":
		if fallen != last:
			_add_unrecorded(out, fallen)
		return
	# No name to go by, for it has been changed since. If the last house known to
	# have held the place was still standing, or had been gone for years, it was
	# some other family's end: land is not left lying for long.
	var house := GameState.get_organization(last)
	if house != null and not _just_ended(house, e.tick):
		_add_unrecorded(out, &"")


static func _just_ended(house: Organization, tick: int) -> bool:
	return house.dissolved_tick >= 0 and house.dissolved_tick <= tick \
		and tick - house.dissolved_tick <= UNHELD_AT_MOST


static func _add(out: Array[Dictionary], house: StringName, how: String, from: StringName,
		e: HistoryEvent) -> void:
	if not out.is_empty() and int(out.back()["until"]) < 0:
		out.back()["until"] = e.tick
	out.append({"house": house, "how": how, "from": from, "tick": e.tick, "until": -1,
		"event": e.event_id, "heads": 1})


static func _add_unrecorded(out: Array[Dictionary], house: StringName) -> void:
	if not out.is_empty():
		# The one before is known to have ended only if the house itself did.
		var before := GameState.get_organization(out.back()["house"])
		out.back()["until"] = before.dissolved_tick if before != null else -1
	out.append({"house": house, "how": "unrecorded", "from": &"", "tick": -1, "until": -1,
		"event": &"", "heads": 0})
