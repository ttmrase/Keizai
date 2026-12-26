extends Node

## The god's side of the bargain: what the god has foretold, what it has to spend,
## and what it has seen.
##
## The simulation lets the god change the world and nothing else, and that stays
## true. What was missing was a reason to change it. The oracle supplies three:
##
## * 神託 — prophecies. The god foretells something the world might do (a
##   family on the throne, a guild above all, a rupture, an extinction), with a
##   deadline, and then has only the dials and the calamities to bring it about.
##   A prophecy that comes true pays out in might.
## * 神威 — might. Calamities cost it; time and fulfilled prophecies bring it.
##   A god who can call down a plague whenever it likes has no reason to think
##   about which one. (A setting lifts the cost for those who want a sandbox.)
## * 史録 — feats, kept across every world: what this god has witnessed.
##
## It reads the world and never writes it, except through GodPowerAPI exactly as
## the god panel always did. It draws from its own random generator, never the
## world's, so asking for a prophecy cannot change what history does next.

signal might_changed(value: float)
signal prophecies_changed()
signal prophecy_resolved(prophecy: Dictionary)
## A spoken prophecy has come markedly nearer to being borne out.
signal prophecy_nearing(prophecy: Dictionary, closeness: float)
## A spoken prophecy is running out of time.
signal prophecy_pressing(prophecy: Dictionary, years_left: int)
signal feat_unlocked(feat: Dictionary)

const START_MIGHT := 60.0
const MAX_MIGHT := 150.0
## Time fills the vessel to MAX_MIGHT and stops there; what a prophecy pays goes
## on top of it, this far. A reward that vanished against a full vessel taught
## the player that the one thing the game asks for is worth nothing.
const OVERFLOW_MIGHT := 300.0
## Gained every year, whatever happens.
const MIGHT_PER_YEAR := 1.0
const MAX_ACTIVE := 3
const REROLL_COST := 5.0
const OFFER_COUNT := 3
## Offers this old are replaced, because the world they were drawn from has
## moved on.
const OFFER_SHELF_LIFE := 10 * SimConfig.TICKS_PER_YEAR
const RECORD_KEEP := 40
## How near a prophecy has to stand before it is worth saying so, each said once.
const NEARING_MARKS := [0.6, 0.85]
## With this many years left, the god is reminded the time is short.
const PRESSING_YEARS := 5
## 連なり: what each prophecy kept in a row adds to the next one's reward, and how
## many of them count.
const CHAIN_BONUS := 0.1
const CHAIN_COUNTS := 4
## How many of the god's acts and of the readings of nearness are kept with a
## prophecy, for telling it afterwards.
const ACTS_KEEP := 40
const TRAIL_KEEP := 60

## What each calamity and blessing costs. Blessings are cheaper than ruin, and a
## plague — which can end a family — is the dearest of all.
const CALAMITY_COST := {
	&"drought": 30,
	&"plague": 45,
	&"wildfire": 25,
	&"monster_incursion": 35,
	&"bountiful_harvest": 20,
	&"mineral_strike": 20,
	&"blessed_grove": 15,
}

## The same laid on one place: about six tenths of it. The place feels the whole
## of it, so it is not priced by how little of the world it is.
const REGIONAL_COST := {
	&"drought": 18,
	&"plague": 27,
	&"wildfire": 15,
	&"monster_incursion": 21,
	&"bountiful_harvest": 12,
	&"mineral_strike": 12,
	&"blessed_grove": 9,
}
## How many of these can run at once, on one place or on two — whatever they
## cost, and also when they cost nothing. Without this, enough cheap calls side by side
## are a world-wide one that also chooses who is spared.
const MAX_REGIONAL := 2

var annals_path := "user://annals.cfg"

# ---- this world (saved with it)
var might := START_MIGHT
var prophecies: Array = []
var record: Array = []
var offers: Array = []
var offers_tick := -1
var next_id := 1
var calls_by_kind: Dictionary = {}
var call_ticks: Array = []
var last_call_tick := 0
var last_turmoil_tick := 0
var last_royal := ""
## Prophecies kept in a row. A broken oath ends it, or a short term run out.
var chain := 0
## The dials as they last stood, in hundredths, to see when one has been turned.
var dials_seen: Dictionary = {}

# ---- every world (user://annals.cfg)
var _annals: ConfigFile
var _feats_open: Array = []


func _ready() -> void:
	EventBus.tick_advanced.connect(_on_tick)
	EventBus.event_recorded.connect(_on_event)
	EventBus.power_recalculated.connect(_on_epoch)
	EventBus.world_reset.connect(_on_world_reset)


# ----------------------------------------------------------------- might

## Whether calamities cost nothing. The setting belongs to the god and not to one
## world, so a world with an oath running can be come back to with it switched on:
## it waits there until the oath is settled, or the wager could be forced for free.
func free_mode() -> bool:
	return bool(_load_annals().get_value("prefs", "free_mode", false)) and not oath_running()


## Refused, with false, while an oath is running.
func set_free_mode(on: bool) -> bool:
	if on and oath_running():
		return false
	_load_annals().set_value("prefs", "free_mode", on)
	_save_annals()
	might_changed.emit(might)
	return true


func oath_running() -> bool:
	for p in prophecies:
		if bool(p.get("sworn", false)):
			return true
	return false


func cost_of(definition_id: StringName) -> int:
	return 0 if free_mode() else int(CALAMITY_COST.get(definition_id, 30))


func can_afford(definition_id: StringName) -> bool:
	return might >= float(cost_of(definition_id))


## Calls a calamity or blessing down, if the god can pay for it.
func call_down(definition_id: StringName) -> bool:
	if not can_afford(definition_id):
		return false
	if GodPowerAPI.trigger_disaster(definition_id, &"", 1.0) == null:
		return false
	_spend(float(cost_of(definition_id)))
	_note_call(definition_id, SimClock.current_tick)
	return true


## The same, for one place.
func regional_cost_of(definition_id: StringName) -> int:
	return 0 if free_mode() else int(REGIONAL_COST.get(definition_id, 18))


## Every calamity and blessing now running on one place alone, oldest first.
func regional_running() -> Array[DisasterInstance]:
	var out: Array[DisasterInstance] = []
	for inst in GameState.world.active_disasters:
		if inst.target_settlement_id != &"" and inst.is_active(SimClock.current_tick):
			out.append(inst)
	return out


## Why nothing more can be laid on any one place, naming those that hold the
## god's hands; empty while something can.
func hands_full() -> String:
	var running := regional_running()
	if running.size() < MAX_REGIONAL:
		return ""
	var places: Array[String] = []
	for inst in running:
		var s: SettlementState = GameState.world.settlements.get(inst.target_settlement_id)
		if s != null and not places.has(s.display_name):
			places.append(s.display_name)
	return "神の手は%sでふさがっている" % "と".join(places)


## Why this cannot be called down on that place now, in words for the reader;
## empty when it can.
func why_not_upon(definition_id: StringName, settlement_id: StringName) -> String:
	var def := ContentRegistry.get_disaster(definition_id)
	if def == null or not def.targeted or not GameState.world.settlements.has(settlement_id):
		return "この地には下せない"
	for inst in regional_running():
		if inst.definition_id == definition_id and inst.target_settlement_id == settlement_id:
			return "すでにこの地に及んでいる"
	var full := hands_full()
	if not full.is_empty():
		return full
	var short := float(regional_cost_of(definition_id)) - might
	if short > 0.0:
		return "神威が%d足りない" % ceili(short)
	return ""


## Calls a calamity or blessing down on one place. The god names the ground;
## whoever holds it when it falls bears it.
func call_down_upon(definition_id: StringName, settlement_id: StringName) -> bool:
	if not why_not_upon(definition_id, settlement_id).is_empty():
		return false
	if GodPowerAPI.trigger_disaster(definition_id, settlement_id, 1.0) == null:
		return false
	_spend(float(regional_cost_of(definition_id)))
	_note_call(definition_id, SimClock.current_tick, true)
	return true


func _gain(amount: float) -> void:
	might = maxf(might, minf(MAX_MIGHT, might + amount))
	might_changed.emit(might)


## A prophecy's reward, over the brim if need be. Answers what was really gained.
func _reward(amount: int) -> int:
	var gained := mini(amount, room())
	might += float(gained)
	might_changed.emit(might)
	return gained


func _spend(amount: float) -> void:
	might = maxf(0.0, might - amount)
	might_changed.emit(might)


func _on_tick(tick: int) -> void:
	if tick > 0 and tick % SimConfig.TICKS_PER_YEAR == 0 and might < MAX_MIGHT:
		_gain(MIGHT_PER_YEAR)
	if not prophecies.is_empty():
		_watch_dials(tick)
	# The standings are weighed every tenth season; a deadline does not wait for that.
	if prophecies.any(func(p: Dictionary) -> bool: return tick >= int(p["deadline"])):
		_judge_all(tick)


# ------------------------------------------------------------ prophecies

## What the god could foretell now. Drawn again when the old offers have gone
## stale or stopped making sense.
func current_offers() -> Array:
	var tick := SimClock.current_tick
	var stale := offers.is_empty() or offers_tick < 0 or tick - offers_tick > OFFER_SHELF_LIFE
	if not stale:
		for offer in offers:
			stale = stale or not _still_good(offer, tick)
	if stale:
		_draw_offers(tick)
	elif offers.size() < OFFER_COUNT:
		_top_up(tick)
	return offers


## Whether an offer may still be spoken: drawn not long ago, and neither come true
## nor ruled out since.
func _still_good(offer: Dictionary, tick: int) -> bool:
	return tick - int(offer["declared"]) <= OFFER_SHELF_LIFE and ProphecyBook.still_open(offer, tick)


## Throws the offers away and draws new ones, for a little might.
func reroll() -> bool:
	var price := 0.0 if free_mode() else REROLL_COST
	if might < price:
		return false
	_spend(price)
	_draw_offers(SimClock.current_tick)
	prophecies_changed.emit()
	return true


func _draw_offers(tick: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([GameState.world.seed if GameState.world != null else 0, tick, next_id,
		offers_tick])
	# Into a plain array, which is what a save brings back.
	offers = []
	offers.append_array(ProphecyBook.offers(rng, tick, prophecies, OFFER_COUNT))
	offers_tick = tick


## Speaking a prophecy takes it off the table; the table is filled again, so the
## god always has a choice of futures rather than whatever was left over.
func _top_up(tick: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([GameState.world.seed if GameState.world != null else 0, tick, next_id,
		offers.size()])
	var spoken := prophecies + offers
	var drawn := ProphecyBook.offers(rng, tick, spoken, OFFER_COUNT)
	# One that the dials alone bring is enough, unless there is nothing else.
	for any_reach: bool in [false, true]:
		for candidate in drawn:
			if offers.size() >= OFFER_COUNT:
				return
			var fits := true
			for offer in offers:
				fits = fits and offer["kind"] != candidate["kind"] and (any_reach
					or Levers.reach(offer) != Levers.Reach.EASY or Levers.reach(candidate) != Levers.Reach.EASY)
			if fits:
				offers.append(candidate)


## Speaks one of the offers, for a term of ProphecyBook.Term. It is judged against
## the world from this moment, so one that has meanwhile come true, or grown old
## on the table, is refused. Sworn, it stakes might now, pays double if it comes
## true and keeps the stake if it does not; nothing in the world knows of the oath.
func declare(index: int, sworn: bool = false, term: int = ProphecyBook.Term.PLAIN) -> bool:
	if prophecies.size() >= MAX_ACTIVE or index < 0 or index >= offers.size():
		return false
	var tick := SimClock.current_tick
	if not _still_good(offers[index], tick):
		return false
	if not ProphecyBook.terms(offers[index], tick).has(term):
		return false
	if sworn and not oath_refused(offers[index], term).is_empty():
		return false
	var p := ProphecyBook.with_term(offers[index], term, tick)
	p["state"] = "active"
	p["declared"] = tick
	p["met"] = false
	p["id"] = next_id
	p["base"] = ProphecyBook.baseline(p, tick)
	p["sworn"] = sworn
	p["stake"] = ProphecyBook.stake_of(p) if sworn else 0
	p["risks"] = sworn or term == ProphecyBook.Term.QUICK
	p["acts"] = []
	# Marks already passed when it was spoken are not news later.
	var near := ProphecyBook.closeness(p, tick)
	p["trail"] = [_in_hundredths(near)]
	p["told"] = _marks_passed(near)
	p["warned"] = int(p["years"]) <= PRESSING_YEARS
	next_id += 1
	offers.remove_at(index)
	prophecies.append(p)
	# What was turned before it was spoken is no part of its story.
	dials_seen = _dials_now()
	if sworn:
		_spend(float(p["stake"]))
	prophecies_changed.emit()
	_judge_all(tick)
	return true


## Why this offer cannot be sworn for this term, in words for the player, or "".
func oath_refused(offer: Dictionary, term: int = ProphecyBook.Term.PLAIN) -> String:
	if free_mode():
		return "神威の制約がない世では、賭けるものがない"
	var tick := SimClock.current_tick
	var why := ProphecyBook.not_sworn_because(offer, tick)
	if why.is_empty() and might < float(ProphecyBook.stake_of(ProphecyBook.with_term(offer, term, tick))):
		return "賭ける神威が足りない"
	return why


## What a prophecy pays if it comes true now: its reward, as much again under oath,
## and a share of it more for every one kept before it.
func promised(p: Dictionary) -> int:
	var parts := ProphecyBook.pays(p, chain_bonus())
	return int(parts["own"]) + int(parts["oath"]) + int(parts["run"])


## How much more might a reward could add before it spilled.
func room() -> int:
	return int(floor(maxf(0.0, OVERFLOW_MIGHT - might)))


func chain_bonus() -> float:
	return CHAIN_BONUS * float(mini(chain, CHAIN_COUNTS))


# ------------------------------------------------------------- the god's acts

## Every calamity comes through the record, whichever screen called it, so that is
## where the oracle hears of it; the dials leave no record, and are watched.
func _note_act(act: Dictionary) -> void:
	for p in prophecies:
		var acts: Array = p.get_or_add("acts", [])
		var last: Dictionary = {}
		for earlier: Dictionary in acts:
			if earlier["kind"] == act["kind"] and earlier["id"] == act["id"]:
				last = earlier
		# A dial brought round over a few seasons is one turn of it.
		if act["kind"] == Levers.DIAL and not last.is_empty() \
				and int(act["tick"]) - int(last["tick"]) <= SimConfig.TICKS_PER_YEAR:
			last["to"] = act["to"]
			if last["from"] == last["to"]:
				acts.erase(last)
			continue
		acts.append(act.duplicate())
		if acts.size() > ACTS_KEEP:
			acts.pop_front()


func _watch_dials(tick: int) -> void:
	var now := _dials_now()
	if not dials_seen.is_empty() and now != dials_seen:
		for id: String in now:
			var was := int(dials_seen.get(id, now[id]))
			if was != int(now[id]):
				_note_act({"tick": tick, "kind": Levers.DIAL, "id": id, "from": was, "to": now[id]})
	dials_seen = now


static func _dials_now() -> Dictionary:
	var out := {}
	for id: StringName in Levers.DIAL_FIELDS:
		out[String(id)] = _in_hundredths(float(GameState.world.get(String(Levers.DIAL_FIELDS[id]))))
	return out


static func _in_hundredths(value: float) -> int:
	return roundi(value * 100.0)


## With `mid_season`, a prophecy in its last season is not failed yet: what it
## foretells may still happen before the season is out.
func _judge_all(tick: int, mid_season := false) -> void:
	for p in prophecies.duplicate():
		var verdict := ProphecyBook.judge(p, tick)
		if mid_season and verdict == ProphecyBook.Verdict.FAILED and tick == int(p["deadline"]):
			continue
		if verdict != ProphecyBook.Verdict.PENDING:
			_resolve(p, verdict == ProphecyBook.Verdict.FULFILLED, tick)


static func _marks_passed(closeness: float) -> int:
	var passed := 0
	for mark in NEARING_MARKS:
		if closeness >= float(mark):
			passed += 1
	return passed


## Says so when a prophecy draws near or its time runs short — once each, so
## a number hovering at a mark is not announced every season.
func _watch_progress(tick: int) -> void:
	for p in prophecies:
		var near := ProphecyBook.closeness(p, tick)
		var trail: Array = p.get_or_add("trail", [])
		trail.append(_in_hundredths(near))
		if trail.size() > TRAIL_KEEP:
			trail.pop_front()
		var passed := _marks_passed(near)
		if passed > int(p.get("told", 0)):
			p["told"] = passed
			prophecy_nearing.emit(p, near)
		var left := ProphecyBook.years_left(p, tick)
		if left <= PRESSING_YEARS and not bool(p.get("warned", false)):
			p["warned"] = true
			prophecy_pressing.emit(p, left)


func _resolve(p: Dictionary, fulfilled: bool, tick: int) -> void:
	prophecies.erase(p)
	p["state"] = "fulfilled" if fulfilled else "failed"
	p["resolved"] = tick
	record.append(p)
	while record.size() > RECORD_KEEP:
		record.pop_front()
	if fulfilled:
		var owed := promised(p)
		p["chain"] = mini(chain, CHAIN_COUNTS)
		p["from_run"] = int(ProphecyBook.pays(p, chain_bonus())["run"])
		p["paid"] = _reward(owed)
		p["spilled"] = owed - int(p["paid"])
		chain += 1
	elif ProphecyBook.risks_the_run(p):
		p["chain"] = chain
		chain = 0
		# The cost of a calamity may have waited on this oath: see free_mode.
		might_changed.emit(might)
	ProphecyTale.close(p, tick)
	prophecies_changed.emit()
	prophecy_resolved.emit(p)
	_note_prophecy(p, fulfilled)


## Whether a spoken prophecy names this family, body or person, so the screens
## can mark whoever the god is watching.
func is_foretold(id: StringName) -> bool:
	for p in prophecies:
		if ProphecyBook.subject_of(p) == id:
			return true
	return false


func fulfilled_count() -> int:
	var n := 0
	for p in record:
		if p["state"] == "fulfilled":
			n += 1
	return n


# --------------------------------------------------------------- listening

func _on_event(e: HistoryEvent) -> void:
	if e.event_type == HistoryEvent.EventType.DISASTER_OCCURRED and not prophecies.is_empty():
		var sent: Dictionary = e.payload.get("disaster", {})
		var place: SettlementState = GameState.world.settlements.get(
			StringName(sent.get("target_settlement_id", "")))
		_note_act({"tick": e.tick, "kind": Levers.CALAMITY, "id": String(e.payload.get("definition_id", "")),
			"place": place.display_name if place != null else ""})
	var decided := false
	for p in prophecies:
		if ProphecyBook.is_decided(p):
			continue
		ProphecyBook.notice(p, e)
		if ProphecyBook.is_decided(p):
			p["by_event"] = String(e.event_id)
			decided = true
	if decided:
		_judge_all(e.tick, true)
	_feats_from_event(e)


func _on_epoch(tick: int) -> void:
	_judge_all(tick, true)
	_watch_progress(tick)
	_feats_from_world(tick)


func _on_world_reset() -> void:
	might = START_MIGHT
	prophecies.clear()
	record.clear()
	offers.clear()
	offers_tick = -1
	next_id = 1
	calls_by_kind.clear()
	call_ticks.clear()
	# A new world starts at the beginning of time, whatever the clock still says
	# about the last one.
	last_call_tick = 0
	last_turmoil_tick = 0
	last_royal = ""
	chain = 0
	dials_seen = {}
	var annals := _load_annals()
	var worlds := int(annals.get_value("tally", "worlds", 0)) + 1
	annals.set_value("tally", "worlds", worlds)
	_save_annals()
	if worlds >= 3:
		_unlock("many_worlds")
	might_changed.emit(might)
	prophecies_changed.emit()


# ------------------------------------------------------------------ feats

func is_unlocked(id: String) -> bool:
	return _load_annals().has_section_key("feats", id)


func unlocked_on(id: String) -> Dictionary:
	return _load_annals().get_value("feats", id, {})


func unlocked_count() -> int:
	var annals := _load_annals()
	return annals.get_section_keys("feats").size() if annals.has_section("feats") else 0


## The feat witnessed last, or {} if there is none.
func latest_feat() -> Dictionary:
	if unlocked_count() == 0:
		return {}
	var ids := _load_annals().get_section_keys("feats")
	return Feats.find(ids[ids.size() - 1])


## How far a feat that is a count (Feats.COUNTED) has come, in this world or in
## all of them, whichever it is a count of.
func progress_of(id: String) -> int:
	var annals := _load_annals()
	match id:
		"ten_prophecies":
			return int(annals.get_value("tally", "fulfilled", 0))
		"four_ruptures":
			return (annals.get_value("tally", "incidents_seen", []) as Array).size()
		"many_worlds":
			return int(annals.get_value("tally", "worlds", 0))
		"seven_calamities":
			return calls_by_kind.size()
		"idle_god":
			return int((SimClock.current_tick - last_call_tick) / float(SimConfig.TICKS_PER_YEAR))
		"golden_peace":
			return int((SimClock.current_tick - last_turmoil_tick) / float(SimConfig.TICKS_PER_YEAR))
		"millennium":
			return SimClock.year()
	return 0


func _unlock(id: String) -> void:
	if is_unlocked(id):
		return
	var feat := Feats.find(id)
	if feat.is_empty():
		return
	var when := {"year": SimClock.year(),
		"seed": GameState.world.seed if GameState.world != null else 0}
	_load_annals().set_value("feats", id, when)
	_save_annals()
	var shown := feat.duplicate()
	shown.merge(when)
	feat_unlocked.emit(shown)


func _feats_from_event(e: HistoryEvent) -> void:
	match e.event_type:
		HistoryEvent.EventType.SCHISM:
			var kind := String(e.payload.get("schism_kind", ""))
			if kind == "refounding":
				_unlock("refounding")
				last_turmoil_tick = e.tick
			elif kind == "revelation":
				_unlock("new_god")
			else:
				var org := GameState.get_organization(e.subject_org_id)
				if org != null and org.kind == Organization.OrgKind.HOUSE:
					_unlock("first_branch")
		HistoryEvent.EventType.INCIDENT:
			last_turmoil_tick = e.tick
			var kind := String(e.payload.get("incident_kind", ""))
			_unlock(kind)
			var annals := _load_annals()
			var seen: Array = annals.get_value("tally", "incidents_seen", [])
			if not seen.has(kind):
				seen.append(kind)
				annals.set_value("tally", "incidents_seen", seen)
				_save_annals()
			if seen.size() >= Feats.INCIDENT_FEATS.size():
				_unlock("four_ruptures")
		HistoryEvent.EventType.POWER_TRANSFER:
			if bool(e.payload.get("regime_change", false)):
				last_turmoil_tick = e.tick
				_unlock("regime")
		HistoryEvent.EventType.OFFICE:
			if String(e.payload.get("action", "")) == "hereditary" \
					and String(e.payload.get("house", "")) != "":
				_unlock("hereditary_office")
				if String(e.payload.get("office", "")) == "regent":
					_unlock("regency")
		HistoryEvent.EventType.SUCCESSION:
			if e.description.contains("跡目家の"):
				_unlock("heir_succession")
		HistoryEvent.EventType.DOCTRINE:
			match String(e.payload.get("action", "")):
				"born":
					_unlock("first_doctrine")
					if String(e.payload.get("derivation", "")) == "revival":
						_unlock("revival")
				"adopted":
					_unlock("creed")
		HistoryEvent.EventType.INTRIGUE:
			var outcome := String(e.payload.get("outcome", ""))
			if outcome == "won" or outcome == "backfired":
				_unlock("first_intrigue")
				if outcome == "won" and int(e.payload.get("motive_generations", 0)) >= 2:
					_unlock("revenge_three")
		HistoryEvent.EventType.GREATNESS:
			_unlock("first_great")
			if Greatness.entries_of(e.subject_person_id).size() >= 2:
				_unlock("great_pair")
			var fields := {}
			for entry in Greatness.all():
				fields[entry["field"]] = true
			if fields.size() >= Greatness.FIELDS.size():
				_unlock("all_fields")
			_remember_great(e)
		HistoryEvent.EventType.CONFLICT_DECLARED:
			if e.payload.has("war"):
				last_turmoil_tick = e.tick
				if String(e.payload["war"].get("cause", "")) == "split":
					_unlock("civil_war")
		HistoryEvent.EventType.CONFLICT_RESOLVED:
			if e.payload.has("war_id"):
				match String(e.payload.get("outcome", "")):
					"restoration":
						_unlock("restoration")
					"revolution":
						_unlock("revolution")
					"reunification":
						_unlock("reunification")
					"peace":
						_unlock("partition")
		HistoryEvent.EventType.DISSOLVED:
			var org := GameState.get_organization(e.subject_org_id)
			if org != null and org.is_noble():
				_unlock("extinction")
		HistoryEvent.EventType.DEED:
			match String(e.payload.get("kind", "")):
				"hunt":
					if String(e.payload.get("outcome", "")) in ["slain", "both"]:
						_unlock("beast_slain")
				"build":
					_unlock("named_work")
				"open":
					_unlock("open_granary")


## Every world's 偉人, kept in the annals beside the feats: the histories of all
## the worlds this god has watched, by name.
const ANNALS_GREATS_KEPT := 60


func _remember_great(e: HistoryEvent) -> void:
	var who := GameState.get_person(e.subject_person_id)
	if who == null:
		return
	var annals := _load_annals()
	var kept: Array = annals.get_value("greats", "list", [])
	kept.append({"name": who.full_name, "title": String(e.payload.get("title", "")),
		"field": String(e.payload.get("field", "")), "year": int(e.tick / SimConfig.TICKS_PER_YEAR),
		"seed": GameState.world.seed})
	if kept.size() > ANNALS_GREATS_KEPT:
		kept = kept.slice(kept.size() - ANNALS_GREATS_KEPT)
	annals.set_value("greats", "list", kept)
	_save_annals()


## Every 偉人 this god has seen in any world, oldest first.
func remembered_greats() -> Array:
	return _load_annals().get_value("greats", "list", [])


func _feats_from_world(tick: int) -> void:
	var royal := String(HouseRank.royal_house_id())
	if not royal.is_empty():
		if not last_royal.is_empty() and royal != last_royal:
			_unlock("dynasty")
		last_royal = royal

	var years := float(tick) / float(SimConfig.TICKS_PER_YEAR)
	if years >= 1000.0:
		_unlock("millennium")
	if GameState.world.global_population >= 20000.0:
		_unlock("great_population")
	if tick - last_turmoil_tick >= 100 * SimConfig.TICKS_PER_YEAR:
		_unlock("golden_peace")
	if tick - last_call_tick >= 200 * SimConfig.TICKS_PER_YEAR:
		_unlock("idle_god")

	var faiths := {}
	for id in GameState.world.settlements:
		faiths[GameState.world.settlements[id].religion_id] = true
	if faiths.size() >= 3:
		_unlock("faiths_divided")

	var old_enough := tick - 500 * SimConfig.TICKS_PER_YEAR
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.is_noble() and house.rank_tier >= HouseRank.TIER_NAMES.size() - 1:
			_unlock("duke")
		if house.member_count >= 25:
			_unlock("great_house")
		if old_enough >= 0 and house.founding_tick <= old_enough:
			_unlock("five_centuries")

	# The oldest living person changes slowly; looking every ten epochs is plenty.
	if not is_unlocked("centenarian") and (tick / SimConfig.POWER_RECALC_EPOCH_TICKS) % 10 == 0:
		for person in GameState.living_people():
			if person.age_years(tick) >= 100:
				_unlock("centenarian")
				break


## A call on one place counts among the seven, and the god who made it has not
## been idle; but it is not the wrath of a god against the world.
func _note_call(definition_id: StringName, tick: int, regional := false) -> void:
	calls_by_kind[String(definition_id)] = int(calls_by_kind.get(String(definition_id), 0)) + 1
	if calls_by_kind.size() >= CALAMITY_COST.size():
		_unlock("seven_calamities")
	last_call_tick = tick
	if regional:
		return
	call_ticks.append(tick)
	while not call_ticks.is_empty() and tick - int(call_ticks[0]) > 10 * SimConfig.TICKS_PER_YEAR:
		call_ticks.pop_front()
	if call_ticks.size() >= 4:
		_unlock("wrath")


func _note_prophecy(p: Dictionary, fulfilled: bool) -> void:
	if not fulfilled:
		_unlock("failed_prophecy")
		return
	var annals := _load_annals()
	var total := int(annals.get_value("tally", "fulfilled", 0)) + 1
	annals.set_value("tally", "fulfilled", total)
	_save_annals()
	_unlock("first_prophecy")
	if total >= 10:
		_unlock("ten_prophecies")
	if int(p["paid"]) >= 100:
		_unlock("bold_prophecy")


func _load_annals() -> ConfigFile:
	if _annals == null:
		_annals = ConfigFile.new()
		_annals.load(annals_path)
	return _annals


func _save_annals() -> void:
	_load_annals().save(annals_path)


## Points the cross-world record somewhere else — the test suite and the
## screenshot tool use this so they never write into a player's own record.
func use_annals(path: String) -> void:
	annals_path = path
	_annals = null


# ------------------------------------------------------------------- saving

func to_dict() -> Dictionary:
	return {
		"might": might,
		"prophecies": prophecies.duplicate(true),
		"record": record.duplicate(true),
		"offers": offers.duplicate(true),
		"offers_tick": offers_tick,
		"next_id": next_id,
		"calls_by_kind": calls_by_kind.duplicate(),
		"call_ticks": call_ticks.duplicate(),
		"last_call_tick": last_call_tick,
		"last_turmoil_tick": last_turmoil_tick,
		"last_royal": last_royal,
		"chain": chain,
		"dials_seen": dials_seen.duplicate(),
	}


## A save from before the oracle existed restores to a fresh one.
func from_dict(d: Dictionary) -> void:
	might = float(d.get("might", START_MIGHT))
	prophecies = _numbers_fixed(d.get("prophecies", []))
	record = _numbers_fixed(d.get("record", []))
	offers = _numbers_fixed(d.get("offers", []))
	offers_tick = int(d.get("offers_tick", -1))
	next_id = int(d.get("next_id", 1))
	calls_by_kind = {}
	var calls: Dictionary = d.get("calls_by_kind", {})
	for kind in calls:
		calls_by_kind[String(kind)] = int(calls[kind])
	call_ticks = []
	for t in d.get("call_ticks", []):
		call_ticks.append(int(t))
	last_call_tick = int(d.get("last_call_tick", SimClock.current_tick))
	last_turmoil_tick = int(d.get("last_turmoil_tick", SimClock.current_tick))
	last_royal = String(d.get("last_royal", ""))
	chain = int(d.get("chain", 0))
	dials_seen = {}
	var dials: Dictionary = d.get("dials_seen", {})
	for id: String in dials:
		dials_seen[id] = int(dials[id])
	might_changed.emit(might)
	prophecies_changed.emit()


## JSON brings every number back as a float; ticks and ids are compared as ints.
## A prophecy from before oaths was spoken plainly, and its story was not kept.
static func _numbers_fixed(list: Array) -> Array:
	var out: Array = []
	for item in list:
		var p: Dictionary = item.duplicate(true)
		for key in ["declared", "deadline", "years", "reward", "resolved", "id", "told", "term",
				"worth", "stake", "paid", "spilled", "chain", "from_run"]:
			if p.has(key):
				p[key] = int(p[key])
		if p.has("trail"):
			p["trail"] = (p["trail"] as Array).map(func(v: Variant) -> int: return int(v))
		for list_name in ["acts", "tale"]:
			for line: Dictionary in p.get(list_name, []):
				for key in ["tick", "from", "to"]:
					if line.has(key):
						line[key] = int(line[key])
		out.append(p)
	return out
