class_name Deeds
extends RefCounted

## 逸話 — what somebody did when the times came to their door.
##
## Between birth, marriage and death a person does nothing here unless they hold a
## seat, and the weather the god sends falls on numbers. A deed is where the two
## meet: monsters, hunger, plague or plenty on one side, and on the other whoever
## happens to be standing there, with the nature they were born with. The world
## makes a deed possible. Nothing outside the person decides whether it is done, or
## which of two opposite things is done: the same famine opens one lord's
## granaries and shuts his neighbour's.
##
##   魔物討ち   monsters press a place / a martial adult of the house that holds it,
##             or the head of its hunters / the beast dies, or they do, or both, or
##             it is only driven off
##   魔物の害   monsters run wild and there is nobody of that kind / a village gone,
##             a town besieged
##   倉を開く・買い占め     a hungry place / its lord, just or pious — or greedy
##   疫病に留まる・町を捨てる  a sick place / its lord, just or pious — or cautious
##             or greedy
##   普請      a rich or a well-peopled place with timber or stone to spare / a
##             learned lord / a bridge, a levee or a tower that stands under a name
##             of its own
##
## So a reader who leaves the world alone still meets a bridge with a name every
## ten or twenty years and, once in a long while, a beast strayed out of the wilds;
## one who sends monsters meets several tales a decade.
##
## A deed colours a life and decides nothing larger. It is a ground of rank that
## fades in a couple of generations (HouseRank), a lean in the loyalty of those who
## serve (Retainers), a season's mood in the town. What stays is the telling: the
## epithet, the landmark, the beast that is still out there when the next one goes.
##
## A calamity called down on one place kills nobody here. Whoever holds a place and
## what they are like can be read off a sheet, so if such a call could cost a lord
## their life it would be a way to choose whose. Those who answer it come home; only
## what lies on the whole world takes them.
##
## And it moves nobody's standing, for the same reason: a lord whose sheet says he
## would run from a plague could be sent one. What was done under such a call
## (`called` on the entry, on the doer's record and on the house's) is told like any
## other deed, epithet and all, and weighs nothing in rank or in anybody's loyalty.
## Nor does it use up what a lord would have done of themselves: one who opened the
## granary in a hunger that a call had brought is there to open it again when the
## town's own comes, or a call on the neighbours would take that comfort from it.
##
## Each place is looked at once a year, in a season of its own (see Phase), or half
## the news of a troubled country would come in one season of the four; from a stream
## of its own.


# ---------------------------------------------------------- when a deed can be
#
# Every condition is one of the predicates below and every threshold one of these
# numbers, so that the economy can be changed under them and they retuned here.

## Beasts come down on the towns where the world lives in fear of monsters
## (WorldState.monsters_high); at this threat (0..1) they do as they like where
## nobody stands up to them.
const RAMPAGE_THREAT := 0.6
## The threat is monsters against people, and a country grown large and well hunted
## never sees it rise again, however many are sent. They are sent all the same, and
## each has to be met by somebody: so the rate they come at counts for itself, from
## where the dial says 多い.
const PRESS_SPAWN := 1.4
const RAMPAGE_SPAWN := 2.0
## The same for monsters called down on one place, by what they add there (0..1).
const PRESS_RAID := 0.15
const RAMPAGE_RAID := 0.25
## How strongly a calamity or a blessing has to have hold of a place, 0..1.
const CALAMITY_HOLDS := 0.35
## Among the richest third of the towns, and not merely the least poor.
const RICH_SHARE := 1.0 / 3.0
const RICH_WEALTH := 600.0
## Or, short of rich, this much of its ground peopled: a town of some standing.
const WELL_PEOPLED := 0.2
## Ore or timber in store for each person living there.
const SPARE_PER_HEAD := 0.1

# ----------------------------------------------------------------- how often

## A place in a year, while its condition holds. World-wide weather lasts for
## generations; a calamity on one place is over in five years, and somebody there
## is likelier to be put to it.
const BEAST_CHANCE := 0.04
## One that strays out of the wilds where nothing presses at all.
const STRAY_CHANCE := 0.0035
const BEAST_CHANCE_HERE := 0.45
## While an incursion is on over the whole world, which is four years.
const BEAST_CHANCE_INCURSION := 0.08
## Of the times nobody goes, how often it comes to more than fear.
const HARM_SHARE := 0.3
const HARM_SHARE_RAMPANT := 0.45
const HUNGER_CHANCE := 0.22
const HUNGER_CHANCE_HERE := 0.3
const PLAGUE_CHANCE := 0.14
const PLAGUE_CHANCE_HERE := 0.3
const BUILD_CHANCE := 0.4
## A beast already known is gone after sooner than a rumour.
const KNOWN_BEAST := 4.0
## Years a place is left alone after a tale of the same sort: a hunger that lasts a
## century is one tale in two generations, not one for every lord.
const REST := {"beast": 12, "hunger": 40, "plague": 15, "build": 10}
## What stands at one place under a name of its own. Where there are so many, the
## oldest is built anew, under the name of whoever does it, once it is this old: or
## in a thousand years every town would be full, and nobody ever build again.
const MAX_LANDMARKS := 6
const WORN_YEARS := 300
## A beast not heard of for this long is not the same beast.
const BEAST_FORGOTTEN_YEARS := 25

# ------------------------------------------------------------------ outcomes

const HUNT_FELL := 0.22
const HUNT_BOTH := 0.12
## A beast that strayed out of quiet wilds alone is this much less of a match.
const LONE_BEAST := 0.4
## Those two are deaths. Where the monsters were called down on the place alone it
## comes to neither, and as often the beast is driven off alive.
const HUNT_OLDEST := 55
const VIGIL_DEATH := 0.15

# What it does to the place: a mood, which the season's own reckoning (see
# GameState.step_resources) then carries back to where the times would have it.
const UNREST := {"slain": -0.06, "driven": -0.03, "harm": 0.1, "open": -0.12, "hoard": 0.12, "stay": -0.08,
	"flee": 0.08, "build": -0.05}
const VILLAGE_LOST := 0.06
const SIEGE_LOST := 0.03
const BUILD_COST := 0.1

## What those who serve a house make of a head who stayed with the sick, or fled.
const SERVANTS_REGARD := {"stay": 0.15, "flee": -0.15}
const REGARD_YEARS := 25.0

## Which sort of tale a deed is, for REST.
const SORT := {"hunt": "beast", "harm": "beast", "open": "hunger", "hoard": "hunger",
	"stay": "plague", "flee": "plague", "build": "build"}
const CALLED := "_called"

## What a lord does, by the first of their traits that has an answer.
const BY_TRAIT_IN_HUNGER := {&"just": "open", &"pious": "open", &"greedy": "hoard"}
const BY_TRAIT_IN_PLAGUE := {&"just": "stay", &"pious": "stay", &"cautious": "flee", &"greedy": "flee"}


static func step(tick: int) -> void:
	var skies := {}
	for id: StringName in GameState.world.settlements:
		if not Phase.due(id, tick, SimConfig.TICKS_PER_YEAR):
			continue
		if skies.is_empty():
			skies = _of_the_year(tick)
		var s: SettlementState = GameState.world.settlements[id]
		var sky: Dictionary = skies.get(id, skies[&""])
		_beast(s, sky, tick)
		if s.is_starving() or _is_parched(s, sky):
			_hunger(s, sky, tick)
		if _is_sick(s, sky):
			_plague(s, sky, tick)
		if _prospers(s) and _has_material(s):
			_build(s, tick)


# --------------------------------------------------------------- conditions

## What lies on each place: how strongly each calamity has hold of it, with those
## over the whole world, under the empty id for places with none of their own.
## `here` names the ones called down on that place alone; `events` the disaster each
## came from.
static func _calamities(tick: int) -> Dictionary:
	var world := {"here": {}, "raid": 0.0, "from": {}}
	var out := {&"": world}
	for pass_over_places: bool in [false, true]:
		for inst in GameState.world.active_disasters:
			if (inst.target_settlement_id != &"") != pass_over_places or not inst.is_active(tick):
				continue
			var def := ContentRegistry.get_disaster(inst.definition_id)
			if def == null:
				continue
			var on: Dictionary = world
			if pass_over_places:
				if not out.has(inst.target_settlement_id):
					out[inst.target_settlement_id] = world.duplicate(true)
				on = out[inst.target_settlement_id]
				on["here"][inst.definition_id] = true
			var strength := def.intensity_at(inst.progress(tick)) * inst.magnitude
			on[inst.definition_id] = maxf(float(on.get(inst.definition_id, 0.0)), strength)
			on["from"][inst.definition_id] = inst.disaster_id
			if pass_over_places:
				on["raid"] = maxf(float(on["raid"]), float(def.effects_upon_one().get("raid", 0.0)) * strength)
	return out


## The same, as the deeds of a year are asked under it: `sent` is the monster dial of
## the year. Every town answers to the same one, whichever season it is asked in, or a
## god could turn the dial for one town's season and hunt its lord.
static func _of_the_year(tick: int) -> Dictionary:
	var out := _calamities(tick)
	for sky: Dictionary in out.values():
		sky["sent"] = GameState.world.monsters_this_year
	return out


## Monsters come down on this place.
static func _monsters_press(_s: SettlementState, sky: Dictionary) -> bool:
	return GameState.world.monsters_high() or _sent(sky) >= PRESS_SPAWN \
		or _is_incursion(sky) or float(sky["raid"]) >= PRESS_RAID


## And do as they like there, unless somebody stands up to them.
static func _monsters_rampage(_s: SettlementState, sky: Dictionary) -> bool:
	return GameState.world.global_monster_threat_level >= RAMPAGE_THREAT \
		or _sent(sky) >= RAMPAGE_SPAWN \
		or _is_incursion(sky) or float(sky["raid"]) >= RAMPAGE_RAID


## How many monsters the dial sends: in the year, where a deed hangs on it, or as it
## stands now, for whoever only looks.
static func _sent(sky: Dictionary) -> float:
	return float(sky.get("sent", GameState.world.monster_spawn_rate))


## A great incursion is on.
static func _is_incursion(sky: Dictionary) -> bool:
	return float(sky.get(&"monster_incursion", 0.0)) >= CALAMITY_HOLDS


## Monsters called down on this place and no other.
static func _is_called(sky: Dictionary) -> bool:
	return (sky["here"] as Dictionary).has(&"monster_incursion")


## The fields of this one place have dried up, though the realm still feeds it.
static func _is_parched(_s: SettlementState, sky: Dictionary) -> bool:
	return (sky["here"] as Dictionary).has(&"drought") and float(sky.get(&"drought", 0.0)) >= CALAMITY_HOLDS


static func _is_sick(_s: SettlementState, sky: Dictionary) -> bool:
	return float(sky.get(&"plague", 0.0)) >= CALAMITY_HOLDS


## Fed, reached by some road, and with money about: well above the ordinary town,
## among the richest third, or grown into its ground.
static func _prospers(s: SettlementState) -> bool:
	if s.wealth < RICH_WEALTH or s.is_starving() or Trade.cut_off(s.id) != "":
		return false
	return s.fullness() >= WELL_PEOPLED or Industry.is_rich(s) \
		or float(Industry.wealth_rank(s) - 1) < float(GameState.world.settlements.size()) * RICH_SHARE


## There is stone or timber lying about.
static func _has_material(s: SettlementState) -> bool:
	return maxf(s.local_ore, s.local_wood) >= s.population * SPARE_PER_HEAD


## With `of_itself`, no tale of a hunger that was called down is counted.
static func _is_rested(s: SettlementState, sort: String, tick: int, of_itself := false) -> bool:
	for key: String in [sort] if of_itself else [sort, sort + CALLED]:
		if s.last_deeds.has(key) and tick - int(s.last_deeds[key]) < int(REST[sort]) * SimConfig.TICKS_PER_YEAR:
			return false
	return true


## What a deed is written down under in SettlementState.last_deeds. Only of hunger is
## there one that comes of itself and one that is called down.
static func rest_key(kind: String, called: bool) -> String:
	var sort := String(SORT.get(kind, kind))
	return sort + CALLED if called and sort == "hunger" else sort


## The head of the house that holds a place, if grown.
static func _lord_of(s: SettlementState, tick: int) -> NotableIndividual:
	var lord := GameState.get_current_leader(s.ruling_house_id)
	return lord if lord != null and lord.is_alive() and lord.is_adult(tick) else null


## With `of_itself`, not counting what was done under a call.
static func has_done(p: NotableIndividual, kind: String, of_itself := false) -> bool:
	return p.deeds.any(func(d: Dictionary) -> bool:
		return d["kind"] == kind and not (of_itself and bool(d.get("called", false))))


# ------------------------------------------------------------------ monsters

## The beast that is out there now, as far as anybody knows: {name, since, last,
## event, fell}. Empty if the last one is dead, or has not been heard of in an age.
static func beast_at(s: SettlementState, tick: int) -> Dictionary:
	if s.beast.is_empty() or tick - int(s.beast["last"]) > BEAST_FORGOTTEN_YEARS * SimConfig.TICKS_PER_YEAR:
		return {}
	return s.beast


## The same, for whoever would name it as a danger now. One that was called down
## here is a story again once the call is over and nothing else presses.
static func beast_abroad(s: SettlementState, tick: int) -> Dictionary:
	var known := beast_at(s, tick)
	return known if known.is_empty() or are_monsters_about(s, tick) else {}


## Whether monsters are more than a story here now.
static func are_monsters_about(s: SettlementState, tick: int) -> bool:
	var known := beast_at(s, tick)
	if not known.is_empty() and not bool(known.get("called", false)):
		return true
	var skies := _calamities(tick)
	return _monsters_press(s, skies.get(s.id, skies[&""]))


static func _beast(s: SettlementState, sky: Dictionary, tick: int) -> void:
	var called := _is_called(sky)
	var known := beast_at(s, tick)
	# One that was called down here draws nobody out once the call is over, or it
	# would go on hunting the house it was sent to.
	var draws := not known.is_empty() and not bool(known.get("called", false))
	if not draws and not called and not _is_rested(s, "beast", tick):
		return
	var rng := RngService.stream(&"deeds")
	var chance := (BEAST_CHANCE_INCURSION if _is_incursion(sky) else BEAST_CHANCE) * (KNOWN_BEAST if draws else 1.0)
	var pressed := _monsters_press(s, sky)
	if not pressed and not draws:
		chance = STRAY_CHANCE
	if called:
		chance = BEAST_CHANCE_HERE
	if rng.randf() >= chance:
		return
	var hunters := _hunters_of(s, tick)
	if hunters.is_empty():
		# A place that has just been struck is not struck again at once, whoever is
		# still out there.
		if pressed and _is_rested(s, "beast", tick) \
				and rng.randf() < (HARM_SHARE_RAMPANT if _monsters_rampage(s, sky) else HARM_SHARE):
			_harm(s, known, sky, tick, rng)
		return
	var hunter: NotableIndividual = hunters[rng.randi_range(0, hunters.size() - 1)]
	var fate := rng.randf()
	var outcome := "slain"
	if not pressed:
		fate /= LONE_BEAST
	if fate < HUNT_FELL + HUNT_BOTH:
		outcome = "driven" if called else ("fell" if fate < HUNT_FELL else "both")
	_hunt(s, hunter, known, outcome, sky, tick)


## Whoever of a place would go: martial adults of the house that holds it, and the
## head of a hunters' guild that has its hall or its following there. Nobody twice.
static func _hunters_of(s: SettlementState, tick: int) -> Array[NotableIndividual]:
	var out: Array[NotableIndividual] = []
	for p in GameState.house_members(s.ruling_house_id):
		if p.has_tag(&"martial") and _can_hunt(p, tick):
			out.append(p)
	for guild in GameState.organizations_of_kind(Organization.OrgKind.GUILD):
		if guild.archetype_id != &"monster_hunters_guild" \
				or (guild.org_id != s.dominant_guild_id and guild.dynasty_seat_settlement_id != s.id):
			continue
		var head := GameState.get_current_leader(guild.org_id)
		if head != null and head.is_alive() and _can_hunt(head, tick) and not out.has(head):
			out.append(head)
	return out


static func _can_hunt(p: NotableIndividual, tick: int) -> bool:
	return p.is_adult(tick) and p.age_years(tick) <= HUNT_OLDEST and not has_done(p, "hunt")


static func _hunt(s: SettlementState, p: NotableIndividual, known: Dictionary, outcome: String,
		sky: Dictionary, tick: int) -> void:
	var facts := _facts("hunt", s, p, tick)
	facts["outcome"] = outcome
	facts.merge(_beast_facts(s, known, sky, tick))
	facts["dead"] = outcome in ["fell", "both"]
	if outcome in ["slain", "both"]:
		# Somebody of theirs may have gone before them.
		for id: Variant in known.get("fell", []):
			if ChronicleText.kin(GameState.get_person(StringName(id)), p) != "":
				facts["avenged"] = String(id)
	var e := _record(facts, s, p, _whence(known, sky, &"monster_incursion", p.birth_event_id), tick)
	if outcome != "fell":
		_felt(s, "driven" if outcome == "driven" else "slain", facts.has("called"))
	if facts["dead"]:
		Demography.fall_in_a_deed(p, tick, "beast", e.event_id)


## Nobody went.
static func _harm(s: SettlementState, known: Dictionary, sky: Dictionary, tick: int,
		rng: RandomNumberGenerator) -> void:
	var facts := {"kind": "harm", "settlement_id": String(s.id)}
	facts.merge(_beast_facts(s, known, sky, tick))
	# A village is lost once; where none is left it is the town.
	var village := ChronicleText.village_near(s, tick)
	facts["loss"] = "siege" if rng.randf() < 0.35 or village == "" else "village"
	if facts["loss"] == "village":
		facts["village"] = village
	var house := GameState.get_organization(s.ruling_house_id)
	_record(facts, s, null, _whence(known, sky, &"monster_incursion",
		house.origin_event_id if house != null else &""), tick)
	_felt(s, "harm", facts.has("called"))
	s.population = maxf(SimConfig.MIN_POPULATION,
		s.population * (1.0 - (VILLAGE_LOST if facts["loss"] == "village" else SIEGE_LOST)))


## A beast's name comes from the place and how many it has had, never from a
## stream; the one still out there keeps its own.
static func _beast_facts(s: SettlementState, known: Dictionary, sky: Dictionary, tick: int) -> Dictionary:
	var facts := {"beast": String(known["name"]), "beast_since": int(known["since"])} if not known.is_empty() \
		else {"beast": ChronicleText.beast_name(s, s.beasts_seen), "beast_since": tick, "new_beast": true}
	if _is_called(sky):
		facts["called"] = true
	return facts


# --------------------------------------------------------- hunger and plague

static func _hunger(s: SettlementState, sky: Dictionary, tick: int) -> void:
	# A town that would starve without the drought on it as well starves of itself.
	var called := s.hunger_called or not s.is_starving()
	var here := called and _is_parched(s, sky)
	var p := _lord_of(s, tick)
	if p == null or not _is_rested(s, "hunger", tick, not called):
		return
	var kind := _by_trait(p, BY_TRAIT_IN_HUNGER)
	if kind == "" or has_done(p, "open", not called) or has_done(p, "hoard", not called):
		return
	if RngService.stream(&"deeds").randf() >= (HUNGER_CHANCE_HERE if here else HUNGER_CHANCE):
		return
	var facts := _facts(kind, s, p, tick)
	facts["trouble"] = "famine" if s.is_starving() else "drought"
	if called:
		facts["called"] = true
	if has_done(p, kind):
		facts["again"] = true
	var brought := called or not (sky["here"] as Dictionary).has(&"drought")
	_record(facts, s, p, _whence({}, sky, &"drought" if brought else &"", p.birth_event_id), tick)
	_felt(s, kind, called)


static func _plague(s: SettlementState, sky: Dictionary, tick: int) -> void:
	var here: bool = (sky["here"] as Dictionary).has(&"plague")
	var p := _lord_of(s, tick)
	if p == null or not _is_rested(s, "plague", tick):
		return
	var kind := _by_trait(p, BY_TRAIT_IN_PLAGUE)
	if kind == "" or has_done(p, "stay") or has_done(p, "flee"):
		return
	var rng := RngService.stream(&"deeds")
	if rng.randf() >= (PLAGUE_CHANCE_HERE if here else PLAGUE_CHANCE):
		return
	var facts := _facts(kind, s, p, tick)
	facts["dead"] = kind == "stay" and not here and rng.randf() < VIGIL_DEATH
	facts["capital"] = _is_capital(s)
	if here:
		facts["called"] = true
	var e := _record(facts, s, p, _whence({}, sky, &"plague", p.birth_event_id), tick)
	_felt(s, kind, facts.has("called"))
	if facts["dead"]:
		Demography.fall_in_a_deed(p, tick, "vigil", e.event_id)


static func _by_trait(p: NotableIndividual, answers: Dictionary) -> String:
	for tag in p.personality_tags:
		if answers.has(tag):
			return answers[tag]
	return ""


static func _is_capital(s: SettlementState) -> bool:
	return CivilWar.capital_of(GameState.get_organization(s.controlling_org_id)) == s


# ------------------------------------------------------------------ building

static func _build(s: SettlementState, tick: int) -> void:
	var p := _lord_of(s, tick)
	if p == null or not p.has_tag(&"scholarly") or has_done(p, "build") \
			or not _has_room_to_build(s, tick) or not _is_rested(s, "build", tick):
		return
	if RngService.stream(&"deeds").randf() >= BUILD_CHANCE:
		return
	var facts := _facts("build", s, p, tick)
	facts["thing"] = _thing_to_build(s, tick)
	facts["material"] = "ore" if s.local_ore > s.local_wood else "wood"
	facts["landmark"] = ChronicleText.landmark_name(s, p, facts["thing"], tick)
	# The name it stands under is what the event is called by, too.
	EventNames.stamped(facts, facts["landmark"])
	_record(facts, s, p, p.birth_event_id, tick)
	_felt(s, "build")
	s.wealth *= 1.0 - BUILD_COST


static func _has_room_to_build(s: SettlementState, tick: int) -> bool:
	return s.landmarks.size() < MAX_LANDMARKS \
		or tick - int(s.landmarks[0]["tick"]) >= WORN_YEARS * SimConfig.TICKS_PER_YEAR


## Something the place has not got yet, and what its people live on wants first.
## Where there is no more room, another of what has stood longest: GameState.apply
## takes that away.
static func _thing_to_build(s: SettlementState, tick: int) -> String:
	if s.landmarks.size() >= MAX_LANDMARKS:
		return String(s.landmarks[0]["thing"])
	var wanted: Array = {Industry.FARMING: ["levee", "bridge", "tower"], Industry.TRADE: ["bridge", "tower", "levee"],
		Industry.FORESTRY: ["bridge", "levee", "tower"], Industry.MINING: ["tower", "bridge", "levee"],
		Industry.FRONTIER: ["tower", "levee", "bridge"]}.get(s.industry, ["bridge", "levee", "tower"])
	for thing: String in wanted:
		if not s.landmarks.any(func(l: Dictionary) -> bool: return l["thing"] == thing):
			return thing
	return wanted[ChronicleText.variant(wanted.size(), tick, s.id, "thing")]


# ----------------------------------------------------------------- recording

static func _facts(kind: String, s: SettlementState, p: NotableIndividual, tick: int) -> Dictionary:
	var facts := {"kind": kind, "settlement_id": String(s.id), "age": p.age_years(tick), "seat": _seat_of(p)}
	for tag in p.personality_tags:
		if ChronicleText.trait_shows(tag, kind):
			facts["trait"] = String(tag)
			break
	return facts


## What somebody was then, which is what the news goes by; they may be more later.
static func _seat_of(p: NotableIndividual) -> String:
	var best := ""
	for t in p.open_tenures():
		var org := GameState.get_organization(t.org_id)
		if org == null:
			continue
		match org.kind:
			Organization.OrgKind.POLITICAL_SYSTEM:
				return "ruler"
			Organization.OrgKind.HOUSE:
				if org.is_noble():
					best = "head"
			_:
				if best == "":
					best = "body"
	return best


static func _record(facts: Dictionary, s: SettlementState, p: NotableIndividual, origin: StringName,
		tick: int) -> HistoryEvent:
	return HistoryLog.emit_event(HistoryEvent.EventType.DEED, tick, ChronicleText.deed(facts, s, p, tick),
		facts, p.house_org_id if p != null else s.ruling_house_id,
		p.person_id if p != null else &"", origin)


## What a deed came of: the beast's last tale, or the calamity that lies on the
## place, or else only the doer's own beginning.
static func _whence(known: Dictionary, sky: Dictionary, calamity: StringName, otherwise: StringName) -> StringName:
	if not known.is_empty():
		return StringName(known["event"])
	var id: StringName = (sky["from"] as Dictionary).get(calamity, &"")
	if id == &"":
		return otherwise
	# It is running, so it is among the last things written down.
	for i in range(HistoryLog.buffer.size() - 1, maxi(-1, HistoryLog.buffer.size() - 2000), -1):
		var e: HistoryEvent = HistoryLog.buffer[i]
		if e.event_type == HistoryEvent.EventType.DISASTER_OCCURRED and e.payload.has("disaster") \
				and String(e.payload["disaster"].get("disaster_id", "")) == String(id):
			return e.event_id
	return otherwise


## The mood of the town. As with the hardship of a calamity on one place, what is
## added here never brings it to the point of rising by itself. Under a call on the
## place what is added is the call's, and what is taken away is no more than it stirred.
static func _felt(s: SettlementState, how: String, called := false) -> void:
	var by: float = UNREST[how]
	var before := s.unrest
	if by > 0.0:
		s.unrest = maxf(s.unrest, minf(s.unrest + by, SimConfig.HARDSHIP_CEILING))
	else:
		s.unrest = maxf(0.0, s.unrest + (maxf(by, -s.stirred) if called else by))
	if called:
		s.stirred = maxf(0.0, s.stirred + s.unrest - before)
	else:
		s.stirred = minf(s.stirred, s.unrest)


# ------------------------------------------------------------------- readers

## What the families in its service make of a house whose head stood by the sick or
## left them: a term of their loyalty, gone with the head or with the years. A sickness
## called down on that place alone is not held for or against anybody.
static func servants_regard(liege: Organization, tick: int) -> float:
	var head := GameState.get_current_leader(liege.org_id)
	if head == null or head.deeds.is_empty():
		return 0.0
	var total := 0.0
	for d: Dictionary in head.deeds:
		if SERVANTS_REGARD.has(d["kind"]) and not bool(d.get("called", false)):
			var years := float(tick - int(d["tick"])) / SimConfig.TICKS_PER_YEAR
			total += float(SERVANTS_REGARD[d["kind"]]) * maxf(0.0, 1.0 - years / REGARD_YEARS)
	return total
