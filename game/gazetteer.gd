class_name Gazetteer
extends RefCounted

## 地誌 — every place in the world, a few lines each: what ground it stands on and
## what it lives by, who has been lord of it and how each came by it, what was
## built there and what was lost.
##
## A section of WorldBook, and like all of it read-only. The lords are LandRecord's.

## The most lords of one place given a line each: the first of them and the latest.
const LORDS_SHOWN := 7
## Entries of the record read in one turn of work.
const AT_ONCE := 1000


static func section(world: WorldState) -> Dictionary:
	# Read out of the record once, a stretch at a time, before the first is written.
	var losses: Dictionary[StringName, Array] = {}
	var paragraphs: Array = []
	for from in range(0, HistoryLog.buffer.size(), AT_ONCE):
		paragraphs.append(func() -> Array:
			LandRecord.note_losses(losses, from, from + AT_ONCE)
			return [])
	for id: StringName in world.settlements:
		paragraphs.append(_place.bind(id, losses))
	return {"title": "地誌", "subtitle": "土地と、その主たち", "paragraphs": paragraphs}


static func _place(id: StringName, losses: Dictionary[StringName, Array]) -> Array:
	var s: SettlementState = GameState.world.settlements[id]
	var out: Array = [{"head": s.display_name}, _ground(s), "\n".join(_lords(id))]
	var stands: Array[String] = []
	for l: Dictionary in s.landmarks:
		var builder := GameState.get_person(StringName(l["person"]))
		stands.append("%s（%s、%sが築く）" % [l["name"], ChronicleText.year(int(l["tick"])),
			builder.full_name if builder != null else "名の伝わらぬ者"])
	if not stands.is_empty():
		out.append("この地に立つのは、%s。" % "、".join(stands))
	out.append(_harm(s, losses.get(id, [])))
	return out


## 「川沿いにあり、農業を生業とする。守旧的な軍事評議制の都で、いまは1240人が暮らす。」
static func _ground(s: SettlementState) -> String:
	var ground := s.terrain_label()
	var out := "%s%sを生業とする。" % [ground + "にあり、" if ground != "" else "", Industry.label(s.industry)]
	var state := GameState.get_organization(s.controlling_org_id)
	if state != null:
		var seat := CivilWar.capital_of(state)
		if seat != null and seat.id == s.id:
			out += "%sの都で、" % state.formal_name()
		elif GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).size() > 1:
			# Where there is one state only, everything is its.
			out += "%sに属し、" % state.formal_name()
	return out + "いまは%d人が暮らす。" % int(s.population)


static func _lords(id: StringName) -> Array[String]:
	var lords := LandRecord.lords_of(id)
	var lines: Array[String] = []
	# A single one passed over would take the same line to say so.
	var passed := lords.size() - LORDS_SHOWN
	for i in lords.size():
		if passed > 1 and i >= 1 and i <= passed:
			if i == 1:
				lines.append("（このあと%d度、主を替える）" % passed)
			continue
		var lord := lords[i]
		var house := GameState.get_organization(lord["house"])
		lines.append("%s　%s　%s" % [ChronicleText.year(int(lord["tick"])) if int(lord["tick"]) >= 0 else "いつの頃か",
			house.short_name() if house != null else "主なし", LandRecord.how_said(lord)])
	return lines


## What monsters took, and the one still abroad.
static func _harm(s: SettlementState, losses: Array) -> String:
	var out := ""
	var villages: Array[String] = []
	var sieges := 0
	for e: HistoryEvent in losses:
		if e.payload.has("village"):
			villages.push_front("%s（%s）" % [e.payload["village"], ChronicleText.year(e.tick)])
		else:
			sieges += 1
	if not villages.is_empty():
		out += "魔物に滅ぼされた村は、%s。" % "、".join(villages)
	if sieges > 0:
		out += "町は%d度、魔物に囲まれた。" % sieges
	var beast := LandRecord.beast_abroad(s)
	if not beast.is_empty():
		out += "%sから%sが荒らしており、まだ討たれていない。" % [ChronicleText.year(int(beast["since"])), beast["name"]]
	return out
