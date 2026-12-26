class_name CauseThread
extends RefCounted

## 「ここに至るまで」 — the earlier events a turning point came out of.
##
## Every event names the one it came from (origin_event_id), but for most that is
## only the founding of whatever it happened to: true, and no explanation. The
## rest is in the record too, said in other ways — a quarrel's stages share an
## id, a war's battles name the war, a succession names whoever sat there
## before, somebody remembered by history has the deeds they are remembered for
## listed. This follows all of those back, and tells what it finds oldest first,
## with a word on what each was to the event it led to.
##
## Read-only. Nothing is guessed: a link is here because the record holds it.

## Longer than this and it is a chronicle again.
const LONGEST := 8
## How far back a cause's own causes are followed.
const DEEPEST := 3
## Battles are many; the last of them are the ones that decided it.
const BATTLES := 2


## What led to an event: [{event, why}, ...], oldest first, without the event
## itself. Empty if the record holds nothing before it.
static func of(e: HistoryEvent) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var seen := {e.event_id: true}
	var next: Array[HistoryEvent] = [e]
	for depth in DEEPEST:
		var layer: Array[HistoryEvent] = []
		for effect in next:
			for link in causes(effect):
				var cause: HistoryEvent = link["event"]
				if seen.has(cause.event_id) or not _earlier(cause, e) or cause.description.is_empty():
					continue
				seen[cause.event_id] = true
				found.append(link)
				# The beginnings of things have nothing before them worth telling.
				if cause.event_type != HistoryEvent.EventType.FOUNDING and not link.get("last", false):
					layer.append(cause)
				if found.size() >= LONGEST:
					break
			if found.size() >= LONGEST:
				break
		next = layer
		if found.size() >= LONGEST or next.is_empty():
			break
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _earlier(a["event"], b["event"]))
	return found


static func has_any(e: HistoryEvent) -> bool:
	for link in causes(e):
		if _earlier(link["event"], e) and not (link["event"] as HistoryEvent).description.is_empty():
			return true
	return false


## The events one event came straight out of, the nearest reason first.
static func causes(e: HistoryEvent) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var p := e.payload
	match e.event_type:
		HistoryEvent.EventType.SUCCESSION:
			_before_a_succession(out, e)
		HistoryEvent.EventType.DEATH:
			_add(out, _accession(e.subject_person_id, e.subject_org_id, e.tick), "その座に就く", true)
			_affair(out, String(p.get("war_id", "")), e, "この戦")
			return out    # its origin is a birth, or the founding of a house
		HistoryEvent.EventType.INTRIGUE:
			_affair(out, String(p.get("id", "")), e, "この政争の始まり")
			if String(p.get("action", "")) == "begin":
				var grudge := HistoryLog.find_event(e.origin_event_id)
				var family := GameState.get_organization(e.subject_org_id)
				if grudge != null and (family == null or family.origin_event_id != grudge.event_id):
					_add(out, grudge, "遺恨のもと")
			return out
		HistoryEvent.EventType.CONFLICT_DECLARED:
			_before_a_war(out, e)
		HistoryEvent.EventType.CONFLICT_RESOLVED:
			_affair(out, String(p.get("war_id", "")), e, "この戦の始まり")
			if not out.is_empty():
				return out
		HistoryEvent.EventType.SCHISM:
			_before_a_split(out, e)
		HistoryEvent.EventType.POWER_TRANSFER:
			_affair(out, String(p.get("war_id", "")), e, "この戦")
			_affair(out, String(p.get("intrigue", "")), e, "この政争")
			if bool(p.get("regime_change", false)):
				_the_challenger(out, e)
				_the_last_reign(out, e.subject_org_id, e)
				_calamity(out, e)
		HistoryEvent.EventType.OFFICE:
			_affair(out, str(p.get("intrigue", "")), e, "この政争")
			if String(p.get("action", "")) == "hereditary":
				# The line of holders that made the seat the family's own.
				var held := (Timeline.facts()["affairs"].get(Timeline.seat_key(p), []) as Array).filter(
					func(a: HistoryEvent) -> bool:
						return a.payload.get("house", "") == p.get("house", "?") and (_earlier(a, e)))
				for appointed: HistoryEvent in held.slice(-3):
					_add(out, appointed, "この家から就く", true)
		HistoryEvent.EventType.INCIDENT:
			_before_a_rupture(out, e)
		HistoryEvent.EventType.DISSOLVED:
			_before_an_end(out, e)
		HistoryEvent.EventType.GREATNESS:
			for id: Variant in p.get("basis", []):
				_add(out, HistoryLog.find_event(StringName(str(id))), "成したこと")
			var person := GameState.get_person(e.subject_person_id)
			if person != null:
				if out.is_empty() and not person.role_history.is_empty():
					_add(out, HistoryLog.find_event(person.role_history[0].start_event_id), "表舞台に立つ", true)
				_add(out, HistoryLog.find_event(person.death_event_id), "その死", true)
		HistoryEvent.EventType.DOCTRINE:
			_before_a_thought(out, e)
			# The first of all thoughts has none before it, only its times.
			if not out.is_empty():
				return out
		HistoryEvent.EventType.DEED:
			var source := HistoryLog.find_event(e.origin_event_id)
			if source == null or source.event_type == HistoryEvent.EventType.BIRTH:
				_add(out, _accession(e.subject_person_id, e.subject_org_id, e.tick), "その座に就く", true)
				return out
		HistoryEvent.EventType.IDEOLOGY_SHIFT, HistoryEvent.EventType.MARRIAGE, HistoryEvent.EventType.BIRTH:
			return out
	_add(out, HistoryLog.find_event(e.origin_event_id), _origin_word(e), true)
	return out


## What the plain origin of an event was to it.
static func _origin_word(e: HistoryEvent) -> String:
	var origin := HistoryLog.find_event(e.origin_event_id)
	if origin == null:
		return ""
	match origin.event_type:
		HistoryEvent.EventType.FOUNDING, HistoryEvent.EventType.SCHISM:
			var org := GameState.get_organization(origin.subject_org_id)
			if org != null:
				match org.kind:
					Organization.OrgKind.HOUSE:
						return "%sの興り" % org.formal_name()
				return "%sの始まり" % org.formal_name()
			return "その始まり"
		HistoryEvent.EventType.DEATH:
			return "先代の死"
		HistoryEvent.EventType.DISSOLVED:
			var gone := GameState.get_organization(origin.subject_org_id)
			return "%sの断絶" % gone.formal_name() if gone != null else "先の領主の断絶"
		HistoryEvent.EventType.INTRIGUE:
			return "この政争"
		HistoryEvent.EventType.DISASTER_OCCURRED:
			return "この災い"
		HistoryEvent.EventType.DEED:
			return "この魔物"
	return "そのもと"


static func _add(out: Array[Dictionary], event: HistoryEvent, why: String, last := false) -> void:
	if event == null:
		return
	for link in out:
		if (link["event"] as HistoryEvent).event_id == event.event_id:
			return
	out.append({"event": event, "why": why, "last": last})


## Whether `a` is on the record before `b`.
static func _earlier(a: HistoryEvent, b: HistoryEvent) -> bool:
	return a.event_id != b.event_id and ChroniclePage._before(a, b)


## When somebody took the seat of a body, or — with no body given — the highest
## they held: a state's, or failing that the last they took.
static func _accession(person_id: StringName, org_id: StringName, by_tick: int) -> HistoryEvent:
	var person := GameState.get_person(person_id)
	if person == null:
		return null
	var found: RoleTenure = null
	var found_state := false
	for tenure in person.role_history:
		if tenure.start_tick > by_tick:
			continue
		var org := GameState.get_organization(tenure.org_id)
		var state := org != null and org.kind == Organization.OrgKind.POLITICAL_SYSTEM
		if org_id == tenure.org_id:
			found = tenure
			break
		if found == null or state or not found_state:
			found = tenure
			found_state = found_state or state
	return HistoryLog.find_event(found.start_event_id) if found != null else null


static func _before_a_succession(out: Array[Dictionary], e: HistoryEvent) -> void:
	var before := StringName(e.payload.get("previous_leader_id", ""))
	var previous := GameState.get_person(before)
	if previous == null:
		return
	# How the seat came to be empty: a death, a fall, a retirement.
	for tenure in previous.role_history:
		if tenure.org_id == e.subject_org_id and tenure.end_tick >= 0 and tenure.end_tick <= e.tick:
			var ended := HistoryLog.find_event(tenure.end_event_id)
			if ended != null and ended.event_type != HistoryEvent.EventType.DEATH:
				_add(out, ended, "先代が座を失う")
	_add(out, _accession(before, e.subject_org_id, e.tick), "先代が立つ", true)


## The stages of a quarrel or a war up to an event. Of the battles, only the last
## few, and first the ones that changed something.
static func _affair(out: Array[Dictionary], id: String, e: HistoryEvent, first_word: String) -> void:
	if id.is_empty():
		return
	var stages: Array = Timeline.facts()["affairs"].get(id, [])
	var battles: Array[HistoryEvent] = []
	for stage: HistoryEvent in stages:
		if not _earlier(stage, e):
			break
		var war := stage.event_type == HistoryEvent.EventType.CONFLICT_DECLARED
		if war or String(stage.payload.get("action", "")) == "begin":
			_add(out, stage, first_word)
		elif String(stage.payload.get("action", "")) == "scheme":
			_add(out, stage, "工作", true)
		elif stage.payload.has("defector_house_id"):
			_add(out, stage, "寝返り", true)
		elif stage.payload.has("battle"):
			battles.append(stage)
	var taking := battles.filter(func(b: HistoryEvent) -> bool: return bool(b.payload["battle"].get("taken", false)))
	for battle: HistoryEvent in (taking if not taking.is_empty() else battles).slice(-BATTLES):
		_add(out, battle, "合戦", true)


static func _before_a_war(out: Array[Dictionary], e: HistoryEvent) -> void:
	var war: Dictionary = e.payload.get("war", {})
	# The two are heard of under other names further back: a state refounded since
	# is still the one that fought the last war, or that walked out.
	var line_a := _line_of(StringName(war.get("side_a", "")))
	var line_b := _line_of(StringName(war.get("side_b", "")))
	var facts := Timeline.facts()
	if String(war.get("cause", "")) == "renewal":
		var order: Array = facts["war_order"]
		for i in range(order.size() - 1, -1, -1):
			var fought: Dictionary = facts["wars"][order[i]]
			if String(order[i]) != String(e.event_id) \
					and (line_a.has(fought["a"]) and line_b.has(fought["b"]) \
					or line_a.has(fought["b"]) and line_b.has(fought["a"])):
				for stage: HistoryEvent in facts["affairs"].get(order[i], []):
					if stage.event_type == HistoryEvent.EventType.CONFLICT_RESOLVED:
						_add(out, stage, "先の戦の結末")
				break
	# Where the two lines part, the one that was not simply the old state under a
	# new order is the one that broke away.
	for lines: Array in [[line_b, line_a], [line_a, line_b]]:
		var own: Array[StringName] = lines[0]
		var other: Array[StringName] = lines[1]
		for id in own:
			var state := GameState.get_organization(id)
			if state != null and not other.has(id) and other.has(state.parent_org_id):
				var parted := HistoryLog.find_event(facts["founded"].get(id, &""))
				if parted != null and String(parted.payload.get("schism_kind", "")) != "refounding":
					_add(out, parted, "国が分かれる")
	_the_last_reign(out, StringName(war.get("side_a", "")), e)


## A state and every one it came out of, the latest first.
static func _line_of(polity_id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	var state := GameState.get_organization(polity_id)
	while state != null and not out.has(state.org_id):
		out.append(state.org_id)
		state = GameState.get_organization(state.parent_org_id)
	return out


static func _before_a_split(out: Array[Dictionary], e: HistoryEvent) -> void:
	var born: Dictionary = e.payload.get("organization", {})
	var parent := StringName(born.get("parent_org_id", ""))
	match String(e.payload.get("schism_kind", "")):
		"refounding", "civil_war":
			for rupture: Array in Timeline.facts()["ruptures"]:
				var broke := HistoryLog.find_event(rupture[1])
				if int(rupture[0]) == e.tick and broke != null and broke.subject_org_id == parent:
					_add(out, broke, "その引き金")
			_the_challenger(out, e)
			_the_last_reign(out, parent, e)
	_calamity(out, e)


## Who brought a regime down: how the body they led began, and when they came to
## lead it.
static func _the_challenger(out: Array[Dictionary], e: HistoryEvent) -> void:
	var winner := GameState.get_organization(StringName(e.payload.get("claimant_org_id", "")))
	if winner == null:
		return
	_add(out, HistoryLog.find_event(Timeline.facts()["founded"].get(winner.org_id, &"")),
		"倒した側、%sの始まり" % winner.formal_name(), true)
	var leader := StringName(e.payload.get("claimant_leader_id", ""))
	var person := GameState.get_person(leader)
	if person != null:
		for tenure in person.role_history:
			if tenure.org_id == winner.org_id and tenure.start_tick <= e.tick:
				_add(out, HistoryLog.find_event(tenure.start_event_id), "率いた者が長となる", true)


## Whoever sat at the head of a state when something happened to it.
static func _the_last_reign(out: Array[Dictionary], polity_id: StringName, e: HistoryEvent) -> void:
	var last: RoleTenure = null
	for entry: Array in GameState.tenures_of(polity_id):
		var tenure: RoleTenure = entry[1]
		if tenure.start_tick < e.tick and (tenure.end_tick < 0 or tenure.end_tick >= e.tick) \
				and (last == null or tenure.start_tick > last.start_tick):
			last = tenure
	if last != null:
		_add(out, HistoryLog.find_event(last.start_event_id), "時の長が立つ", true)


## A calamity that lay on the world when it happened, or had only just lifted.
static func _calamity(out: Array[Dictionary], e: HistoryEvent) -> void:
	for entry: Array in Timeline.facts()["calamities"]:
		var def := ContentRegistry.get_disaster(entry[2])
		if def == null or def.is_benevolent:
			continue
		if int(entry[0]) < e.tick and int(entry[0]) + int(entry[1]) + SimConfig.TICKS_PER_YEAR >= e.tick:
			_add(out, HistoryLog.find_event(entry[3]), "世を覆っていた災い", true)


static func _before_a_rupture(out: Array[Dictionary], e: HistoryEvent) -> void:
	var p := e.payload
	if p.has("victim_person_id"):
		_add(out, _accession(StringName(p["victim_person_id"]), StringName(p.get("body_org_id", "")), e.tick),
			"狙われた者がその座に就く", true)
	elif p.has("army_org_id"):
		_add(out, HistoryLog.find_event(Timeline.facts()["founded"].get(StringName(p["army_org_id"]), &"")),
			"門を破った者たちの始まり", true)
		_the_last_reign(out, e.subject_org_id, e)
	elif p.has("faith_id"):
		_add(out, HistoryLog.find_event(Timeline.facts()["founded"].get(StringName(p["faith_id"]), &"")),
			"その信仰の始まり", true)
	else:
		_the_last_reign(out, e.subject_org_id, e)
	_calamity(out, e)


static func _before_an_end(out: Array[Dictionary], e: HistoryEvent) -> void:
	var org := GameState.get_organization(e.subject_org_id)
	if org == null:
		return
	if org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
		var heir := StringName(e.payload.get("succeeded_by", ""))
		_add(out, HistoryLog.find_event(Timeline.facts()["founded"].get(heir, &"")), "新しい国が興る")
		_affair(out, String(e.payload.get("war_id", "")), e, "この戦の始まり")
		return
	var last := GameState.get_person(StringName(e.payload.get("last_person", "")))
	if last != null:
		_add(out, HistoryLog.find_event(last.death_event_id), "最後の一人の死", true)
	if org.kind != Organization.OrgKind.HOUSE:
		return
	# When it was at its height, and when it came down from it.
	if bool(e.payload.get("once_ruled", false)):
		_add(out, _first_crown(org.org_id), "国の長を出す", true)
	# Up and down between the ranks many times over: the first time and the last.
	var spells := Timeline.noble_spells(org.org_id)
	for i in spells.size():
		if (i == 0 or i == spells.size() - 1) and int(spells[i]["start"]) > 0:
			_add(out, HistoryLog.find_event(spells[i]["event"]), "貴族の列に加わる" if i == 0
				else "ふたたび貴族の列へ", true)


## The first time a house gave a state its head.
static func _first_crown(house_id: StringName) -> HistoryEvent:
	var first: Dictionary = {}
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
		for reign in Timeline.reigns_of(polity.org_id):
			if reign["house"] == house_id and (first.is_empty() or int(reign["start"]) < int(first["start"])):
				first = reign
	return HistoryLog.find_event(first["event"]) if not first.is_empty() else null


static func _before_a_thought(out: Array[Dictionary], e: HistoryEvent) -> void:
	var d := Doctrines.get_doctrine(StringName(e.payload.get("doctrine_id", "")))
	if d == null:
		return
	if String(e.payload.get("action", "")) != "born":
		_add(out, HistoryLog.find_event(d.origin_event_id), "この思想が説かれる")
		if String(e.payload.get("action", "")) == "adopted":
			_the_last_reign(out, StringName(e.payload.get("polity", "")), e)
		return
	for entry: Array in [[d.parent_id, "もとになった思想"], [d.second_parent_id, "合わせられた思想"]]:
		var parent := Doctrines.get_doctrine(entry[0])
		if parent != null:
			_add(out, HistoryLog.find_event(parent.origin_event_id), entry[1])
	if d.model_ruler_id != &"":
		_add(out, _accession(d.model_ruler_id, d.model_polity_id, e.tick), "範とされた治世", true)
