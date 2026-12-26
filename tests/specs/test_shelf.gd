extends Spec

## Several worlds, each its own. Playing one must leave no trace in another, in
## the files or in what the rules and screens keep in memory; and no world is
## ever lost without the player saying so.

## Static variables that hold nothing of a world, or that `forget()` clears by
## another name. Everything else static has to be named in WorldMemory.
const NOT_OF_A_WORLD := {
	"ContentRegistry": "authored content, the same in every world",
	"PowerHistory": "cleared by its own clear()",
	"UiSettings": "the reader's settings",
	"SafeArea": "the phone's shape",
	"Crest._cut": "shapes of devices, not whose they are",
	"Grudges._version": "only ever counts up, so it tells two readings apart",
	"Organization.endings": "only ever counts up, so a list of the living knows when it is old",
	"Lineaments._gene_hash": "hashes of the gene names, the same in every world",
	"WorldBook.SECTIONS": "what a book is made of, whichever world it is about",
	"Portrait.built": "a count of drawings made, kept for measuring",
	"Portrait.spoiled": "a count of shapes that would not draw, kept for measuring",
}

const A := 0
const B := 1

var _main: Control


func run() -> void:
	_check_every_cache_is_known()
	_clear()
	_check_worlds_do_not_leak()
	_check_same_seed_apart()
	_check_listing()
	_check_autosave()
	_clear()


func run_in_tree(host: Node) -> void:
	await _check_the_player_is_asked(host)
	_clear()
	SaveManager.keep_in(SaveManager.AUTOSAVE_SLOT)
	finish()


func _clear() -> void:
	for slot in SaveManager.SHELF_SLOTS:
		SaveManager.delete_save(slot)
	SaveManager.keep_in(SaveManager.NO_SLOT)


func _fingerprint() -> String:
	return "%s|%d" % [var_to_bytes([GameState.to_dict(), RngService.to_dict(), Oracle.to_dict()])
		.hex_encode().sha256_text(), HistoryLog.total_recorded]


func _book() -> Array:
	return EraBook.chapters().map(func(c: Dictionary) -> Array: return [c["title"], c["lines"]])


## Fills every cache there is, as the screens would.
func _look_around() -> void:
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		HouseRank.grounds_of(house)
		Heraldry.of_org(house)
	EraBook.chapters()
	Grudges.live()
	Portents.current(SimClock.current_tick)
	PowerHistory.sample(SimClock.current_tick)


## A cache nobody told WorldMemory about would carry one world into the next, and
## playing two in turn may not happen to show it. So none may go unmentioned.
func _check_every_cache_is_known() -> void:
	var known := FileAccess.get_file_as_string("res://systems/world_memory.gd")
	var name_of := RegEx.create_from_string("(?m)^class_name (\\w+)")
	var variable := RegEx.create_from_string("(?m)^static var (\\w+)")
	var seen := 0
	for path in _scripts(["res://systems", "res://game", "res://ui", "res://autoload", "res://data_model"]):
		var source := FileAccess.get_file_as_string(path)
		var owner := name_of.search(source)
		for found in variable.search_all(source):
			var who := owner.get_string(1) if owner != null else path
			var full := "%s.%s" % [who, found.get_string(1)]
			seen += 1
			check(known.contains(full + " =") or NOT_OF_A_WORLD.has(who) or NOT_OF_A_WORLD.has(full),
				"%s outlives a world: clear it in WorldMemory.forget(), or say here why not" % full)
	check_gt(float(seen), 20.0, "the scripts should have been read")


func _scripts(dirs: Array) -> Array[String]:
	var out: Array[String] = []
	for dir: String in dirs:
		for file_name in DirAccess.get_files_at(dir):
			if file_name.ends_with(".gd"):
				out.append(dir.path_join(file_name))
		out.append_array(_scripts(Array(DirAccess.get_directories_at(dir)).map(
			func(child: String) -> String: return dir.path_join(child))))
	return out


## A, then B, then A again: A must go on exactly as if B had never been.
func _check_worlds_do_not_leak() -> void:
	SimTestHarness.eventful_world(501, 800)
	SaveManager.save_game(A)
	SimTestHarness.advance(300)
	var a_alone := _fingerprint()

	SimTestHarness.eventful_world(502, 800)
	SaveManager.save_game(B)
	SimTestHarness.advance(300)
	var b_alone := _fingerprint()

	check(SaveManager.load_game(A), "opening A")
	SimTestHarness.advance(150)
	_look_around()
	SaveManager.save_game(A)
	check(SaveManager.load_game(B), "opening B")
	_look_around()
	SimTestHarness.advance(300)
	check_eq(_fingerprint(), b_alone, "B should go on as B alone")
	_look_around()
	check(SaveManager.load_game(A), "back to A")
	_look_around()
	SimTestHarness.advance(150)
	check_eq(_fingerprint(), a_alone, "A should go on as A alone")


## The hardest pair to tell apart: one seed, one tick, two histories.
func _check_same_seed_apart() -> void:
	SimTestHarness.fresh_world(77)
	SimTestHarness.advance(480)
	_look_around()
	SaveManager.save_game(A)
	SimTestHarness.advance(240)
	var quiet := _fingerprint()
	# Written afresh: a chapter depends a little on when it was first read.
	EraBook._cache.clear()
	var quiet_book := _book()
	SimTestHarness.eventful_world(77, 480)
	_look_around()
	SaveManager.save_game(B)
	SimTestHarness.advance(240)
	var eventful := _fingerprint()
	EraBook._cache.clear()
	var eventful_book := _book()
	check(quiet != eventful, "the two should have lived differently")
	check(quiet_book != eventful_book, "and read differently")

	SaveManager.load_game(A)
	SimTestHarness.advance(240)
	check_eq(_fingerprint(), quiet, "the quiet one goes on quietly after the other")
	check_eq(_book(), quiet_book, "with its own chapters")
	SaveManager.load_game(B)
	for id in GameState.organizations:
		check(PowerHistory.series(id).is_empty(), "nobody's standing is remembered from the other world")
		break
	SimTestHarness.advance(240)
	check_eq(_fingerprint(), eventful, "and the eventful one eventfully")
	check_eq(_book(), eventful_book, "with its own")


func _check_listing() -> void:
	_clear()
	check(SaveManager.shelf().is_empty(), "an empty shelf")
	check_eq(SaveManager.free_slot(), 0, "every place is free")
	for i in 3:
		WorldGenerator.generate(600 + i, {"size": ["small", "medium", "large"][i], "start": "calm",
			"name": "第%d" % i})
		SimClock.start(0)
		SimTestHarness.advance(8 * (i + 1))
		SaveManager.save_game(i)
	# Three saves inside one second are still in order.
	check_eq(_slots(), [2, 1, 0], "the world saved last comes first")
	SaveManager.load_game(0)
	SaveManager.save_game(0)
	check_eq(_slots(), [0, 2, 1], "and moves up when it is played again")
	var entry: Dictionary = SaveManager.shelf()[0]
	check_eq(entry["title"], "第0", "a row's name")
	check_eq(entry["code"], WorldCode.of_world(), "its code")
	check_eq(entry["year"], 2, "its year")
	check_eq(entry["houses"], GameState.organizations_of_kind(Organization.OrgKind.HOUSE).size(), "its houses")
	check_eq(entry["population"], int(GameState.world.global_population), "its people")
	check(not String(entry["form"]).is_empty(), "its form of government")
	check_eq(entry["state"], "ok", "and that it can be read")

	check(SaveManager.rename_world(1, "  改めた名 "), "a world on the shelf can be renamed")
	check_eq(_slots(), [0, 2, 1], "which does not count as playing it")
	SaveManager.load_game(1)
	check_eq(GameState.world.world_name, "改めた名", "and it wakes with the new name")
	var town: String = GameState.world.settlements[&"stl_01"].display_name
	SaveManager.rename_world(1, "")
	check_eq(_entry(1)["title"], town + "の世", "a world without a name is called after its first town")
	SaveManager.rename_world(1, "春の国")
	SaveManager.load_game(0)
	SaveManager.rename_world(1, "")
	check_eq(_entry(1)["title"], town + "の世", "whether or not it is the one running")
	check(SaveManager.open_world(1), "opening a world from the shelf")
	check_eq(_slots(), [1, 0, 2], "makes it the one played last, before it is ever saved again")
	check(SaveManager.open_world(0), "going back")
	check_eq(_slots(), [0, 1, 2], "as often as it is done")

	# A manifest from before the shelf: listed by what it has.
	var path := SaveManager.slot_dir(2).path_join("manifest.json")
	var m := SaveManager._read_json(path)
	for key: String in ["turn", "name", "title", "size", "start", "form", "houses", "population"]:
		m.erase(key)
	SaveManager._write_json(path, m)
	var old := _entry(2)
	check_eq(old["houses"], -1, "an old save does not claim to know its houses")
	check_eq(old["size"], "medium", "and is of the middle size")
	check(not String(old["title"]).is_empty(), "and still has something to be called")

	SaveManager.delete_save(1)
	check_eq(SaveManager.free_slot(), 1, "deleting a world frees its place")
	check(not DirAccess.dir_exists_absolute(SaveManager.slot_dir(1) + ".old"), "all of it")
	SaveManager.shelf().map(func(e: Dictionary): WorldShelf.describe(e).free())
	var noon := 1766664000
	check_eq(WorldShelf.last_seen(noon - 86400, noon), "昨日", "yesterday")
	check(WorldShelf.last_seen(noon, noon).begins_with("今日"), "today")
	check_eq(WorldShelf.grouped(1234567), "1,234,567", "a large number")
	check_eq(WorldShelf.grouped(999), "999", "a small one")


func _slots() -> Array:
	return SaveManager.shelf().map(func(e: Dictionary) -> int: return e["slot"])


func _entry(slot: int) -> Dictionary:
	for e in SaveManager.shelf():
		if e["slot"] == slot:
			return e
	return {}


func _check_autosave() -> void:
	_clear()
	SimTestHarness.fresh_world(9)
	check(not SaveManager.autosave(), "a world with no place is not saved")
	check(SaveManager.shelf().is_empty(), "nor put anywhere")
	SaveManager.keep_in(3)
	SimTestHarness.advance(SaveManager.AUTOSAVE_TICKS - 1)
	check(SaveManager.autosave_if_due(), "nothing wrong before it is due")
	check(not SaveManager.has_save(3), "and nothing saved")
	SimTestHarness.advance(1)
	check(SaveManager.autosave_if_due(), "after fifty years it is saved")
	check_eq(int(_entry(3).get("year", -1)), 50, "to its own place")
	SimTestHarness.advance(8)
	SaveManager.autosave_if_due()
	check_eq(int(_entry(3).get("year", -1)), 50, "and then not until the next fifty")


# ------------------------------------------------------------- through the game

func _check_the_player_is_asked(host: Node) -> void:
	_clear()
	# A first launch: nothing to continue, and nothing is kept until it is begun.
	await _launch(host)
	check_eq(_first_button().text, "はじめる", "a first launch has nothing to go on with")
	SaveManager.autosave()
	check(SaveManager.shelf().is_empty(), "a world nobody has begun is not kept")
	_first_button().pressed.emit()
	await _frames(host, 2)
	check_eq(_slots(), [0], "beginning puts it on the shelf")
	SimTestHarness.advance(60)
	SaveManager.autosave()

	# The next launch goes on with it.
	await _launch(host)
	check_eq(_first_button().text, "続きから", "a second launch goes on")
	check_eq(SimClock.current_tick, 60, "where it was")

	# A new world: a sheet first, and the old one stays.
	_main._title.new_world_requested.emit()
	await _frames(host, 2)
	check_eq(_slots(), [0], "asking for a new world makes none yet")
	check_eq(SimClock.current_tick, 60, "and leaves the running one alone")
	var maker: NewWorldSheet = _main._maker
	maker._seed_field.text = "KZ1-0000002A-S-H"
	maker._on_typed(maker._seed_field.text)
	check_eq(maker.options()["size"], "small", "a code sets the size")
	maker._choose("large", "harsh")
	check_eq(maker._seed_field.text, "42", "choosing another size takes the code back to its seed")
	maker._seed_field.text = "KZ1-00"
	maker._on_typed("KZ1-00")
	check(maker._go.disabled, "a broken code begins nothing")
	maker._seed_field.text = "42"
	maker._on_typed("42")
	check(not maker._go.disabled, "until it is mended")
	maker._name_field.text = "大いなる世"
	maker._on_go()
	await _frames(host, 2)
	check_eq(_slots(), [1, 0], "the new world stands beside the old")
	check_eq(GameState.world.settlements.size(), 12, "as wide as asked")
	check_eq(SaveManager.current_slot, 1, "and is the one being played")
	check_eq(_entry(0)["year"], 15, "the old one is as it was left")

	# Inside the game: the shelf, and back to the first world.
	_main._title._leave()
	await host.get_tree().create_timer(0.7).timeout
	check(SimClock.time_scale > 0.0, "the clock runs once the title lifts")
	SimTestHarness.advance(20)
	_main._shell.request_shelf()
	await _frames(host, 2)
	check_eq(SimClock.time_scale, 0.0, "the clock waits while the shelf is open")
	check_eq(_entry(1)["year"], 5, "the shelf shows the running world as it is")
	_main._shelf.sheet.close()
	await host.get_tree().create_timer(0.4).timeout
	check(SimClock.time_scale > 0.0, "and goes on when it is closed")
	SimClock.set_time_scale(2.0)
	_main._shell.request_shelf()
	await _frames(host, 2)
	_main._shelf.world_chosen.emit(1)
	await host.get_tree().create_timer(0.4).timeout
	check_eq(SimClock.time_scale, 2.0, "choosing the world one is in goes on at the speed it had")
	SimClock.set_time_scale(0.0)
	_main._shell.request_shelf()
	await _frames(host, 2)
	var tick := SimClock.current_tick
	var shell: Control = _main._shell
	# A plain file where the save has to be made is as good as a full disk.
	var in_the_way := SaveManager.slot_dir(1) + ".tmp"
	FileAccess.open(in_the_way, FileAccess.WRITE).close()
	_main._shelf.world_chosen.emit(0)
	await _frames(host, 4)
	check_eq(SaveManager.current_slot, 1, "a world that cannot be saved is not left")
	check_eq(SimClock.current_tick, tick, "but goes on being the one there")
	check(_is_told("保存できなかった"), "and the reader is told")
	DirAccess.remove_absolute(in_the_way)
	_main._shelf.world_chosen.emit(0)
	check(_is_told("開いている"), "the card says a world is on its way")
	await _frames(host, 4)
	check_eq(SimClock.current_tick, 60, "choosing a world opens it")
	check(_main._shell != shell, "in screens that remember nothing of the other")
	check_eq(int(SaveManager._newest_manifest(1)["tick"]), tick, "the one left was saved as it stood")

	# A full shelf: nothing goes until the reader picks which.
	SimClock.set_time_scale(0.0)
	while SaveManager.free_slot() != SaveManager.NO_SLOT:
		SaveManager.save_game(SaveManager.free_slot())
	_main._shell.request_new_world()
	await _frames(host, 2)
	maker = _main._maker
	check(maker._go.disabled, "with the shelf full, a new world waits for a place")
	maker._on_go()
	check_eq(SaveManager.shelf().size(), SaveManager.SHELF_SLOTS, "nothing is given up unasked")
	maker._replace = 4
	maker._sync()
	check(not maker._go.disabled and maker._go.text.contains("手放して"), "the button says what it will cost")
	maker._on_go()
	await _frames(host, 2)
	check_eq(SaveManager.current_slot, 4, "the new world takes that place")
	check_eq(SimClock.current_tick, 0, "from the beginning")
	check_eq(SaveManager.shelf().size(), SaveManager.SHELF_SLOTS, "and the others are all there")
	check(not DirAccess.dir_exists_absolute(SaveManager.slot_dir(4) + ".old"),
		"with no copy of the old one behind it")

	# Deleting is asked twice, and the world on the screen can be deleted too.
	_main._shell.request_shelf()
	await _frames(host, 2)
	var shelf: WorldShelf = _main._shelf
	shelf._ask(4, WorldShelf.Asking.DELETE)
	check(SaveManager.has_save(4), "asking deletes nothing")
	shelf._ask(-1, WorldShelf.Asking.NOTHING)
	check(SaveManager.has_save(4), "and can be stepped back from")
	# The clock had been running when the shelf was opened.
	_main._resume_at = 1.0
	shelf.delete_requested.emit(4)
	await _frames(host, 3)
	check(not SaveManager.has_save(4), "saying so does")
	check(_main._title_is_up(), "and the title comes back")
	check_eq(_first_button().text, "続きから", "over the world played before it")
	check(SaveManager.current_slot != 4 and SaveManager.has_save(SaveManager.current_slot),
		"which is one still on the shelf")
	_main._title._leave()
	await host.get_tree().create_timer(0.7).timeout
	SimClock.set_time_scale(0.0)
	_main._shell.request_shelf()
	await _frames(host, 2)
	_main._shelf.sheet.close()
	await host.get_tree().create_timer(0.4).timeout
	check_eq(SimClock.time_scale, 0.0, "a paused world is still paused after a look at the shelf")
	await _check_back_button(host)

	# A world that will not open is neither replaced nor hidden.
	_clear()
	SimTestHarness.fresh_world(12)
	SaveManager.save_game(0)
	var broken := SaveManager.slot_dir(0).path_join("snapshot.bin")
	DirAccess.remove_absolute(broken)
	FileAccess.open(broken, FileAccess.WRITE).close()
	await _launch(host)
	check_eq(_first_button().text, "はじめる", "with nothing readable there is nothing to continue")
	check(_main._title.notice.contains("読めなかった"), "and the reader is told")
	SimTestHarness.advance(4)
	SaveManager.autosave()
	check_eq(_slots(), [0], "nothing is written over it")
	_first_button().pressed.emit()
	await _frames(host, 2)
	check_eq(_slots(), [1, 0], "a world begun then has a place of its own")
	check_eq(_entry(0)["state"], "unreadable", "and the shelf says what became of the other")
	_main.queue_free()
	await _frames(host, 2)
	SimClock.set_time_scale(0.0)


## The shell answers the back button, for the title as well; main has no say, or
## one press would do two things. Where the engine still quits by itself on back
## there is nobody to ask.
func _check_back_button(host: Node) -> void:
	if bool(ProjectSettings.get_setting("application/config/quit_on_go_back", true)):
		return
	await _launch(host)
	_main._title.shelf_requested.emit()
	await _frames(host, 2)
	host.get_tree().root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await host.get_tree().create_timer(0.4).timeout
	check(not is_instance_valid(_main._shelf), "back closes the shelf over the title")
	check(_main._title_is_up(), "and only that")
	check(not is_instance_valid(_main._shell._exit), "without asking about leaving")


func _is_told(words: String) -> bool:
	return _main.find_children("*", "Label", true, false).any(
		func(label: Label) -> bool: return label.text.contains(words))


func _launch(host: Node) -> void:
	if is_instance_valid(_main):
		_main.queue_free()
		await _frames(host, 2)
	SaveManager.keep_in(SaveManager.NO_SLOT)
	_main = load("res://main/Main.tscn").instantiate()
	host.add_child(_main)
	await _frames(host, 3)


func _first_button() -> Button:
	return _main._title._menu.get_child(0)


func _frames(host: Node, count: int) -> void:
	for i in count:
		await host.get_tree().process_frame
