extends Node

## The queryable projection of everything that has happened.
##
## Entity lifecycle and leadership are only ever mutated by `apply()`, which
## HistoryLog calls for each recorded event — so "who leads what, descended from
## whom" is always a fold over the event log and can never drift from it.
##
## Continuously varying numbers are deliberately outside that rule: resource
## stocks, populations, unrest, power scores and ideology drift are recomputed by
## their owning system every tick or epoch and captured by the snapshot. Logging
## a float that changes every tick would bloat the history for no narrative gain.

var world: WorldState
var organizations: Dictionary[StringName, Organization] = {}
var people: Dictionary[StringName, NotableIndividual] = {}
## 偉人 — everyone the histories have come to keep, in the order they were
## recognised: {person_id, field, title, text, tick, basis}. Written only by
## apply(), from GREATNESS events.
var greats: Array[Dictionary] = []
## 思想 — every doctrine the world has produced, living or faded. Written only
## by apply(), from DOCTRINE events. See Doctrines.
var doctrines: Dictionary[StringName, Doctrine] = {}

# Deterministic id counters. Persisted, so ids stay stable across save/load.
var _next_event_seq: int = 0
var _next_org_seq: int = 0
var _next_person_seq: int = 0
var _next_disaster_seq: int = 0
var _next_doctrine_seq: int = 0


func _ready() -> void:
	world = WorldState.new()


# ---------------------------------------------------------------- id minting

func mint_event_id() -> StringName:
	_next_event_seq += 1
	return StringName("evt_%06d" % _next_event_seq)


func mint_org_id() -> StringName:
	_next_org_seq += 1
	return StringName("org_%04d" % _next_org_seq)


func mint_person_id() -> StringName:
	_next_person_seq += 1
	return StringName("per_%06d" % _next_person_seq)


func mint_disaster_id() -> StringName:
	_next_disaster_seq += 1
	return StringName("dis_%05d" % _next_disaster_seq)


func mint_doctrine_id() -> StringName:
	_next_doctrine_seq += 1
	return StringName("doc_%04d" % _next_doctrine_seq)


# ------------------------------------------------------------------ queries

func get_organization(id: StringName) -> Organization:
	return organizations.get(id)


func get_person(id: StringName) -> NotableIndividual:
	return people.get(id)


func get_current_leader(org_id: StringName) -> NotableIndividual:
	var org: Organization = organizations.get(org_id)
	if org == null or org.leader_person_id == &"":
		return null
	return people.get(org.leader_person_id)


## Everyone who has ever held this body's seat, earliest first, with the years
## they held it. Nothing is stored for this — the tenures are already on the
## people, and a roll of past leaders is just a different way of reading them.
func leader_roll(org_id: StringName) -> Array:
	var out: Array = []
	for entry: Array in tenures_of(org_id):
		out.append({"person": entry[0], "tenure": entry[1]})
	out.sort_custom(func(a, b):
		var sa: int = a["tenure"].start_tick
		var sb: int = b["tenure"].start_tick
		return sa < sb if sa != sb else String(a["person"].person_id) < String(b["person"].person_id))
	return out


func organizations_of_kind(kind: Organization.OrgKind, only_active := true) -> Array[Organization]:
	if only_active:
		# Asked for many thousands of times a season (every reading of a family's
		# precedence asks which families wear crowns). The active list of each
		# kind only changes when an organization is founded or dissolved, so it
		# is kept, and handed out as a copy so nobody can reorder it for others.
		_settle_kind_index()
		return (_kind_index[kind] as Array[Organization]).duplicate()
	_settle_kind_index()
	return (_every_of_kind[kind] as Array[Organization]).duplicate()


var _kind_index: Dictionary = {}
## The same with those that have ended: history judges founders every season, and
## most of what an old world ever founded is gone.
var _every_of_kind: Dictionary = {}
## Every active organization, in the order of `organizations`.
var _active_index: Array[Organization] = []
var _body_index: Array[Organization] = []
var _house_turns: Array = []
var _kind_index_size := -1
var _kind_index_dissolutions := -1
var _kind_index_world: WorldState = null


func _settle_kind_index() -> void:
	if _kind_index_size == organizations.size() and _kind_index_dissolutions == Organization.endings \
			and _kind_index_world == world:
		return
	_kind_index_size = organizations.size()
	_kind_index_dissolutions = Organization.endings
	_kind_index_world = world
	_kind_index = {}
	_every_of_kind = {}
	for kind: Organization.OrgKind in Organization.OrgKind.values():
		_kind_index[kind] = [] as Array[Organization]
		_every_of_kind[kind] = [] as Array[Organization]
	_active_index = []
	_body_index = []
	_house_turns = []
	for i in SimConfig.POWER_RECALC_EPOCH_TICKS:
		_house_turns.append([] as Array[Organization])
	for id in organizations:
		var o: Organization = organizations[id]
		(_every_of_kind[o.kind] as Array[Organization]).append(o)
		if not o.is_active():
			continue
		_active_index.append(o)
		(_kind_index[o.kind] as Array[Organization]).append(o)
		if o.kind == Organization.OrgKind.HOUSE:
			(_house_turns[hash(o.org_id) % _house_turns.size()] as Array[Organization]).append(o)
		else:
			_body_index.append(o)


## The houses whose season it is (see Phase), in the order of `organizations`.
## They are most of who there is, and every system asks every season.
func houses_due(tick: int) -> Array[Organization]:
	_settle_kind_index()
	return (_house_turns[Phase.turn_at(tick, _house_turns.size())] as Array[Organization]).duplicate()


func active_organizations() -> Array[Organization]:
	_settle_kind_index()
	return _active_index.duplicate()


## Everybody active that is not a family: states, guilds, factions and faiths.
func active_bodies() -> Array[Organization]:
	_settle_kind_index()
	return _body_index.duplicate()


func root_of_kind(kind: Organization.OrgKind) -> Organization:
	for id in organizations:
		var o: Organization = organizations[id]
		if o.kind == kind and o.is_root():
			return o
	return null


## Named to avoid colliding with Node.get_children().
func child_organizations(org_id: StringName) -> Array[Organization]:
	var out: Array[Organization] = []
	var parent: Organization = organizations.get(org_id)
	if parent == null:
		return out
	for child_id in parent.child_org_ids:
		var c: Organization = organizations.get(child_id)
		if c != null:
			out.append(c)
	return out


# ------------------------------------------------------- indexes over people
#
# `people` keeps everybody who ever lived and only grows, so nothing that runs
# every season may walk it: a world a thousand years old has twenty dead for
# every person living. What the systems ask for again and again — the living,
# a house's people, who held a seat — is kept beside it instead. Every list is in
# the order of `people`: demography draws its dice in that order, and a family's
# standing is a sum of floats taken in that order, so another order would be
# another history.
#
# The lists are built by one walk the first time somebody asks and then kept up
# by apply(): a birth, a death, a seat taken, an office given. A new or a loaded
# world drops them. Code that writes these fields without the record (only tests
# do) calls forget_indexes().

var _people_world: WorldState = null
var _people_indexed := -1
## person_id -> their place in the order of `people`.
var _ordinals: Dictionary[StringName, int] = {}
var _living: Array[NotableIndividual] = []
var _living_stale := false
## Everyone who ever led a body, and everyone who ever held a great office.
var _with_roles: Array[NotableIndividual] = []
var _with_office: Array[NotableIndividual] = []
## The same by the house they are of; whoever has left one is still in its list.
var _role_holders: Dictionary[StringName, Array] = {}
## org_id -> [[person, tenure], ...]
var _tenures: Dictionary[StringName, Array] = {}
## house_id -> its people among the living, kept up as they are born and move.
var _members_index: Dictionary[StringName, Array] = {}
var _members_stale := true


func forget_indexes() -> void:
	_thinned_unknown = true
	_appointments += 1
	_people_world = null
	_people_indexed = -1
	_members_stale = true
	_all_members_key = []
	_kind_index_size = -1
	# Emptied as well as marked: another world may have taken this one's place, and
	# nobody asks for some of these lists for a century.
	_ordinals = {}
	_living = []
	_with_roles = []
	_with_office = []
	_role_holders = {}
	_last_dead = {}
	_tenures = {}
	_members_index = {}
	_all_members_index = {}


func _people_settled() -> bool:
	return _people_indexed == people.size() and _people_world == world


func _settle_people() -> void:
	if _people_settled():
		return
	_people_world = world
	_people_indexed = people.size()
	_ordinals = {}
	_living = []
	_living_stale = false
	_with_roles = []
	_role_holders = {}
	_last_dead = {}
	_with_office = []
	_tenures = {}
	_members_stale = true
	for id in people:
		_index_person(people[id])


## Adds somebody at the end of the order: their place there is their birth.
func _index_person(p: NotableIndividual) -> void:
	_ordinals[p.person_id] = _ordinals.size()
	if p.is_alive():
		_living.append(p)
		if not _members_stale and p.house_org_id != &"":
			_add_member(p)
	else:
		var before: NotableIndividual = _last_dead.get(p.house_org_id)
		if before == null or p.death_tick > before.death_tick:
			_last_dead[p.house_org_id] = p
	if not p.role_history.is_empty():
		_with_roles.append(p)
		(_role_holders.get_or_add(p.house_org_id, []) as Array).append(p)
		for t in p.role_history:
			if not _tenures.has(t.org_id):
				_tenures[t.org_id] = []
			_tenures[t.org_id].append([p, t])
	if not p.office_history.is_empty():
		_with_office.append(p)


func _add_member(p: NotableIndividual) -> void:
	if not _members_index.has(p.house_org_id):
		_members_index[p.house_org_id] = []
	_members_index[p.house_org_id].append(p)


## A seat just taken by somebody already in the order.
func _index_tenure(p: NotableIndividual, t: RoleTenure) -> void:
	if not _people_settled():
		return
	if p.role_history.size() == 1:
		_insert_in_order(_with_roles, p)
		_note_role_holder(p)
	if not _tenures.has(t.org_id):
		_tenures[t.org_id] = []
	var held: Array = _tenures[t.org_id]
	var place: int = _ordinals[p.person_id]
	var at := held.size()
	while at > 0 and _ordinals[(held[at - 1][0] as NotableIndividual).person_id] > place:
		at -= 1
	held.insert(at, [p, t])


## New office-holders are nearly always among the latest born, so the walk back
## from the end is a short one.
func _insert_in_order(list: Array, p: NotableIndividual) -> void:
	var place: int = _ordinals[p.person_id]
	var at := list.size()
	while at > 0 and _ordinals[(list[at - 1] as NotableIndividual).person_id] > place:
		at -= 1
	list.insert(at, p)


func _settle_living() -> void:
	_settle_people()
	if not _living_stale:
		return
	_living_stale = false
	var still: Array[NotableIndividual] = []
	for p in _living:
		if p.is_alive():
			still.append(p)
	_living = still


## Everyone alive, in the order of `people`. A copy, so a caller may record
## deaths and births while going through it.
func living_people() -> Array[NotableIndividual]:
	_settle_living()
	return _living.duplicate()


func living_count() -> int:
	_settle_living()
	return _living.size()


## Everyone who ever led a body, living or dead, in the order of `people`.
## A copy. Far fewer than everybody, but it does grow with the age of the world.
func people_with_roles() -> Array[NotableIndividual]:
	_settle_people()
	return _with_roles.duplicate()


## The last of a house to have died, or null.
func last_dead_of(house_id: StringName) -> NotableIndividual:
	_settle_people()
	return _last_dead.get(house_id)


var _last_dead: Dictionary[StringName, NotableIndividual] = {}


## Those of them who are of one house, or were when they died.
func role_holders_of(house_id: StringName) -> Array[NotableIndividual]:
	_settle_people()
	var out: Array[NotableIndividual] = []
	for p: NotableIndividual in _role_holders.get(house_id, []):
		if p.house_org_id == house_id:
			out.append(p)
	return out


func _note_role_holder(p: NotableIndividual) -> void:
	var list: Array = _role_holders.get_or_add(p.house_org_id, [])
	if _ordinals.has(p.person_id) and not list.has(p):
		_insert_in_order(list, p)


## Everyone who ever held a great office, living or dead, in the order of
## `people`. A copy, and it too grows with the age of the world.
func people_with_office() -> Array[NotableIndividual]:
	_settle_people()
	return _with_office.duplicate()


## Moves whenever anybody is given a great office, or the lists are made anew.
func appointments_made() -> int:
	return _appointments


var _appointments := 0


## Every time this seat was held: [person, RoleTenure], by the order of `people`
## and then the order of that person's own record. The list is a copy.
func tenures_of(org_id: StringName) -> Array:
	_settle_people()
	return _tenures.get(org_id, []).duplicate()


func house_members(house_id: StringName, only_living := true) -> Array[NotableIndividual]:
	# Every succession, every marriage match and every retainer asks this. A
	# person who has died or left the house since the index was made is filtered
	# out here.
	var out: Array[NotableIndividual] = []
	if not only_living:
		for p: NotableIndividual in _all_members(house_id):
			if p.house_org_id == house_id:
				out.append(p)
		return out
	_settle_people()
	if _members_stale:
		_settle_living()
		_members_stale = false
		_members_index = {}
		for p in _living:
			if p.house_org_id != &"":
				_add_member(p)
	var listed: Array = _members_index.get(house_id, [])
	for p: NotableIndividual in listed:
		if p.house_org_id == house_id and p.is_alive():
			out.append(p)
	# The dead and the departed are left in the list until there are many of them.
	if listed.size() > 2 * out.size() + 8:
		_members_index[house_id] = out.duplicate()
	return out


## The houses somebody has died in or left since this was last asked, by id: the
## only ones that can have been emptied. All of them after a load, when nobody
## knows any more what the last season left undone. Asking empties the list: only
## PowerCalculator.end_the_empty does.
func take_thinned() -> Array[StringName]:
	var out: Array[StringName] = []
	if _thinned_unknown:
		for house in organizations_of_kind(Organization.OrgKind.HOUSE):
			out.append(house.org_id)
	else:
		out.assign(_thinned.keys())
		out.sort_custom(func(x: StringName, y: StringName) -> bool: return String(x) < String(y))
	_thinned = {}
	_thinned_unknown = false
	_left = _leaving
	_leaving = {}
	return out


## Somebody has died in this house, or `who` has left it.
func note_left(house_id: StringName, who: NotableIndividual = null) -> void:
	if house_id == &"":
		return
	_thinned[house_id] = true
	if who != null:
		(_leaving.get_or_add(house_id, []) as Array).append(who.person_id)


## Who left a house, in order, in the season that end_the_empty is looking back on.
func left_house(house_id: StringName) -> Array:
	return _left.get(house_id, [])


var _thinned: Dictionary[StringName, bool] = {}
## house_id -> the ids of who has left it since take_thinned was last asked, and
## what that was when it was. A quarrel over a seat can send somebody away after
## the season's houses have been ended, so the first is saved with the world.
var _leaving: Dictionary[StringName, Array] = {}
var _left: Dictionary[StringName, Array] = {}
var _thinned_unknown := true


## Whether anybody of a house is still alive.
func has_living_members(house_id: StringName) -> bool:
	if _members_stale or not _people_settled():
		return not house_members(house_id).is_empty()
	for p: NotableIndividual in _members_index.get(house_id, []):
		if p.house_org_id == house_id and p.is_alive():
			return true
	return false


## The dead as well as the living, for the screens that read a family's whole
## record. No season asks for this, so it is only made when a screen does.
func _all_members(house_id: StringName) -> Array:
	var key := [people.size(), _house_moves, world]
	if key != _all_members_key:
		_all_members_key = key
		_all_members_index = {}
		for id in people:
			var p: NotableIndividual = people[id]
			if p.house_org_id == &"":
				continue
			if not _all_members_index.has(p.house_org_id):
				_all_members_index[p.house_org_id] = []
			_all_members_index[p.house_org_id].append(p)
	return _all_members_index.get(house_id, [])


var _all_members_index: Dictionary = {}
var _all_members_key: Array = []
## Bumped whenever somebody moves into a house (see HouseNaming).
var _house_moves := 0


func note_house_move(person: NotableIndividual) -> void:
	_house_moves += 1
	if _people_settled() and not person.role_history.is_empty():
		_note_role_holder(person)
	# Written in among the rest, at the place their birth gives them. Several people
	# move every year, and the whole country was counted again for each.
	if _members_stale or not _people_settled() or not _ordinals.has(person.person_id):
		_members_stale = true
		return
	var among: Array = _members_index.get_or_add(person.house_org_id, [])
	if not among.has(person):
		_insert_in_order(among, person)


## Every seat in the world currently held by somebody of this family — the guild
## halls, the temples, the chamber, the throne.
##
## This is what a great house actually is, as distinct from what it owns: a
## family with three of its own at the head of things is running the country
## whatever its title says, and a duke with none of them is a duke and nothing
## else. Read from the tenures rather than stored, so it is never stale.
func offices_of_house(house_id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if house_id == &"":
		return out
	for org in active_organizations():
		if org.kind == Organization.OrgKind.HOUSE:
			continue
		var holder: NotableIndividual = people.get(org.leader_person_id)
		if holder == null or not holder.is_alive() or holder.house_org_id != house_id:
			continue
		out.append({"org": org, "person": holder, "title": org.leadership_title})
	out.sort_custom(func(a, b):
		var x: Organization = a["org"]
		var y: Organization = b["org"]
		if x.kind != y.kind:
			return x.kind < y.kind
		return String(x.org_id) < String(y.org_id))
	return out


func children_of(person_id: StringName, only_living := true) -> Array[NotableIndividual]:
	var out: Array[NotableIndividual] = []
	var p: NotableIndividual = people.get(person_id)
	if p == null:
		return out
	for child_id in p.children_ids:
		var c: NotableIndividual = people.get(child_id)
		if c != null and (not only_living or c.is_alive()):
			out.append(c)
	return out


# -------------------------------------------------------- the single mutator

## Applies one recorded event to the projection. Called only by HistoryLog.record().
func apply(e: HistoryEvent) -> void:
	# Who an event wrongs is worked out from the world as it was and as it is.
	var before := Grudges.before(e)
	_apply_by_type(e)
	Grudges.observe(e, before)


func _apply_by_type(e: HistoryEvent) -> void:
	match e.event_type:
		HistoryEvent.EventType.FOUNDING, HistoryEvent.EventType.SCHISM:
			_apply_org_created(e)
		HistoryEvent.EventType.BIRTH:
			_apply_birth(e)
		HistoryEvent.EventType.MARRIAGE:
			_apply_marriage(e)
		HistoryEvent.EventType.DEATH:
			_apply_death(e)
		HistoryEvent.EventType.SUCCESSION:
			_apply_succession(e)
		HistoryEvent.EventType.POWER_TRANSFER:
			_apply_power_transfer(e)
		HistoryEvent.EventType.DISASTER_OCCURRED:
			_apply_disaster(e)
		HistoryEvent.EventType.DISSOLVED:
			_apply_dissolution(e)
		HistoryEvent.EventType.CONFLICT_DECLARED:
			_apply_war_declared(e)
		HistoryEvent.EventType.CONFLICT_RESOLVED:
			_apply_war_resolved(e)
		HistoryEvent.EventType.GREATNESS:
			_apply_greatness(e)
		HistoryEvent.EventType.OFFICE:
			_apply_office(e)
		HistoryEvent.EventType.INTRIGUE:
			_apply_intrigue(e)
		HistoryEvent.EventType.DOCTRINE:
			_apply_doctrine(e)
		HistoryEvent.EventType.DEED:
			_apply_deed(e)
		_:
			# IDEOLOGY_SHIFT, CONFLICT_*, RESOURCE_SHOCK and EPOCH_SUMMARY are
			# chronicle markers for values their owning system already changed.
			pass


func _apply_org_created(e: HistoryEvent) -> void:
	var org := Organization.from_dict(e.payload.get("organization", {}))
	org.origin_event_id = e.event_id
	# A family founded without a 氏 written down takes the one of the house it
	# came out of — the rule every path that founds a house follows anyway.
	if org.kind == Organization.OrgKind.HOUSE and org.uji_id == &"":
		org.uji_id = HouseNaming.uji_for_branch(organizations.get(org.parent_org_id))
		if org.uji_id == &"":
			org.uji_id = org.org_id
	if org.parent_org_id != &"":
		var parent: Organization = organizations.get(org.parent_org_id)
		if parent != null:
			org.branch_depth = parent.branch_depth + 1
			if not parent.child_org_ids.has(org.org_id):
				parent.child_org_ids.append(org.org_id)
			# A branch takes members and treasury with it.
			var taken := int(e.payload.get("inherited_members", 0))
			if taken > 0:
				parent.member_count = maxi(1, parent.member_count - taken)
			var taken_gold := float(e.payload.get("inherited_gold", 0.0))
			if taken_gold > 0.0:
				parent.resources[&"gold"] = maxf(0.0, parent.resources.get(&"gold", 0.0) - taken_gold)
			for raw_id in e.payload.get("seceded_settlements", []):
				var settlement_id := StringName(raw_id)
				parent.governs_settlement_ids.erase(settlement_id)
				var s: SettlementState = world.settlements.get(settlement_id)
				if s != null:
					s.controlling_org_id = org.org_id
	else:
		org.branch_depth = 0
	organizations[org.org_id] = org

	# A cadet branch takes a line of the family with it. Those people change
	# house, and therefore change surname — the split is visible in the names.
	for raw_id in e.payload.get("moved_person_ids", []):
		var person: NotableIndividual = people.get(StringName(raw_id))
		if person != null:
			_move_house(person, org.org_id, e)

	var leader: NotableIndividual = people.get(org.leader_person_id)
	if leader != null:
		_open_tenure(leader, org, e)


func _apply_birth(e: HistoryEvent) -> void:
	var p := NotableIndividual.from_dict(e.payload.get("person", {}))
	p.birth_event_id = e.event_id
	var in_order := _people_settled() and not people.has(p.person_id)
	people[p.person_id] = p
	if in_order:
		_index_person(p)
		_people_indexed = people.size()
	else:
		forget_indexes()
	for parent_id in [p.father_id, p.mother_id]:
		var parent: NotableIndividual = people.get(parent_id)
		if parent != null and not parent.children_ids.has(p.person_id):
			parent.children_ids.append(p.person_id)


func _apply_marriage(e: HistoryEvent) -> void:
	if e.related_person_ids.size() < 2:
		return
	var a: NotableIndividual = people.get(e.related_person_ids[0])
	var b: NotableIndividual = people.get(e.related_person_ids[1])
	if a == null or b == null:
		return
	if not a.spouse_ids.has(b.person_id):
		a.spouse_ids.append(b.person_id)
	if not b.spouse_ids.has(a.person_id):
		b.spouse_ids.append(a.person_id)

	# Marriage is how houses acquire each other's blood: normally the bride joins
	# her husband's house and takes its name, so the surname on the family tree
	# always says which house someone belongs to now. The exception is a woman who
	# already heads a house — she does not leave it, and her husband marries in
	# instead, which is how a house with no sons survives.
	var husband: NotableIndividual = a if a.sex == "m" else b
	var wife: NotableIndividual = b if a.sex == "m" else a
	if husband.sex != "m" or wife.sex != "f":
		return
	if _heads_house(wife) and not _heads_house(husband):
		_move_house(husband, wife.house_org_id, e)
	elif husband.house_org_id != &"" and wife.house_org_id != husband.house_org_id \
			and not _heads_house(wife):
		_move_house(wife, husband.house_org_id, e)


## Somebody changing house by a recorded event. If they headed the one they leave,
## the event that took them out of it is what ended their time in its seat.
func _move_house(person: NotableIndividual, house_id: StringName, e: HistoryEvent) -> void:
	var left: Organization = organizations.get(person.house_org_id)
	if left != null and left.org_id != house_id and left.leader_person_id == person.person_id:
		var seat := person.tenure_in(left.org_id)
		if seat != null:
			seat.end_tick = e.tick
			seat.end_event_id = e.event_id
	HouseNaming.adopt_into_house(person, house_id)


## Whether somebody heads their house, or is about to: the only one who can take an
## empty seat, which is filled at the end of the season, after the season's
## marriages. A house down to one heir would otherwise lose them the season they
## came of age, and end.
func _heads_house(person: NotableIndividual) -> bool:
	var house: Organization = organizations.get(person.house_org_id)
	if house == null or not house.is_active():
		return false
	if house.leader_person_id == &"":
		return SuccessionResolver.only_heir(house, SimClock.current_tick) == person
	return house.leader_person_id == person.person_id


func _apply_death(e: HistoryEvent) -> void:
	var p: NotableIndividual = people.get(e.subject_person_id)
	if p == null:
		return
	p.death_tick = e.tick
	p.death_event_id = e.event_id
	_living_stale = true
	note_left(p.house_org_id)
	if _people_settled():
		var before: NotableIndividual = _last_dead.get(p.house_org_id)
		if before == null or p.death_tick > before.death_tick or (p.death_tick == before.death_tick
				and _ordinals[p.person_id] < _ordinals[before.person_id]):
			_last_dead[p.house_org_id] = p
	# Every seat, not the first one found: a monarch usually also heads their own
	# house, and closing only one leaves the other open forever — which reads, in
	# the roll of that body's leaders, as somebody still in office two centuries
	# after they died.
	for tenure in p.open_tenures():
		tenure.end_tick = e.tick
		tenure.end_event_id = e.event_id
	# The seat is left empty; a SUCCESSION event fills it. So is any great
	# office they held beside a head of state; Offices fills those.
	for id in organizations:
		var o: Organization = organizations[id]
		if o.leader_person_id == p.person_id:
			o.leader_person_id = &""
		if o.kind == Organization.OrgKind.POLITICAL_SYSTEM and not o.offices.is_empty():
			for key in o.offices.keys():
				if StringName(o.offices[key].get("person", "")) == p.person_id:
					_close_office(o, key, e.tick)


func _apply_succession(e: HistoryEvent) -> void:
	var org: Organization = organizations.get(e.subject_org_id)
	var heir: NotableIndividual = people.get(e.subject_person_id)
	if org == null or heir == null:
		return
	var previous: NotableIndividual = people.get(StringName(e.payload.get("previous_leader_id", "")))
	if previous != null:
		var old_tenure := previous.tenure_in(org.org_id)
		if old_tenure != null:
			old_tenure.end_tick = e.tick
			old_tenure.end_event_id = e.event_id
	org.leader_person_id = heir.person_id
	_open_tenure(heir, org, e)

	# How the losing claimant took it. Standing down and being cut off are both
	# discrete facts about a person, like a leadership, so they change here and
	# nowhere else — folded into the succession they came out of rather than
	# recorded separately, because they are the same thing happening.
	var loser: NotableIndividual = people.get(StringName(e.payload.get("loser_id", "")))
	if loser == null:
		return
	var retire_from := StringName(e.payload.get("retire_from", ""))
	if retire_from != &"" and not loser.retired_from.has(retire_from):
		loser.retired_from.append(retire_from)
	if bool(e.payload.get("disinherit", false)):
		loser.disinherited_tick = e.tick
		for seat in loser.open_tenures():
			seat.end_tick = e.tick
			seat.end_event_id = e.event_id
		for id in organizations:
			var held: Organization = organizations[id]
			if held.leader_person_id == loser.person_id:
				held.leader_person_id = &""


func _apply_power_transfer(e: HistoryEvent) -> void:
	var to_org: Organization = organizations.get(e.subject_org_id)
	var from_org: Organization = organizations.get(StringName(e.payload.get("from_org_id", "")))
	var settlement_id := StringName(e.payload.get("settlement_id", ""))
	if bool(e.payload.get("escheat", false)):
		_apply_escheat(to_org, e)
		return
	if to_org == null:
		return
	if e.payload.has("war_id"):
		_apply_war_transfer(to_org, e)
		return
	if bool(e.payload.get("regime_change", false)):
		_apply_regime_change(to_org, e)
		return
	if bool(e.payload.get("house_rising", false)):
		_apply_house_rising(to_org, e)
		return
	if settlement_id != &"":
		var s: SettlementState = world.settlements.get(settlement_id)
		if s != null:
			s.controlling_org_id = to_org.org_id
		if from_org != null:
			from_org.governs_settlement_ids.erase(settlement_id)
		if to_org.kind == Organization.OrgKind.POLITICAL_SYSTEM \
				and not to_org.governs_settlement_ids.has(settlement_id):
			to_org.governs_settlement_ids.append(settlement_id)
	if from_org != null:
		from_org.legitimacy = clampf(from_org.legitimacy - float(e.payload.get("legitimacy_cost", 0.1)), 0.0, 1.0)


## Land whose lords have died out passing to another house, or to nobody at all
## when there is no noble house to have it. The family that ended keeps its list
## of what it held: that is what it ruled when it ended.
func _apply_escheat(taker: Organization, e: HistoryEvent) -> void:
	for raw_id in e.payload.get("settlement_ids", []):
		var settlement_id := StringName(raw_id)
		var s: SettlementState = world.settlements.get(settlement_id)
		if s != null:
			s.ruling_house_id = taker.org_id if taker != null else &""
		if taker != null and not taker.held_settlement_ids.has(settlement_id):
			taker.held_settlement_ids.append(settlement_id)


## A retainer family becomes a noble one — by force, by blood, or by favour. The
## rank of a house is a discrete fact like a leadership, so it changes here and
## nowhere else; whatever it cost the family it displaced is settled here too.
func _apply_house_rising(risen: Organization, e: HistoryEvent) -> void:
	var source: Organization = organizations.get(StringName(e.payload.get("from_house_id", "")))
	if risen.standing != Organization.Standing.NOBLE:
		# The two ladders are not one: a baronet made noble is a baron, no more.
		risen.rank_tier = 0
		risen.last_fired_tick[HouseRank.RANKED] = e.tick
	risen.standing = Organization.Standing.NOBLE
	risen.liege_house_id = &""
	risen.loyalty = 1.0

	var seized := StringName(e.payload.get("seized_settlement", ""))
	if seized != &"":
		var s: SettlementState = world.settlements.get(seized)
		if s != null:
			s.ruling_house_id = risen.org_id
		if not risen.held_settlement_ids.has(seized):
			risen.held_settlement_ids.append(seized)
		if source != null:
			source.held_settlement_ids.erase(seized)
			_note_lost_land(source, seized, e.tick)
		if risen.dynasty_seat_settlement_id == &"":
			risen.dynasty_seat_settlement_id = seized

	if source != null and bool(e.payload.get("demote_source", false)):
		# The family that lost is not destroyed, only lowered — and lowered into
		# the service of the family that beat it, which is where the next
		# generation of grievance comes from.
		source.standing = Organization.Standing.RETAINER
		source.liege_house_id = risen.org_id
		source.loyalty = 0.2
		source.rank_tier = 0
		for settlement_id in source.held_settlement_ids.duplicate():
			var lost: SettlementState = world.settlements.get(settlement_id)
			if lost != null and lost.ruling_house_id == source.org_id:
				lost.ruling_house_id = risen.org_id
			if not risen.held_settlement_ids.has(settlement_id):
				risen.held_settlement_ids.append(settlement_id)
			_note_lost_land(source, settlement_id, e.tick)
		source.held_settlement_ids.clear()

	# Everyone who served the risen house now serves it as a noble house.
	for id in organizations:
		var other: Organization = organizations[id]
		if other.liege_house_id == risen.org_id and other.org_id != risen.org_id:
			other.loyalty = maxf(other.loyalty, 0.5)


## When a family last lost any land, and when it lost this: what it may be raised
## to and what it may take back wait on both (see HouseRank and Retainers).
func _note_lost_land(house: Organization, settlement_id: StringName, tick: int) -> void:
	house.last_fired_tick[HouseRank.LOST_LAND] = tick
	house.last_fired_tick[Retainers.lost_key(settlement_id)] = tick


## A regime is overturned. What a country rests on and who decides in it are
## discrete institutional facts, not drifting values, so unlike ideology axes
## they change here — through the record — and nowhere else.
func _apply_regime_change(polity: Organization, e: HistoryEvent) -> void:
	if polity.ideology == null:
		return
	polity.ideology.legitimacy_basis = PoliticalSystemAxes.legitimacy_from_name(
		e.payload.get("legitimacy_basis", ""), polity.ideology.legitimacy_basis)
	polity.ideology.decision_structure = PoliticalSystemAxes.structure_from_name(
		e.payload.get("decision_structure", ""), polity.ideology.decision_structure)

	# The new order drags the country's ideals a long way toward its own — this
	# is a seizure, not a season's drift.
	var shift: Dictionary = e.payload.get("axis_shift", {})
	for key in shift:
		var axis := StringName(key)
		polity.ideology.set_axis(axis, lerpf(polity.ideology.get_axis(axis),
			float(shift[key]), RegimeShift.AXIS_SEIZURE))

	# What it was founded on is now this. Otherwise every later drift rule would
	# keep measuring the new regime against the beliefs of the one it replaced.
	polity.ideology_baseline = polity.ideology.clone()
	polity.legitimacy = RegimeShift.FRESH_LEGITIMACY

	if bool(e.payload.get("depose_ruler", false)):
		var ruler: NotableIndividual = people.get(polity.leader_person_id)
		if ruler != null:
			var tenure := ruler.tenure_in(polity.org_id)
			if tenure != null:
				tenure.end_tick = e.tick
				tenure.end_event_id = e.event_id
			# Turned out by the order that replaced them. They keep every claim
			# they had — but they carry the fallen regime with them, and whoever
			# comes next has to weigh that.
			if not ruler.deposed_from.has(polity.org_id):
				ruler.deposed_from.append(polity.org_id)
		# Left empty on purpose: the seat is filled again next tick under
		# whatever rules the country now runs on, which is the whole point.
		polity.leader_person_id = &""

	var named := PoliticalSystemGenerator.name_and_describe(polity)
	polity.display_name = named["display_name"]
	polity.description = named["description"]


func _apply_dissolution(e: HistoryEvent) -> void:
	var org: Organization = organizations.get(e.subject_org_id)
	if org == null or not org.is_active():
		return
	org.dissolved_tick = e.tick
	org.power_score = 0.0
	org.power_drivers.clear()
	# A state that ends ends its offices with it; who held them stays recorded.
	for key in org.offices.keys():
		_close_office(org, key, e.tick)
	var leader: NotableIndividual = people.get(org.leader_person_id)
	if leader != null:
		var tenure := leader.tenure_in(org.org_id)
		if tenure != null:
			tenure.end_tick = e.tick
			tenure.end_event_id = e.event_id
		# A state that fell rather than merely ended turned its head out, and
		# whoever comes next has to weigh that they were the last one.
		if bool(e.payload.get("depose_ruler", false)) \
				and not leader.deposed_from.has(org.org_id):
			leader.deposed_from.append(org.org_id)
	org.leader_person_id = &""
	# Whatever it still held reverts to the parent it broke away from — or, if
	# that state is gone too, to whoever it names as its successor, the nearest
	# living state it descends from, or failing all of those the largest state
	# there is. A region is never left belonging to a state that has ended.
	var parent: Organization = organizations.get(org.parent_org_id)
	if org.kind == Organization.OrgKind.POLITICAL_SYSTEM and not org.governs_settlement_ids.is_empty():
		parent = _heir_state_for(org, StringName(e.payload.get("succeeded_by", "")))
	if parent != null and parent.is_active():
		for settlement_id in org.governs_settlement_ids:
			if not parent.governs_settlement_ids.has(settlement_id):
				parent.governs_settlement_ids.append(settlement_id)
			var s: SettlementState = world.settlements.get(settlement_id)
			if s != null:
				s.controlling_org_id = parent.org_id
	org.governs_settlement_ids.clear()


func _heir_state_for(org: Organization, named: StringName) -> Organization:
	var heir: Organization = organizations.get(named)
	if heir != null and heir.is_active() and heir.org_id != org.org_id:
		return heir
	var walk: Organization = organizations.get(org.parent_org_id)
	var guard := 0
	while walk != null and guard < 64:
		if walk.is_active():
			return walk
		walk = organizations.get(walk.parent_org_id)
		guard += 1
	var best: Organization = null
	for id in organizations:
		var o: Organization = organizations[id]
		if o.kind != Organization.OrgKind.POLITICAL_SYSTEM or not o.is_active() or o.org_id == org.org_id:
			continue
		if best == null or o.governs_settlement_ids.size() > best.governs_settlement_ids.size() \
				or (o.governs_settlement_ids.size() == best.governs_settlement_ids.size()
					and String(o.org_id) < String(best.org_id)):
			best = o
	return best


# ------------------------------------------------------------------- war

## A country splits and the two halves go to war. The war is a fact like a
## founding: it exists from this event until the one that ends it.
func _apply_war_declared(e: HistoryEvent) -> void:
	var data: Dictionary = e.payload.get("war", {})
	if data.is_empty():
		return    # an older kind of quarrel, settled in the same breath
	var war := WarState.from_dict(data)
	war.war_id = e.event_id
	war.start_tick = e.tick
	world.wars.append(war)


func _apply_war_resolved(e: HistoryEvent) -> void:
	var war_id := StringName(e.payload.get("war_id", ""))
	if war_id == &"":
		return
	var still: Array[WarState] = []
	for war in world.wars:
		if war.war_id != war_id:
			still.append(war)
	world.wars = still


# ---------------------------------------------------------------- offices

func _apply_office(e: HistoryEvent) -> void:
	var p: Dictionary = e.payload
	var polity: Organization = organizations.get(StringName(p.get("polity", "")))
	var key := String(p.get("office", ""))
	match String(p.get("action", "")):
		"appoint":
			var person: NotableIndividual = people.get(e.subject_person_id)
			if polity == null or person == null or key == "":
				return
			_close_office(polity, key, e.tick)
			var house := String(p.get("house", ""))
			var entry := {"person": String(person.person_id), "house": house, "since": e.tick}
			for extra in ["people", "wealth", "low"]:
				if p.has(extra):
					entry[extra] = p[extra]
			polity.offices[key] = entry
			var line: Array = polity.office_lines.get(key, [])
			line.append(house)
			while line.size() > 3:
				line.pop_front()
			polity.office_lines[key] = line
			person.office_history.append({"office": key, "polity": String(polity.org_id),
				"house": house, "start": e.tick, "end": -1})
			_appointments += 1
			if person.office_history.size() == 1 and _people_settled():
				_insert_in_order(_with_office, person)
		"vacate":
			if polity != null:
				_close_office(polity, key, e.tick, String(p.get("reason", "")))
		"hereditary":
			if polity == null:
				return
			var house := String(p.get("house", ""))
			if house == "":
				polity.hereditary_offices.erase(key)
			else:
				polity.hereditary_offices[key] = house
		"heirs":
			if polity != null:
				polity.heir_houses = Organization._strings_to_names(p.get("houses", []))
		"uji_chief":
			var founder: Organization = organizations.get(StringName(p.get("uji", "")))
			if founder != null:
				founder.uji_chief_id = StringName(p.get("house", ""))
		"merit":
			var house: Organization = organizations.get(e.subject_org_id)
			if house != null:
				house.merits.append({"war_id": String(p.get("war_id", "")), "office": key,
					"result": String(p.get("result", "")), "tick": e.tick})
		"blemish":
			var house: Organization = organizations.get(e.subject_org_id)
			if house != null:
				house.blemishes.append({"kind": String(p.get("kind", "")), "tick": e.tick,
					"weight": float(p.get("weight", 0.3)), "event_id": String(e.event_id)})


## Ends whoever holds an office: their record of it closes, the seat empties.
func _close_office(polity: Organization, key: String, tick: int, reason := "") -> void:
	var entry: Dictionary = polity.offices.get(key, {})
	if entry.is_empty():
		return
	var holder: NotableIndividual = people.get(StringName(entry.get("person", "")))
	if holder != null:
		for record in holder.office_history:
			if String(record.get("office", "")) == key \
					and String(record.get("polity", "")) == String(polity.org_id) \
					and int(record.get("end", -1)) < 0:
				record["end"] = tick
				if reason != "":
					record["why"] = reason
	polity.offices.erase(key)


## A quarrel at court: opened, carried a stage further, or ended. What the
## loser lost is recorded by the events that took it (an office vacated, an
## honour stripped); this keeps the quarrel's own state, the houses' record of
## how their quarrels have gone, and the falls on the loser's record.
func _apply_intrigue(e: HistoryEvent) -> void:
	var p: Dictionary = e.payload
	var id := String(e.payload.get("id", e.event_id))
	match String(p.get("action", "")):
		"begin":
			var state := Intrigue.settled(p.get("state", {}))
			state["id"] = id
			world.intrigues.append(state)
			for house_id in [state["instigator"], state["target"]]:
				var house: Organization = organizations.get(StringName(house_id))
				if house != null:
					house.last_intrigue_tick = e.tick
		"scheme":
			for state in world.intrigues:
				if String(state["id"]) == id:
					state["stage"] = 2
					state["resolve_tick"] = int(p.get("resolve_tick", state["resolve_tick"]))
		"resolve":
			var kept: Array = []
			for state in world.intrigues:
				if String(state["id"]) != id:
					kept.append(state)
			world.intrigues = kept
			var outcome := String(p.get("outcome", ""))
			var instigator: Organization = organizations.get(StringName(p.get("instigator", "")))
			var target: Organization = organizations.get(StringName(p.get("target", "")))
			var winner: Organization = null
			var loser: Organization = null
			if outcome == "won":
				winner = instigator
				loser = target
			elif outcome == "backfired":
				winner = target
				loser = instigator
			for house in [instigator, target]:
				if house != null:
					house.last_intrigue_tick = e.tick
			if winner != null:
				winner.intrigue_won += 1
			if loser != null:
				loser.intrigue_lost += 1
			# What it cost each person who fell.
			for fall in p.get("falls", []):
				var person: NotableIndividual = people.get(StringName(fall.get("person", "")))
				if person == null:
					continue
				person.falls.append({"kind": String(fall.get("kind", "")), "tick": e.tick,
					"polity": String(p.get("polity", "")), "office": String(fall.get("office", "")),
					"by": String(winner.org_id) if winner != null else "", "intrigue": id})
				if String(fall.get("kind", "")) == "retired":
					# Made to stand down as head of the family: the seat empties and
					# the family's own succession fills it.
					var house: Organization = organizations.get(person.house_org_id)
					if house != null and house.leader_person_id == person.person_id:
						var seat := person.tenure_in(house.org_id)
						if seat != null:
							seat.end_tick = e.tick
							seat.end_event_id = e.event_id
						if not person.retired_from.has(house.org_id):
							person.retired_from.append(house.org_id)
						house.leader_person_id = &""


func _apply_greatness(e: HistoryEvent) -> void:
	greats.append({
		"person_id": String(e.subject_person_id),
		"field": String(e.payload.get("field", "")),
		"title": String(e.payload.get("title", "")),
		"text": String(e.payload.get("text", "")),
		"tick": e.tick,
		"basis": e.payload.get("basis", []).duplicate(),
		"event_id": String(e.event_id),
	})


func _doctrines_to_dict() -> Dictionary:
	var out := {}
	for id in doctrines:
		out[String(id)] = doctrines[id].to_dict()
	return out


## A doctrine born, revised, adopted or let go, put on a banner, driven out,
## judged by the faith, or faded.
func _apply_doctrine(e: HistoryEvent) -> void:
	var p: Dictionary = e.payload
	var id := StringName(p.get("doctrine_id", ""))
	if String(p.get("action", "")) == "born":
		var born := Doctrine.from_dict(p.get("doctrine", {}))
		born.origin_event_id = e.event_id
		if born.origin_claims.is_empty():
			born.origin_claims = born.claims.duplicate()
		doctrines[born.doctrine_id] = born
		return
	var d: Doctrine = doctrines.get(id)
	match String(p.get("action", "")):
		"revised":
			if d == null:
				return
			d.thinkers.append({"person": String(p.get("person", "")), "tick": e.tick,
				"kind": "revised", "work": String(p.get("work", "")),
				"teacher": String(p.get("teacher", ""))})
			var claims: Dictionary = p.get("claims", {})
			for axis in claims:
				d.claims[String(axis)] = float(claims[axis])
			d.maturity = float(p.get("maturity", d.maturity))
		"adopted":
			var polity: Organization = organizations.get(StringName(p.get("polity", "")))
			if d == null or polity == null:
				return
			var held: Doctrine = doctrines.get(polity.doctrine_id)
			if held != null:
				_close_adoption(held, polity.org_id, e.tick)
			d.adoptions.append({"polity": String(polity.org_id), "start": e.tick, "end": -1})
			polity.doctrine_id = d.doctrine_id
		"abandoned":
			if d == null:
				return
			var polity_id := StringName(p.get("polity", ""))
			_close_adoption(d, polity_id, e.tick)
			var polity: Organization = organizations.get(polity_id)
			if polity != null and polity.doctrine_id == d.doctrine_id:
				polity.doctrine_id = &""
		"platform":
			var faction: Organization = organizations.get(StringName(p.get("faction", "")))
			if faction != null:
				faction.doctrine_id = id
		"suppressed":
			if d == null:
				return
			d.home_polity_id = StringName(p.get("home", d.home_polity_id))
			d.state = String(p.get("state", d.state))
			d.state_tick = e.tick
			var victim: NotableIndividual = people.get(StringName(p.get("person", "")))
			if victim != null:
				victim.falls.append({"kind": String(p.get("fate", "exiled")), "tick": e.tick,
					"polity": String(p.get("polity", "")), "office": "", "by": "",
					"doctrine": String(id)})
		"faith":
			if d != null:
				d.faith_stance = String(p.get("stance", ""))
		"state":
			if d != null:
				d.state = String(p.get("state", d.state))
				d.state_tick = e.tick


## Somebody's deed, or what befell a place where nobody did one: on the doer's
## record, on their house's (what it is worth there is HouseRank's to say), and on
## the place — a landmark standing, a beast dead or still abroad.
func _apply_deed(e: HistoryEvent) -> void:
	var p: Dictionary = e.payload
	var kind := String(p.get("kind", ""))
	var outcome := String(p.get("outcome", ""))
	var what := String(p.get("landmark", p.get("beast", "")))
	var person: NotableIndividual = people.get(e.subject_person_id)
	var house: Organization = organizations.get(e.subject_org_id)
	var s: SettlementState = world.settlements.get(StringName(p.get("settlement_id", "")))
	if person != null:
		var deed := {"kind": kind, "tick": e.tick, "place": String(p.get("settlement_id", "")),
			"outcome": outcome, "what": what, "thing": String(p.get("thing", "")),
			"capital": bool(p.get("capital", false)), "dead": bool(p.get("dead", false)),
			"avenged": String(p.get("avenged", "")),
			"event": String(e.event_id)}
		var merit := {"deed": kind, "result": outcome, "tick": e.tick, "event_id": String(e.event_id)}
		# Under a calamity called down on that place alone (see Deeds).
		if bool(p.get("called", false)):
			deed["called"] = true
			merit["called"] = true
		if bool(p.get("again", false)):
			deed["again"] = true
		person.deeds.append(deed)
		if house != null and house.kind == Organization.OrgKind.HOUSE:
			house.merits.append(merit)
	if s == null:
		return
	s.last_deeds[Deeds.rest_key(kind, bool(p.get("called", false)))] = e.tick
	if p.has("landmark"):
		s.landmarks.append({"name": what, "thing": String(p.get("thing", "")), "tick": e.tick,
			"person": String(e.subject_person_id), "house": String(e.subject_org_id), "event": String(e.event_id)})
		while s.landmarks.size() > Deeds.MAX_LANDMARKS:
			s.landmarks.pop_front()
	if p.has("village"):
		s.villages_lost.append(String(p["village"]))
	if p.has("beast"):
		if bool(p.get("new_beast", false)):
			s.beasts_seen += 1
			s.beast = {}
		if outcome in ["slain", "both"]:
			s.beast = {}
			return
		var fell: Array = s.beast.get("fell", [])
		if person != null and bool(p.get("dead", false)):
			fell.append(String(person.person_id))
		s.beast = {"name": what, "since": int(p.get("beast_since", e.tick)), "last": e.tick,
			"event": String(e.event_id), "fell": fell, "called": bool(p.get("called", false))}


func _close_adoption(d: Doctrine, polity_id: StringName, tick: int) -> void:
	for a in d.adoptions:
		if StringName(a.get("polity", "")) == polity_id and int(a.get("end", -1)) < 0:
			a["end"] = tick


func war_by_id(war_id: StringName) -> WarState:
	for war in world.wars:
		if war.war_id == war_id:
			return war
	return null


## Everything a war moves: regions changing sides after a battle or because the
## family holding them went over, and — once it is over — land taken from the
## families who lost it and given to the ones who won.
func _apply_war_transfer(to_org: Organization, e: HistoryEvent) -> void:
	var war := war_by_id(StringName(e.payload.get("war_id", "")))
	var ids: Array = e.payload.get("settlement_ids", [])

	if bool(e.payload.get("estate", false)):
		# Land within a country, from one family to another.
		var source: Organization = organizations.get(StringName(e.payload.get("from_house_id", "")))
		for raw_id in ids:
			var settlement_id := StringName(raw_id)
			var s: SettlementState = world.settlements.get(settlement_id)
			if s != null:
				s.ruling_house_id = to_org.org_id
			if source != null:
				source.held_settlement_ids.erase(settlement_id)
				_note_lost_land(source, settlement_id, e.tick)
			if not to_org.held_settlement_ids.has(settlement_id):
				to_org.held_settlement_ids.append(settlement_id)
		if source != null and bool(e.payload.get("demote_source", false)) \
				and source.held_settlement_ids.is_empty():
			# Attainted: no land left, and placed in the service of a victor.
			source.standing = Organization.Standing.RETAINER
			source.liege_house_id = to_org.org_id
			source.loyalty = 0.25
			source.rank_tier = 0
			source.favour = 0.0
		return

	# Regions changing which state they answer to.
	for raw_id in ids:
		var settlement_id := StringName(raw_id)
		var s: SettlementState = world.settlements.get(settlement_id)
		if s == null:
			continue
		var previous: Organization = organizations.get(s.controlling_org_id)
		if previous != null:
			previous.governs_settlement_ids.erase(settlement_id)
		s.controlling_org_id = to_org.org_id
		if not to_org.governs_settlement_ids.has(settlement_id):
			to_org.governs_settlement_ids.append(settlement_id)
	if war == null:
		return
	if e.payload.has("battle"):
		var fought: Dictionary = e.payload["battle"]
		war.battles.append({
			"tick": e.tick,
			"settlement_id": String(fought.get("settlement_id", "")),
			"winner": String(fought.get("winner", "")),
			"taken": bool(fought.get("taken", false)),
		})
	var defector := StringName(e.payload.get("defector_house_id", ""))
	if defector != &"" and not war.defectors.has(defector):
		war.defectors.append(defector)


func _apply_disaster(e: HistoryEvent) -> void:
	var inst := DisasterInstance.from_dict(e.payload.get("disaster", {}))
	world.active_disasters.append(inst)
	# One valley's calamity frightens one valley's worth of the world.
	world.recent_disaster_pressure += 1.0 if inst.target_settlement_id == &"" \
		else 1.0 / maxf(1.0, float(world.settlements.size()))


func _open_tenure(person: NotableIndividual, org: Organization, e: HistoryEvent) -> void:
	var t := RoleTenure.new()
	t.org_id = org.org_id
	t.title = org.leadership_title
	t.start_tick = e.tick
	t.start_event_id = e.event_id
	person.role_history.append(t)
	_index_tenure(person, t)


# ------------------------------------------------------- continuous economy

## Advances every continuously varying number by one tick. Never touches
## leadership or lineage — those only change through recorded events.
func step_resources(tick: int) -> void:
	world.tick = tick
	var mods := _disaster_modifiers(tick)
	world.global_harvest_modifier = maxf(0.0, world.harvest_rate_modifier * float(mods.get("harvest", 1.0)))
	if tick % SimConfig.TICKS_PER_YEAR == 0:
		world.monsters_this_year = world.monster_spawn_rate

	var total_ore := 0.0
	var total_wood := 0.0
	var total_food := 0.0
	var total_pop := 0.0
	var total_wealth := 0.0
	var unrest_weighted := 0.0

	# Only the places a calamity was called down on by name have an entry.
	var regions: Dictionary = mods.get("regions", {})
	# A realm feeds its mining towns from its farming ones. Without this, any
	# region whose industry is not food simply starves to the floor and stays
	# there, which is not a country so much as eight unrelated villages.
	var untouched := _untouched_stores(tick, regions)
	_redistribute_food()
	Trade.step(tick, regions)
	var cleared := _ground_cleared(tick)
	var remembered := _ground_remembered()
	# How the towns that have never been larger grew, and those that have been.
	var grew := 0.0
	var growing := 0.0
	var fallen: Array[SettlementState] = []
	var misrule := {}
	for polity in organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM):
		misrule[polity.org_id] = RegimeShift.misrule_of(polity)
	for id in world.settlements:
		var s: SettlementState = world.settlements[id]
		var pop := s.population
		var here: Dictionary = regions.get(id, NOWHERE)
		var threat: float = minf(1.0, world.global_monster_threat_level + float(here.get("raid", 0.0)))

		# What a region produces depends on what it lives on: a mining valley
		# yields ore and little food, a farming one the reverse.
		var ore_gain: float = SimConfig.ORE_YIELD_PER_CAPITA * pop * world.ore_supply_rate \
			* float(mods.get("ore", 1.0)) * Industry.yield_modifier(s.industry, "ore") \
			* s.ore_vein \
			* float(here.get("ore", 1.0))
		var wood_gain: float = SimConfig.WOOD_YIELD_PER_CAPITA * pop * world.wood_supply_rate \
			* float(mods.get("wood", 1.0)) * Industry.yield_modifier(s.industry, "wood") \
			* s.timber \
			* float(here.get("wood", 1.0))
		var ordinary: float = SimConfig.FOOD_YIELD_PER_CAPITA * pop * world.global_harvest_modifier \
			* Industry.yield_modifier(s.industry, "food") * s.fertility
		if not world.wars.is_empty() and Trade.cut_off(id) == Trade.WAR:
			ordinary *= SimConfig.SIEGE_HARVEST
		var food_gain := ordinary * float(here.get("harvest", 1.0))
		var food_use: float = SimConfig.FOOD_CONSUMPTION_PER_CAPITA * pop
		# How hungry it would be this season but for what was called down on it, now
		# or in the years its store was laid by.
		var own_store := float(untouched.get(id, s.food_stock))
		var own_hunger := clampf((food_use - ordinary - own_store) / maxf(1.0, food_use), 0.0, 1.0)

		s.grown = food_gain / maxf(1.0, food_use)

		var ore_use: float = pop * SimConfig.ORE_USE_PER_CAPITA + s.local_ore * SimConfig.STOCK_SPOILAGE
		var wood_use: float = pop * SimConfig.WOOD_USE_PER_CAPITA + s.local_wood * SimConfig.STOCK_SPOILAGE
		s.local_ore = clampf(s.local_ore + ore_gain - ore_use, 0.0, SimConfig.MAX_LOCAL_STOCK)
		s.local_wood = clampf(s.local_wood + wood_gain - wood_use, 0.0, SimConfig.MAX_LOCAL_STOCK)
		s.food_stock += food_gain - food_use
		s.starving = s.food_stock < 0.0
		var starvation_severity := 0.0
		if s.starving:
			starvation_severity = clampf(-s.food_stock / maxf(1.0, food_use), 0.0, 1.0)
			s.food_stock = 0.0
		s.food_stock = minf(s.food_stock, s.granary())
		# What it hungers for beyond that is the call's, in the very season the store
		# runs out as well, when there is nothing left to be withheld.
		var hungrier := not untouched.is_empty() and starvation_severity - own_hunger > 0.001
		s.hunger_called = hungrier and own_hunger <= 0.001
		if not untouched.is_empty():
			s.withheld = clampf(own_store + ordinary - food_use, 0.0, s.granary()) - s.food_stock
			if s.withheld < 1.0:
				s.withheld = 0.0

		s.wealth = clampf(
			s.wealth + (ore_gain * SimConfig.WEALTH_PER_ORE + wood_gain * SimConfig.WEALTH_PER_WOOD)
				* Industry.yield_modifier(s.industry, "wealth")
				- s.wealth * (SimConfig.WEALTH_DECAY + s.wealth * SimConfig.WEALTH_LUXURY),
			0.0, SimConfig.MAX_WEALTH)

		var food_security := clampf(minf(s.food_stock, s.land_feeds())
			/ maxf(1.0, food_use * SimConfig.FOOD_FOR_EVERY_CHILD), 0.0, 1.0)
		const EVEN := SimConfig.BREAK_EVEN_SEASONS / SimConfig.FOOD_FOR_EVERY_CHILD
		var fullness := s.fullness()
		if s.grown >= 1.0:
			# Whom their own fields feed have children by the room there is, however
			# empty a bad year has left the granary.
			food_security = maxf(food_security, minf(1.0, EVEN / maxf(0.01, fullness)))
		else:
			if food_gain + s.relief >= food_use:
				# And whom the realm's wagons feed at least do not dwindle.
				food_security = maxf(food_security, EVEN)
			if fullness < 1.0 and s.reach > 0.0 and not s.feeds_itself():
				# A town that buys its bread is never well stocked, and buys the more
				# the less it has. While that keeps enough in store, its people too have
				# children by the room there is, though more warily.
				var stocked := clampf(s.food_stock / maxf(1.0, food_use) - SimConfig.STORE_OF_A_BUYER + 1.0, 0.0, 1.0)
				var room := minf(1.0 / maxf(0.01, fullness) - 1.0, SimConfig.MOST_ROOM_FOR_A_BUYER)
				food_security = maxf(food_security, stocked * EVEN * (1.0 + SimConfig.ROOM_FOR_A_BUYER * s.reach * room))
		if food_security > EVEN:
			food_security = minf(1.0, EVEN + (food_security - EVEN) * SimConfig.ROOM_TO_GROW)
		var birth_rate: float = SimConfig.BASE_BIRTH_RATE * (0.35 + 0.65 * food_security)
		var line := maxf(cleared, remembered * minf(1.0, s.peak / maxf(1.0, s.capacity)))
		if fullness < line:
			# Only on what is left once everybody is fed: a town short of bread would
			# raise children on the last of its store and starve for ever.
			birth_rate += SimConfig.RESETTLING_RATE * (1.0 - fullness / line) * (1.0 - threat) \
				* maxf(0.0, food_security - EVEN) / (1.0 - EVEN)
		var death_rate: float = SimConfig.BASE_DEATH_RATE \
			+ SimConfig.STARVATION_DEATH_RATE * starvation_severity \
			+ SimConfig.MONSTER_RAID_DAMAGE * threat
		death_rate *= float(mods.get("mortality", 1.0)) * float(here.get("mortality", 1.0))
		s.population = clampf(pop * (1.0 + birth_rate - death_rate),
			SimConfig.MIN_POPULATION, SimConfig.MAX_POPULATION)
		if s.population >= s.peak:
			grew += s.population - s.peak
			growing += s.peak
			s.peak = s.population
		else:
			fallen.append(s)

		var hardship := float(here.get("hardship", 0.0))
		var relief := float(here.get("relief", 0.0))
		var troubles: float = SimConfig.UNREST_FROM_STARVATION * starvation_severity \
			+ SimConfig.UNREST_FROM_MONSTERS * threat \
			+ SimConfig.UNREST_FROM_FAITH * Religion.friction_in(s)
		troubles += (1.0 - minf(troubles, 1.0)) * float(misrule.get(s.controlling_org_id, 0.0))
		troubles -= relief
		# A calamity laid on one place brings it to the brink of rising and no
		# further, the hunger and the fear it brings counted in. Past that only what
		# the place would suffer anyway takes it, or a god could choose which house
		# the crowd pulls down. So for as long as what was called down is still felt
		# in the granary or the streets, and not only while it lies there: whatever
		# else stirs the town up meanwhile, a murder or a lost battle, takes it over
		# the line only where it would have without the call.
		var of_itself := s.unrest - s.stirred
		var called := hardship > 0.0 or hungrier or s.withheld > 0.0 or s.stirred > 0.0
		if called:
			var its_own: float = SimConfig.UNREST_FROM_STARVATION * own_hunger \
				+ SimConfig.UNREST_FROM_MONSTERS * world.global_monster_threat_level \
				+ SimConfig.UNREST_FROM_FAITH * Religion.friction_in(s)
			# Bad rule is its own as well: left out, a calamity would calm a badly
			# ruled town.
			its_own += (1.0 - minf(its_own, 1.0)) * float(misrule.get(s.controlling_org_id, 0.0))
			its_own -= relief
			of_itself = _mood(of_itself, its_own, 0.0, relief)
			troubles = maxf(its_own, minf(troubles + hardship, SimConfig.HARDSHIP_CEILING))
		s.unrest = _mood(s.unrest, troubles, hardship, relief)
		if called:
			s.unrest = maxf(of_itself, minf(s.unrest, SimConfig.HARDSHIP_CEILING))
			s.stirred = s.unrest - of_itself
			if s.stirred < 0.001:
				s.stirred = 0.0

		total_ore += s.local_ore
		total_wood += s.local_wood
		total_food += s.food_stock
		total_pop += s.population
		total_wealth += s.wealth
		unrest_weighted += s.unrest * s.population

	# A place struck while its country was filling would have filled with it.
	for s in fallen:
		s.peak = maxf(s.peak, minf(s.capacity, s.peak * (1.0 + grew / maxf(1.0, growing))))

	world.global_ore = total_ore
	world.global_wood = total_wood
	world.global_food_stock = total_food
	world.global_population = total_pop
	world.global_wealth = total_wealth
	world.global_unrest = unrest_weighted / maxf(1.0, total_pop)

	_step_monsters(mods)
	_expire_disasters(tick)
	world.recent_disaster_pressure = maxf(0.0, world.recent_disaster_pressure * 0.9965)


## A town's unrest a season on, on its way to what its troubles deserve. Quicker only
## the way the calamity or the blessing pulls: a drought does not hurry a rising town
## back to calm.
func _mood(unrest: float, troubles: float, hardship: float, relief: float) -> float:
	var target := clampf(troubles, 0.0, 1.0)
	var pace := SimConfig.UNREST_ADJUST_RATE
	if (hardship > relief and target > unrest) or (relief > hardship and target < unrest):
		pace *= SimConfig.REGIONAL_MOOD_RATE
	return move_toward(unrest, target, pace)


## What each town would have in store by now had nothing ever been called down on one
## place: the same wagons and carts sent out from the stores as they would be, with
## no raid on any road and no field dried up by a call. Empty, and at no cost, where
## nothing of the kind lies on anybody's granary.
func _untouched_stores(tick: int, regions: Dictionary) -> Dictionary:
	var felt := not regions.is_empty()
	for id in world.settlements:
		felt = felt or world.settlements[id].withheld > 0.0
	if not felt:
		return {}
	var as_it_is := {}
	for id in world.settlements:
		var s: SettlementState = world.settlements[id]
		as_it_is[id] = [s.food_stock, s.reach, s.grown]
		s.food_stock += s.withheld
		if regions.has(id):
			s.grown = SimConfig.FOOD_YIELD_PER_CAPITA * world.global_harvest_modifier * s.fertility \
				* Industry.yield_modifier(s.industry, "food") / SimConfig.FOOD_CONSUMPTION_PER_CAPITA
	if Trade.raided(regions):
		Trade.open_the_reach()
	_redistribute_food()
	Trade.carry_bread(tick)
	var out := {}
	for id in world.settlements:
		var s: SettlementState = world.settlements[id]
		out[id] = s.food_stock
		s.food_stock = as_it_is[id][0]
		s.reach = as_it_is[id][1]
		s.grown = as_it_is[id][2]
	return out


## The share of its ground below which a town fills again (see
## SimConfig.CLEARED_SHARE): by how full the country is now, or by how old it is,
## whichever is more.
func _ground_cleared(tick: int) -> float:
	var year := float(tick) / SimConfig.TICKS_PER_YEAR
	var people := 0.0
	var room := 1.0
	for id in world.settlements:
		people += world.settlements[id].population
		room += world.settlements[id].capacity
	return SimConfig.CLEARED_SHARE * clampf(maxf(people / room, (year - SimConfig.CLEARED_FROM_YEAR)
		/ (SimConfig.CLEARED_BY_YEAR - SimConfig.CLEARED_FROM_YEAR)), 0.0, 1.0)


## The share of the most people it ever had below which a town fills again (see
## SimConfig.REMEMBERED_SHARE).
func _ground_remembered() -> float:
	var people := 0.0
	var held := 0.0
	for id in world.settlements:
		people += world.settlements[id].population
		held += world.settlements[id].peak
	return clampf(remap(people / maxf(1.0, held), SimConfig.COUNTRY_STANDS, SimConfig.COUNTRY_STRUCK_DOWN,
		SimConfig.REMEMBERED_SHARE, 1.0), SimConfig.REMEMBERED_SHARE, 1.0)


## Moves food from regions with a surplus to regions running short, keeping some
## back for the effort. Only settlements under the same ruler share, and a
## ruler's wagons use the same roads as everybody's: what reaches a town, and
## what leaves it, is as much as those let through. No place is sent more than a
## share of what it eats, so a valley whose fields fail alone is helped and goes
## hungry all the same, whatever the rest have lying in store.
func _redistribute_food() -> void:
	var by_realm := {}
	for id in world.settlements:
		var s: SettlementState = world.settlements[id]
		s.relief = 0.0
		var realm: StringName = s.controlling_org_id
		if not by_realm.has(realm):
			by_realm[realm] = []
		by_realm[realm].append(s)

	for realm in by_realm:
		var members: Array = by_realm[realm]
		if members.size() < 2:
			continue
		var needy: Array = []
		var donors: Array = []
		var mouths := 0.0
		var buyers := 0
		for s: SettlementState in members:
			# Held against what the place can store. A flat number of seasons is
			# more than a grown town has room for, and then nobody ever gives.
			var wants: float = s.food_wanted() * s.reach
			var spares := s.spare_food() * s.reach
			if wants > 0.0:
				needy.append([s, wants])
				mouths += s.food_use() * s.reach
				buyers += int(not s.feeds_itself())
			elif spares > 0.0:
				donors.append([s, spares])
		if needy.is_empty() or donors.is_empty():
			continue

		var available := 0.0
		var left_over := 0.0
		for d in donors:
			available += d[1]
			left_over += minf(d[1], (d[0] as SettlementState).brims_over() * d[0].reach)
		var wanted := 0.0
		for n in needy:
			wanted += n[1]
		# A realm sends out what its wagons can carry for the mouths that wait, or
		# a set share of what it can spare, whichever is more. The first keeps a
		# mining town alive in an ordinary year and is not enough in a bad one;
		# the second is what a land shrunk by hunger comes to rest on. Where several
		# of its towns live on bought bread it sends that share for each that waits, as
		# far as full granaries have no room for it anyway, or a struck one would go
		# short for the sake of the others.
		var moved: float = minf(minf(available, wanted * SimConfig.FOOD_SHARING_FRACTION),
			maxf(maxf(available * SimConfig.FOOD_RELIEF_SHARE, mouths * SimConfig.FOOD_RELIEF_PER_MOUTH),
			minf(left_over, available * SimConfig.FOOD_RELIEF_SHARE * buyers)))

		var sent := 0.0
		for n in needy:
			var s: SettlementState = n[0]
			var load := minf(moved * (n[1] / wanted),
				s.food_use() * SimConfig.FOOD_RELIEF_MOST * s.reach)
			sent += load
			s.relief = load * SimConfig.FOOD_TRANSPORT_EFFICIENCY
			s.food_stock += s.relief
		for d in donors:
			var s: SettlementState = d[0]
			s.relief = -sent * (d[1] / available)
			s.food_stock += s.relief


func _step_monsters(mods: Dictionary) -> void:
	var m := world.global_monster_population
	var headroom := 1.0 - m / SimConfig.MONSTER_CARRYING_CAPACITY
	var spawn_pressure: float = world.monster_spawn_rate * float(mods.get("monster_spawn", 1.0))
	var growth: float = SimConfig.MONSTER_BASE_GROWTH * spawn_pressure * headroom
	m += m * growth
	m += SimConfig.MONSTER_BASELINE_SPAWN * spawn_pressure * maxf(0.0, headroom)
	m -= world.monster_suppression * SimConfig.MONSTER_CULL_PER_POWER
	m += float(mods.get("monster_influx", 0.0))
	world.global_monster_population = clampf(m, 0.0, SimConfig.MONSTER_CARRYING_CAPACITY * 1.5)

	# Saturating 0..1 threat: monsters matter relative to how many people they menace.
	var defenders := maxf(1.0, world.global_population * 0.08)
	world.global_monster_threat_level = world.global_monster_population \
		/ (world.global_monster_population + defenders)


func _disaster_modifiers(tick: int) -> Dictionary:
	var mods := {}
	var peak := 0.0
	for inst in world.active_disasters:
		if not inst.is_active(tick):
			continue
		var def: DisasterDefinition = ContentRegistry.get_disaster(inst.definition_id)
		if def == null:
			continue
		var intensity := def.intensity_at(inst.progress(tick)) * inst.magnitude
		if inst.target_settlement_id != &"":
			peak = maxf(peak, intensity / maxf(1.0, float(world.settlements.size())))
			_strike_one_place(mods, inst.target_settlement_id, def, intensity)
			continue
		peak = maxf(peak, intensity)
		for key in def.effects:
			var effect := float(def.effects[key]) * intensity
			if key == "monster_influx":
				mods[key] = float(mods.get(key, 0.0)) + effect
			else:
				# Multiplicative modifiers stack, so two droughts are worse than one.
				mods[key] = float(mods.get(key, 1.0)) * (1.0 + effect)
	world.peak_disaster_magnitude = peak
	return mods


const NOWHERE := {}


## Folds a calamity aimed at one settlement into that settlement's own entry of
## `mods.regions`, touching nothing the rest of the world reads. Yields and
## deaths multiply as they do world-wide, never past nothing; what a place feels
## (raid, hardship, relief) does not pile up — two calamities on one valley are
## as bad as the worse of them, or the god could drown it by calling twice.
func _strike_one_place(mods: Dictionary, settlement_id: StringName, def: DisasterDefinition,
		intensity: float) -> void:
	var regions: Dictionary = mods.get_or_add("regions", {})
	var here: Dictionary = regions.get_or_add(settlement_id, {})
	var effects := def.effects_upon_one()
	for key: String in effects:
		var effect := float(effects[key]) * intensity
		match key:
			"raid", "hardship", "relief":
				here[key] = maxf(float(here.get(key, 0.0)), effect)
			"harvest", "ore", "wood", "mortality":
				here[key] = float(here.get(key, 1.0)) * maxf(0.0, 1.0 + effect)


func _expire_disasters(tick: int) -> void:
	var still_active: Array[DisasterInstance] = []
	for inst in world.active_disasters:
		if inst.is_active(tick):
			still_active.append(inst)
	world.active_disasters = still_active


# ------------------------------------------------------------ serialization

func reset() -> void:
	world = WorldState.new()
	organizations.clear()
	people.clear()
	greats.clear()
	doctrines.clear()
	_next_doctrine_seq = 0
	_next_event_seq = 0
	_next_org_seq = 0
	_next_person_seq = 0
	_next_disaster_seq = 0
	_leaving = {}
	_left = {}
	forget_indexes()


func to_dict() -> Dictionary:
	var orgs := {}
	for id in organizations:
		orgs[String(id)] = organizations[id].to_dict()
	var folks := {}
	for id in people:
		folks[String(id)] = people[id].to_dict()
	var out := {
		"world": world.to_dict(),
		"organizations": orgs,
		"people": folks,
		"greats": greats.duplicate(true),
		"doctrines": _doctrines_to_dict(),
		"next_doctrine_seq": _next_doctrine_seq,
		"next_event_seq": _next_event_seq,
		"next_org_seq": _next_org_seq,
		"next_person_seq": _next_person_seq,
		"next_disaster_seq": _next_disaster_seq,
	}
	if not _leaving.is_empty():
		var leaving := {}
		for id in _leaving:
			leaving[String(id)] = (_leaving[id] as Array).map(func(who: StringName) -> String: return String(who))
		out["leaving"] = leaving
	return out


func from_dict(d: Dictionary) -> void:
	world = WorldState.from_dict(d.get("world", {}))
	organizations.clear()
	for id in d.get("organizations", {}):
		organizations[StringName(id)] = Organization.from_dict(d["organizations"][id])
	people.clear()
	for id in d.get("people", {}):
		people[StringName(id)] = NotableIndividual.from_dict(d["people"][id])
	greats.clear()
	for entry in d.get("greats", []):
		if entry is Dictionary:
			greats.append({
				"person_id": String(entry.get("person_id", "")),
				"field": String(entry.get("field", "")),
				"title": String(entry.get("title", "")),
				"text": String(entry.get("text", "")),
				"tick": int(entry.get("tick", 0)),
				"basis": (entry.get("basis", []) as Array).duplicate(),
				"event_id": String(entry.get("event_id", "")),
			})
	_next_event_seq = int(d.get("next_event_seq", 0))
	_next_org_seq = int(d.get("next_org_seq", 0))
	_next_person_seq = int(d.get("next_person_seq", 0))
	_next_disaster_seq = int(d.get("next_disaster_seq", 0))
	# Saved before doctrines existed: none had been written yet.
	doctrines.clear()
	for id in d.get("doctrines", {}):
		doctrines[StringName(id)] = Doctrine.from_dict(d["doctrines"][id])
	_next_doctrine_seq = int(d.get("next_doctrine_seq", doctrines.size()))
	_left = {}
	_leaving = {}
	for id: String in d.get("leaving", {}):
		_leaving[StringName(id)] = (d["leaving"][id] as Array).map(
			func(who: String) -> StringName: return StringName(who))
	forget_indexes()
