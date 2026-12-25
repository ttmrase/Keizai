extends Control

## Entry point. Boots a world (or resumes the one played last) and shows the
## observation shell. Screens are added under ScreenHost; nothing here touches
## simulation state beyond starting it.
##
## It is also the only thing that makes, opens or puts away a world: the title,
## the god panel and the shelf ask, and the answer is here. Two rules hold
## whatever is asked. The running world is saved before another takes its place,
## and if it cannot be, nothing happens but a word to the player. And a world
## that would not open is never written over: it keeps its place on the shelf
## until the player lets it go.
##
## It also keeps the game clear of the phone's own furniture: the game draws to
## the whole window, and this is where the status strip, the screens and the
## dock are held inside the part of it a finger can reach (see SafeArea).

@onready var _screen_host: Control = $ScreenHost

const DEFAULT_SEED := 20260908
const NOT_SAVED := "世界を保存できなかった。端末の空き容量を確かめてほしい。"
## How often the device is asked again where its bars are. They move when the
## bars are hidden or shown, and the first answer can come before the window
## has settled.
const SAFE_POLL_SECONDS := 1.0

var _margins := Vector4(-1, -1, -1, -1)
var _since_poll := 0.0
var _title: TitleScreen


## The shell being played in, rebuilt whenever another world takes the place of
## the running one, so no screen goes on pointing at somebody from the last.
var _shell: Control
var _shelf: WorldShelf
var _maker: NewWorldSheet
## The speed to go back to when a sheet that stopped the clock is closed.
var _resume_at := 0.0


func _ready() -> void:
	ContentRegistry.ensure_loaded()
	var notice := _open_last_world()
	SafeArea.apply_display_mode()
	_build_shell()
	_show_title(notice)


func _build_shell() -> void:
	if is_instance_valid(_shell):
		_screen_host.remove_child(_shell)
		_shell.queue_free()
	_shell = preload("res://ui/main/ObservationShell.tscn").instantiate()
	_shell.new_world_requested.connect(_open_new_world_sheet)
	_shell.shelf_requested.connect(_open_shelf)
	_shell.display_changed.connect(_on_display_changed)
	_screen_host.add_child(_shell)


## The title sits over the shell until the reader chooses; whichever they
## choose, the clock starts when it lifts, because this is a game that is
## watched running. The shell is hidden beneath it meanwhile, so the phone
## is not painting two maps where one is seen. The title is not held inside
## the margins: its map runs under the bars, and it keeps its own words clear.
func _show_title(notice: String) -> void:
	if is_instance_valid(_title):
		_title.queue_free()
	# Whatever sheet stopped the clock went with the screen it was on.
	_resume_at = 0.0
	_title = TitleScreen.new()
	_title.notice = notice
	_shell.visible = false
	_title.begin_requested.connect(_on_begin_requested)
	_title.new_world_requested.connect(_open_new_world_sheet)
	_title.shelf_requested.connect(_open_shelf)
	_title.leaving.connect(func(): _shell.visible = true)
	_title.dismissed.connect(func(): SimClock.set_time_scale(1.0))
	add_child(_title)
	# Laid out again for whatever is on the screen now.
	_margins = Vector4(-1, -1, -1, -1)
	_apply_safe_area()


func _process(delta: float) -> void:
	_since_poll += delta
	if _since_poll >= SAFE_POLL_SECONDS:
		_since_poll = 0.0
		_apply_safe_area()
	if not SaveManager.autosave_if_due():
		_tell(NOT_SAVED)


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_RESIZED:
		_since_poll = SAFE_POLL_SECONDS


## The reader changed how the screen is arranged, from the settings.
func _on_display_changed() -> void:
	SafeArea.apply_display_mode()
	_apply_safe_area()
	# Hiding or showing the bars takes the system a moment; look again soon.
	_since_poll = SAFE_POLL_SECONDS - 0.3


func _apply_safe_area() -> void:
	if _screen_host == null:
		return
	var margins := SafeArea.margins(get_viewport())
	if margins == _margins:
		return
	_margins = margins
	SafeArea.inset(_screen_host, margins)
	if _title_is_up():
		_title.set_safe_margins(margins)
	queue_redraw()


## What shows under the phone's bars: the status strip's own colour above and
## the dock's below, so the bars sit on the game rather than on a black band.
func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Palette.BG)
	if _margins.y > 0.0:
		draw_rect(Rect2(0, 0, size.x, _margins.y), Palette.PANEL)
	if _margins.w > 0.0:
		draw_rect(Rect2(0, size.y - _margins.w, size.x, _margins.w), Palette.PANEL)


func _title_is_up() -> bool:
	return is_instance_valid(_title) and not _title.is_queued_for_deletion()


# ---------------------------------------------------------------- the worlds

## Opens the world played last. If it cannot be read, the one before that, and so
## on; if none can, or there is none, a world is made for the title to stand in
## front of, which is nobody's until the reader begins it. Returns what the
## reader should be told, if anything.
func _open_last_world() -> String:
	var told: Array[String] = []
	for entry in SaveManager.shelf():
		if SaveManager.open_world(int(entry["slot"])):
			told.append(_what_came_of_it(entry["title"]))
			return "\n".join(told.filter(func(line: String): return not line.is_empty()))
		told.append(_what_came_of_it(entry["title"]))
	SaveManager.keep_in(SaveManager.NO_SLOT)
	_start_new_world(DEFAULT_SEED)
	return "\n".join(told)


func _what_came_of_it(title: String) -> String:
	match SaveManager.last_load:
		SaveManager.LoadResult.OK:
			return ""
		SaveManager.LoadResult.PREVIOUS_COPY:
			return "「%s」の最後の記録は壊れていた。ひとつ前の記録から続ける。" % title
		SaveManager.LoadResult.CHRONICLE_DAMAGED:
			return "「%s」は開けたが、年代記の一部が失われている。" % title
		SaveManager.LoadResult.TOO_NEW:
			return "「%s」は新しい版のゲームの記録で、この版では開けない。棚にそのまま残してある。" % title
	return "「%s」の記録を読めなかった。消さずに棚に残してある。" % title


## Sheets belong to whatever is on top, so they go when it goes.
func _host() -> Control:
	return _title if _title_is_up() else _shell


func _host_margins() -> Vector4:
	return _margins if _title_is_up() else Vector4.ZERO


func _open_new_world_sheet() -> void:
	if is_instance_valid(_shelf):
		_shelf.sheet.close()
	# It lists the worlds that can be given up, as the shelf does.
	_save_running_world()
	_maker = NewWorldSheet.open(_host(), _host_margins())
	_stop_clock_behind(_maker.sheet)
	_maker.chosen.connect(_on_new_world_chosen)


func _open_shelf() -> void:
	# The shelf shows the running world as it is, not as it was last saved.
	_save_running_world()
	_shelf = WorldShelf.open(_host(), _host_margins())
	_stop_clock_behind(_shelf.sheet)
	_shelf.world_chosen.connect(_on_world_chosen)
	_shelf.rename_requested.connect(_on_rename_requested)
	_shelf.delete_requested.connect(_on_delete_requested)
	_shelf.new_world_requested.connect(_open_new_world_sheet)


func _save_running_world() -> void:
	if SaveManager.current_slot != SaveManager.NO_SLOT and not SaveManager.autosave():
		_tell(NOT_SAVED)


func _stop_clock_behind(sheet: Sheet) -> void:
	if SimClock.time_scale > 0.0:
		_resume_at = SimClock.time_scale
		SimClock.set_time_scale(0.0)
	sheet.closed.connect(func():
		# One sheet may have led to the other; the clock waits for the last.
		if _is_open(_shelf, sheet) or _is_open(_maker, sheet):
			return
		if _resume_at > 0.0 and not _title_is_up():
			SimClock.set_time_scale(_resume_at)
		_resume_at = 0.0)


## Whether one of main's sheets is up, other than the one now closing.
func _is_open(content: Variant, closing: Sheet) -> bool:
	return is_instance_valid(content) and (content as Node).is_inside_tree() \
		and not closing.is_ancestor_of(content)


## The first tap of a first launch: the world behind the title becomes the
## reader's.
func _on_begin_requested() -> void:
	var slot := SaveManager.free_slot()
	if slot == SaveManager.NO_SLOT:
		# Every place holds something that cannot be read. Which to give up is
		# for the reader to say.
		_open_new_world_sheet()
		return
	SaveManager.keep_in(slot)
	_save_new_world()
	_title.enter()


func _on_new_world_chosen(options: Dictionary) -> void:
	var giving_up := int(options.get("replace_slot", SaveManager.NO_SLOT))
	if not _put_away_running_world(giving_up):
		_maker.sheet.close()
		return
	var slot := giving_up if giving_up != SaveManager.NO_SLOT else SaveManager.free_slot()
	if slot == SaveManager.NO_SLOT:
		# The place that was free is not any more: ask again, with the choice.
		_maker.sheet.close()
		_open_new_world_sheet()
		return
	_maker.sheet.close()
	if giving_up != SaveManager.NO_SLOT:
		SaveManager.delete_save(giving_up)
	if not _title_is_up():
		_build_shell()
	SaveManager.keep_in(slot)
	_start_new_world(int(options["seed"]), options)
	_save_new_world()
	_enter_world()


func _on_world_chosen(slot: int) -> void:
	if slot == SaveManager.current_slot:
		# Inside the game, closing the shelf sets the clock going as it was.
		_shelf.sheet.close()
		if _title_is_up():
			_enter_world()
		return
	# Saving one world and reading another takes a moment with nothing drawn, so
	# the card says so first.
	var shelf := _shelf
	shelf.show_opening(slot)
	for i in 2:
		await get_tree().process_frame
	if not is_instance_valid(shelf) or not shelf.is_inside_tree():
		return
	if not _put_away_running_world():
		shelf.show_opening(SaveManager.NO_SLOT)
		return
	var title := _title_of_slot(slot)
	if not SaveManager.open_world(slot):
		_tell(_what_came_of_it(title))
		shelf.show_opening(SaveManager.NO_SLOT)
		return
	var word := _what_came_of_it(title)
	_shelf.sheet.close()
	if not _title_is_up():
		_build_shell()
	_enter_world()
	if not word.is_empty():
		_tell(word)


func _on_rename_requested(slot: int, new_name: String) -> void:
	if not SaveManager.rename_world(slot, new_name):
		_tell("名を記せなかった。端末の空き容量を確かめてほしい。")
	_shelf.refresh()
	if _title_is_up():
		_title.refresh()


func _on_delete_requested(slot: int) -> void:
	SaveManager.delete_save(slot)
	if slot != SaveManager.current_slot:
		_shelf.refresh()
		if _title_is_up():
			_title.refresh()
		return
	# The world on the screen is the one that went. Back to the title, over
	# whichever was played before it.
	SaveManager.keep_in(SaveManager.NO_SLOT)
	_shelf.sheet.close()
	var notice := _open_last_world()
	_build_shell()
	_show_title(notice)


## Saves the running world before another takes its place — unless it is the very
## one being given up. False, and nothing may be replaced, if that fails.
func _put_away_running_world(giving_up := SaveManager.NO_SLOT) -> bool:
	if SaveManager.current_slot == SaveManager.NO_SLOT or SaveManager.current_slot == giving_up:
		return true
	if SaveManager.save_game(SaveManager.current_slot):
		return true
	_tell("いまの世界を保存できなかったので、そのままにした。端末の空き容量を確かめてほしい。")
	return false


func _save_new_world() -> void:
	if not SaveManager.save_game(SaveManager.current_slot):
		_tell(NOT_SAVED)


func _enter_world() -> void:
	if _title_is_up():
		_title.notice = ""
		_title.refresh()
		_title.enter()
	else:
		_resume_at = 0.0
		SimClock.set_time_scale(1.0)


func _title_of_slot(slot: int) -> String:
	for entry in SaveManager.shelf():
		if entry["slot"] == slot:
			return entry["title"]
	return ""


## World creation lives here rather than in a screen: the UI may ask for a new
## world, but it does not get to build one.
func _start_new_world(world_seed: int = DEFAULT_SEED, options: Dictionary = {}) -> void:
	WorldGenerator.generate(world_seed, options)
	SimClock.start(0)
	SimClock.set_time_scale(0.0)


## A line over the bottom of whatever is showing, for a few seconds.
func _tell(text: String) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", WorldShelf.card_style(Palette.DANGER, true))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Palette.TEXT)
	panel.add_child(label)
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = 24
	panel.offset_right = -24
	panel.offset_top = -170 - maxf(_margins.w, 0.0)
	panel.offset_bottom = -90 - maxf(_margins.w, 0.0)
	var tween := panel.create_tween()
	tween.tween_interval(7.0)
	tween.tween_property(panel, "modulate:a", 0.0, 0.5)
	tween.tween_callback(panel.queue_free)
