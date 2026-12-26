extends Node

## Development probe: runs several seeds for a long time and counts the rare
## things — regime changes, refoundings, ruptures — and how long a tick takes.
## This is how the frequency targets in docs/DESIGN.md were measured.
##
##   godot --headless --path . res://tools/Census.tscn -- --seeds=1,2,3 --years=1500 --mode=quiet
##
## --mode=quiet leaves the world alone; --mode=eventful pushes it the way the
## test harness's eventful_world does, repeatedly. --mode=monsters keeps monsters at
## 2.2 throughout, --mode=famine the harvest at 0.35, --mode=plenty ore and timber at
## 2.4, --mode=plague sends a plague every thirty years. --deeds writes every deed out.
##
## Two more columns, only when asked for:
##   --centuries  ms/tick of each century, to see whether an old world costs more
##   --hash       a fingerprint of the finished world and its chronicle, to prove
##                that a change made for speed moved nothing
##
## And the economy, asked for by --economy: every town's people, wealth, unrest
## and what its land can feed at years 100, 300 and 600, how often towns
## starved, what the roads carried, and how full the influence drawn from
## wealth and numbers stood. With it, --size=small|medium|large makes the worlds
## that wide, and --harvest= / --monsters= hold a dial there from the first day,
## or from the year --from= names.
##
## --world asks how the ground, the roads, the monsters and the deeds hold
## together: a line a century of deeds by kind, who died of them, uprisings, hunger
## and beasts abroad, and what the finished world looks like. --mode=stock is the
## life the screenshot world has had: 260 years of monsters, 160 of famine, then
## plenty.
## And the pace of history, asked for by --pace: when its lines fall, how far apart
## its hinges are, how long a town, a rank or an office is kept, and the longest
## season (see tools/census_pace.gd).

var _seeds: Array[int] = [11, 12, 13, 14, 15]
var _years := 1000
var _mode := "quiet"
var _centuries := false
var _hash := false
var _economy := false
var _size := "medium"
var _dials := {}
var _from := 0
var _economy_lines: Array[String] = []
var _deeds := false
var _world := false
var _pace: CensusPace = null
var _century_ms: Array[float] = []
var _century_ticks: Array[int] = []


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seeds="):
			_seeds.clear()
			for s in arg.split("=")[1].split(","):
				_seeds.append(int(s))
		elif arg.begins_with("--years="):
			_years = int(arg.split("=")[1])
		elif arg.begins_with("--mode="):
			_mode = arg.split("=")[1]
		elif arg == "--centuries":
			_centuries = true
		elif arg == "--hash":
			_hash = true
		elif arg == "--economy":
			_economy = true
		elif arg.begins_with("--size="):
			_size = arg.split("=")[1]
		elif arg.begins_with("--from="):
			_from = int(arg.split("=")[1])
		elif arg.begins_with("--harvest=") or arg.begins_with("--monsters="):
			_dials[arg.split("=")[0].trim_prefix("--")] = float(arg.split("=")[1])
		elif arg == "--deeds":
			_deeds = true
		elif arg == "--world":
			_world = true
		elif arg == "--pace":
			_pace = CensusPace.new()
	ContentRegistry.ensure_loaded()
	ToolWorld.keep_own_annals()
	var total_ms := 0
	var total_ticks := 0
	for world_seed in _seeds:
		WorldGenerator.generate(world_seed, {"size": _size})
		SimClock.start(0)
		SimClock.set_time_scale(0.0)
		if _from == 0:
			_turn_dials()
		var ticks := _years * SimConfig.TICKS_PER_YEAR
		if _pace != null:
			_pace = CensusPace.new()
			_pace.begin()
		var started := Time.get_ticks_msec()
		_run(ticks)
		var ms := Time.get_ticks_msec() - started
		total_ms += ms
		total_ticks += ticks
		_report(world_seed, ms, ticks)
		for line in _economy_lines:
			print(line)
		if _world:
			_report_world()
		if _pace != null:
			_pace.finish(world_seed, _mode)
		if _centuries:
			print("  百年ごとの ms/tick: %s" % " ".join(range(_century_ms.size()).map(
				func(i: int) -> String: return "%.2f" % (_century_ms[i] / maxf(1.0, _century_ticks[i])))))
		if _hash:
			print("  hash state %s chronicle %s" % [
				exact_text([GameState.to_dict(), RngService.to_dict()]).sha256_text(),
				_chronicle_hash()])
	print("== %s: %d seeds × %d年, %.3f ms/tick ==" % [_mode, _seeds.size(), _years,
		float(total_ms) / maxf(1.0, float(total_ticks))])
	if _pace != null:
		CensusPace.sum_up("%s・%s" % [_mode, _size])
	get_tree().quit(0)


func _turn_dials() -> void:
	if _dials.has("harvest"):
		GodPowerAPI.set_harvest_modifier(_dials["harvest"])
	if _dials.has("monsters"):
		GodPowerAPI.set_monster_spawn_rate(_dials["monsters"])


func _run(ticks: int) -> void:
	_century_ms.clear()
	_century_ticks.clear()
	_economy_lines.clear()
	_forget_economy()
	match _mode:
		"stock":
			GodPowerAPI.set_monster_spawn_rate(2.2)
			_advance(mini(ticks, 260 * SimConfig.TICKS_PER_YEAR))
			GodPowerAPI.set_harvest_modifier(0.55)
			GodPowerAPI.trigger_disaster(&"drought", &"", 1.3)
			_advance(clampi(ticks - SimClock.current_tick, 0, 162 * SimConfig.TICKS_PER_YEAR))
			GodPowerAPI.trigger_disaster(&"plague", &"", 1.0)
			GodPowerAPI.set_harvest_modifier(1.2)
			GodPowerAPI.set_ore_supply_rate(2.2)
			GodPowerAPI.set_monster_spawn_rate(0.9)
			_advance(maxi(0, ticks - SimClock.current_tick))
			return
		"monsters":
			GodPowerAPI.set_monster_spawn_rate(2.2)
		"famine":
			GodPowerAPI.set_harvest_modifier(0.35)
		"plenty":
			GodPowerAPI.set_ore_supply_rate(2.4)
			GodPowerAPI.set_wood_supply_rate(2.4)
		"plague":
			var round_ticks := 30 * SimConfig.TICKS_PER_YEAR
			while ticks > 0:
				GodPowerAPI.trigger_disaster(&"plague", &"", 1.0)
				_advance(mini(round_ticks, ticks))
				ticks -= round_ticks
			return
	if _mode != "eventful":
		_advance(ticks)
		return
	# The harness's eventful world, over and over: a hard stretch, then relief.
	var chunk := 2000
	var done := 0
	var round_index := 0
	while done < ticks:
		var step := mini(chunk, ticks - done)
		match round_index % 4:
			0:
				GodPowerAPI.set_monster_spawn_rate(2.2)
			1:
				GodPowerAPI.set_harvest_modifier(0.35)
				GodPowerAPI.trigger_disaster(&"drought", &"", 1.5)
			2:
				GodPowerAPI.set_harvest_modifier(1.2)
				GodPowerAPI.set_ore_supply_rate(2.4)
				GodPowerAPI.trigger_disaster(&"plague", &"", 1.2)
			3:
				GodPowerAPI.set_monster_spawn_rate(0.4)
		_advance(step)
		done += step
		round_index += 1


## The same ticks either way; with --centuries the clock is read at each century.
func _advance(ticks: int) -> void:
	if _pace != null or _economy or _world:
		for i in ticks:
			if _from > 0 and SimClock.current_tick == _from * SimConfig.TICKS_PER_YEAR:
				_turn_dials()
			if _pace != null:
				_pace.advance()
			else:
				SimClock.advance_n_ticks_instant(1)
			if _economy or _world:
				_note_economy()
		return
	if not _centuries:
		SimClock.advance_n_ticks_instant(ticks)
		return
	var per_century := 100 * SimConfig.TICKS_PER_YEAR
	while ticks > 0:
		var century := int(SimClock.current_tick / per_century)
		var step := mini(ticks, (century + 1) * per_century - SimClock.current_tick)
		var started := Time.get_ticks_usec()
		SimClock.advance_n_ticks_instant(step)
		while _century_ms.size() <= century:
			_century_ms.append(0.0)
			_century_ticks.append(0)
		_century_ms[century] += float(Time.get_ticks_usec() - started) / 1000.0
		_century_ticks[century] += step
		ticks -= step


## Every digit of every float. JSON rounds to fifteen by default, and a sum added
## up in another order differs only past that — until it tips a decision
## centuries later.
static func exact_text(value: Variant) -> String:
	return JSON.stringify(value, "", true, true)


## Every event in order, its words and its payload.
func _chronicle_hash() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for e in HistoryLog.buffer:
		ctx.update(("%s|%d|%s|%s|%s\n" % [e.event_id, e.tick, e.type_name(), e.description,
			exact_text(e.payload)]).to_utf8_buffer())
	return ctx.finish().hex_encode()


func _report(world_seed: int, ms: int, ticks: int) -> void:
	var counts := {}
	var incidents := {}
	var wars: Array[String] = []
	var greats: Array[String] = []
	var quarrels: Array[String] = []
	for e in HistoryLog.backbone:
		match e.event_type:
			HistoryEvent.EventType.INCIDENT:
				var kind: String = e.payload.get("incident_kind", "?")
				incidents[kind] = int(incidents.get(kind, 0)) + 1
			HistoryEvent.EventType.SCHISM:
				var sk := String(e.payload.get("schism_kind", ""))
				if e.payload.get("organization", {}).get("kind", "") == "POLITICAL_SYSTEM":
					counts["polity_" + sk] = int(counts.get("polity_" + sk, 0)) + 1
			HistoryEvent.EventType.POWER_TRANSFER:
				if bool(e.payload.get("regime_change", false)):
					counts["regime_change"] = int(counts.get("regime_change", 0)) + 1
				if bool(e.payload.get("escheat", false)):
					counts["escheat"] = int(counts.get("escheat", 0)) + 1
				if e.payload.has("battle"):
					counts["battles"] = int(counts.get("battles", 0)) + 1
				if e.payload.has("defector_house_id"):
					counts["defections"] = int(counts.get("defections", 0)) + 1
			HistoryEvent.EventType.GREATNESS:
				var field := String(e.payload.get("field", ""))
				counts["great_" + field] = int(counts.get("great_" + field, 0)) + 1
				greats.append("  ★%d年 [%s] %s" % [int(e.tick / 4),
					Greatness.field_label(field), e.description])
			HistoryEvent.EventType.OFFICE:
				var action := String(e.payload.get("action", ""))
				var office := String(e.payload.get("office", ""))
				if action == "appoint":
					counts["appoint_" + office] = int(counts.get("appoint_" + office, 0)) + 1
				elif action == "hereditary" and String(e.payload.get("house", "")) != "":
					counts["hereditary_" + office] = int(counts.get("hereditary_" + office, 0)) + 1
				elif action == "heirs" and bool(e.payload.get("reordered", false)):
					counts["heirs_reordered"] = int(counts.get("heirs_reordered", 0)) + 1
				elif action == "uji_chief":
					counts["uji_chief"] = int(counts.get("uji_chief", 0)) + 1
			HistoryEvent.EventType.INTRIGUE:
				if String(e.payload.get("action", "")) == "resolve":
					var outcome := String(e.payload.get("outcome", ""))
					counts["intrigue_" + outcome] = int(counts.get("intrigue_" + outcome, 0)) + 1
					var motive := String(e.payload.get("motive_kind", ""))
					if motive == "":
						motive = "ambition"
					counts["motive_" + motive] = int(counts.get("motive_" + motive, 0)) + 1
					var root := String(e.payload.get("motive_root_kind", ""))
					if root == "":
						root = "ambition"
					counts["root_" + root] = int(counts.get("root_" + root, 0)) + 1
					for fall in e.payload.get("falls", []):
						var fk := String(fall.get("kind", ""))
						counts["fall_" + fk] = int(counts.get("fall_" + fk, 0)) + 1
					if int(e.payload.get("motive_generations", 0)) >= 2 and outcome == "won":
						counts["revenge_3gen"] = int(counts.get("revenge_3gen", 0)) + 1
					if bool(e.payload.get("major", false)):
						counts["intrigue_major"] = int(counts.get("intrigue_major", 0)) + 1
					quarrels.append("  ⚔%d年 %s" % [int(e.tick / 4), e.description])
			HistoryEvent.EventType.DOCTRINE:
				var act := String(e.payload.get("action", ""))
				counts["doctrine_" + act] = int(counts.get("doctrine_" + act, 0)) + 1
				if act == "born":
					var dk := String(e.payload.get("derivation", ""))
					counts["derive_" + dk] = int(counts.get("derive_" + dk, 0)) + 1
					if not counts.has("first_doctrine_year"):
						counts["first_doctrine_year"] = int(e.tick / 4)
					quarrels.append("  ✎%d年 %s" % [int(e.tick / 4), e.description])
			HistoryEvent.EventType.CONFLICT_DECLARED:
				if e.payload.has("war"):
					var cause := String(e.payload["war"].get("cause", ""))
					counts["war_" + cause] = int(counts.get("war_" + cause, 0)) + 1
			HistoryEvent.EventType.CONFLICT_RESOLVED:
				if e.payload.has("war_id"):
					var outcome := String(e.payload.get("outcome", ""))
					counts["end_" + outcome] = int(counts.get("end_" + outcome, 0)) + 1
					wars.append("  %d年 %s %d年間 戦%d %s" % [int(e.tick / 4), outcome,
						int(e.payload.get("years", 0)), int(e.payload.get("battles", 0)),
						" / ".join(e.payload.get("aftermath", []))])
	print("seed %d: %.3f ms/tick  polities now %d  %s  incidents %s" % [world_seed,
		float(ms) / float(ticks),
		GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size(),
		counts, incidents])
	for line in wars:
		print(line)
	var officers := 0
	for id in GameState.people:
		if GameState.people[id].ever_held_office():
			officers += 1
	print("  偉人 %d人 / 役職経験者 %d人" % [greats.size(), officers])
	_report_deeds()
	_report_epithets()
	for line in greats:
		print(line)
	var live := {}
	for g in Grudges.live():
		live[g["kind"]] = int(live.get(g["kind"], 0)) + 1
	print("  政争・思想 %d行 / 生きている遺恨 %s" % [quarrels.size(), live])
	for line in quarrels.slice(0, 40):
		if line.begins_with("  ✎") or quarrels.find(line) < 6:
			print(line)
	var alive := 0
	var creeds: Array[String] = []
	for d in Doctrines.all():
		if d.is_alive():
			alive += 1
		for a in d.adoptions:
			creeds.append("%s(%d-%s)" % [d.name, int(int(a["start"]) / 4),
				"" if int(a["end"]) < 0 else str(int(int(a["end"]) / 4))])
	print("  思想 %d（存命%d） 国是: %s" % [Doctrines.all().size(), alive, ", ".join(creeds)])
	# How many were alive at once (each year since the first), and how far apart
	# revisions came.
	var now := SimClock.current_tick
	var most := 0
	var sum := 0
	var years := 0
	if not Doctrines.all().is_empty():
		var first := Doctrines.all()[0].born_tick
		for t in range(first, now, SimConfig.TICKS_PER_YEAR):
			var n := 0
			for d in Doctrines.all():
				var end := d.state_tick if d.state == "faded" else now + 1
				if d.born_tick <= t and t < end:
					n += 1
			most = maxi(most, n)
			sum += n
			years += 1
	var gaps: Array[float] = []
	for d in Doctrines.all():
		for i in range(1, d.thinkers.size()):
			gaps.append(float(int(d.thinkers[i]["tick"]) - int(d.thinkers[i - 1]["tick"])) / 4.0)
	var gap_mean := 0.0
	for g in gaps:
		gap_mean += g
	print("  思想の同時存命 最大%d 平均%.1f／改訂の間隔 平均%.0f年（%d回）" % [most,
		float(sum) / maxf(1.0, float(years)), gap_mean / maxf(1.0, float(gaps.size())), gaps.size()])
	# Seats: how long people held them.
	var tenures := {}
	for id in GameState.people:
		for r in GameState.people[id].office_history:
			var end := int(r.get("end", -1))
			if end < 0:
				continue
			var key := String(r.get("office", ""))
			var list: Array = tenures.get(key, [])
			list.append(float(end - int(r.get("start", 0))) / 4.0)
			tenures[key] = list
	var tenure_text: Array[String] = []
	for key in tenures:
		var total := 0.0
		for y in tenures[key]:
			total += float(y)
		tenure_text.append("%s %d回・平均%.0f年" % [Offices.LABELS.get(key, key), (tenures[key] as Array).size(),
			total / float((tenures[key] as Array).size())])
	print("  要職の在任: %s" % "、".join(tenure_text))
	_report_rank()
	for war in GameState.world.wars:
		print("  (進行中) %d年〜 front %.2f" % [int(war.start_tick / 4), war.front])



## What the top of the peerage rests on: for the five highest houses, their
## grounds by kind; and the same summed over every census run.
static var rank_kinds_total := {}


func _report_rank() -> void:
	var ctx := HouseRank.context(true)
	var ranked: Array = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.NOBLE:
			var grounds := HouseRank.grounds_of(house, ctx)
			ranked.append([HouseRank.standing_from(grounds), house, grounds])
	ranked.sort_custom(func(x, y): return x[0] > y[0])
	var kinds := {}
	for entry in ranked.slice(0, 5):
		for g in entry[2]:
			var k := String(g["kind"])
			kinds[k] = snappedf(float(kinds.get(k, 0.0)) + float(g["value"]), 0.01)
			rank_kinds_total[k] = float(rank_kinds_total.get(k, 0.0)) + float(g["value"])
	print("  上位5家の家格の根拠（合計）: %s" % [kinds])
	for entry in ranked.slice(0, 3):
		var parts: Array[String] = []
		for g in (entry[2] as Array).slice(0, 5):
			parts.append("%s %.2f" % [g["label"], g["value"]])
		print("    %s %s %.2f: %s" % [entry[1].formal_name(), HouseRank.title_of_house(entry[1]),
			entry[0], "、".join(parts)])
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		var seats: Array[String] = []
		for key in polity.offices:
			var holder := GameState.get_person(StringName(polity.offices[key].get("person", "")))
			seats.append("%s=%s" % [Offices.label_of(String(key), polity),
				holder.full_name if holder != null else "?"])
		print("  %s 要職: %s 家職:%s 跡目:%d家" % [polity.formal_name(), ", ".join(seats),
			polity.hereditary_offices.keys(), polity.heir_houses.size()])


## How many of each kind of deed, and who by.
func _report_deeds() -> void:
	var kinds := {}
	var seats := {}
	var dead := 0
	var total := 0
	for e in HistoryLog.buffer:
		if e.event_type != HistoryEvent.EventType.DEED:
			continue
		total += 1
		var kind := String(e.payload["kind"])
		kinds[kind] = int(kinds.get(kind, 0)) + 1
		var seat := String(e.payload.get("seat", "-"))
		seats[seat] = int(seats.get(seat, 0)) + 1
		dead += int(bool(e.payload.get("dead", false)))
		if _deeds:
			print("  %s %s" % [ChronicleText.year(e.tick), e.description])
	print("  逸話 %d件 %s 命を落とした者%d 座 %s" % [total, kinds, dead, seats])


## How many of those who ever held a seat are known by an epithet, which is
## meant to be one in ten or so: a name everybody has says nothing.
func _report_epithets() -> void:
	var holders := 0
	var words := {}
	var called := 0
	for id: StringName in GameState.people:
		var p := GameState.get_person(id)
		if p.role_history.is_empty() and p.office_history.is_empty():
			continue
		holders += 1
		var word := Biography.epithet_word(id)
		if word != "":
			called += 1
			words[word] = int(words.get(word, 0)) + 1
	print("  異名 %d人 / 座に就いた者 %d人（%.1f%%） %s" % [called, holders,
		100.0 * called / maxf(1.0, holders), words])


# --------------------------------------------------------------- the economy

## Town-seasons gone hungry in each century, and the towns counted in it.
var _hungry: Array[int] = []
var _counted: Array[int] = []
## Years of road closed, by the reason, and years of road there were.
var _shut := {}
var _road_years := 0


func _forget_economy() -> void:
	_hungry.clear()
	_counted.clear()
	_shut.clear()
	_road_years = 0
	_beside_plenty.clear()
	_beast_years.clear()
	_most_beasts = 0
	_people.clear()


func _note_economy() -> void:
	var tick := SimClock.current_tick
	var century := int((tick - 1) / (100 * SimConfig.TICKS_PER_YEAR))
	while _hungry.size() <= century:
		_hungry.append(0)
		_counted.append(0)
		_beside_plenty.append(0)
		_beast_years.append(0)
	if _world:
		_note_world(tick, century)
	var towns := GameState.world.settlements
	for id: StringName in towns:
		_hungry[century] += int(towns[id].starving)
		_counted[century] += 1
	if tick % SimConfig.TICKS_PER_YEAR == 0:
		for key: String in GameState.world.trade_flows:
			var cut := String(GameState.world.trade_flows[key].get("cut", ""))
			_road_years += 1
			if cut != "":
				_shut[cut] = int(_shut.get(cut, 0)) + 1
	var year := float(tick) / SimConfig.TICKS_PER_YEAR
	if _economy and year in [50.0, 100.0, 200.0, 300.0, 320.0, 400.0, 500.0, 600.0, 1000.0]:
		_economy_at(int(year))
	if tick == _years * SimConfig.TICKS_PER_YEAR:
		_economy_lines.append("  飢えた町・季の割合（世紀ごと）: %s" % " ".join(range(_hungry.size()).map(
			func(i: int) -> String: return "%.3f" % (float(_hungry[i]) / maxf(1.0, _counted[i])))))
		_economy_lines.append("  閉ざされた街道: %s／のべ%d街道・年" % [_shut, _road_years])


func _economy_at(year: int) -> void:
	var world := GameState.world
	_economy_lines.append("  %d年 人口%d 富%d 鉱%d 木%d 麦%d 不満%.2f 魔物%.2f 交易%.0f" % [year,
		int(world.global_population), int(world.global_wealth), int(world.global_ore),
		int(world.global_wood), int(world.global_food_stock), world.global_unrest,
		world.global_monster_threat_level, world.trade_volume])
	for id: StringName in world.settlements:
		var s: SettlementState = world.settlements[id]
		_economy_lines.append("    %s（%s・%s）人口%d／器%d 蓄え%.1f季 道%.2f 富%d 不満%.2f%s" % [s.display_name,
			s.terrain_label(), Industry.label(s.industry), int(s.population), int(s.capacity),
			s.food_seasons(), s.reach, int(s.wealth), s.unrest, " 飢" if s.starving else ""])
	var fed: Array[String] = []
	for file in DirAccess.get_files_at("res://data/power_profiles"):
		var id := StringName(file.get_basename())
		if not ContentRegistry.has_power_profile(id):
			continue
		for driver in ContentRegistry.get_power_profile(id).drivers:
			if String(driver.world_var_path) in ["global_wealth", "global_population",
					"world.settlements.avg_wealth", "trade_volume", "global_ore", "global_wood"]:
				fed.append("%s/%s %.0f%%" % [id, driver.label, 100.0 * driver.evaluate(
					WorldStateQuery.get_value(driver.world_var_path)) / driver.weight])
	_economy_lines.append("    勢力の源の満ち具合: %s" % "、".join(fed))


# ----------------------------------------------------- the world as one thing

## Town-seasons gone hungry while another town of the realm had a full granary,
## and years a beast was abroad at a town, by century.
var _beside_plenty: Array[int] = []
var _beast_years: Array[int] = []
var _most_beasts := 0
## How many people there were, every fifty years.
var _people: Array[int] = []


func _note_world(tick: int, century: int) -> void:
	var towns := GameState.world.settlements
	var full := {}
	for id: StringName in towns:
		if towns[id].food_stock >= towns[id].land_feeds():
			full[towns[id].controlling_org_id] = true
	for id: StringName in towns:
		_beside_plenty[century] += int(towns[id].starving and full.has(towns[id].controlling_org_id))
	if tick % SimConfig.TICKS_PER_YEAR == 0:
		var abroad := 0
		for id: StringName in towns:
			abroad += int(not Deeds.beast_at(towns[id], tick).is_empty())
		_beast_years[century] += abroad
		_most_beasts = maxi(_most_beasts, abroad)
	if tick % (50 * SimConfig.TICKS_PER_YEAR) == 0:
		_people.append(int(GameState.world.global_population))


func _report_world() -> void:
	var per_century := 100 * SimConfig.TICKS_PER_YEAR
	var deeds: Array[Dictionary] = []
	for i in _hungry.size():
		deeds.append({})
	for e: HistoryEvent in HistoryLog.buffer:
		var into: Dictionary = deeds[clampi(int((e.tick - 1) / per_century), 0, deeds.size() - 1)]
		var keys: Array[String] = []
		if e.event_type == HistoryEvent.EventType.DEED:
			keys.append(String(e.payload["kind"]))
			keys.append("all")
			if bool(e.payload.get("dead", false)):
				keys.append("dead")
		elif e.event_type == HistoryEvent.EventType.INCIDENT and e.payload.get("incident_kind", "") == "uprising":
			keys.append("uprising")
		for key in keys:
			into[key] = int(into.get(key, 0)) + 1
	for i in deeds.size():
		var seasons := maxf(1.0, _counted[i])
		print("  W %d世紀 逸話%d %s 飢%.3f 倉の隣で%.3f 獣%.2f町" % [i + 1, int(deeds[i].get("all", 0)), deeds[i],
			_hungry[i] / seasons, _beside_plenty[i] / seasons, _beast_years[i] / 100.0])
	var people: Array[float] = []
	var wealth: Array[float] = []
	var landmarks := 0
	var villages := 0
	for id: StringName in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		people.append(s.population)
		wealth.append(s.wealth)
		landmarks += s.landmarks.size()
		villages += s.villages_lost.size()
	print("  W 人口（五十年ごと） %s" % " ".join(_people.map(func(n: int) -> String: return str(n))))
	print("  W 町の人口 %d〜%d 富 %d〜%d 建物%d 失われた村%d 一時に%d町まで獣 閉路%s／%d" % [people.min(), people.max(),
		wealth.min(), wealth.max(), landmarks, villages, _most_beasts, _shut, _road_years])
