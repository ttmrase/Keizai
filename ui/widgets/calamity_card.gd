class_name CalamityCard
extends PanelContainer

## One calamity or blessing: what it does, for how long, at what price — and,
## once it has been tapped, the question whether to send it, which goes away by
## itself if it is not answered. The panel decides when it is armed; the card only
## shows it.

## What each calamity does, in the words a chronicler would use. Read from what
## the definitions actually change, not what their names suggest.
const EFFECT_LINES := {
	&"drought": "実りが枯れ、飢えと不満が広がる",
	&"plague": "人が死に、家が絶えかねない",
	&"wildfire": "森が焼け、木材と実りが失われる",
	&"monster_incursion": "魔物が溢れ、武を頼む者が台頭する",
	&"bountiful_harvest": "実りが溢れ、飢えが遠のく",
	&"mineral_strike": "鉱脈が開け、職人と商人が潤う",
	&"blessed_grove": "森が茂り、木材が満ちる",
}

var definition: DisasterDefinition
var tint: Color
var _cost: Label
var _effect: Label
var _tags: HFlowContainer
var _status: Label
var _running: ProgressBar
var _confirm: PanelContainer
var _confirm_text: Label
var _fuse: ProgressBar


static func make(of: DisasterDefinition) -> CalamityCard:
	var card := CalamityCard.new()
	card.definition = of
	card.tint = Palette.GOOD if of.is_benevolent else Palette.DANGER.lightened(0.1)
	card._build()
	return card


func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(0, 176)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 4)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rows)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(head)
	head.add_child(GlyphIcon.make(Glyph.DISASTER_GLYPHS.get(definition.definition_id, &"sun"), tint, 34))
	var name_label := Palette.label(definition.display_name, Palette.FONT_BODY + 1, Palette.TEXT)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_label)
	head.add_child(GlyphIcon.make(&"sparkle", Palette.ACCENT, 20))
	_cost = Palette.label("", Palette.FONT_TITLE - 2, Palette.ACCENT)
	head.add_child(_cost)

	_effect = Palette.label("", Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	_effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(_effect)
	_tags = HFlowContainer.new()
	_tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tags.add_theme_constant_override("h_separation", 6)
	_tags.add_theme_constant_override("v_separation", 4)
	rows.add_child(_tags)
	_status = Palette.label("", Palette.FONT_CAPTION, tint.lightened(0.2))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rows.add_child(_status)
	_running = ProphecyCard.bar(0.0, tint, 7)
	rows.add_child(_running)

	_confirm = PanelContainer.new()
	_confirm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_confirm.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_END
	_confirm.custom_minimum_size.y = Palette.TOUCH_MIN
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.ACCENT
	box.set_corner_radius_all(10)
	box.content_margin_left = 10
	box.content_margin_right = 10
	box.content_margin_top = 6
	box.content_margin_bottom = 8
	_confirm.add_theme_stylebox_override("panel", box)
	var ask := VBoxContainer.new()
	ask.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ask.alignment = BoxContainer.ALIGNMENT_CENTER
	_confirm.add_child(ask)
	_confirm_text = Palette.label("", Palette.FONT_BODY + 1, Palette.INK)
	_confirm_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ask.add_child(_confirm_text)
	_fuse = ProphecyCard.bar(1.0, Palette.INK, 6)
	(_fuse.get_theme_stylebox("background") as StyleBoxFlat).bg_color = Color(Palette.INK, 0.25)
	ask.add_child(_fuse)
	rows.add_child(_confirm)


## `foretold` are the running prophecies; those this would serve are named on it.
func sync(armed: bool, foretold: Array) -> void:
	var id := definition.definition_id
	var price := Oracle.cost_of(id)
	var affordable := Oracle.can_afford(id)
	var left := _seasons_left()
	add_theme_stylebox_override("panel", ProphecyCard.frame(tint, 0.18 if armed else 0.0,
		1.0 if armed or left > 0 else 0.45))
	_cost.text = str(price) if price > 0 else "—"
	_cost.add_theme_color_override("font_color", Palette.ACCENT if affordable else Palette.TEXT_MUTED)
	_effect.text = "重ねて下すと、さらに強まる" if armed and left > 0 else EFFECT_LINES.get(id, "")
	DialCard.tag(_tags, foretold, Levers.CALAMITY, id)
	_tags.visible = _tags.visible and not armed
	_running.visible = left > 0 and not armed
	_running.value = float(left) / maxf(1.0, float(definition.duration_ticks))
	_status.visible = not armed
	if left > 0:
		_status.text = "続いている　%s" % _years(left, "あと")
	elif not affordable:
		_status.text = "神威が足りない　満ちるまで%s" % _years(
			ceili((float(price) - Oracle.might) / Oracle.MIGHT_PER_YEAR) * SimConfig.TICKS_PER_YEAR, "あと")
	else:
		_status.text = "%sつづく" % _years(definition.duration_ticks, "")
	_status.add_theme_color_override("font_color", tint.lightened(0.2) if affordable or left > 0
		else Palette.TEXT_MUTED)
	_confirm.visible = armed
	_confirm_text.text = "下す　%d → %d" % [int(Oracle.might), int(Oracle.might) - price] if price > 0 else "下す"


## How much of the time to answer is left, 1 to 0.
func burn(share: float) -> void:
	_fuse.value = share


func _seasons_left() -> int:
	var left := 0
	for inst in GameState.world.active_disasters:
		if inst.definition_id == definition.definition_id and inst.target_settlement_id == &"":
			left = maxi(left, inst.start_tick + inst.duration_ticks - SimClock.current_tick)
	return left


static func _years(seasons: int, before: String) -> String:
	return "%s%d年" % [before, maxi(1, ceili(float(seasons) / float(SimConfig.TICKS_PER_YEAR)))]
