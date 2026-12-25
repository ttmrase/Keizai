class_name NotableIndividual
extends Resource

## A named figure worth remembering: a monarch, house head, guild master, or
## faction leader — plus their relatives, so the family tree is complete.
##
## The general populace is never represented here; it stays aggregate in
## SettlementState. Ancestry always terminates: either at an empty parent id or
## at someone flagged `is_founder_generation`.

@export var person_id: StringName = &""
## The given name is the person's own and never changes. The surname is the
## house's, so it changes with the house — on renaming, and when a cadet branch
## takes a name of its own.
@export var given_name: String = ""
@export var family_name: String = ""
@export var sex: String = "f"          # "f" / "m"

## The name in full, with the 氏: "ネシ氏コド・名" — or "ネシ・名" for somebody
## of the house that founded the 氏. Read from the house each time, so a
## renamed house or 氏 renames everyone in it. See HouseNaming.
var full_name: String:
	get:
		return HouseNaming.person_formal_name(self)

## The name without the 氏, "コド・名", for places too narrow for the whole of it.
var short_name: String:
	get:
		return "%s・%s" % [family_name, given_name] if family_name != "" else given_name

@export var birth_tick: int = 0
@export var birth_event_id: StringName = &""
@export var death_tick: int = -1       # -1 = alive
@export var death_event_id: StringName = &""

# --- Genealogy ---
@export var father_id: StringName = &""
@export var mother_id: StringName = &""
@export var spouse_ids: Array[StringName] = []
@export var children_ids: Array[StringName] = []
## Seeded at world generation with no simulated parents. Ancestry walks stop here.
@export var is_founder_generation: bool = false

## Which house this person belongs to. Succession searches heirs within it.
@export var house_org_id: StringName = &""
## The house this person was born into, which never changes. `house_org_id` says
## which household they belong to now — it moves when they marry, when a cadet
## line takes them with it, when another family takes them in — and this says
## whose blood they are. The difference decides who may head a family and who may
## found a cadet line of it: somebody who married in carries the name and cannot
## inherit or take it away, and a daughter who married out and came home widowed
## is still of the blood she was born to.
@export var birth_house_org_id: StringName = &""

## Open-ended traits that bias rule weights (e.g. &"ambitious", &"pious").
@export var personality_tags: Array[StringName] = []

@export var role_history: Array[RoleTenure] = []

## Seats this person has stood down from. Withdrawing from a contest is not the
## same as losing one: a retired claimant keeps their place in the family and may
## still hold office elsewhere, but will not be put forward for this seat again.
@export var retired_from: Array[StringName] = []
## When this person was disinherited, or -1. Being cut off is the harder end of
## the same argument — barred from every seat anywhere, and their line barred
## from the house they were cut out of.
@export var disinherited_tick: int = -1
## Seats this person was turned out of when the order that seated them fell.
## Not the same as standing down: a deposed ruler keeps every claim they had,
## and carries the old regime with them wherever they go next.
@export var deposed_from: Array[StringName] = []
## Where a life ended up after the house around it collapsed — taken in by
## another family, married away, or put out of society altogether. Recorded so
## the chronicle can say what became of somebody rather than losing them.
@export var fate: StringName = &""
@export var fate_tick: int = -1
## The great offices this person held beside a head of state:
## {office, polity, house, start, end}. Written only by GameState.apply.
@export var office_history: Array = []
## What quarrels at court cost this person: {kind, tick, polity, office, by,
## intrigue} — 左遷 (put out of a seat), 降格 (a family's standing cut down),
## 隠居 (made to stand down as head). Written only by GameState.apply.
@export var falls: Array = []
## What this person did when the times came to them — 逸話: {kind, tick, place,
## outcome, what, thing, capital, dead, avenged, event}, `what` being the beast or
## the landmark by name and `avenged` a person it had killed.
## Written only by GameState.apply. See Deeds.
@export var deeds: Array = []


func has_retired_from(org_id: StringName) -> bool:
	return retired_from.has(org_id)


func is_disinherited() -> bool:
	return disinherited_tick >= 0


func was_deposed_from(org_id: StringName) -> bool:
	return deposed_from.has(org_id)


func is_alive() -> bool:
	return death_tick < 0


func age_years(current_tick: int) -> int:
	var end_tick := current_tick if is_alive() else death_tick
	return int((end_tick - birth_tick) / SimConfig.TICKS_PER_YEAR)


func is_adult(current_tick: int) -> bool:
	return age_years(current_tick) >= SimConfig.ADULT_AGE_YEARS


func has_tag(tag: StringName) -> bool:
	return personality_tags.has(tag)


func current_tenure() -> RoleTenure:
	for t in role_history:
		if t.is_current():
			return t
	return null


## The open tenure for one particular body. A person can hold two seats at once —
## a monarch usually also heads their own house — so "the tenure they are
## currently serving" is ambiguous whenever it matters most.
func tenure_in(org_id: StringName) -> RoleTenure:
	for t in role_history:
		if t.org_id == org_id and t.is_current():
			return t
	return null


## Every seat this person still holds. Death ends all of them, not the first one
## the list happens to reach.
func open_tenures() -> Array[RoleTenure]:
	var out: Array[RoleTenure] = []
	for t in role_history:
		if t.is_current():
			out.append(t)
	return out


func ever_held_office() -> bool:
	return not role_history.is_empty()


func to_dict() -> Dictionary:
	var roles: Array = []
	for r in role_history:
		roles.append(r.to_dict())
	var d := {
		"person_id": String(person_id),
		"given_name": given_name,
		"family_name": family_name,
		"sex": sex,
		"birth_tick": birth_tick,
		"birth_event_id": String(birth_event_id),
		"death_tick": death_tick,
		"father_id": String(father_id),
		"mother_id": String(mother_id),
		"spouse_ids": Organization._names_to_strings(spouse_ids),
		"children_ids": Organization._names_to_strings(children_ids),
		"house_org_id": String(house_org_id),
	}
	if death_event_id != &"":
		d["death_event_id"] = String(death_event_id)
	if is_founder_generation:
		d["is_founder_generation"] = true
	if not personality_tags.is_empty():
		d["personality_tags"] = Organization._names_to_strings(personality_tags)
	if not roles.is_empty():
		d["role_history"] = roles
	if not retired_from.is_empty():
		d["retired_from"] = Organization._names_to_strings(retired_from)
	if disinherited_tick >= 0:
		d["disinherited_tick"] = disinherited_tick
	if birth_house_org_id != &"":
		d["birth_house_org_id"] = String(birth_house_org_id)
	if not deposed_from.is_empty():
		d["deposed_from"] = Organization._names_to_strings(deposed_from)
	if fate != &"":
		d["fate"] = String(fate)
		d["fate_tick"] = fate_tick
	if not office_history.is_empty():
		d["office_history"] = office_history.duplicate(true)
	if not falls.is_empty():
		d["falls"] = falls.duplicate(true)
	if not deeds.is_empty():
		d["deeds"] = deeds.duplicate(true)
	return d


static func from_dict(d: Dictionary) -> NotableIndividual:
	var p := NotableIndividual.new()
	p.person_id = StringName(d.get("person_id", ""))
	p.given_name = d.get("given_name", "")
	p.family_name = d.get("family_name", "")
	p.sex = d.get("sex", "f")
	p.birth_tick = int(d.get("birth_tick", 0))
	p.birth_event_id = StringName(d.get("birth_event_id", ""))
	p.death_tick = int(d.get("death_tick", -1))
	p.death_event_id = StringName(d.get("death_event_id", ""))
	p.father_id = StringName(d.get("father_id", ""))
	p.mother_id = StringName(d.get("mother_id", ""))
	p.spouse_ids = Organization._strings_to_names(d.get("spouse_ids", []))
	p.children_ids = Organization._strings_to_names(d.get("children_ids", []))
	p.is_founder_generation = bool(d.get("is_founder_generation", false))
	p.house_org_id = StringName(d.get("house_org_id", ""))
	p.personality_tags = Organization._strings_to_names(d.get("personality_tags", []))
	var roles: Array[RoleTenure] = []
	for r in d.get("role_history", []):
		roles.append(RoleTenure.from_dict(r))
	p.role_history = roles
	p.retired_from = Organization._strings_to_names(d.get("retired_from", []))
	p.disinherited_tick = int(d.get("disinherited_tick", -1))
	p.birth_house_org_id = StringName(d.get("birth_house_org_id", ""))
	p.deposed_from = Organization._strings_to_names(d.get("deposed_from", []))
	p.fate = StringName(d.get("fate", ""))
	p.fate_tick = int(d.get("fate_tick", -1))
	var held: Array = []
	for entry in d.get("office_history", []):
		if entry is Dictionary:
			var copy: Dictionary = entry.duplicate()
			copy["start"] = int(copy.get("start", 0))
			copy["end"] = int(copy.get("end", -1))
			held.append(copy)
	p.office_history = held
	var fell: Array = []
	for entry in d.get("falls", []):
		if entry is Dictionary:
			var copy: Dictionary = entry.duplicate()
			copy["tick"] = int(copy.get("tick", 0))
			fell.append(copy)
	p.falls = fell
	# Saved before there were deeds: nobody had done any.
	for entry in d.get("deeds", []):
		if entry is Dictionary:
			var copy: Dictionary = entry.duplicate()
			copy["tick"] = int(copy.get("tick", 0))
			p.deeds.append(copy)
	return p
