class_name EraTale
extends RefCounted

## Tells one half-century: the sentences of EraBook.
##
## Each of the things a chapter could speak of is a story — {part, tick, weight,
## say} — and `say` is only asked for its words once it is known which of them
## are told, and in what order, because what somebody is called depends on
## whether they have been named already. The weightiest are taken until the
## chapter is as long as a reader will sit through; whole stories are left out,
## never cut.
##
## People are given the surname they went by then, not the one they died with, so
## that an old chapter does not change when a widow marries again.

## How long the prose of one chapter may run, in characters, and how much of that is
## there for the taking by what is only worth a line when little else happened.
const LENGTH := 520
const SHORT := 340
const WORTH_ROOM := 25.0
## What people did when the times came to their door is lighter than what became of
## the country. It never takes the room of anything else: it has what the page has left,
## and the best of it, if it is a story at all, this much more of its own.
const ROOM_FOR_A_DEED := 150
const WORTH_A_DEED := 19.0
## Parts of a chapter, a paragraph or two each: what it opens with and the largest thing
## in it, the rest of what was done, what people did when the times came to their own
## door (逸話), what was thought and prayed, and the land.
enum { OPENING, DEEDS, TRIALS, THOUGHT, LAND }

## Years within which a calamity is still felt when a country breaks.
const FELT_FOR := 15
## The share of the discontent there can be at which people speak of it.
const RESTLESS := 0.4
## What goes along the roads in a season, from where it is worth a word if it stops.
const BUSY_ROADS := 5.0
## Years at the head of a state that make the end of a house worth telling for it.
const RULED_LONG := 15


## Whose book is being written, and what it has said so far.
class Voice:
	var index := 0
	var from := 0
	var until := 0            # the first season of the next chapter
	var now := 0              # the last one it knows of
	var complete := true
	var age: Dictionary = {}
	var named_after: StringName = &""
	var known := {}           # who and what has been named, by id
	var risen := {}           # the bodies whose rise has been told
	var broken := {}          # the falls and splits told, by event id
	var given := {}           # given name -> who bears it here
	var year := -1            # the last year written
	var at := 0               # the season being told of: states go by the name they had then


## `named_after` is the event the chapter is called after: whatever else is left
## out, that is told.
static func tell(index: int, age: Dictionary, complete: bool, named_after := &"") -> Dictionary:
	var voice := _voice(index, age, complete)
	voice.named_after = named_after
	var stories := _stories(voice)
	for story in stories:
		if named_after != &"" and (story["about"] as Array).has(named_after):
			story["weight"] = maxf(float(story["weight"]), 61.0)
	stories.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["weight"] != b["weight"]:
			return a["weight"] > b["weight"]
		return a["tick"] < b["tick"] if a["tick"] != b["tick"] else a["order"] < b["order"])
	_open_with(stories)
	# How long each would be by itself, which is a little more than it will take
	# up among the others: names already said are said short.
	# Once one has had to be left out, nothing lighter is let in ahead of it.
	var chosen: Array[Dictionary] = []
	var length := 0
	var full := false
	for story in stories:
		if story["part"] == TRIALS:
			continue
		var must: bool = float(story["weight"]) >= 60.0 or story.get("must", false)
		if full and not must:
			continue
		var alone := _say(story, _voice(index, age, complete)).length()
		if not must and length + alone > (LENGTH if float(story["weight"]) >= WORTH_ROOM else SHORT):
			full = true
			continue
		length += alone
		chosen.append(story)
	var first := true
	for story in stories:
		if story["part"] != TRIALS:
			continue
		var alone := _say(story, _voice(index, age, complete)).length()
		# What the age is called after is told whatever its length.
		if float(story["weight"]) >= 60.0 or length + alone <= SHORT \
				or first and float(story["weight"]) >= WORTH_A_DEED and length + alone <= LENGTH + ROOM_FOR_A_DEED:
			length += alone
			chosen.append(story)
			first = false
	var told := _compose(_voice(index, age, complete), chosen)
	var paragraphs: Array[String] = []
	for paragraph: String in told:
		if paragraph != "":
			paragraphs.append(paragraph)
	var about := {}
	for story in chosen:
		for id: StringName in story["about"]:
			about[id] = true
		about.merge(story["takes"])
	return {"paragraphs": paragraphs, "gist": _gist(told, chosen, _voice(index, age, complete)), "told": about}


static func _say(story: Dictionary, v: Voice) -> String:
	v.at = maxi(v.from, int(story["tick"]))
	return (story["say"] as Callable).call(v)


## What the age was most about is told first, whenever in it that was, with what
## became of the crown until then. An age with nothing so large in it opens with
## whoever had the crown.
static func _open_with(stories: Array[Dictionary]) -> void:
	var largest: Dictionary = {}
	for story in stories:
		if story["part"] == DEEDS and (float(story["weight"]) >= 60.0 or story.has("reigns")):
			largest = story
			break
	if largest.is_empty():
		return
	largest["part"] = OPENING
	for story in stories:
		if story.has("reigns") and int(story["tick"]) <= int(largest["tick"]) \
				or story["part"] == DEEDS and story["tick"] == largest["tick"] and float(story["weight"]) >= 80.0:
			story["part"] = OPENING
	# A truce broken there was made first: whatever passed between the same two states
	# before it in this age comes with it.
	for later in stories:
		var sides := _sides_of(later) if later["part"] == OPENING else []
		if sides.is_empty():
			continue
		for story in stories:
			if story["part"] == DEEDS and int(story["tick"]) < int(later["tick"]) and _sides_of(story) == sides:
				story["part"] = OPENING


## The two states a story of a war, or of a country come apart, is about, or [].
static func _sides_of(story: Dictionary) -> Array:
	var e := HistoryLog.find_event(story["about"][0]) if not (story["about"] as Array).is_empty() else null
	if e == null:
		return []
	var out: Array[String] = []
	var war: Dictionary = Timeline.facts()["wars"].get(String(e.payload.get("war_id", e.event_id)), {})
	if not war.is_empty():
		out = [String(war["a"]), String(war["b"])]
	elif e.event_type == HistoryEvent.EventType.SCHISM and EraBook._sort_of(e) == "seceded":
		out = [String((e.payload.get("organization", {}) as Dictionary).get("parent_org_id", "")), String(e.subject_org_id)]
	out.sort()
	return out


static func _voice(index: int, age: Dictionary, complete: bool) -> Voice:
	var v := Voice.new()
	v.index = index
	v.from = index * EraBook.CHAPTER_TICKS
	v.until = v.from + EraBook.CHAPTER_TICKS
	v.now = mini(v.until - 1, SimClock.current_tick)
	v.complete = complete
	v.age = age
	return v


static func _compose(v: Voice, chosen: Array[Dictionary]) -> Array:
	var ordered := chosen.duplicate()
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a["part"] != b["part"]:
			return a["part"] < b["part"]
		return a["tick"] < b["tick"] if a["tick"] != b["tick"] else a["order"] < b["order"])
	var out: Array[String] = [""]
	var part := OPENING
	for story: Dictionary in ordered:
		# The fall of a country is a paragraph by itself.
		if story["part"] != part or float(story["weight"]) >= 80.0 and story["part"] in [OPENING, DEEDS] \
				and not story.get("scene", false):
			part = story["part"]
			v.year = -1
			if out[-1] != "":
				out.append("")
		out[-1] += _say(story, v)
	return out


## One sentence for a headline, out of the chapter's largest story: the one that
## calls it by its name, or else its first.
static func _gist(told: Array, chosen: Array[Dictionary], v: Voice) -> String:
	var best: Dictionary = {}
	for story in chosen:
		# A deed speaks for an age only where the age is called after it.
		if (story["part"] in [OPENING, DEEDS] or story["part"] == TRIALS and float(story["weight"]) >= 60.0) and not story.get("scene", false) \
				and (best.is_empty() or float(story["weight"]) > float(best["weight"])):
			best = story
	var text: String = _say(best, v) if not best.is_empty() else "".join(told)
	if not best.is_empty() and not (best["about"] as Array).is_empty():
		var name := EventNames.of_event(HistoryLog.find_event(best["about"][0]))
		for sentence in text.split("。", false):
			if name != "" and sentence.contains(name):
				return sentence + "。"
	return text.get_slice("。", 0) + "。"


# =================================================================== choosing

static func _stories(v: Voice) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	_scene(out, v)
	# A country can be founded anew and split the same season: in that order.
	for e: HistoryEvent in v.age["refounded"]:
		_offer(out, DEEDS, e.tick, 95, _refounding.bind(e), [e], _first_rulers(v, [String(e.subject_org_id)]))
	for e: HistoryEvent in v.age["war"]:
		_offer(out, DEEDS, e.tick, 100, _war.bind(e), _with_its_end(v, e), _first_rulers(v, [String(e.payload["war"].get("side_b", ""))]))
	for e: HistoryEvent in v.age["peace_made"]:
		if not _began_here(v, e):
			_offer(out, DEEDS, e.tick, 80, _war_ends.bind(e), [e])
	for e: HistoryEvent in v.age["seceded"]:
		_offer(out, DEEDS, e.tick, 88, _secession.bind(e), [e], _first_rulers(v, [String(e.subject_org_id)]))
	for e: HistoryEvent in v.age["overturned"]:
		_offer(out, DEEDS, e.tick, 82, _overturn.bind(e), [e])
	for e: HistoryEvent in v.age["incident"]:
		if not _part_of_a_fall(v, e):
			_offer(out, DEEDS, e.tick, 72, _incident.bind(e), [e])
	_reign_stories(out, v)
	_court(out, v)
	_houses(out, v)
	_trials(out, v)
	_thoughts(out, v)
	_heaven(out, v)
	_land(out, v)
	if out.all(func(s: Dictionary) -> bool: return s.get("scene", false) or s["part"] == LAND):
		_offer(out, DEEDS, v.from, 30, func(w: Voice) -> String:
			return "大きな出来事のない、穏やかな時が流れた。" if w.complete else "いまのところ、書き留めるほどの出来事はない。")
	return out


## `about` is the events a story tells of; `takes` the accessions told with it.
static func _offer(out: Array[Dictionary], part: int, tick: int, weight: float, say: Callable,
		about: Array[HistoryEvent] = [], takes := {}) -> void:
	out.append({"part": part, "tick": tick, "weight": weight, "order": out.size(), "say": say, "takes": takes,
		"about": about.map(func(e: HistoryEvent) -> StringName: return e.event_id)})


## The accession that is told with the founding of a state.
static func _first_rulers(v: Voice, states: Array) -> Dictionary:
	var out := {}
	for id: String in states:
		var first := _first_of(StringName(id))
		if not first.is_empty() and int(first["start"]) <= v.now:
			out[first["event"]] = true
	return out


static func _first_of(state: StringName) -> Dictionary:
	for reign in EraBook.reigns():
		if reign["state"] == state:
			return reign
	return {}


## Whether a war that ended here also began here, and so is told whole already.
static func _began_here(v: Voice, e: HistoryEvent) -> bool:
	return (v.age["war"] as Array).any(func(w: HistoryEvent) -> bool:
		return String(w.event_id) == String(e.payload.get("war_id", "")))


## A war and, if it was over within the chapter, the end of it, which is told with it.
static func _with_its_end(v: Voice, e: HistoryEvent) -> Array[HistoryEvent]:
	var out: Array[HistoryEvent] = [e]
	for ended: HistoryEvent in v.age["peace_made"]:
		if String(ended.payload.get("war_id", "")) == String(e.event_id):
			out.append(ended)
	return out


## A rising or a capital taken that brought a state down the same season.
static func _part_of_a_fall(v: Voice, e: HistoryEvent) -> bool:
	for sort: String in ["refounded", "overturned", "war"]:
		for fall: HistoryEvent in v.age[sort]:
			if fall.tick == e.tick and String(e.payload.get("incident_kind", "")) in ["uprising", "capital_seizure"]:
				return true
	return false


# ===================================================================== naming

## A year, or the same one again.
static func _year(v: Voice, tick: int) -> String:
	var y := ChronicleText.year_of(tick)
	if y == v.year:
		return "同じ年"
	v.year = y
	return ChronicleText.year_label(y)


## Somebody by the surname of the house they were of then: in full the first
## time, by their given name after that.
static func _who(v: Voice, person: NotableIndividual, house_id: StringName) -> String:
	if person == null:
		return "名の伝わらぬ者"
	var bearer: Variant = v.given.get(person.given_name)
	if v.known.has(person.person_id) and bearer == person.person_id:
		return person.given_name
	v.known[person.person_id] = true
	if bearer == null:
		v.given[person.given_name] = person.person_id
	return _styled(person, house_id)


static func _styled(person: NotableIndividual, house_id: StringName) -> String:
	var house := GameState.get_organization(house_id)
	if house == null or house_id == person.house_org_id:
		return person.full_name
	return "%s・%s" % [house.formal_name().trim_suffix(HouseNaming.HOUSE_SUFFIX), person.given_name]


## A house or another body: a house with its 氏 the first time, without after.
static func _org(v: Voice, id: Variant) -> String:
	var org := GameState.get_organization(StringName(str(id)))
	if org == null:
		return "名も残らぬもの"
	if org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
		v.known[org.org_id] = true
		return EraBook.state_name(org, v.at)
	if v.known.has(org.org_id):
		return org.short_name()
	v.known[org.org_id] = true
	return org.formal_name()


static func _orgs(v: Voice, ids: Array, most := 3) -> String:
	var names: Array[String] = []
	for id: Variant in ids.slice(0, most):
		names.append(_org(v, id))
	return "・".join(names) + ("ら" if ids.size() > most else "")


static func _place(id: Variant) -> String:
	var s: SettlementState = GameState.world.settlements.get(StringName(str(id)))
	return s.display_name if s != null else "ある地"


## Steps through the shapes chapter by chapter, so that two running never open
## with the same words.
static func _turn(v: Voice, shapes: Array[String], salt: String) -> String:
	return shapes[(ChronicleText.variant(shapes.size(), 0, &"era", salt) + v.index) % shapes.size()]


static func _pick(shapes: Array[String], e: HistoryEvent, salt := "era") -> String:
	return shapes[ChronicleText.variant(shapes.size(), e.tick, e.subject_org_id, salt)]


## 「（エレ谷の変）」, for something the sentence has already said happened.
static func _called(e: HistoryEvent) -> String:
	var name := EventNames.of_event(e)
	return "（%s）" % name if name != "" else ""


static func _years(from: int, to: int) -> int:
	return maxi(0, int((to - from) / SimConfig.TICKS_PER_YEAR))


## When a reign ended, or `now` if it had not by then.
static func _end_of(reign: Dictionary, now: int) -> int:
	return mini(int(reign["end"]), now) if int(reign["end"]) >= 0 else now


## 「7つ」, or 「10」 from where つ cannot count any more.
static func many(n: int) -> String:
	return "%dつ" % n if n <= 9 else str(n)


static func _house_of(e: HistoryEvent, person: NotableIndividual) -> StringName:
	return StringName(e.payload.get("house", person.house_org_id if person != null else &""))


## The reign a state was under in a given season.
static func _reign_at(state: StringName, tick: int) -> Dictionary:
	var found := {}
	for reign in EraBook.reigns():
		if reign["state"] == state and int(reign["start"]) < tick and (int(reign["end"]) < 0 or int(reign["end"]) >= tick):
			found = reign
	return found


static func _title_at(reign: Dictionary) -> String:
	var tenure := _tenure(reign)
	return tenure.title if tenure != null and tenure.title != "" else "国の長"


static func _tenure(reign: Dictionary) -> RoleTenure:
	var person := GameState.get_person(reign.get("person", &""))
	if person != null:
		for tenure in person.role_history:
			if tenure.start_event_id == reign["event"] and tenure.org_id == reign["state"]:
				return tenure
	return null


# ================================================================== the opening

static func _scene(out: Array[Dictionary], v: Voice) -> void:
	out.append({"part": OPENING, "tick": -1, "weight": 1000.0, "order": -1, "scene": true, "say": _say_scene, "about": [],
		"takes": {_first_of_all(): true} if v.index == 0 else {}})


static func _first_of_all() -> StringName:
	return EraBook.reigns()[0]["event"] if not EraBook.reigns().is_empty() else &""


## Who had the country when the chapter begins.
static func _say_scene(v: Voice) -> String:
	if v.index == 0:
		if EraBook.reigns().is_empty():
			return "開闢の年、諸家はひとつの国に束ねられた。"
		var first := EraBook.reigns()[0]
		var founder := GameState.get_person(first["person"])
		return "開闢の年、%sの%sが諸家を束ね、%sの初代の%sとなった。" % [_org(v, first["house"]), _first_mention(v, founder),
			_org(v, first["state"]), _title_at(first)]
	var states: Array[Organization] = []
	for polity in GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false):
		if polity.founding_tick < v.from and (polity.dissolved_tick < 0 or polity.dissolved_tick > v.from):
			states.append(polity)
	if states.is_empty():
		return ""
	if states.size() > 1:
		var ids: Array = states.map(func(s: Organization) -> StringName: return s.org_id)
		var war := _war_under_way(v.from)
		var at_war := ""
		if not war.is_empty():
			at_war = EventNames.of_id(StringName(war["id"]))
			at_war = at_war if at_war != "" else "内戦"
			var apart := ids.filter(func(id: StringName) -> bool: return id != war["a"] and id != war["b"])
			if not apart.is_empty() and apart.size() == ids.size() - 2:
				return "%sの決着はつかず、%sと%sは戦を続け、%sがその傍らに立ったまま、この時代を迎えた。" % [at_war,
					_org(v, war["a"]), _org(v, war["b"]), _orgs(v, apart)]
			return "%sの決着はつかず、国は%sに分かれて戦ったまま、この時代を迎えた。" % [at_war, _orgs(v, ids)]
		return "国は%sに分かれたまま、この時代を迎えた。" % _orgs(v, ids)
	var state := states[0]
	# Whoever took the seat in the very first season is told of with the reigns that
	# follow; the chapter opens on whom they took it from.
	var reign := _reign_at(state.org_id, v.from)
	if reign.is_empty():
		return "%sは、長のいないままこの時代を迎えた。" % _org(v, state.org_id)
	var ruler := GameState.get_person(reign["person"])
	var words := {"state": _org(v, state.org_id), "title": _title_at(reign), "who": _who(v, ruler, reign["house"]),
		"n": _years(reign["start"], v.from) + 1,
		"old": _years(state.founding_tick, v.from)}
	var shapes: Array[String] = ["{year}、{state}を率いていたのは{title}{who}である。",
		"この時代は、{state}の{title}{who}の治世{n}年目に始まる。",
		"興って{old}年を数える{state}は、{title}{who}のもとにあった。",
		"{who}が{state}の{title}となって{n}年目に、この時代は始まる。",
		"時の{title}は{who}。{state}は興って{old}年を経ていた。"]
	var shape := _turn(v, shapes, "scene")
	if shape.contains("{year}"):
		words["year"] = _year(v, v.from)
	return shape.format(words)


static func _first_mention(v: Voice, person: NotableIndividual) -> String:
	if person == null:
		return "名の伝わらぬ者"
	v.known[person.person_id] = true
	v.given[person.given_name] = person.person_id
	return person.given_name


## The war being fought in a given season, as Timeline keeps it, with its "id"; or {}.
static func _war_under_way(tick: int) -> Dictionary:
	var facts := Timeline.facts()
	for war_id: String in facts["war_order"]:
		var war: Dictionary = facts["wars"][war_id]
		if int(war["start"]) < tick and (int(war["end"]) > tick or int(war["end"]) < 0
				and GameState.war_by_id(StringName(war_id)) != null):
			return {"id": war_id, "a": war["a"], "b": war["b"]}
	return {}


## Whether a state stood after a war besides the two that fought it.
static func _others_stood(e: HistoryEvent) -> bool:
	var fought := [String(e.payload.get("side_a", "")), String(e.payload.get("side_b", ""))]
	return GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false).any(
		func(s: Organization) -> bool: return s.founding_tick <= e.tick and not String(s.org_id) in fought \
			and (s.dissolved_tick < 0 or s.dissolved_tick > e.tick))


# =============================================================== falls and wars

## What had been wearing a country down when it broke: a calamity still felt, a
## people dying out, or a discontent the world was full of. "" where the record
## shows none of them.
static func _before_the_fall(v: Voice, tick: int) -> String:
	var fell := _calamity_before(tick, FELT_FOR)
	if not fell.is_empty():
		return "%sの%sの傷がまだ癒えぬ" % [_year(v, fell[0]), ContentRegistry.get_disaster(fell[2]).display_name]
	var then := _count_at(tick - 40 * SimConfig.TICKS_PER_YEAR, Annals.POPULATION)
	var now := _count_at(tick, Annals.POPULATION)
	if then > 0.0 and now < then * 0.6:
		return "四十年のうちに民が%s人から%s人にまで減った" % [_round(then), _round(now)]
	if _count_at(tick, Annals.UNREST) >= RESTLESS:
		return _turn(v, ["民の不満が積もりに積もった", "怨嗟の声が国じゅうに満ちた", "民の怒りがもはや抑えられなくなった"], "eve")
	return ""


## The last calamity to have struck the whole world within so many years, as
## Timeline keeps it, or [].
static func _calamity_before(tick: int, years: int) -> Array:
	var all: Array = Timeline.facts()["calamities"]
	for i in range(all.size() - 1, -1, -1):
		var fell: Array = all[i]
		var def := ContentRegistry.get_disaster(fell[2])
		var e := HistoryLog.find_event(fell[3])
		if def != null and not def.is_benevolent and e != null and not e.payload.has("target_settlement_id") \
				and int(fell[0]) < tick and _years(fell[0], tick) <= years:
			return fell
	return []


## One of the numbers of the annals as last noted by a season, or -1.
static func _count_at(tick: int, column: int) -> float:
	var last := -1.0
	for row: Array in GameState.world.annals:
		if int(row[Annals.TICK]) > tick:
			break
		last = float(row[column])
	return last


const _GROWN := {
	"民衆": ["いつしか民の怒りの集まる先となっていた。", "暮らしに窮した人々の拠り所となっていた。",
		"声をあげられぬ者たちに代わって声をあげ、人を集めていた。"],
	"武力": ["いつしか都をうかがうだけの兵を養っていた。", "国の命じるままには動かぬ軍勢を抱えるようになっていた。",
		"国の兵に劣らぬ武力を備えるに至った。"],
	"実力": ["いつしか国の富と人を握るまでになっていた。", "長よりも多くの人と財を動かすようになっていた。",
		"年ごとに人と財を集め、国を支える側から国を動かす側へ回っていた。"],
	"信仰": ["いつしか民の祈りを一身に集めるまでになっていた。", "長の言葉よりも重い言葉をもつようになっていた。"],
	"議会": ["いつしか議場の多数を握るまでになっていた。", "議場で並ぶ者のない勢いを得ていた。"],
}
const _GROWN_OTHERWISE: Array[String] = ["いつしか国と並ぶほどの力を持つに至っていた。", "国と張り合うだけの力を蓄えていた。"]


## Where the body that brought a state down had come from and what it had grown
## into, as a sentence that goes before the deed.
static func _challenger(v: Voice, org_id: StringName, ground: String, tick: int) -> String:
	if v.risen.has(org_id) or GameState.get_organization(org_id) == null:
		return ""
	v.risen[org_id] = true
	var shapes: Array[String] = []
	shapes.assign(_GROWN.get(ground, _GROWN_OTHERWISE))
	var grown := _turn(v, shapes, "grown")
	var born := HistoryLog.find_event(Timeline.facts()["founded"].get(org_id, &""))
	var fresh := not v.known.has(org_id)
	var name := _org(v, org_id)
	if not fresh or born == null or born.event_type != HistoryEvent.EventType.SCHISM or born.tick <= 0:
		return "%sは、%s" % [name, grown]
	var again := _toppled_before(v, org_id, tick)
	if again != "":
		return "%s%sは、ふたたび%s" % [again, name, grown.trim_prefix("いつしか")]
	var reason := String(born.payload.get("reason", "")).get_slice("、", 0)
	var fell := _calamity_before(born.tick, 8)
	if not fell.is_empty():
		reason = "%sの%s" % [ChronicleText.year(fell[0]), ContentRegistry.get_disaster(fell[2]).display_name]
	return "%s%sに生まれた%sは、%s" % ["%sのなか、" % reason if reason != "" and fell.is_empty()
		else ("%sをくぐって" % reason if reason != "" else ""), _year(v, born.tick), name, grown]


## 「215年に尚武の軍事評議制を倒した」, for a body that has done it before; not by what
## this chapter has still to tell.
static func _toppled_before(v: Voice, org_id: StringName, tick: int) -> String:
	var out := ""
	for i in int(tick / EraBook.CHAPTER_TICKS) + 1:
		for sort: String in ["war", "refounded"]:
			for e: HistoryEvent in EraBook._noted[i][sort]:
				if e.tick < tick and StringName(e.payload.get("claimant_org_id", "")) == org_id \
						and (e.tick < v.from or v.broken.has(e.event_id)):
					var old := e.subject_org_id if sort == "war" \
						else StringName((e.payload.get("organization", {}) as Dictionary).get("parent_org_id", ""))
					out = "%sに%s%s" % [ChronicleText.year(e.tick), _brief_name(old, e.tick), "から国の半ばを奪った" if sort == "war" else "を倒した"]
	return out


static func _leader_of(v: Voice, e: HistoryEvent) -> String:
	var person := GameState.get_person(StringName(e.payload.get("claimant_leader_id", "")))
	return "%sの率いる" % _who(v, person, Biography._house_before(person, e)) if person != null else ""


## A state that fell and the one that took its place: what it came out of, who did
## it, whose long rule ended with it, and who sat down in the empty seat.
static func _refounding(v: Voice, e: HistoryEvent) -> String:
	var old := GameState.get_organization(StringName((e.payload.get("organization", {}) as Dictionary).get("parent_org_id", "")))
	var ground := String(e.payload.get("reason", ""))
	var claimant := StringName(e.payload.get("claimant_org_id", ""))
	var out := ""
	var trigger: HistoryEvent = null
	for rupture: HistoryEvent in v.age["incident"]:
		if rupture.tick == e.tick and String(rupture.payload.get("incident_kind", "")) in ["uprising", "capital_seizure"]:
			trigger = rupture
	var before := _challenger(v, claimant, ground, e.tick)
	v.broken[e.event_id] = true
	var words := {"body": _org(v, claimant) if GameState.get_organization(claimant) != null else "力を得た者たち", "lead": _leader_of(v, e), "old": _org(v, old.org_id) if old != null else "国",
		"n": _years(old.founding_tick, e.tick) if old != null else 0, "called": _called(e),
		"new": _org(v, e.subject_org_id)}
	# Not named the sentence before, because the chapter has met it already: named here.
	words["band"] = words["lead"] + "一団" if words["lead"] != "" and before != "" else words["lead"] + words["body"]
	words["eve"] = _before_the_fall(v, e.tick) if ground in ["民衆", "武力"] else ""
	words["year"] = _year(v, e.tick)
	if trigger != null and String(trigger.payload.get("incident_kind", "")) == "uprising":
		words["place"] = _place(trigger.payload.get("worst_settlement", ""))
		out = "{eve}{year}、{place}を筆頭に国じゅうの民が立ち上がった%s。" % _called(trigger)
		if ground == "民衆":
			out += "{lead}{body}はその先頭に立って{n}年続いた{old}を倒し、{new}を興した。"
		else:
			out += "その混乱のなかで、{lead}{body}が{n}年続いた{old}を倒し{called}、{new}を興した。"
	elif trigger != null:
		var capital := CivilWar.capital_of(old) if old != null else null
		words["place"] = capital.display_name if capital != null else "都"
		out = "{eve}{year}、{lead}兵が都を押さえ{called}、{n}年続いた{old}は倒れた。代わって興ったのが{new}である。"
	elif ground == "民衆":
		out = "{eve}{year}、{lead}{body}が{n}年続いた{old}を倒し{called}、{new}を興した。"
	else:
		var shapes: Array[String] = ["{year}、{band}は{n}年続いた{old}を倒し{called}、{new}を興した。",
			"{year}、{band}の前に、{n}年続いた{old}は崩れ去った{called}。そのあとに興ったのが{new}である。",
			"{n}年続いた{old}が倒れたのは{year}である{called}。{band}が、代わって{new}を興した。",
			"そして{year}、{old}は{n}年の歴史を閉じた{called}。倒したのは{band}で、新しい国は{new}と名乗った。"]
		# 「130年続いた」 beside 「130年」 is the first country's age twice over.
		if int(words["n"]) == ChronicleText.year_of(e.tick):
			for i in shapes.size():
				shapes[i] = shapes[i].replace("{n}年続いた{old}", "開闢以来の{old}").replace("は{n}年の歴史を閉じた", "は開闢以来の歴史を閉じた")
		out = _turn(v, shapes, "fall")
	return before + out.format(words) + _who_rose(v, e, old)


## Whose rule ended, and who sat down in the seat of what replaced it.
static func _who_rose(v: Voice, e: HistoryEvent, old: Organization) -> String:
	var fallen := _reign_at(old.org_id, e.tick) if old != null else {}
	var first := _first_of(e.subject_org_id)
	var out := ""
	if not fallen.is_empty():
		var ruler := GameState.get_person(fallen["person"])
		var name := _ruler_then(v, fallen, _title_at(fallen))
		if not first.is_empty() and first["person"] == fallen["person"]:
			return "%sは、倒された国の長でありながら、新しい国の%sの座にも就いた。" % [name, _title_at(first)]
		out = "%sは座を追われ" % name
	if first.is_empty() or int(first["start"]) > v.now:
		return out + "た。" if out != "" else ""
	var risen := GameState.get_person(first["person"])
	var held := _held_by(fallen.get("house", &""), old, e.tick)
	var seat := "%sの座には%sが迎えられた。" % [_title_at(first), _who(v, risen, first["house"])]
	if fallen.is_empty():
		return "初代の" + seat
	out += "、" + seat
	out += _old_scores(v, fallen["house"], GameState.get_person(StringName(e.payload.get("claimant_leader_id", ""))), e)
	if first["house"] == fallen["house"]:
		return out + "国は改まっても、長は同じ%sから出たのである。" % _org(v, first["house"])
	if held >= 40:
		out += "%sが国を率いた%d年は、ここに終わった。" % [_org(v, fallen["house"]), held]
	elif _first_crown(first):
		out += "%sが国の長を出すのは、これが初めてである。" % _org(v, first["house"])
	return out


## The head of a state as they are met in a larger story. Somebody the chapter has
## not named yet came to the seat since it opened, and it is said when and after
## whom, or the reader is left with the one they were told of before.
static func _ruler_then(v: Voice, reign: Dictionary, title: String) -> String:
	var person := GameState.get_person(reign["person"])
	var met: bool = person == null or v.known.has(person.person_id)
	var before := _reign_before(reign)
	var name := "%s%s" % [title, _who(v, person, reign["house"])]
	if met or int(reign["start"]) < v.from:
		return name
	var year := ChronicleText.year(reign["start"])
	if not before.is_empty() and v.known.has(before["person"]) and before["person"] != reign["person"]:
		return "%sの跡を%sに継いだ%s" % [_who(v, GameState.get_person(before["person"]), before["house"]), year, name]
	return "%sに立った%s" % [year, name]


## What had already passed between the house that fell and that of whoever brought
## it down, if anything had (Sagas).
static func _old_scores(v: Voice, fallen: StringName, victor: NotableIndividual, e: HistoryEvent) -> String:
	if victor == null or GameState.get_organization(fallen) == null:
		return ""
	for beat: Dictionary in Sagas.between(fallen, victor.house_org_id)["beats"]:
		if int(beat["tick"]) < e.tick:
			return "%sと%sのあいだには、%sの%s以来の因縁があった。" % [_org(v, fallen), _org(v, victor.house_org_id),
				ChronicleText.year(beat["tick"]), beat["name"] if beat["name"] != "" else String(beat["label"]).replace("　", "・")]
	return ""


## How long one house had had the headship of a state when it fell, without a break.
static func _held_by(house: StringName, state: Organization, tick: int) -> int:
	var since := tick
	var reigns := EraBook.reigns().filter(func(r: Dictionary) -> bool:
		return state != null and r["state"] == state.org_id and int(r["start"]) < tick)
	for i in range(reigns.size() - 1, -1, -1):
		if reigns[i]["house"] != house:
			break
		since = reigns[i]["start"]
	return _years(since, tick)


static func _first_crown(reign: Dictionary) -> bool:
	for other in EraBook.reigns():
		if int(other["start"]) >= int(reign["start"]):
			return true
		if other["house"] == reign["house"]:
			return false
		# Only somebody who ended there is followed through every match to see when.
		var ruler := GameState.get_person(other["person"])
		if ruler != null and ruler.house_org_id == reign["house"] and _house_at_end(other) == reign["house"]:
			return false
	return true


## The house whoever ruled was of when the reign ended: they may have married into
## another since it began. &"" while it lasts.
static func _house_at_end(reign: Dictionary) -> StringName:
	var tenure := _tenure(reign)
	var ended := HistoryLog.find_event(tenure.end_event_id) if tenure != null and tenure.end_tick >= 0 else null
	return Biography._house_before(GameState.get_person(reign["person"]), ended) if ended != null else &""


static func _war(v: Voice, e: HistoryEvent) -> String:
	var war: Dictionary = e.payload["war"]
	var a := StringName(war.get("side_a", ""))
	var b := StringName(war.get("side_b", ""))
	var out := ""
	v.broken[e.event_id] = true
	if String(war.get("cause", "")) == "renewal":
		out = ("%s、%sと%sは分かれた国を一つにしようと争い、戦になった%s。" if Timeline.is_first_war(e)
			else "%s、休戦は破れ、%sと%sはふたたび戦になった%s。") % [_year(v, e.tick), _org(v, a), _org(v, b), _called(e)]
	else:
		var split: HistoryEvent = HistoryLog.find_event(Timeline.facts()["founded"].get(b, &""))
		var lands: Array = split.payload.get("seceded_settlements", []) if split != null else []
		var claimant := StringName(e.payload.get("claimant_org_id", ""))
		var before := _challenger(v, claimant, String(war.get("ground", "")), e.tick)
		# Said already where the country fell and split the same season.
		var eve := _before_the_fall(v, e.tick) if before != "" else ""
		var reign := _reign_at(a, e.tick)
		var ruler := GameState.get_person(reign.get("person", &""))
		out = before + "%s%s、%s%sが%sを従えて%sに背き、%sを称した。国は二つに割れたのである%s。" % [eve, _year(v, e.tick),
			_leader_of(v, split) if split != null else "", _org(v, claimant),
			"%sの地方" % many(lands.size()) if lands.size() > 1 else (_place(lands[0]) if lands.size() == 1 else "国の半ば"),
			"%sの%s" % [_ruler_then(v, reign, _title_at(reign)), _org(v, a)] if ruler != null else _org(v, a),
			_org(v, b), _called(e)] + _first_head(v, b, StringName(split.payload.get("claimant_leader_id", "")) if split != null else &"")
	for ended: HistoryEvent in v.age["peace_made"]:
		if String(ended.payload.get("war_id", "")) == String(e.event_id):
			return out + _war_ends(v, ended)
	return out + ("戦はこの時代のうちには終わらなかった。" if v.complete else "戦はいまも続いている。") \
		if GameState.war_by_id(e.event_id) != null or v.complete and _ended_later(e, v) else out


static func _ended_later(e: HistoryEvent, v: Voice) -> bool:
	return int((Timeline.facts()["wars"].get(String(e.event_id), {}) as Dictionary).get("end", -1)) >= v.until


static func _war_ends(v: Voice, e: HistoryEvent) -> String:
	var p := e.payload
	var name := EventNames.of_event(e)
	var years := int(p.get("years", 0))
	var fought := int(p.get("battles", 0))
	var words := {"war": name if name != "" else "戦", "years": years, "fought": fought}
	var out := "{war}は{years}年に及び" if years > 0 else "{war}は一年のうちに片が付き"
	if fought > 1:
		out += "、{fought}度の合戦を経て"
	words["win"] = _org(v, p.get("winner", "")) if p.has("winner") else ""
	words["lose"] = _org(v, p.get("loser", "")) if p.has("loser") else ""
	words["year"] = _year(v, e.tick)
	var others := _others_stood(e)
	match String(p.get("outcome", "")):
		"restoration":
			out += "、{year}、{win}が{lose}を打ち破った。旧き秩序が" \
				+ ("、背いた地を取り戻したのである。" if others else "国を取り戻したのである。")
		"revolution":
			out += "、{year}、{win}が{lose}を打ち倒した。新しい秩序が" \
				+ ("、その地を手にしたのである。" if others else "国を手にしたのである。")
		"reunification", "annexation":
			out += "、{year}、{win}が{lose}を併せた。だが、国はなお一つではなかった。" if others \
				else "、{year}、{win}が{lose}を併せて、国はふたたび一つになった。"
		_:
			out += "、{year}、勝者のないまま矛が収められた。" \
				+ ("どちらの国も残った。" if others else "国は二つのまま残った。")
	var ruined: Array = p.get("attainted", [])
	if not ruined.is_empty():
		out += "敗れた側に立った%sは改易された。" % _orgs(v, ruined, 2)
	return out.format(words)


## A country come apart without a war: both halves go on.
static func _secession(v: Voice, e: HistoryEvent) -> String:
	var parent := StringName((e.payload.get("organization", {}) as Dictionary).get("parent_org_id", ""))
	var reason := String(e.payload.get("reason", "")).get_slice("、", 0)
	var out := "%s、%s%sから%sが分かれて立った%s。国は、戦になることなく二つに分かれたのである。" % [_year(v, e.tick),
		"%sを咎めて" % reason if reason != "" else "", _org(v, parent), _org(v, e.subject_org_id), _called(e)]
	return out + _first_head(v, e.subject_org_id)


## Who was the first to head a state that broke away. `leader` led it out.
static func _first_head(v: Voice, state: StringName, leader := &"") -> String:
	var first := _first_of(state)
	if first.is_empty() or int(first["start"]) > v.now:
		return ""
	var who := _who(v, GameState.get_person(first["person"]), first["house"])
	if leader != &"" and first["person"] == leader:
		return "%sは、そのまま初代の%sとなった。" % [who, _title_at(first)]
	return "その初代の%sには%sが就いた。" % [_title_at(first), who]


## A state that keeps its name but not its shape.
static func _overturn(v: Voice, e: HistoryEvent) -> String:
	var reign := _reign_at(e.subject_org_id, e.tick)
	var claimant := StringName(e.payload.get("claimant_org_id", ""))
	var before := _challenger(v, claimant, String(e.payload.get("ground", "")), e.tick) if claimant != &"" else ""
	var out := before + "%s、%s%sが%sの政を覆し、国の形を書き換えた%s。" % [_year(v, e.tick), _leader_of(v, e), _org(v, claimant),
		_org(v, e.subject_org_id), _called(e)]
	var ruler := GameState.get_person(reign.get("person", &""))
	if ruler != null and bool(e.payload.get("depose_ruler", false)):
		out += "%sは座を追われた。" % _ruler_then(v, reign, _title_at(reign))
	# From here on it goes by another name, and the reader is told once which.
	var state := GameState.get_organization(e.subject_org_id)
	if state != null:
		var now := EraBook.state_name(state, e.tick + 1)
		if now != EraBook.state_name(state, e.tick):
			out += "以後、この国は%sと呼ばれる。" % now
	return out


static func _incident(v: Voice, e: HistoryEvent) -> String:
	var p := e.payload
	match String(p.get("incident_kind", "")):
		"assassination":
			var victim := GameState.get_person(StringName(p.get("victim_person_id", e.subject_person_id)))
			var body := StringName(p.get("body_org_id", ""))
			var seat := "頭"
			var house: StringName = victim.house_org_id if victim != null else &""
			if victim != null:
				for tenure in victim.role_history:
					if tenure.org_id == body and tenure.start_tick <= e.tick:
						seat = tenure.title
				var death := HistoryLog.find_event(victim.death_event_id)
				if death != null:
					house = _house_of(death, victim)
			return "%s、%sの%s%sが何者かの手にかかった%s。下手人は挙がらず、疑いの目は%sに向けられた。" % [_year(v, e.tick),
				_org(v, body), seat, _first_mention(v, victim) if house == body else _who(v, victim, house), _called(e), _org(v, p.get("accused_house_id", ""))]
		"excommunication":
			return "%s、%sは%sを破門し、諸家の列から締め出した%s。" % [_year(v, e.tick), _org(v, p.get("faith_id", "")),
				_org(v, p.get("target_house_id", e.subject_org_id)), _called(e)]
		"uprising":
			var eve := _before_the_fall(v, e.tick)
			return "%s%s、%sを筆頭に国じゅうの民が立ち上がった%s。" % [eve, _year(v, e.tick),
				_place(p.get("worst_settlement", "")), _called(e)]
	return "%s、%sが都を兵で押さえた%s。" % [_year(v, e.tick), _org(v, p.get("army_org_id", "")), _called(e)]


# ======================================================================= reigns

## The successions no larger story has told of, state by state.
static func _reign_stories(out: Array[Dictionary], v: Voice) -> void:
	var by_state: Dictionary[StringName, Array] = {}
	var order: Array[StringName] = []
	var told := {}
	for story in out:
		told.merge(story["takes"])
	for reign in EraBook.reigns():
		if int(reign["start"]) >= v.from and int(reign["start"]) <= v.now and int(reign["start"]) > 0 \
				and not told.has(reign["event"]):
			if not by_state.has(reign["state"]):
				by_state[reign["state"]] = [] as Array[Dictionary]
				order.append(reign["state"])
			(by_state[reign["state"]] as Array[Dictionary]).append(reign)
	for state in order:
		var here: Array[Dictionary] = by_state[state]
		var spoken_of := {}
		for reign: Dictionary in here if here.size() <= 2 else [_longest(v, here), here.back()]:
			spoken_of[reign["event"]] = true
		_offer(out, DEEDS, int(here[0]["start"]), 58 if here.size() > 1 else 45, _say_reigns.bind(here), [], spoken_of)
		out.back()["reigns"] = true
	if not order.is_empty() or not v.complete or v.index == 0:
		return
	for reign in EraBook.reigns():
		if int(reign["start"]) < v.from and (int(reign["end"]) < 0 or int(reign["end"]) >= v.until):
			_offer(out, DEEDS, v.from, 45, func(w: Voice) -> String:
				return "五十年のあいだ国の長は一度も替わらず、%sの治世は%d年に及んだ。" % [
					_who(w, GameState.get_person(reign["person"]), reign["house"]), _years(reign["start"], w.until)])
			out.back()["reigns"] = true
			return


static func _say_reigns(v: Voice, here: Array[Dictionary]) -> String:
	# With two countries in the world it has to be said whose head is meant.
	var others := GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false).any(
		func(o: Organization) -> bool:
			return o.org_id != here[0]["state"] and o.founding_tick <= int(here[-1]["start"]) \
				and (o.dissolved_tick < 0 or o.dissolved_tick > int(here[0]["start"])))
	return _say_these(v, here, _org(v, here[0]["state"]) if others else "")


static func _say_these(v: Voice, here: Array[Dictionary], state: String) -> String:
	if here.size() == 1:
		return _say_one_reign(v, here[0], state)
	var seat := "%sの長の座" % (state if state != "" else "国")
	if here.size() == 2:
		var names: Array[String] = []
		for reign in here:
			names.append("%sに%s" % [_year(v, reign["start"]), _who(v, GameState.get_person(reign["person"]), reign["house"])])
		return seat + "は、%s、%sへと渡った。" % names + _how_long(v, here[0])
	var longest := _longest(v, here)
	var last: Dictionary = here.back()
	var years := _length_here(v, longest)
	if longest == last:
		return seat + "は%d人の手を渡り、%sに%sのものとなった。" % [here.size(), _year(v, last["start"]),
			_who(v, GameState.get_person(last["person"]), last["house"])]
	return seat + "は%d人の手を渡った。最も長く務めたのは%sの%d年で、最後に%sが%sに立った。" % [here.size(),
		_who(v, GameState.get_person(longest["person"]), longest["house"]), years,
		_who(v, GameState.get_person(last["person"]), last["house"]), _year(v, last["start"])]


static func _longest(v: Voice, here: Array[Dictionary]) -> Dictionary:
	var out := here[0]
	for reign in here:
		if _length_here(v, reign) > _length_here(v, out):
			out = reign
	return out


## How long a reign had lasted by the end of the chapter: it may go on after that.
static func _length_here(v: Voice, reign: Dictionary) -> int:
	return _years(reign["start"], _end_of(reign, v.now))


static func _how_long(v: Voice, reign: Dictionary) -> String:
	if int(reign["end"]) < 0 or int(reign["end"]) > v.now:
		return ""
	var years := _length_here(v, reign)
	var who := _who(v, GameState.get_person(reign["person"]), reign["house"])
	if years <= 3:
		return "%sの世はわずか%sで終わった。" % [who, "%d年" % years if years > 0 else "一年足らず"]
	return ""


static func _say_one_reign(v: Voice, reign: Dictionary, state: String) -> String:
	var e := HistoryLog.find_event(reign["event"])
	var winner := GameState.get_person(reign["person"])
	var previous := GameState.get_person(StringName(e.payload.get("previous_leader_id", ""))) if e != null else null
	var before := _reign_before(reign)
	var words := {"title": ("%sの" % state if state != "" else "") + _title_at(reign), "year": _year(v, reign["start"])}
	if previous == null or before.is_empty() or before["person"] == reign["person"]:
		return "{year}、{who}が{title}の座に就いた。".format(words.merged({"who": _who(v, winner, reign["house"])}))
	words["prev"] = _who(v, previous, before["house"])
	words["n"] = _years(before["start"], before["end"] if int(before["end"]) >= 0 else reign["start"])
	var tie := ChronicleText.kin(winner, previous)
	words["who"] = _who(v, winner, reign["house"])
	words["tie"] = tie
	var shape := ""
	if before["house"] == reign["house"] and tie != "":
		shape = _pick(["{year}、{title}の座は{n}年務めた{prev}から{tie}の{who}へ受け継がれた。",
			"{year}、{prev}が{n}年の治世を終え、{tie}の{who}が跡を継いだ。"], e)
	elif before["house"] == reign["house"]:
		shape = "{year}、{n}年務めた{prev}の跡を、同じ家の{who}が継いだ。"
	elif _house_at_end(before) == reign["house"]:
		shape = "{year}、{n}年国を率いた{prev}に代わり、{who}が{title}に立った。" \
			+ ("先代の{tie}に当たる。" if tie != "" else "先代も、このころには同じ家の者となっていた。")
	else:
		shape = _pick(["{prev}の{n}年の治世が終わると、{year}、{title}の座は{who}に移った。",
			"{year}、{n}年国を率いた{prev}に代わり、{who}が{title}に立った。"], e)
		if tie != "":
			shape += "先代の%sに当たる。" % tie
		elif _first_crown(reign):
			shape += "%sから国の長が出たのは、これが初めてである。" % _org(v, reign["house"])
	return shape.format(words)


static func _reign_before(reign: Dictionary) -> Dictionary:
	var out := {}
	for other in EraBook.reigns():
		if other["event"] == reign["event"]:
			break
		if other["state"] == reign["state"]:
			out = other
	return out


# ======================================================================== court

static func _court(out: Array[Dictionary], v: Voice) -> void:
	var quarrels: Array[HistoryEvent] = v.age["quarrel"]
	var best: HistoryEvent = null
	var most := 0.0
	for e in quarrels:
		var worth := _worth_telling(e) + (100.0 if e.event_id == v.named_after else 0.0)
		if worth > most:
			best = e
			most = worth
	if best != null:
		_offer(out, DEEDS, best.tick, _worth_telling(best), _quarrel.bind(best, quarrels.size() - 1), [best])
	elif quarrels.size() >= 3:
		_offer(out, DEEDS, quarrels.back().tick, 12, func(_v: Voice) -> String:
			return "宮廷では%d度の政争が起きたが、いずれも勝ち負けのつかぬまま終わった。" % quarrels.size())
	var seats: Array[HistoryEvent] = v.age["hereditary"]
	for e in seats:
		if String(e.payload.get("office", "")) == "regent":
			_offer(out, DEEDS, e.tick, 48, func(w: Voice) -> String:
				return "%s、摂政の座は%sの家職となり、国の実権は長の手を離れた。" % [_year(w, e.tick), _org(w, e.payload["house"])], [e])
			return
	if not seats.is_empty():
		var e := seats[0]
		_offer(out, DEEDS, e.tick, 9, func(w: Voice) -> String:
			return "%s、%sの座が%sの家職となった。" % [_year(w, e.tick), ChronicleText.office(String(e.payload.get("office", "")),
				GameState.get_organization(StringName(e.payload.get("polity", "")))), _org(w, e.payload["house"])])


## A quarrel is a story when somebody lost by it, and a better one the older the
## wrong it answered.
static func _worth_telling(e: HistoryEvent) -> float:
	var p := e.payload
	var outcome := String(p.get("outcome", ""))
	if not outcome in ["won", "backfired"]:
		return 0.0
	var out := 20.0 + (30.0 if bool(p.get("major", false)) else 0.0) + (6.0 if _seat_lost(e) != "" else 0.0)
	return out + minf(18.0, _grudge_age(e) * 0.3)


static func _grudge_age(e: HistoryEvent) -> int:
	if String(e.payload.get("motive_kind", "")) == "":
		return 0
	var since := int(e.payload.get("motive_root_since", 0))
	if since <= 0:
		since = int(e.payload.get("motive_since", 0))
	return _years(since, e.tick) if since > 0 else 0


static func _seat_lost(e: HistoryEvent) -> String:
	for fall: Dictionary in e.payload.get("falls", []):
		if String(fall.get("office", "")) != "":
			return ChronicleText.office(String(fall["office"]),
				GameState.get_organization(StringName(e.payload.get("polity", ""))))
	return ""


static func _quarrel(v: Voice, e: HistoryEvent, others: int) -> String:
	var p := e.payload
	var won := String(p.get("outcome", "")) == "won"
	var a := StringName(p.get("instigator", ""))
	var b := StringName(p.get("target", ""))
	var schemer := GameState.get_person(StringName(p.get("instigator_person", "")))
	var words := {"year": _year(v, e.tick), "a": _who(v, schemer, a) if schemer != null else _org(v, a), "b": _org(v, b),
		"called": _called(e), "seat": _seat_lost(e)}
	var out := ""
	if won:
		var cost := _pick(["その面目を失わせた", "宮廷での足場を奪った", "家の名に長く残る傷を負わせた"], e, "cost")
		if words["seat"] != "":
			cost = "{seat}の座から追い落とした"
		elif (p.get("falls", []) as Array).any(func(f: Dictionary) -> bool: return String(f.get("kind", "")) == "retired"):
			cost = "当主を退かせた"
		out = "{year}、宮廷では{a}が{b}を陥れ{called}、%s。" % cost
	else:
		out = "{year}、{a}は{b}を陥れようとして見破られ{called}、かえって自らの家を傾けた。"
	var years := _grudge_age(e)
	if years >= 10:
		var cause := EventNames.root_cause(StringName(p.get("motive_cause", "")))
		var since := int(p.get("motive_root_since", 0))
		if since <= 0:
			since = int(p.get("motive_since", 0))
		var named := EventNames.of_id(cause)
		if named == "":
			named = Grudges.kind_label(String(p.get("motive_root_kind", p.get("motive_kind", ""))))
		out += "%sの%s以来、%d年越しの遺恨であった。" % [ChronicleText.year(since), named, years]
	if others >= 2:
		out += "この時代、宮廷の政争はほかにも%d度を数えた。" % others
	return out.format(words)


# ======================================================================= houses

static func _houses(out: Array[Dictionary], v: Voice) -> void:
	var great: Array[HistoryEvent] = []
	for e: HistoryEvent in v.age["house_end"]:
		if int(NewsFeed.classify(e)["weight"]) == NewsFeed.Weight.MAJOR:
			great.append(e)
	# Of the houses of the first day a count is kept, so none of them goes unsaid.
	var first_day := great.filter(func(e: HistoryEvent) -> bool:
		return HouseNaming.founded_uji(GameState.get_organization(e.subject_org_id)))
	var crowned := great.filter(func(e: HistoryEvent) -> bool:
		return not first_day.has(e) and (e.event_id == v.named_after or EraBook.years_on_top(e.subject_org_id, e.tick) >= RULED_LONG))
	if not first_day.is_empty():
		_offer(out, DEEDS, first_day.back().tick, 43 + mini(12, first_day.size() * 4), _first_houses_end.bind(first_day), first_day)
		out.back()["must"] = true
	if not crowned.is_empty():
		_offer(out, DEEDS, crowned.back().tick, 38, _crowned_houses_end.bind(crowned), crowned)
	if great.is_empty() and (v.age["house_end"] as Array).size() >= 2:
		var gone: Array[HistoryEvent] = v.age["house_end"]
		_offer(out, DEEDS, gone.back().tick, 14, func(w: Voice) -> String:
			return "%sの血も、この時代に絶えた。" % _orgs(w, gone.map(func(e: HistoryEvent) -> StringName: return e.subject_org_id)), gone)
	var taken: HistoryEvent = null
	for e: HistoryEvent in v.age["rising"]:
		if e.event_id == v.named_after:
			taken = e
			break
		if String(e.payload.get("reason", "")) == "revolt" and (taken == null
				or EventNames.of_event(e) != "" and EventNames.of_event(taken) == ""):
			taken = e
	if taken != null:
		_offer(out, DEEDS, taken.tick, 32 if EventNames.of_event(taken) != "" else 22, _revolt.bind(taken), [taken])
	var parted: HistoryEvent = null
	var most := 0.0
	for e: HistoryEvent in v.age["branch"]:
		var worth := _worth_of_branch(e) + (100.0 if e.event_id == v.named_after else 0.0)
		if worth > most:
			parted = e
			most = worth
	if parted != null:
		_offer(out, DEEDS, parted.tick, _worth_of_branch(parted), _branch.bind(parted, (v.age["branch"] as Array).size() - 1), [parted])


static func _first_houses_end(v: Voice, ended: Array[HistoryEvent]) -> String:
	var names: Array[String] = []
	for e in ended:
		names.append("%s（%s）" % [_org(v, e.subject_org_id), ChronicleText.year(e.tick)])
	var left := 0
	var all := HouseNaming.all_uji()
	for id in all:
		var house := GameState.get_organization(id)
		if house.dissolved_tick < 0 or house.dissolved_tick > v.now:
			left += 1
	return "開闢以来の名家%sが絶えた。" % _listed(names) + ("開闢の日に並び立った%d家は、これで一つも残らない。" % all.size() if left == 0
		else "開闢の日に並び立った%d家のうち、残るは%d家である。" % [all.size(), left])


## The end of houses that had had the country in their hands for some time.
static func _crowned_houses_end(v: Voice, ended: Array[HistoryEvent]) -> String:
	if ended.size() > 1:
		var names: Array[String] = []
		for e in ended:
			names.append("%s（%s）" % [_org(v, e.subject_org_id), ChronicleText.year(e.tick)])
		return _turn(v, ["かつて国の長を出した%sが、相次いで絶えた。", "国を率いたことのある%sも、この時代に血筋を絶やした。",
			"%sが絶えた。いずれも、かつては国の長の家であった。"], "crowned") % _listed(names)
	var e := ended[0]
	var last: Dictionary = {}
	for reign in EraBook.reigns():
		if reign["house"] == e.subject_org_id and int(reign["start"]) < e.tick:
			last = reign
	var words := {"house": _org(v, e.subject_org_id), "year": _year(v, e.tick), "n": EraBook.years_on_top(e.subject_org_id, e.tick),
		"since": _years(_end_of(last, e.tick), e.tick)}
	var shapes: Array[String] = ["{year}、かつて国の長を出した{house}が絶えた。", "{year}には、合わせて{n}年にわたり国を率いた{house}の血筋が尽きた。",
		"{house}が絶えたのは{year}、国の長の座を離れて{since}年ののちであった。", "{n}年のあいだ国の長の家であった{house}は、{year}に最後の一人を失った。"]
	# Whose last ruler was also the last of them has no years to count.
	if int(words["since"]) < 2:
		shapes[2] = "{year}、{house}は国の長の座を失うとともに絶えた。"
	# Some end by everybody in them having gone to another house.
	if String(e.payload.get("last_person", "")) == "":
		shapes[1] = "{year}には、合わせて{n}年にわたり国を率いた{house}の名も消えた。"
		shapes[3] = "{n}年のあいだ国の長の家であった{house}は、{year}に名を継ぐ者を失った。"
	return _turn(v, shapes, "crowned").format(words)


static func _listed(names: Array[String]) -> String:
	return "と".join(names) if names.size() <= 2 else "・".join(names)


static func _revolt(v: Voice, e: HistoryEvent) -> String:
	var words := {"year": _year(v, e.tick), "liege": _org(v, e.payload.get("from_house_id", "")),
		"house": _org(v, e.subject_org_id), "place": _place(e.payload.get("seized_settlement", "")), "called": _called(e)}
	var shapes: Array[String] = ["{year}、{house}が主家の{liege}に背き、{place}を奪って貴族に列した{called}。",
		"{year}、{liege}は仕えてきた{house}に{place}を奪われた{called}。",
		"{place}では{year}、{house}が主の{liege}に取って代わった{called}。"]
	var after: Array[String] = ["主従は入れ替わったのである。", "昨日までの主が、今日からは仕える側であった。",
		"", "残された{liege}は、かつての家臣の家中に入るほかなかった。", ""]
	var out := _turn(v, shapes, "revolt").format(words)
	words["liege"] = _brief_name(e.payload.get("from_house_id", ""), e.tick)
	return out + (_turn(v, after, "after").format(words) if bool(e.payload.get("demote_source", false)) else "")


static func _worth_of_branch(e: HistoryEvent) -> float:
	var parent := GameState.get_organization(StringName((e.payload.get("organization", {}) as Dictionary).get("parent_org_id", "")))
	var out := 10.0
	if EventNames.of_event(e) != "":
		out += 8.0
	if parent != null and HouseNaming.founded_uji(parent):
		out += 6.0
	if String(e.payload.get("schism_kind", "")) == "elopement":
		out += 5.0
	return out


static func _branch(v: Voice, e: HistoryEvent, others: int) -> String:
	var parent := StringName((e.payload.get("organization", {}) as Dictionary).get("parent_org_id", ""))
	var founder := GameState.get_person(e.subject_person_id)
	var words := {"year": _year(v, e.tick), "parent": _org(v, parent), "branch": _org(v, e.subject_org_id),
		"who": founder.given_name if founder != null else "一人", "called": _called(e)}
	var shape := "{year}、{parent}は跡目をめぐって割れ{called}、{who}が{branch}を立てた。"
	match String(e.payload.get("schism_kind", "")):
		"elopement":
			shape = "{year}、{parent}の{who}は身分違いの相手と添うために家を捨て、{branch}を立てた。"
		"recognition":
			shape = "{year}、{parent}を追われた{who}は、惜しまれて{branch}を立てることを許された{called}。"
		"unfit_heir":
			shape = "{year}、当主に従えぬ{who}が{parent}を割って出て{called}、{branch}を立てた。"
	return shape.format(words) + ("ほかに%d家が分かれ出ている。" % others if others >= 2 else "")


# ======================================================================= deeds

## Beasts told of by themselves in one chapter; the rest are in the count of villages.
const BEASTS_TOLD := 2
## Two answers to one trouble this close to each other are told against each other.
const SIDE_BY_SIDE := 25 * SimConfig.TICKS_PER_YEAR


## What people did when the times came to their own door. None of it is large beside a
## war or a fallen country, and none of it is ever what a chapter opens with.
static func _trials(out: Array[Dictionary], v: Voice) -> void:
	var beasts: Array = []                 # one list for each beast heard of in this age
	var by_kind := {"open": [], "hoard": [], "stay": [], "flee": [], "build": []}
	var villages := 0
	for e: HistoryEvent in v.age["deed"]:
		var kind := String(e.payload.get("kind", ""))
		if DeedTales.is_of_a_beast(e):
			villages += 1 if e.payload.has("village") else 0
			var same: Array = beasts.filter(func(one: Array) -> bool: return DeedTales.is_same_beast(one[0], e))
			if same.is_empty():
				beasts.append([e])
			else:
				same[0].append(e)
		elif by_kind.has(kind) and not e.payload.has("again"):
			by_kind[kind].append(e)
	var weighed: Array = beasts.map(func(one: Array) -> Array: return [_worth_of_beast(v, one), one])
	weighed.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] > b[0] if a[0] != b[0] else DeedTales.comes_before(a[1][0], b[1][0]))
	for i in mini(BEASTS_TOLD, weighed.size()):
		if float(weighed[i][0]) > 0.0:
			var here: Array[HistoryEvent] = []
			here.assign(weighed[i][1])
			_offer(out, TRIALS, here.back().tick, weighed[i][0], _beast.bind(here, i), here)
	if villages >= 3:
		_offer(out, TRIALS, v.now, 16, func(_v: Voice) -> String:
			return "この時代、魔物に滅ぼされた村は合わせて%sを数えた。" % many(villages))
	for e: HistoryEvent in by_kind["build"]:
		_offer(out, TRIALS, e.tick, 27, _building.bind(e), [e])
	_answers(out, by_kind["open"], by_kind["hoard"], 20.0, _in_hunger)
	_answers(out, by_kind["stay"], by_kind["flee"], 18.0, _in_plague)


## One good answer to a trouble and one bad, or whichever there was.
static func _answers(out: Array[Dictionary], good: Array, ill: Array, weight: float, say: Callable) -> void:
	if good.is_empty() and ill.is_empty():
		return
	var told: Array[HistoryEvent] = []
	for side: Array in [good, ill]:
		if not side.is_empty():
			# Whoever paid for it, or had most to answer for, before whoever was first.
			var best: HistoryEvent = side[0]
			for e: HistoryEvent in side:
				if DeedTales.weight(e) > DeedTales.weight(best):
					best = e
			told.append(best)
	told.sort_custom(DeedTales.comes_before)
	var most: int = told.map(DeedTales.weight).max()
	_offer(out, TRIALS, told[0].tick, weight + minf(6.0, good.size() + ill.size()) + (4.0 if most >= 20 else 0.0),
		say.bind(told, good.size(), ill.size()), told)


static func _worth_of_beast(v: Voice, here: Array) -> float:
	var last: HistoryEvent = here.back()
	var ruler := 8.0 if here.any(func(e: HistoryEvent) -> bool: return String(e.payload.get("seat", "")) == "ruler") else 0.0
	var worth := DeedTales.worth_of_ending(last) if DeedTales.is_slaying(last) else 0.0
	if worth == 0.0:
		var entries: Array[HistoryEvent] = []
		entries.assign(here)
		var taken := DeedTales.toll(entries)
		var lost: int = (taken["villages"] as Array).size() + (taken["fallen"] as Array).size()
		worth = 12.0 + minf(12.0, lost * 4.0) if lost >= 2 else 0.0
	return worth + ruler if worth > 0.0 or ruler > 0.0 and DeedTales.is_death(last) else 0.0


## Whoever did a deed, as they were met then: the head of a state by the title they
## bore, of a guild by the guild's, of a house as its head.
static func _doer(v: Voice, e: HistoryEvent) -> String:
	var person := GameState.get_person(e.subject_person_id)
	var who := _who(v, person, e.subject_org_id)
	if person == null:
		return who
	var seat := String(e.payload.get("seat", ""))
	for t in person.role_history:
		# Whoever died of it had the seat until that very season.
		if t.start_tick > e.tick or t.end_tick >= 0 and t.end_tick < e.tick:
			continue
		var org := GameState.get_organization(t.org_id)
		if org == null or t.title == "":
			continue
		if org.kind == Organization.OrgKind.POLITICAL_SYSTEM and seat == "ruler" \
				or org.kind == Organization.OrgKind.HOUSE and seat == "head":
			return t.title + who
		if seat == "body" and org.kind != Organization.OrgKind.HOUSE and org.kind != Organization.OrgKind.POLITICAL_SYSTEM:
			return "%sの%s%s" % [_org(v, org.org_id), t.title, who]
	return who


static func _names(v: Voice, deaths: Array[HistoryEvent]) -> String:
	if deaths.size() > 2:
		return "%d人" % deaths.size()
	return "と".join(deaths.map(func(e: HistoryEvent) -> String:
		return _who(v, GameState.get_person(e.subject_person_id), e.subject_org_id)))


## One beast, as far as this age knew it: how long it had been there, what it took and
## who ended it, or that nobody did.
static func _beast(v: Voice, here: Array[HistoryEvent], nth: int) -> String:
	var last: HistoryEvent = here.back()
	var facts := last.payload
	var since := int(facts.get("beast_since", last.tick))
	var place := _place(facts.get("settlement_id", ""))
	var words := {"place": place, "short": ChronicleText.beast_short(String(facts["beast"])), "since": ChronicleText.year(since),
		"n": _years(since, last.tick)}
	if not DeedTales.is_slaying(last):
		return _beast_abroad(v, here, words, since)
	var taken := DeedTales.toll(DeedTales.before(last))
	var villages: Array[String] = taken["villages"]
	var fallen: Array[HistoryEvent] = taken["fallen"]
	words["before"] = ""
	if not villages.is_empty():
		words["before"] = DeedTales.villages_of(villages) + ("が滅び、" if not fallen.is_empty() else "が滅んでいた")
	if not fallen.is_empty():
		words["before"] += "%sが命を落としていた" % _names(v, fallen)
	var out := ""
	if int(words["n"]) < 3:
		out = "{year}、{doer}が{place}の{short}を討ち取った。"
	else:
		var shapes: Array[String] = ["{n}年のあいだ{place}を脅かしてきた{short}が、{year}、{doer}の手で討たれた。",
			"{year}、{doer}が{place}の{short}を討ち取り、{since}から続いた災いを終わらせた。",
			"{since}から{place}に出ていた{short}を、{year}、{doer}がついに仕留めた。"]
		out = shapes[(ChronicleText.variant(shapes.size(), 0, &"era", "beast") + v.index + nth) % shapes.size()]
	words["year"] = _year(v, last.tick)
	words["doer"] = _doer(v, last)
	if words["before"] != "":
		out += "それまでに、{before}。"
	var doer := GameState.get_person(last.subject_person_id)
	var lost := GameState.get_person(StringName(facts.get("avenged", "")))
	if doer != null and lost != null:
		out += "%sにとっては、%s%sの仇であった。" % [doer.given_name, ChronicleText.kin(lost, doer), lost.given_name]
	if DeedTales.is_death(last):
		out += "討った%sも、その戦いから戻らなかった。" % (doer.given_name if doer != null else "者")
	return out.format(words)


static func _beast_abroad(v: Voice, here: Array[HistoryEvent], words: Dictionary, since: int) -> String:
	var taken := DeedTales.toll(here)
	var out := "{since}、{place}に{short}が現れた。" if since >= v.from else "{since}から{place}に出る{short}は、この時代も野を離れなかった。"
	if since >= v.from:
		v.year = ChronicleText.year_of(since)
	var toll: Array[String] = []
	if not (taken["villages"] as Array).is_empty():
		toll.append("%sが滅ぼされ" % DeedTales.villages_of(taken["villages"]))
	if not (taken["fallen"] as Array).is_empty():
		toll.append("挑んだ%sは戻らず" % (_doer(v, taken["fallen"][0]) if (taken["fallen"] as Array).size() == 1
			else _names(v, taken["fallen"])))
	return (out + "、".join(toll) + ("、討つ者のないままこの時代は終わる。" if v.complete else "、いまも討たれていない。")).format(words)


static func _building(v: Voice, e: HistoryEvent) -> String:
	var thing := String(e.payload.get("thing", ""))
	var words := {"year": _year(v, e.tick), "place": _place(e.payload.get("settlement_id", "")), "what": e.payload.get("landmark", ""),
		"doer": _doer(v, e), "raised": DeedTales.RAISED.get(thing, "築い"), "stood": DeedTales.STOOD_UP.get(thing, "築かれ")}
	return _turn(v, ["{year}、{doer}が{place}に{what}を{raised}た。", "{year}、{place}に{what}が{stood}た。{doer}の仕事である。",
		"{place}に{what}が{stood}たのは{year}である。{raised}たのは{doer}であった。"], "build").format(words)


static func _in_hunger(v: Voice, told: Array[HistoryEvent], opened: int, shut: int) -> String:
	var out := ""
	for i in told.size():
		var e := told[i]
		var words := {"trouble": DeedTales.trouble(e), "place": _place(e.payload.get("settlement_id", "")), "doer": _doer(v, e),
			"year": _year(v, e.tick)}
		var against := i > 0 and e.tick - told[0].tick <= SIDE_BY_SIDE
		if String(e.payload["kind"]) == "open":
			out += ("だが{year}、{trouble}の{place}では、{doer}が民に倉を開いた。" if against
				else _turn(v, ["{year}、{trouble}に苦しむ{place}の民に、{doer}が自らの倉を開いた。",
					"{year}、{doer}は{trouble}の{place}で倉の穀を民に分け与えた。"], "open")).format(words)
		else:
			out += ("いっぽう{year}、同じように飢えた{place}では、{doer}が穀を買い占めて値を吊り上げた。" if against
				else "{year}、{doer}は{trouble}の{place}で穀を買い占め、値を吊り上げた。").format(words)
	if opened + shut >= 4:
		out += "飢えに倉を開いた領主はこの時代に%d人、閉ざした領主は%d人を数える。" % [opened, shut] if opened > 0 and shut > 0 \
			else "飢えに倉を%sた領主は、この時代に%d人を数える。" % ["開い" if opened > 0 else "閉ざし", opened + shut]
	return out


static func _in_plague(v: Voice, told: Array[HistoryEvent], _stayed: int, _fled: int) -> String:
	var out := ""
	for i in told.size():
		var e := told[i]
		var words := {"place": ("都の" if bool(e.payload.get("capital", false)) else "") + _place(e.payload.get("settlement_id", "")),
			"doer": _doer(v, e), "year": _year(v, e.tick)}
		var lead := "" if i == 0 else ("いっぽう" if String(e.payload["kind"]) == "flee" else "だが")
		if String(e.payload["kind"]) == "flee":
			out += (lead + "{year}、{doer}は疫病の{place}を捨てて逃れた。").format(words)
		elif DeedTales.is_death(e):
			out += (lead + "{year}、{doer}は疫病の{place}に留まり、病む民のもとで命を落とした。").format(words)
		else:
			out += (lead + "{year}、{doer}は疫病の{place}を離れず、病む民とともにあった。").format(words)
	return out


# ====================================================== thought, prayer, renown

static func _thoughts(out: Array[Dictionary], v: Voice) -> void:
	var taken := {}
	for e: HistoryEvent in v.age["born"]:
		var id := String(e.payload.get("doctrine_id", ""))
		var adoption: HistoryEvent = null
		for a: HistoryEvent in v.age["adopted"]:
			if String(a.payload.get("doctrine_id", "")) == id and adoption == null:
				adoption = a
		taken[id] = true
		var about: Array[HistoryEvent] = [e]
		if adoption != null:
			about.append(adoption)
		_offer(out, THOUGHT, e.tick, 40 if adoption != null else 31, _doctrine.bind(e, adoption), about)
	for e: HistoryEvent in v.age["adopted"]:
		if not taken.has(String(e.payload.get("doctrine_id", ""))):
			taken[String(e.payload.get("doctrine_id", ""))] = true
			_offer(out, THOUGHT, e.tick, 33, func(w: Voice) -> String:
				return "%s、%sは%sを国是に掲げた。" % [_year(w, e.tick), _org(w, e.payload.get("polity", "")), EraBook._doctrine_name(e)], [e])
	# A teaching can be hunted all through an age. It is told once, and how often.
	var hunted: Dictionary[String, Array] = {}
	for e: HistoryEvent in v.age["suppressed"]:
		var what := "%s|%s" % [e.payload.get("doctrine_id", ""), e.payload.get("polity", "")]
		if not hunted.has(what):
			hunted[what] = [] as Array[HistoryEvent]
		hunted[what].append(e)
	for what in hunted:
		var bans: Array[HistoryEvent] = hunted[what]
		_offer(out, THOUGHT, bans[0].tick, 36, _suppression.bind(bans), bans)
	for e: HistoryEvent in v.age["faith"]:
		_offer(out, THOUGHT, e.tick, 29, _faith.bind(e), [e])
	var bodies: Array[HistoryEvent] = v.age["body"]
	if not bodies.is_empty():
		_offer(out, THOUGHT, bodies[0].tick, 17, _bodies.bind(bodies), bodies)
	for e: HistoryEvent in v.age["great"]:
		_offer(out, THOUGHT, e.tick, 26, _great.bind(e), [e])


static func _doctrine(v: Voice, e: HistoryEvent, adoption: HistoryEvent) -> String:
	var d := Doctrines.get_doctrine(StringName(e.payload.get("doctrine_id", "")))
	if d == null:
		return ""
	var author := GameState.get_person(e.subject_person_id)
	var words := {"year": _year(v, e.tick), "who": _who(v, author, Biography._house_before(author, e) if author != null else &""), "name": d.name,
		"work": String((d.thinkers[0] as Dictionary).get("work", "")) if not d.thinkers.is_empty() else ""}
	var parent := Doctrines.get_doctrine(d.parent_id)
	words["parent"] = parent.name if parent != null else ""
	var how := "%sを" % "{name}"
	match d.derivation:
		"reaction":
			how = "{parent}に抗して{name}を"
		"schism":
			how = "{parent}から袂を分かって{name}を"
		"development", "synthesis":
			how = "{parent}を受け継いで{name}を"
		"revival":
			how = "廃れた{parent}を蘇らせ、{name}を"
	if parent == null:
		how = "{name}を"
	var out := "{year}、{who}が%s%s説いた。" % ["{work}を著し、" if words["work"] != "" else "", how]
	if parent == null and d.derivation == "root":
		out += "国のあるべき姿を説く、世に最初の思想である。"
	if adoption != null:
		out += "%sは%sこれを国是に掲げた。" % [_org(v, adoption.payload.get("polity", "")),
			"すぐに" if _years(e.tick, adoption.tick) < 2 else "%d年ののち、" % _years(e.tick, adoption.tick)]
	return out.format(words)


static func _suppression(v: Voice, bans: Array[HistoryEvent]) -> String:
	var e := bans[0]
	for ban in bans:
		if ban.event_id == v.named_after:
			e = ban
	var victim := GameState.get_person(StringName(e.payload.get("person", "")))
	return "%s、%sは%sを禁じ%s%s。" % [_year(v, e.tick), _org(v, e.payload.get("polity", "")), EraBook._doctrine_name(e),
		_called(e), "、%sを%s" % [_who(v, victim, Biography._house_before(victim, e)), "獄に下した" if String(e.payload.get("fate", "")) == "jailed"
			else "国から追った"] if victim != null else "た"] \
		+ ("この時代、禁令は%d度に及んだ。" % bans.size() if bans.size() > 1 else "")


static func _faith(v: Voice, e: HistoryEvent) -> String:
	var parent := StringName((e.payload.get("organization", {}) as Dictionary).get("parent_org_id", ""))
	var reason := String(e.payload.get("reason", "")).get_slice("、", 0)
	return "%s、%s%sから%sが分かれ出た。" % [_year(v, e.tick), "%sのなかで、" % reason if reason != "" else "",
		_org(v, parent), _org(v, e.subject_org_id)]


static func _bodies(v: Voice, born: Array[HistoryEvent]) -> String:
	var ids: Array = born.map(func(e: HistoryEvent) -> StringName: return e.subject_org_id)
	if born.size() == 1:
		var reason := String(born[0].payload.get("reason", "")).get_slice("、", 0)
		var parent := StringName((born[0].payload.get("organization", {}) as Dictionary).get("parent_org_id", ""))
		return "%s、%s%sから%sが生まれた。" % [_year(v, born[0].tick), "%sを受けて" % reason if reason != "" else "",
			_org(v, parent), _org(v, ids[0])]
	return "%s%sも、この時代に生まれた。" % [_orgs(v, ids.slice(0, 2)), "など%sの組織" % many(ids.size()) if ids.size() > 2 else ""]


static func _great(v: Voice, e: HistoryEvent) -> String:
	var person := GameState.get_person(e.subject_person_id)
	if person == null:
		return ""
	var words := {"who": _who(v, person, Biography._house_before(person, e)), "title": e.payload.get("title", "")}
	# Some are called great while they live; and whoever died is judged seasons later,
	# often in another year.
	if person.death_tick < 0 or person.death_tick > e.tick:
		words["year"] = _year(v, e.tick)
		return "{year}、{who}は「{title}」と称えられた。".format(words)
	words["n"] = _years(person.death_tick, e.tick)
	if int(words["n"]) < 2:
		words["year"] = _year(v, person.death_tick)
		return "{year}に没した{who}は、「{title}」と称えられた。".format(words)
	v.year = ChronicleText.year_of(e.tick)
	words["year"] = ChronicleText.year(e.tick)
	return "没後{n}年を経た{year}、{who}は「{title}」として歴史に名を刻んだ。".format(words)


# ================================================================ heaven and land

static func _heaven(out: Array[Dictionary], v: Voice) -> void:
	var struck: Array[String] = []
	var last := 0
	for e: HistoryEvent in v.age["calamity"]:
		var def := ContentRegistry.get_disaster(StringName(e.payload.get("definition_id", "")))
		if def == null:
			continue
		# One valley's drought is not the age's: it is told by the place's name.
		if e.payload.has("target_settlement_id"):
			var said := "%sの%s" % [_place(e.payload["target_settlement_id"]), def.display_name]
			last = e.tick
			if not struck.has(said):
				struck.append(said)
		else:
			_offer(out, THOUGHT, e.tick, 22 if def.is_benevolent else 35, _calamity.bind(e, def), [e])
	if not struck.is_empty():
		_offer(out, THOUGHT, last, 19, func(_v: Voice) -> String:
			return "%sがあった。" % ("・".join(struck) if struck.size() <= 3
				else "%sなど、%sの災いと恵み" % ["・".join(struck.slice(0, 3)), many(struck.size())]))


static func _calamity(v: Voice, e: HistoryEvent, def: DisasterDefinition) -> String:
	if def.is_benevolent:
		return "%s、世は%sに恵まれた。" % [_year(v, e.tick), def.display_name]
	var dead := int((v.age["dead_of"] as Dictionary).get(String(def.definition_id), 0))
	return "%s、%sが世を襲った%s。" % [_year(v, e.tick), def.display_name,
		"。それがもとで世を去った者は、名の残る家々だけで%d人にのぼる" % dead if dead >= 5 else ""]


## Whether a calamity emptied the country in an age: one that killed by name, in an
## age that ended with little more than half the people it began with.
static func laid_waste(age: Dictionary, from: int, until: int) -> bool:
	var dead := 0
	for cause: String in age["dead_of"]:
		dead += int(age["dead_of"][cause])
	var before := _count_at(from, Annals.POPULATION)
	var after := _count_at(mini(until, SimClock.current_tick), Annals.POPULATION)
	return dead >= 5 and before > 0.0 and after >= 0.0 and after < before * 0.6


## The closing line: whose the land was at the end, and how many lived on it.
static func _land(out: Array[Dictionary], v: Voice) -> void:
	out.append({"part": LAND, "tick": v.now, "weight": 900.0, "order": 1 << 20, "say": _say_land, "takes": {}, "about": []})


static func _say_land(v: Voice) -> String:
	var changed: Array[String] = []
	for id: StringName in GameState.world.settlements:
		var line := _hands(v, id)
		if line != "":
			changed.append(line)
	var out := ""
	if changed.size() > 3:
		out = "この時代に主を替えた土地は%s。%sなどである。" % [many(changed.size()) if changed.size() <= 9 else "%dか所" % changed.size(), "、".join(changed.slice(0, 3))]
	elif not changed.is_empty():
		out = "この時代に主を替えた土地は、%sである。" % "、".join(changed)
	elif v.complete:
		out = "この時代、領主の替わった土地は一つもなかった。"
	return out + _people(v) + _roads(v)


## 「グナ川（オデズ家からミダ家へ）」, or "" for a place that stayed with whom it was.
static func _hands(v: Voice, place: StringName) -> String:
	var before := &""
	var after := &""
	var times := 0
	for lord: Array in EraBook.lords(place):
		var tick := int(lord[0])
		if tick > v.now:
			break
		if tick >= v.from and tick > 0:
			times += 1
			if times == 1:
				before = lord[2]
		else:
			before = lord[1]
		after = lord[1]
	if times == 0 or before == after and times < 2:
		return ""
	if GameState.get_organization(before) == null or GameState.get_organization(after) == null:
		return ""
	var had := GameState.get_organization(before).short_name()
	var has := GameState.get_organization(after).short_name()
	if before == after:
		return "%s（%sが失い、取り戻す）" % [_place(place), has]
	return "%s（%sから%s%sへ）" % [_place(place), had, "%d度替わって" % times if times > 2 else "", has]


static func _people(v: Voice) -> String:
	var at_first := -1.0
	var at_last := -1.0
	for row: Array in GameState.world.annals:
		var tick := int(row[Annals.TICK])
		if tick >= v.from and at_first < 0.0:
			# A world saved before the numbers were kept has none for its youth.
			if tick - v.from > 10 * SimConfig.TICKS_PER_YEAR:
				return ""
			at_first = float(row[Annals.POPULATION])
		if tick <= v.until:
			at_last = float(row[Annals.POPULATION])
	if at_first <= 0.0 or at_last <= 0.0 or not v.complete:
		return ""
	var change := at_last / at_first
	var words := {"a": _round(at_first), "b": _round(at_last)}
	if change >= 1.12:
		return "世の民は{a}人から{b}人へ増えた。".format(words)
	if change <= 0.9:
		return "世の民は{a}人から{b}人へ減った。".format(words)
	return ""


## What went along the roads: thinned by a war, stopped, or going again. Only what the
## annals show; which town was cut off, and for how long, nobody wrote down.
static func _roads(v: Voice) -> String:
	if not v.complete:
		return ""
	var facts := Timeline.facts()
	for war_id: String in facts["war_order"]:
		var war: Dictionary = facts["wars"][war_id]
		if int(war["start"]) < v.from or int(war["start"]) >= v.until:
			continue
		var was := _count_at(war["start"], Annals.TRADE)
		var least := was
		for row: Array in GameState.world.annals:
			if int(row[Annals.TICK]) > int(war["start"]) and int(row[Annals.TICK]) < v.until \
					and (int(war["end"]) < 0 or int(row[Annals.TICK]) <= int(war["end"]) + Annals.FIRST_STRIDE):
				least = minf(least, row[Annals.TRADE])
		if was >= BUSY_ROADS and least <= was * 0.8:
			return "戦のあいだ、街道を行く荷は%sに細った。" % ("ほとんど跡形もないまで" if least < was * 0.1
				else "およそ%d割" % clampi(roundi(least / was * 10.0), 1, 8))
	var at_first := _count_at(v.from, Annals.TRADE)
	var at_last := _count_at(v.until, Annals.TRADE)
	if at_first >= BUSY_ROADS and at_last < 1.0:
		return "街道を行く荷は、この時代のうちにほとんど絶えた。"
	if at_first >= 0.0 and at_first < 1.0 and at_last >= BUSY_ROADS and _went_before(v.from):
		return "細りきっていた荷が、ふたたび街道を行き交うようになった。"
	return ""


## Whether the roads had ever been busy before a season.
static func _went_before(tick: int) -> bool:
	return GameState.world.annals.any(func(row: Array) -> bool:
		return int(row[Annals.TICK]) < tick and float(row[Annals.TRADE]) >= BUSY_ROADS)


## To two figures: nobody counted heads.
static func _round(value: float) -> String:
	var step := 1
	while value / step >= 100.0:
		step *= 10
	return "%d" % (roundi(value / step) * step)


# ====================================================================== briefly

## An event in the margin of a chapter: what it was called and what it came to.
static func brief(e: HistoryEvent) -> String:
	var p := e.payload
	var name := EventNames.of_event(e)
	var lead := name + "。" if name != "" else ""
	# A state overturned in the season it is told of still has its old name there.
	var here := _brief_name(e.subject_org_id, e.tick)
	match EraBook._sort_of(e):
		"war":
			return "国が割れ、%sが始まる" % (name if name != "" else "戦") if String(p["war"].get("cause", "")) != "renewal" \
				else ("%sが始まる" % (name if name != "" else "国と国との戦") if Timeline.is_first_war(e)
					else "休戦が破れ、%sが始まる" % (name if name != "" else "ふたたび戦"))
		"peace_made":
			return "%sが終わる（%s）" % [ChronicleText.war_span(int(p.get("years", 0)), name), CivilWar.outcome_label(String(p.get("outcome", "")))]
		"battle":
			return "%s、%s" % [name if name != "" else "合戦", "陣地が破られる" if bool(p["battle"].get("taken", false)) else "決着つかず"]
		"refounded":
			return "%s%sが倒れ、%sが興る" % [lead, _brief_name((p.get("organization", {}) as Dictionary).get("parent_org_id", ""), e.tick), here]
		"seceded":
			return "%s%sから%sが分かれて立つ" % [lead, _brief_name((p.get("organization", {}) as Dictionary).get("parent_org_id", ""), e.tick), here]
		"overturned":
			return "%s%sの政が覆る" % [lead, here]
		"incident":
			match String(p.get("incident_kind", "")):
				"assassination":
					return "%s%sが殺される" % [lead, _brief_person(StringName(p.get("victim_person_id", e.subject_person_id)))]
				"excommunication":
					return "%s%sが破門される" % [lead, _brief_name(p.get("target_house_id", ""), e.tick)]
				"uprising":
					return "%s国じゅうの民が立ち上がる" % lead
			return "%s都が兵に押さえられる" % lead
		"quarrel":
			var a := _brief_name(p.get("instigator", ""), e.tick)
			var b := _brief_name(p.get("target", ""), e.tick)
			match String(p.get("outcome", "")):
				"won":
					return "%s%sが%sを陥れる" % [lead, a, b]
				"backfired":
					return "%s%sの企てが%sに見破られる" % [lead, a, b]
			return "%s%sと%sの政争、痛み分け" % [lead, a, b]
		"branch":
			return "%s%sから%sが分かれる" % [lead, _brief_name((p.get("organization", {}) as Dictionary).get("parent_org_id", ""), e.tick), here]
		"house_end":
			var house := GameState.get_organization(e.subject_org_id)
			# Of one as old as the world the year says its age already.
			return "%sが絶える%s" % [here, "（開闢以来の名家）" if HouseNaming.founded_uji(house) else ("" if house.founding_tick <= 0
				else "（%d年の家）" % _years(house.founding_tick, e.tick))]
		"rising":
			var place := _place(p["seized_settlement"]) if String(p.get("seized_settlement", "")) != "" else ""
			if String(p.get("reason", "")) == "revolt":
				return "%s%sが%sから%sを奪う" % [lead, here, _brief_name(p.get("from_house_id", ""), e.tick), place]
			return "%sが%s貴族に列する" % [here, "%sの領主となり、" % place if place != "" else ""]
		"hereditary":
			return "%sの座が%sの家職となる" % [ChronicleText.office(String(p.get("office", "")),
				GameState.get_organization(StringName(p.get("polity", "")))), _brief_name(p.get("house", ""), e.tick)]
		"born":
			return "%sが%sを説く" % [_brief_person(e.subject_person_id), EraBook._doctrine_name(e)]
		"adopted":
			return "%sが%sを国是に掲げる" % [_brief_name(p.get("polity", ""), e.tick), EraBook._doctrine_name(e)]
		"suppressed":
			return "%s%sが禁じられる" % [lead, EraBook._doctrine_name(e)]
		"crowned":
			return "%sが%sとなる" % [_brief_person(e.subject_person_id), _title_at({"person": e.subject_person_id,
				"event": e.event_id, "state": e.subject_org_id})]
		"faith":
			return "%sが興る" % here
		"body":
			return "%s%sが生まれる" % [lead, here]
		"great":
			return "%s、「%s」と称えられる" % [_brief_person(e.subject_person_id), p.get("title", "")]
		"deed":
			return DeedTales.brief(e)
		"calamity":
			var def := ContentRegistry.get_disaster(StringName(p.get("definition_id", "")))
			if def == null:
				return "災いが起きる"
			if p.has("target_settlement_id"):
				return "%sに%s" % [_place(p["target_settlement_id"]), def.display_name]
			return "%sに恵まれる" % def.display_name if def.is_benevolent else "%sが世を襲う" % def.display_name
	return e.description.get_slice("。", 0)


static func _brief_name(id: Variant, tick: int) -> String:
	var org := GameState.get_organization(StringName(str(id)))
	if org == null:
		return "名も残らぬもの"
	return EraBook.state_name(org, tick) if org.kind == Organization.OrgKind.POLITICAL_SYSTEM else org.short_name()


static func _brief_person(id: StringName) -> String:
	var person := GameState.get_person(id)
	return person.given_name if person != null else "名の伝わらぬ者"
