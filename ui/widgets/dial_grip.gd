class_name DialGrip
extends Control

## Lets a thumb scroll past a slider that sits in a scrolling list.
##
## A slider takes any press on its track as a new value, so a swipe down the
## god's panel that happened to start on a dial turned it. The grip lies over the
## slider instead and moves it only for a drag that is plainly sideways; a drag
## that is plainly vertical carries on to the list, and a tap changes nothing but
## says how it is done. The dial follows the finger from where it was, rather than
## jumping to where the finger landed.
##
## It also draws what the slider does not: the mark of an ordinary year, which the
## dial catches on, and the value over the finger while it is being turned.

## How far a finger travels before its direction is decided. Under the scroll
## dead zone, so the list has not started moving when a dial is taken hold of.
const LOCK := 10.0
## The width of the knob, which the travel of the dial is reckoned without.
const KNOB := 40
## Where an ordinary year stands, and how near the dial has to come to rest on it.
const ORDINARY := 1.0
const CATCH := 0.051
const TOLD_SECONDS := 1.1

enum State { IDLE, UNDECIDED, DIALLING, SCROLLING }

var _slider: HSlider
var _from := Vector2.ZERO
var _start_value := 0.0
var _state := State.IDLE
var _told := 0.0


static func attach(slider: HSlider) -> DialGrip:
	var grip := DialGrip.new()
	grip._slider = slider
	slider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grip.mouse_filter = Control.MOUSE_FILTER_PASS
	grip.set_anchors_preset(Control.PRESET_FULL_RECT)
	grip.set_process(false)
	slider.add_child(grip)
	return grip


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_from = event.global_position
			_start_value = _slider.value
			_state = State.UNDECIDED
		else:
			if _state == State.DIALLING:
				accept_event()
			elif _state == State.UNDECIDED:
				_told = TOLD_SECONDS
				set_process(true)
			_state = State.IDLE
			_lift(false)
		return
	if not (event is InputEventMouseMotion) or _state == State.IDLE \
			or _state == State.SCROLLING:
		return
	var moved: Vector2 = event.global_position - _from
	if _state == State.UNDECIDED:
		if absf(moved.y) > LOCK and absf(moved.y) >= absf(moved.x):
			_state = State.SCROLLING
			return
		if absf(moved.x) <= LOCK:
			return
		_state = State.DIALLING
		_lift(true)
	# Once the dial is held the list must not move under it.
	accept_event()
	var travel := maxf(size.x - KNOB, 1.0)
	var value := _start_value + moved.x / travel * (_slider.max_value - _slider.min_value)
	_slider.value = ORDINARY if absf(value - ORDINARY) <= CATCH else value
	queue_redraw()


## While it is held the dial is drawn over its neighbours, so the value above the
## finger is not hidden by the card before it.
func _lift(up: bool) -> void:
	z_index = 5 if up else 0
	queue_redraw()


func _process(delta: float) -> void:
	_told = maxf(0.0, _told - delta)
	queue_redraw()
	if _told <= 0.0:
		set_process(false)


func _x_of(value: float) -> float:
	return KNOB * 0.5 + (size.x - KNOB) * (value - _slider.min_value) / (_slider.max_value - _slider.min_value)


func _draw() -> void:
	var middle := size.y * 0.5
	var at := _x_of(ORDINARY)
	if absf(_slider.value - ORDINARY) > 0.001:
		draw_line(Vector2(at, middle - 14), Vector2(at, middle + 14), Color(Palette.TEXT, 0.75), 2.0)
	var knob := Vector2(_x_of(_slider.value), middle)
	if _state == State.DIALLING:
		_say("×%.2f" % _slider.value, knob + Vector2(0, -46), 1.0, Palette.FONT_TITLE)
	elif _told > 0.0:
		var fade := minf(1.0, _told / 0.4)
		draw_arc(knob, KNOB * (0.55 + 0.35 * (1.0 - _told / TOLD_SECONDS)), 0, TAU, 32,
			Color(Palette.TEXT, 0.7 * fade), 2.0, true)
		_say("◀ なぞる ▶", knob + Vector2(0, -40), fade, Palette.FONT_BODY)


func _say(text: String, centre: Vector2, alpha: float, font_size: int) -> void:
	var font := get_theme_default_font()
	var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var left := clampf(centre.x - wide * 0.5, 10.0, maxf(10.0, size.x - wide - 10.0))
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.03, 0.025, 0.02, 0.92 * alpha)
	box.set_corner_radius_all(8)
	draw_style_box(box, Rect2(left - 10, centre.y - 18, wide + 20, 36))
	draw_string(font, Vector2(left, centre.y + font_size * 0.36), text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		font_size, Color(Palette.TEXT, alpha))
