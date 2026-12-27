class_name MapLayout
extends RefCounted

## Where everything drawn on the land of the map stands, so that nothing lies over
## anything else: each town with its arms and its name, the marks of what is
## happening there, the signs on closed roads, and the lie of the land between.
##
## It is worked out for one zoom, measured from the corner of the land, so that
## dragging the map moves it all without placing it again; and again only when the
## zoom or what is to be shown changes. It draws nothing: the map does, and the
## carts ask it where they would run into something.

## The places round a town a mark can take, in the order they are tried; and where a
## kind of mark is looked for first, so that it is in the same place on every town.
enum Place { WEST, NORTH_WEST, NORTH_EAST, NORTH, EAST, FAR_WEST, FAR_NORTH_WEST, FAR_NORTH_EAST }
const LIKES := {&"struck": Place.WEST, &"battle": Place.NORTH_WEST, &"hunger": Place.NORTH_WEST,
	&"unrest": Place.NORTH_EAST, &"landmark": Place.WEST}
## Along a road, where the sign that shuts it can stand: the middle if it is free.
const ALONG: Array[float] = [0.5, 0.42, 0.58, 0.34, 0.66, 0.27, 0.73, 0.2, 0.8]
const SIGN := 13.0
const LEAST_MARK := 13.0
const MOST_MARK := 22.0
## The room the ground's own marks keep from everything else.
const GROUND_ROOM := 5.0
const GROUND_TRIES := 16
## The most letters of a name on the map. The names the world gives are shorter;
## one somebody typed can be twice that, and is cut short rather than laid over its neighbours.
const MOST_LETTERS := 12

## town id -> {at, scale, keep, crown, tab, name, under, name_size, under_size, badges, marks}
var towns: Dictionary[StringName, Dictionary] = {}
## [{at, cut, words, tab}]
var signs: Array[Dictionary] = []
## [{at, glyph, size}]
var ground: Array[Dictionary] = []
## Everything that is not to be covered: [rect, whose it is, what it is].
var solid: Array[Array] = []

var _font: Font
## How far across the land runs, on the screen's scale: no name hangs off its edge.
var _from := -INF
var _to := INF


## `facts`: [{id, at (map units), scale, seed, name, under, capital, badges: [glyph],
## marks: [{kind, ...}], ground: glyph, grounds: how many}] in a settled order, and
## `roads`: [{a, b (map units), cut, words}]. `land`: what of the map (map units) is
## in view when all of it is.
static func of(facts: Array[Dictionary], roads: Array[Dictionary], zoom: float, font: Font, land: Rect2) -> MapLayout:
	var out := MapLayout.new()
	out._font = font
	out._from = land.position.x * zoom
	out._to = land.end.x * zoom
	for fact in facts:
		out._stand(fact, zoom)
	for fact in facts:
		out._name(fact, zoom)
	for fact in facts:
		out._mark(fact)
	for road in roads:
		if String(road["cut"]) != "":
			out._shut(road, zoom)
	for fact in facts:
		out._scatter(fact, roads, zoom)
	return out


func _claim(rect: Rect2, whose: StringName, what: StringName) -> void:
	solid.append([rect, whose, what])


## Whether a thing here would lie over something.
func is_free(rect: Rect2) -> bool:
	for claim in solid:
		if (claim[0] as Rect2).intersects(rect):
			return false
	return true


## The walls and the arms beside them, and the crown over a seat of state.
func _stand(fact: Dictionary, zoom: float) -> void:
	var scale: float = fact["scale"]
	var at: Vector2 = (fact["at"] as Vector2) * zoom
	var town := {"at": at, "scale": scale, "marks": [], "name": _short(fact["name"]), "under": _short(fact["under"]),
		"badges": fact["badges"], "keep": Rect2(at.x - scale * 0.5, at.y - scale * 0.5, scale * 1.46, scale * 1.0)}
	towns[fact["id"]] = town
	_claim(town["keep"], fact["id"], &"keep")
	if fact["capital"]:
		town["crown"] = at + Vector2(0, -scale * 0.5 - _crown_of(scale) * 0.42)
		_claim(Rect2(town["crown"], Vector2.ZERO).grow(_crown_of(scale) * 0.42), fact["id"], &"crown")


static func _crown_of(scale: float) -> float:
	return maxf(20.0, scale * 0.5)


## The name goes at the foot of the walls, or over them where another town's is.
func _name(fact: Dictionary, zoom: float) -> void:
	var town := towns[fact["id"]]
	var scale: float = town["scale"]
	var name_size := maxi(Palette.FONT_CAPTION + 1, int(20 * zoom))
	var under_size := maxi(Palette.FONT_CAPTION, int(17 * zoom))
	var badges: Array = town["badges"]
	var wide := _wide(town["name"], name_size) + badges.size() * (name_size + 4.0)
	if fact["under"] != "":
		wide = maxf(wide, _wide(town["under"], under_size))
	var tall := name_size + 8.0 + (under_size + 3.0 if fact["under"] != "" else 0.0)
	var box := Vector2(wide + 16.0, tall)
	town["name_size"] = name_size
	town["under_size"] = under_size
	var at: Vector2 = town["at"]
	var above := -scale * 0.5 - tall - 3.0 - (_crown_of(scale) if fact["capital"] else 0.0)
	var foot := at + Vector2(-box.x * 0.5, scale * 0.52)
	foot.x = clampf(foot.x, _from, maxf(_from, _to - box.x))
	town["tab"] = Rect2(foot, box)
	for try_at: Vector2 in [foot, foot + Vector2(-box.x * 0.3, 0), foot + Vector2(box.x * 0.3, 0),
			at + Vector2(-box.x * 0.5, above)]:
		try_at.x = clampf(try_at.x, _from, maxf(_from, _to - box.x))
		if is_free(Rect2(try_at, box)):
			town["tab"] = Rect2(try_at, box)
			break
	_claim(town["tab"], fact["id"], &"name")


## What is happening there, each in a disc of its own round the walls.
func _mark(fact: Dictionary) -> void:
	var town := towns[fact["id"]]
	var radius := clampf(float(town["scale"]) * 0.32, LEAST_MARK, MOST_MARK)
	var places := _places(float(town["scale"]), radius, fact["capital"])
	for mark: Dictionary in fact["marks"]:
		var likes: int = LIKES.get(mark["kind"], Place.WEST)
		var tries: Array = [likes] + places.keys()
		var chosen := Vector2.INF
		for place: int in tries:
			var at: Vector2 = (town["at"] as Vector2) + (places[place] as Vector2)
			if is_free(Rect2(at, Vector2.ZERO).grow(radius)):
				chosen = at
				break
		if chosen == Vector2.INF:
			# No room at all: it would only cover something that says more.
			continue
		var placed := mark.duplicate()
		placed["at"] = chosen
		placed["radius"] = radius
		(town["marks"] as Array).append(placed)
		_claim(Rect2(chosen, Vector2.ZERO).grow(radius), fact["id"], mark["kind"])


## Where each place is, from the middle of a town with walls this size.
static func _places(scale: float, radius: float, crowned: bool) -> Dictionary[int, Vector2]:
	var step := radius * 2.0 + 2.0
	var top := -scale * 0.5 - radius - 1.0
	var beside := step if not crowned else _crown_of(scale) * 0.42 + radius + 2.0
	return {
		Place.WEST: Vector2(-scale * 0.5 - radius - 1.0, 0),
		Place.NORTH_WEST: Vector2(-beside, top), Place.NORTH_EAST: Vector2(beside, top),
		Place.NORTH: Vector2(0, top), Place.EAST: Vector2(scale * 0.96 + radius + 1.0, 0),
		Place.FAR_WEST: Vector2(-scale * 0.5 - radius - 1.0 - step, 0),
		Place.FAR_NORTH_WEST: Vector2(-beside - step, top), Place.FAR_NORTH_EAST: Vector2(beside + step, top),
	}


## The sign on a closed road, as near the middle as there is room.
func _shut(road: Dictionary, zoom: float) -> void:
	var from: Vector2 = (road["a"] as Vector2) * zoom
	var to: Vector2 = (road["b"] as Vector2) * zoom
	var at := (from + to) * 0.5
	# On the road if there is room anywhere along it; beside it where the names of
	# the towns at its ends leave none (the road is drawn to wherever the sign stands).
	var aside := (to - from).orthogonal().normalized() * (SIGN * 2.0 + 2.0)
	var found := false
	for off: Vector2 in [Vector2.ZERO, aside, -aside, aside * 2.0, -aside * 2.0]:
		for t in ALONG:
			if not found and is_free(Rect2(from.lerp(to, t) + off, Vector2.ZERO).grow(SIGN)):
				at = from.lerp(to, t) + off
				found = true
	var stood := {"at": at, "cut": road["cut"], "words": "", "tab": Rect2()}
	_claim(Rect2(at, Vector2.ZERO).grow(SIGN), &"", &"sign")
	if road["words"] != "":
		var box := Vector2(_wide(road["words"], Palette.FONT_CAPTION) + 12.0, Palette.FONT_CAPTION + 8.0)
		for corner: Vector2 in [Vector2(-box.x * 0.5, SIGN + 1.0), Vector2(-box.x * 0.5, -SIGN - 1.0 - box.y),
				Vector2(SIGN + 2.0, -box.y * 0.5), Vector2(-SIGN - 2.0 - box.x, -box.y * 0.5)]:
			# On a road too short for words the sign has to do.
			if is_free(Rect2(at + corner, box)):
				stood["words"] = road["words"]
				stood["tab"] = Rect2(at + corner, box)
				_claim(stood["tab"], &"", &"sign's words")
				break
	signs.append(stood)


## The lie of the land about a town, scattered by a fixed hash so that the same
## world always looks the same, wherever it would lie on nothing and under nothing.
func _scatter(fact: Dictionary, roads: Array[Dictionary], zoom: float) -> void:
	var glyph: StringName = fact["ground"]
	if glyph == &"":
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(fact["seed"])
	var wanted: int = fact["grounds"]
	for i in GROUND_TRIES:
		if wanted == 0:
			return
		var turn := rng.randf() * TAU
		var reach := rng.randf_range(66.0, 128.0)
		var side := rng.randf_range(27.0, 37.0) * zoom
		var at := ((fact["at"] as Vector2) + Vector2.from_angle(turn) * reach) * zoom
		var box := Rect2(at, Vector2.ZERO).grow(side * 0.5 + GROUND_ROOM)
		if not is_free(box) or roads.any(func(road: Dictionary) -> bool:
				return Geometry2D.get_closest_point_to_segment(at, (road["a"] as Vector2) * zoom,
					(road["b"] as Vector2) * zoom).distance_to(at) < side * 0.5 + GROUND_ROOM):
			continue
		ground.append({"at": at, "glyph": glyph, "size": side})
		# Two of one town's do not stand on each other either.
		_claim(box.grow(-GROUND_ROOM), fact["id"], &"ground")
		wanted -= 1


static func _short(words: String) -> String:
	return words if words.length() <= MOST_LETTERS else words.left(MOST_LETTERS - 1) + "…"


func _wide(words: String, points: int) -> float:
	return _font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x


## How far a point is from the nearest thing that is not to be covered; the ground's
## own marks may be driven over.
func room_at(at: Vector2) -> float:
	var out := INF
	for claim in solid:
		if claim[2] == &"ground":
			continue
		var box: Rect2 = claim[0]
		out = minf(out, at.distance_to(at.clamp(box.position, box.end)))
	return out


## Every two things that lie over each other, in words. There should be none.
func overlaps() -> Array[String]:
	var out: Array[String] = []
	for i in solid.size():
		for j in i:
			var a: Rect2 = solid[i][0]
			var b: Rect2 = solid[j][0]
			if a.grow(-0.75).intersects(b.grow(-0.75)):
				out.append("%s %s / %s %s" % [solid[i][1], solid[i][2], solid[j][1], solid[j][2]])
	return out
