class_name HouseTies
extends RefCounted

## What stands between one family and the others, as blocks for a `DetailSheet`:
## whom it serves and who serves it, whom it likes and dislikes, who has married
## across, what has not been forgiven, and the long stories behind it.
##
## The family's record in 系譜 and the one in 関係 both say these things, and both
## say them from here. A reading: it writes nothing.

## A feeling weaker than this has no name worth listing.
const FELT := 0.2
const SAGAS_SHOWN := 8


static func _house(id: StringName) -> Organization:
	var org := GameState.get_organization(id)
	return org if org != null and org.kind == Organization.OrgKind.HOUSE else null


static func _row(house: Organization, sub: String) -> Dictionary:
	return {"id": house.org_id, "text": house.formal_name(), "sub": sub}


static func _saga_row(from: StringName, other: StringName, text: String, sub: String) -> Dictionary:
	return {"id": other, "text": text, "sub": sub, "focus": {"saga": [from, other]}}


# ---------------------------------------------------------------- 仕える・仕えられる

static func loyalty_line(loyalty: float) -> String:
	return "%s（忠誠%d%%）" % [Retainers.describe_loyalty(loyalty), int(loyalty * 100.0)]


## The house it serves, or the houses that serve it, the least trusted last.
static func service(house: Organization) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not house.is_active():
		return out
	var liege := _house(house.liege_house_id)
	if house.standing == Organization.Standing.RETAINER and liege != null:
		out.append(LineageSource.links_block("仕える先", [_row(liege, loyalty_line(house.loyalty))]))
	var served := Retainers.retainers_of(house.org_id)
	served.sort_custom(func(a: Organization, b: Organization) -> bool:
		return a.loyalty > b.loyalty if a.loyalty != b.loyalty else String(a.org_id) < String(b.org_id))
	if not served.is_empty():
		out.append(LineageSource.links_block("側近家", served.map(
			func(r: Organization) -> Dictionary: return _row(r, loyalty_line(r.loyalty)))))
	return out


# ----------------------------------------------------------------------- 間柄

## Whom it gets on with and whom it does not, the strongest feelings first. Two
## houses need not feel alike: where the other sees it differently, that is said.
static func feelings(house: Organization) -> Array[Dictionary]:
	var warm: Array[Organization] = []
	var cold: Array[Organization] = []
	for other_id: StringName in house.house_relations:
		var other := _house(other_id)
		var value: float = house.house_relations[other_id]
		if other == null or not other.is_active() or absf(value) < FELT:
			continue
		(warm if value > 0.0 else cold).append(other)
	var out: Array[Dictionary] = []
	for side: Array in [["親しい家", warm], ["不仲の家", cold]]:
		var others: Array[Organization] = side[1]
		others.sort_custom(func(a: Organization, b: Organization) -> bool:
			var x := absf(house.house_relations[a.org_id])
			var y := absf(house.house_relations[b.org_id])
			return x > y if x != y else String(a.org_id) < String(b.org_id))
		if not others.is_empty():
			out.append(LineageSource.links_block(side[0], others.map(
				func(other: Organization) -> Dictionary: return _row(other, feeling_line(house, other)))))
	return out


static func feeling_line(house: Organization, other: Organization) -> String:
	var ours := HouseRelations.describe(HouseRelations.relation(house.org_id, other.org_id))
	var theirs := HouseRelations.describe(HouseRelations.relation(other.org_id, house.org_id))
	return ours if ours == theirs else "%s（先方からは%s）" % [ours, theirs]


## Everything a family is to the others now.
static func standing(house: Organization) -> Array[Dictionary]:
	var out := service(house)
	out.append_array(feelings(house))
	var honour := Honours.honour_label(house)
	if honour != "":
		out.append(LineageSource.text_block("王家との間柄", honour))
	if out.is_empty():
		out.append(LineageSource.text_block("", "際立って親しい家も、憎む家もない。"))
	return out


# ----------------------------------------------------------------------- 婚姻

## Who has gone from one house to another by marrying, for as long as either of
## the two lives: the houses tied to it by that, and then the people themselves.
static func marriages(house: Organization) -> Array[Dictionary]:
	# Each of them once, however often they married in the house they went to.
	var partners: Dictionary[StringName, Array] = {}
	for p in GameState.living_people():
		for spouse_id in p.spouse_ids:
			var spouse := GameState.get_person(spouse_id)
			if spouse == null:
				continue
			for both: Array in [[p, spouse], [spouse, p]]:
				var mover: NotableIndividual = both[0]
				var partner: NotableIndividual = both[1]
				if mover.house_org_id != house.org_id and _born_to(mover) != house.org_id:
					continue
				if _went_to(mover, partner):
					var known: Array = partners.get_or_add(mover.person_id, [])
					if not known.has(partner):
						known.append(partner)
	var came: Array[Dictionary] = []
	var went: Array[Dictionary] = []
	# house -> [ties both of whom live, all of them]
	var tied: Dictionary[StringName, Array] = {}
	for id in partners:
		var mover := GameState.get_person(id)
		var inward := mover.house_org_id == house.org_id
		var other := _born_to(mover) if inward else mover.house_org_id
		(came if inward else went).append(_marriage_row(mover, partners[id], other, "より入る" if inward else "へ出る"))
		var count: Array = tied.get_or_add(other, [0, 0])
		count[1] += 1
		if mover.is_alive() and partners[id].any(func(one: NotableIndividual) -> bool: return one.is_alive()):
			count[0] += 1
	var out: Array[Dictionary] = []
	var houses: Array[Organization] = []
	for id: StringName in tied:
		if _house(id) != null and _house(id).is_active():
			houses.append(_house(id))
	houses.sort_custom(func(a: Organization, b: Organization) -> bool:
		return tied[a.org_id] > tied[b.org_id] if tied[a.org_id] != tied[b.org_id] \
			else String(a.org_id) < String(b.org_id))
	if not houses.is_empty():
		out.append(LineageSource.links_block("縁組で結ばれた家", houses.map(func(other: Organization) -> Dictionary:
			var count: Array = tied[other.org_id]
			return _row(other, "%s%s" % ["いま続く縁組%d" % count[0] if count[0] > 0
				else "伴侶に先立たれた縁組%d" % count[1],
				"・" + HouseRelations.describe(HouseRelations.relation(house.org_id, other.org_id))
				if house.is_noble() and other.is_noble() else ""]))))
	for side: Array in [["この家に入った者", came], ["他家へ出た者", went]]:
		var rows: Array[Dictionary] = side[1]
		rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return a["tick"] > b["tick"] if a["tick"] != b["tick"] else String(a["id"]) < String(b["id"]))
		if not rows.is_empty():
			out.append(LineageSource.links_block(side[0], rows))
	if out.is_empty():
		out.append(LineageSource.text_block("", "いま他家と結ばれた縁組はない。"))
	return out


static func _born_to(p: NotableIndividual) -> StringName:
	return p.birth_house_org_id if p.birth_house_org_id != &"" else HouseRelations._birth_house_of(p)


## Whether it was by marrying this partner that somebody came to be of the house
## they are of: they came to it from outside, and the partner did not — or had
## married into it before them.
static func _went_to(mover: NotableIndividual, partner: NotableIndividual) -> bool:
	var into := _house(mover.house_org_id)
	return into != null and _born_to(mover) != &"" and not _belongs(mover, into) \
		and (_belongs(partner, into) or _taken_in_by(mover, partner, into))


## Whether the match itself moved somebody to the house, or to the one it came out
## of since. Read off the record, for a partner who was not born there either.
static func _taken_in_by(mover: NotableIndividual, partner: NotableIndividual, into: Organization) -> bool:
	var wed := _wedding_of(mover, partner)
	if wed == null:
		return false
	var before := Biography._house_before(mover, wed)
	var after := Biography._goes_to(mover, partner, before, Biography._house_before(partner, wed), wed.tick)
	if after == before:
		return false
	var walk := into
	while walk != null:
		if walk.org_id == after:
			return partner.house_org_id == into.org_id
		if not _left_with(mover, walk):
			return false
		walk = _house(walk.parent_org_id)
	return false


static func _left_with(person: NotableIndividual, house: Organization) -> bool:
	var founding := HistoryLog.find_event(house.origin_event_id)
	return founding != null and (founding.subject_person_id == person.person_id
		or (founding.payload.get("moved_person_ids", []) as Array).has(String(person.person_id)))


## Whether somebody is of a house without having married into it: born to it, or
## gone out with it when it branched off. Descent alone does not say so — a
## daughter of the main line may marry into a branch long after the parting.
static func _belongs(person: NotableIndividual, house: Organization) -> bool:
	var born := _born_to(person)
	var walk := house
	var left_with_it := true
	while walk != null and left_with_it:
		if walk.org_id == born:
			return true
		left_with_it = _left_with(person, walk)
		walk = _house(walk.parent_org_id)
	return false


static func _wedding_of(a: NotableIndividual, b: NotableIndividual) -> HistoryEvent:
	for e in LifeIndex.events_of_person(a.person_id):
		if e.event_type == HistoryEvent.EventType.MARRIAGE and (e.subject_person_id == b.person_id
				or e.related_person_ids.has(b.person_id)):
			return e
	return null


static func _wed_at(a: NotableIndividual, b: NotableIndividual) -> int:
	var wed := _wedding_of(a, b)
	return wed.tick if wed != null else -(1 << 40)


## When somebody came to the house they are of behind a partner they had already
## married elsewhere — it branched off, or took the two of them in; -1 if the
## match itself brought them.
static func _followed_at(mover: NotableIndividual, partner: NotableIndividual, wed: int) -> int:
	var into := _house(mover.house_org_id)
	if into == null:
		return -1
	if into.founding_tick > wed:
		return into.founding_tick
	for e in LifeIndex.events_of_person(partner.person_id):
		if e.tick > wed and e.event_type == HistoryEvent.EventType.POWER_TRANSFER and e.subject_org_id == into.org_id \
				and e.subject_person_id == partner.person_id and bool(e.payload.get("shelter", false)):
			return e.tick
	return -1


## One who went, by the marriage that took them there and the year they came to be
## of that house; a later one in the same house is added.
static func _marriage_row(mover: NotableIndividual, partners: Array, other: StringName,
		way: String) -> Dictionary:
	partners.sort_custom(func(a: NotableIndividual, b: NotableIndividual) -> bool:
		var x := _wed_at(mover, a)
		var y := _wed_at(mover, b)
		return x < y if x != y else String(a.person_id) < String(b.person_id))
	var partner: NotableIndividual = partners[0]
	var tick := _wed_at(mover, partner)
	var house := _house(other)
	var said: Array[String] = ["%s%s" % [house.formal_name() if house != null else "絶えた家", way],
		"%sの%s" % [partner.given_name, ChronicleText.kin(mover, partner)]]
	var followed := _followed_at(mover, partner, tick)
	if followed >= 0:
		tick = followed
		said.append("%sに連れ立って移る" % ChronicleText.year(tick))
	elif tick > -(1 << 40):
		said.append(ChronicleText.year(tick))
	if partners.size() > 1:
		said.append("のち%sと再婚" % (partners.back() as NotableIndividual).given_name)
	if not mover.is_alive():
		said.append("故人")
	elif not (partners.back() as NotableIndividual).is_alive():
		said.append("死別")
	return {"id": mover.person_id, "text": mover.full_name, "sub": "・".join(said), "tick": tick}


# ----------------------------------------------------------------------- 遺恨

## Whom it resents and who resents it, each a way into the story between the two;
## the quarrel it is in now, how its quarrels have gone, and who fell in them.
static func grudges(house: Organization) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if house.is_active():
		var quarrel := Intrigue.involving(house.org_id)
		if not quarrel.is_empty():
			var leads := StringName(quarrel["instigator"]) == house.org_id
			var other := _house(StringName(quarrel["target"] if leads else quarrel["instigator"]))
			if other != null:
				out.append(LineageSource.links_block("争っている政争", [{"id": other.org_id,
					"text": "%s%s" % [other.formal_name(), "を狙う" if leads else "に狙われている"],
					"sub": "%sをめぐって" % Intrigue.prize_label(quarrel),
					"focus": {"tab": "incidents", "org": house.org_id}}]))
		var held := _strongest_per(Grudges.held_by(house.org_id), true)
		var against := _strongest_per(Grudges.against(house.org_id), false)
		for side: Array in [["この家が抱く遺恨", held], ["この家に向けられた遺恨", against]]:
			if (side[1] as Array).is_empty():
				continue
			out.append(LineageSource.links_block(side[0], (side[1] as Array).map(
				func(entry: Array) -> Dictionary:
					var other: StringName = entry[1]
					var row := _saga_row(house.org_id, other, _name(other), grudge_line(entry[0], entry[2]))
					row["tall"] = true
					return row)))
		if house.intrigue_won > 0 or house.intrigue_lost > 0:
			out.append(LineageSource.text_block("これまでの政争", "%d勝%d敗" % [house.intrigue_won, house.intrigue_lost]))
	var fallen := falls(house)
	if not fallen.is_empty():
		out.append(LineageSource.links_block("失脚した者", fallen))
	return out


static func _name(house_id: StringName) -> String:
	var house := GameState.get_organization(house_id)
	return house.formal_name() if house != null else "絶えた家"


## "遺恨・464年の家督争いから・2代前から。家長をめぐる争いに敗れた。ほかに1件"
static func grudge_line(g: Dictionary, more := 0) -> String:
	var said: Array[String] = [Grudges.depth_label(Grudges.strength_of(g)), Grudges.why_label(g)]
	var generations := int(g.get("generations", 0))
	if generations > 0:
		said.append("%d代越し" % generations)
	var out := "・".join(said)
	if String(g.get("why", "")) != "":
		out += "。" + String(g["why"])
	return out + ("。ほかに%d件" % more if more > 0 else "")


## One entry a family: [the strongest grudge, whose, how many older ones lie under it].
static func _strongest_per(list: Array[Dictionary], by_target: bool) -> Array:
	var seen := {}
	var out: Array = []
	for g in list:
		var other := StringName(g["target"]) if by_target else Grudges.holder_of(g)
		if seen.has(other):
			out[int(seen[other])][2] += 1
			continue
		seen[other] = out.size()
		out.append([g, other, 0])
	return out


## 降格・左遷: what quarrels at court have cost a family's people, newest first.
static func falls(house: Organization) -> Array[Dictionary]:
	var entries: Array = []
	for person in GameState.house_members(house.org_id, false):
		for f: Dictionary in person.falls:
			entries.append([int(f.get("tick", 0)), person, f])
	entries.sort_custom(func(x: Array, y: Array) -> bool:
		return x[0] > y[0] if x[0] != y[0] else String(x[1].person_id) < String(y[1].person_id))
	var out: Array[Dictionary] = []
	for entry: Array in entries.slice(0, 6):
		var who: NotableIndividual = entry[1]
		out.append({"id": who.person_id, "text": who.full_name, "tall": true,
			"sub": OrganizationLineageSource.fall_text(who, entry[2], false)})
	return out


# ----------------------------------------------------------------------- 因縁

## The stories longer than one blow that it has a part in.
static func sagas(house: Organization) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for saga in Sagas.of_house(house.org_id, SAGAS_SHOWN):
		var other: StringName = saga["b"] if saga["a"] == house.org_id else saga["a"]
		rows.append(_saga_row(house.org_id, other, saga["title"], saga_line(saga)))
	if rows.is_empty():
		return [LineageSource.text_block("", "世代をまたぐほどの争いは、まだどの家ともない。")]
	return [LineageSource.links_block("", rows)]


## Whether there is still something between the two, or it is a story that is over.
static func still_burns(saga: Dictionary) -> bool:
	return saga["ending"] == ""


## "遺恨・出来事5・最後は617年のナブの変": how hot a saga is, how long, and the last
## thing in it.
static func saga_line(saga: Dictionary) -> String:
	var beats: Array[Dictionary] = saga["beats"]
	var burning := float(saga["heat"])
	var last: Dictionary = beats[-1]
	return "%s・出来事%d・最後は%sの%s" % [
		"終わった因縁" if not still_burns(saga) else (
			Grudges.depth_label(burning) if burning > 0.0 else "いま争っている"), beats.size(),
		ChronicleText.year(last["tick"]),
		last["name"] if last["name"] != "" else String(last["label"]).get_slice("　", 0)]
