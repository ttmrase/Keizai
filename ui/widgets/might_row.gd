class_name MightRow
extends PanelContainer

## The god's might in one row, wherever it is about to be spent or earned: the
## number, how full the vessel is, and what fills it. Keeps itself up to date.

var _value: Label
var _bar: ProgressBar
var _over: ProgressBar
var _note: Label


static func make(explain: bool) -> MightRow:
	var row := MightRow.new()
	row._build(explain)
	return row


func _build(explain: bool) -> void:
	add_theme_stylebox_override("panel", ProphecyCard.frame(Palette.ACCENT, 0.0, 0.4))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 4)
	add_child(rows)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	rows.add_child(head)
	head.add_child(GlyphIcon.make(&"sparkle", Palette.ACCENT, 26))
	head.add_child(Palette.label("神威", Palette.FONT_BODY, Palette.TEXT))
	# The vessel time fills, and beyond its brim what only prophecies bring.
	var bars := HBoxContainer.new()
	bars.add_theme_constant_override("separation", 3)
	bars.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bars.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bar = ProphecyCard.bar(0.0, Palette.ACCENT, 10)
	bars.add_child(_bar)
	_over = ProphecyCard.bar(0.0, Palette.ACCENT.lightened(0.35), 10)
	bars.add_child(_over)
	head.add_child(bars)
	_value = Palette.label("", Palette.FONT_HEAD, Palette.ACCENT)
	head.add_child(_value)
	if explain:
		_note = Palette.label("", Palette.FONT_CAPTION, Palette.TEXT_MUTED)
		_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		rows.add_child(_note)


func _ready() -> void:
	Oracle.might_changed.connect(func(_v: float): sync())
	EventBus.game_loaded.connect(sync)
	EventBus.world_reset.connect(sync)
	sync()


func sync() -> void:
	var free := Oracle.free_mode()
	_value.text = "∞" if free else "%d" % int(Oracle.might)
	_bar.value = 1.0 if free else Oracle.might / Oracle.MAX_MIGHT
	_over.visible = not free and Oracle.might > Oracle.MAX_MIGHT
	_over.value = (Oracle.might - Oracle.MAX_MIGHT) / (Oracle.OVERFLOW_MIGHT - Oracle.MAX_MIGHT)
	if _note == null:
		return
	if free:
		_note.text = "制約なし——災厄に神威はいらない（設定で戻せる）"
	elif Oracle.might >= Oracle.OVERFLOW_MIGHT:
		_note.text = "溢れる寸前——これ以上は、神託が成就しても積もらない。使いどきだ。"
	elif Oracle.might >= Oracle.MAX_MIGHT:
		_note.text = "満ちている——時が経っても増えない。神託の神威だけは、%dまで上に積もる。" % int(Oracle.OVERFLOW_MIGHT)
	else:
		_note.text = "年に%dずつ、%dまで満ちる。神託が成就すれば大きく増え、災厄を下すと費える。" \
			% [int(Oracle.MIGHT_PER_YEAR), int(Oracle.MAX_MIGHT)]
