class_name Biography
extends RefCounted

## 伝 — a life, a family's history and an epithet, written from the record.
##
## Pure reading: nothing here is saved, no rule reads it, and nothing is drawn
## from a random stream. The record holds what happened to somebody as a score of
## separate events; this puts the weightiest of them into a few sentences, in the
## order they were lived, and leaves out what did not happen.
##
## It is composed from ids and names as they are now, never by quoting the
## chronicle, whose sentences keep the names of their day. The one exception is
## what later history said of a great, which was written to be quoted.
##
## What a life says is chosen by weight and what it says it in by a hash of the
## world, the person and the kind of thing told (ChronicleText.variant), so the
## same life is always told in the same words. A sentence is written once with
## both its endings, "座に[就いた|就き]": the first closes a sentence, the second
## lets the next one join on.

## How long a life may run. Whole sentences are dropped to keep to it, the
## lightest first; none is ever cut.
const LIFE_LENGTH := 240
## Somebody who never held anything is told in a sentence or two.
const PLAIN_LENGTH := 140

const _NTH := ["長", "次", "三", "四", "五", "六", "七", "八", "九"]
const _ELDERS := ["父", "母", "兄", "姉", "祖父", "祖母", "伯父", "伯母", "叔父", "叔母", "夫", "妻"]

static var _world: WorldState = null
static var _at: Array = []
static var _lives: Dictionary = {}
static var _epithets: Dictionary = {}


static func forget() -> void:
	_world = null
	_at = []
	_lives = {}
	_epithets = {}


static func _settle() -> void:
	if _world != GameState.world:
		forget()
		_world = GameState.world
	# Somebody's life can be changed by an event that is not about them — a child
	# taking a crown, a house renamed — and by a birthday.
	var now := [HistoryLog.total_recorded, SimClock.current_tick]
	if now != _at:
		_at = now
		_lives = {}


# ===================================================================== moments

## What happened to somebody, in the order it happened: one entry for each thing
## worth saying, with what is needed to say it. Both the life and the 経歴 are
## written from this, so they cannot disagree.
static func moments_of(p: NotableIndividual) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if p == null:
		return out
	var quarrels := {}
	for e in LifeIndex.events_of_person(p.person_id):
		match e.event_type:
			HistoryEvent.EventType.MARRIAGE:
				_note_marriage(p, e, out)
			HistoryEvent.EventType.FOUNDING, HistoryEvent.EventType.SCHISM:
				_note_founding(p, e, out)
			HistoryEvent.EventType.SUCCESSION:
				_note_succession(p, e, out)
			HistoryEvent.EventType.OFFICE:
				if String(e.payload.get("action", "")) == "merit" and e.subject_person_id == p.person_id:
					out.append({"kind": "merit", "tick": e.tick, "event": e,
						"polity": StringName(e.payload.get("polity", "")),
						"office": String(e.payload.get("office", "")),
						"result": String(e.payload.get("result", ""))})
			HistoryEvent.EventType.INTRIGUE:
				if String(e.payload.get("action", "")) == "resolve":
					quarrels[String(e.payload.get("id", e.event_id))] = e
					_note_intrigue(p, e, out)
			HistoryEvent.EventType.POWER_TRANSFER:
				_note_transfer(p, e, out)
			HistoryEvent.EventType.CONFLICT_RESOLVED:
				if e.payload.has("war_id") and StringName(e.payload.get("winner_ruler_id", "")) == p.person_id:
					out.append({"kind": "war_won", "tick": e.tick, "event": e,
						"polity": e.subject_org_id, "foe": StringName(e.payload.get("loser", "")),
						"years": int(e.payload.get("years", 0))})
			HistoryEvent.EventType.CONFLICT_DECLARED:
				if e.payload.has("war") and e.subject_person_id == p.person_id:
					out.append({"kind": "war_begun", "tick": e.tick, "event": e,
						"polity": e.subject_org_id,
						"foe": StringName((e.payload["war"] as Dictionary).get("side_b", ""))})
			HistoryEvent.EventType.DOCTRINE:
				_note_doctrine(p, e, out)
			HistoryEvent.EventType.INCIDENT:
				var what := String(e.payload.get("incident_kind", ""))
				if what in ["uprising", "excommunication"] and e.subject_person_id == p.person_id:
					out.append({"kind": what, "tick": e.tick, "event": e, "org": e.subject_org_id,
						"faith": StringName(e.payload.get("faith_id", ""))})
			HistoryEvent.EventType.DISSOLVED:
				_note_dissolution(p, e, out)
			HistoryEvent.EventType.DEATH:
				for how: String in ["executed", "killed_in_battle", "assassinated"]:
					if e.subject_person_id == p.person_id and bool(e.payload.get(how, false)):
						out.append({"kind": "slain", "tick": e.tick, "event": e, "how": how})
	# From their own record rather than the event, which may have been folded away.
	for d: Dictionary in p.deeds:
		out.append({"kind": "deed", "tick": int(d["tick"]), "deed": String(d["kind"]),
			"outcome": String(d["outcome"]), "what": String(d["what"]), "thing": String(d["thing"]),
			"place": _place(d["place"]), "capital": bool(d["capital"]), "dead": bool(d["dead"]),
			"avenged": StringName(d.get("avenged", "")), "record": d})
	_note_offices(p, out)
	_note_seat_ends(p, out)
	for entry in Greatness.entries_of(p.person_id):
		out.append({"kind": "great", "tick": int(entry["tick"]), "title": String(entry["title"]),
			"field": String(entry["field"]), "text": String(entry["text"]), "basis": entry["basis"]})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["tick"] != b["tick"]:
			return a["tick"] < b["tick"]
		return _ORDER.find(a["kind"]) < _ORDER.find(b["kind"]))
	return out


## Within one season, what comes before what.
const _ORDER: Array[String] = ["uprising", "seat_end", "lost", "coup", "marriage", "founded", "moved", "seat",
	"robbed", "rising", "deed", "war_begun", "merit", "war_won", "intrigue", "office", "doctrine",
	"excommunication", "fate", "slain", "succeeded", "ended", "great"]


static func _note_marriage(p: NotableIndividual, e: HistoryEvent, out: Array[Dictionary]) -> void:
	if not e.related_person_ids.has(p.person_id):
		return
	for id in e.related_person_ids:
		var spouse := GameState.get_person(id)
		if id == p.person_id or spouse == null:
			continue
		var mine := _house_before(p, e)
		var theirs := _house_before(spouse, e)
		out.append({"kind": "marriage", "tick": e.tick, "event": e, "spouse": id,
			"theirs": theirs, "mine": mine, "moved": _goes_to(p, spouse, mine, theirs, e.tick) != mine})


## Which house somebody was of just before an event, followed through every match,
## branching and shelter that moved them. The record keeps only where they were
## born and where they ended.
static func _house_before(p: NotableIndividual, until: HistoryEvent) -> StringName:
	var house := p.birth_house_org_id if p.birth_house_org_id != &"" else p.house_org_id
	for e in LifeIndex.events_of_person(p.person_id):
		if e == until or e.tick > until.tick:
			break
		match e.event_type:
			HistoryEvent.EventType.SCHISM:
				if (e.payload.get("moved_person_ids", []) as Array).has(String(p.person_id)):
					house = StringName((e.payload.get("organization", {}) as Dictionary).get("org_id", ""))
			HistoryEvent.EventType.POWER_TRANSFER:
				if bool(e.payload.get("shelter", false)) and e.subject_person_id == p.person_id:
					house = e.subject_org_id
			HistoryEvent.EventType.MARRIAGE:
				for id in e.related_person_ids:
					var spouse := GameState.get_person(id)
					if id != p.person_id and spouse != null:
						house = _goes_to(p, spouse, house, _house_before(spouse, e), e.tick)
	return house


## The house somebody is of once they have married: as GameState settles it, a
## wife goes to her husband's unless she heads one and he does not.
static func _goes_to(p: NotableIndividual, spouse: NotableIndividual, mine: StringName,
		theirs: StringName, tick: int) -> StringName:
	if p.sex == spouse.sex or mine == theirs:
		return mine
	var i_head := _headed(p, mine, tick)
	var they_head := _headed(spouse, theirs, tick)
	if p.sex == "m":
		return theirs if they_head and not i_head else mine
	return mine if i_head or theirs == &"" else theirs


static func _headed(p: NotableIndividual, house: StringName, tick: int) -> bool:
	for t in p.role_history:
		if t.org_id == house and t.start_tick <= tick and (t.end_tick < 0 or t.end_tick > tick):
			return true
	return false


static func _note_founding(p: NotableIndividual, e: HistoryEvent, out: Array[Dictionary]) -> void:
	var founded: Dictionary = e.payload.get("organization", {})
	var body := StringName(founded.get("org_id", ""))
	var how := String(e.payload.get("schism_kind", ""))
	if StringName(founded.get("leader_person_id", "")) == p.person_id:
		out.append({"kind": "founded", "tick": e.tick, "event": e, "org": body, "how": how,
			"parent": StringName(founded.get("parent_org_id", "")), "tenure": _tenure_from(p, e.event_id)})
	elif StringName(e.payload.get("claimant_leader_id", "")) == p.person_id:
		out.append({"kind": "coup", "tick": e.tick, "event": e, "org": body, "how": how,
			"polity": StringName(founded.get("parent_org_id", "")),
			"with": StringName(e.payload.get("claimant_org_id", "")),
			"ground": String(e.payload.get("reason", ""))})
	elif (e.payload.get("moved_person_ids", []) as Array).has(String(p.person_id)) \
			and (p.is_alive() or e.tick <= p.death_tick):     # old records carry off the dead too
		out.append({"kind": "moved", "tick": e.tick, "event": e, "org": body,
			"leader": StringName(founded.get("leader_person_id", "")),
			"parent": StringName(founded.get("parent_org_id", ""))})


static func _note_succession(p: NotableIndividual, e: HistoryEvent, out: Array[Dictionary]) -> void:
	var loser := StringName(e.payload.get("loser_id", ""))
	var previous := StringName(e.payload.get("previous_leader_id", ""))
	if e.subject_person_id == p.person_id:
		out.append({"kind": "seat", "tick": e.tick, "event": e, "org": e.subject_org_id,
			"previous": previous, "loser": loser, "severity": String(e.payload.get("severity", "")),
			"claimants": int(e.payload.get("claimants", 1)), "tenure": _tenure_from(p, e.event_id)})
	elif loser == p.person_id:
		out.append({"kind": "lost", "tick": e.tick, "event": e, "org": e.subject_org_id,
			"winner": e.subject_person_id, "severity": String(e.payload.get("severity", ""))})
	elif previous == p.person_id:
		out.append({"kind": "succeeded", "tick": e.tick, "event": e, "org": e.subject_org_id,
			"winner": e.subject_person_id, "loser": loser})


static func _note_intrigue(p: NotableIndividual, e: HistoryEvent, out: Array[Dictionary]) -> void:
	var a := StringName(e.payload.get("instigator", ""))
	var b := StringName(e.payload.get("target", ""))
	var outcome := String(e.payload.get("outcome", ""))
	var lost: Array[String] = []
	for fall: Dictionary in e.payload.get("falls", []):
		if StringName(fall.get("person", "")) == p.person_id:
			lost.append(String(fall.get("kind", "")))
	var attacking := StringName(e.payload.get("instigator_person", "")) == p.person_id
	var attacked := StringName(e.payload.get("target_person", "")) == p.person_id
	if not attacking and not attacked and lost.is_empty():
		return
	# Somebody put out of a seat over a quarrel their family's head was fighting.
	if not attacking and not attacked:
		attacked = outcome == "won"
		attacking = not attacked
	var office := ""
	for record: Dictionary in p.office_history:
		if int(record.get("end", -1)) == e.tick and String(record.get("why", "")) == "intrigue":
			office = String(record.get("office", ""))
	out.append({"kind": "intrigue", "tick": e.tick, "event": e, "attacking": attacking,
		"won": (outcome == "won") == attacking and outcome in ["won", "backfired"],
		"decided": outcome in ["won", "backfired"], "foe": b if attacking else a,
		"foe_person": StringName(e.payload.get("target_person" if attacking else "instigator_person", "")),
		"polity": StringName(e.payload.get("polity", "")), "lost": lost, "office": office,
		"in_person": StringName(e.payload.get("instigator_person", "")) == p.person_id
			or StringName(e.payload.get("target_person", "")) == p.person_id,
		"generations": int(e.payload.get("motive_generations", 0)),
		"since": int(e.payload.get("motive_since", 0)),
		"motive": String(e.payload.get("motive_kind", ""))})


static func _note_transfer(p: NotableIndividual, e: HistoryEvent, out: Array[Dictionary]) -> void:
	var fate := String(e.payload.get("person_fate", ""))
	if fate != "" and e.subject_person_id == p.person_id:
		out.append({"kind": "fate", "tick": e.tick, "event": e, "fate": fate, "org": e.subject_org_id})
	elif bool(e.payload.get("regime_change", false)):
		if StringName(e.payload.get("claimant_leader_id", "")) == p.person_id:
			out.append({"kind": "coup", "tick": e.tick, "event": e, "org": e.subject_org_id,
				"how": "regime", "polity": e.subject_org_id,
				"with": StringName(e.payload.get("claimant_org_id", "")),
				"ground": String(e.payload.get("ground", ""))})
	elif bool(e.payload.get("house_rising", false)) and e.subject_person_id == p.person_id:
		out.append({"kind": "rising", "tick": e.tick, "event": e, "org": e.subject_org_id,
			"reason": String(e.payload.get("reason", "")),
			"from": StringName(e.payload.get("from_house_id", "")),
			"place": _place(e.payload.get("seized_settlement", ""))})


static func _note_doctrine(p: NotableIndividual, e: HistoryEvent, out: Array[Dictionary]) -> void:
	if e.subject_person_id != p.person_id:
		return
	var id := StringName(e.payload.get("doctrine_id", ""))
	match String(e.payload.get("action", "")):
		"born":
			var d := Doctrines.get_doctrine(id)
			var work := ""
			if d != null and not d.thinkers.is_empty():
				work = String(d.thinkers[0].get("work", ""))
			out.append({"kind": "doctrine", "tick": e.tick, "event": e, "doctrine": id, "work": work,
				"first": true, "teacher": StringName("")})
		"revised":
			out.append({"kind": "doctrine", "tick": e.tick, "event": e, "doctrine": id,
				"work": String(e.payload.get("work", "")), "first": false,
				"teacher": StringName(e.payload.get("teacher", ""))})


static func _note_dissolution(p: NotableIndividual, e: HistoryEvent, out: Array[Dictionary]) -> void:
	var last := LifeIndex.last_head(e.subject_org_id)
	if last != null and last.person_id == p.person_id:
		out.append({"kind": "ended", "tick": e.tick, "event": e, "org": e.subject_org_id,
			"deposed": bool(e.payload.get("depose_ruler", false)),
			"last_person": StringName(e.payload.get("last_person", ""))})


## Great offices, stints at the same one put together.
static func _note_offices(p: NotableIndividual, out: Array[Dictionary]) -> void:
	var seen := {}
	for record: Dictionary in p.office_history:
		var key := "%s@%s" % [record.get("office", ""), record.get("polity", "")]
		var start := int(record.get("start", 0))
		var end := int(record.get("end", -1))
		var years := _years(start, end if end >= 0 else SimClock.current_tick)
		if seen.has(key):
			var before: Dictionary = seen[key]
			before["years"] = int(before["years"]) + years
			before["end"] = end
			before["again"] = true
			before["why"] = String(record.get("why", ""))
			continue
		seen[key] = {"kind": "office", "tick": start, "office": String(record.get("office", "")),
			"polity": StringName(record.get("polity", "")), "end": end, "years": years,
			"why": String(record.get("why", "")), "again": false,
			"house": StringName(record.get("house", ""))}
		out.append(seen[key])


## Seats left before death, and by whose doing.
static func _note_seat_ends(p: NotableIndividual, out: Array[Dictionary]) -> void:
	for t in p.role_history:
		if t.is_current() or t.end_event_id == p.death_event_id:
			continue
		var e := HistoryLog.find_event(t.end_event_id)
		if e == null:
			continue
		var why := ""
		match e.event_type:
			HistoryEvent.EventType.DISSOLVED:
				why = "dissolved"
			HistoryEvent.EventType.POWER_TRANSFER:
				why = "overturned"
			HistoryEvent.EventType.INTRIGUE:
				continue                 # told with the quarrel
			HistoryEvent.EventType.SUCCESSION:
				why = "disinherited" if StringName(e.payload.get("loser_id", "")) == p.person_id else "handed_on"
		out.append({"kind": "seat_end", "tick": t.end_tick, "event": e, "org": t.org_id,
			"title": t.title, "why": why, "years": _years(t.start_tick, t.end_tick),
			"by": StringName(e.payload.get("claimant_org_id", ""))})


static func _tenure_from(p: NotableIndividual, event_id: StringName) -> RoleTenure:
	for t in p.role_history:
		if t.start_event_id == event_id:
			return t
	return null


static func _place(settlement_id: Variant) -> String:
	var s: SettlementState = GameState.world.settlements.get(StringName(settlement_id))
	return s.display_name if s != null else ""


static func _years(from: int, to: int) -> int:
	return maxi(0, int((to - from) / SimConfig.TICKS_PER_YEAR))


static func _kind_of(org_id: StringName) -> int:
	var org := GameState.get_organization(org_id)
	return org.kind if org != null else -1


static func _is_state(org_id: StringName) -> bool:
	return _kind_of(org_id) == Organization.OrgKind.POLITICAL_SYSTEM


static func _is_house(org_id: StringName) -> bool:
	return _kind_of(org_id) == Organization.OrgKind.HOUSE


# ==================================================================== epithets

## What somebody is called by those who come after — "返り討ちのカマズ" — or empty,
## which is nearly everybody. Only for people who held a seat or did a deed worth
## telling, and never for a child.
##
## An epithet is the first thing somebody did that earns one, and nothing that
## happened can be undone, so once earned it stays. Of deeds few earn one: see
## DeedTales.epithet_for. It rests only on events that
## are theirs, which is why it can be kept until there is another of them — or
## until a place, which may be in it, is given another name.
static func epithet_of(id: StringName) -> String:
	var word := epithet_word(id)
	var p := GameState.get_person(id)
	return word + p.given_name if word != "" else ""


static func epithet_word(id: StringName) -> String:
	_settle()
	var p := GameState.get_person(id)
	if p == null or (p.role_history.is_empty() and p.office_history.is_empty() and p.deeds.is_empty()):
		return ""
	if p.age_years(SimClock.current_tick) < SimConfig.ADULT_AGE_YEARS:
		return ""
	var theirs := LifeIndex.count_of_person(id)
	var places := LifeIndex.last_renaming()
	var kept: Array = _epithets.get(id, [])
	if kept.is_empty() or kept[0] != theirs or kept[1] != places:
		kept = [theirs, places, _earned(p)]
		_epithets[id] = kept
	return kept[2]


static func _earned(p: NotableIndividual) -> String:
	var best := ""
	var when := 1 << 60
	for claim: Array in epithet_claims(p):
		if int(claim[1]) < when:
			best = claim[0]
			when = claim[1]
	return best


## Every epithet somebody has a claim to: [the word, when it was earned], the
## more telling first where two were earned in one season.
static func epithet_claims(p: NotableIndividual) -> Array:
	var out: Array = []
	var fought := 0
	var fallen := 0
	var thrown_out := -1
	var eloped := &""
	var moments := moments_of(p)
	for m in moments:
		var tick: int = m["tick"]
		# What was done in somebody's name while they were a child is not theirs.
		if _years(p.birth_tick, tick) < SimConfig.ADULT_AGE_YEARS:
			continue
		match String(m["kind"]):
			"intrigue":
				if not m["decided"] or not m["in_person"]:
					continue
				if m["won"]:
					fought += 1
					if not m["attacking"]:
						out.append(["返り討ちの", tick])
					elif int(m["generations"]) >= 2:
						out.append(["宿怨を晴らした", tick])
					if fought == 2:
						out.append(["策士", tick])
				else:
					fallen += 1
					if fallen == 2:
						out.append(["政争に泣いた", tick])
			"coup":
				out.append([{"civil_war": "反旗の"}.get(m["how"], {"武力": "都を奪った", "民衆": "民を率いた"}
					.get(m["ground"], "国を覆した")), tick])
			"war_won":
				out.append(["戦を制した", tick])
			"deed":
				var word := DeedTales.epithet_for(m["record"])
				if word != "":
					out.append([word, tick])
			"merit":
				if m["result"] == "victory" and m["office"] == "general":
					out.append(["勝ち戦の", tick])
			"founded":
				if m["how"] == "elopement":
					eloped = m["org"]
				elif m["how"] == "unfit_heir":
					out.append(["まつろわぬ", tick])
			"rising":
				if m["reason"] == "revolt" and _first_rising(m):
					out.append([_word(p, ["下剋上の", "%sを奪った" % m["place"]]) if m["place"] != "" else "下剋上の", tick])
			"doctrine":
				if m["first"]:
					var d := Doctrines.get_doctrine(m["doctrine"])
					if d != null:
						out.append(["%sの祖" % d.name, tick])
			"seat_end":
				if m["why"] in ["dissolved", "overturned"] and _is_state(m["org"]):
					thrown_out = tick
					if m["why"] == "dissolved":
						out.append(["亡国の", tick])
			"seat":
				if thrown_out >= 0 and tick > thrown_out and _is_state(m["org"]):
					out.append(["返り咲きの", tick])
			"succeeded":
				# The house they left everything for outlived them.
				if eloped != &"" and m["org"] == eloped:
					out.append([_word(p, ["恋に生きた", "身分を越えた", "縁を選んだ"]), tick])
			"uprising":
				out.append(["民に背かれた", tick])
			"excommunication":
				out.append(["破門の", tick])
			"ended":
				if _is_house(m["org"]) and _was_great(m["event"]):
					out.append(["末代の", tick])
			"great":
				out.append([String(m["title"]), tick])
	_claims_at_the_end(p, out)
	return out


## One of the names for a thing that has happened to many.
static func _word(p: NotableIndividual, words: Array) -> String:
	return words[ChronicleText.variant(words.size(), p.birth_tick, p.person_id, "epithet")]


## What can only be said of a seat once it is left: how long. Said of whoever
## held it longer than anybody had before them, or a well-ruled country's roll is
## one "五十年を治めた" after another.
static func _claims_at_the_end(p: NotableIndividual, out: Array) -> void:
	for t in p.role_history:
		if t.is_current():
			continue
		var years := _years(t.start_tick, t.end_tick)
		if years < 50 or not _longest_yet(t, years):
			continue
		if years >= 60:
			out.append([_word(p, ["座を譲らなかった", "六十年を率いた"]), t.end_tick])
		elif years >= 50 and _is_state(t.org_id):
			out.append(["五十年を治めた", t.end_tick])
	if not p.is_alive():
		var e := HistoryLog.find_event(p.death_event_id)
		if e != null and bool(e.payload.get("killed_in_battle", false)):
			out.append(["戦場に散った", p.death_tick])
		elif e != null and bool(e.payload.get("assassinated", false)):
			out.append(["凶刃に倒れた", p.death_tick])
		elif p.age_years(p.death_tick) >= 93:
			out.append(["長命の", p.death_tick])


static func _longest_yet(t: RoleTenure, years: int) -> bool:
	for entry: Array in GameState.tenures_of(t.org_id):
		var other: RoleTenure = entry[1]
		if other != t and other.end_tick >= 0 and other.end_tick <= t.end_tick \
				and _years(other.start_tick, other.end_tick) >= years:
			return false
	return true


## Whether the family had never been raised before this.
static func _first_rising(m: Dictionary) -> bool:
	for e in LifeIndex.events_of_house(m["org"]):
		if e.tick >= int(m["tick"]):
			return true
		if e.subject_org_id == m["org"] and bool(e.payload.get("house_rising", false)):
			return false
	return true


static func _was_great(e: HistoryEvent) -> bool:
	return bool(e.payload.get("founding_house", false)) or bool(e.payload.get("once_ruled", false))


# ======================================================================= lives

## The state a telling is in: what has been named already, which decides how the
## next thing is named, and which year the reader has in mind.
class Telling:
	var p: NotableIndividual         # whose life, or nobody for a family's history
	var who: StringName = &""        # whose words are being picked: theirs or the family's
	var last := 0                    # the tick of the last thing told
	var titles := {}                 # title -> the body a bare 「当主」 would mean
	var known := {}                  # what has been named, by id
	var state: StringName = &""      # the one state 「同国」 would mean
	var told := {}                   # kind -> the shape it was last told in
	var dated := ""                  # how the last year was written
	var tone := 0
	var turn := 0                    # which telling this is, if the first one droned
	var spanned := false             # the last thing told ran over years


## A life in a few sentences, or in one or two for somebody who never held
## anything.
static func life_of(id: StringName) -> String:
	_settle()
	if not _lives.has(id):
		var p := GameState.get_person(id)
		_lives[id] = "" if p == null else (_plain_life(p)
			if p.role_history.is_empty() and p.office_history.is_empty() else _full_life(p))
	return _lives[id]


static func _full_life(p: NotableIndividual) -> String:
	var moments := _joined(moments_of(p))
	var ranked: Array[Dictionary] = []
	for m in moments:
		m["weight"] = _weight(p, m, moments)
		if float(m["weight"]) > 0.0:
			ranked.append(m)
	for extra: Array in [["family", 3.6], ["epithet", 7.0], ["trait", 1.6 if ChronicleText.variant(5, p.birth_tick, p.person_id, "told") < 2 else 0.0], ["orphan", 2.4]]:
		if float(extra[1]) > 0.0:
			ranked.append({"kind": extra[0], "tick": 1 << 40, "weight": extra[1]})
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["weight"] != b["weight"]:
			return a["weight"] > b["weight"]
		return a["tick"] < b["tick"])
	var chosen: Array[Dictionary] = []
	var text := _compose(p, chosen)
	for m in ranked:
		chosen.append(m)
		var longer := _compose(p, chosen)
		if longer.length() > LIFE_LENGTH and float(m["weight"]) < 9.0:
			chosen.pop_back()
		else:
			text = longer
	# The hash knows nothing of the sentence before. Three in a row that end alike
	# are told again in other words.
	for turn in range(1, 6):
		if not drones(text):
			break
		text = _compose(p, chosen, turn)
	return text


## Whether three sentences running end the same way.
static func drones(text: String) -> bool:
	var before := ""
	var run := 1
	for sentence in text.split("。", false):
		var end := sentence.right(3)
		run = run + 1 if end == before else 1
		before = end
		if run >= 3:
			return true
	return false


## Things that are one thing in a life though the record has them apart: losing
## a seat and leaving with a house of one's own, a match and the banishment for it.
static func _joined(moments: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var gone := {}
	for i in moments.size():
		var m := moments[i]
		for j in moments.size():
			var other := moments[j]
			if i == j or gone.has(i) or gone.has(j) or absi(int(m["tick"]) - int(other["tick"])) > 1:
				continue
			var pair := "%s+%s" % [m["kind"], other["kind"]]
			if pair == "founded+lost" and _is_house(m["org"]):
				m["contest"] = other
				gone[j] = true
			elif pair == "founded+marriage" and m["how"] == "elopement":
				m["spouse"] = other["spouse"]
				gone[j] = true
			elif pair in ["lost+fate", "seat_end+fate"]:
				m["fate"] = other
				gone[j] = true
	var merits := {}
	for m in moments:
		if m["kind"] == "merit":
			merits["%s@%s" % [m["office"], m["polity"]]] = true
	for i in moments.size():
		if gone.has(i) or (moments[i]["kind"] == "office"
				and merits.has("%s@%s" % [moments[i]["office"], moments[i]["polity"]])):
			continue
		out.append(moments[i])
	return out


## How much of a life a thing is. Nothing for what the closing words say anyway.
static func _weight(p: NotableIndividual, m: Dictionary, moments: Array[Dictionary]) -> float:
	match String(m["kind"]):
		"great":
			return 10.0
		"coup":
			return 8.0
		"war_won":
			return 7.5
		"merit":
			return 7.0 if m["office"] == "general" else 5.0
		"deed":
			return 7.1 if m["deed"] in ["hunt", "build"] else 6.5
		"doctrine":
			return 7.0 if m["first"] else 5.5
		"founded":
			return 7.2 if _is_house(m["org"]) else 6.8
		"seat":
			if _is_state(m["org"]):
				return 8.5
			var held: RoleTenure = m["tenure"]
			var years := _years(held.start_tick, held.end_tick if held.end_tick >= 0
				else SimClock.current_tick) if held != null else 0
			var w := 5.6 if _is_house(m["org"]) else 5.0
			return w + (0.9 if m["loser"] != &"" else 0.0) + (0.3 if years >= 25 else 0.0)
		"seat_end":
			if m["why"] == "dissolved" or m["why"] == "overturned":
				return 7.4 if _is_state(m["org"]) else 0.0
			return 1.5
		"lost":
			return 5.2 if m["severity"] == "disinheritance" else 3.8
		"intrigue":
			if not m["decided"]:
				return 0.0
			return 6.6 if m["in_person"] else 5.4
		"office":
			var weights := {"regent": 6.4, "treasurer": 5.4, "marshal": 5.3, "high_priest": 5.0}
			return float(weights.get(m["office"], 4.8))
		"rising":
			return 6.7 if m["reason"] in ["revolt", "patronage"] else 5.8
		"war_begun":
			return 5.0
		"uprising", "excommunication":
			return 4.6
		"marriage":
			# Without this a reader cannot tell how they came by another house's name.
			if m["moved"]:
				# The one that made them who they were; an earlier one if there is room.
				return 5.5 if _last_move(m, moments) else 2.2
			return 1.8 if _first_match(m, moments) else 0.0
		"moved":
			return 2.6
		"fate":
			return 3.0
		"succeeded":
			var main := _seat_at_the_end(p)
			return 2.8 if not p.is_alive() and main != null and main.org_id == m["org"] \
				and _first_after_them(p, m, moments) else 0.0
		"ended":
			return 3.4 if _is_house(m["org"]) and not p.is_alive() else 0.0
	return 0.0


## A seat that stood empty for years is recorded as filled after them twice.
static func _first_after_them(p: NotableIndividual, m: Dictionary, moments: Array[Dictionary]) -> bool:
	for other in moments:
		if other["kind"] == "succeeded" and other["org"] == m["org"] and int(other["tick"]) >= p.death_tick:
			return other == m
	return false


static func _last_move(m: Dictionary, moments: Array[Dictionary]) -> bool:
	for i in range(moments.size() - 1, -1, -1):
		if moments[i]["kind"] == "marriage" and moments[i]["moved"]:
			return moments[i] == m
	return false


static func _first_match(m: Dictionary, moments: Array[Dictionary]) -> bool:
	for other in moments:
		if other["kind"] == "marriage":
			return other == m
	return false


# ------------------------------------------------------------------ composing

static func _compose(p: NotableIndividual, chosen: Array[Dictionary], turn := 0) -> String:
	var t := Telling.new()
	t.p = p
	t.who = p.person_id
	t.turn = turn
	t.last = p.birth_tick
	var has := {}
	var body: Array[Dictionary] = []
	var after: Array[Dictionary] = []
	for m in chosen:
		if m["kind"] in ["family", "epithet", "trait", "orphan"]:
			has[m["kind"]] = true
		elif m["kind"] in ["succeeded", "ended", "great"]:
			after.append(m)
		else:
			body.append(m)
	body.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["tick"] != b["tick"]:
			return a["tick"] < b["tick"]
		return _ORDER.find(a["kind"]) < _ORDER.find(b["kind"]))
	var out := _opening(t)
	if has.has("orphan"):
		out += _orphaned(t)
	if has.has("trait"):
		out += _temper(t)
	out += _body(t, body)
	if has.has("family"):
		var kin := _family(t, body)
		if kin != "":
			t.tone = 0
			out += kin
	out += _ending(t)
	after.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["tick"] < b["tick"])
	for m in after:
		out += _afterwards(t, m)
	if has.has("epithet"):
		out += _known_as(t, after)
	return out


## The things done and suffered, in order. Two that follow on from one another
## are told in one sentence about as often as not, so that the sentences are not
## all of one length; a turn of fortune is marked as one.
static func _body(t: Telling, body: Array[Dictionary]) -> String:
	var out := ""
	var open := ""                   # a sentence that has not been closed yet
	for i in body.size():
		var m := body[i]
		var tone := _tone(m)
		var turn := ""
		if open == "" and i > 0 and tone * t.tone < 0:
			turn = _pick(t, ["だが", "しかし", "ところが"] if tone < 0 else ["それでも", "だが", "しかし"], "turn", m["tick"])
		var when := _when(t, m, open != "")
		var said := _say(t, m)
		if said == "":
			continue
		var clause := turn + when + said
		if turn != "" and when == "":
			clause = turn + "、" + said
		t.tone = tone
		if open != "":
			out += open + _closed(clause, false)
			open = ""
			continue
		var next_fits: bool = i + 1 < body.size() and _tone(body[i + 1]) * tone >= 0 \
			and clause.contains("[") and not clause.contains("。") and clause.length() < 46
		if next_fits and ChronicleText.variant(5, m["tick"], t.p.person_id, "join") < 3:
			open = _closed(clause, true)
		else:
			out += _closed(clause, false)
	return out + (open.trim_suffix("、") + "。" if open != "" else "")


static func _closed(clause: String, joining: bool) -> String:
	var from := clause.rfind("[")
	if from < 0:
		return clause if clause.ends_with("。") else clause + "。"
	var to := clause.find("]", from)
	var ends := clause.substr(from + 1, to - from - 1).split("|")
	var rest := clause.substr(to + 1)
	if joining:
		return clause.left(from) + ends[1] + "、"
	return clause.left(from) + ends[0] + "。" + rest


## Up, down, or neither.
static func _tone(m: Dictionary) -> int:
	match String(m["kind"]):
		"seat", "coup", "war_won", "office", "doctrine", "rising":
			return 1
		"founded":
			return -1 if m["how"] in ["elopement", "succession_dispute", "recognition"] else 1
		"merit":
			return 1 if m["result"] == "victory" else (-1 if m["result"] == "defeat" else 0)
		"intrigue":
			return 1 if m["won"] else -1
		"deed":
			return -1 if m["dead"] or m["deed"] in ["hoard", "flee"] else 1
		"seat_end", "lost", "uprising", "excommunication", "war_begun":
			return -1
	return 0


## One of a few ways of saying a thing: by hash, and never the one the same kind
## of thing was said in last.
static func _pick(t: Telling, shapes: Array, kind: String, tick: int) -> String:
	var at := ChronicleText.variant(shapes.size(), tick, t.who, kind if t.turn == 0 else "%s %d" % [kind, t.turn])
	if t.told.get(kind, -1) == at and shapes.size() > 1:
		at = (at + 1) % shapes.size()
	t.told[kind] = at
	return shapes[at]


## A shape with its words put in, from the first to the last. A word can be a
## Callable, asked only when the shape has a place for it: naming a house for the
## first time makes the next mention of it a short one, and a name nobody was
## told must not.
static func _fill(shape: String, words: Dictionary) -> String:
	var out := ""
	var rest := shape
	while true:
		var from := rest.find("{")
		if from < 0:
			return out + rest
		var to := rest.find("}", from)
		var word: Variant = words[rest.substr(from + 1, to - from - 1)]
		out += rest.left(from) + str((word as Callable).call() if word is Callable else word)
		rest = rest.substr(to + 1)
	return out


## The start of a sentence that says when: by the year, by their age, or by how
## long after the last thing.
static func _when(t: Telling, m: Dictionary, joined: bool) -> String:
	var tick: int = m["tick"]
	var age := _years(t.p.birth_tick, tick)
	var since := ChronicleText.year_of(tick) - ChronicleText.year_of(t.last)
	var fresh := t.dated == ""
	t.last = tick
	var spanned := t.spanned
	t.spanned = m["kind"] == "office" and int(m["end"]) >= 0 and int(m["years"]) >= 3
	if tick <= 0 and m["kind"] == "founded":
		if t.told.has("day_one"):
			return "" if joined else "あわせて、"
		t.told["day_one"] = 0
		t.dated = "year"
		return "建国の日、"
	var ways: Array[String] = []
	if not fresh and since == 0:
		return "" if joined else _pick(t, ["同じ年、", "この年、", "時を同じくして"], "same", tick)
	if m["kind"] == "seat" and age < SimConfig.ADULT_AGE_YEARS:
		t.dated = "age"
		return "まだ1歳にもならぬうちに" if age < 1 else _pick(t, ["わずか%d歳で", "%d歳の幼さで", "まだ%d歳のうちに"], "young", tick) % age
	if not fresh and not spanned and since <= 9:
		ways = ["%d年後、" % since, "その%d年後、" % since, "%s、" % ChronicleText.year(tick)]
		if since == 1:
			ways = ["翌年、", "その翌年、", "明くる年、"]
	elif joined or (t.dated == "year" and not spanned):
		ways = ["%d歳で" % age, "%d歳のとき、" % age, "%s、" % ChronicleText.year(tick)]
		if age >= 65:
			ways.append("老いて%d歳のとき、" % age)
	else:
		ways = ["%s、" % ChronicleText.year(tick), "%s、%d歳で" % [ChronicleText.year(tick), age],
			"%d歳のとき、" % age]
	var said := _pick(t, ways, "when", tick)
	t.dated = "year" if said.contains(ChronicleText.year(tick)) else "age"
	return said


# --------------------------------------------------------------------- naming

## A body by its full name the first time, and by its short one after that.
static func _org(t: Telling, id: StringName) -> String:
	var org := GameState.get_organization(id)
	if org == null:
		return "今は亡き家"
	if t.known.has(id):
		if org.kind != Organization.OrgKind.POLITICAL_SYSTEM:
			return org.display_name
		return "同国" if t.state == id else org.formal_name()
	t.known[id] = true
	if org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
		t.state = id
	return org.formal_name()


## The other side: named, but never what 「同国」 goes on to mean.
static func _rival(t: Telling, id: StringName) -> String:
	var org := GameState.get_organization(id)
	t.known[id] = true
	return org.formal_name() if org != null else "敵国"


## "ネシ家の当主", or "当主" alone when the family is the one being talked about.
static func _seat(t: Telling, id: StringName, title: String) -> String:
	if t.titles.get(title, &"") == id:
		return title
	t.titles[title] = id
	return "%sの%s" % [_org(t, id), title]


static func _title(m: Dictionary) -> String:
	if m.get("tenure") != null:
		return (m["tenure"] as RoleTenure).title
	var org := GameState.get_organization(m["org"])
	return org.leadership_title if org != null else "長"


## Somebody else in this life: what they were to them, if anything, and the name.
static func _whom(t: Telling, id: StringName) -> String:
	var q := GameState.get_person(id)
	if q == null:
		return "名の伝わらぬ者"
	var seen := t.known.has(id)
	t.known[id] = true
	if seen:
		return q.given_name
	var tie := ChronicleText.kin(q, t.p)
	if tie in ["夫", "妻"]:
		# The one they married after somebody this life has already named.
		for earlier in t.p.spouse_ids.slice(0, maxi(0, t.p.spouse_ids.find(id))):
			if t.known.has(earlier):
				return "再婚相手の" + q.given_name
	if tie != "":
		return tie + ("" if tie in _ELDERS else "の") + q.given_name
	if q.birth_house_org_id != &"" and q.birth_house_org_id == t.p.birth_house_org_id:
		return "同族の" + q.given_name
	return ChronicleText.named(q)


static func _child_word(p: NotableIndividual, parent: NotableIndividual) -> String:
	var older := 0
	for id in parent.children_ids:
		var c := GameState.get_person(id)
		if c == null or c.person_id == p.person_id:
			break
		if c.sex == p.sex:
			older += 1
	var man := p.sex == "m"
	if older == 0:
		return "長男" if man else "長女"
	if older == 1:
		return "次男" if man else "次女"
	return "%s%s" % [_NTH[mini(older, _NTH.size() - 1)], "男" if man else "女"]


## The seat a parent held when somebody was born: a state's before a family's.
static func _seat_at(q: NotableIndividual, tick: int) -> RoleTenure:
	var best: RoleTenure = null
	for t in q.role_history:
		if t.start_tick > tick or (t.end_tick >= 0 and t.end_tick < tick):
			continue
		if best == null or (_is_state(t.org_id) and not _is_state(best.org_id)):
			best = t
	return best


# -------------------------------------------------------------------- opening

static func _opening(t: Telling) -> String:
	var p := t.p
	var words := {"name": p.given_name, "year": ChronicleText.year(p.birth_tick)}
	var line := _parentage(t)
	if line == "":
		var house := p.birth_house_org_id if p.birth_house_org_id != &"" else p.house_org_id
		if GameState.get_organization(house) == null:
			return "{name}は{year}に生まれた。".format(words)
		var first := _founded_with(p, house)
		if not first:
			words["house"] = (func() -> String: return _org(t, house))
			return _fill(_pick(t, ["{name}は{year}の生まれで、{house}の最も古い世代に数えられる。",
				"建国より前、{year}に{house}に生まれた。"], "open", p.birth_tick), words)
		return _fill(_pick(t, ["{name}は{year}の生まれ。", "{year}に生まれ、国のまだない世に育った。",
			"国の興る前、{year}に{name}は生まれた。"], "open", p.birth_tick), words)
	words["line"] = line
	return _fill(_pick(t, ["{name}は{year}、{line}として生まれた。", "{year}の生まれ。{line}である。",
		"{line}として{year}に生を受けた。", "{year}、{line}に生まれた。",
		"{name}は{line}で、{year}の生まれである。"], "open", p.birth_tick), words)


static func _founded_with(p: NotableIndividual, house: StringName) -> bool:
	for t in p.role_history:
		if t.org_id == house and t.start_tick <= 0:
			return true
	return false


## "ネシ家の当主ホドの次男". Whose child, by whichever parent stood higher.
static func _parentage(t: Telling) -> String:
	var p := t.p
	var father := GameState.get_person(p.father_id)
	var mother := GameState.get_person(p.mother_id)
	var parent := father if father != null else mother
	if parent == null:
		return ""
	var held := _seat_at(parent, p.birth_tick)
	if father != null and mother != null:
		var hers := _seat_at(mother, p.birth_tick)
		if hers != null and (held == null or (_is_state(hers.org_id) and not _is_state(held.org_id))):
			parent = mother
			held = hers
	var house := p.birth_house_org_id
	var nth := _child_word(p, parent)
	if held != null:
		t.known[parent.person_id] = true
		var who := ""
		if _is_house(held.org_id) and house != held.org_id and GameState.get_organization(house) != null:
			# At the head of one house while of another, which is the child's.
			who = _org(t, house) + "にあって" + _seat(t, held.org_id, held.title) + "を務める"
		elif _is_house(held.org_id):
			who = _seat(t, held.org_id, held.title)
		elif GameState.get_organization(house) != null:
			who = _org(t, house) + "から出た" + _seat(t, held.org_id, held.title)
		else:
			who = _seat(t, held.org_id, held.title)
		return "%s%sの%s" % [who, parent.given_name, nth]
	if GameState.get_organization(house) == null:
		t.known[parent.person_id] = true
		return "%sの%s" % [parent.full_name, nth]
	# Not the head's own child, but often a near relation of theirs.
	var head := _head_at(house, p.birth_tick)
	if head != null:
		var tie := ChronicleText.kin(p, head)
		if tie in ["孫", "甥", "姪", "いとこ", "弟", "妹"]:
			t.known[head.person_id] = true
			return "%s%sの%s" % [_seat(t, house, _title_at(house, head, p.birth_tick)), head.given_name, tie]
	t.known[parent.person_id] = true
	return "%sの%sの%s" % [_org(t, house), parent.given_name, nth]


static func _title_at(org_id: StringName, head: NotableIndividual, tick: int) -> String:
	for held in head.role_history:
		if held.org_id == org_id and held.start_tick <= tick and (held.end_tick < 0 or held.end_tick >= tick):
			return held.title
	return "長"


static func _head_at(house: StringName, tick: int) -> NotableIndividual:
	for entry: Array in GameState.tenures_of(house):
		var held: RoleTenure = entry[1]
		if held.start_tick <= tick and (held.end_tick < 0 or held.end_tick >= tick):
			return entry[0]
	return null


static func _orphaned(t: Telling) -> String:
	var p := t.p
	var father := GameState.get_person(p.father_id)
	var mother := GameState.get_person(p.mother_id)
	var ages: Array[int] = []
	for q: NotableIndividual in [father, mother]:
		ages.append(_years(p.birth_tick, q.death_tick) if q != null and q.death_tick >= p.birth_tick else 999)
	var grown := p.age_years(SimClock.current_tick)
	if ages[0] <= 12 and ages[1] <= 12 and maxi(ages[0], ages[1]) < grown:
		return _pick(t, ["%d歳までに両親を失った。", "%d歳になる前に両親と死に別れた。"], "orphan", p.birth_tick) \
			% maxi(1, maxi(ages[0], ages[1]) + 1)
	for i in 2:
		if ages[i] <= 10 and ages[i] < grown and ages[i] >= 1:
			return _pick(t, ["%d歳で%sを亡くした。", "%sとは%d歳で死に別れた。"], "orphan", p.birth_tick) \
				% ([ages[i], ["父", "母"][i]] if t.told["orphan"] == 0 else [["父", "母"][i], ages[i]])
	return ""


const _TEMPERS := {
	&"ambitious": ["野心を隠さぬ人であった。", "人の下に立つことを好まなかった。"],
	&"pious": ["祈りを欠かさぬ人であった。", "信心の深さで知られた。"],
	&"cautious": ["事を急がぬ人であった。", "石橋を叩いて渡る質であった。"],
	&"martial": ["武を好む人であった。", "武の才で知られた。"],
	&"scholarly": ["書を好む人であった。", "学識の深さで知られた。"],
	&"greedy": ["欲の深い人であった。", "財への執着が強かった。"],
	&"just": ["筋を曲げぬ人であった。", "公正なことで知られた。"],
}


static func _temper(t: Telling) -> String:
	if t.p.personality_tags.is_empty() or t.p.age_years(SimClock.current_tick) < SimConfig.ADULT_AGE_YEARS:
		return ""
	var shapes: Array = _TEMPERS.get(t.p.personality_tags[0], [])
	return _pick(t, shapes, "temper", t.p.birth_tick) if not shapes.is_empty() else ""


# ---------------------------------------------------------------- the telling

## One thing, with both its endings and without its date. Empty if there turns
## out to be nothing to say.
static func _say(t: Telling, m: Dictionary) -> String:
	match String(m["kind"]):
		"marriage":
			return _say_marriage(t, m)
		"moved":
			var into: StringName = m["org"]
			return _fill(_pick(t, ["{leader}に従って{org}に[移った|移り]", "{leader}とともに家を離れ、{org}の者と[なった|なり]",
				"{leader}の興した{org}に[加わった|加わり]"], "moved", m["tick"]), {"leader": (func() -> String: return _whom(t, m["leader"])), "org": (func() -> String: return _org(t, into))})
		"founded":
			return _say_founded(t, m)
		"seat":
			return _say_seat(t, m)
		"seat_end":
			return _say_seat_end(t, m)
		"lost":
			return _say_lost(t, m)
		"coup":
			return _say_coup(t, m)
		"office":
			return _say_office(t, m)
		"intrigue":
			return _say_intrigue(t, m)
		"rising":
			return _say_rising(t, m)
		"merit":
			var words := {"polity": (func() -> String: return _org(t, m["polity"])),
				"office": Offices.label_of(m["office"], GameState.get_organization(m["polity"]))}
			match String(m["result"]):
				"victory":
					return _fill(_pick(t, ["{polity}の{office}として戦に臨み、これを勝利に[導いた|導き]",
						"戦では{polity}の{office}を務め、勝ちを[収めた|収め]",
						"{polity}の{office}に推され、戦を[勝ち抜いた|勝ち抜き]"], "merit", m["tick"]), words)
				"defeat":
					return _fill(_pick(t, ["{polity}の{office}として戦に臨んだが、[敗れた|敗れ]",
						"{polity}の{office}を務めた戦に敗れ、敗軍の将と[なった|なり]",
						"{polity}の{office}として[戦い、敗れた|戦って敗れ]"], "merit", m["tick"]), words)
			return _fill(_pick(t, ["{polity}の{office}として、勝者のない戦を[戦い抜いた|戦い抜き]",
				"{polity}の{office}を務め、戦は痛み分けに[終わった|終わり]",
				"戦では{polity}の{office}を務め、講和を[迎えた|迎え]"], "merit", m["tick"]), words)
		"war_begun":
			return _fill(_pick(t, ["国が割れ、{foe}との戦に[なった|なり]", "背いて立った{foe}と戦を[交えることになった|交え]",
				"国の半ばが{foe}として離れ、戦が[始まった|始まり]"], "war", m["tick"]), {"foe": (func() -> String: return _rival(t, m["foe"]))})
		"war_won":
			var years: int = m["years"]
			return _fill(_pick(t, ["{foe}との戦に[勝った|勝ち]" if years < 2 else "{years}年に及ぶ{foe}との戦に[勝った|勝ち]",
				"{foe}と戦い、これを[降した|降し]" if years < 2 else "{foe}と{years}年にわたって戦い、これを[降した|降し]",
				"{foe}との{years}年の戦を[勝ち抜いた|勝ち抜き]" if years >= 1 else "{foe}との戦を[勝ち抜いた|勝ち抜き]"],
				"won", m["tick"]), {"foe": (func() -> String: return _rival(t, m["foe"])), "years": years})
		"doctrine":
			return _say_doctrine(t, m)
		"uprising":
			return _pick(t, ["民の蜂起に[遭った|遭い]", "国じゅうの民が[立ち上がった|立ち上がり]",
				"怒れる民に[背かれた|背かれ]"], "uprising", m["tick"])
		"excommunication":
			var faith := GameState.get_organization(m["faith"])
			return _fill(_pick(t, ["家は{faith}から破門[された|され]", "{faith}に背いたとして、家ごと破門[された|され]",
				"{faith}は{house}を破門[した|し]"], "excommunication", m["tick"]), {"faith": faith.display_name if faith != null else "信仰", "house": (func() -> String: return _org(t, m["org"]))})
		"fate":
			return _say_fate(t, m)
		"deed":
			return _say_deed(t, m)
	return ""


static func _say_deed(t: Telling, m: Dictionary) -> String:
	var key: String = m["outcome"] if m["deed"] == "hunt" else m["deed"]
	var shapes: Array = {
		"slain": ["{what}を[討ち取った|討ち取り]", "{what}に挑み、これを[仕留めた|仕留め]", "人々を脅かしていた{what}を[倒した|倒し]"],
		"both": ["{what}を討ったが、みずからも[倒れた|倒れ]", "{what}と[相討ちになった|相討ちになり]"],
		"driven": ["{what}に手傷を負わせて[退けた|退け]", "町に迫る{what}を[追い返した|追い返し]"],
		"fell": ["{what}に挑んだが、[及ばなかった|及ばず]", "{what}を追って[敗れた|敗れ]"],
		"open": ["飢える{place}の民に倉を[開いた|開き]", "{place}の窮乏に、蓄えを残らず[分け与えた|分け与え]",
			"食に窮した{place}で、自らの倉の戸を[開け放った|開け放ち]"],
		"hoard": ["飢える{place}で穀を[買い占めた|買い占め]", "{place}の窮乏をよそに倉を[閉ざした|閉ざし]",
			"{place}の民が食に窮するなか、穀の値を[吊り上げた|吊り上げ]"],
		"stay": ["疫病の{place}に[踏みとどまった|踏みとどまり]", "疫病の{place}を離れず、病む民を[見舞った|見舞い]"],
		"flee": ["疫病の{place}を捨てて[逃れた|逃れ]", "疫病を恐れ、{place}の民を残して[去った|去り]"],
		"build": ["{place}に{what}を[築いた|築き]", "{place}に、いまも名の残る{what}を[築いた|築き]"],
	}.get(key, [])
	if bool((m["record"] as Dictionary).get("again", false)):
		key += "_again"
		shapes = ["{place}の飢えに、ふたたび倉を[開いた|開き]"] if m["deed"] == "open" \
			else ["{place}が飢えると、またも穀を[買い占めた|買い占め]"]
	if shapes.is_empty():
		return ""
	var what: String = m["what"]
	var lost := GameState.get_person(m["avenged"])
	if lost != null:
		what = "%s%sの仇、%s" % [ChronicleText.kin(lost, t.p), lost.given_name, what]
	return _fill(_pick(t, shapes, "deed_" + key, m["tick"]),
		{"what": what, "place": ("都" if m["capital"] else "") + m["place"]})


static func _say_marriage(t: Telling, m: Dictionary) -> String:
	var spouse := GameState.get_person(m["spouse"])
	var tick: int = m["tick"]
	var theirs: StringName = m["theirs"]
	t.known[spouse.person_id] = true
	var words := {"spouse": spouse.given_name, "house": (func() -> String: return _org(t, theirs)), "a": "妻" if t.p.sex == "m" else "夫",
		"b": "夫" if t.p.sex == "m" else "妻"}
	if m["moved"]:
		if t.p.sex == "f":
			return _fill(_pick(t, ["{house}の{spouse}に[嫁いだ|嫁ぎ]", "{house}に入り、{spouse}の妻と[なった|なり]",
				"{house}の{spouse}と結ばれ、その家の者と[なった|なり]", "{house}に嫁ぎ、{spouse}と[連れ添った|連れ添い]"],
				"marriage", tick), words)
		return _fill(_pick(t, ["{house}の{spouse}に婿入り[した|し]", "{house}に迎えられ、{spouse}の夫と[なった|なり]",
			"{house}の{spouse}と結ばれ、その家名を[名乗った|名乗り]"], "marriage", tick), words)
	if theirs == m["mine"]:
		var tie := ChronicleText.kin(spouse, t.p)
		words["tie"] = tie + "の" if tie == "いとこ" else "同じ家の"
		if GameState.get_organization(t.p.birth_house_org_id) == null:
			# Born to nobody's house, so nothing has yet said which this is.
			words["tie"] = _org(t, theirs) + "の"
		return _fill(_pick(t, ["{tie}{spouse}を{a}に[迎えた|迎え]", "{tie}{spouse}と夫婦に[なった|なり]",
			"{tie}{spouse}と[結ばれた|結ばれ]"], "marriage", tick), words)
	if GameState.get_organization(theirs) == null:
		# Born to nobody's house, and brought no name with them.
		return _fill(_pick(t, ["{spouse}を{a}に[迎えた|迎え]", "{spouse}と[結ばれた|結ばれ]", "{spouse}と夫婦に[なった|なり]"],
			"marriage", tick), words.merged({"spouse": spouse.full_name}, true))
	return _fill(_pick(t, ["{house}から{spouse}を{a}に[迎えた|迎え]", "{house}の{spouse}と[結ばれた|結ばれ]",
		"{house}の{spouse}と夫婦に[なった|なり]", "{house}の{spouse}を{a}と[した|し]"], "marriage", tick), words)


static func _say_founded(t: Telling, m: Dictionary) -> String:
	var tick: int = m["tick"]
	var body := GameState.get_organization(m["org"])
	var title := _title(m)
	if String(m["how"]) == "":
		var words := {"title": title}
		if _is_house(m["org"]):
			words["house"] = (func() -> String: return _org(t, m["org"]))
			if body.standing == Organization.Standing.RETAINER or body.liege_house_id != &"":
				return _fill(_pick(t, ["{house}の初代の{title}と[なった|なり]", "{house}の{title}として家の初めを[担った|担い]"],
					"founded", tick), words)
			var seat := _place(body.dynasty_seat_settlement_id)
			words["seat"] = "%sに拠って" % seat if seat != "" else ""
			return _fill(_pick(t, ["{seat}{house}を[興した|興し]", "{house}の初代の{title}として{seat}[立った|立ち]",
				"{seat}{house}の礎を[据えた|据え]"], "founded", tick), words)
		words["body"] = (func() -> String: return _org(t, m["org"]))
		return _fill(_pick(t, ["{body}の最初の{title}と[なった|なり]", "{body}の初代の{title}に[就いた|就き]",
			"{title}として{body}を[開いた|開き]"], "founded", tick), words)
	if not _is_house(m["org"]):
		var words := {"parent": (func() -> String: return _org(t, m["parent"])), "body": (func() -> String: return _org(t, m["org"])), "title": title}
		return _fill(_pick(t, ["{parent}を割って{body}を[興した|興し]", "{parent}から分かれた{body}の初代の{title}と[なった|なり]",
			"{parent}を離れ、{body}を[立ち上げた|立ち上げ]", "{parent}と袂を分かち、{body}を[率いた|率い]"],
			"founded", tick), words)
	var words := {"parent": (func() -> String: return _org(t, m["parent"])), "body": ""}
	var shapes: Array = []
	match String(m["how"]):
		"elopement":
			var love := GameState.get_person(m.get("spouse", &""))
			words["love"] = love.given_name if love != null else "相手"
			if love != null:
				t.known[love.person_id] = true
			shapes = ["身分違いの{love}と結ばれて{parent}を追われ、二人で{body}を[立てた|立て]",
				"{love}と添うために{parent}を捨て、{body}を[興した|興し]",
				"{parent}の許さぬ縁を選び、{love}とともに{body}を[名乗った|名乗り]",
				"{love}との身分を越えた縁組を咎められ、{parent}を出て{body}を[立てた|立て]"]
		"recognition":
			shapes = ["{parent}を出されたが、家格を惜しまれて{body}を立てることを[許された|許され]",
				"{parent}の籍を失いながら、{body}の名を[与えられた|与えられ]",
				"{parent}から切り離され、{body}の初代と[なった|なり]"]
		"unfit_heir":
			var head := _head_at(m["parent"], tick)
			words["head"] = (func() -> String: return _whom(t, head.person_id)) if head != null and head.person_id != t.p.person_id else "ときの当主"
			shapes = ["{head}の下に立つことを拒み、{parent}を割って{body}を[興した|興し]",
				"{head}に家は任せられぬと、{parent}を出て{body}を[立てた|立て]",
				"{head}と袂を分かち、{body}を[立てた|立て]"]
		_:
			var contest: Dictionary = m.get("contest", {})
			if not contest.is_empty():
				words["winner"] = (func() -> String: return _whom(t, contest["winner"]))
				shapes = ["家督を{winner}と争って敗れ、{parent}を去って{body}を[興した|興し]",
					"{winner}との跡目争いに敗れ、従う者を連れて{body}を[立てた|立て]",
					"跡目を{winner}に取られ、{parent}を割って{body}を[興した|興し]"]
			else:
				shapes = ["{parent}を離れて{body}を[興した|興し]", "{parent}から分かれ、{body}を[立てた|立て]",
					"{parent}を出て{body}の初代と[なった|なり]"]
	words["body"] = (func() -> String: return _org(t, m["org"]))
	return _fill(_pick(t, shapes, "branch", tick), words)


static func _say_seat(t: Telling, m: Dictionary) -> String:
	var tick: int = m["tick"]
	var org: StringName = m["org"]
	var words := {}
	var before := GameState.get_person(m["previous"])
	var loser := GameState.get_person(m["loser"])
	var again := false
	for held in t.p.role_history:
		if held.org_id == org and held.start_tick < tick:
			again = true
	words["seat"] = (func() -> String: return _seat(t, org, _title(m)))
	if loser != null:
		words["loser"] = (func() -> String: return _whom(t, m["loser"]))
		if m["severity"] == "disinheritance" and _is_house(org):
			return _fill(_pick(t, ["{loser}との争いの果てにこれを廃嫡し、{seat}と[なった|なり]",
				"{loser}を家から追って{seat}の座に[就いた|就き]",
				"{seat}の座を争い、{loser}を廃嫡に[追い込んだ|追い込み]"], "contest", tick), words)
		return _fill(_pick(t, ["{loser}との争いを制して{seat}と[なった|なり]", "{loser}を退けて{seat}の座に[就いた|就き]",
			"{seat}の座を{loser}と争い、これに[勝った|勝ち]", "{loser}と並んで名が挙がり、{seat}に[選ばれた|選ばれ]"],
			"contest", tick), words)
	if again:
		return _fill(_pick(t, ["ふたたび{seat}に[就いた|就き]", "{seat}に[返り咲いた|返り咲き]", "{seat}の座に[戻った|戻り]"],
			"again", tick), words)
	var tie := ChronicleText.kin(before, t.p) if before != null else ""
	if before == null:
		return _fill(_pick(t, ["{seat}に[就いた|就き]", "{seat}として[立った|立ち]", "初代の{seat}に[迎えられた|迎えられ]"
			if not _is_house(org) and t.titles.get(_title(m), &"") != org else "{seat}を[任された|任され]"], "first", tick), words)
	words["before"] = (func() -> String: return _whom(t, m["previous"]))
	if tie != "":
		return _fill(_pick(t, ["{before}の跡を継いで{seat}と[なった|なり]", "{before}から{seat}の座を[受け継いだ|受け継ぎ]",
			"{before}に代わって{seat}と[なった|なり]", "{before}の後に{seat}として[立った|立ち]"], "inherit", tick), words)
	if _is_house(org):
		return _fill(_pick(t, ["{before}の後を受けて{seat}と[なった|なり]", "{seat}の座を[継いだ|継ぎ]",
			"{before}に代わって{seat}に[就いた|就き]"], "inherit", tick), words)
	if int(m["claimants"]) > 1:
		return _fill(_pick(t, ["{seat}に[選ばれた|選ばれ]", "{claimants}人のなかから{seat}に[選ばれた|選ばれ]",
			"{before}の後任として{seat}に[推された|推され]"], "chosen", tick), words.merged({"claimants": m["claimants"]}))
	return _fill(_pick(t, ["{seat}に[就いた|就き]", "{before}の後を受けて{seat}と[なった|なり]",
		"{seat}に[迎えられた|迎えられ]"], "chosen", tick), words)


static func _say_seat_end(t: Telling, m: Dictionary) -> String:
	var tick: int = m["tick"]
	var years: int = m["years"]
	var words := {"org": (func() -> String: return _org(t, m["org"])), "title": m["title"], "years": years,
		"by": (func() -> String: return _org(t, m["by"])) if m["by"] != &"" else ""}
	var tail := ""
	if m.has("fate") and (m["fate"] as Dictionary)["fate"] == String(Aftermath.RETIRED_HOME):
		tail = "、家に[退いた|退き]"
	match String(m["why"]):
		"dissolved":
			var said := _fill(_pick(t, ["{org}が倒れ、{title}の座を[追われた|追われ]", "{years}年守った{org}が倒れ、座を[失った|失い]"
				if years >= 3 else "{org}が倒れ、その座を[失った|失い]", "{org}は倒れ、その最後の{title}と[なった|なり]"],
				"fall", tick), words)
			if tail != "" and not said.ends_with("[なった|なり]"):
				# "座を追われ、家に退いた".
				said = _closed(said, true) + tail.trim_prefix("、")
			return said
		"overturned":
			return _fill(_pick(t, ["{by}の起こした政変で{title}の座を[追われた|追われ]" if m["by"] != &"" else "政変で{title}の座を[追われた|追われ]",
				"政変に遭い、{org}の{title}を[降ろされた|降ろされ]", "国のかたちが覆り、{title}の座を[失った|失い]"],
				"fall", tick), words)
		"disinherited":
			return ""
	words["seat"] = (func() -> String: return _seat(t, m["org"], m["title"]))
	return _fill(_pick(t, ["{seat}を[退いた|退き]", "{seat}の座を[譲った|譲り]", "{years}年務めた{seat}の座を[降りた|降り]"
		if years >= 2 else "{seat}の座を[降りた|降り]"], "left", tick), words)


static func _say_lost(t: Telling, m: Dictionary) -> String:
	var tick: int = m["tick"]
	var org := GameState.get_organization(m["org"])
	if org == null:
		return ""
	var words := {"seat": (func() -> String: return _seat(t, m["org"], org.leadership_title)), "winner": (func() -> String: return _whom(t, m["winner"]))}
	if m["severity"] == "disinheritance":
		var end := "廃嫡[された|され]" if _is_house(m["org"]) else "追放[された|され]"
		return _fill(_pick(t, ["{seat}の座を{winner}と争って敗れ、" + end, "{winner}との争いに敗れて" + end,
			"{seat}の座を望んで{winner}に敗れ、" + end], "lost", tick), words)
	if m["severity"] == "departure":
		return _fill(_pick(t, ["{seat}の座を{winner}と争って敗れ、[去った|去り]", "{winner}に敗れ、その下を[離れた|離れ]",
			"{seat}の座を逃し、{winner}のもとを[去った|去り]"], "lost", tick), words)
	return _fill(_pick(t, ["{seat}の座に名が挙がったが、{winner}に[譲った|譲り]", "{winner}と{seat}の座を争い、身を[引いた|引き]",
		"{seat}の座を望んだが、{winner}に[決まった|決まり]"], "lost", tick), words)


static func _say_coup(t: Telling, m: Dictionary) -> String:
	var tick: int = m["tick"]
	var with := GameState.get_organization(m["with"])
	var words := {"with": (func() -> String: return _org(t, m["with"])) if with != null else "同志", "old": (func() -> String: return _rival(t, m["polity"]))}
	if m["how"] == "civil_war":
		words["new"] = (func() -> String: return _rival(t, m["org"]))
		return _fill(_pick(t, ["{old}に背き、{new}の旗頭に[立った|立ち]", "{with}を率いて{old}を離れ、{new}を[称した|称し]",
			"国を割って{new}を立て、{old}に戦を[挑んだ|挑み]"], "coup", tick), words)
	if m["how"] == "regime":
		return _fill(_pick(t, ["{with}を率いて{old}の政を[覆した|覆し]", "{with}の力で政変を起こし、{old}を[改めた|改め]",
			"{with}を後ろ盾に、{old}の実権を[奪った|奪い]"], "coup", tick), words)
	return _fill(_pick(t, ["{with}を率いて{old}を[倒した|倒し]", "{with}の先頭に立ち、{old}を[滅ぼした|滅ぼし]",
		"{with}の長として{old}に引導を[渡した|渡し]"], "coup", tick), words)


static func _say_office(t: Telling, m: Dictionary) -> String:
	var tick: int = m["tick"]
	var polity := GameState.get_organization(m["polity"])
	var years: int = m["years"]
	var words := {"polity": (func() -> String: return _org(t, m["polity"])), "office": ChronicleText.office(m["office"], polity), "years": years}
	var over: bool = int(m["end"]) >= 0
	if m["office"] == "regent":
		if over and years >= 3:
			return _fill(_pick(t, ["{polity}の摂政となり、{years}年のあいだ政を[執った|執り]", "{polity}の摂政に立ち、{years}年その任に[あった|あり]",
				"摂政に迎えられ、{years}年にわたって{polity}を[動かした|動かし]"], "regent", tick), words)
		return _fill(_pick(t, ["{polity}の摂政と[なった|なり]", "{polity}の摂政に立ち、政を[預かった|預かり]",
			"摂政として{polity}の政を[執った|執り]"], "regent", tick), words)
	if over and years >= 6:
		return _fill(_pick(t, ["{polity}の{office}に任じられ、以後{years}年[務めた|務め]", "{polity}に{office}として召され、{years}年[仕えた|仕え]",
			"{polity}の{office}となり、{years}年その職に[あった|あり]", "{office}に任じられ、{years}年のあいだ{polity}を[支えた|支え]"],
			"office", tick), words)
	return _fill(_pick(t, ["{polity}の{office}に[任じられた|任じられ]", "{polity}の{office}の職に[就いた|就き]",
		"{office}として{polity}に[仕えた|仕え]", "{polity}に{office}として[召された|召され]"], "office", tick), words)


static func _say_intrigue(t: Telling, m: Dictionary) -> String:
	var tick: int = m["tick"]
	var words := {"foe": (func() -> String: return _org(t, m["foe"])), "polity": (func() -> String: return _org(t, m["polity"])), "why": ""}
	# A second attempt on the same house is a second one, and not the first told twice.
	var tried := "tried %s" % m["foe"]
	words["again"] = "ふたたび" if t.told.has(tried) else ""
	if m["attacking"]:
		t.told[tried] = 0
	var kind := String(m["motive"])
	var since: int = m["since"]
	if kind != "" and kind != "ambition" and m["attacking"] and tick - since >= 2 * SimConfig.TICKS_PER_YEAR:
		var ago := _years(since, tick)
		var what := Grudges.kind_label(kind)
		if int(m["generations"]) >= 1:
			words["why"] = "%d代前の%sに始まる遺恨を抱いて" % [m["generations"], what]
		elif ago <= 40:
			words["why"] = "%d年前の%sを恨み、" % [ago, what]
		else:
			words["why"] = "%sの%sを忘れず、" % [ChronicleText.year(since), what]
	if m["won"]:
		if not m["attacking"]:
			return _fill(_pick(t, ["政争を仕掛けてきた{foe}を[返り討ちにした|返り討ちにし]", "{foe}に陥れられかけたが、逆にこれを[追い落とした|追い落とし]",
				"{foe}の企みを見抜き、かえって{foe}を[失脚させた|失脚させ]"], "intrigue", tick), words)
		return _fill(_pick(t, ["{why}{foe}に政争を仕掛け、これを[追い落とした|追い落とし]", "{why}宮廷で{foe}を[失脚させた|失脚させ]",
			"{why}{foe}を陥れ、その力を[削いだ|削ぎ]"], "intrigue", tick), words)
	var cost := ""
	var office := String(m["office"])
	if office != "":
		cost = "%sの職を" % ChronicleText.office(office, GameState.get_organization(m["polity"]))
	if (m["lost"] as Array).has("retired"):
		cost = "%s家の長の座も[失った|失い]" % (cost.trim_suffix("を") + "も" if cost != "" else "").replace("もも", "も") \
			if cost != "" else "家の長の座を[追われた|追われ]"
	elif cost != "":
		cost += "[解かれた|解かれ]"
	else:
		# Said of the last quarrel already, it is said of the next in other words.
		cost = "面目を[失った|失い]" if t.told.get("stain", 0) == 1 else "家名に傷を[負った|負い]"
		t.told["stain"] = 1 - int(t.told.get("stain", 0))
	words["cost"] = cost
	if m["attacking"]:
		return _fill(_pick(t, ["{why}{again}{foe}を陥れようとして逆に敗れ、{cost}", "{again}{foe}に仕掛けた政争に敗れ、{cost}",
			"{again}{foe}を追い落とそうとした企てが破れ、{cost}"], "defeat", tick), words)
	return _fill(_pick(t, ["{foe}との政争に敗れ、{cost}", "{foe}に陥れられ、{cost}", "{foe}の仕掛けた政争に屈し、{cost}"],
		"defeat", tick), words)


static func _say_rising(t: Telling, m: Dictionary) -> String:
	var tick: int = m["tick"]
	var words := {"from": (func() -> String: return _org(t, m["from"])) if m["from"] != &"" else "", "place": m["place"]}
	var shapes: Array = []
	match String(m["reason"]):
		"revolt":
			shapes = ["主家の{from}に背いて{place}を[奪った|奪い]", "仕えてきた{from}に刃を向け、{place}を[手にした|手にし]",
				"主家の{from}から{place}を奪い、家を貴族の列に[加えた|加え]"]
			if String(m["place"]) == "":
				shapes = ["主家の{from}に背き、家を貴族の列に[加えた|加え]", "仕えてきた{from}を凌ぎ、貴族に[列した|列し]"]
		"inheritance":
			shapes = ["主家の{from}を血筋のうえから呑み込み、その領を[継いだ|継ぎ]", "婚姻を重ねた末に主家の{from}に[取って代わった|取って代わり]",
				"主家の{from}の跡を収め、貴族に[列した|列し]"]
		"patronage":
			shapes = ["{from}の取り上げられた{place}を与えられ、貴族に[列した|列し]", "主家の引き立てで{place}を[得た|得]",
				"新しい世の主に取り立てられ、{place}の領主と[なった|なり]"]
		"succession_of_service":
			shapes = ["主のいなくなった{place}を引き継ぎ、領主と[なった|なり]", "絶えた主家に代わって{place}を[治めた|治め]",
				"主家の最後を見届け、{place}の新しい領主と[なった|なり]"]
		_:
			shapes = ["家を貴族の列に[引き上げられた|引き上げられ]", "諸家が数を減らすなかで、貴族に[列せられた|列せられ]"]
	return _fill(_pick(t, shapes, "rising", tick), words)


static func _say_doctrine(t: Telling, m: Dictionary) -> String:
	var d := Doctrines.get_doctrine(m["doctrine"])
	if d == null:
		return ""
	var words := {"work": m["work"], "name": d.name, "teacher": ""}
	var teacher := GameState.get_person(m["teacher"])
	if m["first"]:
		return _fill(_pick(t, ["{work}を著し、{name}を[唱えた|唱え]", "{work}によって{name}という教えを世に[問うた|問い]",
			"{name}を説く{work}を[著した|著し]"], "doctrine", m["tick"]), words)
	if teacher != null and teacher.person_id != t.p.person_id:
		words["teacher"] = "%sの教えを継いで" % _whom(t, teacher.person_id)
	return _fill(_pick(t, ["{teacher}{work}を書き、{name}を[説き直した|説き直し]", "{teacher}{name}を深める{work}を[残した|残し]",
		"{teacher}{work}で{name}に新しい向きを[加えた|加え]"], "doctrine", m["tick"]), words)


static func _say_fate(t: Telling, m: Dictionary) -> String:
	match String(m["fate"]):
		"taken_in":
			return "%sに引き取られ、その名を[名乗った|名乗り]" % _org(t, m["org"])
		"commoner":
			return _pick(t, ["家名を捨てて市井に[下った|下り]", "引き取る家もなく、市井に[下った|下り]"], "fate", m["tick"])
		"retired_home":
			return "%sに[退いた|退き]" % _org(t, m["org"])
	return ""


# --------------------------------------------------------------------- family

## Spouses, children, and whichever child went furthest.
static func _family(t: Telling, body: Array[Dictionary]) -> String:
	var p := t.p
	if p.age_years(SimClock.current_tick) < 20:
		return ""
	var told_match := false
	for m in body:
		if m["kind"] == "marriage" or m.has("spouse"):
			told_match = true
	var spouse := _main_spouse(p)
	var children := GameState.children_of(p.person_id, false)
	if children.is_empty():
		if p.is_alive() or spouse == null:
			return ""
		return _pick(t, ["子はなかった。", "子には恵まれなかった。", "子を残すことはなかった。"], "childless", p.birth_tick)
	var words := {"n": _count(children.size()), "with": "", "parent": "父" if p.sex == "m" else "母"}
	if spouse != null and not told_match and not t.known.has(spouse.person_id):
		var house := GameState.get_organization(spouse.birth_house_org_id)
		words["with"] = func() -> String:
			t.known[spouse.person_id] = true
			if house == null or house.org_id == p.birth_house_org_id:
				return "%sとのあいだに" % spouse.given_name
			return "%sの出の%sとのあいだに" % [_org(t, house.org_id), spouse.given_name]
	var best: NotableIndividual = null
	var glory := ""
	var most := 0.0
	for c in children:
		var found := _glory(t, c)
		if float(found[0]) > most:
			most = found[0]
			best = c
			glory = found[1]
	var lost := 0
	var end := p.death_tick if not p.is_alive() else SimClock.current_tick
	for c in children:
		if not c.is_alive() and c.death_tick < end:
			lost += 1
	if best != null and most >= 5.0 and not t.known.has(best.person_id):
		words["child"] = ("娘の" if best.sex == "f" else "息子の") + best.given_name
		words["glory"] = glory
		t.known[best.person_id] = true
		if children.size() == 1:
			return _fill(_pick(t, ["{with}一人の子をもうけ、その子{child}はのちに{glory}となった。",
				"ただ一人の子の{given}は、のちに{glory}となった。"], "family", p.birth_tick), words.merged({"child": best.given_name, "given": best.given_name}, true))
		return _fill(_pick(t, ["{with}{n}の子をもうけ、うち{child}はのちに{glory}となった。",
			"{n}の子の{parent}で、{child}はのちに{glory}となった。",
			"子は{n}。{child}は、のちの{glory}である。"], "family", p.birth_tick), words)
	if lost >= 2 and lost == children.size():
		return _fill(_pick(t, ["{with}{n}の子をもうけたが、そのすべてに先立たれた。", "{n}の子は、みな先に逝った。"],
			"family", p.birth_tick), words)
	if lost >= 2:
		words["lost"] = _count(lost)
		return _fill(_pick(t, ["{with}{n}の子をもうけ、うち{lost}に先立たれた。", "{n}の子のうち{lost}を、先に見送った。",
			"子は{n}あったが、{lost}は先に世を去った。"], "family", p.birth_tick), words)
	return _fill(_pick(t, ["{with}{n}の子をもうけた。", "{with}{n}の子があった。", "{n}の子の{parent}である。"],
		"family", p.birth_tick), words)


static func _count(n: int) -> String:
	return "一人" if n == 1 else "%d人" % n


static func _main_spouse(p: NotableIndividual) -> NotableIndividual:
	for id in p.spouse_ids:
		var s := GameState.get_person(id)
		if s != null:
			for child_id in p.children_ids:
				if s.children_ids.has(child_id):
					return s
	return GameState.get_person(p.spouse_ids[0]) if not p.spouse_ids.is_empty() else null


## How far somebody went: [how much it counts, what they became].
static func _glory(t: Telling, c: NotableIndividual) -> Array:
	var best := [0.0, ""]
	for r in c.role_history:
		var org := GameState.get_organization(r.org_id)
		if org == null:
			continue
		var count := 9.0 if org.kind == Organization.OrgKind.POLITICAL_SYSTEM else \
			(3.0 if org.kind == Organization.OrgKind.HOUSE else 6.0)
		if org.kind == Organization.OrgKind.HOUSE and org.org_id != c.birth_house_org_id and org.origin_event_id != &"" \
				and r.start_tick == org.founding_tick:
			count = 5.5
		if count > float(best[0]):
			best = [count, "%sの%s" % [org.formal_name() if not t.known.has(org.org_id) else org.display_name, r.title]]
	for record: Dictionary in c.office_history:
		if 5.0 > float(best[0]):
			var polity := GameState.get_organization(StringName(record.get("polity", "")))
			if polity != null:
				best = [5.0, "%sの%s" % [polity.formal_name(), ChronicleText.office(String(record["office"]), polity)]]
	for entry: Array in Doctrines.works_of(c.person_id):
		if 7.0 > float(best[0]):
			best = [7.0, "%sの著者" % String((entry[1] as Dictionary).get("work", ""))]
	return best


# ------------------------------------------------------------------ the ending

static func _ending(t: Telling) -> String:
	var p := t.p
	var now := SimClock.current_tick
	var age := p.age_years(now)
	var main := _seat_at_the_end(p)
	if p.is_alive():
		var words := {"age": age, "year": ChronicleText.year(now)}
		if main == null:
			return _fill(_pick(t, ["いま{age}歳になる。", "{year}のいま、{age}歳である。", "いまも存命で、{age}歳を数える。"],
				"living", p.birth_tick), words)
		words["years"] = _years(main.start_tick, now)
		words["seat"] = (func() -> String: return _seat(t, main.org_id, main.title))
		if int(words["years"]) < 1:
			return _fill(_pick(t, ["いま{age}歳、{seat}となって日が浅い。", "{year}のいま{age}歳、{seat}に就いたばかりである。"],
				"living", p.birth_tick), words)
		return _fill(_pick(t, ["いま{age}歳、{seat}の座にあって{years}年になる。", "{year}のいま{age}歳、なお{seat}の座にある。",
			"{seat}を務めて{years}年、いま{age}歳である。"], "living", p.birth_tick), words)
	var e := HistoryLog.find_event(p.death_event_id)
	var facts: Dictionary = e.payload if e != null else {}
	var year := ChronicleText.year(p.death_tick)
	var words := {"age": age, "year": "同じ年" if t.last > p.birth_tick
		and ChronicleText.year_of(t.last) == ChronicleText.year_of(p.death_tick) else year}
	t.last = p.death_tick
	if bool(facts.get("assassinated", false)):
		return _fill(_pick(t, ["{year}、凶刃に倒れた。{age}歳であった。", "{year}、{age}歳で何者かの手にかかった。",
			"その最期は{year}、凶刃によるものであった。{age}歳。"], "end", p.death_tick), words)
	if bool(facts.get("killed_in_battle", false)):
		return _fill(_pick(t, ["{year}、戦場に散った。{age}歳であった。", "{year}、{age}歳で討ち死にした。",
			"最期は{year}の戦場である。{age}歳であった。"], "end", p.death_tick), words)
	if bool(facts.get("executed", false)):
		# Whoever led the losing side of a war is put to death with it, so the war and
		# the state end here too.
		var foe := _who_won(String(facts.get("war_id", "")), main.org_id if main != null else e.subject_org_id)
		words["foe"] = (func() -> String: return "敵" if foe == &"" or t.known.has(foe) else _rival(t, foe))
		return _fill(_pick(t, ["{year}、{foe}との戦に敗れて国は滅び、捕らえられて処刑された。{age}歳であった。",
			"{foe}に敗れて国を失い、{year}、{age}歳で処刑された。",
			"{year}、国は{foe}の前に滅んだ。捕らえられ、{age}歳で処刑された。"], "end", p.death_tick), words)
	# Somebody whose last fight has just been told of need not be told of as going to it.
	var told_already: bool = facts.get("cause", "") == "beast" and (t.told.has("deed_fell") or t.told.has("deed_both"))
	words["times"] = "" if told_already else ChronicleText.death_times(String(facts.get("cause", "")), p.death_tick, p.person_id)
	if main != null:
		words["years"] = _years(main.start_tick, p.death_tick)
		words["title"] = main.title
		if int(words["years"]) >= 3:
			words["seat"] = (func() -> String: return _seat(t, main.org_id, main.title))
			return _fill(_pick(t, ["{seat}の座にあること{years}年、{times}{year}に{age}歳で没した。",
				"{times}{year}、{age}歳で世を去った。{seat}を務めて{years}年であった。",
				"{years}年にわたって{seat}を務め、{times}{year}に{age}歳で没した。",
				"{times}{year}没。{seat}として{years}年、{age}歳の生涯であった。",
				"{year}、{times}{seat}のまま{age}歳で世を去った。"], "end", p.death_tick), words)
		return _fill(_pick(t, ["その座にあること幾ばくもなく、{times}{year}に{age}歳で没した。",
			"{times}{year}、{title}のまま{age}歳で世を去った。",
			# Only against something gained in the sentence before. And who died of what they
			# did in it dies because of it, not in spite.
			("" if t.tone <= 0 or String(facts.get("cause", "")) in ["beast", "vigil"] else "だが") + "{times}{year}、{age}歳で没した。"],
			"end", p.death_tick), words)
	return _fill(_pick(t, ["{times}{year}、{age}歳で没した。", "{times}{year}に世を去った。{age}歳であった。",
		"{times}{year}没。{age}歳であった。", "{year}、{times}{age}歳の生涯を閉じた。"], "end", p.death_tick), words)


## Who won a war that a body lost.
static func _who_won(war_id: String, loser: StringName) -> StringName:
	for e in LifeIndex.events_of_house(loser):
		if e.event_type == HistoryEvent.EventType.CONFLICT_RESOLVED and String(e.payload.get("war_id", "")) == war_id:
			return StringName(e.payload.get("winner", ""))
	return &""


## The seat somebody died in, or holds now: a state's first, a family's last.
static func _seat_at_the_end(p: NotableIndividual) -> RoleTenure:
	var best: RoleTenure = null
	for t in p.role_history:
		if not (t.is_current() if p.is_alive() else t.end_event_id == p.death_event_id):
			continue
		if best == null or _rank_of_seat(t) > _rank_of_seat(best):
			best = t
	return best


static func _rank_of_seat(t: RoleTenure) -> int:
	return 2 if _is_state(t.org_id) else (0 if _is_house(t.org_id) else 1)


static func _afterwards(t: Telling, m: Dictionary) -> String:
	var p := t.p
	var tick: int = m["tick"]
	match String(m["kind"]):
		"succeeded":
			var words := {"winner": (func() -> String: return _whom(t, m["winner"])), "seat": (func() -> String: return _seat(t, m["org"],
				GameState.get_organization(m["org"]).leadership_title))}
			if m["loser"] != &"" and m["loser"] != p.person_id:
				words["loser"] = (func() -> String: return _whom(t, m["loser"]))
				return _fill(_pick(t, ["その跡は{winner}と{loser}が争い、{winner_again}が継いだ。", "死後、{loser}を退けて{winner}が{seat}となった。",
					"跡目には{winner}と{loser}の名が挙がり、{winner_again}に決まった。"], "after", tick), words.merged({"winner_again": GameState.get_person(m["winner"]).given_name}))
			return _fill(_pick(t, ["跡は{winner}が継いだ。", "{seat}の座は{winner}に移った。", "その跡には{winner}が立った。",
				"{winner}が後を継いだ。"], "after", tick), words)
		"ended":
			var house := GameState.get_organization(m["org"])
			var years := _years(p.death_tick, tick)
			var words := {"house": (func() -> String: return _org(t, m["org"])), "year": ChronicleText.year(tick), "years": years,
				"age": _years(house.founding_tick, tick)}
			if years <= 3:
				return _fill(_pick(t, ["これをもって{house}は絶えた。", "{house}は{age}年でその歴史を閉じた。", "継ぐ者はなく、{house}はここに絶えた。"],
					"extinct", tick), words)
			return _fill(_pick(t, ["継ぐ者のないまま、{house}は{year}に絶えた。", "{house}に次の長は立たず、{years}年後に絶えた。",
				"{house}はその後{years}年で絶え、最後の長として名が残る。"], "extinct", tick), words)
		"great":
			var words := {"title": m["title"], "text": as_it_turned_out(m), "years": _years(p.death_tick, tick) if not p.is_alive() else 0}
			if p.is_alive() or int(words["years"]) < 1:
				return _fill(_pick(t, ["「{title}」として史に名を刻む。{text}", "世は「{title}」と称えた。{text}"], "great", tick), words)
			return _fill(_pick(t, ["没後{years}年、「{title}」として史に名を刻まれた。{text}", "{years}年ののち、史家はその名を「{title}」として記した。{text}",
				"後の世は「{title}」と呼ぶ。{text}"], "great", tick), words)
	return ""


## What a great is remembered for was written down when they were recognised, of a
## state or a faith that was standing then. Read later, it goes on to what became
## of it. Whoever quotes it to a reader of today asks here; what is told under the
## year of the judgement itself keeps the words of that day.
static func as_it_turned_out(great: Dictionary) -> String:
	var text := _as_counted_now(great["text"])
	var basis: Array = great.get("basis", [])
	var began := HistoryLog.find_event(StringName(basis[0])) if not basis.is_empty() else null
	var work := GameState.get_organization(began.subject_org_id) if began != null else null
	if work == null:
		return text
	var then := RegEx.create_from_string("([0-9]+)年を経てなお(続|根付)いている").search(text)
	if then == null:
		return text
	var became := "%d年を経たいまも%sいている" % [_years(work.founding_tick, SimClock.current_tick), then.get_string(2)]
	if work.dissolved_tick >= 0:
		became = "%s年を経てなお%sき、%sに%s" % [then.get_string(1), then.get_string(2), ChronicleText.year(work.dissolved_tick),
			"倒れた" if work.kind == Organization.OrgKind.POLITICAL_SYSTEM else "絶えた"]
	return text.replace(then.get_string(), became)


## A judgement written down before the counting was put right says 「4の思想」 where
## one written now says 「4つの思想」. The record keeps its words; the reader gets
## today's. つ counts to nine.
static func _as_counted_now(text: String) -> String:
	return RegEx.create_from_string("(?<![0-9])([1-9])の思想").sub(text, "$1つの思想", true)


static func _known_as(t: Telling, after: Array[Dictionary]) -> String:
	var word := epithet_word(t.p.person_id)
	if word == "":
		return ""
	for m in after:
		if m["kind"] == "great" and m["title"] == word:
			return ""
	return _fill(_pick(t, ["世に「{name}」と呼ばれる。", "人は「{name}」と呼んだ。", "「{name}」の名で語られる。",
		"いまに伝わる名は「{name}」。"], "known", t.p.birth_tick), {"name": epithet_of(t.p.person_id)})


# ---------------------------------------------------------------- plain lives

## Somebody who never held a seat: whose child they were, whom they married, and
## the one near to them the histories know, if there is one.
static func _plain_life(p: NotableIndividual) -> String:
	var t := Telling.new()
	t.p = p
	t.who = p.person_id
	t.last = p.birth_tick
	var line := _parentage(t)
	var match_text := ""
	var spouse := _main_spouse(p)
	var children := GameState.children_of(p.person_id, false)
	var moments := moments_of(p)
	var wed := {}
	for m in moments:
		if m["kind"] == "marriage" and spouse != null and m["spouse"] == spouse.person_id:
			wed = m
	# Which house that leaves them in, for the reader; and how they came to be in
	# another, if they did.
	var left_in: StringName = p.birth_house_org_id
	if not wed.is_empty() and wed["moved"]:
		left_in = wed["theirs"]
	var removal := {}
	var elsewhere := false
	var last_house := GameState.get_organization(p.house_org_id)
	# Old records put the dead into houses founded after them; nobody joined those.
	if last_house != null and last_house.org_id != left_in and left_in != &"" \
			and (p.is_alive() or last_house.founding_tick <= p.death_tick):
		removal = _move_into(p.house_org_id, moments)
		elsewhere = removal.is_empty()
	var move_text := ""
	var moved_first: bool = not removal.is_empty() and not wed.is_empty() and removal["tick"] < wed["tick"]
	if moved_first:
		move_text = _tell_move(t, removal)
	if not wed.is_empty():
		match_text = "%s、%s" % [ChronicleText.year(wed["tick"]), _say_marriage(t, wed)]
		t.last = wed["tick"]
	if not removal.is_empty() and not moved_first:
		move_text = _tell_move(t, removal)
	elif elsewhere:
		# The record does not say when.
		move_text = "のち、%sの者となった。" % _org(t, p.house_org_id)
	var kids := ""
	if not children.is_empty():
		kids = "%d人の子を[もうけた|もうけ]" % children.size() if children.size() > 1 else "一人の子を[もうけた|もうけ]"
	var first := ""
	var died := not p.is_alive()
	var age := p.age_years(SimClock.current_tick)
	var year := ChronicleText.year(p.birth_tick)
	if line == "":
		var house := GameState.get_organization(p.birth_house_org_id if p.birth_house_org_id != &"" else p.house_org_id)
		first = "%sに生まれ、%s" % [year, "国の興る前から%sにあった。" % house.formal_name() if house != null else "国の興りを見た。"]
	elif match_text == "" and move_text == "" and died and p.deeds.is_empty():
		return _tell_plain_end(t, line, year)
	else:
		first = _pick(t, ["%s。%sの生まれ。" % [line, year], "%sの生まれで、%sにあたる。" % [year, line],
			"%sとして%sに生まれた。" % [line, year]], "plain", p.birth_tick)
	var second := ""
	if match_text != "":
		second = _closed(match_text, kids != "") + (_closed(kids, false) if kids != "" else "")
	var third := _near_to(t, children)
	# The one thing they did, which is worth more than whose spouse they were. In
	# its place among the rest, if the rest leaves it one.
	var before_all := ""
	for m in moments:
		if m["kind"] != "deed":
			continue
		var done := "%s、%s" % [ChronicleText.year(m["tick"]), _closed(_say(t, m), false)]
		var earliest: int = mini(int(wed.get("tick", 1 << 40)), int(removal.get("tick", 1 << 40)))
		if int(m["tick"]) < earliest:
			before_all = done
			third = ""
		elif not moved_first and not removal.is_empty() and int(m["tick"]) < int(removal["tick"]):
			second += done
			third = ""
		else:
			third = done
	var last := ""
	if died:
		last = _pick(t, ["%d歳で没した。", "%d歳で世を去った。", "没したのは%d歳のときである。"], "plain_end", p.death_tick) % age
		if not (t.told.has("deed_fell") or t.told.has("deed_both")):
			last = ChronicleText.death_times(_cause_of(p), p.death_tick, p.person_id) + last
	else:
		last = "まだ生まれて間もない。" if age < 1 \
			else _pick(t, ["いま%d歳になる。", "いまも存命で、%d歳。"], "plain_end", p.birth_tick) % age
	second = before_all + (move_text + second if moved_first else second + move_text)
	# The match goes before the end does, if somebody's names are that long; but not
	# if it is what says how they came by theirs.
	var out := first + second + third + last
	if out.length() <= PLAIN_LENGTH or third == "" or not p.deeds.is_empty():
		return out
	return first + (second if move_text != "" else third) + last


## The last thing that brought somebody into a house.
static func _move_into(house: StringName, moments: Array[Dictionary]) -> Dictionary:
	for i in range(moments.size() - 1, -1, -1):
		var m := moments[i]
		if (m["kind"] == "marriage" and m["moved"] and m["theirs"] == house) \
				or (m["kind"] in ["moved", "fate"] and m["org"] == house):
			return m
	return {}


static func _tell_move(t: Telling, m: Dictionary) -> String:
	var said := _say(t, m)
	if said == "":
		return ""
	var year := ChronicleText.year(m["tick"])
	if t.last > t.p.birth_tick:
		year = "同じ年" if ChronicleText.year_of(t.last) == ChronicleText.year_of(m["tick"]) else "のち" + year
	t.last = m["tick"]
	return "%s、%s" % [year, _closed(said, false)]


static func _cause_of(p: NotableIndividual) -> String:
	var e := HistoryLog.find_event(p.death_event_id)
	return String(e.payload.get("cause", "")) if e != null else ""


## Somebody who died without marrying.
static func _tell_plain_end(t: Telling, line: String, year: String) -> String:
	var p := t.p
	var age := p.age_years(SimClock.current_tick)
	var words := {"line": line, "year": year, "age": age,
		"times": ChronicleText.death_times(_cause_of(p), p.death_tick, p.person_id)}
	if age < 1:
		return "{line}として{year}に生まれ、一年を待たずに世を去った。".format(words)
	if age < SimConfig.ADULT_AGE_YEARS:
		return _fill(_pick(t, ["{line}として{year}に生まれ、{times}{age}歳で世を去った。", "{line}。{times}{age}歳で亡くなった。",
			"{year}に{line}として生まれたが、{times}{age}歳で短い生涯を閉じた。"], "plain", p.death_tick), words)
	return _fill(_pick(t, ["{line}として{year}に生まれ、{times}{age}歳で没した。", "{line}。{year}に生まれ、独り身のまま{age}歳で世を去った。",
		"{year}の生まれで、{line}。生涯伴侶を持たず、{times}{age}歳で没した。"], "plain", p.death_tick), words)


## The one relation by whom somebody of no office is remembered.
static func _near_to(t: Telling, children: Array[NotableIndividual]) -> String:
	var p := t.p
	var best: NotableIndividual = null
	var most := 4.9
	var glory := ""
	var near: Array[NotableIndividual] = children.duplicate()
	for id in p.spouse_ids:
		var s := GameState.get_person(id)
		if s != null:
			near.append(s)
	for q in near:
		var found := _glory(t, q)
		if float(found[0]) > most:
			most = found[0]
			best = q
			glory = found[1]
	if best == null:
		return ""
	var tie := ChronicleText.kin(p, best)
	return "%sの%s%sの%sである。" % ["のち" if children.has(best) else "", glory, best.given_name, tie] \
		if children.has(best) else "%s%sは、%sとなった人である。" % ["夫" if best.sex == "m" else "妻", best.given_name, glory]


# ==================================================================== families

## The house a house came out of, or &"" for one that came out of none. The record
## hangs every great house of the first day under the first of them, so that the
## lineage has one root, and every household in service then under its lord. Neither
## is a branch of what it hangs from: that is one of the same 氏 that left it since.
static func parent_house_of(house: Organization) -> StringName:
	if house == null or house.kind != Organization.OrgKind.HOUSE or house.founding_tick <= 0:
		return &""
	var parent := GameState.get_organization(house.parent_org_id)
	return parent.org_id if parent != null and parent.uji_id == house.uji_id else &""


## What happened to a family, oldest first, one entry for each turn: the same
## for the 家伝 and for the 経歴 of the house.
static func moments_of_house(id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var house := GameState.get_organization(id)
	if house == null:
		return out
	var standing := house.standing
	var before: StringName = &""       # the house the throne of each state was in
	var thrones := {}
	for e in LifeIndex.events_of_house(id):
		var p := e.payload
		match e.event_type:
			HistoryEvent.EventType.FOUNDING, HistoryEvent.EventType.SCHISM:
				var founded: Dictionary = p.get("organization", {})
				if StringName(founded.get("org_id", "")) == id:
					standing = Organization.Standing.values()[maxi(0, Organization.STANDING_NAMES.values().find(
						String(founded.get("standing", "NOBLE"))))]
					out.append({"kind": "founded", "tick": e.tick, "event": e, "standing": standing,
						"tier": int(founded.get("rank_tier", 0)), "how": String(p.get("schism_kind", "")),
						"leader": StringName(founded.get("leader_person_id", "")),
						"parent": parent_house_of(house),
						"liege": StringName(founded.get("liege_house_id", ""))})
				elif parent_house_of(GameState.get_organization(StringName(founded.get("org_id", "")))) == id:
					out.append({"kind": "branch", "tick": e.tick, "event": e,
						"org": StringName(founded.get("org_id", "")), "how": String(p.get("schism_kind", ""))})
			HistoryEvent.EventType.IDEOLOGY_SHIFT:
				if e.subject_org_id == id and p.has("to_tier"):
					out.append({"kind": "rank", "tick": e.tick, "event": e, "standing": standing,
						"from": int(p["from_tier"]), "to": int(p["to_tier"])})
			HistoryEvent.EventType.POWER_TRANSFER:
				if bool(p.get("house_rising", false)) and e.subject_org_id == id:
					standing = Organization.Standing.NOBLE
					out.append({"kind": "raised", "tick": e.tick, "event": e, "reason": String(p.get("reason", "")),
						"from": StringName(p.get("from_house_id", "")), "place": _place(p.get("seized_settlement", "")),
						"leader": e.subject_person_id})
				elif StringName(p.get("from_house_id", "")) == id and (bool(p.get("house_rising", false))
						or bool(p.get("estate", false))):
					var down := bool(p.get("demote_source", false))
					if down:
						standing = Organization.Standing.RETAINER
					out.append({"kind": "lowered" if down else "robbed", "tick": e.tick, "event": e,
						"by": e.subject_org_id, "reason": String(p.get("reason", "")),
						"place": _place(p.get("seized_settlement", ""))})
				elif bool(p.get("escheat", false)) and e.subject_org_id == id:
					out.append({"kind": "granted", "tick": e.tick, "event": e,
						"from": StringName(p.get("from_house_id", "")), "place": _place(p["settlement_ids"][0])})
				elif bool(p.get("lost_standing", false)) and e.subject_org_id == id:
					standing = Organization.Standing.COMMONER
					out.append({"kind": "masterless", "tick": e.tick, "event": e})
			HistoryEvent.EventType.SUCCESSION:
				if _is_state(e.subject_org_id):
					# Not written down before the successions said it: read as the house
					# they ended in.
					var now := StringName(p.get("house", ""))
					var ruler := GameState.get_person(e.subject_person_id)
					if now == &"" and ruler != null:
						now = ruler.house_org_id
					before = thrones.get(e.subject_org_id, &"")
					if now == id:
						out.append({"kind": "throne", "tick": e.tick, "event": e, "org": e.subject_org_id,
							"person": e.subject_person_id, "again": before == id})
					thrones[e.subject_org_id] = now
				elif e.subject_org_id == id:
					out.append({"kind": "head", "tick": e.tick, "event": e, "person": e.subject_person_id,
						"loser": StringName(p.get("loser_id", ""))})
			HistoryEvent.EventType.OFFICE:
				_note_house_office(id, e, out)
			HistoryEvent.EventType.DEED:
				if e.subject_org_id == id and e.subject_person_id != &"":
					out.append({"kind": "deed", "tick": e.tick, "event": e, "person": e.subject_person_id,
						"deed": String(p.get("kind", "")), "outcome": String(p.get("outcome", "")),
						"what": String(p.get("landmark", p.get("beast", ""))),
						"place": _place(p.get("settlement_id", ""))})
			HistoryEvent.EventType.INTRIGUE:
				var outcome := String(p.get("outcome", ""))
				if String(p.get("action", "")) == "resolve" and outcome in ["won", "backfired"]:
					var attacking := StringName(p.get("instigator", "")) == id
					if attacking or StringName(p.get("target", "")) == id:
						out.append({"kind": "intrigue", "tick": e.tick, "event": e, "attacking": attacking,
							"won": (outcome == "won") == attacking,
							"foe": StringName(p.get("target" if attacking else "instigator", ""))})
			HistoryEvent.EventType.INCIDENT:
				if e.subject_org_id == id and String(p.get("incident_kind", "")) == "excommunication":
					out.append({"kind": "excommunication", "tick": e.tick, "event": e,
						"faith": StringName(p.get("faith_id", ""))})
				elif StringName(p.get("accused_house_id", "")) == id:
					out.append({"kind": "accused", "tick": e.tick, "event": e,
						"victim": StringName(p.get("victim_person_id", ""))})
			HistoryEvent.EventType.CONFLICT_RESOLVED:
				if (p.get("attainted", []) as Array).has(String(id)):
					out.append({"kind": "attainted", "tick": e.tick, "event": e, "org": e.subject_org_id})
				elif (p.get("rewarded", []) as Array).has(String(id)):
					out.append({"kind": "rewarded", "tick": e.tick, "event": e, "org": e.subject_org_id})
			HistoryEvent.EventType.DISSOLVED:
				if e.subject_org_id == id:
					out.append({"kind": "ended", "tick": e.tick, "event": e,
						"last": StringName(p.get("last_person", ""))})
	return out


# ==================================================================== annals

## 経歴 — the same moments one to a line: [{tick, text}], oldest first.
static func annals_of(p: NotableIndividual) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m in moments_of(p):
		var text := _annal(p, m)
		if text != "":
			out.append({"tick": m["tick"], "text": text})
	return out


static func _name(id: StringName) -> String:
	var org := GameState.get_organization(id)
	return org.formal_name() if org != null else "今は亡き家"


static func _person(id: StringName) -> String:
	var q := GameState.get_person(id)
	return q.full_name if q != null else "名の伝わらぬ者"


static func _annal(p: NotableIndividual, m: Dictionary) -> String:
	match String(m["kind"]):
		"marriage":
			var spouse := GameState.get_person(m["spouse"])
			var tail := ("%sに入る" % _name(m["theirs"])) if m["moved"] else ""
			return "%sと結ばれる%s" % [spouse.full_name, "（%s）" % tail if tail != "" else ""]
		"founded":
			var why := HousePartition.reason_label(StringName(m["how"])) if m["how"] != "" else ""
			return "%sの初代の%sとなる%s" % [_name(m["org"]), _title(m), "（%s・%sより）" % [why, _name(m["parent"])]
				if why != "" else ""]
		"moved":
			return "%sとともに%sへ移る" % [_person(m["leader"]), _name(m["org"])]
		"seat":
			return "%sの%sとなる%s" % [_name(m["org"]), _title(m),
				"（%sと争う）" % _person(m["loser"]) if m["loser"] != &"" else ""]
		"lost":
			var how: String = {"disinheritance": "廃嫡", "departure": "去る"}.get(m["severity"], "身を引く")
			return "%sの座を%sに譲る" % [_name(m["org"]), _person(m["winner"])] if how == "身を引く" \
				else "%sの座を%sと争い、敗れて%s" % [_name(m["org"]), _person(m["winner"]),
					"廃嫡される" if how == "廃嫡" else "去る"]
		"seat_end":
			var by: String = {"dissolved": "国が倒れ、座を追われる", "overturned": "政変で座を追われる"}.get(m["why"], "退く")
			return "" if m["why"] == "disinherited" else "%sの%s：%s" % [_name(m["org"]), m["title"], by] \
				if m["why"] in ["dissolved", "overturned"] and _is_state(m["org"]) else "%sの%sを退く" % [_name(m["org"]), m["title"]]
		"coup":
			return "%sを率いて%s%s" % [_name(m["with"]), _name(m["polity"]),
				"に背く" if m["how"] == "civil_war" else ("の政を覆す" if m["how"] == "regime" else "を倒す")]
		"office":
			var polity := GameState.get_organization(m["polity"])
			var ended := ""
			if int(m["end"]) >= 0:
				ended = "（〜%s%s）" % [ChronicleText.year(m["end"]), "、政争で左遷" if m["why"] == "intrigue" else ""]
			return "%sの%s%s" % [_name(m["polity"]), ChronicleText.office(m["office"], polity), ended]
		"intrigue":
			var foe := _name(m["foe"])
			if not m["decided"]:
				return "%sとの政争、決着せず" % foe
			if m["won"]:
				return "%sとの政争に勝つ" % foe if m["attacking"] else "%sの仕掛けた政争を返り討ちにする" % foe
			var cost: Array[String] = []
			for kind: String in m["lost"]:
				cost.append(Intrigue.fall_label(kind))
			return "%sとの政争に敗れる%s" % [foe, "（%s）" % "・".join(cost) if not cost.is_empty() else ""]
		"rising":
			return "家が貴族に列する%s" % ("（%sを得る）" % m["place"] if m["place"] != "" else "")
		"merit":
			return "%sの%sとして戦に臨み、%s" % [_name(m["polity"]), Offices.label_of(m["office"],
				GameState.get_organization(m["polity"])), {"victory": "勝つ", "defeat": "敗れる"}.get(m["result"], "引き分ける")]
		"deed":
			return "事績：%s" % _deed_line(m)
		"war_begun":
			return "%sとの戦がはじまる" % _name(m["foe"])
		"war_won":
			return "%sとの戦に勝つ" % _name(m["foe"])
		"doctrine":
			var d := Doctrines.get_doctrine(m["doctrine"])
			return "%sを著し、%sを%s" % [m["work"], d.name, "唱える" if m["first"] else "説き直す"] if d != null else ""
		"uprising":
			return "民が蜂起する"
		"excommunication":
			return "家が破門される"
		"fate":
			return Aftermath.fate_label(StringName(m["fate"]))
		"great":
			return "「%s」として史に名を残す" % m["title"]
		"slain":
			return {"executed": "戦に敗れて捕らえられ、処刑される", "killed_in_battle": "戦場に倒れる",
				"assassinated": "凶刃に倒れる"}[m["how"]]
	return ""


## A deed in a line, for the 経歴 of whoever did it and of their house.
static func _deed_line(m: Dictionary) -> String:
	match String(m["deed"]):
		"hunt":
			return {"slain": "%sを討ち取る", "both": "%sと相討ちになる", "driven": "%sを退ける"}.get(m["outcome"], "%sに挑み、倒れる") % m["what"]
		"open":
			return "%sの民に倉を開く" % m["place"]
		"hoard":
			return "%sで穀を買い占める" % m["place"]
		"stay":
			return "疫病の%sに留まる" % m["place"]
		"flee":
			return "疫病の%sを捨てる" % m["place"]
		"build":
			return "%sに%sを築く" % [m["place"], m["what"]]
	return ""


## 経歴 of a house: its turns, one to a line.
static func annals_of_house(id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for m in moments_of_house(id):
		var text := ""
		match String(m["kind"]):
			"founded":
				text = "%sを初代に%s" % [_person(m["leader"]), "興る" if m["parent"] == &"" else "%sより分かれる" % _name(m["parent"])]
			"branch":
				text = "%sが分かれる（%s）" % [_name(m["org"]), HousePartition.reason_label(StringName(m["how"]))]
			"rank":
				text = "%sから%sに%s" % [_rank_words(m["standing"], m["from"]), _rank_words(m["standing"], m["to"]),
					"上がる" if int(m["to"]) > int(m["from"]) else "下がる"]
			"raised":
				text = "貴族に列する%s" % ("（%sを得る）" % m["place"] if m["place"] != "" else "")
			"lowered":
				text = ("血筋により%sに領を継がれ、貴族の列を外れる" if m["reason"] == "inheritance"
					else "%sに屈し、貴族の列を外れる") % _name(m["by"])
			"robbed":
				text = "%sに%sを奪われる" % [_name(m["by"]), m["place"] if m["place"] != "" else "所領の一部"]
			"granted":
				text = "%s%sを領に加える" % ["絶えた%sの" % _name(m["from"]) if m["from"] != &"" else "主のない", m["place"]]
			"masterless":
				text = "仕える家を失い、士分を離れる"
			"attainted":
				text = "敗れた側として改易"
			"rewarded":
				text = "戦功により加増・叙勲"
			"throne":
				text = "" if m["again"] else "%sが%sの%sとなる" % [_person(m["person"]), _name(m["org"]),
					_title_at(m["org"], GameState.get_person(m["person"]), m["tick"])]
			"hereditary":
				text = "%sを家職とする" % ChronicleText.office(m["office"], GameState.get_organization(m["polity"]))
			"hereditary_lost":
				text = "家職の%sを失う" % ChronicleText.office(m["office"], GameState.get_organization(m["polity"]))
			"merit":
				text = "%sが%sとして戦に%s" % [_person(m["person"]), Offices.label_of(m["office"],
					GameState.get_organization(m["polity"])), {"victory": "勝つ", "defeat": "敗れる"}.get(m["result"], "臨む")]
			"intrigue":
				text = "%sとの政争に%s" % [_name(m["foe"]), "勝つ" if m["won"] else "敗れる"]
			"excommunication":
				text = "破門される"
			"accused":
				text = "%s殺害の嫌疑を受ける" % _person(m["victim"])
			"deed":
				text = "%sが%s" % [_person(m["person"]), _deed_line(m)]
			"ended":
				text = "絶える"
		if text != "":
			out.append({"tick": m["tick"], "text": text})
	return out


## 経歴 of a state, a guild, a faction or a faith.
static func annals_of_body(id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in LifeIndex.events_of_house(id):
		var p := e.payload
		var text := ""
		match e.event_type:
			HistoryEvent.EventType.FOUNDING, HistoryEvent.EventType.SCHISM:
				var born := StringName((p.get("organization", {}) as Dictionary).get("org_id", ""))
				if born == id:
					text = "%sから分かれる" % _name(e.parent_org_id) if e.parent_org_id != &"" else "興る"
				elif e.parent_org_id == id:
					text = "%sが分かれる" % _name(born)
				elif StringName(p.get("claimant_org_id", "")) == id:
					text = "%sを倒し、%sを立てる" % [_name(e.parent_org_id), _name(born)] \
						if String(p.get("schism_kind", "")) == "refounding" else "%sの旗を揚げる" % _name(born)
			HistoryEvent.EventType.POWER_TRANSFER:
				if bool(p.get("regime_change", false)):
					text = "政変により国のかたちが改まる" if e.subject_org_id == id else "%sの政を覆す" % _name(e.subject_org_id)
			HistoryEvent.EventType.CONFLICT_DECLARED:
				if p.has("war"):
					var war: Dictionary = p["war"]
					var a := StringName(war.get("side_a", ""))
					var b := StringName(war.get("side_b", ""))
					if id == a or id == b:
						text = "%sとの戦がはじまる" % _name(b if id == a else a)
			HistoryEvent.EventType.CONFLICT_RESOLVED:
				if p.has("war_id"):
					if String(p.get("outcome", "")) == "peace":
						text = "戦が講和に終わる"
					elif StringName(p.get("winner", "")) == id:
						text = "%sとの戦に勝つ" % _name(StringName(p.get("loser", "")))
					elif StringName(p.get("loser", "")) == id:
						text = "%sとの戦に敗れる" % _name(StringName(p.get("winner", "")))
			HistoryEvent.EventType.INCIDENT:
				if e.subject_org_id == id:
					text = {"uprising": "民が蜂起する", "capital_seizure": "都を制圧される"}.get(
						String(p.get("incident_kind", "")), "")
				elif StringName(p.get("body_org_id", "")) == id:
					text = "%sが暗殺される" % _person(StringName(p.get("victim_person_id", "")))
			HistoryEvent.EventType.DOCTRINE:
				var d := Doctrines.get_doctrine(StringName(p.get("doctrine_id", "")))
				if d != null and String(p.get("action", "")) == "adopted" and e.subject_org_id == id:
					text = "%sを国是に掲げる" % d.name
			HistoryEvent.EventType.IDEOLOGY_SHIFT:
				if p.has("patron_house"):
					text = "座が%sの世襲となる" % _name(StringName(p["patron_house"])) if p["patron_house"] != "" else ""
				elif p.has("to_form"):
					text = "統治のかたちが移り変わる"
			HistoryEvent.EventType.DISSOLVED:
				if e.subject_org_id == id:
					text = "%sに取って代わられる" % _name(StringName(p["succeeded_by"])) if p.has("succeeded_by") else "絶える"
		if text != "":
			out.append({"tick": e.tick, "text": text})
	return out


static func _note_house_office(id: StringName, e: HistoryEvent, out: Array[Dictionary]) -> void:
	var p := e.payload
	var seat := {"tick": e.tick, "event": e, "office": String(p.get("office", "")),
		"polity": StringName(p.get("polity", "")), "person": e.subject_person_id}
	match String(p.get("action", "")):
		"appoint":
			if StringName(p.get("house", "")) == id:
				out.append(seat.merged({"kind": "appointed"}))
		"hereditary":
			if StringName(p.get("house", "")) == id:
				out.append(seat.merged({"kind": "hereditary"}))
			elif e.subject_org_id == id:
				out.append(seat.merged({"kind": "hereditary_lost"}))
		"merit":
			if e.subject_org_id == id:
				out.append(seat.merged({"kind": "merit", "result": String(p.get("result", ""))}))


## A family's history in paragraphs: [{heading, text}], leaving out what there is
## nothing to say of.
static func of_house(id: StringName) -> Array[Dictionary]:
	_settle()
	if not _lives.has(id):
		_lives[id] = _house_history(id)
	var out: Array[Dictionary] = []
	out.assign(_lives[id])
	return out


static func _house_history(id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var house := GameState.get_organization(id)
	if house == null or house.kind != Organization.OrgKind.HOUSE:
		return out
	var t := Telling.new()
	t.who = id
	t.known[id] = true
	var moments := moments_of_house(id)
	for part: Array in [
			["興り", _house_origin(t, house, moments)],
			["盛衰", _house_fortunes(t, house, moments)],
			["要職と戦", _house_service(t, house, moments)],
			["人", _house_people(t, house, moments)],
			["枝と仇", _house_ties(t, house, moments)],
			["いま" if house.is_active() else "断絶", _house_end(t, house, moments)]]:
		if part[1] != "":
			out.append({"heading": part[0], "text": part[1]})
	return out


static func _of_kind(moments: Array[Dictionary], kinds: Array) -> Array[Dictionary]:
	return moments.filter(func(m: Dictionary) -> bool: return kinds.has(m["kind"]))


## Somebody in a family's history: one of its own by the given name, anybody else
## in full.
static func _one(t: Telling, house: Organization, id: StringName) -> String:
	var q := GameState.get_person(id)
	if q == null:
		return "名の伝わらぬ者"
	t.known[id] = true
	return q.given_name if q.house_org_id == house.org_id or q.birth_house_org_id == house.org_id \
		else ChronicleText.named(q)


static func _rank_words(standing: int, tier: int) -> String:
	return HouseRank.tier_name(tier, standing) if standing != Organization.Standing.COMMONER else "位のない家"


static func _house_origin(t: Telling, house: Organization, moments: Array[Dictionary]) -> String:
	var found := _of_kind(moments, ["founded"])
	if found.is_empty():
		return ""
	var m := found[0]
	var tick: int = m["tick"]
	var words := {"house": house.display_name, "year": ChronicleText.year(tick), "leader": (func() -> String: return _one(t, house, m["leader"])),
		"seat": _place(house.dynasty_seat_settlement_id), "liege": "", "parent": ""}
	if m["liege"] != &"":
		words["liege"] = (func() -> String: return _org(t, m["liege"]))
	if m["how"] == "":
		if m["liege"] != &"":
			return _fill(_pick(t, ["建国の日、{liege}に仕える家として立った。初代は{leader}である。",
				"{leader}を初代とし、国の興りとともに{liege}の家臣に名を連ねた。",
				"はじまりは{liege}の家中である。国が興ったとき、{leader}が家を率いていた。"], "origin", tick), words)
		return _fill(_pick(t, ["建国の日、{leader}が{seat}に拠を構えて興した。{uji}の宗家である。",
			"{uji}はこの家に始まる。国の興りとともに、{leader}が{seat}に根を下ろした。",
			"国の始まりから{seat}にあった家で、初代は{leader}、{uji}の宗家にあたる。"], "origin", tick), words.merged({"uji": HouseNaming.uji_label(house.uji_id)}))
	words["parent"] = (func() -> String: return _org(t, m["parent"]))
	var why: Array = {
		"elopement": ["身分違いの縁組を咎められた{leader}が、{year}に{parent}を出て立てた。",
			"{year}、許されぬ相手と結ばれた{leader}が{parent}を追われ、この家を名乗った。",
			"{leader}の恋に始まる家である。{year}、{parent}を捨てた二人が立てた。"],
		"succession_dispute": ["{year}、{parent}の家督争いに敗れた{leader}が、従う者を連れて興した。",
			"{parent}の跡目をめぐる争いから生まれた。{year}、敗れた{leader}が家を割ったのである。",
			"{leader}が{parent}の跡目を逃し、{year}に去って立てた家である。"],
		"unfit_heir": ["{year}、ときの長に従うことを拒んだ{leader}が、{parent}を割って興した。",
			"{parent}の長を器でないと見た{leader}が、{year}に家を割って立てた。",
			"{leader}が{parent}と袂を分かち、{year}に興した家である。"],
		"recognition": ["{year}、{parent}を出された{leader}が、家格を惜しまれて立てることを許された。",
			"{parent}の籍を失った{leader}に、{year}、家の名が与えられた。",
			"{leader}に始まる。{year}に{parent}から切り離されたのち、一家として認められた。"],
	}.get(m["how"], ["{year}、{leader}が{parent}から分かれて興した。", "{parent}の分家である。{year}、{leader}が立てた。",
		"{leader}を初代に、{year}に{parent}から分かれた。"])
	var text := _fill(_pick(t, why, "origin", tick), words)
	if m["liege"] != &"" and m["liege"] != m["parent"]:
		text += "はじめは%sに仕えた。" % _org(t, m["liege"])
	elif m["liege"] != &"" and m["liege"] == m["parent"]:
		text += _pick(t, ["分かれてのちも、本家に仕える身であった。", "はじめは本家の家臣の列に置かれた。"], "liege", tick)
	return text


## Rank and land: where it began, the turns that mattered, and the height of it.
static func _house_fortunes(t: Telling, house: Organization, moments: Array[Dictionary]) -> String:
	var out := ""
	var found := _of_kind(moments, ["founded"])
	var turns := _of_kind(moments, ["raised", "lowered", "attainted", "masterless"])
	var climbs := _of_kind(moments, ["rank"])
	var start := -1.0
	if not found.is_empty():
		var m := found[0]
		start = _height(m["standing"], m["tier"])
		out = _pick(t, ["%sとして歩みはじめた。", "はじめの家格は%sである。", "%sからの出発であった。"], "start", m["tick"]) \
			% _rank_words(m["standing"], m["tier"])
	var peak := start
	var top := {}
	for m in climbs:
		var high := _height(m["standing"], m["to"])
		if high > peak:
			peak = high
			top = {"kind": "peak", "tick": m["tick"], "rank": _rank_words(m["standing"], m["to"])}
	# A family thrown down and risen again fourteen times is told in three: the
	# first turn, that there were many, and the last.
	var told: Array[Dictionary] = turns.duplicate()
	if turns.size() > 3:
		told = [turns[0], {"kind": "seesaw", "tick": turns[1]["tick"]}, turns[-1]]
	if not top.is_empty():
		var at := 0
		while at < told.size() and int(told[at]["tick"]) <= int(top["tick"]):
			at += 1
		# Not between the first turn and "again and again".
		if at < told.size() and told[at]["kind"] == "seesaw":
			at += 1
		told.insert(at, top)
	for i in told.size():
		out += _say_turn(t, house, told[i], i)
	if climbs.size() >= 8:
		out += _pick(t, ["昇り降りは%d度を数える。", "その間、位の動くこと%d度に及んだ。", "位は%d度動いた。"], "swings", house.founding_tick) % climbs.size()
	elif climbs.is_empty() and turns.is_empty() and out != "":
		out += _pick(t, ["位の動くことはついになかった。", "そのまま位を変えずに終わった。", "最後まで同じ位にとどまった。"]
			if not house.is_active() else ["以来、位は動いていない。", "いまも同じ位にある。"], "still", house.founding_tick)
	return out


static func _height(standing: int, tier: int) -> float:
	if standing == Organization.Standing.NOBLE:
		return HouseRank.NOBLE_PRECEDENCE_BASE + float(tier)
	return float(tier) * HouseRank.SERVICE_PRECEDENCE_STEP if standing == Organization.Standing.RETAINER else -0.5


static func _say_turn(t: Telling, house: Organization, m: Dictionary, nth: int) -> String:
	var tick: int = m["tick"]
	var words := {"year": ChronicleText.year(tick), "place": m.get("place", "")}
	var shapes: Array = []
	match String(m["kind"]):
		"peak":
			words["rank"] = m["rank"]
			# Old rises in rank are folded away in time, and a higher one with them.
			var folded: bool = LifeIndex.ranks_folded_since(house.founding_tick) and m["rank"] != HouseRank.TIER_NAMES[-1]
			return ("伝わるかぎり、" if folded else "") + _fill(_pick(t, ["最も高く上ったのは{year}の{rank}である。",
				"{year}には{rank}に達し、これが頂であった。", "{year}の{rank}が、この家の最も高い位である。"], "peak", tick), words)
		"seesaw":
			return _pick(t, ["その後は、領を失っては取り戻すことを繰り返した。", "以後、主の座を奪われては奪い返す歳月が続いた。",
				"それからは浮き沈みを重ねた。"], "seesaw", tick)
		"raised":
			words["leader"] = (func() -> String: return _one(t, house, m["leader"])) if m["leader"] != &"" else "ときの長"
			words["from"] = (func() -> String: return _org(t, m["from"])) if m["from"] != &"" else ""
			match String(m["reason"]):
				"revolt":
					shapes = ["{year}、{leader}が主家の{from}に背いて{place}を奪い、貴族の列に加わった。",
						"{year}に{leader}が{from}から{place}を奪い取り、貴族となった。",
						"{leader}の代、{year}に{from}を裏切って{place}の主となった。"]
				"inheritance":
					shapes = ["{year}、婚姻を重ねた末に{from}に取って代わり、貴族となった。",
						"{from}の血はやがてこの家の血で満ち、{year}、{leader}がその跡を収めた。",
						"{year}、{leader}が血筋によって{from}の領を継いだ。"]
				"succession_of_service":
					shapes = ["{year}、絶えた主家に代わって{place}の領主となった。",
						"{year}に主家の最後を見届け、{leader}が{place}を引き継いだ。",
						"主のいなくなった{place}を{year}に引き受け、貴族に列した。"]
				"patronage":
					shapes = ["{year}、{from}から取り上げられた{place}を与えられ、貴族に列した。",
						"{year}に主家の引き立てを得て、{place}の領主となった。"]
				_:
					shapes = ["{year}、貴族の列に引き上げられた。", "{year}に貴族に列せられた。"]
		"lowered":
			words["by"] = (func() -> String: return _org(t, m["by"]))
			shapes = ["だが{year}、{by}に領を奪われ、その臣下に落ちた。", "{year}に{by}の前に屈し、貴族の列を外れた。",
				"{year}、家中から出た{by}に主の座を奪われた。" if m["reason"] == "revolt"
					else "{year}、{by}に領を取り上げられ、仕える身となった。"]
			if m["reason"] == "inheritance":
				shapes = ["だが{year}、婚姻を重ねた{by}に領を継がれ、その臣下となった。",
					"{year}、血筋のうえから{by}に領を継がれ、貴族の列を外れた。",
					"{year}に家臣の{by}が血筋によって領を継ぎ、主従は入れ替わった。"]
		"attainted":
			shapes = ["{year}、戦に敗れた側に立って改易された。", "{year}の戦の果てに改易となった。"]
		"masterless":
			shapes = ["{year}、仕える家を失い、士分を退いて民の列に戻った。", "{year}に主を失い、士分を離れた。"]
	if shapes.is_empty():
		return ""
	var said := _fill(_pick(t, shapes, "turn_" + String(m["kind"]), tick), words)
	return said.trim_prefix("だが") if nth == 0 and not said.begins_with("だが") else said


## Crowns, great offices and wars.
static func _house_service(t: Telling, house: Organization, moments: Array[Dictionary]) -> String:
	var out := ""
	var rulers: Array[StringName] = []
	var first := {}
	for m in _of_kind(moments, ["throne"]):
		if not rulers.has(m["person"]):
			rulers.append(m["person"])
		if first.is_empty():
			first = m
	# The head of the first state was never a succession.
	for p in GameState.house_members(house.org_id, false):
		for held in p.role_history:
			if held.start_tick <= 0 and _is_state(held.org_id) and not rulers.has(p.person_id):
				rulers.push_front(p.person_id)
				first = {"tick": held.start_tick, "org": held.org_id, "person": p.person_id}
	if not rulers.is_empty():
		var names: Array[String] = []
		for id in rulers.slice(0, 3):
			names.append(_one(t, house, id))
		var words := {"n": rulers.size(), "year": ChronicleText.year(first["tick"]), "names": "・".join(names)
			+ ("ら" if rulers.size() > 3 else ""), "one": names[0],
			"title": _title_at(first["org"], GameState.get_person(first["person"]), maxi(0, first["tick"])),
			"org": (func() -> String: return _org(t, first["org"]))}
		if rulers.size() == 1:
			out += _fill(_pick(t, ["{one}が{org}の{title}となった。", "国の長も出した。{org}の{title}{one}である。",
				"{org}の{title}{one}はこの家の者である。"], "rulers", first["tick"]), words)
		else:
			out += _fill(_pick(t, ["国の長を出すこと{n}人、{names}がその座に就いた。", "{one}をはじめ、{n}人が国の長となった。",
				"{names}と、{n}人の国の長を生んだ。"], "rulers", first["tick"]), words)
	var counts := {}
	for m in _of_kind(moments, ["appointed"]):
		if Offices.WAR_SEATS.has(m["office"]):
			continue
		var label := ChronicleText.office(m["office"], GameState.get_organization(m["polity"]))
		counts[label] = int(counts.get(label, 0)) + 1
	var seats: Array = counts.keys()
	seats.sort_custom(func(a: String, b: String) -> bool:
		return counts[a] > counts[b] if counts[a] != counts[b] else a < b)
	if not seats.is_empty():
		var parts: Array[String] = []
		for label: String in seats.slice(0, 3):
			parts.append("%sを%s" % [label, "%d人" % counts[label] if int(counts[label]) > 1 else "一人"])
		out += _pick(t, ["宮廷には%s送った。", "要職では%s出した。", "%s出した家でもある。" if out != "" else "%s出した。"],
			"offices", house.founding_tick) % "、".join(parts)
	var rights := _of_kind(moments, ["hereditary"])
	if not rights.is_empty():
		var m: Dictionary = rights[0]
		var label := ChronicleText.office(m["office"], GameState.get_organization(m["polity"]))
		var lost := _of_kind(moments, ["hereditary_lost"]).filter(func(x: Dictionary) -> bool:
			return x["office"] == m["office"] and x["polity"] == m["polity"])
		var words := {"year": ChronicleText.year(m["tick"]), "office": label}
		if not lost.is_empty():
			words["end"] = ChronicleText.year(lost[0]["tick"])
			out += _fill(_pick(t, ["{office}は{year}から{end}まで、この家の家職であった。", "{year}に{office}を家職としたが、{end}に失った。"],
				"right", m["tick"]), words)
		else:
			out += _fill(_pick(t, ["{year}からは{office}を家職とした。", "{office}は{year}、三代続いてこの家のものとなった。"],
				"right", m["tick"]), words)
	var wins := 0
	var losses := 0
	for merit: Dictionary in house.merits:
		if String(merit.get("result", "")) == "victory":
			wins += 1
		elif String(merit.get("result", "")) == "defeat":
			losses += 1
	if wins + losses > 0:
		var words := {"wins": wins, "losses": losses}
		if losses == 0:
			out += "戦では将として%d度の勝ちを収めた。" % wins if wins > 1 else "戦では将を出し、勝ちを収めた。"
		elif wins == 0:
			out += "戦では敗軍の将を出した。"
		else:
			out += "将としては{wins}度勝ち、{losses}度敗れた。".format(words)
	return out


## Who it was known by: the longest at its head, those the histories keep, and
## whoever earned a name of their own.
static func _house_people(t: Telling, house: Organization, _moments: Array[Dictionary]) -> String:
	var roll := GameState.leader_roll(house.org_id)
	if roll.is_empty():
		return ""
	var heads := {}
	var longest: Dictionary = roll[0]
	for entry: Dictionary in roll:
		heads[(entry["person"] as NotableIndividual).person_id] = true
		if _span(entry["tenure"]) > _span(longest["tenure"]):
			longest = entry
	var words := {"n": heads.size(), "one": (func() -> String: return _one(t, house, longest["person"].person_id)), "years": _span(longest["tenure"]),
		"title": (longest["tenure"] as RoleTenure).title}
	var out := ""
	if heads.size() == 1:
		out = _fill(_pick(t, ["{title}は{one}ただ一人であった。", "率いたのは{one}一人である。"] if not house.is_active()
			else ["{title}はまだ{one}一人である。"], "heads", house.founding_tick), words)
	else:
		out = _fill(_pick(t, ["{title}は{n}代を数え、{one}の{years}年が最も長い。", "{n}代のうち、最も長く家を率いたのは{one}で、{years}年に及ぶ。",
			("これまでに" if house.is_active() else "あわせて") + "{n}人が家を率い、なかでも{one}は{years}年その座にあった。"], "heads", house.founding_tick), words)
	var kept: Array[String] = []
	var called: Array[String] = []
	for p in _kin_of(house):
		for entry in Greatness.entries_of(p.person_id):
			kept.append("「%s」%s" % [entry["title"], p.given_name])
			t.known[p.person_id] = true
		if heads.has(p.person_id) and called.size() < 3 and not Greatness.is_great(p.person_id):
			var name := epithet_of(p.person_id)
			if name != "":
				called.append(name)
	if not kept.is_empty():
		out += _pick(t, ["史に名を残した者に%sがいる。", "%sを世に出した。"], "greats", house.founding_tick) % "、".join(kept.slice(0, 3))
	if not called.is_empty():
		out += _pick(t, ["%sの名が語り継がれている。", "人は%sを覚えている。", "%sを出した家として知られる。"], "called",
			house.founding_tick) % "、".join(called)
	return out


## Everybody born to a family, and everybody it ended with.
static func _kin_of(house: Organization) -> Array[NotableIndividual]:
	var out: Array[NotableIndividual] = []
	var seen := {}
	for e in LifeIndex.events_of_house(house.org_id):
		if e.event_type == HistoryEvent.EventType.BIRTH and not seen.has(e.subject_person_id):
			seen[e.subject_person_id] = true
			var p := GameState.get_person(e.subject_person_id)
			if p != null:
				out.append(p)
	for p in GameState.house_members(house.org_id, false):
		if not seen.has(p.person_id):
			seen[p.person_id] = true
			out.append(p)
	return out


static func _span(held: RoleTenure) -> int:
	return _years(held.start_tick, held.end_tick if held.end_tick >= 0 else SimClock.current_tick)


## The houses that came out of it, and the one it fought hardest.
static func _house_ties(t: Telling, house: Organization, moments: Array[Dictionary]) -> String:
	var out := ""
	var branches: Array[Organization] = []
	for m in _of_kind(moments, ["branch"]):
		var b := GameState.get_organization(m["org"])
		if b != null:
			branches.append(b)
	if not branches.is_empty():
		var living := 0
		var names: Array[String] = []
		for b in branches:
			living += 1 if b.is_active() else 0
			if names.size() < 3:
				names.append(b.display_name)
				t.known[b.org_id] = true
		var words := {"n": branches.size(), "names": "・".join(names) + ("など" if branches.size() > 3 else ""), "living": living}
		if branches.size() == 1:
			out = _fill(_pick(t, ["{names}がここから分かれた。", "分家に{names}がある。"], "branches", house.founding_tick), words)
			if living == 0:
				out = out.trim_suffix("。") + "が、すでに絶えた。"
		else:
			out = _fill(_pick(t, ["{names}、{n}家がここから分かれた。", "分家は{n}家を数え、{names}がある。"], "branches",
				house.founding_tick), words)
			out += "いまも続くのは%d家である。" % living if living > 0 and living < branches.size() else \
				("いずれもすでに絶えた。" if living == 0 else "")
	# Whom it fought, counted over every quarrel at court.
	var fights := {}
	for m in _of_kind(moments, ["intrigue"]):
		if not fights.has(m["foe"]):
			fights[m["foe"]] = [0, 0]
		fights[m["foe"]][0 if m["won"] else 1] += 1
	var worst: StringName = &""
	for foe: StringName in fights:
		if worst == &"" or fights[foe][0] + fights[foe][1] > fights[worst][0] + fights[worst][1]:
			worst = foe
	if worst != &"":
		var won: int = fights[worst][0]
		var lost: int = fights[worst][1]
		var words := {"foe": (func() -> String: return _org(t, worst)), "n": won + lost, "won": won, "lost": lost}
		var never := "一度も敗れなかった" if lost == 0 else ("一度も勝てなかった" if won == 0 else "")
		if won + lost == 1:
			out += _fill(_pick(t, ["宮廷では{foe}に敗れた。", "{foe}との政争に敗れ、面目を失った。"] if won == 0
				else ["宮廷では{foe}を退けた。", "{foe}との政争を制した。"], "foe", house.founding_tick), words)
		else:
			out += _fill(_pick(t, ["{foe}とは宮廷で{n}度争い、" + (never if never != "" else "{won}勝{lost}敗であった") + "。",
				"仇は{foe}である。政争を重ねること{n}度、" + (never if never != "" else "{won}度勝って{lost}度敗れた") + "。"],
				"foe", house.founding_tick), words)
	if house.is_active():
		var held := Grudges.held_by(house.org_id)
		if not held.is_empty() and Grudges.strength_of(held[0]) >= 0.25:
			var target := GameState.get_organization(StringName(held[0]["target"]))
			if target != null:
				out += _pick(t, ["いまも%sへの%sを抱いている。", "%sへの%sは、まだ消えていない。"], "grudge", house.founding_tick) \
					% [_org(t, target.org_id), Grudges.depth_label(Grudges.strength_of(held[0]))]
	return out


static func _house_end(t: Telling, house: Organization, moments: Array[Dictionary]) -> String:
	if house.is_active():
		var words := {"rank": HouseRank.title_of_house(house), "n": GameState.house_members(house.org_id).size(),
			"years": _years(house.founding_tick, SimClock.current_tick)}
		var head := GameState.get_current_leader(house.org_id)
		var places: Array[String] = []
		for id in house.held_settlement_ids:
			var place := _place(id)
			if place != "":
				places.append(place)
		if words["rank"] == "":
			words["rank"] = "位のない家"
		var out := _fill(_pick(t, ["{rank}として{years}年目を迎え、{n}人が名を連ねる。" if int(words["years"]) > 0 else "{rank}として立ったばかりである。",
			"いまの家格は{rank}。{n}人が家を支える。", "興ってから{years}年、いまは{rank}である。一族は{n}人を数える。"],
			"now", house.founding_tick), words)
		if not places.is_empty():
			out += "%sを領する。" % "・".join(places.slice(0, 3))
		elif house.standing == Organization.Standing.RETAINER and GameState.get_organization(house.liege_house_id) != null:
			out += "%sに仕える。" % _org(t, house.liege_house_id)
		if head != null:
			out += _fill(_pick(t, ["率いるのは{one}、{age}歳。", "{title}は{one}、{age}歳である。"], "head", house.founding_tick), {"one": epithet_of(head.person_id) if epithet_of(head.person_id) != "" else head.given_name,
					"age": head.age_years(SimClock.current_tick), "title": house.leadership_title})
		else:
			out += "いま家を率いる者はいない。"
		return out
	var end := _of_kind(moments, ["ended"])
	var words := {"year": ChronicleText.year(house.dissolved_tick), "years": _years(house.founding_tick, house.dissolved_tick)}
	var last := GameState.get_person(end[0]["last"]) if not end.is_empty() else null
	if last == null and (end.is_empty() or not (end[0]["event"] as HistoryEvent).payload.has("founding_house")):
		# From before an ending was recorded with who was the last of it.
		return ("{year}に絶えた。{years}年の家であった。" if house.founding_tick > 0
			else "{year}に絶えた。建国以来の家であった。").format(words)
	# A house as old as the count of years: "272年、272年続いた家は" says it twice.
	var from_the_first := house.founding_tick <= 0
	if last == null and from_the_first:
		return _fill(_pick(t, ["{year}、残る者がみな他家に移り、建国以来の家が絶えた。",
			"継ぐ者を他家に送り出し、{year}にその名を失った。国とともに始まった家であった。"], "extinct", house.dissolved_tick), words)
	if last == null:
		return _fill(_pick(t, ["{year}、残る者がみな他家に移り、{years}年で絶えた。", "継ぐ者を他家に送り出し、{year}にその名を失った。{years}年の家であった。"],
			"extinct", house.dissolved_tick), words)
	words["last"] = last.given_name
	words["age"] = last.age_years(house.dissolved_tick)
	if from_the_first:
		return _fill(_pick(t, ["国とともに始まった家は、{year}、{last}の死をもって絶えた。",
			"最後の一人は{last}である。{age}歳で世を去り、{year}、建国以来の家は絶えた。",
			"{last}を最後に継ぐ者がなく、{year}に絶えた。建国の日から続いた家であった。"], "extinct", house.dissolved_tick), words)
	return _fill(_pick(t, ["{year}、{last}の死をもって絶えた。興ってから{years}年であった。",
		"最後の一人は{last}である。{age}歳で世を去り、{year}、{years}年続いた家は絶えた。",
		"{last}を最後に継ぐ者がなく、{year}に絶えた。{years}年の家であった。"], "extinct", house.dissolved_tick), words)
