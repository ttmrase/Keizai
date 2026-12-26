extends Control

## Who holds influence, and why. Tapping a row opens the breakdown, which is the
## point: it names the world conditions the player created that put this
## organization where it is, and leads on to whoever is behind it.
##
## Each row also says which way it is going — a line of the last decades and the
## change over the last ten years — because the question a reader brings to this
## screen is less "who is strongest" than "who is coming". The same list can be
## put in that order.
##
## Above the ranking stands what it produces: each country in a few lines, its
## legitimacy against whoever is pressing it and its chamber as two bars, and the
## rest — offices, heirs, creed — behind a tap.

## Asks the shell to follow a name or a way (see ObservationShell.reveal).
signal reveal_requested(target: Variant)

const KIND_GLYPHS := {
	Organization.OrgKind.POLITICAL_SYSTEM: &"crown",
	Organization.OrgKind.GUILD: &"coin",
	Organization.OrgKind.FACTION: &"banner",
	Organization.OrgKind.HOUSE: &"keep",
	Organization.OrgKind.RELIGION: &"altar",
}
## A change smaller than this over ten years reads as holding steady, and is
## left unmarked.
const STEADY := 3.0

const KIND_FILTERS := [
	{"label": "すべて", "kind": -1},
	{"label": "政体", "kind": Organization.OrgKind.POLITICAL_SYSTEM},
	{"label": "ギルド", "kind": Organization.OrgKind.GUILD},
	{"label": "派閥", "kind": Organization.OrgKind.FACTION},
	{"label": "家", "kind": Organization.OrgKind.HOUSE},
	{"label": "信仰", "kind": Organization.OrgKind.RELIGION},
	# Not a kind of organization: every family of one 氏, added up.
	{"label": "氏", "kind": UJI_FILTER},
]
const UJI_FILTER := -2
const BACKERS := 3

var _filter := -1
## In the order of who has grown most over ten years, rather than by strength.
var _growing := false
## The row that is open, and the country cards the reader has turned over.
var _expanded: StringName = &""
var _turned: Dictionary[StringName, bool] = {}
## Whoever the reader was following when they were brought to what is open.
var _on_behalf_of: StringName = &""
## What has a row or a card on the page now, to scroll to.
var _marks: Dictionary[StringName, Control] = {}
var _late := false

@onready var _tabs: HBoxContainer = $Rows/Filters
@onready var _scroll: ScrollContainer = $Rows/Scroll
@onready var _list: VBoxContainer = $Rows/Scroll/List


func _ready() -> void:
	for i in KIND_FILTERS.size():
		var button := _pill(KIND_FILTERS[i]["label"])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_filter.bind(i))
		_tabs.add_child(button)

	EventBus.power_recalculated.connect(_on_power_recalculated)
	EventBus.game_loaded.connect(_on_another_world)
	EventBus.world_reset.connect(_on_another_world)
	_sync_tabs()


## The page is written whenever it is shown, the first time included.
func on_shown() -> void:
	_rebuild()


func _on_another_world() -> void:
	_expanded = &""
	_turned = {}
	_rebuild()


## A list made anew under a finger never hears it lift, so while one is down the
## new reckoning waits.
func _on_power_recalculated(_tick: int) -> void:
	if _late or not is_visible_in_tree():
		return
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_rebuild()
		return
	_late = true
	get_tree().create_timer(0.4).timeout.connect(func() -> void:
		_late = false
		_on_power_recalculated(0))


func _on_filter(index: int) -> void:
	_filter = KIND_FILTERS[index]["kind"]
	_expanded = &""
	_turned = {}
	_sync_tabs()
	_rebuild()
	_scroll.scroll_vertical = 0


func _sync_tabs() -> void:
	for i in _tabs.get_child_count():
		Palette.style_chip(_tabs.get_child(i), KIND_FILTERS[i]["kind"] == _filter)


# ---------------------------------------------------- being sent here, and back

## Opens on a body — its row, or the card of a country — or for somebody on the
## greatest one they lead, the country they serve or their house. Coming back, on
## the page as it was left.
func focus_on(focus: Dictionary) -> void:
	if focus.has("filter"):
		_filter = int(focus["filter"])
	_growing = bool(focus.get("growing", _growing))
	var org := GameState.get_organization(StringName(focus.get("org", &"")))
	var person := GameState.get_person(StringName(focus.get("person", &"")))
	if org == null and person != null:
		org = _where_somebody_counts(person)
	var id := org.org_id if org != null else &""
	# One thing open at a time for whoever is sent here: what is open is what back
	# closes. And nothing of before, if what they came for is nowhere on the page.
	if org != null or person != null:
		_expanded = &""
		_turned = {}
	_on_behalf_of = person.person_id if person != null and org != null else &""
	if org != null:
		if org.kind == Organization.OrgKind.POLITICAL_SYSTEM and org.is_active() \
				and bool(focus.get("card", not focus.has("filter"))):
			_filter = -1
			_turned[id] = true
		else:
			if not focus.has("filter") and _filter != org.kind:
				_filter = -1
			_expanded = id
	_sync_tabs()
	_rebuild()
	# Wrapped text has its height only once it has been laid out.
	for i in 2:
		await get_tree().process_frame
	if not is_inside_tree():
		return
	if focus.has("scroll"):
		_scroll.scroll_vertical = int(focus["scroll"])
	elif _marks.has(id):
		_scroll.scroll_vertical = int(_marks[id].position.y) - 8


static func _where_somebody_counts(person: NotableIndividual) -> Organization:
	for body in PowerCalculator.ranked():
		if person.person_id == body.leader_person_id:
			return body
	for polity in PowerCalculator.ranked(Organization.OrgKind.POLITICAL_SYSTEM):
		for key: Variant in polity.offices:
			if StringName(polity.offices[key].get("person", "")) == person.person_id:
				return polity
	var house := GameState.get_organization(person.house_org_id)
	return house if house != null and house.is_active() else null


func current_focus() -> Dictionary:
	var out := {"filter": _filter, "growing": _growing, "scroll": _scroll.scroll_vertical}
	var open := _open_subject()
	if open != &"":
		out["org"] = open
		out["card"] = _expanded == &""
		if _on_behalf_of != &"":
			out["person"] = _on_behalf_of
	return out


func _open_subject() -> StringName:
	if _expanded != &"":
		return _expanded
	for id in _turned:
		if _turned[id] and _filter == -1:
			return id
	return &""


## The back button shuts what was opened.
func go_back(keep_record: bool = false) -> bool:
	if keep_record or _open_subject() == &"":
		return false
	_expanded = &""
	_turned = {}
	_rebuild()
	return true


# ---------------------------------------------------------------------- the page

func _rebuild() -> void:
	_marks = {}
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()

	if _filter == UJI_FILTER:
		_build_uji_table()
		return

	var ranked := PowerCalculator.ranked(_filter)
	if ranked.is_empty():
		_list.add_child(_words("いま、ここに数えられるものはない。", Palette.FONT_BODY, Palette.TEXT_MUTED))
		return

	# The balance below is what produces the form of government above it, so the
	# two belong on the same screen.
	if _filter < 0 or _filter == Organization.OrgKind.POLITICAL_SYSTEM:
		_list.add_child(_heading("国のかたち"))
		for polity in ranked:
			if polity.kind == Organization.OrgKind.POLITICAL_SYSTEM:
				_marks[polity.org_id] = _government_card(polity)
				_list.add_child(_marks[polity.org_id])

	_list.add_child(_order_bar())
	var strongest: float = maxf(1.0, ranked[0].power_score)
	var place := {}
	for i in ranked.size():
		place[ranked[i].org_id] = i + 1
	if _growing:
		var change := {}
		for org in ranked:
			var by := PowerHistory.change(org.org_id)
			change[org.org_id] = -INF if is_nan(by) else by
		ranked.sort_custom(func(a: Organization, b: Organization) -> bool:
			var x: float = change[a.org_id]
			var y: float = change[b.org_id]
			return x > y if x != y else place[a.org_id] < place[b.org_id])
	for org in ranked:
		var row := _row(org, strongest, place[org.org_id])
		_list.add_child(row)
		if not _marks.has(org.org_id) or org.org_id == _expanded:
			_marks[org.org_id] = row
		if org.org_id == _expanded:
			_list.add_child(_breakdown(org))
	_list.add_child(_gap(20))


## 力の順位, and which way it is read.
func _order_bar() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	var title := _heading("力の順位")
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(title)
	for growing: bool in [false, true]:
		var button := _pill("伸びている順" if growing else "強い順")
		button.pressed.connect(func() -> void:
			_growing = growing
			_rebuild())
		Palette.style_chip(button, _growing == growing)
		bar.add_child(button)
	box.add_child(bar)
	if _growing and PowerCalculator.ranked(_filter).all(func(org: Organization) -> bool:
			return is_nan(PowerHistory.change(org.org_id))):
		box.add_child(_words("この世界を開いてから、まだ十年を見ていない。しばらく時を進めると、伸びた順に並ぶ。",
			Palette.FONT_CAPTION, Palette.TEXT_MUTED))
	return box


# -------------------------------------------------------------------- a country

## What a country currently is — read off the balance of power rather than set
## anywhere: who heads it, how firmly it stands against whoever presses it, and
## how its chamber is divided. Turned over, everything else.
func _government_card(polity: Organization) -> Control:
	var form := PolityFormEvaluator.form_of(polity)
	var open: bool = _turned.get(polity.org_id, false) != (_filter == polity.kind)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(Palette.PANEL if open else Palette.PANEL_RAISED, Heraldry.of_org(polity)))
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	panel.add_child(rows)

	var ruler := GameState.get_current_leader(polity.org_id)
	var head := VBoxContainer.new()
	head.name = "Head"
	head.add_theme_constant_override("separation", 8)
	rows.add_child(head)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 12)
	head.add_child(line)
	if ruler != null:
		line.add_child(PortraitIcon.make(ruler.person_id, 64))
	else:
		line.add_child(GlyphIcon.make(&"crown", Palette.TEXT_MUTED, 56))
	var names := VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	names.add_theme_constant_override("separation", 0)
	line.add_child(names)
	names.add_child(_line(polity.formal_name(), Palette.FONT_TITLE, Palette.ACCENT))
	names.add_child(_line("%s　%s" % [polity.leadership_title, _called(ruler) if ruler != null else "空位"],
		Palette.FONT_BODY, Palette.TEXT))
	names.add_child(_line("%s・%d地方" % [form.display_name if form != null else "かたちの定まらぬ国",
		polity.governs_settlement_ids.size()], Palette.FONT_CAPTION, _muted()))
	line.add_child(_fold_mark(open))

	var bars := HBoxContainer.new()
	bars.add_theme_constant_override("separation", 18)
	head.add_child(bars)
	var challenge := RegimeShift.standing_challenge(polity)
	var hold := float(challenge.get("hold", 0.0))
	bars.add_child(_measure("正統性 %d%%" % int(polity.legitimacy * 100.0),
		"迫る力 %d%%" % int(hold * 100.0) if hold > 0.0 else "挑む者なし",
		Palette.DANGER.lightened(0.25) if hold > 0.0 else _muted(), func(bar: Control) -> void:
			bar.draw_rect(Rect2(0, 0, bar.size.x, 9), Color(1, 1, 1, 0.09))
			bar.draw_rect(Rect2(0, 0, bar.size.x * clampf(polity.legitimacy, 0.0, 1.0), 9), Palette.ACCENT)
			bar.draw_rect(Rect2(0, 11, bar.size.x * clampf(hold, 0.0, 1.0), 5), Palette.DANGER)))
	var seated := SocialTies.seat_order(polity)
	if not seated.is_empty() and polity.seat_total > 0:
		bars.add_child(_measure("%s %d席" % [_chamber(form), polity.seat_total],
			"%s %d" % [seated[0].formal_name(), int(polity.faction_seats.get(seated[0].org_id, 0))],
			_muted(), func(bar: Control) -> void:
				bar.draw_rect(Rect2(0, 0, bar.size.x, 16), Color(1, 1, 1, 0.09))
				var x := 0.0
				for faction in seated:
					var wide := bar.size.x * float(polity.faction_seats.get(faction.org_id, 0)) / float(polity.seat_total)
					bar.draw_rect(Rect2(x, 0, maxf(1.0, wide - 2.0), 16), Heraldry.of_bench(faction))
					x += wide))
	_answers(head, func() -> void:
		_turned[polity.org_id] = not bool(_turned.get(polity.org_id, false))
		_on_behalf_of = &""
		_rebuild())

	if open:
		_fill_country(rows, polity, form, challenge, seated)
	return panel


static func _chamber(form: PolityForm) -> String:
	return form.council_label if form != null and form.council_label != "" else "議場"


## The rest of a country: what presses it, its creed, who sits beside its head,
## the houses named to inherit, and the benches of its chamber.
func _fill_country(rows: VBoxContainer, polity: Organization, form: PolityForm,
		challenge: Dictionary, seated: Array[Organization]) -> void:
	if form != null:
		rows.add_child(_words(form.description, Palette.FONT_BODY, Palette.TEXT))
	var ruler := GameState.get_current_leader(polity.org_id)
	if ruler != null:
		_add_links(rows, polity.leadership_title, [_person_link(ruler, "%sから" % ChronicleText.year(
			_since(polity, ruler)))])
	if not challenge.is_empty():
		var rival: Organization = challenge["org"]
		_add_links(rows, "体制に迫る者", [{"id": rival.org_id, "text": rival.formal_name(),
			"sub": "%sを背に、国の%d%%を握る" % [challenge.get("ground", ""), int(float(challenge["hold"]) * 100.0)]}])
	var creed := Doctrines.creed_of(polity)
	if creed != null:
		var since := 0
		for a: Dictionary in creed.adoptions:
			if StringName(a.get("polity", "")) == polity.org_id and int(a.get("end", -1)) < 0:
				since = int(a.get("start", 0))
		_add_links(rows, "国是", [{"id": creed.doctrine_id, "text": creed.name,
			"sub": "%sから掲げる" % ChronicleText.year(since)}])
	if Offices.is_regency_by_right(polity):
		var regent := GameState.get_organization(StringName(polity.hereditary_offices["regent"]))
		rows.add_child(_words("摂関政治：実権は%sにある" % (regent.formal_name() if regent != null else "摂政家"),
			Palette.FONT_BODY, Palette.TEXT))
	_add_links(rows, "要職", _office_links(polity))
	if not seated.is_empty():
		var benches: Array = []
		for faction in seated:
			benches.append(["%s %d" % [faction.formal_name(), int(polity.faction_seats.get(faction.org_id, 0))],
				Heraldry.of_bench(faction), faction.org_id])
		_add_chips(rows, "%sの議席" % _chamber(form), benches)
	var heirs: Array = []
	for i in polity.heir_houses.size():
		var house := GameState.get_organization(polity.heir_houses[i])
		if house != null:
			heirs.append(["%d　%s" % [i + 1, house.short_name()], Heraldry.of_org(house), house.org_id])
	_add_chips(rows, "跡目家の順位", heirs)
	rows.add_child(_ways(polity))


static func _since(org: Organization, leader: NotableIndividual) -> int:
	for t in leader.open_tenures():
		if t.org_id == org.org_id:
			return t.start_tick
	return org.founding_tick


## The seats beside the head: who holds them, since when, and whether they have
## become that family's by right.
static func _office_links(polity: Organization) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var keys := polity.offices.keys()
	keys.sort_custom(func(x: Variant, y: Variant) -> bool:
		var a := float(Offices.WEIGHT.get(String(x), 0.0))
		var b := float(Offices.WEIGHT.get(String(y), 0.0))
		return a > b if a != b else String(x) < String(y))
	for key: Variant in keys:
		var entry: Dictionary = polity.offices[key]
		var person := GameState.get_person(StringName(entry.get("person", "")))
		if person == null:
			continue
		var house := StringName(entry.get("house", ""))
		var by_right: bool = house != &"" and StringName(polity.hereditary_offices.get(key, "")) == house
		out.append(_person_link(person, "%s・%sから%s" % [Offices.label_of(String(key), polity),
			ChronicleText.year(int(entry.get("since", 0))), "・家職" if by_right else ""]))
	return out


# ------------------------------------------------------------------------- 氏

## The families added up by 氏: how much of the world each great house of the
## first day still stands behind, through every line that came out of it.
func _build_uji_table() -> void:
	var rows: Array[Dictionary] = []
	var gone: Array = []
	for uji_id in HouseNaming.all_uji():
		var houses := HouseNaming.houses_of_uji(uji_id, true)
		if houses.is_empty():
			gone.append([HouseNaming.uji_label(uji_id), Palette.TEXT_MUTED, {"tab": "lineage", "org": uji_id, "uji": true}])
			continue
		houses.sort_custom(func(a: Organization, b: Organization) -> bool:
			return a.power_score > b.power_score if a.power_score != b.power_score else String(a.org_id) < String(b.org_id))
		var power := 0.0
		var land := 0
		var seats := 0
		for house in houses:
			power += house.power_score
			land += house.held_settlement_ids.size()
			seats += GameState.offices_of_house(house.org_id).size()
		rows.append({"uji": uji_id, "power": power, "houses": houses, "land": land, "seats": seats})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["power"] > b["power"] if not is_equal_approx(a["power"], b["power"]) \
			else String(a["uji"]) < String(b["uji"]))
	var note := _words("同じ氏を名乗る家々の力の合計。色は、いちばん強い家のもの", Palette.FONT_CAPTION, _muted())
	_list.add_child(note)
	var top := 1.0
	for row in rows:
		top = maxf(top, float(row["power"]))
	for i in rows.size():
		var uji_id: StringName = rows[i]["uji"]
		var control := _uji_row(rows[i], top, i + 1)
		_marks[uji_id] = control
		_list.add_child(control)
		if uji_id == _expanded:
			_list.add_child(_uji_houses(rows[i]))
	_add_chips(_list, "絶えた氏", gone)
	_list.add_child(_gap(20))


func _uji_row(row: Dictionary, top: float, rank: int) -> Control:
	var uji_id: StringName = row["uji"]
	var houses: Array[Organization] = row["houses"]
	var strongest := houses[0]
	var button := _bar_button(Heraldry.of_org(strongest), float(row["power"]) / top, uji_id)
	var line: HBoxContainer = button.get_meta(&"row")
	line.add_child(_place(rank))
	line.add_child(_centred(CrestIcon.make(strongest.org_id, 44)))
	var words := _stack(line)
	words.add_child(_line(HouseNaming.uji_label(uji_id), Palette.FONT_TITLE - 1, Palette.TEXT))
	words.add_child(_line("%d家・所領%d・座%d　筆頭 %s" % [houses.size(), int(row["land"]), int(row["seats"]),
		strongest.short_name()], Palette.FONT_CAPTION, _muted()))
	var numbers := VBoxContainer.new()
	numbers.alignment = BoxContainer.ALIGNMENT_CENTER
	numbers.add_theme_constant_override("separation", -4)
	numbers.add_child(_figure("%d" % int(row["power"]), Palette.FONT_HEAD, Palette.ACCENT))
	numbers.add_child(_figure("合計", Palette.FONT_CAPTION, _muted()))
	line.add_child(numbers)
	line.add_child(_fold_mark(uji_id == _expanded))
	return _untouched(button)


## The living houses of a 氏, and how much of it each of them is.
func _uji_houses(row: Dictionary) -> Control:
	var uji_id: StringName = row["uji"]
	var panel := _opened(Heraldry.of_org(row["houses"][0]))
	var rows: VBoxContainer = panel.get_child(0)
	var links: Array[Dictionary] = []
	for house: Organization in row["houses"]:
		var head := GameState.get_current_leader(house.org_id)
		links.append({"id": house.org_id, "text": "%s　%d" % [house.short_name(), int(house.power_score)],
			"sub": "氏の力の%d%%・%s%s" % [roundi(house.power_score / maxf(0.01, float(row["power"])) * 100.0),
				HouseRank.title_of_house(house) if HouseRank.title_of_house(house) != "" else "無位",
				"・当主%s" % _called(head, false) if head != null else ""]})
	_add_links(rows, "現存する家", links)
	var ways := _flow()
	_way(ways, "氏の家系図", {"tab": "lineage", "org": uji_id, "uji": true}, true)
	_way(ways, "氏の年代記", {"tab": "chronicle", "org": uji_id, "uji": true}, false)
	rows.add_child(ways)
	return panel


# ------------------------------------------------------------------- the ranking

func _row(org: Organization, strongest: float, rank: int) -> Control:
	var tint := Heraldry.of_org(org)
	var button := _bar_button(tint, org.power_score / strongest, org.org_id)
	var row: HBoxContainer = button.get_meta(&"row")
	row.add_child(_place(rank))

	# A family is shown by its arms; everything else by what kind of body it is.
	if org.kind == Organization.OrgKind.HOUSE:
		row.add_child(_centred(CrestIcon.make(org.org_id, 34)))
	else:
		var icon := GlyphIcon.make(KIND_GLYPHS.get(org.kind, &"seal"), tint, 28)
		icon.custom_minimum_size = Vector2(34, 28)
		row.add_child(_centred(icon))
	var leader := GameState.get_current_leader(org.org_id)
	if leader != null:
		row.add_child(_centred(PortraitIcon.make(leader.person_id, 50)))
	else:
		var nobody := Control.new()
		nobody.custom_minimum_size = Vector2(50, 50)
		row.add_child(nobody)

	var words := _stack(row)
	words.add_child(_line(org.formal_name(), Palette.FONT_TITLE - 2, Palette.TEXT))
	words.add_child(_line("%s　%s" % [_called(leader, org.kind != Organization.OrgKind.HOUSE)
		if leader != null else "率いる者がいない", _note_on(org)], Palette.FONT_CAPTION, _muted()))

	# Marked when a spoken prophecy is about it: the god is watching this one.
	if Oracle.is_foretold(org.org_id):
		row.add_child(_centred(GlyphIcon.make(&"sparkle", Palette.ACCENT, 18)))

	var line := Sparkline.new()
	line.values = PowerHistory.series(org.org_id)
	line.colour = tint
	line.custom_minimum_size = Vector2(60, 30)
	row.add_child(_centred(line))

	var numbers := VBoxContainer.new()
	numbers.custom_minimum_size = Vector2(52, 0)
	numbers.alignment = BoxContainer.ALIGNMENT_CENTER
	numbers.add_theme_constant_override("separation", -5)
	row.add_child(numbers)
	numbers.add_child(_figure("%d" % int(org.power_score), Palette.FONT_HEAD, Palette.ACCENT))
	# Only a real move is marked; a column of arrows saying "about the same"
	# would hide the two rows that are actually going somewhere.
	var change := PowerHistory.change(org.org_id)
	if not is_nan(change) and absf(change) >= (1.0 if _growing else STEADY):
		numbers.add_child(_figure("%s%d" % ["▲" if change > 0.0 else "▼", int(round(absf(change)))],
			Palette.FONT_CAPTION, Palette.GOOD if change > 0.0 else Palette.DANGER.lightened(0.2)))
	return _untouched(button)


## What a body is in two words: a family by its rank or whom it serves, and the
## rest by how they fill their offices — a guild one family has taken over says so.
static func _note_on(org: Organization) -> String:
	match org.kind:
		Organization.OrgKind.HOUSE:
			if org.is_noble():
				return HouseRank.title_of_house(org)
			var liege := GameState.get_organization(org.liege_house_id)
			return "%sに仕える" % liege.short_name() if liege != null else org.standing_label()
		Organization.OrgKind.POLITICAL_SYSTEM:
			return "%d地方" % org.governs_settlement_ids.size()
	var patron := GameState.get_organization(org.patron_house_id)
	return "%sの%s" % [patron.short_name(), SocialTies.office_basis_label(org)] if patron != null \
		else SocialTies.office_basis_label(org)


## Names each world condition feeding this organization's influence, so a player
## can trace a rise back to the dial they turned; then who is behind it, and
## where there is more of it to see.
func _breakdown(org: Organization) -> Control:
	var panel := _opened(Heraldry.of_org(org))
	var rows: VBoxContainer = panel.get_child(0)

	var profile := ContentRegistry.get_power_profile(org.archetype_id)
	var labels := {PowerCalculator.BASE_KEY: "基礎", PowerCalculator.MEMBERSHIP_KEY: "規模",
		PowerCalculator.LEADERSHIP_KEY: "指導者の力量", PowerCalculator.PEDIGREE_KEY: "家格の重み",
		PowerCalculator.CHARACTER_KEY: "家風", PowerCalculator.REALM_SUPPORT_KEY: "諸家の支え",
		PowerCalculator.WAR_KEY: "戦の明暗"}
	if profile != null:
		for d in profile.drivers:
			labels[d.world_var_path] = d.label if not d.label.is_empty() else String(d.world_var_path)
	var entries: Array = []
	var most := 1.0
	for key: Variant in org.power_drivers:
		var value := float(org.power_drivers[key])
		if absf(value) >= 0.5:
			entries.append([labels.get(key, String(key)), value])
			most = maxf(most, absf(value))
	entries.sort_custom(func(a: Array, b: Array) -> bool:
		return absf(a[1]) > absf(b[1]) if absf(a[1]) != absf(b[1]) else String(a[0]) < String(b[0]))
	rows.add_child(_caption("力のもと（赤は足を引くもの）"))
	for entry: Array in entries:
		rows.add_child(DetailSheet._bar({"label": entry[0], "value": entry[1],
			"text": "%d" % roundi(absf(entry[1]))}, most))

	var leader := GameState.get_current_leader(org.org_id)
	if leader != null:
		var before := GameState.leader_roll(org.org_id).size()
		_add_links(rows, org.leadership_title, [_person_link(leader, "%d代目・%sから" % [before,
			ChronicleText.year(_since(org, leader))])])

	# Who stands behind it. This is the part that makes a faction more than a
	# mood: it is backed by particular families and particular trades, and those
	# are the ones that lose if it falls.
	var behind: Array[Dictionary] = []
	for backer in SocialTies.backers_of(org).slice(0, BACKERS):
		behind.append({"id": backer.org_id, "text": backer.formal_name(), "sub": "支えの%d%%" % int(
			float(org.support_base.get(backer.org_id, 0.0)) * 100.0)})
	_add_links(rows, "後ろ盾", behind)

	var facts: Array[String] = ["%d名" % org.member_count]
	if org.kind == Organization.OrgKind.HOUSE:
		facts.append(HouseCharacter.label(org.character_id))
	if org.ideology != null:
		facts.append(PoliticalSystemGenerator.ideology_summary(org.ideology))
	rows.add_child(_words("・".join(facts), Palette.FONT_BODY, Palette.TEXT))
	var places: Array = []
	for id: StringName in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		if s.ruling_house_id == org.org_id or s.religion_id == org.org_id:
			places.append([s.display_name, Heraldry.of_org(org), {"tab": "map", "settlement": id}])
	_add_chips(rows, "信じる地" if org.kind == Organization.OrgKind.RELIGION else "所領", places)
	rows.add_child(_ways(org))
	return panel


# ------------------------------------------------------------- where to from here

## The buttons at the foot of whatever is open. One about the body itself, rather
## than a way elsewhere, is added to the flow before it is returned.
func _ways(org: Organization) -> HFlowContainer:
	var out := _flow()
	for way in Ways.of(org.org_id, "power"):
		_way(out, way["text"], way["focus"], out.get_child_count() == 0)
	# Following a house starts here as well as on its sheet; the button is not
	# there for what cannot be watched.
	var watch := WatchToggle.make(org.org_id)
	watch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	out.add_child(watch)
	return out


static func _flow() -> HFlowContainer:
	var out := HFlowContainer.new()
	out.add_theme_constant_override("h_separation", 8)
	out.add_theme_constant_override("v_separation", 8)
	return out


func _way(flow: HFlowContainer, text: String, focus: Dictionary, primary: bool) -> void:
	var button := Button.new()
	button.text = text
	Palette.style_action(button, primary)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(func() -> void: reveal_requested.emit(focus))
	flow.add_child(button)


## Somebody as a row names them: by what they are called, if they are called
## anything (「返り討ちのカミム」), and otherwise by their name.
static func _called(person: NotableIndividual, with_family := true) -> String:
	var epithet := Biography.epithet_of(person.person_id)
	if epithet != "":
		return "「%s」" % epithet
	return person.short_name if with_family else person.given_name


static func _person_link(person: NotableIndividual, sub: String) -> Dictionary:
	var epithet := Biography.epithet_of(person.person_id)
	return {"id": person.person_id, "text": person.full_name,
		"sub": sub + ("　「%s」" % epithet if epithet != "" else "")}


func _add_links(rows: VBoxContainer, heading: String, links: Array) -> void:
	if links.is_empty():
		return
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.add_child(_caption(heading))
	for link: Dictionary in links:
		box.add_child(DetailSheet.link_row(link, func() -> void: reveal_requested.emit(link["id"])))
	rows.add_child(box)


## Short names in a row, each [text, colour, id or focus].
func _add_chips(rows: VBoxContainer, heading: String, names: Array) -> void:
	if names.is_empty():
		return
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", -6)
	box.add_child(_caption(heading))
	var flow := _flow()
	flow.add_theme_constant_override("v_separation", -10)
	for name: Array in names:
		var chip := Chip.make(name[0], name[1])
		chip.set_meta(&"leads_to", name[2])
		chip.pressed.connect(func() -> void: reveal_requested.emit(name[2]))
		flow.add_child(chip)
	box.add_child(flow)
	rows.add_child(box)


# ------------------------------------------------------------------- the pieces

static func _muted() -> Color:
	return Palette.TEXT_MUTED.lightened(0.18)


static func _pill(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, Palette.TOUCH_MIN)
	button.add_theme_font_size_override("font_size", Palette.FONT_BODY)
	return button


static func _box(fill: Color, edge: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.border_width_left = 4
	box.set_corner_radius_all(8)
	box.content_margin_left = 14
	box.content_margin_right = 12
	box.content_margin_top = 10
	box.content_margin_bottom = 12
	return box


## The part of a row that is folded out under it, with a column to fill.
static func _opened(tint: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	var box := _box(Palette.PANEL, Color(tint, 0.6))
	box.corner_radius_top_left = 0
	box.corner_radius_top_right = 0
	panel.add_theme_stylebox_override("panel", box)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 10)
	panel.add_child(rows)
	return panel


## A row whose own length says how much of the longest it is. What goes on it is
## added to its `row` meta.
func _bar_button(tint: Color, share: float, id: StringName) -> Button:
	var open := id == _expanded
	var button := Button.new()
	button.custom_minimum_size = Vector2(0, 70)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(func() -> void:
		_expanded = &"" if _expanded == id else id
		_on_behalf_of = &""
		_rebuild())
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var back := StyleBoxFlat.new()
		back.bg_color = Palette.PANEL_RAISED if state == "pressed" else (Palette.PANEL if open else Color(0, 0, 0, 0))
		back.set_corner_radius_all(8)
		button.add_theme_stylebox_override(state, back)
	var bar := Panel.new()
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(tint, 0.2)
	fill.border_color = tint
	fill.border_width_left = 4
	fill.set_corner_radius_all(8)
	bar.add_theme_stylebox_override("panel", fill)
	bar.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	bar.anchor_right = clampf(share, 0.04, 1.0)
	button.add_child(bar)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8
	row.offset_right = -10
	row.add_theme_constant_override("separation", 8)
	button.add_child(row)
	button.set_meta(&"row", row)
	return button


## Nothing drawn on a row comes between it and a finger.
static func _untouched(button: Control) -> Control:
	for node in button.find_children("*", "Control", true, false):
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	return button


static func _answers(control: Control, go: Callable) -> void:
	_untouched(control)
	control.mouse_filter = Control.MOUSE_FILTER_PASS
	control.gui_input.connect(func(event: InputEvent) -> void:
		if Touch.tapped(control, event):
			go.call())


static func _place(rank: int) -> Label:
	var place := Palette.label("%d" % rank, 20 if rank <= 3 else Palette.FONT_CAPTION,
		Palette.ACCENT if rank <= 3 else _muted())
	place.custom_minimum_size = Vector2(26, 0)
	place.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	place.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return place


static func _figure(text: String, points: int, colour: Color) -> Label:
	var label := Palette.label(text, points, colour)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return label


static func _centred(control: Control) -> Control:
	control.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return control


static func _stack(row: HBoxContainer) -> VBoxContainer:
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 0)
	row.add_child(words)
	return words


## Whether there is more under a row: a small arrow, up when it is out.
static func _fold_mark(open: bool) -> Control:
	var mark := Control.new()
	mark.custom_minimum_size = Vector2(26, 26)
	mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mark.draw.connect(func() -> void:
		var up := -1.0 if open else 1.0
		mark.draw_polyline(PackedVector2Array([Vector2(5, 13 - 4 * up), Vector2(13, 13 + 4 * up),
			Vector2(21, 13 - 4 * up)]), _muted(), 2.4, true))
	return mark


## Two words over a bar: what it measures, and what it is up against.
static func _measure(left: String, right: String, right_colour: Color, paint: Callable) -> Control:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 3)
	var words := HBoxContainer.new()
	words.add_child(Palette.label(left, Palette.FONT_CAPTION, Palette.TEXT))
	var other := _line(right, Palette.FONT_CAPTION, right_colour)
	other.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	other.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	words.add_child(other)
	box.add_child(words)
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(0, 16)
	bar.draw.connect(paint.bind(bar))
	box.add_child(bar)
	return box


static func _heading(text: String) -> Control:
	var box := MarginContainer.new()
	box.add_theme_constant_override("margin_top", 6)
	box.add_child(Palette.label(text, Palette.FONT_TITLE, Palette.ACCENT))
	return box


static func _caption(text: String) -> Label:
	return Palette.label(text, Palette.FONT_CAPTION, Palette.ACCENT_SOFT.lightened(0.35))


## On one line, cut short if it must be.
static func _line(text: String, points: int, colour: Color) -> Label:
	var label := Palette.label(text, points, colour)
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return label


## On as many lines as it takes.
static func _words(text: String, points: int, colour: Color) -> Label:
	var label := Palette.label(text, points, colour)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


static func _gap(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, height)
	return gap
