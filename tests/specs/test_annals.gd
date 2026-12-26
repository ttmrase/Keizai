extends Spec

## The table of five-yearly samples behind the 年表's graph: kept evenly, kept
## small, carried through a save bit for bit, and read by nothing that decides
## anything.

const SLOT := 9


func run() -> void:
	_check_rows()
	_check_same_seed()
	_check_nothing_depends_on_it()
	_check_bounded()
	_check_round_trip()
	_check_save_from_before()
	SaveManager.delete_save(SLOT)
	finish()


func _check_rows() -> void:
	SimTestHarness.eventful_world(606, 401)
	var rows: Array = GameState.world.annals
	# One at once, then every five years.
	check_eq(rows.size(), 1 + 400 / Annals.FIRST_STRIDE, "a row for every five years, and one to start with")
	check_eq(rows[0][Annals.TICK], 1, "the first is of the world's first season")
	for i in range(1, rows.size()):
		check_eq(rows[i][Annals.TICK], i * Annals.FIRST_STRIDE, "row %d should be on the five years" % i)
	SimTestHarness.advance(Annals.FIRST_STRIDE - 401 % Annals.FIRST_STRIDE)
	var last: Array = GameState.world.annals.back()
	check_eq(last.size(), Annals.COLUMNS, "a row should have every column")
	check_near(last[Annals.POPULATION], GameState.world.global_population, 0.5, "the population noted")
	check_near(last[Annals.UNREST], GameState.world.global_unrest, 0.0006, "the unrest noted")
	check_near(last[Annals.WEALTH], GameState.world.global_wealth, 0.5, "the wealth noted")
	check_near(last[Annals.THREAT], Wilds.of_the_world(int(last[Annals.TICK])), 0.0006, "the threat noted, as every gauge reads it")
	check_near(last[Annals.FAITH], GameState.world.faith_concentration, 0.0006, "the faith noted")
	var unrest := rows.map(func(row: Array) -> float: return row[Annals.UNREST])
	check_gt(unrest.max() - unrest.min(), 0.05, "a troubled world should show in its table")


func _check_same_seed() -> void:
	SimTestHarness.eventful_world(607, 240)
	var first: Array = GameState.world.annals.duplicate(true)
	SimTestHarness.eventful_world(607, 240)
	check_eq(GameState.world.annals, first, "the same seed should write the same table")
	SimTestHarness.fresh_world(608)
	check(GameState.world.annals.is_empty(), "a new world should start with an empty one")
	check_eq(GameState.world.annals_stride, Annals.FIRST_STRIDE, "and at the first stride")


## The world lived twice, once with its table emptied and spoiled at every turn.
func _check_nothing_depends_on_it() -> void:
	SimTestHarness.fresh_world(609)
	SimTestHarness.advance(300)
	var left_alone := _without_the_table()
	SimTestHarness.fresh_world(609)
	for i in 30:
		SimTestHarness.advance(10)
		GameState.world.annals = [] if i % 2 == 0 else [[1, 9e9, 1.0, 9e9, 1.0, 1.0]]
	check(_without_the_table() == left_alone, "nothing else in the world should turn on what the table says")


func _without_the_table() -> PackedByteArray:
	var state := GameState.to_dict()
	(state["world"] as Dictionary).erase("annals")
	(state["world"] as Dictionary).erase("annals_stride")
	return var_to_bytes([state, RngService.to_dict(), HistoryLog.total_recorded])


func _check_bounded() -> void:
	GameState.reset()
	var world := GameState.world
	var most := 0
	# As from a save begun late: its first row falls on no round year.
	for tick in range(3333, 3333 + 40 * 480 * 3):
		world.global_population = float(tick)
		Annals.step(tick)
		most = maxi(most, world.annals.size())
	check(most <= Annals.MAX_ROWS, "the table should never outgrow its bound (%d)" % most)
	check_gt(float(world.annals.size()), Annals.MAX_ROWS * 0.4, "nor be thinned to nothing")
	check_eq(world.annals[0][Annals.TICK], 3333, "the first row should never be dropped")
	check_gt(float(world.annals_stride), float(Annals.FIRST_STRIDE), "a full table should go on less often")
	var ordered := true
	var even := true
	for i in range(1, world.annals.size()):
		var gap: int = world.annals[i][Annals.TICK] - world.annals[i - 1][Annals.TICK]
		ordered = ordered and gap > 0
		if i > 1:
			even = even and gap <= world.annals_stride
		if absf(world.annals[i][Annals.POPULATION] - float(world.annals[i][Annals.TICK])) > 0.5:
			check(false, "a row should keep what it was written with")
	check(ordered, "rows should stay in order")
	check(even, "with no hole wider than the stride")
	GameState.reset()


func _check_round_trip() -> void:
	SimTestHarness.eventful_world(610, 300)
	var world := GameState.world
	world.annals_stride = 40
	var rows: Array = world.annals.duplicate(true)
	check(SaveManager.save_game(SLOT), "saving")
	SimTestHarness.fresh_world(3)
	check(SaveManager.load_game(SLOT), "loading")
	check_eq(GameState.world.annals, rows, "the table should come back as it was")
	check(var_to_bytes(GameState.world.annals) == var_to_bytes(rows), "to the last bit and the type of every number")
	check_eq(GameState.world.annals_stride, 40, "with its stride")
	# And through JSON, which knows no whole numbers.
	var through: Dictionary = JSON.parse_string(JSON.stringify(GameState.world.to_dict()))
	var settled: Array = WorldState.from_dict(through).annals
	check_eq(settled.size(), rows.size(), "JSON should lose no row")
	for i in settled.size():
		check(settled[i][Annals.TICK] is int and settled[i][Annals.TICK] == rows[i][Annals.TICK],
			"a row's season should be a whole number again")
		check_near(settled[i][Annals.UNREST], rows[i][Annals.UNREST], 1e-9, "and its numbers what they were")


func _check_save_from_before() -> void:
	SimTestHarness.fresh_world(611)
	SimTestHarness.advance(210)
	var old := GameState.to_dict()
	(old["world"] as Dictionary).erase("annals")
	(old["world"] as Dictionary).erase("annals_stride")
	GameState.from_dict(old)
	check(GameState.world.annals.is_empty(), "an old save should load with an empty table")
	SimTestHarness.advance(1)
	check_eq(GameState.world.annals.size(), 1, "and start it with its next season")
	check_eq(GameState.world.annals[0][Annals.TICK], 211, "not before")
	SimTestHarness.advance(9)
	check_eq(GameState.world.annals.size(), 2, "and go on at the round years")
	check_eq(WorldState.from_dict({"annals": [["x"], 3, [4, 1.0]]}).annals, [], "rows that are not rows are left out")
