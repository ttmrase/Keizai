class_name OrganizationLineageSource
extends LineageSource

## How every institution descends from the one its kind began with.
##
## Which kinds are drawn is set by whoever is using it, because the families and
## everything else do not belong on the same screen. Eight houses with three
## retainer families each, branching for four centuries, is most of the tree and
## crowds the guilds, factions and faiths down to a corner of it — so the view
## keeps two of these: one rooted at the institutions, one rooted at the houses.

## The kinds this instance draws, rooted at the first of each.
var root_kinds: Array[int] = [
	Organization.OrgKind.POLITICAL_SYSTEM,
	Organization.OrgKind.GUILD,
	Organization.OrgKind.FACTION,
	Organization.OrgKind.RELIGION,
]


## When set, only the families of this 氏 are drawn, hanging from the house it
## is named for.
var uji_filter: StringName = &""


func roots() -> Array[StringName]:
	var out: Array[StringName] = []
	if uji_filter != &"" and GameState.get_organization(uji_filter) != null:
		out.append(uji_filter)
		return out
	for kind in root_kinds:
		var root := GameState.root_of_kind(kind)
		if root != null:
			out.append(root.org_id)
	return out


## Three retainer families under each of eight houses is most of the tree and
## almost none of the interest: they hold nothing, and the tree they crowd out is
## the one showing where the guilds, factions and faiths came from. Off by
## default, one tap away, and a retainer house that rises to the nobility appears
## in the ordinary view the moment it does.
var include_retainers := false


func children(id: StringName) -> Array[StringName]:
	var org := GameState.get_organization(id)
	if org == null:
		return []
	var out: Array[StringName] = []
	var seen := {id: true}
	_gather_children(org, out, seen)
	return out


## A family left off the chart passes its own branches up to the nearest one that
## is on it. Dropped along with it, a house that had risen from service was
## nowhere to be found, though it might be the strongest in the world.
func _gather_children(org: Organization, out: Array[StringName], seen: Dictionary) -> void:
	for child_id in org.child_org_ids:
		var child := GameState.get_organization(child_id)
		if child == null or seen.has(child_id):
			continue
		seen[child_id] = true
		if shows(child):
			out.append(child_id)
		else:
			_gather_children(child, out, seen)


## Whether a body has a card of its own as the chart is set now.
func shows(org: Organization) -> bool:
	if uji_filter != &"":
		return org.uji_id == uji_filter
	return include_retainers or org.standing != Organization.Standing.RETAINER


func parents(id: StringName) -> Array[StringName]:
	var org := GameState.get_organization(id)
	var seen := {id: true}
	while org != null and org.parent_org_id != &"" and not seen.has(org.parent_org_id):
		seen[org.parent_org_id] = true
		var parent := GameState.get_organization(org.parent_org_id)
		# The first of its kind is the root of the whole chart whatever it is.
		if parent != null and (shows(parent)
				or (uji_filter == &"" and parent.parent_org_id == &"")):
			return [parent.org_id]
		org = parent
	return []


func label(id: StringName) -> String:
	var org := GameState.get_organization(id)
	return org.display_name if org != null else String(id)


## A family's 氏, small, before its own name — unless it is the house the 氏
## is named for, whose name already says it.
func overline(id: StringName) -> String:
	var org := GameState.get_organization(id)
	if org == null or org.kind != Organization.OrgKind.HOUSE or HouseNaming.founded_uji(org):
		return ""
	return HouseNaming.uji_label(org.uji_id)


func title(id: StringName) -> String:
	var org := GameState.get_organization(id)
	return org.formal_name() if org != null else String(id)


## What fits beside a shield and a fold button: how high it stands and how
## strong it is. A family holding an office says so by the seal in its corner.
func sublabel(id: StringName) -> String:
	var org := GameState.get_organization(id)
	if org == null:
		return ""
	if not org.is_active():
		return "%s〜%s・絶" % [ChronicleText.year_short(org.founding_tick), ChronicleText.year_short(org.dissolved_tick)]
	if org.kind == Organization.OrgKind.HOUSE:
		return "%s・力%d" % [HouseRank.title_of_house(org) if HouseRank.title_of_house(org) != "" else "無位",
			int(org.power_score)]
	return "%d名・力%d" % [org.member_count, int(org.power_score)]


func badge(id: StringName) -> StringName:
	var org := GameState.get_organization(id)
	return &"seal" if org != null and org.kind == Organization.OrgKind.HOUSE and org.is_active() \
		and not Offices.held_by(id).is_empty() else &""


## The trees of the institutions stand one under another, and each says what it
## is a tree of.
func root_heading(id: StringName) -> String:
	var org := GameState.get_organization(id)
	return Palette.kind_label(org.kind) if org != null and root_kinds.size() > 1 else ""


func colour(id: StringName) -> Color:
	var org := GameState.get_organization(id)
	return Heraldry.of_org(org) if org != null else Palette.TEXT_MUTED


func is_faded(id: StringName) -> bool:
	var org := GameState.get_organization(id)
	return org != null and not org.is_active()


## A family is drawn with its arms, so kin read as kin by the device they share.
func crest(id: StringName) -> StringName:
	var org := GameState.get_organization(id)
	return id if org != null and org.kind == Organization.OrgKind.HOUSE else &""


func exists(id: StringName) -> bool:
	return GameState.get_organization(id) != null


## "子爵・執政補佐の家・21名　力62（全国3位）", or how long it lasted.
func standing(id: StringName) -> String:
	var org := GameState.get_organization(id)
	if org == null:
		return ""
	if not org.is_active():
		var years := int((org.dissolved_tick - org.founding_tick) / SimConfig.TICKS_PER_YEAR)
		return "%s・%s〜%s・%d年で絶える" % [Palette.kind_label(org.kind), ChronicleText.year_short(org.founding_tick),
			ChronicleText.year_short(org.dissolved_tick), years]
	var parts: Array[String] = []
	if org.kind == Organization.OrgKind.HOUSE:
		parts.append(HouseRank.title_of_house(org) if HouseRank.title_of_house(org) != "" else "無位の家")
		var held := Offices.held_by(org.org_id)
		if not held.is_empty():
			parts.append(ChronicleText.office(held[0]["key"], held[0]["polity"]))
	else:
		parts.append(Palette.kind_label(org.kind))
	parts.append("%d名" % org.member_count)
	var stronger := 1
	for other in GameState.organizations_of_kind(org.kind):
		if other.power_score > org.power_score:
			stronger += 1
	parts.append("力%d（%s%d位）" % [int(org.power_score), "諸家で" if org.kind == Organization.OrgKind.HOUSE else "",
		stronger])
	return "・".join(parts)


## The faces that belong to a body: whoever leads it, those who hold its
## offices, and for a family its living members, the eldest first.
func kin(id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var org := GameState.get_organization(id)
	if org == null:
		return out
	var seen := {}
	var head := GameState.get_current_leader(id)
	if head != null:
		out.append({"id": head.person_id, "caption": org.leadership_title})
		seen[head.person_id] = true
	for key: String in org.offices:
		var holder := StringName(org.offices[key].get("person", ""))
		if GameState.get_person(holder) != null and not seen.has(holder):
			seen[holder] = true
			out.append({"id": holder, "caption": ChronicleText.office(key, org)})
	if org.kind == Organization.OrgKind.HOUSE:
		var living := GameState.house_members(id)
		living.sort_custom(func(a: NotableIndividual, b: NotableIndividual) -> bool:
			return a.birth_tick < b.birth_tick if a.birth_tick != b.birth_tick else String(a.person_id) < String(b.person_id))
		for p in living:
			if not seen.has(p.person_id):
				var tie := ChronicleText.kin(p, head) if head != null else ""
				out.append({"id": p.person_id, "caption": tie if tie != "" else "%d歳" % p.age_years(SimClock.current_tick)})
	if out.is_empty():
		var roll := GameState.leader_roll(id)
		for i in range(roll.size() - 1, maxi(-1, roll.size() - 9), -1):
			var p: NotableIndividual = roll[i]["person"]
			if not seen.has(p.person_id):
				seen[p.person_id] = true
				out.append({"id": p.person_id, "caption": (roll[i]["tenure"] as RoleTenure).title})
	return out.slice(0, 24)


func sections(id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var org := GameState.get_organization(id)
	if org == null:
		return out
	var house := org.kind == Organization.OrgKind.HOUSE
	if house:
		add_section(out, &"life", "伝", func() -> Array: return Biography.of_house(id).map(
			func(part: Dictionary) -> Dictionary:
				return {"kind": "prose", "heading": part["heading"], "text": part["text"]}))
	add_section(out, &"about", "概要", _about_house(org) if house else _about_body(org))
	add_section(out, &"career", "経歴", func() -> Array: return _career(org))
	if house:
		add_section(out, &"rank", "家格の根拠", _rank_blocks(org))
		add_section(out, &"grudges", "遺恨", _grudge_blocks(org))
	return out


func _body_link(id: StringName, sub: String) -> Dictionary:
	var org := GameState.get_organization(id)
	return {"id": id, "text": org.formal_name() if org != null else "絶えた家", "sub": sub}


func _about_house(org: Organization) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var parent := GameState.get_organization(org.parent_org_id)
	out.append(text_block("興り", "%s%s" % [ChronicleText.year(org.founding_tick),
		"（建国の家）" if HouseNaming.founded_uji(org) else
			("" if parent == null else "・%sより分派" % parent.formal_name())]))
	_add_why_it_branched(org, out)
	var bonds: Array[Dictionary] = []
	if parent != null and org.founding_tick > 0:
		bonds.append(_body_link(parent.org_id, "本家"))
	if org.is_active():
		var liege := GameState.get_organization(org.liege_house_id)
		if org.standing == Organization.Standing.RETAINER and liege != null:
			bonds.append(_body_link(liege.org_id, "仕える先・%s" % Retainers.describe_loyalty(org.loyalty)))
		for r in Retainers.retainers_of(org.org_id):
			bonds.append(_body_link(r.org_id, "側近家・%s" % Retainers.describe_loyalty(r.loyalty)))
	if not bonds.is_empty():
		out.append(links_block("主家と家臣", bonds))
	var places: Array[String] = []
	for settlement_id in org.held_settlement_ids:
		var s: SettlementState = GameState.world.settlements.get(settlement_id)
		if s != null:
			places.append(s.display_name)
	if not places.is_empty():
		out.append(text_block("所領", "、".join(places)))
	var seats: Array[String] = []
	for seat in GameState.offices_of_house(org.org_id):
		seats.append("%s%s（%s）" % [(seat["org"] as Organization).formal_name(), seat["title"],
			(seat["person"] as NotableIndividual).given_name])
	if not seats.is_empty():
		out.append(text_block("現任の役", "、".join(seats)))
	var ways: Array[String] = []
	if org.character_id != &"":
		ways.append(HouseCharacter.label(org.character_id))
	if org.ideology != null:
		ways.append(PoliticalSystemGenerator.ideology_summary(org.ideology))
	if not ways.is_empty():
		out.append(text_block("家風", "・".join(ways)))
	var faith := GameState.get_organization(org.faith_id)
	if faith != null:
		out.append(text_block("信仰", faith.display_name))
	if org.is_active():
		var leaning := Doctrines.sympathy_of(org)
		if leaning != null:
			out.append(links_block("共感する思想", [{"id": leaning.doctrine_id, "text": leaning.name,
				"sub": Doctrines.state_label(leaning.state)}]))
	_add_uji(org, out)
	return out


## The 氏 and the families of it that are left. The dead ones are most of an old
## 氏, and are told by number.
func _add_uji(house: Organization, out: Array[Dictionary]) -> void:
	if house.uji_id == &"":
		return
	out.append(text_block("氏", HouseNaming.uji_summary(house.uji_id)))
	var living: Array[Dictionary] = []
	for other in HouseNaming.houses_of_uji(house.uji_id):
		if other.org_id != house.org_id and other.is_active():
			living.append(_body_link(other.org_id, "%s%s" % ["宗家・" if other.org_id == house.uji_id else "",
				HouseRank.title_of_house(other)]))
	if not living.is_empty():
		out.append(links_block("同じ氏の家", living))


func _about_body(org: Organization) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
		var form := PolityFormEvaluator.form_of(org)
		if form != null:
			out.append(text_block("統治のかたち", "%s — %s" % [form.display_name, form.description]))
	elif org.description != "":
		out.append(text_block("どんな%sか" % Palette.kind_label(org.kind), org.description))
	if org.ideology != null:
		out.append(text_block("志向", PoliticalSystemGenerator.ideology_summary(org.ideology)))
	var creed := Doctrines.get_doctrine(org.doctrine_id)
	if creed != null:
		out.append(links_block("国是" if org.kind == Organization.OrgKind.POLITICAL_SYSTEM else "綱領",
			[{"id": creed.doctrine_id, "text": creed.name, "sub": Doctrines.claims_text(creed)}]))
	var parent := GameState.get_organization(org.parent_org_id)
	out.append(text_block("興り", "%s%s" % [ChronicleText.year(org.founding_tick),
		"" if parent == null else "・%sより分派" % parent.formal_name()]))
	_add_why_it_branched(org, out)
	if not org.is_active():
		out.append(text_block("終わり", ChronicleText.year(org.dissolved_tick)))
	var line: Array[Dictionary] = []
	if parent != null:
		line.append(_body_link(parent.org_id, "分かれる前"))
	var root := GenealogyValidator.root_ancestor(org.org_id)
	if root != null and root != parent and root != org:
		line.append(_body_link(root.org_id, "源流・%d代前" % org.branch_depth))
	var patron := GameState.get_organization(org.patron_house_id)
	if patron != null:
		line.append(_body_link(patron.org_id, "座を握る家"))
	if not line.is_empty():
		out.append(links_block("つながり", line))
	return out


## Everyone who has held the seat, the latest first — nothing is stored for
## this, the tenures already sit on the people — and then what happened, year by
## year.
func _career(org: Organization) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var held: Array[Dictionary] = []
	var roll := GameState.leader_roll(org.org_id)
	for i in range(roll.size() - 1, -1, -1):
		var t: RoleTenure = roll[i]["tenure"]
		var p: NotableIndividual = roll[i]["person"]
		var called := Biography.epithet_of(p.person_id)
		held.append({"id": p.person_id, "text": p.full_name, "sub": "%s〜%s%s" % [ChronicleText.year(t.start_tick),
			"現在" if t.is_current() else ChronicleText.year(t.end_tick), "　「%s」" % called if called != "" else ""]})
	var rows := Biography.annals_of_house(org.org_id) if org.kind == Organization.OrgKind.HOUSE \
		else Biography.annals_of_body(org.org_id)
	if not rows.is_empty():
		rows.reverse()
		out.append({"kind": "rows", "heading": "あゆみ（新しい順）", "rows": rows.slice(0, 60)})
	if not held.is_empty():
		out.append(links_block("歴代の%s（%d代）" % [org.leadership_title, held.size()], held))
	return out


func _rank_blocks(house: Organization) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not house.is_active() or house.standing == Organization.Standing.COMMONER:
		return out
	var grounds := HouseRank.grounds_of(house)
	if grounds.is_empty():
		return out
	var held: Array[String] = []
	for entry in Offices.held_by(house.org_id):
		held.append("%s（%s）" % [ChronicleText.office(entry["key"], entry["polity"]),
			entry["person"].given_name if entry["person"] != null else "空席"])
	var most := 0.0
	var bars: Array[Dictionary] = []
	for g: Dictionary in grounds:
		most = maxf(most, absf(float(g["value"])))
		bars.append({"label": g["label"], "value": float(g["value"])})
	bars.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["value"]) > float(b["value"]))
	out.append({"kind": "bars", "heading": "%s・計%.2f" % [HouseRank.title_of_house(house),
		HouseRank.standing_from(grounds)], "bars": bars, "most": most})
	if not held.is_empty():
		out.append(text_block("要職", "、".join(held)))
	var honour := Honours.honour_label(house)
	if not honour.is_empty():
		out.append(text_block("王家との間柄", honour))
	return out


func _grudge_blocks(house: Organization) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if house.is_active():
		var text := grudge_lines(house)
		if text != "":
			out.append(text_block("", text))
		var standing_with := _relations(house)
		if not standing_with.is_empty():
			out.append(links_block("他家との関係", standing_with))
	else:
		var falls := fall_lines(house)
		if not falls.is_empty():
			out.append(text_block("", falls))
	return out


## What a family's rank rests on, ground by ground, with the total: the reason
## it is what it is, readable at a glance.
static func grounds_lines(house: Organization) -> String:
	if house == null or house.standing == Organization.Standing.COMMONER:
		return ""
	var grounds := HouseRank.grounds_of(house)
	if grounds.is_empty():
		return ""
	var parts: Array[String] = []
	for g in grounds:
		var value := float(g["value"])
		var colour := "c85a4a" if value < 0.0 else ("d4a748" if value >= 0.4 else "e8e0d0")
		parts.append("[color=#%s]%s %s%.2f[/color]" % [colour, g["label"],
			"+" if value >= 0.0 else "", value])
	var text := "[color=#9a9080]家格の根拠[/color]  計%.2f\n　　%s" % [
		HouseRank.standing_from(grounds), "、".join(parts)]
	var held := Offices.held_by(house.org_id)
	if not held.is_empty():
		var seats: Array[String] = []
		for entry in held:
			seats.append("%s（%s）" % [Offices.label_of(entry["key"], entry["polity"]),
				entry["person"].given_name if entry["person"] != null else "?"])
		text = "[color=#9a9080]要職[/color]  %s\n%s" % ["、".join(seats), text]
	return text


## 遺恨: whom a family resents and who resents it — why, and since when — and
## how its quarrels at court have gone.
static func grudge_lines(house: Organization) -> String:
	if house == null or house.standing == Organization.Standing.COMMONER:
		return ""
	var out: Array[String] = []
	# One line per family: the strongest grudge between them, and how many
	# older ones lie under it.
	var held := _strongest_per(Grudges.held_by(house.org_id), true)
	if not held.is_empty():
		var parts: Array[String] = []
		for entry in held.slice(0, 4):
			parts.append(_grudge_text(entry[0], StringName(entry[0]["target"]), "へ", int(entry[1])))
		out.append("[color=#9a9080]遺恨[/color]  %s" % "\n　　".join(parts))
	var against := _strongest_per(Grudges.against(house.org_id), false)
	if not against.is_empty():
		var parts: Array[String] = []
		for entry in against.slice(0, 3):
			parts.append(_grudge_text(entry[0], Grudges.holder_of(entry[0]), "から", int(entry[1])))
		out.append("[color=#9a9080]恨まれて[/color]  %s" % "\n　　".join(parts))
	if house.intrigue_won > 0 or house.intrigue_lost > 0:
		out.append("[color=#9a9080]政争[/color]  %d勝%d敗" % [house.intrigue_won, house.intrigue_lost])
	var quarrel := Intrigue.involving(house.org_id)
	if not quarrel.is_empty():
		var other := GameState.get_organization(StringName(quarrel["target"]
			if StringName(quarrel["instigator"]) == house.org_id else quarrel["instigator"]))
		out.append("[color=#c85a4a]政争中[/color]  %s%s（%s）" % [
			other.formal_name() if other != null else "?",
			"を狙う" if StringName(quarrel["instigator"]) == house.org_id else "に狙われている",
			Intrigue.prize_label(quarrel)])
	var falls := fall_lines(house)
	if not falls.is_empty():
		out.append(falls)
	return "\n".join(out)


## [grudge, how many others between the same two families], strongest first.
static func _strongest_per(list: Array[Dictionary], by_target: bool) -> Array:
	var seen := {}
	var out: Array = []
	for g in list:
		var other := String(g["target"]) if by_target else String(Grudges.holder_of(g))
		if seen.has(other):
			out[int(seen[other])][1] += 1
			continue
		seen[other] = out.size()
		out.append([g, 0])
	return out


static func _grudge_text(g: Dictionary, other_id: StringName, particle: String, more := 0) -> String:
	var other := GameState.get_organization(other_id)
	var strength := Grudges.strength_of(g)
	var generations := int(g.get("generations", 0))
	var colour := "c85a4a" if strength >= 0.55 else "9a9080"
	return "[color=#%s]%s%s %s[/color]（%s%s。%s%s）" % [colour,
		other.formal_name() if other != null else "絶えた家", particle,
		Grudges.depth_label(strength), Grudges.why_label(g),
		"、%d代前から" % generations if generations > 0 else "", String(g.get("why", "")),
		"。ほかに%d件" % more if more > 0 else ""]


## 降格・左遷: what quarrels at court have cost a family's people, newest first.
static func fall_lines(house: Organization) -> String:
	var entries: Array = []
	for person in GameState.house_members(house.org_id, false):
		for f in person.falls:
			entries.append([int(f.get("tick", 0)), person, f])
	if entries.is_empty():
		return ""
	entries.sort_custom(func(x, y) -> bool: return int(x[0]) > int(y[0]))
	var parts: Array[String] = []
	for entry in entries.slice(0, 4):
		parts.append(fall_text(entry[1], entry[2]))
	return "[color=#9a9080]失脚の経歴[/color]  %s" % "、".join(parts)


static func fall_text(person: NotableIndividual, f: Dictionary, with_name := true) -> String:
	var polity := GameState.get_organization(StringName(f.get("polity", "")))
	var by := GameState.get_organization(StringName(f.get("by", "")))
	var kind := String(f.get("kind", ""))
	var what := Intrigue.fall_label(kind)
	if String(f.get("office", "")) != "":
		what = "%s——%sを解かれる" % [what, Offices.label_of(String(f["office"]), polity)]
	var why := ""
	if by != null:
		var name := EventNames.of_intrigue(String(f.get("intrigue", "")))
		why = "（%sとの%s）" % [by.formal_name(), "政争、" + name if name != "" else "政争"]
	elif f.has("doctrine"):
		var d := Doctrines.get_doctrine(StringName(f["doctrine"]))
		why = "（%sの弾圧）" % d.name if d != null else "（思想の弾圧）"
	return "%s %s%s%s" % [ChronicleText.year(int(f.get("tick", 0))),
		person.short_name + " " if with_name and person != null else "", what, why]


## The 氏 a family belongs to and every other family of it: where it came from,
## and who else came from the same place.
static func uji_lines(house: Organization) -> String:
	if house == null or house.uji_id == &"":
		return ""
	var kin: Array[String] = []
	for other in HouseNaming.houses_of_uji(house.uji_id):
		if other.org_id == house.org_id:
			continue
		var name := other.display_name if other.org_id != house.uji_id \
			else "%s（宗家）" % other.display_name
		kin.append(name if other.is_active() else "[color=#6a6357]%s・絶[/color]" % name)
	var text := "[color=#9a9080]氏[/color]  %s" % HouseNaming.uji_summary(house.uji_id)
	if not kin.is_empty():
		text += "\n[color=#9a9080]同じ氏の家[/color]  %s" % "、".join(kin)
	return text


## Why this body exists at all, read back off the event that created it.
##
## Nothing extra is stored for this: the schism that founded a branch already
## records what kind of quarrel it was and the sentence the chronicle printed at
## the time. A family looking at its own cadet branches should be able to see
## which one left over an unfit heir and which one over a marriage.
func _add_why_it_branched(org: Organization, out: Array[Dictionary]) -> void:
	var story := HousePartition.origin_story(org)
	if story.is_empty():
		# Guilds, factions and faiths branch too, and their founding events say
		# so in the same shape; only the peerage labels are house-flavoured.
		if org.origin_event_id == &"":
			return
		var origin := HistoryLog.find_event(org.origin_event_id)
		if origin == null or origin.event_type != HistoryEvent.EventType.SCHISM:
			return
		story = {
			"label": HousePartition.branch_reason(origin),
			"reason": String(origin.payload.get("reason", "")),
			"text": origin.description,
		}
	var text := String(story["label"])
	if not String(story.get("reason", "")).is_empty():
		text += "（%s）" % story["reason"]
	if not String(story.get("text", "")).is_empty():
		text += "\n[color=#9a9080]%s[/color]" % story["text"]
	out.append(text_block("分かれた理由", text))


## Who this house gets on with, and who it does not, the strongest feelings
## first. Only ties strong enough to have a name are worth listing.
func _relations(house: Organization) -> Array[Dictionary]:
	var others: Array[Organization] = []
	for other_id in house.house_relations:
		var other := GameState.get_organization(other_id)
		if other != null and other.is_active() and absf(house.house_relations[other_id]) > 0.2:
			others.append(other)
	others.sort_custom(func(a: Organization, b: Organization) -> bool:
		var x := absf(house.house_relations[a.org_id])
		var y := absf(house.house_relations[b.org_id])
		return x > y if x != y else String(a.org_id) < String(b.org_id))
	var out: Array[Dictionary] = []
	for other in others:
		out.append(_body_link(other.org_id, HouseRelations.describe(house.house_relations[other.org_id])))
	return out


## The living before the ended, and the stronger first. By the name in full, so
## that a 氏 finds its families.
func search(query: String) -> Array[StringName]:
	var out: Array[StringName] = []
	var needle := query.strip_edges()
	if needle.is_empty():
		return out
	for org in GameState.organizations.values():
		# Only what this view is drawing: finding a house from the institution
		# screen would jump to a node that is not on it.
		if root_kinds.has(org.kind) and org.formal_name().contains(needle):
			out.append(org.org_id)
	out.sort_custom(func(a: StringName, b: StringName) -> bool:
		var x := GameState.get_organization(a)
		var y := GameState.get_organization(b)
		if x.is_active() != y.is_active():
			return x.is_active()
		if x.power_score != y.power_score:
			return x.power_score > y.power_score
		return x.dissolved_tick > y.dissolved_tick if x.dissolved_tick != y.dissolved_tick \
			else String(a) < String(b))
	return out
