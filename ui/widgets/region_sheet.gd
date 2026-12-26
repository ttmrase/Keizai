class_name RegionSheet
extends PanelContainer

## One place, read as it is asked about: who holds it, how it fares, what is
## happening there, what has happened, and what the god can do.
##
## It rises from the bottom of the map in three heights. Low, it says who holds the
## place, how it stands and the one thing that matters most there now, and leaves
## the map to be used, so a reader can go from town to town; half and full open what
## lies behind that. The title strip is the grip: a tap raises it a step, a drag puts
## it where the finger leaves it. The long parts are folded, and say how long they are.
##
## Everything named in it leads there (`focus_requested`, in the shell's terms).
## It writes nothing.

signal focus_requested(focus: Dictionary)
signal hand_requested
signal rename_requested
signal closed
## It stands at another height, so the map can keep the town in sight.
signal height_changed

enum Height { LOW, HALF, FULL }

const HALF_SHARE := 0.62
## Full height leaves the row of overlay buttons in sight.
const FULL_LEAVES := 68.0
## Between what the one line of the lowest height says, and the room kept at its end
## for how much more there is.
const GLANCE_GAP := 18.0
const GLANCE_REST := 50.0
## Of each long part, how much is shown until the rest is asked for.
const EVENTS_SHOWN := 3
const EVENTS_AT_MOST := 12
const LORDS_SHOWN := 3
const LOSSES_SHOWN := 2
const FACE := 56.0
## Of those who went after the beast abroad and did not come back, the latest.
const FALLEN_SHOWN := 3
## A town's last readings are held against now to say which way it is going: one
## is kept for each reckoning, and the arrow looks this many back.
const TREND_SAMPLES := 4
## How much of itself a number has to move over that time to be worth an arrow.
const TREND_STEP := 0.04
const FOOD_FULL_SEASONS := 12.0

var settlement_id: StringName = &""

var _height := Height.LOW
var _rows: VBoxContainer
var _head: Control
var _crest: CrestIcon
var _title: Label
var _note: Label
var _scroll: ScrollContainer
var _body: VBoxContainer
var _lord_box: VBoxContainer
var _meters: Dictionary = {}
var _now_box: VBoxContainer
var _hand: HeadButton
var _raise: HeadButton
## Of all that is going on, the one line a glance needs; there only at low height.
var _glance: HBoxContainer
var _more: VBoxContainer
var _actions: HFlowContainer
var _act_hand: Button
## The long parts that have been opened out: "events", "lords", "losses".
var _unfolded: Array[String] = []
var _signature: Array = []
## The lines that count years — an age, a war, a reign — each to be written again
## as time goes by without building anything anew.
var _counting: Array[Callable] = []
## Something was recorded here since the sheet was last built.
var _stale := true
## What the record says of it. Reading it walks centuries of entries, so it is
## read when the place is opened and when something has happened there since.
var _lords: Array[Dictionary] = []
var _events: Array[HistoryEvent] = []
var _losses: Array[HistoryEvent] = []
## settlement id -> its last few readings, oldest first. Kept only while the
## screen is: it says "rising", which nobody asks of a world just opened.
var _past: Dictionary = {}

var _grip_from := Vector2(-1, -1)
var _grip_top := 0.0
var _dragged := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.085, 0.075, 0.06, 0.985)
	box.border_color = Color(Palette.ACCENT, 0.45)
	box.border_width_top = 2
	box.corner_radius_top_left = 18
	box.corner_radius_top_right = 18
	box.content_margin_left = 16
	box.content_margin_right = 16
	box.content_margin_top = 6
	box.content_margin_bottom = 0
	box.shadow_color = Color(0, 0, 0, 0.5)
	box.shadow_size = 14
	add_theme_stylebox_override("panel", box)

	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 6)
	add_child(_rows)
	_build_head()
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	# The bar would lie over the figures at the right edge; rows cut off by the
	# foot of the screen say well enough that there is more.
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_rows.add_child(_scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	_scroll.add_child(_body)
	_lord_box = VBoxContainer.new()
	_body.add_child(_lord_box)
	_build_meters()
	_glance = HBoxContainer.new()
	_glance.add_theme_constant_override("separation", int(GLANCE_GAP))
	_body.add_child(_glance)
	_build_living()
	_now_box = VBoxContainer.new()
	_now_box.add_theme_constant_override("separation", 6)
	_body.add_child(_now_box)
	_more = VBoxContainer.new()
	_more.add_theme_constant_override("separation", 8)
	_body.add_child(_more)
	_build_actions()

	EventBus.event_recorded.connect(_on_event)
	EventBus.power_recalculated.connect(func(_tick: int): remember())
	get_parent_control().resized.connect(_settle)
	# How tall "low" is depends on what is in it, which is known once laid out.
	_body.sort_children.connect(func(): if _height == Height.LOW: _settle(), CONNECT_DEFERRED)


# ----------------------------------------------------------------- the outside

func open(id: StringName, height := -1) -> void:
	if id != settlement_id:
		settlement_id = id
		_unfolded = []
		_stale = true
		_signature = []
		_scroll.scroll_vertical = 0
		if not visible:
			_height = Height.LOW
	if height >= 0:
		_height = clampi(height, Height.LOW, Height.FULL) as Height
	visible = true
	refresh()
	_dress_for_height()
	_settle()


func close() -> void:
	settlement_id = &""
	visible = false


func height() -> int:
	return _height


## Where its top edge will stand, for whatever must stay clear of it.
func top_edge() -> float:
	return get_parent_control().size.y - _tall()


## Another world: what is remembered of the last one means nothing here.
func forget() -> void:
	_past.clear()
	_stale = true


## Takes down how every place stands, to be held against later.
func remember() -> void:
	for id: StringName in GameState.world.settlements:
		var list: Array = _past.get_or_add(id, [])
		list.append(_readings(GameState.world.settlements[id]))
		if list.size() > TREND_SAMPLES:
			list.pop_front()


func refresh() -> void:
	var s: SettlementState = GameState.world.settlements.get(settlement_id)
	if s == null:
		close()
		return
	_title.text = s.display_name
	_crest.house_id = s.ruling_house_id
	_note.text = _describe(s)
	_sync_meters(s)
	_sync_living(s)
	_sync_hand()
	var signature := _what_it_shows(s)
	if signature == _signature and not _stale:
		sync_years()
		return
	if _stale or _signature.is_empty() or _signature[1] != signature[1]:
		_lords = LandRecord.lords_of(s.id)
		_events = LandRecord.events_at(s.id, EVENTS_AT_MOST)
		_losses = LandRecord.losses_of(s.id)
	_signature = signature
	_stale = false
	_counting.clear()
	_fill_lord(s)
	_fill_now(s)
	_fill_glance(s)
	_fill_more(s)


## Everything here that grows older while the sheet stays open.
func sync_years() -> void:
	for count in _counting:
		count.call()


## A line of text that counts years, kept true by `sync_years`.
func _counting_line(says: Callable, font_size: int, colour: Color) -> Label:
	var label := _line("", font_size, colour)
	var count := func(): label.text = says.call()
	count.call()
	_counting.append(count)
	return label


func _on_event(e: HistoryEvent) -> void:
	if settlement_id == &"" or not visible:
		return
	var s: SettlementState = GameState.world.settlements.get(settlement_id)
	if s != null and (LandRecord.touches(e, settlement_id) or e.subject_org_id == s.ruling_house_id):
		_stale = true


## Whatever would make the built part of the sheet say something else. It is
## only built again when this changes: a list remade every season would take the
## row out from under the finger that is pressing it.
func _what_it_shows(s: SettlementState) -> Array:
	var lord := RegionalStanding.local_ruler(s.id)
	var person: NotableIndividual = lord.get("person")
	var running: Array = []
	for inst in _running(s.id):
		running.append([inst.disaster_id, years_left(inst)])
	var war := CivilWar.war_of(s.controlling_org_id)
	return [s.id, s.ruling_house_id, person.person_id if person != null else &"", lord.get("title", ""),
		s.controlling_org_id, s.religion_id, s.dominant_guild_id, s.faction_lean_id, s.starving,
		running, war.war_id if war != null else &"", _unfolded.duplicate(), Trade.cut_off(s.id),
		s.landmarks.size(), _beast_abroad(s).get("name", ""), _beast_abroad(s).get("event", "")]


# ------------------------------------------------------------------- the grip

func _build_head() -> void:
	_head = VBoxContainer.new()
	_head.add_theme_constant_override("separation", 2)
	_head.mouse_filter = Control.MOUSE_FILTER_STOP
	_head.gui_input.connect(_on_grip)
	_rows.add_child(_head)
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(0, 10)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.draw.connect(func():
		var wide := 64.0
		bar.draw_rect(Rect2((bar.size.x - wide) * 0.5, 3, wide, 5), Color(Palette.TEXT_MUTED, 0.6)))
	_head.add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_head.add_child(row)
	_crest = CrestIcon.make(&"", 46)
	_crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_crest)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", -2)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(words)
	_title = _line("", Palette.FONT_HEAD, Palette.ACCENT)
	words.add_child(_title)
	_note = _line("", Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	words.add_child(_note)
	_hand = HeadButton.make(&"sun", "この地に下す")
	_hand.tint = Palette.ACCENT
	_hand.pressed.connect(func(): hand_requested.emit())
	row.add_child(_hand)
	_raise = HeadButton.make(&"up", "広げる")
	_raise.pressed.connect(func(): set_height((_height + 1) % (Height.FULL + 1)))
	row.add_child(_raise)
	var shut := HeadButton.make(&"close", "閉じる")
	shut.pressed.connect(func(): closed.emit())
	row.add_child(shut)


## What can be done from here, at the foot of the sheet once it is up, as on every
## other record.
func _build_actions() -> void:
	_actions = HFlowContainer.new()
	_actions.add_theme_constant_override("h_separation", 8)
	_actions.add_theme_constant_override("v_separation", 8)
	_rows.add_child(_actions)
	_act_hand = Button.new()
	_act_hand.pressed.connect(func(): hand_requested.emit())
	var rename := Button.new()
	rename.text = "名を改める"
	rename.pressed.connect(func(): rename_requested.emit())
	for button: Button in [_act_hand, rename]:
		Palette.style_action(button, button == _act_hand)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_actions.add_child(button)
	var foot := Control.new()
	foot.custom_minimum_size = Vector2(0, 2)
	_rows.add_child(foot)


func _dress_for_height() -> void:
	var low := _height == Height.LOW
	_actions.visible = not low
	_glance.visible = low
	(_living["box"] as Control).visible = not low
	_now_box.visible = not low and _now_box.get_child_count() > 0
	_more.visible = not low
	_raise.mark = &"up" if _height != Height.FULL else &"down"


func _on_grip(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_grip_from = event.global_position
			_grip_top = offset_top
			_dragged = false
			return
		if _grip_from.x < 0.0:
			return
		_grip_from = Vector2(-1, -1)
		if _dragged:
			_snap()
		else:
			set_height((_height + 1) % (Height.FULL + 1))
	elif event is InputEventMouseMotion and _grip_from.x >= 0.0:
		var moved: float = event.global_position.y - _grip_from.y
		_dragged = _dragged or absf(moved) > Touch.SLOP
		if _dragged:
			# Pulled up, there is more to see before it is let go of.
			if _height == Height.LOW:
				_height = Height.HALF
				_dress_for_height()
			offset_top = clampf(_grip_top + moved, -_full(), -_head.size.y)


## Let go of: to the nearest of the three heights, or away if it was pulled down
## well below the lowest.
func _snap() -> void:
	var tall := -offset_top
	if tall < _low() * 0.62:
		closed.emit()
		return
	var best := Height.LOW
	for step: Height in [Height.HALF, Height.FULL]:
		if absf(_tall(step) - tall) < absf(_tall(best) - tall):
			best = step
	set_height(best)


func set_height(step: int) -> void:
	_height = clampi(step, Height.LOW, Height.FULL) as Height
	if _height == Height.LOW:
		_scroll.scroll_vertical = 0
	_dress_for_height()
	_settle()
	height_changed.emit()


func _settle() -> void:
	if not visible or _grip_from.x >= 0.0:
		return
	offset_bottom = 0.0
	offset_top = -_tall()


func _tall(step := -1) -> float:
	match step if step >= 0 else int(_height):
		Height.HALF:
			return maxf(_share(HALF_SHARE), minf(_low(), _full()))
		Height.FULL:
			return _full()
	return minf(_low(), _share(HALF_SHARE))


func _full() -> float:
	return get_parent_control().size.y - FULL_LEAVES


func _share(of: float) -> float:
	return get_parent_control().size.y * of


## Down to the line that says what matters there now, which is all a first look needs.
func _low() -> float:
	return _head.get_combined_minimum_size().y + 12.0 + _lord_box.get_combined_minimum_size().y \
		+ (_meters["people"]["bar"] as Control).get_parent().get_parent().get_combined_minimum_size().y \
		+ maxf(30.0, _glance.get_combined_minimum_size().y) + 34.0


# ------------------------------------------------------------------ the lord

func _describe(s: SettlementState) -> String:
	var parts: Array[String] = ["%sの地" % Industry.label(s.industry)]
	for realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		var seat := CivilWar.capital_of(realm)
		if seat != null and seat.id == s.id:
			parts.append("%sの都" % realm.short_name())
	return "　・　".join(parts)


func _fill_lord(s: SettlementState) -> void:
	_empty(_lord_box)
	var lord := RegionalStanding.local_ruler(s.id)
	if lord.is_empty():
		_lord_box.add_child(_line("この地を治める家はない", Palette.FONT_BODY, Palette.TEXT_MUTED))
		return
	var house: Organization = lord["house"]
	var person: NotableIndividual = lord.get("person")
	var lords := _lords
	var since := ""
	if not lords.is_empty() and int(lords.back()["tick"]) >= 0:
		since = "%sから（%s）" % [ChronicleText.year(int(lords.back()["tick"])),
			LandRecord.HOW_LABELS[lords.back()["how"]]] if String(lords.back()["how"]) != "founding" \
			else "開闢よりの領主"
	elif not lords.is_empty():
		since = "いつからかは記録がない"
	var card := _row_card(func(): focus_requested.emit(
		{"tab": "lineage", "person": person.person_id} if person != null
		else {"tab": "lineage", "org": house.org_id}))
	var row: HBoxContainer = card.get_meta(&"row")
	if person != null:
		var face := PortraitIcon.make(person.person_id, FACE)
		face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(face)
	var words := _words(row)
	var title: String = lord.get("title", "領主")
	words.add_child(_counting_line(func() -> String:
		return "%s　%s　%d歳" % [title, person.full_name, person.age_years(SimClock.current_tick)] \
			if person != null else "%s　空位" % title, Palette.FONT_BODY + 1, Palette.TEXT))
	words.add_child(_line("%s　%s" % [house.formal_name(), since], Palette.FONT_CAPTION,
		Palette.TEXT_MUTED))
	row.add_child(_arrow())
	_lord_box.add_child(card)


# --------------------------------------------------------------- how it stands

const METERS := [
	{"id": "people", "label": "人口", "bad_up": false},
	{"id": "food", "label": "食料", "bad_up": false},
	{"id": "wealth", "label": "富", "bad_up": false},
	{"id": "unrest", "label": "不満", "bad_up": true},
	{"id": "monsters", "label": "魔物", "bad_up": true},
	{"id": "goods", "label": "鉱石・木材", "bad_up": false},
]


func _build_meters() -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 8)
	_body.add_child(grid)
	for entry: Dictionary in METERS:
		var cell := VBoxContainer.new()
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 1)
		grid.add_child(cell)
		var head := HBoxContainer.new()
		cell.add_child(head)
		head.add_child(Palette.label(entry["label"], Palette.FONT_CAPTION, Palette.TEXT_MUTED))
		var value := Palette.label("", Palette.FONT_BODY, Palette.TEXT)
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		head.add_child(value)
		var bar := Control.new()
		bar.custom_minimum_size = Vector2(0, 8)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(bar)
		var meter := {"value": value, "bar": bar, "share": 0.0, "colour": Palette.GOOD}
		bar.draw.connect(func():
			bar.draw_rect(Rect2(Vector2.ZERO, bar.size), Color(1, 1, 1, 0.09))
			bar.draw_rect(Rect2(Vector2.ZERO, Vector2(bar.size.x * float(meter["share"]), bar.size.y)),
				meter["colour"]))
		_meters[entry["id"]] = meter


## The numbers a place is watched by, in one line.
func _readings(s: SettlementState) -> Dictionary:
	return {"people": s.population, "food": _seasons_of_food(s), "wealth": s.wealth,
		"unrest": s.unrest, "monsters": _threat_at(s), "goods": s.local_ore + s.local_wood}


static func _seasons_of_food(s: SettlementState) -> float:
	return s.food_stock / maxf(0.01, s.population * SimConfig.FOOD_CONSUMPTION_PER_CAPITA)


## The monsters this place lives with: the world's, and any called down on it.
static func _threat_at(s: SettlementState) -> float:
	var raid := 0.0
	for inst in _running(s.id):
		var def := ContentRegistry.get_disaster(inst.definition_id)
		if def != null:
			raid = maxf(raid, float(def.effects_upon_one().get("raid", 0.0))
				* def.intensity_at(inst.progress(SimClock.current_tick)) * inst.magnitude)
	return clampf(GameState.world.global_monster_threat_level + raid, 0.0, 1.0)


func _sync_meters(s: SettlementState) -> void:
	var now := _readings(s)
	var most := {"people": 1.0, "wealth": 1.0, "goods": 1.0}
	for id: StringName in GameState.world.settlements:
		var other: SettlementState = GameState.world.settlements[id]
		most["people"] = maxf(most["people"], other.population)
		most["wealth"] = maxf(most["wealth"], other.wealth)
		most["goods"] = maxf(most["goods"], other.local_ore + other.local_wood)
	for entry: Dictionary in METERS:
		var key: String = entry["id"]
		var reading := float(now[key])
		var share := reading
		var colour := Palette.HOUSE
		var text := ""
		match key:
			"people":
				share = reading / float(most[key])
				text = "%d人" % int(reading)
			"wealth":
				share = reading / float(most[key])
				colour = Palette.ACCENT
				text = "%d" % int(reading)
			"goods":
				share = reading / float(most[key])
				colour = Palette.GUILD
				text = "%d・%d" % [int(s.local_ore), int(s.local_wood)]
			"food":
				# A great town's granary holds fewer seasons of what it eats.
				share = reading / minf(FOOD_FULL_SEASONS, s.granary() / s.food_use())
				colour = Palette.severity(1.0 - share)
				if s.starving:
					text = "飢饉"
				elif reading < 1.0:
					text = "蓄えなし"
				else:
					text = "%d季分" % int(reading) if reading < SimConfig.TICKS_PER_YEAR * 2 \
						else "%d年分" % int(reading / SimConfig.TICKS_PER_YEAR)
			_:
				colour = Palette.severity(reading)
				text = "%d%%" % roundi(reading * 100.0)
		var meter: Dictionary = _meters[key]
		meter["share"] = clampf(share, 0.0, 1.0)
		meter["colour"] = colour
		(meter["bar"] as Control).queue_redraw()
		var way := _direction(s.id, key, reading)
		var value: Label = meter["value"]
		value.text = text + ["　▼", "", "　▲"][way + 1]
		var worse: bool = way != 0 and (way > 0) == bool(entry["bad_up"])
		value.add_theme_color_override("font_color",
			Palette.DANGER.lightened(0.15) if worse or (key == "food" and s.starving)
			else (Palette.GOOD if way != 0 else Palette.TEXT))


## Up, down or neither, against the oldest reading kept: about ten years back.
func _direction(id: StringName, key: String, now: float) -> int:
	var list: Array = _past.get(id, [])
	if list.size() < 2:
		return 0
	var then := float((list[0] as Dictionary)[key])
	# A share out of one is weighed as it is; an amount against itself.
	var step := TREND_STEP if key == "unrest" or key == "monsters" \
		else maxf(1.0, then) * TREND_STEP
	if now > then + step:
		return 1
	return -1 if now < then - step else 0


# ----------------------------------------------- what it lives by, and on whom

## 風土と街道: one line saying what the place lives by, how much of its ground is
## peopled, and what came in and went out by road last year. Built once; only the
## words change, so it can be brought up to date every season.
var _living: Dictionary = {}


func _build_living() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	_body.add_child(box)
	_living["box"] = box
	_living["says"] = _wrapping("", Palette.FONT_CAPTION + 1, Palette.TEXT)
	box.add_child(_living["says"])
	for entry: Array in [["room", "人口／器"], ["in", "入"], ["out", "出"]]:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		box.add_child(row)
		var head := Palette.label(entry[1], Palette.FONT_CAPTION, Palette.TEXT_MUTED)
		head.custom_minimum_size = Vector2(68, 0)
		row.add_child(head)
		if entry[0] == "room":
			var bar := Control.new()
			bar.custom_minimum_size = Vector2(0, 8)
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bar.draw.connect(func():
				bar.draw_rect(Rect2(Vector2.ZERO, bar.size), Color(1, 1, 1, 0.09))
				bar.draw_rect(Rect2(Vector2.ZERO,
					Vector2(bar.size.x * float(_living.get("share", 0.0)), bar.size.y)), Palette.HOUSE))
			row.add_child(bar)
			_living["bar"] = bar
		# The figure beside the bar takes the room it needs; a cargo list runs on.
		var words := Palette.label("", Palette.FONT_CAPTION, Palette.TEXT) if entry[0] == "room" \
			else _wrapping("", Palette.FONT_CAPTION, Palette.TEXT)
		head.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(words)
		_living[entry[0]] = words
		words.set_meta(&"row", row)


func _sync_living(s: SettlementState) -> void:
	var ledger := Trade.ledger(s.id)
	(_living["says"] as Label).text = lives_by(s, ledger)
	_living["share"] = clampf(s.fullness(), 0.0, 1.0)
	(_living["bar"] as Control).queue_redraw()
	(_living["room"] as Label).text = "%d／%d人" % [int(s.population), int(s.capacity)]
	(_living["in"] as Label).text = _cargo(s, ledger, "in")
	(_living["out"] as Label).text = _cargo(s, ledger, "out")
	# Before the first year's loads there is one thing to say of both, said once.
	((_living["out"] as Label).get_meta(&"row") as Control).visible = not GameState.world.trade_flows.is_empty()


const WORK := {
	Industry.MINING: "鉱山で生き", Industry.FORESTRY: "木を伐って生き",
	Industry.FARMING: "畑で生き", Industry.TRADE: "市で生き", Industry.FRONTIER: "魔物に備えて生き",
}


## The share of what a town eats in a year that a load of wheat has to come to
## before the sentence names where it came from or went.
const WORTH_NAMING := 0.03


## What a place lives by, in a sentence: its work, and where its bread comes from.
static func lives_by(s: SettlementState, ledger: Array[Dictionary]) -> String:
	var ground := s.terrain_label()
	var work := "%sこの地は%s、" % [ground + "の" if ground != "" else "", WORK.get(s.industry, "働いて生き")]
	var shut := Trade.cut_off(s.id)
	if shut != "":
		return work + Trade.CUT_LABELS[shut] + _behind_shut_roads(s)
	if s.is_starving():
		return work + "届く麦では足りず、飢えている。"
	var eaten := s.food_use() * SimConfig.TICKS_PER_YEAR
	var least := eaten * WORTH_NAMING
	if s.grown < 1.0:
		# Where little is wanting, little is a great help.
		least = minf(least, eaten * (1.0 - s.grown) * 0.5)
	var from := _chief_partner(ledger, "in", least)
	var to := _chief_partner(ledger, "out", least)
	var realm := s.relief * SimConfig.TICKS_PER_YEAR
	if s.grown < 1.0:
		if from != "" and realm >= least:
			return work + "足りぬ麦は%sと国の蔵に頼る。" % from
		if from != "":
			return work + "足りぬ麦は%sから来る。" % from
		if realm >= least:
			return work + "足りぬ麦は国の蔵に頼る。"
		return work + "足りぬ麦は蓄えで補う。"
	if from != "" and to != "":
		return work + "麦は%sから入り、%sへ抜ける。" % [from, to]
	if to != "":
		return work + "余った麦を%sへ送る。" % to
	if realm <= -least:
		return work + "余った麦を国の蔵へ納める。"
	return work + "麦は己の畑で足りる。"


static func _behind_shut_roads(s: SettlementState) -> String:
	if s.is_starving():
		return "で街道をすべて閉ざされ、飢えている。"
	var years := s.years_of_store()
	if years == INF:
		return "で街道をすべて閉ざされたが、己の畑で足りる。"
	if years <= Portents.STORE_RUNS_LOW:
		return "で街道をすべて閉ざされ、蓄えはあと%d年ほど。" % maxi(1, roundi(years))
	return "で街道をすべて閉ざされ、己の蓄えで耐えている。"


## The town most of the bread (or another good) came from, or went to, if it was `least` or more.
static func _chief_partner(ledger: Array[Dictionary], way: String, least: float,
		good := "food") -> String:
	var most := least
	var best := ""
	for road in ledger:
		var amount := float((road[way] as Dictionary).get(good, 0.0))
		var other := GameState.world.get_settlement(road["other"])
		if amount >= most and other != null:
			most = amount
			best = other.display_name
	return best


## A year's cargo one way, summed over the roads and named for the town the most
## of it went with, and what the ruler's wagons took or brought:
## 「麦 54（カン港 ほか）　国の蔵から 120　鉱石 34（ヘギ丘）」.
static func _cargo(s: SettlementState, ledger: Array[Dictionary], way: String) -> String:
	if GameState.world.trade_flows.is_empty():
		return "荷は、最初の年が巡ると動きだす"
	var parts: Array[String] = []
	for good in Trade.GOODS:
		var amount := 0.0
		var partners := 0
		for road in ledger:
			var here := float((road[way] as Dictionary).get(good, 0.0))
			if here >= 0.5:
				amount += here
				partners += 1
		if amount > 0.0:
			parts.append("%s %d（%s%s）" % [MapCaravans.LABELS[good], roundi(amount),
				_chief_partner(ledger, way, 0.5, good), " ほか" if partners > 1 else ""])
		if good == "food":
			var realm := roundi(s.relief * SimConfig.TICKS_PER_YEAR) * (1 if way == "in" else -1)
			if realm > 0:
				parts.append("国の蔵%s %d" % ["から" if way == "in" else "へ", realm])
	return "　 ".join(parts) if not parts.is_empty() else "なし"


# ------------------------------------------------------------ what is going on

static func _running(id: StringName) -> Array[DisasterInstance]:
	return Oracle.regional_running().filter(
		func(inst: DisasterInstance) -> bool: return inst.target_settlement_id == id)


## Whole years still to run, and never "0": what is under a year is its last.
static func years_left(inst: DisasterInstance) -> int:
	return ceili(float(inst.start_tick + inst.duration_ticks - SimClock.current_tick)
		/ SimConfig.TICKS_PER_YEAR)


static func time_left(inst: DisasterInstance) -> String:
	var years := years_left(inst)
	return "あと%d年" % years if years > 1 else "まもなく終わる"


func _fill_now(s: SettlementState) -> void:
	_empty(_now_box)
	for inst in _running(s.id):
		var def := ContentRegistry.get_disaster(inst.definition_id)
		if def == null:
			continue
		_now_box.add_child(_now_line(Glyph.DISASTER_GLYPHS.get(def.definition_id, &"sun"),
			"%s　%s" % [def.display_name, time_left(inst)], _what_it_does(def),
			Palette.GOOD if def.is_benevolent else Palette.DANGER.lightened(0.15)))
	if s.starving:
		_now_box.add_child(_now_line(&"hunger", "飢饉",
			"蓄えが尽き、人が減り、不満がたまっている", Palette.DANGER.lightened(0.15)))
	var beast := _beast_abroad(s)
	if not beast.is_empty():
		_now_box.add_child(_beast_row(beast))
	var war := CivilWar.war_of(s.controlling_org_id)
	if war != null:
		var card := _row_card(func(): focus_requested.emit({"tab": "incidents", "war": war.war_id}))
		var row: HBoxContainer = card.get_meta(&"row")
		var other := GameState.get_organization(war.side_b if s.controlling_org_id == war.side_a else war.side_a)
		var icon := GlyphIcon.make(&"swords", Palette.DANGER.lightened(0.15), 32)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(icon)
		var words := _words(row)
		words.add_child(_counting_line(func() -> String:
			return "戦のさなか　%d年目" % (war.years(SimClock.current_tick) + 1),
			Palette.FONT_BODY, Palette.DANGER.lightened(0.15)))
		var fought := 0
		for battle: Dictionary in war.battles:
			fought += int(String(battle["settlement_id"]) == String(s.id))
		words.add_child(_line("相手は%s%s" % [other.formal_name() if other != null else "分かれた国",
			"。この地で%d度戦った" % fought if fought > 0 else ""],
			Palette.FONT_CAPTION, Palette.TEXT_MUTED))
		row.add_child(_arrow())
		_now_box.add_child(card)
	_now_box.visible = _height != Height.LOW and _now_box.get_child_count() > 0


## What a glance has to be told, the gravest first: hunger, a war, what the god has
## laid here, a beast, a road shut — as many as one line holds, and how many more
## there are; and where there is none of it, what the place lives by.
func _fill_glance(s: SettlementState) -> void:
	_empty(_glance)
	var red := Palette.DANGER.lightened(0.15)
	var said: Array[Array] = []
	if s.starving:
		said.append([&"hunger", "飢饉", red])
	if CivilWar.war_of(s.controlling_org_id) != null:
		said.append([&"swords", "戦のさなか", red])
	for inst in _running(s.id):
		var def := ContentRegistry.get_disaster(inst.definition_id)
		if def != null:
			said.append([Glyph.DISASTER_GLYPHS.get(def.definition_id, &"sun"),
				"%s　%s" % [def.display_name, time_left(inst)], Palette.GOOD if def.is_benevolent else red])
	var beast := _beast_abroad(s)
	if not beast.is_empty():
		said.append([&"beast", ChronicleText.beast_short(String(beast["name"])), red])
	var shut := Trade.cut_off(s.id)
	if shut != "":
		said.append([&"cart", "街道は%sで不通" % Trade.CUT_LABELS[shut], red])
	if said.is_empty():
		var line := _line("", Palette.FONT_CAPTION + 1, Palette.TEXT)
		var tell := func(): line.text = lives_by(s, Trade.ledger(s.id))
		tell.call()
		_counting.append(tell)
		_glance.add_child(line)
		return
	# The sheet is as wide as its parent and no wider: a line longer than that would
	# push both its edges off the screen.
	var room := get_parent_control().size.x - get_theme_stylebox("panel").get_minimum_size().x
	var shown := 0
	for one in said:
		var entry := HBoxContainer.new()
		entry.add_theme_constant_override("separation", 8)
		var icon := GlyphIcon.make(one[0], one[2], 24)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		entry.add_child(icon)
		entry.add_child(Palette.label(one[1], Palette.FONT_CAPTION + 1, one[2]))
		# Measured where it stands: outside the tree it has another font.
		_glance.add_child(entry)
		var wide := entry.get_combined_minimum_size().x + GLANCE_GAP
		if shown > 0 and wide > room - (0.0 if shown == said.size() - 1 else GLANCE_REST):
			entry.free()
			continue
		room -= wide
		shown += 1
	if shown < said.size():
		_glance.add_child(Palette.label("ほか%d" % (said.size() - shown), Palette.FONT_CAPTION, Palette.TEXT_MUTED))


## The beast abroad: it leads to the last that was written of it.
func _beast_row(beast: Dictionary) -> Control:
	var fell := (beast["fell"] as Array).size()
	return _standing_row(&"beast", Palette.DANGER.lightened(0.15), String(beast["name"]), "%sから荒らしている%s" % [
		ChronicleText.year(int(beast["since"])), "。挑んだ%d人が戻らない" % fell if fell > 0 else ""],
		# (A beast written down before its tale was kept has nothing to open.)
		{"tab": "chronicle", "event": StringName(beast["event"]), "settlement": settlement_id}
			if String(beast.get("event", "")) != "" else {})


## Somebody who went after it and did not come back.
func _fallen_row(person: NotableIndividual, beast: Dictionary) -> Control:
	var card := _row_card(func(): focus_requested.emit({"tab": "lineage", "person": person.person_id}))
	var row: HBoxContainer = card.get_meta(&"row")
	var face := PortraitIcon.make(person.person_id, 50)
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(face)
	var words := _words(row)
	words.add_child(_line(person.full_name, Palette.FONT_BODY, Palette.TEXT))
	words.add_child(_line("%sに%sを追い、戻らなかった" % [ChronicleText.year(person.death_tick), beast["name"]],
		Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	row.add_child(_arrow())
	return card


## What the god's hand is doing here, in the words the card promised it in.
static func _what_it_does(def: DisasterDefinition) -> String:
	return RegionHandSheet.LINES.get(def.definition_id, "")


func _now_line(glyph: StringName, title: String, note: String, colour: Color) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(GlyphIcon.make(glyph, colour, 34))
	var words := _words(row)
	words.add_child(_line(title, Palette.FONT_BODY, colour))
	words.add_child(_line(note, Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	return row


func _sync_hand() -> void:
	var full := not Oracle.hands_full().is_empty()
	_act_hand.text = "この地に下す" if not full else "この地に下す（神の手はふさがっている）"
	_hand.tint = Palette.ACCENT if not full else Palette.TEXT_MUTED


# ----------------------------------------------------------- what lies behind

func _fill_more(s: SettlementState) -> void:
	_empty(_more)
	var ties := GridContainer.new()
	ties.columns = 2
	ties.add_theme_constant_override("h_separation", 8)
	ties.add_theme_constant_override("v_separation", 8)
	for entry: Array in [["属する国", s.controlling_org_id], ["信仰", s.religion_id],
			["主なギルド", s.dominant_guild_id], ["この地の声", s.faction_lean_id]]:
		ties.add_child(_tie(entry[0], GameState.get_organization(entry[1])))
	_more.add_child(ties)

	_more.add_child(_heading("この地の出来事"))
	var told := _events.size() if _unfolded.has("events") else mini(EVENTS_SHOWN, _events.size())
	for e in _events.slice(0, told):
		_more.add_child(_event_row(e))
	if _events.is_empty():
		_more.add_child(_wrapping("記されるほどのことは、まだ起きていない。代替わり・戦・災い・逸話があれば、ここに並ぶ。",
			Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	_fold(told, _events.size(), "events", "その前の出来事　%d件")
	_fill_standing(s)

	_more.add_child(_heading("土地の物語"))
	var lords := _lords.duplicate()
	lords.reverse()
	var shown := lords.size() if _unfolded.has("lords") else mini(LORDS_SHOWN, lords.size())
	for i in shown:
		_more.add_child(_lord_row(lords[i], i == 0))
	_fold(shown, lords.size(), "lords", "さらに昔の領主　%d代")
	_fill_roads(s)
	var end := Control.new()
	end.custom_minimum_size = Vector2(0, 16)
	_more.add_child(end)


## 街道の先: every town a road leads to, and what went along it last year.
func _fill_roads(s: SettlementState) -> void:
	var roads := Trade.roads_of(s.id)
	if roads.is_empty():
		return
	_more.add_child(_heading("街道の先"))
	for road in roads:
		var other: SettlementState = GameState.world.get_settlement(road["b"] if road["a"] == s.id else road["a"])
		if other != null:
			_more.add_child(_road_row(s, other))


func _road_row(s: SettlementState, other: SettlementState) -> Control:
	var card := _row_card(func(): focus_requested.emit({"tab": "map", "settlement": other.id}))
	card.set_meta(&"leads_to", {"settlement": other.id})
	var row: HBoxContainer = card.get_meta(&"row")
	var arms := CrestIcon.make(other.ruling_house_id, 38)
	arms.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(arms)
	# Whose it is may change while the sheet stays open.
	_counting.append(func():
		if arms.house_id != other.ruling_house_id:
			arms.house_id = other.ruling_house_id
			arms.queue_redraw())
	var words := _words(row)
	words.add_child(_line(other.display_name, Palette.FONT_BODY, Palette.TEXT))
	words.add_child(_counting_line(func() -> String: return road_line(s.id, other.id), Palette.FONT_CAPTION,
		Palette.TEXT_MUTED))
	row.add_child(_arrow())
	return card


## "入 麦54　・　出 鉱石34", or why nothing passes.
static func road_line(from: StringName, to: StringName) -> String:
	for road in Trade.ledger(from):
		if road["other"] != to:
			continue
		if road["cut"] != "":
			return "%sで閉ざされている" % Trade.CUT_LABELS[road["cut"]]
		var parts: Array[String] = []
		for way: Array in [["in", "入"], ["out", "出"]]:
			var goods: Array[String] = []
			for good in Trade.GOODS:
				var amount := roundi(float((road[way[0]] as Dictionary).get(good, 0.0)))
				if amount > 0:
					goods.append("%s%d" % [MapCaravans.LABELS[good], amount])
			if not goods.is_empty():
				parts.append("%s %s" % [way[1], "・".join(goods)])
		return "　".join(parts) if not parts.is_empty() else "去年は荷が通っていない"
	return "まだ荷が通っていない"


## The way to what a long part has been cut short of.
func _fold(shown: int, there: int, part: String, words: String) -> void:
	if shown >= there:
		return
	var rest := Button.new()
	rest.text = words % (there - shown)
	Palette.style_action(rest, false)
	rest.pressed.connect(func():
		_unfolded.append(part)
		refresh())
	_more.add_child(rest)


## The beast nobody has killed yet, while there are monsters enough about for it
## to be anything but a story.
static func _beast_abroad(s: SettlementState) -> Dictionary:
	return LandRecord.beast_abroad(s)


## What stands here under somebody's name, and what monsters did here.
func _fill_standing(s: SettlementState) -> void:
	if not s.landmarks.is_empty():
		_more.add_child(_heading("この地に立つもの"))
	for l: Dictionary in s.landmarks:
		var builder := GameState.get_person(StringName(l["person"]))
		_more.add_child(_standing_row(Glyph.thing_glyph(l["thing"]), Palette.ACCENT, String(l["name"]),
			"%s　%sが築く" % [ChronicleText.year(int(l["tick"])),
				builder.full_name if builder != null else "名の伝わらぬ者"],
			{"tab": "lineage", "person": StringName(l["person"])} if builder != null else {}))
	var beast := _beast_abroad(s)
	var fell: Array = beast.get("fell", [])
	if not _losses.is_empty() or not fell.is_empty():
		_more.add_child(_heading("魔物の害"))
	# The latest first, like everything else here.
	var latest := fell.slice(-FALLEN_SHOWN)
	latest.reverse()
	for id: Variant in latest:
		if GameState.get_person(StringName(str(id))) != null:
			_more.add_child(_fallen_row(GameState.get_person(StringName(str(id))), beast))
	var told := _losses.size() if _unfolded.has("losses") else mini(LOSSES_SHOWN, _losses.size())
	for e in _losses.slice(0, told):
		var village: bool = e.payload.has("village")
		_more.add_child(_standing_row(&"ruin" if village else &"beast", Palette.DANGER.lightened(0.15),
			"失われた%s" % e.payload["village"] if village else "町が囲まれる",
			"%s　%s" % [ChronicleText.year(e.tick), e.payload["beast"]],
			{"tab": "chronicle", "event": e.event_id, "settlement": settlement_id}))
	_fold(told, _losses.size(), "losses", "その前の害　%d度")


func _standing_row(glyph: StringName, colour: Color, title: String, note: String, focus: Dictionary) -> Control:
	var card := _row_card(func(): focus_requested.emit(focus)) if not focus.is_empty() else _row_card(Callable())
	var row: HBoxContainer = card.get_meta(&"row")
	var icon := GlyphIcon.make(glyph, colour, 34)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var words := _words(row)
	words.add_child(_line(title, Palette.FONT_BODY, Palette.TEXT))
	words.add_child(_line(note, Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	if not focus.is_empty():
		row.add_child(_arrow())
	return card


func _tie(label: String, org: Organization) -> Control:
	var card := _row_card(func(): focus_requested.emit({"tab": "lineage", "org": org.org_id})) \
		if org != null else _row_card(Callable())
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row: HBoxContainer = card.get_meta(&"row")
	var words := _words(row)
	words.add_child(_line(label, Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	words.add_child(_line(org.formal_name() if org != null else "なし", Palette.FONT_BODY,
		Heraldry.of_org(org).lightened(0.25) if org != null else Palette.TEXT_MUTED))
	if org != null:
		row.add_child(_arrow())
	return card


func _event_row(e: HistoryEvent) -> Control:
	var focus := {"tab": "chronicle", "event": e.event_id, "settlement": settlement_id}
	var card := _row_card(func(): focus_requested.emit(focus))
	var row: HBoxContainer = card.get_meta(&"row")
	var year := _line(ChronicleText.year_short(e.tick), Palette.FONT_CAPTION, Palette.ACCENT)
	year.clip_text = false
	year.custom_minimum_size = Vector2(62, 0)
	year.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	row.add_child(year)
	var text := Palette.label(e.description, Palette.FONT_CAPTION + 1, Palette.TEXT)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.max_lines_visible = 2
	text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# A label that wraps claims no height until told how wide it is.
	text.custom_minimum_size = Vector2(0, 50)
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(text)
	row.add_child(_arrow())
	return card


func _lord_row(lord: Dictionary, current: bool) -> Control:
	var house := GameState.get_organization(lord["house"])
	var card := _row_card(func(): focus_requested.emit({"tab": "lineage", "org": house.org_id})) \
		if house != null else _row_card(Callable())
	var row: HBoxContainer = card.get_meta(&"row")
	var arms := CrestIcon.make(lord["house"], 38)
	arms.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(arms)
	var words := _words(row)
	words.add_child(_line(house.formal_name() if house != null else "治める家なし",
		Palette.FONT_BODY, Palette.TEXT if current else Palette.TEXT.darkened(0.15)))
	words.add_child(_counting_line(func() -> String: return lord_line(lord, current),
		Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	if house != null:
		row.add_child(_arrow())
	return card


## "225年〜318年（93年）　・　奪取　・　当主5代", as much of it as is known.
static func lord_line(lord: Dictionary, current: bool) -> String:
	var parts: Array[String] = []
	var from := int(lord["tick"])
	var until := int(lord["until"])
	if from >= 0:
		# What a reader gets by taking one printed year from the other.
		var years := ChronicleText.year_of(SimClock.current_tick if current else maxi(from, until)) \
			- ChronicleText.year_of(from)
		parts.append("%s〜%s" % [ChronicleText.year(from), "" if current
			else (ChronicleText.year(until) if until >= 0 else "？")])
		if current or until >= 0:
			parts[0] += "（%d年）" % years
	elif current:
		parts.append("いまの領主")
	elif until >= 0:
		parts.append("〜%s" % ChronicleText.year(until))
	parts.append(LandRecord.how_said(lord))
	if int(lord["heads"]) > 1:
		parts.append("当主%d代" % int(lord["heads"]))
	return "　・　".join(parts)


# ------------------------------------------------------------------- the parts

func _heading(text: String) -> Control:
	var box := MarginContainer.new()
	box.add_theme_constant_override("margin_top", 8)
	box.add_child(Palette.label(text, Palette.FONT_TITLE - 2, Palette.ACCENT))
	return box


## A row that leads somewhere when tapped, and only when it has somewhere to
## lead. What goes in it is added to its `row` meta.
func _row_card(on_tap: Callable) -> PanelContainer:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.PANEL_RAISED if on_tap.is_valid() else Color(Palette.PANEL_RAISED, 0.4)
	box.set_corner_radius_all(10)
	box.content_margin_left = 12
	box.content_margin_right = 10
	box.content_margin_top = 6
	box.content_margin_bottom = 6
	card.add_theme_stylebox_override("panel", box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)
	card.set_meta(&"row", row)
	if on_tap.is_valid():
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.gui_input.connect(func(event: InputEvent):
			if Touch.tapped(card, event):
				on_tap.call())
	else:
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return card


static func _words(row: HBoxContainer) -> VBoxContainer:
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", -1)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(words)
	return words


static func _arrow() -> Control:
	var arrow := GlyphIcon.make(&"onward", Palette.TEXT_DIM.lightened(0.2), 16)
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return arrow


static func _line(text: String, font_size: int, colour: Color) -> Label:
	var label := Palette.label(text, font_size, colour)
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


## A line that goes on below where it has to. It claims no height until it is told
## how wide it is, so whoever measures the sheet does so after a layout.
static func _wrapping(text: String, font_size: int, colour: Color) -> Label:
	var label := Palette.label(text, font_size, colour)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


static func _empty(box: Container) -> void:
	for child in box.get_children():
		box.remove_child(child)
		child.queue_free()
