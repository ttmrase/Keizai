class_name SeekOverlay
extends Control

## What the reader sees while the clock runs ahead: the year climbing, the last
## thing that went by, how much of the century has been spent — and nothing of
## the world, which is changing too fast to be drawn and is not drawn.
##
## A touch anywhere stops it, on the way down rather than on release, because
## the clock is running. The row at the foot changes what it is running to.

## The reader has chosen another target while running.
signal target_chosen(id: StringName)

## How long the glass stays deaf after a seek ends by itself. A finger already
## coming down to stop it must not land on the headline, the dock or the card
## that has just appeared under it.
const SETTLE_SECONDS := 0.35

var _year: Label
var _season: Label
var _century: Control
var _aim: Label
var _news: HBoxContainer
var _news_icon: GlyphIcon
var _news_text: Label
var _pills: HBoxContainer
var _shown_tick := -1
var _middle: Control
var _foot: Control
var _settle_left := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	set_process(false)

	var middle := VBoxContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	middle.offset_left = 40
	middle.offset_right = -40
	middle.offset_bottom = -170
	middle.alignment = BoxContainer.ALIGNMENT_CENTER
	middle.add_theme_constant_override("separation", 6)
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(middle)
	_middle = middle

	_aim = _line(middle, "", Palette.FONT_TITLE, Palette.ACCENT)
	_year = _line(middle, "", 120, Palette.TEXT)
	_season = _line(middle, "", Palette.FONT_HEAD, Palette.TEXT_MUTED)
	_century = Control.new()
	_century.custom_minimum_size = Vector2(440, 50)
	_century.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_century.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_century.draw.connect(_draw_century)
	middle.add_child(_century)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 28)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	middle.add_child(gap)

	# The headline keeps the same height whatever it says, so the year above it
	# does not jump while it is being read.
	_news = HBoxContainer.new()
	_news.custom_minimum_size = Vector2(0, 92)
	_news.add_theme_constant_override("separation", 12)
	_news.mouse_filter = Control.MOUSE_FILTER_IGNORE
	middle.add_child(_news)
	_news_icon = GlyphIcon.make(&"scroll", Palette.TEXT_DIM, 30)
	_news_icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_news_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_news.add_child(_news_icon)
	_news_text = Palette.label("", Palette.FONT_BODY, Palette.TEXT_MUTED)
	_news_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_news_text.max_lines_visible = 3
	_news_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_news_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_news_text.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_news.add_child(_news_text)

	var foot := VBoxContainer.new()
	foot.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	foot.offset_left = 24
	foot.offset_right = -24
	foot.offset_top = -170
	foot.offset_bottom = -24
	foot.alignment = BoxContainer.ALIGNMENT_END
	foot.add_theme_constant_override("separation", 22)
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(foot)
	_foot = foot
	_line(foot, "タップで止める", Palette.FONT_TITLE, Palette.TEXT)
	_pills = HBoxContainer.new()
	_pills.add_theme_constant_override("separation", 8)
	_pills.mouse_filter = Control.MOUSE_FILTER_IGNORE
	foot.add_child(_pills)
	for target: Dictionary in NewsFeed.SEEK_TARGETS:
		var pill := Button.new()
		pill.text = target["label"]
		pill.toggle_mode = true
		pill.focus_mode = Control.FOCUS_NONE
		pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pill.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		pill.add_theme_font_size_override("font_size", Palette.FONT_BODY)
		pill.pressed.connect(func(): target_chosen.emit(target["id"]))
		_pills.add_child(pill)


func _line(host: Control, text: String, font_size: int, colour: Color) -> Label:
	var label := Palette.label(text, font_size, colour)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.add_child(label)
	return label


func begin() -> void:
	visible = true
	_middle.visible = true
	_foot.visible = true
	_settle_left = 0.0
	queue_redraw()
	_news.modulate.a = 0.0
	_shown_tick = -1
	sync_target()
	_show_time()
	set_process(true)


## Out of the way at once. With `settle`, it goes on taking touches for a moment
## after it can no longer be seen.
func finish(settle: bool) -> void:
	_middle.visible = false
	_foot.visible = false
	_settle_left = SETTLE_SECONDS if settle else 0.0
	visible = settle
	set_process(settle)
	queue_redraw()


## Whether a seek has ended by itself too lately for a touch to be about
## anything else.
func settling() -> bool:
	return _settle_left > 0.0


## What the clock is running to, on the heading and on the row at the foot.
func sync_target() -> void:
	var aim := NewsFeed.seek_target_named(SimClock.seek_target)
	_aim.text = aim["running"]
	for i in _pills.get_child_count():
		var target: Dictionary = NewsFeed.SEEK_TARGETS[i]
		var pill: Button = _pills.get_child(i)
		Palette.style_pill(pill, target["id"] == aim["id"])
		# Nothing foretold, nothing to run to.
		pill.disabled = target["id"] == &"oracle" and Oracle.prophecies.is_empty()
		pill.modulate.a = 0.4 if pill.disabled else 1.0
		# A touch on a choice that is none is a touch on the glass: it stops.
		pill.mouse_filter = MOUSE_FILTER_IGNORE if pill.disabled else MOUSE_FILTER_STOP


## The last thing that went by on the way.
func show_headline(item: Dictionary) -> void:
	_news.modulate.a = 1.0
	_news_icon.glyph = item["glyph"]
	_news_icon.colour = item["colour"]
	_news_text.text = "%d年　%s\n%s" % [item["year"], item["label"],
		String(item["text"]).replace("\n", "　")]


func _process(delta: float) -> void:
	if settling():
		# The frame that brings the world back is a long one. It counts as an
		# ordinary frame, so that what it shows has been seen before it can be hit.
		_settle_left -= minf(delta, 1.0 / 30.0)
		if not settling():
			finish(false)
		return
	if SimClock.current_tick != _shown_tick:
		_show_time()


func _show_time() -> void:
	_shown_tick = SimClock.current_tick
	_year.text = "%d年" % SimClock.year()
	_season.text = SimClock.format_tick(_shown_tick).trim_prefix(_year.text)
	_century.queue_redraw()


func _gui_input(event: InputEvent) -> void:
	# The click alone, as everywhere: a finger arrives as a touch and a click.
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		SimClock.end_seek("cancelled")


func _draw() -> void:
	if settling():
		return
	# Over the whole glass, the margins kept for the phone's bars included.
	draw_rect(Rect2(-global_position, get_viewport_rect().size), Palette.BG)


## The century, filling: how far this can run before it gives up and says so.
func _draw_century() -> void:
	var spent := clampf(float(SimClock.current_tick - SimClock.seek_from_tick)
		/ maxf(1.0, float(SimClock.seek_limit_tick - SimClock.seek_from_tick)), 0.0, 1.0)
	var room := _century.size
	_century.draw_rect(Rect2(0, room.y - 14, room.x, 5), Palette.PANEL_RAISED)
	_century.draw_rect(Rect2(0, room.y - 14, room.x * spent, 5), Palette.ACCENT)
