class_name DetailSheet
extends PanelContainer

## The record of whoever or whatever was tapped: a face, a name, one line of
## where they stand, and a few chips to read them by. It comes up over the lower
## part of a chart and leaves the chart live above it; pulled up by its head (or
## with the button there) it takes half the screen, and then all of it.
##
## It knows nothing of what it shows. A `LineageSource` says it in sections —
## see `LineageSource.sections()` for their shape — and a section is made into
## controls only when its chip is chosen.
##
## Unlike `Sheet` it is not laid over the screen: a reader walks the chart, or
## the family in the strip of faces, with it open.

## Somebody or something else was chosen on the sheet, to be opened in its place.
signal followed(id: StringName)
## A row was chosen that leads elsewhere than to what it names: a focus as
## ObservationShell.reveal takes it, or {saga: [house, house]} for the story
## between two families.
signal led(focus: Dictionary)
signal closed
signal stage_changed(stage: int)

enum Stage { PEEK, HALF, FULL }

const PEEK_HEIGHT := 336.0
const HALF_SHARE := 0.58
const PICTURE := 88.0
const FACE := 64.0
## A roll of thirty heads is thirty portraits to make; the rest are a tap away.
const LINKS_AT_ONCE := 12
## Let go of faster than this, in units a second, the sheet goes the way it was
## thrown rather than to the nearest height.
const THROWN := 700.0

## The mark of a body that has neither a face nor arms.
const KIND_GLYPHS := {
	Organization.OrgKind.POLITICAL_SYSTEM: &"crown",
	Organization.OrgKind.GUILD: &"coin",
	Organization.OrgKind.FACTION: &"banner",
	Organization.OrgKind.RELIGION: &"altar",
}

var subject_id: StringName = &""
var chip: StringName = &""
## The chip the reader last asked for, tried again on whatever is opened next.
## Until they ask for one, a record opens on its first.
var _wanted: StringName = &""
var stage: int = Stage.PEEK
## How much of the host the sheet may cover when it is all the way up: whatever
## stays on screen above it is out of its reach.
var headroom := 78.0

var _head: Control
var _picture: CenterContainer
var _title: Label
var _epithet: Label
var _line: Label
var _raise: Button
var _watch: WatchToggle
var _kin_row: ScrollContainer
var _kin: HBoxContainer
var _chip_row: ScrollContainer
var _chips: HBoxContainer
var _scroll: ScrollContainer
var _body: VBoxContainer
var _more: TextureRect
var _actions: HFlowContainer
var _sections: Array[Dictionary] = []

var _pulled := false
var _pull_height := 0.0
var _pull_speed := 0.0
var _settling: Tween


func _init() -> void:
	set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	clip_contents = true
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.1, 0.09, 0.072, 0.995)
	box.border_color = Color(Palette.ACCENT, 0.45)
	box.border_width_top = 2
	box.corner_radius_top_left = 18
	box.corner_radius_top_right = 18
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 4
	box.content_margin_bottom = 8
	box.shadow_color = Color(0, 0, 0, 0.5)
	box.shadow_size = 12
	add_theme_stylebox_override("panel", box)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 6)
	add_child(rows)
	_build_head(rows)
	_kin_row = _strip(rows)
	_kin = _kin_row.get_child(0)
	_chip_row = _strip(rows)
	_chips = _chip_row.get_child(0)
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# Whatever goes on below the edge fades into it: a line cut through the middle
	# reads as a fault, not as more to come.
	var window := MarginContainer.new()
	window.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(window)
	window.add_child(_scroll)
	var fade := GradientTexture2D.new()
	fade.gradient = Gradient.new()
	fade.gradient.set_color(0, Color(box.bg_color, 0.0))
	fade.gradient.set_color(1, Color(box.bg_color, 1.0))
	fade.fill_to = Vector2(0, 1)
	fade.width = 4
	fade.height = 32
	_more = TextureRect.new()
	_more.texture = fade
	_more.custom_minimum_size.y = 34
	_more.size_flags_vertical = Control.SIZE_SHRINK_END
	_more.mouse_filter = Control.MOUSE_FILTER_IGNORE
	window.add_child(_more)
	var bar := _scroll.get_v_scroll_bar()
	bar.changed.connect(_sync_fade)
	bar.value_changed.connect(func(_to: float): _sync_fade())
	var clear := MarginContainer.new()
	clear.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clear.add_theme_constant_override("margin_right", 12)      # of the scroll bar
	_scroll.add_child(clear)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 14)
	clear.add_child(_body)
	_actions = HFlowContainer.new()
	_actions.add_theme_constant_override("h_separation", 8)
	_actions.add_theme_constant_override("v_separation", 8)
	rows.add_child(_actions)


func _ready() -> void:
	get_parent_control().resized.connect(_fit)
	_fit()


func _sync_fade() -> void:
	var bar := _scroll.get_v_scroll_bar()
	_more.visible = bar.value + bar.page < bar.max_value - 1.0


func _build_head(rows: VBoxContainer) -> void:
	_head = VBoxContainer.new()
	_head.mouse_filter = Control.MOUSE_FILTER_STOP
	_head.gui_input.connect(_on_head_input)
	rows.add_child(_head)
	var grip := Control.new()
	grip.custom_minimum_size = Vector2(0, 14)
	grip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grip.draw.connect(func():
		var bar := StyleBoxFlat.new()
		bar.bg_color = Palette.TEXT_DIM
		bar.set_corner_radius_all(3)
		grip.draw_style_box(bar, Rect2(grip.size.x * 0.5 - 32.0, 5.0, 64.0, 5.0)))
	_head.add_child(grip)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_head.add_child(row)
	_picture = CenterContainer.new()
	_picture.custom_minimum_size = Vector2(PICTURE, PICTURE)
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_picture)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 0)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(words)
	_epithet = Palette.label("", Palette.FONT_BODY, Palette.ACCENT)
	words.add_child(_epithet)
	_title = Palette.label("", Palette.FONT_HEAD, Palette.TEXT)
	_title.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	words.add_child(_title)
	_line = Palette.label("", Palette.FONT_CAPTION, Palette.TEXT_MUTED.lightened(0.15))
	_line.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	words.add_child(_line)
	_watch = WatchToggle.head_mark()
	row.add_child(_watch)
	_raise = _head_button(&"up")
	_raise.pressed.connect(func(): set_stage(Stage.PEEK if stage == Stage.FULL else stage + 1))
	row.add_child(_raise)
	var shut := _head_button(&"close")
	shut.pressed.connect(close)
	row.add_child(shut)


## A round button with a mark drawn in it: which way the sheet will go, or a
## cross to put it away.
func _head_button(mark: StringName) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(Palette.TOUCH_MIN, Palette.TOUCH_MIN)
	button.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	for state: String in ["normal", "hover", "pressed", "focus"]:
		button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	button.draw.connect(func():
		var middle := button.size * 0.5
		button.draw_circle(middle, 24.0, Palette.PANEL_RAISED.lightened(0.12 if button.button_pressed else 0.0), true, -1.0, true)
		var ink := Palette.TEXT
		if mark == &"close":
			button.draw_line(middle + Vector2(-8, -8), middle + Vector2(8, 8), ink, 2.6, true)
			button.draw_line(middle + Vector2(8, -8), middle + Vector2(-8, 8), ink, 2.6, true)
			return
		var up := -1.0 if stage != Stage.FULL else 1.0
		button.draw_polyline(PackedVector2Array([middle + Vector2(-9, -4.5 * up), middle + Vector2(0, 4.5 * up),
			middle + Vector2(9, -4.5 * up)]), ink, 2.6, true))
	return button


func _strip(rows: VBoxContainer) -> ScrollContainer:
	var strip := ScrollContainer.new()
	strip.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	strip.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	rows.add_child(strip)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 8)
	strip.add_child(line)
	return strip


# ----------------------------------------------------------------- what it shows

## `subject` is what a source says of somebody or something:
##   id, title, epithet, line     who, what they are called, where they stand
##   picture: Control             a face, arms, or a mark
##   kin: [{id, caption}]         the faces beside them
##   sections: [{id, chip, blocks}]
##   actions: [{text, call, primary}]
## Shown again for the same id it keeps the reader's place; for another it keeps
## the height and the chip, so that a family can be walked reading every 伝.
func present(subject: Dictionary) -> void:
	var same: bool = subject_id == subject["id"] and visible
	var place := _scroll.scroll_vertical if same else 0
	subject_id = subject["id"]
	_watch.subject = subject_id
	for old in _picture.get_children():
		old.queue_free()
	if subject.get("picture") != null:
		_picture.add_child(subject["picture"])
	_title.text = subject["title"]
	_title.add_theme_font_size_override("font_size",
		Palette.FONT_HEAD if _title.text.length() <= 15 else Palette.FONT_TITLE)
	_epithet.text = "「%s」" % subject["epithet"] if String(subject.get("epithet", "")) != "" else ""
	_epithet.visible = _epithet.text != ""
	_line.text = subject.get("line", "")
	_line.visible = _line.text != ""
	_sections = []
	_sections.assign(subject["sections"])
	_fill_kin(subject.get("kin", []), same)
	_fill_actions(subject.get("actions", []))
	chip = _wanted
	if not _sections.any(func(s: Dictionary) -> bool: return s["id"] == chip):
		chip = _sections[0]["id"] if not _sections.is_empty() else &""
	_fill_chips()
	_fill_body()
	if not visible:
		stage = Stage.PEEK
		visible = true
	_dress_for_stage()
	_fit()
	_return_to.call_deferred(place)


func _return_to(place: int) -> void:
	_scroll.scroll_vertical = place


func close() -> void:
	if not visible:
		return
	visible = false
	subject_id = &""
	closed.emit()


func set_chip(id: StringName) -> void:
	_wanted = id
	if chip == id or not _sections.any(func(s: Dictionary) -> bool: return s["id"] == id):
		return
	chip = id
	_fill_chips()
	_fill_body()
	_scroll.scroll_vertical = 0


func _fill_chips() -> void:
	for old in _chips.get_children():
		old.queue_free()
	_chip_row.visible = _sections.size() > 1
	for section in _sections:
		var button := Button.new()
		button.text = section["chip"]
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(84, Palette.TOUCH_MIN)
		button.add_theme_font_size_override("font_size", Palette.FONT_BODY)
		Palette.style_pill(button, section["id"] == chip)
		for state: String in ["normal", "hover", "focus", "pressed", "hover_pressed"]:
			var box: StyleBoxFlat = button.get_theme_stylebox(state).duplicate()
			box.content_margin_left = 16
			box.content_margin_right = 16
			# Touched by the whole of it, drawn a little lower than that.
			box.expand_margin_top = -7
			box.expand_margin_bottom = -7
			button.add_theme_stylebox_override(state, box)
		var id: StringName = section["id"]
		button.pressed.connect(func():
			set_chip(id)
			_fill_chips.call_deferred())
		_chips.add_child(button)


func _fill_kin(kin: Array, same: bool) -> void:
	for old in _kin.get_children():
		old.queue_free()
	for one: Dictionary in kin:
		_kin.add_child(_face(one))
	if not same:
		_kin_row.scroll_horizontal = 0


## A face to tap: whose, and what they are to the one on the sheet.
func _face(one: Dictionary) -> Control:
	var id: StringName = one["id"]
	var person := GameState.get_person(id)
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(94, 124)
	for state: String in ["normal", "hover", "focus"]:
		button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	var lit := StyleBoxFlat.new()
	lit.bg_color = Color(Palette.ACCENT, 0.16)
	lit.set_corner_radius_all(10)
	button.add_theme_stylebox_override("pressed", lit)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 0)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(column)
	var face := PortraitIcon.make(id, FACE)
	face.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(face)
	for line: Array in [[one["caption"], Palette.ACCENT_SOFT.lightened(0.35)],
			[person.given_name if person != null else "", Palette.TEXT if person != null and person.is_alive()
				else Palette.TEXT_MUTED.lightened(0.15)]]:
		var label := Palette.label(line[0], Palette.FONT_CAPTION, line[1])
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.clip_text = true
		label.custom_minimum_size.x = 94
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(label)
	button.pressed.connect(func(): followed.emit(id))
	return button


func _fill_actions(actions: Array) -> void:
	for old in _actions.get_children():
		old.queue_free()
	for action: Dictionary in actions:
		var button := Button.new()
		button.text = action["text"]
		Palette.style_action(button, bool(action.get("primary", false)))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(action["call"])
		_actions.add_child(button)


# --------------------------------------------------------------------- the blocks

func _fill_body() -> void:
	for old in _body.get_children():
		old.queue_free()
	for section in _sections:
		if section["id"] != chip:
			continue
		var blocks: Variant = section["blocks"]
		if blocks is Callable:
			blocks = (blocks as Callable).call()
		for block: Dictionary in blocks:
			_body.add_child(_block(block))
	var gap := Control.new()
	gap.custom_minimum_size.y = 12
	_body.add_child(gap)


func _block(block: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	if String(block.get("heading", "")) != "":
		box.add_child(Palette.label(block["heading"], Palette.FONT_CAPTION, Palette.ACCENT_SOFT.lightened(0.35)))
	match String(block.get("kind", "text")):
		"text":
			box.add_child(_words(block["text"], Palette.FONT_BODY, 4))
		"prose":
			box.add_child(_words(block["text"], Palette.FONT_BODY + 2, 9))
		"rows":
			box.add_child(_years(block["rows"]))
		"links":
			_add_links(box, block["links"], 0)
		"bars":
			for bar: Dictionary in block["bars"]:
				box.add_child(_bar(bar, float(block.get("most", 1.0))))
	return box


func _words(text: String, points: int, spacing: int) -> RichTextLabel:
	var words := RichTextLabel.new()
	words.bbcode_enabled = true
	words.fit_content = true
	words.scroll_active = false
	words.text = text
	words.add_theme_font_size_override("normal_font_size", points)
	words.add_theme_constant_override("line_separation", spacing)
	words.add_theme_color_override("default_color", Palette.TEXT)
	return words


## A year and what happened in it, line by line.
func _years(rows: Array) -> Control:
	var table := VBoxContainer.new()
	table.add_theme_constant_override("separation", 7)
	for row: Dictionary in rows:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 12)
		var year := Palette.label(ChronicleText.year_short(int(row["tick"])), Palette.FONT_BODY, Palette.TEXT_MUTED)
		year.custom_minimum_size.x = 78
		year.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		year.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		line.add_child(year)
		var text := Palette.label(row["text"], Palette.FONT_BODY, Palette.TEXT)
		text.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(text)
		table.add_child(line)
	return table


## Names to go to: a row for each, with a face or arms, and what they are here.
func _add_links(box: VBoxContainer, links: Array, from: int) -> void:
	for link: Dictionary in links.slice(from, from + LINKS_AT_ONCE):
		var id: StringName = link["id"]
		box.add_child(link_row(link, func():
			if link.has("focus"):
				led.emit(link["focus"])
			else:
				followed.emit(id)))
	var left := links.size() - from - LINKS_AT_ONCE
	if left <= 0:
		return
	var more := Button.new()
	more.text = "ほか%d件" % left
	Palette.style_action(more, false)
	more.pressed.connect(func():
		more.queue_free()
		_add_links(box, links, from + LINKS_AT_ONCE))
	box.add_child(more)


## A name in a row of its own, with a face or arms before it: on the sheet, and in
## the list a search gives. With `tall`, what is said under the name has two lines.
## Where it says it leads is kept on it as `leads_to`, for test_links to hold
## against where pressing it does.
static func link_row(link: Dictionary, on_pressed: Callable) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size.y = Palette.TOUCH_MIN + (30 if link.get("tall", false) else 0)
	for state: String in ["normal", "hover", "pressed", "focus"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color(Palette.PANEL_RAISED, 0.75) if state != "pressed" else Palette.PANEL_RAISED.lightened(0.12)
		style.set_corner_radius_all(8)
		button.add_theme_stylebox_override(state, style)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	row.offset_top = 4
	row.offset_bottom = -4
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(row)
	var id: StringName = link["id"]
	button.set_meta(&"leads_to", link.get("focus", id))
	var org := GameState.get_organization(id)
	var picture: Control = null
	if GameState.get_person(id) != null:
		picture = PortraitIcon.make(id, 52)
	elif org != null and org.kind == Organization.OrgKind.HOUSE:
		picture = CrestIcon.make(id, 42)
	elif org != null:
		picture = GlyphIcon.make(KIND_GLYPHS.get(org.kind, &"people"), Heraldry.of_org(org), 36)
	elif Doctrines.get_doctrine(id) != null:
		picture = GlyphIcon.make(&"scroll", Palette.ACCENT_SOFT.lightened(0.2), 36)
	elif GameState.world.settlements.has(id):
		picture = GlyphIcon.make(&"tower", Palette.HOUSE, 32)
	if picture != null:
		picture.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(picture)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 0)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(words)
	for line: Array in [[link["text"], Palette.FONT_BODY, Palette.TEXT],
			[link.get("sub", ""), Palette.FONT_CAPTION, Palette.TEXT_MUTED.lightened(0.1)]]:
		if line[0] == "":
			continue
		var label := Palette.label(line[0], line[1], line[2])
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if link.get("tall", false) and line[1] == Palette.FONT_CAPTION:
			label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
			label.max_lines_visible = 2
			label.custom_minimum_size.y = 54
		words.add_child(label)
	var arrow := Palette.label("›", Palette.FONT_HEAD, Palette.TEXT_DIM.lightened(0.2))
	arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(arrow)
	button.pressed.connect(on_pressed)
	return button


## One ground of a family's rank: what it is, and which way and how far it pulls.
static func _bar(bar: Dictionary, most: float) -> Control:
	var value := float(bar["value"])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var label := Palette.label(bar["label"], Palette.FONT_BODY, Palette.TEXT)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_stretch_ratio = 1.5
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(label)
	var gauge := Control.new()
	gauge.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gauge.custom_minimum_size.y = 28
	gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gauge.draw.connect(func():
		var lane := Rect2(0, gauge.size.y * 0.5 - 5.0, gauge.size.x, 10.0)
		gauge.draw_rect(lane, Color(Palette.LINE, 0.6))
		var share := clampf(absf(value) / maxf(most, 0.01), 0.02, 1.0)
		gauge.draw_rect(Rect2(lane.position, Vector2(lane.size.x * share, lane.size.y)),
			Palette.DANGER if value < 0.0 else Palette.ACCENT))
	row.add_child(gauge)
	var number := Palette.label(bar.get("text", "%s%.2f" % ["＋" if value >= 0.0 else "－", absf(value)]),
		Palette.FONT_CAPTION, Palette.DANGER.lightened(0.2) if value < 0.0 else Palette.TEXT_MUTED.lightened(0.15))
	number.custom_minimum_size.x = 64
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(number)
	return row


# -------------------------------------------------------------------- its height

func set_stage(to: int) -> void:
	stage = clampi(to, Stage.PEEK, Stage.FULL)
	_dress_for_stage()
	if _settling != null:
		_settling.kill()
	if is_inside_tree() and is_visible_in_tree():
		_settling = create_tween()
		_settling.tween_property(self, "offset_top", -_height_of(stage), 0.2) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		_fit()
	stage_changed.emit(stage)


## Low down there is room for who it is and the first lines; the family and what
## can be done come with the height.
func _dress_for_stage() -> void:
	_kin_row.visible = stage != Stage.PEEK and _kin.get_child_count() > 0
	_actions.visible = stage != Stage.PEEK and _actions.get_child_count() > 0
	_raise.queue_redraw()


## How much of the chart it hides when it has settled.
func covered() -> float:
	return _height_of(stage) if visible else 0.0


func _height_of(which: int) -> float:
	var host := get_parent_control().size.y if get_parent_control() != null else 1200.0
	var most := maxf(PEEK_HEIGHT, host - headroom)
	match which:
		Stage.PEEK:
			return minf(PEEK_HEIGHT, most)
		Stage.HALF:
			return clampf(host * HALF_SHARE, PEEK_HEIGHT, most)
	return most


func _fit() -> void:
	if _pulled or (_settling != null and _settling.is_running()):
		return
	offset_left = 0.0
	offset_right = 0.0
	offset_bottom = 0.0
	offset_top = -_height_of(stage)


## The head is what the sheet is pulled by. On a phone from the touches alone,
## with a mouse from the mouse (see Touch).
func _on_head_input(event: InputEvent) -> void:
	if Touch.is_emulated(event):
		return
	if event is InputEventScreenTouch or (event is InputEventMouseButton
			and event.button_index == MOUSE_BUTTON_LEFT):
		if event.pressed:
			_pull_height = -offset_top
			_pull_speed = 0.0
			if _settling != null:
				_settling.kill()
		elif _pulled:
			_let_go()
	elif event is InputEventScreenDrag:
		_pull(event.relative.y, event.velocity.y)
	elif event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_pull(event.relative.y, event.velocity.y)


func _pull(by: float, speed: float) -> void:
	_pull_height -= by
	_pull_speed = lerpf(_pull_speed, speed, 0.5)
	if not _pulled and absf(_pull_height + offset_top) < Touch.SLOP:
		return
	_pulled = true
	offset_top = -clampf(_pull_height, 80.0, _height_of(Stage.FULL))


func _let_go() -> void:
	_pulled = false
	var height := -offset_top
	var to := Stage.PEEK
	if absf(_pull_speed) > THROWN:
		# Thrown: the next height that way from where it was let go.
		if _pull_speed < 0.0:
			to = Stage.HALF if height < _height_of(Stage.HALF) else Stage.FULL
		elif height > _height_of(Stage.HALF):
			to = Stage.HALF
		elif height < _height_of(Stage.PEEK):
			close()
			return
	else:
		if height < _height_of(Stage.PEEK) * 0.6:
			close()
			return
		for which: int in [Stage.HALF, Stage.FULL]:
			if absf(_height_of(which) - height) < absf(_height_of(to) - height):
				to = which
	set_stage(to)
