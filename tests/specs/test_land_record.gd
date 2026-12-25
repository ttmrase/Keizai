extends Spec

## 土地の物語: that the lords the record gives a place are the lords it had, and
## that what is printed of each adds up.


func run() -> void:
	_check_lords()
	finish()


func _at(id: StringName) -> SettlementState:
	return GameState.world.settlements[id]


## Follows who really holds each place, season by season, through a world that
## has been through something, and holds the record's account against it.
func _check_lords() -> void:
	for world_seed: int in [41, 77, 5]:
		SimTestHarness.fresh_world(world_seed)
		var real := {}
		for id in GameState.world.settlements:
			real[id] = [[_at(id).ruling_house_id, 0]]
		for t in 2400:
			SimTestHarness.advance(1)
			for id in GameState.world.settlements:
				if real[id].back()[0] != _at(id).ruling_house_id:
					real[id].append([_at(id).ruling_house_id, SimClock.current_tick])
		var told := 0
		var untold := 0
		for id: StringName in GameState.world.settlements:
			var lords := LandRecord.lords_of(id)
			check(not lords.is_empty(), "every place should have a lord on record")
			check_eq(lords[0]["how"], "founding", "from the first day")
			check_eq(lords.back()["house"], _at(id).ruling_house_id, "down to the one it has now")
			var truth: Array = real[id]
			# A holder replaced within the season it came is in the record and was
			# never seen from outside, so the truth is looked for in the account
			# and not the other way about.
			var at := 0
			for held: Array in truth:
				var found := at
				while found < lords.size() and (lords[found]["house"] != held[0]
						or (int(lords[found]["tick"]) > 0 and int(lords[found]["tick"]) != int(held[1]))):
					found += 1
				if found >= lords.size():
					# Two families died out one after the other and each time the
					# land went without a word: nobody can say who the first was,
					# and the story must not pretend that the date is known.
					untold += 1
					check(not _written(id, held[1]) and String(lords[at]["how"]) == "unrecorded",
						"%s: %s from %d is missing from the story"
							% [_at(id).display_name, held[0], held[1]])
					continue
				if int(lords[found]["tick"]) < 0:
					untold += 1
					check(not _written(id, held[1]), "what was written down should be dated")
				else:
					told += 1
				at = found + 1
			for lord in lords:
				check(LandRecord.HOW_LABELS.has(lord["how"]), "every way of coming by land has a word")
				var line := RegionSheet.lord_line(lord, lord == lords.back())
				_check_years(line)
				check(not line.is_empty() and not line.contains("-"), "and reads: %s" % line)
		print("    seed %d: %d changes of lord told, %d without a record" % [world_seed, told, untold])
		check_gt(float(told), float(untold), "most of a place's story should be on record")


## Whether the record has the place given to somebody in this very season.
func _written(id: StringName, tick: int) -> bool:
	for e in HistoryLog.backbone:
		if e.tick == tick and e.event_type == HistoryEvent.EventType.POWER_TRANSFER \
				and String(e.payload.get("seized_settlement", "")) == String(id):
			return true
	return false


## "82年〜290年（208年）": a reader who takes one from the other must get the third.
func _check_years(line: String) -> void:
	var found := RegEx.create_from_string("^(\\d+)年〜(\\d*)年?（(\\d+)年）").search(line)
	if found == null:
		return
	var until := int(found.get_string(2)) if not found.get_string(2).is_empty() else SimClock.year()
	check_eq(int(found.get_string(3)), until - int(found.get_string(1)), "the years in: %s" % line)
