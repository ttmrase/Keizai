class_name LifeIndex
extends RefCounted

## Who and what every event was about, so that a life or a family's history can
## be read off the record without going through all of it.
##
## Read-only, and made only when somebody asks: it reads on from where it left
## off, so nothing is spent while no sheet is open and a season adds a handful of
## events to it. The chronicle being replaced or cut — a load, another world, old
## years folded into summaries — starts it over.

static var _world: WorldState = null
static var _log: Array[HistoryEvent] = []
static var _read := 0
## How far the record has been counted before it is read, and how many permanent
## events were in it: all of them, in any save but the oldest.
static var _counted := 0
static var _critical := 0
static var _of_person: Dictionary = {}     # person id -> Array[HistoryEvent]
static var _of_house: Dictionary = {}      # org id -> Array[HistoryEvent]
## The last time a place was given another name.
static var _renamed: StringName = &""
## The last rise or fall in rank that was folded away into a summary.
static var _ranks_folded := -(1 << 60)


static func forget() -> void:
	_world = null
	_log = [] as Array[HistoryEvent]
	_read = 0
	_counted = 0
	_critical = 0
	_of_person = {}
	_of_house = {}
	_renamed = &""
	_ranks_folded = -(1 << 60)


## Everything the record says of somebody, oldest first.
static func events_of_person(id: StringName) -> Array[HistoryEvent]:
	_settle()
	var out: Array[HistoryEvent] = []
	out.assign(_of_person.get(id, []))
	return out


## Everything the record says of a family, or of any other body, oldest first.
static func events_of_house(id: StringName) -> Array[HistoryEvent]:
	_settle()
	var out: Array[HistoryEvent] = []
	out.assign(_of_house.get(id, []))
	return out


## How many there are: what a reading of somebody is kept against.
static func count_of_person(id: StringName) -> int:
	_settle()
	return (_of_person.get(id, []) as Array).size()


## Something that is different once a place has been renamed: what words with a
## place in them are kept against, since the renaming is nobody's own event.
static func last_renaming() -> StringName:
	_settle()
	return _renamed


## Whether a family founded then may have changed rank in years that have since
## been folded away.
static func ranks_folded_since(tick: int) -> bool:
	_settle()
	return _ranks_folded >= tick


## Reads on from where it was left; false if `until` (Time.get_ticks_usec) came
## before the end of the record.
static func read_on(until: int) -> bool:
	_settle(until)
	return _read >= HistoryLog.buffer.size()


static func _settle(until := -1) -> void:
	var buffer := HistoryLog.buffer
	if _world != GameState.world or not is_same(_log, buffer) or buffer.size() < _read:
		forget()
		_world = GameState.world
		_log = buffer
	while _counted < buffer.size() and _read == 0:
		if buffer[_counted].is_lineage_critical:
			_critical += 1
		_counted += 1
		if until >= 0 and _counted % 64 == 0 and Time.get_ticks_usec() >= until:
			return
	if _read == 0 and _critical < HistoryLog.backbone.size():
		_read_the_backbone_alone()
	while _read < buffer.size():
		_take_in(buffer[_read])
		_read += 1
		if until >= 0 and _read % 32 == 0 and Time.get_ticks_usec() >= until:
			return


## A save from before the chronicle kept every permanent event has some of them
## in the backbone only.
static func _read_the_backbone_alone() -> void:
	var here := {}
	for e in _log:
		if e.is_lineage_critical:
			here[e.event_id] = true
	for e in HistoryLog.backbone:
		if not here.has(e.event_id):
			_take_in(e)


static func _take_in(e: HistoryEvent) -> void:
	if e.event_type == HistoryEvent.EventType.RENAMED and String(e.payload.get("kind", "")) == "settlement":
		_renamed = e.event_id
	elif e.event_type == HistoryEvent.EventType.EPOCH_SUMMARY \
			and String(e.payload.get("of_type", "")) == "IDEOLOGY_SHIFT":
		_ranks_folded = maxi(_ranks_folded, int(e.payload.get("last_tick", 0)))
	for id in people_in(e):
		if _of_person.has(id):
			(_of_person[id] as Array).append(e)
		else:
			_of_person[id] = [e]
	for id in bodies_in(e):
		if _of_house.has(id):
			(_of_house[id] as Array).append(e)
		else:
			_of_house[id] = [e]


## The payload keys that name a person, apart from the records an event founds
## somebody or something with.
const PERSON_KEYS := {"previous_leader_id": true, "loser_id": true, "instigator_person": true,
	"target_person": true, "winner_ruler_id": true, "claimant_leader_id": true,
	"victim_person_id": true, "last_person": true, "left_person": true, "person": true, "teacher": true,
	"avenged": true}
## And those that name a house or another body, alone or in a list.
const BODY_KEYS := {"house": true, "from_house_id": true, "to_house_id": true, "granted_by": true,
	"instigator": true, "target": true, "defector_house_id": true, "accused_house_id": true,
	"target_house_id": true, "claimant_org_id": true, "loser_org_id": true, "body_org_id": true,
	"army_org_id": true, "patron_house": true, "successor_house": true, "succeeded_by": true,
	"winner": true, "loser": true, "side_a": true, "side_b": true, "from_org_id": true,
	"polity": true, "attainted": true, "reduced": true, "rewarded": true, "pardoned": true,
	"houses": true, "lowered": true, "loser_house": true}


## Everybody an event is about, each once.
static func people_in(e: HistoryEvent) -> Array[StringName]:
	var out: Array[StringName] = []
	if e.subject_person_id != &"":
		out.append(e.subject_person_id)
	for id in e.related_person_ids:
		_add(out, id)
	# Two events in three, and nobody else is named in them.
	if e.event_type == HistoryEvent.EventType.BIRTH or e.event_type == HistoryEvent.EventType.DEATH:
		return out
	for key: String in e.payload:
		if PERSON_KEYS.has(key):
			_add(out, _as_id(e.payload[key]))
		elif key == "moved_person_ids":
			for id: Variant in e.payload[key]:
				_add(out, StringName(id))
		elif key == "falls":
			for fall: Dictionary in e.payload[key]:
				_add(out, StringName(fall.get("person", "")))
		elif key == "organization":
			# A founded body names its first head in its own record.
			_add(out, StringName((e.payload[key] as Dictionary).get("leader_person_id", "")))
	# A body's end is something that happened to whoever led it last, though they
	# may be long dead.
	if e.event_type == HistoryEvent.EventType.DISSOLVED:
		var last := last_head(e.subject_org_id)
		if last != null:
			_add(out, last.person_id)
	return out


## Whoever held a body's seat last.
static func last_head(org_id: StringName) -> NotableIndividual:
	var last: NotableIndividual = null
	var latest := -(1 << 60)
	for entry: Array in GameState.tenures_of(org_id):
		if (entry[1] as RoleTenure).start_tick >= latest:
			latest = (entry[1] as RoleTenure).start_tick
			last = entry[0]
	return last


## Every house, state and other body an event is about, each once.
static func bodies_in(e: HistoryEvent) -> Array[StringName]:
	var out: Array[StringName] = []
	if e.subject_org_id != &"":
		out.append(e.subject_org_id)
	_add(out, e.parent_org_id)
	if e.event_type == HistoryEvent.EventType.BIRTH:
		_add(out, StringName((e.payload.get("person", {}) as Dictionary).get("birth_house_org_id", "")))
		return out
	for key: String in e.payload:
		if key == "war":
			for side: String in ["side_a", "side_b", "house_a", "house_b"]:
				_add(out, StringName((e.payload[key] as Dictionary).get(side, "")))
		elif BODY_KEYS.has(key):
			var named: Variant = e.payload[key]
			if named is Array:
				for id: Variant in named:
					_add(out, _as_id(id))
			else:
				_add(out, _as_id(named))
	return out


static func _as_id(value: Variant) -> StringName:
	return StringName(value) if value is String or value is StringName else &""


static func _add(out: Array[StringName], id: StringName) -> void:
	if id != &"" and not out.has(id):
		out.append(id)
