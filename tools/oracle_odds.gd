extends Node

## Development probe: how often each kind of prophecy comes true by itself, and
## how often when the god pushes the levers its card names.
##
##   godot --headless --path . res://tools/OracleOdds.tscn -- --seeds=1,2,3 --years=700
##   godot --headless --path . res://tools/OracleOdds.tscn -- --seeds=1,2 --years=600 --steer
##
## Without --steer a god who touches nothing speaks one of every kind every ten
## years; each is followed to the longest term it can be given, so one run
## answers for all three terms. With --steer every offer whose card names a lever
## is played out twice from the same season, once with hands off and once with the
## dials pushed all the way and the calamities called on what might there is, which says
## whether the levers do what they claim. ProphecyBook.HAPPENS_ANYWAY and
## FORCED_BY_DIALS are read off these tables.

const EVERY_YEARS := 10
const STEER_EVERY_YEARS := 60
const FIRST_YEAR := 50

var _seeds: Array[int] = [11, 12, 13]
var _years := 600
var _steer := false
var _live: Array[Dictionary] = []
## kind -> {n, quick, plain, slow, far_n, far_plain}
var _tally := {}


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			_seeds.clear()
			for s in arg.split("=")[1].split(","):
				_seeds.append(int(s))
		elif arg.begins_with("--years="):
			_years = int(arg.split("=")[1])
		elif arg == "--steer":
			_steer = true
	ContentRegistry.ensure_loaded()
	Oracle.use_annals("user://odds_annals.cfg")
	EventBus.event_recorded.connect(func(e: HistoryEvent):
		for p in _live:
			ProphecyBook.notice(p, e))
	EventBus.power_recalculated.connect(_judge)
	for world_seed in _seeds:
		_live.clear()
		WorldGenerator.generate(world_seed)
		SimClock.start(0)
		SimClock.set_time_scale(0.0)
		var rng := RandomNumberGenerator.new()
		rng.seed = world_seed
		SimClock.advance_n_ticks_instant(FIRST_YEAR * SimConfig.TICKS_PER_YEAR)
		var every := STEER_EVERY_YEARS if _steer else EVERY_YEARS
		for year in range(FIRST_YEAR, _years, every):
			if _steer:
				_play_out_twice(rng)
			else:
				for kind: String in ProphecyBook.KINDS:
					_follow(ProphecyBook._candidate(kind, rng, SimClock.current_tick), "hands off")
			SimClock.advance_n_ticks_instant(every * SimConfig.TICKS_PER_YEAR)
		# Every prophecy is followed to its end, or only the lucky ones would count.
		SimClock.advance_n_ticks_instant(121 * SimConfig.TICKS_PER_YEAR)
		print("seed %d done" % world_seed)
	_report()
	get_tree().quit(0)


func _follow(p: Dictionary, arm: String) -> void:
	if p.is_empty():
		return
	var tick := SimClock.current_tick
	p["declared"] = tick
	p["base"] = ProphecyBook.baseline(p, tick)
	p["arm"] = arm
	p["far"] = ProphecyBook.closeness(p, tick) < 0.8
	p["span"] = int(p["years"]) * SimConfig.TICKS_PER_YEAR
	p["deadline"] = tick + int(int(p["span"]) * 1.5)
	_live.append(p)


func _judge(tick: int) -> void:
	for p in _live.duplicate():
		var verdict := ProphecyBook.judge(p, tick)
		if verdict == ProphecyBook.Verdict.PENDING:
			continue
		_live.erase(p)
		var key: String = "%s / %s" % [p["kind"], p["arm"]]
		if p["kind"] == ProphecyBook.INCIDENT:
			key = "%s %s / %s" % [p["kind"], p["target"], p["arm"]]
		var row: Dictionary = _tally.get_or_add(key, {"n": 0, "quick": 0, "plain": 0, "slow": 0,
			"far_n": 0, "far_plain": 0})
		row["n"] += 1
		row["far_n"] += int(p["far"])
		if verdict != ProphecyBook.Verdict.FULFILLED:
			continue
		var took := tick - int(p["declared"])
		row["slow"] += 1
		row["plain"] += int(took <= int(p["span"]))
		row["quick"] += int(took <= int(int(p["span"]) * 0.6))
		row["far_plain"] += int(took <= int(p["span"]) and bool(p["far"]))


## From one season, the same prophecy with hands off and with its levers pushed.
func _play_out_twice(rng: RandomNumberGenerator) -> void:
	var from := {"state": var_to_bytes(GameState.to_dict()), "rng": RngService.to_dict(), "tick": SimClock.current_tick,
		"events": HistoryLog.buffer.duplicate(), "backbone": HistoryLog.backbone.duplicate()}
	var before: Array[Dictionary] = []
	for kind: String in ProphecyBook.KINDS:
		var p := ProphecyBook._candidate(kind, rng, SimClock.current_tick)
		if not p.is_empty() and Levers.reach(p) != Levers.Reach.NONE:
			before.append(p)
	# With hands off one run answers for them all.
	for p in before:
		_follow(p.duplicate(true), "hands off")
	SimClock.advance_n_ticks_instant(121 * SimConfig.TICKS_PER_YEAR)
	for p in before:
		_back_to(from)
		_follow(p.duplicate(true), "steered")
		var might := 60.0
		var levers := Levers.of(p)
		while not _live.is_empty() and SimClock.current_tick < int(from["tick"]) + int(p["years"]) * 4:
			for lever in levers:
				if lever["kind"] == Levers.DIAL:
					GameState.world.set(String(Levers.DIAL_FIELDS[lever["id"]]),
						0.0 if int(lever["dir"]) < 0 else (2.0 if lever["id"] == &"harvest" else 3.0))
				elif might >= float(Oracle.CALAMITY_COST[lever["id"]]):
					might -= float(Oracle.CALAMITY_COST[lever["id"]])
					GodPowerAPI.trigger_disaster(lever["id"])
			SimClock.advance_n_ticks_instant(SimConfig.TICKS_PER_YEAR)
			might += 1.0
		for left in _live:
			left["deadline"] = SimClock.current_tick
		_judge(SimClock.current_tick)
	_back_to(from)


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
	print("%-44s %5s %7s %7s %7s %14s" % ["kind / arm", "n", "x0.6", "x1", "x1.5", "x1 (near<0.8)"])
	var keys := _tally.keys()
	keys.sort()
	for key: String in keys:
		var r: Dictionary = _tally[key]
		var n := maxf(1.0, float(r["n"]))
		print("%-44s %5d %6d%% %6d%% %6d%% %8d%% of %d" % [key, r["n"], int(100.0 * r["quick"] / n),
			int(100.0 * r["plain"] / n), int(100.0 * r["slow"] / n),
			int(100.0 * r["far_plain"] / maxf(1.0, float(r["far_n"]))), r["far_n"]])
