class_name LandRecord
extends RefCounted

## 土地の物語 — what the record holds about one place: who has been lord of it,
## how each of them came by it, and what has happened there.
##
## Houses rise, split and die, and after a few centuries there are a hundred of
## them with names that run together. The places stay. So the longest story this
## world can tell is a place's, and this reads it out of the chronicle.
##
## This is the one account of who held a place: the region sheet, the chapters of
## the era book, the tombstones and the gazetteer all read it here.
##
## Land left by a family that died out goes to another by an entry of its own (an
## escheat). In a record written before that was so, it simply had another lord
## from then on, and no chronicler noted the day. Who it was can still be worked
## out, because nobody parts with land in silence: see `_work_out`. What cannot be
## is given as a change that left no record, never with a date made up for it.

## How a house came by a place.
const HOW_LABELS := {
	"founding": "開闢より",
	"revolt": "奪取",
	"inheritance": "血筋",
	"succession_of_service": "継承",
	"patronage": "恩賞",
	"estate": "戦後の加増",
	"escheat": "絶えた家の領を受ける",
	"unrecorded": "経緯の記録なし",
}

## The same with whom it was had from.
const _HOW_FROM := {
	"revolt": "%sから奪取",
	"inheritance": "%sの血筋を継ぐ",
	"succession_of_service": "絶えた%sの跡を継ぐ",
	"patronage": "%sに代わり、恩賞として賜る",
	"estate": "%sから、戦後の加増",
	"escheat": "絶えた%sの領を受ける",
}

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
## Lists of places that change hands: with one place in it, that is where it was.
const _HANDED_KEYS: Array[String] = ["settlement_ids", "lost_settlements"]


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
	for key in _HANDED_KEYS:
		if e.payload.get(key) is Array and (e.payload[key] as Array).size() == 1:
			var only := StringName(str((e.payload[key] as Array)[0]))
			if GameState.world.settlements.has(only):
				return only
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
	# Before this house had the place, its successions were another land's.
	var lords := lords_of(settlement_id)
	var since := int(lords.back()["tick"]) if not lords.is_empty() else -1
	for i in range(HistoryLog.buffer.size() - 1, -1, -1):
		var e: HistoryEvent = HistoryLog.buffer[i]
		if _OF_PEOPLE.has(e.event_type):
			continue
		var own := touches(e, settlement_id)
		if not own and not (lord != &"" and e.subject_org_id == lord and e.tick >= since
				and e.event_type == HistoryEvent.EventType.SUCCESSION):
			continue
		if e.description.is_empty():
			continue
		out.append(e)
		if out.size() >= limit:
			break
	return out


## What monsters did to a place when nobody stood up to them, newest first.
static func losses_of(settlement_id: StringName) -> Array[HistoryEvent]:
	var found: Dictionary[StringName, Array] = {}
	note_losses(found, 0, HistoryLog.buffer.size())
	var out: Array[HistoryEvent] = []
	out.assign(found.get(settlement_id, []))
	return out


## The same for every place at once, out of one stretch of the record, added to
## `found`: place -> the events. Stretches are read in order.
static func note_losses(found: Dictionary[StringName, Array], from: int, until: int) -> void:
	for i in range(from, mini(until, HistoryLog.buffer.size())):
		var e: HistoryEvent = HistoryLog.buffer[i]
		if e.event_type == HistoryEvent.EventType.DEED and String(e.payload.get("kind", "")) == "harm":
			(found.get_or_add(StringName(e.payload.get("settlement_id", "")), []) as Array).push_front(e)


## The beast nobody has killed yet, while there are monsters enough about for it
## to be anything but a story.
static func beast_abroad(s: SettlementState) -> Dictionary:
	var beast := Deeds.beast_at(s, SimClock.current_tick)
	return beast if not beast.is_empty() and Deeds.are_monsters_about(s, SimClock.current_tick) else {}


# ============================================================ who held a place

## The record is read once and then added to, place by place.
static var _world: WorldState = null
static var _seen := 0
static var _last: StringName = &""
## place -> what is known of its lords, in order, as `lords_of` gives them but for
## the count of heads; `at` is where in the record each came to it, -1 when that
## had to be worked out.
static var _held: Dictionary[StringName, Array] = {}
## place -> the reckoning at which it was to be given away, its lords having ended.
static var _vacant: Dictionary[StringName, int] = {}
## house -> every time it was raised: [at, tick, reason, event, the house whose
## whole holding came with it without being listed].
static var _raised: Dictionary[StringName, Array] = {}
## house -> every time it changed heads: [at, tick].
static var _heads: Dictionary[StringName, Array] = {}
## place -> [what it was told against, the lords].
static var _told: Dictionary[StringName, Array] = {}


static func _start_over() -> void:
	_world = GameState.world
	_seen = 0
	_last = &""
	_held = {}
	_vacant = {}
	_raised = {}
	_heads = {}
	_told = {}


## Reads the record on from where it was left; false if `until` (in ticks of
## Time.get_ticks_usec) came first.
static func read_on(until := -1) -> bool:
	var record := HistoryLog.backbone
	if _world != GameState.world or record.size() < _seen \
			or (_seen > 0 and record[_seen - 1].event_id != _last):
		_start_over()
	while _seen < record.size():
		var e := record[_seen]
		_read(e, _seen)
		_seen += 1
		_last = e.event_id
		if until >= 0 and _seen % 32 == 0 and Time.get_ticks_usec() >= until:
			return false
	return true


## Every house to have held a place, in order. Each is
##   house   StringName  who; empty for a time without a lord
##   how     String      a key of HOW_LABELS
##   from    StringName  whom they had it from, when that is known
##   tick    int         when; -1 when it cannot be told
##   until   int         when it passed to the next; -1 when unknown, or still theirs
##   event   StringName  the entry it is told in, if any
##   heads   int         how many heads of the house held it, the first included
## One whose `until` is its `tick` came and went within a single season.
static func lords_of(settlement_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var s: SettlementState = GameState.world.settlements.get(settlement_id)
	if s == null:
		return out
	read_on()
	var stand := [_seen, s.ruling_house_id]
	if not _told.has(settlement_id) or _told[settlement_id][0] != stand:
		_told[settlement_id] = [stand, _tell(settlement_id, s.ruling_house_id)]
	for lord: Dictionary in _told[settlement_id][1]:
		out.append(lord.duplicate())
	return out


## How a house came by a place, with whom it had it from: 「ロド家から奪取」.
static func how_said(lord: Dictionary) -> String:
	var how: String = HOW_LABELS[lord["how"]]
	var from := GameState.get_organization(lord["from"])
	if lord["house"] == &"":
		return "治める家なし" if from == null else "%sが絶え、治める家なし" % from.short_name()
	return _HOW_FROM[lord["how"]] % from.short_name() if from != null and _HOW_FROM.has(lord["how"]) else how


## How long a house has had a place and how it came by it, for its own sheet:
## 「360年から・ロド家から奪取」; of one that ended, who had it next as well.
static func held_since(settlement_id: StringName, house_id: StringName) -> String:
	var lords := lords_of(settlement_id)
	for i in range(lords.size() - 1, -1, -1):
		var lord := lords[i]
		if lord["house"] != house_id:
			continue
		var said: Array[String] = [how_said(lord)]
		if int(lord["tick"]) > 0:
			said.push_front("%sから" % ChronicleText.year(int(lord["tick"])))
		var next := GameState.get_organization(heir_to(settlement_id, house_id))
		if next != null:
			said.append("のち%s" % next.short_name())
		return "・".join(said)
	return ""


## The house that had a place after one that held it to its own end; &"" while
## nobody has. One that got it and lost it again in the same season does not count.
static func heir_to(settlement_id: StringName, house_id: StringName) -> StringName:
	var lords := lords_of(settlement_id)
	for i in range(lords.size() - 1, -1, -1):
		if lords[i]["house"] != house_id:
			continue
		for next: Dictionary in lords.slice(i + 1):
			if next["house"] != &"" and (int(next["tick"]) < 0 or next["until"] != next["tick"]):
				return next["house"]
		return &""
	return &""


## What has been read, with whoever has the place now at the end of it.
static func _tell(id: StringName, now: StringName) -> Array:
	var lords: Array = (_held.get(id, []) as Array).duplicate(true)
	if _holder(lords) != now:
		_work_out(lords, int(_vacant.get(id, -1)), now, _seen)
	for i in lords.size():
		lords[i]["heads"] = _count_heads(lords[i], lords[i + 1] if i + 1 < lords.size() else {})
	return lords


static func _count_heads(lord: Dictionary, next: Dictionary) -> int:
	if int(lord["tick"]) < 0 or lord["house"] == &"":
		return 0
	var count := 1
	for change: Array in _heads.get(lord["house"], []):
		var after: bool = change[0] > lord["at"] if int(lord["at"]) >= 0 else change[1] > lord["tick"]
		var before: bool = next.is_empty() or int(lord["until"]) < 0 \
			or (change[0] < next["at"] if int(next["at"]) >= 0 else change[1] <= lord["until"])
		count += int(after and before)
	return count


static func _holder(lords: Array) -> StringName:
	return lords.back()["house"] if not lords.is_empty() else &""


static func _read(e: HistoryEvent, at: int) -> void:
	match e.event_type:
		HistoryEvent.EventType.FOUNDING:
			if e.tick > 0 or not e.payload.has("organization"):
				return
			for id: Variant in (e.payload["organization"] as Dictionary).get("held_settlement_ids", []):
				_give(StringName(str(id)), e.subject_org_id, "founding", &"", e, at)
		HistoryEvent.EventType.SUCCESSION:
			if e.subject_org_id != &"":
				(_heads.get_or_add(e.subject_org_id, []) as Array).append([at, e.tick])
		HistoryEvent.EventType.DISSOLVED:
			_note_end(GameState.get_organization(e.subject_org_id), e, at)
		HistoryEvent.EventType.POWER_TRANSFER:
			_note_transfer(e, at)


## A house that ended still has with it the list of what it held. That tells what
## no entry may have said, and leaves each of those places to be given away.
static func _note_end(house: Organization, e: HistoryEvent, at: int) -> void:
	if house == null or house.kind != Organization.OrgKind.HOUSE:
		return
	for id in house.held_settlement_ids:
		_had(id, house.org_id, at)
	for id: StringName in _held:
		if _holder(_held[id]) == house.org_id:
			# Land is given away at the reckoning, the very one that finds the family
			# gone or the next to come.
			_vacant[id] = ceili(float(e.tick) / SimConfig.POWER_RECALC_EPOCH_TICKS) * SimConfig.POWER_RECALC_EPOCH_TICKS


static func _note_transfer(e: HistoryEvent, at: int) -> void:
	var p := e.payload
	var from := StringName(p.get("from_house_id", ""))
	if bool(p.get("estate", false)) or bool(p.get("escheat", false)):
		for id: Variant in p.get("settlement_ids", []):
			_had(StringName(str(id)), from, at)
			_give(StringName(str(id)), e.subject_org_id, "estate" if bool(p.get("estate", false)) else "escheat", from, e, at)
		return
	if not bool(p.get("house_rising", false)):
		return
	var how := String(p.get("reason", ""))
	if not HOW_LABELS.has(how):
		how = "unrecorded"
	var seized := StringName(p.get("seized_settlement", ""))
	if seized != &"":
		_had(seized, from, at)
		_give(seized, e.subject_org_id, how, from if from != &"" else _holder(_held.get(seized, [])), e, at)
	# A house put down into another's service leaves it everything it held. Which
	# places those were is not always written: then whatever it is known to have had,
	# and anything that turns out later to have been among it.
	var unlisted := &""
	if from != &"" and bool(p.get("demote_source", false)):
		if p.has("lost_settlements"):
			for id: Variant in p["lost_settlements"]:
				if StringName(str(id)) != seized:
					_had(StringName(str(id)), from, at)
					_give(StringName(str(id)), e.subject_org_id, how, from, e, at)
		else:
			unlisted = from
			for id: StringName in _held:
				if _holder(_held[id]) == from:
					_give(id, e.subject_org_id, how, from, e, at)
	(_raised.get_or_add(e.subject_org_id, []) as Array).append([at, e.tick, how, e.event_id, unlisted])


## A house is known to have had a place just before this point in the record.
static func _had(id: StringName, house: StringName, at: int) -> void:
	if house == &"":
		return
	var lords: Array = _held.get_or_add(id, [])
	if _holder(lords) != house:
		_work_out(lords, int(_vacant.get(id, -1)), house, at)
		_vacant.erase(id)


static func _give(id: StringName, house: StringName, how: String, from: StringName,
		e: HistoryEvent, at: int) -> void:
	_add(_held.get_or_add(id, []), house, how, from, e.tick, e.event_id, at)
	_vacant.erase(id)


static func _add(lords: Array, house: StringName, how: String, from: StringName, tick: int,
		event: StringName, at: int) -> void:
	if not lords.is_empty():
		var before := GameState.get_organization(lords.back()["house"])
		# With no date for the change, the one before is known to have ended only if
		# the house itself did.
		lords.back()["until"] = tick if tick >= 0 else (before.dissolved_tick if before != null else -1)
	lords.append({"house": house, "how": how, "from": from, "tick": tick, "until": -1,
		"event": event, "at": at, "heads": 0})


## Fills in how a place came from the last lord on record to the one it is known
## to have had just before `at`.
##
## The family that ended left it at a reckoning (`vacant`), and it was given to a
## noble house that same day. If the one known to have had it later was noble by
## then, it was that one: while it holds land a house is neither raised nor put
## down. If it was raised only afterwards, the land came to it with everything held
## by the house it was raised over — and so back, to whoever was noble on that day.
static func _work_out(lords: Array, vacant: int, had: StringName, at: int) -> void:
	var last := _holder(lords)
	if vacant < 0 or last == &"" and not lords.is_empty():
		_add(lords, had, "unrecorded", &"", -1, &"", -1)
		return
	var steps: Array = []
	var who := had
	while who != &"":
		var raised := _raising_of(who, at, vacant)
		if raised.is_empty():
			break
		steps.push_front([who, raised])
		who = raised[4]
		at = raised[0]
	if who != &"" or had == &"":
		_add(lords, who, "escheat", last, vacant, &"", -1)
	for step: Array in steps:
		var raised: Array = step[1]
		if raised[4] == &"":
			_add(lords, step[0], "unrecorded", &"", -1, &"", -1)
		else:
			_add(lords, step[0], raised[2], raised[4], raised[1], raised[3], raised[0])


## The last time a house was raised before `at`, if that was after the land of the
## dead had been given away at the reckoning of `vacant`; [] if it was not. On the
## day itself servants rise first, then land is given, then the state is overturned.
static func _raising_of(house: StringName, at: int, vacant: int) -> Array:
	var times: Array = _raised.get(house, [])
	for i in range(times.size() - 1, -1, -1):
		var one: Array = times[i]
		if one[0] < at:
			return one if one[1] > vacant or (one[1] == vacant and one[2] == "patronage") else []
	return []
