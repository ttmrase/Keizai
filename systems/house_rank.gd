class_name HouseRank
extends RefCounted

## 家格 — the standing a family carries by name rather than by force, and how
## much anyone bothers to care about it.
##
## The tier itself is read off what the house actually holds: land, influence,
## the crown, and how long it has been around. What makes it interesting is that
## its *weight* is not constant. A hereditary monarchy runs on pedigree, so a
## count outranks a merchant of twice his wealth; a popular republic barely
## notices. The same split runs through the guilds — a temple or a trading house
## wants well-born officers, a hunters' lodge wants someone who can fight.
##
## So rank is one number that means a great deal in one century and almost
## nothing in the next, without any of the systems that read it changing.

## Tier 0 is the lowest. A house below the bottom threshold is simply untitled.
const TIER_NAMES: Array[String] = ["男爵", "子爵", "伯爵", "侯爵", "公爵"]
const UNTITLED := "郷士"

## The families in service have their own ladder, and it sits entirely below the
## peerage: the highest of them still stands under the lowest baron. Almost all
## of them are 従士 — that is what being in service ordinarily means — and the
## rungs above are earned in their liege's quarrels rather than held by birth.
const SERVICE_TITLES: Array[String] = ["従士", "下級騎士", "騎士", "準男爵"]

## One scale both ladders are read on, so anywhere rank counts, a baronet counts
## for less than a baron without every caller having to know the two tables.
const NOBLE_PRECEDENCE_BASE := 4.0
const SERVICE_PRECEDENCE_STEP := 0.5

## Composite standing needed to reach each tier, highest first.
const TIER_THRESHOLDS: Array[float] = [2.35, 1.70, 1.05, 0.55, 0.0]

## What each strand of standing is worth. (See grounds_of for the rest.)
const LAND_WEIGHT := 0.85
const POWER_WEIGHT := 1.0
const CROWN_WEIGHT := 1.15
const OFFICE_WEIGHT := 0.45
const AGE_WEIGHT := 0.4
## Land beyond this many regions stops adding to a family's dignity.
const LAND_SATURATION := 3.0
## Years after which a house counts as fully established.
const AGE_SATURATION := 300.0

## Rank moves one step at a time, and a step once taken stands this long: a title
## is what a family is called for a generation, not how its last season went.
const MAX_TIER_STEP := 1
const HOLD_TICKS := 10 * SimConfig.TICKS_PER_YEAR
## And a title is grown into: a family is not raised again until a generation has
## borne the last, a short one or a long one by a measure of each title's own, so
## that a baron's great-grandson may be a duke and no two climb in step.
const RISE_AFTER := 25 * SimConfig.TICKS_PER_YEAR
const RISE_AFTER_SPREAD := 35 * SimConfig.TICKS_PER_YEAR
## Nor for one good season: its standing has to have asked for more this long, and
## by more than a little.
const PROVEN_FOR := 10 * SimConfig.TICKS_PER_YEAR
const RISE_MARGIN := 0.2
## A family that has lost ground is not raised for as long again.
const HOLD_AFTER_LOSS := 10 * SimConfig.TICKS_PER_YEAR
## How far a family must fall short of its rank before it loses it, and how far it
## must have outgrown another to be given that other's place where all are taken.
const FALL_MARGIN := 0.25
const DISPLACE_MARGIN := 0.35

## Kept in last_fired_tick: when a family's rank last moved, when it last lost a
## county, when it was last seen wearing a crown, and since when its standing has
## been above its title.
const RANKED := &"rank"
const LOST_LAND := &"lost_land"
const CROWNED := &"crowned"
const OUTGROWN := &"outgrown"


## Every family's place, or with `due_only` those whose season it is (see Phase).
static func refresh_all(tick: int, due_only := false) -> void:
	_rank_service_houses(tick, due_only)

	# The peerage is the nobility's own order of precedence. A retainer family
	# stands outside it entirely — that is what being a retainer means — and
	# ranking them alongside would give the world thirty-two dukes.
	#
	# So does the royal house, at the other end. A title is a thing the crown
	# grants; a crown that granted itself one would be standing in its own order
	# of precedence, which is not what a crown is. While a family wears it they
	# hold no county title at all, and the duke's place they vacate goes to
	# somebody else — one of the things a dynasty actually loses on the way up.
	var royals := royal_house_ids()
	var peers: Array[Organization] = []
	var turn: Array[Organization] = []
	var settled := not _is_a_crown_waiting()
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if royals.has(house.org_id):
			# Held no title means holds no title. Leaving the old tier standing in
			# the field while the name reads 王家 puts a third marquess in a
			# country with room for two, and takes his place out of the quota
			# without taking him out of the count.
			house.rank_tier = 0
			house.last_fired_tick[CROWNED] = tick
		elif house.standing == Organization.Standing.NOBLE:
			peers.append(house)
			# Whoever has laid down a crown is not left a season without a name.
			if Phase.is_due(house, tick, due_only) or (settled and _is_seated_afresh(house, tick)):
				turn.append(house)
	if turn.is_empty():
		return

	# What each family's standing rests on, counted ground by ground. The
	# context is built fresh: appointments made this season count this season.
	var ctx := context(true)
	for house in peers:
		# A family newly among them, or out of a save that never kept this, is read
		# before anybody is weighed against it.
		if turn.has(house) or is_zero_approx(house.dignity):
			house.dignity = standing_from(grounds_of(house, ctx))
	# Order matters: a peerage is comparative. Ties break on org id so a replay of
	# the same world produces the same order of precedence.
	turn.sort_custom(_outranks)
	for house in turn:
		_settle_rank(house, peers, tick)


static func _outranks(a: Organization, b: Organization) -> bool:
	return a.dignity > b.dignity if not is_equal_approx(a.dignity, b.dignity) \
		else String(a.org_id) < String(b.org_id)


## A family rises when its standing asks for it and there is a place: an empty
## one, or one whose holder it has plainly outgrown. It falls when its standing no
## longer carries what it is called. Either way one step, and not again for
## HOLD_TICKS.
static func _settle_rank(house: Organization, peers: Array[Organization], tick: int) -> void:
	var tier := house.rank_tier
	if _is_seated_afresh(house, tick):
		_seat(house, peers, tick)
		return
	if tier == TIER_NAMES.size() - 1 or house.dignity < _bar(tier + 1) + RISE_MARGIN:
		house.last_fired_tick.erase(OUTGROWN)
	elif not house.last_fired_tick.has(OUTGROWN):
		house.last_fired_tick[OUTGROWN] = tick
	if not _may_move(house, tick):
		return
	if _room_at(tier, peers, house) < 0 and _lowest_at(tier, peers) == house:
		_move(house, tier - MAX_TIER_STEP, tick)
	elif tier > 0 and house.dignity < _bar(tier) - FALL_MARGIN:
		_move(house, tier - MAX_TIER_STEP, tick)
	elif house.last_fired_tick.has(OUTGROWN) and tick >= may_rise_from(house) \
			and tick - int(house.last_fired_tick[OUTGROWN]) >= PROVEN_FOR \
			and tick - int(house.last_fired_tick.get(LOST_LAND, -999999)) >= HOLD_AFTER_LOSS:
		if _room_at(tier + 1, peers, house) <= 0:
			var other := _lowest_at(tier + 1, peers)
			if other == null or other.rank_tier != tier + 1 or not _may_move(other, tick) \
					or house.dignity < other.dignity + DISPLACE_MARGIN:
				return
			_move(other, tier, tick)
		_move(house, tier + MAX_TIER_STEP, tick)


static func _may_move(house: Organization, tick: int) -> bool:
	return tick - int(house.last_fired_tick.get(RANKED, -999999)) >= HOLD_TICKS


## The first season in which a family could be given a higher title than the one it
## bears.
static func may_rise_from(house: Organization) -> int:
	var last := int(house.last_fired_tick.get(RANKED, -999999))
	return last + RISE_AFTER + Phase.wait_of("rise:%s:%d" % [house.org_id, last], RISE_AFTER_SPREAD)


## Whether a throne that goes by blood stands empty: whose house it left is not
## settled until somebody sits on it.
static func _is_a_crown_waiting() -> bool:
	for realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		if realm.ideology != null and GameState.get_current_leader(realm.org_id) == null \
				and realm.ideology.legitimacy_basis == PoliticalSystemAxes.LegitimacyBasis.HEREDITARY:
			return true
	return false


## The families of the first day, and one that has just laid down a crown, are
## given the rank they stand at rather than made to climb to it from the bottom.
static func _is_seated_afresh(house: Organization, tick: int) -> bool:
	return tick == 0 or _has_no_title_yet(house)


## Whether it has worn a crown since it was last given a title.
static func _has_no_title_yet(house: Organization) -> bool:
	return int(house.last_fired_tick.get(CROWNED, -999999)) > int(house.last_fired_tick.get(RANKED, -999999))


static func _seat(house: Organization, peers: Array[Organization], tick: int) -> void:
	var tier := 0
	for wanted in range(1, TIER_NAMES.size()):
		if house.dignity >= _bar(wanted) and _room_at(wanted, peers, house) > 0:
			tier = wanted
	house.rank_tier = 0
	_move(house, tier, tick, true)


static func _move(house: Organization, tier: int, tick: int, seated := false) -> void:
	var previous := house.rank_tier
	house.rank_tier = tier
	house.last_fired_tick[RANKED] = tick
	house.last_fired_tick.erase(OUTGROWN)
	if tier != previous and house.founding_tick < tick:
		_chronicle(house, previous, tick, ChronicleText.titled_after_the_crown(house, tick) if seated else "")


static func _bar(tier: int) -> float:
	return TIER_THRESHOLDS[TIER_NAMES.size() - 1 - tier]


## How high the n-th house in order of precedence may stand: there is room for one
## duke in a country, not eight. Without it every family that owns three counties
## is a duke and the peerage stops meaning anything.
const TIER_QUOTA: Array[int] = [4, 3, 3, 2, 2, 2, 1, 1]


## Places left at a rank or above it, not counting this house. Below zero when even
## without it there are too many.
static func _room_at(tier: int, peers: Array[Organization], but: Organization) -> int:
	if tier <= 0:
		return peers.size()
	var room := 0
	for cap in TIER_QUOTA:
		room += int(cap >= tier)
	for peer in peers:
		if peer != but and peer.rank_tier >= tier:
			room -= 1
	return room if but.rank_tier < tier else room - 1


## The least of those who stand at a rank or above it.
static func _lowest_at(tier: int, peers: Array[Organization]) -> Organization:
	var lowest: Organization = null
	for peer in peers:
		if peer.rank_tier < tier:
			continue
		if lowest == null or peer.rank_tier < lowest.rank_tier \
				or (peer.rank_tier == lowest.rank_tier and _outranks(lowest, peer)):
			lowest = peer
	return lowest


# --------------------------------------------------------- the grounds of rank

## What a family's standing rests on, item by item, so that "why is this house
## a marquess?" has an answer anyone can read: three regents, first of the heir
## houses, a war won in command, two counties, two centuries, the chief house of
## its 氏 — and the marks against it. The standing is exactly the sum.
##
## Deliberately unnormalized: the thresholds are absolute, so a world where every
## house is poor has no dukes rather than crowning its least poor.
const PRESENCE_WEIGHT := 0.6
const HISTORY_PER_TERM := 0.12
const HISTORY_CAP := 0.45
const HISTORY_FADE_YEARS := 200.0
const HEREDITARY_WEIGHT := 0.3
const HEIR_WEIGHTS: Array[float] = [0.45, 0.3, 0.2]
const IN_LAW_WEIGHT := 0.35
const UJI_CHIEF_WEIGHT := 0.25
const TITLE_WEIGHT := 0.06
const MERIT := {"general": {"victory": 0.35, "defeat": -0.25},
	"strategist": {"victory": 0.25, "defeat": -0.12}}
const MERIT_FADE_YEARS := 150.0
const BLEMISH_FADE_YEARS := 100.0
## What its people did when the times came to them (see Deeds; "hunt" by how it
## went). Small beside an office or a county, and wholly gone in time.
const DEED := {"slain": 0.15, "both": 0.18, "driven": 0.08, "fell": 0.06, "open": 0.12, "stay": 0.12, "build": 0.15,
	"hoard": -0.12, "flee": -0.15}
const DEED_FADE_YEARS := 40.0
const DEED_GONE_YEARS := 120
const DEED_CAP := 0.3
const DEED_LABELS := {"slain": "武勲（魔物討ち）", "both": "武勲（魔物討ち）",
	"driven": "武勲（魔物を退ける）", "fell": "武勲（魔物に挑む）",
	"open": "事績（倉を開く）", "stay": "事績（疫病に留まる）", "build": "事績（普請）",
	"hoard": "悪評（買い占め）", "flee": "悪評（町を捨てる）"}

const ROMAN_COUNT := ["", "一代", "二代", "三代", "四代", "五代", "六代", "七代", "八代", "九代"]

static var _ctx: Dictionary = {}
static var _ctx_tick := -1
static var _ctx_world: WorldState = null


## Everything the grounds of every house are read from, gathered in one pass.
static func context(fresh := false) -> Dictionary:
	var tick := SimClock.current_tick
	if not fresh and _ctx_tick == tick and _ctx_world == GameState.world and not _ctx.is_empty():
		return _ctx
	var strongest := 1.0
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.NOBLE:
			strongest = maxf(strongest, house.power_score)
	var current := {}
	var heirs := {}
	var in_laws := {}
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		for key in polity.offices:
			var holder: StringName = StringName(polity.offices[key].get("house", ""))
			var list: Array = current.get(holder, [])
			list.append([String(key), polity])
			current[holder] = list
		for i in polity.heir_houses.size():
			var id: StringName = polity.heir_houses[i]
			heirs[id] = mini(int(heirs.get(id, 99)), i)
		if polity.ideology != null \
				and polity.ideology.legitimacy_basis == PoliticalSystemAxes.LegitimacyBasis.HEREDITARY:
			for id in Offices.in_law_houses(GameState.get_current_leader(polity.org_id)):
				in_laws[id] = true
	_ctx = {
		"tick": tick,
		"strongest": strongest,
		"crowned": _crowned_houses(),
		"officed": _houses_holding_office(),
		"current": current,
		"history": _terms_by_house(),
		"heirs": heirs,
		"in_laws": in_laws,
	}
	_ctx_tick = tick
	_ctx_world = GameState.world
	return _ctx


## house id -> the records of every great office its people have held. Added up
## again only when somebody has been given one: this is everybody who ever held an
## office, and it is asked nearly every season.
static func _terms_by_house() -> Dictionary:
	var signature := [GameState.world, GameState.appointments_made()]
	if signature != _terms_signature:
		_terms_signature = signature
		_terms = {}
		for p in GameState.people_with_office():
			for record: Dictionary in p.office_history:
				(_terms.get_or_add(StringName(record.get("house", "")), []) as Array).append(record)
	return _terms


static var _terms_signature: Array = []
static var _terms: Dictionary = {}


static func standing_from(grounds: Array) -> float:
	var total := 0.0
	for g in grounds:
		total += float(g["value"])
	return total


## The grounds of a family's standing: [{label, value, kind}], largest first.
## kind is one of presence, land, crown, organization, office, history,
## hereditary, heir, in_law, merit, deed, uji, age, honour, title, blemish.
static func grounds_of(house: Organization, ctx: Dictionary = {}) -> Array:
	if ctx.is_empty():
		ctx = context()
	var out: Array = []
	if house == null:
		return out
	var tick: int = ctx["tick"]
	var add := func(kind: String, label: String, value: float) -> void:
		if not is_zero_approx(value):
			out.append({"kind": kind, "label": label, "value": value})

	add.call("presence", "家勢", PRESENCE_WEIGHT * clampf(house.power_score / float(ctx["strongest"]), 0.0, 1.0))
	add.call("land", "所領%d" % house.held_settlement_ids.size(),
		LAND_WEIGHT * clampf(house.held_settlement_ids.size() / LAND_SATURATION, 0.0, 1.0))
	if (ctx["crowned"] as Dictionary).has(house.org_id):
		add.call("crown", "国の長を出している", CROWN_WEIGHT)
	if (ctx["officed"] as Dictionary).has(house.org_id):
		add.call("organization", "ギルド・派閥の長", OFFICE_WEIGHT)
	for entry in ctx["current"].get(house.org_id, []):
		var key: String = entry[0]
		var polity: Organization = entry[1]
		add.call("office", "%s（現任）" % Offices.label_of(key, polity), Offices.weight_of(key, polity))

	# What its people held before: a seat counted once per holder, older terms
	# fading but never gone.
	var terms := {}
	for record in ctx["history"].get(house.org_id, []):
		var key := String(record.get("office", ""))
		if Offices.WAR_SEATS.has(key):
			continue
		var ended := int(record.get("end", -1))
		if ended < 0:
			continue
		var age := float(tick - ended) / SimConfig.TICKS_PER_YEAR
		var fade := 0.4 + 0.6 * exp(-age / HISTORY_FADE_YEARS)
		var t: Dictionary = terms.get(key, {"n": 0, "value": 0.0})
		t["n"] = int(t["n"]) + 1
		t["value"] = float(t["value"]) + HISTORY_PER_TERM * float(Offices.WEIGHT.get(key, 0.3)) * fade
		terms[key] = t
	var term_keys := terms.keys()
	term_keys.sort()
	for key in term_keys:
		var t: Dictionary = terms[key]
		var n := int(t["n"])
		add.call("history", "%s %s" % [Offices.LABELS.get(key, key),
			ROMAN_COUNT[n] if n < ROMAN_COUNT.size() else "%d代" % n],
			minf(float(t["value"]) * 4.0, HISTORY_CAP))

	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		for key in polity.hereditary_offices:
			if StringName(polity.hereditary_offices[key]) == house.org_id:
				add.call("hereditary", "家職：%s" % Offices.label_of(String(key), polity), HEREDITARY_WEIGHT)
	if (ctx["heirs"] as Dictionary).has(house.org_id):
		var rank: int = ctx["heirs"][house.org_id]
		add.call("heir", "跡目家 第%s位" % ["一", "二", "三"][clampi(rank, 0, 2)],
			HEIR_WEIGHTS[clampi(rank, 0, HEIR_WEIGHTS.size() - 1)])
	if (ctx["in_laws"] as Dictionary).has(house.org_id):
		add.call("in_law", "国の長の外戚", IN_LAW_WEIGHT)

	var won := 0.0
	var lost := 0.0
	for merit in house.merits:
		if merit.has("deed"):
			continue
		var table: Dictionary = MERIT.get(String(merit.get("office", "")), {})
		var value: float = float(table.get(String(merit.get("result", "")), 0.0))
		var age := float(tick - int(merit.get("tick", tick))) / SimConfig.TICKS_PER_YEAR
		value *= 0.3 + 0.7 * exp(-age / MERIT_FADE_YEARS)
		if value > 0.0:
			won += value
		else:
			lost += value
	add.call("merit", "武功", won)
	add.call("merit", "敗戦の責", lost)
	var deeds := _deed_ground(house, tick)
	if not deeds.is_empty():
		out.append(deeds)

	if Offices.is_uji_chief(house):
		add.call("uji", "%sの長者" % HouseNaming.uji_label(house.uji_id), UJI_CHIEF_WEIGHT)
	var years := float(tick - house.founding_tick) / SimConfig.TICKS_PER_YEAR
	add.call("age", "家の古さ %d年" % int(years), AGE_WEIGHT * clampf(years / AGE_SATURATION, 0.0, 1.0))
	# What the crown has said about them, worth something for as long as anyone
	# remembers the reign that said it — and the title itself, a little.
	add.call("honour", "叙勲" if house.honour > 0.0 else "咎め", house.honour)
	if house.standing == Organization.Standing.NOBLE:
		add.call("title", "爵位（%s）" % tier_name(house.rank_tier), TITLE_WEIGHT * float(house.rank_tier))

	var marks := 0.0
	for mark in house.blemishes:
		var age := float(tick - int(mark.get("tick", tick))) / SimConfig.TICKS_PER_YEAR
		marks -= float(mark.get("weight", 0.3)) * (0.3 + 0.7 * exp(-age / BLEMISH_FADE_YEARS))
	add.call("blemish", "汚点", marks)

	out.sort_custom(func(x, y): return absf(float(x["value"])) > absf(float(y["value"])))
	return out


## The deeds of a house's people as one ground, called by the one that weighs most
## of those on the side it comes down on.
static func _deed_ground(house: Organization, tick: int) -> Dictionary:
	var total := 0.0
	var best := {}
	for merit: Dictionary in house.merits:
		# What was done under a call on one place is a tale and no ground (see Deeds).
		if not merit.has("deed") or bool(merit.get("called", false)):
			continue
		var years := float(tick - int(merit["tick"])) / SimConfig.TICKS_PER_YEAR
		var key := String(merit["result"]) if merit["deed"] == "hunt" else String(merit["deed"])
		if years >= DEED_GONE_YEARS or not DEED.has(key):
			continue
		var value := float(DEED[key]) * exp(-years / DEED_FADE_YEARS)
		total += value
		var side := value > 0.0
		if not best.has(side) or absf(value) > absf(float(best[side][0])):
			best[side] = [value, key]
	if is_zero_approx(total):
		return {}
	return {"kind": "deed", "label": DEED_LABELS[best[total > 0.0][1]], "deed": best[total > 0.0][1],
		"value": clampf(total, -DEED_CAP, DEED_CAP)}


## Favour above which a family in service is worth a rung, per rung. Almost
## nobody clears the first: standing in service is earned in a liege's quarrels,
## and most families are never asked to take a side.
const SERVICE_THRESHOLDS: Array[float] = [0.35, 0.75, 1.2]
## And what a season of nobody asking is worth, which is a little less each time.
const FAVOUR_DECAY := 0.004
const SERVICE_MARGIN := 0.09


## What a knighthood is worth is settled by the whole world, not by the house
## that granted it. A liege may knight whoever it likes among its own servants
## and nobody outside can stop it — but the more of them there are, the less the
## rank distinguishes anybody, so the bar rises for everyone until the honours
## granted are worth about what they were before.
const SERVICE_REFERENCE := 0.55
const INFLATION_SHIFT := 0.40
## And how fast the world changes its mind. Slowly, and by less per epoch than
## the hysteresis margin: recomputing the bar outright each epoch makes a whole
## cohort of households sitting on a boundary rise and fall a rung together every
## other season, and the chronicle announces every one of them.
const INFLATION_ADJUST := 0.015


## What the bar currently stands at — a world value, moved gradually.
static func service_bar_shift() -> float:
	return GameState.world.service_rank_inflation


## And where the current spread of titles says it ought to stand.
static func _inflation_target() -> float:
	var total := 0.0
	var count := 0
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing != Organization.Standing.RETAINER:
			continue
		total += float(house.rank_tier)
		count += 1
	if count == 0:
		return 0.0
	return maxf(0.0, total / float(count) - SERVICE_REFERENCE) * INFLATION_SHIFT


static func _rank_service_houses(tick: int, due_only: bool) -> void:
	if not due_only or tick % SimConfig.POWER_RECALC_EPOCH_TICKS == 0:
		GameState.world.service_rank_inflation = move_toward(
			GameState.world.service_rank_inflation, _inflation_target(), INFLATION_ADJUST)
	var inflation := GameState.world.service_rank_inflation
	for house in Phase.houses(tick, due_only):
		if house.standing != Organization.Standing.RETAINER:
			continue
		house.favour = move_toward(house.favour, 0.0, FAVOUR_DECAY)
		if not _may_move(house, tick):
			continue
		var previous := house.rank_tier
		var tier := 0
		for i in SERVICE_THRESHOLDS.size():
			# Clear the bar by a margin to rise, fall below it by one to sink,
			# or a family hovering on a threshold is knighted and unknighted
			# every few seasons and the chronicle says so every time.
			var bar: float = SERVICE_THRESHOLDS[i] + inflation
			bar += SERVICE_MARGIN if i + 1 > previous else -SERVICE_MARGIN
			if house.favour >= bar:
				tier = i + 1
		tier = clampi(tier, previous - MAX_TIER_STEP, previous + MAX_TIER_STEP)
		if tier != previous:
			_move(house, tier, tick)


## Houses whose blood currently sits on a throne.
static func _crowned_houses() -> Dictionary:
	var out := {}
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		var ruler := GameState.get_person(polity.leader_person_id)
		if ruler != null and ruler.house_org_id != &"":
			out[ruler.house_org_id] = true
	return out


## Houses with one of their own at the head of a guild or a faction.
static func _houses_holding_office() -> Dictionary:
	var out := {}
	for kind in [Organization.OrgKind.GUILD, Organization.OrgKind.FACTION]:
		for org in GameState.organizations_of_kind(kind):
			var head := GameState.get_person(org.leader_person_id)
			if head != null and head.house_org_id != &"":
				out[head.house_org_id] = true
	return out


static func _chronicle(house: Organization, previous: int, tick: int, text := "") -> void:
	HistoryLog.emit_event(
		HistoryEvent.EventType.IDEOLOGY_SHIFT,
		tick,
		text if text != "" else ChronicleText.rank_change(house, previous, tick),
		{"from_tier": previous, "to_tier": house.rank_tier, "transient": true},
		house.org_id,
		house.leader_person_id,
		house.origin_event_id)


# ------------------------------------------------------------------ readers

static func tier_of(house_org_id: StringName) -> int:
	var house := GameState.get_organization(house_org_id)
	return house.rank_tier if house != null and house.kind == Organization.OrgKind.HOUSE else 0


static func tier_name(tier: int, standing: int = Organization.Standing.NOBLE) -> String:
	if standing == Organization.Standing.NOBLE:
		return TIER_NAMES[clampi(tier, 0, TIER_NAMES.size() - 1)]
	if standing == Organization.Standing.COMMONER:
		return ""
	return SERVICE_TITLES[clampi(tier, 0, SERVICE_TITLES.size() - 1)]


## The name the crown is known by instead of a title, while it holds one.
const ROYAL_TITLE := "王家"


## The family whose blood currently sits on the throne of a realm that runs on
## blood. A republic's president heads no royal house, however grand his family:
## what makes a house royal is a crown that is inherited.
static func royal_house_id() -> StringName:
	return royal_house_of(dominant_realm())


## Every family wearing a hereditary crown. Usually one; two while a divided
## country has a king on each side of the line, and each of them stands outside
## the peerage of the whole world, not only of their own half.
static func royal_house_ids() -> Dictionary:
	var out := {}
	for realm in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		var house_id := royal_house_of(realm)
		if house_id != &"":
			out[house_id] = realm.org_id
	return out


## The family wearing this realm's crown, if its crown is inherited.
static func royal_house_of(realm: Organization) -> StringName:
	if realm == null or realm.ideology == null:
		return &""
	if realm.ideology.legitimacy_basis != PoliticalSystemAxes.LegitimacyBasis.HEREDITARY:
		return &""
	var monarch := GameState.get_current_leader(realm.org_id)
	if monarch == null or monarch.house_org_id == &"":
		return &""
	var house := GameState.get_organization(monarch.house_org_id)
	return house.org_id if house != null and house.is_active() else &""


static func is_royal(house: Organization) -> bool:
	return house != null and house.org_id != &"" and royal_house_ids().has(house.org_id)


## What a house is called, from the house itself.
static func title_of_house(house: Organization) -> String:
	if house == null or house.kind != Organization.OrgKind.HOUSE:
		return ""
	# One that has just laid a crown down, or lost the country with it, has no title
	# until it is given one: it is still called what it was, not by the lowest there is.
	if is_royal(house) or (house.is_noble() and _has_no_title_yet(house)):
		return ROYAL_TITLE
	return tier_name(house.rank_tier, house.standing)


## Where a family stands on the one ladder that runs through both: 従士 at 0,
## 準男爵 at 1.5, 男爵 at 4, 公爵 at 8. Everything that reads rank reads this, so
## the lower titles count for something and never for as much.
static func precedence(house: Organization) -> float:
	if house == null or house.kind != Organization.OrgKind.HOUSE:
		return 0.0
	# The crown holds no title and outranks every title there is.
	if is_royal(house):
		return NOBLE_PRECEDENCE_BASE + float(TIER_NAMES.size())
	if house.standing == Organization.Standing.NOBLE:
		return NOBLE_PRECEDENCE_BASE + float(house.rank_tier)
	if house.standing == Organization.Standing.COMMONER:
		return 0.0
	return float(house.rank_tier) * SERVICE_PRECEDENCE_STEP


static func precedence_of_person(person: NotableIndividual) -> float:
	if person == null or person.house_org_id == &"":
		return 0.0
	return precedence(GameState.get_organization(person.house_org_id))


## The peerage title a house head carries. Only meaningful where the regime cares
## about pedigree; a republic calls the same person a mayor.
static func title_of(house_org_id: StringName) -> String:
	return title_of_house(GameState.get_organization(house_org_id))


## The rank of the house a person belongs to, 0 for anyone unattached.
static func tier_of_person(person: NotableIndividual) -> int:
	if person == null or person.house_org_id == &"":
		return 0
	return tier_of(person.house_org_id)


## What a rank is worth to whoever is reading it: the realm's regard for birth,
## multiplied by where the family stands on the one ladder.
static func standing_value_of(person: NotableIndividual) -> float:
	return regard_in_realm(dominant_realm()) * precedence_of_person(person)


## How much this world currently cares about pedigree, 0..1. A hereditary
## monarchy is near 1, an assembly of merchants near 0 — and the same house's
## name is worth a great deal or nothing at all depending on which it is.
static func regard_in_realm(polity: Organization) -> float:
	if polity == null:
		return 0.5
	var form := PolityFormEvaluator.form_of(polity)
	var weight: float = form.rank_weight if form != null else 0.6
	# A regime that draws its legitimacy from birth cares more than its form
	# alone suggests; one that draws it from merit or votes cares less.
	if polity.ideology != null:
		match polity.ideology.legitimacy_basis:
			PoliticalSystemAxes.LegitimacyBasis.HEREDITARY:
				weight += 0.25
			PoliticalSystemAxes.LegitimacyBasis.MERITOCRATIC, \
			PoliticalSystemAxes.LegitimacyBasis.ELECTED:
				weight -= 0.25
	return clampf(weight, 0.0, 1.0)


## How much this particular body cares about pedigree: the realm's regard for it
## multiplied by whether this kind of institution wants well-born officers at all.
static func weight_for(org: Organization) -> float:
	var profile := ContentRegistry.get_power_profile(org.archetype_id)
	var sensitivity: float = profile.rank_sensitivity if profile != null else 0.0
	if sensitivity <= 0.0:
		return 0.0
	return sensitivity * regard_in_realm(dominant_realm())


## The realm a settlement belongs to, or the largest one, so callers with no
## particular place in mind still get a sensible answer.
static func dominant_realm() -> Organization:
	var best: Organization = null
	for p in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		if best == null or p.governs_settlement_ids.size() > best.governs_settlement_ids.size():
			best = p
	return best


## The realm a family lives under: the one governing its land, or its liege's.
## With a single state in the world that is always the same answer.
static func realm_of(house: Organization) -> Organization:
	return GameState.get_organization(CivilWar.realm_of_house(house))
