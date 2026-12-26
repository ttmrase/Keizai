extends Spec

## Disasters must actually bite, expire on schedule, and reach the political
## layer only indirectly — by changing conditions others react to.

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
	_check_it_is_made_good(45, 500, [&"drought", &"plague"], [0.85, 0.82], [0.96, 0.96])
	# Half the towns of this one buy their bread. A drought takes a fifth of one, and
	# the twenty-odd years left to it are too few to raise so many again.
	_check_it_is_made_good(46, 500, [&"drought"], [0.84, 0.78], [0.93, 0.92])


## `least` and `back`: what is left at the worst and thirty years on, at least, as
## shares of the untouched twin; of the whole world and of the town.
func _check_it_is_made_good(world_seed: int, year: int, kinds: Array[StringName], least: Array[float],
		back: Array[float]) -> void:
	const NOTHING := [&"", false]
	var calls: Array[Array] = [NOTHING]
	for kind in kinds:
		calls.append([kind, false])
		calls.append([kind, true])
	var people := {}
	for call in calls:
		SimTestHarness.fresh_world(world_seed)
		SimTestHarness.advance(year * SimConfig.TICKS_PER_YEAR)
		var seen := HistoryLog.buffer.size()
		# Of two, the one that has filled less of its ground.
		var mine: SettlementState = null
		for s: SettlementState in GameState.world.settlements.values():
			if s.industry == Industry.MINING and (mine == null or s.fullness() < mine.fullness()):
				mine = s
		check(not mine.feeds_itself(), "the mining town buys its bread")
		check(GameState.world.settlements.values().all(func(s: SettlementState) -> bool:
			return s.controlling_org_id == mine.controlling_org_id), "%d: from one country" % world_seed)
		if call != NOTHING:
			GodPowerAPI.trigger_disaster(call[0], mine.id if call[1] else &"", 1.0)
		var counts: Array = []
		for t in 30 * SimConfig.TICKS_PER_YEAR:
			SimTestHarness.advance(1)
			counts.append([GameState.world.global_population, mine.population])
		people[call] = counts
		var at_war := false
		for i in range(seen, HistoryLog.buffer.size()):
			at_war = at_war or HistoryLog.buffer[i].payload.has("war") or HistoryLog.buffer[i].payload.has("war_id")
		check(not at_war, "%d %s: the country should be at peace all the while" % [world_seed, call])
	for call in calls.slice(1):
		var column := int(call[1])
		var share: Array[float] = []
		for t in (people[call] as Array).size():
			share.append(float(people[call][t][column]) / float(people[NOTHING][t][column]))
		var worst: float = share.min()
		check(worst < 0.95 and worst > least[column], "%d %s should take its share: %.3f" % [world_seed, call, 1.0 - worst])
		check_gt(share.back(), back[column], "%d %s should be made good in thirty years" % [world_seed, call])
