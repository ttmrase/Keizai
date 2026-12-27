class_name CensusPace
extends RefCounted

## The pace of history, measured: Census --pace.
##
## The other tables of the census count what happened. This one says when, how
## often and for how long: whether the lines of the chronicle show the clock
## behind them, how far apart its hinges are, how long a family keeps a town, a
## rank or an office. Watched season by season while a world runs, because much
## of it (who holds a town, how near a rupture stands) is nowhere in the record.
##
## `shape` is what a run of several worlds is summed up in; the targets it is set
## against are in docs/DESIGN.md.

const Y := SimConfig.TICKS_PER_YEAR
## A town taken back by the family that lost it, within this: back and forth.
const GENERATION := 25 * Y
const YOUNG := 15 * Y
const READY_EVERY := 4
## Lines a season may have before it reads as a pile-up.
const CROWDED := 10

## key -> list of numbers, or a count; summed over the worlds of a run.
static var shape := {}

var _seen := 0
var _lords := {}          # town -> house
var _lost := {}           # "town|house" -> tick it was last lost
var _rank := {}           # house -> [title, since, counted]
var _by_right := {}       # "house|office" -> [house, since]
var _ready_since := {}
var _ready_longest := {}
var _ready_lines: Array[String] = []
var _lines_in := {}       # tick -> lines that matter
var _why_busy := {}       # tick -> a war ended or a regime fell
var _hinges: Array[int] = []
var _ruler_house := ""
var _forms := {}          # polity -> tick of the last change of form
var _upheaved := -(1 << 40)
var _characters := {}     # house -> [head, changes under that head]
var _changes_of := {}     # house -> changes of character in all
var _headlines_in := [0, 0, 0, 0]
var _ruptures: Array[int] = []
var _doctrines: Array[int] = []
var _longest_usec := 0
var _longest_at := 0
var _usecs: PackedInt32Array = []
var _log: Array[String] = []
var _world := {}


static func _add(to: Dictionary, key: String, n: Variant = 1) -> void:
	if n is Array:
		var list: Array = to.get_or_add(key, [])
		list.append_array(n)
	else:
		to[key] = to.get(key, 0) + n


func _count(key: String, n: Variant = 1) -> void:
	_add(_world, key, n)


func begin() -> void:
	for id: StringName in GameState.world.settlements:
		_lords[id] = GameState.world.settlements[id].ruling_house_id
	_seen = HistoryLog.buffer.size()
	_note_ranks(0)


## Runs one season and reads what it did.
func advance() -> void:
	var began := Time.get_ticks_usec()
	SimClock.advance_n_ticks_instant(1)
	var took := Time.get_ticks_usec() - began
	_usecs.append(took)
	if took > _longest_usec:
		_longest_usec = took
		_longest_at = SimClock.current_tick
	_read(SimClock.current_tick)


func _read(tick: int) -> void:
	var fresh: Array[HistoryEvent] = []
	for i in range(_seen, HistoryLog.buffer.size()):
		fresh.append(HistoryLog.buffer[i])
	_seen = HistoryLog.buffer.size()
	var lost_land := {}
	_note_land(tick, fresh, lost_land)
	for e in fresh:
		_note_event(e, tick)
	_note_ranks(tick, lost_land)
	_note_offices(tick)
	if tick % READY_EVERY == 0:
		_note_ready(tick)
	var realm := HouseRank.dominant_realm()
	var ruler := GameState.get_current_leader(realm.org_id) if realm != null else null
	if ruler != null and String(ruler.house_org_id) != _ruler_house:
		if _ruler_house != "":
			_count("支配家の交代")
		_ruler_house = String(ruler.house_org_id)


## A line of the main feed that is not the ordinary round of a family's life.
static func matters(e: HistoryEvent, item: Dictionary) -> bool:
	if e.description == "" or Retainers.is_service_household_event(e):
		return false
	match e.event_type:
		HistoryEvent.EventType.BIRTH, HistoryEvent.EventType.DEATH, HistoryEvent.EventType.MARRIAGE, \
		HistoryEvent.EventType.SUCCESSION:
			return int(item["weight"]) != NewsFeed.Weight.NONE
	return true


func _note_event(e: HistoryEvent, tick: int) -> void:
	var item := NewsFeed.classify(e)
	if matters(e, item):
		_lines_in[tick] = int(_lines_in.get(tick, 0)) + 1
		_count("節目の行")
	if int(item["weight"]) != NewsFeed.Weight.NONE:
		_count("見出し")
		_headlines_in[tick % Y] += 1
	if NewsFeed.is_turning_point(item):
		_count("転機 " + String(item["label"]))
		if _hinges.is_empty() or _hinges.back() != tick:
			_hinges.append(tick)
	var p := e.payload
	match e.event_type:
		HistoryEvent.EventType.INCIDENT:
			_count("破局 " + Incidents.label_of(StringName(p["incident_kind"])))
			_count("破局")
			if not _ruptures.is_empty():
				_count("破局の間", [int((tick - _ruptures.back()) / Y)])
			_ruptures.append(tick)
			_say(tick, Incidents.label_of(StringName(p["incident_kind"])))
		HistoryEvent.EventType.CONFLICT_DECLARED:
			if p.has("war"):
				_count("戦")
				_say(tick, "開戦(%s)" % p["war"].get("cause", ""))
		HistoryEvent.EventType.CONFLICT_RESOLVED:
			_why_busy[tick] = true
			if p.has("war_id"):
				_count("戦の年数", [int(p.get("years", 0))])
				_upheaved = tick
		HistoryEvent.EventType.SCHISM:
			var kind := String(p.get("schism_kind", ""))
			var org := GameState.get_organization(e.subject_org_id)
			if kind in ["refounding", "civil_war"]:
				_why_busy[tick] = true
				_upheaved = tick
				_count("国の交代" if kind == "refounding" else "国割れ")
				_say(tick, "%s(%s)" % [kind, p.get("reason", "")])
			elif org != null and org.kind == Organization.OrgKind.HOUSE:
				_count("家の誕生")
				_count("家の誕生 " + HousePartition.reason_label(StringName(kind)))
		HistoryEvent.EventType.DISSOLVED:
			var org := GameState.get_organization(e.subject_org_id)
			if org.kind == Organization.OrgKind.HOUSE:
				_count("家の終わり")
				_count("家の終わり 余り%d" % (tick % (5 * Y)))
			elif org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
				_why_busy[tick] = true
		HistoryEvent.EventType.POWER_TRANSFER:
			if bool(p.get("regime_change", false)):
				_why_busy[tick] = true
				_upheaved = tick
				_count("政変")
				_say(tick, "政変(%s)" % p.get("ground", ""))
			elif bool(p.get("honour", false)) and not p.has("war_id") and not p.has("intrigue"):
				_count("降格（王）" if bool(p.get("stripped", false)) else "叙勲（王）")
			elif String(p.get("reason", "")) == "revolt":
				_count("奪取")
				var house := GameState.get_organization(e.subject_org_id)
				if tick - house.founding_tick < YOUNG and house.parent_org_id == StringName(p["from_house_id"]):
					_count("奪取（十五年に満たぬ分家）")
		HistoryEvent.EventType.OFFICE:
			if String(p.get("action", "")) == "hereditary" and String(p.get("house", "")) != "":
				_count("家職となる")
		HistoryEvent.EventType.INTRIGUE:
			if String(p.get("action", "")) == "resolve":
				_count("政争 " + Intrigue.outcome_label(String(p.get("outcome", ""))))
		HistoryEvent.EventType.GREATNESS:
			_count("偉人")
		HistoryEvent.EventType.DOCTRINE:
			match String(p.get("action", "")):
				"born":
					_doctrines.append(tick)
					_count("思想の誕生")
				"adopted":
					_count("国是の採用")
				"state":
					if String(p.get("state", "")) == "faded":
						_count("思想の衰退")
		HistoryEvent.EventType.IDEOLOGY_SHIFT:
			if p.has("to_form"):
				var since: int = tick - int(_forms.get(e.subject_org_id, -(1 << 40)))
				_count("国のかたちの変化")
				if since < 30 * Y and tick - _upheaved >= 30 * Y:
					_count("三十年に満たぬかたちの変化")
				_forms[e.subject_org_id] = tick
			elif p.has("to_character"):
				_count("家の性格の変化")
				var head := String(e.subject_person_id)
				var entry: Array = _characters.get(e.subject_org_id, ["-", 0])
				if entry[0] == head:
					_count("一代に二度の性格の変化")
				_characters[e.subject_org_id] = [head, 1]
				_changes_of[e.subject_org_id] = int(_changes_of.get(e.subject_org_id, 0)) + 1


func _say(tick: int, what: String) -> void:
	_log.append("%d年%s" % [int(tick / Y), what])


const HOW := {"revolt": "奪取", "succession_of_service": "奉公", "inheritance": "血", "patronage": "恩賞",
	"thin_nobility": "引き上げ"}


func _note_land(tick: int, fresh: Array[HistoryEvent], lost_land: Dictionary) -> void:
	for id: StringName in _lords:
		var s: SettlementState = GameState.world.settlements[id]
		var before: StringName = _lords[id]
		if s.ruling_house_id == before:
			continue
		_lords[id] = s.ruling_house_id
		var old := GameState.get_organization(before)
		var how := "絶家"
		for e in fresh:
			if e.event_type != HistoryEvent.EventType.POWER_TRANSFER or e.subject_org_id != s.ruling_house_id:
				continue
			if e.payload.has("war_id"):
				how = "戦"
			elif bool(e.payload.get("house_rising", false)):
				how = HOW.get(String(e.payload.get("reason", "")), "他")
		_count("領主の交代")
		_count("領主の交代 " + how)
		lost_land[before] = true
		if old != null and old.is_active():
			_lost["%s|%s" % [id, before]] = tick
		var back := "%s|%s" % [id, s.ruling_house_id]
		if how != "戦" and tick - int(_lost.get(back, -(1 << 40))) < GENERATION:
			_count("一世代のうちの取り返し")


## A title is held from the season it is given to the season it changes, whether
## by a step of the peerage, a fall into service, a crown or an end.
func _note_ranks(tick: int, lost_land: Dictionary = {}) -> void:
	var now := {}
	var royals := HouseRank.royal_house_ids()
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing != Organization.Standing.NOBLE:
			continue
		now[house.org_id] = "王家" if royals.has(house.org_id) else HouseRank.TIER_NAMES[house.rank_tier]
	for id: StringName in now:
		if not _rank.has(id):
			_rank[id] = [now[id], tick, false]
			continue
		var held: Array = _rank[id]
		if held[0] == now[id]:
			continue
		var years := float(tick - int(held[1])) / Y
		_count("爵位の年数", [years])
		var crown: bool = "王家" in [held[0], now[id]]
		if not crown:
			_count("爵位の昇降")
			if years < 10.0 and bool(held[2]):
				_count("十年に満たぬ昇降")
			var up := HouseRank.TIER_NAMES.find(String(now[id])) > HouseRank.TIER_NAMES.find(String(held[0]))
			_count("爵位の昇り" if up else "爵位の降り")
			if up:
				_count("昇りまでの年", [int(years)])
			if up and lost_land.has(id):
				_count("領を失った季の昇格")
		_rank[id] = [now[id], tick, not crown]
	for id: StringName in _rank.keys():
		if not now.has(id):
			_count("爵位の年数", [float(tick - int(_rank[id][1])) / Y])
			_rank.erase(id)


func _note_offices(tick: int) -> void:
	var now := {}
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		for key: String in polity.hereditary_offices:
			# The same family in the same seat, though the state has been founded anew.
			now["%s|%s" % [polity.hereditary_offices[key], key]] = String(polity.hereditary_offices[key])
	for key: String in _by_right.keys():
		if now.get(key, "") != _by_right[key][0]:
			_count("家職の年数", [float(tick - int(_by_right[key][1])) / Y])
			_by_right.erase(key)
	for key: String in now:
		if not _by_right.has(key):
			_by_right[key] = [now[key], tick]


func _note_ready(tick: int) -> void:
	for p: Dictionary in Incidents.pressures():
		var kind: StringName = p["kind"]
		if float(p["ready"]) >= 1.0 and String(p["barred"]) == "":
			if not _ready_since.has(kind):
				_ready_since[kind] = tick
			var years := float(tick - int(_ready_since[kind])) / Y
			_ready_longest[kind] = maxf(float(_ready_longest.get(kind, 0.0)), years)
		else:
			_ready_since.erase(kind)
		_count("機運 %s" % p["label"], [float(p["ready"])])
	var realm := HouseRank.dominant_realm()
	_count("不満", [GameState.world.global_unrest])
	if realm != null:
		_count("正統性", [realm.legitimacy])


static func _median(list: Array) -> float:
	if list.is_empty():
		return 0.0
	var sorted := list.duplicate()
	sorted.sort()
	return float(sorted[int(sorted.size() / 2)])


static func _at_share(list: Array, share: float) -> float:
	if list.is_empty():
		return 0.0
	var sorted := list.duplicate()
	sorted.sort()
	return float(sorted[mini(sorted.size() - 1, int(share * sorted.size()))])


func finish(world_seed: int, label: String) -> void:
	var now := SimClock.current_tick
	var years := float(now) / Y
	var by_year := [0, 0, 0, 0, 0]
	var by_season := [0, 0, 0, 0]
	var total := 0
	var busiest := 0
	var busiest_at := 0
	var crowded := 0
	var empty_years := int(years)
	var last_year := -1
	for tick: int in _lines_in:
		var n: int = _lines_in[tick]
		by_year[int(tick / Y) % 5] += n
		by_season[tick % Y] += n
		total += n
		if int(tick / Y) != last_year:
			last_year = int(tick / Y)
			empty_years -= 1
		if not _why_busy.has(tick):
			crowded += int(n > CROWDED)
			if n > busiest:
				busiest = n
				busiest_at = tick
	_count("季の最大", [_most_of(by_season)])
	_count("見出しの季の最大", [_most_of(_headlines_in)])
	_count("一家の性格の変化", [0 if _changes_of.is_empty() else _changes_of.values().max()])
	var gap := 0
	var before := 0
	var gap_from := 0
	for tick: int in _hinges + [now]:
		if tick - before > gap:
			gap = tick - before
			gap_from = before
		before = tick
	var close := 0
	for i in range(2, _doctrines.size()):
		if _doctrines[i] - _doctrines[i - 2] < 15 * Y:
			close += 1
	var towns := GameState.world.settlements.size()
	print("── 歩み seed %d %s（%d町）" % [world_seed, label, towns])
	print("  節目の行%d 年の余り %s 季 %s／最多の季 %d行(%d年) 十行を越す季 %d／行のない年 %d" % [total,
		_shares(by_year), _shares(by_season), busiest, int(busiest_at / Y), crowded, empty_years])
	print("  転機 %d（%.1f年に一度） 最長の空白 %d年（%d年〜）" % [_hinges.size(), years / maxf(1.0, _hinges.size()),
		int(gap / Y), int(gap_from / Y)])
	print("  破局・政変: %s" % " ".join(_log))
	var ready: Array[String] = []
	for kind: StringName in Incidents.KIND_LABELS:
		var list: Array = _world.get("機運 " + Incidents.label_of(kind), [])
		ready.append("%s 中央%.2f 九分位%.2f 最大%.2f 満ちて%d年" % [Incidents.label_of(kind), _median(list),
			_at_share(list, 0.9), _at_share(list, 1.0), int(float(_ready_longest.get(kind, 0.0)))])
	print("  機運: %s" % "／".join(ready))
	print("  不満 中央%.2f 九分位%.2f 最大%.2f／正統性 中央%.2f 一分位%.2f" % [_median(_world["不満"]),
		_at_share(_world["不満"], 0.9), _at_share(_world["不満"], 1.0), _median(_world["正統性"]),
		_at_share(_world["正統性"], 0.1)])
	print("  領主の交代 %d（一町あたり%.0f年に一度）" % [_world.get("領主の交代", 0),
		years * towns / maxf(1.0, float(_world.get("領主の交代", 0)))])
	print("  爵位 中央%.0f年／家職 中央%.0f年 続いているもの %s" % [_median(_world.get("爵位の年数", [])),
		_median(_world.get("家職の年数", [])), " ".join(_by_right.values().map(
			func(x: Array) -> String: return "%d年" % int((now - int(x[1])) / Y)))])
	print("  思想 %s 三つが十五年に %d" % [" ".join(_doctrines.map(func(t: int) -> String: return str(int(t / Y)))), close])
	var said: Array[String] = []
	var keys := _world.keys()
	keys.sort()
	for key: String in keys:
		if not _world[key] is Array:
			said.append("%s %d" % [key, _world[key]])
	print("  数: %s" % "、".join(said))
	print("  最も長い季 %.1fms(%d季目) 九割九分位 %.1fms" % [_longest_usec / 1000.0, _longest_at,
		_at_share(Array(_usecs), 0.99) / 1000.0])

	for key: String in _world:
		_add(shape, key, _world[key])
	_add(shape, "世界")
	_add(shape, "年", years)
	_add(shape, "町年", years * towns)
	for i in 5:
		_add(shape, "余り%d" % i, by_year[i])
	for i in 4:
		_add(shape, "季%d" % i, by_season[i])
	_add(shape, "転機", _hinges.size())
	_add(shape, "空白", [int(gap / Y)])
	_add(shape, "最多", [busiest])
	_add(shape, "越す", crowded)
	_add(shape, "初めの思想", [int(_doctrines[0] / Y) if not _doctrines.is_empty() else 9999])
	_add(shape, "思想の密", close)
	_add(shape, "満ちて", [_ready_longest.values().max() if not _ready_longest.is_empty() else 0.0])
	_add(shape, "破局の数", [int(_world.get("破局", 0))])
	_add(shape, "続く家職", _by_right.values().map(func(x: Array) -> float: return float(now - int(x[1])) / Y))
	_add(shape, "最も長い季", [_longest_usec / 1000.0])


## The share, in hundredths, of whichever has the most.
static func _most_of(counts: Array) -> int:
	var total := 0
	for n: int in counts:
		total += n
	return roundi(100.0 * float(counts.max()) / maxf(1.0, total))


## How much of a list of years falls in its fullest run of `span` of them: a clock
## behind it shows as most of it in one place.
static func _heap(years: Array, span: int) -> String:
	var most := 0
	var at := 0
	for from: int in years:
		var n := years.filter(func(y: int) -> bool: return y >= from and y < from + span).size()
		if n > most:
			most = n
			at = from
	return "%d〜%d年に%d%%（%d回）" % [at, at + span - 1, roundi(100.0 * most / maxf(1.0, years.size())), years.size()]


static func _shares(counts: Array) -> String:
	var total := 0
	for n: int in counts:
		total += n
	return "/".join(counts.map(func(n: int) -> String: return "%d" % roundi(100.0 * n / maxf(1.0, total)))) + "%"


## The worlds of a run together, a line for each thing there is a target for. 静 is a
## world left alone, 動 one with troubles sent (--mode=eventful). A target is for the
## run as a whole, over several worlds, and single worlds stray past it: a turning point
## comes every 5 to 10 years by world untouched and every 4 to 9 in trouble. Rulers set
## that pace, and they reign 25 years: a divided country has two heads to lose.
static func sum_up(label: String) -> void:
	var n := float(shape.get("世界", 0))
	if n == 0.0:
		return
	var centuries := float(shape["年"]) / 100.0
	print("══ 歩みのまとめ %s：%d世界" % [label, int(n)])
	print("  年の余り %s（30%%まで）  季 %s（35%%まで）" % [_shares(range(5).map(func(i: int) -> int: return shape["余り%d" % i])),
		_shares(range(4).map(func(i: int) -> int: return shape["季%d" % i]))])
	print("  世界ごとの最大の季 %s 見出しでは %s（35%%まで）" % [shape["季の最大"], shape["見出しの季の最大"]])
	print("  最多の季 %s（10行まで） 越えた季 %d" % [shape["最多"], shape["越す"]])
	print("  転機 %.1f年に一度（静6〜10・動5〜7） 最長の空白 %s（多くは40まで）" % [centuries * 100.0 / maxf(1.0, shape["転機"]), shape["空白"]])
	print("  破局 %s（四つに三つは静2〜6・動6〜15） 満ちたまま %s（20年まで）" % [shape["破局の数"],
		(shape["満ちて"] as Array).map(func(y: float) -> int: return int(y))])
	print("  破局の間 中央%.0f年、%s" % [_median(shape.get("破局の間", [])), _heap(shape.get("破局の間", []), 4)])
	print("  戦 %.2f／百年（静0.3〜1・動0.5〜3） 年数 %s" % [shape.get("戦", 0) / centuries, shape.get("戦の年数", [])])
	print("  政変%d 国の交代%d 国割れ%d 支配家の交代%d" % [shape.get("政変", 0), shape.get("国の交代", 0),
		shape.get("国割れ", 0), shape.get("支配家の交代", 0)])
	print("  領主の交代 一町あたり%.1f年に一度（25） 取り返し%d 若い分家の奪取%d" % [
		float(shape["町年"]) / maxf(1.0, shape.get("領主の交代", 0)), shape.get("一世代のうちの取り返し", 0),
		shape.get("奪取（十五年に満たぬ分家）", 0)])
	print("  爵位 中央%.1f年（25以上、%d回） 十年に満たぬ昇降%d 領を失った季の昇格%d" % [_median(shape.get("爵位の年数", [])),
		(shape.get("爵位の年数", []) as Array).size(), shape.get("十年に満たぬ昇降", 0), shape.get("領を失った季の昇格", 0)])
	print("  爵位の昇り%d 降り%d 昇りまで%s" % [shape.get("爵位の昇り", 0), shape.get("爵位の降り", 0),
		_heap(shape.get("昇りまでの年", []), 2)])
	print("  家職 中央%.1f年（40以上、%d回） 続いているもの %d、合わせて%.1f年" % [_median(shape.get("家職の年数", [])),
		(shape.get("家職の年数", []) as Array).size(), (shape["続く家職"] as Array).size(),
		_median(shape.get("家職の年数", []) + (shape["続く家職"] as Array))])
	print("  三十年に満たぬかたちの変化%d／%d 一代に二度の性格%d／%d" % [shape.get("三十年に満たぬかたちの変化", 0),
		shape.get("国のかたちの変化", 0), shape.get("一代に二度の性格の変化", 0), shape.get("家の性格の変化", 0)])
	print("  一家の性格の変化 最も多い家 %s" % [shape["一家の性格の変化"]])
	print("  初めの思想 %s（多くは150年まで） 三つが十五年に%d 誕生%d" % [shape["初めの思想"], shape["思想の密"], shape.get("思想の誕生", 0)])
	print("  王の叙勲%d 降格%d" % [shape.get("叙勲（王）", 0), shape.get("降格（王）", 0)])
	print("  最も長い季 %s ms" % [(shape["最も長い季"] as Array).map(func(ms: float) -> String: return "%.0f" % ms)])
	var said: Array[String] = []
	var keys := shape.keys()
	keys.sort()
	for key: String in keys:
		if key.contains(" ") and not shape[key] is Array and not key.contains("余り"):
			said.append("%s %.1f" % [key, shape[key] / n])
	print("  一世界あたり: %s、家の誕生 %.1f、家の終わり %.1f" % ["、".join(said), shape.get("家の誕生", 0) / n, shape.get("家の終わり", 0) / n])
