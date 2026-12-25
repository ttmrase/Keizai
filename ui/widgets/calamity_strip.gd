class_name CalamityStrip
extends HFlowContainer

## The calamities and blessings now running, in words, under the portents: what,
## where, and how long yet. The ground shows it too, but the ground is busy
## answering another question. One on a single place leads to that place.

signal place_chosen(settlement_id: StringName)
signal god_requested

const SHOWN := 4

var _signature := ""


func _init() -> void:
	add_theme_constant_override("h_separation", 8)
	add_theme_constant_override("v_separation", 0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func refresh() -> void:
	var entries := entries_now()
	var signature := str(entries)
	if signature == _signature:
		return
	_signature = signature
	for child in get_children():
		remove_child(child)
		child.queue_free()
	for entry in entries.slice(0, SHOWN):
		add_child(_chip(entry))
	if entries.size() > SHOWN:
		add_child(_chip({"glyph": &"unrest", "text": "ほか%d" % (entries.size() - SHOWN),
			"good": false, "place": &""}))


## One for each place's, and one for each kind that is over the whole world,
## however many of that kind were called: the longest of them says how long.
static func entries_now() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var tick := SimClock.current_tick
	var longest := {}
	for inst in GameState.world.active_disasters:
		var def := ContentRegistry.get_disaster(inst.definition_id)
		if def == null or not inst.is_active(tick):
			continue
		if inst.target_settlement_id != &"":
			var s: SettlementState = GameState.world.settlements.get(inst.target_settlement_id)
			if s != null:
				out.append(_entry(def, s.display_name, inst, s.id))
			continue
		var known: DisasterInstance = longest.get(inst.definition_id)
		if known == null or inst.start_tick > known.start_tick:
			longest[inst.definition_id] = inst
	for id: StringName in longest:
		out.append(_entry(ContentRegistry.get_disaster(id), "世界", longest[id], &""))
	return out


static func _entry(def: DisasterDefinition, where: String, inst: DisasterInstance,
		place: StringName) -> Dictionary:
	return {"glyph": Glyph.DISASTER_GLYPHS.get(def.definition_id, &"sun"),
		"text": "%s　%s　%s" % [where, def.display_name, RegionSheet.time_left(inst)],
		"good": def.is_benevolent, "place": place}


func _chip(entry: Dictionary) -> Control:
	var colour := Palette.GOOD if entry["good"] else Palette.DANGER.lightened(0.2)
	var chip := PanelContainer.new()
	chip.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
	chip.add_theme_stylebox_override("panel", MapLegend.slim(false, Color(colour, 0.7)))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(row)
	var icon := GlyphIcon.make(entry["glyph"], colour, 26)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var label := Palette.label(entry["text"], Palette.FONT_CAPTION + 1, Palette.TEXT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(label)
	chip.mouse_filter = Control.MOUSE_FILTER_STOP
	chip.gui_input.connect(func(event: InputEvent):
		if not Touch.tapped(chip, event):
			return
		if entry["place"] != &"":
			place_chosen.emit(entry["place"])
		else:
			god_requested.emit())
	return chip
