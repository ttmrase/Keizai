class_name DeedTales
extends RefCounted

## 逸話を語る — what people did, told wherever they are told of.
##
## The chronicle tells each deed as it happens (ChronicleText.deed). This is the
## telling of it afterwards: what a beast had done before somebody ended it, what a
## life is remembered for, what an obituary says of a death that was somebody's own
## doing, and how much of an age a deed was. EraTale, EraBook, Farewells and
## Biography ask here, so none of them can tell it otherwise than the others.
##
## A beast is known by its place, its name and the season it was first heard of. The
## entries about one lead back to each other: each came of the one before it.

## How long a beast went on for its end to be worth telling by that alone.
const LONG := 20
## Whoever does a thing nobody has done for so many years is the first to do it.
const GENERATION := 40
## How bad a name each kind leaves.
const ILL := ["hoard", "flee"]

## Every deed on the record, in the order they were done.
static var _cursor := RecordCursor.new()
static var _deeds: Array[HistoryEvent] = []


## Every deed, and everything that befell a place where nobody did one.
static func all() -> Array[HistoryEvent]:
	read_on()
	return _deeds


## Looks through what has been written since; false if `until` (Time.get_ticks_usec)
## came first.
static func read_on(until := -1) -> bool:
	if not _cursor.stands():
		_deeds = [] as Array[HistoryEvent]
		_cursor.start_over()
	var buffer := HistoryLog.buffer
	if _cursor.at() == buffer.size():
		return true
	for i in range(_cursor.at(), buffer.size()):
		if buffer[i].event_type == HistoryEvent.EventType.DEED:
			_deeds.append(buffer[i])
		if until >= 0 and i % 256 == 255 and Time.get_ticks_usec() >= until:
			_cursor.catch_up(i + 1)
			return false
	_cursor.catch_up()
	return true


# ------------------------------------------------------------------- the beasts

static func is_of_a_beast(e: HistoryEvent) -> bool:
	return e != null and e.event_type == HistoryEvent.EventType.DEED and String(e.payload.get("beast", "")) != ""


static func is_same_beast(a: HistoryEvent, b: HistoryEvent) -> bool:
	return is_of_a_beast(a) and is_of_a_beast(b) and a.payload["beast"] == b.payload["beast"] \
		and int(a.payload.get("beast_since", a.tick)) == int(b.payload.get("beast_since", b.tick)) \
		and String(a.payload.get("settlement_id", "")) == String(b.payload.get("settlement_id", ""))


## What is written of a beast before this entry, the oldest first.
static func before(e: HistoryEvent) -> Array[HistoryEvent]:
	var out: Array[HistoryEvent] = []
	var at := e
	while is_of_a_beast(at) and not bool(at.payload.get("new_beast", false)):
		var earlier := HistoryLog.find_event(at.origin_event_id)
		if earlier == at or not is_same_beast(earlier, e):
			break
		out.push_front(earlier)
		at = earlier
	return out


## And after it.
static func after(e: HistoryEvent) -> Array[HistoryEvent]:
	return all().filter(func(other: HistoryEvent) -> bool:
		return comes_before(e, other) and is_same_beast(e, other))


## Entries are numbered as they are written, so this holds within a season too.
static func comes_before(a: HistoryEvent, b: HistoryEvent) -> bool:
	return a.tick < b.tick if a.tick != b.tick else String(a.event_id).to_int() < String(b.event_id).to_int()


static func is_slaying(e: HistoryEvent) -> bool:
	return String(e.payload.get("kind", "")) == "hunt" and String(e.payload.get("outcome", "")) in ["slain", "both"]


static func is_death(e: HistoryEvent) -> bool:
	return e.subject_person_id != &"" and bool(e.payload.get("dead", false))


## The villages and the people that some of its entries took, leaving out whoever fell
## in the act of ending it: {villages: Array[String], fallen: Array[HistoryEvent]}.
static func toll(entries: Array[HistoryEvent]) -> Dictionary:
	var villages: Array[String] = []
	var fallen: Array[HistoryEvent] = []
	for e in entries:
		if String(e.payload.get("village", "")) != "":
			villages.append(String(e.payload["village"]))
		elif is_death(e) and not is_slaying(e):
			fallen.append(e)
	return {"villages": villages, "fallen": fallen}


## 「峠の村を滅ぼし、レーヌを殺した」, to go before the beast's name; "" for one that
## had done neither. To somebody of `p`'s own it is said whose.
static func _what_it_had_done(e: HistoryEvent, p: NotableIndividual = null) -> String:
	var taken := toll(before(e))
	var villages: Array[String] = taken["villages"]
	var fallen: Array[HistoryEvent] = taken["fallen"]
	var out := ""
	if not villages.is_empty():
		out = "%sを滅ぼ%s" % [villages_of(villages), "し、" if not fallen.is_empty() else "した"]
	if fallen.size() == 1:
		var kin := ChronicleText.kin(GameState.get_person(fallen[0].subject_person_id), p)
		out += "%s%sを殺した" % [kin + "の" if kin != "" else "", _given(fallen[0].subject_person_id)]
	elif not fallen.is_empty():
		out += "%d人を殺した" % fallen.size()
	return out


static func villages_of(villages: Array[String]) -> String:
	return "と".join(villages) if villages.size() <= 2 else "%sの村" % EraTale.many(villages.size())


static func _given(id: Variant) -> String:
	var p := GameState.get_person(StringName(str(id)))
	return p.given_name if p != null else "名の伝わらぬ者"


static func _years(from: int, to: int) -> int:
	return maxi(0, int((to - from) / SimConfig.TICKS_PER_YEAR))


static func _place(e: HistoryEvent) -> String:
	var s: SettlementState = GameState.world.settlements.get(StringName(e.payload.get("settlement_id", "")))
	return s.display_name if s != null else "ある地"


static func trouble(e: HistoryEvent) -> String:
	return "飢饉" if String(e.payload.get("trouble", "")) == "famine" else "干魃"


## What is done with each thing that can be built, before a た.
const RAISED := {"bridge": "架け", "levee": "築い", "tower": "建て"}
const STOOD_UP := {"bridge": "架かっ", "levee": "築かれ", "tower": "建っ"}


# -------------------------------------------------------------------- the lives

## The name a deed is worth among those who come after, or "". Most are worth none:
## a line in the chronicle and a sentence in a life is what they come to.
##   Whoever ended a beast that had taken a life or a village; a new one killed on
##   its first night, one driven off and one that won are only told of.
##   Whoever built what still stands under a name.
##   Whoever was the first of their generation, anywhere, to shut the granary on a
##   famine, or to open it: a long hunger has a dozen lords do one or the other, and
##   what is remembered is who began it.
##   Whoever stayed with the sick and died of it, and whoever left a capital to them.
## `done` is what is on the doer's own record of it, which is all there is to go by once
## the entry itself has been folded away: whatever cannot be told from that gives none.
static func epithet_for(done: Dictionary) -> String:
	var e := HistoryLog.find_event(StringName(done.get("event", "")))
	if e == null:
		e = HistoryEvent.new()
		e.event_type = HistoryEvent.EventType.DEED
		e.subject_person_id = &"gone"
		e.payload = done
	match String(e.payload.get("kind", "")):
		"hunt":
			if not is_slaying(e):
				return ""
			if String(e.payload.get("avenged", "")) != "":
				return "仇を討った"
			var taken := toll(before(e))
			if (taken["villages"] as Array).is_empty() and (taken["fallen"] as Array).is_empty():
				return ""
			return "魔物と刺し違えた" if is_death(e) else "魔物殺しの"
		"build":
			return {"bridge": "橋を架けた", "levee": "堤を築いた", "tower": "塔を建てた"}.get(String(e.payload.get("thing", "")), "")
		"hoard":
			return "倉を閉ざした" if String(e.payload.get("trouble", "")) == "famine" and _is_first_in_a_generation(e) else ""
		"open":
			return "倉を開いた" if String(e.payload.get("trouble", "")) == "famine" and _is_first_in_a_generation(e) else ""
		"stay":
			return "病に背を向けぬ" if is_death(e) else ""
		"flee":
			return "都を捨てた" if bool(e.payload.get("capital", false)) else ""
	return ""


static func _is_first_in_a_generation(e: HistoryEvent) -> bool:
	for other in all():
		if not comes_before(other, e):
			break
		if other.payload.get("kind") == e.payload["kind"] and _years(other.tick, e.tick) < GENERATION:
			return false
	return true


## What somebody is remembered for having done, as a line under a heading:
## ["事績" or "悪評", words], or [] for nearly everybody. A death by a deed is told
## as the end it was (see end_of) and not here. With `from` and `until`, the most of
## what they did in those seasons (`until` -1: up to now).
static func remembered(p: NotableIndividual, from := -1, until := -1) -> Array:
	var best: HistoryEvent = null
	for d: Dictionary in p.deeds:
		if from >= 0 and int(d["tick"]) < from or until >= 0 and int(d["tick"]) > until:
			continue
		var e := HistoryLog.find_event(StringName(d.get("event", "")))
		if e != null and not is_death(e) and (best == null or _worth_of_a_life(e) > _worth_of_a_life(best)):
			best = e
	if best == null:
		return []
	return ["悪評" if String(best.payload.get("kind", "")) in ILL else "事績",
		"%s（%s）" % [_done(best, p), ChronicleText.year(best.tick)]]


static func _worth_of_a_life(e: HistoryEvent) -> int:
	match String(e.payload.get("kind", "")):
		"hunt":
			return 0 if not is_slaying(e) else (6 if _what_it_had_done(e) != "" else 3)
		"build":
			return 5
		"stay", "flee":
			return 2
	return 4


## 「峠の村を滅ぼしたザギ野の赤尾を、27年ののちに討った」
static func _done(e: HistoryEvent, p: NotableIndividual) -> String:
	var facts := e.payload
	var place := _place(e)
	match String(facts.get("kind", "")):
		"hunt":
			var beast := String(facts.get("beast", ""))
			if not is_slaying(e):
				return "%sを町から退けた" % beast
			var lost := GameState.get_person(StringName(facts.get("avenged", "")))
			var years := _years(int(facts.get("beast_since", e.tick)), e.tick)
			return "%s%s%sを%s討った" % ["%s%sの仇、" % [ChronicleText.kin(lost, p), lost.given_name] if lost != null else "",
				_what_it_had_done(e) if lost == null else "", beast, "、%d年ののちに" % years if years >= 3 else ""]
		"build":
			return "%sに%sを%sた" % [place, facts.get("landmark", ""), RAISED.get(String(facts.get("thing", "")), "築い")]
		"open":
			return "%sの%sで、民に倉を開いた" % [trouble(e), place]
		"hoard":
			return "%sの%sで、穀を買い占めた" % [trouble(e), place]
		"stay":
			return "疫病の%sに留まった" % place
		"flee":
			return "疫病の%s%sを捨てて逃れた" % ["都" if bool(facts.get("capital", false)) else "", place]
	return ""


## How somebody died who died of what they did: after which beast, and what became of
## it; or among whose sick. "" for every other death.
static func end_of(p: NotableIndividual) -> String:
	var death := HistoryLog.find_event(p.death_event_id)
	var e := HistoryLog.find_event(death.origin_event_id) if death != null \
		and String(death.payload.get("cause", "")) in ["beast", "vigil"] else null
	if e == null or e.event_type != HistoryEvent.EventType.DEED:
		return ""
	if String(e.payload.get("kind", "")) == "stay":
		return "疫病の%sを離れず、病む民のもとで倒れた" % _place(e)
	var beast := _what_it_had_done(e, p) + String(e.payload.get("beast", ""))
	if is_slaying(e):
		return "%sを討ち、みずからも戻らなかった" % beast
	var out := "%sを追い、戻らなかった" % beast
	for later in after(e):
		if is_slaying(later):
			var slayer := GameState.get_person(later.subject_person_id)
			var kin := ChronicleText.kin(slayer, p)
			var years := _years(e.tick, later.tick)
			return out + "。%s%sがこれを討ったのは、%sである" % [kin, _given(later.subject_person_id),
				"%d年の後" % years if years > 0 else "同じ年のうち"]
	return out


## The same in a word, for a list.
static func end_in_a_word(p: NotableIndividual) -> String:
	var death := HistoryLog.find_event(p.death_event_id)
	return {"beast": "魔物に倒れる", "vigil": "疫病の地に残る"}.get(String(death.payload.get("cause", "")), "") if death != null else ""


# --------------------------------------------------------------------- the ages

## How much of an age a deed was, on the scale of EraBook.weight_of. Most were one
## valley's news for a winter.
static func weight(e: HistoryEvent) -> int:
	var ruler := String(e.payload.get("seat", "")) == "ruler"
	match String(e.payload.get("kind", "")):
		"build":
			return 34
		"hunt":
			if is_death(e) and ruler:
				return 44
			if not is_slaying(e):
				return 14 if is_death(e) and String(e.payload.get("seat", "")) == "head" else 0
			return int(minf(32.0, worth_of_ending(e))) + (6 if ruler else 0)
		"stay":
			return 24 if is_death(e) else 0
		"flee":
			return 22 if bool(e.payload.get("capital", false)) else 0
		"harm":
			return 9 if e.payload.has("village") else 0
	return 8


## How good a story the end of a beast is: by how long it had been there and what it
## had taken. 0 for one that had hardly been heard of.
static func worth_of_ending(e: HistoryEvent) -> float:
	var taken := toll(before(e))
	var years := _years(int(e.payload.get("beast_since", e.tick)), e.tick)
	var lost := (taken["villages"] as Array).size() + (taken["fallen"] as Array).size()
	if lost == 0 and years < LONG:
		return 0.0
	return 14.0 + minf(9.0, years * 0.25) + minf(9.0, lost * 3.0) + (4.0 if String(e.payload.get("avenged", "")) != "" else 0.0)


## A deed in the margin of a chapter.
static func brief(e: HistoryEvent) -> String:
	var p := e.payload
	var who := _given(e.subject_person_id)
	var beast := String(p.get("beast", ""))
	match String(p.get("kind", "")):
		"hunt":
			var years := _years(int(p.get("beast_since", e.tick)), e.tick)
			match String(p.get("outcome", "")):
				"slain":
					return "%sが%sを討つ%s" % [who, beast, "（%d年の災い）" % years if years >= LONG else ""]
				"both":
					return "%sが%sと相討ちになる" % [who, beast]
				"driven":
					return "%sが%sを退ける" % [who, beast]
			return "%sが%sに挑み、倒れる" % [who, beast]
		"harm":
			return "%sが%sを滅ぼす" % [beast, p["village"]] if p.has("village") else "%sが町を囲む" % beast
		"open":
			return "%sが%sの%sで倉を開く" % [who, trouble(e), _place(e)]
		"hoard":
			return "%sが%sの%sで穀を買い占める" % [who, trouble(e), _place(e)]
		"stay":
			return "%sが疫病の%sに留まり、%s" % [who, _place(e), "倒れる" if is_death(e) else "病む民を見舞う"]
		"flee":
			return "%sが疫病の%s%sを捨てる" % [who, "都" if bool(p.get("capital", false)) else "", _place(e)]
		"build":
			return "%sが%sに%sを%s" % [who, _place(e), p.get("landmark", ""),
				{"bridge": "架ける", "tower": "建てる"}.get(String(p.get("thing", "")), "築く")]
	return e.description.get_slice("。", 0)
