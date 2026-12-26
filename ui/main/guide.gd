class_name Guide
extends RefCounted

## 手ほどき: six cards between the title and the game, in the order a player meets
## things — the map, the dials, a prophecy, a place, a family, the record. Each is a
## picture made with what the game itself is drawn with, of the very world that lies
## behind the title, and two lines under it.
##
## A card says which version of the guide added it. A reader who has seen an older
## guide is shown only what is new since, once.

const VERSION := 4
const PICTURE_HEIGHT := 292.0

const CARDS: Array[Dictionary] = [
	{"since": 4, "picture": &"map", "title": "地図は、いつも動いている",
		"body": "町と町を街道がつなぎ、麦・鉱石・木材の荷車が行き交う。町に触れると、誰が治め、どう暮らしているかが開く。まずは時を進めて、眺めてみよう。"},
	{"since": 1, "picture": &"dials", "title": "神が動かせるのは、世界だけ",
		"body": "鉱石・木材・収穫・魔物の四つの理を上げ下げし、災厄と恵みを下す。誰が王になるか、どの家が栄えるかは、すべて人が決める。"},
	{"since": 4, "picture": &"oath", "title": "未来を告げ、賭ける",
		"body": "「神の力」で、これから起きることを言い当てる。告げるだけなら失うものはない。神威——災厄を下す力——を賭けて誓えば、成ったときに授かるものは大きい。"},
	{"since": 4, "picture": &"hand", "title": "ひとつの地に、手を下す",
		"body": "町を開き、紙の頭にある日輪を押すと、その地だけに災いや恵みを下せる。困った町で人がどう動くかは、神にも決められない。"},
	{"since": 4, "picture": &"family", "title": "家を見守る",
		"body": "「系譜」で家か人を選び、開いた紙の頭にある目を押そう。誕生・代替わり・争いの知らせが届き、去るときは生涯が一枚の札になる。"},
	{"since": 4, "picture": &"record", "title": "歴史は、書になる",
		"body": "年代記には、世を変えた出来事が並ぶ。元をたどり、時代の章を読み、この世界の一冊をひらける。読み方に迷ったら、上の「？」を。"},
]


## The cards for somebody who has seen the guide up to `seen`.
static func cards_since(seen: int) -> Array:
	return CARDS.filter(func(card: Dictionary) -> bool: return int(card["since"]) > seen)


static func picture(kind: StringName) -> Control:
	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(0, PICTURE_HEIGHT)
	frame.clip_contents = true
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.BG
	box.set_corner_radius_all(12)
	frame.add_theme_stylebox_override("panel", box)
	var shown: Control
	match kind:
		&"map", &"hand":
			shown = GuideMap.make(kind == &"hand")
		&"dials":
			shown = _held(_dial())
		&"oath":
			shown = _held(_oath())
		&"family":
			shown = _held(_family())
		_:
			shown = _held(_record())
	frame.add_child(shown)
	_only_a_picture(frame)
	return frame


## Set in the middle of the frame, with air about it.
static func _held(content: Control) -> Control:
	var margins := MarginContainer.new()
	for side: String in ["left", "right"]:
		margins.add_theme_constant_override("margin_%s" % side, 16)
	content.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	margins.add_child(content)
	return margins


## None of it answers a finger: it shows what will.
static func _only_a_picture(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		(node as Control).focus_mode = Control.FOCUS_NONE
	for child in node.get_children():
		_only_a_picture(child)


static func _dial() -> Control:
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 12)
	# As it stands when somebody has just turned it up.
	rows.add_child(DialCard.picture(2, 1.4))
	var seven := HBoxContainer.new()
	seven.alignment = BoxContainer.ALIGNMENT_CENTER
	seven.add_theme_constant_override("separation", 26)
	for id: StringName in RegionHandSheet.LINES:
		var def := ContentRegistry.get_disaster(id)
		seven.add_child(GlyphIcon.make(Glyph.DISASTER_GLYPHS.get(id, &"sun"),
			Palette.GOOD if def != null and def.is_benevolent else Palette.DANGER.lightened(0.1), 38))
	rows.add_child(seven)
	return rows


static func _wrapped(text: String, font_size: int, colour: Color) -> Label:
	var label := Palette.label(text, font_size, colour)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


## One bar of the race between how near a future is and how long is left.
static func _meter(called: String, value: float, colour: Color, reading: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var label := Palette.label(called, Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	label.custom_minimum_size.x = 36
	row.add_child(label)
	row.add_child(ProphecyCard.bar(value, colour, 9))
	var said := Palette.label(reading, Palette.FONT_CAPTION, colour.lightened(0.25))
	said.custom_minimum_size.x = 84
	said.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(said)
	return row


## A future as the card of one looks once it is sworn, about a family of this world.
## Put together here out of what the cards offer to everybody, and not out of their
## own workings: a change to those must not be able to take the title down with it.
static func _oath() -> Control:
	var look: Array = ProphecyCard.look({"kind": ProphecyBook.THRONE})
	var colour: Color = look[2]
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", ProphecyCard.frame(colour, 0.1, 0.9))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	card.add_child(rows)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(GlyphIcon.make(look[1], colour, 28))
	var kind := Palette.label("%s　★★☆" % look[0], Palette.FONT_BODY, colour)
	kind.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(kind)
	head.add_child(ProphecyCard.seal(32))
	rows.add_child(head)
	var who := _houses(2)
	rows.add_child(_wrapped("いつの日か、%sの者が国の長の座に就く"
		% (who.back().formal_name() if not who.is_empty() else "この家"), Palette.FONT_TITLE - 1, Palette.TEXT))
	rows.add_child(_wrapped("誓い　神威を賭けた", Palette.FONT_CAPTION, ProphecyCard.OATH.lightened(0.15)))
	rows.add_child(_meter("近さ", 0.62, colour, "近づく ▲"))
	rows.add_child(_meter("時", 0.8, Palette.TEXT_MUTED, "まだある"))
	return card


## Three families of this world and who leads them, the first with the eye on it.
static func _family() -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	var first := true
	for house in _houses(3):
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var box := StyleBoxFlat.new()
		box.bg_color = Palette.PANEL_RAISED
		box.border_color = Watching.COLOUR if first else Palette.LINE
		box.set_border_width_all(2 if first else 1)
		box.set_corner_radius_all(12)
		box.set_content_margin_all(12)
		card.add_theme_stylebox_override("panel", box)
		var rows := VBoxContainer.new()
		rows.add_theme_constant_override("separation", 6)
		card.add_child(rows)
		var head := GameState.get_current_leader(house.org_id)
		var face: Control = PortraitIcon.make(head.person_id, 92) if head != null else CrestIcon.make(house.org_id, 92)
		face.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		rows.add_child(face)
		for line: Array in [[house.short_name(), Palette.FONT_BODY, Palette.TEXT],
				["当主%d歳" % head.age_years(SimClock.current_tick) if head != null else "当主を待つ",
					Palette.FONT_CAPTION, Palette.TEXT_MUTED]]:
			var label := Palette.label(line[0], line[1], line[2])
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			rows.add_child(label)
		var eye := GlyphIcon.make(&"eye", Watching.COLOUR if first else Palette.TEXT_DIM, 30)
		eye.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		rows.add_child(eye)
		row.add_child(card)
		first = false
	return row


## The first card of this world's own chronicle, and the way into its book.
static func _record() -> Control:
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 14)
	var told := "諸家が、ひとつの国に束ねられた。"
	for e: HistoryEvent in HistoryLog.backbone:
		if ChroniclePage.is_turning(e):
			told = e.description
			break
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", ProphecyCard.frame(Palette.POLITY, 0.12, 0.8))
	rows.add_child(card)
	var inside := HBoxContainer.new()
	inside.add_theme_constant_override("separation", 14)
	card.add_child(inside)
	var icon := GlyphIcon.make(&"crown", Palette.POLITY, 40)
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	inside.add_child(icon)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inside.add_child(words)
	words.add_child(Palette.label("建国", Palette.FONT_BODY, Palette.POLITY))
	words.add_child(_wrapped(told, Palette.FONT_BODY, Palette.TEXT))
	var book := HBoxContainer.new()
	book.alignment = BoxContainer.ALIGNMENT_CENTER
	book.add_theme_constant_override("separation", 14)
	rows.add_child(book)
	book.add_child(GlyphIcon.make(&"scroll", Palette.ACCENT, 48))
	var about := VBoxContainer.new()
	about.add_theme_constant_override("separation", 0)
	book.add_child(about)
	about.add_child(Palette.label("世界の書", Palette.FONT_TITLE, Palette.ACCENT))
	about.add_child(Palette.label("章と列伝と系譜を綴じた、この世界の一冊", Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	return rows


static func _houses(most: int) -> Array[Organization]:
	var out: Array[Organization] = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.is_active() and house.is_noble():
			out.append(house)
	out.sort_custom(func(a: Organization, b: Organization) -> bool:
		return a.power_score > b.power_score if a.power_score != b.power_score else String(a.org_id) < String(b.org_id))
	return out.slice(0, most)


## Two neighbouring towns of this world, the road between them and what goes along
## it; or one town with a drought laid on it, and the head of its record with the sun
## on it that a reader has to find.
class GuideMap extends Control:
	const MAP_SIZE := Vector2(1000, 1450)
	const FRAMES := 12.0

	var _struck := false
	var _material: ShaderMaterial
	var _towns: Array[SettlementState] = []
	var _clock := 0.0

	static func make(struck: bool) -> GuideMap:
		var out := GuideMap.new()
		out._struck = struck
		return out

	func _ready() -> void:
		for road in Trade.roads():
			_towns.assign([GameState.world.get_settlement(road["a"]), GameState.world.get_settlement(road["b"])])
			if absf(_towns[0].position.x - _towns[1].position.x) > 0.2:
				break
		_towns.sort_custom(func(a: SettlementState, b: SettlementState) -> bool: return a.position.x < b.position.x)
		_material = MapMaterial.create()
		MapMaterial.feed_world(_material, MAP_SIZE)
		if _struck and not _towns.is_empty():
			var ids: Array = GameState.world.settlements.keys()
			ids.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
			var laid := MapMaterial.no_calamity()
			var at := ids.find(_towns[0].id)
			if at >= 0 and at < 16:
				laid[0][at] = 1
				laid[1][at] = 1.0
			_material.set_shader_parameter("site_fx_kind", laid[0])
			_material.set_shader_parameter("site_fx_strength", laid[1])
		var land := ColorRect.new()
		land.material = _material
		land.show_behind_parent = true
		land.mouse_filter = Control.MOUSE_FILTER_IGNORE
		land.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(land)
		if _struck and not _towns.is_empty():
			_build_head()

	func _build_head() -> void:
		var head := PanelContainer.new()
		var box := StyleBoxFlat.new()
		box.bg_color = Palette.PANEL
		box.border_color = Palette.LINE
		box.border_width_top = 1
		box.corner_radius_top_left = 16
		box.corner_radius_top_right = 16
		box.set_content_margin_all(8)
		box.content_margin_left = 16
		head.add_theme_stylebox_override("panel", box)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		head.add_child(row)
		var arms := CrestIcon.make(_towns[0].ruling_house_id, 46)
		arms.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(arms)
		var called := Palette.label(_towns[0].display_name, Palette.FONT_HEAD, Palette.ACCENT)
		called.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(called)
		for mark: StringName in [&"sun", &"up", &"close"]:
			var button := HeadButton.make(mark, "")
			if mark == &"sun":
				button.tint = Palette.ACCENT
				button.edge = Palette.ACCENT
			else:
				button.tint = Palette.TEXT_MUTED
			row.add_child(button)
		add_child(head)
		head.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		head.grow_vertical = Control.GROW_DIRECTION_BEGIN
		Guide._only_a_picture(head)

	func _process(delta: float) -> void:
		var before := int(_clock * FRAMES)
		_clock += delta
		if int(_clock * FRAMES) != before:
			queue_redraw()

	func _draw() -> void:
		if _towns.size() < 2 or _towns[0] == null or _towns[1] == null:
			return
		var a := _towns[0].position * MAP_SIZE
		var b := _towns[1].position * MAP_SIZE
		var zoom := clampf(minf(size.x * 0.56 / maxf(1.0, absf(b.x - a.x)), size.y * 0.42 / maxf(1.0, absf(b.y - a.y))), 0.6, 1.3)
		var offset := size * Vector2(0.5, 0.44) - (a + b) * 0.5 * zoom
		if _struck:
			zoom = 1.0
			offset = size * Vector2(0.5, 0.29) - a
		_material.set_shader_parameter("canvas_size", size)
		_material.set_shader_parameter("view_zoom", zoom)
		_material.set_shader_parameter("view_offset", offset)
		var from := a * zoom + offset
		var to := b * zoom + offset
		draw_dashed_line(from, to, Color(Palette.INK, 0.8), 4.0, 12.0)
		if not _struck:
			var way := from.distance_to(to)
			var loads: Array = MapCaravans.COLOURS.values()
			for i in 3:
				var t := fposmod(_clock * 26.0 / way + i / 3.0, 1.0)
				# In at one gate and out at the other, as on the map.
				var alpha := clampf((minf(t, 1.0 - t) * way - 66.0) / 14.0, 0.0, 1.0)
				MapCaravans.draw_cart(self, from.lerp(to, t), 34.0, to.x < from.x, loads[i], alpha)
		for i in 2:
			_draw_town(_towns[i], [from, to][i])
		if _struck:
			var at := from + Vector2(-62, 0)
			draw_circle(at, 24.0, Color(0.05, 0.04, 0.03, 0.9), true, -1.0, true)
			draw_arc(at, 22.0, -PI * 0.5, PI, 32, Palette.DANGER.lightened(0.2), 3.0, true)
			Glyph.draw(self, &"drought", at, 32.0, Palette.DANGER.lightened(0.2))

	func _draw_town(s: SettlementState, at: Vector2) -> void:
		var side := 60.0
		draw_circle(at + Vector2(0, 5), side * 0.62, Color(0, 0, 0, 0.45), true, -1.0, true)
		Glyph.draw(self, &"keep", at, side, Palette.TEXT.darkened(0.08))
		var house := GameState.get_organization(s.ruling_house_id)
		if house != null:
			Crest.draw(self, house, at + Vector2(side * 0.62, side * 0.12), side * 0.62)
		var font := get_theme_default_font()
		var wide := font.get_string_size(s.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_TITLE).x
		var tab := Rect2(at + Vector2(-wide * 0.5 - 9, side * 0.54), Vector2(wide + 18, Palette.FONT_TITLE + 10))
		draw_rect(tab, Color(0.05, 0.04, 0.03, 0.8))
		draw_string(font, tab.position + Vector2(9, Palette.FONT_TITLE + 2), s.display_name,
			HORIZONTAL_ALIGNMENT_LEFT, -1, Palette.FONT_TITLE, Palette.TEXT)
