class_name TimelineCanvas
extends PannableCanvas

## 年表 drawn: every band of history on one line of years, and under it, on the
## same line, one of the numbers history does not record — so that a plague's
## years run straight down into the hollow they left in the population.
##
## Only time is zoomed. The rows keep the height a finger and a name need, and
## when there are more of them than fit, they are dragged up and down under the
## ruler at the top and the graph at the bottom, which stay.
##
## In world coordinates x is the tick and view_zoom is pixels to a tick; y is
## never scaled, so to_screen() is not to be used for it.

## A band was touched, or — with {} — the ground beside them.
signal band_tapped(band: Dictionary)
## What part of history is in view changed.
signal view_changed

const PAD := 12.0
const RULER := 64.0
const GRAPH := 180.0
const CAPTION := 26.0
const ROW := {&"state": 36.0, &"rule": 28.0, &"war": 28.0, &"calamity": 32.0, &"faith": 26.0,
	&"creed": 26.0, &"great": 26.0, &"noble": 26.0}
const GAP := 3.0
## Narrower than this a band is drawn this wide anyway: a war of six years is
## three pixels of a millennium.
const LEAST_WIDTH := 5.0
## How far beside a band a finger may land and still mean it, and how far above
## or below: the rows are lower than a finger is wide.
const REACH := 22.0
const REACH_ROWS := 12.0
## How many years 今 shows.
const LATELY := 30
const YEAR_STEPS: Array[int] = [1, 2, 5, 10, 20, 50, 100, 200, 500]
const LEAST_STEP := 78.0
const YEAR := SimConfig.TICKS_PER_YEAR

## The numbers under the bands. `share` ones run from nothing to all.
const SERIES := [
	{"id": &"population", "label": "人口", "glyph": &"people", "column": Annals.POPULATION, "colour": Color("6fa8c8")},
	{"id": &"noble", "label": "貴族家", "glyph": &"banner", "column": -1, "colour": Color("c8926f")},
	{"id": &"unrest", "label": "不満", "glyph": &"unrest", "column": Annals.UNREST, "colour": Color("d9705f"), "share": true},
	{"id": &"wealth", "label": "富", "glyph": &"gem", "column": Annals.WEALTH, "colour": Color("d4a748")},
	{"id": &"threat", "label": "魔物", "glyph": &"claw", "column": Annals.THREAT, "colour": Color("a58fd0"), "share": true},
	{"id": &"faith", "label": "信仰の偏り", "short": "信仰", "glyph": &"altar", "column": Annals.FAITH,
		"colour": Color("d0b48f"), "share": true},
	{"id": &"trade", "label": "交易", "glyph": &"cart", "column": Annals.TRADE, "colour": Color("e0c27a")},
]

var now := 0
var bands: Array[Dictionary] = []
## The history book's chapters, for the strip on the ruler. Given by whoever
## owns this, since writing them is not cheap.
var chapters: Array = []:
	set(value):
		chapters = value
		queue_redraw()
var series: Dictionary = SERIES[0]:
	set(value):
		series = value
		queue_redraw()
## The band that is chosen, or {}.
var chosen: Dictionary = {}:
	set(value):
		chosen = value
		queue_redraw()

var _lanes: Dictionary = {}
## The top of each row, in rows' own coordinates: "group/lane" -> y.
var _row_at: Dictionary[String, float] = {}
var _captions: Array[Array] = []      # [y, text]
var _rows_height := 0.0
var _calamities: Array[Array] = []
var _nobles: Array[Vector2i] = []
## The season the graph is being read at, or -1.
var _read_at := -1
## What the view was last asked to show, so that it still shows it when the
## screen changes size or a year passes: years across, 0 for all of history,
## -1 once the reader has moved it.
var _span := 0
var _widths: Dictionary[String, float] = {}
var _last_seen := Vector2(-1, -1)


func _init() -> void:
	clip_contents = true
	max_zoom = 18.0


func _ready() -> void:
	canvas_tapped.connect(_on_tapped)
	resized.connect(_on_resized)


## Takes a new reading of history. Whoever was looking at the present goes on
## looking at it.
func show_history(reading: Dictionary) -> void:
	var at_present := _right_tick() >= now - YEAR
	now = reading["now"]
	bands.assign(reading["bands"])
	_lanes = reading["lanes"]
	_calamities = Timeline.calamity_spans()
	_nobles = Timeline.noble_counts()
	_lay_out()
	if not chosen.is_empty():
		chosen = band_from(chosen["event"], chosen["group"])
	if _span >= 0:
		show_years(_span)
	elif at_present:
		view_offset.x = size.x - PAD - now * view_zoom
	_settle_zoom()
	queue_redraw()


## The band that begins with an event, or {}.
func band_from(event_id: StringName, group: StringName = &"") -> Dictionary:
	for band in bands:
		if band["event"] == event_id and (group == &"" or band["group"] == group):
			return band
	return {}


func _lay_out() -> void:
	_row_at.clear()
	_captions.clear()
	var y := 4.0
	for group: StringName in Timeline.GROUPS:
		var lanes := int(_lanes.get(group, 0))
		if lanes == 0 or group == &"rule":
			continue
		_captions.append([y, "国と、それを統べた家" if group == &"state" else Timeline.GROUP_LABELS[group]])
		y += CAPTION
		for lane in lanes:
			_row_at["%s/%d" % [group, lane]] = y
			y += float(ROW[group]) + GAP
			# Who reigned stands directly under what they reigned over.
			if group == &"state":
				_row_at["rule/%d" % lane] = y
				y += float(ROW[&"rule"]) + GAP * 2.0
		y += 6.0
	_rows_height = y


# ===================================================================== the view

func x_of(tick: float) -> float:
	return tick * view_zoom + view_offset.x


func tick_at(x: float) -> float:
	return (x - view_offset.x) / maxf(0.0001, view_zoom)


func _right_tick() -> float:
	return tick_at(size.x - PAD)


## The years in view.
func years_shown() -> Vector2i:
	return Vector2i(ChronicleText.year_of(int(clampf(tick_at(0), 0, now))),
		ChronicleText.year_of(int(clampf(tick_at(size.x), 0, now))))


func shows_all() -> bool:
	return view_zoom <= min_zoom * 1.01


## The years last asked for and still shown: 0 for all of them, -1 once the
## reader has moved the view.
func span() -> int:
	return _span


## Shows this many years, or all of them for 0. The latest ones, unless the
## reader was looking at some others.
func show_years(years: int) -> void:
	if size.x <= 0.0:
		_span = years
		return
	var middle := tick_at(size.x * 0.5)
	var anywhere := _span < 0 and not shows_all()
	_settle_zoom()
	view_zoom = min_zoom if years == 0 else clampf((size.x - PAD * 2.0) / (years * YEAR), min_zoom, max_zoom)
	if anywhere and years > 0:
		view_offset.x = size.x * 0.5 - middle * view_zoom
		_span = -1
	else:
		view_offset.x = size.x - PAD - now * view_zoom
		_span = years
	_stop()
	_clamp_view()
	queue_redraw()


## The latest years, close to, wherever the reader was.
func show_now() -> void:
	_span = LATELY
	show_years(LATELY)


## Brings a band into view without changing how close it is looked at, unless it
## is too small to be seen.
func bring_to(band: Dictionary) -> void:
	_span = -1
	var end: int = band["end"] if int(band["end"]) >= 0 else now
	var length := maxf(1.0, end - int(band["start"]))
	view_zoom = clampf(view_zoom, minf(max_zoom, 60.0 / length), max_zoom)
	view_offset.x = size.x * 0.5 - (int(band["start"]) + minf(length, size.x / view_zoom) * 0.5) * view_zoom
	var top := _top_of(band)
	view_offset.y = _rows_space() * 0.4 - top
	_stop()
	_clamp_view()
	queue_redraw()


## Moves the rows no further than it takes for the chosen band to stand clear of
## the ruler, the graph and the tab that names what is below.
func keep_chosen_in_sight() -> void:
	if chosen.is_empty() or size.y <= 0.0:
		return
	var top := _top_of(chosen)
	var height: float = ROW[chosen["group"]]
	view_offset.y = maxf(minf(view_offset.y, _rows_space() - 34.0 - top - height), -top + CAPTION + 4.0)
	_clamp_view()
	queue_redraw()


func _stop() -> void:
	_fling = Vector2.ZERO


func _rows_space() -> float:
	return size.y - RULER - GRAPH


func _settle_zoom() -> void:
	# A world a few years old is not stretched until a season is a hand wide.
	min_zoom = maxf(0.01, (size.x - PAD * 2.0) / maxf(now, 10.0 * YEAR))
	max_zoom = maxf(max_zoom, min_zoom)
	view_zoom = clampf(view_zoom, min_zoom, max_zoom)


## Called at the head of every drawing, because a glide moves the view without
## asking anybody.
func _clamp_view() -> void:
	var length := now * view_zoom
	var room := size.x - PAD * 2.0
	if length <= room:
		view_offset.x = PAD
	else:
		view_offset.x = clampf(view_offset.x, size.x - PAD - length, PAD)
	view_offset.y = clampf(view_offset.y, minf(0.0, _rows_space() - _rows_height), 0.0)


## Pinching stretches time and nothing else.
func set_zoom_about(new_zoom: float, screen_anchor: Vector2) -> void:
	var y := view_offset.y
	super(new_zoom, screen_anchor)
	view_offset.y = y
	_span = -1


func _pan_by(delta: Vector2) -> void:
	super(delta)
	_span = -1


func _on_resized() -> void:
	_settle_zoom()
	if _span >= 0:
		show_years(_span)
	# The card of a chosen band is taller than what it takes the place of.
	keep_chosen_in_sight()
	queue_redraw()


# ===================================================================== touching

func _on_tapped(world_position: Vector2) -> void:
	var at := to_screen(world_position)
	if at.y >= size.y - GRAPH:
		var tick := int(clampf(tick_at(at.x), 0, now))
		_read_at = -1 if _read_at >= 0 and absf(x_of(_read_at) - at.x) < REACH else tick
		queue_redraw()
		return
	band_tapped.emit(band_at(at) if at.y > RULER else {})


## The band under a finger: the one it is on, or else the nearest within reach,
## one in the finger's own row before one in the next.
func band_at(at: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_miss := INF
	for band in bands:
		var box := _box_of(band)
		var beside := maxf(0.0, maxf(box.position.x - at.x, at.x - box.end.x))
		var over := maxf(0.0, maxf(box.position.y - at.y, at.y - box.end.y))
		if beside > REACH or over > REACH_ROWS:
			continue
		var miss := beside + over * 2.0
		if miss < best_miss:
			best = band
			best_miss = miss
	return best


func _top_of(band: Dictionary) -> float:
	return _row_at.get("%s/%d" % [band["group"], band["lane"]], 0.0)


## Where a band is on the screen.
func _box_of(band: Dictionary) -> Rect2:
	var from := x_of(band["start"])
	var to := x_of(band["end"] if int(band["end"]) >= 0 else now)
	var height: float = ROW[band["group"]]
	var top := RULER + view_offset.y + _top_of(band)
	if band.has("glyph"):
		# A mark as well as a stretch of time: never narrower than the mark.
		var wide := maxf(to - from, height)
		return Rect2(from if to - from >= height else (from + to - wide) * 0.5, top, wide, height)
	# What has only just begun is drawn up to the present, not past it.
	return Rect2(minf(from, x_of(now) - LEAST_WIDTH), top, maxf(LEAST_WIDTH, to - from), height)


# ====================================================================== drawing

func _draw() -> void:
	_clamp_view()
	draw_rect(Rect2(Vector2.ZERO, size), Color("171410"))
	var step := _year_step()
	_draw_years(step)
	_draw_calamities(RULER, size.y, 0.07)
	for band in bands:
		if not is_same(band, chosen):
			_draw_band(band)
	if not chosen.is_empty():
		_draw_band(chosen)
	_draw_captions()
	_draw_narrow_states()
	_draw_beginning()
	_draw_what_is_below()
	_draw_ruler(step)
	_draw_graph()
	var seen := Vector2(view_offset.x, view_zoom)
	if seen != _last_seen:
		_last_seen = seen
		view_changed.emit.call_deferred()


func _year_step() -> int:
	for step in YEAR_STEPS:
		if step * YEAR * view_zoom >= LEAST_STEP:
			return step
	return YEAR_STEPS.back()


func _draw_years(step: int) -> void:
	for x: float in _marks(step).values():
		draw_line(Vector2(x, RULER), Vector2(x, size.y), Color(1, 1, 1, 0.05), 1.0)


## year -> x, of the ruled years in view.
func _marks(step: int) -> Dictionary[int, float]:
	var out: Dictionary[int, float] = {}
	var year := maxi(0, floori(tick_at(0) / YEAR / step) * step)
	while year * YEAR <= now and x_of(year * YEAR) <= size.x:
		out[year] = x_of(year * YEAR)
		year += step
	return out


func _draw_calamities(top: float, bottom: float, strength: float) -> void:
	for span in _calamities:
		var from := x_of(span[0])
		var to := maxf(from + 2.0, x_of(mini(span[1], now)))
		if to < 0.0 or from > size.x:
			continue
		draw_rect(Rect2(from, top, to - from, bottom - top),
			Color(Palette.GOOD if span[2] else Palette.DANGER, strength))


func _draw_band(band: Dictionary) -> void:
	var box := _box_of(band)
	if box.end.x < 0.0 or box.position.x > size.x or box.end.y < RULER or box.position.y > size.y - GRAPH:
		return
	var is_chosen := is_same(band, chosen)
	var ink: Color = band["colour"]
	var paled := not chosen.is_empty() and not is_chosen
	# Deep enough that one ink reads on every one of them.
	var fill := ink.darkened(0.38).lerp(Color("171410"), 0.55 if paled else 0.0)
	var group: StringName = band["group"]
	if band.get("lighter", false):
		# One state after another is often of one colour.
		fill = fill.lightened(0.05 if paled else 0.16)
	if group == &"great":
		# A life, not a reign: a line with its name on it.
		fill = Color("3b3120").lerp(Color("171410"), 0.5 if paled else 0.0)
	if band.has("glyph") and int(band["end"]) == int(band["start"]):
		Glyph.draw(self, band["glyph"], box.get_center(), box.size.y * 0.78, ink if not paled else Color(ink, 0.4))
	else:
		var seen := box.intersection(Rect2(-8, 0, size.x + 16, size.y))
		draw_rect(seen, fill)
		draw_rect(Rect2(seen.position, Vector2(seen.size.x, 3.0)), Color(ink, 0.35 if paled else 0.95))
		_draw_inside(band, box, paled)
		_draw_name(band, box, paled)
	if is_chosen:
		draw_rect(box.grow(2.0), Palette.TEXT, false, 2.0)


## What divides a band: a change of ruler, of form, of regime.
func _draw_inside(band: Dictionary, box: Rect2, paled: bool) -> void:
	var line := Color(0, 0, 0, 0.45)
	for segment: Dictionary in band.get("segments", []):
		if int(segment["start"]) > int(band["start"]):
			var x := x_of(segment["start"])
			draw_line(Vector2(x, box.position.y + 3), Vector2(x, box.end.y), line, 2.0)
	for mark: Dictionary in band["marks"]:
		if int(mark["tick"]) <= int(band["start"]):
			continue
		var x := x_of(mark["tick"])
		if band["group"] == &"state":
			draw_colored_polygon(PackedVector2Array([Vector2(x - 7, box.position.y), Vector2(x + 7, box.position.y),
				Vector2(x, box.position.y + 10)]), Color(Palette.TEXT, 0.4 if paled else 0.95))
		else:
			draw_line(Vector2(x, box.position.y + 3), Vector2(x, box.end.y), line, 2.0)
	if box.position.x > 0.0:
		draw_line(box.position, Vector2(box.position.x, box.end.y), Color("171410"),
			4.0 if band["group"] == &"state" else 1.0)


## The name, on as much of the band as is in view, and only where all of it
## fits — but a state, which is what the rest is dated by, by the beginning of it:
## the first two letters of any form of government say which it is.
func _draw_name(band: Dictionary, box: Rect2, paled: bool) -> void:
	var is_state: bool = band["group"] == &"state"
	var left := maxf(box.position.x, 0.0) + (4.0 if is_state else 6.0)
	var room := minf(box.end.x, size.x) - left - (2.0 if is_state else 4.0)
	var side := box.size.y * 0.72
	if band.has("glyph") and room < side + 34.0:
		Glyph.draw(self, band["glyph"], box.get_center() + Vector2(0, 1.5), side,
			Color(Palette.TEXT, 0.45 if paled else 1.0))
		return
	if room < 30.0:
		return
	if band.has("glyph"):
		Glyph.draw(self, band["glyph"], Vector2(left + side * 0.5 - 2.0, box.get_center().y + 1.0), side,
			Color(Palette.TEXT, 0.45 if paled else 1.0))
		left += side + 2.0
		room -= side + 2.0
	var sizes: Array[int] = [Palette.FONT_CAPTION]
	if is_state:
		sizes.push_front(Palette.FONT_BODY)
	var wordings: Array[String] = [band["label"], band["short"]]
	if is_state:
		wordings.append(String(band["short"]).left(2))
	for words in wordings:
		for font_size in sizes:
			if _width_of(words, font_size) <= room:
				draw_string(get_theme_default_font(), Vector2(left, box.get_center().y + 1.5 + font_size * 0.36),
					words, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(Palette.TEXT, 0.45 if paled else 1.0))
				return


func _width_of(words: String, font_size: int) -> float:
	var key := "%d%s" % [font_size, words]
	if not _widths.has(key):
		_widths[key] = get_theme_default_font().get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	return _widths[key]


func _draw_captions() -> void:
	var font := get_theme_default_font()
	for caption in _captions:
		var y := RULER + view_offset.y + float(caption[0])
		if y < RULER - CAPTION or y > size.y - GRAPH:
			continue
		draw_string_outline(font, Vector2(PAD - 4, y + 20), caption[1], HORIZONTAL_ALIGNMENT_LEFT, -1,
			Palette.FONT_CAPTION, 6, Color("171410"))
		draw_string(font, Vector2(PAD - 4, y + 20), caption[1], HORIZONTAL_ALIGNMENT_LEFT, -1,
			Palette.FONT_CAPTION, Palette.TEXT_MUTED)


## A state that did not last long enough for its name to fit on it has it written by
## it: over it, with a tick down to where it stood, in the first row of them; beside
## it in the rows below, which are for states that stood against another and are
## mostly empty. One whose place another name has taken goes without.
func _draw_narrow_states() -> void:
	if not _row_at.has("state/0"):
		return
	var font := get_theme_default_font()
	var free := PAD + _width_of(_captions[0][1], Palette.FONT_CAPTION) + 12.0
	var states := bands.filter(func(band: Dictionary) -> bool: return band["group"] == &"state")
	for band: Dictionary in states:
		var box := _box_of(band)
		var words: String = band["short"]
		var seen := minf(box.end.x, size.x) - maxf(box.position.x, 0.0)
		if seen <= 0.0 or seen - 6.0 >= maxf(30.0, _width_of(words.left(2), Palette.FONT_CAPTION)) \
				or box.position.y < RULER + 16.0 or box.end.y > size.y - GRAPH:
			continue
		var wide := _width_of(words, Palette.FONT_CAPTION)
		var ink := Color(Palette.TEXT, 0.45 if not chosen.is_empty() and not is_same(band, chosen) else 1.0)
		var at := Vector2.INF
		if int(band["lane"]) == 0:
			var middle := box.get_center().x
			var left := clampf(middle - wide * 0.5, free, maxf(free, size.x - wide - 4.0))
			if middle < left - 4.0 or middle > left + wide + 4.0 or left + wide > size.x:
				continue
			free = left + wide + 12.0
			at = Vector2(left, box.position.y - 7.0)
			draw_line(Vector2(middle, box.position.y - 5.0), Vector2(middle, box.position.y), ink, 2.0)
		else:
			for left: float in [box.position.x - wide - 6.0, box.end.x + 6.0]:
				var room := Rect2(left, box.position.y, wide, box.size.y)
				if left >= 0.0 and left + wide <= size.x and not states.any(func(other: Dictionary) -> bool:
						return not is_same(other, band) and _box_of(other).intersects(room)):
					at = Vector2(left, box.get_center().y + 6.0)
					break
		if at != Vector2.INF:
			draw_string(font, at, words, HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION, ink)


## In the first years there is next to nothing to rule off: it says what will be, in
## the empty part under the last row. Where the rows leave no such part the page is
## full as it is, and nothing is said.
func _draw_beginning() -> void:
	for line in _beginning():
		var box: Rect2 = line[0]
		draw_string(get_theme_default_font(), box.position + Vector2(0, Palette.FONT_BODY), line[1],
			HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_BODY, Palette.TEXT_MUTED)


## [where, words] of each line of it.
func _beginning() -> Array[Array]:
	var out: Array[Array] = []
	if now >= 10 * YEAR:
		return out
	var y := RULER + view_offset.y + _rows_height + 22.0
	for words: String in ["年表は、世とともに右へ伸びていく。", "国と家の盛衰、戦、災い、偉人の生涯が、帯になって並ぶ。"]:
		var wide := _width_of(words, Palette.FONT_BODY)
		out.append([Rect2((size.x - wide) * 0.5, y, wide, Palette.FONT_BODY + 6.0), words])
		y += 32.0
	if y > size.y - GRAPH:
		out.clear()
	return out


## Rows that are further down than the page reaches are at least named.
func _draw_what_is_below() -> void:
	var floor_y := size.y - GRAPH
	if RULER + view_offset.y + _rows_height <= floor_y + 8.0:
		return
	var below: Array[String] = []
	for caption in _captions:
		if RULER + view_offset.y + float(caption[0]) + CAPTION > floor_y - 14.0:
			below.append(caption[1])
	var words := "▾ %s" % ("・".join(below) if not below.is_empty() else "続き")
	var wide := _width_of(words, Palette.FONT_CAPTION) + 24.0
	var tab := Rect2(size.x - wide, floor_y - 28.0, wide, 28.0)
	draw_rect(tab, Color(Palette.PANEL, 0.94))
	draw_string(get_theme_default_font(), Vector2(tab.position.x + 12.0, floor_y - 8.0), words,
		HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION, Palette.TEXT_MUTED)


## The years, and under them the chapters the history book divides them into.
func _draw_ruler(step: int) -> void:
	draw_rect(Rect2(0, 0, size.x, RULER), Palette.PANEL)
	var font := get_theme_default_font()
	var marks := _marks(step)
	for year in marks:
		var x := marks[year]
		var words := ChronicleText.year_label(year)
		var wide := _width_of(words, Palette.FONT_CAPTION)
		draw_line(Vector2(x, 26), Vector2(x, 34), Palette.TEXT_MUTED, 1.0)
		if x + wide * 0.5 > size.x + 2.0 or x < 0.0:
			continue
		draw_string(font, Vector2(maxf(2.0, x - wide * 0.5), 20), words, HORIZONTAL_ALIGNMENT_LEFT, -1,
			Palette.FONT_CAPTION, Palette.TEXT)
	for chapter: Dictionary in chapters:
		var from := x_of(int(chapter["start_year"]) * YEAR)
		var to := x_of(mini(int(chapter["end_year"]) * YEAR, now))
		if to < 0.0 or from > size.x:
			continue
		var colour: Color = THEME_COLOURS.get(chapter["theme"], Palette.TEXT_DIM)
		draw_rect(Rect2(from + 1, 34, maxf(1.0, to - from - 2), 26), Color(colour, 0.28))
		var left := maxf(from, 0.0) + 6.0
		var room := minf(to, size.x) - left - 4.0
		var title: String = chapter["title"]
		if _width_of(title, Palette.FONT_CAPTION) <= room:
			draw_string(font, Vector2(left, 53), title, HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION,
				Palette.TEXT)
	draw_line(Vector2(0, RULER - 0.5), Vector2(size.x, RULER - 0.5), Palette.LINE, 1.0)


const THEME_COLOURS := {
	"dawn": Color("d4a748"), "fall": Color("b48fd0"), "war": Color("c85a4a"), "turmoil": Color("c85a4a"),
	"division": Color("c8926f"), "faith": Color("d0b48f"), "plague": Color("8fae5a"), "drought": Color("c9a13c"),
	"monster_incursion": Color("a58fd0"), "wildfire": Color("d97a3f"), "bounty": Color("7ab87a"),
	"decline": Color("8a8494"), "peace": Color("6fa8c8"), "thought": Color("5ab0a0"),
}


# ------------------------------------------------------------------- the graph

## [tick, value] for the chosen number, oldest first.
func _points() -> Array[Vector2]:
	var out: Array[Vector2] = []
	var column: int = series["column"]
	if column < 0:
		for step in _nobles:
			out.append(Vector2(step.x, step.y))
		if not out.is_empty():
			out.append(Vector2(now, out.back().y))
		return out
	for row: Array in GameState.world.annals:
		out.append(Vector2(row[Annals.TICK], row[column]))
	return out


static func spell(entry: Dictionary, value: float) -> String:
	if bool(entry.get("share", false)):
		return "%d%%" % roundi(value * 100.0)
	if int(entry["column"]) < 0:
		return "%d家" % roundi(value)
	return "%.1f万" % (value / 10000.0) if value >= 10000.0 else "%d" % roundi(value)


func _draw_graph() -> void:
	var top := size.y - GRAPH
	draw_rect(Rect2(0, top, size.x, GRAPH), Palette.PANEL)
	draw_line(Vector2(0, top), Vector2(size.x, top), Palette.LINE, 2.0)
	_draw_calamities(top + 32.0, size.y, 0.16)
	var font := get_theme_default_font()
	var points := _points()
	var plot := Rect2(0, top + 44.0, size.x, GRAPH - 44.0 - 8.0)
	var first := points[0].x if not points.is_empty() else float(now)
	# The years before anybody was counting are said to be so, not drawn as nothing.
	var unknown := minf(x_of(first), size.x)
	if first > YEAR and unknown > 2.0:
		_hatch(Rect2(0, top + 32.0, unknown, GRAPH - 32.0))
	var high := 1.0
	if not bool(series.get("share", false)):
		high = 0.0
		for i in points.size():
			# What is in view, and the points just outside it that lines run to.
			var x := x_of(points[i].x)
			var next := x_of(points[i + 1].x) if i + 1 < points.size() else x
			var before := x_of(points[i - 1].x) if i > 0 else x
			if next >= 0.0 and before <= size.x:
				high = maxf(high, points[i].y)
		high = maxf(1.0, high * 1.05)
	for share: float in [1.0, 0.5]:
		var y := plot.end.y - plot.size.y * share
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(1, 1, 1, 0.07), 1.0)
	draw_line(Vector2(0, plot.end.y), Vector2(size.x, plot.end.y), Color(1, 1, 1, 0.16), 1.0)
	_draw_line_of(points, plot, high)
	if first > YEAR:
		for words: String in ["この年より前の記録はない", "記録なし"]:
			var wide := _width_of(words, Palette.FONT_CAPTION)
			if unknown > wide + PAD * 2.0:
				draw_string(font, Vector2((unknown - wide) * 0.5, plot.get_center().y + 6.0), words,
					HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION, Palette.TEXT_MUTED)
				break

	draw_string(font, Vector2(PAD, top + 24), series["label"], HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_BODY,
		Palette.TEXT)
	if _read_at >= 0:
		_draw_reading(points, plot, high, top)
	elif not points.is_empty():
		# Before anything has been counted there is no scale to give.
		var scale := "上端 %s" % spell(series, high)
		draw_string(font, Vector2(size.x - PAD - _width_of(scale, Palette.FONT_CAPTION), top + 24), scale,
			HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION, Palette.TEXT_MUTED)


func _draw_line_of(points: Array[Vector2], plot: Rect2, high: float) -> void:
	var colour: Color = series["colour"]
	var stepped := int(series["column"]) < 0
	var line := PackedVector2Array()
	for i in points.size():
		var at := Vector2(x_of(points[i].x), plot.end.y - clampf(points[i].y / high, 0.0, 1.0) * plot.size.y)
		var beyond_left := i + 1 < points.size() and x_of(points[i + 1].x) < 0.0
		var beyond_right := i > 0 and x_of(points[i - 1].x) > size.x
		if beyond_left or beyond_right:
			continue
		if stepped and not line.is_empty():
			line.append(Vector2(at.x, line[line.size() - 1].y))
		line.append(at)
	for i in line.size() - 1:
		if line[i + 1].x - line[i].x > 0.01:
			draw_colored_polygon(PackedVector2Array([line[i], line[i + 1], Vector2(line[i + 1].x, plot.end.y + 0.5),
				Vector2(line[i].x, plot.end.y + 0.5)]), Color(colour, 0.14))
	if line.size() >= 2:
		draw_polyline(line, colour, 2.0, true)
	if not line.is_empty():
		draw_circle(line[line.size() - 1], 4.0, colour)


## One season read off the graph, where a finger was put.
func _draw_reading(points: Array[Vector2], plot: Rect2, high: float, top: float) -> void:
	var x := x_of(_read_at)
	var value := -1.0
	for i in points.size():
		if points[i].x > _read_at:
			# The nearer of two samples; between two counts of houses, the earlier.
			if i > 0 and int(series["column"]) >= 0 and points[i].x - _read_at < _read_at - points[i - 1].x:
				value = points[i].y
			break
		value = points[i].y
	draw_line(Vector2(x, top + 32), Vector2(x, size.y), Color(Palette.TEXT, 0.7), 1.0)
	if value >= 0.0:
		draw_circle(Vector2(x, plot.end.y - clampf(value / high, 0.0, 1.0) * plot.size.y), 5.0, Palette.TEXT)
	var words := "%s　%s" % [ChronicleText.year(_read_at), spell(series, value) if value >= 0.0 else "記録がない"]
	var font := get_theme_default_font()
	draw_string(font, Vector2(size.x - PAD - _width_of(words, Palette.FONT_BODY), top + 24), words,
		HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_BODY, Palette.TEXT)


func _hatch(area: Rect2) -> void:
	draw_rect(area, Color(0, 0, 0, 0.22))
	var x := area.position.x - area.size.y
	while x < area.end.x:
		var from := Vector2(x, area.end.y)
		var to := Vector2(x + area.size.y, area.position.y)
		if from.x < area.position.x:
			from = Vector2(area.position.x, area.end.y - (area.position.x - x))
		if to.x > area.end.x:
			to = Vector2(area.end.x, area.end.y - (area.end.x - x))
		draw_line(from, to, Color(1, 1, 1, 0.06), 2.0)
		x += 14.0
