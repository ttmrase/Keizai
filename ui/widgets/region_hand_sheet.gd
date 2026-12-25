class_name RegionHandSheet
extends RefCounted

## 神の指 — the seven calamities and blessings, laid on one place.
##
## Opened from the place itself, so where is settled before what. Each card says
## what it does there, for how many years, and what it costs; the first tap arms
## it and the second calls it down, as on the god's own panel. One that cannot be
## called says why, and shakes its head if pressed.

## A call was made; the sheet has closed.
signal called(definition_id: StringName)

## What each does to the one place it falls on: what the regional effects of the
## definitions change, in a chronicler's words.
const LINES := {
	&"drought": "畑が干上がり、蓄えが減り、不満がたまる",
	&"plague": "民が倒れ、町が細り、不満がたまる",
	&"wildfire": "森と畑が焼け、材木が絶え、不満がたまる",
	&"monster_incursion": "魔物がこの地だけを襲い、民を減らす",
	&"bountiful_harvest": "実りが溢れ、蓄えが増え、不満が和らぐ",
	&"mineral_strike": "鉱石が湧くように採れ、町が富む",
	&"blessed_grove": "材木が豊かに採れ、町が富む",
}

const ARM_SECONDS := 3.0

var sheet: Sheet
var settlement_id: StringName
var _cards: Dictionary = {}
var _armed: StringName = &""
## Counts up with every arming, so a timer set for an earlier one is ignored.
var _arming := 0
var _purse: Label
## Why none of the seven can be called, when it is the same for all of them.
var _full: Label


static func open(host: Control, id: StringName) -> RegionHandSheet:
	var out := RegionHandSheet.new()
	out._build(host, id)
	return out


func _build(host: Control, id: StringName) -> void:
	settlement_id = id
	var s: SettlementState = GameState.world.settlements[id]
	sheet = Sheet.open(host, "%sに下す" % s.display_name,
		"この地にだけ及ぶ。二度押すと下る。それがこの地の誰を富ませ、誰を苦しめるかは、人の側のこと。")
	sheet.keep_low(0.06)
	_purse = Palette.label("", Palette.FONT_BODY, Palette.ACCENT)
	sheet.pin(_purse)
	_full = Palette.label("", Palette.FONT_BODY, Palette.DANGER.lightened(0.25))
	_full.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sheet.pin(_full)
	sheet.body.add_theme_constant_override("separation", 8)
	# What ruins first, then what is kindly meant; the dearest of each last.
	var definitions := GodPowerAPI.available_disasters().filter(
		func(d: DisasterDefinition) -> bool: return d.targeted)
	definitions.sort_custom(func(x: DisasterDefinition, y: DisasterDefinition) -> bool:
		if x.is_benevolent != y.is_benevolent:
			return y.is_benevolent
		var px := int(Oracle.REGIONAL_COST.get(x.definition_id, 0))
		var py := int(Oracle.REGIONAL_COST.get(y.definition_id, 0))
		return px < py if px != py else String(x.definition_id) < String(y.definition_id))
	for definition: DisasterDefinition in definitions:
		sheet.body.add_child(_card(definition))
	# It holds itself for as long as the sheet is open, and no longer.
	sheet.set_meta(&"hand", self)
	Oracle.might_changed.connect(_on_might)
	EventBus.tick_advanced.connect(_on_tick)
	sheet.tree_exiting.connect(func():
		Oracle.might_changed.disconnect(_on_might)
		EventBus.tick_advanced.disconnect(_on_tick))
	sync()


func _on_might(_value: float) -> void:
	sync()


func _on_tick(_tick: int) -> void:
	sync()


func _card(definition: DisasterDefinition) -> Control:
	var id := definition.definition_id
	var tint: Color = Palette.GOOD if definition.is_benevolent else Palette.DANGER
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.custom_minimum_size = Vector2(0, 96)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)
	var icon := GlyphIcon.make(Glyph.DISASTER_GLYPHS.get(id, &"sun"), tint.lightened(0.1), 42)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 0)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(words)
	var title := Palette.label("%s　%d年" % [definition.display_name,
		int(definition.duration_ticks / SimConfig.TICKS_PER_YEAR)], Palette.FONT_TITLE - 1, Palette.TEXT)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(title)
	var line := Palette.label("", Palette.FONT_CAPTION + 1, Palette.TEXT_MUTED)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.add_child(line)
	var price := Palette.label("", Palette.FONT_BODY, Palette.ACCENT)
	price.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	price.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(price)
	card.gui_input.connect(func(event: InputEvent):
		if Touch.tapped(card, event):
			press(id))
	_cards[id] = {"card": card, "row": row, "line": line, "price": price, "tint": tint}
	return card


func sync() -> void:
	if not sheet.is_in_group(Sheet.GROUP):
		return
	if not GameState.world.settlements.has(settlement_id):
		sheet.close()
		return
	_purse.text = "神威　%s　　・　　下している災厄・恵み　%d / %d" % [
		"∞" if Oracle.free_mode() else str(int(Oracle.might)),
		Oracle.regional_running().size(), Oracle.MAX_REGIONAL]
	_full.text = Oracle.hands_full()
	_full.visible = not _full.text.is_empty()
	for id: StringName in _cards:
		_sync_card(id)


func _sync_card(id: StringName) -> void:
	var entry: Dictionary = _cards[id]
	var why := Oracle.why_not_upon(id, settlement_id)
	var armed := _armed == id and why.is_empty()
	# Said once above the cards, so each can go on saying what it is.
	var said := why == _full.text
	var tint: Color = entry["tint"]
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.PANEL_RAISED if not armed else Palette.PANEL_RAISED.lerp(tint, 0.3)
	box.border_color = tint if armed else Color(tint, 0.45)
	box.set_border_width_all(2 if armed else 1)
	box.border_width_left = 5
	box.set_corner_radius_all(12)
	box.content_margin_left = 14
	box.content_margin_right = 16
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	(entry["card"] as PanelContainer).add_theme_stylebox_override("panel", box)
	var line: Label = entry["line"]
	line.text = "もう一度押すと下る" if armed else (LINES.get(id, "") if why.is_empty() or said else why)
	line.add_theme_color_override("font_color", Palette.TEXT if armed
		else (Palette.DANGER.lightened(0.25) if not why.is_empty() and not said else Palette.TEXT_MUTED))
	var price := Oracle.regional_cost_of(id)
	(entry["price"] as Label).text = "神威 %d" % price if price > 0 else "神威 —"
	(entry["row"] as Control).modulate = Color.WHITE if why.is_empty() else Color(1, 1, 1, 0.55 if said else 0.72)


## A finger on a card: refused, armed, or called down.
func press(id: StringName) -> void:
	if not Oracle.why_not_upon(id, settlement_id).is_empty():
		_disarm()
		_shake(_cards[id]["card"])
		return
	if _armed != id:
		_disarm()
		_armed = id
		_arming += 1
		var this_one := _arming
		_sync_card(id)
		sheet.get_tree().create_timer(ARM_SECONDS).timeout.connect(func():
			if _arming == this_one and is_instance_valid(sheet):
				_disarm())
		return
	_disarm()
	if Oracle.call_down_upon(id, settlement_id):
		sheet.close()
		called.emit(id)


func _disarm() -> void:
	var was := _armed
	_armed = &""
	if was != &"":
		_sync_card(was)


func _shake(card: Control) -> void:
	var start := card.position.x
	var tween := card.create_tween()
	for offset: float in [-8.0, 8.0, -5.0, 5.0, 0.0]:
		tween.tween_property(card, "position:x", start + offset, 0.05)
