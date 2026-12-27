extends Spec

## The player shapes the environment and nothing else. This checks that
## structurally rather than by inspection: no screen may write simulation state,
## and no god power may accept a political target.

const UI_DIR := "res://ui"

## Writes that would let the interface reach past the boundary and set an outcome
## directly instead of letting the simulation reach it. Screens may read anything
## they need to display; what they may not do is change it, so these target
## mutation specifically rather than any mention of a political field.
const FORBIDDEN := [
	"HistoryLog.record(",
	"HistoryLog.emit_event(",
	".leader_person_id =",
	".power_score =",
	".member_count =",
	".legitimacy =",
	".dissolved_tick =",
	".ideology =",
	".set_axis(",
	".nudge_axis(",
	"GameState.apply(",
	"RulesEngine.",
	"SchismResolver.",
	"SuccessionResolver.",
	"Demography.",
	"WorldGenerator.generate(",
	# Worlds are made, opened and put away by main; a screen asks.
	"WorldMemory.",
	"SaveManager.load_game(",
	"SaveManager.open_world(",
	"SaveManager.delete_save(",
	"SaveManager.rename_world(",
	"SaveManager.keep_in(",
	# Wars, offices and greatness are decided by the world, never by a screen.
	"CivilWar.step(",
	"CivilWar.try_split(",
	"CivilWar.split_country(",
	"Offices.step(",
	"Offices._refresh(",
	"Offices._mind_the_right(",
	"PowerCalculator.end_the_empty(",
	"take_thinned(",
	"note_left(",
	"_move_house(",
	"note_house_move(",
	"HouseNaming.adopt_into_house(",
	"HouseNaming.restyle_members(",
	"HouseRank.refresh_all(",
	"HouseRank._settle_rank(",
	"HouseRank._move(",
	"Retainers.refresh_all(",
	"Retainers._try_revolt(",
	"Honours.consider_all(",
	"RegimeShift.consider_all(",
	"_note_lost_land(",
	".dignity =",
	"Offices._appoint(",
	"Offices.appoint_war_command(",
	"Offices.settle_war_command(",
	"Offices.leave_the_other_side(",
	"Greatness.step(",
	"Greatness._recognise(",
	"Greatness.consider_war(",
	"Intrigue.step(",
	"Intrigue._begin(",
	"Intrigue._resolve(",
	"Intrigue._carry_out(",
	"Grudges.observe(",
	"Grudges._add(",
	"Doctrines.step(",
	"Doctrines._birth(",
	"Doctrines._adopt(",
	"Doctrines._abandon(",
	# What happened is named by the world as it happens; a screen reads the name.
	"EventNames.coin(",
	"EventNames.again(",
	"EventNames.war(",
	"EventNames.renewed_war(",
	"EventNames.battle(",
	"EventNames.excommunication(",
	"EventNames.assassination(",
	"EventNames.capital_seizure(",
	"EventNames.uprising(",
	"EventNames.regime_change(",
	"EventNames.intrigue(",
	"EventNames.succession(",
	"EventNames.revolt(",
	"EventNames.suppression(",
	"EventNames.house_divided(",
	# The table the 年表 is drawn from is written by the clock alone.
	"Annals.step(",
	"Annals._record(",
	"Annals._thin(",
	".annals =",
	".annals.append(",
	".annals_stride =",
	# The land is dealt when the world is made, and what goes along the roads is
	# the towns' own business: a screen reads roads, flows and ledgers.
	"Terrain.deal(",
	"Trade.step(",
	"Trade._carry",
	"Trade.carry_bread(",
	"Trade.open_the_reach(",
	".trade_flows =",
	".trade_flows[",
	".trade_volume =",
	".capacity =",
	".fertility =",
	".ore_vein =",
	".timber =",
	".reach =",
	".relief =",
	".grown =",
	".peak =",
	".withheld =",
	".stirred =",
	".hunger_called =",
	".monsters_this_year =",
	# A calamity reaches a place through GodPowerAPI and the record, never by
	# being put on the list of those running.
	"active_disasters.append(",
	"_strike_one_place(",
	# What people do when the times come to them is theirs to do.
	"Deeds.step(",
	"Deeds._beast(",
	"Deeds._hunt(",
	"Deeds._harm(",
	"Deeds._hunger(",
	"Deeds._plague(",
	"Deeds._build(",
	"Deeds._record(",
	"Deeds._felt(",
	".deeds.append(",
	".landmarks.append(",
	".beast =",
	".villages_lost.append(",
	".last_deeds[",
	# Who has a place is settled by the houses and written down, in one entry; a
	# screen reads it from LandRecord.
	"RegionalStanding.refresh_all(",
	"RegionalStanding._verify_ruling_house(",
	"RegionalStanding._escheat(",
	"_apply_escheat(",
	".ruling_house_id = ",
	".held_settlement_ids = ",
	".held_settlement_ids.append(",
	".held_settlement_ids.erase(",
	".held_settlement_ids.clear(",
	"\"escheat\": true",
	# The ruptures, and what follows a fall, come when the country is ripe for them.
	"Incidents.consider_all(",
	"Incidents._try_",
	"Incidents._record(",
	"RegimeShift.force_overturn(",
	"RegimeShift._",
	"CivilWar._",
	# Not all of Aftermath: what became of somebody is read by its label.
	"Aftermath.settle_",
	"Aftermath._",
	# What a house is worth, whom it answers to and what it believes.
	"PowerCalculator.recalculate_all(",
	"PowerCalculator.calculate(",
	"PowerCalculator._",
	"Religion.refresh_all(",
	"Religion._",
	"Honours._",
	"Retainers._",
	"HouseCharacter.refresh_all(",
	"HousePartition.step(",
	"HousePartition.try_",
	"HouseRelations.refresh_all(",
	"SocialTies.refresh_all(",
	"PolityFormEvaluator.refresh_all(",
	"PoliticalSystemGenerator.drift_all(",
	".merits.append(",
	".merits.clear(",
	".merits.erase(",
	"_apply_deed(",
	# The clock, the season's reckoning and the world's dice are the world's.
	"step_resources(",
	"_untouched_stores(",
	"GameState._",
	"GameState.from_dict(",
	"GameState.reset(",
	"SimClock.advance_n_ticks_instant(",
	"RngService.stream(",
	"world.set(",
]

## What the world keeps count of, and the dials: read anywhere, written — by any of
## =, += and the rest, or by set() — by the simulation, and the dials through
## GodPowerAPI alone.
const KEPT_BY_THE_WORLD := [
	"unrest", "population", "wealth", "food_stock", "loyalty", "honour", "rank_tier", "standing",
	"power_score", "legitimacy", "member_count", "dignity", "leader_person_id", "ideology", "merits",
	"monster_spawn_rate", "harvest_rate_modifier", "ore_supply_rate", "wood_supply_rate",
]

## Anything on GodPowerAPI naming one of these would be a way to command society
## directly rather than to change the world it lives in.
const FORBIDDEN_API_TERMS := [
	"org", "organization", "leader", "person", "power", "ideology", "faction",
	"guild", "house", "schism", "succession",
]


func run() -> void:
	_check_a_write_is_known_for_one()
	_check_an_entry_point_is_known_for_one()
	_check_ui_never_writes_simulation_state()
	_check_oracle_never_writes_simulation_state()
	_check_god_powers_take_no_political_target()
	_check_nothing_knows_who_is_watched()
	_check_land_passes_only_on_the_record()
	finish()


## Who has a place is a fact of the record: it is set when the world is made and
## loaded, and after that only by an entry being applied.
func _check_land_passes_only_on_the_record() -> void:
	var write := RegEx.create_from_string("ruling_house_id\\s*=[^=]")
	var applied := 0
	for path in _gd_files("res://systems") + _gd_files("res://autoload") + _gd_files("res://data_model"):
		if path.get_file() in ["world_generator.gd", "settlement_state.gd"]:
			continue
		var within := ""
		for line in FileAccess.get_file_as_string(path).split("\n"):
			if line.begins_with("func ") or line.begins_with("static func "):
				within = line
			if write.search(line.get_slice("#", 0)) == null:
				continue
			applied += 1
			check(path.get_file() == "game_state.gd" and within.begins_with("func _apply_"),
				"%s gives land away outside GameState.apply: %s" % [path, line.strip_edges()])
	check_gt(float(applied), 0.0, "the entries that pass land on should be found")


## The lines of a script that write to something the world keeps.
func _writes_in(text: String) -> Array[String]:
	var names := "(?:%s)" % "|".join(PackedStringArray(KEPT_BY_THE_WORLD))
	var write := RegEx.create_from_string("\\.%s\\s*[-+*/%%]?=[^=]|\\.set(?:_deferred)?\\(\\s*&?[\"']%s[\"']" % [names, names])
	var out: Array[String] = []
	for line in text.split("\n"):
		if write.search(line.get_slice("#", 0) + " ") != null:
			out.append(line.strip_edges())
	return out


## The pattern itself: what is a write to it, and what is only a reading.
func _check_a_write_is_known_for_one() -> void:
	for line: String in ["town.unrest = 1.0", "town.population *= 0.5", "s.unrest += 0.5", "house.set(\"power_score\", 9.0)",
			"world.set(&\"harvest_rate_modifier\", 0.0)", "house.standing = Organization.Standing.NOBLE",
			"town.wealth %= 2.0", "town.set('unrest', 0.0)"]:
		check_eq(_writes_in(line).size(), 1, "this writes to the world: %s" % line)
	for line: String in ["if town.unrest == 1.0:", "x = town.population", "if s.wealth >= 3.0 and s.unrest <= 1.0:", "# s.unrest = 1.0"]:
		check(_writes_in(line).is_empty(), "this only reads it: %s" % line)


## The same of the list: the doors to the season's reckoning, by whatever name they
## are reached, and beside them what may be asked of the same files.
func _check_an_entry_point_is_known_for_one() -> void:
	for line: String in ["GameState.step_resources(0)", "state.step_resources(tick)", "GameState._untouched_stores(0, {})",
			"GameState._mood(0.5, 0.0, 0.0, 0.0)", "GameState._move_house(p, id, e)", "GameState.note_left(id)",
			"GameState.note_house_move(p)", "HouseNaming.adopt_into_house(p, id)", "Offices.leave_the_other_side(war, 0)",
			"Trade.open_the_reach()", "Trade.carry_bread(0)"]:
		check(FORBIDDEN.any(func(needle: String) -> bool: return line.contains(needle)),
			"this is a door to the simulation: %s" % line)
	for line: String in ["CivilWar.others_stand(a, b)", "GameState.house_members(id)", "GameState.left_house(id)",
			"HouseNaming.is_of_the_blood(p, house)", "Trade.roads()"]:
		check(not FORBIDDEN.any(func(needle: String) -> bool: return line.contains(needle)),
			"this only asks: %s" % line)


func _check_ui_never_writes_simulation_state() -> void:
	var scripts := _gd_files(UI_DIR)
	check_gt(float(scripts.size()), 0.0, "there should be UI scripts to scan")
	for path in scripts:
		var text := FileAccess.get_file_as_string(path)
		for needle in FORBIDDEN:
			check(not text.contains(needle),
				"%s contains '%s' — screens must not write simulation state" % [path, needle])
		check_eq(_writes_in(text), [] as Array[String], "%s writes what the world keeps" % path)


## The oracle and what it reads from — prophecies, feats, the history book —
## sit between the world and the screens. They name families and guilds, which
## is what a prophecy is about, but they are held to the same rule as a screen:
## the world is read, never written. The god still acts only through GodPowerAPI.
func _check_oracle_never_writes_simulation_state() -> void:
	var scripts := _gd_files("res://game")
	scripts.append("res://autoload/oracle.gd")
	scripts.append("res://autoload/watchlist.gd")
	check_gt(float(scripts.size()), 3.0, "there should be oracle scripts to scan")
	for path in scripts:
		var text := FileAccess.get_file_as_string(path)
		check(not text.is_empty(), "%s should be readable" % path)
		for needle in FORBIDDEN:
			check(not text.contains(needle),
				"%s contains '%s' — the oracle must not write simulation state" % [path, needle])
		check_eq(_writes_in(text), [] as Array[String], "%s writes what the world keeps" % path)


## Watching somebody helps nobody and harms nobody. No rule may so much as ask who
## is being watched: not the systems, not the records, not the autoloads the world
## runs on. Two may touch the list — the save that carries it, and the one line
## that drops it with the rest of a world being put away.
const WATCHERS := ["Watchlist", "Watching.", "Farewells."]

func _check_nothing_knows_who_is_watched() -> void:
	var scripts := _gd_files("res://systems") + _gd_files("res://data_model")
	for path in _gd_files("res://autoload"):
		if not path.get_file() in ["watchlist.gd", "save_manager.gd"]:
			scripts.append(path)
	check_gt(float(scripts.size()), 40.0, "there should be rules to scan")
	for path in scripts:
		var text := FileAccess.get_file_as_string(path)
		if path.get_file() == "world_memory.gd":
			check(text.contains("Watchlist.forget()"), "a world put away should take its list along")
			text = text.replace("Watchlist.forget()", "")
		for word: String in WATCHERS:
			check(not text.contains(word),
				"%s mentions %s — the world must not know who is watched" % [path, word])


func _check_god_powers_take_no_political_target() -> void:
	var source := FileAccess.get_file_as_string("res://autoload/god_power_api.gd")
	check(not source.is_empty(), "god_power_api.gd should be readable")

	for line in source.split("\n"):
		var trimmed := line.strip_edges()
		if not trimmed.begins_with("func ") or trimmed.begins_with("func _"):
			continue
		var signature := trimmed.to_lower()
		var params := signature.substr(signature.find("("))
		for term in FORBIDDEN_API_TERMS:
			check(not params.contains(term),
				"god power '%s' takes a political parameter mentioning '%s'" % [trimmed, term])


func _gd_files(dir_path: String) -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return out
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		var full := dir_path.path_join(name)
		if dir.current_is_dir():
			out.append_array(_gd_files(full))
		elif name.trim_suffix(".remap").ends_with(".gd"):
			out.append(full.trim_suffix(".remap"))
		name = dir.get_next()
	dir.list_dir_end()
	return out
