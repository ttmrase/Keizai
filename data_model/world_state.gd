class_name WorldState
extends Resource

## The environment the player manipulates, and the aggregate numbers it produces.
##
## The four *_rate / *_modifier dials are the ONLY fields the player writes to
## (through GodPowerAPI). Everything political reacts to the values below; nothing
## political is written here.

@export var tick: int = 0
@export var seed: int = 0

## How the world was begun, chosen before it existed and never changed after:
## what its code is written from (see WorldCode). The name is the player's own.
@export var start_size: String = "medium"
@export var start_kind: String = "normal"
@export var world_name: String = ""

@export var settlements: Dictionary[StringName, SettlementState] = {}

# Cached sums of settlement values, refreshed each tick for fast UI/PowerCalculator reads.
@export var global_ore: float = 0.0
@export var global_wood: float = 0.0
@export var global_food_stock: float = 0.0
@export var global_population: float = 0.0
@export var global_wealth: float = 0.0
@export var global_unrest: float = 0.0

# 0 = total crop failure, 1 = normal, >1 = bounty.
@export var global_harvest_modifier: float = 1.0
@export var global_monster_population: float = 120.0
@export var global_monster_threat_level: float = 0.0

# --- Player dials ---
@export var ore_supply_rate: float = 1.0
@export var wood_supply_rate: float = 1.0
@export var harvest_rate_modifier: float = 1.0
@export var monster_spawn_rate: float = 1.0

## The monster dial as it stood when the year turned: what the towns answer to all
## year. Each does so in a season of its own (see Deeds), and one that read the dial
## of that season could be picked out by turning it for that season alone. Written
## by the resource step.
@export var monsters_this_year: float = 1.0

@export var active_disasters: Array[DisasterInstance] = []

## Rolling count of disasters that began recently. Drives the temple faction's
## power without it needing to read the history log.
@export var recent_disaster_pressure: float = 0.0

## How far the bar for a rank in service currently stands above where it started.
## A knighthood is worth what the world says it is worth, and the world changes
## its mind slowly — moved a little each epoch toward what the current spread of
## titles deserves, rather than recomputed outright, which would flip a whole
## cohort of households up and down a rung together every other season.
@export var service_rank_inflation: float = 0.0
## Largest magnitude among currently active disasters; drives the mage guild.
@export var peak_disaster_magnitude: float = 0.0
## Aggregate suppression applied to monster growth by whoever is hunting them.
## Written by PowerCalculator's epoch pass, read by the resource step.
@export var monster_suppression: float = 0.0
## Share of the world held by its single largest faith, 0..1. A country that all
## prays the same way is a different country from one that does not.
@export var faith_concentration: float = 0.0
## Wars in progress. Opened and closed only through the record (see WarState);
## how each is going is cached on it.
@export var wars: Array[WarState] = []
## Heads whose rise history will judge once enough time has passed to know
## whether it lasted (see Greatness). Cached: {person_id, house_id, due, from, to}.
@export var great_pending: Array = []
## Who resents whom, and why (see Grudges). Each is a discrete fact written by
## GameState.apply from the event that caused it; only how far it has faded is
## worked out on reading. {id, holder, target, holder_person, target_person,
## strength, updated, since, cause, kind, why, causes, generations}
@export var grudges: Array = []
@export var next_grudge_id: int = 1
## Quarrels at court still being fought (see Intrigue). Opened, advanced and
## closed only through the record. {id, polity, instigator, target, ...}
@export var intrigues: Array = []
## How the world was doing, noted every few years for the 年表's graph: rows of
## [tick, population, unrest, wealth, monster threat, share of the largest
## faith, worth of the year's trade]. Written by Annals and read by nothing that decides anything.
@export var annals: Array = []
## Seasons between two rows. Doubles whenever the table fills up.
@export var annals_stride: int = Annals.FIRST_STRIDE
## What went along each road in the last year counted, and the worth of a year's
## traffic in the whole world, evened out over a few years (see Trade, which
## alone writes them). "a|b" -> {food, ore, wood, value, cut}: a good is positive
## when it went from a to b, and `cut` says why the road was shut, or "".
@export var trade_flows: Dictionary = {}
@export var trade_volume: float = 0.0


## Enough monsters abroad for every town to live in fear of them.
func monsters_high() -> bool:
	return global_monster_threat_level >= 0.5


func get_settlement(id: StringName) -> SettlementState:
	return settlements.get(id)


func to_dict() -> Dictionary:
	var settle := {}
	for k in settlements:
		settle[String(k)] = settlements[k].to_dict()
	var disasters: Array = []
	for d in active_disasters:
		disasters.append(d.to_dict())
	var fighting: Array = []
	for w in wars:
		fighting.append(w.to_dict())
	var out := {
		"wars": fighting,
		"great_pending": great_pending.duplicate(true),
		"grudges": grudges.duplicate(true),
		"next_grudge_id": next_grudge_id,
		"intrigues": intrigues.duplicate(true),
		"annals": annals.duplicate(true),
		"annals_stride": annals_stride,
		"trade_flows": trade_flows.duplicate(true),
		"trade_volume": trade_volume,
		"tick": tick,
		"seed": seed,
		"start_size": start_size,
		"start_kind": start_kind,
		"world_name": world_name,
		"settlements": settle,
		"global_ore": global_ore,
		"global_wood": global_wood,
		"global_food_stock": global_food_stock,
		"global_population": global_population,
		"global_wealth": global_wealth,
		"global_unrest": global_unrest,
		"global_harvest_modifier": global_harvest_modifier,
		"global_monster_population": global_monster_population,
		"global_monster_threat_level": global_monster_threat_level,
		"ore_supply_rate": ore_supply_rate,
		"wood_supply_rate": wood_supply_rate,
		"harvest_rate_modifier": harvest_rate_modifier,
		"monster_spawn_rate": monster_spawn_rate,
		"active_disasters": disasters,
		"recent_disaster_pressure": recent_disaster_pressure,
		"service_rank_inflation": service_rank_inflation,
		"peak_disaster_magnitude": peak_disaster_magnitude,
		"monster_suppression": monster_suppression,
		"faith_concentration": faith_concentration,
	}
	# Only while it differs: what is not written is as the dial stands.
	if monsters_this_year != monster_spawn_rate:
		out["monsters_this_year"] = monsters_this_year
	return out


static func from_dict(d: Dictionary) -> WorldState:
	var w := WorldState.new()
	w.tick = int(d.get("tick", 0))
	w.seed = int(d.get("seed", 0))
	# Every world made before there was a choice was this one.
	w.start_size = String(d.get("start_size", "medium"))
	w.start_kind = String(d.get("start_kind", "normal"))
	w.world_name = String(d.get("world_name", ""))
	var settle: Dictionary[StringName, SettlementState] = {}
	for k in d.get("settlements", {}):
		settle[StringName(k)] = SettlementState.from_dict(d["settlements"][k])
	w.settlements = settle
	w.global_ore = float(d.get("global_ore", 0.0))
	w.global_wood = float(d.get("global_wood", 0.0))
	w.global_food_stock = float(d.get("global_food_stock", 0.0))
	w.global_population = float(d.get("global_population", 0.0))
	w.global_wealth = float(d.get("global_wealth", 0.0))
	w.global_unrest = float(d.get("global_unrest", 0.0))
	w.global_harvest_modifier = float(d.get("global_harvest_modifier", 1.0))
	w.global_monster_population = float(d.get("global_monster_population", 0.0))
	w.global_monster_threat_level = float(d.get("global_monster_threat_level", 0.0))
	w.ore_supply_rate = float(d.get("ore_supply_rate", 1.0))
	w.wood_supply_rate = float(d.get("wood_supply_rate", 1.0))
	w.harvest_rate_modifier = float(d.get("harvest_rate_modifier", 1.0))
	w.monster_spawn_rate = float(d.get("monster_spawn_rate", 1.0))
	w.monsters_this_year = float(d.get("monsters_this_year", w.monster_spawn_rate))
	var disasters: Array[DisasterInstance] = []
	for entry in d.get("active_disasters", []):
		disasters.append(DisasterInstance.from_dict(entry))
	w.active_disasters = disasters
	w.recent_disaster_pressure = float(d.get("recent_disaster_pressure", 0.0))
	w.service_rank_inflation = float(d.get("service_rank_inflation", 0.0))
	w.peak_disaster_magnitude = float(d.get("peak_disaster_magnitude", 0.0))
	w.monster_suppression = float(d.get("monster_suppression", 0.0))
	w.faith_concentration = float(d.get("faith_concentration", 0.0))
	var fighting: Array[WarState] = []
	for entry in d.get("wars", []):
		fighting.append(WarState.from_dict(entry))
	w.wars = fighting
	var waiting: Array = []
	for entry in d.get("great_pending", []):
		if entry is Dictionary:
			var copy: Dictionary = entry.duplicate()
			copy["due"] = int(copy.get("due", 0))
			waiting.append(copy)
	w.great_pending = waiting
	# Saved before grudges existed: none are invented — the quarrels already in
	# the record were never written down as grudges, and nobody remembers them.
	var held: Array = []
	for entry in d.get("grudges", []):
		if entry is Dictionary:
			held.append(Grudges.settled(entry))
	w.grudges = held
	w.next_grudge_id = int(d.get("next_grudge_id", held.size() + 1))
	var fought: Array = []
	for entry in d.get("intrigues", []):
		if entry is Dictionary:
			fought.append(Intrigue.settled(entry))
	w.intrigues = fought
	# Saved before the table existed: it starts empty, and is not filled in.
	w.annals = Annals.settled(d.get("annals", []))
	w.annals_stride = maxi(1, int(d.get("annals_stride", Annals.FIRST_STRIDE)))
	# Saved before the roads carried anything: they stand empty till the year turns.
	w.trade_flows = Trade.settled(d.get("trade_flows", {}))
	w.trade_volume = float(d.get("trade_volume", 0.0))
	return w
