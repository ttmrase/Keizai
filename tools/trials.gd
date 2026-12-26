extends Node

## Development probe: puts a grown world through one hardship at a time and
## watches how deep it goes and how soon it passes.
##
##   godot --headless --path . res://tools/Trials.tscn -- [--seeds=41,42,43,44] [--year=400]
##       [--only=calamities|struck|fallen|siege|levers]
##
## calamities  each calamity and blessing at magnitude 1, on the whole world and on
##             one town, against the same world left alone
## struck      one town emptied to a fiftieth of what its ground carries, in every
##             town in turn: how much of the ground was peopled before, how much is
##             ten to sixty years on, and how much would have been
## fallen      the same with every town emptied at once
## siege       a town that does not feed itself, cut off by a front: the years till
##             its first hungry season, and what the sheet promised
## levers      each dial held at its low and high settings for thirty years from
##             years 150 and 400: what game/levers.gd tells the player
##
## Uses save slot 9, as the specs do, and deletes it when done: run it with a
## user:// directory of its own (XDG_DATA_HOME).

const SLOT := 9

var _seeds: Array[int] = [41, 42, 43, 44]
var _year := 400
var _only := ""


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			_seeds.clear()
			for s in arg.split("=")[1].split(","):
				_seeds.append(int(s))
		elif arg.begins_with("--year="):
			_year = int(arg.split("=")[1])
		elif arg.begins_with("--only="):
			_only = arg.split("=")[1]
	ContentRegistry.ensure_loaded()
	ToolWorld.keep_own_annals()
	for part: Array in [["calamities", _calamities], ["struck", _struck], ["fallen", _fallen],
			["siege", _siege], ["levers", _levers]]:
		if _only == "" or _only == part[0]:
			print("\n== %s ==" % part[0])
			(part[1] as Callable).call()
	SaveManager.delete_save(SLOT)
	get_tree().quit(0)


func _grow(world_seed: int, year: int) -> void:
	WorldGenerator.generate(world_seed)
	SimClock.start(0)
	SimClock.set_time_scale(0.0)
	SimClock.advance_n_ticks_instant(year * SimConfig.TICKS_PER_YEAR)
	SaveManager.save_game(SLOT)


func _towns() -> Array[SettlementState]:
	var out: Array[SettlementState] = []
	out.assign(GameState.world.settlements.values())
	return out


func _named_dead() -> int:
	return HistoryLog.buffer.filter(func(e: HistoryEvent) -> bool:
		return e.event_type == HistoryEvent.EventType.DEATH).size()


func _deeds() -> int:
	return HistoryLog.buffer.filter(func(e: HistoryEvent) -> bool:
		return e.event_type == HistoryEvent.EventType.DEED).size()


# ------------------------------------------------------------------ calamities

## Forty years season by season: {people (of the world or the town), hungry
## town-seasons, the worst mood, deeds, named dead}.
func _watch(where: StringName) -> Dictionary:
	var out := {"people": [] as Array[float], "hungry": 0, "unrest": 0.0}
	var dead := _named_dead()
	var deeds := _deeds()
	for t in 40 * SimConfig.TICKS_PER_YEAR:
		SimClock.advance_n_ticks_instant(1)
		var people := 0.0
		for s in _towns():
			if where == &"" or s.id == where:
				people += s.population
				out["hungry"] += int(s.is_starving())
				out["unrest"] = maxf(out["unrest"], s.unrest)
		(out["people"] as Array).append(people)
	out["deeds"] = _deeds() - deeds
	out["dead"] = _named_dead() - dead
	return out


func _calamities() -> void:
	var ids: Array[StringName] = []
	for def in GodPowerAPI.available_disasters():
		ids.append(def.definition_id)
	var lost := {}
	for world_seed in _seeds:
		_grow(world_seed, _year)
		var towns := GameState.world.settlements.keys()
		var target: StringName = towns[world_seed % towns.size()]
		for where: StringName in [&"", target]:
			SaveManager.load_game(SLOT)
			var left := _watch(where)
			for id in ids:
				SaveManager.load_game(SLOT)
				GodPowerAPI.trigger_disaster(id, where, 1.0)
				var was := _watch(where)
				var worst := 1.0
				var back := -1
				for t in (was["people"] as Array).size():
					var share := float(was["people"][t]) / float(left["people"][t])
					if share < worst:
						worst = share
						back = -1
					if back < 0 and share >= 0.99:
						back = t
				var key := "%s %s" % ["世界" if where == &"" else "一所", ContentRegistry.get_disaster(id).display_name]
				(lost.get_or_add(key, []) as Array).append("−%.1f%% 戻り%s 30年後%+.1f%% 飢%d 不満%.2f 逸話%+d 死%+d" % [
					100.0 * (1.0 - worst), "%d年" % int(back / 4.0) if back >= 0 else "—",
					100.0 * (float(was["people"][119]) / float(left["people"][119]) - 1.0), was["hungry"],
					was["unrest"], int(was["deeds"]) - int(left["deeds"]), int(was["dead"]) - int(left["dead"])])
	for key: String in lost:
		print("  %s" % key)
		for line: String in lost[key]:
			print("      %s" % line)


# ------------------------------------------------------------------- recovery

const EMPTIED := 0.02


func _struck() -> void:
	var sums: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var before := 0.0
	var untouched := 0.0
	var least := 1.0
	var n := 0
	for world_seed in _seeds:
		_grow(world_seed, _year)
		SimClock.advance_n_ticks_instant(60 * SimConfig.TICKS_PER_YEAR)
		var twin := {}
		for s in _towns():
			twin[s.id] = s.fullness()
		for id: StringName in GameState.world.settlements.keys():
			SaveManager.load_game(SLOT)
			var held := GameState.world.get_settlement(id).fullness()
			before += held
			untouched += twin[id]
			_empty(GameState.world.get_settlement(id))
			var line: Array[String] = []
			for decade in 6:
				SimClock.advance_n_ticks_instant(10 * SimConfig.TICKS_PER_YEAR)
				var full := GameState.world.get_settlement(id).fullness()
				sums[decade] += full
				line.append("%.2f" % full)
			var s := GameState.world.get_settlement(id)
			least = minf(least, s.fullness())
			n += 1
			print("  %d %s（%s・器%d） 前%.2f → %s（無事なら%.2f）　不満%.2f" % [world_seed, s.display_name,
				Industry.label(s.industry), int(s.capacity), held, " ".join(line), twin[id], s.unrest])
	print("  平均 前%.2f → %s（無事なら%.2f）　六十年後の最も少ない町 %.2f" % [before / maxf(1.0, n), " ".join(sums.map(func(x: float) -> String:
		return "%.2f" % (x / maxf(1.0, n)))), untouched / maxf(1.0, n), least])


func _empty(s: SettlementState) -> void:
	s.population = maxf(SimConfig.MIN_POPULATION, s.capacity * EMPTIED)
	s.food_stock = minf(s.food_stock, s.food_use() * 8.0)


func _fallen() -> void:
	for world_seed in _seeds:
		_grow(world_seed, _year)
		var before := GameState.world.global_population
		for s in _towns():
			_empty(s)
		var line: Array[String] = []
		for decade in 12:
			SimClock.advance_n_ticks_instant(10 * SimConfig.TICKS_PER_YEAR)
			line.append("%d" % int(GameState.world.global_population))
		print("  %d 前%d → %s　魔物%.2f" % [world_seed, int(before), " ".join(line),
			GameState.world.global_monster_threat_level])


# ---------------------------------------------------------------------- siege

## The seasons turn for the land alone, so that nobody makes peace meanwhile.
func _siege() -> void:
	var years: Array[float] = []
	for world_seed in _seeds:
		_grow(world_seed, _year)
		for id: StringName in GameState.world.settlements.keys():
			SaveManager.load_game(SLOT)
			var s := GameState.world.get_settlement(id)
			if s.feeds_itself():
				continue
			var war := WarState.new()
			war.war_id = &"war_trial"
			war.side_a = s.controlling_org_id
			war.side_b = &"org_besiegers"
			for other in _towns():
				if other != s:
					other.controlling_org_id = war.side_b
			GameState.world.wars.assign([war])
			var tick := SimClock.current_tick
			var said := -1.0
			var hungry := -1.0
			for t in range(1, 60 * SimConfig.TICKS_PER_YEAR):
				GameState.step_resources(tick + t)
				if t == SimConfig.TICKS_PER_YEAR + 1:
					said = s.years_of_store()
				if s.is_starving():
					hungry = t / float(SimConfig.TICKS_PER_YEAR)
					break
			years.append(hungry)
			print("  %d %s（%s） 蓄え・畑%.2f 札は%.0f年 飢えたのは%.1f年目" % [world_seed, s.display_name,
				Industry.label(s.industry), s.grown, said, hungry])
	years.sort()
	print("  中央 %.1f年 %s" % [years[int(years.size() / 2.0)], years])


# --------------------------------------------------------------------- levers

const PUSHES: Array[Array] = [["ore", 0.2], ["ore", 3.0], ["wood", 0.2], ["wood", 3.0], ["harvest", 0.35],
	["harvest", 0.75], ["harvest", 2.0], ["monster", 0.0], ["monster", 1.8], ["monster", 3.0]]


func _levers() -> void:
	for start: int in [150, 400]:
		var sums := {}
		for world_seed in _seeds:
			_grow(world_seed, start)
			for push: Array in [["none", 1.0]] + PUSHES:
				SaveManager.load_game(SLOT)
				match String(push[0]):
					"ore":
						GodPowerAPI.set_ore_supply_rate(push[1])
					"wood":
						GodPowerAPI.set_wood_supply_rate(push[1])
					"harvest":
						GodPowerAPI.set_harvest_modifier(push[1])
					"monster":
						GodPowerAPI.set_monster_spawn_rate(push[1])
				var deeds := _deeds()
				SimClock.advance_n_ticks_instant(30 * SimConfig.TICKS_PER_YEAR)
				var w := GameState.world
				var starving := _towns().filter(func(s: SettlementState) -> bool: return s.is_starving()).size()
				var now: Array[float] = [w.global_population, w.global_wealth, w.global_ore, w.global_wood,
					w.trade_volume, w.global_unrest, w.global_monster_threat_level,
					float(starving) / w.settlements.size(), _deeds() - deeds]
				var sum: Array = sums.get_or_add("%s %.2f" % push, [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
				for i in now.size():
					sum[i] += now[i]
		var base: Array = sums["none 1.00"]
		var n := float(_seeds.size())
		for key: String in sums:
			var t: Array = sums[key]
			print("  %d年から %-12s 人口×%.2f 富×%.2f 鉱×%.2f 木×%.2f 交易×%.2f 不満%.2f 脅威%.2f 飢%.2f 逸話%.1f" % [start,
				key, t[0] / base[0], t[1] / base[1], t[2] / base[2], t[3] / base[3], t[4] / base[4], t[5] / n,
				t[6] / n, t[7] / n, t[8] / n])
