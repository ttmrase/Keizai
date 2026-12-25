extends Node

## Everything the player is allowed to do, and nothing else.
##
## Note what is absent: there is no set_leader(), no force_schism(), no way to
## name a ruler, back a faction, or nudge a power score. The signatures below
## accept settlements and magnitudes — never an organization, a person, or an
## ideology. Every political consequence has to arrive the long way round, by
## the simulation reacting to a changed world.
##
## That boundary is also checked mechanically: tests/test_god_power_boundary.gd
## fails the build if anything under res://ui/ writes simulation state directly.

func set_ore_supply_rate(rate: float) -> void:
	GameState.world.ore_supply_rate = clampf(rate, 0.0, 3.0)


func set_wood_supply_rate(rate: float) -> void:
	GameState.world.wood_supply_rate = clampf(rate, 0.0, 3.0)


func set_harvest_modifier(value: float) -> void:
	GameState.world.harvest_rate_modifier = clampf(value, 0.0, 2.0)


func set_monster_spawn_rate(rate: float) -> void:
	GameState.world.monster_spawn_rate = clampf(rate, 0.0, 3.0)


func get_dial(dial: StringName) -> float:
	return GameState.world.get(String(dial))


## Starts a disaster (or a blessing), on one settlement or, with no target, on
## the whole world. Returns the recorded event, or null if there is no such
## calamity or no such place.
func trigger_disaster(definition_id: StringName, target_settlement_id: StringName = &"",
		magnitude: float = 1.0) -> HistoryEvent:
	var def := ContentRegistry.get_disaster(definition_id)
	if def == null:
		push_warning("GodPowerAPI: unknown disaster '%s'" % definition_id)
		return null

	if target_settlement_id != &"" and not GameState.world.settlements.has(target_settlement_id):
		push_warning("GodPowerAPI: unknown settlement '%s'" % target_settlement_id)
		return null

	var inst := DisasterInstance.new()
	inst.disaster_id = GameState.mint_disaster_id()
	inst.definition_id = def.definition_id
	inst.target_settlement_id = target_settlement_id if def.targeted else &""
	inst.magnitude = clampf(magnitude, 0.1, 3.0)
	inst.start_tick = SimClock.current_tick
	inst.duration_ticks = def.duration_ticks

	var place := "世界"
	var template := def.chronicle_template
	var payload := {"disaster": inst.to_dict(), "definition_id": String(def.definition_id)}
	if inst.target_settlement_id != &"":
		place = GameState.world.settlements[inst.target_settlement_id].display_name
		if not def.regional_template.is_empty():
			template = def.regional_template
		# Said apart from the instance, so a reader of the record can find where
		# without knowing how a calamity is stored.
		payload["target_settlement_id"] = String(inst.target_settlement_id)

	return HistoryLog.emit_event(
		HistoryEvent.EventType.DISASTER_OCCURRED,
		SimClock.current_tick,
		template.replace("{name}", def.display_name).replace("{place}", place),
		payload)


func available_disasters() -> Array[DisasterDefinition]:
	return ContentRegistry.all_disasters()
