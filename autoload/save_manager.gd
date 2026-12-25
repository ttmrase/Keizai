extends Node

## Persistence, split so load time does not grow with how long the world has run.
##
## snapshot.bin holds the current projection and loads in time proportional to
## how many entities exist, not how many ticks have elapsed. The chronicle lives
## beside it in compressed segment files. A full segment never changes again, so
## the next save copies it instead of writing it out anew: an autosave costs the
## snapshot and the last few hundred events, however old the world is.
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


## Called between seasons; saves once the world has gone far enough since the
## last time. False only if it was due and could not be done.
func autosave_if_due() -> bool:
	if current_slot == NO_SLOT or _seeking() \
			or absi(SimClock.current_tick - _last_saved_tick) < AUTOSAVE_TICKS:
		return true
	# Whether or not it works: a full disk is not helped by trying every frame.
	_last_saved_tick = SimClock.current_tick
	return autosave()


func _seeking() -> bool:
	return "seeking" in SimClock and bool(SimClock.get("seeking"))


# ------------------------------------------------------------------- saving

func save_game(slot: int) -> bool:
	if not _put_in_place(slot):
		# What waits there is newer than the slot; it is not to be written over.
		return false
	var fresh := slot_dir(slot) + ".tmp"
	_remove_tree(fresh)
	var history_dir := fresh.path_join("history")
	var err := DirAccess.make_dir_recursive_absolute(history_dir)
	if err != OK:
		push_error("SaveManager: cannot create %s (%d)" % [fresh, err])
		return false

	var written := _write_history_segments(history_dir, slot)
	# The manifest goes last: a directory that has one is a finished save.
	var done := not written.has("error") \
		and _write_snapshot(fresh.path_join("snapshot.bin"), {
			"schema_version": SCHEMA_VERSION,
			"tick": SimClock.current_tick,
			"game_state": GameState.to_dict(),
			"rng": RngService.to_dict(),
			"oracle": Oracle.to_dict(),
			"watching": Watchlist.to_dict(),
		}) \
		and _write_json(fresh.path_join("manifest.json"), _manifest(slot, written["segments"]))
	if not done:
		_remove_tree(fresh)
		return false

	if not _put_in_place(slot):
		return false

	_segments_on_disk[slot] = written["on_disk"]
	_unreadable.erase(slot)
	if slot == current_slot:
		_last_saved_tick = SimClock.current_tick
	EventBus.save_completed.emit(slot)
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
	_segments_on_disk.clear()
	return HistoryLog.compact(SimClock.current_tick)


func delete_save(slot: int) -> void:
	for copy: String in [slot_dir(slot), slot_dir(slot) + ".old", slot_dir(slot) + ".tmp"]:
		_remove_tree(copy)
	_unreadable.erase(slot)
	_broken.erase(slot)
	_segments_on_disk.erase(slot)


# ------------------------------------------------------------------ internals

## Writes the chronicle into a new save: {segments, on_disk}, or {error}.
func _write_history_segments(history_dir: String, slot: int) -> Dictionary:
	var known: Array = _segments_on_disk.get(slot, [])
	var old_dir := slot_dir(slot).path_join("history")
	var segments: Array = []
	var on_disk: Array = []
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
		var file_name := "history_%05d%s" % [index, SEGMENT_EXT]
		var path := history_dir.path_join(file_name)
		if reusable:
			reusable = _copy_segment(old_dir.path_join(String(kept["record"].get("file", ""))), path,
				int(kept["record"].get("bytes", -1)))
		if not reusable and not _write_events(path, chunk):
			return {"error": true}
		var record := {
			"file": file_name,
			"count": chunk.size(),
			"first_tick": chunk[0].tick,
			"last_tick": chunk[chunk.size() - 1].tick,
			"bytes": _size_of(path),
		}
		segments.append(record)
		on_disk.append({"record": record, "first": chunk[0], "last": chunk[chunk.size() - 1]})
		i += count
	return {"segments": segments, "on_disk": on_disk}


## Copies a segment already on disk, unless it is no longer the size it was
## written at.
func _copy_segment(from: String, to: String, bytes: int) -> bool:
	if not FileAccess.file_exists(from) or (bytes >= 0 and _size_of(from) != bytes):
		return false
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


func _write_events(path: String, events: Array) -> bool:
	var lines := PackedStringArray()
	for e: HistoryEvent in events:
		lines.append(JSON.stringify(e.to_dict()))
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
