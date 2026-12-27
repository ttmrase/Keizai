extends Control

## 事件 — the ruptures, and the pressures building toward the next one.
##
## Everything else in this world moves by degrees, and the screens that read it
## are built for degrees. This one is for the other kind of event: the handful of
## things that need several unlikely conditions at once and rearrange the board
## when they get them.
##
## The top of it, いま, is the part worth having. A history of what already
## happened is the chronicle's job; what this screen adds is what is currently
## building — a war, a quarrel, how close each rupture stands and what is still
## holding it back — so the player can watch a country arrive at its crisis
## instead of only reading about it afterwards. That is the whole game in
## miniature: you turn four dials, and this is where you find out what they were
## doing. Under it, これまで: what came of all that, latest first.

## Asks the shell to follow a name, a portent or a page (ObservationShell.reveal).
signal reveal_requested(target: Variant)

@onready var _rows: VBoxContainer = $Scroll/Rows


## How many of each are listed when nothing in particular is being looked for.
const SAGAS := 5
## How many are looked through for them.
const SAGAS_READ := 24
const PAST_AT_ONCE := 12
const PORTENTS := 8
## A row that was scrolled to is held to have been left once it is this far off.
const LEFT_BEHIND := 260

## What this was last opened on (see ObservationShell.reveal), and where the page
## stood then: scrolled well away from it, it is no longer what is being shown.
var _focus := {}
var _focus_at := 0
## "war:…", "event:…", "name:…", "org:…" -> the card or row that shows it.
var _marks: Dictionary[String, Control] = {}
## The two houses whose saga lies open over the page.
var _saga: Array[StringName] = []
## Cards of things that are over, by what they say: they never change, so they are
## put back on the page rather than made again.
var _kept: Dictionary[String, Control] = {}
var _past_shown := PAST_AT_ONCE
## A page asked for and not made yet.
var _due := false


func _ready() -> void:
	EventBus.event_recorded.connect(_on_event)
	EventBus.power_recalculated.connect(_on_recalculated)
	EventBus.game_loaded.connect(_on_another_world)
	EventBus.world_reset.connect(_on_another_world)


## The page is written whenever it is shown, the first time included.
func on_shown() -> void:
	_rebuild()


func _on_recalculated(_tick: int) -> void:
	_rebuild_soon()


## A war, a move at court, a rupture: this page is about nothing else, and is not
## to be found out of date by whoever is looking at it.
func _on_event(e: HistoryEvent) -> void:
	if e.event_type in [HistoryEvent.EventType.INTRIGUE, HistoryEvent.EventType.INCIDENT,
			HistoryEvent.EventType.CONFLICT_DECLARED, HistoryEvent.EventType.CONFLICT_RESOLVED]:
		_rebuild_soon()


## Once for everything that happens in a season, and not while a finger is down:
## a card made anew under it never hears it lift.
func _rebuild_soon() -> void:
	if _due or not is_visible_in_tree() or SimClock.seeking:
		return
	_due = true
	_when_free.call_deferred()


func _when_free() -> void:
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and is_inside_tree():
		get_tree().create_timer(0.3).timeout.connect(_when_free)
		return
	_due = false
	if is_visible_in_tree():
		_rebuild()


func _on_another_world() -> void:
	_focus = {}
	_past_shown = PAST_AT_ONCE
	_rebuild()


# ---------------------------------------------------- being sent here, and back

## Opens on a war, an event or a house: scrolled to and lit up. Coming back, on
## whatever was here before, a saga that lay open included.
func focus_on(focus: Dictionary) -> void:
	_focus = {}
	for key: String in ["war", "event", "org", "person", "rupture"]:
		if focus.has(key):
			_focus[key] = StringName(focus[key])
	_rebuild()
	# Wrapped text has its height only once it has been laid out.
	for i in 2:
		await get_tree().process_frame
	if not is_inside_tree():
		return
	var scroll: ScrollContainer = $Scroll
	var mark := _sought()
	if focus.has("scroll"):
		scroll.scroll_vertical = int(focus["scroll"])
	elif mark != null:
		scroll.scroll_vertical = int(mark.position.y) - 12
	_focus_at = scroll.scroll_vertical
	if mark != null:
		_light(mark)
	var pair: Array = focus.get("saga", [])
	if pair.size() == 2:
		_open_saga(pair[0], pair[1])


func current_focus() -> Dictionary:
	var at: int = ($Scroll as ScrollContainer).scroll_vertical
	var out := {"scroll": at}
	if absi(at - _focus_at) < LEFT_BEHIND:
		out.merge(_focus)
	if not _saga.is_empty():
		out["saga"] = _saga.duplicate()
	return out


## Nothing here opens but sheets, which the shell closes itself.
func go_back(_keep_record: bool) -> bool:
	return false


func _mark(control: Control, keys: Array[String]) -> Control:
	for key in keys:
		if not key.ends_with(":") and not _marks.has(key):
			_marks[key] = control
	return control


func _sought() -> Control:
	var event := StringName(_focus.get("event", &""))
	var house := StringName(_focus.get("org", &""))
	var person := GameState.get_person(StringName(_focus.get("person", &"")))
	if house == &"" and person != null:
		house = person.house_org_id
	# The split that began a war goes by the war's name; a battle, by its war.
	for key: String in ["event:%s" % event, "war:%s" % _focus.get("war", ""),
			"rupture:%s" % _focus.get("rupture", ""),
			"name:%s" % EventNames.of_id(event), "org:%s" % house]:
		if _marks.has(key):
			return _marks[key]
	return null


## A breath of light on what the reader came for.
func _light(control: Control) -> void:
	var tween := control.create_tween()
	control.modulate = Color(1.7, 1.55, 1.2)
	tween.tween_property(control, "modulate", Color.WHITE, 1.4).set_ease(Tween.EASE_OUT)


func _open_saga(a: StringName, b: StringName) -> void:
	_saga = [a, b]
	# Another may have been opened by the time this one has faded.
	var mine := _saga
	SagaSheet.open(self, a, b).closed.connect(func() -> void: if is_same(mine, _saga): _saga = [])


# ---------------------------------------------------------------------- the page

func _rebuild() -> void:
	_marks = {}
	_read_record()
	var before := _kept
	var over := before.values()
	_kept = {}
	for child in _rows.get_children():
		_rows.remove_child(child)
		if not over.has(child):
			child.queue_free()

	_rows.add_child(_part("いま"))
	var fighting := CivilWar.wars()
	if not fighting.is_empty():
		_rows.add_child(_heading("戦", "割れた国が戦っている。棒は戦況、中央の細い線が開戦時"))
		for war in fighting:
			_rows.add_child(_mark(_war_card(war), ["war:%s" % war.war_id, "event:%s" % war.war_id,
				"name:%s" % EventNames.of_id(war.war_id), "org:%s" % war.side_a, "org:%s" % war.side_b]))
		_rows.add_child(_spacer())

	var quarrels := Intrigue.active()
	if not quarrels.is_empty():
		_rows.add_child(_heading("政争", "宮廷での争い。棒の淡い帯は、運しだいで動くところ"))
		for state in quarrels:
			_rows.add_child(_mark(_quarrel_card(state), ["org:%s" % state["instigator"],
				"org:%s" % state["target"]]))
		_rows.add_child(_spacer())

	# What is brewing, most pressing first: the list the map shows a line of, but
	# for what has a card of its own on this page.
	var brewing := Portents.current(SimClock.current_tick, 100).filter(
		func(item: Dictionary) -> bool: return item["tab"] != "incidents")
	if not brewing.is_empty():
		_rows.add_child(_heading("兆し", "いま起きそうなこと。触れるとそれを見に行ける"))
		for item: Dictionary in brewing.slice(0, PORTENTS):
			_rows.add_child(_portent_row(item))
		_rows.add_child(_spacer())

	_rows.add_child(_heading("四つの破局", "めったに起きず、起きれば世界が塗り替わる。棒は条件の揃い具合で、起きる確率ではない"))
	var pressures := Incidents.pressures()
	pressures.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["ready"] > b["ready"] if a["ready"] != b["ready"] else String(a["kind"]) < String(b["kind"]))
	for entry: Dictionary in pressures:
		_rows.add_child(_mark(_pressure_row(entry), ["rupture:%s" % entry["kind"]]))
	_rows.add_child(_spacer())

	# What lies between two houses, which is what most of the quarrels are about:
	# what still burns here, and what has burnt out among what is over.
	var burning: Array[Dictionary] = []
	var ashes: Array[Dictionary] = []
	for saga in Sagas.top(SAGAS_READ):
		var side := burning if HouseTies.still_burns(saga) else ashes
		if side.size() < SAGAS:
			side.append(saga)
	for saga in _sagas_of_focus():
		var side := burning if HouseTies.still_burns(saga) else ashes
		if not side.any(func(other: Dictionary) -> bool:
				return other["a"] == saga["a"] and other["b"] == saga["b"]):
			side.push_front(saga)
	_add_sagas(burning, "因縁", "家と家の、世代をまたぐ争い。触れると始まりから読める")

	_rows.add_child(_part("これまで"))
	var over_now := _latest(_past, _past_shown)
	for e in over_now:
		var keys: Array[String] = ["event:%s" % e.event_id, "name:%s" % EventNames.of_event(e)]
		if e.payload.has("war_id"):
			keys.append_array(["war:%s" % e.payload["war_id"], "event:%s" % e.payload["war_id"]])
		_rows.add_child(_mark(_keep(before, String(e.event_id), _past_card.bind(e)), keys))
	if over_now.is_empty():
		_rows.add_child(_wrapped("この世界はまだ、語り継がれるほどのことを経験していない。",
			Palette.FONT_BODY, Palette.TEXT_MUTED))
	if _past.size() > _past_shown:
		var more := Button.new()
		more.text = "さらに遡る（あと%d件）" % (_past.size() - _past_shown)
		Palette.style_action(more, false)
		more.pressed.connect(func() -> void:
			_past_shown += PAST_AT_ONCE * 2
			_rebuild())
		_rows.add_child(more)
	_rows.add_child(_spacer())
	_add_sagas(ashes, "終わった因縁", "片方が絶えたか、恨みの消えた争い。触れると始まりから読める")
	for key in before:
		if not _kept.has(key):
			before[key].queue_free()


func _add_sagas(sagas: Array[Dictionary], title: String, note: String) -> void:
	if sagas.is_empty():
		return
	_rows.add_child(_heading(title, note))
	for saga in sagas:
		_rows.add_child(_mark(_saga_row(saga), ["org:%s" % saga["a"], "org:%s" % saga["b"]]))
	_rows.add_child(_spacer())


## The card that says this, from the page as it was, or made now.
func _keep(before: Dictionary[String, Control], key: String, make: Callable) -> Control:
	_kept[key] = before[key] if before.has(key) else make.call()
	return _kept[key]


# What is over, oldest first, picked out of the permanent record as it grows.
var _world: WorldState = null
var _seen := 0
var _last: StringName = &""
var _past: Array[HistoryEvent] = []


func _read_record() -> void:
	var record := HistoryLog.backbone
	if _world != GameState.world or record.size() < _seen \
			or (_seen > 0 and record[_seen - 1].event_id != _last):
		_world = GameState.world
		_seen = 0
		_past = []
		for key in _kept:
			_rows.remove_child(_kept[key])
			_kept[key].queue_free()
		_kept = {}
	for i in range(_seen, record.size()):
		var e := record[i]
		match e.event_type:
			HistoryEvent.EventType.INTRIGUE:
				if String(e.payload.get("action", "")) == "resolve" \
						and String(e.payload.get("outcome", "")) != "faded":
					_past.append(e)
			HistoryEvent.EventType.INCIDENT:
				_past.append(e)
			HistoryEvent.EventType.CONFLICT_RESOLVED:
				if e.payload.has("war_id"):
					_past.append(e)
	_seen = record.size()
	_last = record[_seen - 1].event_id if _seen > 0 else &""


## The latest few of these, newest first — and the one the reader was sent to,
## however long ago it was.
func _latest(all: Array[HistoryEvent], count: int) -> Array[HistoryEvent]:
	var out: Array[HistoryEvent] = []
	var event := StringName(_focus.get("event", &""))
	var war := StringName(_focus.get("war", &""))
	# The split that began a war is not on the page itself; the war is, by its name.
	var named := EventNames.of_id(event) if event != &"" else ""
	for i in range(all.size() - 1, -1, -1):
		var e := all[i]
		if all.size() - i <= count or e.event_id == event \
				or (named != "" and EventNames.of_event(e) == named) \
				or (war != &"" and StringName(e.payload.get("war_id", "")) == war):
			out.append(e)
	return out


func _sagas_of_focus() -> Array[Dictionary]:
	var house := GameState.get_organization(StringName(_focus.get("org", &"")))
	if house == null or house.kind != Organization.OrgKind.HOUSE:
		return []
	return Sagas.of_house(house.org_id, 1)


## A war under way: who against whom, the tug of the line, which side has more of
## what, how long it has gone on, and the latest battles.
func _war_card(war: WarState) -> Control:
	var a := GameState.get_organization(war.side_a)
	var b := GameState.get_organization(war.side_b)
	var colour_a := Heraldry.of_org(a) if a != null else Palette.POLITY
	var colour_b := Heraldry.of_org(b) if b != null else Palette.DANGER
	var card := _card(Palette.DANGER, true)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	card.add_child(rows)

	var kind := "%s年目の%s　%s" % [war.years(SimClock.current_tick) + 1,
		("戦" if Timeline.is_first_war(HistoryLog.find_event(war.war_id)) else "再戦")
			if war.cause == "renewal" else "内戦", Portents.fortune_of(war)]
	var name := EventNames.of_id(war.war_id)
	if name != "":
		rows.add_child(_wrapped(name, Palette.FONT_HEAD, Palette.DANGER.lightened(0.3)))
	rows.add_child(_wrapped(kind, Palette.FONT_BODY if name != "" else Palette.FONT_TITLE,
		Palette.TEXT if name != "" else Palette.DANGER.lightened(0.3)))
	rows.add_child(_facing(_side(a, colour_a, true), &"swords", _side(b, colour_b, false)))
	rows.add_child(WarBar.new().setup(colour_a, colour_b, war.front))

	if a != null and b != null:
		var sa := CivilWar.strength(a, war)
		var sb := CivilWar.strength(b, war)
		for entry: Array in [["土地と民", "land"], ["諸家", "houses"], ["ギルド・派閥", "bodies"]]:
			var x := maxf(0.0, float(sa[entry[1]]))
			var y := maxf(0.0, float(sb[entry[1]]))
			var share := x / (x + y) if x + y > 0.0 else 0.5
			rows.add_child(_versus("%d割" % roundi(share * 10.0), entry[0], "%d割" % (10 - roundi(share * 10.0)),
				share, colour_a, colour_b))
		var worn_a := minf(war.exhaustion_a, 1.0)
		var worn_b := minf(war.exhaustion_b, 1.0)
		rows.add_child(_versus("%d%%" % int(worn_a * 100.0), "疲弊", "%d%%" % int(worn_b * 100.0)))
		rows.add_child(_versus("%d地方" % a.governs_settlement_ids.size(), "領地",
			"%d地方" % b.governs_settlement_ids.size()))
		var drag: Array[String] = []
		for entry: Array in [["飢え", "food"], ["揺らぐ威信", "standing"], ["民の不満", "calm"], ["魔物", "monsters"]]:
			var x: float = sa[entry[1]]
			var y: float = sb[entry[1]]
			if absf(x - y) >= 0.05:
				drag.append("%sが%sの足を引く。" % [entry[0], a.short_name() if x < y else b.short_name()])
		if not drag.is_empty():
			rows.add_child(_wrapped("".join(drag), Palette.FONT_BODY, Palette.TEXT))

	var recent: Array[String] = []
	for i in range(war.battles.size() - 1, maxi(-1, war.battles.size() - 4), -1):
		var fought: Dictionary = war.battles[i]
		var victor := a if String(fought["winner"]) == "a" else b
		recent.append("%s　%s（%s%s）" % [ChronicleText.year(int(fought["tick"])),
			EventNames.of_battle(war.war_id, fought),
			victor.short_name() if victor != null else "?",
			"が奪取" if bool(fought.get("taken", false)) else "の勝ち"])
	var told := "最近の戦い\n" + "\n".join(recent) if not recent.is_empty() else "まだ戦いは起きていない"
	if not war.defectors.is_empty():
		var names: Array[String] = []
		for id in war.defectors:
			var house := GameState.get_organization(id)
			if house != null:
				names.append(house.formal_name())
		told += "\n寝返り　" + "、".join(names)
	rows.add_child(_wrapped(told, Palette.FONT_CAPTION, _muted()))

	var ways := HBoxContainer.new()
	ways.add_theme_constant_override("separation", 8)
	var house_a := CivilWar.ruling_house_of(a)
	var house_b := CivilWar.ruling_house_of(b)
	if house_a != null and house_b != null and house_a != house_b:
		_way(ways, "両家の因縁", _open_saga.bind(house_a.org_id, house_b.org_id))
	if not war.battles.is_empty():
		# The town goes along: it is what the map will say it shows, and so what one
		# press of back has to recognise.
		_way(ways, "戦場を見る", reveal_requested.emit.bind({"tab": "map", "war": war.war_id,
			"settlement": StringName(war.battles.back()["settlement_id"])}))
	_way(ways, "開戦の記事", reveal_requested.emit.bind({"tab": "chronicle", "event": war.war_id}))
	rows.add_child(ways)
	return card


static func _muted() -> Color:
	return Palette.TEXT_MUTED.lightened(0.18)


func _way(row: HBoxContainer, text: String, go: Callable) -> void:
	var button := Button.new()
	button.text = text
	Palette.style_action(button, false)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(go)
	row.add_child(button)


func _facing(left: Control, mark: StringName, right: Control) -> Control:
	var sides := HBoxContainer.new()
	sides.add_theme_constant_override("separation", 6)
	sides.add_child(left)
	var versus := GlyphIcon.make(mark, Palette.TEXT_MUTED, 26)
	versus.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sides.add_child(versus)
	sides.add_child(right)
	return sides


## One measure of the two sides, the figures at either end and, where there is a
## share to show, a thin bar of it.
func _versus(left: String, what: String, right: String, share := -1.0, colour_a := Palette.TEXT,
		colour_b := Palette.TEXT) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	var words := HBoxContainer.new()
	for entry: Array in [[left, HORIZONTAL_ALIGNMENT_LEFT, Palette.TEXT], [what, HORIZONTAL_ALIGNMENT_CENTER, _muted()],
			[right, HORIZONTAL_ALIGNMENT_RIGHT, Palette.TEXT]]:
		var label := Palette.label(entry[0], Palette.FONT_CAPTION, entry[2])
		label.horizontal_alignment = entry[1]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.size_flags_stretch_ratio = 1.4 if entry[1] == HORIZONTAL_ALIGNMENT_CENTER else 1.0
		words.add_child(label)
	box.add_child(words)
	if share >= 0.0:
		var bar := Control.new()
		bar.custom_minimum_size.y = 7
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.draw.connect(func() -> void:
			var at := bar.size.x * share
			bar.draw_rect(Rect2(0, 0, at, 7), Color(colour_a, 0.8))
			bar.draw_rect(Rect2(at + 2.0, 0, maxf(0.0, bar.size.x - at - 2.0), 7), Color(colour_b, 0.8)))
		box.add_child(bar)
	return box


## A country at war: its head, and behind the name the country itself.
func _side(polity: Organization, colour: Color, on_the_left: bool) -> Control:
	var house := CivilWar.ruling_house_of(polity)
	var creed := Doctrines.creed_of(polity)
	return _party(polity.leader_person_id if polity != null else &"", polity.formal_name() if polity != null else "?",
		"%s%s" % ["%s方" % house.formal_name() if house != null else "長は空位",
			"\n%s" % creed.name if creed != null else ""], colour, on_the_left,
		{"tab": "power", "org": polity.org_id} if polity != null else {})


## Somebody and what they stand for, facing the other side: the face leads to the
## person, the words to what they stand for.
func _party(person_id: StringName, title: String, under: String, colour: Color, on_the_left: bool,
		leads_to: Dictionary) -> Control:
	var box := HBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.custom_minimum_size.y = Palette.TOUCH_MIN
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 0)
	for line: Label in [_wrapped(title, Palette.FONT_BODY, colour.lightened(0.3)),
			_wrapped(under, Palette.FONT_CAPTION, _muted())]:
		line.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if on_the_left else HORIZONTAL_ALIGNMENT_RIGHT
		words.add_child(line)
	if not leads_to.is_empty():
		_leads(words, func() -> void: reveal_requested.emit(leads_to))
	box.add_child(words)
	if GameState.get_person(person_id) != null:
		var face := PortraitIcon.make(person_id, Palette.TOUCH_MIN)
		face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_leads(face, func() -> void: reveal_requested.emit(person_id))
		box.add_child(face)
		if on_the_left:
			box.move_child(face, 0)
	return box


## Something that is over, as one card of the same kind whatever it was.
func _past_card(e: HistoryEvent) -> Control:
	if e.event_type == HistoryEvent.EventType.INTRIGUE:
		return _quarrel_row(e)
	var card: PanelContainer
	if e.event_type == HistoryEvent.EventType.INCIDENT:
		card = _card(Palette.DANGER, false)
		card.add_child(_told(e, &"flame", Palette.DANGER,
			Incidents.label_of(StringName(e.payload.get("incident_kind", ""))), e.description))
	else:
		var lines: Array = e.payload.get("aftermath", [])
		card = _card(Palette.ACCENT_SOFT, false)
		card.add_child(_told(e, &"swords", Palette.ACCENT, "%s（%d年・%d戦）" % [
			CivilWar.outcome_label(String(e.payload.get("outcome", ""))), int(e.payload.get("years", 0)),
			int(e.payload.get("battles", 0))],
			e.description + ("\n" + "、".join(lines) if not lines.is_empty() else "")))
	(card.get_child(0) as Control).add_child(_arrow())
	return _leads(card, func() -> void: reveal_requested.emit({"tab": "chronicle", "event": e.event_id}))


static func _arrow() -> Control:
	var go := GlyphIcon.make(&"onward", Palette.TEXT_MUTED, 16)
	go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return go


## Something that happened: when and what kind of thing, what it is called if it
## is called anything, and how the chronicle tells it.
func _told(e: HistoryEvent, glyph: StringName, colour: Color, kind: String, text: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var icon := GlyphIcon.make(glyph, colour, 28)
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(icon)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 2)
	var name := EventNames.of_event(e)
	var when := "%s　%s" % [ChronicleText.year(e.tick), kind]
	if name != "":
		box.add_child(_wrapped(name, Palette.FONT_TITLE, Palette.ACCENT))
	box.add_child(_wrapped(when, Palette.FONT_CAPTION if name != "" else Palette.FONT_BODY,
		Palette.TEXT_MUTED if name != "" else Palette.ACCENT))
	box.add_child(_wrapped(text, Palette.FONT_BODY, Palette.TEXT))
	row.add_child(box)
	return row


## A quarrel under way: over what and why, who against whom, how far along it is,
## and which way it leans — with what is behind that under each side.
func _quarrel_card(state: Dictionary) -> Control:
	var a := GameState.get_organization(StringName(state["instigator"]))
	var b := GameState.get_organization(StringName(state["target"]))
	var polity := GameState.get_organization(StringName(state["polity"]))
	var card := _card(Palette.HOUSE, true)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	card.add_child(rows)
	rows.add_child(_wrapped("%sをめぐって" % Intrigue.prize_label(state), Palette.FONT_TITLE,
		Palette.HOUSE.lightened(0.25)))
	rows.add_child(_wrapped("%s%s" % [Intrigue.motive_phrase(state),
		"・%sの宮廷で" % polity.short_name() if polity != null else ""], Palette.FONT_CAPTION, _muted()))
	rows.add_child(_facing(_litigant(a, StringName(state["instigator_person"]), "仕掛けた側", true), &"dagger",
		_litigant(b, StringName(state["target_person"]), "守る側", false)))

	var working := int(state["stage"]) >= 2
	var left := float(int(state["resolve_tick"]) - SimClock.current_tick) / SimConfig.TICKS_PER_YEAR
	rows.add_child(StageTrack.make(["仕掛け", "工作",
		"決着は近い" if working and left <= 0.5 else "決着"] as Array[String], 1 if working else 0, Palette.HOUSE))

	var factors := Intrigue.outlook(state)
	var lead := 0.0
	for key: String in factors:
		lead += float(factors[key])
	var bar := WarBar.new().setup(Heraldry.of_org(a) if a != null else Palette.HOUSE,
		Heraldry.of_org(b) if b != null else Palette.DANGER, lead)
	bar.mark = &"dagger"
	bar.luck = Intrigue.LUCK
	rows.add_child(bar)
	rows.add_child(_wrapped(_outlook_words(lead), Palette.FONT_BODY, Palette.TEXT))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	columns.add_child(_reasons(factors, 1.0, true))
	columns.add_child(_reasons(factors, -1.0, false))
	rows.add_child(columns)
	if a != null and b != null:
		var ways := HBoxContainer.new()
		_way(ways, "両家の因縁を始まりから読む", _open_saga.bind(a.org_id, b.org_id))
		rows.add_child(ways)
	return card


## Which way it leans, and whether luck could still turn it.
static func _outlook_words(lead: float) -> String:
	if lead >= Intrigue.WIN_MARGIN:
		return "仕掛けた側が優勢。%s" % ("運がどう転んでも揺るがない" if lead - Intrigue.LUCK >= Intrigue.WIN_MARGIN
			else "まだ運しだいで変わる")
	if lead <= Intrigue.BACKFIRE_MARGIN:
		return "守る側が優勢。%s" % ("露見は避けられそうにない" if lead + Intrigue.LUCK <= Intrigue.BACKFIRE_MARGIN
			else "このままなら露見して返り討ち、だがまだ運しだい")
	return "五分。どちらに転ぶかは運しだい"


func _litigant(house: Organization, person_id: StringName, part: String, on_the_left: bool) -> Control:
	var person := GameState.get_person(person_id)
	return _party(person_id, house.formal_name() if house != null else "?",
		"%s%s" % [part, "　%s" % person.given_name if person != null else ""],
		Heraldry.of_org(house) if house != null else Palette.TEXT, on_the_left,
		{"tab": "lineage", "org": house.org_id} if house != null else {})


## The lines of a quarrel's reckoning that speak for one side, the heaviest first.
static func _speaking_for(factors: Dictionary, side: float) -> Array[String]:
	var keys: Array[String] = []
	for key: String in factors:
		if float(factors[key]) * side >= 0.05:
			keys.append(key)
	keys.sort_custom(func(x: String, y: String) -> bool:
		return absf(factors[x]) > absf(factors[y]) if not is_equal_approx(absf(factors[x]), absf(factors[y])) else x < y)
	return keys


## What speaks for one side: a word each, and a bar for how much.
func _reasons(factors: Dictionary, side: float, on_the_left: bool) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 3)
	var align := HORIZONTAL_ALIGNMENT_LEFT if on_the_left else HORIZONTAL_ALIGNMENT_RIGHT
	var keys := _speaking_for(factors, side)
	var head := Palette.label("有利なところ" if not keys.is_empty() else "有利なところなし", Palette.FONT_CAPTION, _muted())
	head.horizontal_alignment = align
	box.add_child(head)
	for key in keys.slice(0, 3):
		var word := Palette.label(Intrigue.FACTOR_LABELS.get(key, key), Palette.FONT_CAPTION, Palette.TEXT)
		word.horizontal_alignment = align
		box.add_child(word)
		var weight := clampf(absf(float(factors[key])), 0.04, 1.0)
		var bar := Control.new()
		bar.custom_minimum_size.y = 5
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.draw.connect(func() -> void:
			var wide := bar.size.x * weight
			bar.draw_rect(Rect2(0.0 if on_the_left else bar.size.x - wide, 0, wide, 5), Palette.HOUSE))
		box.add_child(bar)
	return box


## What settled a quarrel that is over, in words.
static func _what_settled_it(outcome: String, factors: Dictionary) -> String:
	if outcome == "stalemate":
		return "どちらにも決め手がなかった"
	var names: Array[String] = []
	for key in _speaking_for(factors, 1.0 if outcome == "won" else -1.0).slice(0, 2):
		names.append(Intrigue.FACTOR_LABELS.get(key, key))
	return "決め手　%s" % "、".join(names) if not names.is_empty() else ""


## One that is over. The two who fought it look on from the side.
func _quarrel_row(e: HistoryEvent) -> Control:
	var outcome := String(e.payload.get("outcome", ""))
	var card := _card(Palette.HOUSE, false)
	var row := _told(e, &"dagger", Palette.DANGER if outcome != "stalemate" else Palette.TEXT_MUTED,
		"政争・%s" % Intrigue.outcome_label(outcome), e.description)
	var why := _what_settled_it(outcome, e.payload.get("factors", {}))
	if why != "":
		row.get_child(1).add_child(_wrapped(why, Palette.FONT_CAPTION, _muted()))
	var faces := VBoxContainer.new()
	faces.add_theme_constant_override("separation", 6)
	for side: String in ["instigator_person", "target_person"]:
		var person := GameState.get_person(StringName(e.payload.get(side, "")))
		if person != null:
			var face := PortraitIcon.make(person.person_id, 52)
			face.at_age = SagaSheet.age_at(person, e.tick)
			faces.add_child(face)
	row.add_child(faces)
	card.add_child(row)
	return _leads(card, func() -> void:
		_open_saga(StringName(e.payload["instigator"]), StringName(e.payload["target"])))


## One saga: whose, how long and how hot, and the last thing that happened in it.
func _saga_row(saga: Dictionary) -> Control:
	var burning := float(saga["heat"])
	var card := _card(Palette.DANGER if burning >= 0.25 else Palette.LINE.lightened(0.2), false)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var arms := HBoxContainer.new()
	arms.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arms.add_theme_constant_override("separation", 2)
	for id: StringName in [saga["a"], saga["b"]]:
		arms.add_child(CrestIcon.make(id, 40))
	row.add_child(arms)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 2)
	row.add_child(words)
	words.add_child(_wrapped(saga["title"], Palette.FONT_BODY, Palette.TEXT))
	words.add_child(_wrapped(HouseTies.saga_line(saga), Palette.FONT_CAPTION,
		Palette.DANGER.lightened(0.3) if burning >= 0.25 else _muted()))
	row.add_child(_arrow())
	return _leads(card, func() -> void: _open_saga(saga["a"], saga["b"]))


# ------------------------------------------------------------------- the pieces

## A raised panel: its colour along the top for what is happening now, down the
## side for a line in a list.
func _card(colour: Color, under_way: bool) -> PanelContainer:
	var card := PanelContainer.new()
	card.custom_minimum_size.y = Palette.TOUCH_MIN
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.PANEL_RAISED.lerp(colour, 0.05)
	box.border_color = Color(colour, 0.75)
	if under_way:
		box.border_width_top = 3
	else:
		box.border_width_left = 4
	box.set_corner_radius_all(10)
	box.content_margin_left = 14
	box.content_margin_right = 14
	box.content_margin_top = 10
	box.content_margin_bottom = 12
	card.add_theme_stylebox_override("panel", box)
	return card


## Makes a card answer a tap anywhere on it.
func _leads(card: Control, go: Callable) -> Control:
	for node in card.find_children("*", "Control", true, false):
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	card.gui_input.connect(func(event: InputEvent) -> void:
		if Touch.tapped(card, event):
			go.call())
	return card


func _wrapped(text: String, font_size: int, colour: Color) -> Label:
	var label := Palette.label(text, font_size, colour)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


## One of the two halves of the page.
func _part(text: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(Palette.label(text, Palette.FONT_HEAD, Palette.ACCENT))
	var rule := ColorRect.new()
	rule.color = Color(Palette.ACCENT, 0.35)
	rule.custom_minimum_size.y = 2
	rule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(rule)
	return row


func _heading(text: String, note: String) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.add_child(Palette.label(text, Palette.FONT_TITLE, Palette.ACCENT.lightened(0.15)))
	if not note.is_empty():
		box.add_child(_wrapped(note, Palette.FONT_CAPTION, _muted()))
	return box


## One thing that is brewing: what, how pressing, and a way to go and look.
func _portent_row(item: Dictionary) -> Control:
	var colour: Color = item["colour"]
	var card := _card(colour, false)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	var icon := GlyphIcon.make(item["glyph"], colour, 32)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.add_theme_constant_override("separation", 0)
	row.add_child(words)
	words.add_child(_wrapped(item["title"], Palette.FONT_BODY, Palette.TEXT))
	words.add_child(_wrapped(item["sub"], Palette.FONT_CAPTION, _muted()))
	row.add_child(_arrow())
	return _leads(card, func() -> void: reveal_requested.emit(Portents.focus_of(item)))


func _spacer() -> Control:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 14)
	return gap


## Where to go and see what a rupture turns on.
const TURNS_ON := {Incidents.KIND_EXCOMMUNICATION: "power", Incidents.KIND_CAPITAL_SEIZURE: "power",
	Incidents.KIND_ASSASSINATION: "relations", Incidents.KIND_UPRISING: "map"}


## One rupture: how much of what it takes is there, and what it waits on.
func _pressure_row(entry: Dictionary) -> Control:
	var ready: float = float(entry["ready"])
	var barred: bool = entry["barred"] != ""
	var tint: Color = Palette.severity(ready) if not barred else Palette.TEXT_MUTED
	var card := _card(tint, false)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 4)
	row.add_child(box)
	var top := HBoxContainer.new()
	top.add_child(_wrapped(entry["label"], Palette.FONT_BODY, Palette.TEXT))
	top.add_child(Palette.label("条件が揃っている" if ready >= 1.0 else "%d割" % int(ready * 10.0),
		Palette.FONT_BODY, tint.lightened(0.15)))
	box.add_child(top)

	var bar := Control.new()
	bar.custom_minimum_size = Vector2(0, 10)
	bar.draw.connect(func() -> void:
		for part: Array in [[1.0, Color(1, 1, 1, 0.09)], [ready, tint]]:
			var style := StyleBoxFlat.new()
			style.bg_color = part[1]
			style.set_corner_radius_all(5)
			bar.draw_style_box(style, Rect2(0, 0, bar.size.x * float(part[0]), 10)))
	box.add_child(bar)
	var last: int = int(entry["last_tick"])
	box.add_child(_wrapped("%s%s" % [entry["state"], "" if last < 0
		else "（前回 %s）" % ChronicleText.year(last)], Palette.FONT_CAPTION, _muted()))
	var subject: StringName = entry["subject"]
	if subject == &"":
		return card
	row.add_child(_arrow())
	return _leads(card, func() -> void: reveal_requested.emit(
		{"tab": TURNS_ON[entry["kind"]], "settlement" if entry["kind"] == Incidents.KIND_UPRISING else "org": subject}))
