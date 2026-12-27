class_name Trade
extends RefCounted

## 街道と交易 — what moves between the towns, and along which roads.
##
## Every town is joined to its two nearest neighbours: the roads the map draws
## and the roads the simulation uses are the same ones, read from here. Once a
## year food, ore and timber go one road's length, from whoever has more of them
## to whoever is short. Both ends are a little richer for it, so a town where
## roads meet does better than one at the end of a track.
##
## A road is only as good as what it runs through. Between two states at war
## nothing passes; where the people are up in arms only bread gets through; and
## the more monsters there are, the less arrives, until on the march nobody sets
## out but a little bread under arms. Then the town at the far end lives on what it
## grows, and a mining town grows little.
##
## Nobody chooses a route. What moves is numbers, not events: the year's traffic
## is cached on WorldState (`trade_flows`, `trade_volume`) and written only here.
## No dice are thrown.

const WAR := "war"
const UNREST := "unrest"
const MONSTERS := "monsters"

const CUT_LABELS := {WAR: "戦", UNREST: "不穏", MONSTERS: "魔物"}

const GOODS: Array[String] = ["food", "ore", "wood"]

## The roads of one world, and the world they are of. Towns never move.
static var _roads: Array[Dictionary] = []
static var _roads_of: WorldState = null


## Every road as {key, a, b, length}: `key` is "a|b", `a` the lower id, and the
## list is in the order of the keys. Two worlds from one seed list them alike.
static func roads() -> Array[Dictionary]:
	if _roads_of != GameState.world:
		_roads_of = GameState.world
		_roads = _survey(GameState.world)
	return _roads


static func _survey(world: WorldState) -> Array[Dictionary]:
	var ids: Array[String] = []
	for id: StringName in world.settlements:
		ids.append(String(id))
	ids.sort()
	var found := {}
	for id in ids:
		var near: Array = []
		for other in ids:
			if other != id:
				near.append([_apart(world, id, other), other])
		# Equal distances are settled by name, or the same land could be mapped
		# two ways.
		near.sort_custom(func(x: Array, y: Array) -> bool:
			return x[0] < y[0] if x[0] != y[0] else String(x[1]) < String(y[1]))
		for entry: Array in near.slice(0, 2):
			_lay(found, world, id, String(entry[1]))
	_join_up(found, world, ids)
	var out: Array[Dictionary] = []
	var keys: Array = found.keys()
	keys.sort()
	for key: String in keys:
		out.append(found[key])
	return out


static func _apart(world: WorldState, a: String, b: String) -> float:
	return world.settlements[StringName(a)].position.distance_to(world.settlements[StringName(b)].position)


static func _lay(found: Dictionary, world: WorldState, one: String, other: String) -> void:
	var a := one if one < other else other
	var b := other if one < other else one
	found["%s|%s" % [a, b]] = {"key": "%s|%s" % [a, b], "a": StringName(a), "b": StringName(b),
		"length": _apart(world, a, b)}


## Neighbours alone can leave a land in two halves with no road between them:
## the shortest that would join them is laid as well.
static func _join_up(found: Dictionary, world: WorldState, ids: Array[String]) -> void:
	while not ids.is_empty():
		var reached := {ids[0]: true}
		var grew := true
		while grew:
			grew = false
			for key: String in found:
				var a := String(found[key]["a"])
				var b := String(found[key]["b"])
				if reached.has(a) != reached.has(b):
					reached[a] = true
					reached[b] = true
					grew = true
		var best: Array = []
		for a in ids:
			for b in ids:
				if reached.has(a) and not reached.has(b):
					var length := _apart(world, a, b)
					if best.is_empty() or length < float(best[0]):
						best = [length, a, b]
		if best.is_empty():
			return
		_lay(found, world, best[1], best[2])


## The roads that meet at a town.
static func roads_of(settlement_id: StringName) -> Array[Dictionary]:
	return roads().filter(func(road: Dictionary) -> bool:
		return road["a"] == settlement_id or road["b"] == settlement_id)


## How a road stands: {open, food, cut}. `open` is the share of a full load that
## gets along it, `food` the same for bread, and `cut` why it is shut, or "".
## `raids` is what a calamity laid on a place adds to the monsters there.
static func condition(road: Dictionary, raids: Dictionary = {}) -> Dictionary:
	return _stands(road, raids, Wilds.thick(GameState.world.tick))


static func _stands(road: Dictionary, raids: Dictionary, monsters: float) -> Dictionary:
	var world := GameState.world
	var a: SettlementState = world.settlements[road["a"]]
	var b: SettlementState = world.settlements[road["b"]]
	var open := 1.0
	if a.controlling_org_id != b.controlling_org_id:
		var war := CivilWar.war_of(a.controlling_org_id)
		if war != null and war.involves(b.controlling_org_id):
			return {"open": 0.0, "food": 0.0, "cut": WAR}
		open = SimConfig.TRADE_TOLL
	var raid := maxf(float((raids.get(a.id, {}) as Dictionary).get("raid", 0.0)),
		float((raids.get(b.id, {}) as Dictionary).get("raid", 0.0)))
	var risk := clampf(monsters + raid, 0.0, 1.0) * _exposure(road, a, b)
	if risk >= SimConfig.TRADE_MONSTERS_CLOSE:
		return {"open": 0.0, "food": SimConfig.TRADE_FOOD_UNDER_ARMS, "cut": MONSTERS}
	open *= 1.0 - risk
	if maxf(a.unrest, b.unrest) >= SimConfig.TRADE_UNREST_CLOSES:
		# Bread still finds a way in, or a rising town could never be fed calm.
		return {"open": 0.0, "food": open * SimConfig.TRADE_FOOD_UNDER_UNREST, "cut": UNREST}
	return {"open": open, "food": open, "cut": ""}


## A long road through empty country is watched by nobody; one to the march runs
## through the monsters' own.
static func _exposure(road: Dictionary, a: SettlementState, b: SettlementState) -> float:
	if a.industry == Industry.FRONTIER or b.industry == Industry.FRONTIER:
		return 1.0
	return clampf(float(road["length"]) / SimConfig.TRADE_LONG_ROAD, 0.4, 1.0)


## Called by GameState.step_resources every season; the carts go once a year.
static func step(tick: int, raids: Dictionary = {}) -> void:
	if tick <= 0 or tick % SimConfig.TICKS_PER_YEAR != 0:
		return
	var world := GameState.world
	for id: StringName in world.settlements:
		world.settlements[id].reach = 0.0
	var flows := {}
	var total := 0.0
	var monsters := Wilds.thick(tick)
	for road in roads():
		var a: SettlementState = world.settlements[road["a"]]
		var b: SettlementState = world.settlements[road["b"]]
		var state := _stands(road, raids, monsters)
		var open := float(state["open"])
		a.reach = maxf(a.reach, float(state["food"]))
		b.reach = maxf(b.reach, float(state["food"]))
		var flow := {
			"food": _carry_food(a, b, float(state["food"])),
			"ore": _carry(a, b, &"local_ore", open),
			"wood": _carry(a, b, &"local_wood", open),
			"cut": state["cut"],
		}
		var value := absf(flow["food"]) * SimConfig.TRADE_VALUE_OF_FOOD \
			+ absf(flow["ore"]) * SimConfig.WEALTH_PER_ORE \
			+ absf(flow["wood"]) * SimConfig.WEALTH_PER_WOOD
		var gain := minf(value * SimConfig.TRADE_PROFIT, SimConfig.TRADE_MOST_PROFIT)
		a.wealth = minf(a.wealth + gain, SimConfig.MAX_WEALTH)
		b.wealth = minf(b.wealth + gain, SimConfig.MAX_WEALTH)
		var before: Dictionary = world.trade_flows.get(road["key"], {})
		flow["value"] = lerpf(float(before.get("value", value)), value, SimConfig.TRADE_SMOOTHING)
		flows[road["key"]] = flow
		total += value
	# The first year anybody counts, there is nothing to average it with.
	world.trade_volume = total if world.trade_flows.is_empty() \
		else lerpf(world.trade_volume, total, SimConfig.TRADE_SMOOTHING)
	world.trade_flows = flows


## Whether a call on one place brings monsters down on its roads.
static func raided(regions: Dictionary) -> bool:
	return regions.values().any(func(here: Dictionary) -> bool: return float(here.get("raid", 0.0)) > 0.0)


## How well the roads would reach each town but for such a call. For
## GameState._untouched_stores, which puts back what was.
static func open_the_reach() -> void:
	var monsters := Wilds.thick(GameState.world.tick)
	for road in roads():
		var food := float(_stands(road, {}, monsters)["food"])
		for id: StringName in [road["a"], road["b"]]:
			var s: SettlementState = GameState.world.settlements[id]
			s.reach = maxf(s.reach, food)


## The year's bread alone, as it would go but for such a call; for the same.
static func carry_bread(tick: int) -> void:
	if tick <= 0 or tick % SimConfig.TICKS_PER_YEAR != 0:
		return
	var monsters := Wilds.thick(tick)
	for road in roads():
		_carry_food(GameState.world.settlements[road["a"]], GameState.world.settlements[road["b"]],
			float(_stands(road, {}, monsters)["food"]))


## Bread goes from the better stocked town to the worse, by how many seasons each
## could last. Returns what left, positive when it went from `a` to `b`.
static func _carry_food(a: SettlementState, b: SettlementState, open: float) -> float:
	var use_a := a.food_use()
	var use_b := b.food_use()
	var gap := a.food_stock / use_a - b.food_stock / use_b
	if gap < 0.0:
		return -_carry_food(b, a, open)
	var sent := minf(SimConfig.TRADE_FOOD_RATE * open * gap * use_a * use_b / (use_a + use_b),
		a.spare_food())
	sent = minf(sent, (b.granary() - b.food_stock) / SimConfig.FOOD_TRANSPORT_EFFICIENCY)
	if sent < 1.0:
		return 0.0
	a.food_stock -= sent
	b.food_stock += sent * SimConfig.FOOD_TRANSPORT_EFFICIENCY
	return sent


## Ore and timber go from whoever has more to a head to whoever has less, a
## little of the store each year and never past being even: a rich vein is sold
## all along its roads, and where the whole world digs nothing there is nothing
## to sell. A buyer with full stores buys to spend, not to keep. Signed like the
## food.
static func _carry(a: SettlementState, b: SettlementState, stock: StringName, open: float) -> float:
	var in_a: float = a.get(stock)
	var in_b: float = b.get(stock)
	if in_a * b.population < in_b * a.population:
		return -_carry(b, a, stock, open)
	var till_even := (in_a * b.population - in_b * a.population) / (a.population + b.population)
	var sent := minf(till_even, in_a * SimConfig.TRADE_GOODS_RATE * open)
	if sent < 0.5:
		return 0.0
	a.set(stock, in_a - sent)
	b.set(stock, minf(in_b + sent, SimConfig.MAX_LOCAL_STOCK))
	return sent


# ----------------------------------------------------------------- readings

## What went along the roads of one town in the last year anybody counted, one
## entry a road: {other, cut, in: {food, ore, wood}, out: {...}, value}. Bread is
## counted as it arrived, which is less than was sent.
static func ledger(settlement_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for road in roads_of(settlement_id):
		var flow: Dictionary = GameState.world.trade_flows.get(road["key"], {})
		if flow.is_empty():
			continue
		var first: bool = road["a"] == settlement_id
		var entry := {"other": road["b"] if first else road["a"], "cut": flow["cut"],
			"value": flow["value"], "in": {}, "out": {}}
		for good in GOODS:
			var leaving := float(flow[good]) * (1.0 if first else -1.0)
			if leaving > 0.0:
				entry["out"][good] = leaving
			elif leaving < 0.0:
				entry["in"][good] = -leaving * (SimConfig.FOOD_TRANSPORT_EFFICIENCY if good == "food" else 1.0)
		out.append(entry)
	return out


## The bread that came to a town by road in the last year counted, less what went.
static func bread_bought(settlement_id: StringName) -> float:
	var total := 0.0
	for road in roads_of(settlement_id):
		var leaving := float(GameState.world.trade_flows.get(road["key"], {}).get("food", 0.0)) \
			* (1.0 if road["a"] == settlement_id else -1.0)
		total -= leaving if leaving > 0.0 else leaving * SimConfig.FOOD_TRANSPORT_EFFICIENCY
	return maxf(0.0, total)


## The traffic through one town, in the worth of what passed.
static func traffic_of(settlement_id: StringName) -> float:
	var total := 0.0
	for road in roads_of(settlement_id):
		total += float(GameState.world.trade_flows.get(road["key"], {}).get("value", 0.0))
	return total


## Whether every road to a town is shut, and what shut the most of them; "" while
## any is open, and before the first year is counted.
static func cut_off(settlement_id: StringName) -> String:
	var reasons := {}
	for road in roads_of(settlement_id):
		var cut := String(GameState.world.trade_flows.get(road["key"], {}).get("cut", ""))
		if cut == "":
			return ""
		reasons[cut] = int(reasons.get(cut, 0)) + 1
	var worst := ""
	for cut: String in [WAR, MONSTERS, UNREST]:
		if int(reasons.get(cut, 0)) > int(reasons.get(worst, 0)):
			worst = cut
	return worst


## A saved year's traffic made fit to use again.
static func settled(flows: Variant) -> Dictionary:
	var out := {}
	if not flows is Dictionary:
		return out
	for key: Variant in flows:
		if not flows[key] is Dictionary:
			continue
		var flow: Dictionary = flows[key]
		out[String(key)] = {"food": float(flow.get("food", 0.0)), "ore": float(flow.get("ore", 0.0)),
			"wood": float(flow.get("wood", 0.0)), "cut": String(flow.get("cut", "")),
			"value": float(flow.get("value", 0.0))}
	return out
