extends Node

## Writes out every farewell a world has given — the reigns, the greats, the
## houses — for somebody to read. This is how the wording of game/farewells.gd
## was judged.
##
##   godot --headless --path . res://tools/Farewells.tscn -- --seed=42 --years=600
##
## --watch follows a noble house and its head from the first day, handing the
## watch on, and lists the headlines that brought. --quiet leaves the world alone.

var _args := {"seed": 42, "years": 600}
var _news: Array[String] = []
var _told := {}


func _ready() -> void:
	var flags := OS.get_cmdline_user_args()
	for arg in flags:
		var parts := arg.trim_prefix("--").split("=")
		if parts.size() == 2:
			_args[parts[0]] = int(parts[1])
	ContentRegistry.ensure_loaded()
	var ticks: int = _args["years"] * SimConfig.TICKS_PER_YEAR
	SimTestHarness.fresh_world(_args["seed"])
	if flags.has("--watch"):
		EventBus.event_recorded.connect(_hear)
		_choose()
	if not flags.has("--quiet"):
		GodPowerAPI.set_monster_spawn_rate(2.2)
	for i in ticks:
		SimTestHarness.advance(1)
		if i == ticks / 2 and not flags.has("--quiet"):
			GodPowerAPI.set_harvest_modifier(0.35)
			GodPowerAPI.trigger_disaster(&"drought", &"", 1.5)
		for entry in Watchlist.entries.duplicate():
			if Watchlist.has_ended(entry["id"]):
				var heir := Farewells.successor_of(entry["id"])
				if heir == &"" or not Watchlist.pass_on(entry["id"], heir):
					Watchlist.unwatch(entry["id"])
		if flags.has("--watch") and Watchlist.entries.is_empty():
			_choose()
	var started := Time.get_ticks_usec()
	var all := Farewells.all()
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
