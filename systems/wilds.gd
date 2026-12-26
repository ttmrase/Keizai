class_name Wilds
extends RefCounted

## How thick the monsters are, for whoever has to say it or drive a cart through
## them: 0 is a land nobody fears to walk, 1 one where nobody does.
##
## The world's threat level sets monsters against people, and so a country grown
## large and well hunted reads nothing at all, however many are sent. They are sent
## all the same: they come down on the towns (Deeds), they lie along the roads
## (Trade), and a beast with a name may be out there. This is the reading of all of
## it together — of the world, and of one place — so that no gauge says nothing
## while the sheet under it names a beast.
##
## The people of a town die and grow afraid by the threat alone (see
## GameState.step_resources): that is what the hunters hold down.

## What a great incursion counts for at its height.
const INCURSION := 0.6
## The least a place reads where a beast with a name is still abroad.
const BEAST := 0.25


## What the god sends over the whole world: nothing at an ordinary dial, everything
## at the top of it, and an incursion while it lasts.
static func sent(tick: int) -> float:
	var most := clampf((GameState.world.monster_spawn_rate - 1.0) / 2.0, 0.0, 1.0)
	for inst in GameState.world.active_disasters:
		if inst.target_settlement_id != &"" or not inst.is_active(tick):
			continue
		var def := ContentRegistry.get_disaster(inst.definition_id)
		if def != null and def.effects.has("monster_influx"):
			most = maxf(most, INCURSION * def.intensity_at(inst.progress(tick)) * inst.magnitude)
	return minf(most, 1.0)


## What a traveller meets anywhere: those that threaten the people as a whole, or
## those that are sent, whichever is more.
static func thick(tick: int) -> float:
	return maxf(GameState.world.global_monster_threat_level, sent(tick))


## The world's gauge. A beast abroad at one town of eight is an eighth of what that
## town reads.
static func of_the_world(tick: int) -> float:
	var out_there := 0
	for id: StringName in GameState.world.settlements:
		out_there += int(not Deeds.beast_abroad(GameState.world.settlements[id], tick).is_empty())
	return maxf(thick(tick), BEAST * float(out_there) / maxf(1.0, float(GameState.world.settlements.size())))


## One place's gauge: `raid` is what a calamity laid on it alone adds there.
static func at(s: SettlementState, tick: int, raid := 0.0) -> float:
	var here := clampf(thick(tick) + raid, 0.0, 1.0)
	return here if Deeds.beast_abroad(s, tick).is_empty() else maxf(here, BEAST)
