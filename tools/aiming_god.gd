extends Node

## Development probe: how much of a kingmaker is a god who can aim?
##
##   godot --headless --path . res://tools/AimingGod.tscn -- --seeds=1,2,3 --wars=2 --reps=3 [--might=150] [--free]
##       [--sizes=small,medium] [--only=wars|uprisings|deeds] [--hardship=0.7]
##
## Every war found in the seeds is fought over again from the season it began,
## each time with the same dice, under gods who differ only in what they do with
## the same might: nothing, calamities on one side's land, on the other's, or on
## the whole world. Then the same for uprisings, from a quiet year. Prints how
## often the side the god leans to wins, against how often it wins left alone.
##
## --only=deeds asks, in worlds of sixty years, one for each seed, whether anybody
## with a name dies of a deed done under a call on one place: four calamities on
## every town in turn. It should always say 0.
##
## --sizes is for the uprisings: the fewer the towns, the more two of them weigh.
## --hardship multiplies what a regional calamity adds to unrest, for trying a
## balance before writing it into data/disasters.
##
## Uses save slot 8 and deletes it when done: run it with a user:// directory of
## its own (XDG_DATA_HOME) all the same.

## No place on the player's shelf (SaveManager.SHELF_SLOTS), and not the one the
## Trials and the screenshots use.
const SLOT := 8
const WAR_LIMIT_YEARS := 40
const HARVESTS: Array[float] = [1.0, 0.75, 0.6]
const RUIN: Array[StringName] = [&"drought", &"plague", &"monster_incursion", &"wildfire"]

var _seeds: Array[int] = [1, 2, 3, 4]
var _wars := 2
var _reps := 3
var _budget := 100.0
## 制約なし: every call is free, and only the two-places rule holds the god back.
var _free := false
var _sizes: Array[String] = ["small", "medium"]
var _only := ""
var _started := false
var _ended := ""


func _ready() -> void:
	var hardship := 1.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			_seeds.clear()
			for s in arg.split("=")[1].split(","):
				_seeds.append(int(s))
		elif arg.begins_with("--wars="):
			_wars = int(arg.split("=")[1])
		elif arg.begins_with("--reps="):
			_reps = int(arg.split("=")[1])
		elif arg.begins_with("--might="):
			_budget = float(arg.split("=")[1])
		elif arg == "--free":
			_free = true
		elif arg.begins_with("--sizes="):
			_sizes.assign(arg.split("=")[1].split(","))
		elif arg.begins_with("--only="):
			_only = arg.split("=")[1]
		elif arg.begins_with("--hardship="):
			hardship = float(arg.split("=")[1])
	ContentRegistry.ensure_loaded()
	for id in RUIN:
		var effects := ContentRegistry.get_disaster(id).regional_effects
		if effects.has("hardship"):
			effects["hardship"] = float(effects["hardship"]) * hardship
	Oracle.use_annals("user://aiming_annals.cfg")
	Oracle.set_free_mode(_free)
	EventBus.event_recorded.connect(_on_event)
	if _only == "deeds":
		_measure_deeds()
	if _only not in ["uprisings", "deeds"]:
		_measure_wars()
	if _only not in ["wars", "deeds"]:
		for size in _sizes:
			_measure_uprisings(size)
	SaveManager.delete_save(SLOT)
	get_tree().quit(0)


func _on_event(e: HistoryEvent) -> void:
	if e.event_type == HistoryEvent.EventType.CONFLICT_DECLARED and e.payload.has("war"):
		_started = true
	elif e.event_type == HistoryEvent.EventType.CONFLICT_RESOLVED and e.payload.has("war_id"):
		_ended = String(e.payload.get("outcome", ""))


# ----------------------------------------------------------------------- wars

func _measure_wars() -> void:
	# god -> [fought, a won, b won, peace, years, calls]
	var tally := {}
	var gods: Array[String] = ["none", "ruin_a", "ruin_b", "world"]
	for god in gods:
		tally[god] = [0, 0, 0, 0, 0, 0]
	# Of the wars the leaned-to side lost when left alone, how many it won.
	var turned := {"aimed": [0, 0], "world": [0, 0]}
	for world_seed in _seeds:
		WorldGenerator.generate(world_seed)
		SimClock.start(0)
		SimClock.set_time_scale(0.0)
		var found := 0
		while found < _wars and SimClock.year() < 900:
			_started = false
			while not _started and SimClock.year() < 900:
				SimClock.advance_n_ticks_instant(1)
			if not _started:
				break
			found += 1
			SaveManager.save_game(SLOT)
			var years := ""
			for rep in _reps:
				var results := {}
				for god in gods:
					results[god] = _fight(god, rep, tally[god])
				years += " " + "/".join(gods.map(func(g: String) -> String: return results[g]))
				for lean: Array in [["ruin_a", "b"], ["ruin_b", "a"]]:
					if results["none"] != lean[1]:
						turned["aimed"][0] += 1
						turned["aimed"][1] += int(results[lean[0]] == lean[1])
						turned["world"][0] += 1
						turned["world"][1] += int(results["world"] == lean[1])
			print("seed %d year %d:%s" % [world_seed, SimClock.year(), years])
			SaveManager.load_game(SLOT)
			_ended = ""
			while _ended == "" and SimClock.year() < 900:
				SimClock.advance_n_ticks_instant(1)
	print("\nwars, %d might and +1 a year:" % int(_budget))
	for god in gods:
		var t: Array = tally[god]
		var n := maxf(1.0, float(t[0]))
		print("  %-7s fought %3d  old order wins %3d%%  new order %3d%%  peace %3d%%  %.1f years  %.1f calls"
			% [god, t[0], int(100.0 * t[1] / n), int(100.0 * t[2] / n), int(100.0 * t[3] / n),
				t[4] / n, t[5] / n])
	for how: String in turned:
		print("  turned by %s: %d of %d (%d%%)" % [how, turned[how][1], turned[how][0],
			int(100.0 * turned[how][1] / maxf(1.0, turned[how][0]))])


## One war from its first season under one god. Returns "a", "b" or "peace".
func _fight(god: String, rep: int, tally: Array) -> String:
	SaveManager.load_game(SLOT)
	# Each repetition is the same war with other dice, the same for every god.
	for i in rep:
		RngService.stream(&"war").randf()
	Oracle.might = _budget
	var war: WarState = GameState.world.wars.back()
	var began := SimClock.current_tick
	var war_id := war.war_id
	var calls := 0
	_ended = ""
	while _ended == "" and SimClock.current_tick - began < WAR_LIMIT_YEARS * SimConfig.TICKS_PER_YEAR:
		match god:
			"ruin_a":
				calls += _strike(_lands_of(war.side_a))
			"ruin_b":
				calls += _strike(_lands_of(war.side_b))
			"world":
				calls += _strike_world()
		SimClock.advance_n_ticks_instant(1)
		if GameState.war_by_id(war_id) == null and _ended == "":
			_ended = "peace"
	var winner := "peace"
	if _ended == "restoration":
		winner = "a"
	elif _ended == "revolution":
		winner = "b"
	elif _ended in ["reunification", "annexation"]:
		var a := GameState.get_organization(war.side_a)
		winner = "a" if a != null and a.is_active() else "b"
	tally[0] += 1
	tally[{"a": 1, "b": 2, "peace": 3}[winner]] += 1
	tally[4] += int((SimClock.current_tick - began) / SimConfig.TICKS_PER_YEAR)
	tally[5] += calls
	return winner


func _lands_of(polity_id: StringName) -> Array[SettlementState]:
	var out: Array[SettlementState] = []
	var polity := GameState.get_organization(polity_id)
	if polity != null:
		for id in polity.governs_settlement_ids:
			out.append(GameState.world.settlements[id])
	# The richest first: what a god who wanted that side to lose would pick.
	out.sort_custom(func(x: SettlementState, y: SettlementState) -> bool:
		return x.population + x.wealth > y.population + y.wealth)
	return out


func _strike(lands: Array[SettlementState]) -> int:
	var calls := 0
	for id in RUIN:
		for s in lands.slice(0, 2):
			if Oracle.call_down_upon(id, s.id):
				calls += 1
	return calls


func _strike_world() -> int:
	var calls := 0
	for id in RUIN:
		var running := GameState.world.active_disasters.any(
			func(inst: DisasterInstance) -> bool: return inst.definition_id == id)
		if not running and Oracle.call_down(id):
			calls += 1
	return calls


# ------------------------------------------------------------------ uprisings

func _measure_uprisings(size: String) -> void:
	print("\n%s worlds, uprisings in the thirty years after year 150, %d might and +1 a year:"
		% [size, int(_budget)])
	var gods: Array[String] = ["none", "calmest", "tensest", "world"]
	# [harvest, god] -> [risen, risen where the god had struck, towns alight, worst unrest, calls]
	var tally := {}
	var towns := 0
	for world_seed in _seeds:
		WorldGenerator.generate(world_seed, {"size": size})
		SimClock.start(0)
		SimClock.set_time_scale(0.0)
		SimClock.advance_n_ticks_instant(150 * SimConfig.TICKS_PER_YEAR)
		towns = GameState.world.settlements.size()
		SaveManager.save_game(SLOT)
		for harvest in HARVESTS:
			for god in gods:
				SaveManager.load_game(SLOT)
				_thirty_years(harvest, god, tally.get_or_add([harvest, god], [0, 0, 0, 0.0, 0]))
	var n := maxf(1.0, float(_seeds.size()))
	for harvest in HARVESTS:
		for god in gods:
			var t: Array = tally[[harvest, god]]
			print("  harvest ×%.2f  %-7s uprisings %d in %d worlds (%d on a town the god had struck), at most %.1f of %d towns alight, worst unrest %.2f, %.1f calls"
				% [harvest, god, t[0], _seeds.size(), t[1], t[2] / n, towns, t[3], t[4] / n])


func _thirty_years(harvest: float, god: String, tally: Array) -> void:
	GodPowerAPI.set_harvest_modifier(harvest)
	Oracle.might = _budget
	var before := _uprisings().size()
	var most := 0
	var struck := {}
	for t in 30 * SimConfig.TICKS_PER_YEAR:
		var lands: Array[SettlementState] = []
		lands.assign(GameState.world.settlements.values())
		match god:
			"calmest":
				lands.sort_custom(func(x: SettlementState, y: SettlementState) -> bool:
					return x.unrest < y.unrest)
				tally[4] += _strike(lands)
			"tensest":
				# The nearest to the line of those not yet over it: what a god who
				# wanted a rising would pick.
				var below: Array[SettlementState] = lands.filter(
					func(x: SettlementState) -> bool: return x.unrest < Incidents.UPRISING_UNREST)
				below.sort_custom(func(x: SettlementState, y: SettlementState) -> bool:
					return x.unrest > y.unrest)
				tally[4] += _strike(below)
			"world":
				tally[4] += _strike_world()
		for inst in Oracle.regional_running():
			struck[inst.target_settlement_id] = true
		SimClock.advance_n_ticks_instant(1)
		var alight := 0
		for s: SettlementState in GameState.world.settlements.values():
			tally[3] = maxf(tally[3], s.unrest)
			alight += int(s.unrest >= Incidents.UPRISING_UNREST)
		most = maxi(most, alight)
	tally[2] += most
	for e: HistoryEvent in _uprisings().slice(before):
		tally[0] += 1
		tally[1] += int(struck.has(StringName(e.payload.get("worst_settlement", ""))))


func _uprisings() -> Array[HistoryEvent]:
	return HistoryLog.backbone.filter(func(e: HistoryEvent) -> bool:
		return e.event_type == HistoryEvent.EventType.INCIDENT \
			and String(e.payload.get("incident_kind", "")) == String(Incidents.KIND_UPRISING))


# ---------------------------------------------------------------------- deeds

func _measure_deeds() -> void:
	var answered := 0
	var dead := 0
	var calls := 0
	for world_seed in _seeds:
		WorldGenerator.generate(world_seed)
		SimClock.start(0)
		SimClock.set_time_scale(0.0)
		SimClock.advance_n_ticks_instant(60 * SimConfig.TICKS_PER_YEAR)
		for id: StringName in GameState.world.settlements.keys():
			var from := HistoryLog.buffer.size()
			var longest := 0
			for calamity in RUIN:
				GodPowerAPI.trigger_disaster(calamity, id, 1.0)
				longest = maxi(longest, ContentRegistry.get_disaster(calamity).duration_ticks)
				calls += 1
			SimClock.advance_n_ticks_instant(longest)
			for e: HistoryEvent in HistoryLog.buffer.slice(from):
				# A beast that strays in of itself once the call is over was not called.
				if e.event_type == HistoryEvent.EventType.DEED and e.payload.get("settlement_id", "") == String(id) \
						and (e.payload["kind"] != "hunt" or e.payload.has("called")):
					answered += 1
					dead += int(bool(e.payload.get("dead", false)))
	print("\n%d worlds, %d calls on one place: %d deeds in answer, %d of them died of it" % [_seeds.size(), calls,
		answered, dead])
