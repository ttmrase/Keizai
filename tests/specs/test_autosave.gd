extends Spec

## The save that falls due while the world is being watched is written on another
## thread, with the seasons going on. It has to say what one written on the spot
## would have said, read nothing the world can still change, keep out of the way of
## every other use of the shelf, and leave the save before it alone until it is whole.

## A disk that notes who writes to it and what a kill at that moment would leave.
class WatchedDisk extends "res://autoload/save_manager.gd":
	var writers := {}
	var ticks_in_place := {}
	var full := false

	func _put_bytes(path: String, bytes: PackedByteArray, compression: int) -> void:
		super(path, bytes if not full else bytes.slice(0, bytes.size() / 2), compression)
		writers[OS.get_thread_caller_id()] = true
		if path.contains(".tmp/"):
			ticks_in_place[int(_read_json(slot_dir(SLOT).path_join("manifest.json")).get("tick", -1))] = true


const SLOT := 8
const ALONGSIDE := 9
const DUE := 200


func run() -> void:
	_check_the_same_save()
	_check_nothing_is_shared()
	_check_what_is_there_meanwhile()
	_check_it_waits_for_a_standstill()
	_check_others_wait()
	_check_failure()
	_check_a_lost_segment()
	for slot: int in [SLOT, ALONGSIDE]:
		SaveManager.delete_save(slot)
	SaveManager.keep_in(SaveManager.AUTOSAVE_SLOT)
	finish()


## Two places with the same past: one saved on the spot, the other written while the
## world runs on. File for file, byte for byte.
func _check_the_same_save() -> void:
	_two_places(4242, 1200)
	for round in 2:
		SimTestHarness.advance(DUE)
		var tick := SimClock.current_tick
		check(SaveManager.save_game(ALONGSIDE), "saving on the spot")
		check(SaveManager.autosave_if_due(), "a save falls due")
		check(SaveManager._writing != null, "and is written apart")
		SimTestHarness.advance(120)
		SaveManager._finish_writing()
		check_eq(_tick_on_disk(), tick, "it is of the season it was asked for in")
		var here := SaveManager.slot_dir(SLOT)
		var there := SaveManager.slot_dir(ALONGSIDE)
		var files := DirAccess.get_files_at(there.path_join("history"))
		check_gt(float(files.size()), 1.0, "with more than one segment of history")
		check_eq(DirAccess.get_files_at(here.path_join("history")), files, "the same segments")
		for file_name: String in Array(files).map(
				func(name: String) -> String: return "history/" + name) + ["snapshot.bin"]:
			check(FileAccess.get_file_as_bytes(here.path_join(file_name)) \
				== FileAccess.get_file_as_bytes(there.path_join(file_name)), "%s, to the byte" % file_name)
		check_eq(_label(here), _label(there), "and the same label")
	# And the world it was taken from went on from where it was, none the wiser.
	var tick := SimClock.current_tick
	var straight := _fingerprint()
	check(SaveManager.load_game(SLOT), "it loads")
	check_eq(SaveManager.last_load, SaveManager.LoadResult.OK, "whole")
	SimTestHarness.advance(tick - SimClock.current_tick)
	check_eq(_fingerprint(), straight, "and lives the history the running world lived meanwhile")


## Two saves differ in when they were made and which came last; nothing else.
func _label(dir: String) -> Dictionary:
	var m := SaveManager._read_json(dir.path_join("manifest.json"))
	m.erase("saved_at_unix")
	m.erase("turn")
	return m


## Every list and table in the running world is emptied, down to the last; what was
## taken out of it for a save must not notice.
func _check_nothing_is_shared() -> void:
	SimTestHarness.eventful_world(31337, 1500)
	Watchlist.watch(GameState.living_people()[0].person_id)
	var event: HistoryEvent = HistoryLog.buffer[HistoryLog.buffer.size() - 1]
	for e in HistoryLog.buffer:
		if not e.payload.is_empty():
			event = e
	var shared := event.to_dict()
	var save := SaveManager._capture(ALONGSIDE, true)
	var before := _everything_in(save)
	var seen := {}
	for root: Node in [GameState, RngService, Oracle, Watchlist, HistoryLog]:
		_empty_object(root, seen)
	check_gt(float(seen.size()), 2000.0, "the whole world was gone through")
	check((shared["payload"] as Dictionary).is_empty(), "what is shared would have shown")
	check(GameState.people.is_empty() and HistoryLog.buffer.is_empty(), "nothing is left of the world")
	check(_everything_in(save) == before, "nothing a save holds belongs to the world")
	save = null
	GameState.reset()
	HistoryLog.reset()
	SimTestHarness.fresh_world(5)


func _everything_in(save: Object) -> PackedByteArray:
	return var_to_bytes([save.snapshot, save.manifest, save.segments])


func _empty_object(object: Object, seen: Dictionary) -> void:
	if seen.has(object.get_instance_id()):
		return
	seen[object.get_instance_id()] = true
	for property in object.get_property_list():
		if int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			_empty(object.get(String(property["name"])), seen)


func _empty(value: Variant, seen: Dictionary) -> void:
	if value is Dictionary:
		for key: Variant in (value as Dictionary).keys():
			_empty(value[key], seen)
		if not (value as Dictionary).is_read_only():
			(value as Dictionary).clear()
	elif value is Array:
		for item: Variant in (value as Array).duplicate():
			_empty(item, seen)
		if not (value as Array).is_read_only():
			(value as Array).clear()
	elif value is RefCounted and is_instance_valid(value) and value.get_script() != null:
		_empty_object(value, seen)


## All through the writing, the place holds the save before: that is what a kill
## would leave.
func _check_what_is_there_meanwhile() -> void:
	var disk := _watched_disk(77, 400)
	var was := SimClock.current_tick
	SimTestHarness.advance(DUE)
	disk.writers.clear()
	disk.ticks_in_place.clear()
	check(disk.autosave_if_due(), "a save falls due")
	disk._finish_writing()
	check_eq(disk.writers.size(), 1, "one thread writes it")
	check(not disk.writers.has(OS.get_thread_caller_id()), "and not the one that draws")
	check_eq(disk.ticks_in_place.keys(), [was], "the save before is in place until it is done")
	check_eq(_tick_on_disk(), was + DUE, "and then the new one")
	check_eq(int(disk._read_json((disk.slot_dir(SLOT) + ".old").path_join("manifest.json"))["tick"]), was,
		"with the one before kept beside it")
	disk.free()


## Taking the world down is felt, so it is done while nothing moves, if that comes soon
## enough.
func _check_it_waits_for_a_standstill() -> void:
	SaveManager.delete_save(SLOT)
	SaveManager.keep_in(SLOT)
	SimTestHarness.fresh_world(500)
	check(SaveManager.save_game(SLOT), "a world of its own")
	SimClock.set_time_scale(4.0)
	SimTestHarness.advance(DUE)
	check(_asked_and_not_begun(), "a save falls due while the clock runs, and waits")
	SimTestHarness.advance(7)
	SimClock.set_time_scale(0.0)
	check(_asked_and_not_begun(), "what stopped the clock is drawn first")
	OS.delay_msec(SaveManager.STANDSTILL_MSEC + 20)
	check(SaveManager.autosave_if_due() and SaveManager._writing != null, "then it is saved")
	SaveManager._finish_writing()
	check_eq(_tick_on_disk(), DUE + 7, "as it stands")

	# A clock that never stops, and one that only blinks.
	SimClock.set_time_scale(4.0)
	SimTestHarness.advance(DUE)
	check(_asked_and_not_begun(), "the next waits too")
	SimClock.set_time_scale(0.0)
	check(_asked_and_not_begun(), "a moment's pause")
	SimClock.set_time_scale(4.0)
	OS.delay_msec(SaveManager.STANDSTILL_MSEC + 20)
	SimTestHarness.advance(SaveManager.AUTOSAVE_HOLD_TICKS - 1)
	check(_asked_and_not_begun(), "is not a standstill")
	SimTestHarness.advance(1)
	check(SaveManager.autosave_if_due() and SaveManager._writing != null, "but it waits no longer than this")
	SaveManager._finish_writing()
	check_eq(_tick_on_disk(), 2 * DUE + 7 + SaveManager.AUTOSAVE_HOLD_TICKS, "and saves the world as it is by then")

	# Put away while one is being held back: that save does not wait.
	SimTestHarness.advance(DUE)
	check(_asked_and_not_begun(), "held back again")
	SimClock.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check_eq(_tick_on_disk(), SimClock.current_tick, "leaving saves at once")

	# Running ahead is no standstill either, though the ordinary clock is stopped.
	SimClock.begin_seek(&"anything", 2 * DUE)
	SimTestHarness.advance(DUE)
	check(_asked_and_not_begun(), "nor while running ahead")
	SimClock.end_seek("found")
	check(_asked_and_not_begun(), "nor in the frame its card appears in")
	OS.delay_msec(SaveManager.STANDSTILL_MSEC + 20)
	check(SaveManager.autosave_if_due() and SaveManager._writing != null, "but soon after")
	SaveManager._finish_writing()


func _asked_and_not_begun() -> bool:
	return SaveManager.autosave_if_due() and SaveManager._writing == null


## Whoever comes to the shelf while a save is on its way finds it there.
func _check_others_wait() -> void:
	# Frames go by, and it is put in place without anybody asking.
	_due(501)
	var tick := SimClock.current_tick
	var frames := 0
	while SaveManager._writing != null and frames < 2000:
		OS.delay_msec(5)
		check(SaveManager.autosave_if_due(), "nothing is wrong while it is written")
		frames += 1
	check_eq(_tick_on_disk(), tick, "a frame that finds it written puts it in place")
	check(not DirAccess.dir_exists_absolute(SaveManager.slot_dir(SLOT) + ".tmp"), "leaving nothing over")

	# Another save asked for on top of it.
	_due(502)
	tick = SimClock.current_tick
	SimTestHarness.advance(3)
	check(SaveManager.autosave(), "a save asked for meanwhile")
	check_eq(_tick_on_disk(), tick + 3, "is the one in place")
	check_eq(int(SaveManager._read_json((SaveManager.slot_dir(SLOT) + ".old")
		.path_join("manifest.json"))["tick"]), tick, "with the other behind it")

	# The app put away.
	_due(503)
	tick = SimClock.current_tick
	SimTestHarness.advance(5)
	SaveManager.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check(SaveManager._writing == null, "nothing is left under way when the app is put away")
	check_eq(_tick_on_disk(), tick, "it was finished")
	SimClock.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	check_eq(_tick_on_disk(), tick + 5, "and the world saved as it stands after it")

	# Another world in its place.
	_due(504)
	tick = SimClock.current_tick
	SaveManager.keep_in(SaveManager.NO_SLOT)
	SimTestHarness.fresh_world(3)
	check_eq(_tick_on_disk(), tick, "the world that was left is on the shelf")
	check(SaveManager.load_game(SLOT), "and can be gone back to")
	check_eq(GameState.world.seed, 504, "being the one it was")

	# Its name changed, its place given up.
	_due(505)
	check(SaveManager.rename_world(SLOT, "書きかけ"), "renaming it meanwhile")
	check_eq(SaveManager._newest_manifest(SLOT)["name"], "書きかけ", "is not undone by the save")
	SimTestHarness.advance(DUE)
	check(SaveManager.autosave_if_due() and SaveManager._writing != null, "the next is under way")
	SaveManager.delete_save(SLOT)
	check(not SaveManager.has_save(SLOT), "a place given up stays given up")
	SaveManager.keep_in(SaveManager.NO_SLOT)


## A full disk is owned up to once, by whichever frame finds out.
func _check_failure() -> void:
	var disk := _watched_disk(78, 400)
	var was := SimClock.current_tick
	SimTestHarness.advance(DUE)
	disk.full = true
	check(disk.autosave_if_due(), "nothing is known yet")
	check(disk.has_save(SLOT), "the shelf waits for it")
	check(not disk.autosave_if_due(), "that it failed is told all the same")
	check(disk.autosave_if_due(), "once")
	check_eq(_tick_on_disk(), was, "the save before it is untouched")
	check(not DirAccess.dir_exists_absolute(disk.slot_dir(SLOT) + ".tmp"), "and the room given back")
	disk.full = false
	SimTestHarness.advance(DUE)
	disk.autosave_if_due()
	disk._finish_writing()
	check_eq(_tick_on_disk(), was + 2 * DUE, "with room again, the next one works")
	disk.free()


## A full segment that vanishes between the two halves cannot be written from the
## other thread; the whole is then written on the spot.
func _check_a_lost_segment() -> void:
	SimTestHarness.eventful_world(99, 700)
	SaveManager.delete_save(SLOT)
	SaveManager.keep_in(SLOT)
	check(SaveManager.save_game(SLOT), "saving")
	var events := HistoryLog.buffer.size()
	check_gt(float(events), float(SimConfig.HISTORY_SEGMENT_EVENT_CAP), "more than a segment")
	var save := SaveManager._capture(SLOT, true)
	check(not save.segments[0].has("events"), "a full segment is not taken out again")
	DirAccess.remove_absolute(save.segments[0]["from"])
	SaveManager._writing = save
	SaveManager._writing_task = WorkerThreadPool.add_task(SaveManager._write.bind(save))
	SaveManager._finish_writing()
	check(save.lost_segment, "the loss is noticed")
	check(SaveManager.autosave_if_due(), "and made good, so there is nothing to tell")
	SimTestHarness.fresh_world(3)
	check(SaveManager.load_game(SLOT), "it loads")
	check_eq(SaveManager.last_load, SaveManager.LoadResult.OK, "from the newest copy")
	check_eq(HistoryLog.buffer.size(), events, "with all of its chronicle")


func _two_places(world_seed: int, ticks: int) -> void:
	for slot: int in [SLOT, ALONGSIDE]:
		SaveManager.delete_save(slot)
	SimTestHarness.eventful_world(world_seed, ticks)
	check(SaveManager.save_game(SLOT) and SaveManager.save_game(ALONGSIDE), "both places saved")
	SaveManager.keep_in(SLOT)


## A world whose save has just fallen due and is being written.
func _due(world_seed: int) -> void:
	SaveManager.delete_save(SLOT)
	SaveManager.keep_in(SLOT)
	SimTestHarness.fresh_world(world_seed)
	check(SaveManager.save_game(SLOT), "a world of its own")
	SimTestHarness.advance(DUE)
	check(SaveManager.autosave_if_due(), "a save falls due")
	check(SaveManager._writing != null, "and is on its way")


func _watched_disk(world_seed: int, ticks: int) -> WatchedDisk:
	SaveManager.delete_save(SLOT)
	SaveManager.keep_in(SaveManager.NO_SLOT)
	SimTestHarness.eventful_world(world_seed, ticks)
	var disk := WatchedDisk.new()
	disk.keep_in(SLOT)
	check(disk.save_game(SLOT), "saving to begin with")
	return disk


func _tick_on_disk() -> int:
	return int(SaveManager._read_json(SaveManager.slot_dir(SLOT).path_join("manifest.json")).get("tick", -1))


func _fingerprint() -> String:
	return "%s|%d" % [var_to_bytes([GameState.to_dict(), RngService.to_dict(), Oracle.to_dict()])
		.hex_encode().sha256_text(), HistoryLog.total_recorded]
