class_name RegimeShift
extends RefCounted

## Why a regime falls, and what replaces it.
##
## Until now the country's ideology drifted but its institutions never did: the
## crown stayed a crown however strong the guilds got, and only the adjectives in
## front of it changed. This is the part that lets the machine itself be taken.
## What a regime rests on and who decides in it are discrete facts, and they
## change hands when somebody else is visibly holding the country up.
##
## Three things can hold a country up instead of its government: a bloc with the
## seats (see SocialTies), a trade strong enough to outweigh the throne, or a
## population angry enough that neither of those matters. Each wants a different
## constitution, and the strongest of them writes it.
##
## Legitimacy is the regime's side of that argument. It is not a dial anyone
## sets: it drains while somebody else is holding the country up and recovers
## while nobody is, which is why a regime can survive one strong guild for
## generations and then fall to the same guild in a bad decade.

## How far a challenger's hold must exceed the regime's standing before the
## settlement of the last upheaval stops holding.
const UPHEAVAL_THRESHOLD := 0.34
## Regimes are not overturned twice in a lifetime: this long at the most, and less
## by up to the second, by a measure of each upheaval's own.
const COOLDOWN_TICKS := 400
const COOLDOWN_SPREAD := 200
## Ending a country takes more than amending one. A claim strong enough to make
## the chamber sit differently is not automatically strong enough to say the
## state itself is finished, so the second kind is held to a harder bar and the
## pressure keeps building until it clears — which is also what stops a bad
## century producing a new country every other decade.
const REFOUNDING_THRESHOLD := 0.48

## Seats a bloc needs before the chamber is a claim on the country.
const CHAMBER_PLURALITY := 0.40
## Unrest at which the street is a claimant in its own right.
const STREET_FLOOR := 0.45
## How much of the world one faith must hold before the altar is a claim on the
## throne rather than a matter for the temple.
const ALTAR_REACH := 0.55

const LEGITIMACY_DRIFT := 0.012
## Legitimacy a regime keeps when nobody at all is challenging it.
const LEGITIMACY_CEILING := 0.95
const LEGITIMACY_ELBOW := 0.95

## What a state that has lost its right to rule costs it in the streets: below the
## first of these towns grow restless, and with none left they are half as angry as
## people get. It comes on top of hunger, monsters and faith, and takes up that much
## of the calm those leave; alone it brings no town to rise.
const MISRULE_FROM := 0.6
const UNREST_FROM_MISRULE := 0.5
## What it costs a ruler's right to rule that the other great houses cannot abide
## the house it comes from, when all of them are as cold as houses get.
const ESTRANGEMENT := 0.6
## As cold as they are to a head of state who is not one of them.
const UPSTART := 0.3

## How hard the new order pulls the country's ideals toward its own.
const AXIS_SEIZURE := 0.55
## What a regime's standing is worth the morning after it is installed.
const FRESH_LEGITIMACY := 0.55


static func consider_all(tick: int, due_only := false) -> void:
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		if Phase.is_due(polity, tick, due_only):
			_consider(polity, tick)


static func _consider(polity: Organization, tick: int) -> void:
	if polity.ideology == null:
		return

	var claimant := _claimant(polity)
	var hold: float = claimant.get("hold", 0.0)
	_erode_legitimacy(polity, hold)
	# A state at war is not overturned from within while the war lasts: the
	# war is how its future is being decided.
	if CivilWar.is_at_war(polity.org_id):
		return

	if tick < open_again(polity) or claimant.is_empty():
		return

	# What is left of the regime's own standing is what it defends itself with,
	# and a country that no longer believes what it was founded on defends itself
	# with less.
	var drift := 0.0
	if polity.ideology_baseline != null:
		drift = polity.ideology.ideological_distance(polity.ideology_baseline)
	var margin := hold - polity.legitimacy + drift
	if margin < UPHEAVAL_THRESHOLD:
		return
	if _would_refound(polity, claimant) and margin < REFOUNDING_THRESHOLD:
		return

	polity.last_fired_tick[&"regime_shift"] = tick
	_overturn(polity, claimant, tick)


## The first season in which this state's order could be overturned again.
static func open_again(polity: Organization) -> int:
	var last := int(polity.last_fired_tick.get(&"regime_shift", -999999))
	return last + COOLDOWN_TICKS - Phase.wait_of("regime:%s:%d" % [polity.org_id, last], COOLDOWN_SPREAD)


## Whether this claim would end the state rather than rearrange it.
static func _would_refound(polity: Organization, claimant: Dictionary) -> bool:
	var winner: Organization = claimant["org"]
	var basis: int = claimant.get("basis", -1)
	if basis < 0:
		basis = winner.ideology.legitimacy_basis if winner.ideology != null \
			else PoliticalSystemAxes.LegitimacyBasis.ELECTED
	return basis != polity.ideology.legitimacy_basis


## Legitimacy drains while somebody else is holding the country up, or while its
## great families cannot abide the ruler's, and recovers while neither is so.
## Slowly either way — this is the reason a regime survives one strong decade and
## falls in the next one exactly like it.
static func _erode_legitimacy(polity: Organization, hold: float) -> void:
	var target := clampf(LEGITIMACY_ELBOW - hold - estrangement_of(polity), 0.05, LEGITIMACY_CEILING)
	polity.legitimacy = move_toward(polity.legitimacy, target, LEGITIMACY_DRIFT)


## How far the great houses under a state have turned from the house that rules
## it, in standing lost.
static func estrangement_of(polity: Organization) -> float:
	var house := CivilWar.ruling_house_of(polity)
	if house == null:
		return 0.0
	if not house.is_noble():
		return ESTRANGEMENT * UPSTART
	var cold := 0.0
	var peers := 0
	for other in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if not other.is_noble() or other.org_id == house.org_id \
				or CivilWar.realm_of_house(other) != polity.org_id:
			continue
		peers += 1
		cold += clampf(-HouseRelations.relation(other.org_id, house.org_id), 0.0, 1.0)
	return ESTRANGEMENT * cold / float(peers) if peers > 0 else 0.0


## How restless a state's own standing makes the towns under it, 0..1.
static func misrule_of(polity: Organization) -> float:
	if polity == null or not polity.is_active():
		return 0.0
	return UNREST_FROM_MISRULE * clampf(1.0 - polity.legitimacy / MISRULE_FROM, 0.0, 1.0)


# ---------------------------------------------------------------- challengers

## Whoever is in a position to impose terms, on what grounds, and how firm their
## hold on the country is. Empty when the regime faces nobody who wants anything
## different from what it already is.
static func _claimant(polity: Organization) -> Dictionary:
	var best := {}
	var best_hold := 0.0

	for candidate in [_chamber_claim(polity), _trade_claim(polity), _street_claim(polity),
			_altar_claim(polity)]:
		if candidate.is_empty():
			continue
		if float(candidate["hold"]) > best_hold:
			best_hold = float(candidate["hold"])
			best = candidate
	return best


## The chamber. A bloc holding two seats in five and believing something other
## than the regime does has a claim it can press.
static func _chamber_claim(polity: Organization) -> Dictionary:
	var bloc := SocialTies.largest_bloc(polity)
	if bloc == null or polity.seat_total <= 0:
		return {}
	var share := float(polity.faction_seats.get(bloc.org_id, 0)) / float(polity.seat_total)
	if share < CHAMBER_PLURALITY or not _differs(polity, bloc):
		return {}
	return {"org": bloc, "ground": "議会", "hold": share}


## The purse and the trade. One organization against many is not a fair
## comparison, so a guild is measured as its whole estate against the throne:
## when the trades between them outweigh the crown, the crown is a formality.
static func _trade_claim(polity: Organization) -> Dictionary:
	var guilds := GameState.organizations_of_kind(Organization.OrgKind.GUILD)
	if guilds.is_empty():
		return {}
	var estate := 0.0
	var leader: Organization = null
	for g in guilds:
		estate += g.power_score
		if leader == null or g.power_score > leader.power_score:
			leader = g
	# A trade that works the whole country leans on each state in it by as much of
	# the country as that state has.
	estate *= float(polity.governs_settlement_ids.size()) / maxf(1.0, GameState.world.settlements.size())
	var hold := estate / maxf(1.0, estate + polity.power_score)
	if leader == null:
		return {}
	var basis := PoliticalSystemGenerator.legitimacy_for_archetype(
		leader.archetype_id, polity.ideology.legitimacy_basis)
	if basis == polity.ideology.legitimacy_basis:
		return {}
	return {"org": leader, "ground": "実力", "hold": hold, "basis": basis}


## The street. Enough anger and it does not matter who has the seats or the
## money — what follows answers to a crowd, and elects.
static func _street_claim(polity: Organization) -> Dictionary:
	var unrest := WorldStateQuery.get_value(&"org.governed.avg_unrest", polity)
	if unrest < STREET_FLOOR:
		return {}
	if polity.ideology.legitimacy_basis == PoliticalSystemAxes.LegitimacyBasis.ELECTED:
		return {}
	var voice := SocialTies.largest_bloc(polity)
	if voice == null:
		return {}
	return {
		"org": voice,
		"ground": "民衆",
		"hold": unrest,
		"basis": PoliticalSystemAxes.LegitimacyBasis.ELECTED,
		"structure": PoliticalSystemAxes.DecisionStructure.ASSEMBLY,
	}


## The altar. A faith most of the country holds, with a priesthood to speak for
## it, is a claim on the country — and a country whose regions are split between
## faiths is exactly the country that cannot refuse one.
static func _altar_claim(polity: Organization) -> Dictionary:
	var faith := Religion.dominant_faith()
	if faith == null or faith.leader_person_id == &"":
		return {}
	if polity.ideology.legitimacy_basis == PoliticalSystemAxes.LegitimacyBasis.THEOCRATIC:
		return {}
	var reach := Religion.reach_of(faith)
	if reach < ALTAR_REACH:
		return {}
	var hold := reach * clampf(faith.power_score / maxf(1.0, polity.power_score), 0.0, 1.0)
	return {
		"org": faith,
		"ground": "信仰",
		"hold": hold,
		"basis": PoliticalSystemAxes.LegitimacyBasis.THEOCRATIC,
		"structure": PoliticalSystemAxes.DecisionStructure.OLIGARCHIC_COUNCIL,
	}


static func _differs(polity: Organization, other: Organization) -> bool:
	if other.ideology == null:
		return false
	return other.ideology.legitimacy_basis != polity.ideology.legitimacy_basis \
		or other.ideology.decision_structure != polity.ideology.decision_structure


# ------------------------------------------------------------------ the fall

## An upheaval imposed from outside this system's own reckoning — a rupture that
## has already happened, being run through the ordinary machinery so that what
## follows it is the same shape as any other fall. See Incidents.
static func force_overturn(polity: Organization, claimant: Dictionary, tick: int) -> void:
	if polity == null or polity.ideology == null or not polity.is_active():
		return
	polity.last_fired_tick[&"regime_shift"] = tick
	_overturn(polity, claimant, tick)


static func _overturn(polity: Organization, claimant: Dictionary, tick: int) -> void:
	var winner: Organization = claimant["org"]
	var basis: int = claimant.get("basis", -1)
	if basis < 0:
		basis = winner.ideology.legitimacy_basis if winner.ideology != null \
			else PoliticalSystemAxes.LegitimacyBasis.ELECTED
	var structure: int = claimant.get("structure", _structure_for(winner, claimant.get("ground", "")))

	var axis_shift := {}
	if winner.ideology != null:
		for a in PoliticalSystemAxes.AXIS_NAMES:
			axis_shift[String(a)] = winner.ideology.get_axis(a)
	# A faction that marches under a doctrine builds the state that doctrine
	# describes, as far as it can: the new order leans halfway to its picture,
	# and rests on what the doctrine says makes rule right when nothing forces
	# another answer.
	var banner := Doctrines.get_doctrine(winner.doctrine_id)
	if banner != null and banner.is_alive():
		for a in PoliticalSystemAxes.AXIS_NAMES:
			axis_shift[String(a)] = lerpf(float(axis_shift.get(String(a), 0.0)),
				float(banner.claims.get(String(a), 0.0)), 0.5)
		if int(claimant.get("basis", -1)) < 0:
			basis = banner.basis

	# Where enough of the country still stands by the old order — or the change
	# was taken by force — the country does not fall, it divides, and the two
	# halves go to war. See CivilWar.
	if CivilWar.try_split(polity, claimant, basis, structure, axis_shift, tick):
		return

	# A fall that a rupture brought about goes by the rupture's name.
	var name := String(claimant.get(EventNames.KEY, ""))
	if name == "":
		name = EventNames.regime_change(polity, winner, String(claimant.get("ground", "")))

	# Blood keeps the throne only where the new order still runs on blood.
	var deposed := basis != PoliticalSystemAxes.LegitimacyBasis.HEREDITARY
	var ruler := GameState.get_person(polity.leader_person_id)

	# What a country rests on changing is not the same event as how it decides
	# changing. A chamber that reorganizes itself is the same state under new
	# arrangements; a country that stops belonging to a bloodline and starts
	# belonging to its members is a different state, and the old one has fallen.
	# So the second kind founds a successor and lets the old regime die, which is
	# what makes the lineage of a country readable as a lineage at all.
	if basis != polity.ideology.legitimacy_basis:
		_refound(polity, winner, basis, structure, axis_shift,
			String(claimant.get("ground", "")), ruler, tick, name)
		var patron_of_winner := GameState.get_organization(winner.patron_house_id)
		if patron_of_winner != null and patron_of_winner.is_active():
			Retainers.reward_and_punish(patron_of_winner, tick)
		return

	HistoryLog.emit_event(
		HistoryEvent.EventType.POWER_TRANSFER,
		tick,
		ChronicleText.overturn(polity, winner, claimant.get("ground", ""), ruler, deposed),
		{
			"regime_change": true,
			"legitimacy_basis": PoliticalSystemAxes.LEGITIMACY_NAMES[basis],
			"decision_structure": PoliticalSystemAxes.STRUCTURE_NAMES[structure],
			"axis_shift": axis_shift,
			"depose_ruler": deposed,
			"claimant_org_id": String(winner.org_id),
			"claimant_leader_id": String(winner.leader_person_id),
			"ground": claimant.get("ground", ""),
			"legitimacy_cost": 0.0,
			EventNames.KEY: name,
		},
		polity.org_id,
		polity.leader_person_id,
		polity.origin_event_id)

	# What became of the ruler the new order turned out. Recorded rather than
	# left to the reader: a chronicle that deposes somebody and never mentions
	# them again is a record of an argument, not of a life.
	if deposed:
		Aftermath.settle_deposed(ruler, polity, tick)

	# A body owned by a family means a family has taken the state, and a family
	# that has taken the state settles its accounts: a rival stripped of its land
	# and lowered, its own most loyal servants raised in that rival's place.
	var patron := GameState.get_organization(winner.patron_house_id)
	if patron != null and patron.is_active():
		Retainers.reward_and_punish(patron, tick)


## The old state falls and a successor is founded out of it, carrying the whole
## country with it. The successor records the fallen regime as its parent, so a
## reader can walk a republic back through the junta it replaced to the kingdom
## the whole thing started as.
static func _refound(polity: Organization, winner: Organization, basis: int,
		structure: int, axis_shift: Dictionary, ground: String,
		ruler: NotableIndividual, tick: int, event_name: String) -> void:
	var heir := Organization.new()
	heir.org_id = GameState.mint_org_id()
	heir.kind = Organization.OrgKind.POLITICAL_SYSTEM
	heir.archetype_id = polity.archetype_id
	heir.parent_org_id = polity.org_id
	heir.founding_tick = tick
	heir.member_count = polity.member_count
	heir.resources = polity.resources.duplicate()
	heir.governs_settlement_ids = polity.governs_settlement_ids.duplicate()
	heir.legitimacy = FRESH_LEGITIMACY
	# The successor inherits the settlement of the upheaval that made it, not a
	# clean slate. Without this a refounding resets the clock that was meant to
	# stop regimes falling twice in a lifetime, and the country chain-collapses:
	# a hard century produced a hundred and sixty states rather than a handful.
	heir.last_fired_tick[&"regime_shift"] = tick

	heir.ideology = polity.ideology.clone()
	heir.ideology.legitimacy_basis = basis
	heir.ideology.decision_structure = structure
	for key in axis_shift:
		var axis := StringName(key)
		heir.ideology.set_axis(axis, lerpf(heir.ideology.get_axis(axis),
			float(axis_shift[key]), AXIS_SEIZURE))
	heir.ideology_baseline = heir.ideology.clone()

	var profile := ContentRegistry.get_power_profile(heir.archetype_id)
	heir.leadership_title = profile.default_leadership_title if profile != null \
		else polity.leadership_title
	var named := PoliticalSystemGenerator.name_and_describe(heir, true, polity)
	heir.display_name = named["display_name"]
	heir.description = named["description"]

	# What was a family's by right stays so where the new state keeps the seat: the
	# treasury goes on being kept by those who keep it, whoever sits above them.
	# Only a crowd sweeps all that away.
	if ground != "民衆":
		for key: String in polity.hereditary_offices:
			if Offices.seats_for(heir).has(key):
				heir.hereditary_offices[key] = polity.hereditary_offices[key]

	# The seat is deliberately left empty: it is filled next tick under whatever
	# rules the country now runs on, which is the whole point of the exercise.
	HistoryLog.emit_event(
		HistoryEvent.EventType.SCHISM,
		tick,
		ChronicleText.refounding(polity, heir, winner, ground, ruler, tick),
		{
			"organization": heir.to_dict(),
			"schism_kind": "refounding",
			"reason": ground,
			"seceded_settlements": Organization._names_to_strings(
				polity.governs_settlement_ids),
			"claimant_org_id": String(winner.org_id),
			# Who led the side that brought the old state down, for the
			# histories to weigh once they know whether what replaced it lasted.
			"claimant_leader_id": String(winner.leader_person_id),
			"founder_married_in": false,
			EventNames.KEY: event_name,
		},
		heir.org_id,
		&"",
		polity.origin_event_id)

	HistoryLog.emit_event(
		HistoryEvent.EventType.DISSOLVED,
		tick,
		"%sの世はここに終わった。" % polity.formal_name(),
		{"succeeded_by": String(heir.org_id), "depose_ruler": true},
		polity.org_id,
		polity.leader_person_id,
		polity.origin_event_id)

	Aftermath.settle_deposed(ruler, polity, tick)


## How the winner will decide things. A guild that buys a country runs it the way
## it runs a guild hall; a faction brings its own habits.
static func _structure_for(winner: Organization, ground: String) -> int:
	if ground == "実力":
		return PoliticalSystemAxes.DecisionStructure.OLIGARCHIC_COUNCIL
	if winner.ideology != null:
		return winner.ideology.decision_structure
	return PoliticalSystemAxes.DecisionStructure.ASSEMBLY


## Whether the regime is currently being outweighed, and by whom — for the
## dashboard, so the player can watch the pressure build rather than only read
## about the collapse afterwards.
static func standing_challenge(polity: Organization) -> Dictionary:
	return _claimant(polity)
