class_name NewWorldSheet
extends VBoxContainer

## Where a world is chosen before there is one: its seed, how wide it is and what
## its first people find there. After it begins, none of this can be changed —
## from then on the god has the dials and the calamities and nothing else.
##
## The choices are also written as a world code, which can be copied out, or
## typed into the seed field to begin the same world as somebody else.
##
## It never makes a world itself. If the shelf is full it asks which world is to
## be given up, and says so on the button.

## {seed, size, start, name, replace_slot} — replace_slot is the world on the
## shelf to give up for this one, or SaveManager.NO_SLOT.
signal chosen(options: Dictionary)

const SIZE_NOTES := {
	"small": "6つの地方。家々の顔が見え、歴史は静かに進む。",
	"medium": "8つの地方。ふつうの広さ。",
	"large": "12の地方。家も争いも多い。地図は混み合う。",
}
const START_NOTES := {
	"calm": "蔵は満ち、魔物は少ない。穏やかに始まる。",
	"normal": "ひと冬を越せるほどの蓄えと、ほどほどの魔物。",
	"harsh": "蔵は空で、魔物が群れ、民は怒っている。",
}

var sheet: Sheet
var _seed := 0
var _size := "medium"
var _start := "normal"
var _replace := SaveManager.NO_SLOT
var _full := false

var _name_field: LineEdit
var _seed_field: LineEdit
var _seed_note: Label
var _size_pills := {}
var _start_pills := {}
var _size_note: Label
var _start_note: Label
var _code: Label
var _copy: Button
var _go: Button
var _give_up: VBoxContainer
var _worlds: Array[Dictionary] = []
var _error := ""


static func open(host: Control, margins: Vector4 = Vector4.ZERO) -> NewWorldSheet:
	var maker := NewWorldSheet.new()
	maker.sheet = Sheet.open(host, "新しい世界",
		"選べるのは始まりだけ。興したあとは、世界は人の手で進む。", margins)
	maker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	maker.add_theme_constant_override("separation", 10)
	maker._build()
	# With the shelf full the sheet is long enough to scroll; the bar gets a
	# little room beside it.
	var room := MarginContainer.new()
	room.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room.add_theme_constant_override("margin_right", 12 if maker._full else 0)
	room.add_child(maker)
	maker.sheet.body.add_child(room)
	return maker


func _build() -> void:
	_worlds = SaveManager.shelf()
	_full = SaveManager.free_slot() == SaveManager.NO_SLOT

	# The fields that raise a keyboard come first, so it does not cover them.
	add_child(_heading("世界の種"))
	var seed_row := HBoxContainer.new()
	seed_row.add_theme_constant_override("separation", 10)
	_seed_field = WorldShelf.make_field("数字、言葉、または符号")
	_seed_field.max_length = 48
	_seed_field.text_changed.connect(_on_typed)
	seed_row.add_child(_seed_field)
	var again := WorldShelf.make_button("もう一度振る", false)
	again.size_flags_horizontal = Control.SIZE_SHRINK_END
	again.custom_minimum_size = Vector2(176, 64)
	again.pressed.connect(roll)
	seed_row.add_child(again)
	add_child(seed_row)
	_seed_note = WorldShelf._words("", 16, Palette.TEXT_MUTED)
	add_child(_seed_note)

	add_child(_heading("世界の名"))
	_name_field = WorldShelf.make_field("空けておけば、最初の町の名で呼ばれる")
	_name_field.max_length = SimConfig.MAX_NAME_LENGTH
	add_child(_name_field)

	add_child(_heading("広さ"))
	add_child(_pills(WorldCode.SIZE_LABELS, _size_pills, func(key: String): _choose(key, _start)))
	_size_note = WorldShelf._words("", 16, Palette.TEXT_MUTED)
	add_child(_size_note)

	add_child(_heading("始まり"))
	add_child(_pills(WorldCode.START_LABELS, _start_pills, func(key: String): _choose(_size, key)))
	_start_note = WorldShelf._words("", 16, Palette.TEXT_MUTED)
	add_child(_start_note)

	add_child(_heading("世界の符号"))
	var code_row := HBoxContainer.new()
	code_row.add_theme_constant_override("separation", 10)
	_code = Label.new()
	_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_code.add_theme_font_size_override("font_size", 24)
	_code.add_theme_color_override("font_color", Palette.TEXT)
	code_row.add_child(_code)
	_copy = WorldShelf.make_button("写す", false)
	_copy.size_flags_horizontal = Control.SIZE_SHRINK_END
	_copy.custom_minimum_size = Vector2(120, 64)
	_copy.pressed.connect(func():
		DisplayServer.clipboard_set(_code.text)
		_copy.text = "写した")
	code_row.add_child(_copy)
	add_child(code_row)
	add_child(WorldShelf._words(
		"同じ版のゲームなら、同じ始まりの世界になる。その後の歴史までは写せない。", 16, Palette.TEXT_MUTED))

	if _full:
		add_child(_heading("手放す世界"))
		add_child(WorldShelf._words("棚は%dつの世界でいっぱい。ひとつを手放せば、新しい世界を置ける。"
			% SaveManager.SHELF_SLOTS, 18, Palette.TEXT))
		_give_up = VBoxContainer.new()
		_give_up.add_theme_constant_override("separation", 10)
		add_child(_give_up)

	_go = WorldShelf.make_button("この世界を興す", true)
	_go.custom_minimum_size = Vector2(0, 72)
	_go.pressed.connect(_on_go)
	add_child(_go)
	roll()


func options() -> Dictionary:
	return {"seed": _seed, "size": _size, "start": _start,
		"name": _name_field.text.strip_edges(), "replace_slot": _replace}


## A new seed out of nowhere. Not the world's own dice: there is no world yet.
func roll() -> void:
	_seed = randi()
	_error = ""
	_seed_field.text = str(_seed)
	_sync()


func _on_typed(text: String) -> void:
	var read := WorldCode.parse(text)
	_error = String(read.get("error", ""))
	if read.has("seed"):
		_seed = int(read["seed"])
	if read.has("size"):
		_size = read["size"]
		_start = read["start"]
	_sync()


func _choose(size_key: String, start_key: String) -> void:
	_size = size_key
	_start = start_key
	# A code still in the field would be saying something else now.
	if WorldCode.parse(_seed_field.text).has("size") or not _error.is_empty():
		_error = ""
		_seed_field.text = str(_seed)
	_sync()


func _sync() -> void:
	for key: String in _size_pills:
		Palette.style_chip(_size_pills[key], key == _size)
	for key: String in _start_pills:
		Palette.style_chip(_start_pills[key], key == _start)
	_size_note.text = SIZE_NOTES[_size]
	_start_note.text = START_NOTES[_start]
	# While what was typed cannot be read there is no world to give a code to.
	_code.text = WorldCode.encode(_seed, _size, _start) if _error.is_empty() else "——"
	_copy.text = "写す"
	_copy.disabled = not _error.is_empty()
	var typed := WorldCode.plain(_seed_field.text)
	if not _error.is_empty():
		_seed_note.text = "%s。" % _error
	elif typed.is_empty():
		_seed_note.text = "空のままなら、いまの種（%d）で興す。" % _seed
	elif WorldCode.parse(typed).has("size"):
		_seed_note.text = "符号のとおりに、種と広さと始まりをそろえた。"
	elif typed != str(_seed):
		_seed_note.text = "この言葉から決まる種は %d。" % _seed
	else:
		_seed_note.text = "同じ種からは、同じ土地と同じ家々が生まれる。"
	_seed_note.add_theme_color_override("font_color",
		Palette.TEXT_MUTED if _error.is_empty() else Palette.DANGER.lightened(0.25))
	if _full:
		_sync_give_up()
	_go.disabled = not _error.is_empty() or (_full and _replace == SaveManager.NO_SLOT)


func _sync_give_up() -> void:
	for child in _give_up.get_children():
		_give_up.remove_child(child)
		child.queue_free()
	var named := ""
	for entry in _worlds:
		var slot: int = entry["slot"]
		var picked := slot == _replace
		if picked:
			named = entry["title"]
		var button := WorldShelf.make_button("%s　%d年%s" % [entry["title"], entry["year"],
			"　（いまの世界）" if entry["current"] else ""], picked, Palette.DANGER if picked else Palette.ACCENT)
		button.clip_text = true
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.pressed.connect(func():
			_replace = slot if _replace != slot else SaveManager.NO_SLOT
			_sync())
		_give_up.add_child(button)
	_go.text = "手放す世界を選ぶ" if named.is_empty() else "「%s」を手放して興す" % named
	_go.clip_text = true


func _on_go() -> void:
	if _go.disabled:
		return
	# One world for one tap.
	_go.disabled = true
	chosen.emit(options())


func _heading(text: String) -> Label:
	return WorldShelf._words(text, 20, Palette.ACCENT)


func _pills(labels: Dictionary, into: Dictionary, on_pick: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	for key: String in labels:
		var pill := Button.new()
		pill.text = labels[key]
		pill.toggle_mode = true
		pill.focus_mode = Control.FOCUS_NONE
		pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pill.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
		pill.add_theme_font_size_override("font_size", 20)
		pill.pressed.connect(on_pick.bind(key))
		row.add_child(pill)
		into[key] = pill
	return row
