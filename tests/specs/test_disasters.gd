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

	SimTestHarness.advance(def.duration_ticks)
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
	check(not recent[0].description.is_empty(),
		"the chronicle entry should have readable text, not a blank line")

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
## differently in every twin, and what it costs is not the calamity's.
func _check_what_it_costs() -> void:
	const NOTHING := [&"", false]
	const AT_PEACE := 43
	var people := {}
	for call: Array in [NOTHING, [&"drought", false], [&"plague", false], [&"drought", true], [&"plague", true]]:
		SimTestHarness.fresh_world(AT_PEACE)
		SimTestHarness.advance(400 * SimConfig.TICKS_PER_YEAR)
		var seen := HistoryLog.buffer.size()
		var mine: SettlementState = null
		for s: SettlementState in GameState.world.settlements.values():
			if s.industry == Industry.MINING:
				mine = s
		check(not mine.feeds_itself(), "the mining town buys its bread")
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
		check(not at_war, "%s: the country should be at peace all the while" % [call])
	for call: Array in people:
		if call == NOTHING:
			continue
		var column := int(call[1])
		var share: Array[float] = []
		for t in (people[call] as Array).size():
			share.append(float(people[call][t][column]) / float(people[NOTHING][t][column]))
		var worst: float = share.min()
		check(worst < 0.95 and worst > (0.82 if call[1] else 0.85), "%s should take its share: %.3f" % [call, 1.0 - worst])
		if not call[1]:
			check_gt(share.back(), 0.96, "%s should be made good in thirty years" % [call])
			continue
		# A town that buys its bread can only grow back into the bread there is, and
		# its untouched twin may itself be dwindling towards that: it closes on its
		# twin rather than catching it.
		var gaps: Array[float] = []
		for t in (people[call] as Array).size():
			gaps.append(float(people[NOTHING][t][column]) - float(people[call][t][column]))
		check_gt(share.back(), 0.9, "%s should be nearly made good in thirty years" % [call])
		check(gaps.back() < 0.75 * float(gaps.max()), "%s: and the town should be closing on its twin: %d behind of %d at the worst" % [
			call, int(gaps.back()), int(gaps.max())])
