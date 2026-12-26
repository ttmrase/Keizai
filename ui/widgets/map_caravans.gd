class_name MapCaravans
extends Control

## Carts on the roads of the map.
##
## Nothing here is an event: how many carts are out on a road, what they carry
## and which way they go are a picture of last year's traffic, as the small
## flames are a picture of anger. A road that is shut has none.
##
## It lies over the map as a sheet of its own, so that moving the carts does not
## mean drawing eight towns and every road again; it is drawn a dozen times a
## second at most, and only while the map can be seen and time is running.

const FRAMES := 12.0
## How far a cart goes in a second of the reader's time, in map units.
const PACE := 26.0
## The worth of a year's traffic in one kind of goods that puts another cart on
## the road, and the most of one kind and of all there is room for.
const PER_CART := {"food": 8.0, "ore": 14.0, "wood": 14.0}
const MOST_OF_ONE := 2
const MOST_ON_ROAD := 4
## Carts keep this far from the middle of a town, in map units, clear of its walls;
## and on the screen clear of the name that hangs below it, which is half so wide
## and reaches so far down.
const CLEAR_OF_TOWN := 62.0
const CLEAR_OF_NAME := Vector2(56.0, 84.0)
## One that comes up to a name, a sign or another cart on its way fades before it.
const FADES_OVER := 12.0
## On a map drawn smaller than this they would be specks.
const LEAST_ZOOM := 0.3

const COLOURS := {"food": Color("e8c860"), "ore": Color("8fc4e0"), "wood": Color("a8cc84")}
const LABELS := {"food": "麦", "ore": "鉱石", "wood": "木材"}
const WORTH := {"food": SimConfig.TRADE_VALUE_OF_FOOD, "ore": SimConfig.WEALTH_PER_ORE,
	"wood": SimConfig.WEALTH_PER_WOOD}

var _canvas: PannableCanvas
var _map_size := Vector2.ONE
var _laid: Callable
var _clock := 0.0
## What was last put on the roads: [from, to, good, how far along at the start].
var _carts: Array = []
var _counted: Dictionary = {}


## `laid` answers with the MapLayout of whatever else is on the land.
static func over(canvas: PannableCanvas, map_size: Vector2, laid: Callable) -> MapCaravans:
	var out := MapCaravans.new()
	out._laid = laid
	out._canvas = canvas
	out._map_size = map_size
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	out.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.add_child(out)
	# The map has been moved or zoomed under them.
	canvas.draw.connect(out.queue_redraw)
	return out


func _process(delta: float) -> void:
	if not is_visible_in_tree() or not _running():
		return
	_clock += delta
	if int(_clock * FRAMES) != int((_clock - delta) * FRAMES):
		queue_redraw()


func _running() -> bool:
	return SimClock.time_scale > 0.0 and not _carts.is_empty()


func _draw() -> void:
	_load()
	var zoom := _canvas.view_zoom
	if zoom < LEAST_ZOOM:
		return
	var view := Rect2(Vector2.ZERO, size).grow(20.0)
	var laid: MapLayout = _laid.call()
	var long := clampf(32.0 * zoom, 22.0, 42.0)
	var out: Array[Vector2] = []
	for cart: Array in _carts:
		var from: Vector2 = cart[0]
		var to: Vector2 = cart[1]
		var dir := (to - from).normalized()
		var out_at := _clear_of(dir, zoom)
		var way := from.distance_to(to) - out_at - _clear_of(-dir, zoom)
		if way < 20.0:
			continue
		var gone := fposmod(_clock * PACE / way + float(cart[3]), 1.0)
		var at := _canvas.to_screen(from + dir * (out_at + way * gone))
		if not view.has_point(at):
			continue
		# In at one gate and out at the other, rather than out of nothing.
		var alpha := clampf(minf(gone, 1.0 - gone) * 9.0, 0.0, 1.0)
		var room := laid.room_at(at - _canvas.view_offset) - long * 0.55
		for other in out:
			room = minf(room, at.distance_to(other) - long * 1.1)
		alpha *= clampf(room / FADES_OVER, 0.0, 1.0)
		if alpha <= 0.02:
			continue
		out.append(at)
		draw_cart(self, at, long, dir.x < 0.0, COLOURS[cart[2]], alpha)


## How far along a road from a town's middle its first cart may stand, going this
## way from the town.
static func _clear_of(dir: Vector2, zoom: float) -> float:
	if dir.y <= 0.0:
		return CLEAR_OF_TOWN
	var past_name := minf(CLEAR_OF_NAME.y / maxf(dir.y, 0.001), CLEAR_OF_NAME.x / maxf(absf(dir.x), 0.001))
	return maxf(CLEAR_OF_TOWN, past_name / zoom)


## Drawn here rather than as a glyph: it has two colours and faces both ways.
static func draw_cart(ci: CanvasItem, at: Vector2, long: float, leftward: bool, load_colour: Color, alpha: float) -> void:
	var r := long * 0.5
	var way := -1.0 if leftward else 1.0
	var dark := Color(0.06, 0.045, 0.03, 0.9 * alpha)
	var wood := Color(Palette.TEXT, alpha)
	# Its shadow on the ground, which is also what parts it from the road.
	ci.draw_set_transform(at + Vector2(0, 0.62 * r), 0.0, Vector2(1.0, 0.36))
	ci.draw_circle(Vector2.ZERO, r * 1.05, Color(0.04, 0.03, 0.02, 0.7 * alpha))
	ci.draw_set_transform(Vector2.ZERO)
	ci.draw_colored_polygon(PackedVector2Array([at + Vector2(-0.62 * r, -0.08 * r),
		at + Vector2(-0.36 * r, -0.66 * r), at + Vector2(0.3 * r, -0.66 * r),
		at + Vector2(0.56 * r, -0.08 * r)]), Color(load_colour, alpha))
	ci.draw_rect(Rect2(at + Vector2(-0.72 * r, -0.1 * r), Vector2(1.4 * r, 0.3 * r)), wood)
	ci.draw_line(at + Vector2(0.66 * r * way, 0.05 * r), at + Vector2(1.05 * r * way, 0.22 * r), wood,
		maxf(1.0, r * 0.14), true)
	ci.draw_circle(at + Vector2(0, 0.36 * r), r * 0.34, wood)
	ci.draw_circle(at + Vector2(0, 0.36 * r), r * 0.15, dark)


## Puts the carts of the year on the roads, when the year's figures are new.
func _load() -> void:
	var flows := GameState.world.trade_flows
	if is_same(flows, _counted):
		return
	_counted = flows
	_carts = []
	for road in Trade.roads():
		var flow: Dictionary = flows.get(road["key"], {})
		# A little bread may still get through to an angry town, but what is seen on
		# a shut road is the sign that shuts it.
		if flow.is_empty() or String(flow["cut"]) != "":
			continue
		var a: SettlementState = GameState.world.settlements.get(road["a"])
		var b: SettlementState = GameState.world.settlements.get(road["b"])
		if a == null or b == null:
			continue
		var on_road: Array = []
		for good in Trade.GOODS:
			var amount := float(flow[good])
			for i in carts_for(good, amount):
				on_road.append([a.position * _map_size if amount > 0.0 else b.position * _map_size,
					b.position * _map_size if amount > 0.0 else a.position * _map_size, good, 0.0])
		on_road.resize(mini(on_road.size(), MOST_ON_ROAD))
		var first := float(posmod(hash(road["key"]), 1000)) / 1000.0
		for i in on_road.size():
			on_road[i][3] = first + float(i) / float(on_road.size())
		_carts.append_array(on_road)


## How many carts a year's shipment of one good is shown as.
static func carts_for(good: String, amount: float) -> int:
	var worth := absf(amount) * float(WORTH[good])
	return 0 if worth < 0.5 else mini(MOST_OF_ONE, ceili(worth / float(PER_CART[good])))
