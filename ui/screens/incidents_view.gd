extends Control

## 事件 — the ruptures, and the pressures building toward the next one.
##
## Everything else in this world moves by degrees, and the screens that read it
## are built for degrees. This one is for the other kind of event: the handful of
## things that need several unlikely conditions at once and rearrange the board
## when they get them.
##
## The top of it is the part worth having. A history of what already happened is
## the chronicle's job; what this screen adds is what is currently building — how
## close each rupture stands and what is still holding it back — so the player
## can watch a country arrive at its crisis instead of only reading about it
## afterwards. That is the whole game in miniature: you turn four dials, and this
## is where you find out what they were doing.

## Asks the shell to follow a portent to whoever or wherever it is about.
signal reveal_requested(id: StringName)
signal tab_requested(id: String)

@onready var _rows: VBoxContainer = $Scroll/Rows


## How many of each are listed when nothing in particular is being looked for.
const QUARRELS := 4
const SAGAS := 5
const RUPTURES := 24
const WARS := 12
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


func _ready() -> void:
	EventBus.power_recalculated.connect(_on_recalculated)
	EventBus.game_loaded.connect(_on_another_world)
	EventBus.world_reset.connect(_on_another_world)
	_rebuild()


func on_shown() -> void:
	_rebuild()


func _on_recalculated(_tick: int) -> void:
	if is_visible_in_tree():
		_rebuild()


func _on_another_world() -> void:
	_focus = {}
	_rebuild()


# ---------------------------------------------------- being sent here, and back

## Opens on a war, an event or a house: scrolled to and lit up. Coming back, on
## whatever was here before, a saga that lay open included.
func focus_on(focus: Dictionary) -> void:
	_focus = {}
	for key: String in ["war", "event", "org", "person"]:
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
	SagaSheet.open(self, a, b).closed.connect(func() -> void: _saga = [])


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

	# What is happening now, then what may be about to: a war, the quarrels under
	# way, what is brewing. What is over comes after all of it.
	var fighting := CivilWar.wars()
	if not fighting.is_empty():
		_rows.add_child(_heading("戦", "割れた国が戦っている。棒は戦況、中央の線が開戦時"))
		for war in fighting:
			_rows.add_child(_mark(_war_card(war), ["war:%s" % war.war_id, "event:%s" % war.war_id,
				"name:%s" % EventNames.of_id(war.war_id), "org:%s" % war.side_a, "org:%s" % war.side_b]))
		_rows.add_child(_spacer())

	var quarrels := Intrigue.active()
	if not quarrels.is_empty():
		_rows.add_child(_heading("政争", "宮廷での争い。触れると両家の因縁を辿れる"))
		for state in quarrels:
			_rows.add_child(_mark(_quarrel_card(state), ["org:%s" % state["instigator"],
				"org:%s" % state["target"]]))
		_rows.add_child(_spacer())

	# What is brewing, of every kind, most pressing first — the same list the
	# map shows a line of, here in full.
	_rows.add_child(_heading("兆し", "いま起きそうなこと。矢印のあるものは、触れるとそれを見に行ける"))
	for item in Portents.current(SimClock.current_tick):
		_rows.add_child(_portent_row(item))

	_rows.add_child(_spacer())
	_rows.add_child(_heading("四つの破局", "めったに起きず、起きれば世界が塗り替わる。棒は機運"))
	var pressures := Incidents.pressures()
	pressures.sort_custom(func(a, b): return float(a["pressure"]) > float(b["pressure"]))
	for entry in pressures:
		_rows.add_child(_pressure_row(entry))
	_rows.add_child(_spacer())

	# What lies between two houses, which is what most of the quarrels are about.
	var sagas := Sagas.top(SAGAS)
	for saga in _sagas_of_focus():
		if not sagas.any(func(other: Dictionary) -> bool:
				return other["a"] == saga["a"] and other["b"] == saga["b"]):
			sagas.push_front(saga)
	if not sagas.is_empty():
		_rows.add_child(_heading("因縁", "家と家の、世代をまたぐ争い。触れると始まりから読める"))
		for saga in sagas:
			_rows.add_child(_mark(_saga_row(saga), ["org:%s" % saga["a"], "org:%s" % saga["b"]]))
		_rows.add_child(_spacer())

	var settled := _latest(_settled, QUARRELS)
	if not settled.is_empty():
		_rows.add_child(_heading("決着した政争", "数字は仕掛けた側から見た優劣の内訳"))
		for e in settled:
			_rows.add_child(_mark(_keep(before, String(e.event_id), _quarrel_row.bind(e)),
				["event:%s" % e.event_id, "name:%s" % EventNames.of_event(e)]))
		_rows.add_child(_spacer())

	_rows.add_child(_heading("起きたこと", ""))
	var happened := _latest(_ruptures, RUPTURES)
	for e in happened:
		_rows.add_child(_mark(_keep(before, String(e.event_id), _incident_row.bind(e)),
			["event:%s" % e.event_id, "name:%s" % EventNames.of_event(e)]))
	if happened.is_empty():
		_rows.add_child(_wrapped("この世界はまだ、語り継がれるほどのことを経験していない。",
			Palette.FONT_BODY, Palette.TEXT_MUTED))

	# Wars that have ended, and how.
	var past := _latest(_past_wars, WARS)
	if not past.is_empty():
		_rows.add_child(_spacer())
		_rows.add_child(_heading("過ぎた戦", "どう終わり、誰が何を失ったか"))
		for e in past:
			_rows.add_child(_mark(_keep(before, String(e.event_id), _past_war_row.bind(e)),
				["event:%s" % e.event_id, "war:%s" % e.payload["war_id"], "event:%s" % e.payload["war_id"],
				"name:%s" % EventNames.of_event(e)]))
	_rows.add_child(_spacer())
	for key in before:
		if not _kept.has(key):
			before[key].queue_free()


## The card that says this, from the page as it was, or made now.
func _keep(before: Dictionary[String, Control], key: String, make: Callable) -> Control:
	_kept[key] = before[key] if before.has(key) else make.call()
	return _kept[key]


# What is over, oldest first, picked out of the permanent record as it grows.
var _world: WorldState = null
var _seen := 0
var _last: StringName = &""
var _settled: Array[HistoryEvent] = []
var _ruptures: Array[HistoryEvent] = []
var _past_wars: Array[HistoryEvent] = []


func _read_record() -> void:
	var record := HistoryLog.backbone
	if _world != GameState.world or record.size() < _seen \
			or (_seen > 0 and record[_seen - 1].event_id != _last):
		_world = GameState.world
		_seen = 0
		_settled = []
		_ruptures = []
		_past_wars = []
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
					_settled.append(e)
			HistoryEvent.EventType.INCIDENT:
				_ruptures.append(e)
			HistoryEvent.EventType.CONFLICT_RESOLVED:
				if e.payload.has("war_id"):
					_past_wars.append(e)
	_seen = record.size()
	_last = record[_seen - 1].event_id if _seen > 0 else &""


## The latest few of these, newest first — and the one the reader was sent to,
## however long ago it was.
func _latest(all: Array[HistoryEvent], count: int) -> Array[HistoryEvent]:
	var out: Array[HistoryEvent] = []
	var event := StringName(_focus.get("event", &""))
	var war := StringName(_focus.get("war", &""))
	for i in range(all.size() - 1, -1, -1):
		var e := all[i]
		if all.size() - i <= count or e.event_id == event \
				or (war != &"" and StringName(e.payload.get("war_id", "")) == war):
			out.append(e)
	return out


func _sagas_of_focus() -> Array[Dictionary]:
	var house := GameState.get_organization(StringName(_focus.get("org", &"")))
	if house == null or house.kind != Organization.OrgKind.HOUSE:
		return []
	return Sagas.of_house(house.org_id, 1)


## A war under way: who against whom, the tug of the line, what each side is
## made of, how long it has gone on, and the latest battles.
func _war_card(war: WarState) -> Control:
	var a := GameState.get_organization(war.side_a)
	var b := GameState.get_organization(war.side_b)
	var colour_a := Heraldry.of_org(a) if a != null else Palette.POLITY
	var colour_b := Heraldry.of_org(b) if b != null else Palette.DANGER
	var card := _card(Palette.DANGER, true)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	card.add_child(rows)

	var kind := "%s年目の%s" % [war.years(SimClock.current_tick) + 1,
		"再戦" if war.cause == "renewal" else "内戦"]
	var name := EventNames.of_id(war.war_id)
	if name != "":
		rows.add_child(_wrapped(name, Palette.FONT_HEAD, Palette.DANGER.lightened(0.3)))
	rows.add_child(_wrapped(kind, Palette.FONT_CAPTION if name != "" else Palette.FONT_TITLE,
		Palette.TEXT_MUTED if name != "" else Palette.DANGER.lightened(0.3)))

	var sides := HBoxContainer.new()
	sides.add_theme_constant_override("separation", 8)
	sides.add_child(_side_label(a, colour_a, HORIZONTAL_ALIGNMENT_LEFT))
	var versus := GlyphIcon.make(&"swords", Palette.TEXT_MUTED, 28)
	versus.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sides.add_child(versus)
	sides.add_child(_side_label(b, colour_b, HORIZONTAL_ALIGNMENT_RIGHT))
	rows.add_child(sides)

	rows.add_child(WarBar.new().setup(colour_a, colour_b, war.front))

	if a != null and b != null:
		var sa := CivilWar.strength(a, war)
		var sb := CivilWar.strength(b, war)
		rows.add_child(_strength_line(sa, sb, a.short_name(), b.short_name()))
		rows.add_child(_wrapped("疲弊　%d%% ／ %d%%　　地域　%d ／ %d" % [
			int(minf(war.exhaustion_a, 1.0) * 100.0), int(minf(war.exhaustion_b, 1.0) * 100.0),
			a.governs_settlement_ids.size(), b.governs_settlement_ids.size()],
			Palette.FONT_CAPTION, Palette.TEXT_MUTED))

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
	rows.add_child(_wrapped(told, Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	return card


func _side_label(polity: Organization, colour: Color, align: HorizontalAlignment) -> Control:
	var house := CivilWar.ruling_house_of(polity)
	var under := "%s方" % house.formal_name() if house != null else "長は空位"
	var creed := Doctrines.creed_of(polity)
	if creed != null:
		under += "・%s" % creed.name
	return _party(polity.leader_person_id if polity != null else &"",
		polity.formal_name() if polity != null else "?", under, colour, align)


## Somebody and what they stand for, facing the other side.
func _party(person_id: StringName, title: String, under: String, colour: Color,
		align: HorizontalAlignment) -> Control:
	var box := HBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 8)
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.add_theme_constant_override("separation", 0)
	for line: Label in [_wrapped(title, Palette.FONT_BODY, colour.lightened(0.25)),
			_wrapped(under, Palette.FONT_CAPTION, Palette.TEXT_MUTED)]:
		line.horizontal_alignment = align
		words.add_child(line)
	box.add_child(words)
	if GameState.get_person(person_id) != null:
		var face := PortraitIcon.make(person_id, 60)
		face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.add_child(face)
		if align == HORIZONTAL_ALIGNMENT_LEFT:
			box.move_child(face, 0)
	return box


## What each side's strength is made of: land and people, the families behind
## it, the guilds and factions behind it, and what is dragging it down.
func _strength_line(sa: Dictionary, sb: Dictionary, name_a: String, name_b: String) -> Control:
	var parts: Array[String] = []
	for entry in [["土地と民", "land"], ["諸家", "houses"], ["ギルド・派閥", "bodies"]]:
		parts.append("%s %.1f／%.1f" % [entry[0], float(sa[entry[1]]), float(sb[entry[1]])])
	var drag: Array[String] = []
	for entry in [["飢え", "food"], ["威信", "standing"], ["不満", "calm"], ["魔物", "monsters"]]:
		var x: float = sa[entry[1]]
		var y: float = sb[entry[1]]
		if absf(x - y) >= 0.05:
			drag.append("%sが%sの足を引く" % [entry[0], name_a if x < y else name_b])
	return _wrapped("力 %.1f ／ %.1f\n%s%s" % [float(sa["total"]), float(sb["total"]),
		"　".join(parts), "\n" + "、".join(drag) if not drag.is_empty() else ""],
		Palette.FONT_CAPTION, Palette.TEXT)


func _past_war_row(e: HistoryEvent) -> Control:
	var lines: Array = e.payload.get("aftermath", [])
	var card := _card(Palette.ACCENT_SOFT, false)
	card.add_child(_told(e, &"swords", Palette.ACCENT, "%s（%d年・%d戦）" % [
		CivilWar.outcome_label(String(e.payload.get("outcome", ""))), int(e.payload.get("years", 0)),
		int(e.payload.get("battles", 0))],
		e.description + ("\n" + "、".join(lines) if not lines.is_empty() else "")))
	return card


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


## A quarrel under way: who against whom, over what, why, and how it stands.
func _quarrel_card(state: Dictionary) -> Control:
	var a := GameState.get_organization(StringName(state["instigator"]))
	var b := GameState.get_organization(StringName(state["target"]))
	var polity := GameState.get_organization(StringName(state["polity"]))
	var card := _card(Palette.HOUSE, true)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 8)
	card.add_child(rows)
	rows.add_child(_wrapped("%s　%sをめぐって" % ["工作中" if int(state["stage"]) >= 2 else "仕掛け",
		Intrigue.prize_label(state)], Palette.FONT_TITLE, Palette.HOUSE.lightened(0.25)))
	rows.add_child(_wrapped(Intrigue.motive_phrase(state), Palette.FONT_CAPTION, Palette.TEXT_MUTED))

	var sides := HBoxContainer.new()
	sides.add_theme_constant_override("separation", 8)
	sides.add_child(_party_label(a, StringName(state["instigator_person"]), HORIZONTAL_ALIGNMENT_LEFT))
	var versus := GlyphIcon.make(&"dagger", Palette.TEXT_MUTED, 28)
	versus.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sides.add_child(versus)
	sides.add_child(_party_label(b, StringName(state["target_person"]), HORIZONTAL_ALIGNMENT_RIGHT))
	rows.add_child(sides)

	var factors := Intrigue.outlook(state)
	var lead := 0.0
	for key in factors:
		lead += float(factors[key])
	rows.add_child(_wrapped("形勢　%s（%+.2f、ほかに運 ±%.1f）%s" % [
		"仕掛けた側が優勢" if lead >= Intrigue.WIN_MARGIN else (
			"守る側が優勢" if lead <= Intrigue.BACKFIRE_MARGIN else "五分"), lead, Intrigue.LUCK,
		"　%s" % polity.formal_name() if polity != null else ""], Palette.FONT_CAPTION, Palette.TEXT))
	rows.add_child(_factor_label(factors, 6))
	return _leads(card, func() -> void:
		_open_saga(StringName(state["instigator"]), StringName(state["target"])))


func _party_label(house: Organization, person_id: StringName, align: HorizontalAlignment) -> Control:
	var person := GameState.get_person(person_id)
	return _party(person_id, house.formal_name() if house != null else "?",
		"%s　%s" % [person.given_name, HouseRank.title_of_house(house)]
			if person != null and house != null else "",
		Heraldry.of_org(house) if house != null else Palette.TEXT, align)


## The biggest lines of a quarrel's reckoning, largest first.
func _factor_label(factors: Dictionary, most: int) -> Control:
	var keys: Array = factors.keys()
	keys.sort_custom(func(x, y) -> bool:
		return absf(float(factors[x])) > absf(float(factors[y])) if not is_equal_approx(
			absf(float(factors[x])), absf(float(factors[y]))) else String(x) < String(y))
	var parts: Array[String] = []
	for key in keys.slice(0, most):
		if absf(float(factors[key])) < 0.01:
			continue
		parts.append("%s %+.2f" % [Intrigue.FACTOR_LABELS.get(key, key), float(factors[key])])
	return _wrapped("　".join(parts) if not parts.is_empty() else "拮抗",
		Palette.FONT_CAPTION, Palette.TEXT_MUTED)


## One that is over. The two who fought it look on from the side.
func _quarrel_row(e: HistoryEvent) -> Control:
	var outcome := String(e.payload.get("outcome", ""))
	var card := _card(Palette.HOUSE, false)
	var row := _told(e, &"dagger", Palette.DANGER if outcome != "stalemate" else Palette.TEXT_MUTED,
		Intrigue.outcome_label(outcome), e.description)
	row.get_child(1).add_child(_factor_label(e.payload.get("factors", {}), 4))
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
	var beats: Array[Dictionary] = saga["beats"]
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
	var last: Dictionary = beats[-1]
	words.add_child(_wrapped("%s　出来事%d　最後は%sの%s" % [
		"いま争っている" if burning <= 0.0 and saga["ending"] == "" else (
			Grudges.depth_label(burning) if burning > 0.0 else "終わった因縁"), beats.size(),
		ChronicleText.year(last["tick"]),
		last["name"] if last["name"] != "" else String(last["label"]).get_slice("　", 0)],
		Palette.FONT_CAPTION, Palette.DANGER.lightened(0.3) if burning >= 0.25 else Palette.TEXT_MUTED))
	var go := GlyphIcon.make(&"play", Palette.TEXT_DIM, 16)
	go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(go)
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
func _leads(card: PanelContainer, go: Callable) -> PanelContainer:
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


func _heading(text: String, note: String) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	box.add_child(Palette.label(text, Palette.FONT_TITLE, Palette.ACCENT))
	if not note.is_empty():
		box.add_child(_wrapped(note, Palette.FONT_CAPTION, Palette.TEXT_MUTED))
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
	words.add_child(_wrapped(item["sub"], Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	var subject := StringName(item.get("subject", &""))
	var tab := String(item["tab"])
	var here: Control = null
	if tab == "incidents":
		# Already on this page: its card, if it has one, is further up.
		here = _marks.get("org:%s" % subject)
		if here == null:
			return card
	var go := GlyphIcon.make(&"play", Palette.TEXT_DIM, 16)
	go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(go)
	return _leads(card, func() -> void:
		if here != null:
			($Scroll as ScrollContainer).scroll_vertical = int(here.position.y) - 12
			_light(here)
		elif tab == "lineage" and subject != &"":
			reveal_requested.emit(subject)
		else:
			tab_requested.emit(tab))


func _spacer() -> Control:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 14)
	return gap


## One rupture: how close it stands, and the one thing most in its way.
func _pressure_row(entry: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var ready: float = float(entry["pressure"])
	var top := HBoxContainer.new()
	top.add_child(_wrapped(entry["label"], Palette.FONT_BODY, Palette.TEXT))
	top.add_child(Palette.label("%d%%" % int(ready * 100.0), Palette.FONT_BODY, Palette.severity(ready)))
	box.add_child(top)

	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 10)
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.value = ready
	for part: Array in [["fill", Palette.severity(ready)], ["background", Palette.PANEL_RAISED]]:
		var style := StyleBoxFlat.new()
		style.bg_color = part[1]
		style.set_corner_radius_all(5)
		bar.add_theme_stylebox_override(part[0], style)
	box.add_child(bar)

	var last: int = int(entry["last_tick"])
	box.add_child(_wrapped("%s%s" % [entry["missing"], "" if last < 0
		else "　（前回 %s）" % ChronicleText.year(last)], Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	return box


func _incident_row(e: HistoryEvent) -> Control:
	var card := _card(Palette.DANGER, false)
	card.add_child(_told(e, &"flame", Palette.DANGER,
		Incidents.label_of(StringName(e.payload.get("incident_kind", ""))), e.description))
	return card
