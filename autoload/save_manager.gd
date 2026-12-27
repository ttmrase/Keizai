extends Node

## Persistence: the world as it stands, and beside it the chronicle of how it came
## to be.
##
## snapshot.bin holds the current projection — everybody who ever lived, not only
## the living, so it grows with the age of the world, and so does the time it takes
## to save and to load. The chronicle lives beside it in compressed segment files. A
## full segment never changes again, so the next save copies it instead of writing
## it out anew: of the chronicle, a save costs only the last few hundred events.
##
## A save has two halves. _capture() copies out of the running world everything the
## save will say; _write() puts that on disk and touches nothing of the world. A save
## somebody waits for (leaving, changing worlds) does one after the other. The one
## that falls due while the world is being watched does the second half on another
## thread, with the seasons going on meanwhile, and _put_in_place() is again done here.
## Copying the world out still takes longer than a frame has, and longer the older the
## world is, so that save waits for the clock to stand still (a pause, a card, a
## sheet), when nothing is seen to move, but not for long (AUTOSAVE_HOLD_TICKS).
## Only one is ever under way: whatever would read or change the shelf waits for it
## first (_finish_writing).
##
## Save data is hand-rolled dictionaries rather than ResourceSaver: native
## resource files embed script paths, so renaming a script would silently break
## existing saves, and loading one can execute code. The .tres files under
## res://data/ are a different matter — they are authored content shipped with
## the build.
##
## The chronicle and the manifest are JSON. The snapshot is the same kind of
## dictionary written as plain binary values (never objects), because JSON
## numbers do not come back bit for bit: a power score off in its last digit is
## enough to tip some close decision a century on, and a loaded world has to live
## the very history it would have lived. Saves from before that hold
## snapshot.json, and load.
##
## A phone may kill the app at any instant, so nothing is ever written over. A
## save is made whole in `slot_N.tmp` and then takes the slot's place, and the
## copy it replaces stays beside it as `slot_N.old`:
##
##   slot_N      the newest save
##   slot_N.old  the one before it, read if the newest cannot be
##   slot_N.tmp  one being written. Its manifest is written last, so one that has
##               a manifest is finished, and newer than the slot: the app was
##               killed before it could be put in place, and it is put there the
##               next time anybody looks.
##
## A full disk does not announce itself: compressed files only reach it when they
## are closed, and closing says nothing. So every file is read back as soon as it
## is written, and a save that does not read back never takes a slot's place.
##
## Slots 0 to 5 are the shelf: the player's worlds, each its own history.

const SAVE_ROOT := "user://saves"
const SCHEMA_VERSION := 1
const AUTOSAVE_SLOT := 0
const SHELF_SLOTS := 6
## The world being looked at has no place on the shelf (yet): it is not saved.
const NO_SLOT := -1
## How far a world runs before it is saved without being asked: fifty years.
const AUTOSAVE_TICKS := 200
## How much further it may run waiting for the clock to stand still: twenty-five years.
const AUTOSAVE_HOLD_TICKS := 100
## How long the clock must have stood before that counts: by then whatever stopped it
## (a button, a card, a sheet) has been drawn and has come to rest.
const STANDSTILL_MSEC := 500

## Godot's own compressed container (deflate), not a standard gzip file — it must
## be read back through FileAccess.open_compressed with the same mode.
const SEGMENT_EXT := ".jsonl.z"
## Written as it is, not compressed.
const PLAIN := -1

## What came of the last load_game().
enum LoadResult {
	OK,
	## The newest copy could not be read; the one before it was.
	PREVIOUS_COPY,
	## The world is whole but part of its chronicle is gone.
	CHRONICLE_DAMAGED,
	NOTHING_THERE,
	## Written by a later version of the game. Left exactly as it is.
	TOO_NEW,
	UNREADABLE,
}

## The place on the shelf the running world is saved to.
var current_slot := AUTOSAVE_SLOT
var last_load: LoadResult = LoadResult.OK

var _last_saved_tick := 0
## When autosave_if_due() last found the clock going.
var _moving_at := -STANDSTILL_MSEC
## Slots that turned out unreadable when they were opened, for the shelf to say.
var _unreadable := {}
## Slots whose newest copy turned out damaged while the one before it could be
## read: the next save replaces the damaged one and leaves the good one alone.
var _broken := {}
## What this session knows to be on disk, slot -> [{record, first, last}]: a full
## segment whose first and last events are these very objects need not be written
## again. Holding the objects themselves is what makes the check safe — event ids
## repeat from one world to another.
var _segments_on_disk := {}
## The save being written on another thread, if one is.
var _writing: Pending = null
var _writing_task := -1
## One of those failed and nobody has been told yet.
var _untold := false


## A save between its two halves. While it is being written on another thread nobody
## else touches it, and nothing in it is shared with the running world.
class Pending:
	var slot := NO_SLOT
	var tick := 0
	## Emptied once written: letting go of a whole world takes a while too.
	var snapshot := {}
	var manifest := {}
	## [{record, events, from}]: what each segment holds, or the file on disk that is
	## the same (or both, where the events may be read as they are).
	var segments: Array[Dictionary] = []
	## What _segments_on_disk will be once this is in place. Not for the writer: these
	## are the live events.
	var on_disk: Array = []
	var written := false
	## A segment that was to be copied could not be, and its events are not here.
	var lost_segment := false


func _notification(what: int) -> void:
	# The last moments there are to finish anything.
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST \
			or what == NOTIFICATION_EXIT_TREE:
		_finish_writing()


func slot_dir(slot: int) -> String:
	return "%s/slot_%d" % [SAVE_ROOT, slot]


func has_save(slot: int) -> bool:
	return not _copies(slot).is_empty()


## Saves the running world to its own place. Does nothing for a world that has no
## place, nor while the clock is running ahead to the next turning point.
func autosave() -> bool:
	if current_slot == NO_SLOT or _seeking():
		return false
	return save_game(current_slot)


## Called every frame, between seasons; saves once the world has gone far enough since
## the last time and stands still (or has not for too long), and puts the save in place
## some frames later, when it is written. False only if one could not be done.
func autosave_if_due() -> bool:
	if _writing != null and WorkerThreadPool.is_task_completed(_writing_task):
		_finish_writing()
	if _untold:
		_untold = false
		return false
	if SimClock.time_scale > 0.0 or _seeking():
		_moving_at = Time.get_ticks_msec()
	var gone := absi(SimClock.current_tick - _last_saved_tick)
	if current_slot == NO_SLOT or _seeking() or _writing != null or gone < AUTOSAVE_TICKS:
		return true
	if gone < AUTOSAVE_TICKS + AUTOSAVE_HOLD_TICKS \
			and Time.get_ticks_msec() - _moving_at < STANDSTILL_MSEC:
		return true
	# Whether or not it works: a full disk is not helped by trying every frame.
	_last_saved_tick = SimClock.current_tick
	if (_segments_on_disk.get(current_slot, []) as Array).is_empty() \
			and HistoryLog.buffer.size() > 2 * SimConfig.HISTORY_SEGMENT_EVENT_CAP:
		# The whole chronicle has to be written out, once. That is too much to hold in
		# memory twice over.
		return autosave()
	if not _put_in_place(current_slot):
		return false
	_writing = _capture(current_slot, true)
	_writing_task = WorkerThreadPool.add_task(_write.bind(_writing), false, "saving the world")
	return true


func _seeking() -> bool:
	return "seeking" in SimClock and bool(SimClock.get("seeking"))


# ------------------------------------------------------------------- saving

## Saves the running world, whole, before returning.
func save_game(slot: int) -> bool:
	_finish_writing()
	if not _put_in_place(slot):
		# What waits there is newer than the slot; it is not to be written over.
		return false
	var save := _capture(slot, false)
	_write(save)
	if not _settle(save):
		return false
	_untold = false
	return true


## Waits for the save on the other thread, if there is one, and puts it in place.
## Whether it worked is left for autosave_if_due() to say.
func _finish_writing() -> void:
	if _writing == null:
		return
	WorkerThreadPool.wait_for_task_completion(_writing_task)
	var save := _writing
	_writing = null
	_writing_task = -1
	if _settle(save):
		return
	_untold = true
	if save.lost_segment:
		# Not to be copied from again. This once, all of it is written out.
		_segments_on_disk.erase(save.slot)
		if save.slot == current_slot:
			save_game(save.slot)


## The first half: everything the save will say, as the world stands now. When
## `apart`, nothing in it is shared with the running world, which may go on.
func _capture(slot: int, apart: bool) -> Pending:
	var save := Pending.new()
	save.slot = slot
	save.tick = SimClock.current_tick
	_capture_history(save, apart)
	# Every to_dict() here gives out copies, all the way down: tests/specs/
	# test_autosave.gd empties the world behind a save's back to see that it does.
	save.snapshot = {
		"schema_version": SCHEMA_VERSION,
		"tick": SimClock.current_tick,
		"game_state": GameState.to_dict(),
		"rng": RngService.to_dict(),
		"oracle": Oracle.to_dict(),
		"watching": Watchlist.to_dict(),
	}
	save.manifest = _manifest(slot, save.segments.map(
		func(segment: Dictionary) -> Dictionary: return segment["record"]))
	return save


## The second half: the save made whole in `slot_N.tmp`. May run on another thread:
## it reads only what it was given and its own files, and keeps nothing here.
func _write(save: Pending) -> void:
	var fresh := slot_dir(save.slot) + ".tmp"
	_remove_tree(fresh)
	var history_dir := fresh.path_join("history")
	var err := DirAccess.make_dir_recursive_absolute(history_dir)
	if err != OK:
		push_error("SaveManager: cannot create %s (%d)" % [fresh, err])
		return
	# The manifest goes last: a directory that has one is a finished save.
	save.written = _write_history_segments(history_dir, save) \
		and _write_snapshot(fresh.path_join("snapshot.bin"), save.snapshot) \
		and _write_json(fresh.path_join("manifest.json"), save.manifest)
	save.snapshot = {}
	if not save.written:
		_remove_tree(fresh)


## Puts a written save in place. False if it was not written, or cannot be.
func _settle(save: Pending) -> bool:
	if not save.written or not _put_in_place(save.slot):
		return false
	_segments_on_disk[save.slot] = save.on_disk
	_unreadable.erase(save.slot)
	if save.slot == current_slot:
		_last_saved_tick = save.tick
	EventBus.save_completed.emit(save.slot)
	return true


## Moves a finished save into its slot, setting the one there aside as the
## previous copy. True if nothing is left waiting.
func _put_in_place(slot: int) -> bool:
	var dir := slot_dir(slot)
	var fresh := dir + ".tmp"
	if not _is_whole(fresh):
		return true
	if DirAccess.dir_exists_absolute(dir):
		if _is_whole(dir) and not _broken.has(slot):
			_remove_tree(dir + ".old")
			var err := DirAccess.rename_absolute(dir, dir + ".old")
			if err != OK:
				push_error("SaveManager: cannot set %s aside (%d)" % [dir, err])
				return false
		else:
			# Not worth keeping in place of a previous copy that can be read.
			_remove_tree(dir)
	var err := DirAccess.rename_absolute(fresh, dir)
	if err != OK:
		push_error("SaveManager: cannot put %s in place (%d)" % [fresh, err])
		return false
	_broken.erase(slot)
	return true


## Everything the shelf shows of a world, so it can be listed without opening it.
func _manifest(slot: int, segments: Array) -> Dictionary:
	var realm := HouseRank.dominant_realm()
	var form: PolityForm = PolityFormEvaluator.form_of(realm) if realm != null else null
	var world := GameState.world
	return {
		"schema_version": SCHEMA_VERSION,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"turn": _next_turn(slot),
		"world_seed": RngService.get_world_seed(),
		"tick": SimClock.current_tick,
		"year": SimClock.year(),
		"name": world.world_name,
		"title": WorldCode.unnamed_title_of(world),
		"size": world.start_size,
		"start": world.start_kind,
		"form": form.display_name if form != null else "",
		"houses": GameState.organizations_of_kind(Organization.OrgKind.HOUSE).size(),
		"population": int(world.global_population),
		"total_events_recorded": HistoryLog.total_recorded,
		"buffered_events": HistoryLog.buffer.size(),
		"backbone_events": HistoryLog.backbone.size(),
		"segments": segments,
	}


## Which world was played last is decided by counting, not by the clock: two
## saves can fall in one second, and a phone's clock can be set back.
func _next_turn(slot: int) -> int:
	var others := 0
	for other in SHELF_SLOTS:
		if other != slot:
			others = maxi(others, int(_newest_manifest(other).get("turn", 0)))
	var own := int(_newest_manifest(slot).get("turn", 0))
	return own if own > others else others + 1


# ------------------------------------------------------------------ loading

## Brings a saved world back. The running world is not touched until the saved
## one has been read whole, so a failure leaves everything as it was; last_load
## says what happened.
func load_game(slot: int) -> bool:
	last_load = LoadResult.NOTHING_THERE
	_finish_writing()
	_put_in_place(slot)
	var copies := _copies(slot)
	if copies.is_empty():
		push_warning("SaveManager: no save in slot %d" % slot)
		return false

	var found := {}
	for i in copies.size():
		found = _read_copy(copies[i], true)
		if found.get("too_new", false):
			# Falling back here would put an older world in place of a good one.
			last_load = LoadResult.TOO_NEW
			return false
		if not found.is_empty():
			last_load = LoadResult.OK if i == 0 else LoadResult.PREVIOUS_COPY
			break
	if found.is_empty():
		# No copy is whole. A world whose chronicle has holes in it is still a
		# world, and better than none.
		for copy in copies:
			found = _read_copy(copy, false)
			if not found.is_empty():
				last_load = LoadResult.CHRONICLE_DAMAGED
				break
	if found.is_empty():
		push_warning("SaveManager: nothing in slot %d can be read" % slot)
		last_load = LoadResult.UNREADABLE
		_unreadable[slot] = true
		return false

	_become(found)
	_unreadable.erase(slot)
	if last_load == LoadResult.OK:
		_segments_on_disk[slot] = found["on_disk"]
	else:
		_segments_on_disk.erase(slot)
		_broken[slot] = true
	EventBus.game_loaded.emit()
	return true


## Loads a world from the shelf and makes it the one the game keeps from now on,
## and the one the next launch goes back to.
func open_world(slot: int) -> bool:
	if not load_game(slot):
		return false
	keep_in(slot)
	var turn := _next_turn(slot)
	if int(_newest_manifest(slot).get("turn", 0)) != turn:
		_relabel(slot, "turn", turn)
	return true


## From now on the running world belongs to this place on the shelf (or, with
## NO_SLOT, to none).
func keep_in(slot: int) -> void:
	_finish_writing()
	current_slot = slot
	_last_saved_tick = SimClock.current_tick


func _become(found: Dictionary) -> void:
	var snapshot: Dictionary = found["snapshot"]
	var manifest: Dictionary = found["manifest"]
	SimClock.stop()
	GameState.reset()
	HistoryLog.reset()
	WorldMemory.forget()

	RngService.from_dict(snapshot.get("rng", {}))
	GameState.from_dict(snapshot.get("game_state", {}))
	# A world renamed on the shelf has its new name on the label only.
	if manifest.has("name"):
		GameState.world.world_name = String(manifest["name"])

	HistoryLog.buffer = found["events"]
	HistoryLog.backbone = found["backbone"]
	HistoryLog.total_recorded = int(manifest.get("total_events_recorded", HistoryLog.buffer.size()))
	# Saves written before families carried a 氏 are given one, from the record.
	HouseNaming.migrate_uji()

	SimClock.start(int(snapshot.get("tick", 0)))
	# The god's prophecies and might travel with the world they were spoken in.
	Oracle.from_dict(snapshot.get("oracle", {}))
	Watchlist.from_dict(snapshot.get("watching", {}))


## Reads one copy of a save without touching the running world. Returns {} if it
## cannot be used. When `strict`, a chronicle that is not all there counts as
## unusable; otherwise only the world itself has to be.
func _read_copy(dir: String, strict: bool) -> Dictionary:
	var manifest := _read_json(dir.path_join("manifest.json"))
	if manifest.is_empty() and strict:
		return {}
	var snapshot := _read_snapshot(dir)
	for d: Dictionary in [manifest, snapshot]:
		if int(d.get("schema_version", SCHEMA_VERSION)) > SCHEMA_VERSION:
			return {"too_new": true}
	if int(snapshot.get("schema_version", 0)) != SCHEMA_VERSION \
			or not snapshot.get("game_state") is Dictionary \
			or not snapshot.get("rng") is Dictionary:
		return {}

	var history_dir := dir.path_join("history")
	var segments: Array = manifest.get("segments", []) if not manifest.is_empty() \
		else _segment_files(history_dir)
	var events: Array[HistoryEvent] = []
	var on_disk: Array = []
	for record: Dictionary in segments:
		var part := _read_events(history_dir.path_join(String(record.get("file", ""))))
		if part.size() != int(record.get("count", part.size())):
			if strict:
				return {}
		elif not part.is_empty():
			on_disk.append({"record": record, "first": part[0], "last": part[part.size() - 1]})
		events.append_array(part)

	# Nothing lineage-critical ever leaves the chronicle, so the backbone is read
	# out of it. Older saves carry a second copy in a file, used if they disagree.
	var backbone: Array[HistoryEvent] = []
	for e in events:
		if e.is_lineage_critical:
			backbone.append(e)
	var expected := int(manifest.get("backbone_events", backbone.size()))
	if backbone.size() != expected:
		var kept := _read_events(history_dir.path_join("backbone" + SEGMENT_EXT))
		if kept.size() != expected and strict:
			return {}
		if kept.size() > backbone.size():
			backbone = kept
	return {"manifest": manifest, "snapshot": snapshot, "events": events,
		"backbone": backbone, "on_disk": on_disk}


## The directories a slot can be read from, newest first.
func _copies(slot: int) -> Array[String]:
	_finish_writing()
	var dir := slot_dir(slot)
	var out: Array[String] = []
	if _is_whole(dir + ".tmp"):
		out.append(dir + ".tmp")
	# Without a manifest it can still be a world: one whose label was damaged, or
	# one saved by an earlier version of the game that was killed half-way. It is
	# not an empty place.
	for copy: String in [dir, dir + ".old"]:
		if _is_whole(copy) or FileAccess.file_exists(copy.path_join("snapshot.bin")) \
				or FileAccess.file_exists(copy.path_join("snapshot.json")):
			out.append(copy)
	return out


## Whether a save was finished: its manifest is there and says something. An
## empty one is what a kill or a full disk leaves behind.
func _is_whole(dir: String) -> bool:
	return not _read_json(dir.path_join("manifest.json")).is_empty()


# ---------------------------------------------------------------- the shelf

## The player's worlds, the one played last first. Reads only the labels, so it
## is quick whatever is on the shelf. Each entry:
## {slot, state: "ok" | "unreadable" | "too_new", current, title, name, seed,
##  code, year, form, houses, population, size, start, saved_at, turn}
## where form is "" and houses and population are -1 for a world last saved
## before they were written down.
func shelf() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for slot in SHELF_SLOTS:
		if not has_save(slot):
			continue
		var m := _newest_manifest(slot)
		var state := "ok"
		if int(m.get("schema_version", SCHEMA_VERSION)) > SCHEMA_VERSION:
			state = "too_new"
		elif _unreadable.has(slot):
			state = "unreadable"
		var size := String(m.get("size", "medium"))
		var start := String(m.get("start", "normal"))
		var world_seed := int(m.get("world_seed", 0))
		var code := WorldCode.encode(world_seed, size, start)
		var title := String(m.get("name", ""))
		if title.is_empty():
			title = String(m.get("title", ""))
		out.append({
			"slot": slot,
			"state": state,
			"current": slot == current_slot,
			"title": title if not title.is_empty() else "名もなき世",
			"name": String(m.get("name", "")),
			"seed": world_seed,
			"code": code,
			"year": int(m.get("year", 0)),
			"form": String(m.get("form", "")),
			"houses": int(m.get("houses", -1)),
			"population": int(m.get("population", -1)),
			"size": size,
			"start": start,
			"saved_at": int(m.get("saved_at_unix", 0)),
			"turn": int(m.get("turn", 0)),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["turn"] != b["turn"]:
			return a["turn"] > b["turn"]
		if a["saved_at"] != b["saved_at"]:
			return a["saved_at"] > b["saved_at"]
		return a["slot"] < b["slot"])
	return out


## An empty place on the shelf, or NO_SLOT if every one holds a world — one that
## cannot be read counts as holding a world.
func free_slot() -> int:
	for slot in SHELF_SLOTS:
		if not has_save(slot):
			return slot
	return NO_SLOT


func _newest_manifest(slot: int) -> Dictionary:
	for copy in _copies(slot):
		var m := _read_json(copy.path_join("manifest.json"))
		if not m.is_empty():
			return m
	return {}


## Writes a new name on a world's label (and on the world, if it is the one
## running). An empty name goes back to what it was called by itself.
func rename_world(slot: int, new_name: String) -> bool:
	var clean := new_name.strip_edges().left(SimConfig.MAX_NAME_LENGTH)
	if not _relabel(slot, "name", clean):
		return false
	if slot == current_slot:
		GameState.world.world_name = clean
	return true


## Changes one thing on a saved world's label, leaving the world itself alone.
func _relabel(slot: int, key: String, value: Variant) -> bool:
	for copy in _copies(slot):
		var path := copy.path_join("manifest.json")
		var m := _read_json(path)
		if not m.is_empty():
			m[key] = value
			return _write_json(path, m)
	return false


## Folds old ordinary chronicle entries into epoch summaries. Lineage-critical
## events are excluded, so every parent/origin pointer still resolves after this.
func compact_history() -> int:
	_finish_writing()
	_segments_on_disk.clear()
	return HistoryLog.compact(SimClock.current_tick)


func delete_save(slot: int) -> void:
	_finish_writing()
	for copy: String in [slot_dir(slot), slot_dir(slot) + ".old", slot_dir(slot) + ".tmp"]:
		_remove_tree(copy)
	_unreadable.erase(slot)
	_broken.erase(slot)
	_segments_on_disk.erase(slot)


# ------------------------------------------------------------------ internals

## Cuts the chronicle into segments, and finds which are on disk already.
func _capture_history(save: Pending, apart: bool) -> void:
	var known: Array = _segments_on_disk.get(save.slot, [])
	var old_dir := slot_dir(save.slot).path_join("history")
	var index := 0
	var i := 0
	while i < HistoryLog.buffer.size():
		var kept: Dictionary = known[index] if index < known.size() else {}
		var count := SimConfig.HISTORY_SEGMENT_EVENT_CAP
		var reusable := false
		if not kept.is_empty():
			var length := int(kept["record"].get("count", 0))
			reusable = length >= SimConfig.HISTORY_SEGMENT_EVENT_CAP and i + length <= HistoryLog.buffer.size() \
				and HistoryLog.buffer[i] == kept["first"] \
				and HistoryLog.buffer[i + length - 1] == kept["last"]
			if reusable:
				count = length
		var chunk := HistoryLog.buffer.slice(i, i + count)
		index += 1
		var from := old_dir.path_join(String(kept["record"].get("file", ""))) if reusable else ""
		if reusable and not _is_as_written(from, int(kept["record"].get("bytes", -1))):
			from = ""
		var record := {
			"file": "history_%05d%s" % [index, SEGMENT_EXT],
			"count": chunk.size(),
			"first_tick": chunk[0].tick,
			"last_tick": chunk[chunk.size() - 1].tick,
		}
		var segment := {"record": record, "from": from}
		if not apart:
			segment["events"] = chunk
		elif from.is_empty():
			segment["events"] = chunk.map(_event_apart)
		save.segments.append(segment)
		save.on_disk.append({"record": record, "first": chunk[0], "last": chunk[chunk.size() - 1]})
		i += count


## An event as it will be written, holding nothing of the event itself: a line can
## still be taken back after it was recorded (see Doctrines), and its payload is the
## one the systems go on reading.
static func _event_apart(e: HistoryEvent) -> Dictionary:
	var d := e.to_dict()
	if d.has("payload"):
		d["payload"] = e.payload.duplicate(true)
	return d


## Writes the chronicle into a new save.
func _write_history_segments(history_dir: String, save: Pending) -> bool:
	for segment in save.segments:
		var record: Dictionary = segment["record"]
		var path := history_dir.path_join(String(record["file"]))
		var from: String = segment["from"]
		if from.is_empty() or not _copy_segment(from, path):
			if not segment.has("events"):
				save.lost_segment = true
				return false
			if not _write_events(path, segment["events"]):
				return false
		record["bytes"] = _size_of(path)
	return true


## Whether a segment on disk is still there and still the size it was written at.
func _is_as_written(path: String, bytes: int) -> bool:
	return FileAccess.file_exists(path) and (bytes < 0 or _size_of(path) == bytes)


func _copy_segment(from: String, to: String) -> bool:
	return DirAccess.copy_absolute(from, to) == OK and _size_of(to) == _size_of(from)


func _size_of(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	return f.get_length() if f != null else -1


## The segment files lying in a history directory, for a save whose manifest is
## gone.
func _segment_files(history_dir: String) -> Array:
	var names: Array[String] = []
	for file_name in DirAccess.get_files_at(history_dir):
		if file_name.begins_with("history_") and file_name.ends_with(SEGMENT_EXT):
			names.append(file_name)
	names.sort()
	return names.map(func(file_name: String) -> Dictionary: return {"file": file_name})


## Takes events, or what _event_apart() made of them.
func _write_events(path: String, events: Array) -> bool:
	var lines := PackedStringArray()
	for e: Variant in events:
		lines.append(JSON.stringify((e as HistoryEvent).to_dict() if e is HistoryEvent else e))
	lines.append("")
	return _store(path, "\n".join(lines).to_utf8_buffer(), FileAccess.COMPRESSION_GZIP)


func _read_events(path: String) -> Array[HistoryEvent]:
	var out: Array[HistoryEvent] = []
	if not FileAccess.file_exists(path):
		return out
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_GZIP)
	if f == null:
		push_warning("SaveManager: cannot read %s" % path)
		return out
	while not f.eof_reached():
		var line := f.get_line()
		if line.strip_edges().is_empty():
			continue
		var json := JSON.new()
		if json.parse(line) == OK and json.data is Dictionary:
			out.append(HistoryEvent.from_dict(json.data))
	f.close()
	return out


func _write_snapshot(path: String, data: Dictionary) -> bool:
	# Its length and then the value: what get_var() reads.
	var value := var_to_bytes(data)
	var bytes := PackedByteArray()
	bytes.resize(4)
	bytes.encode_u32(0, value.size())
	bytes.append_array(value)
	return _store(path, bytes, FileAccess.COMPRESSION_ZSTD)


func _read_snapshot(dir: String) -> Dictionary:
	var path := dir.path_join("snapshot.bin")
	if not FileAccess.file_exists(path):
		return _read_json(dir.path_join("snapshot.json"))
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	var data: Variant = f.get_var() if f.get_length() > 4 else null
	f.close()
	return data if data is Dictionary else {}


## Written under another name first, so what is at `path` is always whole: the
## old text or the new.
func _write_json(path: String, data: Dictionary) -> bool:
	return _store(path + ".new", JSON.stringify(data).to_utf8_buffer()) \
		and DirAccess.rename_absolute(path + ".new", path) == OK


## Writes a file and reads it back. False unless every byte is there.
func _store(path: String, bytes: PackedByteArray, compression: int = PLAIN) -> bool:
	_put_bytes(path, bytes, compression)
	var f := _open(path, FileAccess.READ, compression)
	var stored := f != null and f.get_length() == bytes.size() and f.get_buffer(bytes.size()) == bytes
	if not stored:
		push_warning("SaveManager: %s could not be written whole" % path)
	return stored


## Writing alone, taking nobody's word for how it went. Apart from _store() so a
## spec can stand a full disk in for it.
func _put_bytes(path: String, bytes: PackedByteArray, compression: int) -> void:
	var f := _open(path, FileAccess.WRITE, compression)
	if f != null:
		f.store_buffer(bytes)
		f.close()


func _open(path: String, mode: FileAccess.ModeFlags, compression: int) -> FileAccess:
	if compression == PLAIN:
		return FileAccess.open(path, mode)
	return FileAccess.open_compressed(path, mode, compression as FileAccess.CompressionMode)


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var json := JSON.new()
	var parsed := json.parse(f.get_as_text()) == OK
	f.close()
	return json.data if parsed and json.data is Dictionary else {}


func _remove_tree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for child in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(child))
	for file_name in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file_name))
	DirAccess.remove_absolute(path)
