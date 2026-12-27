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
## What people do when the times come to their door: see Deeds and DeedOdds.
const HUNT := "hunt"
const BUILD := "build"
const HUNGER := "hunger"

const KINDS := [HEGEMONY, THRONE, EXTINCTION, NEW_FAITH, BRANCH, INCIDENT, REGIME,
	FALL, GROWTH, DECLINE, LONGEVITY, ASCENT, REGENT, HEIR, QUARREL, CREED, DOCTRINE_FADE,
	HUNT, BUILD, HUNGER]

## Kinds that cannot be sworn: those the dials alone bring about nine times in ten,
## by tools/oracle_odds.gd, for turning a dial is free. What an oath adds to a
## prophecy breaks even at a little over one chance in two (OATH_STAKE), and what is
## offered is chosen so that no kind comes true oftener than that of itself.
const FORCED_BY_DIALS: Array[String] = [DECLINE, NEW_FAITH]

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
	# toward rather than only wait on. And one that may be sworn, for a god who came to
	# wager. The rest are not more of what only the dials bring, while there is
	# anything else: a god who leaves them alone would be offered nothing that comes.
	var by_hand := pool.filter(func(p: Dictionary) -> bool: return Levers.only_by_hand(p))
	var by_people := pool.filter(func(p: Dictionary) -> bool: return not by_hand.has(p))
	out.append_array(by_hand.slice(0, mini(1, count)))
	if out.is_empty() or not not_sworn_because(out[0], tick).is_empty():
		for candidate: Dictionary in by_people + by_hand.slice(1):
			if out.size() < count and not_sworn_because(candidate, tick).is_empty():
				out.append(candidate)
				break
	for candidate: Dictionary in by_people + by_hand:
		if out.size() < count and not out.has(candidate):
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
			return _make(REGIME, "", "", 0.0, tick, 50, 40,
				"%d年のうちに、統治のかたちが覆る" % 50,
				"飢えと不満、それに力をつけすぎた者が体制を揺るがす")
		FALL:
			if _settled_years(tick) > 40:
				return {}
			return _make(FALL, "", "", 0.0, tick, 80, 40,
				"%d年のうちに、この国が倒れ、新たな国が興る" % 80,
				"体制が覆るだけでは足りない。国そのものが血筋を捨てるほどの変革を")
		GROWTH, DECLINE:
			return _offer_population(kind, rng, tick)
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
		HUNT:
			return _offer_hunt(rng, tick)
		BUILD:
			return _offer_build(rng, tick)
		HUNGER:
			return _offer_hunger(rng, tick)
	return {}


## What a wager with these odds pays, so that what may be hoped for of one is about
## the same whichever it is. The odds are those of a god who touches nothing, or,
## where nothing would come of that, of one who sees to its side of it.
const WORTH := 16.0
## Those of FORCED_BY_DIALS are priced by hand, and low: they are to be had for the
## turning of a dial, and a god who did nothing else would earn twice what one who
## did nothing at all does. An overturn and a fall are priced by hand too, between the
## one time in six they come of themselves and the one in two they come of hunger.

static func _worth(odds: float) -> int:
	return clampi(roundi(WORTH / maxf(0.05, odds)), 20, 90)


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
	return _make(REGENT, String(house.org_id), house.formal_name(), 0.0, tick, 60, _worth(0.22 - 0.05 * place),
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
		_worth(0.3 if realm.heir_houses.has(house.org_id) else 0.18),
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
	var p := _make(QUARREL, "%s|%s" % [state["id"], house.org_id], house.formal_name(), 0.0, tick,
		years, 0,
		"%d年のうちに、%sとの政争に%sが勝つ" % [years, other.formal_name(), house.formal_name()],
		"政争は家格・役職・長との近さ・味方・富・運で決まる。体制の正統性と不満が宮廷を揺らす")
	p["reward"] = _worth(maxf(0.15, quarrel_odds(p)))
	return p


static func _offer_doctrine(kind: String, rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var choices: Array[Doctrine] = []
	for d in Doctrines.living():
		if not d.adopted_by().is_empty():
			continue
		if kind == CREED:
			# Only one that a state without a creed already stands near enough to.
			if _creed_pull(d) >= 1.0:
				choices.append(d)
		elif _years_to_fade(d, tick) >= FADE_YEARS * 0.4 and _years_to_fade(d, tick) <= FADE_YEARS * 1.2:
			choices.append(d)
	if choices.is_empty():
		return {}
	var d: Doctrine = choices[rng.randi_range(0, choices.size() - 1)]
	if kind == CREED:
		return _make(CREED, String(d.doctrine_id), d.name, 0.0, tick, 60, _worth(0.3),
			"%d年のうちに、%sがいずれかの国の国是となる" % [60, d.name],
			"国は新しい体制や、議場を握った派閥の綱領を通じて思想を掲げる。国の向きが教えに近いほど")
	return _make(DOCTRINE_FADE, String(d.doctrine_id), d.name, 0.0, tick, FADE_YEARS, _worth(0.55),
		"%d年のうちに、%sが廃れる" % [FADE_YEARS, d.name],
		"掲げる国も派閥もない思想は声望を失って廃れる。それを説く国が衰えれば")


const FADE_YEARS := 80

## How long a doctrine nobody holds has to live, if nobody takes it up.
static func _years_to_fade(d: Doctrine, tick: int) -> float:
	return maxf((d.prestige - Doctrines.FADE_PRESTIGE) / Doctrines.NEGLECT,
		Doctrines.FADE_MIN_YEARS - float(tick - d.born_tick) / float(Y))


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
	# The head of the world is not taken from far down it: whoever stands well below
	# has never come to it within a prophecy's years.
	var ranked := PowerCalculator.ranked(-1)
	var near: Array[Organization] = []
	for org in ranked.slice(1, 4):
		if org.power_score >= ranked[0].power_score * CONTENDS:
			near.append(org)
	if near.is_empty():
		return {}
	var place := rng.randi_range(0, near.size() - 1)
	var org := near[place]
	return _make(HEGEMONY, String(org.org_id), org.formal_name(), 0.0, tick, 30,
		_worth(remap(org.power_score / ranked[0].power_score, CONTENDS, 1.0, 0.15, 0.45)),
		"%d年のうちに、%sが世で最も力ある組織となる" % [30, org.formal_name()],
		_hegemony_hint(org))


## The share of the leader's strength from which somebody may still overtake it.
const CONTENDS := 0.85


## Which way of turning the world would lift a body over whoever stands first.
static func _hegemony_hint(org: Organization) -> String:
	var swings := Levers.swings_toward(org)
	if swings.is_empty():
		return "理をどう傾けても、首位との差は縮まらない。差を詰めるのは長の器量と人の営み"
	var first: Array = swings[0]["levers"][0]
	var by := "%sを%s" % [Levers.DIAL_NAMES[first[1]], "上げる" if int(first[2]) > 0 else "下げる"] if first[0] == Levers.DIAL \
		else "%sを下す" % ContentRegistry.get_disaster(first[1]).display_name
	return "%sと、首位の%sとの差が縮まる" % [by, PowerCalculator.ranked(-1)[0].formal_name()]


static func _offer_throne(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var realm := HouseRank.dominant_realm()
	if realm == null or not is_instance_valid(realm.ideology):
		return {}
	var houses := _near_the_throne(realm)
	if houses.is_empty():
		return {}
	var house := houses[rng.randi_range(0, houses.size() - 1)]
	var seat := realm.leadership_title if not realm.leadership_title.is_empty() else "国の長"
	return _make(THRONE, String(house.org_id), house.formal_name(), 0.0, tick, 60, _worth(0.16),
		"%d年のうちに、%sの者が%sの座に就く" % [60, house.formal_name(), seat],
		"国の長を決めるのは人の側。家が力と家格を増し、いまの長の家が揺らげば道が開く")


## The houses the seat could pass to: those named to follow, where it goes by blood;
## the first by rank, where it goes by choice; and elsewhere nobody, unless the
## house that holds it is dying out.
static func _near_the_throne(realm: Organization) -> Array[Organization]:
	var ruling := _ruling_house()
	var out: Array[Organization] = []
	match realm.ideology.legitimacy_basis:
		PoliticalSystemAxes.LegitimacyBasis.HEREDITARY:
			for id: StringName in realm.heir_houses.slice(0, 2):
				var heir := GameState.get_organization(id)
				if heir != null and heir.is_active() and id != ruling:
					out.append(heir)
			if not out.is_empty():
				return out
		PoliticalSystemAxes.LegitimacyBasis.ELECTED, PoliticalSystemAxes.LegitimacyBasis.MERITOCRATIC:
			pass
		_:
			var holding := GameState.get_organization(ruling)
			if holding != null and holding.member_count > FRAIL:
				return out
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.NOBLE and house.org_id != ruling \
				and CivilWar.realm_of_house(house) == realm.org_id:
			out.append(house)
	out.sort_custom(func(a, b): return HouseRank.precedence(a) > HouseRank.precedence(b))
	return out.slice(0, 2)


## A house of no more than this many can end within a lifetime.
const FRAIL := 4


static func _offer_extinction(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var royal := HouseRank.royal_house_id()
	var frail: Array[Organization] = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.NOBLE and house.org_id != royal \
				and house.member_count >= 2 and house.member_count <= 5:
			frail.append(house)
	if frail.is_empty():
		return {}
	frail.sort_custom(func(a, b): return a.member_count < b.member_count)
	var house: Organization = frail[rng.randi_range(0, mini(3, frail.size() - 1))]
	return _make(EXTINCTION, String(house.org_id), house.formal_name(), 0.0, tick, 50,
		# Two in five of them come, all sizes together, now that heirs stay at home.
		_worth(1.3 / float(house.member_count)),
		"%d年のうちに、%sの血が絶える" % [50, house.formal_name()],
		"疫病と飢えが家を細らせる。子が生まれる前に")


static func _offer_new_faith(tick: int) -> Dictionary:
	# Each revelation comes once while its faith lives; when all have come there is
	# nothing left to foretell.
	if Religion.root() == null or Levers.revelations_open().is_empty():
		return {}
	return _make(NEW_FAITH, "", "", 0.0, tick, 50, 25,
		"%d年のうちに、新たな信仰が生まれる" % 50,
		"凶作、続く災厄、跋扈する魔物、積み上がる鉱石——世が揺れると新たな啓示が下る")


static func _offer_branch(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	# A family large enough to have more claims than seats, or a body whose own
	# conditions for a split all but hold. The rest never do it within the years.
	var bodies: Array[Organization] = []
	for org in GameState.active_organizations():
		match org.kind:
			Organization.OrgKind.HOUSE:
				if org.is_noble() and org.member_count >= CROWDED_HOUSE:
					bodies.append(org)
			Organization.OrgKind.FACTION, Organization.OrgKind.RELIGION:
				var splits := Levers.splits_open_to(org)
				if not splits.is_empty() and float(splits[0]["near"]) >= NOT_YET:
					bodies.append(org)
	if bodies.is_empty():
		return {}
	bodies.sort_custom(func(a, b): return a.power_score > b.power_score)
	var org: Organization = bodies[rng.randi_range(0, mini(5, bodies.size() - 1))]
	var house := org.kind == Organization.OrgKind.HOUSE
	return _make(BRANCH, String(org.org_id), org.formal_name(), 0.0, tick, 40, _worth(0.5),
		"%d年のうちに、%sが割れて新たな%sが生まれる" % [40, org.formal_name(),
			"分家" if house else "一派"],
		"家督争いや婚姻のもつれで家は割れる" if house
			else "境遇が急に変わると、組織の中の考えが割れる")


## With fewer than this in it, a house has seldom anybody to spare.
const CROWDED_HOUSE := 8


static func _offer_incident(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var possible: Array[Dictionary] = []
	var horizon := tick + 40 * Y - 8 * Y
	for entry in Incidents.pressures():
		var kind: StringName = entry["kind"]
		if Incidents.open_again(kind) > horizon or not _could_break_out(kind) or not _only_the_dials_short(entry):
			continue
		possible.append(entry)
	if possible.is_empty():
		return {}
	var entry: Dictionary = possible[rng.randi_range(0, possible.size() - 1)]
	var ready := float(entry["ready"]) >= 1.0
	# Hunger alone brings a rising, sooner or later. The others are foretold when only
	# the date is wanting, and come as soon as they may, if the hatred lasts that long:
	# with years to spare that would be no wager.
	var rising := StringName(entry["kind"]) == Incidents.KIND_UPRISING
	var years := 40 if rising else _wait_for(entry["kind"], tick) + READY_COMES_IN
	return _make(INCIDENT, String(entry["kind"]), String(entry["label"]), 0.0, tick, years,
		_worth(EVEN if rising else READY_COMES),
		"%d年のうちに、%sが起きる" % [years, entry["label"]],
		"条件は揃っている。あとは時を待つだけ" if ready else "いま足りないもの：%s" % entry["missing"])


## Years a rupture with everything it takes is given to break out in, once nothing bars
## it, and how often it does: it only fails to if the hatred cools first.
const READY_COMES_IN := 3
const READY_COMES := 0.75


static func _wait_for(kind: StringName, tick: int) -> int:
	return maxi(0, int(ceil(float(Incidents.open_again(kind) - tick) / float(Y))))


## Whether everything a rupture takes of people is there already, so that what is
## wanting, if anything, is what the dials can bring. One that still waits for
## somebody to hate enough or be strong enough does not come within the years.
static func _only_the_dials_short(entry: Dictionary) -> bool:
	match entry["kind"]:
		Incidents.KIND_UPRISING:
			return true
	# Hatred, or an army and a weak crown, seldom wait for the people to be angry
	# too: not one seizure in twelve tries came of starving a country that lacked
	# only that, and two murders in eight.
	return float(entry["ready"]) >= 1.0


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


static func _offer_population(kind: String, rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var now := GameState.world.global_population
	var lately := _growth_over(GROWTH_YEARS, tick)
	if now <= 0.0 or is_nan(lately):
		return {}
	if kind == GROWTH:
		var room := 1.0 - _fullness()
		var more := 0.0
		var most := pow(1.0 + SimConfig.BASE_BIRTH_RATE - SimConfig.BASE_DEATH_RATE, GROWTH_YEARS * Y) - 1.0
		if lately >= most * 0.95:
			# Multiplying as fast as people can, and sure to go on: no wager.
			return {}
		if lately >= WORTH_COUNTING:
			# As it has been growing, less what a filling land takes off it, and
			# somewhat over or under that: how much is the wager.
			more = minf(lately * (1.0 + room) * 0.5, most) * rng.randf_range(0.9, 1.15)
		elif room > 0.4 and not Levers.of({"kind": GROWTH, "target": ""}).is_empty():
			# A land that has been brought low, and that the god could let up on.
			more = 0.15
		if more < WORTH_COUNTING * 0.4:
			return {}
		var goal := ceilf(now * (1.0 + more) / 100.0) * 100.0
		return _make(GROWTH, "", "", goal, tick, GROWTH_YEARS, _worth(0.55),
			"%d年のうちに、世の人口が%sに達する" % [GROWTH_YEARS, population_words(goal)],
			"倉が満ち、魔物が静かなら、人はひとりでに増える")
	# People do not dwindle where they have been multiplying, short of the god
	# starving them; it is foretold of a world already in trouble, though not of one so
	# empty that it can only be the god who keeps it so.
	var down := -_growth_over(10, tick)
	if is_nan(down) or down < 0.01 or _fullness() < ALL_BUT_EMPTY:
		return {}
	var floor_value := floorf(now * (1.0 - clampf(down * 2.0, 0.04, 0.2)) / 100.0) * 100.0
	return _make(DECLINE, "", "", floor_value, tick, 30, 12,
		"%d年のうちに、世の人口が%sまで減る" % [30, population_words(floor_value)],
		"疫病、飢饉、魔物——どれも人を減らす")


const GROWTH_YEARS := 40
## The share of the land peopled under which there is nobody left to dwindle.
const ALL_BUT_EMPTY := 0.15
## Growth over those years too small to be told of.
const WORTH_COUNTING := 0.03


## How much the world's people have grown in this many years, by the five-yearly
## table; NAN where it does not go back so far.
static func _growth_over(years: int, tick: int) -> float:
	var then := NAN
	for row: Array in GameState.world.annals:
		if int(row[Annals.TICK]) > tick - years * Y:
			break
		then = float(row[Annals.POPULATION])
	return NAN if is_nan(then) or then <= 0.0 else GameState.world.global_population / then - 1.0


## The share of all the land that is peopled.
static func _fullness() -> float:
	var room := 0.0
	for id: StringName in GameState.world.settlements:
		room += (GameState.world.settlements[id] as SettlementState).capacity
	return clampf(GameState.world.global_population / maxf(1.0, room), 0.0, 1.0)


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
		if p.is_alive() and p.age_years(tick) >= 58 and p.age_years(tick) <= 71:
			eligible.append(p)
	if eligible.is_empty():
		return {}
	var person: NotableIndividual = eligible[rng.randi_range(0, eligible.size() - 1)]
	var age := person.age_years(tick)
	var goal := age + 12
	var years := goal - age + 1
	return _make(LONGEVITY, String(person.person_id), person.full_name, float(goal), tick,
		years, _worth(remap(float(age), 58.0, 73.0, 0.55, 0.05)),
		"%sは%d歳まで生きる" % [person.full_name, goal],
		"疫病と飢えを遠ざけておく。人の寿命は神にも決められない")


static func _offer_ascent(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var top := HouseRank.TIER_NAMES.size() - 1
	var houses: Array[Organization] = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.NOBLE and house.rank_tier < top \
				and not HouseRank.is_royal(house):
			# One whose standing already asks for the title is only waiting for the day.
			var stands := _title_share(house, house.rank_tier + 1)
			if stands >= 0.4 and stands < NOT_YET and _years_to_a_title(house, tick) <= ASCENT_YEARS / 2:
				houses.append(house)
	if houses.is_empty():
		return {}
	var house: Organization = houses[rng.randi_range(0, houses.size() - 1)]
	var goal := house.rank_tier + 1
	return _make(ASCENT, String(house.org_id), house.formal_name(), float(goal), tick, ASCENT_YEARS, _worth(0.34),
		"%d年のうちに、%sが%sに叙される" % [ASCENT_YEARS, house.formal_name(), HouseRank.TIER_NAMES[goal]],
		"所領・力・官職、そして王家との近さが家格を上げる")


const ASCENT_YEARS := 50


## Years before a family can be given a higher title, whatever its standing: a title
## is borne for a generation, a family that lost ground waits, and one has to have
## outgrown its title for a while.
static func _years_to_a_title(house: Organization, tick: int) -> int:
	if house == null:
		return 0
	var from := maxi(HouseRank.may_rise_from(house),
		int(house.last_fired_tick.get(HouseRank.LOST_LAND, -999999)) + HouseRank.HOLD_AFTER_LOSS)
	from = maxi(from, int(house.last_fired_tick.get(HouseRank.OUTGROWN, tick)) + HouseRank.PROVEN_FOR)
	return maxi(0, ceili(float(from - tick) / Y))


# ------------------------------------------------- when the times come to a door

## The share of a chance a term is set by: about as likely as not, for a god who
## has seen to its side of it.
const EVEN := 0.5


## A beast spoken of for fewer years than this is as good as forgotten.
const HUNT_LEAST := 8


## The beast abroad at a place, brought down.
static func _offer_hunt(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var places := _places(func(s: SettlementState) -> bool:
		return not DeedOdds.beast_of(s, tick).is_empty() and not DeedOdds.hunters_of(s, tick).is_empty() \
			and DeedOdds.rumour_left(s, tick) >= HUNT_LEAST)
	if places.is_empty():
		return {}
	var s := places[rng.randi_range(0, places.size() - 1)]
	# About as likely as not, and no longer than it will be spoken of if nobody meets
	# it again.
	var years := mini(clampi(ceili(DeedOdds.years_for(DeedOdds.yearly_kill(), EVEN)), HUNT_LEAST, 40),
		DeedOdds.rumour_left(s, tick))
	var beast := String(DeedOdds.beast_of(s, tick)["name"])
	return _make(HUNT, String(s.id), beast, 0.0, tick, years,
		_worth(DeedOdds.of_hunt(s, tick, years)),
		"%d年のうちに、%sが討たれる" % [years, beast],
		"討ちに出るのは、領主の家の武を好む者か、狩人の長。いつかは誰かが立つが、返り討ちもあり、魔物の多い世ほど多い。この地に魔物を下せばすぐにも立つが、追い払うだけで終わることもある")


## A work that will stand under a name of its own.
static func _offer_build(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var places := _places(func(s: SettlementState) -> bool:
		return DeedOdds.builder_of(s, tick) != null and DeedOdds.lord_of(s, tick).age_years(tick) < DeedOdds.OLD \
			and (DeedOdds.wants(s).is_empty() or not Levers.for_means_to_build(s).is_empty()))
	if places.is_empty():
		return {}
	var s := places[rng.randi_range(0, places.size() - 1)]
	var ready := DeedOdds.wants(s).is_empty()
	var years := _years_to_build(s)
	return _make(BUILD, String(s.id), s.display_name, 0.0, tick, years,
		_worth(DeedOdds.of_building(s, tick, years, true) * (1.0 if ready else 0.8)),
		"%d年のうちに、%sに名を残す普請が成る" % [years, s.display_name],
		_build_hint(s))


static func _build_hint(s: SettlementState) -> String:
	return "学ある領主の座る町が満ち足り、石か材が余れば、橋や堤や塔が建つ。%s" % (
		"元手はもう揃っている。いつ思い立つかは、領主しだい" if DeedOdds.wants(s).is_empty()
		else "いまは%sが、それを阻んでいる" % _wanting_words(s))


## Years a god is given to bring a town what it lacks to build with. Turning a dial is
## free, so they are few enough that it is no sure thing: about seven in ten, and one in
## two where it is a road that monsters shut.
const MEANS_COME_IN := 3


## With the means there a work is a matter of a year or two; without them it waits
## for a god to bring them.
static func _years_to_build(s: SettlementState) -> int:
	return ceili(DeedOdds.years_for(Deeds.BUILD_CHANCE, EVEN)) + (0 if DeedOdds.wants(s).is_empty() else MEANS_COME_IN)


const WANTS := {"food": "飢え", "wealth": "富の乏しさ", "people": "人の少なさ", "material": "石と材の乏しさ"}


## What keeps a town from building, as a noun; "" where nothing does.
static func _wanting_words(s: SettlementState) -> String:
	var out: Array[String] = []
	for want in DeedOdds.wants(s):
		out.append("道を断つ%s" % Trade.CUT_LABELS[Trade.cut_off(s.id)] if want == "road" else String(WANTS[want]))
	return "と".join(out)


## What the lord of a place does when it goes hungry. The place, the lord and the
## answer are all in the target: it is about this one, and dies with them.
static func _offer_hunger(rng: RandomNumberGenerator, tick: int) -> Dictionary:
	var places := _places(func(s: SettlementState) -> bool:
		return DeedOdds.answer_of(s, tick) != "" and DeedOdds.could_hunger(s) \
			and s.food_seasons() <= STORE_EATEN_IN * Y and DeedOdds.lord_of(s, tick).age_years(tick) < DeedOdds.OLD)
	if places.is_empty():
		return {}
	var s := places[rng.randi_range(0, places.size() - 1)]
	var lord := DeedOdds.lord_of(s, tick)
	var answer := DeedOdds.answer_of(s, tick)
	var wait := 0.0 if s.is_starving() else s.food_seasons() / Y
	var years := clampi(ceili(wait + DeedOdds.years_for(Deeds.HUNGER_CHANCE, EVEN)) + 2, 6, 30)
	return _make(HUNGER, "%s|%s|%s" % [s.id, lord.person_id, answer], lord.full_name, 0.0, tick, years,
		_worth(DeedOdds.of_hunger(s, tick, years) * (1.0 if s.is_starving() else 0.8)),
		"%d年のうちに、飢えた%sで領主の%sが%s" % [years, s.display_name, lord.full_name,
			"倉を開く" if answer == "open" else "穀を買い占める"],
		_hunger_hint(s, answer))


static func _hunger_hint(s: SettlementState, answer: String) -> String:
	return "%s人である。%s。この地に干魃を下しても、その下での振る舞いは告げた答えには数えられない" % [
		"公正か、信心深い" if answer == "open" else "欲の深い",
		"町はもう飢えており、あとは本人しだいである" if s.is_starving()
		else "倉は減っているが、持ち直すことも多い。収穫の理を下げれば、飢えは早まる" if s.years_of_store() < INF
		else "だが、収穫の理を下げないかぎり飢えは来ない"]


## A store of more years than this outlasts any famine worth foretelling.
const STORE_EATEN_IN := 10


static func _places(fit: Callable) -> Array[SettlementState]:
	var out: Array[SettlementState] = []
	for id: StringName in GameState.world.settlements:
		if fit.call(GameState.world.settlements[id]):
			out.append(GameState.world.settlements[id])
	return out


static func place_of(p: Dictionary) -> SettlementState:
	if not String(p["kind"]) in [HUNT, BUILD, HUNGER]:
		return null
	return GameState.world.settlements.get(StringName(String(p["target"]).get_slice("|", 0)))


# ----------------------------------------------------------- terms and oaths

## How long the god gives itself. A long term is the likelier and pays less. A short
## one pays more and is a wager: two fifths of the years are about half the odds, and
## if it does not come the run of prophecies kept is over, as with an oath
## (risks_the_run). What a god who touches nothing earns in a century is about the
## same by all three; tools/oracle_odds.gd --gods measures it. The short term's pay can go
## no higher: a god who farms the world stands just under twice one who does not.
enum Term { PLAIN, QUICK, SLOW }
const TERMS := {
	Term.QUICK: {"label": "急", "span": 0.4, "pay": 1.8},
	Term.PLAIN: {"label": "常", "span": 1.0, "pay": 1.0},
	Term.SLOW: {"label": "緩", "span": 1.5, "pay": 0.9},
}
## What an oath pays when it is kept, and what share of the reward is staked. What
## it adds is worth its stake where the odds are above the stake's share of it.
const OATH_PAYS := 2.0
const OATH_STAKE := 0.55
## A prophecy standing this near already is no wager.
const TOO_NEAR_TO_SWEAR := 0.8


## Kinds with one term only. The years of some come from the subject itself:
## somebody's age, a quarrel's end, how long a beast is spoken of, how fast the
## people have been growing, when a rupture may come again; those of a work are two or so already. The others come early or not at all, so that fewer
## years would be no harder.
const ONE_TERM: Array[String] = [LONGEVITY, QUARREL, HUNT, BUILD, GROWTH, CREED, REGENT, INCIDENT, REGIME, FALL]


## The terms a prophecy may be given. One that the dials bring has a single term as
## well, for they bring it as surely in two fifths of the years. A short term is not
## offered if what is foretold could not come for most of it.
static func terms(p: Dictionary, tick: int) -> Array[int]:
	if String(p["kind"]) in ONE_TERM or String(p["kind"]) in FORCED_BY_DIALS or Levers.reach(p) == Levers.Reach.EASY:
		return [Term.PLAIN]
	var out: Array[int] = []
	var quick := float(p["years"]) * float(TERMS[Term.QUICK]["span"])
	var wait := float(_barred_years(p, tick))
	if String(p["kind"]) == DOCTRINE_FADE:
		var d := Doctrines.get_doctrine(StringName(p["target"]))
		wait = _years_to_fade(d, tick) if d != null else 0.0
	if wait <= quick * 0.5:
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
			return _wait_for(StringName(p["target"]), tick)
		ASCENT:
			return _years_to_a_title(GameState.get_organization(StringName(p["target"])), tick)
		HUNGER:
			# Not before the store is eaten, if nothing more were ever grown.
			var s := place_of(p)
			return 0 if s == null or s.is_starving() else ceili(s.food_seasons() / Y)
	return 0


## Whether failing to come true ends the run: for what was staked on it. One spoken
## before short terms were a wager says nothing of it, and only its oath counts.
static func risks_the_run(p: Dictionary) -> bool:
	return bool(p.get("risks", p.get("sworn", false)))


## An offer as it would be spoken with this term: its years, its words, its pay.
static func with_term(offer: Dictionary, term: int, tick: int) -> Dictionary:
	var p := offer.duplicate(true)
	p["term"] = term
	p["worth"] = int(offer["reward"])
	var years := int(offer["years"])
	if term != Term.PLAIN and TERMS.has(term):
		years = maxi(1, roundi(float(years) * float(TERMS[term]["span"])))
		p["reward"] = roundi(float(offer["reward"]) * float(TERMS[term]["pay"]))
	elif String(offer["kind"]) == INCIDENT and StringName(offer["target"]) != Incidents.KIND_UPRISING:
		# What waits for a date is no further from it for having lain on the table.
		years = clampi(years - (tick - int(offer["declared"])) / Y, mini(years, READY_COMES_IN), years)
	p["text"] = String(offer["text"]).replace("%d年のうちに" % int(offer["years"]), "%d年のうちに" % years)
	p["years"] = years
	p["deadline"] = tick + int(p["years"]) * Y
	return p


static func stake_of(p: Dictionary) -> int:
	return maxi(5, roundi(float(p["reward"]) * OATH_STAKE))


## Why this future may not be sworn, in the god's own terms, or "" if it may.
static func not_sworn_because(p: Dictionary, tick: int) -> String:
	if String(p["kind"]) in FORCED_BY_DIALS:
		return "理だけで成せてしまう未来は誓えない"
	var near := closeness(p, tick)
	if String(p["kind"]) == ASCENT:
		# Near for this is standing high enough, though there be years to wait.
		near = _title_share(GameState.get_organization(StringName(p["target"])), int(p["param"]))
	if near >= TOO_NEAR_TO_SWEAR:
		return "もう目前の未来は誓えない"
	return ""


# ------------------------------------------------------------------ judging

## Marks a prophecy whose event has now happened. Events are the only way to
## see some outcomes — a faith born and gone between two looks is still born.
static func notice(p: Dictionary, e: HistoryEvent) -> void:
	if p["met"] or e.tick < int(p["declared"]) or e.tick > int(p["deadline"]):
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
		HUNT, BUILD, HUNGER:
			if e.event_type == HistoryEvent.EventType.DEED:
				p["met"] = _is_the_deed(p, e)


## Whether a deed is the one foretold: this beast dead, a work at this place, this
## lord's answer given there.
static func _is_the_deed(p: Dictionary, e: HistoryEvent) -> bool:
	var target := String(p["target"]).split("|")
	if String(e.payload.get("settlement_id", "")) != target[0]:
		return false
	var kind := String(e.payload.get("kind", ""))
	match String(p["kind"]):
		HUNT:
			return kind == "hunt" and String(e.payload.get("outcome", "")) in ["slain", "both"] \
				and String(e.payload.get("beast", "")) == String(p["target_name"])
		BUILD:
			return kind == "build"
		HUNGER:
			# Hunger, and not a drought in a town that still eats: what a lord does
			# under a call on their own place alone may come before it, and is neither
			# the answer foretold nor the end of it.
			return target.size() == 3 and kind == target[2] and String(e.subject_person_id) == target[1] \
				and String(e.payload.get("trouble", "")) == "famine"
	return false


## Whether an event has already settled the matter, one way or the other.
static func is_decided(p: Dictionary) -> bool:
	return bool(p["met"]) or bool(p.get("settled", false))


## The share of an offered hunt's years the beast has to be spoken of for.
const RUMOUR_COVERS := 0.75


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
		INCIDENT:
			# What had to wait for a date is no wager once the date has drawn near.
			return target == Incidents.KIND_UPRISING or tick - int(p["declared"]) <= READY_COMES_IN * Y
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
		HUNT:
			var s := place_of(p)
			# Or it has lain there so long that the beast will be forgotten first.
			return s != null and not DeedOdds.beast_of(s, tick).is_empty() \
				and DeedOdds.rumour_left(s, tick) >= int(p["years"]) * RUMOUR_COVERS
		BUILD:
			# The one who would build it is gone, or has built it; or the means have come
			# or gone, and the years are not those of such a wager any more.
			var s := place_of(p)
			return s != null and DeedOdds.builder_of(s, tick) != null and int(p["years"]) == _years_to_build(s)
		HUNGER:
			var s := place_of(p)
			return s != null and DeedOdds.answer_of(s, tick) != ""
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
		HUNT:
			if p["met"]:
				return Verdict.FULFILLED
			# Gone without being killed: nobody has heard of it in an age.
			var s := place_of(p)
			if s == null or String(Deeds.beast_at(s, tick).get("name", "")) != String(p["target_name"]):
				return Verdict.FAILED
		HUNGER:
			if p["met"]:
				return Verdict.FULFILLED
			# Dead, gone from the seat, or known already for having done it elsewhere.
			var s := place_of(p)
			var lord := DeedOdds.lord_of(s, tick) if s != null else null
			if lord == null or lord.person_id != subject_of(p) or DeedOdds.has_answered(lord):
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
			if house == null:
				return "もう世にない"
			var wait := _years_to_a_title(house, tick)
			return "いまは%s%s" % [HouseRank.title_of_house(house),
				"　早くともあと%d年は上がらない" % wait if wait > 0 else ""]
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
		HUNT:
			var s := place_of(p)
			if s == null or DeedOdds.beast_of(s, tick).is_empty() and Deeds.beast_at(s, tick).is_empty():
				return "その噂はもう聞かれない"
			var rumour := "噂はあと%d年" % DeedOdds.rumour_left(s, tick)
			var hunters := DeedOdds.hunters_of(s, tick).size()
			if _is_left_alone(s, tick):
				return "一度は追い払われた魔物で、進んで追う者はまずいない。%s　%s" % ["再びこの地に下せば討ち手が立つ"
					if hunters > 0 else "討ちに出られる者も、いまはいない", rumour]
			return "%s　%s　%s" % ["魔物が里に迫り、返り討ちも多い" if DeedOdds.is_pressed(s) else "群れを離れた一頭",
				"討ち手になりうる者 %d人" % hunters if hunters > 0 else "討ちに出られる者がいない", rumour]
		BUILD:
			var s := place_of(p)
			if s == null:
				return ""
			var lord := DeedOdds.builder_of(s, tick)
			if lord == null:
				return "いまの領主は、普請を起こす人ではない"
			var short := _wanting_words(s)
			return "領主の%s（%d歳）　%s" % [lord.full_name, lord.age_years(tick),
				"元手は揃っている" if short.is_empty() else "妨げ：%s" % short]
		HUNGER:
			var s := place_of(p)
			var lord := GameState.get_person(subject_of(p))
			if s == null or lord == null:
				return ""
			return "領主の%s（%d歳）　%s" % [lord.full_name, lord.age_years(tick),
				"町はいま飢えている" if s.is_starving() else ("倉の蓄えはあと%d年" % maxi(1, int(s.years_of_store()))
				if s.years_of_store() < 100.0 else "町は足りている")]
	return ""


## How it might come about, as the world now is. What was written down with the offer
## is of that day, and a prophecy runs for decades: where it told how things stood,
## it is told again from today, and only the rest is quoted.
static func clue(p: Dictionary) -> String:
	match String(p["kind"]):
		INCIDENT:
			for entry: Dictionary in Incidents.pressures():
				if String(entry["kind"]) == String(p["target"]):
					return entry["state"]
		HEGEMONY:
			var org := GameState.get_organization(StringName(p["target"]))
			if org != null and org.is_active():
				return "いまは首位に立っている" if PowerCalculator.ranked(-1)[0] == org else _hegemony_hint(org)
		BUILD:
			var s := place_of(p)
			if s != null:
				return _build_hint(s)
		HUNGER:
			var s := place_of(p)
			var parts := String(p["target"]).split("|")
			if s != null and parts.size() == 3:
				return _hunger_hint(s, parts[2])
	return p["hint"]


## Whether the beast at a place is one that was called down there and driven off,
## and no call is on that would send somebody after it again.
static func _is_left_alone(s: SettlementState, tick: int) -> bool:
	if Deeds.beast_at(s, tick).is_empty() or not DeedOdds.beast_of(s, tick).is_empty():
		return false
	return not GameState.world.active_disasters.any(func(inst: DisasterInstance) -> bool:
		return inst.definition_id == &"monster_incursion" and inst.target_settlement_id == s.id and inst.is_active(tick))


## The same in a word or two, for the kinds that have no number for how near they
## are and only a line to be shown on; "" for the rest.
static func glance(p: Dictionary, tick: int) -> String:
	var s := place_of(p)
	if s == null:
		return ""
	match String(p["kind"]):
		HUNT:
			if DeedOdds.hunters_of(s, tick).is_empty():
				return "討ち手なし"
			if _is_left_alone(s, tick):
				return "追う者なし"
			return "討ち手%d人" % DeedOdds.hunters_of(s, tick).size()
		BUILD:
			if DeedOdds.builder_of(s, tick) == null:
				return "建てる者なし"
			return "元手あり" if DeedOdds.wants(s).is_empty() else "元手が足りない"
		HUNGER:
			if s.is_starving():
				return "飢えている"
			return "蓄え%d年" % maxi(1, int(s.years_of_store())) if s.years_of_store() < 100.0 else "足りている"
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
	if reward <= WORTH / 0.4:
		return 1
	return 2 if reward <= WORTH / 0.25 else 3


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
			return _ascent_closeness(GameState.get_organization(target), int(p["param"]), tick)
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
	return maxi(0, int(ceil(float(RegimeShift.open_again(realm) - tick) / float(Y))))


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


## The standing a title asks for, and the years that have to pass first: with as long
## to wait as anybody ever has, a family is nowhere near it, however it stands.
static func _ascent_closeness(house: Organization, goal: int, tick: int) -> float:
	if house == null or not house.is_active():
		return -1.0
	var wait := float(_years_to_a_title(house, tick) * Y)
	if wait <= 0.0:
		return _title_share(house, goal)
	return minf(_title_share(house, goal), NOT_YET) \
		* (1.0 - minf(1.0, wait / (HouseRank.RISE_AFTER + HouseRank.RISE_AFTER_SPREAD)))


## A title takes the standing it asks for, and a place among those who may hold it.
static func _title_share(house: Organization, goal: int) -> float:
	if house == null:
		return 0.0
	var asked := HouseRank.TIER_THRESHOLDS[HouseRank.TIER_NAMES.size() - 1 - goal] + HouseRank.RISE_MARGIN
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
	var near := _creed_pull(d)
	# A state that already has a creed takes up no other.
	if near < 0.5:
		for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
			if is_instance_valid(polity.ideology):
				near = maxf(near, minf(_pull_on(d, polity), 0.5))
	return clampf(near, 0.0, CHANCE_REMAINS)


## How strongly a doctrine draws the states that have no creed: at 1 one of them
## might take it up any year.
static func _creed_pull(d: Doctrine) -> float:
	var pull := 0.0
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		if is_instance_valid(polity.ideology) and Doctrines.creed_of(polity) == null:
			pull = maxf(pull, _pull_on(d, polity))
	return pull


static func _pull_on(d: Doctrine, polity: Organization) -> float:
	return (Doctrines.closeness(d, polity.ideology) + 0.25 * d.prestige) / Doctrines.ADOPT_CLOSENESS


## Which dials and calamities reach this prophecy, and which way: see Levers.
static func levers(p: Dictionary) -> Array[Dictionary]:
	return Levers.of(p)


## Whoever a prophecy names, as an id a screen can open: a quarrel's target is
## the quarrel and the side in it, of which only the house is somebody, and that of
## a hunger the place, its lord and what they will do.
static func subject_of(p: Dictionary) -> StringName:
	var target := String(p["target"])
	return StringName(target.get_slice("|", 1) if target.contains("|") else target)


## The run and the oath apart: what a prophecy pays for itself, what an oath adds
## to it, and what the run does. The run is a share of the first alone, or a long
## one would make every oath a good one.
static func pays(p: Dictionary, run: float) -> Dictionary:
	var own := float(p["reward"])
	return {"own": roundi(own), "oath": roundi(own * (OATH_PAYS - 1.0)) if bool(p.get("sworn", false)) else 0,
		"run": roundi(own * run)}


static func years_left(p: Dictionary, tick: int) -> int:
	return maxi(0, int(ceil(float(int(p["deadline"]) - tick) / float(Y))))


static func population_words(value: float) -> String:
	if value >= 10000.0:
		return "%.2f万" % (value / 10000.0)
	return "%d" % int(value)
