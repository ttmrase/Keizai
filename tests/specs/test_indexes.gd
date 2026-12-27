extends Spec

## GameState keeps the living, a house's members, and everyone who held a seat
## or an office beside the record, so that no season has to walk everybody who
## ever lived. Each of those lists is compared here with the walk it replaces —
## the same people in the same order, since the order decides the dice — all
## through a long and eventful world, after a load, and after another world.

const SLOT := 9
const TICKS := 2400
## Not a multiple of any epoch, so the lists are met at every point of a year.
const STRIDE := 61


func run() -> void:
	SimTestHarness.fresh_world(515)
	_compare_all("a world just made")
	_check_a_long_world()
	_check_after_a_load()
	_check_another_world()
	_check_handed_out_as_copies()
	_check_forgetting()
	_check_fingerprint()
	_check_no_season_reads_the_dead()
	finish()


func _check_a_long_world() -> void:
	# The same dictionary object all the way through: kept up, never rebuilt.
	var ordinals: Dictionary = GameState._ordinals
	var done := 0
	var stage := 0
	while done < TICKS:
		if done >= stage * TICKS / 4:
			_push_the_world(stage)
			stage += 1
		SimTestHarness.advance(STRIDE)
		done += STRIDE
		_compare_all("tick %d" % SimClock.current_tick)
	check(is_same(ordinals, GameState._ordinals),
		"the lists are kept up event by event, not rebuilt")
	check_gt(float(GameState.people.size()), float(GameState.living_count()) * 3.0,
		"the world is old enough for the dead to outnumber the living")
	check_gt(float(GameState.people_with_roles().size()), 100.0, "many have held a seat")
	check_gt(float(GameState.people_with_office().size()), 20.0, "and some a great office")


func _push_the_world(stage: int) -> void:
	match stage:
		0:
			GodPowerAPI.set_monster_spawn_rate(2.2)
		1:
			GodPowerAPI.set_harvest_modifier(0.35)
			GodPowerAPI.trigger_disaster(&"drought", &"", 1.5)
		2:
			GodPowerAPI.set_harvest_modifier(1.2)
			GodPowerAPI.trigger_disaster(&"plague", &"", 1.2)
		3:
			GodPowerAPI.set_monster_spawn_rate(0.4)


## The lists belong to the world that was loaded, whatever world was there
## before it: the same save goes on the same way both times.
func _check_after_a_load() -> void:
	check(SaveManager.save_game(SLOT), "saving should succeed")
	check(SaveManager.load_game(SLOT), "loading should succeed")
	SimTestHarness.advance(240)
	var went_on := _chronicle()
	WorldGenerator.generate(77)
	SimTestHarness.advance(20)
	check(SaveManager.load_game(SLOT), "loading it again should succeed")
	_compare_all("a world just loaded")
	SimTestHarness.advance(120)
	_compare_all("a loaded world, thirty years on")
	SimTestHarness.advance(120)
	_compare_all("a loaded world, sixty years on")
	check_eq(_chronicle(), went_on, "the same save has the same history after it")
	SaveManager.delete_save(SLOT)


## Nothing of the last world may be left in the next one.
func _check_another_world() -> void:
	var before := GameState.living_people()
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		GameState.house_members(house.org_id, false)
	var left: Array[WeakRef] = []
	for id in GameState.people:
		left.append(weakref(GameState.people[id]))
	SimTestHarness.fresh_world(516)
	# Before anything is asked of the new world, and with only these still held here.
	check_eq(left.filter(func(p: WeakRef) -> bool: return p.get_ref() != null).size(), before.size(),
		"a world that was left is let go of")
	_compare_all("the next world")
	for p in GameState.living_people():
		check(not before.has(p), "nobody of the last world lives in the next")
	SimTestHarness.advance(200)
	_compare_all("the next world, fifty years on")


## A caller may sort or empty what it was given without spoiling the order for
## everybody after it.
func _check_handed_out_as_copies() -> void:
	GameState.living_people().reverse()
	GameState.people_with_roles().reverse()
	GameState.people_with_office().reverse()
	GameState.active_organizations().reverse()
	GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false).reverse()
	for id in GameState.organizations:
		GameState.tenures_of(id).clear()
		GameState.house_members(id).clear()
		GameState.house_members(id, false).clear()
	_compare_all("after callers changed their own lists")


## The census fingerprint is the proof that a change for speed moved nothing, so
## it must see the last bit of a float.
func _check_fingerprint() -> void:
	var census: GDScript = load("res://tools/census.gd")
	var one_way := 0.1 + 0.2
	var other_way := 0.3
	check(one_way != other_way, "two sums a single bit apart")
	check(census.exact_text({"x": [one_way]}) != census.exact_text({"x": [other_way]}),
		"the fingerprint tells them apart")


## A field written past the record is seen once the lists are told.
func _check_forgetting() -> void:
	var guild := GameState.root_of_kind(Organization.OrgKind.GUILD)
	var p := GameState.living_people()[0]
	var t := RoleTenure.new()
	t.org_id = guild.org_id
	t.start_tick = 0
	t.end_tick = 40
	p.role_history.append(t)
	GameState.forget_indexes()
	_compare_all("after a tenure written by hand")
	check(GameState.people_with_roles().has(p), "and the person is among those who led")


## The claim itself, by count: none of the systems a season runs may go through
## GameState.people. A name is only allowed here with a reason.
func _check_no_season_reads_the_dead() -> void:
	# restyle_members: only when somebody renames a house by hand.
	# genealogy_validator: a check run by tests and tools, never by a season.
	var allowed := ["house_naming.gd", "genealogy_validator.gd"]
	var walk := RegEx.create_from_string(
		"\\bfor\\b[^\\n]*\\bin\\s+GameState\\.people\\s*:|GameState\\.people\\.(values|keys)\\(")
	for text: String in ["for id in GameState.people:", "for id: StringName in GameState.people :",
			"for p in GameState.people.values():", "var ids := GameState.people.keys()"]:
		check(walk.search(text) != null, "'%s' is a walk over everybody" % text)
	check(walk.search("var n := GameState.people.size()") == null, "counting them is not")
	for dir: String in ["res://systems", "res://autoload"]:
		for file: String in DirAccess.get_files_at(dir):
			if not file.ends_with(".gd") or allowed.has(file):
				continue
			var text := FileAccess.get_file_as_string(dir.path_join(file))
			check(walk.search(text) == null,
				"%s should not walk everybody who ever lived" % file)


# ------------------------------------------------------------- the comparison

func _compare_all(when: String) -> void:
	var living: Array[NotableIndividual] = []
	var led: Array[NotableIndividual] = []
	var served: Array[NotableIndividual] = []
	var members := {}
	var everyone := {}
	var tenures := {}
	for id in GameState.people:
		var p: NotableIndividual = GameState.people[id]
		if p.is_alive():
			living.append(p)
		if not p.role_history.is_empty():
			led.append(p)
		if not p.office_history.is_empty():
			served.append(p)
		if p.house_org_id != &"":
			if p.is_alive():
				_put(members, p.house_org_id, p)
			_put(everyone, p.house_org_id, p)
		for t in p.role_history:
			_put(tenures, t.org_id, [p, t])

	check(GameState.living_people() == living, "%s: the living" % when)
	check_eq(GameState.living_count(), living.size(), "%s: how many live" % when)
	check(GameState.people_with_roles() == led, "%s: who ever led" % when)
	check(GameState.people_with_office() == served, "%s: who ever served" % when)

	var active: Array[Organization] = []
	var archetypes := {}
	var every := {}
	for id in GameState.organizations:
		var org: Organization = GameState.organizations[id]
		if not every.has(org.kind):
			every[org.kind] = [] as Array[Organization]
		(every[org.kind] as Array[Organization]).append(org)
		if org.is_active():
			active.append(org)
			archetypes[org.archetype_id] = int(archetypes.get(org.archetype_id, 0)) + 1
		if org.kind == Organization.OrgKind.HOUSE:
			check(_same(GameState.house_members(id), members.get(id, [])),
				"%s: the living of %s" % [when, org.display_name])
			check(_same(GameState.house_members(id, false), everyone.get(id, [])),
				"%s: everybody of %s" % [when, org.display_name])
		check(_same_pairs(GameState.tenures_of(id), tenures.get(id, [])),
			"%s: who held %s" % [when, org.display_name])
		check(_same_pairs(_roll(id), _by_start(tenures.get(id, []))),
			"%s: the roll of %s" % [when, org.display_name])
		check_eq(SuccessionResolver._previous_leader_id(org), _previous_by_walking(id),
			"%s: who last led %s" % [when, org.display_name])
		check(HistoryLog.find_event(org.origin_event_id) == _event_by_walking(org.origin_event_id),
			"%s: the event that made %s" % [when, org.display_name])
	check(GameState.active_organizations() == active, "%s: the active bodies" % when)
	for kind: Organization.OrgKind in Organization.OrgKind.values():
		check(GameState.organizations_of_kind(kind, false) == every.get(kind, [] as Array[Organization]),
			"%s: every body of kind %d there ever was" % [when, kind])
	var counted := RulesEngine._count_archetypes()
	check_eq(counted.size(), archetypes.size(), "%s: the kinds of body" % when)
	for archetype: StringName in archetypes:
		check_eq(counted.get(archetype, 0), archetypes[archetype],
			"%s: how many %s" % [when, archetype])
	check(HistoryLog.find_event(&"evt_none") == null, "%s: an event that never was" % when)


func _roll(org_id: StringName) -> Array:
	return GameState.leader_roll(org_id).map(
		func(row: Dictionary) -> Array: return [row["person"], row["tenure"]])


func _by_start(pairs: Array) -> Array:
	var out := pairs.duplicate()
	out.sort_custom(func(a: Array, b: Array) -> bool:
		if a[1].start_tick != b[1].start_tick:
			return a[1].start_tick < b[1].start_tick
		return String(a[0].person_id) < String(b[0].person_id))
	return out


func _put(into: Dictionary, key: StringName, value: Variant) -> void:
	if not into.has(key):
		into[key] = []
	(into[key] as Array).append(value)


func _same(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if not is_same(a[i], b[i]):
			return false
	return true


func _same_pairs(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if not _same(a[i], b[i]):
			return false
	return true


## How the last holder of a seat was found before there was a list to look in.
func _previous_by_walking(org_id: StringName) -> StringName:
	var best_tick := -1
	var best_id := &""
	for id in GameState.people:
		var p: NotableIndividual = GameState.people[id]
		for t in p.role_history:
			if t.org_id == org_id and t.end_tick > best_tick:
				best_tick = t.end_tick
				best_id = p.person_id
	return best_id


func _event_by_walking(event_id: StringName) -> HistoryEvent:
	for e in HistoryLog.buffer:
		if e.event_id == event_id:
			return e
	for e in HistoryLog.backbone:
		if e.event_id == event_id:
			return e
	return null


func _chronicle() -> String:
	var lines: Array[String] = []
	for e in HistoryLog.buffer:
		lines.append("%s|%d|%s" % [e.event_id, e.tick, e.description])
	return "\n".join(lines).sha256_text()
