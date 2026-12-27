class_name Organization
extends Resource

## A guild, house, faction, or political system.
##
## All four kinds share one class rather than using subclasses. The design calls
## for uniform handling — the same lineage walk, the same PowerCalculator, the
## same schism rules apply to every kind — and the kind-specific fields are few
## enough that a `kind` discriminator serves that better than four subclasses
## would (GDScript also cannot have a base class construct its own subclasses
## without a cyclic class_name dependency).
##
## `parent_org_id` is the traceability chain: exactly one organization per kind
## has an empty parent, and every other organization reaches it by walking up.

enum OrgKind { GUILD, HOUSE, FACTION, POLITICAL_SYSTEM, RELIGION }

const KIND_NAMES := {
	OrgKind.GUILD: "GUILD",
	OrgKind.HOUSE: "HOUSE",
	OrgKind.FACTION: "FACTION",
	OrgKind.POLITICAL_SYSTEM: "POLITICAL_SYSTEM",
	OrgKind.RELIGION: "RELIGION",
}

## Where a family stands in the order of society. The gap between the two upper
## ranks is the interesting one: a retainer family is not of the people any more
## and not of the nobility yet, which is the whole reason it has something to
## want.
enum Standing { COMMONER, RETAINER, NOBLE }

const STANDING_NAMES := {
	Standing.COMMONER: "COMMONER",
	Standing.RETAINER: "RETAINER",
	Standing.NOBLE: "NOBLE",
}

const STANDING_LABELS := {
	Standing.COMMONER: "平民",
	Standing.RETAINER: "側近家",
	Standing.NOBLE: "貴族",
}

@export var org_id: StringName = &""
@export var kind: OrgKind = OrgKind.GUILD
## Selects the PowerProfile and naming word bank. Adding an archetype is a data
## change, never an engine change.
@export var archetype_id: StringName = &""
@export var display_name: String = ""
@export var description: String = ""

# --- Lineage ---
@export var parent_org_id: StringName = &""
@export var origin_event_id: StringName = &""
@export var founding_tick: int = 0
@export var branch_depth: int = 0
@export var child_org_ids: Array[StringName] = []
@export var dissolved_tick: int = -1:
	set(value):
		dissolved_tick = value
		endings += 1
## Moves whenever any organization ends, so that whoever keeps a list of the living
## ones knows to make it again without asking each of them every time.
static var endings := 0

# --- Leadership and membership ---
@export var leader_person_id: StringName = &""
@export var leadership_title: String = "Head"
@export var member_count: int = 0
@export var resources: Dictionary[StringName, float] = {}

# --- Cached, recomputed each power epoch; never event-sourced ---
@export var power_score: float = 0.0
@export var power_drivers: Dictionary[StringName, float] = {}

## rule_id -> tick it last fired for this organization (cooldown bookkeeping).
@export var last_fired_tick: Dictionary[StringName, int] = {}

@export var ideology: PoliticalSystemAxes
## What this organization believed when it was founded. Drift rules compare
## against this rather than a time series, so "it is no longer what it was" is
## answerable without storing history per axis.
@export var ideology_baseline: PoliticalSystemAxes

# --- Kind-specific ---
@export var trade_specialty: StringName = &""                  # GUILD
@export var dynasty_seat_settlement_id: StringName = &""       # HOUSE
@export var succession_rule_id: StringName = &""               # HOUSE
@export var cause_tags: Array[StringName] = []                 # FACTION
@export var governs_settlement_ids: Array[StringName] = []     # POLITICAL_SYSTEM
@export var legitimacy: float = 0.7                            # POLITICAL_SYSTEM
## HOUSE: standing with each other house, -1 (feud) .. +1 (alliance). Driven by
## marriage ties, shared or contested guilds, and how far apart their ideals are.
@export var house_relations: Dictionary[StringName, float] = {}
## HOUSE: settlements this house holds locally, independent of who reigns above.
@export var held_settlement_ids: Array[StringName] = []
## HOUSE: 家格 — the tier of the peerage this family stands at, 0 (男爵) to 4
## (公爵). Derived from land, standing and the crown each epoch; how much it is
## worth depends entirely on who is asking. See HouseRank.
@export var rank_tier: int = 0
## HOUSE: the standing that rank was last read against (see HouseRank.grounds_of),
## kept because families are ranked one at a time and each is weighed against the
## others as they last stood. Cached.
@export var dignity: float = 0.0
## GUILD/FACTION: which houses and guilds actually stand behind this body, and
## how firmly (org_id -> 0..1). This is what makes a faction more than a mood.
@export var support_base: Dictionary[StringName, float] = {}
## POLITICAL_SYSTEM: how the chamber divides between factions (org_id -> seats).
@export var faction_seats: Dictionary[StringName, int] = {}
@export var seat_total: int = 0
## GUILD/FACTION: the house that has come to own this body's leadership, if one
## has. A guild whose masters keep coming from the same family has been captured
## by it, whatever its charter says.
@export var patron_house_id: StringName = &""
## HOUSE: where this family stands, and whom it serves if it stands below the
## nobility. A retainer house is bound to one noble house and can rise by
## outliving it, out-marrying it, or turning on it.
@export var standing: Standing = Standing.NOBLE
@export var liege_house_id: StringName = &""
## HOUSE: how a retainer family currently feels about the house it serves, 0..1.
## Read off marriages, land and how the liege has treated it, not accumulated.
@export var loyalty: float = 0.75
## HOUSE (retainer): standing earned in the liege's own quarrels. Backing the
## claimant who wins is how a family in service gets anywhere; backing the one
## who loses is how it gets put back down. Decays toward nothing, so a favour
## three generations old is not a rank.
@export var favour: float = 0.0

## HOUSE — standing the crown has conferred or taken away. The peerage is still
## read off what a family actually holds, so an honour moves a house up the order
## of precedence rather than pinning it there: one the crown favours and which
## then loses everything slides back down regardless. Decays, because a favour
## two reigns old is a story rather than a claim.
@export var honour: float = 0.0
## HOUSE: what kind of family this is — priests, soldiers, courtiers, scholars.
## Shapes what it is good at and what it tends to produce.
@export var character_id: StringName = &""
## HOUSE/SETTLEMENT-facing: the faith this family keeps.
@export var faith_id: StringName = &""
## POLITICAL_SYSTEM: the form of government currently derived from the balance
## between houses, guilds and factions. Recomputed each power epoch.
@export var polity_form_id: StringName = &""
## HOUSE: 氏 — the founding great house this family's line comes out of. Only the
## houses that held a region when the world began found a 氏, and theirs is
## their own id; every other family carries the 氏 of the house it split from,
## for good. Unlike `parent_org_id` this is not the lineage tree (which has one
## root per kind): it is the name a family goes by, so that where a house came
## from is written on it. See HouseNaming.
@export var uji_id: StringName = &""
## GUILD/FACTION/RELIGION: what the last war did to this body — the side it
## backed won or lost, or a war that swelled it is over. Feeds its power score
## as one more driver and fades over a couple of generations. Cached.
@export var fortune: float = 0.0
## What the current head's time in the seat has seen so far — the lowest the
## state's standing fell, the people it started with, the worst the monsters
## got — so that when the seat changes hands, history can say what the reign
## amounted to. Cached, read by Greatness; reset with each new head.
@export var reign_marks: Dictionary = {}
## POLITICAL_SYSTEM: the seats beside its head, office key -> {person, house,
## since, ...}. Written only by GameState.apply from OFFICE events. See Offices.
@export var offices: Dictionary = {}
## POLITICAL_SYSTEM: offices that have become one family's by right (家職),
## office key -> house id.
@export var hereditary_offices: Dictionary = {}
## POLITICAL_SYSTEM: the houses that have held each office most recently, newest
## last (office key -> [house ids]), for telling when a seat has become a family's.
@export var office_lines: Dictionary = {}
## POLITICAL_SYSTEM (hereditary): the houses named to take the crown if the
## royal line fails (跡目家), first in line first.
@export var heir_houses: Array[StringName] = []
## HOUSE: what its people won and lost commanding in wars:
## {war_id, office, result, tick}. And the deeds they did: {deed, result, tick,
## event_id}, see Deeds. Written only by apply.
@export var merits: Array = []
## HOUSE: the marks against its name — attainder, a fall from office, a lost
## war's command: {kind, tick, weight, event_id}. Written only by apply.
@export var blemishes: Array = []
## HOUSE (founder of a 氏): the house currently chief among that 氏 (氏の長者).
@export var uji_chief_id: StringName = &""
## HOUSE: how its quarrels at court have gone — won, lost, and when it was last
## caught up in one. What the other houses remember of it. Written only by apply.
@export var intrigue_won: int = 0
@export var intrigue_lost: int = 0
@export var last_intrigue_tick: int = -1
## POLITICAL_SYSTEM: the doctrine held as the state's creed (国是). FACTION: the
## one it marches under (綱領). Written only by apply. See Doctrines.
@export var doctrine_id: StringName = &""


func kind_name() -> String:
	return KIND_NAMES.get(kind, "UNKNOWN")


func standing_label() -> String:
	return STANDING_LABELS.get(standing, "")


func is_noble() -> bool:
	return kind == OrgKind.HOUSE and standing == Standing.NOBLE


## The name this organization is known by in full: for a house, its 氏 and
## its own name (ネシ氏コド家), or just its name if it founded the 氏 (ネシ家).
func formal_name() -> String:
	if kind == OrgKind.HOUSE:
		return HouseNaming.house_label(self)
	return display_name


## The short name for narrow places: a house's own name without its 氏.
func short_name() -> String:
	return display_name


func is_root() -> bool:
	return parent_org_id == &""


func is_active() -> bool:
	return dissolved_tick < 0


func to_dict() -> Dictionary:
	var d := {
		"org_id": String(org_id),
		"kind": kind_name(),
		"archetype_id": String(archetype_id),
		"display_name": display_name,
		"description": description,
		"parent_org_id": String(parent_org_id),
		"origin_event_id": String(origin_event_id),
		"founding_tick": founding_tick,
		"branch_depth": branch_depth,
		"child_org_ids": _names_to_strings(child_org_ids),
		"dissolved_tick": dissolved_tick,
		"leader_person_id": String(leader_person_id),
		"leadership_title": leadership_title,
		"member_count": member_count,
		"resources": _name_keyed_to_strings(resources),
		"power_score": power_score,
		"power_drivers": _name_keyed_to_strings(power_drivers),
		"last_fired_tick": _name_keyed_to_strings(last_fired_tick),
		"legitimacy": legitimacy,
	}
	if ideology != null:
		d["ideology"] = ideology.to_dict()
	if ideology_baseline != null:
		d["ideology_baseline"] = ideology_baseline.to_dict()
	if trade_specialty != &"":
		d["trade_specialty"] = String(trade_specialty)
	if dynasty_seat_settlement_id != &"":
		d["dynasty_seat_settlement_id"] = String(dynasty_seat_settlement_id)
	if succession_rule_id != &"":
		d["succession_rule_id"] = String(succession_rule_id)
	if not cause_tags.is_empty():
		d["cause_tags"] = _names_to_strings(cause_tags)
	if not governs_settlement_ids.is_empty():
		d["governs_settlement_ids"] = _names_to_strings(governs_settlement_ids)
	if not house_relations.is_empty():
		d["house_relations"] = _name_keyed_to_strings(house_relations)
	if not held_settlement_ids.is_empty():
		d["held_settlement_ids"] = _names_to_strings(held_settlement_ids)
	if polity_form_id != &"":
		d["polity_form_id"] = String(polity_form_id)
	if rank_tier != 0:
		d["rank_tier"] = rank_tier
	if not is_zero_approx(dignity):
		d["dignity"] = dignity
	if not support_base.is_empty():
		d["support_base"] = _name_keyed_to_strings(support_base)
	if not faction_seats.is_empty():
		d["faction_seats"] = _name_keyed_to_strings(faction_seats)
	if seat_total != 0:
		d["seat_total"] = seat_total
	if patron_house_id != &"":
		d["patron_house_id"] = String(patron_house_id)
	if standing != Standing.NOBLE:
		d["standing"] = STANDING_NAMES[standing]
	if liege_house_id != &"":
		d["liege_house_id"] = String(liege_house_id)
	if uji_id != &"":
		d["uji_id"] = String(uji_id)
	if character_id != &"":
		d["character_id"] = String(character_id)
	if faith_id != &"":
		d["faith_id"] = String(faith_id)
	d["loyalty"] = loyalty
	if not is_zero_approx(favour):
		d["favour"] = favour
	if not is_zero_approx(honour):
		d["honour"] = honour
	if not is_zero_approx(fortune):
		d["fortune"] = fortune
	if not reign_marks.is_empty():
		d["reign_marks"] = reign_marks.duplicate(true)
	if not offices.is_empty():
		d["offices"] = offices.duplicate(true)
	if not hereditary_offices.is_empty():
		d["hereditary_offices"] = hereditary_offices.duplicate()
	if not office_lines.is_empty():
		d["office_lines"] = office_lines.duplicate(true)
	if not heir_houses.is_empty():
		d["heir_houses"] = _names_to_strings(heir_houses)
	if not merits.is_empty():
		d["merits"] = merits.duplicate(true)
	if not blemishes.is_empty():
		d["blemishes"] = blemishes.duplicate(true)
	if uji_chief_id != &"":
		d["uji_chief_id"] = String(uji_chief_id)
	if doctrine_id != &"":
		d["doctrine_id"] = String(doctrine_id)
	if intrigue_won > 0 or intrigue_lost > 0 or last_intrigue_tick >= 0:
		d["intrigue"] = [intrigue_won, intrigue_lost, last_intrigue_tick]
	return d


static func from_dict(d: Dictionary) -> Organization:
	var o := Organization.new()
	o.org_id = StringName(d.get("org_id", ""))
	o.kind = _kind_from_name(d.get("kind", "GUILD"))
	o.archetype_id = StringName(d.get("archetype_id", ""))
	o.display_name = d.get("display_name", "")
	o.description = d.get("description", "")
	o.parent_org_id = StringName(d.get("parent_org_id", ""))
	o.origin_event_id = StringName(d.get("origin_event_id", ""))
	o.founding_tick = int(d.get("founding_tick", 0))
	o.branch_depth = int(d.get("branch_depth", 0))
	o.child_org_ids = _strings_to_names(d.get("child_org_ids", []))
	o.dissolved_tick = int(d.get("dissolved_tick", -1))
	o.leader_person_id = StringName(d.get("leader_person_id", ""))
	o.leadership_title = d.get("leadership_title", "Head")
	o.member_count = int(d.get("member_count", 0))
	var res: Dictionary[StringName, float] = {}
	for k in d.get("resources", {}):
		res[StringName(k)] = float(d["resources"][k])
	o.resources = res
	o.power_score = float(d.get("power_score", 0.0))
	var drivers: Dictionary[StringName, float] = {}
	for k in d.get("power_drivers", {}):
		drivers[StringName(k)] = float(d["power_drivers"][k])
	o.power_drivers = drivers
	var fired: Dictionary[StringName, int] = {}
	for k in d.get("last_fired_tick", {}):
		fired[StringName(k)] = int(d["last_fired_tick"][k])
	o.last_fired_tick = fired
	if d.has("ideology"):
		o.ideology = PoliticalSystemAxes.from_dict(d["ideology"])
	if d.has("ideology_baseline"):
		o.ideology_baseline = PoliticalSystemAxes.from_dict(d["ideology_baseline"])
	o.trade_specialty = StringName(d.get("trade_specialty", ""))
	o.dynasty_seat_settlement_id = StringName(d.get("dynasty_seat_settlement_id", ""))
	o.succession_rule_id = StringName(d.get("succession_rule_id", ""))
	o.cause_tags = _strings_to_names(d.get("cause_tags", []))
	o.governs_settlement_ids = _strings_to_names(d.get("governs_settlement_ids", []))
	o.legitimacy = float(d.get("legitimacy", 0.7))
	var relations: Dictionary[StringName, float] = {}
	for k in d.get("house_relations", {}):
		relations[StringName(k)] = float(d["house_relations"][k])
	o.house_relations = relations
	o.held_settlement_ids = _strings_to_names(d.get("held_settlement_ids", []))
	o.polity_form_id = StringName(d.get("polity_form_id", ""))
	o.rank_tier = int(d.get("rank_tier", 0))
	o.dignity = float(d.get("dignity", 0.0))
	var support: Dictionary[StringName, float] = {}
	for k in d.get("support_base", {}):
		support[StringName(k)] = float(d["support_base"][k])
	o.support_base = support
	var seats: Dictionary[StringName, int] = {}
	for k in d.get("faction_seats", {}):
		seats[StringName(k)] = int(d["faction_seats"][k])
	o.faction_seats = seats
	o.seat_total = int(d.get("seat_total", 0))
	o.patron_house_id = StringName(d.get("patron_house_id", ""))
	o.standing = _standing_from_name(d.get("standing", "NOBLE"))
	o.liege_house_id = StringName(d.get("liege_house_id", ""))
	o.uji_id = StringName(d.get("uji_id", ""))
	o.character_id = StringName(d.get("character_id", ""))
	o.faith_id = StringName(d.get("faith_id", ""))
	o.loyalty = float(d.get("loyalty", 0.75))
	o.favour = float(d.get("favour", 0.0))
	o.honour = float(d.get("honour", 0.0))
	o.fortune = float(d.get("fortune", 0.0))
	o.reign_marks = (d.get("reign_marks", {}) as Dictionary).duplicate()
	o.offices = _numbers_settled((d.get("offices", {}) as Dictionary).duplicate(true))
	o.hereditary_offices = (d.get("hereditary_offices", {}) as Dictionary).duplicate()
	o.office_lines = (d.get("office_lines", {}) as Dictionary).duplicate(true)
	o.heir_houses = _strings_to_names(d.get("heir_houses", []))
	o.merits = _numbers_settled_list((d.get("merits", []) as Array).duplicate(true))
	o.blemishes = _numbers_settled_list((d.get("blemishes", []) as Array).duplicate(true))
	o.uji_chief_id = StringName(d.get("uji_chief_id", ""))
	o.doctrine_id = StringName(d.get("doctrine_id", ""))
	var quarrels: Array = d.get("intrigue", [0, 0, -1])
	if quarrels.size() >= 3:
		o.intrigue_won = int(quarrels[0])
		o.intrigue_lost = int(quarrels[1])
		o.last_intrigue_tick = int(quarrels[2])
	return o


## JSON gives every number back as a float; the ticks in these records are
## compared as ints, so they are put back.
static func _numbers_settled(d: Dictionary) -> Dictionary:
	for key in d:
		if d[key] is Dictionary:
			var entry: Dictionary = d[key]
			for field in ["since", "tick"]:
				if entry.has(field):
					entry[field] = int(entry[field])
	return d


static func _numbers_settled_list(list: Array) -> Array:
	for entry in list:
		if entry is Dictionary and entry.has("tick"):
			entry["tick"] = int(entry["tick"])
	return list


static func _standing_from_name(n: String) -> Standing:
	for k in STANDING_NAMES:
		if STANDING_NAMES[k] == n:
			return k
	return Standing.NOBLE


static func _kind_from_name(n: String) -> OrgKind:
	for k in KIND_NAMES:
		if KIND_NAMES[k] == n:
			return k
	return OrgKind.GUILD


static func _names_to_strings(arr: Array) -> Array:
	var out: Array = []
	for v in arr:
		out.append(String(v))
	return out


static func _strings_to_names(arr: Array) -> Array[StringName]:
	var out: Array[StringName] = []
	for v in arr:
		out.append(StringName(v))
	return out


static func _name_keyed_to_strings(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		out[String(k)] = d[k]
	return out
