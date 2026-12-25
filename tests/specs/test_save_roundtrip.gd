extends Spec

## Save, reload, and confirm the world came back exactly as it was — including
## the chronicle and the RNG position, so a loaded game continues its own history
## rather than starting a new one. And that a save survives what a phone does to
## it: being killed half-way, and finding its files damaged.

## A disk with only so many bytes left on it. Files come out short, or empty, and
## as on a phone nobody says so.
class FullDisk extends "res://autoload/save_manager.gd":
	var room := 0

	func _put_bytes(path: String, bytes: PackedByteArray, compression: int) -> void:
		super(path, bytes, compression)
		var written := FileAccess.get_file_as_bytes(path)
		if written.size() > room:
			var f := FileAccess.open(path, FileAccess.WRITE)
			f.store_buffer(written.slice(0, room))
			f.close()
		room = maxi(0, room - written.size())


const SLOT := 9
const MORE_TICKS := 400


func run() -> void:
	_check_round_trip()
	_check_history_continues()
	_check_old_saves()
	_check_killed_while_saving()
	_check_full_disk()
	_check_damaged_files()
	_check_segments_are_reused()
	SaveManager.delete_save(SLOT)
	finish()


func _check_round_trip() -> void:
	SimTestHarness.eventful_world(31337, 1500)

	var before_state := GameState.to_dict()
	var before_tick := SimClock.current_tick
	var before_events := HistoryLog.buffer.size()
	var before_backbone := HistoryLog.backbone.size()
	var before_orgs := GameState.organizations.size()
	var before_people := GameState.people.size()

	check(SaveManager.save_game(SLOT), "saving should succeed")
	check(SaveManager.has_save(SLOT), "the slot should report a save present")

	# Wipe the world completely, so a successful reload cannot be a leftover.
	WorldGenerator.generate(1)
	check(SaveManager.load_game(SLOT), "loading should succeed")
	check_eq(SaveManager.last_load, SaveManager.LoadResult.OK, "nothing should have been lost")

	check_eq(SimClock.current_tick, before_tick, "tick should be restored")
	check_eq(GameState.organizations.size(), before_orgs, "organization count should be restored")
	check_eq(GameState.people.size(), before_people, "person count should be restored")
	check_eq(HistoryLog.buffer.size(), before_events, "chronicle length should be restored")
	check_eq(HistoryLog.backbone.size(), before_backbone, "backbone length should be restored")

	var after_state := GameState.to_dict()
	_compare(before_state, after_state, "game_state")

	# Lineage must survive the round trip, not just the field values.
	for id in GameState.organizations:
		check(GenealogyValidator.traces_to_root(id),
			"%s should still trace to its root after loading" % id)


## The world as one line of text, down to the last bit of every number.
static func fingerprint() -> String:
	return "%s|%d" % [var_to_bytes([GameState.to_dict(), RngService.to_dict(), Oracle.to_dict()])
		.hex_encode().sha256_text(), HistoryLog.total_recorded]


## Every random stream, whole: what a straight run and a reloaded one must share.
func _check_history_continues() -> void:
	SimTestHarness.eventful_world(41, 900)
	check(SaveManager.save_game(SLOT), "saving before going on")
	var streams := RngService.to_dict()
	var at_save := fingerprint()
	SimTestHarness.advance(MORE_TICKS)
	var orgs := GameState.organizations.size()
	var people := GameState.people.size()
	var events := HistoryLog.total_recorded
	var straight := fingerprint()

	SimTestHarness.fresh_world(7)
	SimTestHarness.advance(60)
	check(SaveManager.load_game(SLOT), "loading to go on")
	check_eq(RngService.to_dict(), streams, "every random stream should be where it was")
	check_eq(fingerprint(), at_save, "the loaded world should be the saved one, bit for bit")
	SimTestHarness.advance(MORE_TICKS)
	check_eq(GameState.organizations.size(), orgs, "the same organizations after %d more ticks" % MORE_TICKS)
	check_eq(GameState.people.size(), people, "the same people after %d more ticks" % MORE_TICKS)
	check_eq(HistoryLog.total_recorded, events, "the same number of events after %d more ticks" % MORE_TICKS)
	check_eq(fingerprint(), straight, "a loaded world should live the very history it would have lived")


## A save from before: everything JSON, the random streams as plain numbers, a
## backbone file of its own, and none of the shelf's keys in the manifest.
func _check_old_saves() -> void:
	SimTestHarness.eventful_world(77, 400)
	var tick := SimClock.current_tick
	var orgs := GameState.organizations.size()
	var events := HistoryLog.buffer.size()
	var backbone := HistoryLog.backbone.size()
	SaveManager.delete_save(SLOT)
	var dir := SaveManager.slot_dir(SLOT)
	DirAccess.make_dir_recursive_absolute(dir.path_join("history"))
	var rng := RngService.to_dict()
	for stream_name: String in rng["streams"]:
		var stream: Dictionary = rng["streams"][stream_name]
		stream["seed"] = String(stream["seed"]).to_int()
		stream["state"] = String(stream["state"]).to_int()
	var state := GameState.to_dict()
	for key: String in ["start_size", "start_kind", "world_name"]:
		(state["world"] as Dictionary).erase(key)
	_write_text(dir.path_join("snapshot.json"), JSON.stringify({"schema_version": 1, "tick": tick,
		"game_state": state, "rng": rng, "oracle": Oracle.to_dict()}))
	SaveManager._write_events(dir.path_join("history/history_00001.jsonl.z"), HistoryLog.buffer)
	SaveManager._write_events(dir.path_join("history/backbone.jsonl.z"), HistoryLog.backbone)
	_write_text(dir.path_join("manifest.json"), JSON.stringify({"schema_version": 1,
		"saved_at_unix": 1700000000, "world_seed": 77, "tick": tick, "year": SimClock.year(),
		"total_events_recorded": HistoryLog.total_recorded, "buffered_events": events,
		"backbone_events": backbone,
		"segments": [{"file": "history_00001.jsonl.z", "count": events, "first_tick": 0, "last_tick": tick}]}))

	WorldGenerator.generate(1, {"size": "small", "start": "harsh"})
	check(SaveManager.load_game(SLOT), "a save from before should load")
	check_eq(SaveManager.last_load, SaveManager.LoadResult.OK, "and count as whole")
	check_eq(SimClock.current_tick, tick, "an old save's tick")
	check_eq(GameState.organizations.size(), orgs, "an old save's organizations")
	check_eq(HistoryLog.buffer.size(), events, "an old save's chronicle")
	check_eq(HistoryLog.backbone.size(), backbone, "an old save's backbone")
	check_eq(GameState.world.start_size, "medium", "an old world is of the middle size")
	check_eq(GameState.world.start_kind, "normal", "and began as worlds did")
	SimTestHarness.advance(40)
	check_eq(SimClock.current_tick, tick + 40, "an old save should carry on")
	# From its next save on, it continues exactly like any other.
	check(SaveManager.save_game(SLOT), "saving an old world anew")
	SimTestHarness.advance(80)
	var straight := fingerprint()
	check(SaveManager.load_game(SLOT), "loading it again")
	SimTestHarness.advance(80)
	check_eq(fingerprint(), straight, "an old world saved anew should continue exactly")


## Every state a kill can leave the directories in.
func _check_killed_while_saving() -> void:
	SaveManager.delete_save(SLOT)
	var dir := SaveManager.slot_dir(SLOT)
	SimTestHarness.fresh_world(5)
	SimTestHarness.advance(40)
	SaveManager.save_game(SLOT)
	SimTestHarness.advance(40)
	SaveManager.save_game(SLOT)
	check(DirAccess.dir_exists_absolute(dir + ".old"), "the save before the last should be kept")
	check(not DirAccess.dir_exists_absolute(dir + ".tmp"), "and nothing left half-made")

	# Killed while the new save was being written: it has no manifest yet.
	DirAccess.make_dir_recursive_absolute((dir + ".tmp").path_join("history"))
	_write_text((dir + ".tmp").path_join("snapshot.bin"), "half a wor")
	check_eq(_tick_after_loading(), 80, "a half-written save should be passed over")

	# Killed between the two renames: the slot is empty, the new save is whole.
	SaveManager._remove_tree(dir + ".tmp")
	DirAccess.rename_absolute(dir, dir + ".tmp")
	check(SaveManager.has_save(SLOT), "a finished save not yet in place is still a save")
	check_eq(_tick_after_loading(), 80, "and it should be the one that loads")
	check(DirAccess.dir_exists_absolute(dir), "and be put in its place")

	# Killed while the manifest itself was being written: there, and empty or cut
	# short. The save in the slot is still the newest finished one.
	for cut: String in ["", "{\"schema_version\": 1, \"ti"]:
		DirAccess.make_dir_recursive_absolute(dir + ".tmp")
		_write_text((dir + ".tmp").path_join("snapshot.bin"), "")
		_write_text((dir + ".tmp").path_join("manifest.json"), cut)
		check_eq(_tick_after_loading(), 80, "a save without a finished manifest should be passed over")
		check_eq(SaveManager.last_load, SaveManager.LoadResult.OK, "nothing having been lost")
		check(DirAccess.dir_exists_absolute(dir + ".old"), "nor the copy behind it given up")
	SaveManager._remove_tree(dir + ".tmp")

	# Killed when only the older copy was in place.
	SaveManager._remove_tree(dir)
	check(SaveManager.has_save(SLOT), "a previous copy alone is still a save")
	check_eq(_tick_after_loading(), 40, "and it should load")
	check_eq(SaveManager.last_load, SaveManager.LoadResult.OK, "as the newest there is")


## Saving again and again with ever less room: whatever is said to be saved can be
## read back, whatever cannot be written is owned up to, and what was there stays.
func _check_full_disk() -> void:
	SaveManager.delete_save(SLOT)
	SimTestHarness.eventful_world(21, 200)
	var disk := FullDisk.new()
	disk.current_slot = SaveManager.NO_SLOT
	disk.room = 1 << 30
	check(disk.save_game(SLOT), "saving with room to spare")
	SimTestHarness.advance(4)
	check(disk.save_game(SLOT), "and again")
	var needed := (1 << 30) - disk.room
	disk.room = 1 << 30
	SimTestHarness.advance(4)
	check(disk.save_game(SLOT), "once more, to see what one save takes")
	needed = (1 << 30) - disk.room
	var kept := SimClock.current_tick
	var dir := SaveManager.slot_dir(SLOT)
	var refused := 0
	# From nothing at all to a few bytes short of enough, which cuts each file in turn.
	for room: int in [0, 0, 100, needed / 4, needed / 2, needed - 400, needed - 40]:
		SimTestHarness.advance(1)
		disk.room = room
		if not disk.save_game(SLOT):
			refused += 1
		check(not SaveManager._read_copy(dir, true).is_empty(), "with %d bytes left the save should stay whole" % room)
		check(not SaveManager._read_copy(dir + ".old", true).is_empty(), "and the one before it")
		check(not DirAccess.dir_exists_absolute(dir + ".tmp"), "and give back the room it took")
	check_eq(refused, 7, "a save that could not be written should say so")
	disk.room = 0
	check(not disk.rename_world(SLOT, "名"), "nor can a label be rewritten")
	check_eq(_tick_after_loading(), kept, "the last save that worked should load")
	check_eq(SaveManager.last_load, SaveManager.LoadResult.OK, "whole")
	disk.free()


func _check_damaged_files() -> void:
	SaveManager.delete_save(SLOT)
	var dir := SaveManager.slot_dir(SLOT)
	SimTestHarness.fresh_world(6)
	SimTestHarness.advance(40)
	SaveManager.save_game(SLOT)
	SimTestHarness.advance(40)
	SaveManager.save_game(SLOT)

	_write_text(dir.path_join("snapshot.bin"), "")
	check_eq(_tick_after_loading(), 40, "a damaged save should fall back to the one before it")
	check_eq(SaveManager.last_load, SaveManager.LoadResult.PREVIOUS_COPY, "and say so")
	# Saving again must not throw away the only good copy to keep the bad one.
	SimTestHarness.advance(8)
	check(SaveManager.save_game(SLOT), "saving after a fallback")
	SaveManager._remove_tree(dir)
	check_eq(_tick_after_loading(), 40, "the good previous copy should have been kept")

	# A chronicle with a hole, and no other copy: still a world.
	SaveManager.delete_save(SLOT)
	SaveManager.save_game(SLOT)
	DirAccess.remove_absolute(dir.path_join("history/history_00001.jsonl.z"))
	check_eq(_tick_after_loading(), 40, "a world with part of its chronicle gone should open")
	check_eq(SaveManager.last_load, SaveManager.LoadResult.CHRONICLE_DAMAGED, "and say so")

	# Nothing readable at all: the running world is left alone, the files too.
	_write_text(dir.path_join("snapshot.bin"), "")
	SimTestHarness.fresh_world(8)
	SimTestHarness.advance(12)
	var running := fingerprint()
	check(not SaveManager.load_game(SLOT), "an unreadable save should not load")
	check_eq(SaveManager.last_load, SaveManager.LoadResult.UNREADABLE, "and say why")
	check_eq(fingerprint(), running, "a failed load should leave the running world as it was")
	check(SaveManager.has_save(SLOT), "and the unreadable save where it is")

	# From a later version of the game: refused, untouched, no older copy instead.
	SaveManager.delete_save(SLOT)
	SaveManager.save_game(SLOT)
	SaveManager.save_game(SLOT)
	var manifest := SaveManager._read_json(dir.path_join("manifest.json"))
	manifest["schema_version"] = SaveManager.SCHEMA_VERSION + 1
	_write_text(dir.path_join("manifest.json"), JSON.stringify(manifest))
	check(not SaveManager.load_game(SLOT), "a later version's save should be refused")
	check_eq(SaveManager.last_load, SaveManager.LoadResult.TOO_NEW, "for that reason")


## A full segment is copied, not written again — and never taken for another
## world's.
func _check_segments_are_reused() -> void:
	SaveManager.delete_save(SLOT)
	SimTestHarness.eventful_world(99, 700)
	SaveManager.save_game(SLOT)
	var first := SaveManager.slot_dir(SLOT).path_join("history/history_00001.jsonl.z")
	check_gt(float(HistoryLog.buffer.size()), float(SimConfig.HISTORY_SEGMENT_EVENT_CAP),
		"the world should have more than one segment of history")
	var was: Array = SaveManager._segments_on_disk[SLOT]
	check_eq(int(was[0]["record"]["count"]), SimConfig.HISTORY_SEGMENT_EVENT_CAP, "the first is full")
	SimTestHarness.advance(60)
	var written := FileAccess.get_file_as_bytes(first)
	SaveManager.save_game(SLOT)
	check(FileAccess.get_file_as_bytes(first) == written, "a full segment should be kept as it was")
	var events := HistoryLog.buffer.map(func(e: HistoryEvent) -> String: return e.description)
	check(SaveManager.load_game(SLOT), "loading reused segments")
	check_eq(HistoryLog.buffer.map(func(e: HistoryEvent) -> String: return e.description), events,
		"the chronicle should read the same, line for line")
	# Another world into the same slot: same event ids, different history.
	SimTestHarness.eventful_world(100, 700)
	events = HistoryLog.buffer.map(func(e: HistoryEvent) -> String: return e.description)
	SaveManager.save_game(SLOT)
	check(SaveManager.load_game(SLOT), "loading the other world")
	check_eq(HistoryLog.buffer.map(func(e: HistoryEvent) -> String: return e.description), events,
		"another world in the slot should have its own chronicle")


func _tick_after_loading() -> int:
	SimTestHarness.fresh_world(3)
	return SimClock.current_tick if SaveManager.load_game(SLOT) else -1


static func _write_text(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _compare(a: Dictionary, b: Dictionary, path: String) -> void:
	for key in a:
		var full := "%s.%s" % [path, key]
		if not b.has(key):
			check(false, "%s missing after reload" % full)
			continue
		var av = a[key]
		var bv = b[key]
		if av is Dictionary:
			_compare(av, bv, full)
		elif av is Array:
			check_eq(bv.size(), av.size(), "%s length should survive the round trip" % full)
		else:
			check_eq(bv, av, "%s should survive the round trip" % full)
