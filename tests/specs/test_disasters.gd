extends Spec

## Disasters must actually bite, expire on schedule, and reach the political
## layer only indirectly — by changing conditions others react to.

const SLOT := 9


func run() -> void:
	_check_drought_applies_and_expires()
	_check_disaster_is_chronicled()
	_check_calamity_lifts_the_temple()
	_check_what_it_costs()
	finish()


func _check_drought_applies_and_expires() -> void:
	SimTestHarness.fresh_world(2024)
	SimTestHarness.advance(80)
	var normal := GameState.world.global_harvest_modifier

	var def := ContentRegistry.get_disaster(&"drought")
	check(def != null, "the drought definition should load")
	GodPowerAPI.trigger_disaster(&"drought", &"", 1.0)
	SimTestHarness.advance(int(def.duration_ticks * 0.5))
	check(GameState.world.global_harvest_modifier < normal * 0.75,
		"a drought at full intensity should sharply cut the harvest")

	SimTestHarness.advance(def.duration_ticks - int(def.duration_ticks * 0.5) - 1)
	check_eq(GameState.world.active_disasters.size(), 1, "it should last as long as it says")
	SimTestHarness.advance(1)
	check_eq(GameState.world.active_disasters.size(), 0,
		"the drought should have expired once its duration elapsed")
	check_near(GameState.world.global_harvest_modifier, normal, 0.001,
		"the harvest should recover once the drought passes")


func _check_disaster_is_chronicled() -> void:
	SimTestHarness.fresh_world(2025)
	var before := HistoryLog.total_recorded
	GodPowerAPI.trigger_disaster(&"plague", &"", 1.0)
	check_eq(HistoryLog.total_recorded, before + 1, "a disaster should record one event")

	var recent := HistoryLog.recent(1)
	check_eq(recent[0].event_type, HistoryEvent.EventType.DISASTER_OCCURRED,
		"the recorded event should be a disaster")
	check(recent[0].description.contains("世界") and not recent[0].description.contains("{"),
		"the chronicle entry should say where, with no slot left open: %s" % recent[0].description)

	check(GodPowerAPI.trigger_disaster(&"no_such_disaster", &"", 1.0) == null,
		"an unknown disaster id should be refused rather than half-applied")


## The thematic through-line: calling down disasters as a god is what makes the
## temple faction matter. Verified through the public API only.
func _check_calamity_lifts_the_temple() -> void:
	SimTestHarness.fresh_world(2026)
	var temple := Organization.new()
	temple.org_id = &"probe_temple"
	temple.archetype_id = &"temple_faction"
	temple.member_count = 120
	var profile := ContentRegistry.get_power_profile(&"temple_faction")
	var quiet := PowerCalculator.calculate(temple, profile)

	for i in 3:
		GodPowerAPI.trigger_disaster(&"drought", &"", 1.0)
		SimTestHarness.advance(30)
	var troubled := PowerCalculator.calculate(temple, profile)

	check_gt(troubled - quiet, 3.0,
		"repeated calamity should raise the temple faction's influence")


## A calamity over the whole of a grown world, or on its mining town, which lives on
## bread it buys: it takes one in twenty to one in six, and thirty years on there
## are about as many as there would have been.
##
## In a country at peace for those thirty years, struck or not: a war goes
## differently in every twin, and what it costs is not the calamity's. And a country
## that is one: a town with a single farming valley beside it on its side of a border
## is not fed by the rest.
func _check_what_it_costs() -> void:
	# Which worlds those are moves whenever the rules do: the first two there are. A
	# drought takes a fifth of a mining town, and where half the towns buy their bread
	# the twenty-odd years left to it are too few to raise quite so many again.
	var met := 0
	for world_seed: int in range(45, 57):
		if met < 2 and _is_made_good(world_seed, 500):
			met += 1
	check_eq(met, 2, "there should be two countries at peace to look at")
	SaveManager.delete_save(SLOT)


## [struck, then thirty years on], at least, as shares of the untouched twin: of the
## whole world, and of the town struck alone.
const LEFT := {&"drought": [[0.84, 0.92], [0.78, 0.92]], &"plague": [[0.9, 0.98], [0.9, 0.98]]}


## False, and nothing checked, where the world is not one to ask it of.
func _is_made_good(world_seed: int, year: int) -> bool:
	SimTestHarness.fresh_world(world_seed)
	SimTestHarness.advance(year * SimConfig.TICKS_PER_YEAR)
	# Of two, the one that has filled less of its ground.
	var mine: SettlementState = null
	for s: SettlementState in GameState.world.settlements.values():
		if s.industry == Industry.MINING and (mine == null or s.fullness() < mine.fullness()):
			mine = s
	if mine == null or mine.feeds_itself() or not GameState.world.settlements.values().all(
			func(s: SettlementState) -> bool: return s.controlling_org_id == mine.controlling_org_id):
		return false
	check(SaveManager.save_game(SLOT), "the world should be kept for its twins")
	var untouched := _thirty_years(mine.id, &"", false)
	var struck := {}
	for kind: StringName in LEFT:
		for alone: bool in [false, true]:
			struck[[kind, alone]] = _thirty_years(mine.id, kind, alone)
	if untouched.is_empty() or struck.values().any(func(counts: Array) -> bool: return counts.is_empty()):
		return false
	for call: Array in struck:
		var column := int(call[1])
		var share: Array[float] = []
		for t in untouched.size():
			share.append(float(struck[call][t][column]) / float(untouched[t][column]))
		var worst: float = share.min()
		var bars: Array = LEFT[call[0]][column]
		check(worst < 0.95 and worst > float(bars[0]), "%d %s should take its share: %.3f" % [world_seed, call, 1.0 - worst])
		check_gt(share.back(), float(bars[1]), "%d %s should be made good in thirty years" % [world_seed, call])
	return true


## The people of the world and of one town, season by season, from the kept world on;
## none if there was a war in it.
func _thirty_years(town: StringName, kind: StringName, alone: bool) -> Array:
	check(SaveManager.load_game(SLOT), "the kept world should load")
	var seen := HistoryLog.buffer.size()
	if kind != &"":
		GodPowerAPI.trigger_disaster(kind, town if alone else &"", 1.0)
	var counts: Array = []
	for t in 30 * SimConfig.TICKS_PER_YEAR:
		SimTestHarness.advance(1)
		counts.append([GameState.world.global_population, GameState.world.settlements[town].population])
	for i in range(seen, HistoryLog.buffer.size()):
		if HistoryLog.buffer[i].payload.has("war") or HistoryLog.buffer[i].payload.has("war_id"):
			return []
	return counts
