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
var _chips: HBoxContainer
var _legend: MapLegend
var _caravans: MapCaravans
## The legend entry whose regions are picked out from the rest.
var _lit: StringName = &""
var _running: CalamityStrip
var _watch: WatchStrip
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
	_build_portents()
	_build_running()
	_build_watch()
	_build_legend()
	_build_whole_button()
	move_child(_detail, -1)

	_canvas.draw.connect(_draw_map)
	_caravans = MapCaravans.over(_canvas, MAP_SIZE)
	_canvas.canvas_tapped.connect(_on_tapped)
	Oracle.prophecies_changed.connect(_canvas.queue_redraw)
	_canvas.resized.connect(_on_resized)
	visibility_changed.connect(_on_resized)
	_portents.resized.connect(_on_resized)
	EventBus.tick_advanced.connect(_on_tick)
	EventBus.game_loaded.connect(_on_world_changed)
	EventBus.world_reset.connect(_on_world_changed)
	EventBus.event_recorded.connect(_on_event)
	_detail.visible = false
	_detail.closed.connect(_close_detail)
	_detail.focus_requested.connect(func(focus: Dictionary): reveal_requested.emit(focus))
	_detail.hand_requested.connect(_open_hand)
	_detail.rename_requested.connect(_on_rename_pressed)
	_detail.height_changed.connect(func(): _keep_selection_clear_of_detail(_selected_id))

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
	elif _selected_id != &"":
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
	_canvas.queue_redraw()
	if _selected_id != &"":
		_detail.refresh()


func _process(delta: float) -> void:
	_clock += delta
	if not is_visible_in_tree():
		return
	if not _pings.is_empty():
		for ping in _pings:
			ping["age"] = float(ping["age"]) + delta
		_pings = _pings.filter(func(p): return float(p["age"]) < PING_LIFE)
		_canvas.queue_redraw()
	elif _has_restless_town() or not Oracle.prophecies.is_empty() \
			or not CivilWar.wars().is_empty() or not Oracle.regional_running().is_empty():
		# The small flames over angry towns flicker, and the mark on a foretold
		# family glows, which needs a redraw now and again — not every frame.
		if int(_clock * 8.0) != int((_clock - delta) * 8.0):
			_canvas.queue_redraw()


func _has_restless_town() -> bool:
	for id in GameState.world.settlements:
		if GameState.world.settlements[id].unrest >= 0.45:
			return true
	return false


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


## Below the buttons, the portents, those watched if there are any, and a row of
## what is running. The row is allowed for whether or not there is one, or the land
## would jump every time a calamity came or went.
func _controls_end() -> float:
	return _portents.position.y + _portents.size.y + Palette.TOUCH_MIN \
		+ (Palette.TOUCH_MIN if _watch != null and _watch.is_long() else 0)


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


## What is brewing, in a line under the chips. Tapping it goes to where the
## thing can be watched — or stays here, if the map is that place.
func _build_portents() -> void:
	_portents = PortentStrip.new()
	_portents.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_portents.offset_left = 10
	_portents.offset_right = -10
	_portents.offset_top = 4 + Palette.TOUCH_MIN
	add_child(_portents)
	_portents.chosen.connect(_on_portent)
	_portents.list_requested.connect(func(): _portents.open_list(self))


func _on_portent(item: Dictionary) -> void:
	var subject := StringName(item.get("subject", &""))
	if item["tab"] == "lineage" and subject != &"":
		reveal_requested.emit(subject)
	elif item["tab"] != "map":
		tab_requested.emit(item["tab"])
	elif item["glyph"] == &"altar":
		_on_overlay(Overlay.FAITH)
	elif item["glyph"] == &"cart":
		_on_overlay(Overlay.TRADE)
		_open_town(item["place"])
	else:
		_on_overlay(Overlay.UNREST)
		var worst: SettlementState = null
		for id in _order:
			var s: SettlementState = GameState.world.settlements.get(id)
			if s != null and (worst == null or s.unrest > worst.unrest):
				worst = s
		if item["glyph"] == &"unrest" and worst != null:
			_open_town(worst.id)


## What is running, in words, under the portents.
func _build_running() -> void:
	_running = CalamityStrip.new()
	add_child(_running)
	_running.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_running.offset_left = EDGE
	_running.offset_right = -EDGE
	_running.place_chosen.connect(func(id: StringName): _open_town(id))
	_running.god_requested.connect(func(): tab_requested.emit("god"))


## Those the reader is watching, between the portents and what is running. With
## nobody watched it is one button at the end of the lower row.
func _build_watch() -> void:
	_watch = WatchStrip.new()
	add_child(_watch)
	_watch.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_watch.offset_left = EDGE
	_watch.offset_right = -EDGE
	var place := func():
		var top := _portents.position.y + _portents.size.y
		_watch.offset_top = top
		_watch.offset_bottom = top + Palette.TOUCH_MIN
		_running.offset_top = top + (Palette.TOUCH_MIN if _watch.is_long() else 0)
		_running.offset_right = -EDGE - (0.0 if _watch.is_long() else WatchStrip.ALONE_WIDTH + 8.0)
	_portents.resized.connect(place)
	_watch.height_changed.connect(func():
		var whole := _is_whole()
		place.call()
		if whole:
			_frame_world())
	place.call()
	_watch.reveal_requested.connect(func(focus: Dictionary): reveal_requested.emit(focus))
	Watchlist.changed.connect(_canvas.queue_redraw)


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

func _draw_map() -> void:
	_sync_view()
	var font := _canvas.get_theme_default_font()
	var zoom := _canvas.view_zoom
	_draw_roads(zoom)
	_draw_terrain(zoom)
	_whole.visible = not _is_whole() and not _detail.visible and _fit_zoom > 0.0
	# The ripples under the towns, so that none runs across a name.
	_draw_ripples(zoom)
	var struck := {}
	for inst in Oracle.regional_running():
		var others: Array = struck.get_or_add(inst.target_settlement_id, [])
		others.append(inst)
	var capitals := _capital_ids()
	var fields := _battlefields()
	var watched := _watched_seats()
	for id in _order:
		var s: SettlementState = GameState.world.settlements.get(id)
		if s != null:
			if watched.has(id):
				_draw_watched(s, zoom)
			_draw_town(s, font, zoom, capitals.has(id))
			if fields.has(id):
				_draw_battlefield(s, zoom, float(fields[id]), struck.has(id))
			if struck.has(id):
				_draw_struck(s, zoom, struck[id])
	_draw_tags(font, zoom)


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


## Crossed swords over a town that has seen a battle, brighter the more recent.
func _draw_battlefield(s: SettlementState, zoom: float, fresh: float, crowded: bool) -> void:
	var centre := _canvas.to_screen(s.position * MAP_SIZE)
	var scale := _town_scale(s, zoom)
	var pulse := 0.7 + 0.3 * sin(_clock * 5.0)
	var at := centre + Vector2(-scale * (1.5 if crowded else 0.75), scale * 0.05)
	_canvas.draw_circle(at, scale * 0.34, Color(0.05, 0.02, 0.02, 0.75 * (0.4 + 0.6 * fresh)))
	Glyph.draw(_canvas, &"swords", at, scale * 0.5,
		Color(Palette.DANGER.lightened(0.2), (0.45 + 0.55 * fresh) * pulse))


## The mark of what the god has laid on this town: its sign in a dark disc by the
## wall, and round the disc how much of it is still to run.
func _draw_struck(s: SettlementState, zoom: float, running: Array) -> void:
	var centre := _canvas.to_screen(s.position * MAP_SIZE)
	var scale := _town_scale(s, zoom)
	var radius := maxf(15.0, scale * 0.36)
	for i in running.size():
		var inst: DisasterInstance = running[i]
		var def := ContentRegistry.get_disaster(inst.definition_id)
		if def == null:
			continue
		var colour := Palette.GOOD if def.is_benevolent else Palette.DANGER.lightened(0.2)
		# Clear of the name below it, however small the town.
		var at := centre + Vector2(-scale * 0.5 - radius,
			minf(scale * 0.1, scale * 0.52 - radius - 3.0) - radius * 2.2 * float(i))
		_canvas.draw_circle(at, radius, Color(0.05, 0.04, 0.03, 0.9))
		_canvas.draw_arc(at, radius, 0, TAU, 28, Color(colour, 0.25), 2.5, true)
		var left := 1.0 - inst.progress(SimClock.current_tick)
		_canvas.draw_arc(at, radius, -PI * 0.5, -PI * 0.5 + TAU * left, 28, colour, 3.0, true)
		Glyph.draw(_canvas, Glyph.DISASTER_GLYPHS.get(inst.definition_id, &"sun"), at, radius * 1.25, colour)


## A ring round the land of somebody watched, with an eye on it: wide of the one
## for a town that is open and of the gold of a prophecy, and under the town.
func _draw_watched(s: SettlementState, zoom: float) -> void:
	var centre := _canvas.to_screen(s.position * MAP_SIZE)
	var scale := _town_scale(s, zoom)
	var radius := scale * 1.18
	_canvas.draw_circle(centre, radius, Color(Watching.COLOUR, 0.1), true, -1.0, true)
	_canvas.draw_arc(centre, radius, 0, TAU, 48, Watching.COLOUR, maxf(2.0, 2.6 * zoom), true)
	var at := centre + Vector2.from_angle(-PI * 0.22) * radius
	_canvas.draw_circle(at, 13.0, Color(0.05, 0.045, 0.04, 0.95), true, -1.0, true)
	Glyph.draw(_canvas, &"eye", at, 19.0, Watching.COLOUR, 1.2)


## The roads the world trades along (Trade), as broad as last year's traffic.
## One that crosses from one state into another is a border, one that crosses
## into a state at war with this one is the front, and one nobody can use is
## broken in the middle, where a sign says what shut it.
func _draw_roads(zoom: float) -> void:
	for road in Trade.roads():
		var a: SettlementState = GameState.world.settlements.get(road["a"])
		var b: SettlementState = GameState.world.settlements.get(road["b"])
		if a == null or b == null:
			continue
		var flow: Dictionary = GameState.world.trade_flows.get(road["key"], {})
		var busy := sqrt(clampf(float(flow.get("value", 0.0)) / BUSY_ROAD, 0.0, 1.0))
		var cut := String(flow.get("cut", ""))
		var colour := Color(Palette.INK, 0.55 + 0.25 * busy)
		var width := maxf(1.0, (2.2 + 4.8 * busy) * zoom)
		if a.controlling_org_id != b.controlling_org_id:
			var war := CivilWar.war_of(a.controlling_org_id)
			if war != null and war.involves(b.controlling_org_id):
				colour = Color(Palette.DANGER, 0.85)
				width = maxf(2.0, 4.0 * zoom)
				cut = Trade.WAR
			else:
				colour = Color(Palette.POLITY.darkened(0.2), 0.8)
				width = maxf(1.5, width)
		if _overlay == Overlay.TRADE and cut == "":
			colour = Color(Palette.ACCENT.lerp(Palette.TEXT, 0.35), 0.45 + 0.5 * busy)
		var from := _canvas.to_screen(a.position * MAP_SIZE)
		var to := _canvas.to_screen(b.position * MAP_SIZE)
		if cut == "":
			_dashed(from, to, colour, width, 14.0 * zoom)
			continue
		var middle := (from + to) * 0.5
		var gap := (to - from).normalized() * minf(26.0, from.distance_to(to) * 0.2)
		_dashed(from, middle - gap, colour, width, 14.0 * zoom)
		_dashed(to, middle + gap, colour, width, 14.0 * zoom)
		_draw_barrier(middle, cut)


const CUT_GLYPHS := {Trade.WAR: &"swords", Trade.UNREST: &"flame", Trade.MONSTERS: &"claw"}


## What stands across a closed road. Asked about trade, the map says it in words.
func _draw_barrier(at: Vector2, cut: String) -> void:
	var colour := Palette.DANGER.lightened(0.2)
	_canvas.draw_circle(at, 13.0, Color(0.05, 0.04, 0.03, 0.88))
	_canvas.draw_arc(at, 13.0, 0, TAU, 24, Color(colour, 0.8), 2.0, true)
	Glyph.draw(_canvas, CUT_GLYPHS.get(cut, &"swords"), at, 16.0, colour)
	if _overlay != Overlay.TRADE:
		return
	var font := _canvas.get_theme_default_font()
	var text := "%sで不通" % Trade.CUT_LABELS.get(cut, "")
	var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION).x
	var tab := Rect2(at + Vector2(-wide * 0.5 - 6, 15), Vector2(wide + 12, Palette.FONT_CAPTION + 8))
	if not _clear_of_towns(tab):
		tab.position.y = at.y - 15 - tab.size.y
		# On a road too short for words the sign has to do.
		if not _clear_of_towns(tab):
			return
	_canvas.draw_rect(tab, Color(0.05, 0.04, 0.03, 0.82))
	_canvas.draw_string(font, tab.position + Vector2(6, Palette.FONT_CAPTION + 2), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_CAPTION, colour)


## Whether something laid on the map would cover no town's mark or name.
func _clear_of_towns(rect: Rect2) -> bool:
	for id in _order:
		var s: SettlementState = GameState.world.settlements.get(id)
		if s == null:
			continue
		var half := _town_scale(s, _canvas.view_zoom) * 0.6
		var name_room := MapCaravans.CLEAR_OF_NAME
		var centre := _canvas.to_screen(s.position * MAP_SIZE)
		if rect.intersects(Rect2(centre - Vector2(name_room.x, half), Vector2(name_room.x * 2.0, half + name_room.y))):
			return false
	return true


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


## The lie of the land around each town: peaks round a mine, pines round a
## timber town, wheat round a farm, a coin for a market, watchtowers on the
## frontier. Scattered by a fixed hash so the same world always looks the same.
func _draw_terrain(zoom: float) -> void:
	if zoom < 0.32:
		return
	var tone := Palette.INK
	tone.a = 0.5
	for id in _order:
		var s: SettlementState = GameState.world.settlements.get(id)
		if s == null:
			continue
		var glyph: StringName = Glyph.INDUSTRY_GLYPHS.get(s.industry, &"")
		if glyph == &"":
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(String(id))
		var count := 5 if s.industry != &"trade" else 3
		for i in count:
			var angle := rng.randf() * TAU
			var reach := rng.randf_range(70.0, 135.0)
			var at := s.position * MAP_SIZE + Vector2(cos(angle), sin(angle)) * reach
			var size := rng.randf_range(24.0, 36.0) * zoom
			Glyph.draw(_canvas, glyph, _canvas.to_screen(at), size, tone)


## How large a town's mark is drawn: by its people, a village half as large as the
## greatest city there could be.
func _town_scale(s: SettlementState, zoom: float) -> float:
	return (30.0 + 42.0 * sqrt(clampf(s.population / GREAT_CITY, 0.0, 1.0))) * zoom


static func _town_glyph(s: SettlementState) -> StringName:
	if s.population < HAMLET:
		return &"hamlet"
	return &"city" if s.population >= CITY else &"keep"


func _draw_town(s: SettlementState, font: Font, zoom: float, is_capital: bool) -> void:
	var centre := _canvas.to_screen(s.position * MAP_SIZE)
	var scale := _town_scale(s, zoom)
	var house := GameState.get_organization(s.ruling_house_id)
	var banner: Color = Heraldry.of_org(house) if house != null else Palette.TEXT_MUTED

	# A dark plinth so the keep reads on any colour of ground.
	_canvas.draw_circle(centre + Vector2(0, scale * 0.08), scale * 0.62, Color(0, 0, 0, 0.45))
	Glyph.draw(_canvas, _town_glyph(s), centre, scale, Palette.TEXT.darkened(0.08))
	# The holding family's arms hang beside the gate.
	if house != null:
		Crest.draw(_canvas, house, centre + Vector2(scale * 0.62, scale * 0.12), scale * 0.62)

	if is_capital:
		Glyph.draw(_canvas, &"crown", centre + Vector2(0, -scale * 0.82), scale * 0.5,
			Palette.ACCENT)
	if s.id == _selected_id:
		_canvas.draw_arc(centre, scale * 0.85, 0, TAU, 40, Palette.ACCENT, maxf(2.0, 3.0 * zoom))
	# A family the god has foretold something of is marked where it holds land.
	if house != null and Oracle.is_foretold(house.org_id):
		var glow := 0.55 + 0.45 * sin(_clock * 3.0)
		_canvas.draw_arc(centre, scale * 1.0, 0, TAU, 40, Color(Palette.ACCENT, 0.35 * glow),
			maxf(1.5, 2.0 * zoom))
		Glyph.draw(_canvas, &"sparkle", centre + Vector2(-scale * 0.7, -scale * 0.75),
			scale * 0.36, Color(Palette.ACCENT, 0.6 + 0.4 * glow))

	# Trouble shows over the town itself, not only in the ground around it.
	if s.unrest >= 0.45:
		var flicker := 0.75 + 0.25 * sin(_clock * 9.0 + float(hash(s.id) % 100))
		var flame := Palette.DANGER.lerp(Color("f0a040"), 0.3)
		flame.a = flicker
		Glyph.draw(_canvas, &"flame", centre + Vector2(scale * 0.66, -scale * 0.58),
			scale * (0.5 + 0.3 * s.unrest) * flicker, flame)
	if s.starving:
		Glyph.draw(_canvas, &"drought", centre + Vector2(-scale * 0.66, -scale * 0.5),
			scale * 0.4, Palette.DANGER)

	# What stands here under a name of its own, at the foot of the walls.
	if not s.landmarks.is_empty():
		Glyph.draw(_canvas, Glyph.thing_glyph(s.landmarks.back()["thing"]),
			centre + Vector2(-scale * 0.74, scale * 0.18), scale * 0.56, Palette.TEXT)

	# The name on a dark tab, so it reads over coast and border alike.
	var label_size := maxi(Palette.FONT_CAPTION + 1, int(20 * zoom))
	var width := font.get_string_size(s.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x
	# Asked whose land it is, the map says so under the name.
	var under := house.short_name() if house != null and _overlay == Overlay.HOUSE else ""
	var under_size := maxi(Palette.FONT_CAPTION, int(17 * zoom))
	if not under.is_empty():
		width = maxf(width, font.get_string_size(under, HORIZONTAL_ALIGNMENT_LEFT, -1, under_size).x)
	var tab := Rect2(centre + Vector2(-width * 0.5 - 8, scale * 0.52),
		Vector2(width + 16, label_size + 8 + (under_size + 3 if not under.is_empty() else 0)))
	_canvas.draw_rect(tab, Color(0.05, 0.04, 0.03, 0.78))
	_canvas.draw_rect(Rect2(tab.position, Vector2(3, tab.size.y)), banner)
	_canvas.draw_string(font, tab.position + Vector2(8, label_size + 1), s.display_name,
		HORIZONTAL_ALIGNMENT_LEFT, -1, label_size, Palette.TEXT)
	if not under.is_empty():
		_canvas.draw_string(font, tab.position + Vector2(8, label_size + under_size + 4), under,
			HORIZONTAL_ALIGNMENT_LEFT, -1, under_size, banner.lightened(0.35))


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


func _draw_ripples(zoom: float) -> void:
	for ping in _pings:
		var t: float = float(ping["age"]) / PING_LIFE
		var centre := _canvas.to_screen(Vector2(ping["at"]) * MAP_SIZE)
		var big: bool = ping["big"]
		var reach := (90.0 if big else 60.0) * zoom
		for ring in 2:
			var phase := fmod(t * 1.6 + ring * 0.35, 1.0)
			var c: Color = ping["colour"]
			c.a = (1.0 - phase) * (1.0 - t) * 0.9
			_canvas.draw_arc(centre, reach * (0.25 + phase), 0, TAU, 48, c,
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
		tab.position.x = clampf(tab.position.x, 4.0, maxf(4.0, _canvas.size.x - tab.size.x - 4.0))
		_tags.append({"tab": tab, "at": place, "text": text, "size": size, "ping": ping,
			"alpha": clampf(1.0 - maxf(0.0, t - 0.6) / 0.4, 0.0, 1.0) * clampf(t / 0.08, 0.0, 1.0)})


func _draw_tags(font: Font, zoom: float) -> void:
	_place_tags(font, zoom)
	for tag in _tags:
		var tab: Rect2 = tag["tab"]
		var alpha: float = tag["alpha"]
		var size: int = tag["size"]
		var icon := size * 1.1
		var colour: Color = tag["ping"]["colour"]
		_canvas.draw_rect(tab, Color(0.05, 0.04, 0.03, 0.85 * alpha))
		_canvas.draw_rect(tab, Color(colour, alpha), false, 2.0)
		Glyph.draw(_canvas, tag["ping"]["glyph"], tab.position + Vector2(10 + icon * 0.5, tab.size.y * 0.5),
			icon * 0.8, Color(colour, alpha))
		_canvas.draw_string(font, tab.position + Vector2(14 + icon, size + 3), tag["text"],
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
