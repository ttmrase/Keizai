extends Node

## 見守る者 — the few houses and people the reader has chosen to follow.
##
## It belongs to the reader, not to the world: it decides which news is brought
## to them and which marks are drawn, and nothing else. Nothing in the simulation
## knows it is here (tests/specs/test_god_power_boundary.gd holds the rules to
## that), so a watched family lives exactly the life it would have lived unwatched.
##
## It is saved beside the world and forgotten with it. A save from before it
## existed has nobody on it.

signal changed

## How many living subjects can be followed at once. Those who have ended stay on
## the list, greyed, until they are put away or their place is wanted.
const MAX := 5
## Farewells to the watched that can be read again, and those not yet read.
const KEPT_MAX := 60
const UNREAD_MAX := 60

## {id: StringName, since: int} in the order they were chosen.
var entries: Array[Dictionary] = []
## {event: StringName, id: StringName, since: int}: the end of somebody who was
## being watched. The world marks its own great dead; these only the reader does.
var kept: Array[Dictionary] = []
## Farewells that went by without being read, by the event they are about.
var unread: Array[StringName] = []


func _ready() -> void:
	EventBus.event_recorded.connect(_on_event)


## Whether somebody or something can be followed at all: the living, and houses
## that still stand.
func can_watch(id: StringName) -> bool:
	var person := GameState.get_person(id)
	if person != null:
		return person.is_alive()
	var org := GameState.get_organization(id)
	return org != null and org.kind == Organization.OrgKind.HOUSE and org.is_active()


## Begins to watch somebody. False if they cannot be, or there is no room.
func watch(id: StringName) -> bool:
	if is_watched(id):
		return true
	if not can_watch(id) or is_full():
		return false
	if entries.size() >= MAX:
		# Room is made by whoever ended longest ago.
		for entry in entries:
			if has_ended(entry["id"]):
				entries.erase(entry)
				break
	entries.append({"id": id, "since": SimClock.current_tick})
	changed.emit()
	return true


func unwatch(id: StringName) -> void:
	for entry in entries:
		if entry["id"] == id:
			entries.erase(entry)
			changed.emit()
			return


## The watch passes to somebody else in the same place.
func pass_on(from: StringName, to: StringName) -> bool:
	if not is_watched(from) or is_watched(to) or not can_watch(to):
		return false
	for entry in entries:
		if entry["id"] == from:
			entry["id"] = to
			entry["since"] = SimClock.current_tick
	changed.emit()
	return true


func is_watched(id: StringName) -> bool:
	return entries.any(func(entry: Dictionary) -> bool: return entry["id"] == id)


func has_ended(id: StringName) -> bool:
	return not can_watch(id)


## Whether five of the living are being followed already.
func is_full() -> bool:
	return living_count() >= MAX


## How many of them are still alive, or still standing.
func living_count() -> int:
	return entries.filter(func(entry: Dictionary) -> bool: return not has_ended(entry["id"])).size()


## The season somebody began to be watched; -1 if they are not.
func since(id: StringName) -> int:
	for entry in entries:
		if entry["id"] == id:
			return entry["since"]
	return -1


## The farewell kept for an event, or {}.
func kept_for(event_id: StringName) -> Dictionary:
	for entry in kept:
		if entry["event"] == event_id:
			return entry
	return {}


func leave_unread(event_id: StringName) -> void:
	if event_id == &"" or unread.has(event_id):
		return
	unread.append(event_id)
	if unread.size() > UNREAD_MAX:
		unread.pop_front()
	changed.emit()


func mark_read(event_id: StringName) -> void:
	if unread.has(event_id):
		unread.erase(event_id)
		changed.emit()


## The end of somebody watched is written down here rather than by whichever
## screen announces it, so that it is kept whatever is open.
func _on_event(e: HistoryEvent) -> void:
	if entries.is_empty():
		return
	var ended := &""
	if e.event_type == HistoryEvent.EventType.DEATH:
		ended = e.subject_person_id
	elif e.event_type == HistoryEvent.EventType.DISSOLVED:
		ended = e.subject_org_id
	if ended == &"" or not is_watched(ended):
		return
	kept.append({"event": e.event_id, "id": ended, "since": since(ended)})
	if kept.size() > KEPT_MAX:
		kept.pop_front()
	changed.emit()


## Another world is taking this one's place. Says nothing: the screens hear of
## the new world themselves, and until then there is nothing for them to look up.
func forget() -> void:
	entries = [] as Array[Dictionary]
	kept = [] as Array[Dictionary]
	unread = [] as Array[StringName]


func to_dict() -> Dictionary:
	return {
		"entries": entries.map(func(entry: Dictionary) -> Dictionary:
			return {"id": String(entry["id"]), "since": entry["since"]}),
		"kept": kept.map(func(entry: Dictionary) -> Dictionary:
			return {"event": String(entry["event"]), "id": String(entry["id"]), "since": entry["since"]}),
		"unread": unread.map(func(id: StringName) -> String: return String(id)),
	}


func from_dict(d: Dictionary) -> void:
	forget()
	for raw: Dictionary in _dictionaries(d.get("entries")):
		var id := StringName(raw.get("id", ""))
		if entries.size() < MAX and not is_watched(id) \
				and (GameState.get_person(id) != null or GameState.get_organization(id) != null):
			entries.append({"id": id, "since": int(raw.get("since", 0))})
	for raw: Dictionary in _dictionaries(d.get("kept")):
		kept.append({"event": StringName(raw.get("event", "")), "id": StringName(raw.get("id", "")),
			"since": int(raw.get("since", 0))})
	var waiting: Variant = d.get("unread")
	if waiting is Array:
		for id: Variant in waiting:
			unread.append(StringName(id))


static func _dictionaries(value: Variant) -> Array:
	return (value as Array).filter(func(entry: Variant) -> bool: return entry is Dictionary) \
		if value is Array else []
