class_name EventNames
extends RefCounted

## What the world's own historians call the things that happened.
##
## A war, a rupture, a fall at court, a real quarrel over a seat, a servant's
## revolt: each gets a proper name — 「レス岬の乱」「ハズ失脚事件」「ネデティ家督争い」
## — coined as the event is recorded and kept in its payload under KEY. So the
## grudge three generations on, the great general's citation and the history
## book can all say which one they mean.
##
## A name is narration. Nothing decides anything by reading one, coining one
## draws from no random stream, and none is kept in the saved state: the record
## itself holds them, and what is remembered here is read back off it. Renaming a
## town or a house afterwards does not rename what happened there.
##
## Most things stay unnamed — somebody standing aside, a quarrel that came to
## nothing, an elopement — so that a name means something. An event without one
## (those, and everything recorded before there were names) reads as "", and
## whoever asked says it the plain way.

## Where an event keeps its name.
const KEY := "event_name"
## A name longer than this is passed over while a shorter one will do: towns and
## houses can be renamed to twice the length.
const COMFORTABLE := 12
## And a surname longer than this leaves no room for the rest.
const SAYABLE := 8

const _DIGITS := ["", "一", "二", "三", "四", "五", "六", "七", "八", "九"]


# =================================================================== reading

## The name an event was given, or "".
static func of_event(e: HistoryEvent) -> String:
	return String(e.payload.get(KEY, "")) if e != null else ""


## The name of the thing an event is, or is part of: land that changed hands in
## the settlement of a war answers with the war's, a seat taken away by a quarrel
## with the quarrel's.
static func of_id(event_id: StringName) -> String:
	if event_id == &"":
		return ""
	_settle()
	return _names.get(event_id, "")


## What a quarrel at court is called, from the id the quarrel itself goes by
## (`intrigue` in a person's falls, `id` in its payloads).
static func of_intrigue(intrigue_id: String) -> String:
	_settle()
	return _by_intrigue.get(intrigue_id, "")


## A battle out of WarState.battles.
static func of_battle(war_id: StringName, fought: Dictionary) -> String:
	_settle()
	return _by_battle.get("%s|%d" % [war_id, int(fought.get("tick", 0))],
		CivilWar.battle_name(StringName(fought.get("settlement_id", ""))))


## "574年のアデボ騒動", or "574年の家督争い" where it has no name.
static func dated(event_id: StringName, tick: int, otherwise: String) -> String:
	var name := of_id(event_id)
	return "%sの%s" % [ChronicleText.year(tick), name if name != "" else otherwise]


## The event a chain of quarrels goes back to: a quarrel at court answers an
## older wrong, which may itself have been a quarrel answering one.
static func root_cause(cause_id: StringName) -> StringName:
	var walk := cause_id
	for depth in 32:
		var e := HistoryLog.find_event(walk)
		if e == null or e.event_type != HistoryEvent.EventType.INTRIGUE:
			break
		var older := StringName(e.payload.get("motive_cause", ""))
		if older == &"" or older == walk:
			break
		walk = older
	return walk


# ------------------------------------------------- what the record holds so far

## Read off the backbone from where the last reading stopped. Never saved, so a
## loaded world coins the same next name as one that was never put away.
static var _world: WorldState = null
static var _seen := 0
static var _last: StringName = &""
static var _names: Dictionary[StringName, String] = {}
static var _by_intrigue: Dictionary = {}
static var _by_battle: Dictionary = {}
static var _used: Dictionary = {}


## Reads on from where it was left; false if `until` (Time.get_ticks_usec) came
## before the end of the record.
static func read_on(until: int) -> bool:
	_settle(until)
	return _seen >= HistoryLog.backbone.size()


static func _settle(until := -1) -> void:
	var record := HistoryLog.backbone
	if _world != GameState.world or record.size() < _seen \
			or (_seen > 0 and record[_seen - 1].event_id != _last):
		_world = GameState.world
		_seen = 0
		_names = {}
		_by_intrigue = {}
		_by_battle = {}
		_used = {}
	if record.size() == _seen:
		return
	for i in range(_seen, record.size()):
		var e := record[i]
		var name := String(e.payload.get(KEY, ""))
		if name != "":
			_used[name] = true
			_names[e.event_id] = name
			if e.event_type == HistoryEvent.EventType.INTRIGUE:
				_by_intrigue[String(e.payload.get("id", ""))] = name
			elif e.payload.has("battle"):
				_by_battle["%s|%d" % [e.payload.get("war_id", ""), e.tick]] = name
		else:
			var whole := String(_names.get(StringName(e.payload.get("war_id", "")),
				_by_intrigue.get(String(e.payload.get("intrigue", "")), "")))
			if whole != "":
				_names[e.event_id] = whole
		if until >= 0 and i % 32 == 31 and Time.get_ticks_usec() >= until:
			_seen = i + 1
			_last = e.event_id
			return
	_seen = record.size()
	_last = record[_seen - 1].event_id


# =================================================================== coining

## The first of these nobody has used yet, best first. Another ingredient is
## tried before a number is; when every one is taken it is 「第二次」 the best.
## Ask and record back to back: a name is taken once its event is on the record.
static func coin(candidates: Array[String]) -> String:
	_settle()
	var fits: Array[String] = []
	var long: Array[String] = []
	for name in candidates:
		if name != "":
			(fits if name.length() <= COMFORTABLE else long).append(name)
	long.sort_custom(func(a: String, b: String) -> bool:
		return a.length() < b.length() if a.length() != b.length() else a < b)
	fits.append_array(long)
	for name in fits:
		if not _used.has(name):
			return name
	return "" if fits.is_empty() else again(fits[0])


## The next one of the same name: 「第二次レス岬の乱」, then 第三次.
static func again(name: String) -> String:
	_settle()
	var stem := name
	if stem.begins_with("第") and stem.contains("次"):
		stem = stem.substr(stem.find("次") + 1)
	var n := 2
	while _used.has("第%s次%s" % [_kanji(n), stem]):
		n += 1
	return "第%s次%s" % [_kanji(n), stem]


static func _kanji(n: int) -> String:
	if n >= 100:
		return str(n)
	var tens := int(n / 10)
	return ("" if tens == 0 else ("十" if tens == 1 else _DIGITS[tens] + "十")) + _DIGITS[n % 10]


## A payload with what its event is called in it — and nothing where it is called
## nothing, so that having the key is having a name.
static func stamped(payload: Dictionary, name: String) -> Dictionary:
	if name != "":
		payload[KEY] = name
	return payload


# Each of these offers one kind of name for one kind of thing, filled with one
# ingredient after another. Never a second kind of name for the same ingredient:
# 「ヘギ丘革命」 and 「ヘギ丘民衆革命」 are two things nobody could tell apart, and
# 「第二次ヘギ丘革命」 says at once which it was.

## A country that split. Called by the place that rose, and for what it rose.
static func war(rebel: Array[StringName], winner: Organization, ground: String,
		forced: bool) -> String:
	var biggest: SettlementState = null
	for id in rebel:
		var s: SettlementState = GameState.world.settlements.get(id)
		if s != null and (biggest == null or s.population > biggest.population):
			biggest = s
	var shape := "%s戦役"
	if forced or ground == "武力" or ground == "実力":
		shape = "%sの乱"
	elif ground == "民衆":
		shape = "%sの民乱"
	elif ground == "信仰":
		shape = "%s宗門の乱"
	return coin([_fill(shape, _place(biggest)), _fill("%sの乱", _surname(_house_behind(winner)))])


## The two halves at it again. They may both have been founded anew since.
static func renewed_war(a: Organization, b: Organization) -> String:
	for e in wars_between(a, b):
		if of_event(e) != "":
			return again(of_event(e))
	var here := _place(CivilWar.capital_of(a))
	var there := _place(CivilWar.capital_of(b))
	return coin(["%s・%s戦役" % [here, there] if here != "" and there != "" else "",
		"%s戦役" % here if here != "" else ""])


## The wars two states have fought, the latest first.
static func wars_between(a: Organization, b: Organization) -> Array[HistoryEvent]:
	var out: Array[HistoryEvent] = []
	for i in range(HistoryLog.backbone.size() - 1, -1, -1):
		var e: HistoryEvent = HistoryLog.backbone[i]
		if e.event_type == HistoryEvent.EventType.CONFLICT_DECLARED and e.payload.has("war") \
				and was_between(e, a, b):
			out.append(e)
	return out


## Whether a war was between these two states: whether its sides were what stood in
## the line of each of them when it began. A state that has since walked out of one
## of them was not a side of its own then.
static func was_between(declared: HistoryEvent, a: Organization, b: Organization) -> bool:
	var sides: Dictionary = declared.payload["war"]
	var x := StringName(sides.get("side_a", ""))
	var y := StringName(sides.get("side_b", ""))
	var then_a := _stood_at(_line_of_states(a), declared.tick)
	var then_b := _stood_at(_line_of_states(b), declared.tick)
	return then_a == x and then_b == y or then_a == y and then_b == x


static func battle(field: SettlementState) -> String:
	return coin([CivilWar.battle_name(field.id)])


static func excommunication(house: Organization) -> String:
	return coin([_fill("%s破門事件", _surname(house))])


## The head of a state dies where the state is governed from; anybody else is
## remembered by their own name.
static func assassination(victim: NotableIndividual, body: Organization) -> String:
	return coin([
		_fill("%sの変", _place(CivilWar.capital_of(body)))
			if body.kind == Organization.OrgKind.POLITICAL_SYSTEM else "",
		"%s暗殺事件" % victim.given_name,
		"%s・%s暗殺事件" % [victim.family_name, victim.given_name]])


static func capital_seizure(seat: SettlementState) -> String:
	return coin([_fill("%sの兵変", _place(seat))])


static func uprising(worst: SettlementState) -> String:
	return coin([_fill("%sの大一揆", _place(worst))])


## A regime that fell without a war, called by the capital it fell in.
static func regime_change(polity: Organization, winner: Organization, ground: String) -> String:
	var shape := "%sの政変"
	match ground:
		"実力":
			shape = "%sの変"
		"武力":
			shape = "%sの兵変"
		"民衆":
			shape = "%s革命"
		"信仰":
			shape = "%s神権革命"
	var place := _place(CivilWar.capital_of(polity))
	return coin([_fill(shape, place if place != "" else _surname(_house_behind(winner)))])


## A quarrel at court, once it is known who lost it and how badly. Who lost is told
## by the family, then by the one who fought it: a seat is only said to be lost
## (失脚) where one was.
static func intrigue(a: Organization, b: Organization, pa: NotableIndividual,
		pb: NotableIndividual, outcome: String, seat_lost: bool, retired: bool, major: bool) -> String:
	match outcome:
		"won":
			var shape := "%s排斥事件"
			if major:
				shape = "%sの大獄"
			elif retired:
				shape = "%sの獄"
			elif seat_lost:
				shape = "%s失脚事件"
			return coin([_fill(shape, _surname(b)), _fill(shape, _given(pb))])
		"backfired":
			return coin([_fill("%sの陰謀", _surname(a)), _fill("%sの陰謀", _given(pa))])
		"stalemate":
			# The elder house first, whichever of them began it: the same two at it
			# again are the second of the same thing.
			var turned := b.founding_tick < a.founding_tick \
				or (b.founding_tick == a.founding_tick and String(b.org_id) < String(a.org_id))
			var houses := _pair(_surname(b if turned else a), _surname(a if turned else b), "政争")
			return coin([houses if houses != ""
				else _pair(_given(pb if turned else pa), _given(pa if turned else pb), "政争")])
	return ""


## A seat fought over to the point of somebody leaving or being thrown out. One
## who stood aside made no history, and neither did a household in service.
static func succession(org: Organization, winner: NotableIndividual, loser: NotableIndividual,
		severity: String) -> String:
	if severity != "departure" and severity != "disinheritance":
		return ""
	var cast_out := severity == "disinheritance"
	# The elder of the two first, whoever won, for the same reason as above.
	var turned := loser.birth_tick < winner.birth_tick \
		or (loser.birth_tick == winner.birth_tick and String(loser.person_id) < String(winner.person_id))
	var first := loser if turned else winner
	var second := winner if turned else loser
	var between := _pair(_given(first), _given(second), "の争い")
	if org.kind == Organization.OrgKind.HOUSE:
		if not org.is_noble():
			return ""
		return coin([_fill("%s騒動" if cast_out else "%s家督争い", _surname(org)),
			_fill("%s廃嫡事件" if cast_out else "%s出奔事件", _given(loser)), between])
	if org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
		return coin([_fill("%s継承争い", _place(CivilWar.capital_of(org))), between])
	return coin([between, _pair(first.family_name, second.family_name, "の争い")])


## A family in service taking its lord's land — all of it. One county out of
## several is a loss; this is the end of a great house.
static func revolt(house: Organization, seized: StringName, ruined: bool) -> String:
	if not ruined:
		return ""
	return coin([_fill("%sの乱", _surname(house)),
		_fill("%sの下剋上", _place(GameState.world.settlements.get(seized))),
		_fill("%sの乱", _given(GameState.get_current_leader(house.org_id)))])


static func suppression(d: Doctrine, victim: NotableIndividual, fate: String) -> String:
	if victim == null:
		return coin(["%s禁圧" % d.name])
	return coin(["%sの獄" % victim.given_name if fate == "jailed"
		else "%s追放事件" % victim.given_name, "%s禁圧" % d.name])


## A sibling who will not serve the head of a great house, and takes half of it.
static func house_divided(house: Organization, challenger: NotableIndividual) -> String:
	if not house.is_noble():
		return ""
	return coin([_fill("%sの家割れ", _surname(house)), _fill("%s離反事件", _given(challenger))])


# --------------------------------------------------------------- ingredients

static func _fill(shape: String, part: String) -> String:
	return shape % part if part != "" else ""


static func _pair(a: String, b: String, what: String) -> String:
	return "%s・%s%s" % [a, b, what] if a != "" and b != "" and a != b else ""


## A house's surname; of one told from its namesakes by where it lives
## (「ハジ門のソベ」), only the last of it where the whole is too much to say.
static func _surname(house: Organization) -> String:
	var full := HouseNaming.surname_of(house.org_id) if house != null else ""
	return full if full.length() <= SAYABLE else full.substr(full.rfind("の") + 1)


static func _place(s: SettlementState) -> String:
	return s.display_name if s != null else ""


static func _given(person: NotableIndividual) -> String:
	return person.given_name if person != null else ""


## The family a challenge to the state belongs to, if it belongs to one.
static func _house_behind(org: Organization) -> Organization:
	if org == null or org.kind == Organization.OrgKind.HOUSE:
		return org
	var patron := GameState.get_organization(org.patron_house_id)
	if patron != null:
		return patron
	var head := GameState.get_current_leader(org.org_id)
	return GameState.get_organization(head.house_org_id) if head != null else null


## A state and every state it was founded out of, itself first.
static func _line_of_states(polity: Organization) -> Array[Organization]:
	var out: Array[Organization] = []
	var walk := polity
	while walk != null and not out.has(walk):
		out.append(walk)
		walk = GameState.get_organization(walk.parent_org_id)
	return out


## Which of a line of states stood in a given season.
static func _stood_at(line: Array[Organization], tick: int) -> StringName:
	for polity in line:
		if polity.founding_tick <= tick:
			return polity.org_id
	return &""
