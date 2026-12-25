class_name DoctrineLineageSource
extends LineageSource

## 思想の系譜 as a tree: every doctrine hangs from the one it came out of, back to
## the first the world produced. The line into each is coloured by how it came
## out of its parent — carried on, split over, written against, revived, set
## down from a reign — a synthesis is also tied to its second parent, and a
## doctrine nobody holds any more is drawn faint.

const DERIVATION_COLOURS := {
	"root": Color(0.9, 0.87, 0.8),
	"development": Color(0.62, 0.58, 0.5),
	"schism": Color(0.88, 0.5, 0.22),
	"reaction": Color(0.78, 0.35, 0.29),
	"synthesis": Color(0.45, 0.66, 0.5),
	"revival": Color(0.85, 0.78, 0.45),
	"governance": Color(0.45, 0.58, 0.8),
}


func roots() -> Array[StringName]:
	var out: Array[StringName] = []
	for d in Doctrines.all():
		if d.parent_id == &"":
			out.append(d.doctrine_id)
	return out


func children(id: StringName) -> Array[StringName]:
	var out: Array[StringName] = []
	for d in Doctrines.all():
		if d.parent_id == id:
			out.append(d.doctrine_id)
	return out


func parents(id: StringName) -> Array[StringName]:
	var d := Doctrines.get_doctrine(id)
	if d == null or d.parent_id == &"":
		return []
	return [d.parent_id]


func label(id: StringName) -> String:
	var d := Doctrines.get_doctrine(id)
	return d.name if d != null else String(id)


func sublabel(id: StringName) -> String:
	var d := Doctrines.get_doctrine(id)
	if d == null:
		return ""
	var held := d.adopted_by()
	var parts: Array[String] = ["%s・%s" % [ChronicleText.year(d.born_tick),
		Doctrines.derivation_label(d.derivation)]]
	if not held.is_empty():
		parts.append("国是")
	elif d.state != "rising":
		parts.append(Doctrines.state_label(d.state))
	return "・".join(parts)


func colour(id: StringName) -> Color:
	var d := Doctrines.get_doctrine(id)
	if d == null:
		return Palette.TEXT_MUTED
	return DERIVATION_COLOURS.get(d.derivation, Palette.ACCENT)


func is_faded(id: StringName) -> bool:
	var d := Doctrines.get_doctrine(id)
	return d != null and not d.is_alive()


func badge(id: StringName) -> StringName:
	var d := Doctrines.get_doctrine(id)
	return &"crown" if d != null and not d.adopted_by().is_empty() else &""


func edge_colour(parent_id: StringName, child_id: StringName) -> Color:
	var d := Doctrines.get_doctrine(child_id)
	if d == null:
		return Palette.LINE
	return DERIVATION_COLOURS.get(d.derivation, Palette.LINE)


## A synthesis's second parent, drawn as a broken line beside the tree.
func extra_links() -> Array:
	var out: Array = []
	for d in Doctrines.all():
		if d.second_parent_id != &"":
			out.append([d.second_parent_id, d.doctrine_id, DERIVATION_COLOURS["synthesis"]])
	return out


func exists(id: StringName) -> bool:
	return Doctrines.get_doctrine(id) != null


func all_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for d in Doctrines.all():
		out.append(d.doctrine_id)
	return out


func search(query: String) -> Array[StringName]:
	var out: Array[StringName] = []
	var needle := query.strip_edges()
	if needle.is_empty():
		return out
	for d in Doctrines.all():
		if d.name.contains(needle):
			out.append(d.doctrine_id)
	return out


func standing(id: StringName) -> String:
	var d := Doctrines.get_doctrine(id)
	if d == null:
		return ""
	var born := GameState.get_organization(d.born_polity_id)
	return "%s、%sに生まれる・%s\n%s" % [ChronicleText.year(d.born_tick),
		born.formal_name() if born != null else "亡き国", Doctrines.derivation_label(d.derivation),
		"%d国の国是" % d.adopted_by().size() if not d.adopted_by().is_empty() else Doctrines.state_label(d.state)]


## Its thinkers, the founder first.
func kin(id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := Doctrines.get_doctrine(id)
	if d == null:
		return out
	var seen := {}
	for t: Dictionary in d.thinkers:
		var who := StringName(t.get("person", ""))
		if GameState.get_person(who) != null and not seen.has(who):
			seen[who] = true
			out.append({"id": who, "caption": "祖" if out.is_empty() else "%d代目" % (out.size() + 1)})
	return out


func sections(id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := Doctrines.get_doctrine(id)
	if d == null:
		return out
	add_section(out, &"about", "概要", _about(d))
	add_section(out, &"career", "経歴", _career(d))
	add_section(out, &"line", "系譜", _line(d))
	return out


func _about(d: Doctrine) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"kind": "prose", "heading": "主張", "text": Doctrines.claims_text(d)}]
	out.append({"kind": "bars", "heading": "盛衰・%s" % Doctrines.state_label(d.state), "most": 1.0, "bars": [
		{"label": "声望", "value": d.prestige, "text": "%d%%" % int(d.prestige * 100.0)},
		{"label": "共感", "value": d.support, "text": "%d%%" % int(d.support * 100.0)},
		{"label": "完成度", "value": d.maturity, "text": "%d%%" % int(d.maturity * 100.0)}]})
	var stance: String = {"blessed": "祝福されている", "heresy": "異端とされている"}.get(d.faith_stance, "")
	if stance != "":
		out.append(text_block("信仰の見方", stance))
	if d.model_ruler_id != &"":
		var ruler := GameState.get_person(d.model_ruler_id)
		var model := GameState.get_organization(d.model_polity_id)
		if ruler != null:
			out.append(links_block("範とした治世", [{"id": ruler.person_id, "text": ruler.full_name,
				"sub": model.formal_name() if model != null else ""}]))
	var banners: Array[Dictionary] = []
	for faction in GameState.organizations_of_kind(Organization.OrgKind.FACTION):
		if faction.doctrine_id == d.doctrine_id:
			banners.append({"id": faction.org_id, "text": faction.formal_name(), "sub": "派閥"})
	if not banners.is_empty():
		out.append(links_block("綱領に掲げる派閥", banners))
	return out


func _career(d: Doctrine) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var thinkers: Array[Dictionary] = []
	for t: Dictionary in d.thinkers:
		var p := GameState.get_person(StringName(t.get("person", "")))
		var teacher := GameState.get_person(StringName(t.get("teacher", "")))
		if p != null:
			thinkers.append({"id": p.person_id, "text": p.full_name, "sub": "%s %s%s" % [
				ChronicleText.year(int(t.get("tick", 0))), String(t.get("work", "")),
				"（%sに学ぶ）" % teacher.short_name if teacher != null else ""]})
	out.append(links_block("祖と思想家" if thinkers.size() > 1 else "祖", thinkers))
	var creeds: Array[Dictionary] = []
	for a: Dictionary in d.adoptions:
		var polity := GameState.get_organization(StringName(a.get("polity", "")))
		var end := int(a.get("end", -1))
		if polity != null:
			creeds.append({"id": polity.org_id, "text": polity.formal_name(), "sub": "%s〜%s" % [
				ChronicleText.year(int(a.get("start", 0))), "現在" if end < 0 else ChronicleText.year(end)]})
	out.append(links_block("国是とした国", creeds) if not creeds.is_empty()
		else text_block("国是とした国", "まだない"))
	return out


func _line(d: Doctrine) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var above: Array[Dictionary] = []
	for id: StringName in [d.parent_id, d.second_parent_id]:
		var parent := Doctrines.get_doctrine(id)
		if parent != null:
			above.append({"id": id, "text": parent.name,
				"sub": "反対した相手" if d.derivation == "reaction" else "親の思想"})
	if not above.is_empty():
		out.append(links_block("どこから", above))
	var below: Array[Dictionary] = []
	for c in Doctrines.children_of(d.doctrine_id):
		below.append({"id": c.doctrine_id, "text": c.name, "sub": "%s・%s" % [ChronicleText.year(c.born_tick),
			Doctrines.derivation_label(c.derivation)]})
	if not below.is_empty():
		out.append(links_block("生まれた思想", below))
	return out
