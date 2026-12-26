class_name Incidents
extends RefCounted

## Ruptures: the handful of things that do not happen in the ordinary course of a
## century, and rearrange the board when they do.
##
## Everything else in this world moves by degrees — a family climbs, a faith
## spreads, a legitimacy drains. That is the right speed for almost everything
## and the wrong speed for the moments a history is actually remembered by. An
## incident is the other kind of event: it needs several unlikely things to be
## true at once, it happens in a single season, and what follows is not what was
## going to follow.
##
## The conditions are deliberately hard. Each of these wants two or three
## independent pressures at once — a country already angry, two bodies already
## past speaking to each other, a faith already holding most of the world — so
## that an incident reads as the thing those pressures were building toward
## rather than as a die coming up short.
##
## Their consequences go through the ordinary record: a death, a transfer of
## power, a regime falling. The INCIDENT event is the headline that says what
## they were all part of, which is what the 事件 screen reads.

const KIND_EXCOMMUNICATION := &"excommunication"
const KIND_ASSASSINATION := &"assassination"
const KIND_CAPITAL_SEIZURE := &"capital_seizure"
const KIND_UPRISING := &"uprising"

const KIND_LABELS := {
	KIND_EXCOMMUNICATION: "破門",
	KIND_ASSASSINATION: "暗殺",
	KIND_CAPITAL_SEIZURE: "王都制圧",
	KIND_UPRISING: "民衆蜂起",
}

## Nothing on this scale twice in a generation, of any kind: this long at the most
## and less by up to the second, by a measure of each rupture's own. In a hard age
## something is always ripe, and a rest of one length would be a clock.
const GLOBAL_COOLDOWN := 200
const GLOBAL_COOLDOWN_SPREAD := 100
## The calm a country opens with, in the same way.
const OPENING_CALM := 140
const OPENING_CALM_SPREAD := 80
## And nothing of the same kind twice in a long lifetime: this long at the most,
## and less by up to the second, each time by a measure of its own. A country that
## is always ripe for one would otherwise have it every eighty years to the year.
const KIND_COOLDOWN := 440
const KIND_COOLDOWN_SPREAD := 200
## Checked rarely: these are not seasonal questions. Not a round number of years,
## or every rupture there ever was would fall in the same season of the same few.
const CHECK_INTERVAL := 7

# --- 破門 ---
## A faith needs most of the world before it can afford to cut somebody out of it.
const EXCOMM_REACH := 0.6
## And the world has to have more than one answer for the cutting to mean anything.
const EXCOMM_DIVISION := 0.3
## What being cut out costs a family in standing, and its servants in loyalty.
const EXCOMM_HONOUR := 0.9
const EXCOMM_LOYALTY := 0.3
const EXCOMM_UNREST := 0.25

# --- 暗殺 ---
## Two bodies have to be past speaking to each other.
const ASSASSIN_HOSTILITY := -0.5
## And the country has to be somewhere a killing would not simply be punished —
## the less so, the deeper the hatred: this unrest where it is just deep enough,
## and hardly any where it is as deep as this.
const ASSASSIN_UNREST := 0.38
const ASSASSIN_ANYWHERE := -0.8
const ASSASSIN_UNREST_LEAST := 0.06
const ASSASSIN_LEGITIMACY_COST := 0.25
const ASSASSIN_UNREST_SHOCK := 0.18

# --- 王都制圧 ---
## Somebody armed has to be plainly stronger than the state.
const SEIZURE_STRENGTH := 1.25
const SEIZURE_UNREST := 0.4
const SEIZURE_LEGITIMACY := 0.55
## And be the sort of body that would.
const SEIZURE_MILITARISM := 0.25

# --- 民衆蜂起 ---
const UPRISING_UNREST := 0.6
## Not one bad province: most of the country.
const UPRISING_SHARE := 0.5


static func label_of(kind: StringName) -> String:
	return KIND_LABELS.get(kind, "事件")


static func consider_all(tick: int) -> void:
	if tick % CHECK_INTERVAL != 0:
		return
	if tick < rest_over():
		return
	# One a season at most. Where several are ripe, the kind the country has gone
	# longest without comes first, and among those it never saw the one that
	# rearranges most; by size alone a hard age had two kinds taking turns.
	var tries: Array = [[KIND_CAPITAL_SEIZURE, _try_capital_seizure], [KIND_UPRISING, _try_uprising],
		[KIND_ASSASSINATION, _try_assassination], [KIND_EXCOMMUNICATION, _try_excommunication]]
	var order := range(tries.size())
	order.sort_custom(func(x: int, y: int) -> bool:
		var a := _last_of(tries[x][0])
		var b := _last_of(tries[y][0])
		return a < b if a != b else x < y)
	for i: int in order:
		if (tries[i][1] as Callable).call(tick):
			return


# ------------------------------------------------------------------ 破門

## A faith that holds most of the world cuts a great family out of it.
##
## The mark is not on the family's soldiers, it is on its standing: a house
## outside the faith its neighbours and its own servants hold is a house nobody
## owes anything to. What follows is not the excommunication, it is everything
## the excommunication makes possible.
static func _try_excommunication(tick: int) -> bool:
	if not _kind_ready(KIND_EXCOMMUNICATION, tick):
		return false
	if Religion.division() < EXCOMM_DIVISION:
		return false
	var faith := Religion.dominant_faith()
	if faith == null or faith.leader_person_id == &"":
		return false
	if Religion.reach_of(faith) < EXCOMM_REACH:
		return false

	var target := _to_be_cut_out(faith)
	if target == null:
		return false

	var head := GameState.get_current_leader(target.org_id)
	target.honour = clampf(target.honour - EXCOMM_HONOUR, -2.0, 2.0)
	for servant in Retainers.retainers_of(target.org_id):
		servant.loyalty = maxf(0.0, servant.loyalty - EXCOMM_LOYALTY)
	for settlement_id in target.held_settlement_ids:
		var s: SettlementState = GameState.world.settlements.get(settlement_id)
		if s != null:
			s.unrest = clampf(s.unrest + EXCOMM_UNREST, 0.0, 1.0)
	# A crown outside the faith of its own country has very little left.
	var realm := HouseRank.dominant_realm()
	if realm != null and HouseRank.royal_house_id() == target.org_id:
		realm.legitimacy = maxf(0.05, realm.legitimacy - 0.3)

	_record(KIND_EXCOMMUNICATION, tick,
		"%sは%sを破門した。%sの家中は主を失った信徒となり、その所領は騒然となった。" % [
			faith.display_name, target.formal_name(),
			head.full_name if head != null else target.formal_name()],
		{"faith_id": String(faith.org_id), "target_house_id": String(target.org_id),
			EventNames.KEY: EventNames.excommunication(target)},
		target.org_id, target.leader_person_id)
	return true


## Whom the faith would cut out of the world, if anybody.
static func _to_be_cut_out(faith: Organization) -> Organization:
	# Not merely a family that believes something else — an eccentric is left to
	# it. The one that gets cut out is a great house of a rival confession that
	# is already ruling over the faithful, and only where the faith is strong
	# enough that the mark will actually stick to it.
	var target: Organization = null
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing != Organization.Standing.NOBLE or house.faith_id == faith.org_id:
			continue
		if house.held_settlement_ids.is_empty() or house.honour <= -0.5:
			continue
		# A rival confession with ground of its own, not one man's opinion.
		if Religion.reach_of(GameState.get_organization(house.faith_id)) <= 0.0:
			continue
		# And a faith that cannot outweigh the family it is condemning has
		# condemned nothing.
		if faith.power_score < house.power_score:
			continue
		var holds_the_faithful := false
		for settlement_id in house.held_settlement_ids:
			var s: SettlementState = GameState.world.settlements.get(settlement_id)
			if s != null and s.religion_id == faith.org_id:
				holds_the_faithful = true
		if not holds_the_faithful:
			continue
		if target == null or house.power_score > target.power_score:
			target = house
	return target


# ------------------------------------------------------------------ 暗殺

## Where a knife could find somebody of a house: at the head of a state, a guild, a
## faction or a faith, or, failing those, over a county of its own.
static func _seats_worth_it(house: Organization) -> Array[Dictionary]:
	var out := GameState.offices_of_house(house.org_id)
	var head := GameState.get_current_leader(house.org_id)
	if out.is_empty() and head != null and not house.held_settlement_ids.is_empty():
		out.append({"org": house, "person": head, "title": house.leadership_title})
	return out


## How restless the country must be before hatred this deep ends in a killing.
static func unrest_for_a_killing(hatred: float) -> float:
	return lerpf(ASSASSIN_UNREST, ASSASSIN_UNREST_LEAST,
		clampf(inverse_lerp(ASSASSIN_HOSTILITY, ASSASSIN_ANYWHERE, hatred), 0.0, 1.0))


## Somebody at the head of something is killed by somebody who had run out of
## other ways to disagree with them.
static func _try_assassination(tick: int) -> bool:
	if not _kind_ready(KIND_ASSASSINATION, tick):
		return false
	if GameState.world.global_unrest < ASSASSIN_UNREST_LEAST:
		return false
	# The two families furthest past speaking to each other, where one of them
	# holds something worth killing for.
	var victim_house: Organization = null
	var killer_house: Organization = null
	var worst := ASSASSIN_HOSTILITY
	var grudges := Grudges.table()
	var nobles := GameState.organizations_of_kind(Organization.OrgKind.HOUSE).filter(
		func(house: Organization) -> bool: return house.standing == Organization.Standing.NOBLE)
	for a: Organization in nobles:
		for b: Organization in nobles:
			if b.org_id == a.org_id:
				continue
			# A grudge is the reason somebody has stopped talking and started
			# planning; the relation alone is just bad manners.
			var standing := HouseRelations.relation(a.org_id, b.org_id)
			if standing - 0.3 >= worst:
				continue
			standing -= 0.3 * minf(1.0, float(grudges.get("%s|%s" % [a.org_id, b.org_id], 0.0)))
			if standing >= worst:
				continue
			# The one with something to lose is the one who gets killed.
			if _seats_worth_it(b).is_empty():
				continue
			worst = standing
			killer_house = a
			victim_house = b
	if victim_house == null or killer_house == null \
			or GameState.world.global_unrest < unrest_for_a_killing(worst):
		return false

	var seats := _seats_worth_it(victim_house)
	var seat: Dictionary = seats[0]
	for candidate in seats:
		var held: Organization = candidate["org"]
		var best: Organization = seat["org"]
		if held.power_score > best.power_score:
			seat = candidate
	var victim: NotableIndividual = seat["person"]
	var body: Organization = seat["org"]

	var name := EventNames.assassination(victim, body)
	HistoryLog.emit_event(
		HistoryEvent.EventType.DEATH,
		tick,
		"%sの%s%sが凶刃に倒れた。" % [body.formal_name(), seat["title"], ChronicleText.named(victim)],
		{"assassinated": true, "accused_house_id": String(killer_house.org_id),
			# The house they died in, which their widow's or widower's is not.
			"house": String(victim.house_org_id), EventNames.KEY: name},
		body.org_id,
		victim.person_id,
		body.origin_event_id)

	# The accusation costs the accused whatever standing they had, whether or not
	# anybody proves it — which is the part that changes the next fifty years.
	killer_house.honour = clampf(killer_house.honour - 0.6, -2.0, 2.0)
	for id in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		s.unrest = clampf(s.unrest + ASSASSIN_UNREST_SHOCK, 0.0, 1.0)
	if body.kind == Organization.OrgKind.POLITICAL_SYSTEM:
		body.legitimacy = maxf(0.05, body.legitimacy - ASSASSIN_LEGITIMACY_COST)

	_record(KIND_ASSASSINATION, tick,
		"%sの%sが殺された。下手人は挙がらなかったが、誰もが%sを疑った。" % [
			body.formal_name(), ChronicleText.ruler(body, victim), killer_house.formal_name()],
		{"victim_person_id": String(victim.person_id),
			"accused_house_id": String(killer_house.org_id),
			"body_org_id": String(body.org_id), EventNames.KEY: name},
		body.org_id, victim.person_id)
	return true


# ------------------------------------------------------------ 王都制圧

## An armed body plainly stronger than the state walks into the capital and takes
## it. The state does not negotiate its way out of this one: it ends, and what is
## founded in its place is founded on strength.
static func _try_capital_seizure(tick: int) -> bool:
	if not _kind_ready(KIND_CAPITAL_SEIZURE, tick):
		return false
	var realm := HouseRank.dominant_realm()
	if realm == null or realm.ideology == null or CivilWar.is_at_war(realm.org_id):
		return false
	if realm.legitimacy > SEIZURE_LEGITIMACY:
		return false
	if WorldStateQuery.get_value(&"org.governed.avg_unrest", realm) < SEIZURE_UNREST:
		return false
	if realm.ideology.legitimacy_basis == PoliticalSystemAxes.LegitimacyBasis.MILITARY_STRENGTH:
		return false

	var army: Organization = null
	for kind in [Organization.OrgKind.GUILD, Organization.OrgKind.FACTION]:
		for org in GameState.organizations_of_kind(kind):
			if org.ideology == null \
					or org.ideology.get_axis(&"militarism_pacifism") < SEIZURE_MILITARISM:
				continue
			if org.power_score < realm.power_score * SEIZURE_STRENGTH:
				continue
			if army == null or org.power_score > army.power_score:
				army = org
	if army == null:
		return false

	var seat := _capital_of(realm)
	if seat != null:
		seat.unrest = clampf(seat.unrest + 0.3, 0.0, 1.0)
	var name := EventNames.capital_seizure(seat)
	# The state does not survive this whole. Forced through the ordinary machinery,
	# so a seizure founds a successor exactly the way any other upheaval does.
	var claim := {
		"org": army,
		"ground": "武力",
		"hold": 1.0,
		"basis": PoliticalSystemAxes.LegitimacyBasis.MILITARY_STRENGTH,
		"structure": PoliticalSystemAxes.DecisionStructure.AUTOCRATIC,
		"forced": true,
		"holds": seat.id if seat != null else &"",
		EventNames.KEY: name,
	}
	_record(KIND_CAPITAL_SEIZURE, tick,
		ChronicleText.capital_taken(army, seat.display_name if seat != null else realm.formal_name(),
			CivilWar.would_split(realm, claim, tick)),
		{"army_org_id": String(army.org_id), EventNames.KEY: name},
		realm.org_id, realm.leader_person_id)
	RegimeShift.force_overturn(realm, claim, tick)
	return true


# ------------------------------------------------------------- 民衆蜂起

## Most of the country is past bearing it. What follows answers to a crowd.
static func _try_uprising(tick: int) -> bool:
	if not _kind_ready(KIND_UPRISING, tick):
		return false
	var realm := HouseRank.dominant_realm()
	if realm == null or realm.ideology == null or CivilWar.is_at_war(realm.org_id):
		return false
	if realm.ideology.legitimacy_basis == PoliticalSystemAxes.LegitimacyBasis.ELECTED:
		return false

	var burning := 0
	var total := 0
	var worst: SettlementState = null
	for id in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		total += 1
		if s.unrest >= UPRISING_UNREST:
			burning += 1
		if worst == null or s.unrest > worst.unrest:
			worst = s
	if total == 0 or float(burning) / float(total) < UPRISING_SHARE:
		return false

	# The family holding the worst of it loses it. Nobody grants this; it is
	# taken, and whoever was serving there is standing in the square.
	var fallen := GameState.get_organization(worst.ruling_house_id) if worst != null else null
	if fallen != null:
		fallen.honour = clampf(fallen.honour - 0.7, -2.0, 2.0)
		for servant in Retainers.retainers_of(fallen.org_id):
			servant.loyalty = maxf(0.0, servant.loyalty - 0.35)
	realm.legitimacy = maxf(0.05, realm.legitimacy - 0.35)

	var name := EventNames.uprising(worst)
	var voice := SocialTies.largest_bloc(realm)
	var claim := {}
	if voice != null:
		claim = {
			"org": voice,
			"ground": "民衆",
			"hold": 1.0,
			"basis": PoliticalSystemAxes.LegitimacyBasis.ELECTED,
			"structure": PoliticalSystemAxes.DecisionStructure.ASSEMBLY,
			"forced": true,
			EventNames.KEY: name,
		}
	_record(KIND_UPRISING, tick,
		ChronicleText.risen(realm, worst.display_name if worst != null else "諸地方", voice != null,
			voice != null and CivilWar.would_split(realm, claim, tick)),
		{"worst_settlement": String(worst.id) if worst != null else "",
			"burning_regions": burning, EventNames.KEY: name},
		realm.org_id, realm.leader_person_id)

	if voice != null:
		RegimeShift.force_overturn(realm, claim, tick)
	return true


# ------------------------------------------------------------------ pressure

## How close each rupture currently stands, 0..1, and what is still holding it
## back. Read by the 事件 screen: this world is meant to be watched, and watching
## a pressure build is most of what there is to watch.
##
## The number is how much of what it takes is there, not how likely it is. Each
## says in words how it stands (`state`): what is short (`missing`, empty when
## nothing is), or that it could come any season, or what bars it although all of
## it is there. `subject` is whom or where it turns on, if anybody.
##
## `ready` is the share to show beside those words. It is `pressure` for all but
## 暗殺: there `pressure`, which sets how long a prophecy of one is given, looks at
## how any two families feel, while the rule also weighs grudges and who holds an
## office — and what is shown has to agree with what then happens.
static func pressures() -> Array:
	return [
		_pressure_capital_seizure(),
		_pressure_uprising(),
		_pressure_assassination(),
		_pressure_excommunication(),
	]


static func _pressure_excommunication() -> Dictionary:
	var faith := Religion.dominant_faith()
	var reach := Religion.reach_of(faith)
	var division := Religion.division()
	var ready: float = minf(reach / EXCOMM_REACH, division / EXCOMM_DIVISION)
	var missing := ""
	if faith == null or faith.leader_person_id == &"":
		ready = 0.0
		missing = "教えを説く座がまだない"
	elif division < EXCOMM_DIVISION:
		missing = "世は一つの信仰にまとまっている"
	elif reach < EXCOMM_REACH:
		missing = "%sが届くのは世の%d%%。%d%%まで広がると条件が揃う" % [faith.display_name, int(reach * 100.0),
			roundi(EXCOMM_REACH * 100.0)]
	var target := _to_be_cut_out(faith) if missing == "" else null
	if missing == "" and target == null:
		ready = minf(ready, 0.99)
		missing = "%sの力は足りている。その地を治める異なる信仰の大家が現れれば、破門が下る" % faith.display_name
	return _pressure(KIND_EXCOMMUNICATION, ready, missing,
		"%sは、信徒の地を治めながら別の神を仰ぐ%sを許していない。いつ破門が下ってもおかしくない" % [
			faith.display_name, target.formal_name()] if target != null else "", "",
		faith.org_id if faith != null else &"")


static func _pressure_assassination() -> Dictionary:
	var unrest := GameState.world.global_unrest
	var worst := 0.0
	for a in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		for b in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
			if a.org_id != b.org_id:
				worst = minf(worst, HouseRelations.relation(a.org_id, b.org_id))

	# What is said is read the way _try_assassination reads it: great houses only,
	# with what they have not forgiven, and hatred of a house nobody of which sits
	# in an office told apart from hatred that has somewhere to strike.
	var grudges := Grudges.table()
	var coldest := 0.0
	var pair: Array[Organization] = []
	var deadliest := 0.0
	var marked: Array[Organization] = []
	for b in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if b.standing != Organization.Standing.NOBLE:
			continue
		var seated := not _seats_worth_it(b).is_empty()
		for a in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
			if a.org_id == b.org_id or a.standing != Organization.Standing.NOBLE:
				continue
			var standing := HouseRelations.relation(a.org_id, b.org_id) \
				- 0.3 * minf(1.0, float(grudges.get("%s|%s" % [a.org_id, b.org_id], 0.0)))
			if standing < coldest:
				coldest = standing
				pair = [a, b]
			if seated and standing < deadliest:
				deadliest = standing
				marked = [a, b]
	var asked := unrest_for_a_killing(deadliest)
	var ready := minf(unrest / asked, deadliest / ASSASSIN_HOSTILITY)
	var restless := unrest >= asked
	var missing := ""
	if deadliest < ASSASSIN_HOSTILITY:
		pair = marked
		if not restless:
			missing = "世の不満は%d%%。%d%%に届くと条件が揃う" % [int(unrest * 100.0), ceili(asked * 100.0)]
	elif pair.is_empty():
		missing = "憎み合う大家がない"
	elif coldest < ASSASSIN_HOSTILITY:
		missing = "%sは%sを憎みきっているが、相手は狙われるほどの座も所領も持たない" % [
			pair[0].short_name(), pair[1].short_name()]
	else:
		missing = "いちばん険悪な%sと%sも、刃を向けるほどではない" % [pair[0].short_name(), pair[1].short_name()]
	var ripe := "" if missing != "" else "%sは%sを憎みきり、いまの世に止める者もない。%sの者に、いつ刃が向いてもおかしくない" % [
		pair[0].short_name(), pair[1].short_name(), pair[1].short_name()]
	var said := _pressure(KIND_ASSASSINATION, 1.0 if missing == "" else minf(ready, 0.99), missing, ripe, "",
		pair[0].org_id if not pair.is_empty() else &"")
	said["pressure"] = clampf(minf(unrest / unrest_for_a_killing(worst), worst / ASSASSIN_HOSTILITY), 0.0, 1.0)
	return said


static func _pressure_capital_seizure() -> Dictionary:
	var realm := HouseRank.dominant_realm()
	if realm == null:
		return _pressure(KIND_CAPITAL_SEIZURE, 0.0, "国がない")
	var strongest := 0.0
	var army: Organization = null
	for kind in [Organization.OrgKind.GUILD, Organization.OrgKind.FACTION]:
		for org in GameState.organizations_of_kind(kind):
			if org.ideology == null \
					or org.ideology.get_axis(&"militarism_pacifism") < SEIZURE_MILITARISM:
				continue
			if org.power_score > strongest:
				strongest = org.power_score
				army = org
	var strength: float = strongest / maxf(1.0, realm.power_score * SEIZURE_STRENGTH)
	var unrest: float = WorldStateQuery.get_value(&"org.governed.avg_unrest", realm) / SEIZURE_UNREST
	var standing: float = SEIZURE_LEGITIMACY / maxf(0.01, realm.legitimacy)
	var ready: float = minf(minf(strength, unrest), standing)
	var missing := ""
	if army == null:
		missing = "武を頼む者がいない"
	elif ready < 1.0:
		if strength <= unrest and strength <= standing:
			missing = "%sはまだ、国を押し切るほど強くない" % army.formal_name()
		elif unrest <= standing:
			missing = "民はまだ門を開かない（不満%d%%、%d%%で条件が揃う）" % [
				int(unrest * SEIZURE_UNREST * 100.0), int(SEIZURE_UNREST * 100.0)]
		else:
			missing = "%sの威信がまだ残っている（正統性%d%%、%d%%まで落ちると条件が揃う）" % [realm.formal_name(),
				int(realm.legitimacy * 100.0), int(SEIZURE_LEGITIMACY * 100.0)]
	var barred := ""
	if CivilWar.is_at_war(realm.org_id):
		barred = "内戦のあいだは起きない"
	elif realm.ideology != null and realm.ideology.legitimacy_basis \
			== PoliticalSystemAxes.LegitimacyBasis.MILITARY_STRENGTH:
		barred = "武で立つ国のうちは起きない"
	return _pressure(KIND_CAPITAL_SEIZURE, ready, missing,
		"%sを止められる者はいない。いつ起きてもおかしくない" % (army.formal_name() if army != null else ""), barred,
		army.org_id if army != null else realm.org_id)


static func _pressure_uprising() -> Dictionary:
	var burning := 0
	var total := 0
	var worst: SettlementState = null
	for id in GameState.world.settlements:
		var s: SettlementState = GameState.world.settlements[id]
		total += 1
		if s.unrest >= UPRISING_UNREST:
			burning += 1
		if worst == null or s.unrest > worst.unrest:
			worst = s
	var share: float = 0.0 if total == 0 else float(burning) / float(total)
	var ready: float = share / UPRISING_SHARE
	var count := "荒れた地方は%dのうち%d" % [total, burning]
	var realm := HouseRank.dominant_realm()
	var barred := ""
	if realm != null and CivilWar.is_at_war(realm.org_id):
		barred = "内戦のあいだは起きない"
	elif realm != null and realm.ideology != null and realm.ideology.legitimacy_basis \
			== PoliticalSystemAxes.LegitimacyBasis.ELECTED:
		barred = "民が長を選ぶ国のうちは起きない"
	return _pressure(KIND_UPRISING, ready,
		"%s。%dに増えると条件が揃う" % [count, ceili(float(total) * UPRISING_SHARE)] if ready < 1.0 else "",
		"%s。いつ起きてもおかしくない" % count, barred, worst.id if worst != null else &"")


## `barred` is what keeps it from coming whatever else is true: the state's own
## nature, or that something of the kind happened too lately.
static func _pressure(kind: StringName, ready: float, missing: String, ripe := "", barred := "",
		subject: StringName = &"") -> Dictionary:
	var last := _last_of(kind)
	var wait := open_again(kind) - SimClock.current_tick
	if barred == "" and wait > 0 and _never_any():
		barred = "国が開かれてまだ日が浅く、あと%d年は起きない" % maxi(1, wait / int(SimConfig.TICKS_PER_YEAR))
	elif barred == "" and wait > 0:
		barred = "前の破局からまだ日が浅い（まもなく明ける）" if wait <= SimConfig.TICKS_PER_YEAR \
			else "前の破局からまだ日が浅く、あと%d年は起きない" % (wait / int(SimConfig.TICKS_PER_YEAR))
	var state := missing if missing != "" else ripe
	if barred != "":
		state = "%s。そのうえ、%s" % [missing, barred] if missing != "" else "条件は揃っているが、%s" % barred
	return {
		"kind": kind,
		"label": label_of(kind),
		"pressure": clampf(ready, 0.0, 1.0),
		"ready": clampf(ready, 0.0, 1.0),
		"missing": missing,
		"state": state,
		"barred": barred,
		"subject": subject,
		"last_tick": last,
	}


# ------------------------------------------------------------------- record

## When each kind last happened, kept on the first state the world ever had.
##
## These are world-scoped facts and the record needs somewhere to put them that
## survives a save and a refounding alike. The original polity is the one thing
## guaranteed to exist for the life of a world — it is the root of its lineage,
## so it stays in the record even after it falls — which makes it the right shelf
## for a memory that belongs to the country rather than to any government of it.
static func _ledger() -> Organization:
	return GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)


## When a rupture of this kind last happened, or a long time ago.
static func last_tick(kind: StringName) -> int:
	return _last_of(kind)


static func _last_of(kind: StringName) -> int:
	var ledger := _ledger()
	if ledger == null:
		return -999999
	return int(ledger.last_fired_tick.get(_key(kind), -999999))


static func _key(kind: StringName) -> StringName:
	return StringName("incident_%s" % kind)


## When the last rupture of any kind was, or a long time ago.
static func _last_any() -> int:
	var latest := -999999
	for kind in KIND_LABELS:
		latest = maxi(latest, _last_of(kind))
	return latest


static func _never_any() -> bool:
	return _last_any() == -999999


## The first season in which anything of this size could come again. A country
## nobody has lived in for half a generation has nothing in it yet to rupture, and
## how long that calm goes on is each world's own, or every history would open on a
## murder in the same year.
static func rest_over() -> int:
	if _never_any():
		return OPENING_CALM - hash(GameState.world.seed) % OPENING_CALM_SPREAD
	var last := _last_any()
	return last + GLOBAL_COOLDOWN - hash("rest:%d" % last) % GLOBAL_COOLDOWN_SPREAD


static func _kind_ready(kind: StringName, tick: int) -> bool:
	return tick >= _rested_from(kind)


static func _rested_from(kind: StringName) -> int:
	var last := _last_of(kind)
	return last + KIND_COOLDOWN - hash("%s:%d" % [kind, last]) % KIND_COOLDOWN_SPREAD


## The first season in which a rupture of this kind could come again.
static func open_again(kind: StringName) -> int:
	return maxi(rest_over(), _rested_from(kind))


static func _record(kind: StringName, tick: int, text: String, payload: Dictionary,
		subject_org: StringName, subject_person: StringName) -> void:
	var ledger := _ledger()
	if ledger != null:
		ledger.last_fired_tick[_key(kind)] = tick
	payload["incident_kind"] = String(kind)
	var subject := GameState.get_organization(subject_org)
	HistoryLog.emit_event(
		HistoryEvent.EventType.INCIDENT,
		tick,
		text,
		payload,
		subject_org,
		subject_person,
		subject.origin_event_id if subject != null else &"")


static func _capital_of(realm: Organization) -> SettlementState:
	var best: SettlementState = null
	for id in realm.governs_settlement_ids:
		var s: SettlementState = GameState.world.settlements.get(id)
		if s != null and (best == null or s.population > best.population):
			best = s
	return best
