class_name GenealogySource
extends LineageSource

## The family tree — all of it, as one chart.
##
## Every house descends from the same founding cohort and the houses marry into
## each other, so this is a single graph, not one tree per family. Drawn as
## separate trees, a married couple appears twice (once in each of their birth
## families) and the marriage that joins the two houses is invisible. So the view
## lays people out by generation instead: everyone appears exactly once, spouses
## sit side by side, and the line between them is the join.

func is_generational() -> bool:
	return true


func all_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in GameState.people:
		out.append(id)
	return out


## Roughly the span between one generation and the next.
const TICKS_PER_GENERATION := SimConfig.TICKS_PER_YEAR * 24


## Which band of time a person belongs to.
##
## Counting descent instead — one below the deepest parent — sounds more correct
## and reads far worse: people marry across generations, so the count inflates
## every time they do, and four centuries produce fifty-odd rows of which most
## hold a handful of people. Birth date gives a chart whose rows are generations
## as anyone would mean the word. It can put a parent and a late-born child in
## the same band, which the view then pushes apart — so the ordering stays true
## and the chart stays the shape of the history.
func generation(id: StringName) -> int:
	var p := GameState.get_person(id)
	if p == null:
		return 0
	return int(floorf(float(p.birth_tick) / float(TICKS_PER_GENERATION)))


## The line of house heads: everyone who has ever held a family, and nobody else.
##
## The whole record drawn at once is a thousand boxes wide and unreadable, and
## most of those boxes are people who married in and are already represented by
## the household they joined. The heads are the spine of the thing — a chain per
## family, generation by generation — and anyone else is one tap away.
func spine_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in GameState.people:
		var p: NotableIndividual = GameState.people[id]
		for t in p.role_history:
			var org := GameState.get_organization(t.org_id)
			if org != null and org.kind == Organization.OrgKind.HOUSE:
				out.append(id)
				break
	return out


func roots() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in GameState.people:
		var p: NotableIndividual = GameState.people[id]
		if p.is_founder_generation and p.father_id == &"" and p.mother_id == &"":
			out.append(id)
	# Founders who never had children clutter the view without adding lineage.
	var meaningful: Array[StringName] = []
	for id in out:
		var p: NotableIndividual = GameState.people[id]
		if not p.children_ids.is_empty() or p.ever_held_office():
			meaningful.append(id)
	return meaningful if not meaningful.is_empty() else out


func children(id: StringName) -> Array[StringName]:
	var p := GameState.get_person(id)
	if p == null:
		return []
	var out: Array[StringName] = []
	for child_id in p.children_ids:
		if GameState.get_person(child_id) != null:
			out.append(child_id)
	return out


func parents(id: StringName) -> Array[StringName]:
	var p := GameState.get_person(id)
	if p == null:
		return []
	var out: Array[StringName] = []
	if p.father_id != &"":
		out.append(p.father_id)
	if p.mother_id != &"":
		out.append(p.mother_id)
	return out


func line_parent(id: StringName) -> StringName:
	var p := GameState.get_person(id)
	if p == null:
		return &""
	var father := GameState.get_person(p.father_id)
	var mother := GameState.get_person(p.mother_id)
	if father == null or mother == null:
		return p.father_id if father != null else p.mother_id
	# The blood of the house, if one of them was born to it.
	if father.birth_house_org_id != p.birth_house_org_id and mother.birth_house_org_id == p.birth_house_org_id:
		return p.mother_id
	return p.father_id


func spouses(id: StringName) -> Array[StringName]:
	var p := GameState.get_person(id)
	if p == null:
		return []
	var out: Array[StringName] = []
	for spouse_id in p.spouse_ids:
		if GameState.get_person(spouse_id) != null:
			out.append(spouse_id)
	return out


## The card carries the name without its 氏, and the 氏 as a small heading in
## front of it: the whole of "ネシ氏コド・名" in one size does not fit a card.
func label(id: StringName) -> String:
	var p := GameState.get_person(id)
	return p.short_name if p != null else String(id)


## With an epithet to their name, that stands there instead: "返り討ちの" over
## "ラミガ・アム". The family is still told by its colour.
func overline(id: StringName) -> String:
	var called := epithet(id)
	if called != "":
		return called
	return HouseNaming.person_uji_line(GameState.get_person(id))


func epithet(id: StringName) -> String:
	return Biography.epithet_word(id)


func title(id: StringName) -> String:
	var p := GameState.get_person(id)
	return p.full_name if p != null else String(id)


## From far off a chart is read by family colour and given name.
func short_label(id: StringName) -> String:
	var p := GameState.get_person(id)
	return p.given_name if p != null else String(id)


func portrait(id: StringName) -> StringName:
	return id


## Narrower than an institution's: names of people are short, and two
## and a half have to fit across a phone.
func card_size() -> Vector2:
	return Vector2(290.0, 92.0)


## A year in the short form a card has room for: the founders were born before
## the count begins, and "-33年" reads as a mistake where "前33年" does not.
static func year_text(tick: int) -> String:
	return ChronicleText.year_short(tick)


## The years of a life, and for the living the seat they hold: which body it is
## the seat of is said by the headgear and by the sheet, not by a card.
func sublabel(id: StringName) -> String:
	var p := GameState.get_person(id)
	if p == null:
		return ""
	if not p.is_alive():
		return "%s〜%s" % [year_text(p.birth_tick), year_text(p.death_tick)]
	var tenure := _foremost_tenure(p)
	return "%s生・%s" % [year_text(p.birth_tick), tenure.title if tenure != null else "存命"]


## Somebody may head a house and a state at once; the wider of the two is shown.
func _foremost_tenure(p: NotableIndividual) -> RoleTenure:
	var best: RoleTenure = null
	for t in p.open_tenures():
		var org := GameState.get_organization(t.org_id)
		if org == null:
			continue
		if best == null or org.kind == Organization.OrgKind.POLITICAL_SYSTEM \
				or GameState.get_organization(best.org_id).kind == Organization.OrgKind.HOUSE:
			best = t
	return best


## The colours of the house a person was born into, so a chart reads as
## families: a spouse who married in carries their own house's colour beside
## their partner's, and the join between two lines is visible at a glance.
func colour(id: StringName) -> Color:
	var p := GameState.get_person(id)
	if p == null:
		return Palette.TEXT_MUTED
	var house_id := p.birth_house_org_id if p.birth_house_org_id != &"" else p.house_org_id
	if GameState.get_organization(house_id) == null:
		return Palette.TEXT_MUTED
	return Heraldry.of_id(house_id)


## Somebody the histories keep has the laurel, alive or dead. Office needs no
## mark of its own: it is on their head.
func badge(id: StringName) -> StringName:
	var p := GameState.get_person(id)
	if p != null and Greatness.is_great(p.person_id):
		return &"laurel"
	return &""


func is_faded(id: StringName) -> bool:
	var p := GameState.get_person(id)
	return p != null and not p.is_alive()


func exists(id: StringName) -> bool:
	return GameState.get_person(id) != null


## "134年〜177年・43歳没　ラミガ家当主・元財務官": the years, and the most they were.
func standing(id: StringName) -> String:
	var p := GameState.get_person(id)
	if p == null:
		return ""
	var age := p.age_years(SimClock.current_tick)
	var life := "%s生・%d歳" % [year_text(p.birth_tick), age] if p.is_alive() \
		else "%s〜%s・%d歳没" % [year_text(p.birth_tick), year_text(p.death_tick), age]
	var seat := _foremost_tenure(p)
	var held: Array[String] = []
	if seat != null:
		held.append("%sの%s" % [GameState.get_organization(seat.org_id).formal_name(), seat.title])
	else:
		var last := _last_great_tenure(p)
		if last != null:
			held.append("%s%sの%s" % ["" if not p.is_alive() else "もと",
				GameState.get_organization(last.org_id).formal_name(), last.title])
	for record: Dictionary in p.office_history:
		if int(record.get("end", -1)) < 0:
			held.append(ChronicleText.office(String(record["office"]),
				GameState.get_organization(StringName(record.get("polity", "")))))
	if held.is_empty():
		held.append(_place_in_family(p))
	return "\n".join([life, "・".join(held)]) if held[0] != "" else life


## The widest seat somebody ever held, for the dead and the retired.
func _last_great_tenure(p: NotableIndividual) -> RoleTenure:
	var best: RoleTenure = null
	var most := -1
	for t in p.role_history:
		var org := GameState.get_organization(t.org_id)
		if org == null:
			continue
		var rank := 2 if org.kind == Organization.OrgKind.POLITICAL_SYSTEM \
			else (0 if org.kind == Organization.OrgKind.HOUSE else 1)
		if rank >= most:
			best = t
			most = rank
	return best


func _place_in_family(p: NotableIndividual) -> String:
	var house := GameState.get_organization(p.house_org_id)
	if house == null:
		return "家を持たぬ身"
	if house.is_active():
		var head := GameState.get_current_leader(house.org_id)
		var tie := ChronicleText.kin(p, head) if head != null else ""
		if tie != "" and p.is_alive():
			return "%sの%s%sの%s" % [house.formal_name(), house.leadership_title, head.given_name, tie]
	return "%sの人" % house.formal_name()


## The faces beside somebody: parents, whoever they married, children, and then
## brothers and sisters.
func kin(id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var p := GameState.get_person(id)
	if p == null:
		return out
	var seen := {id: true}
	for one: Array in [[[p.father_id, p.mother_id], ""], [p.spouse_ids, ""], [p.children_ids, ""]]:
		_add_kin(out, seen, p, one[0])
	var siblings: Array = []
	for parent_id: StringName in [p.father_id, p.mother_id]:
		var parent := GameState.get_person(parent_id)
		if parent != null:
			siblings.append_array(parent.children_ids)
	_add_kin(out, seen, p, siblings)
	return out.slice(0, 24)


func _add_kin(out: Array[Dictionary], seen: Dictionary, p: NotableIndividual, ids: Array) -> void:
	for id: StringName in ids:
		var other := GameState.get_person(id)
		if other == null or seen.has(id):
			continue
		seen[id] = true
		out.append({"id": id, "caption": ChronicleText.kin(other, p)})


func sections(id: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var p := GameState.get_person(id)
	if p == null:
		return out
	add_section(out, &"life", "伝", func() -> Array: return [
		{"kind": "prose", "heading": "", "text": Biography.life_of(id)}])
	add_section(out, &"about", "概要", _about(p))
	var annals := Biography.annals_of(p)
	if not annals.is_empty():
		add_section(out, &"career", "経歴", [{"kind": "rows", "heading": "", "rows": annals}])
	return out


func _about(p: NotableIndividual) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in Greatness.entries_of(p.person_id):
		out.append(text_block("偉人・%s" % Greatness.field_label(entry["field"]),
			"[color=#d4a748]「%s」[/color]　%s" % [entry["title"], Biography.as_it_turned_out(entry)]))
	var bodies: Array[Dictionary] = []
	var home := GameState.get_organization(p.house_org_id)
	var born := GameState.get_organization(p.birth_house_org_id)
	if home != null:
		bodies.append({"id": home.org_id, "text": home.formal_name(), "sub": "属する家・%s" % (
			HouseRank.title_of_house(home) if home.is_active() else "断絶")})
	# Which house someone belongs to and whose blood they are come apart the
	# moment they marry, and the difference decides what they may inherit.
	if born != null and born != home:
		bodies.append({"id": born.org_id, "text": born.formal_name(), "sub": "生まれた家"})
	for t in p.role_history:
		var org := GameState.get_organization(t.org_id)
		if org != null and org != home and org != born and not bodies.any(
				func(b: Dictionary) -> bool: return b["id"] == org.org_id):
			bodies.append({"id": org.org_id, "text": org.formal_name(), "sub": "%s・%s〜%s" % [t.title,
				year_text(t.start_tick), "現在" if t.is_current() else year_text(t.end_tick)]})
	if not bodies.is_empty():
		out.append(links_block("家と座", bodies))
	elif not p.is_founder_generation:
		out.append(text_block("身分", "家を持たぬ身"))
	var works: Array[Dictionary] = []
	for entry in Doctrines.works_of(p.person_id):
		var d: Doctrine = entry[0]
		var t: Dictionary = entry[1]
		works.append({"id": d.doctrine_id, "text": String(t.get("work", "")), "sub": "%s・%s%s" % [
			ChronicleText.year(int(t.get("tick", 0))), d.name,
			"を創始" if String(t.get("kind", "")) == "founded" else "を改訂"]})
	if not works.is_empty():
		out.append(links_block("著した書", works))
	if not p.personality_tags.is_empty():
		var traits: Array[String] = []
		for tag in p.personality_tags:
			traits.append(TRAIT_LABELS.get(tag, String(tag)))
		out.append(text_block("気質", "、".join(traits)))
	if p.is_disinherited():
		out.append(text_block("廃嫡", ChronicleText.year(p.disinherited_tick)))
	if not p.falls.is_empty():
		var fell: Array[String] = []
		for f in p.falls:
			fell.append(OrganizationLineageSource.fall_text(p, f, false))
		out.append(text_block("失脚", "\n".join(fell)))
	# What became of them after the house around them fell. The chronicle said it
	# once when it happened; a life should carry it afterwards.
	var fate := Aftermath.fate_label(p.fate)
	if not fate.is_empty():
		out.append(text_block("その後", "%s、%s" % [ChronicleText.year(p.fate_tick), fate]))
	var founder := GenealogyValidator.founder_of(p.person_id)
	if founder != null and founder.person_id != p.person_id:
		out.append(links_block("始祖", [{"id": founder.person_id, "text": founder.full_name,
			"sub": "この血筋の源"}]))
	return out


const TRAIT_LABELS := {
	&"ambitious": "野心的",
	&"pious": "敬虔",
	&"cautious": "慎重",
	&"martial": "武勇",
	&"scholarly": "学識",
	&"greedy": "強欲",
	&"just": "公正",
}


## The living before the dead, those who held something before those who did not,
## and the latest first. An epithet finds its bearer as well as a name does.
func search(query: String) -> Array[StringName]:
	return _found_among(GameState.people.keys(), query)


func _found_among(ids: Array, query: String) -> Array[StringName]:
	var out: Array[StringName] = []
	var needle := query.strip_edges()
	if needle.is_empty():
		return out
	for id: StringName in ids:
		var p := GameState.get_person(id)
		if p != null and p.full_name.contains(needle):
			out.append(id)
	# Whoever is looked for by what they were called has not been found yet.
	if out.is_empty() and needle.length() >= 2:
		for id: StringName in ids:
			if Biography.epithet_of(id).contains(needle):
				out.append(id)
	var worth := {}
	for id in out:
		var p := GameState.get_person(id)
		worth[id] = (4 if p.is_alive() else 0) + (2 if not p.role_history.is_empty() else 0) \
			+ (1 if p.given_name == needle else 0)
	out.sort_custom(func(a: StringName, b: StringName) -> bool:
		if worth[a] != worth[b]:
			return worth[a] > worth[b]
		var x := GameState.get_person(a).birth_tick
		var y := GameState.get_person(b).birth_tick
		return x > y if x != y else String(a) < String(b))
	return out
