extends Control

## The world at a glance.
##
## The land itself is drawn by a shader (ui/shaders/world_map.gdshader): every
## region is the ground nearer its own town than any other, on a continent with a
## hatched coast and open sea beyond. Over it this script draws what a reader
## needs to find — roads between neighbours, the lie of the land, the towns
## themselves sized by how many live there, the capital's crown — and, when
## something happens somewhere, a ripple at that place so the eye knows where to
## look.
##
## What the regions are coloured by is the reader's choice: who holds them, what
## they believe, which state they answer to, how angry they are, what they live
## on, how much passes through. One map, six questions.

## Asks the shell to follow something — an id for the family tree, or a focus
## naming a screen and what to show on it — or only to go to a screen.
signal reveal_requested(target: Variant)
signal tab_requested(id: String)

const MAP_SIZE := Vector2(1000, 1450)

enum Overlay { HOUSE, FAITH, REALM, UNREST, INDUSTRY, TRADE }

const OVERLAYS := [
	{"id": Overlay.HOUSE, "label": "支配家"},
	{"id": Overlay.FAITH, "label": "信仰"},
	{"id": Overlay.REALM, "label": "国"},
	{"id": Overlay.UNREST, "label": "不満"},
	{"id": Overlay.INDUSTRY, "label": "産業"},
	{"id": Overlay.TRADE, "label": "交易"},
]

## How long a ripple stays on the map, in seconds of real time.
const PING_LIFE := 3.2
const MAX_PINGS := 7
## Labels standing over one town at a time; any more are counted.
const TAGS_PER_PLACE := 2
## How far outside a label a finger still counts as on it.
const TAG_REACH := 10.0

## How far a region's ground reaches from its town, in map units: what has to be
## on the screen for the world to be all in view.
const LAND_REACH := Vector2(165, 190)
const EDGE := 10.0
## How often a second the small flames are drawn anew, and from what anger there is one.
const FLICKER := 8.0
const RESTLESS := 0.45
## No town is drawn smaller than this on the screen, or its arms are a speck.
const LEAST_TOWN := 30.0

## Below the first of these a place is drawn as a hamlet, above the second as a
## city; and how much bigger the mark of a city this size is than of nowhere.
const HAMLET := 1200.0
const CITY := 6000.0
const GREAT_CITY := 12000.0
## The worth of the traffic along a road that fills the breadth it is drawn with.
const BUSY_ROAD := 60.0
## A town is coloured against the busiest of its day, but no world looks busy
## whose busiest town sees less than this.
const BUSY_TOWN := 15.0

@onready var _canvas: PannableCanvas = $Canvas
@onready var _detail: RegionSheet = $Detail

var _selected_id: StringName = &""
var _rename_dialog: RenameDialog
var _overlay: int = Overlay.HOUSE

var _land: ColorRect
var _land_material: ShaderMaterial
## What moves by itself is drawn on sheets of its own — the ripples behind the
## towns, the flickering marks and the rising labels before them — so that a flame
## does not mean drawing every town and road again.
var _ripples: Control
var _marks: Control
## Where everything stands at the present zoom, and what it was worked out from.
var _layout: MapLayout
var _laid_for: Array = []
## A season has passed since it was last compared with what stands there: done once a
## frame, for a run to the next turning point puts several into one.
var _look_again := false
var _chips: HBoxContainer
var _chips_back: ColorRect
var _legend: MapLegend
var _caravans: MapCaravans
## The legend entry whose regions are picked out from the rest.
var _lit: StringName = &""
## The line under the buttons: what is brewing, and at its end what is running and
## who is watched, each a mark that lets down a row of its own when it is asked for.
var _line: HBoxContainer
var _running: CalamityStrip
var _watch: WatchStrip
var _running_badge: HeadButton
var _watch_badge: HeadButton
## Which row is let down: &"running", &"watched" or none.
var _drawer: StringName = &""
var _whole: Button
var _hand: RegionHandSheet
## The view that shows the whole world: zoom, and offset. The map keeps to it
## until the reader moves it, whatever happens to the size of the screen.
var _fit_zoom := 0.0
var _fit_offset := Vector2.ZERO
## Where the whole-world view was slid to so that an open town's record would not
## cover the town; INF when it was not.
var _slid_to := Vector2.INF
var _portents: PortentStrip

## Settlement ids in a fixed order, so index n in the shader is always the same
## town between one frame and the next.
var _order: Array[StringName] = []
## The traffic through the busiest town, while the map is coloured by it.
var _busiest := BUSY_TOWN
var _pings: Array = []
## The labels now standing over the map, as `_place_tags` lays them out.
var _tags: Array[Dictionary] = []
## What is running and how many years each has left, when last shown.
var _abroad: Array = []
var _clock := 0.0


func _ready() -> void:
	_build_land()
	_build_chips()
	_build_line()
	_build_legend()
	_build_whole_button()
	move_child(_detail, -1)

	_canvas.draw.connect(_draw_map)
	_ripples = _sheet_over_land(_draw_ripples)
	_ripples.show_behind_parent = true
	_caravans = MapCaravans.over(_canvas, MAP_SIZE, layout)
	_marks = _sheet_over_land(_draw_marks)
	_canvas.canvas_tapped.connect(_on_tapped)
	Oracle.prophecies_changed.connect(_canvas.queue_redraw)
	_canvas.resized.connect(_on_resized)
	visibility_changed.connect(_on_resized)
	_line.resized.connect(_on_resized)
	EventBus.tick_advanced.connect(_on_tick)
	EventBus.game_loaded.connect(_on_world_changed)
	EventBus.world_reset.connect(_on_world_changed)
	EventBus.event_recorded.connect(_on_event)
	_detail.visible = false
	_detail.closed.connect(_close_detail)
	_detail.focus_requested.connect(func(focus: Dictionary): reveal_requested.emit(focus))
	_detail.hand_requested.connect(_open_hand)
	_detail.rename_requested.connect(_on_rename_pressed)
	_detail.height_changed.connect(func():
		_sync_line()
		_keep_selection_clear_of_detail(_selected_id))

	_rename_dialog = RenameDialog.new()
	add_child(_rename_dialog)
	_rename_dialog.name_applied.connect(func(_id): _refresh())

	_reorder()
	await get_tree().process_frame
	_frame_world()
	_refresh()


func on_shown() -> void:
	_refresh()


## The back button: closes the town's record.
func go_back(keep_record: bool = false) -> bool:
	if keep_record or not _detail.visible:
		return false
	_close_detail()
	return true


func _close_detail() -> void:
	_selected_id = &""
	_detail.close()
	# Reading a town in the south slid the land up out of the way. If the reader
	# has not moved it since, it goes back to where it was.
	if _is_slid():
		_frame_world()
	_refresh()


## Following something here: the town it names, or the one it happened at, is
## brought into view and opened.
func focus_on(focus: Dictionary) -> void:
	if focus.has("overlay"):
		var asked: int = {"faith": Overlay.FAITH, "trade": Overlay.TRADE}.get(focus["overlay"], Overlay.UNREST)
		_on_overlay(asked)
		# About the whole land: no one town of it is left open over it.
		if not focus.has("settlement") and _detail.visible:
			_close_detail()
	var settlements := GameState.world.settlements
	var id := StringName(focus.get("settlement", ""))
	if not settlements.has(id) and focus.has("event"):
		var e := HistoryLog.find_event(StringName(focus["event"]))
		id = LandRecord.place_of(e) if e != null else &""
	if not settlements.has(id) and focus.has("war"):
		var war := GameState.war_by_id(StringName(focus["war"]))
		if war != null and not war.battles.is_empty():
			id = StringName(war.battles.back()["settlement_id"])
	if not settlements.has(id) and focus.has("org"):
		var org := GameState.get_organization(StringName(focus["org"]))
		if org != null and org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
			var seat := CivilWar.capital_of(org)
			id = seat.id if seat != null else &""
		elif org != null:
			id = org.dynasty_seat_settlement_id
	if settlements.has(id):
		_open_town(id, int(focus.get("height", -1)))


func current_focus() -> Dictionary:
	if _selected_id == &"" or not _detail.visible:
		return {}
	return {"settlement": _selected_id, "height": _detail.height()}


func _on_world_changed() -> void:
	_pings.clear()
	_layout = null
	_selected_id = &""
	_lit = &""
	_detail.close()
	_detail.forget()
	if _hand != null and is_instance_valid(_hand.sheet):
		_hand.sheet.close()
	_hand = null
	_fit_zoom = 0.0
	_reorder()
	_frame_world()
	_refresh()


func _reorder() -> void:
	_order.clear()
	for id in GameState.world.settlements:
		_order.append(id)
	_order.sort_custom(func(a, b): return String(a) < String(b))
	# A world seed shifts the noise, so two worlds do not share a coastline.
	if _land_material != null:
		var s := float(GameState.world.seed % 9973) / 9973.0
		_land_material.set_shader_parameter("noise_shift", Vector2(s, fmod(s * 7.13, 1.0)))


func _on_rename_pressed() -> void:
	var s: SettlementState = GameState.world.settlements.get(_selected_id)
	if s != null:
		_rename_dialog.open_for_settlement(_selected_id, s.display_name)


func _on_tick(tick: int) -> void:
	if not is_visible_in_tree():
		return
	# A calamity begins, ends and enters another of its years in any season.
	if tick % SimConfig.TICKS_PER_YEAR == 0 or _abroad != _abroad_now():
		_refresh()
		return
	_look_again = true
	if _selected_id != &"":
		# A lord can die in any season too; the sheet rebuilds only what changed.
		_detail.refresh()


func _abroad_now() -> Array:
	return GameState.world.active_disasters.map(func(inst: DisasterInstance) -> Array:
		return [inst.disaster_id, RegionSheet.years_left(inst)])


func _refresh() -> void:
	_abroad = _abroad_now()
	_sync_land()
	_rebuild_legend()
	_running.refresh()
	_sync_line()
	_canvas.queue_redraw()
	if _selected_id != &"":
		_detail.refresh()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if _look_again:
		_look_again = false
		if _laid_for != _what_stands():
			_canvas.queue_redraw()
	if not _pings.is_empty():
		for ping in _pings:
			ping["age"] = float(ping["age"]) + delta
		_pings = _pings.filter(func(p): return float(p["age"]) < PING_LIFE)
		_ripples.queue_redraw()
		_marks.queue_redraw()
	# The flames flicker and what is foretold glows while time runs; stopped, the
	# map is a picture and costs what one does.
	if SimClock.time_scale <= 0.0:
		return
	_clock += delta
	if int(_clock * FLICKER) != int((_clock - delta) * FLICKER) and _has_flickering():
		_marks.queue_redraw()


func _has_flickering() -> bool:
	if not Oracle.prophecies.is_empty():
		return true
	if _layout == null:
		return false
	for id in _layout.towns:
		for mark: Dictionary in _layout.towns[id]["marks"]:
			if mark["kind"] in [&"unrest", &"battle"]:
				return true
	return false


func _sheet_over_land(drawing: Callable) -> Control:
	var out := Control.new()
	out.mouse_filter = Control.MOUSE_FILTER_IGNORE
	out.set_anchors_preset(Control.PRESET_FULL_RECT)
	out.draw.connect(drawing)
	_canvas.add_child(out)
	_canvas.draw.connect(out.queue_redraw)
	return out


## Shows the whole world in what is left of the screen between the controls laid
## over it. Does nothing until the map can be seen: beneath the title it has no
## size worth fitting to.
func _frame_world() -> void:
	if not _can_frame():
		return
	var land := _land_bounds()
	var top := _controls_end()
	var bottom := Palette.TOUCH_MIN + EDGE
	var room := Rect2(0, top, _canvas.size.x, _canvas.size.y - top - bottom)
	_fit_zoom = clampf(minf(room.size.x / land.size.x, room.size.y / land.size.y),
		_canvas.min_zoom, _canvas.max_zoom)
	_fit_offset = room.get_center() - land.get_center() * _fit_zoom
	_canvas.view_zoom = _fit_zoom
	_canvas.view_offset = _fit_offset
	_slid_to = Vector2.INF
	_canvas.queue_redraw()


## Below the buttons, the line under them, and a row the reader has let down.
func _controls_end() -> float:
	var row: float = {&"running": _running.size.y, &"watched": _watch.size.y}.get(_drawer, 0.0)
	return _line.position.y + _line.size.y + row + 4.0


func _can_frame() -> bool:
	return is_visible_in_tree() and _canvas.size.x >= 1.0 and _canvas.size.y > 200.0 \
		and not GameState.world.settlements.is_empty()


## The box around every region's ground, no wider than the map.
func _land_bounds() -> Rect2:
	var out := Rect2()
	for id: StringName in GameState.world.settlements:
		var at: Vector2 = GameState.world.settlements[id].position * MAP_SIZE
		var ground := Rect2(at - LAND_REACH, LAND_REACH * 2.0)
		out = ground if out.size == Vector2.ZERO else out.merge(ground)
	return out.intersection(Rect2(Vector2.ZERO, MAP_SIZE))


## The screen has changed shape, or has only now been shown. A world never yet
## framed is framed, and one the reader has not moved stays framed.
func _on_resized() -> void:
	if _fit_zoom <= 0.0 or _is_whole():
		_frame_world()
	_sync_land()


func _is_whole() -> bool:
	return is_equal_approx(_canvas.view_zoom, _fit_zoom) \
		and _canvas.view_offset.distance_to(_fit_offset) < 2.0


func _is_slid() -> bool:
	return _slid_to.is_finite() and is_equal_approx(_canvas.view_zoom, _fit_zoom) \
		and _canvas.view_offset.distance_to(_slid_to) < 2.0


## 「全体」: back to the whole world, there only once it has been left.
func _build_whole_button() -> void:
	_whole = Button.new()
	_whole.text = "全体"
	Palette.style_action(_whole, false)
	_whole.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_whole.offset_left = -96
	_whole.offset_right = -EDGE
	_whole.offset_top = -Palette.TOUCH_MIN - 8
	_whole.offset_bottom = -8
	_whole.visible = false
	_whole.pressed.connect(_frame_world)
	add_child(_whole)


# ------------------------------------------------------------------ the land

func _build_land() -> void:
	_land_material = MapMaterial.create()
	_land_material.set_shader_parameter("map_size", MAP_SIZE)
	_land_material.set_shader_parameter("aspect", Vector2(1.0, MAP_SIZE.y / MAP_SIZE.x))

	_land = ColorRect.new()
	_land.material = _land_material
	_land.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_land.show_behind_parent = true
	_land.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.add_child(_land)


## Hands the shader everything it draws from: where the towns are, what colour
## each region is under the current question, how angry each is, and whatever
## calamity is abroad.
func _sync_land() -> void:
	if _land_material == null:
		return
	var sites := PackedVector2Array()
	var tints: Array = []
	var unrest := PackedFloat32Array()
	var selected := -1
	if _overlay == Overlay.TRADE:
		_busiest = BUSY_TOWN
		for id in _order:
			_busiest = maxf(_busiest, Trade.traffic_of(id))
	for i in _order.size():
		var s: SettlementState = GameState.world.settlements.get(_order[i])
		if s == null:
			continue
		sites.append(s.position)
		tints.append(_tint_of(s))
		# Only real trouble smoulders, or every region glows faintly forever.
		unrest.append(clampf((s.unrest - 0.3) / 0.7, 0.0, 1.0))
		if s.id == _selected_id:
			selected = i
	var struck := _regional_calamities()
	for i in range(sites.size(), 16):
		sites.append(Vector2(-9, -9))
		tints.append(Color(0, 0, 0, 0))
		unrest.append(0.0)

	_land_material.set_shader_parameter("site_count", mini(_order.size(), 16))
	_land_material.set_shader_parameter("sites", sites)
	_land_material.set_shader_parameter("site_tint", tints)
	_land_material.set_shader_parameter("site_unrest", unrest)
	_land_material.set_shader_parameter("selected_site", selected)
	_sync_view()

	var fx := _calamity()
	_land_material.set_shader_parameter("fx_kind", fx["kind"])
	_land_material.set_shader_parameter("fx_strength", fx["strength"])
	_land_material.set_shader_parameter("site_fx_kind", struck[0])
	_land_material.set_shader_parameter("site_fx_strength", struck[1])


func _sync_view() -> void:
	if _land_material == null:
		return
	_land_material.set_shader_parameter("canvas_size", _canvas.size)
	_land_material.set_shader_parameter("view_offset", _canvas.view_offset)
	_land_material.set_shader_parameter("view_zoom", _canvas.view_zoom)


func _tint_of(s: SettlementState) -> Color:
	var c := _colour_of(s)
	# With one entry of the legend picked out, the rest of the land steps back.
	if _lit != &"" and _key_of(s) != _lit:
		c.a *= 0.22
	return c


func _colour_of(s: SettlementState) -> Color:
	match _overlay:
		Overlay.UNREST:
			var c := Palette.severity(s.unrest)
			c.a = 0.35 + 0.65 * s.unrest
			return c
		Overlay.INDUSTRY:
			return Color(Heraldry.of_industry(s.industry), 1.0)
		Overlay.TRADE:
			var busy := clampf(Trade.traffic_of(s.id) / _busiest, 0.0, 1.0)
			return Color(Color("4a4238").lerp(Palette.ACCENT, busy), 0.45 + 0.5 * busy)
	var key := _key_of(s)
	if GameState.get_organization(key) == null:
		return Color(0, 0, 0, 0)
	return Color(Heraldry.of_id(key), 1.0)


## What a region is coloured for under the present question.
func _key_of(s: SettlementState) -> StringName:
	match _overlay:
		Overlay.HOUSE:
			return s.ruling_house_id
		Overlay.FAITH:
			return s.religion_id
		Overlay.REALM:
			return s.controlling_org_id
		Overlay.INDUSTRY:
			return s.industry
	return &""


## The worst thing happening to the whole world right now, for the shader to
## show: the land takes the marks of the one that matters most. What has been
## laid on one place alone is drawn there (`_regional_calamities`).
func _calamity() -> Dictionary:
	var best_kind := 0
	var best := 0.0
	var tick := SimClock.current_tick
	for inst in GameState.world.active_disasters:
		if inst.target_settlement_id != &"":
			continue
		var remaining: float = 1.0 - float(tick - inst.start_tick) / maxf(1.0, float(inst.duration_ticks))
		var strength: float = clampf(remaining, 0.0, 1.0) * clampf(inst.magnitude, 0.4, 1.4)
		var kind := _fx_kind_of(inst.definition_id)
		if kind != 0 and strength > best:
			best = strength
			best_kind = kind
	return {"kind": best_kind, "strength": clampf(best, 0.0, 1.0)}


## [kind, strength] for every region in the shader's order: the stronger of what
## the god has laid on each. It fades less than a world-wide one, so that the
## place can still be told by it in its last year.
func _regional_calamities() -> Array:
	var out := MapMaterial.no_calamity()
	for inst in Oracle.regional_running():
		var i := _order.find(inst.target_settlement_id)
		if i < 0 or i >= 16:
			continue
		var strength := clampf((0.6 + 0.4 * (1.0 - inst.progress(SimClock.current_tick)))
			* inst.magnitude, 0.0, 1.0)
		if strength > float(out[1][i]):
			out[0][i] = _fx_kind_of(inst.definition_id)
			out[1][i] = strength
	return out


static func _fx_kind_of(definition_id: StringName) -> int:
	match definition_id:
		&"drought":
			return 1
		&"plague":
			return 2
		&"wildfire":
			return 3
		&"monster_incursion":
			return 4
		&"bountiful_harvest", &"mineral_strike", &"blessed_grove":
			return 5
	return 0


# -------------------------------------------------------------- the question

func _build_chips() -> void:
	# Names slide under the buttons when a record is drawn up over the land.
	_chips_back = ColorRect.new()
	_chips_back.color = Color(Palette.BG, 0.9)
	_chips_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chips_back.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_chips_back.offset_bottom = RegionSheet.FULL_LEAVES
	_chips_back.visible = false
	add_child(_chips_back)
	_chips = HBoxContainer.new()
	_chips.add_theme_constant_override("separation", 6)
	_chips.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_chips.offset_left = 10
	_chips.offset_right = -10
	_chips.offset_top = 2
	_chips.offset_bottom = 2 + Palette.TOUCH_MIN
	add_child(_chips)
	for entry in OVERLAYS:
		var chip := Button.new()
		chip.text = entry["label"]
		chip.toggle_mode = true
		chip.focus_mode = Control.FOCUS_NONE
		chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chip.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		chip.add_theme_font_size_override("font_size", Palette.FONT_BODY)
		chip.pressed.connect(_on_overlay.bind(int(entry["id"])))
		_chips.add_child(chip)
	_style_chips()


## One line under the buttons, whatever is going on: what is brewing, and marks at
## its end that let down the rest. Three rows of it took a quarter of the land.
func _build_line() -> void:
	_line = HBoxContainer.new()
	_line.add_theme_constant_override("separation", 2)
	_line.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_line.offset_left = EDGE
	_line.offset_right = -EDGE + 6.0
	_line.offset_top = 4 + Palette.TOUCH_MIN
	add_child(_line)
	# Tapping it goes to where the thing can be watched — or stays here, if the map
	# is that place.
	_portents = PortentStrip.new()
	_portents.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_line.add_child(_portents)
	_portents.chosen.connect(_on_portent)
	_portents.list_requested.connect(func(): _portents.open_list(self))
	_running_badge = _badge(&"sun", "下した災厄と恵み", &"running")
	_watch_badge = _badge(&"eye", "見守る", &"watched")

	_running = CalamityStrip.new()
	add_child(_running)
	_running.place_chosen.connect(func(id: StringName): _open_town(id))
	_running.god_requested.connect(func(): tab_requested.emit("god"))
	_watch = WatchStrip.new()
	add_child(_watch)
	_watch.reveal_requested.connect(func(focus: Dictionary): reveal_requested.emit(focus))
	for row: Control in [_running, _watch]:
		row.set_anchors_preset(Control.PRESET_TOP_WIDE)
		row.offset_left = EDGE
		row.offset_right = -EDGE
		row.offset_top = 6 + Palette.TOUCH_MIN * 2
		row.offset_bottom = row.offset_top + Palette.TOUCH_MIN
		# More is running than one row has room for.
		row.resized.connect(_on_resized)
	Watchlist.changed.connect(func():
		_sync_line()
		_canvas.queue_redraw())
	EventBus.power_recalculated.connect(func(_tick: int): if is_visible_in_tree(): _sync_line())
	_sync_line()


func _badge(glyph: StringName, called: String, drawer: StringName) -> HeadButton:
	var out := HeadButton.make(glyph, called)
	out.fill = Color(0.06, 0.05, 0.04, 0.88)
	out.pressed.connect(_on_badge.bind(drawer))
	_line.add_child(out)
	return out


func _on_badge(drawer: StringName) -> void:
	if drawer == &"watched" and Watchlist.entries.is_empty():
		WatchSheet.open(FarewellSheet.host_of(self), &"memory" if not Watchlist.unread.is_empty() else &"watched")
		return
	_let_down(&"" if _drawer == drawer else drawer)


## A row with nothing left in it goes, unless something has come to it meanwhile.
func _put_away_empty() -> void:
	if _drawer == &"running" and CalamityStrip.entries_now().is_empty() \
			or _drawer == &"watched" and Watchlist.entries.is_empty():
		_let_down(&"")


func _let_down(drawer: StringName) -> void:
	var whole := _is_whole()
	_drawer = drawer
	_sync_line()
	if whole:
		_frame_world()


## The marks at the end of the line say how much there is behind them, and which
## of the watched is in trouble without being asked.
func _sync_line() -> void:
	var running := CalamityStrip.entries_now()
	_running_badge.visible = not running.is_empty()
	if not running.is_empty():
		var harm := running.filter(func(entry: Dictionary) -> bool: return not entry["good"])
		var worst: Dictionary = harm[0] if not harm.is_empty() else running[0]
		_running_badge.mark = worst["glyph"]
		_running_badge.tint = Palette.GOOD if worst["good"] else Palette.DANGER.lightened(0.2)
		_running_badge.count = running.size()
	var watched := Watchlist.entries.size()
	_watch_badge.count = watched
	_watch_badge.dot = not Watchlist.unread.is_empty()
	_watch_badge.tint = Watching.COLOUR if watched > 0 else Palette.TEXT
	if _drawer == &"running" and running.is_empty() or _drawer == &"watched" and watched == 0:
		_put_away_empty.call_deferred()
	# A record opened all the way comes up over it.
	var clear := not _detail.visible or _detail.height() != RegionSheet.Height.FULL
	_line.visible = clear
	_chips_back.visible = _detail.visible and _detail.height() != RegionSheet.Height.LOW
	_running.visible = clear and _drawer == &"running"
	_watch.visible = clear and _drawer == &"watched"
	_running_badge.edge = _running_badge.tint if _drawer == &"running" else Color(1, 1, 1, 0.14)
	_watch_badge.edge = Watching.COLOUR if _drawer == &"watched" else Color(1, 1, 1, 0.14)
	var ailing := Watchlist.entries.any(func(entry: Dictionary) -> bool:
		return Watching.state_of(entry["id"])[1] == 1)
	if ailing and _drawer != &"watched":
		_watch_badge.edge = WatchStrip.STATE_COLOURS[1]


func _on_portent(item: Dictionary) -> void:
	var focus := Portents.focus_of(item)
	if focus["tab"] == "map":
		focus_on(focus)
	else:
		reveal_requested.emit(focus)


## The land of those being watched: settlement id -> true. A house is where it rules,
## for the seat it keeps from its founders can be another's by now; only one with
## no land of its own is marked at its seat.
func _watched_seats() -> Dictionary:
	var out := {}
	for entry in Watchlist.entries:
		var person := GameState.get_person(entry["id"])
		var house := GameState.get_organization(person.house_org_id if person != null else entry["id"])
		if house != null and house.is_active() and (person == null or person.is_alive()):
			var landed := false
			for id: StringName in GameState.world.settlements:
				if (GameState.world.settlements[id] as SettlementState).ruling_house_id == house.org_id:
					out[id] = true
					landed = true
			if not landed:
				out[house.dynasty_seat_settlement_id] = true
	return out


func _style_chips() -> void:
	for i in _chips.get_child_count():
		var chip: Button = _chips.get_child(i)
		var active := int(OVERLAYS[i]["id"]) == _overlay
		Palette.style_pill(chip, active)
		for state in ["normal", "hover", "focus", "pressed", "hover_pressed"]:
			var box := MapLegend.slim(active or state == "pressed") as SlimBox
			box.content_margin_left = 4
			box.content_margin_right = 4
			if active or state.ends_with("pressed"):
				box.fill = Palette.ACCENT
			chip.add_theme_stylebox_override(state, box)


func _on_overlay(id: int) -> void:
	_overlay = id
	_lit = &""
	_style_chips()
	_refresh()


# ------------------------------------------------------------------- legend

func _build_legend() -> void:
	_legend = MapLegend.new()
	_legend.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_legend.offset_left = EDGE
	_legend.offset_right = -104
	_legend.offset_top = -Palette.TOUCH_MIN - 4
	_legend.offset_bottom = -4
	add_child(_legend)
	_legend.lit.connect(func(key: StringName):
		_lit = key
		_refresh())
	_legend.followed.connect(func(key: StringName):
		reveal_requested.emit({"tab": "lineage", "org": key}))


## What the colours on the map currently mean, largest first.
func _rebuild_legend() -> void:
	if _legend == null:
		return
	_legend.show_entries(_legend_entries(), _lit)
	_legend.visible = _legend.visible and not _detail.visible


## Under 支配家 every town already bears its lord's arms and name, so only a
## house holding more than one is worth an entry.
func _legend_entries() -> Array[Dictionary]:
	if _overlay == Overlay.UNREST:
		return [
			{"colour": Palette.severity(0.1), "label": "穏やか"},
			{"colour": Palette.severity(0.5), "label": "不穏"},
			{"colour": Palette.severity(0.9), "label": "騒乱"},
		]
	if _overlay == Overlay.TRADE:
		var goods: Array[Dictionary] = []
		for good in Trade.GOODS:
			goods.append({"colour": MapCaravans.COLOURS[good], "label": "%sの荷" % MapCaravans.LABELS[good]})
		goods.append({"colour": Palette.ACCENT, "label": "往来の多い地"})
		return goods
	var counts := {}
	for id in GameState.world.settlements:
		var key := _key_of(GameState.world.settlements[id])
		if key != &"":
			counts[key] = int(counts.get(key, 0)) + 1
	var out: Array[Dictionary] = []
	for key: StringName in counts:
		if _overlay == Overlay.INDUSTRY:
			out.append({"key": key, "n": counts[key], "leads": false,
				"label": "%s　%d" % [Industry.label(key), counts[key]],
				"colour": Heraldry.of_industry(key)})
			continue
		var org := GameState.get_organization(key)
		if org == null or (_overlay == Overlay.HOUSE and int(counts[key]) < 2):
			continue
		var entry := {"key": key, "n": counts[key], "leads": true,
			"label": "%s　%d" % [org.short_name(), counts[key]], "colour": Heraldry.of_org(org)}
		if _overlay == Overlay.HOUSE:
			entry["house"] = key
		out.append(entry)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["n"]) > int(b["n"]) if a["n"] != b["n"] else String(a["key"]) < String(b["key"]))
	return out


# ------------------------------------------------------------------ drawing

## What stands on the land, worked out again only when it has changed: every town as
## the layout needs to know it, and the roads with what shuts them.
func layout() -> MapLayout:
	if _layout == null or float(_laid_for[0]) != _canvas.view_zoom:
		_lay_out()
	return _layout


func _lay_out() -> void:
	var now := _what_stands()
	if _layout != null and now == _laid_for:
		return
	_laid_for = now
	var facts: Array[Dictionary] = []
	facts.assign(now[1])
	var roads: Array[Dictionary] = []
	for road: Dictionary in now[2]:
		roads.append(road.duplicate())
	_layout = MapLayout.of(facts, roads, now[0], _canvas.get_theme_default_font(), _land_bounds())


func _what_stands() -> Array:
	var zoom := _canvas.view_zoom
	var capitals := _capital_ids()
	var fields := _battlefields()
	var watched := _watched_seats()
	var struck := {}
	for inst in Oracle.regional_running():
		(struck.get_or_add(inst.target_settlement_id, []) as Array).append(inst.disaster_id)
	var facts: Array[Dictionary] = []
	for id in _order:
		var s: SettlementState = GameState.world.settlements.get(id)
		if s == null:
			continue
		var house := GameState.get_organization(s.ruling_house_id)
		var marks: Array[Dictionary] = []
		for inst: StringName in struck.get(id, []):
			marks.append({"kind": &"struck", "disaster": inst})
		if fields.has(id):
			marks.append({"kind": &"battle"})
		if s.starving:
			marks.append({"kind": &"hunger"})
		if s.unrest >= RESTLESS:
			marks.append({"kind": &"unrest"})
		if not s.landmarks.is_empty():
			marks.append({"kind": &"landmark", "glyph": Glyph.thing_glyph(s.landmarks.back()["thing"])})
		var badges: Array[StringName] = []
		if watched.has(id):
			badges.append(&"eye")
		if house != null and Oracle.is_foretold(house.org_id):
			badges.append(&"sparkle")
		facts.append({"id": id, "at": s.position * MAP_SIZE, "scale": snappedf(_town_scale(s, zoom), 1.0),
			"seed": hash(String(id)), "name": s.display_name, "capital": capitals.has(id), "badges": badges,
			# Asked whose land it is, the map says so under the name.
			"under": house.short_name() if house != null and _overlay == Overlay.HOUSE else "",
			"marks": marks, "ground": _ground_of(s) if zoom >= 0.32 else &"", "grounds": 4})
	return [zoom, facts, _roads_now()]


## The marks scattered round a town say what the ground there is; asked what each
## place lives on, they say that.
func _ground_of(s: SettlementState) -> StringName:
	var work: StringName = Glyph.INDUSTRY_GLYPHS.get(s.industry, &"")
	return work if _overlay == Overlay.INDUSTRY else Glyph.GROUND_GLYPHS.get(s.terrain, work)


## The roads the world trades along (Trade): {a, b, key, cut, words, border}. One
## that crosses into a state at war with this one is the front, and shut for that.
func _roads_now() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for road in Trade.roads():
		var a: SettlementState = GameState.world.settlements.get(road["a"])
		var b: SettlementState = GameState.world.settlements.get(road["b"])
		if a == null or b == null:
			continue
		var flow: Dictionary = GameState.world.trade_flows.get(road["key"], {})
		var cut := String(flow.get("cut", ""))
		var border := &""
		if a.controlling_org_id != b.controlling_org_id:
			var war := CivilWar.war_of(a.controlling_org_id)
			border = &"front" if war != null and war.involves(b.controlling_org_id) else &"border"
			if border == &"front":
				cut = Trade.WAR
		# Asked about trade, the map says it in words.
		out.append({"a": a.position * MAP_SIZE, "b": b.position * MAP_SIZE, "key": road["key"], "cut": cut,
			"border": border, "words": "%sで不通" % Trade.CUT_LABELS.get(cut, "") if _overlay == Overlay.TRADE else ""})
	return out


func _draw_map() -> void:
	_sync_view()
	var font := _canvas.get_theme_default_font()
	var zoom := _canvas.view_zoom
	_lay_out()
	var laid := _layout
	_whole.visible = not _is_whole() and not _detail.visible and _fit_zoom > 0.0
	_draw_roads(zoom, laid)
	_canvas.draw_set_transform(_canvas.view_offset)
	for mark in laid.ground:
		Glyph.draw(_canvas, mark["glyph"], mark["at"], mark["size"], Color(Palette.INK, 0.62))
	for sign: Dictionary in laid.signs:
		_draw_sign(sign, font)
	# The rings before any town, so that none runs across a neighbour's name.
	for id in laid.towns:
		var town := laid.towns[id]
		if (town["badges"] as Array).has(&"eye"):
			_draw_watched(town, zoom)
	for id in laid.towns:
		_draw_town(id, laid.towns[id], font, zoom)
	_canvas.draw_set_transform(Vector2.ZERO)


## What flickers and what fades, over everything.
func _draw_marks() -> void:
	var laid := layout()
	_marks.draw_set_transform(_canvas.view_offset)
	var glow := 0.55 + 0.45 * sin(_clock * 3.0)
	var fields := _battlefields()
	for id in laid.towns:
		var town := laid.towns[id]
		# A family the god has foretold something of is ringed where it holds land.
		if (town["badges"] as Array).has(&"sparkle"):
			_marks.draw_arc(town["at"], town["scale"], 0, TAU, 40, Color(Palette.ACCENT, 0.2 + 0.4 * glow), 2.0, true)
		for mark: Dictionary in town["marks"]:
			_draw_mark(id, mark, float(fields.get(id, 0.0)))
	_marks.draw_set_transform(Vector2.ZERO)
	_draw_tags(_canvas.get_theme_default_font(), _canvas.view_zoom)


## Every state's seat, not only the largest one's: a divided country has two.
func _capital_ids() -> Dictionary:
	var out := {}
	for realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		var seat := CivilWar.capital_of(realm)
		if seat != null:
			out[seat.id] = true
	return out


## Where the wars under way have fought lately: settlement id -> how recent, 0..1.
func _battlefields() -> Dictionary:
	var out := {}
	var now := SimClock.current_tick
	for war in CivilWar.wars():
		for fought in war.battles:
			var age := float(now - int(fought["tick"])) / float(SimConfig.TICKS_PER_YEAR * 4)
			if age < 1.0:
				var id := StringName(fought["settlement_id"])
				out[id] = maxf(float(out.get(id, 0.0)), 1.0 - age)
	return out


## One thing that is happening at a town, or that stands there: its sign in a dark
## disc by the walls. What the god has laid on it wears round the disc how much of
## it is still to run; swords are the brighter the more recent the battle.
func _draw_mark(id: StringName, mark: Dictionary, fresh: float) -> void:
	var at: Vector2 = mark["at"]
	var radius: float = mark["radius"]
	var glyph: StringName = &"flame"
	var colour := Palette.DANGER.lightened(0.2)
	var alpha := 1.0
	var left := -1.0
	match mark["kind"]:
		&"struck":
			var inst := _running_as(mark["disaster"])
			if inst == null:
				return
			glyph = Glyph.DISASTER_GLYPHS.get(inst.definition_id, &"sun")
			if ContentRegistry.get_disaster(inst.definition_id).is_benevolent:
				colour = Palette.GOOD
			left = 1.0 - inst.progress(SimClock.current_tick)
		&"battle":
			glyph = &"swords"
			alpha = (0.55 + 0.45 * fresh) * (0.75 + 0.25 * sin(_clock * 5.0))
		&"hunger":
			glyph = &"hunger"
		&"landmark":
			glyph = mark["glyph"]
			colour = Palette.TEXT
		&"unrest":
			# Trouble shows over the town itself, not only in the ground around it.
			var s: SettlementState = GameState.world.settlements.get(id)
			colour = Palette.DANGER.lerp(Color("f0a040"), 0.6)
			alpha = 0.88 + 0.12 * sin(_clock * 9.0 + float(hash(id) % 100))
			if s != null and s.unrest > 0.7:
				_marks.draw_arc(at, radius + 1.0, 0, TAU, 28, Color(colour, alpha), 2.0, true)
	_marks.draw_circle(at, radius, Color(0.05, 0.04, 0.03, 0.9), true, -1.0, true)
	if left >= 0.0:
		_marks.draw_arc(at, radius - 1.5, 0, TAU, 28, Color(colour, 0.25), 2.5, true)
		_marks.draw_arc(at, radius - 1.5, -PI * 0.5, -PI * 0.5 + TAU * left, 28, colour, 3.0, true)
	Glyph.draw(_marks, glyph, at, radius * 1.3, Color(colour, alpha))


static func _running_as(id: StringName) -> DisasterInstance:
	for inst in GameState.world.active_disasters:
		if inst.disaster_id == id:
			return inst
	return null


## A ring round the land of somebody watched, wide of the one for a town that is
## open and of the gold of a prophecy. The eye itself is by the name.
func _draw_watched(town: Dictionary, zoom: float) -> void:
	var radius: float = float(town["scale"]) * 1.18
	_canvas.draw_circle(town["at"], radius, Color(Watching.COLOUR, 0.1), true, -1.0, true)
	_canvas.draw_arc(town["at"], radius, 0, TAU, 48, Watching.COLOUR, maxf(2.0, 2.6 * zoom), true)


## The roads, as broad as last year's traffic. One that crosses from one state into
## another is a border, and one nobody can use is broken where a sign says what
## shut it.
func _draw_roads(zoom: float, laid: MapLayout) -> void:
	var shut := 0
	for road: Dictionary in _laid_for[2]:
		var flow: Dictionary = GameState.world.trade_flows.get(road["key"], {})
		var busy := sqrt(clampf(float(flow.get("value", 0.0)) / BUSY_ROAD, 0.0, 1.0))
		var colour := Color(Palette.INK, 0.55 + 0.25 * busy)
		var width := maxf(1.0, (2.2 + 4.8 * busy) * zoom)
		if road["border"] == &"front":
			colour = Color(Palette.DANGER, 0.85)
			width = maxf(2.0, 4.0 * zoom)
		elif road["border"] == &"border":
			colour = Color(Palette.POLITY.darkened(0.2), 0.8)
			width = maxf(1.5, width)
		if _overlay == Overlay.TRADE and road["cut"] == "":
			colour = Color(Palette.ACCENT.lerp(Palette.TEXT, 0.35), 0.45 + 0.5 * busy)
		var from := _canvas.to_screen(road["a"])
		var to := _canvas.to_screen(road["b"])
		if road["cut"] == "":
			_dashed(from, to, colour, width, 14.0 * zoom)
			continue
		var broken: Vector2 = _canvas.view_offset + (laid.signs[shut]["at"] as Vector2)
		shut += 1
		var gap := (to - from).normalized() * minf(26.0, from.distance_to(to) * 0.2)
		_dashed(from, broken - gap, colour, width, 14.0 * zoom)
		_dashed(to, broken + gap, colour, width, 14.0 * zoom)


const CUT_GLYPHS := {Trade.WAR: &"swords", Trade.UNREST: &"flame", Trade.MONSTERS: &"claw"}


## What stands across a closed road.
func _draw_sign(sign: Dictionary, font: Font) -> void:
	var colour := Palette.DANGER.lightened(0.2)
	var at: Vector2 = sign["at"]
	_canvas.draw_circle(at, MapLayout.SIGN, Color(0.05, 0.04, 0.03, 0.88))
	_canvas.draw_arc(at, MapLayout.SIGN - 1.0, 0, TAU, 24, Color(colour, 0.8), 2.0, true)
	Glyph.draw(_canvas, CUT_GLYPHS.get(sign["cut"], &"swords"), at, 16.0, colour)
	if sign["words"] == "":
		return
	var tab: Rect2 = sign["tab"]
	_canvas.draw_rect(tab, Color(0.05, 0.04, 0.03, 0.82))
	_canvas.draw_string(font, tab.position + Vector2(6, Palette.FONT_CAPTION + 2), sign["words"],
		HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION, colour)


func _dashed(a: Vector2, b: Vector2, colour: Color, width: float, dash: float) -> void:
	var span := b - a
	var length := span.length()
	if length < 1.0:
		return
	var step := maxf(4.0, dash)
	var dir := span / length
	var t := 0.0
	while t < length:
		var end: float = minf(t + step * 0.6, length)
		_canvas.draw_line(a + dir * t, a + dir * end, colour, width, true)
		t += step


## How large a town's mark is drawn: by its people, a village half as large as the
## greatest city there could be.
func _town_scale(s: SettlementState, zoom: float) -> float:
	return maxf((30.0 + 42.0 * sqrt(clampf(s.population / GREAT_CITY, 0.0, 1.0))) * zoom,
		minf(LEAST_TOWN, LEAST_TOWN * 2.0 * zoom))


static func _town_glyph(s: SettlementState) -> StringName:
	if s.population < HAMLET:
		return &"hamlet"
	return &"city" if s.population >= CITY else &"keep"


## The walls, the arms of the holding family beside the gate, and the name on a dark
## tab, so that it reads over coast and border alike.
func _draw_town(id: StringName, town: Dictionary, font: Font, zoom: float) -> void:
	var s: SettlementState = GameState.world.settlements[id]
	var centre: Vector2 = town["at"]
	var scale: float = town["scale"]
	var house := GameState.get_organization(s.ruling_house_id)
	var banner: Color = Heraldry.of_org(house) if house != null else Palette.TEXT_MUTED
	# A dark plinth so the keep reads on any colour of ground.
	_canvas.draw_circle(centre + Vector2(0, scale * 0.08), scale * 0.62, Color(0, 0, 0, 0.45))
	Glyph.draw(_canvas, _town_glyph(s), centre, scale, Palette.TEXT.darkened(0.08))
	if house != null:
		Crest.draw(_canvas, house, centre + Vector2(scale * 0.62, scale * 0.12), scale * 0.62)
	if town.has("crown"):
		Glyph.draw(_canvas, &"crown", town["crown"], MapLayout._crown_of(scale), Palette.ACCENT)
	if id == _selected_id:
		_canvas.draw_arc(centre, scale * 0.85, 0, TAU, 40, Palette.ACCENT, maxf(2.0, 3.0 * zoom), true)

	var tab: Rect2 = town["tab"]
	var name_size: int = town["name_size"]
	var under_size: int = town["under_size"]
	_canvas.draw_rect(tab, Color(0.05, 0.04, 0.03, 0.8))
	_canvas.draw_rect(Rect2(tab.position, Vector2(3, tab.size.y)), banner)
	var x := tab.position.x + 8.0
	for badge: StringName in town["badges"]:
		Glyph.draw(_canvas, badge, Vector2(x + name_size * 0.5, tab.position.y + 5.0 + name_size * 0.5), name_size + 2.0,
			Watching.COLOUR if badge == &"eye" else Palette.ACCENT, 1.2)
		x += name_size + 4.0
	_canvas.draw_string(font, Vector2(x, tab.position.y + name_size + 1), town["name"],
		HORIZONTAL_ALIGNMENT_LEFT, -1, name_size, Palette.TEXT)
	if town["under"] != "":
		_canvas.draw_string(font, tab.position + Vector2(8, name_size + under_size + 4), town["under"],
			HORIZONTAL_ALIGNMENT_LEFT, -1, under_size, banner.lightened(0.35))


## How much of the screen the land has, for whoever lays things over it: where the
## furniture above it ends and the open record begins, in the screen's units, and
## what lies over what.
func measure() -> Dictionary:
	var from := _canvas.get_global_rect()
	var out := {"furniture": from.position.y + _controls_end() - 4.0, "land": from.size.y - _controls_end() + 4.0,
		"overlaps": []}
	_lay_out()
	out["overlaps"] = _layout.overlaps()
	if _detail.visible:
		out["land"] = _detail.top_edge() - _controls_end() + 4.0
	var view := Rect2(Vector2.ZERO, _canvas.size)
	for claim in _layout.solid:
		var box: Rect2 = claim[0]
		if claim[2] != &"ground" and not view.encloses(Rect2(box.position + _canvas.view_offset, box.size)):
			(out["overlaps"] as Array).append("%s %s off the screen" % [claim[1], claim[2]])
	return out


## The seat of whatever governs the most of the world: its largest town.
func _capital_id() -> StringName:
	var realm := HouseRank.dominant_realm()
	if realm == null:
		return &""
	var best: SettlementState = null
	for id in realm.governs_settlement_ids:
		var s: SettlementState = GameState.world.settlements.get(id)
		if s != null and (best == null or s.population > best.population):
			best = s
	return best.id if best != null else &""


# -------------------------------------------------------------------- pings

## Something happened somewhere: a ripple at that place, so the eye knows where
## to look before the chronicle has said a word.
func _on_event(e: HistoryEvent) -> void:
	var kind := _ping_kind(e)
	if kind.is_empty():
		return
	var at := _locate(e)
	if at == Vector2(-1, -1):
		return
	if _pings.size() >= MAX_PINGS:
		_pings.pop_front()
	_pings.append({"at": at, "age": 0.0, "label": kind["label"], "colour": kind["colour"],
		"glyph": kind["glyph"], "big": kind.get("big", false)})


func _ping_kind(e: HistoryEvent) -> Dictionary:
	match e.event_type:
		HistoryEvent.EventType.INCIDENT:
			return {"label": Incidents.label_of(StringName(e.payload.get("incident_kind", ""))),
				"colour": Palette.DANGER, "glyph": &"flame", "big": true}
		HistoryEvent.EventType.SCHISM:
			if String(e.payload.get("schism_kind", "")) == "refounding":
				return {"label": "建国", "colour": Palette.POLITY, "glyph": &"crown", "big": true}
			return {"label": "分派", "colour": Palette.ACCENT, "glyph": &"tree"}
		HistoryEvent.EventType.CONFLICT_DECLARED:
			if e.payload.has("war"):
				return {"label": "開戦", "colour": Palette.DANGER, "glyph": &"swords", "big": true}
		HistoryEvent.EventType.CONFLICT_RESOLVED:
			if e.payload.has("war_id"):
				return {"label": "終戦", "colour": Palette.ACCENT, "glyph": &"swords", "big": true}
		HistoryEvent.EventType.POWER_TRANSFER:
			if e.payload.has("battle"):
				return {"label": "合戦", "colour": Palette.DANGER, "glyph": &"swords"}
			if e.payload.has("defector_house_id"):
				return {"label": "寝返り", "colour": Palette.HOUSE, "glyph": &"banner"}
			if bool(e.payload.get("regime_change", false)):
				return {"label": "政変", "colour": Palette.POLITY, "glyph": &"crown", "big": true}
			if bool(e.payload.get("house_rising", false)):
				return {"label": "台頭", "colour": Palette.HOUSE, "glyph": &"banner"}
			if bool(e.payload.get("honour", false)):
				return {"label": "叙勲" if not bool(e.payload.get("stripped", false)) else "降格",
					"colour": Palette.ACCENT, "glyph": &"sparkle"}
		HistoryEvent.EventType.DEED:
			return Glyph.deed_look(e.payload)
		HistoryEvent.EventType.IDEOLOGY_SHIFT:
			if e.payload.has("settlement") and e.payload.has("from_faith"):
				return {"label": "改宗", "colour": Palette.RELIGION, "glyph": &"altar"}
		HistoryEvent.EventType.SUCCESSION:
			var org := GameState.get_organization(e.subject_org_id)
			if org != null and (org.kind == Organization.OrgKind.POLITICAL_SYSTEM
					or (org.kind == Organization.OrgKind.HOUSE
						and org.standing == Organization.Standing.NOBLE)):
				return {"label": "継承", "colour": Palette.TEXT, "glyph": &"crown"}
		HistoryEvent.EventType.DISSOLVED:
			var org := GameState.get_organization(e.subject_org_id)
			if org != null and org.kind == Organization.OrgKind.HOUSE:
				return {"label": "断絶", "colour": Palette.TEXT_MUTED, "glyph": &"banner"}
		HistoryEvent.EventType.DISASTER_OCCURRED:
			var def_id := StringName(e.payload.get("definition_id", ""))
			return {"label": _disaster_name(def_id), "colour": Palette.HOUSE,
				"glyph": Glyph.DISASTER_GLYPHS.get(def_id, &"sun"), "big": true}
	return {}


func _disaster_name(definition_id: StringName) -> String:
	var def := ContentRegistry.get_disaster(definition_id)
	return def.display_name if def != null else "災厄"


## Where on the map an event belongs, in map space; (-1, -1) if nowhere.
func _locate(e: HistoryEvent) -> Vector2:
	var world := GameState.world
	var place := LandRecord.place_of(e)
	if place != &"":
		return world.settlements[place].position
	# Over the whole world is nowhere in particular; the strip says it instead.
	if e.event_type == HistoryEvent.EventType.DISASTER_OCCURRED:
		return Vector2(-1, -1)
	var org := GameState.get_organization(e.subject_org_id)
	if org != null:
		match org.kind:
			Organization.OrgKind.HOUSE:
				var seat: SettlementState = world.settlements.get(org.dynasty_seat_settlement_id)
				if seat != null:
					return seat.position
			Organization.OrgKind.POLITICAL_SYSTEM:
				var capital: SettlementState = CivilWar.capital_of(org)
				if capital != null:
					return capital.position
		var head := GameState.get_current_leader(org.org_id)
		if head != null:
			var home := GameState.get_organization(head.house_org_id)
			if home != null:
				var seat: SettlementState = world.settlements.get(home.dynasty_seat_settlement_id)
				if seat != null:
					return seat.position
	var person := GameState.get_person(e.subject_person_id)
	if person != null:
		var home := GameState.get_organization(person.house_org_id)
		if home != null:
			var seat: SettlementState = world.settlements.get(home.dynasty_seat_settlement_id)
			if seat != null:
				return seat.position
	return Vector2(-1, -1)


func _draw_ripples() -> void:
	var zoom := _canvas.view_zoom
	for ping in _pings:
		var t: float = float(ping["age"]) / PING_LIFE
		var centre := _canvas.to_screen(Vector2(ping["at"]) * MAP_SIZE)
		var big: bool = ping["big"]
		var reach := (90.0 if big else 60.0) * zoom
		for ring in 2:
			var phase := fmod(t * 1.6 + ring * 0.35, 1.0)
			var c: Color = ping["colour"]
			c.a = (1.0 - phase) * (1.0 - t) * 0.9
			_ripples.draw_arc(centre, reach * (0.25 + phase), 0, TAU, 48, c,
				maxf(2.0, (4.0 if big else 2.5) * zoom))


## The label of each rises out of its ripple and fades. Several at one town
## stand one above another, the newest lowest, and past the second are counted.
func _place_tags(font: Font, zoom: float) -> void:
	_tags.clear()
	var standing := {}
	for i in range(_pings.size() - 1, -1, -1):
		var ping: Dictionary = _pings[i]
		var place := Vector2(ping["at"])
		var others: int = standing.get(place, 0)
		standing[place] = others + 1
		if others >= TAGS_PER_PLACE:
			continue
		var hidden := 0
		if others == TAGS_PER_PLACE - 1:
			for j in i:
				hidden += int(Vector2(_pings[j]["at"]) == place)
		var t: float = float(ping["age"]) / PING_LIFE
		var size := maxi(Palette.FONT_CAPTION, int((24 if ping["big"] else 19) * zoom))
		var rise := -46.0 * zoom - 30.0 * t * zoom - float(others) * (size + 20)
		var text: String = ping["label"]
		if hidden > 0:
			text += "　+%d" % hidden
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var icon := size * 1.1
		var tab := Rect2(_canvas.to_screen(place * MAP_SIZE)
			+ Vector2(-(width + icon) * 0.5 - 10, rise - size - 4), Vector2(width + icon + 24, size + 12))
		# Near an edge the label is what has to stay on the screen.
		tab.position.x = _beside_names(tab, place)
		tab.position.x = clampf(tab.position.x, 4.0, maxf(4.0, _canvas.size.x - tab.size.x - 4.0))
		_tags.append({"tab": tab, "at": place, "text": text, "size": size, "ping": ping,
			"alpha": clampf(1.0 - maxf(0.0, t - 0.6) / 0.4, 0.0, 1.0) * clampf(t / 0.08, 0.0, 1.0)})


## A label shifts aside for the walls and the names of towns that are not its own.
func _beside_names(tab: Rect2, place: Vector2) -> float:
	var own := &""
	for id in _order:
		if GameState.world.settlements.has(id) and GameState.world.settlements[id].position == place:
			own = id
	for shift: float in [0.0, 0.4, -0.4, 0.75, -0.75]:
		var box := Rect2(tab.position + Vector2(tab.size.x * shift, 0) - _canvas.view_offset, tab.size)
		if not layout().solid.any(func(claim: Array) -> bool:
				return claim[2] in [&"keep", &"name"] and claim[1] != own and (claim[0] as Rect2).intersects(box)):
			return tab.position.x + tab.size.x * shift
	return tab.position.x


func _draw_tags(font: Font, zoom: float) -> void:
	_place_tags(font, zoom)
	for tag in _tags:
		var tab: Rect2 = tag["tab"]
		var alpha: float = tag["alpha"]
		var size: int = tag["size"]
		var icon := size * 1.1
		var colour: Color = tag["ping"]["colour"]
		_marks.draw_rect(tab, Color(0.05, 0.04, 0.03, 0.85 * alpha))
		_marks.draw_rect(tab, Color(colour, alpha), false, 2.0)
		Glyph.draw(_marks, tag["ping"]["glyph"], tab.position + Vector2(10 + icon * 0.5, tab.size.y * 0.5),
			icon * 0.8, Color(colour, alpha))
		_marks.draw_string(font, tab.position + Vector2(14 + icon, size + 3), tag["text"],
			HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(Palette.TEXT, alpha))


# ------------------------------------------------------------------ tapping

func _on_tapped(world_position: Vector2) -> void:
	# A label may have risen over a neighbour's ground, and it means its own town.
	for tag in _tags:
		if (tag["tab"] as Rect2).grow(TAG_REACH).has_point(_canvas.to_screen(world_position)):
			for id: StringName in _order:
				if GameState.world.settlements[id].position == tag["at"]:
					_open_town(id)
					return
	var normalized := world_position / MAP_SIZE
	var closest := &""
	var closest_distance := INF
	for id in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		var d := s.position.distance_to(normalized)
		if d < closest_distance:
			closest_distance = d
			closest = id
	# Anywhere inside a region selects its town — the region is the town's.
	if closest_distance > 0.32:
		_close_detail()
		return
	_open_town(closest)


func _open_town(id: StringName, height := -1) -> void:
	_selected_id = id
	_detail.open(id, height)
	_refresh()
	_keep_selection_clear_of_detail(id)


## 神の指: the seven, for the place whose record is open.
func _open_hand() -> void:
	if _selected_id == &"":
		return
	_hand = RegionHandSheet.open(self, _selected_id)
	_hand.called.connect(func(_definition_id: StringName):
		_detail.set_height(RegionSheet.Height.LOW)
		_refresh())


## The sheet covers the bottom of the screen, so a town tapped down there would
## disappear behind the very thing that describes it; and a town reached from
## elsewhere may be off the screen altogether. How tall the sheet is, is only true
## after the frame in which it was filled, so: wait for the layout, then move the
## map no further than it takes to have the town in the clear.
func _keep_selection_clear_of_detail(id: StringName) -> void:
	if not GameState.world.settlements.has(id):
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree() or _selected_id != id or _canvas.size.y < 1.0 or not _can_frame():
		return
	var untouched := _is_whole() or _is_slid()
	var s: SettlementState = GameState.world.settlements[id]
	var at := _canvas.to_screen(s.position * MAP_SIZE)
	var top := _controls_end() + 80.0 * _canvas.view_zoom
	var bottom := maxf(top, _detail.top_edge() - 90.0 * _canvas.view_zoom - EDGE)
	var side := minf(110.0 * _canvas.view_zoom, _canvas.size.x * 0.4)
	_canvas.view_offset += Vector2(
		clampf(at.x, side, _canvas.size.x - side) - at.x, clampf(at.y, top, bottom) - at.y)
	_slid_to = _canvas.view_offset if untouched else Vector2.INF
	_canvas.queue_redraw()
