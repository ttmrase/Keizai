extends Spec

## 街道と交易: one map of roads for the land, the simulation and the screen;
## goods that go one road a year from plenty to want and never out of nothing;
## and what shuts a road.

const SEED := 41


func run() -> void:
	_check_roads()
	_check_joined_up()
	_check_food_moves()
	_check_goods_move()
	_check_what_shuts_a_road()
	_check_monsters_in_a_grown_world()
	_check_a_siege()
	_check_unrest_lets_bread_through()
	_check_relief_uses_the_roads()
	_check_relief_is_bounded()
	_check_nothing_rots_beside_a_hungry_town()
	_check_once_a_year()
	_check_ledger()
	_check_sentence()
	_check_same_seed()
	_check_saves()
	_check_portent()
	_check_carts()
	finish()


func _towns() -> Array[SettlementState]:
	var out: Array[SettlementState] = []
	out.assign(GameState.world.settlements.values())
	return out


## A land with two towns on it and one road, at peace and without monsters.
func _two_towns() -> Array[SettlementState]:
	SimTestHarness.fresh_world(SEED)
	var world := GameState.world
	var ids := world.settlements.keys()
	for id: StringName in ids.slice(2):
		world.settlements.erase(id)
	Trade._roads_of = null
	world.global_monster_population = 0.0
	world.global_monster_threat_level = 0.0
	for s in _towns():
		s.population = 2000.0
		s.capacity = 6000.0
		s.unrest = 0.0
		s.industry = Industry.TRADE
		s.local_ore = 0.0
		s.local_wood = 0.0
		s.wealth = 100.0
		s.food_stock = 0.0
	return _towns()


func _check_roads() -> void:
	for size: String in ["small", "medium", "large"]:
		WorldGenerator.generate(SEED, {"size": size})
		var roads := Trade.roads()
		var seen := {}
		for road in roads:
			check(String(road["a"]) < String(road["b"]), "a road should run from the lower id")
			check(not seen.has(road["key"]), "no road should be laid twice")
			seen[road["key"]] = true
		check(roads.size() >= GameState.world.settlements.size() - 1, "%s: enough roads" % size)
		for s in _towns():
			check(not Trade.roads_of(s.id).is_empty(), "every town should have a road")
		var first := roads.duplicate(true)
		Trade._roads_of = null
		check_eq(Trade.roads(), first, "surveyed again, the same land should have the same roads")
		check(_reached_from_first() == GameState.world.settlements.size(),
			"%s: every town should be reached from every other" % size)


func _reached_from_first() -> int:
	var reached := {GameState.world.settlements.keys()[0]: true}
	for pass_ in GameState.world.settlements.size():
		for road in Trade.roads():
			if reached.has(road["a"]) or reached.has(road["b"]):
				reached[road["a"]] = true
				reached[road["b"]] = true
	return reached.size()


## Two clusters far apart, where nobody's nearest two are across the gap.
func _check_joined_up() -> void:
	SimTestHarness.fresh_world(SEED)
	var i := 0
	for s in _towns():
		s.position = Vector2(0.1 + 0.02 * float(i % 4), 0.1 if i < 4 else 0.9)
		i += 1
	Trade._roads_of = null
	check_eq(_reached_from_first(), GameState.world.settlements.size(),
		"a land in two halves should be given a road between them")


func _check_food_moves() -> void:
	var towns := _two_towns()
	towns[0].food_stock = 1600.0
	var kept := minf(towns[0].food_use() * SimConfig.FOOD_KEPT_SEASONS,
		towns[0].granary() * SimConfig.FOOD_KEPT_BACK)
	for year in range(1, 40):
		var before := [towns[0].food_stock, towns[1].food_stock]
		Trade.step(year * 4)
		var sent: float = before[0] - towns[0].food_stock
		var came: float = towns[1].food_stock - before[1]
		if year == 1:
			check_gt(sent, 1.0, "bread should leave the town that has it")
		check(sent >= 0.0 and came <= sent, "no more should arrive than was sent")
		check_near(came, sent * SimConfig.FOOD_TRANSPORT_EFFICIENCY, 0.001, "some is lost on the way")
	check(towns[0].food_stock >= kept - 0.001, "a town should never sell the bread it keeps for itself")
	# One with bread to throw away beside one with room for a tenth of a season's.
	towns[0].food_stock = towns[0].granary() * 4.0
	towns[1].food_stock = towns[1].granary() - towns[1].food_use() * 0.1
	Trade.step(4000)
	check_near(towns[1].food_stock, towns[1].granary(), 0.001, "nor be sent more than it can store")


func _check_goods_move() -> void:
	var towns := _two_towns()
	towns[1].local_ore = 1000.0
	var wealth := towns[0].wealth
	Trade.step(4)
	check_gt(towns[0].local_ore, 1.0, "ore should reach a town that has none")
	check_near(towns[0].local_ore + towns[1].local_ore, 1000.0, 0.001, "and none be made or lost")
	check(towns[1].local_ore >= 1000.0 * (1.0 - SimConfig.TRADE_GOODS_RATE) - 0.001, "a little a year")
	check_gt(towns[0].wealth, wealth, "both ends should be the richer for it")
	check_near(towns[0].wealth, towns[1].wealth, 0.001, "by the same")
	towns[1].local_ore = 4.0e6
	towns[0].population = 2.0e6
	towns[0].local_ore = 0.0
	wealth = towns[0].wealth
	Trade.step(8)
	check(towns[0].wealth - wealth <= SimConfig.TRADE_MOST_PROFIT + 0.001,
		"but never by more than one road can bring")


func _check_what_shuts_a_road() -> void:
	var towns := _two_towns()
	towns[0].food_stock = 1600.0
	var road := Trade.roads()[0]
	check_eq(Trade.condition(road)["cut"], "", "a quiet road is open")
	check_near(Trade.condition(road)["open"], 1.0, 0.001, "and wide")
	GameState.world.global_monster_threat_level = 0.3
	var slowed := float(Trade.condition(road)["open"])
	check(slowed < 1.0 and slowed > 0.0, "monsters slow the carts")
	var short := road.duplicate()
	short["length"] = SimConfig.TRADE_LONG_ROAD * 0.5
	var watched := float(Trade.condition(short)["open"])
	check(watched > slowed - 0.0001, "less on a short road")
	towns[0].industry = Industry.FRONTIER
	check(float(Trade.condition(short)["open"]) < watched - 0.01, "worst of all on the march, however short")
	GameState.world.global_monster_threat_level = 0.8
	check_eq(Trade.condition(road)["cut"], Trade.MONSTERS, "and then stop them")
	check_eq(Trade.condition(road)["food"], SimConfig.TRADE_FOOD_UNDER_ARMS, "but for a little bread under arms")
	GameState.world.global_monster_threat_level = 0.0
	check_eq(Trade.condition(road, {towns[1].id: {"raid": 0.9}})["cut"], Trade.MONSTERS,
		"as do monsters called down on one end alone")
	# A country in two, first at peace and then at war.
	towns[1].controlling_org_id = &"org_elsewhere"
	check_near(Trade.condition(road)["open"], SimConfig.TRADE_TOLL, 0.001, "a border takes its toll")
	var war := WarState.new()
	war.war_id = &"war_test"
	war.side_a = towns[0].controlling_org_id
	war.side_b = &"org_elsewhere"
	GameState.world.wars.append(war)
	check_eq(Trade.condition(road)["cut"], Trade.WAR, "and a front lets nothing through")
	var before := towns[0].food_stock
	Trade.step(4)
	check_eq(towns[0].food_stock, before, "so nothing moves")
	check_eq(towns[1].reach, 0.0, "and the town at the far end knows it")
	check_eq(Trade.cut_off(towns[1].id), Trade.WAR, "and why")


## So many people that no number of monsters is a threat to them together: the dial
## still lies along the roads, and hardest on the longest and the march.
func _check_monsters_in_a_grown_world() -> void:
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(300 * SimConfig.TICKS_PER_YEAR)
	var shut := {}
	for rate: float in [1.0, 1.6, 2.2, 3.0]:
		GodPowerAPI.set_monster_spawn_rate(rate)
		SimTestHarness.advance(8)
		check(GameState.world.global_monster_threat_level < 0.3, "the people are not in danger")
		shut[rate] = Trade.roads().filter(func(road: Dictionary) -> bool:
			return String(GameState.world.trade_flows[road["key"]]["cut"]) == Trade.MONSTERS).size()
	check_eq(shut[1.0], 0, "no road is shut in ordinary years: %s" % shut)
	check_eq(shut[1.6], 0, "nor where they are only many")
	check_gt(float(shut[2.2]), 0.0, "where they are rampant some are")
	check_gt(float(shut[3.0]), float(shut[2.2]), "and more the more there are")
	GodPowerAPI.set_monster_spawn_rate(1.0)
	SimTestHarness.advance(8)
	check(GameState.world.trade_flows.values().all(func(flow: Dictionary) -> bool:
		return flow["cut"] != Trade.MONSTERS), "and the carts go again when they are called off")


## A mining town with a front across every road, in a world of four hundred years:
## the land's seasons alone, so that nobody makes peace meanwhile.
func _check_a_siege() -> void:
	SimTestHarness.fresh_world(42)
	SimTestHarness.advance(400 * SimConfig.TICKS_PER_YEAR)
	var s: SettlementState = null
	for town in _towns():
		if s == null and town.industry == Industry.MINING:
			s = town
	check(not s.feeds_itself(), "%s should need others' bread" % s.display_name)
	var war := WarState.new()
	war.war_id = &"war_siege"
	war.side_a = s.controlling_org_id
	war.side_b = &"org_besiegers"
	for town in _towns():
		if town != s:
			town.controlling_org_id = war.side_b
	GameState.world.wars.assign([war])
	var began := SimClock.current_tick
	var said := 0.0
	var hungry := 0.0
	for t in range(1, 200):
		GameState.step_resources(began + t)
		if t == 5:
			said = 1.25 + s.years_of_store()
			check_eq(Trade.cut_off(s.id), Trade.WAR, "it is cut off")
			check(Portents.current(began + t, 40).any(func(item: Dictionary) -> bool:
				return item.get("place", &"") == s.id), "and there is a portent of it")
		if s.is_starving():
			hungry = t / 4.0
			break
	check(hungry >= 4.0 and hungry <= 10.0, "hunger should come within the length of a war: %.1f years" % hungry)
	check_near(said, hungry, 1.5, "about when the sheet said it would")


func _check_unrest_lets_bread_through() -> void:
	var sent: Array[float] = []
	for unrest: float in [0.0, 0.9]:
		var towns := _two_towns()
		towns[0].food_stock = 1600.0
		towns[0].local_ore = 1000.0
		towns[1].unrest = unrest
		Trade.step(4)
		sent.append(towns[1].food_stock)
		check_eq(towns[1].local_ore > 0.0, unrest == 0.0, "nobody sells ore to a town in uproar")
	check(sent[1] > 0.0 and sent[1] < sent[0] * 0.5, "but a little bread gets in: %s" % [sent])
	# Which the years its store is said to last take into account.
	var s := _towns()[1]
	s.grown = 0.9
	var with_it := s.years_of_store()
	check_near(Trade.bread_bought(s.id), sent[1], 0.001, "what got in is what was bought")
	GameState.world.trade_flows.clear()
	check(with_it > s.years_of_store(), "a store lasts longer for what still comes in")


## A ruler's own wagons go by the same roads.
func _check_relief_uses_the_roads() -> void:
	for reach: float in [1.0, 0.0]:
		var towns := _two_towns()
		towns[0].food_stock = 1600.0
		towns[1].reach = reach
		GameState._redistribute_food()
		check_eq(towns[1].food_stock > 0.0, reach > 0.0, "relief should come by an open road only")


## However much the rest have lying in store, one hungry town is sent no more
## than a share of what it eats, or a failed harvest would cost it nothing.
func _check_relief_is_bounded() -> void:
	var towns := _two_towns()
	towns[0].capacity = 1.0e6
	towns[0].food_stock = 2.0e5
	var before := towns[0].food_stock
	GameState._redistribute_food()
	check_gt(towns[1].relief, 0.0, "the hungry town should be sent something")
	check(towns[1].relief <= towns[1].food_use() * SimConfig.FOOD_RELIEF_MOST + 0.001,
		"but not live on others' granaries: %.0f of %.0f eaten" % [towns[1].relief, towns[1].food_use()])
	check_near(towns[1].food_stock, towns[1].relief, 0.001, "what is noted is what came")
	check_near(before - towns[0].food_stock, -towns[0].relief, 0.001, "and what left")
	check_near(towns[1].relief, -towns[0].relief * SimConfig.FOOD_TRANSPORT_EFFICIENCY, 0.001,
		"less what the road took")
	towns[1].food_stock = towns[1].granary()
	GameState._redistribute_food()
	check_eq(towns[1].relief, 0.0, "a full town is sent nothing")
	check_eq(towns[0].relief, 0.0, "and nobody is asked")


## The more of a country lives on others' bread, the more of what its full granaries
## have no room for goes out, or a struck town would wait behind its like. What is not
## left over is not sent for that.
func _check_nothing_rots_beside_a_hungry_town() -> void:
	var sent := {}
	for buyers: int in [1, 3]:
		for grown: float in [1.0, 1.5]:
			SimTestHarness.fresh_world(SEED)
			for id: StringName in GameState.world.settlements.keys().slice(buyers + 1):
				GameState.world.settlements.erase(id)
			Trade._roads_of = null
			var towns := _towns()
			for s in towns:
				s.industry = Industry.MINING
				s.fertility = 1.0
				s.population = 2000.0
				s.capacity = 6000.0
				s.food_stock = 0.0
			check(not towns[1].feeds_itself(), "a mining town buys its bread")
			towns[0].industry = Industry.FARMING
			towns[0].grown = grown
			towns[0].food_stock = towns[0].granary()
			check_near(towns[0].brims_over(), towns[0].food_use() * (grown - 1.0), 0.001, "a full granary has room for no more")
			var share := towns[0].spare_food() * SimConfig.FOOD_RELIEF_SHARE
			GameState._redistribute_food()
			sent[[buyers, grown]] = -towns[0].relief / share
	check_near(sent[[1, 1.5]], sent[[1, 1.0]], 0.001, "one town that waits is sent what it ever was: %s" % sent)
	check_near(sent[[3, 1.0]], 1.0, 0.001, "and so are three, where nothing is left over: %s" % sent)
	check(sent[[3, 1.5]] > 1.3 and sent[[3, 1.5]] <= 3.001, "but more where something is: %s" % sent)


func _check_once_a_year() -> void:
	var towns := _two_towns()
	towns[0].food_stock = 1600.0
	for tick: int in [0, 1, 2, 3, 5]:
		Trade.step(tick)
	check(GameState.world.trade_flows.is_empty(), "nothing should set out but at the turn of a year")
	Trade.step(4)
	check_eq(GameState.world.trade_flows.size(), 1, "and then every road is counted")
	check_gt(GameState.world.trade_volume, 0.0, "and the year's worth added up")


func _check_ledger() -> void:
	var towns := _two_towns()
	towns[0].food_stock = 1600.0
	Trade.step(4)
	var out: Dictionary = Trade.ledger(towns[0].id)[0]
	var into: Dictionary = Trade.ledger(towns[1].id)[0]
	check_eq(out["other"], towns[1].id, "one end's ledger should name the other")
	check(out["out"].has("food") and not out["in"].has("food"), "what left is written as leaving")
	check_near(into["in"]["food"], towns[1].food_stock, 0.001, "and what came as it came")
	towns[1].food_stock = 0.0
	towns[1].starving = true
	check(RegionSheet.lives_by(towns[1], Trade.ledger(towns[1].id)).contains("飢えて"),
		"a hungry town should be said to be")
	towns[1].starving = false
	towns[1].grown = 0.9
	check(RegionSheet.lives_by(towns[1], Trade.ledger(towns[1].id)).contains(towns[0].display_name),
		"a fed one should name where its bread is from")


## The sentence and the lines under it agree, and neither makes much of a cartload.
func _check_sentence() -> void:
	var towns := _two_towns()
	var s := towns[0]
	var near := towns[1]
	var eaten := s.food_use() * SimConfig.TICKS_PER_YEAR
	GameState.world.trade_flows = {"any": {}}
	var road := func(wheat: float, other: StringName) -> Dictionary:
		return {"other": other, "cut": "", "value": 1.0, "in": {"food": wheat}, "out": {}}
	var handful: Array[Dictionary] = [road.call(eaten * 0.002, near.id)]
	s.grown = 1.4
	check(RegionSheet.lives_by(s, handful).contains("己の畑で足りる"),
		"a town that feeds itself should be said to, whatever cartload came in")
	s.grown = 0.9
	check(not RegionSheet.lives_by(s, handful).contains(near.display_name),
		"nor should a town in want be said to live on a cartload")
	s.grown = 0.997
	check(RegionSheet.lives_by(s, handful).contains(near.display_name), "unless a cartload is all it wants")
	s.grown = 0.9
	s.relief = s.food_use() * 0.1
	check(RegionSheet.lives_by(s, handful).contains("国の蔵"), "but by what does keep it")
	check(RegionSheet._cargo(s, handful, "in").contains("国の蔵から"), "which is in the line below")
	var two: Array[Dictionary] = [road.call(eaten * 0.04, near.id), road.call(eaten * 0.08, s.id)]
	check(RegionSheet.lives_by(s, two).contains("麦は%s" % s.display_name), "the largest is named")
	check(RegionSheet._cargo(s, two, "in").contains("（%s ほか）" % s.display_name), "in both")


func _check_same_seed() -> void:
	SimTestHarness.eventful_world(SEED, 400)
	var flows := GameState.world.trade_flows.duplicate(true)
	var volume := GameState.world.trade_volume
	check_gt(float(flows.size()), 5.0, "a lived-in world has traffic")
	SimTestHarness.eventful_world(SEED, 400)
	check_eq(GameState.world.trade_flows, flows, "the same seed should send the same carts")
	check_eq(GameState.world.trade_volume, volume, "worth the same")


func _check_saves() -> void:
	SimTestHarness.fresh_world(SEED)
	SimTestHarness.advance(80)
	var world := GameState.world
	var again := WorldState.from_dict(world.to_dict())
	check_eq(again.trade_flows, world.trade_flows, "traffic should survive a save")
	check_eq(again.trade_volume, world.trade_volume, "and its worth")
	var through: Dictionary = JSON.parse_string(JSON.stringify(world.to_dict()))
	check_eq(WorldState.from_dict(through).trade_flows.size(), world.trade_flows.size(), "and JSON")
	var old := world.to_dict()
	old.erase("trade_flows")
	old.erase("trade_volume")
	var before := WorldState.from_dict(old)
	check(before.trade_flows.is_empty() and before.trade_volume == 0.0, "an old save has empty roads")
	GameState.world = before
	SimTestHarness.advance(4)
	check(not GameState.world.trade_flows.is_empty(), "until its next year turns")
	check_gt(GameState.world.trade_volume, 5.0, "and its trade does not climb from nothing")


func _check_portent() -> void:
	var towns := _two_towns()
	towns[1].starving = true
	GameState.world.global_monster_threat_level = 0.95
	towns[0].industry = Industry.FRONTIER
	Trade.step(4)
	var said := Portents.current(4).filter(func(item: Dictionary) -> bool: return item["glyph"] == &"cart")
	check_eq(said.size(), 1, "a hungry town nothing can reach should be a portent")
	if not said.is_empty():
		check(String(said[0]["title"]).contains("魔物"), "with the reason: %s" % said[0]["title"])
		check_eq(said[0]["place"], towns[1].id, "and the place")
	towns[1].starving = false
	towns[1].grown = 0.9
	towns[1].food_stock = towns[1].food_use() * 6.0
	said = Portents.current(4).filter(func(item: Dictionary) -> bool: return item["glyph"] == &"cart")
	check_eq(said.size(), 1, "and one living off its store should be before it hungers")
	if not said.is_empty():
		check(String(said[0]["title"]).contains("蓄え"), "in other words: %s" % said[0]["title"])
	check(RegionSheet.lives_by(towns[1], []).contains("あと15年"), "the sheet says how long: %s"
		% RegionSheet.lives_by(towns[1], []))
	towns[1].grown = 1.1
	check(Portents.current(4).all(func(item: Dictionary) -> bool: return item["glyph"] != &"cart"),
		"and none once it is fed")


func _check_carts() -> void:
	check_eq(MapCaravans.carts_for("food", 0.0), 0, "no cargo, no cart")
	check_eq(MapCaravans.carts_for("ore", -0.2), 0, "nor for a handful")
	check_eq(MapCaravans.carts_for("wood", -30.0), 1, "a load is a cart, whichever way it goes")
	check(MapCaravans.carts_for("food", 1.0e6) <= MapCaravans.MOST_OF_ONE, "and never a crowd")
