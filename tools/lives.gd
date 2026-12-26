extends Node

## Writes out what the world says of its people: the lives, the epithets and the
## histories of the houses, for somebody to read. This is how the wording of
## game/biography.gd was judged.
##
##   godot --headless --path . res://tools/Lives.tscn -- --seed=42 --years=600 --lives=50 --houses=10
##
## ToolWorld says what world it is and how to keep it. --epithets lists everybody who
## has one. --with=coup,merit writes only the lives that hold something of that kind
## (see Biography._ORDER), for wording that is seldom needed. --deeds lists every deed
## with what is on the record of it, to hold any telling of them against.

var _args := {"seed": 42, "years": 600, "lives": 50, "houses": 10, "skip": 0, "keep": -1}


func _ready() -> void:
	var flags := OS.get_cmdline_user_args()
	var kinds: PackedStringArray = []
	for arg in flags:
		var parts := arg.trim_prefix("--").split("=")
		if parts.size() == 2 and parts[0] == "with":
			kinds = parts[1].split(",")
		elif parts.size() == 2 and _args.has(parts[0]):
			_args[parts[0]] = int(parts[1])
	ToolWorld.live(_args, flags)
	var started := Time.get_ticks_usec()
	LifeIndex.count_of_person(&"")
	print("索引: %d件を%.1fms" % [HistoryLog.buffer.size(), (Time.get_ticks_usec() - started) / 1000.0])
	if flags.has("--deeds"):
		_deeds()
	_epithets(flags.has("--epithets"))
	if kinds.is_empty():
		_lives()
	else:
		_lives_with(kinds)
	_houses()
	get_tree().quit()


func _deeds() -> void:
	for e in HistoryLog.buffer:
		if e.event_type == HistoryEvent.EventType.DEED:
			print("%d年 %s %s\n    %s" % [ChronicleText.year_of(e.tick), e.event_id, e.description, e.payload])


func _epithets(all: bool) -> void:
	var holders := 0
	var named := 0
	var words := {}
	var claims := {}
	var started := Time.get_ticks_usec()
	for id: StringName in GameState.people:
		var p := GameState.get_person(id)
		if p.role_history.is_empty() and p.office_history.is_empty():
			continue
		holders += 1
		for claim: Array in Biography.epithet_claims(p):
			claims[claim[0]] = int(claims.get(claim[0], 0)) + 1
		var word := Biography.epithet_word(id)
		if word != "":
			named += 1
			words[word] = int(words.get(word, 0)) + 1
			if all:
				print("  %s（%s）" % [Biography.epithet_of(id), ChronicleText.named(p)])
	print("異名 %d人 / 役職経験者 %d人 = %.1f%%（%.1fms）" % [named, holders,
		100.0 * named / maxf(1.0, holders), (Time.get_ticks_usec() - started) / 1000.0])
	print("  付いた: %s" % words)
	print("  資格: %s" % claims)


## Seat-holders and the rest in the order they were born, taken at even steps so
## that every century is read: three lives in four are of somebody who held a
## seat.
func _lives() -> void:
	var seated: Array[StringName] = []
	var plain: Array[StringName] = []
	for id: StringName in GameState.people:
		var p := GameState.get_person(id)
		(plain if p.role_history.is_empty() and p.office_history.is_empty() else seated).append(id)
	var wanted: int = _args["lives"]
	var lengths := 0
	var started := Time.get_ticks_usec()
	for id in seated:
		lengths += Biography.life_of(id).length()
	print("伝: 役職経験者 %d人、平均%.0f字、一人%.2fms" % [seated.size(), lengths / maxf(1.0, seated.size()),
		(Time.get_ticks_usec() - started) / 1000.0 / maxf(1.0, seated.size())])
	for group: Array in [[seated, wanted * 3 / 4], [plain, wanted - wanted * 3 / 4]]:
		var ids: Array[StringName] = group[0]
		var step := maxi(1, ids.size() / maxi(1, group[1]))
		for i in range(int(_args["skip"]) % step, ids.size(), step):
			_write(ids[i])


func _lives_with(kinds: PackedStringArray) -> void:
	var left: int = _args["lives"]
	for id: StringName in GameState.people:
		if left > 0 and Biography.moments_of(GameState.get_person(id)).any(
				func(m: Dictionary) -> bool: return kinds.has(m["kind"])):
			left -= 1
			_write(id)


func _write(id: StringName) -> void:
	var p := GameState.get_person(id)
	var epithet := Biography.epithet_of(id)
	print("\n■ %s%s　%s〜%s" % [ChronicleText.named(p), "　" + epithet if epithet != "" else "",
		ChronicleText.year_short(p.birth_tick), "" if p.is_alive() else ChronicleText.year_short(p.death_tick)])
	print(Biography.life_of(id))


## The founding houses first, then branches old and new.
func _houses() -> void:
	var all := GameState.organizations_of_kind(Organization.OrgKind.HOUSE, false)
	var step := maxi(1, all.size() / maxi(1, int(_args["houses"])))
	print("\n==== 家の歴史（%d家のうち）" % all.size())
	for i in range(int(_args["skip"]) % step, all.size(), step):
		var house := all[i]
		print("\n◆ %s　%s〜%s" % [house.formal_name(), ChronicleText.year_short(house.founding_tick),
			"" if house.is_active() else ChronicleText.year_short(house.dissolved_tick)])
		for part in Biography.of_house(house.org_id):
			print("【%s】%s" % [part["heading"], part["text"]])
