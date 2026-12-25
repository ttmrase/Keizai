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


func overline(id: StringName) -> String:
	return HouseNaming.person_uji_line(GameState.get_person(id))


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


func detail(id: StringName) -> String:
	var p := GameState.get_person(id)
	if p == null:
		return ""
	var lines: Array[String] = []
	for entry in Greatness.entries_of(p.person_id):
		lines.append("[color=#d4a748]偉人・%s「%s」[/color]  %s" % [
			Greatness.field_label(entry["field"]), entry["title"], entry["text"]])
	var age := p.age_years(SimClock.current_tick)
	lines.append("[color=#9a9080]生没[/color]  %s〜%s（%d歳%s）" % [
		ChronicleText.year(p.birth_tick),
		"存命" if p.is_alive() else ChronicleText.year(p.death_tick),
		age, "" if p.is_alive() else "没"])

	var father := GameState.get_person(p.father_id)
	var mother := GameState.get_person(p.mother_id)
	if father != null or mother != null:
		lines.append("[color=#9a9080]両親[/color]  %s ／ %s" % [
			father.full_name if father != null else "不明",
			mother.full_name if mother != null else "不明"])
	elif p.is_founder_generation:
		lines.append("[color=#9a9080]両親[/color]  始祖の世代")

	if not p.spouse_ids.is_empty():
		var spouses: Array[String] = []
		for sid in p.spouse_ids:
			var s := GameState.get_person(sid)
			if s != null:
				spouses.append(s.full_name)
		lines.append("[color=#9a9080]配偶者[/color]  %s" % "、".join(spouses))

	if not p.children_ids.is_empty():
		lines.append("[color=#9a9080]子[/color]  %d人" % p.children_ids.size())

	if not p.role_history.is_empty():
		var roles: Array[String] = []
		for t in p.role_history:
			var org := GameState.get_organization(t.org_id)
			if org == null:
				continue
			var years := "%s〜%s" % [ChronicleText.year(t.start_tick),
				"現在" if t.is_current() else ChronicleText.year(t.end_tick)]
			roles.append("%s%s（%s）" % [org.formal_name(), t.title, years])
		lines.append("[color=#9a9080]履歴[/color]  %s" % "\n　　　".join(roles))

	if not p.office_history.is_empty():
		var seats: Array[String] = []
		for record in p.office_history:
			var polity := GameState.get_organization(StringName(record.get("polity", "")))
			var ended := int(record.get("end", -1))
			seats.append("%s%s（%s〜%s%s）" % [polity.formal_name() if polity != null else "",
				Offices.label_of(String(record.get("office", "")), polity),
				ChronicleText.year(int(record.get("start", 0))),
				"現在" if ended < 0 else ChronicleText.year(ended),
				"・政争で左遷" if String(record.get("why", "")) == "intrigue" else ""])
		lines.append("[color=#9a9080]要職[/color]  %s" % "\n　　　".join(seats))

	var works := Doctrines.works_of(p.person_id)
	if not works.is_empty():
		var written: Array[String] = []
		for entry in works:
			var d: Doctrine = entry[0]
			var t: Dictionary = entry[1]
			written.append("%s %s（%s%s）" % [ChronicleText.year(int(t.get("tick", 0))),
				String(t.get("work", "")), d.name,
				"を創始" if String(t.get("kind", "")) == "founded" else "を改訂"])
		lines.append("[color=#9a9080]思想家[/color]  %s" % "\n　　　".join(written))

	if not p.falls.is_empty():
		var fell: Array[String] = []
		for f in p.falls:
			fell.append(OrganizationLineageSource.fall_text(p, f, false))
		lines.append("[color=#9a9080]失脚[/color]  %s" % "\n　　　".join(fell))

	if not p.personality_tags.is_empty():
		var traits: Array[String] = []
		for tag in p.personality_tags:
			traits.append(TRAIT_LABELS.get(tag, String(tag)))
		lines.append("[color=#9a9080]気質[/color]  %s" % "、".join(traits))

	if p.is_disinherited():
		lines.append("[color=#c85a4a]廃嫡[/color]  %s"
			% ChronicleText.year(p.disinherited_tick))
	if not p.deposed_from.is_empty():
		var lost: Array[String] = []
		for org_id in p.deposed_from:
			var seat := GameState.get_organization(org_id)
			if seat != null:
				lost.append(seat.formal_name())
		if not lost.is_empty():
			lines.append("[color=#c85a4a]追われた座[/color]  %s" % "、".join(lost))
	# What became of them after the house around them fell. The chronicle said it
	# once when it happened; a life should carry it afterwards.
	var fate := Aftermath.fate_label(p.fate)
	if not fate.is_empty():
		lines.append("[color=#9a9080]その後[/color]  %s・%s"
			% [ChronicleText.year(p.fate_tick), fate])
	if p.house_org_id == &"" and not p.is_founder_generation:
		lines.append("[color=#9a9080]身分[/color]  家を持たぬ身")
	else:
		# Which house someone belongs to and whose blood they are come apart the
		# moment they marry, and the difference decides what they may inherit.
		var home := GameState.get_organization(p.house_org_id)
		var born := GameState.get_organization(p.birth_house_org_id)
		if home != null and not HouseNaming.is_of_the_blood(p, home):
			lines.append("[color=#9a9080]家との関係[/color]  %sへ入った身（血筋は%s）" % [
				home.formal_name(), born.formal_name() if born != null else "他家"])

	var founder := GenealogyValidator.founder_of(id)
	if founder != null and founder.person_id != id:
		lines.append("[color=#9a9080]始祖[/color]  %s" % founder.full_name)
	return "\n".join(lines)


const TRAIT_LABELS := {
	&"ambitious": "野心的",
	&"pious": "敬虔",
	&"cautious": "慎重",
	&"martial": "武勇",
	&"scholarly": "学識",
	&"greedy": "強欲",
	&"just": "公正",
}


func search(query: String) -> Array[StringName]:
	var out: Array[StringName] = []
	var needle := query.strip_edges()
	if needle.is_empty():
		return out
	for id in GameState.people:
		var p: NotableIndividual = GameState.people[id]
		if p.full_name.contains(needle):
			out.append(id)
	return out
