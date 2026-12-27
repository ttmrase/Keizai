extends Node

## Boots a world, runs it forward far enough to have a history, then captures
## each screen. Development tooling for looking at the UI without a device.
##
##   xvfb-run -a godot --path . res://tools/Screenshot.tscn -- --out=/tmp/shots
##
## --phone draws it as a phone would show it: a tall window with the status and
## navigation bars floating over the game, and the game keeping clear of them.
## Run it as
##   xvfb-run -a --server-args="-screen 0 720x1600x24" godot --path . \
##     --resolution 720x1600 res://tools/Screenshot.tscn -- --phone --out=/tmp/shots
##
## --only=lineage draws the 系譜 tab and nothing else, for working on it;
## --only=chronicle draws the chronicle and the 年表 and nothing else;
## --only=economy the roads, the 交易 colouring and what a town lives by.
## --only=watch draws those being watched, the farewells and their list.
## --only=views draws 関係, 勢力 and 事件.
## --only=land who held a place, wherever that is told.
## --only=told draws where deeds are told of afterwards: farewells, an age, the book.
## --only=tour draws every tab once or twice, for looking at another world:
##   --size=small|medium|large --seed= --ticks= make it, and --ticks=0 is one
##   nobody has watched yet;
## --only=trouble the same over a world with a war, monsters, calamities on two
##   places, five watched and an oath running, and the map measured in it;
## --only=first draws what a newcomer is shown: the title, the guide and the help;
## --only=cost draws nothing: it counts how often each thing is redrawn a second.
##
## --cache keeps the fast-forwarded world between runs, so looking at a change
## to a screen does not mean waiting for six centuries again.

const CACHE_SLOT := 9
## How much of the run is always played out, cache or not, so the things only
## the screens remember (who has been rising) have something in them.
const WARM_TICKS := 320
## The bars a phone keeps over the game, in screen units: status above,
## navigation below.
const PHONE_MARGINS := Vector4(0, 46, 0, 62)

var _out_dir := "/tmp/keizai-shots"
var _ticks := 1600
var _seed := 20260908
var _phone := false
var _cache := false
var _only := ""
var _size := "medium"


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.split("=")[1]
		elif arg.begins_with("--ticks="):
			_ticks = int(arg.split("=")[1])
		elif arg.begins_with("--seed="):
			_seed = int(arg.split("=")[1])
		elif arg.begins_with("--only="):
			_only = arg.split("=")[1]
		elif arg.begins_with("--size="):
			_size = arg.split("=")[1]
		elif arg == "--phone":
			_phone = true
		elif arg == "--cache":
			_cache = true
	DirAccess.make_dir_recursive_absolute(_out_dir)

	ContentRegistry.ensure_loaded()
	Oracle.use_annals("%s/annals.cfg" % _out_dir)
	DirAccess.remove_absolute("%s/annals.cfg" % _out_dir)
	# The power screen remembers what it was shown; here nothing is shown while
	# the world runs ahead, so it is fed directly.
	EventBus.power_recalculated.connect(func(tick: int): PowerHistory.sample(tick))
	_run_world()
	SimClock.set_time_scale(0.0)
	if not _only in ["tour", "first"]:
		_foretell()

	if _phone:
		SafeArea.pretend = PHONE_MARGINS
	var margins := SafeArea.margins(get_viewport())
	var frame := Control.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.draw.connect(_draw_backdrop.bind(frame, margins))
	add_child(frame)
	var host := Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	SafeArea.inset(host, margins)
	frame.add_child(host)

	var shell: Control = preload("res://ui/main/ObservationShell.tscn").instantiate()
	shell.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.add_child(shell)
	if _phone:
		var bars := Control.new()
		bars.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bars.z_index = 100
		bars.draw.connect(_draw_phone_bars.bind(bars, margins))
		frame.add_child(bars)
	await get_tree().process_frame
	await get_tree().process_frame

	if _only == "lineage":
		await _capture_lineage(shell)
		await _capture_uji(shell)
		await _capture_portraits(shell)
		await _capture_greats(shell)
		await _capture_offices_quarrels_doctrines(shell)
		await _capture_sheets(shell)
		print("captured to %s" % _out_dir)
		get_tree().quit(0)
		return
	if _only == "chronicle":
		await _capture_chronicle(shell)
		print("captured to %s" % _out_dir)
		get_tree().quit(0)
		return

	if _only == "first":
		var opening := TitleScreen.new()
		frame.add_child(opening)
		opening.set_safe_margins(margins)
		await _wait_frames(40)
		await _capture("%s/title_menu.png" % _out_dir)
		await _capture_guide(opening, margins)
		opening.queue_free()
		await _capture_help(shell)
		print("captured to %s" % _out_dir)
		get_tree().quit(0)
		return
	if _only in ["tour", "trouble", "cost"]:
		if _only == "trouble":
			await _bring_trouble(shell)
		if _only == "cost":
			await _count_redraws(shell)
		else:
			await _capture_tour(shell, "trouble_%s" % _size if _only == "trouble" else "tour_%s_%d" % [_size, _ticks])
		print("captured to %s" % _out_dir)
		get_tree().quit(0)
		return

	if _only == "economy":
		await _capture_economy(shell)
		print("captured to %s" % _out_dir)
		get_tree().quit(0)
		return
	if _only == "deeds":
		await _capture_deeds(shell)
		print("captured to %s" % _out_dir)
		get_tree().quit(0)
		return
	if _only == "land":
		await _capture_land(shell)
		print("captured to %s" % _out_dir)
		get_tree().quit(0)
		return
	if _only == "told":
		await _capture_told(shell)
		print("captured to %s" % _out_dir)
		get_tree().quit(0)
		return
	if _only == "watch":
		await _capture_watch(shell)
		print("captured to %s" % _out_dir)
		get_tree().quit(0)
		return
	if _only == "views":
		await _capture_views(shell)
		await _capture_war(shell)
		print("captured to %s" % _out_dir)
		get_tree().quit(0)
		return

	# The title over everything, and the first card of the guide.
	var title := TitleScreen.new()
	frame.add_child(title)
	title.set_safe_margins(margins)
	for i in 40:
		await get_tree().process_frame
	await _capture("%s/title.png" % _out_dir)
	await _capture_guide(title, margins)
	title.queue_free()
	await _settle()

	for tab in shell.TABS:
		shell.show_tab(tab["id"])
		await _settle()
		await _capture("%s/%s.png" % [_out_dir, tab["id"]])

	# The oracle: the offers, the record of feats, and the chronicle as a book.
	shell.show_tab("god")
	await _settle()
	var god: Control = shell._screens["god"]
	await _capture_god(god)
	# The legend for a screen, and the light a fulfilled prophecy is given.
	shell.show_tab("map")
	await _settle()
	shell.show_help()
	for i in 20:
		await get_tree().process_frame
	await _capture("%s/help_map.png" % _out_dir)
	shell.show_help()
	await _settle()
	shell._fx.wash(Palette.ACCENT, 0.3, 1.0)
	shell._fx.burst(Palette.ACCENT, &"sun")
	shell._fx.rise("神威 +64", Palette.ACCENT, shell._status.might_anchor())
	for i in 9:
		await get_tree().process_frame
	await _capture("%s/fx_burst.png" % _out_dir)
	for i in 60:
		await get_tree().process_frame
	shell._fx.caption("第13章　600〜650年　閉幕", "黄昏の時代")
	for i in 30:
		await get_tree().process_frame
	await _capture("%s/fx_caption.png" % _out_dir)
	for i in 100:
		await get_tree().process_frame
	shell._fx.wash(Palette.DANGER, 0.3, 0.9)
	shell._fx.omen(&"plague", Palette.DANGER)
	for i in 14:
		await get_tree().process_frame
	await _capture("%s/fx_omen.png" % _out_dir)
	for i in 50:
		await get_tree().process_frame

	await _capture_chronicle(shell)

	# Following the chronicle to whoever it names: the latest house split,
	# opened in the tree on the new branch, and the latest death, on the person.
	for kind in [HistoryEvent.EventType.SCHISM, HistoryEvent.EventType.DEATH]:
		for i in range(HistoryLog.buffer.size() - 1, -1, -1):
			var e: HistoryEvent = HistoryLog.buffer[i]
			if e.event_type == kind and NewsFeed.subject_of(e) != &"" \
					and not Retainers.is_service_household_event(e):
				shell.reveal(NewsFeed.subject_of(e))
				break
		for f in 6:
			await get_tree().process_frame
		await _settle_portraits(shell._screens["lineage"]._graph)
		await _capture("%s/reveal_%s.png" % [_out_dir,
			"branch" if kind == HistoryEvent.EventType.SCHISM else "person"])

	# The news reaching the reader: a headline in the bar, then a rupture.
	shell._on_dock("map")
	await _settle()
	var news: NewsFeed = shell._news
	GodPowerAPI.trigger_disaster(&"plague", &"", 1.0)
	for e in HistoryLog.buffer.slice(maxi(0, HistoryLog.buffer.size() - 400)):
		if NewsFeed.classify(e)["weight"] == NewsFeed.Weight.NOTABLE \
				and e.event_type != HistoryEvent.EventType.DISASTER_OCCURRED:
			shell._news_bar.push(NewsFeed.classify(e))
			break
	for i in 30:
		await get_tree().process_frame
	await _capture("%s/news_bar.png" % _out_dir)
	var rupture := HistoryEvent.new()
	rupture.event_type = HistoryEvent.EventType.INCIDENT
	rupture.tick = SimClock.current_tick
	rupture.payload = {"incident_kind": "capital_seizure"}
	rupture.description = "門前会議がウド森を制圧した。門は内から開かれ、誰も血を流さずに国の主が替わった。"
	var item := NewsFeed.classify(rupture)
	item["paused"] = true
	news._show_banner(item)
	for i in 20:
		await get_tree().process_frame
	var fall := HistoryEvent.new()
	fall.event_type = HistoryEvent.EventType.POWER_TRANSFER
	fall.tick = SimClock.current_tick
	fall.payload = {"regime_change": true}
	fall.description = "開かれた神権評議制は倒れ、中央集権的な軍事評議制が国を継いだ。"
	news._follow_up(NewsFeed.classify(fall))
	for i in 6:
		await get_tree().process_frame
	await _capture("%s/news_banner.png" % _out_dir)
	news._close_banner(0.0)
	news._clear()
	await _settle()
	for p: Dictionary in Oracle.record.slice(-2):
		news._on_prophecy(p)
		for i in 40:
			await get_tree().process_frame
		await _capture("%s/news_prophecy%s.png" % [_out_dir, "" if p["state"] == "fulfilled" else "_broken"])
		news._close_banner(0.0)
		news._clear()
		await _settle()

	await _capture_lineage(shell)

	# The relations field, with a house picked out so the sheet is showing.
	shell.show_tab("relations")
	await _settle()
	var relations: Control = shell._screens["relations"]
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.NOBLE and relations._spots.has(house.org_id):
			relations._on_tapped(relations._spots[house.org_id])
			break
	await _settle()
	await _capture("%s/relations.png" % _out_dir)

	# The other questions the map can answer, and a calamity across it.
	shell.show_tab("map")
	await _settle()
	var atlas: Control = shell._screens["map"]
	atlas._on_overlay(1)
	await _settle()
	await _capture("%s/map_faith.png" % _out_dir)
	atlas._on_overlay(3)
	# Dice of the tool's own, always thrown the same, so that two runs can be compared.
	var dice := RandomNumberGenerator.new()
	dice.seed = 1
	for id in GameState.world.settlements:
		GameState.world.settlements[id].unrest = dice.randf_range(0.2, 0.95)
	atlas._refresh()
	await _settle()
	await _capture("%s/map_unrest.png" % _out_dir)
	atlas._on_overlay(0)
	GodPowerAPI.trigger_disaster(&"drought", &"", 1.3)
	atlas._refresh()
	for i in 20:
		await get_tree().process_frame
	await _capture("%s/map_drought.png" % _out_dir)

	# A settlement selected on the map, so the detail sheet is visible.
	shell.show_tab("map")
	await _settle()
	var map: Control = shell._screens["map"]
	for id in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		map._on_tapped(s.position * map.MAP_SIZE)
		break
	await _settle()
	await _capture("%s/map_detail.png" % _out_dir)

	await _capture_region(map)
	await _capture_shell(shell)
	await _capture_uji(shell)
	await _capture_portraits(shell)
	await _capture_greats(shell)
	await _capture_offices_quarrels_doctrines(shell)
	await _capture_sagas(shell)
	await _capture_views(shell)
	await _capture_sheets(shell)
	await _capture_watch(shell)
	await _capture_war(shell)
	# While it is still the usual world: 交易 makes one of its own.
	await _capture_land(shell)
	await _capture_economy(shell)
	await _capture_deeds(shell)
	await _capture_worlds(shell, frame, margins)
	# Last, for it runs the usual world on by a hundred and fifty years.
	_run_world()
	SimClock.set_time_scale(0.0)
	_foretell()
	await _capture_told(shell)

	print("captured to %s" % _out_dir)
	get_tree().quit(0)


## The chronicle: its turning points and the whole record, a year unfolded, one
## family followed, what an event came out of, the 年表 from a distance and close
## to, each of its graphs, the 年表 of a save from before there were any, and the
## history book.
func _capture_chronicle(shell: Control) -> void:
	shell.show_tab("chronicle")
	await _settle()
	var page: Control = shell._screens["chronicle"]
	await _capture("%s/chronicle_turning.png" % _out_dir)
	page._on_kind(&"strife")
	await _settle()
	await _capture("%s/chronicle_strife.png" % _out_dir)
	page._on_kind(&"strife")
	page._shown = 400
	page._rebuild()
	await _settle()
	page._scroll.scroll_vertical = 100000
	await _settle()
	await _capture("%s/chronicle_first_day.png" % _out_dir)
	page.open_mode(&"all")
	await _settle()
	await _capture("%s/chronicle_all.png" % _out_dir)
	for row: Dictionary in ChroniclePage.read({}, 40)["rows"]:
		if row["row"] == "fold":
			page._toggle(row["id"])
			break
	await _settle()
	await _capture("%s/chronicle_unfolded.png" % _out_dir)
	page._shown = 6000
	page._rebuild()
	await _settle()
	page._scroll.scroll_vertical = 10000000
	await _settle()
	await _capture("%s/chronicle_year_zero.png" % _out_dir)

	# Following a headline to where it stands, long ago.
	var links := 0
	var told: HistoryEvent = null
	for e: HistoryEvent in HistoryLog.backbone:
		if ChroniclePage.is_turning(e) and CauseThread.of(e).size() > links:
			links = CauseThread.of(e).size()
			told = e
	if told != null:
		if not told.payload.has("event_name"):
			told.payload["event_name"] = "試しの名の変"      # what a named event looks like
		shell.reveal({"tab": "chronicle", "event": told.event_id})
		for i in 12:
			await get_tree().process_frame
		await _capture("%s/chronicle_followed.png" % _out_dir)
		var sheet: Sheet = page.show_causes(told)
		for i in 20:
			await get_tree().process_frame
		await _capture("%s/chronicle_causes.png" % _out_dir)
		sheet.close()
		await _settle()
	page._forget_span()

	# Narrowed to one family, which is how a house is followed.
	page._open_picker()
	for i in 20:
		await get_tree().process_frame
	await _capture("%s/chronicle_picker.png" % _out_dir)
	var followed: Organization = null
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.is_noble() and (followed == null or house.power_score > followed.power_score):
			followed = house
	if followed != null:
		page._on_house_chosen(followed.org_id)
		for i in 12:
			await get_tree().process_frame
		await _capture("%s/chronicle_house.png" % _out_dir)
		page._on_follow_button()          # back to the whole world

	page.open_mode(&"eras")
	# Of a world just loaded the record is read first, a little a frame.
	while page._next_chapter >= 0:
		await get_tree().process_frame
	await _settle()
	await _capture("%s/chronicle_eras.png" % _out_dir)
	await _capture_book(page)

	page.open_mode(&"timeline")
	for i in 8:
		await get_tree().process_frame
	await _capture("%s/timeline_all.png" % _out_dir)
	var panel: TimelinePanel = page._timeline
	for group: StringName in [&"state", &"rule", &"war", &"calamity", &"great", &"noble"]:
		var longest: Dictionary = {}
		for band in panel.canvas.bands:
			if band["group"] == group and (longest.is_empty() or Timeline._until(band) - int(band["start"])
					> Timeline._until(longest) - int(longest["start"])):
				longest = band
		if not longest.is_empty():
			panel.canvas.chosen = {}
			panel.choose(longest)
			await _settle()
			await _capture("%s/timeline_chosen_%s.png" % [_out_dir, group])
	panel.choose({})
	panel._on_span(1)
	for i in TimelineCanvas.SERIES.size():
		panel._on_series(i)
		await _settle()
		await _capture("%s/timeline_century_%s.png" % [_out_dir, TimelineCanvas.SERIES[i]["id"]])
	panel._on_series(0)
	panel.canvas.set_zoom_about(3.5, panel.canvas.size * 0.5)
	panel._on_span(2)
	await _settle()
	await _capture("%s/timeline_now.png" % _out_dir)
	# A world saved before the numbers were kept, a century after it was loaded.
	panel._on_span(0)
	var rows: Array = GameState.world.annals
	GameState.world.annals = rows.slice(-20)
	await _settle()
	panel.canvas.queue_redraw()
	await _settle()
	await _capture("%s/timeline_old_save.png" % _out_dir)
	GameState.world.annals = rows
	page.open_mode(&"turning")
	await _settle()


## 世界の書: its first page while the rest is being written, the contents, a chapter
## from the middle of history, and one of each other kind of section.
func _capture_book(page: Control) -> void:
	page._scroll.scroll_vertical = 1500
	await _settle()
	await _capture("%s/chronicle_eras_older.png" % _out_dir)
	page._scroll.scroll_vertical = 0
	var reader: BookReader = page.open_book()
	for i in 14:
		await get_tree().process_frame
	await _capture("%s/book_writing.png" % _out_dir)
	while not reader.book.is_finished():
		await get_tree().process_frame
	await _settle()
	await _capture("%s/book_cover.png" % _out_dir)
	reader.turn_to(-1)
	await _settle()
	await _capture("%s/book_contents.png" % _out_dir)
	for i in reader.book.sections.size():
		var title := String(reader.book.sections[i]["title"])
		for wanted: Array in [["第5章", "chapter"], ["列伝", "lives"], ["諸家", "houses"], ["国々", "states"],
				["因縁", "feuds"], ["神の", "god"]]:
			if title.begins_with(wanted[0]):
				reader.turn_to(i)
				await _settle()
				await _capture("%s/book_%s.png" % [_out_dir, wanted[1]])
	reader._copying.visible = true
	reader._copy_this_page()
	await _settle()
	await _capture("%s/book_copied.png" % _out_dir)
	reader.sheet.close()
	await _settle()
	var help := HelpSheet.open(page, "chronicle")
	await _settle()
	help._scroll.scroll_vertical = 100000
	await _sheet_up("help_chronicle")
	help.close()
	await _settle()


## One place read whole, the seven to lay on it — asked, armed and refused — and
## what two of them look like on the map.
func _capture_region(map: Control) -> void:
	GameState.world.active_disasters.clear()
	var might := Oracle.might
	Oracle.might = 100.0
	map._open_town(map._order[2], RegionSheet.Height.FULL)
	await _settle()
	await _capture("%s/region_full.png" % _out_dir)
	map._open_hand()
	map._hand.press(&"drought")
	for i in 14:
		await get_tree().process_frame
	await _capture("%s/region_hand.png" % _out_dir)
	map._hand.sheet.close()
	Oracle.call_down_upon(&"drought", map._order[2])
	Oracle.call_down_upon(&"wildfire", map._order[5])
	map._open_town(map._order[0])
	map._open_hand()
	for i in 14:
		await get_tree().process_frame
	await _capture("%s/region_refused.png" % _out_dir)
	map._hand.sheet.close()
	map._open_town(map._order[2], RegionSheet.Height.LOW)
	for i in 70:
		await get_tree().process_frame
	await _capture("%s/region_struck.png" % _out_dir)
	map._close_detail()
	map._frame_world()
	map._on_overlay(2)
	await _settle()
	await _capture("%s/map_struck_realm.png" % _out_dir)
	map._on_overlay(0)
	GameState.world.active_disasters.clear()
	Oracle.might = might


## 逸話, wherever one is met: the world is given a hard and then a rich century and
## a half to have some in, so this is drawn after everything else.
func _capture_deeds(shell: Control) -> void:
	# A century told in one breath is not news.
	var news: NewsFeed = shell._news
	EventBus.event_recorded.disconnect(news._on_event)
	EventBus.tick_advanced.disconnect(news._on_tick)
	GameState.world.active_disasters.clear()
	GodPowerAPI.set_monster_spawn_rate(2.4)
	GodPowerAPI.set_wood_supply_rate(2.4)
	for stretch in 12:
		if stretch % 5 == 1:
			GodPowerAPI.trigger_disaster(&"plague", &"", 1.5)
		if stretch == 7:
			GodPowerAPI.set_harvest_modifier(0.35)
		SimClock.advance_n_ticks_instant(40)
	SimClock.advance_n_ticks_instant(1)
	EventBus.event_recorded.connect(news._on_event)
	EventBus.tick_advanced.connect(news._on_tick)
	news._close_banner(0.0)
	news._clear()
	await get_tree().create_timer(5.0).timeout
	shell.show_tab("chronicle")
	await _settle()
	var page: Control = shell._screens["chronicle"]
	page.open_mode(&"all")
	page._on_kind(&"deeds")
	await _settle()
	await _capture("%s/deeds_chronicle.png" % _out_dir)
	page._scroll.scroll_vertical = 1400
	await _settle()
	await _capture("%s/deeds_chronicle_2.png" % _out_dir)
	page.open_mode(&"turning")
	await _settle()
	await _capture("%s/deeds_turning.png" % _out_dir)
	page._on_kind(&"deeds")

	# The place with the most to tell, and the map it is on.
	shell._on_dock("map")
	await _settle()
	var map: Control = shell._screens["map"]
	map._close_detail()
	map._frame_world()
	await _settle()
	await _capture("%s/deeds_map.png" % _out_dir)
	var place := &""
	var most := -1
	for id: StringName in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		var tales := s.landmarks.size() * 4 + mini(3, LandRecord.losses_of(id).size()) + (2 if not s.beast.is_empty() else 0)
		if tales > most:
			most = tales
			place = id
	map._open_town(place, RegionSheet.Height.FULL)
	await _settle()
	await _capture("%s/deeds_region.png" % _out_dir)
	map._detail._scroll.scroll_vertical = 100000
	await _settle()
	await _capture("%s/deeds_region_foot.png" % _out_dir)
	for id: StringName in GameState.world.settlements:
		if LandRecord.losses_of(id).size() > LandRecord.losses_of(place).size():
			place = id
	map._open_town(place, RegionSheet.Height.FULL)
	await _settle()
	await _capture("%s/deeds_region_losses.png" % _out_dir)
	map._detail._scroll.scroll_vertical = 100000
	await _settle()
	await _capture("%s/deeds_region_losses_foot.png" % _out_dir)
	map._close_detail()

	# Whoever killed something, and a house that stands on what its people did.
	shell._on_dock("lineage")
	await _settle()
	var lineage: Control = shell._screens["lineage"]
	var hunter := &""
	for e in HistoryLog.buffer:
		if e.event_type == HistoryEvent.EventType.DEED and String(e.payload.get("outcome", "")) == "slain":
			hunter = e.subject_person_id
	var house := &""
	for h in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if h.is_noble() and not HouseRank._deed_ground(h, SimClock.current_tick).is_empty():
			house = h.org_id
	for entry: Array in [["hunter", hunter, &"career"], ["house", house, &"rank"]]:
		if entry[1] == &"":
			continue
		lineage.reveal(entry[1])
		lineage._detail.set_stage(DetailSheet.Stage.FULL)
		await _settle()
		await _settle_portraits(lineage._graph)
		await _capture("%s/deeds_%s.png" % [_out_dir, entry[0]])
		for section: Dictionary in lineage._detail._sections:
			if section["id"] == entry[2]:
				lineage._detail.set_chip(section["id"])
				await _settle()
				await _capture("%s/deeds_%s_%s.png" % [_out_dir, entry[0], entry[2]])
	lineage._detail.close()

	# The marks, large and at the size of a line.
	var sheet := ColorRect.new()
	sheet.color = Palette.PANEL
	sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	sheet.z_index = 200
	sheet.draw.connect(func():
		var marks := [&"beast", &"ruin", &"granary", &"granary_shut", &"vigil", &"leaving", &"bridge", &"levee", &"tower"]
		for i in marks.size():
			var at := Vector2(120 + 220 * (i % 3), 260 + 240 * int(i / 3.0))
			Glyph.draw(sheet, marks[i], at, 130, Palette.ACCENT)
			Glyph.draw(sheet, marks[i], at + Vector2(100, 40), 20, Palette.TEXT))
	add_child(sheet)
	await _settle()
	await _capture("%s/deeds_glyphs.png" % _out_dir)
	sheet.queue_free()
	await _capture_foretold(shell)


## 討伐, 普請 and 飢饉: on offer, running, and told once they are settled. The world
## goes on under hard times until there is one of each.
func _capture_foretold(shell: Control) -> void:
	var kinds: Array[String] = [ProphecyBook.HUNT, ProphecyBook.BUILD, ProphecyBook.HUNGER]
	var news: NewsFeed = shell._news
	EventBus.event_recorded.disconnect(news._on_event)
	EventBus.tick_advanced.disconnect(news._on_tick)
	Oracle.prophecy_resolved.disconnect(news._on_prophecy)
	Oracle.prophecy_nearing.disconnect(news._on_prophecy_nearing)
	Oracle.prophecy_pressing.disconnect(news._on_prophecy_pressing)
	Oracle.prophecies.clear()
	Oracle.record.clear()
	Oracle.chain = 2
	# Enough monsters for beasts, and not so many that every road is shut.
	GodPowerAPI.set_monster_spawn_rate(1.8)
	GodPowerAPI.set_ore_supply_rate(3.0)
	GodPowerAPI.set_wood_supply_rate(3.0)
	var there: Array[Dictionary] = []
	for year in 160:
		there.assign(kinds.map(func(kind: String) -> Dictionary: return _offer(kind)).filter(
			func(offer: Dictionary) -> bool: return not offer.is_empty()))
		# All three at once if that can be had, or else 飢饉, the rarest, and another.
		if there.size() == kinds.size() or year > 120 and there.size() > 1 and there.back()["kind"] == ProphecyBook.HUNGER:
			break
		# Hunger is neither always there nor never.
		GodPowerAPI.set_harvest_modifier(0.3 if year % 40 < 20 else 0.9)
		SimClock.advance_n_ticks_instant(SimConfig.TICKS_PER_YEAR)
	Oracle.might = 140.0
	Oracle.offers = there.duplicate(true)
	Oracle.offers_tick = SimClock.current_tick
	shell.show_tab("god")
	var god: Control = shell._screens["god"]
	god.open_page(god.ORACLE)
	# The years just gone by put their captions over everything.
	await get_tree().create_timer(5.0).timeout
	god._open_offers()
	await _sheet_up("foretold_offers")
	for i in Oracle.offers.size():
		var terms := ProphecyBook.terms(Oracle.offers[i], SimClock.current_tick)
		god._choose(i, ProphecyBook.Term.QUICK if terms.has(ProphecyBook.Term.QUICK) else ProphecyBook.Term.PLAIN)
		await _sheet_up("foretold_offer_%s" % Oracle.offers[i]["kind"])
	god._sheet.close()
	await _settle()
	for offer in there:
		_spoken(offer, offer["kind"] == ProphecyBook.BUILD, SimClock.current_tick)
	Oracle.offers.clear()
	god._sync()
	await _settle()
	await _capture("%s/foretold_running.png" % _out_dir)
	god.open_page(god.DIALS)
	await _settle()
	await _capture("%s/foretold_strip.png" % _out_dir)
	# The same hunt after the beast was driven off under a call: nobody follows it.
	for p: Dictionary in Oracle.prophecies:
		if p["kind"] == ProphecyBook.HUNT:
			var beast := ProphecyBook.place_of(p).beast
			beast["called"] = true
			god.open_page(god.ORACLE)
			god._sync()
			await _settle()
			await _capture("%s/foretold_left_alone.png" % _out_dir)
			beast["called"] = false
	# A work is seldom there beside the other two: the years go on until one is.
	GodPowerAPI.set_harvest_modifier(1.0)
	for year in 80:
		var work := _offer(ProphecyBook.BUILD)
		if there.any(func(offer: Dictionary) -> bool: return offer["kind"] == ProphecyBook.BUILD):
			break
		if work.is_empty() or Oracle.prophecies.size() >= Oracle.MAX_ACTIVE:
			SimClock.advance_n_ticks_instant(SimConfig.TICKS_PER_YEAR)
			continue
		await get_tree().create_timer(5.0).timeout
		Oracle.offers = [work]
		Oracle.offers_tick = SimClock.current_tick
		god.open_page(god.ORACLE)
		god._open_offers()
		god._choose(0, ProphecyBook.Term.PLAIN)
		await _sheet_up("foretold_offer_build")
		god._sheet.close()
		_spoken(work, true, SimClock.current_tick)
		god._sync()
		await _settle()
		await _capture("%s/foretold_running_build.png" % _out_dir)
		break
	var told := {}
	for year in 240:
		for kind in kinds:
			if Oracle.prophecies.size() < Oracle.MAX_ACTIVE \
					and not Oracle.prophecies.any(func(p: Dictionary) -> bool: return p["kind"] == kind):
				Oracle.offers = [_offer(kind)]
				var quick: bool = not Oracle.offers[0].is_empty() \
					and ProphecyBook.terms(Oracle.offers[0], SimClock.current_tick).has(ProphecyBook.Term.QUICK)
				if not Oracle.offers[0].is_empty():
					Oracle.declare(0, false, ProphecyBook.Term.QUICK if quick and year % 2 == 0 else ProphecyBook.Term.PLAIN)
		GodPowerAPI.set_harvest_modifier(0.3 if year % 40 < 20 else 0.9)
		SimClock.advance_n_ticks_instant(SimConfig.TICKS_PER_YEAR)
		for p: Dictionary in Oracle.record:
			var key := "%s_%s" % [p["kind"], p["state"]]
			if not told.has(key) or ProphecyTale.ended_the_run(p) and not ProphecyTale.ended_the_run(told[key]):
				told[key] = p
		if told.size() == 2 * kinds.size() and year > 60:
			break
	Oracle.prophecies.clear()
	Oracle.offers.clear()
	Oracle.record.assign(told.values())
	god.open_page(god.ORACLE)
	# The years just told put their captions over everything.
	await get_tree().create_timer(5.0).timeout
	for key: String in told:
		god._open_tale(told[key])
		await _sheet_up("foretold_tale_%s" % key)
		god._sheet.close()
		await _settle()
	god._put_up(ProphecySheets.open_book(god))
	await _sheet_up("foretold_book")
	god._sheet.close()
	await _work_by_hand(god)
	EventBus.event_recorded.connect(news._on_event)
	EventBus.tick_advanced.connect(news._on_tick)
	Oracle.prophecy_resolved.connect(news._on_prophecy)
	Oracle.prophecy_nearing.connect(news._on_prophecy_nearing)
	Oracle.prophecy_pressing.connect(news._on_prophecy_pressing)
	news._clear()
	# What the bar was showing is let go by first.
	await get_tree().create_timer(6.0).timeout
	for p: Dictionary in told.values():
		if ProphecyTale.ended_the_run(p):
			news._on_prophecy(p)
			await _wait_frames(30)
			await _capture("%s/foretold_news.png" % _out_dir)
			break


## A work that waits for the god: no stone or timber is to be had for it.
func _work_by_hand(god: Control) -> void:
	GodPowerAPI.set_harvest_modifier(1.0)
	GodPowerAPI.set_monster_spawn_rate(1.0)
	GodPowerAPI.set_ore_supply_rate(0.0)
	GodPowerAPI.set_wood_supply_rate(0.0)
	for year in 60:
		SimClock.advance_n_ticks_instant(SimConfig.TICKS_PER_YEAR)
		var p := _offer(ProphecyBook.BUILD)
		if p.is_empty() or not Levers.only_by_hand(p):
			continue
		await get_tree().create_timer(5.0).timeout
		Oracle.offers = [p]
		Oracle.offers_tick = SimClock.current_tick
		god._open_offers()
		god._choose(0, ProphecyBook.Term.PLAIN)
		await _sheet_up("foretold_offer_build_by_hand")
		god._sheet.close()
		Oracle.offers.clear()
		return


## The land of a family that ended, wherever it is told who has it now: the place
## itself, the tombstone, the chronicle, the story of two houses and the book.
func _capture_land(shell: Control) -> void:
	shell._on_dock("map")
	await _settle()
	var sheet: RegionSheet = shell._screens["map"]._detail
	var place := &""
	for id: StringName in GameState.world.settlements:
		if place == &"" or LandRecord.lords_of(id).filter(func(l: Dictionary) -> bool: return l["how"] == "escheat").size() \
				> LandRecord.lords_of(place).filter(func(l: Dictionary) -> bool: return l["how"] == "escheat").size():
			place = id
	shell._screens["map"]._open_town(place, RegionSheet.Height.FULL)
	sheet._unfolded = ["lords"] as Array[String]
	sheet._stale = true
	sheet.refresh()
	for i in 4:
		sheet._scroll.scroll_vertical = i * 900
		await _settle()
		await _capture("%s/land_place_%d.png" % [_out_dir, i])
	shell._screens["map"]._close_detail()

	for farewell in Farewells.all():
		if (Farewells.read(farewell)["after"] as Array).any(func(one: Dictionary) -> bool: return one.has("focus")):
			var stone := FarewellSheet.open(shell, farewell)
			await _settle()
			await _capture("%s/land_tombstone.png" % _out_dir)
			stone.close()
			await _settle()
			break

	for i in range(HistoryLog.backbone.size() - 1, -1, -1):
		var e := HistoryLog.backbone[i]
		if not bool(e.payload.get("escheat", false)):
			continue
		shell.reveal({"tab": "chronicle", "event": e.event_id})
		await _settle()
		await _settle()
		await _capture("%s/land_entry.png" % _out_dir)
		for open in get_tree().get_nodes_in_group(Sheet.GROUP):
			(open as Sheet).close()
		for chip: StringName in [&"about", &"career"]:
			shell.reveal({"tab": "lineage", "org": e.subject_org_id, "chip": chip, "stage": DetailSheet.Stage.FULL})
			await _settle()
			await _capture("%s/land_taker_%s.png" % [_out_dir, chip])
		break

	var pair: Array = Sagas.longest(1)[0]
	shell._on_dock("relations")
	await _settle()
	var story := SagaSheet.open(shell._screens["relations"], pair[0], pair[1])
	await _settle()
	await _settle()
	await _capture("%s/land_story.png" % _out_dir)
	story.close()

	shell._on_dock("chronicle")
	await _settle()
	var reader: BookReader = shell._screens["chronicle"].open_book()
	while not reader.book.is_finished():
		await get_tree().process_frame
	for i in reader.book.sections.size():
		if reader.book.sections[i]["title"] == "地誌":
			reader.turn_to(i)
			await _settle()
			await _capture("%s/land_book.png" % _out_dir)
			reader.sheet._scroll.scroll_vertical = 1200
			await _settle()
			await _capture("%s/land_book_2.png" % _out_dir)
	reader.sheet.close()


## A god part-way through its work: an oath kept, another broken, and two
## prophecies running. The world itself is left as it was found, so that every
## other screen is the same from run to run: the years are set back rather than
## lived, and what the stories tell of the world is what really happened in them.
func _foretell() -> void:
	var tick := SimClock.current_tick
	Oracle.might = 150.0
	for i in range(HistoryLog.backbone.size() - 1, -1, -1):
		var e := HistoryLog.backbone[i]
		var split := GameState.get_organization(StringName((e.payload.get("organization", {}) as Dictionary)
			.get("parent_org_id", "")))
		if e.event_type == HistoryEvent.EventType.SCHISM and split != null and split.is_active() \
				and split.kind in [Organization.OrgKind.GUILD, Organization.OrgKind.FACTION]:
			var kept := _spoken(ProphecyBook._make(ProphecyBook.BRANCH, String(split.org_id), split.formal_name(),
				0.0, tick, 40, 40, "40年のうちに、%sが割れて新たな一派が生まれる" % split.formal_name(),
				"境遇が急に変わると、組織の中の考えが割れる"), true, e.tick - 74)
			kept["acts"] = [{"tick": e.tick - 70, "kind": Levers.DIAL, "id": "monster", "from": 100, "to": 220},
				{"tick": e.tick - 22, "kind": Levers.CALAMITY, "id": "monster_incursion", "place": ""}]
			kept["trail"] = [22, 25, 31, 44, 52, 58, 71, 80, 88, 95]
			kept["by_event"] = String(e.event_id)
			Oracle.chain = 2
			Oracle._resolve(kept, true, e.tick)
			break
	# These two are made by hand, for a world does not always offer them.
	var ruling := ProphecyBook._ruling_house()
	var hopeful: Organization = PowerCalculator.ranked(Organization.OrgKind.HOUSE).filter(
		func(house: Organization) -> bool: return house.is_noble() and house.org_id != ruling)[0]
	var realm := HouseRank.dominant_realm()
	var broken := _spoken(ProphecyBook._make(ProphecyBook.THRONE, String(hopeful.org_id), hopeful.formal_name(), 0.0,
		tick, 60, 60, "60年のうちに、%sの者が%sの座に就く" % [hopeful.formal_name(), realm.leadership_title],
		"国の長を決めるのは人の側。家が力と家格を増し、いまの長の家が揺らげば道が開く"), true, tick - 36 * 4)
	broken["acts"] = [{"tick": tick - 120, "kind": Levers.CALAMITY, "id": "drought", "place": ""},
		{"tick": tick - 60, "kind": Levers.DIAL, "id": "harvest", "from": 100, "to": 40},
		{"tick": tick - 20, "kind": Levers.DIAL, "id": "harvest", "from": 40, "to": 120}]
	broken["deadline"] = tick
	Oracle._resolve(broken, false, tick)
	Oracle.might = 118.0
	Oracle.chain = 3
	# After a rupture the next has to wait and none is offered: then whatever the
	# oracle does offer in this world, so that the page still has its sworn prophecy.
	var wager := _offer(ProphecyBook.INCIDENT, String(Incidents.KIND_UPRISING))
	if wager.is_empty():
		var table := Oracle.current_offers()
		wager = table[0]
		for offer in table:
			if Oracle.oath_refused(offer).is_empty():
				wager = offer
				break
		Oracle.offers.erase(wager)
	_spoken(wager, true, tick - 48)["trail"] = [0, 0, 0, 0]
	var second: Organization = PowerCalculator.ranked(-1)[1]
	_spoken(ProphecyBook._make(ProphecyBook.HEGEMONY, String(second.org_id), second.formal_name(), 0.0, tick, 30, 60,
		"30年のうちに、%sが世で最も力ある組織となる" % second.formal_name(), ProphecyBook._hegemony_hint(second)),
		false, tick - 102)
	Oracle.current_offers()


## An offer of a kind, about `target` if one is named.
func _offer(kind: String, target := "") -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var offer := ProphecyBook._candidate(kind, rng, SimClock.current_tick)
	for attempt in 40:
		if target.is_empty() or String(offer.get("target", "")) == target:
			break
		offer = ProphecyBook._candidate(kind, rng, SimClock.current_tick)
	return offer


## One prophecy, spoken as if at `at`. The oath is put on it by hand: how near the
## thing stands today, which may refuse one, says nothing about how it stood then.
func _spoken(offer: Dictionary, sworn: bool, at: int) -> Dictionary:
	Oracle.offers.push_front(offer)
	if not Oracle.declare(0):
		push_error("screenshot: could not speak %s" % offer)
	var p: Dictionary = Oracle.prophecies.back()
	p["sworn"] = sworn
	p["stake"] = ProphecyBook.stake_of(p) if sworn else 0
	p["deadline"] = int(p["deadline"]) - (int(p["declared"]) - at)
	p["declared"] = at
	return p


## The god's desk, page by page, and the sheets that open from it.
func _capture_god(god: Control) -> void:
	god._open_offers()
	await _sheet_up("oracle_offers")
	god._choose(0, ProphecyBook.Term.PLAIN)
	await _sheet_up("oracle_offer_open")
	for i in Oracle.offers.size():
		if ProphecyBook.terms(Oracle.offers[i], SimClock.current_tick).has(ProphecyBook.Term.QUICK) \
				and Oracle.oath_refused(Oracle.offers[i], ProphecyBook.Term.QUICK).is_empty():
			god._choose(i, ProphecyBook.Term.QUICK)
			break
	await _sheet_up("oracle_offer_oath")
	god._sheet.close()
	await _settle()
	god._scroll.scroll_vertical = 100000
	await _settle()
	await _capture("%s/god_bottom.png" % _out_dir)
	god._scroll.scroll_vertical = 0
	for p: Dictionary in Oracle.record.slice(-2):
		god._open_tale(p)
		await _sheet_up("god_tale%s" % ("" if p["state"] == "fulfilled" else "_broken"))
		god._sheet.close()
		await _settle()
	god._put_up(ProphecySheets.open_book(god))
	await _sheet_up("god_book")
	god._sheet.close()
	await _settle()
	god.open_page(god.DIALS)
	await _settle()
	await _capture("%s/god_dials.png" % _out_dir)
	god.open_page(god.CALAMITIES)
	await _settle()
	await _capture("%s/god_calamities.png" % _out_dir)
	# A blessing as if it were running, but not sent: every screen after this one
	# would show its news.
	var running := DisasterInstance.new()
	running.definition_id = &"mineral_strike"
	running.start_tick = SimClock.current_tick - 6
	running.duration_ticks = ContentRegistry.get_disaster(&"mineral_strike").duration_ticks
	GameState.world.active_disasters.append(running)
	god._armed = &"drought"
	god._armed_left = 3.0
	god._sync()
	for i in 4:
		await get_tree().process_frame
	await _capture("%s/god_armed.png" % _out_dir)
	god._disarm()
	GameState.world.active_disasters.erase(running)
	for i in 90:
		await get_tree().process_frame
	god.open_page(god.RECORDS)
	await _settle()
	await _capture("%s/god_settings.png" % _out_dir)
	god._put_up(FeatsSheet.open(god))
	await _sheet_up("feats")
	god._sheet.close()
	god.open_page(god.ORACLE)
	await _settle()
	var help := HelpSheet.open(god, "god")
	await _sheet_up("help_god")
	help.close()
	await _settle()


func _sheet_up(name: String) -> void:
	for i in 20:
		await get_tree().process_frame
	await _capture("%s/%s.png" % [_out_dir, name])


## What people did, told wherever they are told of: the farewell of somebody who died
## of a deed, a reign with the most done in it, the stone of a house that left something
## standing, the age that tells of a beast, the roll of reigns in the book, and a deed
## of the watched in the news bar, on the sheet and in the record.
func _capture_told(shell: Control) -> void:
	var news: NewsFeed = shell._news
	EventBus.event_recorded.disconnect(news._on_event)
	EventBus.tick_advanced.disconnect(news._on_tick)
	GameState.world.active_disasters.clear()
	GodPowerAPI.set_monster_spawn_rate(2.4)
	GodPowerAPI.set_wood_supply_rate(2.4)
	SimClock.advance_n_ticks_instant(150 * SimConfig.TICKS_PER_YEAR)
	EventBus.event_recorded.connect(news._on_event)
	EventBus.tick_advanced.connect(news._on_tick)
	news._clear()
	await get_tree().create_timer(3.0).timeout
	var best := {}               # what to show -> [how well it shows it, the farewell]
	var fell: Array = DeedTales.all().filter(DeedTales.is_death).map(func(e: HistoryEvent) -> Dictionary:
		var p := GameState.get_person(e.subject_person_id)
		return {"kind": Farewells.PERSON, "event": p.death_event_id, "subject": p.person_id, "org": &"", "tick": p.death_tick,
			"marked": false, "pauses": false, "fell": false})
	for farewell: Dictionary in fell + Farewells.all():
		var worth := 0
		for fact: Array in Farewells.read(farewell)["facts"]:
			worth += {"最期": 3 + int(String(fact[1]).length() / 8.0), "事績": 2, "普請": 4, "魔物": 1, "滅んだ村": 2, "遺した物": 9}.get(fact[0], 0)
		if worth > int(best.get(farewell["kind"], [0])[0]):
			best[farewell["kind"]] = [worth, farewell]
	for kind: StringName in best:
		var farewell: Dictionary = best[kind][1]
		var item := NewsFeed._item(HistoryLog.find_event(farewell["event"]), NewsFeed.Weight.NOTABLE,
			"訃報", Palette.POLITY, &"crown", "lineage")
		item["farewell"] = farewell
		news._show_banner(item)
		await _wait_frames(24)
		await _capture("%s/told_%s.png" % [_out_dir, kind])
		news._close_banner(0.0)
		await _wait_frames(12)
	# The last deed anybody did, as news of whoever did it.
	for i in range(HistoryLog.buffer.size() - 1, -1, -1):
		var e: HistoryEvent = HistoryLog.buffer[i]
		if e.event_type != HistoryEvent.EventType.DEED or e.subject_person_id == &"" or not Watchlist.watch(e.subject_org_id):
			continue
		var item := Watching.mark(e, NewsFeed.classify(e))
		item["at"] = e.tick
		shell._news_bar._waiting.clear()
		shell._news_bar._current = item
		shell._news_bar._shown_for = 0.0
		shell._news_bar._sync()
		await _wait_frames(4)
		await _capture("%s/told_headline.png" % _out_dir)
		var sheet := WatchSheet.open(shell, &"news")
		# The sheet reads the record back as far as it keeps; a deed older than that is
		# given to it as news just heard.
		if not sheet.told_before().any(func(known: Dictionary) -> bool: return known["source"] == e):
			sheet._sheet.close()
			await _wait_frames(12)
			news.history.append(item)
			sheet = WatchSheet.open(shell, &"news")
		await _wait_frames(24)
		await _capture("%s/told_news.png" % _out_dir)
		sheet._sheet.close()
		await _wait_frames(12)
		news.follow(item)
		await _wait_frames(30)
		await _capture("%s/told_article.png" % _out_dir)
		break
	shell.show_tab("chronicle")
	var page: Control = shell._screens["chronicle"]
	page.open_mode(&"eras")
	while page._next_chapter >= 0:
		await get_tree().process_frame
	await _settle()
	var reader: BookReader = page.open_book()
	while not reader.book.is_finished():
		await get_tree().process_frame
	var tale := -1
	for i in reader.book.sections.size():
		var title := String(reader.book.sections[i]["title"])
		if WorldBook.text_of(reader.book.sections[i]).contains("それまでに"):
			tale = i
		if title == "歴代の治世":
			reader.turn_to(i)
			await _settle()
			await _capture("%s/told_reigns.png" % _out_dir)
	if tale >= 0:
		reader.turn_to(tale)
		await _settle()
		await _capture("%s/told_chapter.png" % _out_dir)
	reader.sheet.close()
	await _settle()
	var book := WatchSheet.open(shell, &"watched")
	await _wait_frames(24)
	book._sheet._scroll.scroll_vertical = 100000
	await _wait_frames(8)
	await _capture("%s/told_switches.png" % _out_dir)
	book._sheet.close()
	await _wait_frames(12)


## 見守る: the strip and the rings on the map, the sheet of news, of the watched and
## of 追憶, the eye on a record, and the farewells — a ruler's, a house's, somebody
## watched — as banners and as they are read again. With --only=watch, the strip
## over worlds of six and of twelve regions as well.
func _capture_watch(shell: Control) -> void:
	var news: NewsFeed = shell._news
	shell._on_dock("map")
	await _wait_frames(8)
	await _capture("%s/watch_nobody.png" % _out_dir)
	_watch_some(5)
	shell._screens["map"]._let_down(&"watched")
	await _wait_frames(8)
	await _capture("%s/watch_map.png" % _out_dir)
	Watchlist.unwatch(Watchlist.entries[4]["id"])
	Watchlist.unwatch(Watchlist.entries[3]["id"])
	GodPowerAPI.trigger_disaster(&"drought", &"", 1.0)
	shell._screens["map"]._refresh()
	await _wait_frames(8)
	await _capture("%s/watch_map_three.png" % _out_dir)
	_watch_some(5)
	for at: StringName in [&"watched", &"news", &"memory"]:
		var book := WatchSheet.open(shell, at)
		await _wait_frames(24)
		await _capture("%s/watch_sheet_%s.png" % [_out_dir, at])
		book._sheet.close()
		await _wait_frames(12)
	for offer in Watching.offers().slice(0, 1):
		var book := WatchSheet.open(shell, &"watched", offer["id"])
		await _wait_frames(24)
		await _capture("%s/watch_sheet_full.png" % _out_dir)
		book._sheet.close()
		await _wait_frames(12)
	# Those already gone, one of each kind, as if the news had just come.
	var shown := {}
	for farewell in Farewells.all():
		var said := Farewells.read(farewell)
		var kind := "%s%s" % [farewell["kind"], "_fallen" if said["label"] == "治世の総評" else ""]
		if said["note"] != "":
			kind += "_return"
		if shown.has(kind):
			continue
		shown[kind] = farewell
		if farewell["kind"] == Farewells.PERSON:
			# As it reads to somebody who had been following them.
			Watchlist.kept.append({"event": farewell["event"], "id": farewell["subject"],
				"since": int(farewell["tick"]) - 160})
		var item := NewsFeed._item(HistoryLog.find_event(farewell["event"]), NewsFeed.Weight.NOTABLE,
			"訃報", Palette.POLITY, &"crown", "lineage")
		item["farewell"] = farewell
		item["paused"] = farewell["pauses"]
		news._show_banner(item)
		await _wait_frames(24)
		if farewell["kind"] == Farewells.HOUSE and shown.has("reign"):
			news._follow_up({"farewell": shown["reign"]})
			await _wait_frames(4)
		await _capture("%s/farewell_%s.png" % [_out_dir, kind])
		news._close_banner(0.0)
		await _wait_frames(12)
	if shown.has("reign"):
		var sheet := FarewellSheet.open(shell, shown["reign"])
		await _wait_frames(24)
		await _capture("%s/farewell_again.png" % _out_dir)
		sheet.close()
		await _wait_frames(12)
	# Banners about a person: a great, a fall at court, a new head of state.
	for wanted: Array in [[HistoryEvent.EventType.GREATNESS, "great"], [HistoryEvent.EventType.INTRIGUE, "fall"],
			[HistoryEvent.EventType.SUCCESSION, "ruler"], [HistoryEvent.EventType.INCIDENT, "rupture"]]:
		for i in range(HistoryLog.buffer.size() - 1, -1, -1):
			var e: HistoryEvent = HistoryLog.buffer[i]
			var item := NewsFeed.classify(e) if e.event_type == wanted[0] else {"weight": NewsFeed.Weight.NONE}
			if int(item["weight"]) == NewsFeed.Weight.NONE or NewsFeed.face_of(item) == &"":
				continue
			item["sought"] = true
			news._show_banner(item)
			await _wait_frames(24)
			await _capture("%s/banner_%s.png" % [_out_dir, wanted[1]])
			news._close_banner(0.0)
			await _wait_frames(12)
			break
	news._clear()
	# The news bar with something of theirs in it, and what the seek can be for.
	for i in range(HistoryLog.buffer.size() - 1, -1, -1):
		var item := Watching.mark(HistoryLog.buffer[i], NewsFeed.classify(HistoryLog.buffer[i]))
		if item.has("watched"):
			shell._news_bar._waiting.clear()
			shell._news_bar._current = item
			shell._news_bar._shown_for = 0.0
			shell._news_bar._sync()
			break
	shell.show_seek_options()
	await _wait_frames(16)
	await _capture("%s/watch_seek.png" % _out_dir)
	shell.go_back()
	await _wait_frames(12)
	# The eye on a record, open and shut, and the candle on that of the dead.
	var reads: Array = [[Watchlist.entries[0]["id"], "house"]]
	if shown.has("reign"):
		reads.append([(shown["reign"] as Dictionary)["subject"], "dead"])
	for read: Array in reads:
		shell.reveal(read[0])
		await _wait_frames(16)
		await _settle_portraits(shell._screens["lineage"]._graph)
		await _capture("%s/watch_record_%s.png" % [_out_dir, read[1]])
	shell._on_dock("power")
	shell._screens["power"].focus_on({"org": Watchlist.entries[0]["id"]})
	await _wait_frames(6)
	var toggles: Array[Node] = shell._screens["power"].find_children("*", "Button", true, false).filter(
		func(b: Node) -> bool: return b is WatchToggle)
	if not toggles.is_empty():
		(shell._screens["power"]._list.get_parent() as ScrollContainer).ensure_control_visible(toggles[0])
		await _wait_frames(4)
	await _capture("%s/watch_power.png" % _out_dir)
	shell._on_dock("map")
	Watchlist.forget()
	if _only != "watch":
		Watchlist.changed.emit()
		await _wait_frames(4)
		return
	for plan: Array in [["small", 7312, 260], ["large", 7001, 900]]:
		WorldGenerator.generate(plan[1], {"size": plan[0], "start": "normal"})
		SimClock.start(0)
		SimClock.advance_n_ticks_instant(plan[2])
		news._close_banner(0.0)
		news._clear()
		_watch_some(5)
		shell._screens["map"]._on_world_changed()
		shell._fx._effects.clear()
		await _wait_frames(8)
		await _capture("%s/watch_map_%s.png" % [_out_dir, plan[0]])


## Watches up to `count`: whoever is worth it, then noble houses and rulers.
func _watch_some(count: int) -> void:
	for offer in Watching.offers().slice(0, 2):
		Watchlist.watch(offer["id"])
	for realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		if Watchlist.entries.size() < count and realm.leader_person_id != &"":
			Watchlist.watch(realm.leader_person_id)
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if Watchlist.entries.size() < count and house.is_noble():
			Watchlist.watch(house.org_id)


func _wait_frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame


## The frame around the screens: the clock running ahead and what it stops on,
## the choice of what to stop for, the way back after following something, and
## the last question before leaving.
func _capture_shell(shell: Control) -> void:
	shell._on_dock("map")
	shell._screens["map"].go_back()
	shell.show_seek_options()
	for i in 12:
		await get_tree().process_frame
	await _capture("%s/seek_options.png" % _out_dir)
	shell.go_back()
	for i in 12:
		await get_tree().process_frame
	for item: Dictionary in _lately():
		SimClock.begin_seek(&"turning")
		SimClock.running = false          # held still, to be looked at
		SimClock.seek_from_tick -= 150
		SimClock.seek_limit_tick -= 150
		shell._seek.show_headline(item)
		for i in 6:
			await get_tree().process_frame
		await _capture("%s/seek_overlay.png" % _out_dir)
		SimClock.running = true
		shell._news._queue(item)
		SimClock.end_seek("found")
		for i in 24:
			await get_tree().process_frame
		await _capture("%s/seek_found.png" % _out_dir)
		shell.go_back()
		await _settle()
		SimClock.begin_seek(&"turning")
		SimClock.seek_from_tick -= SimClock.SEEK_MAX_TICKS
		SimClock.end_seek("limit")
		for i in 24:
			await get_tree().process_frame
		await _capture("%s/seek_quiet.png" % _out_dir)
		shell.go_back()
		for i in 12:
			await get_tree().process_frame
	shell.show_tab("chronicle")
	await _settle()
	for e: HistoryEvent in HistoryLog.buffer.slice(-200):
		if e.event_type == HistoryEvent.EventType.DEATH:
			shell.reveal(NewsFeed.subject_of(e))
			break
	for i in 10:
		await get_tree().process_frame
	await _capture("%s/return_chip.png" % _out_dir)
	shell.step_back()
	for i in 10:
		await get_tree().process_frame
	shell._on_dock("map")
	await _settle()
	shell.go_back()
	await _settle()
	await _capture("%s/exit_prompt.png" % _out_dir)
	shell.go_back()
	await _settle()


## One turning point out of this world's own record, or nothing.
func _lately() -> Array:
	for i in range(HistoryLog.buffer.size() - 1, -1, -1):
		var item := NewsFeed.classify(HistoryLog.buffer[i])
		if NewsFeed.is_turning_point(item) and int(item["weight"]) != NewsFeed.Weight.MAJOR:
			return [item]
	return []


## 系譜: the charts as they open, a family's own and a person's own.
func _capture_lineage(shell: Control) -> void:
	shell.show_tab("lineage")
	await _settle()
	var lineage: Control = shell._screens["lineage"]
	var graph: LineageGraphView = lineage._graph
	lineage._show_institutions()
	await _settle()
	await _capture("%s/lineage.png" % _out_dir)
	lineage._open_picker()
	await _settle()
	await _capture("%s/lineage_kinds.png" % _out_dir)
	lineage._close_results()
	lineage._show_all_people()
	await _settle_portraits(graph)
	await _capture("%s/lineage_people.png" % _out_dir)
	lineage._offer_names()
	await _settle()
	await _capture("%s/lineage_names.png" % _out_dir)
	lineage._run_search("ア")
	await _settle()
	await _capture("%s/lineage_search.png" % _out_dir)
	lineage._run_search("だれでもない")
	await _settle()
	await _capture("%s/lineage_search_none.png" % _out_dir)
	lineage._close_results()

	lineage._show_houses()
	await _settle()
	await _capture("%s/lineage_houses_opening.png" % _out_dir)
	# Opened on a family that broke away from another, so the sheet shows why.
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.founding_tick > 0 and house.parent_org_id != &"" and house.is_noble():
			graph.selected_id = house.org_id
			lineage._show_detail(house.org_id)
			graph.center_on_node(house.org_id)
			break
	await _settle()
	await _capture("%s/lineage_houses.png" % _out_dir)

	# That same family on its own: who carries the name, and who married into it.
	lineage._open_house_tree()
	lineage._toggle_scope()          # with their households, not just the heads
	await _settle_portraits(graph)
	await _capture("%s/lineage_house_tree.png" % _out_dir)
	while lineage._reach_button.visible:
		lineage._reach_button.pressed.emit()
	await _settle_portraits(graph)
	await _capture("%s/lineage_house_tree_back.png" % _out_dir)
	lineage._toggle_scope()
	lineage._show_all_people()
	await _settle()

	# The chart a long press opens, and the same taken further back.
	var kin_subject := _somebody_with_relatives()
	if kin_subject != &"":
		lineage._on_node_long_pressed(kin_subject)
		await _settle_portraits(graph)
		await _capture("%s/lineage_kin.png" % _out_dir)
		lineage._detail.close()
		graph.set_zoom_about(0.45, graph.size * Vector2(0.5, 0.5))
		await _settle_portraits(graph)
		await _capture("%s/lineage_kin_far.png" % _out_dir)
		graph.set_zoom_about(0.8, graph.size * Vector2(0.5, 0.5))
		lineage._reach_button.pressed.emit()
		await get_tree().create_timer(0.4).timeout
		await _settle_portraits(graph)
		await _capture("%s/lineage_kin_back.png" % _out_dir)
	graph.clear_focus()
	lineage._update_focus_note()


## The sheet at each height, for a ruler, an ordinary person, a house, a state
## and a doctrine.
func _capture_sheets(shell: Control) -> void:
	shell._on_dock("lineage")
	await _settle()
	var lineage: Control = shell._screens["lineage"]
	var realm := HouseRank.dominant_realm()
	var plain := &""
	var called := &""
	var house: Organization = null
	for id: StringName in GameState.people:
		var p := GameState.get_person(id)
		if p.role_history.is_empty() and p.office_history.is_empty() and p.children_ids.size() >= 2 and p.birth_tick > 400:
			plain = id
		if Biography.epithet_word(id) == "返り討ちの" or (called == &"" and Biography.epithet_word(id) != ""):
			called = id
	for h in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if h.is_noble() and (house == null or h.power_score > house.power_score):
			house = h
	var subjects := {"ruler": realm.leader_person_id, "plain": plain, "called": called, "house": house.org_id,
		"state": realm.org_id}
	if not Doctrines.all().is_empty():
		subjects["doctrine"] = Doctrines.all()[0].doctrine_id
	for name: String in subjects:
		if subjects[name] == &"":
			continue
		lineage.reveal(subjects[name])
		var sheet: DetailSheet = lineage._detail
		for stage: int in [DetailSheet.Stage.PEEK, DetailSheet.Stage.HALF, DetailSheet.Stage.FULL]:
			sheet.set_stage(stage)
			await get_tree().create_timer(0.35).timeout
			await _settle_portraits(lineage._graph)
			await _capture("%s/sheet_%s_%d.png" % [_out_dir, name, stage])
		for section: Dictionary in sheet._sections.slice(1):
			sheet.set_chip(section["id"])
			await _settle()
			await _capture("%s/sheet_%s_%s.png" % [_out_dir, name, section["id"]])
		sheet.set_chip(sheet._sections[0]["id"])
		sheet.set_stage(DetailSheet.Stage.PEEK)
	lineage._detail.close()
	lineage._show_institutions()
	await _settle()


## 氏: the families screen narrowed to one, and the chronicle followed by it.
func _capture_uji(shell: Control) -> void:
	shell.show_tab("lineage")
	await _settle()
	var lineage: Control = shell._screens["lineage"]
	lineage._show_houses()
	await _settle()
	var best := &""
	var most := 0
	for uji_id in HouseNaming.all_uji():
		var n := HouseNaming.houses_of_uji(uji_id).size()
		if n > most:
			most = n
			best = uji_id
	lineage._set_uji_filter(best)
	await _settle()
	for house in HouseNaming.houses_of_uji(best):
		if not HouseNaming.founded_uji(house) and house.is_active():
			lineage._graph.selected_id = house.org_id
			lineage._show_detail(house.org_id)
			lineage._graph.center_on_node(house.org_id)
			break
	await _settle()
	await _capture("%s/lineage_uji.png" % _out_dir)
	lineage._set_uji_filter(&"")
	shell.show_tab("chronicle")
	await _settle()
	var chronicle: Control = shell._screens["chronicle"]
	chronicle._on_house_chosen(best, true)
	await _settle()
	await _capture("%s/chronicle_uji.png" % _out_dir)
	chronicle._on_follow_button()
	await _settle()
	shell.show_tab("power")
	await _settle()
	var power: Control = shell._screens["power"]
	power._on_filter(power.KIND_FILTERS.size() - 1)
	await _settle()
	await _capture("%s/power_uji.png" % _out_dir)
	power._on_filter(0)
	await _settle()


## 肖像: the family chart close enough to look somebody in the face, and somebody
## picked out of it.
func _capture_portraits(shell: Control) -> void:
	shell.show_tab("lineage")
	await _settle()
	var lineage: Control = shell._screens["lineage"]
	var graph: LineageGraphView = lineage._graph
	lineage._show_all_people()
	await _settle_portraits(graph)
	graph.set_zoom_about(1.7, graph.size * Vector2(0.5, 0.56))
	await _settle_portraits(graph)
	await _capture("%s/portraits_close.png" % _out_dir)
	graph.frame_opening()
	graph.canvas_tapped.emit(graph._positions[graph.opening_id] + graph._card * 0.5)
	await get_tree().create_timer(0.4).timeout
	await _settle_portraits(graph)
	await _capture("%s/portraits_chosen.png" % _out_dir)
	await _settle()


## Portraits are made a few to a frame; waits until none are owed.
func _settle_portraits(graph: LineageGraphView) -> void:
	await _settle()
	for i in 240:
		if not graph._portraits_owed:
			break
		await get_tree().process_frame
	await _settle()


## 偉人: the hall, and the light when somebody enters it. A world this young
## may have nobody in it yet; the shot then shows the empty shelves as they are.
func _capture_greats(shell: Control) -> void:
	shell.show_tab("lineage")
	await _settle()
	var lineage: Control = shell._screens["lineage"]
	lineage._show_greats()
	await _settle()
	await _capture("%s/lineage_greats.png" % _out_dir)
	shell.show_help()
	for i in 20:
		await get_tree().process_frame
	await _capture("%s/help_lineage.png" % _out_dir)
	shell.show_help()
	await _settle()
	lineage._show_institutions()
	await _settle()


## 要職・政争・思想: the doctrine tree with one opened, a family's grudges and
## grounds of rank, a quarrel under way on the incidents tab, and a person's
## record of seats, falls and books.
func _capture_offices_quarrels_doctrines(shell: Control) -> void:
	var polity := HouseRank.dominant_realm()
	# A doctrine to show, if this world has not written one yet.
	if Doctrines.all().is_empty() and polity != null:
		var writer := Doctrines._thinker(polity, SimClock.current_tick,
			RngService.stream(&"doctrine"), true)
		if writer != null:
			Doctrines._birth(polity, writer, SimClock.current_tick, RngService.stream(&"doctrine"), {})
	shell.show_tab("lineage")
	await _settle()
	var lineage: Control = shell._screens["lineage"]
	lineage._show_doctrines()
	await _settle()
	var shown: Doctrine = null
	for d in Doctrines.all():
		if shown == null or d.adoptions.size() + d.thinkers.size() > shown.adoptions.size() \
				+ shown.thinkers.size():
			shown = d
	if shown != null:
		lineage._graph.selected_id = shown.doctrine_id
		lineage._show_detail(shown.doctrine_id)
	await _settle()
	await _capture("%s/lineage_doctrines.png" % _out_dir)

	# Somebody whose record has seats, falls or books in it.
	var subject: NotableIndividual = null
	var best := 0
	for id in GameState.people:
		var p: NotableIndividual = GameState.people[id]
		var score := p.office_history.size() + 3 * p.falls.size() + 3 * Doctrines.works_of(p.person_id).size()
		if score > best:
			best = score
			subject = p
	if subject != null:
		lineage.reveal(subject.person_id)
		await _settle_portraits(lineage._graph)
		await _capture("%s/lineage_person_record.png" % _out_dir)
		shell._on_dock("lineage")
	lineage._show_institutions()
	await _settle()

	# A family that holds a grudge, picked out on the relations field.
	shell.show_tab("relations")
	await _settle()
	var relations: Control = shell._screens["relations"]
	for g in Grudges.live():
		var holder := Grudges.holder_of(g)
		if relations._spots.has(holder):
			relations._on_tapped(relations._spots[holder])
			break
	await _settle()
	await _capture("%s/relations_grudge.png" % _out_dir)

	# A quarrel under way on the incidents tab.
	_begin_a_quarrel(polity)
	shell.show_tab("incidents")
	await _settle()
	await _capture("%s/incidents_intrigue.png" % _out_dir)


## Has a family at that court move against one it resents, unless somebody is at
## it already.
func _begin_a_quarrel(polity: Organization) -> void:
	if not Intrigue.active().is_empty() or polity == null:
		return
	for g in Grudges.live():
		var a := GameState.get_organization(Grudges.holder_of(g))
		var b := GameState.get_organization(StringName(g["target"]))
		if a == null or b == null or CivilWar.realm_of_house(a) != polity.org_id \
				or CivilWar.realm_of_house(b) != polity.org_id:
			continue
		var actor := GameState.get_current_leader(a.org_id)
		if actor != null and actor.is_adult(SimClock.current_tick):
			Intrigue._begin(polity, a, b, actor, SimClock.current_tick, RngService.stream(&"intrigue"))
			return


## 関係 whole, with a family chosen and every chip of its sheet; 勢力 in both
## orders, with a country, a family and a 氏 opened; 事件 from top to bottom.
func _capture_views(shell: Control) -> void:
	shell._on_dock("relations")
	await _settle()
	var relations: Control = shell._screens["relations"]
	relations._detail.close()
	relations._frame()
	await _settle()
	await _capture("%s/relations_field.png" % _out_dir)
	var strongest: Organization = null
	var served: Organization = null
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.is_noble() and (strongest == null or house.power_score > strongest.power_score):
			strongest = house
		if house.is_noble() and (served == null
				or Retainers.retainers_of(house.org_id).size() > Retainers.retainers_of(served.org_id).size()):
			served = house
	for one: Array in [["chosen", strongest], ["served", served]]:
		relations.focus_on({"org": (one[1] as Organization).org_id})
		for i in 40:
			await get_tree().process_frame
		await _capture("%s/relations_%s.png" % [_out_dir, one[0]])
	relations._detail.set_stage(DetailSheet.Stage.HALF)
	for chip: StringName in [&"standing", &"marriages", &"grudges", &"sagas"]:
		relations._detail.set_chip(chip)
		for i in 40:
			await get_tree().process_frame
		await _capture("%s/relations_sheet_%s.png" % [_out_dir, chip])
	relations._detail.close()

	shell._on_dock("power")
	await _settle()
	var power: Control = shell._screens["power"]
	await _capture("%s/power_strong.png" % _out_dir)
	power.focus_on({"growing": true, "org": strongest.org_id})
	await _settle()
	await _capture("%s/power_house_open.png" % _out_dir)
	power.focus_on({"filter": -1, "growing": true, "scroll": 400})
	power._expanded = &""
	power._rebuild()
	await _settle()
	await _capture("%s/power_growing.png" % _out_dir)
	power._growing = false
	var realm := HouseRank.dominant_realm()
	if realm != null:
		power.focus_on({"org": realm.org_id})
		await _settle()
		await _capture("%s/power_state_open.png" % _out_dir)
	power._on_filter(power.KIND_FILTERS.size() - 1)
	power._expanded = HouseNaming.all_uji()[0]
	for uji in HouseNaming.all_uji():
		if HouseNaming.houses_of_uji(uji, true).size() > 2:
			power._expanded = uji
	power._rebuild()
	await _settle()
	await _capture("%s/power_uji_open.png" % _out_dir)
	power._on_filter(0)

	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		_begin_a_quarrel(polity)
	shell._on_dock("incidents")
	await _settle()
	var incidents: Control = shell._screens["incidents"]
	var scroll: ScrollContainer = incidents.get_node("Scroll")
	for i in 5:
		scroll.scroll_vertical = i * 1100
		await _settle()
		await _capture("%s/incidents_page_%d.png" % [_out_dir, i])
	scroll.scroll_vertical = 0


## 因縁: the section on the incidents tab, one of them opened from it, and the
## same from the relations field.
func _capture_sagas(shell: Control) -> void:
	var incidents: Control = shell._screens["incidents"]
	var longest := {}
	for saga in Sagas.top(20):
		if longest.is_empty() or saga["beats"].size() > longest["beats"].size():
			longest = saga
	if longest.is_empty():
		return
	await _settle()
	for row in incidents._rows.get_children():
		if row is VBoxContainer and row.get_child(0) is Label and (row.get_child(0) as Label).text == "因縁":
			incidents.focus_on({"scroll": int((row as Control).position.y) - 12})
	for i in 90:
		await get_tree().process_frame
	await _capture("%s/incidents_sagas.png" % _out_dir)
	incidents._open_saga(longest["a"], longest["b"])
	for i in 20:
		await get_tree().process_frame
	await _capture("%s/saga_sheet.png" % _out_dir)
	for sheet in get_tree().get_nodes_in_group(Sheet.GROUP):
		(sheet as Sheet)._scroll.scroll_vertical = 100000
	await _settle()
	await _capture("%s/saga_sheet_end.png" % _out_dir)
	shell.go_back()
	for i in 12:
		await get_tree().process_frame
	incidents.focus_on({"scroll": 0})
	await _settle()


## 戦: a country divided down the middle so the war screens have something to
## show — the war section, the front on the map, the status strip — and the
## banners that open and close one.
func _capture_war(shell: Control) -> void:
	var news: NewsFeed = shell._news
	news._clear()
	if not _divide_the_country():
		return
	for i in 40:
		await get_tree().process_frame
	await _capture("%s/news_war.png" % _out_dir)
	news._close_banner(0.0)
	news._clear()
	# A year or two in, so there is a battle to show — stopping a season early
	# rather than letting a short war end before it is seen.
	for season in 12:
		SimClock.advance_n_ticks_instant(1)
		if CivilWar.wars().is_empty() or CivilWar.wars()[0].battles.size() >= 2:
			break
	news._close_banner(0.0)
	news._clear()
	if CivilWar.wars().is_empty():
		return
	shell._fx._effects.clear()
	shell.show_tab("incidents")
	shell._screens["incidents"].focus_on({"war": CivilWar.wars()[0].war_id})
	for i in 90:
		await get_tree().process_frame
	await _capture("%s/incidents_war.png" % _out_dir)
	shell.show_tab("map")
	await _settle()
	var atlas: Control = shell._screens["map"]
	atlas._selected_id = &""
	atlas._detail.visible = false
	atlas._on_overlay(2)
	atlas._refresh()
	await _settle()
	await _capture("%s/map_war.png" % _out_dir)
	atlas._on_overlay(0)
	# And to its end, with the aftermath on the banner.
	var guard := 0
	while not CivilWar.wars().is_empty() and guard < 200:
		news._close_banner(0.0)
		news._clear()
		SimClock.advance_n_ticks_instant(SimConfig.TICKS_PER_YEAR)
		guard += 1
	for e in CivilWar.past_wars(1):
		news._close_banner(0.0)
		news._clear()
		news._show_banner(NewsFeed.classify(e))
	for i in 40:
		await get_tree().process_frame
	await _capture("%s/news_war_end.png" % _out_dir)
	news._close_banner(0.0)
	news._clear()
	shell.show_tab("incidents")
	await _settle()
	var incidents: Control = shell._screens["incidents"]
	var scroll: ScrollContainer = incidents.get_node("Scroll")
	scroll.scroll_vertical = 100000
	await _settle()
	await _capture("%s/incidents_past_war.png" % _out_dir)


## 世界の棚: the title a newcomer sees, the shelf, the sheet a world is begun
## from, and the narrowest and widest worlds on the map. Needs the shelf to
## itself, so it is skipped where somebody's own worlds are on it.
func _capture_worlds(shell: Control, frame: Control, margins: Vector4) -> void:
	if not SaveManager.shelf().is_empty():
		print("  (worlds on the shelf: its screens are skipped)")
		return
	SaveManager.keep_in(0)
	SaveManager.save_game(0)
	var made := [["large", "normal", "広き国", 900], ["small", "harsh", "", 260],
		["medium", "calm", "", 90], ["small", "normal", "とても長い名を付けられた世界の行く末", 30],
		["large", "calm", "", 12]]
	for i in made.size():
		var plan: Array = made[i]
		shell._news._close_banner(0.0)
		shell._news._clear()
		WorldGenerator.generate(7001 + i * 311, {"size": plan[0], "start": plan[1], "name": plan[2]})
		SimClock.start(0)
		SimClock.advance_n_ticks_instant(plan[3])
		shell._news._close_banner(0.0)
		shell._news._clear()
		SaveManager.keep_in(i + 1)
		SaveManager.save_game(i + 1)
		if i < 2:
			shell._fx._effects.clear()
			shell.show_tab("map")
			for overlay in [0, 2]:
				shell._screens["map"]._on_overlay(overlay)
				shell._screens["map"]._on_world_changed()
				await _settle()
				await _capture("%s/map_%s%s.png" % [_out_dir, plan[0], "" if overlay == 0 else "_realm"])
			shell._screens["map"]._on_overlay(0)
	# One of them as it looks when it could not be read.
	SaveManager._unreadable[3] = true
	SaveManager.open_world(1)
	var shelf := WorldShelf.open(shell)
	for i in 20:
		await get_tree().process_frame
	await _capture("%s/shelf.png" % _out_dir)
	shelf._ask(1, WorldShelf.Asking.ACTIONS)
	await _settle()
	await _capture("%s/shelf_actions.png" % _out_dir)
	shelf._ask(2, WorldShelf.Asking.DELETE)
	await _settle()
	await _capture("%s/shelf_delete.png" % _out_dir)
	shelf._ask(2, WorldShelf.Asking.NAME)
	await _settle()
	await _capture("%s/shelf_name.png" % _out_dir)
	shelf.show_opening(2)
	await _settle()
	await _capture("%s/shelf_opening.png" % _out_dir)
	shelf.sheet.close()
	var maker := NewWorldSheet.open(shell)
	maker._replace = 4
	maker._sync()
	for i in 20:
		await get_tree().process_frame
	maker.sheet._scroll.scroll_vertical = 100000
	await _settle()
	await _capture("%s/new_world_full.png" % _out_dir)
	maker.sheet.close()
	await _settle()
	SaveManager.delete_save(4)

	var title := TitleScreen.new()
	title.notice = "「とても長い名を付けられた世界の行く末」の記録を読めなかった。消さずに棚に残してある。"
	frame.add_child(title)
	title.set_safe_margins(margins)
	for i in 40:
		await get_tree().process_frame
	await _capture("%s/title_worlds.png" % _out_dir)
	maker = NewWorldSheet.open(title, margins)
	maker._seed_field.text = "春の国"
	maker._on_typed("春の国")
	for i in 20:
		await get_tree().process_frame
	await _capture("%s/new_world.png" % _out_dir)
	maker._seed_field.text = "KZ1-2A9F"
	maker._on_typed("KZ1-2A9F")
	await _settle()
	await _capture("%s/new_world_bad_code.png" % _out_dir)
	title.queue_free()

	for slot in SaveManager.SHELF_SLOTS:
		SaveManager.delete_save(slot)
	SaveManager.keep_in(SaveManager.NO_SLOT)
	WorldGenerator.generate(_seed)
	title = TitleScreen.new()
	frame.add_child(title)
	title.set_safe_margins(margins)
	for i in 40:
		await get_tree().process_frame
	await _capture("%s/title_first.png" % _out_dir)
	title.queue_free()
	await _settle()


## Somebody far enough down the record to have ancestors above them, siblings
## beside them and children below — so the chart shows all three.
func _somebody_with_relatives() -> StringName:
	var best := &""
	var best_depth := -1
	for id in GameState.people:
		var p: NotableIndividual = GameState.people[id]
		if p.father_id == &"" or p.children_ids.is_empty():
			continue
		var father := GameState.get_person(p.father_id)
		if father == null or father.children_ids.size() < 2:
			continue
		var depth := 0
		var walk := p
		while walk != null and walk.father_id != &"" and depth < 20:
			walk = GameState.get_person(walk.father_id)
			depth += 1
		if depth > best_depth:
			best_depth = depth
			best = id
	return best


## Builds the world the screens are shown over: monsters, then hardship, then
## plenty. With --cache, everything but the last stretch is kept between runs.
func _run_world() -> void:
	var warm := maxi(0, _ticks - WARM_TICKS)
	var manifest_path := SaveManager.slot_dir(CACHE_SLOT).path_join("manifest.json")
	var cached := false
	# Another world than the usual one: left to itself, and not kept.
	if _only in ["tour", "trouble", "first"]:
		WorldGenerator.generate(_seed, {"size": _size})
		SimClock.start(0)
		SimClock.advance_n_ticks_instant(_ticks)
		return
	if _cache and FileAccess.file_exists(manifest_path):
		var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
		if int(manifest.get("tick", -1)) == warm and int(manifest.get("world_seed", 0)) == _seed:
			cached = SaveManager.load_game(CACHE_SLOT)
	if not cached:
		WorldGenerator.generate(_seed)
		SimClock.start(0)
		GodPowerAPI.set_monster_spawn_rate(2.2)
		SimClock.advance_n_ticks_instant(int(_ticks * 0.4))
		GodPowerAPI.set_harvest_modifier(0.55)
		GodPowerAPI.trigger_disaster(&"drought", &"", 1.3)
		SimClock.advance_n_ticks_instant(int(_ticks * 0.25))
		GodPowerAPI.trigger_disaster(&"plague", &"", 1.0)
		GodPowerAPI.set_harvest_modifier(1.2)
		GodPowerAPI.set_ore_supply_rate(2.2)
		GodPowerAPI.set_monster_spawn_rate(0.9)
		SimClock.advance_n_ticks_instant(maxi(0, warm - SimClock.current_tick))
		if _cache:
			SaveManager.save_game(CACHE_SLOT)
	SimClock.advance_n_ticks_instant(maxi(0, _ticks - SimClock.current_tick))


## What main.gd paints under the phone's bars.
func _draw_backdrop(frame: Control, margins: Vector4) -> void:
	frame.draw_rect(Rect2(Vector2.ZERO, frame.size), Palette.BG)
	frame.draw_rect(Rect2(0, 0, frame.size.x, margins.y), Palette.PANEL)
	frame.draw_rect(Rect2(0, frame.size.y - margins.w, frame.size.x, margins.w), Palette.PANEL)


## A phone's own furniture, floating over the game as Android draws it.
func _draw_phone_bars(bars: Control, margins: Vector4) -> void:
	var font := bars.get_theme_default_font()
	var ink := Color(1, 1, 1, 0.9)
	bars.draw_string(font, Vector2(34, margins.y * 0.5 + 8), "22:16", HORIZONTAL_ALIGNMENT_LEFT,
		-1, 20, ink)
	bars.draw_string(font, Vector2(bars.size.x - 150, margins.y * 0.5 + 8), "5G  ▮▮▮  54",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 18, ink)
	bars.draw_circle(Vector2(bars.size.x * 0.5, margins.y * 0.5), 9, Color.BLACK)
	var y := bars.size.y - margins.w * 0.5
	bars.draw_rect(Rect2(0, bars.size.y - margins.w, bars.size.x, margins.w), Color(0, 0, 0, 0.35))
	bars.draw_colored_polygon(PackedVector2Array([Vector2(bars.size.x * 0.25 + 9, y - 11),
		Vector2(bars.size.x * 0.25 - 9, y), Vector2(bars.size.x * 0.25 + 9, y + 11)]), ink)
	bars.draw_circle(Vector2(bars.size.x * 0.5, y), 10, ink)
	bars.draw_rect(Rect2(bars.size.x * 0.75 - 10, y - 10, 20, 20), ink)


func _settle() -> void:
	for i in 4:
		await get_tree().process_frame


## The strip of portents turns over by the clock on the wall and fades as it does:
## held on the first of them, so that two runs draw the same one, and draw it whole.
func _still_the_portents() -> void:
	for strip: PortentStrip in get_tree().root.find_children("*", "PortentStrip", true, false):
		if not strip.is_processing():
			continue
		strip.set_process(false)
		strip._index = 0
		strip.hold_still()


func _capture(path: String) -> void:
	_still_the_portents()
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	image.save_png(path)
	print("  %s" % path)


## 風土と街道: the roads of an ordinary year under two colourings, a town that
## lives by what comes in and one that sends it out, the same roads shut by
## anger and monsters, and the portent and the graph of it. The usual world has
## been through too much to have any trade, so this makes one left in peace.
func _capture_economy(shell: Control) -> void:
	WorldGenerator.generate(41)
	SimClock.start(0)
	SimClock.advance_n_ticks_instant(420 * SimConfig.TICKS_PER_YEAR)
	shell._news._close_banner(0.0)
	shell._news._clear()
	shell._fx._effects.clear()
	shell.show_tab("map")
	await _settle()
	var map: Control = shell._screens["map"]
	map._on_world_changed()
	map._close_detail()
	map._on_overlay(map.Overlay.TRADE)
	await _settle()
	await _capture("%s/economy_trade.png" % _out_dir)
	map._on_overlay(map.Overlay.HOUSE)
	await _settle()
	await _capture("%s/economy_roads.png" % _out_dir)
	map._canvas.set_zoom_about(map._canvas.view_zoom * 1.9, map._canvas.size * 0.5)
	await _settle()
	await _capture("%s/economy_close.png" % _out_dir)
	map._frame_world()
	var fed: StringName = &""
	var feeder: StringName = &""
	for id: StringName in map._order:
		for road in Trade.ledger(id):
			if (road["in"] as Dictionary).has("food"):
				fed = id
			if (road["out"] as Dictionary).has("food"):
				feeder = id
	for shot: Array in [["fed", fed], ["feeder", feeder]]:
		if shot[1] != &"":
			map._open_town(shot[1], RegionSheet.Height.LOW)
			await _settle()
			await _settle()
			await _capture("%s/economy_%s.png" % [_out_dir, shot[0]])
	map._close_detail()

	# A hungry town no road reaches: its people and the next town's are up in arms.
	var hungry: StringName = map._order[0]
	for id: StringName in map._order:
		if not GameState.world.settlements[id].feeds_itself():
			hungry = id
	GameState.world.settlements[hungry].unrest = 0.92
	GameState.world.settlements[hungry].food_stock = 0.0
	GameState.world.global_monster_population = 1700.0
	SimClock.advance_n_ticks_instant(SimConfig.TICKS_PER_YEAR)
	GameState.world.settlements[hungry].starving = true
	map._portents.refresh()
	map._on_overlay(map.Overlay.TRADE)
	await _settle()
	await _capture("%s/economy_shut.png" % _out_dir)
	map._open_town(hungry, RegionSheet.Height.LOW)
	await _settle()
	await _settle()
	await _capture("%s/economy_hungry.png" % _out_dir)
	map._close_detail()
	var list: Sheet = map._portents.open_list(map)
	for i in 14:
		await get_tree().process_frame
	await _capture("%s/economy_portents.png" % _out_dir)
	list.close()
	shell.show_tab("chronicle")
	await _settle()
	var page: Control = shell._screens["chronicle"]
	page.open_mode(&"timeline")
	await _settle()
	page._timeline._on_series(TimelineCanvas.SERIES.size() - 1)
	await _settle()
	await _capture("%s/economy_timeline.png" % _out_dir)
	page.open_mode(&"turning")
	shell.show_tab("map")
	map._on_overlay(map.Overlay.HOUSE)
	await _settle()


## What a newcomer is shown before the game, card by card, and what is new.
func _capture_guide(title: TitleScreen, margins: Vector4) -> void:
	title._menu.visible = false
	title._guide_cards = Guide.CARDS.duplicate()
	for i in Guide.CARDS.size():
		title._guide_index = i
		title._show_guide_card()
		await _wait_frames(24)
		await _capture("%s/title_guide_%d.png" % [_out_dir, i + 1])
	title._guide_card.queue_free()
	title._guide_card = null
	title._menu.visible = true
	var sheet := HelpSheet.open_news(title, margins)
	await _wait_frames(24)
	await _capture("%s/title_new.png" % _out_dir)
	sheet.close()
	await _wait_frames(12)


## Every page of the help, from its head and to its foot.
func _capture_help(shell: Control) -> void:
	for tab: Dictionary in shell.TABS:
		shell._on_dock(tab["id"])
		var sheet := HelpSheet.open(shell, tab["id"])
		await _wait_frames(24)
		await _capture("%s/help_%s.png" % [_out_dir, tab["id"]])
		sheet._scroll.scroll_vertical = 100000
		await _settle()
		if sheet._scroll.scroll_vertical > 0:
			await _capture("%s/help_%s_foot.png" % [_out_dir, tab["id"]])
		sheet.close()
		await _wait_frames(12)


# ----------------------------------------------------- the whole game, in brief

## Every tab of whatever world is running, and the things over them that a reader
## opens first.
func _capture_tour(shell: Control, called: String) -> void:
	shell._news._close_banner(0.0)
	shell._news._clear()
	shell._fx._effects.clear()
	var shot := func(name: String) -> void: await _capture("%s/%s_%s.png" % [_out_dir, called, name])
	var map: Control = shell._screens["map"]
	shell.show_tab("map")
	map._frame_world()
	await _wait_frames(8)
	for overlay: int in map.OVERLAYS.size():
		map._on_overlay(int(map.OVERLAYS[overlay]["id"]))
		await _settle()
		await shot.call("map_%d" % overlay)
	map._on_overlay(0)
	print("  map: %s" % [map.measure()] if map.has_method("measure") else "  map: not measured")
	for height: int in 3:
		map._open_town(map._order[0], height)
		await _wait_frames(8)
		await shot.call("town_%d" % height)
		if height == 0 and map.has_method("measure"):
			print("  map: with a town at peek height %s" % [map.measure()])
	map._detail._scroll.scroll_vertical = 100000
	await _settle()
	await shot.call("town_foot")
	map._close_detail()
	for drawer: StringName in [&"running", &"watched"]:
		if map._running_badge.visible if drawer == &"running" else not Watchlist.entries.is_empty():
			map._let_down(drawer)
			await _wait_frames(6)
			await shot.call("map_%s" % drawer)
			map._let_down(&"")
	map._open_town(map._order[0], 0)
	map._on_rename_pressed()
	await _wait_frames(20)
	await shot.call("rename")
	map._rename_dialog.sheet.close()
	map._close_detail()
	await _wait_frames(12)
	shell._on_dock("chronicle")
	var page: Control = shell._screens["chronicle"]
	for mode: Dictionary in page.MODES:
		page.open_mode(mode["id"])
		await _wait_frames(12)
		while page._next_chapter >= 0:
			await get_tree().process_frame
		await _settle()
		await shot.call("chronicle_%s" % mode["id"])
	var reader: BookReader = page.open_book()
	while not reader.book.is_finished():
		await get_tree().process_frame
	await _wait_frames(12)
	await shot.call("book")
	reader.sheet.close()
	page.open_mode(&"turning")
	shell._on_dock("lineage")
	var tree: Control = shell._screens["lineage"]
	var charts: Array[Callable] = [tree._show_institutions, tree._show_houses, tree._show_all_people,
		tree._show_greats, tree._show_doctrines]
	for i in charts.size():
		charts[i].call()
		await _wait_frames(10)
		await shot.call("lineage_%d" % i)
	shell._on_dock("relations")
	await _wait_frames(10)
	await shot.call("relations")
	var field: Control = shell._screens["relations"]
	for id: StringName in field._spots:
		if GameState.get_organization(id).is_noble():
			field.focus_on({"org": id})
			break
	await _wait_frames(20)
	await shot.call("relations_chosen")
	field._detail.close()
	for tab: String in ["incidents", "power"]:
		shell._on_dock(tab)
		await _wait_frames(8)
		await shot.call(tab)
	shell._on_dock("god")
	var god: Control = shell._screens["god"]
	for name: String in [god.ORACLE, god.DIALS, god.CALAMITIES, god.RECORDS]:
		god.open_page(name)
		await _wait_frames(8)
		await shot.call("god_%s" % name)
	shell._on_dock("map")
	for at: StringName in [&"news", &"watched", &"memory"]:
		var book := WatchSheet.open(shell, at)
		await _wait_frames(20)
		await shot.call("watch_%s" % at)
		book._sheet.close()
		await _wait_frames(12)


## Everything that can stand over the map at once: monsters let loose, a war, a
## calamity on two places and one over the world, five watched, an oath sworn.
func _bring_trouble(shell: Control) -> void:
	shell._news.set_process(false)
	GodPowerAPI.set_monster_spawn_rate(2.6)
	if CivilWar.wars().is_empty():
		_divide_the_country()
	SimClock.advance_n_ticks_instant(6)
	Oracle.might = 150.0
	var map: Control = shell._screens["map"]
	map._reorder()
	Oracle.call_down_upon(&"drought", map._order[1])
	Oracle.might = 150.0
	Oracle.call_down_upon(&"wildfire", map._order[3])
	GodPowerAPI.trigger_disaster(&"plague", &"", 1.0)
	_watch_some(5)
	map._on_world_changed()
	await _wait_frames(8)


## Half the strongest state goes over to its strongest faction. False if it is
## too small to be divided.
func _divide_the_country() -> bool:
	var polity := HouseRank.dominant_realm()
	var claimant_org: Organization = null
	for faction in GameState.organizations_of_kind(Organization.OrgKind.FACTION):
		if claimant_org == null or faction.power_score > claimant_org.power_score:
			claimant_org = faction
	if polity == null or claimant_org == null or polity.governs_settlement_ids.size() < 4:
		return false
	var plan := CivilWar.plan_split(polity, {"org": claimant_org, "ground": "議会"},
		SimClock.current_tick)
	if not bool(plan.get("splits", false)):
		var ids := polity.governs_settlement_ids.duplicate()
		plan = {"loyal": ids.slice(0, ids.size() / 2), "rebel": ids.slice(ids.size() / 2),
			"share": 0.5, "forced": false}
	var axis := {}
	for a in PoliticalSystemAxes.AXIS_NAMES:
		axis[String(a)] = claimant_org.ideology.get_axis(a)
	CivilWar.split_country(polity, {"org": claimant_org, "ground": "議会"}, plan,
		PoliticalSystemAxes.LegitimacyBasis.ELECTED, PoliticalSystemAxes.DecisionStructure.ASSEMBLY,
		axis, SimClock.current_tick)
	return true


# --------------------------------------------------------------- what it costs

const COUNT_SECONDS := 4.0

## Redraws a second of everything on a screen, by what it is, with the clock
## stopped, at once and at the top speed; and how many tweens and frames.
func _count_redraws(shell: Control) -> void:
	var tally := {}
	var watched := {}
	var hook := func(root: Node) -> void:
		for node: Node in [root] + root.find_children("*", "CanvasItem", true, false):
			var item := node as CanvasItem
			if item == null or watched.has(item.get_instance_id()):
				continue
			watched[item.get_instance_id()] = true
			var script: Script = item.get_script()
			var name := script.resource_path.get_file() if script != null else "%s (%s)" % [item.name, item.get_class()]
			item.draw.connect(func() -> void: tally[name] = int(tally.get(name, 0)) + 1)
	get_tree().node_added.connect(func(node: Node) -> void:
		if node is CanvasItem and shell.is_ancestor_of(node):
			hook.call(node))
	hook.call(shell)
	var top_speed: float = 4.0
	var views := {
		"世界": func() -> void: shell._on_dock("map"),
		"世界・町を開いて": func() -> void:
			shell._on_dock("map")
			shell._screens["map"]._open_town(shell._screens["map"]._order[0], 0),
		"関係": func() -> void: shell._on_dock("relations"),
		"年代記・転機": func() -> void:
			shell._on_dock("chronicle")
			shell._screens["chronicle"].open_mode(&"turning"),
		"年表": func() -> void:
			shell._on_dock("chronicle")
			shell._screens["chronicle"].open_mode(&"timeline"),
		"世界の書": func() -> void:
			shell._on_dock("chronicle")
			shell._screens["chronicle"].open_mode(&"eras")
			while shell._screens["chronicle"]._next_chapter >= 0:
				await get_tree().process_frame
			var reader: BookReader = shell._screens["chronicle"].open_book()
			while not reader.book.is_finished():
				await get_tree().process_frame,
	}
	for name: String in views:
		for sheet in get_tree().get_nodes_in_group(Sheet.GROUP):
			(sheet as Sheet).close()
		await _wait_frames(20)
		await (views[name] as Callable).call()
		for speed: float in [0.0, 1.0, top_speed]:
			shell._news._close_banner(0.0)
			SimClock.set_time_scale(speed)
			await _wait_frames(40)
			tally.clear()
			var frames := 0
			var busy := 0.0
			# In the game's own time: run with --fixed-fps 30, as a phone draws it,
			# the count says the same on a machine too busy to keep up.
			var lived := 0.0
			var from := SimClock.current_tick
			while lived < COUNT_SECONDS:
				# An ending would stop the clock, and the count with it.
				if speed > 0.0 and SimClock.time_scale != speed:
					shell._news._close_banner(0.0)
					SimClock.set_time_scale(speed)
				await get_tree().process_frame
				lived += get_process_delta_time()
				frames += 1
				busy += Performance.get_monitor(Performance.TIME_PROCESS)
			var most: Array = tally.keys()
			most.sort_custom(func(a: String, b: String) -> bool: return tally[a] > tally[b])
			var total := 0
			for key: String in tally:
				total += tally[key]
			var said: Array[String] = []
			for key: String in most.slice(0, 7):
				said.append("%s %.1f" % [key, tally[key] / COUNT_SECONDS])
			print("COST %s x%d: %.1f redraws/s, %.1f fps, %.2f ms/frame, %d seasons: %s" % [name, int(speed),
				total / COUNT_SECONDS, frames / COUNT_SECONDS, 1000.0 * busy / maxf(1.0, frames),
				SimClock.current_tick - from, ", ".join(said)])
		SimClock.set_time_scale(0.0)
