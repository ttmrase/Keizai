class_name FxLayer
extends Control

## The moments that deserve more than a line of text, drawn over everything.
##
## A prophecy coming true, a calamity called down, a capital falling: these are
## what the game is played for, and they used to arrive as a card like any
## other. Here they get a second of light — rays for a prophecy fulfilled, a
## wash of colour and a jolt for a blow, a mark that rises and fades. Nothing
## here can be touched and nothing lasts: it is drawn, it decays, and the
## screen underneath is never held up for it.

## Whatever is shaken when the ground moves. Set by whoever owns the layer.
var shake_target: Control

var _effects: Array[Dictionary] = []
var _shake_left := 0.0
var _shake_life := 0.0
var _shake_size := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


## Rays and a ring opening from a point, with a mark at the heart of it: the
## thing foretold has come.
func burst(colour: Color, glyph: StringName = &"", origin: Vector2 = Vector2(-1, -1),
		reach: float = 1.0) -> void:
	_add({"kind": "burst", "life": 1.5, "colour": colour, "glyph": glyph,
		"origin": origin if origin.x >= 0.0 else size * Vector2(0.5, 0.42), "reach": reach,
		"spin": randf() * TAU})


## The whole screen tinted for an instant, as when the sky changes.
func wash(colour: Color, strength: float = 0.4, life: float = 0.8) -> void:
	_add({"kind": "wash", "life": life, "colour": colour, "strength": strength})


## A great mark that settles over the land and fades: what was called down.
func omen(glyph: StringName, colour: Color) -> void:
	_add({"kind": "omen", "life": 1.3, "colour": colour, "glyph": glyph})


## A few words that rise from a point and are gone — a gain, a loss.
func rise(text: String, colour: Color, from: Vector2) -> void:
	_add({"kind": "rise", "life": 1.4, "colour": colour, "text": text, "origin": from})


## Words across the screen like a chapter card in a film: an age closing, a
## world beginning. It passes by itself and stops nothing.
func caption(kicker: String, title: String, colour: Color = Palette.ACCENT) -> void:
	_effects = _effects.filter(func(e): return e["kind"] != "caption")
	_add({"kind": "caption", "life": 3.8, "colour": colour, "kicker": kicker, "title": title})


## A quiet that comes in from the edges, and a few lights going up out of it: for
## somebody being seen off. No jolt, and nothing to wait for.
func hush(colour: Color = Palette.ACCENT) -> void:
	_add({"kind": "hush", "life": 3.2, "colour": colour, "spin": randf()})


## The ground moving under everything, briefly.
func quake(seconds: float = 0.35, amplitude: float = 7.0) -> void:
	_shake_left = seconds
	_shake_life = seconds
	_shake_size = amplitude
	set_process(true)


func busy() -> bool:
	return not _effects.is_empty() or _shake_left > 0.0


func _add(effect: Dictionary) -> void:
	effect["t"] = 0.0
	_effects.append(effect)
	set_process(true)
	queue_redraw()


func _process(delta: float) -> void:
	for effect in _effects:
		effect["t"] = float(effect["t"]) + delta
	_effects = _effects.filter(func(e): return float(e["t"]) < float(e["life"]))
	if _shake_left > 0.0:
		_shake_left = maxf(0.0, _shake_left - delta)
		if shake_target != null:
			var fade := _shake_left / maxf(0.01, _shake_life)
			shake_target.position = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) \
				* _shake_size * fade if _shake_left > 0.0 else Vector2.ZERO
	queue_redraw()
	if not busy():
		if shake_target != null:
			shake_target.position = Vector2.ZERO
		set_process(false)


func _draw() -> void:
	for effect in _effects:
		var u := clampf(float(effect["t"]) / float(effect["life"]), 0.0, 1.0)
		match String(effect["kind"]):
			"burst":
				_draw_burst(effect, u)
			"wash":
				var fade := (1.0 - u) * (1.0 - u)
				draw_rect(Rect2(Vector2.ZERO, size),
					Color(effect["colour"], float(effect["strength"]) * fade))
			"omen":
				_draw_omen(effect, u)
			"caption":
				_draw_caption(effect, u)
			"hush":
				_draw_hush(effect, u)
			"rise":
				var font := get_theme_default_font()
				var at: Vector2 = effect["origin"] + Vector2(0, -54.0 * _ease_out(u))
				var alpha := 1.0 - u * u
				# On a dark tab of its own: it rises over whatever is there.
				var width := font.get_string_size(effect["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
				var tab := StyleBoxFlat.new()
				tab.bg_color = Color(0.03, 0.025, 0.02, 0.8 * alpha)
				tab.set_corner_radius_all(10)
				draw_style_box(tab, Rect2(at + Vector2(-12, -29), Vector2(width + 24, 40)))
				draw_string(font, at, effect["text"], HORIZONTAL_ALIGNMENT_LEFT, -1, 26,
					Color(effect["colour"], alpha))


func _draw_burst(effect: Dictionary, u: float) -> void:
	var colour: Color = effect["colour"]
	var origin: Vector2 = effect["origin"]
	var reach: float = float(effect["reach"])
	var open := _ease_out(u)
	var fade := 1.0 - u
	var radius := lerpf(40.0, 560.0, open) * reach
	var spin: float = float(effect["spin"]) + u * 0.5
	# Rays: long thin wedges, alternately long and short.
	var rays := 16
	for i in rays:
		var angle := spin + TAU * float(i) / float(rays)
		var length := radius * (1.0 if i % 2 == 0 else 0.62)
		var half := 0.035 if i % 2 == 0 else 0.022
		var tip := origin + Vector2.from_angle(angle) * length
		var a := origin + Vector2.from_angle(angle - half) * length * 0.18
		var b := origin + Vector2.from_angle(angle + half) * length * 0.18
		draw_colored_polygon(PackedVector2Array([a, tip, b]), Color(colour, 0.5 * fade * fade))
	draw_arc(origin, radius * 0.5, 0.0, TAU, 64, Color(colour, 0.8 * fade), maxf(1.0, 5.0 * fade), true)
	draw_arc(origin, radius * 0.78, 0.0, TAU, 64, Color(colour, 0.35 * fade), 2.0, true)
	draw_circle(origin, lerpf(70.0, 20.0, open) * reach, Color(colour.lightened(0.4), 0.35 * fade))
	if StringName(effect["glyph"]) != &"":
		var pop := 1.0 + 0.5 * sin(minf(u * 3.0, 1.0) * PI)
		Glyph.draw(self, effect["glyph"], origin, 84.0 * pop * reach,
			Color(colour.lightened(0.25), minf(1.0, fade * 1.6)))


func _draw_omen(effect: Dictionary, u: float) -> void:
	var colour: Color = effect["colour"]
	var centre := size * Vector2(0.5, 0.44)
	# Falls into place, holds, and thins out.
	var settle := _ease_out(minf(u / 0.35, 1.0))
	var scale := lerpf(2.1, 1.0, settle)
	var alpha := 0.55 * settle * (1.0 - clampf((u - 0.45) / 0.55, 0.0, 1.0))
	Glyph.draw(self, effect["glyph"], centre + Vector2(0, lerpf(-90.0, 0.0, settle)),
		300.0 * scale, Color(colour, alpha), 0.7)
	draw_arc(centre, lerpf(120.0, 420.0, _ease_out(u)), 0.0, TAU, 64,
		Color(colour, 0.45 * (1.0 - u)), 3.0, true)


func _draw_hush(effect: Dictionary, u: float) -> void:
	# In quickly, out slowly; dark only at the edges, where nothing is read.
	var alpha := minf(u / 0.15, 1.0) * (1.0 - u)
	var dark := Color(0.02, 0.015, 0.01, 0.6 * alpha)
	var clear := Color(dark, 0.0)
	for edge: Array in [[Vector2.ZERO, Vector2(size.x, 0), Vector2(0, size.y * 0.22)],
			[Vector2(0, size.y), size, Vector2(0, -size.y * 0.22)]]:
		draw_polygon(PackedVector2Array([edge[0], edge[1], edge[1] + edge[2], edge[0] + edge[2]]),
			PackedColorArray([dark, dark, clear, clear]))
	var colour: Color = effect["colour"]
	for i in 14:
		# Each on a path of its own, by golden steps so that no two rise together.
		var own := fposmod(float(effect["spin"]) + float(i) * 0.618, 1.0)
		var risen := clampf(u * (1.1 + own * 0.6) - own * 0.35, 0.0, 1.0)
		if risen <= 0.0:
			continue
		# Up the two margins: the card between them is being read.
		var side := 12.0 + 16.0 * fposmod(own * 3.7 + 0.1, 1.0) + sin((risen + own) * 7.0) * 8.0
		var at := Vector2(side if i % 2 == 0 else size.x - side,
			size.y * lerpf(0.98, 0.3 + own * 0.3, _ease_out(risen)))
		var light := sin(risen * PI) * 0.8
		draw_circle(at, 7.0 + own * 5.0, Color(colour, 0.13 * light), true, -1.0, true)
		draw_circle(at, 2.0 + own * 1.8, Color(colour.lightened(0.4), light), true, -1.0, true)


func _draw_caption(effect: Dictionary, u: float) -> void:
	var colour: Color = effect["colour"]
	var font := get_theme_default_font()
	# In over the first tenth, out over the last quarter.
	var alpha := minf(u / 0.1, 1.0) * (1.0 - clampf((u - 0.75) / 0.25, 0.0, 1.0))
	var band := Rect2(0, size.y * 0.3, size.x, 132)
	draw_rect(band, Color(0.03, 0.025, 0.02, 0.78 * alpha))
	draw_line(band.position + Vector2(0, 1), band.position + Vector2(size.x, 1),
		Color(colour, 0.6 * alpha), 1.5)
	draw_line(Vector2(0, band.end.y - 1), Vector2(size.x, band.end.y - 1),
		Color(colour, 0.6 * alpha), 1.5)
	# The rules draw outward from the middle as the words arrive.
	var open := _ease_out(minf(u / 0.25, 1.0))
	var kicker: String = effect["kicker"]
	var title: String = effect["title"]
	var kicker_width := font.get_string_size(kicker, HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_TITLE - 2).x
	draw_string(font, Vector2((size.x - kicker_width) * 0.5, band.position.y + 40), kicker,
		HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_TITLE - 2, Color(colour, alpha))
	var title_size := 40
	var title_width := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x
	if title_width > size.x - 48.0:
		title_size = int(40.0 * (size.x - 48.0) / title_width)
		title_width = font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x
	draw_string(font, Vector2((size.x - title_width) * 0.5, band.position.y + 96), title,
		HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, Color(Palette.TEXT, alpha))
	var half := (title_width * 0.5 + 60.0) * open
	draw_line(Vector2(size.x * 0.5 - half, band.position.y + 112),
		Vector2(size.x * 0.5 + half, band.position.y + 112), Color(colour, 0.5 * alpha), 1.0)


static func _ease_out(u: float) -> float:
	return 1.0 - pow(1.0 - clampf(u, 0.0, 1.0), 3.0)
