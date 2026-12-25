class_name EraBook
extends RefCounted

## The chronicle read as a history book: fifty-year chapters, each with a name.
##
## A thousand years of births and deaths is a record, not a story. What makes it
## a story is the shape a reader can hold: "the age of plague", "the great
## upheaval", "a quiet half-century" — and under each, the few things that age
## will be remembered for. Every name and line here is read off the event log,
## so a chapter says only what actually happened, and the same history always
## gives the same book.

const CHAPTER_YEARS := 50
const CHAPTER_TICKS := CHAPTER_YEARS * SimConfig.TICKS_PER_YEAR
const MAX_LINES := 5
const MAX_MOMENTS := 6

const TITLES := {
	"dawn": ["建国の時代", "始まりの半世紀"],
	"fall": ["興亡の時代", "国が改まる時代", "王冠の落ちる半世紀"],
	"war": ["戦乱の時代", "国割れの半世紀", "内戦の時代", "二つの旗の時代"],
	"turmoil": ["大乱の時代", "動乱の半世紀", "剣と叛旗の時代"],
	"division": ["分かれゆく時代", "枝分かれの半世紀", "家々の分かれる時代", "新しき家々の時代"],
	"faith": ["信仰の時代", "神々の目覚め", "祈りの分かれ目"],
	"plague": ["疫病の時代", "黒い死の半世紀"],
	"drought": ["飢えの時代", "渇きの半世紀"],
	"monster_incursion": ["魔物の時代", "牙の半世紀"],
	"wildfire": ["炎の時代", "焼け野の半世紀"],
	"bounty": ["実りの時代", "黄金の半世紀", "恵みの時代"],
	"decline": ["黄昏の時代", "絶えゆく家々の時代", "血の細る半世紀"],
	"peace": ["泰平の世", "静かな半世紀", "凪の時代", "穏やかな半世紀"],
	"thought": ["思想の時代", "百家の半世紀", "論争の時代"],
}

static var _cache: Dictionary = {}
static var _cache_seed := -1


static func current_index() -> int:
	return int(SimClock.current_tick / CHAPTER_TICKS)


## Every chapter so far, the one still being written first.
static func chapters() -> Array[Dictionary]:
	var last := current_index()
	var wanted: Array[int] = []
	for i in range(last, -1, -1):
		wanted.append(i)
	return _build(wanted)


static func chapter(index: int) -> Dictionary:
	var built := _build([index])
	return built[0] if not built.is_empty() else {}


static func _build(indices: Array[int]) -> Array[Dictionary]:
	var world_seed: int = GameState.world.seed if GameState.world != null else 0
	if world_seed != _cache_seed:
		_cache.clear()
		_cache_seed = world_seed
	var current := current_index()
	var needed := {}
	for i in indices:
		if i == current or not _cache.has(i):
			needed[i] = _empty_tally(i)

	# One pass over the record. The ruler is followed from the beginning, because
	# who reigned at the end of a chapter may have taken the throne long before.
	var ruler := ""
	var ruler_at_end := {}
	for e in HistoryLog.buffer:
		var index := int(e.tick / CHAPTER_TICKS)
		if e.event_type == HistoryEvent.EventType.SUCCESSION and _is_polity(e.subject_org_id):
			var person := GameState.get_person(e.subject_person_id)
			if person != null:
				ruler = person.full_name
				if needed.has(index):
					needed[index]["rulers"].append(ruler)
		ruler_at_end[index] = ruler
		if needed.has(index):
			_tally(needed[index], e)

	var last_ruler := ""
	for i in range(0, current + 1):
		if ruler_at_end.has(i):
			last_ruler = ruler_at_end[i]
		if needed.has(i):
			needed[i]["ruler"] = last_ruler

	var written := {}
	for i in needed:
		var chapter := _write(needed[i], world_seed, i != current)
		if i != current:
			_cache[i] = chapter
		written[i] = chapter
	var out: Array[Dictionary] = []
	for i in indices:
		if written.has(i):
			out.append(written[i])
		elif _cache.has(i):
			out.append(_cache[i])
	return out


static func _empty_tally(index: int) -> Dictionary:
	return {
		"index": index,
		"rulers": [],
		"ruler": "",
		"incidents": [],
		"regimes": 0,
		"regime_name": "",
		"refoundings": [],
		"refounding_name": "",
		"house_branches": [],
		"other_branches": [],
		"faiths": [],
		"extinctions": [],
		"calamities": {},
		"blessings": {},
		"struck_places": [],
		"wars": [],
		"greats": [],
		"hereditary": [],
		"regencies": 0,
		"quarrels": 0,
		"quarrel_name": "",
		"falls": [],
		"doctrines": [],
		"creeds": [],
		"war_ends": [],
		"battles": 0,
		"births": 0,
		"deaths": 0,
		"moments": [],
	}


static func _tally(t: Dictionary, e: HistoryEvent) -> void:
	var moment := false
	match e.event_type:
		HistoryEvent.EventType.BIRTH:
			t["births"] += 1
		HistoryEvent.EventType.DEATH:
			t["deaths"] += 1
		HistoryEvent.EventType.INCIDENT:
			t["incidents"].append([Incidents.label_of(StringName(e.payload.get("incident_kind", ""))),
				int(e.tick / SimConfig.TICKS_PER_YEAR), EventNames.of_event(e)])
			moment = true
		HistoryEvent.EventType.OFFICE:
			var action := String(e.payload.get("action", ""))
			if action == "hereditary" and String(e.payload.get("house", "")) != "":
				var house := GameState.get_organization(StringName(e.payload.get("house", "")))
				var polity := GameState.get_organization(StringName(e.payload.get("polity", "")))
				t["hereditary"].append("%sの%s" % [house.formal_name() if house != null else "ある家",
					Offices.label_of(String(e.payload.get("office", "")), polity)])
				moment = String(e.payload.get("office", "")) == "regent"
			elif action == "appoint" and String(e.payload.get("office", "")) == "regent":
				t["regencies"] += 1
		HistoryEvent.EventType.DOCTRINE:
			var d := Doctrines.get_doctrine(StringName(e.payload.get("doctrine_id", "")))
			match String(e.payload.get("action", "")):
				"born":
					if d != null:
						t["doctrines"].append(d.name)
					moment = GameState.doctrines.size() <= 1
				"adopted":
					var polity := GameState.get_organization(StringName(e.payload.get("polity", "")))
					if d != null:
						t["creeds"].append([d.name, polity.formal_name() if polity != null else "ある国"])
					moment = true
		HistoryEvent.EventType.INTRIGUE:
			if String(e.payload.get("action", "")) == "resolve" \
					and String(e.payload.get("outcome", "")) != "faded":
				t["quarrels"] += 1
				var outcome := String(e.payload.get("outcome", ""))
				if outcome == "won" or outcome == "backfired":
					var loser := GameState.get_organization(StringName(e.payload.get(
						"target" if outcome == "won" else "instigator", "")))
					if loser != null:
						t["falls"].append(loser.formal_name())
				moment = bool(e.payload.get("major", false))
				if moment and t["quarrel_name"] == "":
					t["quarrel_name"] = EventNames.of_event(e)
		HistoryEvent.EventType.GREATNESS:
			var who := GameState.get_person(e.subject_person_id)
			t["greats"].append("%s「%s」" % [who.full_name if who != null else "ある者",
				String(e.payload.get("title", ""))])
			moment = true
		HistoryEvent.EventType.CONFLICT_DECLARED:
			if e.payload.has("war"):
				t["wars"].append([String(e.payload["war"].get("cause", "split")),
					int(e.tick / SimConfig.TICKS_PER_YEAR), EventNames.of_event(e)])
				moment = true
		HistoryEvent.EventType.CONFLICT_RESOLVED:
			if e.payload.has("war_id"):
				t["war_ends"].append([String(e.payload.get("outcome", "")),
					int(e.tick / SimConfig.TICKS_PER_YEAR), int(e.payload.get("years", 0)),
					EventNames.of_event(e)])
				moment = true
		HistoryEvent.EventType.POWER_TRANSFER:
			if e.payload.has("battle"):
				t["battles"] += 1
			if bool(e.payload.get("regime_change", false)):
				t["regimes"] += 1
				if t["regime_name"] == "":
					t["regime_name"] = EventNames.of_event(e)
				moment = true
		HistoryEvent.EventType.SCHISM:
			var born: Dictionary = e.payload.get("organization", {})
			var name := String(born.get("display_name", ""))
			match String(e.payload.get("schism_kind", "")):
				"refounding":
					t["refoundings"].append(name)
					if t["refounding_name"] == "":
						t["refounding_name"] = EventNames.of_event(e)
					moment = true
				"revelation":
					t["faiths"].append(name)
					moment = true
				"civil_war":
					pass    # told by the war it began
				_:
					var org := GameState.get_organization(e.subject_org_id)
					if org != null and org.is_noble():
						t["house_branches"].append(org.formal_name())
						moment = true
					elif org != null and org.kind != Organization.OrgKind.HOUSE:
						t["other_branches"].append(org.formal_name())
		HistoryEvent.EventType.DISSOLVED:
			var org := GameState.get_organization(e.subject_org_id)
			if org != null and org.is_noble():
				t["extinctions"].append(org.formal_name())
				moment = true
		HistoryEvent.EventType.DISASTER_OCCURRED:
			var id := String(e.payload.get("definition_id", ""))
			var def := ContentRegistry.get_disaster(StringName(id))
			# One valley's drought is not the age's: it is told by the place's name,
			# and names no chapter.
			if def != null and e.payload.has("target_settlement_id"):
				var place: SettlementState = GameState.world.settlements.get(
					StringName(e.payload["target_settlement_id"]))
				var struck := "%sの%s" % [place.display_name if place != null else "ある地", def.display_name]
				if not t["struck_places"].has(struck):
					t["struck_places"].append(struck)
			elif def != null:
				var bucket: Dictionary = t["blessings"] if def.is_benevolent else t["calamities"]
				bucket[id] = int(bucket.get(id, 0)) + 1
	if moment and t["moments"].size() < MAX_MOMENTS:
		t["moments"].append(e)


static func _is_polity(org_id: StringName) -> bool:
	var org := GameState.get_organization(org_id)
	return org != null and org.kind == Organization.OrgKind.POLITICAL_SYSTEM


# ------------------------------------------------------------------ writing

static func _write(t: Dictionary, world_seed: int, complete: bool) -> Dictionary:
	var index: int = t["index"]
	var theme := _theme(t)
	var names: Array = TITLES[theme]
	# Stepping through the names chapter by chapter, so two quiet ages in a row
	# are not both called the same thing.
	var title: String = names[(absi(hash([world_seed, theme])) + index) % names.size()]
	# An age of thought is named for the doctrine it belonged to.
	if theme == "thought":
		if not t["creeds"].is_empty():
			title = "%sの時代" % String(t["creeds"].back()[0])
		elif not t["doctrines"].is_empty():
			title = "%sの時代" % String(t["doctrines"].back())
	# And one of war or upheaval for the thing it is remembered by, if that has a name.
	var called := _named_after(t, theme, complete)
	if called != "":
		title = called
	return {
		"index": index,
		"number": index + 1,
		"start_year": index * CHAPTER_YEARS,
		"end_year": (index + 1) * CHAPTER_YEARS,
		"title": title,
		"theme": theme,
		"lines": _lines(t),
		"moments": t["moments"],
		"births": t["births"],
		"deaths": t["deaths"],
		"complete": complete,
	}


## A war or a fallen country names its age from the day it happens. One murder or one
## rising is only what an age is remembered by once the age is over.
static func _named_after(t: Dictionary, theme: String, complete: bool) -> String:
	match theme:
		"war":
			for entry: Array in t["wars"]:
				if entry[2] != "":
					return "%sの時代" % entry[2]
			# Begun in the chapter before, which is the one called after it.
			for entry: Array in t["war_ends"]:
				if entry[3] != "":
					return "%sの終わる時代" % entry[3]
		"fall":
			if t["refounding_name"] != "":
				return "%sの時代" % t["refounding_name"]
		"turmoil":
			if not complete:
				return ""
			for entry: Array in t["incidents"]:
				if entry[2] != "":
					return "%sの時代" % entry[2]
			if t["regime_name"] != "":
				return "%sの時代" % t["regime_name"]
	return ""


## What the age was most about. Ruptures outweigh splits, splits outweigh
## weather, and an age with none of it is a peaceful one.
static func _theme(t: Dictionary) -> String:
	var harsh := 0
	var worst := ""
	var worst_count := 0
	for id in t["calamities"]:
		harsh += int(t["calamities"][id])
		if int(t["calamities"][id]) > worst_count:
			worst_count = int(t["calamities"][id])
			worst = id
	var bounty := 0
	for id in t["blessings"]:
		bounty += int(t["blessings"][id])

	var scores := {
		"war": t["wars"].size() * 8 + t["war_ends"].size() * 5 + int(t["battles"]),
		"fall": t["refoundings"].size() * 6,
		"turmoil": t["incidents"].size() * 3 + int(t["regimes"]) * 3,
		"division": t["house_branches"].size() + t["other_branches"].size(),
		"faith": t["faiths"].size() * 3,
		"calamity": harsh * 2,
		"bounty": bounty * 2,
		"decline": int(t["extinctions"].size() * 1.5),
		"thought": t["doctrines"].size() * 3 + t["creeds"].size() * 3,
	}
	# Ties go to whichever comes first here: a split that matched the deaths
	# is the more interesting half of the story.
	var best := "peace"
	var best_score := 1
	for key in ["war", "fall", "turmoil", "faith", "thought", "calamity", "division", "decline",
			"bounty"]:
		if int(scores[key]) > best_score:
			best = key
			best_score = int(scores[key])
	if best == "calamity":
		return worst if TITLES.has(worst) else "drought"
	if int(t["index"]) == 0 and (best == "peace" or best == "division"):
		return "dawn"
	return best


static func _lines(t: Dictionary) -> Array[String]:
	var lines: Array[String] = []
	var rulers: Array = t["rulers"]
	if rulers.size() >= 2:
		lines.append("国の長は%d度替わり、%sの代でこの章は閉じる" % [rulers.size(), rulers.back()])
	elif rulers.size() == 1:
		lines.append("%sが国の長に立った" % rulers[0])
	elif not String(t["ruler"]).is_empty():
		lines.append("%sの治世が続いた" % t["ruler"])

	if not t["refoundings"].is_empty():
		lines.append("%s国が倒れ、%sが興った" % [ChronicleText.in_event(t["refounding_name"]),
			"、".join(t["refoundings"])])
	elif int(t["regimes"]) == 1 and t["regime_name"] != "":
		lines.append("%s統治のかたちが覆った" % ChronicleText.in_event(t["regime_name"]))
	elif int(t["regimes"]) > 0:
		lines.append("統治のかたちが%d度覆った" % t["regimes"])

	for entry in t["wars"]:
		var war := String(entry[2])
		if entry[0] == "renewal":
			lines.append("休戦が破れ、%s（%d年）" % ["ふたたび戦が起きた" if war == ""
				else war + "が起きた", entry[1]])
		else:
			lines.append("国が二つに割れ、%sが始まった（%d年）" % ["内戦" if war == "" else war, entry[1]])
	for entry in t["war_ends"]:
		lines.append("%sが%sに終わった（%d年）" % [ChronicleText.war_span(entry[2], entry[3]),
			CivilWar.outcome_label(entry[0]), entry[1]])

	if not t["greats"].is_empty():
		lines.append("%sが歴史に名を刻んだ" % _some(t["greats"], "人"))
	if not t["hereditary"].is_empty():
		lines.append("%sが家職となった" % _some(t["hereditary"], "座"))
	elif int(t["regencies"]) > 0:
		lines.append("摂政が%d度立った" % t["regencies"])
	if not t["doctrines"].is_empty():
		lines.append("%sが説かれた" % _some(t["doctrines"], "の思想"))
	for entry in t["creeds"].slice(0, 2):
		lines.append("%sが%sを国是とした" % [entry[1], entry[0]])
	if int(t["quarrels"]) > 0:
		var worst := String(t["quarrel_name"])
		var held := "宮廷で政争が%d度あり" % t["quarrels"]
		if worst != "":
			held = "宮廷で%sが起き" % worst if int(t["quarrels"]) == 1 \
				else "宮廷で%sをはじめ政争が%d度あり" % [worst, t["quarrels"]]
		lines.append("%s%s" % [held,
			"、%sが失脚した" % _some(t["falls"], "家") if not t["falls"].is_empty()
				else "、いずれも痛み分けに終わった"])

	if not t["incidents"].is_empty():
		var parts: Array[String] = []
		for entry in t["incidents"]:
			parts.append("%s（%d年）" % [entry[2] if entry[2] != "" else entry[0], entry[1]])
		lines.append("%sが起きた" % "・".join(parts))

	if not t["faiths"].is_empty():
		lines.append("新たな信仰、%sが生まれた" % "・".join(t["faiths"]))
	if not t["house_branches"].is_empty():
		lines.append("%sが分かれ出た" % _some(t["house_branches"], "家"))
	if not t["extinctions"].is_empty():
		lines.append("%sが絶えた" % _some(t["extinctions"], "家"))

	var harsh := _disaster_names(t["calamities"])
	if not harsh.is_empty():
		lines.append("%sが世を襲った" % "・".join(harsh))
	var kind := _disaster_names(t["blessings"])
	if not kind.is_empty():
		lines.append("%sに恵まれた" % "・".join(kind))

	if not t["struck_places"].is_empty():
		lines.append("%sがあった" % _some(t["struck_places"], "件"))

	if lines.size() <= 1 and t["incidents"].is_empty() and t["house_branches"].is_empty():
		lines.append("大きな出来事のない、穏やかな時が流れた")
	return lines.slice(0, MAX_LINES)


static func _some(names: Array, unit: String) -> String:
	if names.size() <= 3:
		return "・".join(names)
	return "%s ほか%d%s" % ["・".join(names.slice(0, 3)), names.size() - 3, unit]


static func _disaster_names(counts: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for id in counts:
		var def := ContentRegistry.get_disaster(StringName(id))
		if def != null:
			out.append(def.display_name)
	return out
