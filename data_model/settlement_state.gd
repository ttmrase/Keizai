class_name SettlementState
extends Resource

## Aggregate state for one settlement. The general populace is never simulated
## as individuals — only as these numbers. Named figures live in NotableIndividual.

@export var id: StringName = &""
@export var display_name: String = ""
@export var population: float = 500.0
@export var unrest: float = 0.0          # 0..1
@export var wealth: float = 100.0
@export var local_ore: float = 0.0
@export var local_wood: float = 0.0
@export var food_stock: float = 200.0
@export var controlling_org_id: StringName = &""
## What this place lives on. Shapes its yields, and decides which guild has a
## reason to be strong here.
@export var industry: StringName = &"farming"
## The house that holds this place locally. Its head is the region's lord, under
## whatever title the current form of government uses.
@export var ruling_house_id: StringName = &""
## Recomputed each power epoch: the guild with most standing here.
@export var dominant_guild_id: StringName = &""
## Recomputed each power epoch: the faction this region is with. A place leans
## toward whoever speaks for its trade and for the family that holds it, which is
## how land ends up counting in the capital.
@export var faction_lean_id: StringName = &""
## What the people here believe. Everywhere starts on the same nameless animism
## and drifts toward whichever organized faith answers the life they are actually
## living.
@export var religion_id: StringName = &""
@export var position: Vector2 = Vector2.ZERO
## Set by the resource step each tick so rules/UI can react to famine without
## recomputing the food balance themselves.
@export var starving: bool = false
## What stands here under a name of its own: {name, thing, tick, person, house,
## event}, oldest first. Written only by GameState.apply, as are the four below;
## see Deeds.
@export var landmarks: Array = []
## The beast still out there, if one has been heard of and not killed: {name,
## since, last, event, fell, called}, `fell` being those who went after it and died,
## `called` whether it was last heard of under a call on this place alone.
@export var beast: Dictionary = {}
@export var beasts_seen: int = 0
## The villages round it that monsters emptied, by name.
@export var villages_lost: Array[String] = []
## Sort of tale -> the tick of the last one here.
@export var last_deeds: Dictionary = {}
## The ground under the place (see Terrain), dealt when the world is made and
## never changed: what it yields against the ordinary, and how many people it
## carries. A world saved before places differed keeps the ground it had, which
## was the same everywhere.
@export var terrain: StringName = &""
@export var fertility: float = 1.0
@export var ore_vein: float = 1.0
@export var timber: float = 1.0
@export var capacity: float = SimConfig.CAPACITY_BEFORE_TERRAIN
## How well the roads reached it in the last year counted: the share of a full
## load of bread the best of them would carry. Written by Trade.
@export var reach: float = 1.0
## The bread its ruler's wagons brought it this season, or, below nothing, took
## from it for others.
@export var relief: float = 0.0
## The share of what its people ate this season that its own fields gave, drought
## and dial and all. Written by the resource step.
@export var grown: float = 1.0
## The most people it has ever had, which is what it fills again towards when it has
## fallen; while it stands below that, grown at the pace of the towns that have not,
## up to what its ground carries. Written by the resource step.
@export var peak: float = 0.0
## How much more its granary would hold but for the calamities called down on single
## places: on this one, or on one it has had to feed. Gone when that is eaten or the
## granary full again. What it hungers for while this lasts is not its own hunger
## (see GameState.step_resources, which alone writes it).
@export var withheld: float = 0.0
## How much of its unrest such calamities have stirred up: what it would lose if
## they had never come. Written by the resource step and by Deeds.
@export var stirred: float = 0.0
## Its people go hungry this season only for such a calamity: nothing called down
## anywhere, they would have eaten. Written by the resource step.
@export var hunger_called: bool = false


## What its people eat in a season.
func food_use() -> float:
	return maxf(1.0, population * SimConfig.FOOD_CONSUMPTION_PER_CAPITA)


## As much food in store as the land lets its people multiply on (see
## SimConfig.LAND_FEEDS_PER_HEAD): what bounds how many of them there are.
func land_feeds() -> float:
	return capacity * SimConfig.LAND_FEEDS_PER_HEAD


## The most food the place can keep.
func granary() -> float:
	return land_feeds() * SimConfig.GRANARY_OVER_LAND


## What it can do without: what lies in store past what it keeps for its own.
func spare_food() -> float:
	return maxf(0.0, food_stock - minf(food_use() * SimConfig.FOOD_KEPT_SEASONS,
		granary() * SimConfig.FOOD_KEPT_BACK))


## What of a season like the last its granary has no room for.
func brims_over() -> float:
	return maxf(0.0, food_stock + (grown - 1.0) * food_use() - granary())


## What it asks of others: how far it is from having enough to live on.
func food_wanted() -> float:
	return maxf(0.0, minf(food_use() * SimConfig.FOOD_WANTED_SEASONS,
		granary() * SimConfig.FOOD_ENOUGH_TO_LIVE) - food_stock)


## How many seasons it could live on what it has in store.
func food_seasons() -> float:
	return food_stock / food_use()


## How many years its store lasts if things stay as they are; INF where what it
## grows, is sent and buys is enough. Behind shut roads nothing is bought, but a
## little bread still finds its way into a town in uproar (see Trade).
func years_of_store() -> float:
	var short := 1.0 - grown - (maxf(0.0, relief) + Trade.bread_bought(id) / SimConfig.TICKS_PER_YEAR) / food_use()
	return INF if short <= 0.0 else food_seasons() / short / SimConfig.TICKS_PER_YEAR


## The share of its ground that is peopled, 0 and up; about 1 is full.
func fullness() -> float:
	return population / maxf(1.0, capacity)


func is_starving() -> bool:
	return starving


## Whether it could live on its own fields in an ordinary year, whatever the
## roads do.
func feeds_itself() -> bool:
	return SimConfig.FOOD_YIELD_PER_CAPITA * Industry.yield_modifier(industry, "food") * fertility \
		>= SimConfig.FOOD_CONSUMPTION_PER_CAPITA


func terrain_label() -> String:
	return Terrain.label(terrain)


func to_dict() -> Dictionary:
	var out := {
		"id": String(id),
		"display_name": display_name,
		"population": population,
		"unrest": unrest,
		"wealth": wealth,
		"local_ore": local_ore,
		"local_wood": local_wood,
		"food_stock": food_stock,
		"controlling_org_id": String(controlling_org_id),
		"industry": String(industry),
		"ruling_house_id": String(ruling_house_id),
		"dominant_guild_id": String(dominant_guild_id),
		"faction_lean_id": String(faction_lean_id),
		"religion_id": String(religion_id),
		"position_x": position.x,
		"position_y": position.y,
		"starving": starving,
		"terrain": String(terrain),
		"fertility": fertility,
		"ore_vein": ore_vein,
		"timber": timber,
		"capacity": capacity,
		"reach": reach,
		"relief": relief,
		"grown": grown,
		"peak": peak,
		"landmarks": landmarks.duplicate(true),
		"beast": beast.duplicate(true),
		"beasts_seen": beasts_seen,
		"villages_lost": villages_lost.duplicate(),
		"last_deeds": last_deeds.duplicate(),
	}
	if withheld > 0.0:
		out["withheld"] = withheld
	if stirred > 0.0:
		out["stirred"] = stirred
	if hunger_called:
		out["hunger_called"] = true
	return out


static func from_dict(d: Dictionary) -> SettlementState:
	var s := SettlementState.new()
	s.id = StringName(d.get("id", ""))
	s.display_name = d.get("display_name", "")
	s.population = float(d.get("population", 0.0))
	s.unrest = float(d.get("unrest", 0.0))
	s.wealth = float(d.get("wealth", 0.0))
	s.local_ore = float(d.get("local_ore", 0.0))
	s.local_wood = float(d.get("local_wood", 0.0))
	s.food_stock = float(d.get("food_stock", 0.0))
	s.controlling_org_id = StringName(d.get("controlling_org_id", ""))
	s.industry = StringName(d.get("industry", "farming"))
	s.ruling_house_id = StringName(d.get("ruling_house_id", ""))
	s.dominant_guild_id = StringName(d.get("dominant_guild_id", ""))
	s.faction_lean_id = StringName(d.get("faction_lean_id", ""))
	s.religion_id = StringName(d.get("religion_id", ""))
	s.position = Vector2(float(d.get("position_x", 0.0)), float(d.get("position_y", 0.0)))
	s.starving = bool(d.get("starving", false))
	s.terrain = StringName(d.get("terrain", ""))
	s.fertility = float(d.get("fertility", 1.0))
	s.ore_vein = float(d.get("ore_vein", 1.0))
	s.timber = float(d.get("timber", 1.0))
	s.capacity = float(d.get("capacity", SimConfig.CAPACITY_BEFORE_TERRAIN))
	s.reach = float(d.get("reach", 1.0))
	s.relief = float(d.get("relief", 0.0))
	s.grown = float(d.get("grown", 1.0))
	# Before anybody counted, what it has now is the most anybody knows of.
	s.peak = float(d.get("peak", s.population))
	s.withheld = float(d.get("withheld", 0.0))
	s.stirred = float(d.get("stirred", 0.0))
	s.hunger_called = bool(d.get("hunger_called", false))
	for entry: Variant in d.get("landmarks", []):
		var copy: Dictionary = (entry as Dictionary).duplicate()
		copy["tick"] = int(copy.get("tick", 0))
		s.landmarks.append(copy)
	s.beast = (d.get("beast", {}) as Dictionary).duplicate(true)
	for key: String in ["since", "last"]:
		if s.beast.has(key):
			s.beast[key] = int(s.beast[key])
	s.beasts_seen = int(d.get("beasts_seen", 0))
	for village: Variant in d.get("villages_lost", []):
		s.villages_lost.append(String(village))
	for sort: String in d.get("last_deeds", {}):
		s.last_deeds[sort] = int(d["last_deeds"][sort])
	return s
