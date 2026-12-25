extends Spec

## The choices made before a world exists: they must not disturb the world a bare
## seed gives, every size and beginning must be one a civilization can live in
## for centuries, and a world code must bring the same beginning back.

const TICKS := 1500

## The land seed 424242 has always given, with the first harvest off the ground it
## was dealt
const LAND_SEED := 424242
const LAND_FIRST := ["ザラ森", &"farming", 645.165807861328, 353.447490692139]


func run() -> void:
	_check_default_is_untouched()
	_check_starts_change_only_the_scene()
	_check_codes()
	for size: String in WorldGenerator.SIZES:
		_check_lives(size, "normal", 4100)
	_check_lives("large", "harsh", 4101)
	_check_lives("small", "harsh", 4102)
	_check_lives("small", "calm", 4103)
	_check_lives("large", "calm", 4104)
	finish()


func _world() -> String:
	return var_to_bytes([GameState.to_dict(), RngService.to_dict()]).hex_encode().sha256_text()


func _check_default_is_untouched() -> void:
	WorldGenerator.generate(LAND_SEED)
	var bare := _world()
	var first: SettlementState = GameState.world.settlements[&"stl_01"]
	check_eq(first.display_name, LAND_FIRST[0], "the first town of a known seed")
	check_eq(first.industry, LAND_FIRST[1], "and what it lives on")
	check_near(first.population, LAND_FIRST[2], 0.0001, "and how many live there")
	check_near(first.food_stock, LAND_FIRST[3], 0.0001, "and what it has in store")
	check_eq(GameState.world.settlements.size(), WorldGenerator.SETTLEMENT_COUNT, "the usual size")
	WorldGenerator.generate(LAND_SEED, {"size": "medium", "start": "normal"})
	check_eq(_world(), bare, "asking for the ordinary world should give the ordinary world")
	WorldGenerator.generate(LAND_SEED, {"size": "vast", "start": "doomed"})
	check_eq(_world(), bare, "a choice that does not exist should change nothing")


## A beginning scales what was drawn; it never draws.
func _check_starts_change_only_the_scene() -> void:
	for size: String in WorldGenerator.SIZES:
		WorldGenerator.generate(12, {"size": size})
		check_eq(GameState.world.settlements.size(), int(WorldGenerator.SIZES[size]), "%s regions" % size)
		var streams := RngService.to_dict()
		var people := GameState.people.keys().map(func(id: StringName) -> String:
			return GameState.people[id].full_name)
		var monsters := {"normal": GameState.world.global_monster_population}
		var food := {"normal": GameState.world.global_food_stock}
		for start: String in ["calm", "harsh"]:
			WorldGenerator.generate(12, {"size": size, "start": start})
			check_eq(RngService.to_dict(), streams, "%s %s should not have drawn more" % [size, start])
			check_eq(GameState.people.keys().map(func(id: StringName) -> String:
				return GameState.people[id].full_name), people, "%s %s has the same people" % [size, start])
			monsters[start] = GameState.world.global_monster_population
			food[start] = GameState.world.global_food_stock
		check(monsters["calm"] < monsters["normal"] and monsters["normal"] < monsters["harsh"],
			"%s: a harsher beginning has more monsters (%s)" % [size, monsters])
		check(food["calm"] > food["normal"] and food["normal"] > food["harsh"],
			"%s: and less food (%s)" % [size, food])


func _check_codes() -> void:
	check_eq(WorldCode.encode(20260908), "KZ1-0135282C-M-N", "the code of the first world")
	for size: String in WorldGenerator.SIZES:
		for start: String in WorldGenerator.STARTS:
			check(WorldCode.SIZE_LABELS.has(size) and WorldCode.START_LABELS.has(start), "labels for each")
			for world_seed: int in [0, 1, 20260908, WorldCode.MAX_SEED]:
				var read := WorldCode.parse(WorldCode.encode(world_seed, size, start))
				check_eq(read, {"seed": world_seed, "size": size, "start": start}, "a code read back")
	var plain := {"seed": 0x2A9F03C1, "size": "large", "start": "calm"}
	for typed: String in ["KZ1-2A9F03C1-L-C", "  kz1-2a9f03c1-l-c ", "ＫＺ１－２Ａ９Ｆ０３Ｃ１－Ｌ－Ｃ",
			"KZ1ー2A9F03C1ーLーC", "KZ1 2A9F03C1 L C", "KZ1　2A9F03C1　L　C", "KZ1 - 2A9F03C1 - L - C"]:
		check_eq(WorldCode.parse(typed), plain, "'%s' should be read as a code" % typed)
	for typed: String in ["KZ1-2A9F03C1-L", "KZ1-2A9F03C1-X-C", "KZ1-GGGG-M-N", "KZ1-123456789-M-N",
			"KZ1--M-N", "KZ2-2A9F03C1-M-N", "KZ12-2A9F03C1-M-N",
			"KZ1 2A9F03C1", "KZ1-"]:
		check(WorldCode.parse(typed).has("error"), "'%s' should be refused, not made a seed" % typed)
	check_eq(WorldCode.parse(""), {}, "nothing typed is no choice")
	check_eq(WorldCode.parse("　 "), {}, "nor are spaces")
	check_eq(WorldCode.parse("42"), {"seed": 42}, "a number is itself")
	check_eq(WorldCode.parse("４２"), {"seed": 42}, "however it is typed")
	check_eq(WorldCode.parse("4294967295"), {"seed": 4294967295}, "up to the largest seed")
	for typed: String in ["春の国", "4294967296", "99999999999999999999999", "-5", "KZおじさん", "a b"]:
		var read := WorldCode.parse(typed)
		check(read.has("seed") and int(read["seed"]) >= 0 and int(read["seed"]) <= WorldCode.MAX_SEED,
			"'%s' should make a seed (%s)" % [typed, read])
		check_eq(WorldCode.parse(typed), read, "the same one every time")
	check(WorldCode.parse("春の国") != WorldCode.parse("秋の国"), "different words, different worlds")

	WorldGenerator.generate(31, {"size": "small", "start": "harsh", "name": "試みの国"})
	check_eq(WorldCode.title_of(GameState.world), "試みの国", "a world goes by the name it was given")
	var made := _world()
	var read := WorldCode.parse(WorldCode.of_world())
	read["name"] = "試みの国"
	WorldGenerator.generate(int(read["seed"]), read)
	check_eq(_world(), made, "a world's own code should begin the same world")
	WorldGenerator.generate(31)
	check(WorldCode.title_of(GameState.world).begins_with(
		GameState.world.settlements[&"stl_01"].display_name), "or by its first town")


func _check_lives(size: String, start: String, world_seed: int) -> void:
	var where := "%s/%s" % [size, start]
	WorldGenerator.generate(world_seed, {"size": size, "start": start})
	SimClock.start(0)
	SimTestHarness.advance(TICKS)
	var regions := int(WorldGenerator.SIZES[size])
	check_eq(GameState.world.settlements.size(), regions, "%s: regions" % where)
	for kind: int in Organization.KIND_NAMES:
		var roots := 0
		for id in GameState.organizations:
			var org: Organization = GameState.organizations[id]
			if org.kind == kind and org.is_root():
				roots += 1
		check_eq(roots, 1, "%s: one root of kind %d" % [where, kind])
	for id in GameState.organizations:
		check(GenealogyValidator.traces_to_root(id), "%s: %s traces to its root" % [where, id])
	var strays := GenealogyValidator.ancestry_failures()
	check_eq(strays.size(), 0, "%s: everybody descends from a founder (%s)" % [where, str(strays.slice(0, 3))])
	check_gt(float(GameState.living_people().size()), 60.0, "%s: people are left" % where)
	check_gt(GameState.world.global_population, 100.0 * regions, "%s: the towns are lived in" % where)
	check_gt(float(GameState.organizations_of_kind(Organization.OrgKind.HOUSE).size()), float(regions),
		"%s: more families than towns" % where)
	check_gt(float(GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size()), 0.0,
		"%s: somebody governs" % where)
	for id in GameState.world.settlements:
		check(GameState.get_organization(GameState.world.settlements[id].ruling_house_id) != null,
			"%s: every town has a family over it" % where)
