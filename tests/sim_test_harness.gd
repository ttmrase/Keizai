class_name SimTestHarness
extends RefCounted

## Shared setup for the invariant suite. Fast-forwarding calls the tick function
## directly instead of waiting on the real-time accumulator, which is what makes
## a fifty-thousand-tick run finish in seconds.

const DEFAULT_SEED := 424242


static func fresh_world(world_seed: int = DEFAULT_SEED) -> void:
	WorldGenerator.generate(world_seed)
	SimClock.start(0)
	SimClock.set_time_scale(0.0)


static func advance(ticks: int) -> void:
	SimClock.advance_n_ticks_instant(ticks)


## `world_seed` and the seeds after it whose worlds begin with as many towns living
## on bread they buy: for a check about such a country, when what its people get up
## to has made another history of the one it was written on.
static func alike(world_seed: int, count := 6) -> Array[int]:
	var out: Array[int] = []
	var wanted := -1
	for other in range(world_seed, world_seed + 200):
		fresh_world(other)
		var buying := 0
		for s: SettlementState in GameState.world.settlements.values():
			buying += int(not s.feeds_itself())
		if wanted < 0:
			wanted = buying
		if buying == wanted:
			out.append(other)
		if out.size() == count:
			break
	return out


## One state, and nobody fighting over it.
static func undivided() -> bool:
	return GameState.world.wars.is_empty() \
		and GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size() == 1


## A world that has actually been through something: monsters, a famine, and a
## couple of disasters, so schism and succession rules have reason to fire.
static func eventful_world(world_seed: int, ticks: int) -> void:
	fresh_world(world_seed)
	GodPowerAPI.set_monster_spawn_rate(2.2)
	advance(int(ticks * 0.25))
	GodPowerAPI.set_harvest_modifier(0.35)
	GodPowerAPI.trigger_disaster(&"drought", &"", 1.5)
	advance(int(ticks * 0.25))
	GodPowerAPI.set_harvest_modifier(1.2)
	GodPowerAPI.set_ore_supply_rate(2.4)
	GodPowerAPI.trigger_disaster(&"plague", &"", 1.2)
	advance(int(ticks * 0.25))
	GodPowerAPI.set_monster_spawn_rate(0.4)
	advance(ticks - int(ticks * 0.75))
