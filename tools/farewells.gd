extends Node

## Writes out every farewell a world has given — the reigns, the greats, the
## houses — for somebody to read. This is how the wording of game/farewells.gd
## was judged.
##
##   godot --headless --path . res://tools/Farewells.tscn -- --seed=42 --years=600
##
## --deeds writes instead the farewell everybody who died of a deed would have had, if
## somebody had been watching them. ToolWorld says what world it is and how to keep it. --watch follows a noble house
## and its head from the first day, handing the watch on, and lists the headlines that
## brought; for that the world is always run afresh, with monsters at 2.2 and a famine
## half-way unless it is --quiet. --stops counts instead how often the clock would
## stop in a century at each speed, with nobody watched and with five (three houses
## and two heads of states and houses, the watch handed on).

var _args := {"seed": 42, "years": 600, "keep": -1}
var _news: Array[String] = []
var _told := {}


func _ready() -> void:
	var flags := OS.get_cmdline_user_args()
	for arg in flags:
		var parts := arg.trim_prefix("--").split("=")
		if parts.size() == 2 and _args.has(parts[0]):
			_args[parts[0]] = int(parts[1])
	ToolWorld.keep_own_annals()
	if flags.has("--stops"):
		for followed: bool in [false, true]:
			_count_stops(flags, followed)
		get_tree().quit()
		return
	if flags.has("--watch"):
		_follow(flags.has("--quiet"))
	else:
		ToolWorld.live(_args, flags)
	var started := Time.get_ticks_usec()
	var all := Farewells.all()
	if flags.has("--deeds"):
		all.assign(DeedTales.all().filter(DeedTales.is_death).map(func(e: HistoryEvent) -> Dictionary:
			var p := GameState.get_person(e.subject_person_id)
			var own := Farewells.of_subject(p.person_id)
			return own if not own.is_empty() else {"kind": Farewells.PERSON, "event": p.death_event_id, "subject": p.person_id,
				"org": &"", "tick": p.death_tick, "marked": false, "pauses": false, "fell": false}))
	print("追憶 %d件（%.1fms）" % [all.size(), (Time.get_ticks_usec() - started) / 1000.0])
	var counts := {}
	var words := {}
	var slowest := 0.0
	for farewell in all:
		started = Time.get_ticks_usec()
		var said := Farewells.read(farewell)
		slowest = maxf(slowest, (Time.get_ticks_usec() - started) / 1000.0)
		counts[farewell["kind"]] = int(counts.get(farewell["kind"], 0)) + 1
		words[said["word"]] = int(words.get(said["word"], 0)) + 1
		print("\n■ [%s] %s%s　%s" % [said["label"], said["title"], "　「%s」" % said["epithet"]
			if said["epithet"] != "" else "", "＜%s＞" % said["word"] if said["word"] != "" else ""])
		print("  %s" % said["span"])
		print("  〔%s〕" % Farewells.line_of(farewell)["text"])
		print("  %s" % said["prose"])
		for fact: Array in said["facts"]:
			print("  %s：%s" % fact)
		for one: Dictionary in said["after"]:
			print("  → %s　%s" % [one["caption"], one["text"]])
		for line: String in [said["note"], said["watched"]]:
			if line != "":
				print("  ＊%s" % line)
	print("\n%s　%s　もっとも遅い一枚 %.1fms" % [counts, words, slowest])
	if flags.has("--watch"):
		print("\n==== 見守る者の知らせ %d件" % _news.size())
		for line in _news:
			print(line)
	print("\n==== いま見守るなら")
	for offer in Watching.offers():
		print("%s　%s" % [Watching.short_name_of(offer["id"]), offer["why"]])
	get_tree().quit()


## Every season with something in it that stops the clock is one stop, whatever else is
## on the same card.
func _count_stops(flags: PackedStringArray, followed: bool) -> void:
	ContentRegistry.ensure_loaded()
	SimTestHarness.fresh_world(_args["seed"])
	if not flags.has("--quiet"):
		GodPowerAPI.set_monster_spawn_rate(2.2)
	var ruptures := {}
	var rulers := {}         # a head of state gone: in the seat, or having stood aside
	var others := {}         # the great, and the houses of the first day
	var cards := {}          # whatever covers the screen, stopping the clock or not
	var at_speed := {1.0: {}, 2.0: {}, 4.0: {}}
	var listen := func(e: HistoryEvent) -> void:
		if int(NewsFeed.classify(e)["weight"]) == NewsFeed.Weight.MAJOR:
			ruptures[e.tick] = true
		for speed: float in at_speed:
			SimClock.time_scale = speed
			var due := Farewells.due(e)
			if due.is_empty():
				continue
			if bool(due["pauses"]):
				at_speed[speed][e.tick] = true
			if speed == 4.0 and Farewells.takes_the_screen(due):
				cards[e.tick] = true
			if due["kind"] == Farewells.REIGN:
				rulers[e.tick] = true
			elif bool(due["pauses"]):
				others[e.tick] = true
		SimClock.time_scale = 0.0
	EventBus.event_recorded.connect(listen)
	for i in int(_args["years"]) * SimConfig.TICKS_PER_YEAR:
		if followed:
			_hand_on()
			_fill_the_list()
		SimTestHarness.advance(1)
	EventBus.event_recorded.disconnect(listen)
	var every := func(sets: Array) -> float:
		var all := {}
		for one: Dictionary in sets:
			all.merge(one)
		return all.size() * 100.0 / float(_args["years"])
	print("種%d %s：百年に 変事%.1f　長の代替わり%.1f　偉人と名家%.1f" % [_args["seed"], "五人を見守る" if followed else "誰も見守らない",
		every.call([ruptures]), every.call([rulers]), every.call([others])])
	print("  どの速さでも止める場合 %.1f　いま 1倍 %.1f　2倍 %.1f　4倍 %.1f　（4倍で画面を覆う札 %.1f）" % [
		every.call([ruptures, rulers, others]), every.call([ruptures, at_speed[1.0]]), every.call([ruptures, at_speed[2.0]]),
		every.call([ruptures, at_speed[4.0]]), every.call([ruptures, cards])])


func _fill_the_list() -> void:
	if Watchlist.entries.size() >= Watchlist.MAX:
		return
	var ruler := GameState.get_current_leader(GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)[0].org_id)
	if ruler != null and Watchlist.entries.is_empty():
		Watchlist.watch(ruler.person_id)
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.is_noble() and GameState.get_current_leader(house.org_id) != null and Watchlist.entries.size() < Watchlist.MAX:
			Watchlist.watch(house.org_id if Watchlist.entries.size() < 4 else house.leader_person_id)


func _follow(quiet: bool) -> void:
	ContentRegistry.ensure_loaded()
	var ticks: int = _args["years"] * SimConfig.TICKS_PER_YEAR
	SimTestHarness.fresh_world(_args["seed"])
	EventBus.event_recorded.connect(_hear)
	_choose()
	if not quiet:
		GodPowerAPI.set_monster_spawn_rate(2.2)
	for i in ticks:
		SimTestHarness.advance(1)
		if i == ticks / 2 and not quiet:
			GodPowerAPI.set_harvest_modifier(0.35)
			GodPowerAPI.trigger_disaster(&"drought", &"", 1.5)
		_hand_on()
		if Watchlist.entries.is_empty():
			_choose()


## Whoever is gone is followed no more, but their successor is.
func _hand_on() -> void:
	for entry in Watchlist.entries.duplicate():
		if Watchlist.has_ended(entry["id"]):
			var heir := Farewells.successor_of(entry["id"])
			if heir == &"" or not Watchlist.pass_on(entry["id"], heir):
				Watchlist.unwatch(entry["id"])


func _choose() -> void:
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.is_noble() and GameState.get_current_leader(house.org_id) != null:
			Watchlist.watch(house.org_id)
			Watchlist.watch(house.leader_person_id)
			return


func _hear(e: HistoryEvent) -> void:
	var item := Watching.mark(e, NewsFeed.classify(e), _told)
	if item.has("watched"):
		_news.append("%s %s%s　%s" % [ChronicleText.year_short(e.tick), item["label"],
			"（遠縁）" if item["slight"] else "", item["text"]])
