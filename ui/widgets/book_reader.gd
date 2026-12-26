class_name BookReader
extends VBoxContainer

## 世界の書を開く — the reader of WorldBook: one section to a page over the whole
## screen, the contents a tap away, and the way to carry the book out of the game.
##
## The book is written while it is open, a few milliseconds a frame, and can be
## read from its first page as soon as that is there. Nothing of it is kept: shut
## half-way it is simply gone, and opened again it is written again. While it is
## open it remembers how far down each section was read.
##
## The clock is stopped for as long as the book is open, as it is for a rupture: a
## history cannot be written down while it is still going on. It goes on at the
## speed it had, unless somebody took hold of it meanwhile. Left for another screen,
## the book is shut: a clock standing still for no reason in sight would be a riddle.
##
## The only way out of the game is the clipboard, which asks no permission.

const WIDTH_OF_ARROWS := 84

var book: WorldBook
var sheet: Sheet
## The section on the page, or -1 for the contents.
var at := 0
## How far down each section was read.
var _places: Dictionary[int, int] = {}
var _resume_speed := 0.0
var _shown_sections := 0
## What is still to be put on the page, from the top down. The first page comes by
## itself while the book is being written, and is laid out over frames like it: every
## letter in it has to be drawn for the first time.
var _to_lay: Array[Callable] = []
## The way on from the page, at its foot.
var _onward: Button

var _back: Button
var _contents: Button
var _on: Button
var _copy: Button
## What can be copied, put away until 写す is asked for.
var _copying: HBoxContainer
var _copy_page: Button
var _copy_book: Button
var _progress: Label


static func open(host: Control) -> BookReader:
	var reader := BookReader.new()
	reader.sheet = Sheet.open(host, "世界の書", "")
	reader.sheet.keep_low(0.0)
	reader.sheet.body.add_theme_constant_override("separation", 0)
	reader.sheet.pin(reader)
	return reader


func _ready() -> void:
	add_theme_constant_override("separation", 8)
	_resume_speed = SimClock.time_scale
	SimClock.set_time_scale(0.0)
	book = WorldBook.new()

	var turning := HBoxContainer.new()
	turning.add_theme_constant_override("separation", 8)
	add_child(turning)
	_back = _button("‹", func() -> void: turn_to(at - 1))
	_back.custom_minimum_size.x = WIDTH_OF_ARROWS
	turning.add_child(_back)
	_contents = _button("目次", func() -> void: turn_to(-1 if at >= 0 else _last_read()))
	_contents.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_contents.clip_text = true
	turning.add_child(_contents)
	_copy = _button("写す", func() -> void: _copying.visible = not _copying.visible)
	_copy.custom_minimum_size.x = 112
	turning.add_child(_copy)
	_on = _button("›", func() -> void: turn_to(at + 1))
	_on.custom_minimum_size.x = WIDTH_OF_ARROWS
	turning.add_child(_on)

	_copying = HBoxContainer.new()
	_copying.add_theme_constant_override("separation", 8)
	_copying.visible = false
	add_child(_copying)
	_copy_page = _button("この章を写す", _copy_this_page)
	_copy_book = _button("全巻を写す", _copy_everything)
	for button: Button in [_copy_page, _copy_book]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_copying.add_child(button)

	_progress = Palette.label("", Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	add_child(_progress)
	_sync()
	# Another world is another book.
	EventBus.world_reset.connect(sheet.close)
	EventBus.game_loaded.connect(sheet.close)
	sheet.closed.connect(_go_on)
	EventBus.seek_changed.connect(_on_seek)
	visibility_changed.connect(func() -> void:
		if is_inside_tree() and not is_visible_in_tree():
			sheet.close())


func _button(text: String, pressed: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	Palette.style_action(button, false)
	button.pressed.connect(pressed)
	return button


## Somebody would rather have the world run on. The seek stops the clock itself, and
## leaves it stopped where it ends.
func _on_seek(_active: bool, _reason: String) -> void:
	_resume_speed = 0.0


func _go_on() -> void:
	if _resume_speed > 0.0 and SimClock.time_scale <= 0.0:
		SimClock.set_time_scale(_resume_speed)


# =================================================================== writing

func _process(_delta: float) -> void:
	if book.is_finished() and _to_lay.is_empty():
		if _still_writing != null:
			_still_writing.queue_free()
			_still_writing = null
		set_process(false)
		return
	var until := Time.get_ticks_usec() + WorldBook.WORK_USEC
	if not _to_lay.is_empty():
		_lay(until)
		return
	book.write_on(until)
	if book.sections.size() != _shown_sections:
		var before := _shown_sections
		_shown_sections = book.sections.size()
		if before == 0:
			_begin_page()
		elif at < 0:
			_list_contents(before)
		elif at == before - 1:
			_show_the_way_on()
	_sync()


func _sync() -> void:
	var count := book.sections.size()
	_back.disabled = at <= 0
	_on.disabled = at + 1 >= count
	_contents.text = "目次" if at >= 0 else "本文へ戻る"
	_contents.disabled = count == 0
	_copy_page.disabled = at < 0 or at >= count
	_copy_book.disabled = not book.is_finished()
	_progress.visible = not book.is_finished()
	_progress.text = "%s……　%d％" % [book.writing, int(book.progress() * 100.0)]


# =================================================================== reading

## Goes to a section by its place in the book, or to the contents with -1.
func turn_to(section: int) -> void:
	if section >= book.sections.size():
		return
	_places[at] = sheet.scrolled()
	_was_at = at if at >= 0 else _was_at
	at = maxi(-1, section)
	_write_page()
	_sync()
	sheet.scroll_to(_places.get(at, 0))


var _was_at := 0


func _last_read() -> int:
	return _was_at


func _write_page() -> void:
	_begin_page()
	_lay()


func _lay(until := -1) -> void:
	while not _to_lay.is_empty():
		(_to_lay.pop_front() as Callable).call()
		if until >= 0 and Time.get_ticks_usec() >= until:
			return


func _begin_page() -> void:
	_to_lay = [] as Array[Callable]
	for child in sheet.body.get_children():
		sheet.body.remove_child(child)
		child.queue_free()
	_onward = null
	_still_writing = null
	if at < 0:
		_list_contents(0)
	elif at < book.sections.size():
		_to_lay.append(_lay_title.bind(book.sections[at]))
		for paragraph: Variant in book.sections[at]["paragraphs"]:
			_to_lay.append(_lay_paragraph.bind(paragraph, _ink_of(book.sections[at])))
		_to_lay.append(_lay_foot)


var _still_writing: Control


## Lists the sections from one on, under those listed already.
func _list_contents(from: int) -> void:
	var under := String(book.sections[from - 1].get("under", "")) if from > 0 else ""
	if _still_writing != null:
		_still_writing.queue_free()
		_still_writing = null
	for i in range(from, book.sections.size()):
		var section := book.sections[i]
		var part := String(section.get("under", ""))
		if part != under and part != "":
			sheet.body.add_child(_words(part, Palette.FONT_CAPTION, Palette.TEXT_MUTED, 14, 4))
		under = part
		var row := Button.new()
		row.focus_mode = Control.FOCUS_NONE
		row.flat = true
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.clip_text = true
		row.text = "%s%s" % ["　" if part != "" else "", section["title"]]
		row.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		row.add_theme_font_size_override("font_size", Palette.FONT_BODY + 1)
		var ink := _ink_of(section) if i != _was_at else Palette.TEXT
		for state: String in ["font_color", "font_hover_color", "font_pressed_color"]:
			row.add_theme_color_override(state, ink)
		row.pressed.connect(turn_to.bind(i))
		if part != "" or String(section.get("subtitle", "")).length() <= 12:
			var aside := Palette.label(String(section.get("subtitle", "")), Palette.FONT_CAPTION, Palette.TEXT_MUTED)
			aside.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
			aside.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			aside.offset_right = -8
			aside.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(aside)
		sheet.body.add_child(row)
	if not book.is_finished():
		_still_writing = _words("続きを書いている……", Palette.FONT_CAPTION, Palette.TEXT_MUTED, 10, 10)
		sheet.body.add_child(_still_writing)


static func _ink_of(section: Dictionary) -> Color:
	return Palette.RELIGION if section.get("apart", false) else Palette.ACCENT


func _lay_title(section: Dictionary) -> void:
	var ink := _ink_of(section)
	var cover := at == 0
	var title := _words(section["title"], 40 if cover else Palette.FONT_HEAD + 2, ink, 70 if cover else 12, 2)
	sheet.body.add_child(title)
	if String(section.get("subtitle", "")) != "":
		sheet.body.add_child(_words(section["subtitle"], Palette.FONT_BODY if cover else Palette.FONT_CAPTION,
			Palette.TEXT_MUTED, 0, 24 if cover else 8))
	var rule := ColorRect.new()
	rule.color = Color(ink, 0.35)
	rule.custom_minimum_size = Vector2(0, 2)
	sheet.body.add_child(rule)
	sheet.body.add_child(_gap(14))


func _lay_paragraph(paragraph: Variant, ink: Color) -> void:
	if paragraph is String:
		var text: String = paragraph
		# Lines set under each other are a table or a tree, and close together.
		var listed := text.contains("\n")
		var words := _words(text if listed else "　" + text, Palette.FONT_BODY + (0 if listed else 2), Palette.TEXT, 0, 18)
		words.add_theme_constant_override("line_spacing", 8 if listed else 11)
		sheet.body.add_child(words)
	elif (paragraph as Dictionary).has("head"):
		sheet.body.add_child(_words(paragraph["head"], Palette.FONT_TITLE - 2, ink, 12, 8))
	elif paragraph.has("note"):
		sheet.body.add_child(_words(paragraph["note"], Palette.FONT_CAPTION, Palette.TEXT_MUTED, 0, 10))


func _lay_foot() -> void:
	sheet.body.add_child(_gap(28))
	_show_the_way_on()


## The way on goes at the foot of the page once there is something to go on to: the
## first pages are read before the next are written.
func _show_the_way_on() -> void:
	if _onward != null or not _to_lay.is_empty() or at < 0 or at + 1 >= book.sections.size():
		return
	_onward = _button("次へ　%s　›" % book.sections[at + 1]["title"], turn_to.bind(at + 1))
	_onward.clip_text = true
	sheet.body.add_child(_onward)
	sheet.body.move_child(_onward, -2)


static func _words(text: String, font_size: int, colour: Color, above: int, below: int) -> Control:
	var label := Palette.label(text, font_size, colour)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if above == 0 and below == 0:
		return label
	var room := StyleBoxEmpty.new()
	room.content_margin_top = above
	room.content_margin_bottom = below
	label.add_theme_stylebox_override("normal", room)
	return label


static func _gap(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, height)
	return gap


# =================================================================== copying

func _copy_this_page() -> void:
	if at >= 0 and at < book.sections.size():
		_put_on_clipboard(WorldBook.text_of(book.sections[at]), _copy_page, "この章を写す")


func _copy_everything() -> void:
	if book.is_finished():
		_put_on_clipboard(book.to_text(), _copy_book, "全巻を写す")


## Says on the button itself that it is done, and how much there was of it.
func _put_on_clipboard(text: String, button: Button, otherwise: String) -> void:
	DisplayServer.clipboard_set(text)
	button.text = "写した（%d字）" % text.length()
	var tween := create_tween()
	tween.tween_interval(2.0)
	tween.tween_callback(func() -> void: button.text = otherwise)
