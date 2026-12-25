extends Control

## Hosts the three lineage views. They share one graph widget and differ only in
## the data source, so focus, search and the jump to the root behave identically
## in all of them.
##
## Families are on their own screen rather than beside the institutions: eight
## houses with three retainer families each, branching for four centuries, is
## most of the tree, and putting it next to the guilds and faiths leaves those
## squeezed into a corner of a chart that is mostly surnames.

## Somebody or something named on the sheet is to be gone to; the shell keeps the
## way back.
signal reveal_requested(focus: Dictionary)

enum Mode { INSTITUTIONS, HOUSES, PEOPLE, GREATS, DOCTRINES }

var _institution_source := OrganizationLineageSource.new()
var _house_source := OrganizationLineageSource.new()
var _people_source := GenealogySource.new()
## The same family chart narrowed to one house. Empty means the whole world.
var _house_tree_source := HouseGenealogySource.new()
## 思想 — the lineage of doctrines, apart from any organization.
var _doctrine_source := DoctrineLineageSource.new()
var _focus_house: StringName = &""
var _mode := Mode.INSTITUTIONS
## People view only: draw the heads of houses, without everyone who married in.
var _spine_only := true

@onready var _graph: LineageGraphView = $Graph
@onready var _org_button: Button = $Top/Modes/Orgs
@onready var _house_button: Button = $Top/Modes/Houses
@onready var _people_button: Button = $Top/Modes/People
@onready var _scope_button: Button = $Top/SearchRow/Scope
@onready var _search: LineEdit = $Top/SearchRow/Search
@onready var _root_button: Button = $Top/SearchRow/ToRoot
@onready var _results: PanelContainer = $Results
@onready var _results_list: VBoxContainer = $Results/Scroll/List
@onready var _focus_note: RichTextLabel = $Top/NoteRow/FocusNote
@onready var _reach_button: Button = $Top/NoteRow/ReachBack
@onready var _clear_house_button: Button = $Top/NoteRow/ClearHouse

## The record of whatever is chosen, over the lower part of the chart.
var _detail: DetailSheet
## What the chart holds and what it could hold, side by side with the one it does
## lit: 主家／側近も, 当主／家族も. The other half is `_scope_button`.
var _narrow_button: Button
var _empty_note: VBoxContainer
## Whether the record was opened from the hall, which back then returns to.
var _from_hall := false
var _search_wait: Timer
## Whether the open record is waiting to be written out again.
var _stale := false
var _rename_dialog: RenameDialog
## Families screen only: narrows the chart to one 氏.
var _uji_button: Button
## The fourth view: the hall of the people history keeps, shelf by field.
var _greats_button: Button
var _doctrine_button: Button
var _hall: ScrollContainer
var _hall_rows: VBoxContainer


func _ready() -> void:
	_house_source.root_kinds = [Organization.OrgKind.HOUSE]
	_greats_button = _people_button.duplicate()
	_greats_button.text = "偉人"
	_people_button.get_parent().add_child(_greats_button)
	_greats_button.pressed.connect(_show_greats)
	_doctrine_button = _people_button.duplicate()
	_doctrine_button.text = "思想"
	_people_button.get_parent().add_child(_doctrine_button)
	_doctrine_button.pressed.connect(_show_doctrines)
	_build_hall_frame()
	_build_empty_note()

	var row := _scope_button.get_parent()
	_uji_button = _plain_button("氏", 76)
	_uji_button.pressed.connect(_open_picker)
	row.add_child(_uji_button)
	row.move_child(_uji_button, _scope_button.get_index())
	_narrow_button = _plain_button("主家", 72)
	_narrow_button.pressed.connect(func():
		if _is_wide():
			_toggle_scope()
		_sync_modes())
	row.add_child(_narrow_button)
	row.move_child(_narrow_button, _scope_button.get_index())
	_scope_button.focus_mode = Control.FOCUS_NONE
	_scope_button.pressed.connect(func():
		if not _is_wide():
			_toggle_scope()
		_sync_modes())
	for button: Button in [_root_button, _reach_button, _clear_house_button]:
		button.focus_mode = Control.FOCUS_NONE
		button.add_theme_font_size_override("font_size", Palette.FONT_BODY)
		_as_pill(button, false)

	_org_button.pressed.connect(_show_institutions)
	_house_button.pressed.connect(_show_houses)
	_people_button.pressed.connect(_show_all_people)
	_root_button.pressed.connect(_jump_to_root)
	_reach_button.pressed.connect(func():
		if _graph.is_focused():
			_graph.reach_back()
		else:
			_graph.grow_above(_house_tree_source.earliest_shown(), func():
				_house_tree_source.heads_shown += HouseGenealogySource.HEADS_AT_ONCE)
		_update_focus_note())
	_clear_house_button.pressed.connect(_show_all_people)
	_build_search()
	_graph.node_selected.connect(_on_node_selected)
	_graph.node_long_pressed.connect(_on_node_long_pressed)
	EventBus.game_loaded.connect(_rebuild.bind(false))
	EventBus.world_reset.connect(_rebuild.bind(false))
	EventBus.event_recorded.connect(_on_event)

	_detail = DetailSheet.new()
	_detail.name = "Detail"
	_detail.visible = false
	add_child(_detail)
	_detail.followed.connect(_follow)
	_detail.led.connect(_on_led)
	_detail.closed.connect(_on_detail_closed)
	_detail.stage_changed.connect(_on_stage_changed)
	_detail.headroom = Palette.TOUCH_MIN + 14.0

	_rename_dialog = RenameDialog.new()
	add_child(_rename_dialog)
	_rename_dialog.name_applied.connect(_on_renamed)

	# The chart begins under whatever rows are over it just now.
	$Top.minimum_size_changed.connect(_fit_chart)
	_results.visible = false
	_show_institutions()


func _fit_chart() -> void:
	var under: float = $Top.offset_top + $Top.get_combined_minimum_size().y + 4.0
	if not is_equal_approx(_graph.offset_top, under):
		_graph.offset_top = under


func _plain_button(text: String, width: float) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(width, Palette.TOUCH_MIN)
	button.add_theme_font_size_override("font_size", Palette.FONT_BODY)
	button.focus_mode = Control.FOCUS_NONE
	return button


## A pill that is touched by the whole of its height and drawn a little lower.
func _as_pill(button: Button, active: bool) -> void:
	Palette.style_pill(button, active)
	for state: String in ["normal", "hover", "focus", "pressed", "hover_pressed"]:
		var box: StyleBoxFlat = button.get_theme_stylebox(state).duplicate()
		box.expand_margin_top = -7
		box.expand_margin_bottom = -7
		box.set_corner_radius_all(24)
		button.add_theme_stylebox_override(state, box)
	if not button.toggle_mode:
		var pressed: StyleBoxFlat = button.get_theme_stylebox("pressed")
		pressed.bg_color = Palette.ACCENT_SOFT


func _is_wide() -> bool:
	return _house_source.include_retainers if _mode == Mode.HOUSES else not _spine_only


## Only organizations carry a name of their own — a person's surname belongs to
## their house, so renaming the house is what renames them.
func _on_rename_pressed() -> void:
	var org := GameState.get_organization(_detail.subject_id)
	if org != null:
		_rename_dialog.open_for_organization(org.org_id, org.display_name)


func _on_renamed(_subject_id: StringName) -> void:
	_graph.rebuild()
	if _graph.selected_id != &"":
		_show_detail(_graph.selected_id)


## Coming back to the tab keeps the reader's place on the chart.
func on_shown() -> void:
	_rebuild(true)


## The clock runs on behind an open record. When something happens to whoever it
## is of, it is written out again, with the reader's place kept — but not while
## the years are being run through, and not more than twice a second.
func _on_event(e: HistoryEvent) -> void:
	if _stale or not _detail.visible or not is_visible_in_tree() or SimClock.seeking:
		return
	var id := _detail.subject_id
	if not (LifeIndex.people_in(e).has(id) or LifeIndex.bodies_in(e).has(id)):
		return
	_stale = true
	get_tree().create_timer(0.5).timeout.connect(func():
		_stale = false
		if _detail.visible and _detail.subject_id == id:
			_show_detail(id))


## Who is open in the chart, how high the sheet stands and what it is open at, so
## the shell can bring the reader back to where they were.
func current_focus() -> Dictionary:
	var id: StringName = _detail.subject_id
	if _mode == Mode.GREATS or id == &"" or not _detail.visible:
		return {}
	var out := {Ways.key_of(id): id, "stage": _detail.stage, "chip": _detail.chip, "from_hall": _from_hall}
	if not _saga.is_empty():
		out["saga"] = _saga.duplicate()
	return out


## What the shell hands on: the person, body or doctrine to open, and how the
## reader had it open if they are being brought back.
## An `org` with `uji` is the chart of every family of the 氏 that house founded.
func focus_on(focus: Dictionary) -> void:
	if bool(focus.get("uji", false)) and HouseNaming.all_uji().has(StringName(focus.get("org", ""))):
		_enter(Mode.HOUSES)
		_detail.close()
		_set_uji_filter(StringName(focus["org"]))
		return
	for key: String in ["person", "org", "doctrine"]:
		if not focus.has(key):
			continue
		var id := StringName(focus[key])
		reveal(id)
		if _detail.subject_id != id:
			continue
		_from_hall = bool(focus.get("from_hall", false))
		if focus.has("chip"):
			_detail.set_chip(StringName(focus["chip"]))
		# Left high by whoever was read last, it would hide the chart they came for.
		var height := int(focus.get("stage", DetailSheet.Stage.PEEK))
		if _detail.stage != height:
			_detail.set_stage(height)
		var pair: Array = focus.get("saga", [])
		if pair.size() == 2:
			_open_saga(pair[0], pair[1])
		return


## The two houses whose saga lies open over the chart.
var _saga: Array[StringName] = []


func _open_saga(a: StringName, b: StringName) -> void:
	_saga = [a, b]
	SagaSheet.open(self, a, b).closed.connect(func() -> void: _saga = [])


## A row of the sheet that leads somewhere else than to a chart.
func _on_led(focus: Dictionary) -> void:
	if focus.has("saga"):
		_open_saga(focus["saga"][0], focus["saga"][1])
	else:
		reveal_requested.emit(focus)


## Goes to somebody named on the sheet or beside them. Through the shell when
## there is one, so that back retraces a walk through a family.
func _follow(id: StringName) -> void:
	var key := Ways.key_of(id)
	if reveal_requested.get_connections().is_empty():
		focus_on({key: id, "stage": _detail.stage, "chip": _detail.chip})
	else:
		reveal_requested.emit({"tab": "lineage", key: id, "stage": _detail.stage, "chip": _detail.chip})


## The back button: closes the list, lowers the sheet, and then closes it.
func go_back(keep_record: bool = false) -> bool:
	if _results.visible:
		_close_results()
		return true
	if _detail.visible and not keep_record:
		if _detail.stage != DetailSheet.Stage.PEEK:
			_detail.set_stage(DetailSheet.Stage.PEEK)
			return true
		var back_to_hall := _from_hall
		_detail.close()
		if back_to_hall:
			_show_greats()
		return true
	return false


func _on_detail_closed() -> void:
	_graph.selected_id = &""
	_graph.queue_redraw()
	_from_hall = false
	_on_stage_changed(DetailSheet.Stage.PEEK)


## With the sheet all the way up the rows that belong to the chart are put away,
## so that nothing of them is left showing where it cannot be touched.
func _on_stage_changed(stage: int) -> void:
	var over := _detail.visible and stage == DetailSheet.Stage.FULL
	_graph.visible = not over and _mode != Mode.GREATS
	for row: Control in [$Top/SearchRow, $Top/NoteRow]:
		row.visible = not over and _mode != Mode.GREATS
	if _detail.visible and stage == DetailSheet.Stage.HALF:
		_graph.bring_into_view(_detail.subject_id, _detail.covered())


func _show_greats() -> void:
	_mode = Mode.GREATS
	_sync_modes()
	_rebuild()


func _show_doctrines() -> void:
	_enter(Mode.DOCTRINES)
	_rebuild()


func _show_institutions() -> void:
	_enter(Mode.INSTITUTIONS)
	_rebuild()


func _show_houses() -> void:
	_enter(Mode.HOUSES)
	_rebuild()


## Turns to a chart without laying it out or touching the sheet: that is for
## whoever asked, who may want all of it or only what is around somebody.
func _enter(mode: Mode) -> void:
	_mode = mode
	_house_tree_source.house_id = _focus_house
	_graph.set_source(_current_source(), false)
	_graph.spine_mode = mode == Mode.PEOPLE and _spine_only
	_search.placeholder_text = {Mode.PEOPLE: "人物を探す", Mode.HOUSES: "家を探す",
		Mode.DOCTRINES: "思想を探す"}.get(mode, "組織を探す")
	_sync_modes()
	_graph.opening_id = _opening_subject()


## The 人物 tab always means the whole family, so reaching for it is also how a
## reader gets back out of one house's chart.
func _show_all_people() -> void:
	_focus_house = &""
	_spine_only = true
	_show_people()


func _show_people() -> void:
	_enter(Mode.PEOPLE)
	_rebuild()


## One family's chart, from its latest heads.
func _show_house_tree(house_id: StringName) -> void:
	_focus_house = house_id
	_house_tree_source.heads_shown = HouseGenealogySource.HEADS_AT_ONCE
	_show_people()


## Opens the selected house's own family chart: the people who carry its name,
## and the spouses who married into it. Reached from the house itself, because
## that is where a reader is when they want it.
func _open_house_tree() -> void:
	var house := GameState.get_organization(_graph.selected_id)
	if house == null or house.kind != Organization.OrgKind.HOUSE:
		return
	_show_house_tree(house.org_id)


## The line of a house's heads, or each of them with whom they married and their
## children, a few heads at a time; on the family
## screen, the great houses, or the households in service with them, which are
## three quarters of the families in the world.
##
## The chart of the whole world's people has only the first of the two. Everybody
## who ever lived is a chart fifty thousand units wide whose lines run into bars,
## and everybody of one great family twenty thousand; the households of its heads,
## and one person's kin, are the ones that can be read.
func _toggle_scope() -> void:
	match _mode:
		Mode.HOUSES:
			_house_source.include_retainers = not _house_source.include_retainers
		Mode.PEOPLE:
			if _focus_house == &"":
				return
			_spine_only = not _spine_only
			_graph.spine_mode = _spine_only
			_house_tree_source.heads_shown = HouseGenealogySource.HEADS_AT_ONCE
		_:
			return
	_graph.clear_focus(false)
	_sync_modes()
	_rebuild()


## Where a chart opens: on whoever or whatever matters most in it today, so the
## first thing seen is neither blank nor six centuries old.
func _opening_subject() -> StringName:
	match _mode:
		Mode.PEOPLE:
			return _opening_person()
		Mode.HOUSES:
			var best: Organization = null
			for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
				if not _house_source.shows(house):
					continue
				if best == null or house.power_score > best.power_score:
					best = house
			return best.org_id if best != null else &""
		Mode.DOCTRINES:
			var widest: Doctrine = null
			for d in Doctrines.all():
				if widest == null or d.adopted_by().size() > widest.adopted_by().size():
					widest = d
			return widest.doctrine_id if widest != null else &""
	var realm := HouseRank.dominant_realm()
	return realm.org_id if realm != null else &""


## The ruler of the leading state if the chart has them on it, and otherwise the
## head of the strongest house; on one family's own chart, its present head.
func _opening_person() -> StringName:
	if _focus_house != &"":
		var head := GameState.get_current_leader(_focus_house)
		if head != null:
			return head.person_id
		var last := &""
		var latest := -(1 << 60)
		for id in _house_tree_source.spine_ids():
			var p := GameState.get_person(id)
			if p.birth_tick > latest:
				latest = p.birth_tick
				last = id
		return last
	var realm := HouseRank.dominant_realm()
	var ruler := GameState.get_current_leader(realm.org_id) if realm != null else null
	if ruler != null and ruler.is_alive() and (not _spine_only or _has_headed_a_house(ruler)):
		return ruler.person_id
	var best := &""
	var strongest := -1.0
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		var head := GameState.get_current_leader(house.org_id)
		if head != null and head.is_alive() and house.power_score > strongest:
			strongest = house.power_score
			best = head.person_id
	return best


func _has_headed_a_house(p: NotableIndividual) -> bool:
	for t in p.role_history:
		var org := GameState.get_organization(t.org_id)
		if org != null and org.kind == Organization.OrgKind.HOUSE:
			return true
	return false


func _sync_modes() -> void:
	for entry in [[_org_button, Mode.INSTITUTIONS], [_house_button, Mode.HOUSES],
			[_people_button, Mode.PEOPLE], [_greats_button, Mode.GREATS],
			[_doctrine_button, Mode.DOCTRINES]]:
		_as_pill(entry[0], _mode == entry[1])
	var hall := _mode == Mode.GREATS
	_hall.visible = hall
	_graph.visible = not hall
	$Top/SearchRow.visible = not hall
	$Top/NoteRow.visible = not hall
	_empty_note.visible = _mode == Mode.DOCTRINES and Doctrines.all().is_empty()
	if hall:
		_detail.close()
		_close_results()

	var two_ways := (_mode == Mode.HOUSES and _house_source.uji_filter == &"") \
		or (_mode == Mode.PEOPLE and _focus_house != &"")
	_scope_button.visible = two_ways
	_narrow_button.visible = two_ways
	if two_ways:
		_narrow_button.text = "主家" if _mode == Mode.HOUSES else "当主"
		_scope_button.text = "側近も" if _mode == Mode.HOUSES else "家族も"
		_as_pill(_narrow_button, not _is_wide())
		_as_pill(_scope_button, _is_wide())
	# What narrows the chart: a 氏 for the families, a family for the people, a kind
	# for the institutions.
	_uji_button.visible = _mode in [Mode.HOUSES, Mode.INSTITUTIONS] \
		or (_mode == Mode.PEOPLE and _focus_house == &"")
	match _mode:
		Mode.HOUSES:
			_uji_button.text = "氏" if _house_source.uji_filter == &"" \
				else "%s ✕" % HouseNaming.uji_label(_house_source.uji_filter)
		Mode.INSTITUTIONS:
			_uji_button.text = "種別"
		_:
			_uji_button.text = "家で見る"
	_uji_button.custom_minimum_size.x = 104 if _mode == Mode.PEOPLE else 76
	_as_pill(_uji_button, _mode == Mode.HOUSES and _house_source.uji_filter != &"")
	_clear_house_button.visible = _mode == Mode.PEOPLE and _focus_house != &""


func _rebuild(in_place := false) -> void:
	if _mode == Mode.GREATS:
		_build_hall()
		return
	_empty_note.visible = _mode == Mode.DOCTRINES and Doctrines.all().is_empty()
	_graph.opening_id = _opening_subject()
	if in_place:
		_graph.rebuild_in_place()
	else:
		_graph.rebuild()
		if not _graph.is_focused():
			_graph.frame_opening()
	_update_focus_note()
	if _graph.selected_id != &"":
		_show_detail(_graph.selected_id)
	else:
		# Switching views drops the selection, and a sheet describing whatever was
		# open in the last one is worse than no sheet at all.
		_detail.close()


func _update_focus_note() -> void:
	var focused: bool = _graph.is_focused()
	_root_button.text = "全体へ" if focused else "源流へ"
	_reach_button.visible = _graph.can_reach_back() or (_shows_households() and _house_tree_source.can_reach_back())
	var note := ""
	if _graph.is_kin_focus():
		var whose := GameState.get_person(_graph._kin_of)
		note = "%sの縁者。金の線が%s" % [whose.given_name if whose != null else "この人",
			"直系" if _graph.can_reach_back() else "源流からの直系"]
	elif focused:
		note = "選んだものと、その前後の代"
	elif _mode == Mode.PEOPLE and _focus_house != &"":
		var house := GameState.get_organization(_focus_house)
		note = ("%sの当主と、その伴侶・子。ほかの一族は検索から" if _shows_households()
			else "%sの歴代の当主") % (house.formal_name() if house != null else "この家")
	elif _mode == Mode.PEOPLE:
		note = "歴代の当主。長押しか「この人の系図」で、その人の縁者が開く"
	elif _mode == Mode.HOUSES and _house_source.uji_filter != &"":
		note = "%s：宗家と、そこから出たすべての家" % HouseNaming.uji_summary(_house_source.uji_filter)
	elif _mode == Mode.DOCTRINES and not Doctrines.all().is_empty():
		note = _derivation_legend()
	_focus_note.text = note
	_focus_note.visible = note != ""


## Whether the chart is one family's heads with their households.
func _shows_households() -> bool:
	return _mode == Mode.PEOPLE and _focus_house != &"" and not _spine_only and not _graph.is_focused()


## The ways a doctrine came out of another, each with the colour of its line, and
## only those there are.
func _derivation_legend() -> String:
	var there := {}
	var faded := false
	for d in Doctrines.all():
		there[d.derivation] = true
		faded = faded or not d.is_alive()
	var parts: Array[String] = []
	for kind: String in DoctrineLineageSource.DERIVATION_COLOURS:
		if there.has(kind):
			parts.append("[color=#%s]■[/color] %s" % [(DoctrineLineageSource.DERIVATION_COLOURS[kind] as Color).to_html(false),
				Doctrines.derivation_label(kind)])
	if faded:
		parts.append("[color=#6a6357]■[/color] 廃れた")
	return "　".join(parts)


## 思想 before there are any.
func _build_empty_note() -> void:
	_empty_note = VBoxContainer.new()
	_empty_note.visible = false
	_empty_note.set_anchors_preset(Control.PRESET_FULL_RECT)
	_empty_note.offset_left = 60.0
	_empty_note.offset_right = -60.0
	_empty_note.alignment = BoxContainer.ALIGNMENT_CENTER
	_empty_note.add_theme_constant_override("separation", 14)
	_empty_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mark := GlyphIcon.make(&"scroll", Palette.ACCENT_SOFT, 64)
	mark.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_empty_note.add_child(mark)
	for line: Array in [["まだ思想は生まれていない", Palette.FONT_TITLE, Palette.TEXT],
			["ある程度自由な国か、優れた治世から、国のあるべき姿を説く者が現れる。", Palette.FONT_BODY,
				Palette.TEXT_MUTED.lightened(0.15)]]:
		var label := Palette.label(line[0], line[1], line[2])
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		_empty_note.add_child(label)
	add_child(_empty_note)
	move_child(_empty_note, $Top.get_index())


func _current_source() -> LineageSource:
	match _mode:
		Mode.HOUSES:
			return _house_source
		Mode.PEOPLE:
			return _people_source if _focus_house == &"" else _house_tree_source
		Mode.DOCTRINES:
			return _doctrine_source
	return _institution_source


# ------------------------------------------------------------ finding somebody

func _build_search() -> void:
	_search_wait = Timer.new()
	_search_wait.one_shot = true
	_search_wait.wait_time = 0.2
	_search_wait.timeout.connect(func(): _run_search(_search.text))
	add_child(_search_wait)
	_search.text_submitted.connect(func(text: String):
		_search_wait.stop()
		_run_search(text))
	_search.text_changed.connect(func(_text: String): _search_wait.start())
	_search.focus_entered.connect(func():
		if _search.text.strip_edges() == "":
			_offer_names())


const RESULTS_AT_ONCE := 20


func _run_search(query: String) -> void:
	if query.strip_edges().is_empty():
		_offer_names()
		return
	var source := _current_source()
	var hits := source.search(query)
	if hits.is_empty():
		_show_results("「%s」は見つからない" % query.strip_edges(), [])
		return
	_show_results("%d件%s" % [hits.size(), "（はじめの%d件）" % RESULTS_AT_ONCE if hits.size() > RESULTS_AT_ONCE else ""],
		hits.slice(0, RESULTS_AT_ONCE))


## Before anything is typed: those a reader is most likely to be after.
func _offer_names() -> void:
	var out: Array[StringName] = []
	match _mode:
		Mode.PEOPLE:
			if _focus_house != &"":
				for p in GameState.house_members(_focus_house):
					out.append(p.person_id)
			else:
				for realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
					_offer_once(out, realm.leader_person_id)
				for house in _strongest([Organization.OrgKind.HOUSE]):
					_offer_once(out, house.leader_person_id)
				for entry in Greatness.all():
					_offer_once(out, StringName(entry["person_id"]))
		Mode.DOCTRINES:
			out = _doctrine_source.all_ids()
		_:
			for org in _strongest(_current_source().root_kinds):
				_offer_once(out, org.org_id)
	_show_results("いまの主だった名", out.slice(0, 10))


func _offer_once(out: Array[StringName], id: StringName) -> void:
	if id != &"" and not out.has(id) and _current_source().exists(id):
		out.append(id)


func _strongest(kinds: Array) -> Array[Organization]:
	var out: Array[Organization] = []
	for kind: int in kinds:
		out.append_array(GameState.organizations_of_kind(kind))
	out.sort_custom(func(a: Organization, b: Organization) -> bool:
		return a.power_score > b.power_score if a.power_score != b.power_score else String(a.org_id) < String(b.org_id))
	return out.slice(0, 8)


## The list under the search row: names found, or things to narrow the chart by.
func _show_results(heading: String, ids: Array[StringName]) -> void:
	var links: Array[Dictionary] = []
	var source := _current_source()
	for id in ids:
		var called := source.epithet(id)
		links.append({"id": id, "text": source.title(id) + ("　「%s」" % Biography.epithet_of(id) if called != "" else ""), "sub": source.standing(id).replace("\n", "・")})
	_list(heading, links, _on_result_chosen)


func _list(heading: String, links: Array[Dictionary], chosen: Callable) -> void:
	for child in _results_list.get_children():
		_results_list.remove_child(child)
		child.queue_free()
	_results_list.add_child(Palette.label("　" + heading, Palette.FONT_CAPTION, Palette.TEXT_MUTED.lightened(0.15)))
	for link in links:
		_results_list.add_child(DetailSheet.link_row(link, chosen.bind(link["id"])))
	_results.offset_top = $Top.offset_top + $Top/SearchRow.position.y + $Top/SearchRow.size.y + 4.0
	_results.offset_bottom = _results.offset_top + minf(size.y * 0.62, 52.0 + links.size() * (Palette.TOUCH_MIN + 6.0))
	($Results/Scroll as ScrollContainer).scroll_vertical = 0
	_results.visible = true
	_results.move_to_front()


func _close_results() -> void:
	_results.visible = false
	_search_wait.stop()
	if _search.has_focus():
		_search.release_focus()


func _on_result_chosen(id: StringName) -> void:
	_search.text = ""
	_close_results()
	# Inside one family's chart, somebody of it is found without leaving it.
	if _mode == Mode.PEOPLE and _focus_house != &"" and _graph._positions.has(id):
		_graph.selected_id = id
		_graph.center_on_node(id)
		_show_detail(id)
		return
	reveal(id)


## Opens whichever chart holds this person or organization, centred on them and
## with their record open. It is how the chronicle and the news point at whoever
## they are talking about, so the reader never has to go and search for them.
##
## Only what is around them is laid out, and a sheet that is open stays open at
## the height it has: somebody walking a family goes through here at every face.
func reveal(id: StringName) -> void:
	_close_results()
	_from_hall = false
	if Doctrines.get_doctrine(id) != null:
		_enter(Mode.DOCTRINES)
		_graph.focus_on(id)
	elif GameState.get_person(id) != null:
		_focus_house = &""
		_spine_only = true
		_enter(Mode.PEOPLE)
		_graph.focus_on_kin(id)
	else:
		var org := GameState.get_organization(id)
		if org == null:
			return
		if org.kind == Organization.OrgKind.HOUSE:
			if _house_source.uji_filter != &"" and org.uji_id != _house_source.uji_filter:
				_house_source.uji_filter = &""
			if org.standing == Organization.Standing.RETAINER:
				_house_source.include_retainers = true
			_enter(Mode.HOUSES)
		else:
			_enter(Mode.INSTITUTIONS)
		_graph.focus_on(id)
	_graph.selected_id = id
	_update_focus_note()
	_show_detail(id)


## What the chart can be narrowed to, in the same list a search uses, so it reads
## the same and closes the same: a 氏, a family, or a kind of institution.
func _open_picker() -> void:
	match _mode:
		Mode.HOUSES:
			_open_uji_picker()
		Mode.INSTITUTIONS:
			_open_kind_picker()
		Mode.PEOPLE:
			_open_house_picker()


func _open_uji_picker() -> void:
	if _house_source.uji_filter != &"":
		_set_uji_filter(&"")
		return
	var links: Array[Dictionary] = []
	for uji_id in HouseNaming.all_uji():
		var parts := HouseNaming.uji_summary(uji_id).split("（")
		links.append({"id": uji_id, "text": parts[0], "sub": parts[1].trim_suffix("）") if parts.size() > 1 else ""})
	_list("氏で絞る", links, _set_uji_filter)


func _open_house_picker() -> void:
	var links: Array[Dictionary] = []
	for house in _living_houses():
		links.append({"id": house.org_id, "text": house.formal_name(), "sub": _house_source.standing(house.org_id)})
	_list("どの家の人々を見るか", links, func(id: StringName):
		_close_results()
		_show_house_tree(id))


func _living_houses() -> Array[Organization]:
	var out: Array[Organization] = GameState.organizations_of_kind(Organization.OrgKind.HOUSE)
	out.sort_custom(func(a: Organization, b: Organization) -> bool:
		return a.power_score > b.power_score if a.power_score != b.power_score else String(a.org_id) < String(b.org_id))
	return out


func _open_kind_picker() -> void:
	var links: Array[Dictionary] = []
	for kind: int in _institution_source.root_kinds:
		var root := GameState.root_of_kind(kind)
		var living := GameState.organizations_of_kind(kind)
		if root == null or living.is_empty():
			continue
		var best := living[0]
		for org in living:
			if org.power_score > best.power_score:
				best = org
		links.append({"id": best.org_id, "text": Palette.kind_label(kind), "sub": "現存%d・筆頭は%s" % [
			living.size(), best.formal_name()]})
	_list("どの系譜へ行くか", links, func(id: StringName):
		_close_results()
		_graph.clear_focus(false)
		_graph.rebuild()
		_graph.center_on_node(id, LineageGraphView.OPENING_ANCHOR)
		_update_focus_note())


func _set_uji_filter(uji_id: StringName) -> void:
	_close_results()
	_house_source.uji_filter = uji_id
	_graph.clear_focus(false)
	_graph.selected_id = &""
	_sync_modes()
	_rebuild()


# -------------------------------------------------------------- the hall

## 偉人 — the people later history keeps, shelf by field. A field nobody has yet
## earned shows, faintly, what it would take.
func _build_hall_frame() -> void:
	_hall = ScrollContainer.new()
	_hall.visible = false
	_hall.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_hall.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hall.offset_top = Palette.TOUCH_MIN + 14.0
	_hall.offset_left = 12.0
	_hall.offset_right = -6.0
	add_child(_hall)
	move_child(_hall, $Top.get_index())
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Clear of the scroll bar.
	margin.add_theme_constant_override("margin_right", 14)
	_hall.add_child(margin)
	_hall_rows = VBoxContainer.new()
	_hall_rows.add_theme_constant_override("separation", 10)
	margin.add_child(_hall_rows)


## Which field the hall is showing, or all of them. Offered once there are more
## of the great than a couple of screens hold.
var _hall_field := ""
const HALL_FILTER_FROM := 10


func _hall_filter() -> Control:
	var strip := ScrollContainer.new()
	strip.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	strip.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	strip.add_child(row)
	var fields: Array = [""]
	fields.append_array(Greatness.FIELDS)
	for field: String in fields:
		if field != "" and Greatness.in_field(field).is_empty():
			continue
		var pill := _plain_button("すべて" if field == "" else Greatness.field_label(field), 84)
		_as_pill(pill, field == _hall_field)
		pill.pressed.connect(func():
			_hall_field = field
			_build_hall())
		row.add_child(pill)
	return strip


func _build_hall() -> void:
	for child in _hall_rows.get_children():
		_hall_rows.remove_child(child)
		child.queue_free()
	var total := Greatness.all().size()
	var head := Label.new()
	head.text = "後の世に名を残した者　%d人" % total if total > 0 \
		else "まだ誰も、歴史に名を刻んでいない"
	head.add_theme_font_size_override("font_size", Palette.FONT_CAPTION)
	head.add_theme_color_override("font_color", Palette.TEXT_MUTED.lightened(0.15))
	_hall_rows.add_child(head)
	if total > HALL_FILTER_FROM:
		_hall_rows.add_child(_hall_filter())
	else:
		_hall_field = ""
	for field: String in Greatness.FIELDS:
		if _hall_field != "" and field != _hall_field:
			continue
		_hall_rows.add_child(_shelf_heading(field))
		var entries := Greatness.in_field(field)
		if entries.is_empty():
			var hint := Label.new()
			hint.text = "まだ誰もいない——%s" % Greatness.FIELD_HINTS[field]
			hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			hint.add_theme_font_size_override("font_size", Palette.FONT_CAPTION)
			hint.add_theme_color_override("font_color", Palette.TEXT_MUTED)
			_hall_rows.add_child(hint)
			continue
		for entry in entries:
			_hall_rows.add_child(_great_card(entry))
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 40)
	_hall_rows.add_child(gap)


func _shelf_heading(field: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	var box := VBoxContainer.new()
	box.add_child(gap)
	box.add_child(row)
	row.add_child(GlyphIcon.make(Greatness.FIELD_GLYPHS[field], Palette.ACCENT, 26))
	var label := Label.new()
	label.text = Greatness.field_label(field)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override("font_size", Palette.FONT_TITLE)
	label.add_theme_color_override("font_color", Palette.ACCENT)
	row.add_child(label)
	var count := Label.new()
	count.text = "%d人" % Greatness.in_field(field).size()
	count.add_theme_font_size_override("font_size", Palette.FONT_CAPTION)
	count.add_theme_color_override("font_color", Palette.TEXT_MUTED)
	row.add_child(count)
	var rule := ColorRect.new()
	rule.color = Color(Palette.ACCENT, 0.3)
	rule.custom_minimum_size = Vector2(0, 1)
	box.add_child(rule)
	return box


func _great_card(entry: Dictionary) -> Control:
	var person := GameState.get_person(StringName(entry["person_id"]))
	var card := PanelContainer.new()
	var box := StyleBoxFlat.new()
	box.bg_color = Palette.PANEL_RAISED
	box.border_color = Color(Palette.ACCENT, 0.55)
	box.border_width_left = 3
	box.set_corner_radius_all(10)
	box.content_margin_left = 12
	box.content_margin_right = 12
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	card.add_theme_stylebox_override("panel", box)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)
	var house_id := &""
	if person != null:
		house_id = person.house_org_id if person.house_org_id != &"" else person.birth_house_org_id
	if person != null:
		var face := PortraitIcon.make(person.person_id, 96)
		face.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(face)
	var shield := CrestIcon.make(house_id, 30)
	shield.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var words := VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.add_theme_constant_override("separation", 2)
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(words)
	# The arms stand with the 氏 they belong to, the face with the person.
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(shield)
	var over := Label.new()
	var uji := HouseNaming.person_uji_line(person)
	var home := GameState.get_organization(house_id)
	over.text = home.formal_name() if home != null else uji
	over.add_theme_font_size_override("font_size", 16)
	over.add_theme_color_override("font_color", Palette.ACCENT_SOFT.lightened(0.3))
	line.add_child(over)
	words.add_child(line)
	var name := Label.new()
	name.text = "%s　「%s」" % [person.short_name if person != null else "?", entry["title"]]
	name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name.add_theme_font_size_override("font_size", Palette.FONT_TITLE)
	name.add_theme_color_override("font_color", Palette.TEXT)
	words.add_child(name)
	# What they are called for something else than what the hall keeps them for.
	var called := Biography.epithet_word(person.person_id) if person != null else ""
	if called != "" and called != entry["title"]:
		words.add_child(Palette.label("人呼んで「%s」" % Biography.epithet_of(person.person_id),
			Palette.FONT_BODY, Palette.ACCENT))
	if person != null:
		var life := Label.new()
		life.text = "%s〜%s　・　%s、偉人に列せられる" % [ChronicleText.year(person.birth_tick),
			"存命" if person.is_alive() else ChronicleText.year(person.death_tick),
			ChronicleText.year(int(entry["tick"]))]
		life.add_theme_font_size_override("font_size", Palette.FONT_CAPTION)
		life.add_theme_color_override("font_color", Palette.TEXT_MUTED)
		words.add_child(life)
	var text := Label.new()
	text.text = entry["text"]
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.add_theme_font_size_override("font_size", Palette.FONT_BODY)
	text.add_theme_color_override("font_color", Palette.TEXT)
	words.add_child(text)
	var arrow := Palette.label("›", Palette.FONT_HEAD, Palette.TEXT_MUTED)
	arrow.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(arrow)
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	var id := StringName(entry["person_id"])
	card.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton:
			box.bg_color = Palette.PANEL_RAISED.lightened(0.08 if event.pressed else 0.0)
		if Touch.tapped(card, event) and GameState.get_person(id) != null:
			reveal(id)
			_from_hall = true)
	card.mouse_exited.connect(func(): box.bg_color = Palette.PANEL_RAISED)
	return card


## Walks up to where this lineage began — the point of the whole design, so it
## gets a permanent button rather than being buried.
func _jump_to_root() -> void:
	if _graph.is_focused():
		_graph.clear_focus()
		_update_focus_note()
		return

	# With nobody picked out, the line followed is that of whoever the chart
	# opens on.
	var id := _graph.selected_id if _graph.selected_id != &"" else _graph.opening_id
	if id == &"":
		_graph.frame_all()
		return
	var root_id := &""
	if _mode == Mode.DOCTRINES:
		var walk := Doctrines.get_doctrine(id)
		while walk != null and walk.parent_id != &"":
			walk = Doctrines.get_doctrine(walk.parent_id)
		root_id = walk.doctrine_id if walk != null else &""
	elif _mode != Mode.PEOPLE:
		var root := GenealogyValidator.root_ancestor(id)
		if root != null:
			root_id = root.org_id
	elif _focus_house != &"":
		# Inside one house the source of the line is that house's own earliest
		# member; the world's founders are somebody else's chart. It may lie further
		# back than the chart has been taken.
		if _house_tree_source.heads_shown > 0:
			_house_tree_source.heads_shown = GameState.people.size()
			_graph.rebuild()
			_update_focus_note()
		root_id = _earliest_of(_house_tree_source.roots())
	else:
		var founder := GenealogyValidator.founder_of(id)
		if founder != null:
			root_id = founder.person_id
	if root_id != &"":
		_graph.selected_id = root_id
		_graph.center_on_node(root_id)
		_show_detail(root_id)
		_graph.queue_redraw()


func _earliest_of(ids: Array[StringName]) -> StringName:
	var best := &""
	var best_tick := 1 << 62
	for id in ids:
		var p := GameState.get_person(id)
		if p != null and p.birth_tick < best_tick:
			best_tick = p.birth_tick
			best = id
	return best


## Holding a person opens their own chart rather than selecting them: the line
## they descend from, and everyone one step off it at every generation.
func _on_node_long_pressed(id: StringName) -> void:
	if id == &"":
		return
	if _mode == Mode.PEOPLE:
		_graph.focus_on_kin(id)
	else:
		_graph.focus_on(id)
	_update_focus_note()
	_show_detail(id)


func _on_node_selected(id: StringName) -> void:
	if _results.visible:
		_close_results()
	if id == &"":
		_detail.close()
		return
	_show_detail(id)
	# The sheet comes up over the lower part of the chart, and over the very
	# card that was tapped if it was there.
	_graph.bring_into_view(id, _detail.covered())


## Somebody's own chart, from the sheet: what a long press on their card opens.
func _open_kin_chart() -> void:
	var id := _detail.subject_id
	if _mode != Mode.PEOPLE or _focus_house != &"":
		_focus_house = &""
		_spine_only = true
		_enter(Mode.PEOPLE)
	_graph.focus_on_kin(id)
	_update_focus_note()
	_show_detail(id)
	_detail.set_stage(DetailSheet.Stage.PEEK)


## Where else there is something to see of them, one step away — where there is a
## shell to take the reader there and bring them back.
func _offer_ways(actions: Array[Dictionary], id: StringName) -> void:
	if reveal_requested.get_connections().is_empty():
		return
	for way in Ways.of(id, "lineage"):
		actions.append({"text": way["text"], "call": func() -> void: reveal_requested.emit(way["focus"])})


func _show_detail(id: StringName) -> void:
	var source := _current_source()
	if not source.exists(id):
		_detail.close()
		return
	var person := GameState.get_person(id)
	var org := GameState.get_organization(id)
	var picture: Control = null
	var actions: Array[Dictionary] = []
	if person != null:
		picture = PortraitIcon.make(id, DetailSheet.PICTURE)
		if not (_graph.is_kin_focus() and _graph._kin_of == id):
			actions.append({"text": "この人の系図", "primary": true, "call": _open_kin_chart})
		if GameState.get_organization(person.house_org_id) != null:
			actions.append({"text": "家を見る", "call": _follow.bind(person.house_org_id)})
	elif org != null:
		if org.kind == Organization.OrgKind.HOUSE:
			picture = CrestIcon.make(id, 74)
			actions.append({"text": "家系図", "primary": true, "call": _open_house_tree})
		else:
			picture = GlyphIcon.make(DetailSheet.KIND_GLYPHS.get(org.kind, &"people"), Heraldry.of_org(org), 60)
		if org.is_active():
			actions.append({"text": "名を改める", "call": _on_rename_pressed})
	else:
		picture = GlyphIcon.make(&"scroll", source.colour(id), 60)
	_offer_ways(actions, id)
	_detail.present({"id": id, "title": source.title(id), "epithet": Biography.epithet_of(id) if person != null else "",
		"line": source.standing(id), "picture": picture, "kin": source.kin(id), "sections": source.sections(id),
		"actions": actions})
	_on_stage_changed(_detail.stage)
