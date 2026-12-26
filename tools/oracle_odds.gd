extends Node

## Development probe: what the oracle's wagers are worth.
##
##   godot --headless --path . res://tools/OracleOdds.tscn -- --seeds=1,2,3 --years=700
##   godot --headless --path . res://tools/OracleOdds.tscn -- --seeds=1,2 --years=600 --steer [--kinds=hunt,build]
##   godot --headless --path . res://tools/OracleOdds.tscn -- --seeds=1,2 --years=600 --gods=plain,quick,farm
##
## With neither --steer nor --gods, a god who touches nothing speaks one of every
## kind every ten years; each is followed to the longest term it can be given, so
## one run answers for every term. `asked` is how often there was one to offer;
## the columns are the share that had come true by that part of its years, then the
## same for worlds past GROWN_YEAR, and what one pays on the average, failures too. --harvest= and --monsters= hold a
## dial there from the first prophecy on, for the kinds an untouched world hardly
## knows.
##
## With --steer every offer whose card names a lever is played out over again from
## the same season, every sixtieth year or every --every=: once with hands off, once
## with the dials pushed all the way (dials), once with the calamities called as well
## on what might there is (steered), and — where the prophecy names a place — once
## more by a god who only aims at that place (aimed). That says whether the levers do
## what they claim, and whether any of it is certain.
## ProphecyBook.FORCED_BY_DIALS and the odds its offers are priced by are read off
## these two tables.
##
## With --levers each dial is held low and high for a generation from years 150 and
## 400, and every reading Levers.PUSHED speaks of is compared with the same world
## left alone; those that move only where monsters are thick or the harvest lean are
## read off a world held so for a generation before. PUSHED is set from this.
##
## With --gods whole histories are played through the oracle itself by scripted
## gods, and what each earned is told per century, stakes, rerolls and calamities
## paid for. plain, quick, slow: speaks whatever is offered, for that term, and
## touches nothing. sworn: the same, under oath wherever it may. Since nothing these
## do reaches the world, --many=N of each sit over the same history side by side,
## every one with an oracle of its own and other choices. farm: speaks what the
## levers bring or help along or what comes by itself, swears what it can force,
## starves the world for it and feeds it up again between, and turns the dials toward
## whoever it has named as the next head of the world; farm_plain: the same but never for a
## short term; farm_meek: the same but never swears.

const EVERY_YEARS := 10
const FIRST_YEAR := 50
## Past the first growth of a world, when its towns have come to what they carry.
const GROWN_YEAR := 270
const PARTS: Array[float] = [0.4, 0.5, 0.6, 1.0, 1.5]
## A god who uses its might keeps this much and spends what is over it.
const KEEP := 100.0
## What a god who farms speaks besides what it can force: the kinds that come true
## of themselves about every other time, and those a call or a dial helps along.
const GOOD_BETS := [ProphecyBook.BRANCH, ProphecyBook.ASCENT, ProphecyBook.EXTINCTION, ProphecyBook.DOCTRINE_FADE,
	ProphecyBook.GROWTH, ProphecyBook.LONGEVITY, ProphecyBook.HEGEMONY, "hunt", "build", "hunger"]
## What hunger brings about every other time: worth a ruined world, and not an oath.
const BY_HUNGER := [ProphecyBook.REGIME, ProphecyBook.FALL]

var _seeds: Array[int] = [11, 12, 13]
var _years := 600
var _every := 60
var _steer := false
var _dials_only := false
var _gods: Array[String] = []
var _kinds: Array[String] = []
var _dials := {}
var _live: Array[Dictionary] = []
## "kind / arm" -> {n, met: [per PARTS], grown_n, grown_met, years}
var _tally := {}
var _looks := 0
var _offered := {}

# ---- a scripted god
const IDLE := ["plain", "quick", "slow", "sworn"]
var _many := 8
var _policy := ""
var _peak := 0.0
var _spent := 0.0
var _by_kind := {}
var _paid := 0
var _stakes := 0
var _told := {}


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			_seeds.clear()
			for s in arg.split("=")[1].split(","):
				_seeds.append(int(s))
		elif arg.begins_with("--years="):
			_years = int(arg.split("=")[1])
		elif arg.begins_with("--gods="):
			_gods.assign(arg.split("=")[1].split(","))
		elif arg.begins_with("--kinds="):
			_kinds.assign(arg.split("=")[1].split(","))
		elif arg.begins_with("--harvest="):
			_dials[&"harvest"] = float(arg.split("=")[1])
		elif arg.begins_with("--monsters="):
			_dials[&"monster"] = float(arg.split("=")[1])
		elif arg.begins_with("--ore="):
			_dials[&"ore"] = float(arg.split("=")[1])
		elif arg.begins_with("--many="):
			_many = int(arg.split("=")[1])
		elif arg.begins_with("--every="):
			_every = int(arg.split("=")[1])
		elif arg == "--levers":
			_dials_only = true
		elif arg == "--steer":
			_steer = true
	if _kinds.is_empty():
		_kinds.assign(ProphecyBook.KINDS)
	ContentRegistry.ensure_loaded()
	Oracle.use_annals("user://odds_annals.cfg")
	Oracle.set_free_mode(false)
	if _dials_only:
		_measure_levers()
	elif _gods.is_empty():
		_measure_odds()
	else:
		Oracle.prophecy_resolved.connect(_on_resolved)
		_play_side_by_side(_gods.filter(func(god: String) -> bool: return god in IDLE))
		for god in _gods:
			if not god in IDLE:
				_play(god)
	get_tree().quit(0)


func _begin(world_seed: int) -> void:
	WorldGenerator.generate(world_seed)
	SimClock.start(0)
	SimClock.set_time_scale(0.0)


func _set_dial(id: StringName, value: float) -> void:
	GameState.world.set(String(Levers.DIAL_FIELDS[id]), value)


static func _all_the_way(id: StringName, dir: int) -> float:
	return 0.0 if dir < 0 else (2.0 if id == &"harvest" else 3.0)


# -------------------------------------------------------------------- the odds

func _measure_odds() -> void:
	EventBus.event_recorded.connect(func(e: HistoryEvent):
		for p in _live:
			if not ProphecyBook.is_decided(p):
				ProphecyBook.notice(p, e)
		if _live.any(ProphecyBook.is_decided):
			_judge(e.tick))
	EventBus.power_recalculated.connect(_judge)
	for world_seed in _seeds:
		_live.clear()
		_begin(world_seed)
		var rng := RandomNumberGenerator.new()
		rng.seed = world_seed
		SimClock.advance_n_ticks_instant(FIRST_YEAR * SimConfig.TICKS_PER_YEAR)
		for id: StringName in _dials:
			_set_dial(id, _dials[id])
		var every := _every if _steer else EVERY_YEARS
		for year in range(FIRST_YEAR, _years, every):
			_looks += 1
			if _steer:
				_play_out_again(rng)
			else:
				for kind in _kinds:
					var p := _ask(kind, rng)
					if not p.is_empty():
						_offered[_name_of(p)] = int(_offered.get(_name_of(p), 0)) + 1
						_follow(p, "hands off")
			SimClock.advance_n_ticks_instant(every * SimConfig.TICKS_PER_YEAR)
		# Every prophecy is followed to its end, or only the lucky ones would count.
		SimClock.advance_n_ticks_instant(121 * SimConfig.TICKS_PER_YEAR)
		print("seed %d done" % world_seed)
	_report()


func _follow(p: Dictionary, arm: String) -> void:
	var tick := SimClock.current_tick
	p["declared"] = tick
	p["base"] = ProphecyBook.baseline(p, tick)
	p["arm"] = arm
	p["grown"] = tick >= GROWN_YEAR * SimConfig.TICKS_PER_YEAR
	p["span"] = int(p["years"]) * SimConfig.TICKS_PER_YEAR
	p["deadline"] = tick + int(int(p["span"]) * PARTS.back())
	_live.append(p)


## An offer of a kind. Of a work or a hunger there are two sorts, those that may come
## of themselves and those that only the god brings, and they are counted apart.
static func _ask(kind: String, rng: RandomNumberGenerator) -> Dictionary:
	var p := ProphecyBook._candidate(kind, rng, SimClock.current_tick)
	if kind in [ProphecyBook.BUILD, ProphecyBook.HUNGER] and not p.is_empty():
		p["sort"] = "by hand" if Levers.only_by_hand(p) else "of itself"
	return p


static func _name_of(p: Dictionary) -> String:
	if p["kind"] == ProphecyBook.INCIDENT:
		return "%s %s" % [p["kind"], p["target"]]
	if p.has("sort"):
		return "%s %s" % [p["kind"], p["sort"]]
	return String(p["kind"])


func _judge(tick: int) -> void:
	for p in _live.duplicate():
		var verdict := ProphecyBook.judge(p, tick)
		if verdict == ProphecyBook.Verdict.PENDING:
			continue
		_live.erase(p)
		var row: Dictionary = _tally.get_or_add("%s / %s" % [_name_of(p), p["arm"]],
			{"n": 0, "met": [0, 0, 0, 0, 0], "grown_n": 0, "grown_met": 0, "years": 0, "worth": 0, "hope": 0.0})
		row["n"] += 1
		row["years"] += int(p["years"])
		row["worth"] += int(p["reward"])
		row["grown_n"] += int(p["grown"])
		if verdict != ProphecyBook.Verdict.FULFILLED:
			continue
		var took := float(tick - int(p["declared"])) / float(p["span"])
		for i in PARTS.size():
			row["met"][i] += int(took <= PARTS[i])
		row["hope"] += int(p["reward"]) * int(took <= 1.0)
		row["grown_met"] += int(took <= 1.0 and bool(p["grown"]))


## From one season, the same prophecy with hands off, with its levers pushed, and by
## a god who only aims.
func _play_out_again(rng: RandomNumberGenerator) -> void:
	var from := _here()
	var before: Array[Dictionary] = []
	for kind in _kinds:
		var p := _ask(kind, rng)
		if not p.is_empty() and Levers.reach(p) != Levers.Reach.NONE:
			before.append(p)
			_offered[_name_of(p)] = int(_offered.get(_name_of(p), 0)) + 1
	# With hands off one run answers for them all.
	for p in before:
		_follow(p.duplicate(true), "hands off")
	while not _live.is_empty():
		SimClock.advance_n_ticks_instant(SimConfig.TICKS_PER_YEAR)
	for p in before:
		# What bears on it is asked of the season it was offered in, not of whatever the
		# last run left behind.
		_back_to(from)
		var place := _place_of(p)
		var arms: Array[String] = ["steered"]
		var kinds := Levers.of(p).map(func(l: Dictionary) -> String: return l["kind"])
		if kinds.has(Levers.DIAL) and kinds.has(Levers.CALAMITY):
			arms.append("dials")
		if place != &"":
			arms.append("aimed")
		for arm in arms:
			_back_to(from)
			_follow(p.duplicate(true), arm)
			var purse := [KEEP]
			var levers := Levers.of(p)
			# What the card does not name a god may try all the same.
			if arm == "aimed" and not levers.any(func(l: Dictionary) -> bool: return l["kind"] == Levers.CALAMITY):
				levers.append({"kind": Levers.CALAMITY, "id": &"drought", "dir": 1})
			while not _live.is_empty() and SimClock.current_tick < int(from["tick"]) + int(p["years"]) * SimConfig.TICKS_PER_YEAR:
				for lever in levers:
					if lever["kind"] == Levers.CALAMITY and arm != "dials":
						_call(lever["id"], place, purse)
					elif lever["kind"] == Levers.DIAL and arm != "aimed":
						_set_dial(lever["id"], _all_the_way(lever["id"], int(lever["dir"])))
				SimClock.advance_n_ticks_instant(SimConfig.TICKS_PER_YEAR)
				purse[0] = minf(float(purse[0]) + Oracle.MIGHT_PER_YEAR, Oracle.MAX_MIGHT)
			for left in _live:
				left["deadline"] = SimClock.current_tick
			_judge(SimClock.current_tick)
	_back_to(from)


static func _place_of(p: Dictionary) -> StringName:
	var place := StringName(String(p["target"]).get_slice("|", 0))
	return place if GameState.world.settlements.has(place) else &""


## A calamity on the place there is, or on the world, if it can be paid for.
static func _call(id: StringName, place: StringName, purse: Array) -> void:
	var price := float(Oracle.CALAMITY_COST[id] if place == &"" else Oracle.REGIONAL_COST[id])
	if float(purse[0]) < price:
		return
	var tick := SimClock.current_tick
	for inst in GameState.world.active_disasters:
		if inst.definition_id == id and inst.target_settlement_id == place and inst.is_active(tick):
			return
	purse[0] = float(purse[0]) - price
	GodPowerAPI.trigger_disaster(id, place)


## This season, to come back to.
static func _here() -> Dictionary:
	return {"state": var_to_bytes(GameState.to_dict()), "rng": RngService.to_dict(), "tick": SimClock.current_tick,
		"events": HistoryLog.buffer.duplicate(), "backbone": HistoryLog.backbone.duplicate()}


func _back_to(from: Dictionary) -> void:
	_live.clear()
	SimClock.stop()
	GameState.reset()
	HistoryLog.reset()
	WorldMemory.forget()
	RngService.from_dict(from["rng"])
	GameState.from_dict(bytes_to_var(from["state"]))
	HistoryLog.buffer.assign(from["events"])
	HistoryLog.backbone.assign(from["backbone"])
	SimClock.start(int(from["tick"]))
	SimClock.set_time_scale(0.0)


func _report() -> void:
	var head := "%-40s %6s %5s %5s %5s" % ["kind / arm", "asked", "n", "years", "worth"]
	for part in PARTS:
		head += " %5s" % ("x%.1f" % part)
	print(head + "   grown n   x1   hope")
	var keys := _tally.keys()
	keys.sort()
	for key: String in keys:
		var r: Dictionary = _tally[key]
		var n := maxf(1.0, float(r["n"]))
		var line := "%-40s %5d%% %5d %5d %5d" % [key, roundi(100.0 * float(_offered.get(key.get_slice(" / ", 0), 0))
			/ maxf(1.0, float(_looks))), r["n"], roundi(r["years"] / n), roundi(r["worth"] / n)]
		for met: int in r["met"]:
			line += " %4d%%" % roundi(100.0 * met / n)
		print("%s   %7d %3d%% %6.1f" % [line, r["grown_n"], roundi(100.0 * r["grown_met"] / maxf(1.0, float(r["grown_n"]))),
			r["hope"] / n])


# ------------------------------------------------------------------ the levers

const HELD := {&"ore": [0.2, 3.0], &"wood": [0.2, 3.0], &"harvest": [0.35, 2.0], &"monster": [0.0, 3.0]}
const GENERATION := 30
## What a reading that moves only in such a world is measured from.
const HELD_BEFORE := {"moves": {}, "where_thick": {&"monster": 3.0}, "where_lean": {&"harvest": 0.5}}


func _measure_levers() -> void:
	var told := {}
	for start: int in [150, 400]:
		for world_seed in _seeds:
			_begin(world_seed)
			SimClock.advance_n_ticks_instant(start * SimConfig.TICKS_PER_YEAR)
			var ordinary := _here()
			for where: String in HELD_BEFORE:
				_back_to(ordinary)
				if where != "moves":
					for id: StringName in HELD_BEFORE[where]:
						_set_dial(id, HELD_BEFORE[where][id])
					SimClock.advance_n_ticks_instant(GENERATION * SimConfig.TICKS_PER_YEAR)
				var from := _here()
				SimClock.advance_n_ticks_instant(GENERATION * SimConfig.TICKS_PER_YEAR)
				var alone := {}
				for push in Levers.PUSHED:
					for path: StringName in push.get(where, {}):
						alone[path] = _reading(path)
				_back_to(from)
				var in_ten_years := _highest_of_ten_years()
				for push in Levers.PUSHED:
					if not push.has(where):
						continue
					var lever: Array = push["levers"][0]
					_back_to(from)
					# A calamity is over long before that: what it brought things to at most.
					var called := {}
					if lever[0] == Levers.CALAMITY:
						GodPowerAPI.trigger_disaster(lever[1])
						called = _highest_of_ten_years()
					else:
						_set_dial(lever[1], HELD[lever[1]][int(int(lever[2]) > 0)])
						SimClock.advance_n_ticks_instant(GENERATION * SimConfig.TICKS_PER_YEAR)
					for path: StringName in push[where]:
						var key := "%s %s %-12s %-36s" % [lever[1], "up  " if int(lever[2]) > 0 else "down", where, path]
						var row: Dictionary = told.get_or_add(key, {"table": push[where][path]})
						var sum: Array = row.get_or_add(start, [0.0, 0.0])
						sum[0] += float(alone[path] if called.is_empty() else in_ten_years[path])
						sum[1] += _reading(path) if called.is_empty() else float(called[path])
	for key: String in told:
		var line := key
		for start: int in [150, 400]:
			var sum: Array = told[key][start]
			line += "  from %d: %9.2f -> %9.2f (x%.2f)" % [start, sum[0] / _seeds.size(), sum[1] / _seeds.size(),
				float(sum[1]) / maxf(0.0001, float(sum[0]))]
		print("%s   table %s" % [line, told[key]["table"]])


static func _highest_of_ten_years() -> Dictionary:
	var out := {}
	for tick in 10 * SimConfig.TICKS_PER_YEAR:
		SimClock.advance_n_ticks_instant(1)
		for path: StringName in [&"global_monster_threat_level", &"peak_disaster_magnitude", &"recent_disaster_pressure"]:
			out[path] = maxf(float(out.get(path, 0.0)), _reading(path))
	return out


static func _reading(path: StringName) -> float:
	return WorldStateQuery.get_value(path, HouseRank.dominant_realm())


# ------------------------------------------------------------- scripted gods

func _play(god: String) -> void:
	_policy = god
	var total := 0.0
	var lines: Array[String] = []
	_by_kind.clear()
	for world_seed in _seeds:
		_paid = 0
		_stakes = 0
		_spent = 0.0
		_peak = 0.0
		_told = {}
		_begin(world_seed)
		SimClock.advance_n_ticks_instant(FIRST_YEAR * SimConfig.TICKS_PER_YEAR)
		for id: StringName in _dials:
			_set_dial(id, _dials[id])
		for year in range(FIRST_YEAR, _years):
			_act()
			SimClock.advance_n_ticks_instant(SimConfig.TICKS_PER_YEAR)
		var a_century := (float(_paid - _stakes) - _spent) * 100.0 / float(_years - FIRST_YEAR)
		total += a_century
		lines.append("seed %d: %d a century (paid %d, staked %d, spent %d), %d people" % [world_seed,
			roundi(a_century), _paid, _stakes, int(_spent), int(GameState.world.global_population)])
	print("== %s: %d might a century ==" % [god, roundi(total / _seeds.size())])
	for line in lines:
		print("    " + line)
	_print_kinds()


func _print_kinds() -> void:
	var keys := _by_kind.keys()
	keys.sort()
	for key: String in keys:
		var r: Dictionary = _by_kind[key]
		print("    %-26s spoken %3d kept %3d (%3d%%)  sworn %3d kept %3d  paid %5d staked %5d" % [key, r["n"], r["ok"],
			roundi(100.0 * r["ok"] / r["n"]), r["sworn"], r["sworn_ok"], r["paid"], r["stake"]])


## The gods who touch nothing, all over one history.
func _play_side_by_side(policies: Array[String]) -> void:
	if policies.is_empty():
		return
	var oracles := {}
	var kinds := {}
	var earned := {}
	for policy in policies:
		oracles[policy] = []
		kinds[policy] = {}
		earned[policy] = []
		for i in _many:
			var oracle: Node = load("res://autoload/oracle.gd").new()
			oracle.use_annals("user://odds_annals_%s_%d.cfg" % [policy, i])
			add_child(oracle)
			oracle.prophecy_resolved.connect(func(p: Dictionary):
				_by_kind = kinds[policy]
				_on_resolved(p))
			oracles[policy].append(oracle)
	for world_seed in _seeds:
		_begin(world_seed)
		SimClock.advance_n_ticks_instant(FIRST_YEAR * SimConfig.TICKS_PER_YEAR)
		var before := {}
		for policy in policies:
			before[policy] = _net(kinds[policy])
		for year in range(FIRST_YEAR, _years):
			for policy in policies:
				_policy = policy
				for i in _many:
					_speak_all(oracles[policy][i], i)
			SimClock.advance_n_ticks_instant(SimConfig.TICKS_PER_YEAR)
		for policy in policies:
			earned[policy].append((_net(kinds[policy]) - float(before[policy])) * 100.0 / float(_years - FIRST_YEAR) / _many)
	for policy in policies:
		var total := 0.0
		for net: float in earned[policy]:
			total += net
		print("== %s: %d might a century ==   by seed %s" % [policy, roundi(total / _seeds.size()),
			earned[policy].map(func(net: float) -> int: return roundi(net))])
		_by_kind = kinds[policy]
		_print_kinds()
		for oracle: Node in oracles[policy]:
			oracle.queue_free()
	_by_kind = {}


static func _net(kinds: Dictionary) -> float:
	var out := 0.0
	for key: String in kinds:
		out += float(kinds[key]["paid"]) - float(kinds[key]["stake"])
	return out


func _speak_all(oracle: Node, which: int) -> void:
	oracle.might = minf(oracle.might, KEEP)
	for turn in 6:
		if oracle.prophecies.size() >= Oracle.MAX_ACTIVE:
			return
		var choice := _choice(oracle, SimClock.current_tick, which)
		if choice.is_empty() or not oracle.declare(choice["index"], choice["sworn"], choice["term"]):
			return


func _on_resolved(p: Dictionary) -> void:
	var row: Dictionary = _by_kind.get_or_add(_name_of(p), {"n": 0, "ok": 0, "sworn": 0, "sworn_ok": 0, "paid": 0, "stake": 0})
	var ok := int(p["state"] == "fulfilled")
	var sworn := int(bool(p["sworn"]))
	row["n"] += 1
	row["ok"] += ok
	row["sworn"] += sworn
	row["sworn_ok"] += sworn * ok
	row["paid"] += int(p.get("paid", 0)) + int(p.get("spilled", 0))
	row["stake"] += int(p["stake"])
	_paid += int(p.get("paid", 0)) + int(p.get("spilled", 0))
	_stakes += int(p["stake"])


func _act() -> void:
	var tick := SimClock.current_tick
	Oracle.might = minf(Oracle.might, KEEP)
	_peak = maxf(_peak, GameState.world.global_population)
	if Oracle.prophecies.size() < Oracle.MAX_ACTIVE and _choice(Oracle, tick).is_empty() \
			and Oracle.might >= 60.0 and tick % (20 * SimConfig.TICKS_PER_YEAR) < SimConfig.TICKS_PER_YEAR and Oracle.reroll():
		_spent += Oracle.REROLL_COST
	_speak_all(Oracle, 0)
	_farm()


## {index, sworn, term}, or {} to say nothing.
func _choice(oracle: Node, tick: int, which := 0) -> Dictionary:
	if oracle.prophecies.size() >= Oracle.MAX_ACTIVE:
		return {}
	var offers: Array = oracle.current_offers()
	# A god with no plan takes one or another of them: the first on the table is
	# always the one the dials reach, which is no use to somebody who leaves them.
	var first := absi(hash([GameState.world.seed, tick, oracle.next_id, which])) % maxi(1, offers.size())
	for turn in offers.size():
		var i := turn if _policy.begins_with("farm") else (first + turn) % offers.size()
		var offer: Dictionary = offers[i]
		var term := ProphecyBook.Term.PLAIN
		var asked := {"quick": ProphecyBook.Term.QUICK, "slow": ProphecyBook.Term.SLOW,
			"farm": ProphecyBook.Term.QUICK, "farm_meek": ProphecyBook.Term.QUICK}
		if asked.has(_policy) and ProphecyBook.terms(offer, tick).has(asked[_policy]):
			term = asked[_policy]
		if not _policy.begins_with("farm"):
			return {"index": i, "sworn": _policy == "sworn" and oracle.oath_refused(offer, term).is_empty(), "term": term}
		var recovered := GameState.world.global_population >= 0.6 * _peak
		var easy := _is_ruin(offer)
		if easy and (recovered or _forcing()):
			return {"index": i, "sworn": _policy != "farm_meek" and not String(offer["kind"]) in BY_HUNGER
				and oracle.oath_refused(offer, term).is_empty(), "term": term}
		if not easy and not _forcing() and String(offer["kind"]) in GOOD_BETS:
			return {"index": i, "sworn": false, "term": term}
	return {}


func _forcing() -> bool:
	return Oracle.prophecies.any(_is_ruin)


static func _is_ruin(p: Dictionary) -> bool:
	return Levers.reach(p) == Levers.Reach.EASY or String(p["kind"]) in BY_HUNGER


## Ruin only while something the dials can force is spoken; plenty the rest of the
## time, and a call on the place wherever one is named.
func _farm() -> void:
	var forcing := _forcing()
	var turned := {&"harvest": 1.0 if forcing else 2.0, &"monster": 1.0 if forcing else 0.0, &"ore": 1.0, &"wood": 1.0}
	for easy: bool in [false, true]:
		for p: Dictionary in Oracle.prophecies:
			if _is_ruin(p) != easy or (not easy and _place_of(p) == &"" and p["kind"] != ProphecyBook.HEGEMONY):
				continue
			for lever in Levers.of(p):
				if lever["kind"] == Levers.DIAL:
					turned[lever["id"]] = _all_the_way(lever["id"], int(lever["dir"]))
				elif lever["id"] == &"monster_incursion" and float(p["reward"]) > 1.5 * Oracle.regional_cost_of(lever["id"]) \
						and not _told.has("%d %s" % [p["id"], lever["id"]]) \
						and Oracle.call_down_upon(lever["id"], _place_of(p)):
					# One call for each prophecy: a second would cost what it pays.
					_told["%d %s" % [p["id"], lever["id"]]] = true
					_spent += Oracle.regional_cost_of(lever["id"])
	for id: StringName in turned:
		_set_dial(id, turned[id])
