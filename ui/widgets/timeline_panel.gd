class_name TimelinePanel
extends VBoxContainer

## The 年表 page of the chronicle: how much of history to look at, the canvas it
## is drawn on, and at the foot either the numbers to choose from or — once a
## band is touched — what that band was and where it leads.

## Goes to whatever a band names (see ObservationShell.reveal).
signal followed(target: Variant)

const SPANS := [["全史", 0], ["百年", 100], ["今", TimelineCanvas.LATELY]]
## A century of five-yearly samples, for the little lines.
const LATELY := 21

var canvas: TimelineCanvas
var _spans: Array[Button] = []
var _years: Label
var _cards: Array[StatCard] = []
var _stats: HBoxContainer
var _record: PanelContainer
## What the card at the foot was made for, and the lines of it that go on
## changing while a band is still being lived.
var _record_of: Array = []
var _record_title: Label
var _record_detail: Label
var _chapters_at := -1


func _init() -> void:
	add_theme_constant_override("separation", 6)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	for i in SPANS.size():
		var button := Button.new()
		button.text = SPANS[i][0]
		button.focus_mode = Control.FOCUS_NONE
		button.toggle_mode = true
		button.custom_minimum_size = Vector2(104, Palette.TOUCH_MIN)
		button.add_theme_font_size_override("font_size", Palette.FONT_BODY)
		button.pressed.connect(_on_span.bind(i))
		bar.add_child(button)
		_spans.append(button)
	_years = Palette.label("", Palette.FONT_BODY, Palette.TEXT)
	_years.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_years.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_years.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(_years)
	add_child(bar)

	canvas = TimelineCanvas.new()
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.band_tapped.connect(choose)
	canvas.view_changed.connect(_sync_view)
	add_child(canvas)

	_stats = HBoxContainer.new()
	_stats.add_theme_constant_override("separation", 6)
	for i in TimelineCanvas.SERIES.size():
		var entry: Dictionary = TimelineCanvas.SERIES[i]
		var card := StatCard.new()
		card.words = entry.get("short", entry["label"])
		card.glyph = entry["glyph"]
		card.ink = entry["colour"]
		card.pressed.connect(_on_series.bind(i))
		_stats.add_child(card)
		_cards.append(card)
	add_child(_stats)
	_record = PanelContainer.new()
	_record.visible = false
	add_child(_record)
	_on_series(0)


## Reads history again and draws it. The chapter names come a frame later: they
## are the one part that takes long enough to be felt.
func refresh() -> void:
	canvas.show_history(Timeline.read())
	_sync_cards()
	_sync_record()
	_sync_view()
	if _chapters_at != EraBook.current_index() or canvas.chapters.is_empty():
		_chapters_at = EraBook.current_index()
		_read_chapters.call_deferred()


func _read_chapters() -> void:
	await get_tree().process_frame
	# Of a long world just opened, a little a frame.
	while is_inside_tree() and not EraBook.names_ready(Time.get_ticks_usec() + int(SimClock.FRAME_BUDGET_USEC * 0.5)):
		await get_tree().process_frame
	if is_inside_tree():
		var named: Array = []
		for i in range(EraBook.current_index(), -1, -1):
			named.append(EraBook.heading(i))
		canvas.chapters = named


## For another world: nothing of the last one stays chosen.
func start_over() -> void:
	canvas.chosen = {}
	canvas.chapters = []
	canvas._span = 0
	canvas._read_at = -1
	_chapters_at = -1


func choose(band: Dictionary) -> void:
	canvas.chosen = {} if band.is_empty() or is_same(band, canvas.chosen) else band
	_sync_record()
	canvas.keep_chosen_in_sight()


## Opens the page on the band an event began, if there is one.
func choose_event(event_id: StringName, group: StringName = &"") -> void:
	var band := canvas.band_from(event_id, group)
	if band.is_empty():
		return
	canvas.chosen = band
	_sync_record()
	var box := canvas._box_of(band)
	if box.end.x < 0.0 or box.position.x > canvas.size.x or box.size.x < 8.0:
		canvas.bring_to(band)
	canvas.keep_chosen_in_sight()


# ------------------------------------------------------------------- the foot

func _on_series(index: int) -> void:
	canvas.series = TimelineCanvas.SERIES[index]
	for i in _cards.size():
		_cards[i].choose(i == index)


func _sync_cards() -> void:
	var world := GameState.world
	var present := {&"population": world.global_population, &"unrest": world.global_unrest,
		&"wealth": world.global_wealth, &"threat": world.global_monster_threat_level,
		&"faith": world.faith_concentration, &"trade": world.trade_volume}
	var counts := Timeline.noble_counts()
	present[&"noble"] = counts.back().y if not counts.is_empty() else 0
	for i in _cards.size():
		var entry: Dictionary = TimelineCanvas.SERIES[i]
		var value := float(present[entry["id"]])
		_cards[i].amount = TimelineCanvas.spell(entry, value)
		var lately := PackedFloat32Array()
		var column: int = entry["column"]
		if column < 0:
			for k in LATELY:
				lately.append(_nobles_at(counts, SimClock.current_tick - (LATELY - 1 - k) * Annals.FIRST_STRIDE))
		else:
			for row: Array in world.annals.slice(-LATELY):
				lately.append(row[column])
			lately.append(value)
		_cards[i].show_series(lately, 0.3 if bool(entry.get("share", false)) else (4.0 if column < 0
			else maxf(1.0, value * 0.25)))


static func _nobles_at(counts: Array[Vector2i], tick: int) -> int:
	var out := 0
	for step in counts:
		if step.x > tick:
			break
		out = step.y
	return out


## What the chosen band was, in the place of the numbers. History is read again
## every year; the card is only made again for another band, so that a finger on
## one of its buttons finds it still there when it is lifted.
func _sync_record() -> void:
	var band := canvas.chosen
	_record.visible = not band.is_empty()
	_stats.visible = band.is_empty()
	var fought: bool = band.has("war") and int(band["end"]) < 0
	var made_for: Array = [] if band.is_empty() else [band["event"], band["group"], band["subject"], band["colour"], fought]
	if made_for == _record_of:
		if not band.is_empty():
			_record_title.text = band["title"]
			_record_detail.text = band["detail"]
		return
	_record_of = made_for
	for child in _record.get_children():
		_record.remove_child(child)
		child.queue_free()
	if band.is_empty():
		return
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.PANEL
	box.border_color = band["colour"]
	box.border_width_left = 5
	box.set_corner_radius_all(10)
	box.content_margin_left = 14
	box.content_margin_right = 12
	box.content_margin_top = 10
	box.content_margin_bottom = 12
	_record.add_theme_stylebox_override("panel", box)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	_record.add_child(rows)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	var subject: StringName = band["subject"]
	if GameState.get_person(subject) != null:
		head.add_child(PortraitIcon.make(subject, 72))
	elif band.has("glyph"):
		head.add_child(GlyphIcon.make(band["glyph"], band["colour"], 40))
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 2)
	var title := Palette.label(band["title"], Palette.FONT_TITLE, Palette.TEXT)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(title)
	_record_title = title
	var detail := Palette.label(band["detail"], Palette.FONT_BODY, Palette.TEXT_MUTED)
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	words.add_child(detail)
	_record_detail = detail
	head.add_child(words)
	var close := Button.new()
	close.text = "✕"
	close.flat = true
	close.focus_mode = Control.FOCUS_NONE
	close.custom_minimum_size = Vector2(Palette.TOUCH_MIN, Palette.TOUCH_MIN)
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.add_theme_font_size_override("font_size", Palette.FONT_TITLE)
	close.pressed.connect(choose.bind({}))
	head.add_child(close)
	rows.add_child(head)

	var leads := HBoxContainer.new()
	leads.add_theme_constant_override("separation", 10)
	var ways: Array[Array] = []
	if band.has("war"):
		ways.append(["事件で見る", {"tab": "incidents", "war": band["war"], "event": band["event"]}])
	elif subject != &"":
		for way in Ways.of(subject, "chronicle").slice(0, 2):
			ways.append([way["text"], way["focus"]])
	if HistoryLog.find_event(band["event"]) != null:
		ways.append(["この頃の記事", {"tab": "chronicle", "event": band["event"]}])
	for i in ways.size():
		_lead(leads, ways[i][0], ways[i][1], i == 0)
	rows.add_child(leads)


func _lead(row: HBoxContainer, text: String, target: Variant, primary: bool) -> void:
	var button := Button.new()
	button.text = text
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Palette.style_action(button, primary)
	button.pressed.connect(func(): followed.emit(target))
	row.add_child(button)


# -------------------------------------------------------------------- the view

func _on_span(index: int) -> void:
	if index == SPANS.size() - 1:
		canvas.show_now()
	else:
		canvas.show_years(SPANS[index][1])
	_sync_view()


func _sync_view() -> void:
	var shown := canvas.years_shown()
	_years.text = "%d〜%d年" % [shown.x, shown.y]
	# In a young world two of them come to the same view; the one lit is the one
	# that was asked for, until the reader goes somewhere by hand.
	var asked := canvas.span()
	if asked < 0:
		asked = 0 if canvas.shows_all() else (100 if absi(shown.y - shown.x - 100) <= 4 else -1)
	for i in SPANS.size():
		Palette.style_chip(_spans[i], SPANS[i][1] == asked)
