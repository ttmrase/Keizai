extends Spec

## The houses are the only source of people, and a surname is a house's name.

func run() -> void:
	_check_one_house_per_region()
	_check_nobody_is_created_from_nothing()
	_check_surnames_follow_houses()
	_check_house_heads_are_family()
	_check_marriage_joins_houses()
	_check_a_split_takes_its_own()
	_check_a_last_heir_stays()
	_check_an_heir_struck_out_is_passed_over()
	_check_an_empty_house_casts_nobody_out()
	finish()


## One noble family per region — and the families that serve them seated in the
## same place, which is what makes them retainers rather than neighbours.
func _check_one_house_per_region() -> void:
	SimTestHarness.fresh_world(4001)
	var nobles: Array[Organization] = []
	var retainers: Array[Organization] = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.standing == Organization.Standing.NOBLE:
			nobles.append(house)
		else:
			retainers.append(house)
	check_eq(nobles.size(), WorldGenerator.SETTLEMENT_COUNT,
		"the world should begin with one noble house per region")

	var seats := {}
	for house in nobles:
		check(house.dynasty_seat_settlement_id != &"", "%s should hold a seat" % house.display_name)
		check(not seats.has(house.dynasty_seat_settlement_id),
			"two noble houses were seated in the same region")
		seats[house.dynasty_seat_settlement_id] = true

	for house in retainers:
		var liege := GameState.get_organization(house.liege_house_id)
		check(liege != null, "%s should serve a house" % house.display_name)
		if liege != null:
			check_eq(house.dynasty_seat_settlement_id, liege.dynasty_seat_settlement_id,
				"a retainer family sits where the family it serves sits")

	for id in GameState.world.settlements:
		check(GameState.world.settlements[id].ruling_house_id != &"",
			"every region should have a house holding it at the start")


## The sharpest form of the rule: after world generation, nobody may enter the
## world except by being born to somebody already in it.
func _check_nobody_is_created_from_nothing() -> void:
	SimTestHarness.fresh_world(4002)
	var founders_at_start := _founder_count()
	check_gt(float(founders_at_start), 0.0, "the founding generation should exist")

	SimTestHarness.advance(3000)
	check_eq(_founder_count(), founders_at_start,
		"no new founding-generation person may appear after the world begins")

	# And everyone who does exist has a parent, unless they were there at the start.
	for id in GameState.people:
		var p: NotableIndividual = GameState.people[id]
		if p.is_founder_generation:
			continue
		check(p.father_id != &"" or p.mother_id != &"",
			"%s appeared with no parents and is not of the founding generation" % p.full_name)


func _founder_count() -> int:
	var n := 0
	for id in GameState.people:
		if GameState.people[id].is_founder_generation:
			n += 1
	return n


func _check_surnames_follow_houses() -> void:
	SimTestHarness.fresh_world(4003)
	SimTestHarness.advance(2000)
	for id in GameState.people:
		var p: NotableIndividual = GameState.people[id]
		var house := GameState.get_organization(p.house_org_id)
		if house == null:
			continue
		check_eq(p.family_name, HouseNaming.surname_of_name(house.display_name),
			"%s carries a surname that is not their house's" % p.full_name)


func _check_house_heads_are_family() -> void:
	SimTestHarness.eventful_world(4004, 3000)
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		var head := GameState.get_current_leader(house.org_id)
		if head == null:
			continue
		check_eq(head.house_org_id, house.org_id,
			"%s is headed by %s, who belongs to another house"
				% [house.display_name, head.full_name])


## A bride joins her husband's house and takes its name — unless she heads a
## house of her own, in which case he joins hers.
func _check_marriage_joins_houses() -> void:
	SimTestHarness.fresh_world(4005)
	SimTestHarness.advance(1500)
	var couples := 0
	for id in GameState.people:
		var p: NotableIndividual = GameState.people[id]
		var spouse := Demography.living_spouse(p)
		if spouse == null or not p.is_alive():
			continue
		couples += 1
		if p.house_org_id == spouse.house_org_id:
			continue
		# A foundling has no house for a bride to join, and each stays as they were.
		if p.house_org_id == &"" or spouse.house_org_id == &"":
			continue
		# The exception, and the reason houses with no sons survive: somebody who
		# already heads a house does not leave it to marry. When both of them do,
		# neither gives theirs up and the two families are joined without either
		# being absorbed.
		var p_head := _heads_own_house(p)
		var spouse_head := _heads_own_house(spouse)
		check(p_head and spouse_head,
			"%s and %s are married into different houses without either heading one"
				% [p.full_name, spouse.full_name])
	check_gt(float(couples), 0.0, "some marriages should have happened by now")


func _heads_own_house(person: NotableIndividual) -> bool:
	var house := GameState.get_organization(person.house_org_id)
	return house != null and house.is_active() and house.leader_person_id == person.person_id


## A house with its founding couple and at least `children` children, its people
## of an age to do anything.
func _family(children: int, passing: Array[Organization] = []) -> Dictionary:
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		var head := GameState.get_current_leader(house.org_id)
		if head == null or passing.has(house) or head.children_ids.size() < children:
			continue
		var mother := Demography.living_spouse(head)
		var out: Array[NotableIndividual] = []
		for child in GameState.children_of(head.person_id):
			child.birth_tick = mini(child.birth_tick, -20 * SimConfig.TICKS_PER_YEAR)
			out.append(child)
		return {"house": house, "head": head, "mother": mother, "children": out}
	return {}


func _wed(a: NotableIndividual, b: NotableIndividual) -> HistoryEvent:
	return HistoryLog.emit_event(HistoryEvent.EventType.MARRIAGE, SimClock.current_tick, "縁組。", {}, &"", &"", &"",
		[a.person_id, b.person_id] as Array[StringName])


func _match_for(p: NotableIndividual) -> NotableIndividual:
	for other in GameState.living_people():
		if other.sex != p.sex and other.house_org_id != p.house_org_id and other.is_adult(0) \
				and other.spouse_ids.is_empty() and other.current_tenure() == null:
			return other
	return null


## A father set aside for his son founds a house. The son who heads the old one
## stays in it, a daughter married elsewhere stays where she is, and a child who
## has died stays in the house they died in. The rest of the line goes with him.
func _check_a_split_takes_its_own() -> void:
	SimTestHarness.fresh_world(4006)
	var tick := SimClock.current_tick
	var family := _family(3)
	var house: Organization = family["house"]
	var father: NotableIndividual = family["head"]
	var children: Array[NotableIndividual] = family["children"]
	var son := children[0]
	var daughter := children[1]
	var dead := children[2]
	HistoryLog.emit_event(HistoryEvent.EventType.SUCCESSION, tick, "%sが継いだ。" % son.full_name,
		{"previous_leader_id": String(father.person_id)}, house.org_id, son.person_id)
	_wed(son, _match_for(son))
	_wed(daughter, _match_for(daughter))
	var her_house := daughter.house_org_id
	check(her_house != house.org_id, "the daughter has gone to another house")
	for i in 2:
		Demography._record_birth(Demography.living_spouse(son), son, tick)
	Demography._record_birth(family["mother"], father, tick)
	var infant := GameState.children_of(father.person_id)[-1]
	Demography._record_death(dead, tick, 20)

	var rule := HousePartition._branch_rule(house, &"unfit_heir", "", Vector2(0.3, 0.5), {})
	var branch := SchismResolver.create_branch(house, rule, tick, father)
	check(branch != null, "he can found one")
	check_eq(house.leader_person_id, son.person_id, "the old house keeps its head")
	check(son.house_org_id == house.org_id and son.tenure_in(house.org_id) != null, "who is still of it")
	check_eq(Demography.living_spouse(son).house_org_id, house.org_id, "with his wife")
	for child in GameState.children_of(son.person_id):
		check_eq(child.house_org_id, house.org_id, "and their children")
	check_eq(daughter.house_org_id, her_house, "a daughter married elsewhere is not called back")
	check_eq(dead.house_org_id, house.org_id, "nor the dead")
	for one: NotableIndividual in [father, family["mother"], infant]:
		check_eq(one.house_org_id, branch.org_id, "%s goes with the new house" % one.full_name)

	# A head who does leave by a recorded event leaves the seat by the same one.
	var e := HistoryLog.emit_event(HistoryEvent.EventType.SCHISM, tick + 1, "分かれた。", {
		"organization": {"org_id": "org_9999", "kind": "HOUSE", "display_name": "ヨソ家",
			"parent_org_id": String(house.org_id), "founding_tick": tick + 1,
			"leader_person_id": String(son.person_id)},
		"moved_person_ids": [String(son.person_id)]}, &"org_9999", son.person_id)
	check_eq(house.leader_person_id, &"", "a head who goes leaves the seat empty")
	check(son.tenure_in(house.org_id) == null, "and closed in their own record")
	check(son.role_history.any(func(t: RoleTenure) -> bool:
		return t.org_id == house.org_id and t.end_tick == tick + 1 and t.end_event_id == e.event_id),
		"by the event that took them")


## The last of a house, come of age with its seat empty, does not marry out of it
## in the season before they would have been seated.
func _check_a_last_heir_stays() -> void:
	SimTestHarness.fresh_world(4007)
	var heirs: Array[NotableIndividual] = []
	var used: Array[Organization] = []
	for sex: String in ["f", "f", "m"]:
		var heir: NotableIndividual = null
		while heir == null:
			var family := _family(2, used)
			if family.is_empty():
				break
			used.append(family["house"])
			for child: NotableIndividual in family["children"]:
				if child.sex == sex and child.spouse_ids.is_empty() and child.current_tenure() == null and heir == null:
					heir = child
			if heir == null:
				continue
			for p in GameState.house_members((family["house"] as Organization).org_id):
				if p != heir:
					Demography._record_death(p, 0, 50)
		heirs.append(heir)
	check(not heirs.has(null), "three families are down to one")
	if heirs.has(null):
		return
	var home := heirs[0].house_org_id
	var groom := _match_for(heirs[0])
	check(not HousePartition.try_elopement(heirs[0], groom, 0) and not HousePartition.try_elopement(groom, heirs[0], 0),
		"a family does not cast out the last of it")
	_wed(heirs[0], groom)
	check(heirs[0].house_org_id == home and groom.house_org_id == home, "he marries into her house")
	# Two of them marrying each other keep a house each.
	_wed(heirs[1], heirs[2])
	check(heirs[1].house_org_id != heirs[2].house_org_id, "two last heirs keep both their houses")
	SimClock.current_tick = 1
	RulesEngine._fill_empty_seats(1)
	for heir in heirs:
		check_eq(GameState.get_organization(heir.house_org_id).leader_person_id, heir.person_id,
			"and each is seated at the end of the season")


## An only son who stood down from the seat is no reason to leave it empty while
## a cousin could have it.
func _check_an_heir_struck_out_is_passed_over() -> void:
	SimTestHarness.fresh_world(4008)
	var family := _family(2)
	var house: Organization = family["house"]
	var son: NotableIndividual = family["children"][0]
	var other: NotableIndividual = family["children"][1]
	(family["head"] as NotableIndividual).children_ids.erase(other.person_id)
	son.retired_from.append(house.org_id)
	Demography._record_death(family["mother"], 0, 50)
	Demography._record_death(family["head"], 0, 50)
	SuccessionResolver.resolve(house, 0)
	check_eq(house.leader_person_id, other.person_id, "the seat goes to whoever is left who may have it")


## A family disowns a child for a match beneath them while it has others of its
## blood, and not when the child is the last of it, seat or no seat.
func _check_an_empty_house_casts_nobody_out() -> void:
	for alone: bool in [false, true]:
		SimTestHarness.fresh_world(4009)
		var family := _family(2)
		var house: Organization = family["house"]
		var child: NotableIndividual = family["children"][0]
		var servant: NotableIndividual = null
		for p in GameState.living_people():
			if servant == null and p.sex != child.sex and p.is_adult(0) and p.current_tenure() == null \
					and Retainers.is_match_beneath_rank(child, p):
				servant = p
		child.retired_from.append(house.org_id)
		house.house_relations.clear()   # on terms with everyone, so it need not have made the match
		if alone:
			for p in GameState.house_members(house.org_id):
				if p != child:
					Demography._record_death(p, 0, 50)
		check(servant != null and not GameState._heads_house(child), "somebody who may not have the seat")
		check_eq(HousePartition.try_elopement(child, servant, 0), not alone,
			"the last of a family is not cast out" if alone else "one of many is")
