class_name WorldBook
extends RefCounted

## 世界の書 — a whole world written out as one book, to be read from front to
## back and carried away as plain text.
##
## It says nothing the game does not already know: the chapters are EraBook's,
## the lives Biography's, the feuds Sagas'. This puts them in order, adds what
## only a whole book has — how each house ended, which country came out of which,
## and last and apart, the god's own ledger — and does it a little at a time, so
## that a world of a thousand years can be written while the screen stays alive.
##
##     var book := WorldBook.new()
##     while not book.write_on(Time.get_ticks_usec() + WorldBook.WORK_USEC):
##         await get_tree().process_frame
##
## Nothing is saved and nothing is drawn from a random stream: the same world at
## the same season is always the same book.
##
## What it is made of is SECTIONS, in the order they are bound. Each is a function
## of the world that gives back one section, or an Array of them:
##   title       String  what it is called in the contents
##   paragraphs  Array   what it says. Each entry is
##                         String      a paragraph; its lines are kept as they are
##                         {"head"}    a small heading
##                         {"note"}    a word in the margin
##                         Callable    work put off: asked later, in a turn of its
##                                     own, for an entry or an Array of them (more
##                                     Callables among them go after the rest)
## and, if it wants them:
##   under       String  the part of the book it belongs to, over it in the contents
##   subtitle    String  what is said beneath its title
##   apart       bool    not the world's own history but the god's
## A section with nothing to say gives no paragraphs, and is left out. Whatever
## takes more than a few milliseconds belongs in a Callable.

static var SECTIONS: Array[Callable] = [
	WorldBook._title_page,
	WorldBook._chapters,
	WorldBook._lives,
	Farewells.reign_roll,
	WorldBook._houses,
	WorldBook._states,
	Gazetteer.section,
	WorldBook._doctrines,
	WorldBook._feuds,
	WorldBook._gods_ledger,
	WorldBook._colophon,
]

## How long a frame's worth of writing goes on before another turn is not begun. A
## turn is a few milliseconds at most, and a frame has SimClock.FRAME_BUDGET_USEC.
const WORK_USEC := 4500
## The most lines of prophecies and of calamities the ledger spells out.
const LEDGER_LINES := 24
## What being called great once is worth among those who could have a life in the book.
const GREAT := 40
## Lives weighed in one turn of work.
const LOOK_AT := 4
## How far in a branch of a tree of houses is set.
const DEEPEST := 4
## Turning points of a feud told before the rest are only counted.
const FEUD_LINES := 6

## The finished sections, in order. More are added while the book is being written.
var sections: Array[Dictionary] = []
## What is being written now, for whoever is waiting.
var writing := "年代記を読み返している"
## The longest a single turn of work has taken, and how many there were.
var longest_usec := 0
var longest_was := ""
var turns := 0

var _world: WorldState = GameState.world
## Turns of work not taken yet: [what, Callable, which part of the book]. One that is
## not finished answers false and is asked again.
var _left: Array = []
## The parts the work comes in, for saying how far along it is: {weight, taken, turns,
## far}. What a section will have to do is only known once it has been asked, so each
## is given its weight beforehand; `far` says how much of a reading is behind.
var _parts: Array[Dictionary] = []
var _furthest := 0.0
var _began := false


## Everything at once, for whoever can wait.
static func compile() -> WorldBook:
	var book := WorldBook.new()
	while not book.write_on(Time.get_ticks_usec() + 1000000):
		pass
	return book


## Writes until `until` (Time.get_ticks_usec); true once the book is finished.
## At least one turn is always taken.
func write_on(until: int) -> bool:
	if not _began:
		_began = true
		_prepare()
	while not _left.is_empty():
		var turn: Array = _left[0]
		if turn[0] != "":
			writing = turn[0]
		var started := Time.get_ticks_usec()
		var answer: Variant = (turn[1] as Callable).call(until)
		if Time.get_ticks_usec() - started > longest_usec:
			longest_usec = Time.get_ticks_usec() - started
			var asked: Callable = turn[1]
			longest_was = "%s %s.%s" % [writing, (asked.get_object() as Script).get_global_name()
				if asked.get_object() is Script else &"", asked.get_method()]
		turns += 1
		_parts[turn[2]]["taken"] += 1
		if not (answer is bool and answer == false):
			_left.pop_front()
		if Time.get_ticks_usec() >= until:
			break
	return _left.is_empty()


func is_finished() -> bool:
	return _began and _left.is_empty()


## How far along it is, 0 to 1. It never goes back, whatever work turns up on the way.
func progress() -> float:
	if is_finished():
		return 1.0
	if not _began:
		return 0.0
	var whole := 0.0
	var behind := 0.0
	var now: int = _left[0][2]
	for i in _parts.size():
		var part := _parts[i]
		whole += part["weight"]
		if i < now:
			behind += part["weight"]
		elif i == now:
			var through: float = (part["far"] as Callable).call() if (part["far"] as Callable).is_valid() \
				else float(part["taken"]) / maxf(1.0, part["turns"])
			behind += float(part["weight"]) * clampf(through, 0.0, 1.0)
	_furthest = maxf(_furthest, minf(behind / whole, 0.99))
	return _furthest


## Whether the world it is about is still the one being played.
func is_of_this_world() -> bool:
	return _world == GameState.world


# =================================================================== the work

## First the record is read through, as every section will want it, then each
## section is asked for in turn and its own work done before the next.
func _prepare() -> void:
	var length := maxf(1.0, HistoryLog.buffer.size())
	var kept := maxf(1.0, HistoryLog.backbone.size())
	# In thousands of events, by how long each takes over one.
	_read_first(HistoryLog.read_ids, length * 0.6, func() -> float: return HistoryLog._by_id_buffer / length)
	_read_first(EventNames.read_on, length * 0.6, func() -> float: return EventNames._seen / kept)
	_read_first(EraBook.read_on, length * 1.2, func() -> float: return EraBook._cursor.at() / length)
	_read_first(Timeline.read_on, length * 0.8, func() -> float: return Timeline._cursor.at() / length)
	_read_first(LifeIndex.read_on, length * 4.0, func() -> float: return LifeIndex._read / length)
	_read_first(Sagas.read_on, length * 1.2, func() -> float: return Sagas._seen / kept)
	_read_first(DeedTales.read_on, length * 0.05, func() -> float: return DeedTales._cursor.at() / length)
	_read_first(StateLand.read_on, length * 0.3, func() -> float: return StateLand._read / kept)
	for section in SECTIONS:
		var weight := 1000.0
		match section.get_method():
			&"_chapters":
				weight = (EraBook.current_index() + 1) * 700.0
			&"_lives":
				weight = GameState.people_with_roles().size() * 60.0
			&"reign_roll":
				weight = EraBook.current_index() * 900.0
			&"_houses":
				weight = 4000.0
		_left.append(["", _ask.bind(section, _parts.size()), _parts.size()])
		_parts.append({"weight": weight, "taken": 0, "turns": 1, "far": Callable()})


func _read_first(read: Callable, weight: float, far: Callable) -> void:
	_left.append(["年代記を読み返している", read, _parts.size()])
	_parts.append({"weight": weight, "taken": 0, "turns": 1, "far": far})


func _ask(_until: int, section: Callable, part: int) -> void:
	var answer: Variant = section.call(_world)
	var given: Array = answer if answer is Array else [answer]
	var turns_of_it: Array = []
	for one: Dictionary in given:
		if one.is_empty():
			continue
		var entry := one.duplicate()
		entry["paragraphs"] = []
		var label: String = "%sを書いている" % String(one["title"]).get_slice("　", 0)
		for paragraph: Variant in one.get("paragraphs", []):
			turns_of_it.append([label, _put.bind(entry, paragraph, part), part])
		turns_of_it.append(["", _bind.bind(entry), part])
	# Right after this one, ahead of the sections still to be asked.
	_parts[part]["turns"] += turns_of_it.size()
	for i in range(turns_of_it.size() - 1, -1, -1):
		_left.insert(1, turns_of_it[i])


func _put(_until: int, section: Dictionary, paragraph: Variant, part: int) -> void:
	var said: Variant = (paragraph as Callable).call() if paragraph is Callable else paragraph
	var later := 1
	for one: Variant in said if said is Array else [said]:
		if one is Callable:
			# Work that turned out to be several pieces: a turn for each, after this one.
			_left.insert(later, ["", _put.bind(section, one, part), part])
			_parts[part]["turns"] += 1
			later += 1
		elif one is Dictionary and (one as Dictionary).has("title"):
			section.merge(one, true)     # a title only known once the work was done
		elif not (one is String and (one as String).is_empty()):
			section["paragraphs"].append(one)


func _bind(_until: int, section: Dictionary) -> void:
	if not (section["paragraphs"] as Array).is_empty():
		sections.append(section)


# ================================================================== as text

## The whole book as it would be pasted somewhere.
func to_text() -> String:
	var out: Array[String] = []
	var under := ""
	for section in sections:
		if section.get("apart", false):
			out.append("＊　＊　＊")
		if String(section.get("under", "")) != under and String(section.get("under", "")) != "":
			out.append("【%s】" % section["under"])
		under = String(section.get("under", ""))
		out.append(text_of(section))
	return "\n\n".join(out) + "\n"


static func text_of(section: Dictionary) -> String:
	var out: Array[String] = ["■ %s%s" % [section["title"],
		"（%s）" % section["subtitle"] if String(section.get("subtitle", "")) != "" else ""]]
	for paragraph: Variant in section["paragraphs"]:
		if paragraph is String:
			out.append(paragraph)
		elif (paragraph as Dictionary).has("head"):
			out.append("◆ %s" % paragraph["head"])
		elif paragraph.has("note"):
			out.append(paragraph["note"])
	return "\n\n".join(out)


## How many letters a section holds, for saying how long it is.
static func length_of(section: Dictionary) -> int:
	return text_of(section).length()


# ============================================================ 表紙, 奥付

static func _span() -> String:
	return "0〜%d年" % SimClock.year()


static func _title_page(world: WorldState) -> Dictionary:
	return {"title": WorldCode.title_of(world), "subtitle": "世界の書　%s" % _span(), "paragraphs": [
		func() -> Array: return _title_words(world)]}


static func _title_words(world: WorldState) -> Array:
	var born := 0
	var dead := 0
	for age in EraBook.noted():
		born += int(age["births"])
		dead += int(age["deaths"])
	var rulers := {}
	for reign in EraBook.reigns():
		rulers[reign["person"]] = true
	var states := GameState.organizations_of_kind(Organization.OrgKind.POLITICAL_SYSTEM, false).size()
	var out: Array = [("これは、開闢の日から%d年のあいだに%sで起きたことを、年代記から起こして綴った書である。" % [
		SimClock.year(), _places(world)]) if SimClock.year() > 0 else "これは、いま始まったばかりの世の書である。"]
	if SimClock.year() > 0:
		out.append("%s、%d人がその長の座に就いた。%d人が生まれ、%d人が世を去ったが、名を残した者はわずかで、残りの者の名はこの書にない。" % [
			"これまでに%sの国が興り" % EraTale.many(states) if states > 1 else "国は一度も倒れることなく", rulers.size(), born, dead])
	out.append({"note": "この世を見守る神　%s" % Feats.rank_name(Oracle.unlocked_count())})
	out.append({"note": "世界の符号　%s" % WorldCode.of_world()})
	return out


static func _places(world: WorldState) -> String:
	var names: Array[String] = []
	for id: StringName in world.settlements:
		names.append((world.settlements[id] as SettlementState).display_name)
	return "%sなど%sの地" % ["・".join(names.slice(0, 3)), EraTale.many(names.size())] if names.size() > 3 else "・".join(names)


static func _colophon(_world_: WorldState) -> Dictionary:
	return {"title": "奥付", "paragraphs": [
		"この書は%sの時点で編まれた。世が続くかぎり、次に開くときには続きが書き足されている。" % ChronicleText.year(SimClock.current_tick),
		"符号「%s」から世界を始めれば、誰でもこれと同じ夜明けを見ることができる。そこから先に何が起きるかは、見守る神の手しだいである。" % WorldCode.of_world(),
	]}


# ================================================================= the ages

static func _chapters(_world_: WorldState) -> Array:
	var out: Array = []
	for i in EraBook.current_index() + 1:
		# The season a chapter opens there is nothing to say of it yet.
		if i > 0 and i == EraBook.current_index() and SimClock.current_tick % EraBook.CHAPTER_TICKS == 0:
			continue
		out.append({"title": "第%d章" % (i + 1), "under": "時代の書", "paragraphs": [_chapter.bind(i)]})
	return out


static func _chapter(index: int) -> Array:
	var chapter := EraBook.chapter(index)
	var out: Array = [{"title": "第%d章　%s" % [chapter["number"], chapter["title"]], "subtitle": "%d〜%s年" % [
		chapter["start_year"], str(chapter["end_year"]) if chapter["complete"] else "いま、%d" % SimClock.year()]}]
	out.append_array(chapter["lines"])
	var margin: Array[String] = []
	# What the chapter has told already is not listed after it: a book is read through.
	for e: HistoryEvent in chapter["moments"]:
		if not (chapter["told"] as Dictionary).has(e.event_id):
			margin.append("%s　%s" % [ChronicleText.year(e.tick), EraTale.brief(e)])
	if not margin.is_empty():
		out.append({"head": "また、この時代に"})
		out.append("\n".join(margin))
	out.append({"note": "生まれた者 %d　世を去った者 %d" % [chapter["births"], chapter["deaths"]]})
	return out


# ==================================================================== 列伝

## The greats, every one, and with the room that is left those the world gave a name
## to: the heads of states first. Nobody is called what somebody before them was.
static func _lives(_world_: WorldState) -> Dictionary:
	# The greats first: many of them never headed anything.
	var found := {}
	for great: Dictionary in GameState.greats:
		found[StringName(great["person_id"])] = _worth(GameState.get_person(StringName(great["person_id"])))
	var paragraphs: Array = []
	var seated := GameState.people_with_roles()
	for i in range(0, seated.size(), LOOK_AT):
		paragraphs.append(func() -> Array:
			for p: NotableIndividual in seated.slice(i, i + LOOK_AT):
				var worth := _worth(p)
				if worth > 0:
					found[p.person_id] = worth
			return [])
	paragraphs.append(_chosen_lives.bind(found))
	return {"title": "列伝", "subtitle": "名を残した者たち", "paragraphs": paragraphs}


static func _worth(p: NotableIndividual) -> int:
	var out := 0
	for great: Dictionary in GameState.greats:
		if StringName(great["person_id"]) == p.person_id:
			out += GREAT
	if Biography.epithet_word(p.person_id) != "":
		out += 10
		if Retainers.has_ruled(p):
			out += 15
	return out


static func _chosen_lives(found: Dictionary) -> Array:
	var ids := found.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool:
		return found[a] > found[b] if found[a] != found[b] else String(a) < String(b))
	var room := 4 + int(SimClock.year() / 200)
	var called := {}
	var chosen: Array[StringName] = []
	for id: StringName in ids:
		var word := Biography.epithet_word(id)
		if found[id] < GREAT and chosen.size() >= room:
			break
		if found[id] < GREAT and called.has(word):
			continue
		called[word] = true
		chosen.append(id)
	chosen.sort_custom(func(a: StringName, b: StringName) -> bool:
		var x := GameState.get_person(a).birth_tick
		var y := GameState.get_person(b).birth_tick
		return x < y if x != y else String(a) < String(b))
	return chosen.map(func(id: StringName) -> Callable: return _life.bind(id))


static func _life(id: StringName) -> Array:
	var p := GameState.get_person(id)
	var titles: Array[String] = []
	for great: Dictionary in GameState.greats:
		if StringName(great["person_id"]) == id:
			titles.append("「%s」" % great["title"])
	if titles.is_empty():
		titles.append(Biography.epithet_of(id))
	var life := _named_as_ruler(p) + Biography.life_of(id)
	for great in Greatness.entries_of(id):
		# The life of somebody who held neither seat nor office does not come to it.
		if not life.contains(great["text"]):
			life += "のちの世は「%s」と称えた。%s" % [great["title"], great["text"]]
		life = life.replace(great["text"], _as_it_turned_out(great))
	return [{"head": "%s　%s　%s〜%s" % [p.full_name, "".join(titles), ChronicleText.year(p.birth_tick),
		ChronicleText.year(p.death_tick) if p.death_tick >= 0 else "いま"]}, life]


## The name somebody came to the head of a state under, where it is not the one they
## ended with: the chapters and the roll of reigns call them by it.
static func _named_as_ruler(p: NotableIndividual) -> String:
	for reign in EraBook.reigns():
		if reign["person"] == p.person_id:
			var name := EraTale._styled(p, reign["house"])
			return "国の長の座に就いたときの名は、%sである。" % name if name != p.full_name else ""
	return ""


## What a great is remembered for was written down when they were recognised, of a
## state or a faith that was standing then. Read later, it goes on to what became
## of it.
static func _as_it_turned_out(great: Dictionary) -> String:
	var text: String = great["text"]
	var basis: Array = great["basis"]
	var began := HistoryLog.find_event(StringName(basis[0])) if not basis.is_empty() else null
	var work := GameState.get_organization(began.subject_org_id) if began != null else null
	if work == null:
		return text
	var then := RegEx.create_from_string("([0-9]+)年を経てなお(続|根付)いている").search(text)
	if then == null:
		return text
	var became := "%d年を経たいまも%sいている" % [_years(work.founding_tick, SimClock.current_tick), then.get_string(2)]
	if work.dissolved_tick >= 0:
		became = "%s年を経てなお%sき、%sに%s" % [then.get_string(1), then.get_string(2), ChronicleText.year(work.dissolved_tick),
			"倒れた" if work.kind == Organization.OrgKind.POLITICAL_SYSTEM else "絶えた"]
	return text.replace(then.get_string(), became)


# ==================================================================== 諸家

static func _houses(_world_: WorldState) -> Dictionary:
	var paragraphs: Array = []
	for uji in HouseNaming.all_uji():
		paragraphs.append(_family.bind(uji))
	return {"title": "諸家の系譜", "subtitle": "氏ごとの家と、その行く末", "paragraphs": paragraphs}


## One 氏: how it fared, and a tree of the houses in it that were ever noble or gave
## a state its head. A house out of one that did neither hangs from the nearest that
## had.
static func _family(uji: StringName) -> Array:
	var all := HouseNaming.houses_of_uji(uji)
	var crowned := {}
	for reign in EraBook.reigns():
		crowned[reign["house"]] = true
	var shown: Array[Organization] = []
	var standing := 0
	for house in all:
		if house.is_active():
			standing += 1
		if house.org_id == uji or crowned.has(house.org_id) or not Timeline.noble_spells(house.org_id).is_empty():
			shown.append(house)
	var under := {}
	for house in shown:
		if house.org_id == uji:
			continue
		var above := GameState.get_organization(house.parent_org_id)
		while above != null and above.org_id != uji and not shown.has(above):
			above = GameState.get_organization(above.parent_org_id)
		# A household that served them on the first day came out of no branch.
		var parent: StringName = above.org_id if above != null and shown.has(above) else uji
		if not under.has(parent):
			under[parent] = [] as Array[Organization]
		(under[parent] as Array[Organization]).append(house)
	var lines: Array[String] = []
	_branch_lines(lines, GameState.get_organization(uji), under, 0)
	var words := "%d家が立ち、%s。" % [all.size(), "いまも%d家が残る" % standing if standing > 0 else "すべて絶えた"] \
		if all.size() > 1 else ("分家を出さず、いまも続く。" if standing > 0 else "分家を出すことなく絶えた。")
	var unseen := all.size() - shown.size()
	if unseen > 0:
		words += "うち%d家は、貴族に列することのないまま仕えた。" % unseen
	return [{"head": HouseNaming.uji_label(uji)}, words, "\n".join(lines)]


static func _branch_lines(lines: Array[String], house: Organization, under: Dictionary, depth: int,
		above: Organization = null) -> void:
	# There is no room to go further in than DEEPEST: from there on it is said whose
	# branch a house was.
	var of_whom := "（%sの分家）" % above.short_name() if depth > DEEPEST else ""
	lines.append("%s%s%s　%s" % ["　".repeat(mini(depth, DEEPEST) - 1) + "└ " if depth > 0 else "", house.short_name(),
		of_whom, _fate(house)])
	for child: Organization in under.get(house.org_id, []):
		_branch_lines(lines, child, under, depth + 1, house)


## 「0〜205年に絶える　国の長2人」
static func _fate(house: Organization) -> String:
	var crowned := {}
	for reign in EraBook.reigns():
		if reign["house"] == house.org_id:
			crowned[reign["person"]] = true
	var out := "%d〜" % maxi(0, ChronicleText.year_of(house.founding_tick))
	if house.is_active():
		out += "いま　%s" % HouseRank.title_of_house(house)
	else:
		out += _how_it_ended(house)
	if not crowned.is_empty():
		out += "　国の長%d人" % crowned.size()
	return out


## 「247年に絶える」, with the year a house sank to serving another before it did, or
## that nobody died of it: the last of them had gone to other houses.
static func _how_it_ended(house: Organization) -> String:
	var out := "%d年" % ChronicleText.year_of(house.dissolved_tick)
	var end: HistoryEvent = null
	for e in LifeIndex.events_of_house(house.org_id):
		if e.event_type == HistoryEvent.EventType.DISSOLVED and e.subject_org_id == house.org_id:
			end = e
	out += "に他家へ散る" if end != null and end.payload.has("once_ruled") and not end.payload.has("last_person") else "に絶える"
	var noble := Timeline.noble_spells(house.org_id)
	if not noble.is_empty() and int(noble[-1]["end"]) >= 0 and int(noble[-1]["end"]) < house.dissolved_tick:
		out = "%d年に家臣へ下り、" % ChronicleText.year_of(noble[-1]["end"]) + out
	return out


# ============================================================= 国々, 信仰, 思想

static func _states(_world_: WorldState) -> Dictionary:
	return {"title": "国々の系譜", "subtitle": "どの国がどの国を継いだか", "paragraphs": [_state_lines, _faith_lines]}


static func _state_lines() -> Array:
	var out: Array = []
	for polity in _by_age(Organization.OrgKind.POLITICAL_SYSTEM):
		var reigns := EraBook.reigns().filter(func(r: Dictionary) -> bool: return r["state"] == polity.org_id)
		var born := HistoryLog.find_event(Timeline.facts()["founded"].get(polity.org_id, polity.origin_event_id))
		var parent := GameState.get_organization(polity.parent_org_id)
		var words := "開闢の日に始まる。"
		if parent != null:
			var name := EventNames.of_event(born)
			var how := "%s%sから分かれて立つ。"
			match String(born.payload.get("schism_kind", "")) if born != null else "":
				"civil_war":
					how = "%s%sに背いて立つ。"
				"refounding":
					how = "%s%sに代わって興る。"
			words = how % [ChronicleText.in_event(name), EraBook.state_name(parent, polity.founding_tick)]
		if not reigns.is_empty():
			var first := GameState.get_person(reigns[0]["person"])
			var last := GameState.get_person(reigns[-1]["person"])
			words += "長は%d人、%s。" % [reigns.size(), "%sから%sまで" % [first.given_name, last.given_name]
				if reigns.size() > 1 else first.given_name]
		var was := EraBook.state_name(polity, polity.founding_tick)
		if was != polity.display_name:
			words += "はじめは%sと称した。" % was
		words += "%d年続いた。" % _years(polity.founding_tick, polity.dissolved_tick) if polity.dissolved_tick >= 0 \
			else "いまも続く。"
		out.append("%s　%d〜%s\n%s" % [polity.formal_name(), maxi(0, ChronicleText.year_of(polity.founding_tick)),
			ChronicleText.year(polity.dissolved_tick) if polity.dissolved_tick >= 0 else "いま", words])
	return out


static func _faith_lines() -> Array:
	var lines: Array[String] = []
	for faith in _by_age(Organization.OrgKind.RELIGION):
		var parent := GameState.get_organization(faith.parent_org_id)
		lines.append("%s　%s%s" % [faith.formal_name(), "%sに%sから分かれる" % [ChronicleText.year(faith.founding_tick),
			parent.formal_name()] if parent != null else "世の初めからの祈り",
			"、%sに絶える" % ChronicleText.year(faith.dissolved_tick) if faith.dissolved_tick >= 0 else ""])
	return [{"head": "祈りの枝分かれ"}, "\n".join(lines)] if lines.size() > 1 else []


static func _by_age(kind: Organization.OrgKind) -> Array[Organization]:
	var out := GameState.organizations_of_kind(kind, false)
	out.sort_custom(func(a: Organization, b: Organization) -> bool:
		return a.founding_tick < b.founding_tick if a.founding_tick != b.founding_tick else String(a.org_id) < String(b.org_id))
	return out


static func _years(from: int, to: int) -> int:
	return maxi(0, int((to - from) / SimConfig.TICKS_PER_YEAR))


static func _doctrines(_world_: WorldState) -> Dictionary:
	var ids := GameState.doctrines.keys()
	ids.sort_custom(func(a: StringName, b: StringName) -> bool:
		var x := Doctrines.get_doctrine(a).born_tick
		var y := Doctrines.get_doctrine(b).born_tick
		return x < y if x != y else String(a) < String(b))
	var paragraphs: Array = []
	for id: StringName in ids:
		paragraphs.append(_doctrine.bind(Doctrines.get_doctrine(id)))
	return {"title": "思想の系譜", "subtitle": "国のあるべき姿を説いた教え", "paragraphs": paragraphs}


static func _doctrine(d: Doctrine) -> String:
	var parent := Doctrines.get_doctrine(d.parent_id)
	var work := String((d.thinkers[0] as Dictionary).get("work", "")) if not d.thinkers.is_empty() else ""
	var out := "%s　%s\n%sが%s説いた。" % [d.name, ChronicleText.year(d.born_tick),
		_founder_name(d), "%sで" % work if work != "" else ""]
	if parent != null:
		out += ("%sに抗して生まれた教えである。" if d.derivation == "reaction" else "%sの流れを汲む。") % parent.name
	var held: Array[String] = []
	for a: Dictionary in d.adoptions:
		var polity := GameState.get_organization(StringName(a.get("polity", "")))
		if polity != null:
			# One that still holds it goes by the name it has now.
			var name := EraBook.state_name(polity, int(a.get("start", 0))) if int(a.get("end", -1)) >= 0 else polity.display_name
			held.append("%s（%d〜%s）" % [name, ChronicleText.year_of(int(a.get("start", 0))),
				ChronicleText.year(int(a["end"])) if int(a.get("end", -1)) >= 0 else "いま"])
	if not held.is_empty():
		out += "国是としたのは%s。" % "、".join(held)
	match d.state:
		"faded":
			out += "%sに廃れた。" % ChronicleText.year(d.state_tick)
		"underground":
			out += "いまは人目を忍んで語られている。"
	return out


## Whoever first taught it, by the name they had then, as the chapter that tells of it
## has them, and the one they ended with if that was another.
static func _founder_name(d: Doctrine) -> String:
	var founder := d.founder()
	if founder == null:
		return "名の伝わらぬ者"
	var born := HistoryLog.find_event(d.origin_event_id)
	var then := EraTale._styled(founder, Biography._house_before(founder, born)) if born != null else founder.full_name
	return then if then == founder.full_name else "%s（のちの%s）" % [then, founder.full_name]


# ==================================================================== 因縁

static func _feuds(_world_: WorldState) -> Dictionary:
	var paragraphs: Array = []
	for pair: Array in Sagas.longest(2 + int(SimClock.year() / 500)):
		paragraphs.append(_feud.bind(pair[0], pair[1]))
	return {"title": "因縁の記", "subtitle": "長く争った家と家", "paragraphs": paragraphs}


static func _feud(a: StringName, b: StringName) -> Array:
	var saga := Sagas.between(a, b)
	var beats: Array[Dictionary] = saga["beats"]
	if beats.is_empty():
		return []
	# The first wrong and the last word, and between them what had a name.
	var told: Array[Dictionary] = beats.duplicate()
	while told.size() > FEUD_LINES:
		var out_with := -1
		for i in range(1, told.size() - 1):
			if told[i]["name"] == "":
				out_with = i
				break
		told.remove_at(out_with if out_with > 0 else int(told.size() * 0.5))
	var lines: Array[String] = []
	for beat in told:
		var side := GameState.get_organization(beat["side"])
		lines.append("%s　%s%s" % [ChronicleText.year(beat["tick"]), beat["name"] if beat["name"] != ""
			else String(beat["label"]).replace("　", "、"), "（%sが制す）" % side.short_name() if side != null else ""])
	if told.size() < beats.size():
		lines.append("ほかに%sの出来事" % EraTale.many(beats.size() - told.size()))
	return [{"head": saga["title"]}, saga["summary"], "\n".join(lines),
		saga["ending"] if saga["ending"] != "" else saga["state"]]


# ================================================================== 神の記録

## What the chronicle does not say, because nobody in the world knows it.
static func _gods_ledger(_world_: WorldState) -> Dictionary:
	return {"title": "神の記録", "subtitle": "年代記には書かれていないこと", "apart": true, "paragraphs": [
		{"note": "ここに記すのは、世の人々の知らない、神の帳面である。"}, _prophecy_lines, _calamity_lines]}


static func _prophecy_lines() -> Array:
	var spoken: Array = Oracle.record + Oracle.prophecies
	spoken.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["declared"]) < int(b["declared"]) if int(a["declared"]) != int(b["declared"]) \
			else int(a.get("id", 0)) < int(b.get("id", 0)))
	if spoken.is_empty():
		return [{"head": "告げたこと"}, "この神は、未来について何ひとつ告げなかった。"]
	var kept := 0
	var broken := 0
	for p: Dictionary in spoken:
		kept += 1 if p["state"] == "fulfilled" else 0
		broken += 1 if p["state"] == "failed" else 0
	var lines: Array[String] = []
	for p: Dictionary in spoken.slice(-LEDGER_LINES):
		var said := "%s　「%s」と%s。" % [ChronicleText.year(int(p["declared"])), p["text"],
			"誓った" if bool(p.get("sworn", false)) else "告げた"]
		match String(p["state"]):
			"fulfilled":
				said += "%s、そのとおりになった。" % ChronicleText.year(int(p["resolved"]))
			"failed":
				said += "%s、果たされぬまま終わった。" % ChronicleText.year(int(p["resolved"]))
			_:
				said += "まだ決していない。"
		lines.append(said)
	var words := "記録に残る神託は%d。%dが成り、%dが外れた。" % [spoken.size(), kept, broken]
	if spoken.size() > LEDGER_LINES:
		words += "新しいものから%dを記す。" % LEDGER_LINES
	return [{"head": "告げたこと"}, words, "\n".join(lines)]


static func _calamity_lines() -> Array:
	var sent: Array = Timeline.facts()["calamities"]
	if sent.is_empty():
		return [{"head": "下したもの"}, "災いも恵みも、ただの一度も下さなかった。この神はただ見ていた。"]
	var lines: Array[String] = []
	var by_kind := {}
	for fell: Array in sent:
		var def := ContentRegistry.get_disaster(fell[2])
		var e := HistoryLog.find_event(fell[3])
		if def == null or e == null:
			continue
		var place: SettlementState = GameState.world.settlements.get(StringName(e.payload.get("target_settlement_id", "")))
		var where := place.display_name if place != null else "世のすべて"
		lines.append("%s　%sに%s" % [ChronicleText.year(e.tick), where, def.display_name])
		var kind := "%s　%s" % [def.display_name, "一地" if place != null else "世のすべて"]
		by_kind[kind] = int(by_kind.get(kind, 0)) + 1
	var out: Array = [{"head": "下したもの"}]
	if lines.size() > LEDGER_LINES:
		var counts: Array[String] = []
		for kind: String in by_kind:
			counts.append("%s　%d度" % [kind, by_kind[kind]])
		out.append("これまでに%d度、世に手を下した。" % lines.size())
		out.append("\n".join(counts))
		out.append("終わりの%d度を記す。" % LEDGER_LINES)
	out.append("\n".join(lines.slice(-LEDGER_LINES)))
	return out
