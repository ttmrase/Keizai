class_name ProphecyTale
extends RefCounted

## 神託の余波: what became of a prophecy, told once it is settled — the year it was
## spoken, what the god turned and sent, what the world did meanwhile, and how it
## ended.
##
## The god's acts are kept with the prophecy while it runs. What the world did is
## looked up in the chronicle at the end and noted by the event's id together with
## its words: the chronicle folds small events away after a while, and a tale has
## to outlive that. Nothing here is recorded in the world's history — it is the
## god's own book.

## Of the world's doings, as many as make a story rather than a list.
const FOLLOWED_KEEP := 4
## How far back from the end the event that decided a matter is looked for: the
## standings are weighed once in this many seasons.
const DECIDED_WITHIN := SimConfig.POWER_RECALC_EPOCH_TICKS


const AS_FORETOLD := "告げたとおりになった。"
const NEVER_CAME := "刻限が来ても、告げたことは起きなかった。"


## Closes a settled prophecy's story: notes in it what followed and how it ended.
static func close(p: Dictionary, tick: int) -> void:
	var from := int(p["declared"])
	var decided := HistoryLog.find_event(StringName(p.get("by_event", "")))
	var fulfilled: bool = p["state"] == "fulfilled"
	var found: Array[Dictionary] = []
	for i in range(HistoryLog.buffer.size() - 1, -1, -1):
		var e := HistoryLog.buffer[i]
		if e.tick < from:
			break
		if e.tick > tick:
			continue
		if decided == null and tick - e.tick <= DECIDED_WITHIN and _decides(p, e):
			decided = e
		var weight := _bearing(p, e)
		if weight > 0:
			found.append({"weight": weight, "event": e, "order": i})
	if decided != null:
		p["by_event"] = String(decided.event_id)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["weight"] > b["weight"] if a["weight"] != b["weight"] else a["order"] > b["order"])
	var kept: Array[Dictionary] = []
	for entry in found:
		var e: HistoryEvent = entry["event"]
		if kept.size() >= FOLLOWED_KEEP:
			break
		if e != decided and not e.description.is_empty():
			kept.append(entry)
	kept.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["order"] < b["order"])
	p["tale"] = kept.map(func(entry: Dictionary) -> Dictionary:
		var e: HistoryEvent = entry["event"]
		return {"tick": e.tick, "event": String(e.event_id), "text": e.description})
	p["end"] = decided.description if decided != null and not decided.description.is_empty() \
		else _how_it_stood(p, tick, fulfilled)


## Whether this is the event a prophecy that is judged by the state of the world
## came true (or became impossible) by.
static func _decides(p: Dictionary, e: HistoryEvent) -> bool:
	var target := StringName(p["target"])
	if target == &"":
		return false
	var fulfilled: bool = p["state"] == "fulfilled"
	match String(p["kind"]):
		ProphecyBook.THRONE:
			if fulfilled:
				var org := GameState.get_organization(e.subject_org_id)
				var who := GameState.get_person(e.subject_person_id)
				return e.event_type == HistoryEvent.EventType.SUCCESSION and org != null \
					and org.kind == Organization.OrgKind.POLITICAL_SYSTEM \
					and who != null and who.house_org_id == target
		ProphecyBook.ASCENT:
			if fulfilled:
				return e.event_type == HistoryEvent.EventType.IDEOLOGY_SHIFT and e.subject_org_id == target
		ProphecyBook.HEIR:
			if fulfilled:
				var heirs: Array = e.payload.get("houses", e.payload.get("heirs", []))
				return e.event_type == HistoryEvent.EventType.OFFICE \
					and String(e.payload.get("action", "")) == "heirs" \
					and not heirs.is_empty() and String(heirs[0]) == String(target)
		ProphecyBook.HUNGER:
			return not fulfilled and e.event_type == HistoryEvent.EventType.DEATH \
				and e.subject_person_id == ProphecyBook.subject_of(p)
		ProphecyBook.LONGEVITY:
			if not fulfilled:
				return e.event_type == HistoryEvent.EventType.DEATH and e.subject_person_id == target
	return e.event_type == HistoryEvent.EventType.DISSOLVED and e.subject_org_id == target


## How much an event has to do with a prophecy: 3 for what befell whoever it
## names, 2 for the hinges of the age, 0 for everything else.
static func _bearing(p: Dictionary, e: HistoryEvent) -> int:
	if e.description.is_empty():
		return 0
	var target := ProphecyBook.subject_of(p)
	if target != &"":
		var about := e.subject_org_id == target or e.subject_person_id == target \
			or String(e.payload.get("house", "")) == String(target) \
			or String(e.payload.get("instigator", "")) == String(target) \
			or String(e.payload.get("target", "")) == String(target) \
			or String(e.payload.get("doctrine_id", "")) == String(target) \
			or _is_done_there(p, e)
		if about:
			match e.event_type:
				HistoryEvent.EventType.BIRTH, HistoryEvent.EventType.MARRIAGE:
					return 1 if String(p["kind"]) == ProphecyBook.EXTINCTION else 0
				HistoryEvent.EventType.DISASTER_OCCURRED, HistoryEvent.EventType.EPOCH_SUMMARY:
					return 0
				HistoryEvent.EventType.OFFICE:
					return 3 if String(e.payload.get("office", "")) == "regent" else 1
			return 3
	match e.event_type:
		HistoryEvent.EventType.INCIDENT, HistoryEvent.EventType.CONFLICT_DECLARED:
			return 2
		HistoryEvent.EventType.CONFLICT_RESOLVED:
			return 2 if e.payload.has("war_id") else 0
		HistoryEvent.EventType.POWER_TRANSFER:
			return 2 if bool(e.payload.get("regime_change", false)) else 0
		HistoryEvent.EventType.SCHISM:
			var kind := String(e.payload.get("schism_kind", ""))
			if kind in ["refounding", "civil_war", "revelation"]:
				return 2
			var org := GameState.get_organization(e.subject_org_id)
			return 1 if org != null and org.kind != Organization.OrgKind.HOUSE else 0
		HistoryEvent.EventType.SUCCESSION:
			var org := GameState.get_organization(e.subject_org_id)
			return 1 if org != null and org.kind == Organization.OrgKind.POLITICAL_SYSTEM else 0
	return 0


## Whether an event is a deed at the place a prophecy is about, of the sort it
## foretells: the hunter who fell before the one who did not.
static func _is_done_there(p: Dictionary, e: HistoryEvent) -> bool:
	var place := ProphecyBook.place_of(p)
	return place != null and e.event_type == HistoryEvent.EventType.DEED \
		and StringName(e.payload.get("settlement_id", "")) == place.id \
		and String(Deeds.SORT.get(String(e.payload.get("kind", "")), "")) == {ProphecyBook.HUNT: "beast",
			ProphecyBook.BUILD: "build", ProphecyBook.HUNGER: "hunger"}[String(p["kind"])]


## The end in words, where no single event was the end.
static func _how_it_stood(p: Dictionary, tick: int, fulfilled: bool) -> String:
	var name := String(p.get("target_name", ""))
	var stood := ProphecyBook.progress(p, tick)
	if fulfilled:
		match String(p["kind"]):
			ProphecyBook.HEGEMONY:
				return "%sは世で最も力ある組織となった。" % name
			ProphecyBook.THRONE:
				return "国の長の座は%sのものとなった。" % name
			ProphecyBook.EXTINCTION:
				return "%sの血は絶えた。" % name
			ProphecyBook.GROWTH:
				return "世の人口は%sに達した。" % ProphecyBook.population_words(GameState.world.global_population)
			ProphecyBook.DECLINE:
				return "世の人口は%sまで減った。" % ProphecyBook.population_words(GameState.world.global_population)
			ProphecyBook.LONGEVITY:
				return "%sは%d歳を迎えた。" % [name, int(p["param"])]
			ProphecyBook.ASCENT:
				return "%sは%sに列した。" % [name, HouseRank.TIER_NAMES[int(p["param"])]]
			ProphecyBook.HEIR:
				return "%sは跡目家の筆頭に立った。" % name
		return AS_FORETOLD
	if tick < int(p["deadline"]):
		if String(p["kind"]) == ProphecyBook.QUARREL:
			return "政争は告げたようには決着しなかった。"
		if String(p["kind"]) == ProphecyBook.HUNT:
			return "%sの噂はいつしか絶え、誰にも討たれなかった。" % name
		if String(p["kind"]) == ProphecyBook.HUNGER:
			var place := ProphecyBook.place_of(p)
			var lord := GameState.get_person(ProphecyBook.subject_of(p))
			if lord != null and DeedOdds.has_answered(lord):
				return "%sは、告げた飢えが来る前に、すでに答えを出していた。" % name
			return "%sは%sの領主ではなくなり、告げた未来は断たれた。" % [name,
				place.display_name if place != null else "その地"]
		return "%sは世から消え、告げた未来は断たれた。" % name if not name.is_empty() \
			else "告げた未来は断たれた。"
	var place := ProphecyBook.place_of(p)
	if place != null:
		match String(p["kind"]):
			ProphecyBook.HUNT:
				return "刻限が来た。%sは討たれず、まだその地を離れない。" % name
			ProphecyBook.BUILD:
				return "刻限が来た。%sに普請の槌音は響かなかった。" % name
			ProphecyBook.HUNGER:
				return "刻限が来た。%s" % ("%sは飢えていたが、%sは動かなかった。" % [place.display_name, name]
					if place.is_starving() else "%sに、告げた飢えは来なかった。" % place.display_name)
	return "刻限が来た。%s。" % stood if not stood.is_empty() else NEVER_CAME


# ----------------------------------------------------------------- telling

## The story line by line, for a screen to lay out: [{tick, kind, id, text}], kind
## being "spoken", "dial", "calamity", "world" or "end".
static func lines(p: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"tick": int(p["declared"]), "kind": "spoken", "id": "",
		"text": "「%s」と%s。" % [p["text"], "誓った" if bool(p.get("sworn", false)) else "告げた"]}]
	var middle: Array[Dictionary] = []
	for act: Dictionary in p.get("acts", []):
		middle.append({"tick": int(act["tick"]), "kind": act["kind"], "id": act["id"], "text": act_words(act)})
	for told: Dictionary in p.get("tale", []):
		# The chronicle may have thought better of its words in the same season; it
		# is asked first, and the note is for what it no longer holds.
		var e := HistoryLog.find_event(StringName(told["event"]))
		var text: String = e.description if e != null else told["text"]
		if not text.is_empty():
			middle.append({"tick": int(told["tick"]), "kind": "world", "id": told["event"], "text": text})
	var at := {}
	for i in middle.size():
		at[middle[i]] = i
	middle.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["tick"] < b["tick"] if a["tick"] != b["tick"] else at[a] < at[b])
	out.append_array(middle)
	if int(p.get("resolved", -1)) >= 0:
		var fulfilled: bool = p["state"] == "fulfilled"
		var end := String(p.get("end", ""))
		# Settled before tales were kept: only the outcome is known.
		if end.is_empty():
			end = AS_FORETOLD if fulfilled else NEVER_CAME
		out.append({"tick": int(p["resolved"]), "kind": "end", "id": String(p.get("by_event", "")), "text": end})
	return out


static func act_words(act: Dictionary) -> String:
	if act["kind"] == Levers.DIAL:
		var up := int(act["to"]) > int(act["from"])
		return "%sの理を%s（×%.2f → ×%.2f）" % [Levers.DIAL_NAMES[StringName(act["id"])],
			"上げた" if up else "下げた", float(act["from"]) / 100.0, float(act["to"]) / 100.0]
	var def := ContentRegistry.get_disaster(StringName(act["id"]))
	var place := String(act.get("place", ""))
	return "%s%sを下した" % ["%sに" % place if not place.is_empty() else "",
		def.display_name if def != null else "災厄"]


## Whether a run of prophecies kept was lost by this one.
static func ended_the_run(p: Dictionary) -> bool:
	return p["state"] == "failed" and ProphecyBook.risks_the_run(p) and int(p.get("chain", 0)) > 0


## How the wager ended, in a line.
static func outcome(p: Dictionary) -> String:
	if p["state"] != "fulfilled":
		if not bool(p.get("sworn", false)):
			return "急いで外し、連なりは途切れた" if ended_the_run(p) else "失ったものはない"
		return ("賭けた神威 %d を失い、連なりは途切れた" if int(p.get("chain", 0)) > 0
			else "賭けた神威 %d を失った") % int(p["stake"])
	var parts: Array[String] = ["神威 +%d" % paid(p)]
	if bool(p.get("sworn", false)):
		parts.append("誓いで倍")
	# One settled before the run was counted apart does not say what it added.
	if int(p.get("from_run", 0)) > 0 and paid(p) > 0:
		parts.append("連なりで +%d" % int(p["from_run"]))
	if int(p.get("spilled", 0)) > 0:
		parts.append("%d は器から溢れた" % int(p["spilled"]))
	return "・".join(parts)


static func paid(p: Dictionary) -> int:
	return int(p.get("paid", p["reward"]))


## How long it took, against how long it had.
static func span(p: Dictionary) -> String:
	var took := int((int(p["resolved"]) - int(p["declared"])) / float(SimConfig.TICKS_PER_YEAR))
	var left := int((int(p["deadline"]) - int(p["resolved"])) / float(SimConfig.TICKS_PER_YEAR))
	if left > 0:
		return "告げてから%d年　刻限まで%d年を残して" % [took, left]
	return "告げてから%d年　刻限を迎えて" % took
