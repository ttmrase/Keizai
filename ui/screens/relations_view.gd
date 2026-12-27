extends Control

## Who stands with whom.
##
## The lineage screens answer where a family came from; this one answers where it
## stands now. Great houses are placed on the ground they hold, the families in
## service orbit the house they serve, and the lines between them are the two
## relationships the world actually runs on: what the great families think of
## each other, and how far the households below them can be trusted.
##
## A family that is chosen is moved clear of the sheet with everybody it is tied
## to, and the sheet says the same ties in words (HouseTies), each a way onward.
##
## Everything drawn here is already computed elsewhere — HouseRelations for the
## web between the nobility, Retainers for loyalty, HouseRank for precedence.
## This is a reading of it, not a second copy.

## Asks the shell to follow a name, on this field or off it.
signal reveal_requested(target: Variant)

const FIELD := Vector2(1000.0, 1620.0)
## The part of it the towns are spread over. The land may lie in one corner of the
## map; here it is stretched to fill, with room round it for the households.
const GROUND := Rect2(170.0, 190.0, 660.0, 1230.0)
## How far a family in service sits from the one it serves.
const ORBIT := 132.0
## Relations weaker than this are not worth a line.
const RELATION_FLOOR := HouseTies.FELT
## How far back everything unconnected to the chosen family is pushed. Pushed
## back rather than hidden: a relations chart that drops the rest of the world
## stops being a map of it, and the shape of the field is half the reading.
const UNLIT := 0.22
const UNLIT_HOUSE := 0.42
## And how far forward the ties that were chosen come.
const LIT_WIDTH := 1.8
## A grudge is drawn apart from a relation: broken, pointed, and the colour of
## an old bruise rather than of an open quarrel.
const GRUDGE_COLOUR := Color(0.7, 0.42, 0.76)
## How near a finger has to land to a grudge's line to have meant it, on screen;
## and to a family, however small it is drawn. A family comes before a line.
const EDGE_REACH := 30.0
const HOUSE_REACH := 34.0
## A tap this near a family on the field, with nothing nearer, is still for it.
const LOOSE_REACH := 90.0
## Room to leave around a family so its circle and its name are its own. Two
## great houses seated in the same county, or a crowded ring of servants, used to
## be drawn on top of each other and read as one.
const SPOT_MARGIN := 26.0
## A name is wider than it is tall, so two families side by side need more room
## between them than one above the other.
const SIDEWAYS := 0.66
## Passes of pushing crowded families apart. It settles well before this.
const RELAX_PASSES := 40
## A house on its own ground gives way less readily than a household orbiting it.
const NOBLE_YIELD := 0.3
## From this close in, the households in service are named and the great houses
## carry their rank; further out only what is chosen does.
const CLOSE_IN := 0.95
const HOUSEHOLDS_NAMED := 0.66
const LEGEND_HEIGHT := 66.0
## The furthest out a chosen family is looked at from: beyond it arms are specks
## and neighbours cannot be told apart by a finger. Where that leaves no room for
## everybody it is tied to, the nearest are kept in sight and the lines lead on.
const READABLE := 0.4
## Kept free around whoever is framed, for the names under and beside them.
const NAME_ROOM := Vector2(46.0, 44.0)

@onready var _canvas: PannableCanvas = $Canvas

var _detail: DetailSheet
var _legend: Control
var _selected_id: StringName = &""
## Somebody of the chosen family the reader was following when they came here.
var _on_behalf_of: StringName = &""
## The two houses whose saga lies open over the field.
var _saga: Array[StringName] = []
## house id -> where it is drawn, settled when what decides it changes.
var _spots: Dictionary = {}
var _settled_for: Array = []
## Whoever the selected family is directly tied to, plus the family itself.
## Settled when the selection changes, because it is asked once per line drawn.
var _lit: Dictionary = {}
## Houses one of whose own heads a state now.
var _crowned: Dictionary = {}
## The names on the field: [{id, at, size, lines}] measured from the view's
## corner, so that dragging the field does not place them again.
var _labels: Array[Dictionary] = []
var _labels_for: Array = []
## The families that give up their place on the field to a name while it is there.
var _hidden: Dictionary[StringName, bool] = {}
## What the open sheet was last filled with.
var _said: Array = []
var _glide: Tween
var _framed := false
## Where the view was last put, [zoom, offset]: while it is still there nobody has
## moved it by hand.
var _put := []
## Names, faces and standing are read the way 系譜 reads them.
var _source := OrganizationLineageSource.new()


func _ready() -> void:
	_canvas.draw.connect(_draw_field)
	_canvas.canvas_tapped.connect(_on_tapped)
	_canvas.gui_input.connect(_on_canvas_input)
	_canvas.resized.connect(_on_resized)
	_legend = Control.new()
	_legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_legend.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_legend.offset_bottom = LEGEND_HEIGHT
	_legend.draw.connect(_draw_legend)
	add_child(_legend)
	_detail = DetailSheet.new()
	_detail.name = "Detail"
	_detail.visible = false
	_detail.headroom = LEGEND_HEIGHT
	add_child(_detail)
	_detail.followed.connect(_follow)
	_detail.led.connect(_on_led)
	_detail.closed.connect(_on_detail_closed)
	_detail.stage_changed.connect(func(stage: int) -> void:
		if stage != DetailSheet.Stage.FULL:
			_bring_the_chosen_clear())
	EventBus.power_recalculated.connect(_on_recalculated)
	EventBus.game_loaded.connect(_on_another_world)
	EventBus.world_reset.connect(_on_another_world)


func on_shown() -> void:
	_refresh()
	if not _framed:
		_frame()


func _on_another_world() -> void:
	_spots = {}
	_detail.close()
	_framed = false
	_settled_for = []
	if is_visible_in_tree():
		on_shown()


func _on_resized() -> void:
	if _canvas.size.x >= 1.0 and not _framed and is_visible_in_tree():
		_refresh()
		_frame()


# ---------------------------------------------------- being sent here, and back

## Opens on a family, or on the family somebody belongs to. One that is not on
## the field any more is let pass.
func focus_on(focus: Dictionary) -> void:
	var person := GameState.get_person(StringName(focus.get("person", &"")))
	var id := StringName(focus.get("org", person.house_org_id if person != null else &""))
	if _settled_for.is_empty():
		_refresh()
	if _spots.has(id):
		if focus.has("chip"):
			_detail.set_chip(StringName(focus["chip"]))
		_select(id)
		_on_behalf_of = person.person_id if person != null else &""
		var height := int(focus.get("stage", DetailSheet.Stage.PEEK))
		if _detail.stage != height:
			_detail.set_stage(height)
	var pair: Array = focus.get("saga", [])
	if pair.size() == 2:
		_open_saga(pair[0], pair[1])


func current_focus() -> Dictionary:
	var out := {}
	if _selected_id != &"" and _detail.visible:
		out = {"org": _selected_id, "stage": _detail.stage, "chip": _detail.chip}
		if _on_behalf_of != &"":
			out["person"] = _on_behalf_of
	if not _saga.is_empty():
		out["saga"] = _saga.duplicate()
	return out


## The back button: lowers the family's record, and then closes it.
func go_back(keep_record: bool = false) -> bool:
	if keep_record or not _detail.visible:
		return false
	if _detail.stage != DetailSheet.Stage.PEEK:
		_detail.set_stage(DetailSheet.Stage.PEEK)
	else:
		_detail.close()
	return true


func _on_recalculated(_tick: int) -> void:
	if is_visible_in_tree():
		_refresh()


func _refresh() -> void:
	_settle_spots()
	_settle_lit()
	_canvas.queue_redraw()
	if _selected_id != &"":
		if _spots.has(_selected_id):
			_show_detail(_selected_id)
		else:
			_detail.close()


# ---------------------------------------------------------------- the view on it

## The part of the screen the field is seen in: under the legend, over the sheet.
func _clear_part() -> Rect2:
	var covered := minf(_detail.covered(), _canvas.size.y * DetailSheet.HALF_SHARE)
	return Rect2(0, LEGEND_HEIGHT, _canvas.size.x, _canvas.size.y - LEGEND_HEIGHT - covered)


## Everything on the field, as large as it will go.
func _frame(gliding := false) -> void:
	if _canvas.size.x < 1.0 or _spots.is_empty():
		return
	_framed = true
	_look_at(_bounds_of(_spots.keys()), gliding and is_visible_in_tree())


## Moves the chosen family and all it is tied to into the clear.
func _bring_the_chosen_clear() -> void:
	if _selected_id != &"" and not _lit.is_empty() and _canvas.size.x >= 1.0:
		_framed = true
		var seen := _in_sight()
		var box := _bounds_of(seen)
		var room := _naming_part().size
		# A family whose nearest tie is a long way off is still shown with it: alone on
		# the field, nothing would say that there is one.
		_look_at(box, is_visible_in_tree(), minf(READABLE,
			minf(room.x / maxf(1.0, box.size.x), room.y / maxf(1.0, box.size.y))))


## The chosen family and as many of its ties, the nearest first, as there is room
## for without going further out than can be read.
func _in_sight() -> Array:
	var ids: Array = _lit.keys().filter(func(id: StringName) -> bool: return _spots.has(id))
	var from: Vector2 = _spots[_selected_id]
	ids.sort_custom(func(a: StringName, b: StringName) -> bool:
		var x := from.distance_squared_to(_spots[a])
		var y := from.distance_squared_to(_spots[b])
		return x < y if x != y else String(a) < String(b))
	var room := _naming_part().size / READABLE
	var out: Array = []
	for id: StringName in ids:
		var box := _bounds_of(out + [id])
		if out.size() < 2 or (box.size.x <= room.x and box.size.y <= room.y):
			out.append(id)
	return out


## The clear part, less the room a name takes at its edges: that is the same on
## the screen however far out the view is.
func _naming_part() -> Rect2:
	return _clear_part().grow_individual(-NAME_ROOM.x, -NAME_ROOM.y, -NAME_ROOM.x, -NAME_ROOM.y)


func _bounds_of(ids: Array) -> Rect2:
	var box := Rect2()
	var first := true
	for id: StringName in ids:
		if not _spots.has(id):
			continue
		var radius := _radius_of(GameState.get_organization(id))
		var one := Rect2(_spots[id], Vector2.ZERO).grow(radius + 12.0)
		box = one if first else box.merge(one)
		first = false
	return box


func _look_at(box: Rect2, gliding: bool, furthest := 0.0) -> void:
	var clear := _naming_part()
	var fit := minf(clear.size.x / maxf(1.0, box.size.x), clear.size.y / maxf(1.0, box.size.y))
	var zoom := clampf(fit, maxf(furthest, _canvas.min_zoom), 1.35)
	var offset := clear.get_center() - box.get_center() * zoom
	if _glide != null:
		_glide.kill()
	_put = [zoom, offset]
	if not gliding:
		_canvas.view_zoom = zoom
		_canvas.view_offset = offset
		_canvas.queue_redraw()
		return
	var from_zoom := _canvas.view_zoom
	var from_offset := _canvas.view_offset
	_canvas._fling = Vector2.ZERO
	_glide = create_tween()
	_glide.tween_method(func(t: float) -> void:
		_canvas.view_zoom = lerpf(from_zoom, zoom, t)
		_canvas.view_offset = from_offset.lerp(offset, t)
		_canvas.queue_redraw(), 0.0, 1.0, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## A finger on the field has it from there.
func _on_canvas_input(event: InputEvent) -> void:
	if _glide != null and (event is InputEventScreenTouch or event is InputEventMouseButton) \
			and event.is_pressed():
		_glide.kill()


## Whether the view is where it was put, or on its way there.
func _is_where_put() -> bool:
	if _glide != null and _glide.is_running():
		return true
	return _put.size() == 2 and is_equal_approx(_canvas.view_zoom, _put[0]) \
		and _canvas.view_offset.distance_to(_put[1]) < 1.0


# ------------------------------------------------------------------- layout

## Great houses sit on the ground they hold; the families serving them ring the
## seat. Two houses holding the same place are nudged apart so neither is hidden
## under the other.
func _settle_spots() -> void:
	var now := _what_places_them()
	if now == _settled_for:
		return
	_settled_for = now
	_labels_for = []
	_spots.clear()
	_crowned.clear()
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		var ruler := GameState.get_current_leader(polity.org_id)
		if ruler != null:
			_crowned[ruler.house_org_id] = true
	var nobles: Array[Organization] = []
	var retainers: Array[Organization] = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.NOBLE:
			nobles.append(house)
		elif house.standing == Organization.Standing.RETAINER:
			retainers.append(house)
		# A family that has fallen out of service altogether is not part of this
		# web any more — that is what falling out of it means. It keeps its place
		# in the family tree and the chronicle, and loses its place on the field.

	var crowding := {}
	for house in nobles:
		var seat: SettlementState = GameState.world.settlements.get(_seat_of(house))
		var base: Vector2 = _ground_at(seat) if seat != null else FIELD * 0.5
		var taken: int = int(crowding.get(_seat_of(house), 0))
		crowding[_seat_of(house)] = taken + 1
		if taken > 0:
			var turn := TAU * float(taken) / 5.0
			base += Vector2(cos(turn), sin(turn)) * 74.0
		_spots[house.org_id] = base

	# Count first, then place: a house with eight families in service needs the
	# ring divided eight ways, not five, or half of them are drawn on top of each
	# other with their names in a heap.
	var household_size := {}
	for house in retainers:
		household_size[house.liege_house_id] = int(household_size.get(house.liege_house_id, 0)) + 1

	var served := {}
	for house in retainers:
		var anchor: Vector2 = _spots.get(house.liege_house_id, Vector2.ZERO)
		if anchor == Vector2.ZERO:
			var seat: SettlementState = GameState.world.settlements.get(_seat_of(house))
			anchor = _ground_at(seat) if seat != null else FIELD * 0.5
		var index: int = int(served.get(house.liege_house_id, 0))
		served[house.liege_house_id] = index + 1
		var total: int = maxi(3, int(household_size.get(house.liege_house_id, 1)))
		var angle := TAU * float(index) / float(total) - PI / 2.0
		# A crowded ring is pushed out and staggered, so the names have room.
		var reach := ORBIT + float(total) * 9.0 + (26.0 if index % 2 == 1 else 0.0)
		_spots[house.org_id] = anchor + Vector2(cos(angle), sin(angle)) * reach

	_relax_spots()


func _ground_at(seat: SettlementState) -> Vector2:
	var land := Rect2(seat.position, Vector2.ZERO)
	for id: StringName in GameState.world.settlements:
		land = land.expand(GameState.world.settlements[id].position)
	var at := (seat.position - land.position) / land.size.max(Vector2(0.01, 0.01))
	return GROUND.position + at * GROUND.size


## Whatever decides where a family is drawn and how large. While it stays the
## same the field does too, rather than trembling with every season's reckoning.
func _what_places_them() -> Array:
	var out: Array = [GameState.world]
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing != Organization.Standing.COMMONER:
			out.append([house.org_id, house.standing, house.liege_house_id, _seat_of(house),
				int(house.power_score / 6.0), house.display_name])
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		out.append(polity.leader_person_id)
	return out


## Pushes apart anything drawn on top of anything else.
##
## Seats are placed where the land is, and the land does not care how many
## families are sitting on it: two great houses holding the same county, or a
## house with six servants in a ring meant for three, ended up as one blot with
## the names stacked. Nothing here changes where a family belongs — it only stops
## two of them occupying the same spot on the page. Sorted first, so a replay of
## the same world settles the same way.
func _relax_spots() -> void:
	var ids: Array = _spots.keys()
	ids.sort_custom(func(a, b): return String(a) < String(b))
	var room := {}
	var give := {}
	for id in ids:
		_spots[id] = _on_field(_spots[id])
		var house := GameState.get_organization(id)
		room[id] = _radius_of(house) + SPOT_MARGIN
		give[id] = NOBLE_YIELD if house != null \
			and house.standing == Organization.Standing.NOBLE else 1.0

	for pass_index in RELAX_PASSES:
		var settled := true
		for i in ids.size():
			for j in range(i + 1, ids.size()):
				var a: StringName = ids[i]
				var b: StringName = ids[j]
				var apart: Vector2 = (_spots[b] - _spots[a]) * Vector2(SIDEWAYS, 1.0)
				var wanted: float = float(room[a]) + float(room[b])
				var gap := apart.length()
				if gap >= wanted:
					continue
				settled = false
				# Two families placed at exactly the same point have no direction
				# to move apart in, so one is chosen from their ids.
				var away: Vector2 = apart / gap if gap > 0.01 \
					else Vector2(cos(float(absi(hash(a)) % 360)), sin(float(absi(hash(b)) % 360)))
				var push := away * (wanted - gap)
				var yield_a: float = float(give[a])
				var yield_b: float = float(give[b])
				var share: float = yield_a + yield_b
				# Held to the field as it goes: done once at the end, it piled
				# whoever had been pushed over the edge up along it.
				_spots[a] = _on_field(_spots[a] - push * (yield_a / share))
				_spots[b] = _on_field(_spots[b] + push * (yield_b / share))
		if settled:
			break


static func _on_field(at: Vector2) -> Vector2:
	return at.clamp(Vector2(60.0, 60.0), FIELD - Vector2(60.0, 60.0))


## Everyone the chosen family answers to, is answered by, or has an opinion of.
func _settle_lit() -> void:
	_lit.clear()
	if _selected_id == &"":
		return
	_lit[_selected_id] = true
	var house := GameState.get_organization(_selected_id)
	if house == null:
		return
	if house.standing == Organization.Standing.RETAINER:
		if house.liege_house_id != &"":
			_lit[house.liege_house_id] = true
		_light_grudges()
		return
	for retainer in Retainers.retainers_of(_selected_id):
		_lit[retainer.org_id] = true
	for id in _spots:
		var other := GameState.get_organization(id)
		if other == null or other.org_id == _selected_id:
			continue
		if other.standing != Organization.Standing.NOBLE:
			continue
		var value := (HouseRelations.relation(_selected_id, id)
			+ HouseRelations.relation(id, _selected_id)) * 0.5
		if absf(value) >= RELATION_FLOOR:
			_lit[id] = true
	_light_grudges()


func _light_grudges() -> void:
	for g in Grudges.live():
		var holder := Grudges.holder_of(g)
		var target := StringName(g["target"])
		if holder == _selected_id and _spots.has(target):
			_lit[target] = true
		elif target == _selected_id and _spots.has(holder):
			_lit[holder] = true


## A line is only worth its full weight when it is one of the chosen family's.
func _tie_is_lit(a: StringName, b: StringName) -> bool:
	return _selected_id == &"" or a == _selected_id or b == _selected_id


func _seat_of(house: Organization) -> StringName:
	if house.dynasty_seat_settlement_id != &"":
		return house.dynasty_seat_settlement_id
	return house.held_settlement_ids[0] if not house.held_settlement_ids.is_empty() else &""


func _radius_of(house: Organization) -> float:
	var base: float = 16.0 if house.standing == Organization.Standing.NOBLE else 9.0
	return base + 22.0 * clampf(house.power_score / 70.0, 0.0, 1.0)


# ------------------------------------------------------------------ drawing

func _draw_field() -> void:
	# Twice over: everything the chosen family is not part of first, then its own
	# ties on top, so a lit line is never crossed out by a dim one drawn later.
	_draw_relations(false)
	_draw_allegiances(false)
	_draw_grudges(false)
	_draw_relations(true)
	_draw_allegiances(true)
	_draw_grudges(true)
	_place_names()
	for id: StringName in _spots:
		# A name that was asked for and had nowhere else to go stands where a family
		# with no part in the matter would be.
		if not _hidden.has(id):
			_draw_house(GameState.get_organization(id))
	_draw_names()


## What the great families think of each other. Only ties strong enough to have a
## name are drawn, or the field is a ball of string.
func _draw_relations(lit_pass: bool) -> void:
	var nobles: Array[Organization] = []
	for id in _spots:
		var house := GameState.get_organization(id)
		if house != null and house.standing == Organization.Standing.NOBLE:
			nobles.append(house)

	for i in nobles.size():
		for j in range(i + 1, nobles.size()):
			var a := nobles[i]
			var b := nobles[j]
			var value := (HouseRelations.relation(a.org_id, b.org_id)
				+ HouseRelations.relation(b.org_id, a.org_id)) * 0.5
			if absf(value) < RELATION_FLOOR:
				continue
			var lit := _tie_is_lit(a.org_id, b.org_id)
			if lit != lit_pass:
				continue
			var colour: Color = Palette.GOOD if value > 0.0 else Palette.DANGER
			colour.a = clampf(absf(value), 0.25, 0.9) * (1.0 if lit else UNLIT)
			var weight := absf(value) * 5.0 * (LIT_WIDTH if lit else 1.0)
			_canvas.draw_line(_canvas.to_screen(_spots[a.org_id]),
				_canvas.to_screen(_spots[b.org_id]), colour,
				maxf(1.0, weight * _canvas.view_zoom))


## 遺恨: a broken line from the family that holds the grudge to the one it is
## held against, ending in a point, heavier the deeper it goes.
func _draw_grudges(lit_pass: bool) -> void:
	for g in Grudges.live():
		var holder := Grudges.holder_of(g)
		var target := StringName(g["target"])
		if not _spots.has(holder) or not _spots.has(target):
			continue
		var lit := _tie_is_lit(holder, target)
		if lit != lit_pass:
			continue
		var strength := minf(1.0, Grudges.strength_of(g))
		var colour := GRUDGE_COLOUR
		colour.a = clampf(0.35 + strength * 0.6, 0.35, 0.95) * (1.0 if lit else UNLIT)
		var from := _canvas.to_screen(_spots[holder])
		var to := _canvas.to_screen(_spots[target])
		var along := (to - from)
		if along.length() < 1.0:
			continue
		var dir := along.normalized()
		var stop := to - dir * (_radius_of(GameState.get_organization(target)) + 4.0) * _canvas.view_zoom
		var width := maxf(1.0, (1.0 + strength * 2.5) * (LIT_WIDTH if lit else 1.0) * _canvas.view_zoom)
		_canvas.draw_dashed_line(from, stop, colour, width, 7.0 * _canvas.view_zoom)
		var side := Vector2(-dir.y, dir.x) * 6.0 * _canvas.view_zoom
		_canvas.draw_colored_polygon(PackedVector2Array([stop, stop - dir * 12.0 * _canvas.view_zoom
			+ side, stop - dir * 12.0 * _canvas.view_zoom - side]), colour)


## And how far the households below them can be trusted.
func _draw_allegiances(lit_pass: bool) -> void:
	for id in _spots:
		var house := GameState.get_organization(id)
		if house == null or house.standing != Organization.Standing.RETAINER:
			continue
		if not _spots.has(house.liege_house_id):
			continue
		var lit := _tie_is_lit(id, house.liege_house_id)
		if lit != lit_pass:
			continue
		var colour := Palette.severity(1.0 - house.loyalty)
		colour.a = 0.75 * (1.0 if lit else UNLIT)
		_canvas.draw_line(_canvas.to_screen(_spots[id]),
			_canvas.to_screen(_spots[house.liege_house_id]), colour,
			maxf(1.0, (2.0 * (LIT_WIDTH if lit else 1.0)) * _canvas.view_zoom))


func _draw_house(house: Organization) -> void:
	if house == null:
		return
	var centre := _canvas.to_screen(_spots[house.org_id])
	var radius := _radius_of(house) * _canvas.view_zoom
	var noble := house.standing == Organization.Standing.NOBLE
	var fill: Color = Heraldry.of_org(house)
	# A family with no part in the chosen one's affairs stays on the field, but
	# recedes into it.
	var dim: float = 1.0 if _is_lit(house.org_id) else UNLIT_HOUSE

	# Each family stands on the field under its own arms: the same shield it
	# flies on the map, so a house is one thing on every screen.
	_canvas.draw_circle(centre, radius, Color(0.09, 0.08, 0.065))
	_canvas.draw_arc(centre, radius, 0, TAU, 28, _shade(fill, dim * (1.0 if noble else 0.7)),
		maxf(1.0, 2.0 * _canvas.view_zoom), true)
	Crest.draw(_canvas, house, centre, radius * (1.36 if noble else 1.3), dim < 1.0)
	if _crowned.has(house.org_id):
		_canvas.draw_arc(centre, radius + 6.0 * _canvas.view_zoom, 0, TAU, 32,
			_shade(Palette.ACCENT, dim), maxf(1.5, 2.5 * _canvas.view_zoom), true)
		Glyph.draw(_canvas, &"crown", centre - Vector2(0, radius + 15.0 * _canvas.view_zoom + 4.0),
			18.0, _shade(Palette.ACCENT, dim))
	if house.org_id == _selected_id:
		_canvas.draw_arc(centre, radius + 12.0 * _canvas.view_zoom, 0, TAU, 32,
			Palette.TEXT, 2.5, true)


func _is_lit(id: StringName) -> bool:
	return _selected_id == &"" or _lit.has(id)


# -------------------------------------------------------------------- the names

## Finds room for the names, those that matter most first: the chosen family,
## whoever it is tied to, the houses of rulers, the other great houses by
## strength, and close in the households in service. A name goes under its arms,
## or over them or beside them where that is taken; one with nowhere to go is
## left out rather than written across another.
func _place_names() -> void:
	var now: Array = [_canvas.view_zoom, _selected_id, _settled_for.hash()]
	if now == _labels_for:
		return
	_labels_for = now
	_labels = []
	_hidden = {}
	var zoom := _canvas.view_zoom
	var ids: Array[StringName] = []
	var arms: Dictionary[StringName, Rect2] = {}
	for id: StringName in _spots:
		var house := GameState.get_organization(id)
		var reach := _radius_of(house) * zoom
		arms[id] = Rect2(_spots[id] * zoom, Vector2.ZERO).grow(reach * 0.86)
		if house.is_noble() or zoom >= HOUSEHOLDS_NAMED or (_selected_id != &"" and _lit.has(id)):
			ids.append(id)
	ids.sort_custom(func(a: StringName, b: StringName) -> bool:
		var x := _weight_of(a)
		var y := _weight_of(b)
		return x > y if x != y else String(a) < String(b))
	var taken: Array[Rect2] = []
	for id in ids:
		var house := GameState.get_organization(id)
		var noble := house.is_noble()
		var lines: Array = [[house.short_name(), Palette.FONT_BODY if noble else Palette.FONT_CAPTION]]
		# Its rank, and its first seat beside a head of state if it has one.
		if noble and (zoom >= CLOSE_IN or (_selected_id != &"" and _lit.has(id))):
			var called := HouseRank.title_of_house(house)
			var held := Offices.held_by(id)
			if not held.is_empty():
				called += ("・" if called != "" else "") + Offices.label_of(held[0]["key"], held[0]["polity"])
			if called != "":
				lines.append([called, Palette.FONT_CAPTION])
		var room := _room_for(id, lines, arms, taken, false)
		# One of those that were asked for is worth crossing somebody's arms for, if
		# it is not one of theirs; and its name alone is better than nothing.
		if room.is_empty() and lines.size() > 1:
			room = _room_for(id, lines.slice(0, 1), arms, taken, false)
		if room.is_empty() and _selected_id != &"" and _lit.has(id):
			room = _room_for(id, lines.slice(0, 1), arms, taken, true)
		# And the one that was chosen is never without its name.
		if room.is_empty() and id == _selected_id:
			room = _room_for(id, lines.slice(0, 1), {}, taken, true)
		if not room.is_empty():
			var box := Rect2(room["at"], room["size"])
			taken.append(box)
			_labels.append(room)
			for other in arms:
				if other != id and _selected_id != &"" and not _lit.has(other) and arms[other].intersects(box):
					_hidden[other] = true


## Where these lines can go about a family's arms, or {} if nowhere.
func _room_for(id: StringName, lines: Array, arms: Dictionary[StringName, Rect2], taken: Array[Rect2],
		pushing: bool) -> Dictionary:
	var font := _canvas.get_theme_default_font()
	var zoom := _canvas.view_zoom
	var box := Vector2(0, 2)
	for line: Array in lines:
		box.x = maxf(box.x, font.get_string_size(line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, line[1]).x)
		box.y += float(line[1]) + 5.0
	var middle: Vector2 = _spots[id] * zoom
	var reach := _radius_of(GameState.get_organization(id)) * zoom + (14.0 * zoom if id == _selected_id else 4.0)
	var above := reach + (26.0 if _crowned.has(id) else 2.0)
	var slant := reach * 0.7 + 3.0
	for at: Vector2 in [middle + Vector2(-box.x * 0.5, reach), middle + Vector2(-box.x * 0.5, -above - box.y),
			middle + Vector2(reach + 4.0, -box.y * 0.5), middle + Vector2(-reach - 4.0 - box.x, -box.y * 0.5),
			middle + Vector2(slant, slant - 6.0), middle + Vector2(-slant - box.x, slant - 6.0),
			middle + Vector2(slant, -slant - box.y + 6.0), middle + Vector2(-slant - box.x, -slant - box.y + 6.0)]:
		var room := Rect2(at, box)
		if taken.any(func(other: Rect2) -> bool: return other.intersects(room)):
			continue
		if arms.keys().any(func(other: StringName) -> bool:
				return other != id and not (pushing and not _lit.has(other)) and arms[other].intersects(room)):
			continue
		return {"id": id, "at": at, "size": box, "lines": lines}
	return {}


func _weight_of(id: StringName) -> float:
	var house := GameState.get_organization(id)
	return house.power_score + (4000.0 if id == _selected_id else 0.0) \
		+ (2000.0 if _selected_id != &"" and _lit.has(id) else 0.0) \
		+ (1000.0 if _crowned.has(id) else 0.0) + (500.0 if house.is_noble() else 0.0)


func _draw_names() -> void:
	var font := _canvas.get_theme_default_font()
	for label in _labels:
		var id: StringName = label["id"]
		var dim := 1.0 if _is_lit(id) else 0.6
		var at: Vector2 = _canvas.view_offset + label["at"]
		var box: Vector2 = label["size"]
		var first := true
		for line: Array in label["lines"]:
			var points: int = line[1]
			var wide := font.get_string_size(line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
			at.y += float(points) + 5.0
			var where := Vector2(at.x + (box.x - wide) * 0.5, at.y - 4.0)
			_canvas.draw_string_outline(font, where, line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, points, 6,
				Color(Palette.BG, 0.9))
			_canvas.draw_string(font, where, line[0], HORIZONTAL_ALIGNMENT_LEFT, -1, points,
				_shade(Palette.TEXT if first and points == Palette.FONT_BODY
					else Palette.TEXT_MUTED.lightened(0.2), dim))
			first = false


## What the lines mean, always in sight; and what to do, until it has been done.
func _draw_legend() -> void:
	var font := _legend.get_theme_default_font()
	_legend.draw_rect(Rect2(Vector2.ZERO, _legend.size), Color(Palette.BG, 0.86))
	var ink := Palette.TEXT_MUTED.lightened(0.2)
	var x := 14.0
	for entry: Array in [["友好", Palette.GOOD, 3.0], ["反目", Palette.DANGER, 3.0], ["遺恨", GRUDGE_COLOUR, 0.0],
			["側近の忠誠", Palette.GOOD, 1.0]]:
		var from := Vector2(x, 20.0)
		var to := from + Vector2(34, 0)
		if entry[0] == "側近の忠誠":
			_legend.draw_line(from, from + Vector2(17, 0), Palette.GOOD, 1.6)
			_legend.draw_line(from + Vector2(17, 0), to, Palette.DANGER, 1.6)
			_legend.draw_arc(from + Vector2(6, 0), 6.0, 0, TAU, 20, ink, 1.6, true)
		elif entry[0] == "遺恨":
			_legend.draw_dashed_line(from, to - Vector2(8, 0), GRUDGE_COLOUR, 2.4, 6.0)
			_legend.draw_colored_polygon(PackedVector2Array([to, to + Vector2(-10, -5), to + Vector2(-10, 5)]), GRUDGE_COLOUR)
		else:
			_legend.draw_line(from, to, entry[1], entry[2])
		_legend.draw_string(font, Vector2(x + 41.0, 26.0), entry[0], HORIZONTAL_ALIGNMENT_LEFT, -1,
			Palette.FONT_CAPTION, ink)
		x += 41.0 + font.get_string_size(entry[0], HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION).x + 20.0
	Glyph.draw(_legend, &"crown", Vector2(x + 9.0, 20.0), 20.0, Palette.ACCENT)
	_legend.draw_string(font, Vector2(x + 24.0, 26.0), "国の長の家", HORIZONTAL_ALIGNMENT_LEFT, -1,
		Palette.FONT_CAPTION, ink)
	_legend.draw_string(font, Vector2(14.0, 54.0), "家に触れると、その家の縁が浮かぶ。紫の線に触れると因縁が開く"
		if _selected_id == &"" else "明るいのは%sと縁のある家。何もない所に触れると全体へ"
			% GameState.get_organization(_selected_id).short_name(),
		HORIZONTAL_ALIGNMENT_LEFT, _legend.size.x - 24.0, Palette.FONT_CAPTION, Palette.TEXT_MUTED)


## The same colour, further away.
func _shade(colour: Color, amount: float) -> Color:
	if is_equal_approx(amount, 1.0):
		return colour
	var out := colour
	out.a *= amount
	return out


# ------------------------------------------------------------------ tapping

func _on_tapped(world_position: Vector2) -> void:
	var meant := _house_at(world_position)
	var grudge := _grudge_at(world_position)
	if meant == &"" and not grudge.is_empty():
		_open_saga(grudge[0], grudge[1])
		return
	if meant == &"":
		meant = _house_at(world_position, LOOSE_REACH)
	if meant != &"":
		_select(meant)
		return
	# Nothing there: back to the whole field, wherever the view had been taken.
	_detail.close()
	_frame(true)


## The family a finger at this place on the field means, or none: the nearest of
## those it touches, by what is drawn or by the width of a finger. `loosely` is a
## wider reach on the field itself.
func _house_at(at: Vector2, loosely := 0.0) -> StringName:
	var out := &""
	var nearest := INF
	for id: StringName in _spots:
		var away := (_spots[id] as Vector2).distance_to(at)
		var reach := maxf(HOUSE_REACH / _canvas.view_zoom, _radius_of(GameState.get_organization(id)) + 16.0)
		if away <= maxf(reach, loosely) and away < nearest:
			nearest = away
			out = id
	return out


func _select(id: StringName) -> void:
	_selected_id = id
	_on_behalf_of = &""
	_settle_lit()
	_show_detail(id)
	_bring_the_chosen_clear()
	_canvas.queue_redraw()


func _open_saga(a: StringName, b: StringName) -> void:
	_saga = [a, b]
	# Another may have been opened by the time this one has faded.
	var mine := _saga
	SagaSheet.open(self, a, b).closed.connect(func() -> void: if is_same(mine, _saga): _saga = [])


## The two families whose grudge's line was tapped, unless a family itself was.
func _grudge_at(at: Vector2) -> Array[StringName]:
	var out: Array[StringName] = []
	if _house_at(at) != &"":
		return out
	var nearest := EDGE_REACH / _canvas.view_zoom
	for g in Grudges.live():
		var holder := Grudges.holder_of(g)
		var target := StringName(g["target"])
		if not _spots.has(holder) or not _spots.has(target) or not _tie_is_lit(holder, target):
			continue
		var away := Geometry2D.get_closest_point_to_segment(at, _spots[holder], _spots[target]).distance_to(at)
		if away < nearest:
			nearest = away
			out = [holder, target]
	return out


# --------------------------------------------------------------------- the sheet

## The chosen family's ties in words, written out again only when they have
## changed: a row made anew under a finger never hears it lift.
func _show_detail(id: StringName) -> void:
	var house := GameState.get_organization(id)
	var ties := HouseTies.standing(house)
	var married := HouseTies.marriages(house)
	var resented := HouseTies.grudges(house)
	var now: Array = [id, house.display_name, _source.standing(id), _source.kin(id), ties, married, resented]
	if _detail.visible and now == _said:
		return
	_said = now
	var sections: Array[Dictionary] = []
	LineageSource.add_section(sections, &"standing", "間柄", ties)
	LineageSource.add_section(sections, &"marriages", "婚姻", married)
	LineageSource.add_section(sections, &"grudges", "遺恨", resented if not resented.is_empty()
		else [LineageSource.text_block("", "恨みも、恨まれる覚えもない。")])
	LineageSource.add_section(sections, &"sagas", "因縁", func() -> Array: return HouseTies.sagas(house))
	var actions: Array[Dictionary] = []
	for way in Ways.of(id, "relations"):
		actions.append({"text": way["text"], "primary": actions.is_empty(),
			"call": func() -> void: reveal_requested.emit(way["focus"])})
	_detail.present({"id": id, "title": _source.title(id), "epithet": "", "line": _source.standing(id),
		"picture": CrestIcon.make(id, 74), "kin": _source.kin(id), "sections": sections, "actions": actions})
	_legend.queue_redraw()


## A family on this field is gone to on it; anybody else, in 系譜.
func _follow(id: StringName) -> void:
	if _spots.has(id):
		reveal_requested.emit({"tab": "relations", "org": id, "stage": _detail.stage, "chip": _detail.chip})
	else:
		reveal_requested.emit(id)


func _on_led(focus: Dictionary) -> void:
	if focus.has("saga"):
		_open_saga(focus["saga"][0], focus["saga"][1])
	else:
		reveal_requested.emit(focus)


func _on_detail_closed() -> void:
	_selected_id = &""
	_on_behalf_of = &""
	_said = []
	_settle_lit()
	# The view was fitted over the sheet; without it the whole field has the room
	# again, unless the reader has since gone somewhere of their own.
	if _framed and _is_where_put():
		_frame(true)
	_legend.queue_redraw()
	_canvas.queue_redraw()
