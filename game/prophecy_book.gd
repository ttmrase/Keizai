class_name ProphecyBook
extends RefCounted

## What a god can foretell, and how to tell whether it came true.
##
## A prophecy is a claim about the world's own future — a family on the throne,
## a guild above all others, a rupture, an extinction — made with a deadline.
## The god cannot bring it about directly: the four dials and the calamities
## are still all there is. What a prophecy adds is a reason to use them: a
## future worth steering toward, and a way to find out how well you understand
## a world that decides everything for itself.
##
## Everything here reads the world and nothing writes it. Offers are built from
## what the world currently is, so they are always about real families and real
## pressures, and they are judged against what the record then says happened.
##
## Prophecies are plain dictionaries so they go into a save as they are.

const HEGEMONY := "hegemony"
const THRONE := "throne"
const EXTINCTION := "extinction"
const NEW_FAITH := "new_faith"
const BRANCH := "branch"
const INCIDENT := "incident"
const REGIME := "regime"
const FALL := "fall"
const GROWTH := "growth"
const DECLINE := "decline"
const LONGEVITY := "longevity"
const ASCENT := "ascent"
const REGENT := "regent"
const HEIR := "heir"
const QUARREL := "quarrel"
const CREED := "creed"
const DOCTRINE_FADE := "doctrine_fade"

const KINDS := [HEGEMONY, THRONE, EXTINCTION, NEW_FAITH, BRANCH, INCIDENT, REGIME,
	FALL, GROWTH, DECLINE, LONGEVITY, ASCENT, REGENT, HEIR, QUARREL, CREED, DOCTRINE_FADE]

## Kinds that cannot be sworn, by tools/oracle_odds.gd. An oath stakes two fifths
## of the reward for twice of it, so it breaks even at two chances in five; these
## came true of themselves about that often or oftener with a god who touched
## nothing (eight worlds, 700 years: 叙爵 53%, 断絶 51%, 繁栄 40%, 長寿 43%, 廃絶
## 61%). 衰亡 never did, but did every time the harvest was simply shut off, which
## is free and can be done again thirty years later. 啓示, 政変 and 興亡 answer to
## the dials as surely and may still be sworn: a god played by script, starving the
## world for every one of them, earned as much a century whether it might swear
## them (381) or not (395, six worlds) — it is the run and the short terms that pay
## such a god, while a world of a few hundred souls is what it has to look at.
const HAPPENS_ANYWAY := [GROWTH, ASCENT, EXTINCTION, LONGEVITY, DOCTRINE_FADE]
const FORCED_BY_DIALS := [DECLINE]

enum Verdict { PENDING, FULFILLED, FAILED }

const Y := SimConfig.TICKS_PER_YEAR


# ------------------------------------------------------------------- offers

## Up to `count` prophecies the world could plausibly bear out, of different
## kinds and none repeating one already spoken.
static func offers(rng: RandomNumberGenerator, tick: int, spoken: Array,
		count: int = 3) -> Array[Dictionary]:
	var pool: Array[Dictionary] = []
	for kind in KINDS:
		var candidate := _candidate(kind, rng, tick)
		if candidate.is_empty() or _already_spoken(candidate, spoken):
			continue
		pool.append(candidate)

	# Shuffled by the oracle's own generator — never the world's, so asking for a
	# prophecy cannot change what history does next.
	for i in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: Dictionary = pool[i]
		pool[i] = pool[j]
		pool[j] = swap

	var out: Array[Dictionary] = []
	# At least one the dials reach, so there is always a prophecy the god can work
	# toward rather than only wait on.
	for candidate in pool:
		if Levers.reach(candidate) == Levers.Reach.EASY:
			out.append(candidate)
			break
	# And one that may be sworn, for a god who came to wager.
	if out.is_empty() or not not_sworn_because(out[0], tick).is_empty():
		for candidate in pool:
			if out.size() < count and not out.has(candidate) and not_sworn_because(candidate, tick).is_empty():
				out.append(candidate)
				break
	for candidate in pool:
		if out.size() >= count:
			break
		if not out.has(candidate):
			out.append(candidate)
	return out


static func _already_spoken(candidate: Dictionary, spoken: Array) -> bool:
	for p in spoken:
		if p["kind"] == candidate["kind"] and p["target"] == candidate["target"]:
			return true
	return false


static func _candidate(kind: String, rng: RandomNumberGenerator, tick: int) -> Dictionary:
	match kind:
		HEGEMONY:
			return _offer_hegemony(rng, tick)
		THRONE:
			return _offer_throne(rng, tick)
		EXTINCTION:
			return _offer_extinction(rng, tick)
		NEW_FAITH:
			return _offer_new_faith(tick)
		BRANCH:
			return _offer_branch(rng, tick)
		INCIDENT:
			return _offer_incident(rng, tick)
		REGIME:
			# A regime just overturned is not overturned again for a century.
			if _settled_years(tick) > 20:
				return {}
			return _make(REGIME, "", "", 0.0, tick, 50, 55,
				"%d年のうちに、統治のかたちが覆る" % 50,
				"飢えと不満、それに力をつけすぎた者が体制を揺るがす")
		FALL:
			if _settled_years(tick) > 40:
				return {}
			return _make(FALL, "", "", 0.0, tick, 80, 95,
				"%d年のうちに、この国が倒れ、新たな国が興る" % 80,
				"体制が覆るだけでは足りない。国そのものが血筋を捨てるほどの変革を")
		GROWTH, DECLINE:
			return _offer_population(kind, tick)
		LONGEVITY:
			return _offer_longevity(rng, tick)
		ASCENT:
			return _offer_ascent(rng, tick)
		REGENT:
			return _offer_regent(rng, tick)
		HEIR:
			return _offer_heir(rng, tick)
		QUARREL:
			return _offer_quarrel(rng, tick)
		CREED, DOCTRINE_FADE:
			return _offer_doctrine(kind, rng, tick)
	return {}


## A family that will give the crown its regent.
static func _offer_regent(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var realm := HouseRank.dominant_realm()
	if realm == null or not is_instance_valid(realm.ideology) or not Offices.seats_for(realm).has("regent"):
		return {}
	var sitting := StringName(realm.offices.get("regent", {}).get("house", ""))
	var houses: Array[Organization] = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.is_noble() and house.org_id != sitting \
				and CivilWar.realm_of_house(house) == realm.org_id \
				and HouseRank.precedence(house) >= Offices.min_rank_of("regent", realm) - 0.5:
			houses.append(house)
	if houses.is_empty():
		return {}
	houses.sort_custom(func(a, b): return HouseRank.precedence(a) > HouseRank.precedence(b))
	var place := rng.randi_range(0, mini(2, houses.size() - 1))
	var house: Organization = houses[place]
	return _make(REGENT, String(house.org_id), house.formal_name(), 0.0, tick, 60, 60 + place * 15,
		"%d年のうちに、%sが摂政を出す" % [60, house.formal_name()],
		"摂政は幼い長、老いた長、強い外戚のもとで立つ。疫病と飢えは長を若くも弱くもする")


## A family that will stand first among the houses next in line to the crown.
static func _offer_heir(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var realm := HouseRank.dominant_realm()
	if realm == null or not is_instance_valid(realm.ideology) or realm.ideology.legitimacy_basis \
			!= PoliticalSystemAxes.LegitimacyBasis.HEREDITARY:
		return {}
	var first := realm.heir_houses[0] if not realm.heir_houses.is_empty() else &""
	var ruler := GameState.get_current_leader(realm.org_id)
	var houses: Array[Organization] = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.is_noble() and house.org_id != first \
				and (ruler == null or house.org_id != ruler.house_org_id) \
				and CivilWar.realm_of_house(house) == realm.org_id:
			houses.append(house)
	if houses.is_empty():
		return {}
	houses.sort_custom(func(a, b): return HouseRank.precedence(a) > HouseRank.precedence(b))
	var house: Organization = houses[rng.randi_range(0, mini(2, houses.size() - 1))]
	return _make(HEIR, String(house.org_id), house.formal_name(), 0.0, tick, 40,
		70 if realm.heir_houses.has(house.org_id) else 90,
		"%d年のうちに、%sが跡目家の筆頭に立つ" % [40, house.formal_name()],
		"跡目家は王家の分家と外戚から、家格の順に選ばれる。政争で順位を落とす家もある")


## Which side of a quarrel under way at court comes out on top.
static func _offer_quarrel(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var states := Intrigue.active()
	if states.is_empty():
		return {}
	var state: Dictionary = states[rng.randi_range(0, states.size() - 1)]
	var side := "instigator" if rng.randf() < 0.5 else "target"
	var house := GameState.get_organization(StringName(state[side]))
	var other := GameState.get_organization(StringName(state["target" if side == "instigator"
		else "instigator"]))
	if house == null or other == null:
		return {}
	var years := maxi(3, int(ceil(float(int(state["resolve_tick"]) - tick) / float(Y))) + 2)
	return _make(QUARREL, "%s|%s" % [state["id"], house.org_id], house.formal_name(), 0.0, tick,
		years, 40 if side == "target" else 55,
		"%d年のうちに、%sとの政争に%sが勝つ" % [years, other.formal_name(), house.formal_name()],
		"政争は家格・役職・長との近さ・味方・富・運で決まる。体制の正統性と不満が宮廷を揺らす")


static func _offer_doctrine(kind: String, rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var choices: Array[Doctrine] = []
	for d in Doctrines.living():
		if kind == CREED and d.adopted_by().is_empty():
			choices.append(d)
		elif kind == DOCTRINE_FADE and d.adopted_by().is_empty():
			choices.append(d)
	if choices.is_empty():
		return {}
	var d: Doctrine = choices[rng.randi_range(0, choices.size() - 1)]
	if kind == CREED:
		return _make(CREED, String(d.doctrine_id), d.name, 0.0, tick, 60, 70,
			"%d年のうちに、%sがいずれかの国の国是となる" % [60, d.name],
			"国は新しい体制や、議場を握った派閥の綱領を通じて思想を掲げる。国の向きが教えに近いほど")
	return _make(DOCTRINE_FADE, String(d.doctrine_id), d.name, 0.0, tick, 80, 55,
		"%d年のうちに、%sが廃れる" % [80, d.name],
		"掲げる国も派閥もない思想は声望を失って廃れる。それを説く国が衰えれば")


static func _make(kind: String, target: String, target_name: String, param: float,
		tick: int, years: int, reward: int, text: String, hint: String) -> Dictionary:
	return {
		"kind": kind,
		"target": target,
		"target_name": target_name,
		"param": param,
		"text": text,
		"hint": hint,
		"declared": tick,
		"deadline": tick + years * Y,
		"years": years,
		"reward": reward,
		"state": "offer",
		"met": false,
		"resolved": -1,
		"id": 0,
	}


static func _offer_hegemony(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var ranked := PowerCalculator.ranked(-1)
	if ranked.size() < 3:
		return {}
	var place := rng.randi_range(1, mini(5, ranked.size() - 1))
	var org: Organization = ranked[place]
	var gap := ranked[0].power_score - org.power_score
	var reward := clampi(int(30 + place * 9 + gap * 0.5), 30, 120)
	return _make(HEGEMONY, String(org.org_id), org.formal_name(), 0.0, tick, 30, reward,
		"%d年のうちに、%sが世で最も力ある組織となる" % [30, org.formal_name()],
		_hegemony_hint(org))


## Which way of turning the world would lift a body over whoever stands first.
static func _hegemony_hint(org: Organization) -> String:
	var swings := Levers.swings_toward(org)
	if swings.is_empty():
		return "理をどう傾けても、首位との差は縮まらない。差を詰めるのは長の器量と人の営み"
	var first: Array = swings[0]["levers"][0]
	return "%sを%sと、首位の%sとの差が縮まる" % [Levers.DIAL_NAMES[first[1]],
		"上げる" if int(first[2]) > 0 else "下げる", PowerCalculator.ranked(-1)[0].formal_name()]


static func _offer_throne(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var realm := HouseRank.dominant_realm()
	if realm == null:
		return {}
	var ruler := GameState.get_current_leader(realm.org_id)
	var ruling_house := ruler.house_org_id if ruler != null else &""
	var houses: Array[Organization] = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.NOBLE and house.org_id != ruling_house:
			houses.append(house)
	if houses.is_empty():
		return {}
	houses.sort_custom(func(a, b): return HouseRank.precedence(a) > HouseRank.precedence(b))
	var place := rng.randi_range(0, mini(3, houses.size() - 1))
	var house: Organization = houses[place]
	var seat := realm.leadership_title if not realm.leadership_title.is_empty() else "国の長"
	return _make(THRONE, String(house.org_id), house.formal_name(), 0.0, tick, 60,
		clampi(45 + place * 15, 45, 110),
		"%d年のうちに、%sの者が%sの座に就く" % [60, house.formal_name(), seat],
		"国の長を決めるのは人の側。家が力と家格を増し、いまの長の家が揺らげば道が開く")


static func _offer_extinction(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var royal := HouseRank.royal_house_id()
	var frail: Array[Organization] = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.NOBLE and house.org_id != royal \
				and house.member_count <= 6:
			frail.append(house)
	if frail.is_empty():
		return {}
	frail.sort_custom(func(a, b): return a.member_count < b.member_count)
	var house: Organization = frail[rng.randi_range(0, mini(2, frail.size() - 1))]
	return _make(EXTINCTION, String(house.org_id), house.formal_name(), 0.0, tick, 50,
		clampi(30 + 60 / maxi(1, house.member_count), 35, 70),
		"%d年のうちに、%sの血が絶える" % [50, house.formal_name()],
		"疫病と飢えが家を細らせる。子が生まれる前に")


static func _offer_new_faith(tick: int) -> Dictionary:
	# Each revelation comes once while its faith lives; when all have come there is
	# nothing left to foretell.
	if Religion.root() == null or Levers.revelations_open().is_empty():
		return {}
	return _make(NEW_FAITH, "", "", 0.0, tick, 50, 45,
		"%d年のうちに、新たな信仰が生まれる" % 50,
		"凶作、続く災厄、跋扈する魔物、積み上がる鉱石——世が揺れると新たな啓示が下る")


static func _offer_branch(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var bodies: Array[Organization] = []
	for org in GameState.active_organizations():
		if org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
			continue
		if org.kind == Organization.OrgKind.HOUSE and org.standing != Organization.Standing.NOBLE:
			continue
		bodies.append(org)
	if bodies.is_empty():
		return {}
	bodies.sort_custom(func(a, b): return a.power_score > b.power_score)
	var org: Organization = bodies[rng.randi_range(0, mini(5, bodies.size() - 1))]
	var house := org.kind == Organization.OrgKind.HOUSE
	return _make(BRANCH, String(org.org_id), org.formal_name(), 0.0, tick, 40,
		45 if house else 40,
		"%d年のうちに、%sが割れて新たな%sが生まれる" % [40, org.formal_name(),
			"分家" if house else "一派"],
		"家督争いや婚姻のもつれで家は割れる" if house
			else "境遇が急に変わると、組織の中の考えが割れる")


static func _offer_incident(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var possible: Array[Dictionary] = []
	var horizon := tick + 40 * Y - 8 * Y
	var last_any := Incidents._last_any()
	for entry in Incidents.pressures():
		var kind: StringName = entry["kind"]
		var last_kind := Incidents._last_of(kind)
		var earliest := tick
		if last_any >= 0:
			earliest = maxi(earliest, last_any + Incidents.GLOBAL_COOLDOWN)
		if last_kind >= 0:
			earliest = maxi(earliest, last_kind + Incidents.KIND_COOLDOWN)
		if earliest > horizon or not _could_break_out(kind):
			continue
		possible.append(entry)
	if possible.is_empty():
		return {}
	var entry: Dictionary = possible[rng.randi_range(0, possible.size() - 1)]
	var pressure := float(entry["pressure"])
	var missing := String(entry.get("missing", ""))
	return _make(INCIDENT, String(entry["kind"]), String(entry["label"]), 0.0, tick, 40,
		# Hunger alone brings a rising; the others wait on people as well.
		clampi(int(45 + (1.0 - pressure) * 30), 45, 75) if entry["kind"] == Incidents.KIND_UPRISING
			else clampi(int(55 + (1.0 - pressure) * 65), 55, 120),
		"%d年のうちに、%sが起きる" % [40, entry["label"]],
		"いま足りないもの：%s" % missing if not missing.is_empty()
			else "条件はほぼ揃っている。あとは時を待つだけ")


## Some regimes are past a kind of rupture altogether: a state that rests on arms
## is not seized by them, and one that rests on the people is not risen against.
static func _could_break_out(kind: StringName) -> bool:
	var realm := HouseRank.dominant_realm()
	if realm == null or not is_instance_valid(realm.ideology):
		return false
	match kind:
		Incidents.KIND_CAPITAL_SEIZURE:
			return realm.ideology.legitimacy_basis != PoliticalSystemAxes.LegitimacyBasis.MILITARY_STRENGTH
		Incidents.KIND_UPRISING:
			return realm.ideology.legitimacy_basis != PoliticalSystemAxes.LegitimacyBasis.ELECTED
	return true


static func _offer_population(kind: String, tick: int) -> Dictionary:
	var now := GameState.world.global_population
	if now <= 0.0:
		return {}
	if kind == GROWTH:
		var goal := ceilf(now * 1.25 / 100.0) * 100.0
		return _make(GROWTH, "", "", goal, tick, 40, 35,
			"%d年のうちに、世の人口が%sに達する" % [40, population_words(goal)],
			"倉が満ち、魔物が静かなら、人はひとりでに増える")
	var floor_value := floorf(now * 0.8 / 100.0) * 100.0
	return _make(DECLINE, "", "", floor_value, tick, 30, 40,
		"%d年のうちに、世の人口が%sまで減る" % [30, population_words(floor_value)],
		"疫病、飢饉、魔物——どれも人を減らす")


static func _offer_longevity(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var people: Array[NotableIndividual] = []
	var realm := HouseRank.dominant_realm()
	if realm != null:
		var ruler := GameState.get_current_leader(realm.org_id)
		if ruler != null:
			people.append(ruler)
	for org in PowerCalculator.ranked(Organization.OrgKind.HOUSE).slice(0, 3):
		var head := GameState.get_current_leader(org.org_id)
		if head != null and not people.has(head):
			people.append(head)
	var eligible: Array[NotableIndividual] = []
	for p in people:
		if p.is_alive() and p.age_years(tick) >= 45 and p.age_years(tick) <= 80:
			eligible.append(p)
	if eligible.is_empty():
		return {}
	var person: NotableIndividual = eligible[rng.randi_range(0, eligible.size() - 1)]
	var age := person.age_years(tick)
	var goal := age + 12
	var years := goal - age + 1
	return _make(LONGEVITY, String(person.person_id), person.full_name, float(goal), tick,
		years, clampi(30 + maxi(0, goal - 60) * 3, 30, 90),
		"%sは%d歳まで生きる" % [person.full_name, goal],
		"疫病と飢えを遠ざけておく。人の寿命は神にも決められない")


static func _offer_ascent(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var top := HouseRank.TIER_NAMES.size() - 1
	var houses: Array[Organization] = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.NOBLE and house.rank_tier < top \
				and not HouseRank.is_royal(house):
			houses.append(house)
	if houses.is_empty():
		return {}
	var house: Organization = houses[rng.randi_range(0, houses.size() - 1)]
	var goal := house.rank_tier + 1
	return _make(ASCENT, String(house.org_id), house.formal_name(), float(goal), tick, 50,
		40 + goal * 8,
		"%d年のうちに、%sが%sに叙される" % [50, house.formal_name(), HouseRank.TIER_NAMES[goal]],
		"所領・力・官職、そして王家との近さが家格を上げる")


# ----------------------------------------------------------- terms and oaths

## How long the god gives itself: a shorter term pays more, a longer one less.
enum Term { PLAIN, QUICK, SLOW }
const TERMS := {
	Term.QUICK: {"label": "急", "span": 0.6, "pay": 1.6},
	Term.PLAIN: {"label": "常", "span": 1.0, "pay": 1.0},
	Term.SLOW: {"label": "緩", "span": 1.5, "pay": 0.6},
}
## What an oath pays when it is kept, and what share of the reward is staked.
const OATH_PAYS := 2.0
const OATH_STAKE := 0.4
## A prophecy standing this near already is no wager.
const TOO_NEAR_TO_SWEAR := 0.8


## The terms a prophecy may be given. Where its years come from the subject
## itself — somebody's age, a quarrel's end — there is only the one; and a term
## is not offered if the thing foretold is barred for most of it.
static func terms(p: Dictionary, tick: int) -> Array[int]:
	if String(p["kind"]) in [LONGEVITY, QUARREL]:
		return [Term.PLAIN]
	var out: Array[int] = []
	var quick := float(p["years"]) * float(TERMS[Term.QUICK]["span"])
	if float(_barred_years(p, tick)) <= quick * 0.5:
		out.append(Term.QUICK)
	out.append(Term.PLAIN)
	out.append(Term.SLOW)
	return out


## Years for which the thing foretold cannot happen, whatever is done.
static func _barred_years(p: Dictionary, tick: int) -> int:
	match String(p["kind"]):
		REGIME, FALL:
			return _settled_years(tick)
		INCIDENT:
			var kind := StringName(p["target"])
			var open := maxi(Incidents._last_any() + Incidents.GLOBAL_COOLDOWN,
				Incidents._last_of(kind) + Incidents.KIND_COOLDOWN)
			return maxi(0, int(ceil(float(open - tick) / float(Y))))
	return 0


## An offer as it would be spoken with this term: its years, its words, its pay.
static func with_term(offer: Dictionary, term: int, tick: int) -> Dictionary:
	var p := offer.duplicate(true)
	p["term"] = term
	p["worth"] = int(offer["reward"])
	if term != Term.PLAIN and TERMS.has(term):
		var years := maxi(1, roundi(float(offer["years"]) * float(TERMS[term]["span"])))
		p["text"] = String(offer["text"]).replace("%d年のうちに" % int(offer["years"]), "%d年のうちに" % years)
		p["years"] = years
		p["reward"] = roundi(float(offer["reward"]) * float(TERMS[term]["pay"]))
	p["deadline"] = tick + int(p["years"]) * Y
	return p


static func stake_of(p: Dictionary) -> int:
	return maxi(5, roundi(float(p["reward"]) * OATH_STAKE))


## Why this future may not be sworn, in the god's own terms, or "" if it may.
static func not_sworn_because(p: Dictionary, tick: int) -> String:
	if String(p["kind"]) in HAPPENS_ANYWAY:
		return "ひとりでに成りやすい未来は誓えない"
	if String(p["kind"]) in FORCED_BY_DIALS:
		return "理だけで成せてしまう未来は誓えない"
	if closeness(p, tick) >= TOO_NEAR_TO_SWEAR:
		return "もう目前の未来は誓えない"
	return ""


# ------------------------------------------------------------------ judging

## Marks a prophecy whose event has now happened. Events are the only way to
## see some outcomes — a faith born and gone between two looks is still born.
static func notice(p: Dictionary, e: HistoryEvent) -> void:
	if p["met"] or e.tick < int(p["declared"]):
		return
	match String(p["kind"]):
		NEW_FAITH:
			if e.event_type == HistoryEvent.EventType.SCHISM \
					and String(e.payload.get("schism_kind", "")) == "revelation":
				p["met"] = true
		BRANCH:
			if e.event_type == HistoryEvent.EventType.SCHISM:
				var born: Dictionary = e.payload.get("organization", {})
				if String(born.get("parent_org_id", "")) == String(p["target"]):
					p["met"] = true
		INCIDENT:
			if e.event_type == HistoryEvent.EventType.INCIDENT \
					and String(e.payload.get("incident_kind", "")) == String(p["target"]):
				p["met"] = true
		REGIME:
			# A state that falls altogether has had its regime overturned as well.
			if e.event_type == HistoryEvent.EventType.POWER_TRANSFER \
					and bool(e.payload.get("regime_change", false)) \
					or e.event_type == HistoryEvent.EventType.SCHISM \
					and String(e.payload.get("schism_kind", "")) == "refounding":
				p["met"] = true
		FALL:
			if e.event_type == HistoryEvent.EventType.SCHISM \
					and String(e.payload.get("schism_kind", "")) == "refounding":
				p["met"] = true
		REGENT:
			if e.event_type == HistoryEvent.EventType.OFFICE \
					and String(e.payload.get("action", "")) == "appoint" \
					and String(e.payload.get("office", "")) == "regent" \
					and String(e.payload.get("house", "")) == String(p["target"]):
				p["met"] = true
		QUARREL:
			var parts := String(p["target"]).split("|")
			if e.event_type == HistoryEvent.EventType.INTRIGUE and parts.size() == 2 \
					and String(e.payload.get("action", "")) == "resolve" \
					and String(e.payload.get("id", "")) == parts[0]:
				var outcome := String(e.payload.get("outcome", ""))
				var winner := String(e.payload.get("instigator", "")) if outcome == "won" else (
					String(e.payload.get("target", "")) if outcome == "backfired" else "")
				p["met"] = winner == parts[1]
				p["settled"] = true
		CREED:
			if e.event_type == HistoryEvent.EventType.DOCTRINE \
					and String(e.payload.get("action", "")) == "adopted" \
					and String(e.payload.get("doctrine_id", "")) == String(p["target"]):
				p["met"] = true
		DOCTRINE_FADE:
			if e.event_type == HistoryEvent.EventType.DOCTRINE \
					and String(e.payload.get("action", "")) == "state" \
					and String(e.payload.get("state", "")) == "faded" \
					and String(e.payload.get("doctrine_id", "")) == String(p["target"]):
				p["met"] = true


## Whether an event has already settled the matter, one way or the other.
static func is_decided(p: Dictionary) -> bool:
	return bool(p["met"]) or bool(p.get("settled", false))


## Whether an offer still foretells something: it has not happened while it lay on
## the table, and has not become impossible. An offer is told of no events, so what
## only an event would settle is read off the world instead.
static func still_open(p: Dictionary, tick: int) -> bool:
	if judge(p, tick) != Verdict.PENDING:
		return false
	# What it foretells happened while it lay there, and cannot happen again
	# within its years: a wager nobody could win.
	if _barred_years(p, tick) >= int(p["years"]):
		return false
	var target := StringName(p["target"])
	match String(p["kind"]):
		QUARREL:
			return quarrel_odds(p) >= 0.0
		NEW_FAITH:
			return not Levers.revelations_open().is_empty()
		REGENT:
			var house := GameState.get_organization(target)
			var realm := HouseRank.dominant_realm()
			return house != null and house.is_active() and realm != null \
				and String(realm.offices.get("regent", {}).get("house", "")) != String(target)
		CREED, DOCTRINE_FADE:
			var d := Doctrines.get_doctrine(target)
			return d != null and Doctrines.living().has(d) and d.adopted_by().is_empty()
	return true


static func judge(p: Dictionary, tick: int) -> int:
	var target := StringName(p["target"])
	match String(p["kind"]):
		HEGEMONY:
			var org := GameState.get_organization(target)
			if org == null or not org.is_active():
				return Verdict.FAILED
			var ranked := PowerCalculator.ranked(-1)
			if not ranked.is_empty() and ranked[0].org_id == target:
				return Verdict.FULFILLED
		THRONE:
			var house := GameState.get_organization(target)
			if house == null or not house.is_active():
				return Verdict.FAILED
			if _ruling_house() == target:
				return Verdict.FULFILLED
		EXTINCTION:
			var house := GameState.get_organization(target)
			if house == null or not house.is_active():
				return Verdict.FULFILLED
		GROWTH:
			if GameState.world.global_population >= float(p["param"]):
				return Verdict.FULFILLED
		DECLINE:
			if GameState.world.global_population <= float(p["param"]):
				return Verdict.FULFILLED
		LONGEVITY:
			var person := GameState.get_person(target)
			if person == null:
				return Verdict.FAILED
			if person.is_alive() and person.age_years(tick) >= int(p["param"]):
				return Verdict.FULFILLED
			if not person.is_alive():
				return Verdict.FAILED
		ASCENT:
			var house := GameState.get_organization(target)
			if house == null or not house.is_active():
				return Verdict.FAILED
			if house.rank_tier >= int(p["param"]):
				return Verdict.FULFILLED
		BRANCH:
			if p["met"]:
				return Verdict.FULFILLED
			var org := GameState.get_organization(target)
			if org == null or not org.is_active():
				return Verdict.FAILED
		HEIR:
			var house := GameState.get_organization(target)
			if house == null or not house.is_active():
				return Verdict.FAILED
			var realm := HouseRank.dominant_realm()
			if realm != null and not realm.heir_houses.is_empty() and realm.heir_houses[0] == target:
				return Verdict.FULFILLED
		QUARREL:
			if p["met"]:
				return Verdict.FULFILLED
			if bool(p.get("settled", false)):
				return Verdict.FAILED
		_:
			if p["met"]:
				return Verdict.FULFILLED
	if tick >= int(p["deadline"]):
		return Verdict.FAILED
	return Verdict.PENDING


static func _ruling_house() -> StringName:
	var realm := HouseRank.dominant_realm()
	if realm == null:
		return &""
	var ruler := GameState.get_current_leader(realm.org_id)
	return ruler.house_org_id if ruler != null else &""


# ---------------------------------------------------------------- reading

## Where things stand, in a line: how close the prophecy is, as the world now is.
static func progress(p: Dictionary, tick: int) -> String:
	var target := StringName(p["target"])
	match String(p["kind"]):
		HEGEMONY:
			var ranked := PowerCalculator.ranked(-1)
			for i in ranked.size():
				if ranked[i].org_id == target:
					if i == 0:
						return "いま首位"
					return "いま第%d位　首位の%sとの差 %d" % [i + 1, ranked[0].formal_name(),
						int(ranked[0].power_score - ranked[i].power_score)]
			return "もう世にない"
		THRONE:
			var realm := HouseRank.dominant_realm()
			var ruler := GameState.get_current_leader(realm.org_id) if realm != null else null
			var house := GameState.get_organization(_ruling_house())
			return "いまの%sは%s（%s）" % [realm.leadership_title if realm != null else "長",
				ruler.full_name if ruler != null else "空位",
				house.formal_name() if house != null else "家なし"]
		EXTINCTION:
			var house := GameState.get_organization(target)
			return "存命の者 %d人" % (house.member_count if house != null else 0)
		GROWTH, DECLINE:
			return "いま %s／目標 %s" % [population_words(GameState.world.global_population),
				population_words(float(p["param"]))]
		LONGEVITY:
			var person := GameState.get_person(target)
			if person == null or not person.is_alive():
				return "すでに亡い"
			return "いま%d歳" % person.age_years(tick)
		ASCENT:
			var house := GameState.get_organization(target)
			return "いまは%s" % HouseRank.title_of_house(house) if house != null else "もう世にない"
		INCIDENT:
			for entry in Incidents.pressures():
				if String(entry["kind"]) == String(p["target"]):
					# As 事件 puts it: how much of what it takes is there, not a chance.
					return "条件が揃っている" if float(entry["ready"]) >= 1.0 \
						else "条件 %d割" % int(float(entry["ready"]) * 10.0)
		BRANCH:
			var org := GameState.get_organization(target)
			if org == null:
				return "もう世にない"
			if org.kind == Organization.OrgKind.HOUSE:
				return "いま勢力 %d" % int(org.power_score)
			return "いま勢力 %d%s" % [int(org.power_score), _still_short(Levers.splits_open_to(org))]
		REGIME, FALL:
			var realm := HouseRank.dominant_realm()
			if realm == null:
				return ""
			var settled := _settled_years(tick)
			var calm := "　前の政変から日が浅く、あと%d年は動かない" % settled if settled > 0 else ""
			var challenge := RegimeShift.standing_challenge(realm)
			if challenge.is_empty():
				return "正統性 %d%%　体制に挑む者なし%s" % [int(realm.legitimacy * 100.0), calm]
			return "正統性 %d%%　%sが迫る（掌握 %d%%）%s" % [int(realm.legitimacy * 100.0),
				challenge["org"].formal_name(), int(float(challenge.get("hold", 0.0)) * 100.0), calm]
		NEW_FAITH:
			var faiths := "いま世にある信仰 %d" % GameState.organizations_of_kind(
				Organization.OrgKind.RELIGION).size()
			return faiths + _still_short(Levers.revelations_open())
		REGENT:
			var realm := HouseRank.dominant_realm()
			if realm == null:
				return ""
			var sitting := GameState.get_organization(StringName(realm.offices.get("regent", {})
				.get("house", "")))
			return "いまの摂政は%s" % sitting.formal_name() if sitting != null else "いま摂政は立っていない"
		HEIR:
			var realm := HouseRank.dominant_realm()
			if realm == null:
				return ""
			var at := realm.heir_houses.find(target)
			return "いま跡目家の第%d位" % (at + 1) if at >= 0 else "いまは跡目家に入っていない"
		QUARREL:
			var parts := String(p["target"]).split("|")
			for state in Intrigue.active():
				if parts.size() == 2 and String(state["id"]) == parts[0]:
					var odds := quarrel_odds(p)
					return "形勢 %s（勝ち目 %d%%）" % ["優勢" if odds >= 0.6 else ("劣勢" if odds <= 0.3
						else "五分"), int(odds * 100.0)]
			return "決着した"
		CREED, DOCTRINE_FADE:
			var d := Doctrines.get_doctrine(target)
			if d == null:
				return ""
			return "%s・声望%d%%・国是%d国" % [Doctrines.state_label(d.state), int(d.prestige * 100.0),
				d.adopted_by().size()]
	return ""


## What the nearest of the splits still open is waiting for.
static func _still_short(open: Array[Dictionary]) -> String:
	if open.is_empty():
		return ""
	var short: RuleCondition = open[0]["short"]
	if short == null or short.describe_as.is_empty():
		return ""
	if float(open[0]["near"]) >= 1.0:
		return "　機は熟している（%s）" % short.describe_as
	return "　足りないもの：%s" % short.describe_as


## What a prophecy foretells, without its deadline — the part worth a headline.
static func headline(p: Dictionary) -> String:
	var text := String(p["text"])
	var cut := text.find("のうちに、")
	return text.substr(cut + 5) if cut >= 0 else text


## How bold a prophecy is, one to three, read off what it pays.
static func stars(p: Dictionary) -> int:
	# A term changes what it pays, not how bold the thing foretold is.
	var reward := int(p.get("worth", p["reward"]))
	if reward <= 45:
		return 1
	return 2 if reward <= 80 else 3


## Where the world stood on the thing a prophecy measures when it was spoken:
## the population, or the age. Kept so progress can be read as distance covered.
static func baseline(p: Dictionary, tick: int) -> float:
	match String(p["kind"]):
		GROWTH, DECLINE:
			return GameState.world.global_population
		LONGEVITY:
			var person := GameState.get_person(StringName(p["target"]))
			return float(person.age_years(tick)) if person != null else 0.0
	return 0.0


## How near the world stands to bearing a prophecy out, 0 to 1, for the kinds
## where the world offers a number for it — and -1 for the ones that simply
## happen or do not. This is the half of the race the god can push; the other
## half is the time running out.
##
## Every reading is taken from the rule that will decide the matter: how far a
## claim is from overturning the regime, what a house's standing lacks for the
## next title, what the odds of a quarrel are. A reading that is full but still
## waits on chance or on time stops short of 1.
static func closeness(p: Dictionary, tick: int) -> float:
	var target := StringName(p["target"])
	match String(p["kind"]):
		HEGEMONY:
			var org := GameState.get_organization(target)
			var ranked := PowerCalculator.ranked(-1)
			if org == null or ranked.is_empty() or ranked[0].power_score <= 0.0:
				return -1.0
			return clampf(org.power_score / ranked[0].power_score, 0.0, 1.0)
		INCIDENT:
			for entry in Incidents.pressures():
				if String(entry["kind"]) == String(p["target"]):
					return clampf(float(entry["pressure"]), 0.0, 1.0)
			return -1.0
		EXTINCTION:
			var house := GameState.get_organization(target)
			if house == null or not house.is_active():
				return 1.0
			return clampf(1.5 / float(house.member_count + 1), 0.0, 0.9)
		GROWTH, DECLINE:
			var goal := float(p["param"])
			var from := float(p.get("base", goal / 1.25 if String(p["kind"]) == GROWTH else goal / 0.8))
			if is_equal_approx(goal, from):
				return 1.0
			return clampf((GameState.world.global_population - from) / (goal - from), 0.0, 1.0)
		LONGEVITY:
			var person := GameState.get_person(target)
			if person == null or not person.is_alive():
				return -1.0
			var goal := float(p["param"])
			var from := float(p.get("base", goal - 12.0))
			if goal <= from:
				return 1.0
			return clampf((float(person.age_years(tick)) - from) / (goal - from), 0.0, 1.0)
		REGIME, FALL:
			return _overturn_closeness(String(p["kind"]) == FALL, tick)
		ASCENT:
			return _ascent_closeness(GameState.get_organization(target), int(p["param"]))
		HEIR:
			var realm := HouseRank.dominant_realm()
			if realm == null or realm.heir_houses.is_empty():
				return -1.0
			var at := realm.heir_houses.find(target)
			if at < 0:
				return 0.0
			return float(realm.heir_houses.size() - at) / float(realm.heir_houses.size())
		QUARREL:
			return quarrel_odds(p)
		NEW_FAITH:
			var open := Levers.revelations_open()
			return minf(float(open[0]["near"]), CHANCE_REMAINS) if not open.is_empty() else -1.0
		BRANCH:
			var org := GameState.get_organization(target)
			if org == null or org.kind == Organization.OrgKind.HOUSE:
				return -1.0
			var splits := Levers.splits_open_to(org)
			return minf(float(splits[0]["near"]), CHANCE_REMAINS) if not splits.is_empty() else 0.0
		CREED:
			return _creed_closeness(Doctrines.get_doctrine(target))
		DOCTRINE_FADE:
			var d := Doctrines.get_doctrine(target)
			if d == null or not d.adopted_by().is_empty():
				return 0.0
			var age := float(tick - d.born_tick) / float(Y) / Doctrines.FADE_MIN_YEARS
			return clampf(minf((1.0 - d.prestige) / (1.0 - Doctrines.FADE_PRESTIGE), age), 0.0, CHANCE_REMAINS)
	return -1.0


## As near as a thing can stand that still has to happen by chance.
const CHANCE_REMAINS := 0.95
## As near as it can stand while something forbids it for now.
const NOT_YET := 0.8


## Years before the regime can be overturned again: the last upheaval settles
## the matter for a while.
static func _settled_years(tick: int) -> int:
	var realm := HouseRank.dominant_realm()
	if realm == null:
		return 0
	var last := int(realm.last_fired_tick.get(&"regime_shift", -999999))
	return maxi(0, int(ceil(float(last + RegimeShift.COOLDOWN_TICKS - tick) / float(Y))))


## The strongest claim on the country against what the regime can still set
## against it: at 1 the claim is enough.
static func _overturn_closeness(whole_state: bool, tick: int) -> float:
	var realm := HouseRank.dominant_realm()
	if realm == null or not is_instance_valid(realm.ideology):
		return -1.0
	var challenge := RegimeShift.standing_challenge(realm)
	if challenge.is_empty():
		return 0.0
	var drift := 0.0
	if realm.ideology_baseline != null:
		drift = realm.ideology.ideological_distance(realm.ideology_baseline)
	var bar := RegimeShift.REFOUNDING_THRESHOLD if whole_state else RegimeShift.UPHEAVAL_THRESHOLD
	var near := clampf(float(challenge.get("hold", 0.0)) / maxf(0.05, realm.legitimacy + bar - drift),
		0.0, 1.0)
	# A claim that would seat another ruler on the same ground ends no state.
	if whole_state and int(challenge.get("basis", -1)) == realm.ideology.legitimacy_basis:
		near = minf(near, 0.5)
	if _settled_years(tick) > 0 or CivilWar.is_at_war(realm.org_id):
		near = minf(near, NOT_YET)
	return near


## A title takes the standing it asks for, and a place among those who may hold it.
static func _ascent_closeness(house: Organization, goal: int) -> float:
	if house == null or not house.is_active():
		return -1.0
	var asked := HouseRank.TIER_THRESHOLDS[HouseRank.TIER_NAMES.size() - 1 - goal] + HouseRank.TIER_MARGIN
	var mine := HouseRank.standing_from(HouseRank.grounds_of(house))
	var above: Array[float] = []
	for other in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if other.is_noble() and other.org_id != house.org_id and not HouseRank.is_royal(other):
			above.append(HouseRank.standing_from(HouseRank.grounds_of(other)))
	above.sort()
	above.reverse()
	var places := 0
	for tier in HouseRank.TIER_QUOTA:
		places += int(tier >= goal)
	if places > 0 and above.size() >= places:
		asked = maxf(asked, above[places - 1])
	return clampf(mine / maxf(0.01, asked), 0.0, 0.99)


## How likely the foretold side is to win a quarrel if it were settled today:
## the share of all the luck there is that would leave it on top. -1 once the
## quarrel is over.
static func quarrel_odds(p: Dictionary) -> float:
	var parts := String(p["target"]).split("|")
	if parts.size() != 2:
		return -1.0
	for state: Dictionary in Intrigue.active():
		if String(state["id"]) != parts[0]:
			continue
		var lead := 0.0
		var factors := Intrigue.outlook(state)
		for key: String in factors:
			lead += float(factors[key])
		var spread := 2.0 * Intrigue.LUCK
		if String(state["instigator"]) == parts[1]:
			return clampf((lead + Intrigue.LUCK - Intrigue.WIN_MARGIN) / spread, 0.02, 0.98)
		return clampf((Intrigue.BACKFIRE_MARGIN + Intrigue.LUCK - lead) / spread, 0.02, 0.98)
	return -1.0


static func _creed_closeness(d: Doctrine) -> float:
	if d == null:
		return -1.0
	var near := 0.0
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		if not is_instance_valid(polity.ideology):
			continue
		var pull := (Doctrines.closeness(d, polity.ideology) + 0.25 * d.prestige) / Doctrines.ADOPT_CLOSENESS
		# A state that already has a creed takes up no other.
		if Doctrines.creed_of(polity) != null:
			pull = minf(pull, 0.5)
		near = maxf(near, pull)
	return clampf(near, 0.0, CHANCE_REMAINS)


## Which dials and calamities reach this prophecy, and which way: see Levers.
static func levers(p: Dictionary) -> Array[Dictionary]:
	return Levers.of(p)


## Whoever a prophecy names, as an id a screen can open: a quarrel's target is
## the quarrel and the side in it, of which only the house is somebody.
static func subject_of(p: Dictionary) -> StringName:
	var target := String(p["target"])
	return StringName(target.get_slice("|", 1) if target.contains("|") else target)


static func years_left(p: Dictionary, tick: int) -> int:
	return maxi(0, int(ceil(float(int(p["deadline"]) - tick) / float(Y))))


static func population_words(value: float) -> String:
	if value >= 10000.0:
		return "%.1f万" % (value / 10000.0)
	return "%d" % int(value)
