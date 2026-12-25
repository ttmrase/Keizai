extends Spec

## 風土: places that differ — in what they yield, in how many people they carry,
## and so in what becomes of them.

const SEEDS: Array[int] = [41, 43]
const YEARS := 300


func run() -> void:
	_check_dealt()
	_check_cast_untouched()
	_check_places_differ()
	_check_ground_bounds_people()
	_check_hunger_answers_the_dial()
	_check_saves()
	_check_drivers_vary()
	finish()


func _check_dealt() -> void:
	SimTestHarness.fresh_world(SEEDS[0])
	var first := GameState.world.to_dict()
	var rooms := {}
	for id: StringName in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		check(Terrain.LAND.has(s.terrain), "every town should stand on some ground")
		check_eq(s.terrain, Terrain.BY_NAME[s.display_name.right(1)], "%s: the ground its name says" % s.display_name)
		check(s.capacity >= 1000.0 and s.capacity < SimConfig.MAX_POPULATION, "with room for a town, not a world")
		check(s.fertility > 0.6 and s.fertility < 1.5, "and yields within reason")
		rooms[snappedf(s.capacity, 1.0)] = true
	check_eq(rooms.size(), GameState.world.settlements.size(), "no two places should have the same room")
	SimTestHarness.fresh_world(SEEDS[0])
	check_eq(GameState.world.to_dict(), first, "one seed deals one land")
	for suffix: String in NameGenerator._PLACE_SUFFIX:
		check(Terrain.BY_NAME.has(suffix), "a place called …%s should have a ground of its own" % suffix)


## The land is dealt from a stream of its own, so nothing else is drawn differently.
func _check_cast_untouched() -> void:
	SimTestHarness.fresh_world(SEEDS[0])
	var names: Array = GameState.people.values().map(
		func(p: NotableIndividual) -> String: return p.full_name)
	var before := RngService.stream(&"worldgen").state
	Terrain.deal(GameState.world)
	check_eq(RngService.stream(&"worldgen").state, before, "dealing the land should draw nothing from the world's stream")
	SimTestHarness.fresh_world(SEEDS[0])
	check_eq(GameState.people.values().map(func(p: NotableIndividual) -> String: return p.full_name),
		names, "nor change who is born")


## The flat world this replaced: every town but the mines with the same people
## and the same wealth, and the mines dying with nobody to send them bread.
func _check_places_differ() -> void:
	for world_seed in SEEDS:
		SimTestHarness.fresh_world(world_seed)
		SimTestHarness.advance(YEARS * SimConfig.TICKS_PER_YEAR)
		var people: Array[float] = []
		var wealth: Array[float] = []
		for id: StringName in GameState.world.settlements:
			var s: SettlementState = GameState.world.settlements[id]
			people.append(s.population)
			wealth.append(s.wealth)
			check(s.wealth < SimConfig.MAX_WEALTH * 0.6, "nobody's wealth should lie against the rail")
			check(s.population > 600.0, "%s (%s) should not have dwindled in quiet years: %d people"
				% [s.display_name, Industry.label(s.industry), int(s.population)])
			check(s.population < s.capacity * 1.1, "nor any place hold more than it can feed")
		check_gt(people.max(), float(people.min()) * 2.0, "the greatest town should be twice the least")
		check_gt(wealth.max(), float(wealth.min()) * 1.5, "and the richest well above the poorest")


func _check_ground_bounds_people() -> void:
	var reached: Array[float] = []
	for room: float in [2000.0, 8000.0]:
		SimTestHarness.fresh_world(SEEDS[0])
		var s: SettlementState = GameState.world.settlements.values()[0]
		for id: StringName in GameState.world.settlements.keys().slice(1):
			GameState.world.settlements.erase(id)
		Trade._roads_of = null
		GameState.world.global_monster_population = 0.0
		s.industry = Industry.FARMING
		s.capacity = room
		s.population = room * 1.4
		s.food_stock = s.granary()
		for tick in range(1, 2400):
			GameState.world.monster_suppression = 100.0
			GameState.step_resources(tick)
		reached.append(s.population / room)
	for share in reached:
		check_near(share, 1.0, 0.06, "a fed town should come to rest at what its land carries")


## A grown world, then the harvest dial turned down for forty years.
func _check_hunger_answers_the_dial() -> void:
	var hungry := {}
	for harvest: float in [1.0, 0.75, 0.35]:
		SimTestHarness.fresh_world(SEEDS[0])
		SimTestHarness.advance(YEARS * SimConfig.TICKS_PER_YEAR)
		GodPowerAPI.set_harvest_modifier(harvest)
		var seasons := 0
		for i in 160:
			SimTestHarness.advance(1)
			for id: StringName in GameState.world.settlements:
				seasons += int(GameState.world.settlements[id].is_starving())
		hungry[harvest] = float(seasons) / float(160 * GameState.world.settlements.size())
	check_eq(hungry[1.0], 0.0, "nobody should starve in ordinary years: %s" % hungry)
	check_gt(hungry[0.75], 0.05, "a moderate cut should be felt somewhere: %s" % hungry)
	check(hungry[0.75] < 0.8, "but not everywhere: %s" % hungry)
	check_gt(hungry[0.35], 0.8, "and a hard one everywhere: %s" % hungry)


func _check_saves() -> void:
	SimTestHarness.fresh_world(SEEDS[0])
	var s: SettlementState = GameState.world.settlements.values()[0]
	s.reach = 0.25
	var saved := s.to_dict()
	check_eq(SettlementState.from_dict(saved).to_dict(), saved, "the ground should survive a save")
	for key: String in ["terrain", "fertility", "ore_vein", "timber", "capacity", "reach"]:
		saved.erase(key)
	var old := SettlementState.from_dict(saved)
	check_eq(old.fertility, 1.0, "a town saved before places differed yields what it did")
	check_near(old.land_feeds(), 3000.0, 0.001, "and carries as many people as it did")
	check_eq(old.terrain_label(), "", "and is not said to stand on ground nobody dealt it")
	check_eq(old.reach, 1.0, "with its roads open")


## Influence drawn from the world's wealth and numbers should go on moving long
## after the first century, when it used to stand at its full weight for good.
func _check_drivers_vary() -> void:
	var paths := ["global_wealth", "global_population", "trade_volume"]
	var levels := {}
	SimTestHarness.fresh_world(SEEDS[0])
	for century: int in [1, 3, 6]:
		SimTestHarness.advance((century * 100 - SimClock.year()) * SimConfig.TICKS_PER_YEAR)
		for file in DirAccess.get_files_at("res://data/power_profiles"):
			for driver in ContentRegistry.get_power_profile(StringName(file.get_basename())).drivers:
				if String(driver.world_var_path) in paths:
					var key := "%s of %s" % [driver.world_var_path, file]
					var level := driver.evaluate(WorldStateQuery.get_value(driver.world_var_path)) / driver.weight
					(levels.get_or_add(key, []) as Array).append(level)
	check(levels.size() >= 6, "there should be such drivers")
	for key: String in levels:
		var seen: Array = levels[key]
		check(seen[2] < 0.97, "%s should have room left at year 600: %s" % [key, seen])
		check_gt(seen[1], float(seen[0]) + 0.05, "%s should have grown from year 100 to 300: %s" % [key, seen])
