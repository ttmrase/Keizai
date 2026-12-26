class_name StateLand
extends RefCounted

## Which region answered to which state in any season, followed through the record.
##
## Whoever wants to know starts with nobody holding anything and walks `changes()` up to
## the season they ask of, handing each to `pass_on`.

static var _world: WorldState = null
static var _log: Array[HistoryEvent] = []
static var _read := 0
static var _turns: Array[HistoryEvent] = []


## The few entries of the record that ever moved a region from one state to another,
## picked out once and added to: a book asks this of every reign there was.
static func changes() -> Array[HistoryEvent]:
	read_on()
	return _turns


## Looks through what has been written since for them; false if `until`
## (Time.get_ticks_usec) came first.
static func read_on(until := -1) -> bool:
	var backbone := HistoryLog.backbone
	if _world != GameState.world or not is_same(_log, backbone) or backbone.size() < _read:
		_world = GameState.world
		_log = backbone
		_read = 0
		_turns = [] as Array[HistoryEvent]
	for i in range(_read, backbone.size()):
		var e := backbone[i]
		match e.event_type:
			HistoryEvent.EventType.FOUNDING, HistoryEvent.EventType.SCHISM:
				if String((e.payload.get("organization", {}) as Dictionary).get("kind", "")) == "POLITICAL_SYSTEM":
					_turns.append(e)
			HistoryEvent.EventType.POWER_TRANSFER:
				if e.payload.has("war_id") or String(e.payload.get("settlement_id", "")) != "":
					_turns.append(e)
			HistoryEvent.EventType.DISSOLVED:
				if String(e.payload.get("succeeded_by", "")) != "":
					_turns.append(e)
		_read = i + 1
		if until >= 0 and i % 64 == 63 and Time.get_ticks_usec() >= until:
			return false
	return true


## What an event did to which region answers to which state.
static func pass_on(owner: Dictionary[StringName, StringName], e: HistoryEvent) -> void:
	match e.event_type:
		HistoryEvent.EventType.FOUNDING, HistoryEvent.EventType.SCHISM:
			var born: Dictionary = e.payload.get("organization", {})
			if String(born.get("kind", "")) != "POLITICAL_SYSTEM":
				return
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
