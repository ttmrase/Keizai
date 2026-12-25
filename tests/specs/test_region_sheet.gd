extends Spec

## The map as a place to read and act from: a town opened by a finger, the
## calamity laid on it by two, the rows that lead elsewhere and the way back, and
## the world framed when it is first seen.

var _host: Node
var _shell: Control
var _map: Control


func run_in_tree(host: Node) -> void:
	_host = host
	ContentRegistry.ensure_loaded()
	SimTestHarness.fresh_world(6060)
	SimTestHarness.advance(600)
	SimClock.set_time_scale(0.0)
	Oracle.set_free_mode(false)

	# Built out of sight, as it is behind the title.
	_shell = load("res://ui/main/ObservationShell.tscn").instantiate()
	_shell.visible = false
	host.add_child(_shell)
	_shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await _frames(4)
	_map = _shell._screens["map"]
	_shell.visible = true
	await _frames(4)
	_whole_world_in_view("when it is first seen")

	await _worlds_of_every_size()
	await _open_and_read()
	await _call_down()
	await _ends_in_its_season()
	await _hands_full()
	await _overlays()
	await _back_to_the_whole()
	await _years_go_by()
	await _labels()
	await _follow_and_return()
	_shell.queue_free()
	await _frames(2)
	finish()


func _whole_world_in_view(when: String) -> void:
	var canvas: PannableCanvas = _map._canvas
	check(_map._is_whole(), "the map should be framed %s" % when)
	for id: StringName in GameState.world.settlements:
		var at := canvas.to_screen(_town(id).position * _map.MAP_SIZE)
		check(at.x > 40.0 and at.x < canvas.size.x - 40.0 and at.y > _map._controls_end() + 30.0
			and at.y < canvas.size.y - 90.0, "%s should be on the screen %s (%s)"
				% [_town(id).display_name, when, at])


func _worlds_of_every_size() -> void:
	for size: String in ["small", "large", "medium"]:
		WorldGenerator.generate(6060, {"size": size})
		SimClock.start(0)
		SimClock.set_time_scale(0.0)
		SimTestHarness.advance(400)
		_shell._news.dismiss()
		_shell._news._clear()
		await _frames(3)
		_whole_world_in_view("in a %s world" % size)
		# Hidden and made anew: framed when it is seen again.
		_shell.visible = false
		WorldGenerator.generate(6061, {"size": size})
		await _frames(2)
		_shell.visible = true
		await _frames(3)
		_whole_world_in_view("after being made out of sight, %s" % size)
	SimTestHarness.fresh_world(6060)
	SimTestHarness.advance(600)
	_shell._news.dismiss()
	_shell._news._clear()
	await _frames(3)


func _open_and_read() -> void:
	for id: StringName in GameState.world.settlements:
		_map._frame_world()
		_map._on_tapped(_town(id).position * _map.MAP_SIZE)
		await _frames(4)
		check_eq(_map._selected_id, id, "a tap on a region opens its town")
		var sheet: RegionSheet = _map._detail
		check(sheet.visible, "with its record")
		var at: float = _map._canvas.to_screen(_town(id).position * _map.MAP_SIZE).y
		check(at < sheet.position.y and at > _map._controls_end(),
			"%s should stay clear of its own record" % _town(id).display_name)
		check(sheet._hand.get_global_rect().end.y <= _map.get_global_rect().end.y + 1.0,
			"and the button that acts on it should be in sight at the lowest height")
		check(sheet._title.text == _town(id).display_name, "it should say whose record it is")
	var sheet: RegionSheet = _map._detail
	# The strip at the top raises it, by a tap or by a drag, and pulls it away.
	var tall := sheet.size.y
	_grip(sheet, 0.0)
	await _frames(3)
	check_gt(sheet.size.y, tall, "a tap on the grip should raise it")
	_grip(sheet, -600.0)
	await _frames(3)
	check_eq(sheet.height(), RegionSheet.Height.FULL, "a pull upwards should open it whole")
	check(_all_text(sheet).contains("土地の物語") and _all_text(sheet).contains("開闢より"),
		"where its lords can be read back to the first")
	_grip(sheet, 2000.0)
	await _frames(2)
	check(not sheet.visible and _map._selected_id == &"", "pulled all the way down it closes")


func _grip(sheet: RegionSheet, by: float) -> void:
	var from := sheet._head.get_global_rect().get_center()
	for step: Array in [[true, 0.0], [null, by], [false, by]]:
		var event: InputEventMouse
		if step[0] == null:
			event = InputEventMouseMotion.new()
		else:
			event = InputEventMouseButton.new()
			(event as InputEventMouseButton).button_index = MOUSE_BUTTON_LEFT
			(event as InputEventMouseButton).pressed = step[0]
		event.global_position = from + Vector2(0, float(step[1]))
		sheet._head.gui_input.emit(event)


func _call_down() -> void:
	var id: StringName = _map._order[1]
	_map._open_town(id)
	Oracle.might = 100.0
	await _frames(3)
	await _tap(_map._detail._hand)
	var hand: RegionHandSheet = _map._hand
	check(hand != null and is_instance_valid(hand.sheet), "the button should open the seven")
	await _wait_ms(320)
	check_eq(hand._cards.size(), 7, "all seven")
	var drought: Control = hand._cards[&"drought"]["card"]
	await _tap(drought)
	check_eq(hand._armed, &"drought", "one tap arms")
	check(GameState.world.active_disasters.is_empty(), "and does nothing yet")
	await _tap(drought)
	check_eq(Oracle.regional_running().size(), 1, "the second calls it down, once")
	check_eq(Oracle.regional_running()[0].target_settlement_id, id, "on the place it was opened from")
	check_near(Oracle.might, 82.0, 0.001, "for its price")
	await _wait_ms(300)
	check(not is_instance_valid(hand.sheet), "and the sheet goes")
	check(_all_text(_map._detail).contains("干魃　あと7年"), "the record should say how long: %s"
		% _all_text(_map._detail._now_box))
	check_eq(_map._regional_calamities()[0][1], 1, "the map should draw it there")
	check_eq(Array(_map._regional_calamities()[0]).count(0), 15, "and nowhere else")
	check_eq(int(_map._calamity()["kind"]), 0, "not over the world")
	check(_all_text(_map._running).contains(_town(id).display_name), "and name it in the strip")

	# Refused: said on the card, and nothing happens for being pressed.
	_map._open_hand()
	hand = _map._hand
	await _wait_ms(320)
	check(_all_text(hand._cards[&"drought"]["card"]).contains("すでに"), "it should say it is already here")
	await _tap(hand._cards[&"drought"]["card"])
	await _tap(hand._cards[&"drought"]["card"])
	check_eq(Oracle.regional_running().size(), 1, "and not be called twice")
	check(_shell._close_sheet(true), "the back button should close the seven")
	await _wait_ms(250)
	check(_map._detail.visible, "and leave the town's record")


func _overlays() -> void:
	_map._close_detail()
	for i in _map.OVERLAYS.size():
		_map._on_overlay(int(_map.OVERLAYS[i]["id"]))
		await _frames(2)
		var chip: Control = _map._chips.get_child(i)
		check(chip.size.y >= Palette.TOUCH_MIN, "an overlay button should be tall enough to hit")
	_map._on_overlay(_map.Overlay.INDUSTRY)
	var entries: Array = _map._legend_entries()
	check_gt(float(entries.size()), 1.0, "the legend of the trades should list them")
	var one: SettlementState = _town(_map._order[0])
	_map._legend.lit.emit(one.industry)
	for id: StringName in _map._order:
		var s := _town(id)
		check_eq(_map._tint_of(s).a > 0.9, s.industry == one.industry,
			"only what was picked out of the legend stays lit")
	_map._on_overlay(_map.Overlay.HOUSE)
	check_eq(_map._lit, &"", "another question starts with everything lit")


func _follow_and_return() -> void:
	var id: StringName = _map._order[2]
	_map._open_town(id, RegionSheet.Height.FULL)
	await _frames(3)
	var house := _town(id).ruling_house_id
	_map._detail.focus_requested.emit({"tab": "lineage", "org": house})
	await _frames(4)
	check_eq(_shell.current_tab(), "lineage", "the lord's house should lead to the family tree")
	_shell.go_back()
	await _frames(5)
	check_eq(_shell.current_tab(), "map", "and back should return")
	check_eq(_map._selected_id, id, "to the same town")
	check_eq(_map._detail.height(), RegionSheet.Height.FULL, "open as it was")
	_map._close_detail()
	# From a headline: the event says where.
	var e := GodPowerAPI.trigger_disaster(&"wildfire", _map._order[4], 1.0)
	_shell.reveal({"tab": "map", "event": e.event_id})
	await _frames(4)
	check_eq(_map._selected_id, _map._order[4], "an event should open the place it happened at")
	_map.focus_on({"settlement": &"nowhere", "org": &"nobody", "event": &"none"})
	check_eq(_map._selected_id, _map._order[4], "and what does not exist should be ignored")


## Closing a town's record puts the land back where the record found it, unless
## the reader has moved it.
func _back_to_the_whole() -> void:
	var south: StringName = _map._order[0]
	for id: StringName in _map._order:
		if _town(id).position.y > _town(south).position.y:
			south = id
	_map._frame_world()
	_map._open_town(south)
	await _frames(4)
	check(not _map._is_whole(), "a town in the south is slid clear of its record")
	_map._detail.set_height(RegionSheet.Height.HALF)
	await _frames(4)
	_map._close_detail()
	_whole_world_in_view("once its record is closed")
	_map._open_town(south)
	await _frames(4)
	_map._canvas.view_offset += Vector2(-90, 40)
	var left: Vector2 = _map._canvas.view_offset
	_map._close_detail()
	check_eq(_map._canvas.view_offset, left, "a map the reader has moved stays where it was put")
	_map._frame_world()


## Left open while time runs, a record grows older with its people.
func _years_go_by() -> void:
	for id: StringName in _map._order:
		_map._open_town(id)
		await _frames(2)
		for year in 5:
			SimTestHarness.advance(4)
			var lord: NotableIndividual = RegionalStanding.local_ruler(id).get("person")
			if lord == null:
				continue
			check(_all_text(_map._detail._lord_box).contains("%d歳" % lord.age_years(SimClock.current_tick)),
				"%s: the lord should be the age they are" % _town(id).display_name)
	var war := WarState.new()
	war.war_id = &"test_war"
	war.side_a = _town(_map._order[0]).controlling_org_id
	war.side_b = &"nobody"
	war.start_tick = SimClock.current_tick
	GameState.world.wars.append(war)
	_map._open_town(_map._order[0])
	check(_all_text(_map._detail._now_box).contains("1年目"), "a war should be in its first year")
	war.start_tick -= 8
	_map._on_tick(SimClock.current_tick)
	check(_all_text(_map._detail._now_box).contains("3年目"), "and then in its third: %s"
		% _all_text(_map._detail._now_box))
	GameState.world.wars.erase(war)
	_shell._news.dismiss()
	_shell._news._clear()
	_map._close_detail()


## Called down in the middle of a year, it goes from the map in the season it
## ends and not at the next new year. Nothing over one place is said to be over
## the world.
func _ends_in_its_season() -> void:
	GameState.world.active_disasters.clear()
	SimTestHarness.advance(5 - SimClock.current_tick % 4)
	var id: StringName = _map._order[1]
	_map._open_town(id)
	Oracle.might = 100.0
	check(Oracle.call_down_upon(&"wildfire", id), "calling a fire")
	_map._refresh()
	_shell.show_tab("god")
	await _frames(3)
	var panel: Node = _shell._screens["god"]
	var said := _all_text(panel)
	check(not said.contains("進行中") and not said.contains("続いている"),
		"the god's own panel speaks of the world, where nothing is running")
	_shell.show_tab("map")
	await _frames(3)
	for t in ContentRegistry.get_disaster(&"wildfire").duration_ticks:
		SimTestHarness.advance(1)
		var running := not Oracle.regional_running().is_empty()
		check_eq(_all_text(_map._running).contains("大火"), running, "the strip should keep up")
		check_eq(_all_text(_map._detail._now_box).contains("大火"), running, "and the record")
	check(Oracle.regional_running().is_empty(), "the fire should be out")


## With both hands full it is said once, and the cards go on saying what they do.
func _hands_full() -> void:
	Oracle.might = 100.0
	Oracle.call_down_upon(&"drought", _map._order[1])
	Oracle.call_down_upon(&"plague", _map._order[1])
	_map._open_town(_map._order[3])
	_map._open_hand()
	var hand: RegionHandSheet = _map._hand
	await _wait_ms(320)
	check_eq(_all_text(hand.sheet).count("ふさがっている"), 1, "the reason should be given once")
	check(_all_text(hand._cards[&"wildfire"]["card"]).contains(RegionHandSheet.LINES[&"wildfire"]),
		"and a card still say what it does")
	hand.press(&"wildfire")
	hand.press(&"wildfire")
	check_eq(Oracle.regional_running().size(), 2, "though it cannot be called")
	hand.sheet.close()
	GameState.world.active_disasters.clear()
	await _wait_ms(300)


## The label of something that has happened opens the town it stands over.
func _labels() -> void:
	_map._frame_world()
	var id: StringName = _map._order[2]
	_map._pings.clear()
	_map._pings.append({"at": _town(id).position, "age": 0.5, "label": "合戦",
		"colour": Palette.DANGER, "glyph": &"swords", "big": true})
	_map._canvas.queue_redraw()
	# Headless, nothing is drawn unless asked for.
	_map._place_tags(_map._canvas.get_theme_default_font(), _map._canvas.view_zoom)
	check_eq(_map._tags.size(), 1, "one label should stand")
	var tab: Rect2 = _map._tags[0]["tab"]
	_map._on_tapped(_map._canvas.to_world(tab.position + Vector2(4, 2)))
	await _frames(3)
	check_eq(_map._selected_id, id, "and lead to its town")
	_map._pings.clear()
	_map._close_detail()


# ------------------------------------------------------------------- helpers

func _town(id: StringName) -> SettlementState:
	return GameState.world.settlements[id]


func _all_text(node: Node) -> String:
	var out := ""
	for label: Node in node.find_children("*", "Label", true, false):
		out += (label as Label).text + "\n"
	return out


func _tap(control: Control) -> void:
	var at := control.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		click.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		click.position = at
		click.global_position = at
		_host.get_viewport().push_input(click, true)
		await _frames(2)


func _frames(count: int) -> void:
	for i in count:
		await _host.get_tree().process_frame


func _wait_ms(ms: int) -> void:
	var until := Time.get_ticks_msec() + ms
	while Time.get_ticks_msec() < until:
		await _host.get_tree().process_frame
