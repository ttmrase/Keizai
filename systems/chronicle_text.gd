class_name ChronicleText
extends RefCounted

## The sentences the chronicle is written in.
##
## The systems decide what happens; this decides how it is told. Nothing here
## changes the world or draws from a random stream: every function reads what is
## there and returns words, so a sentence can be reworded without a single later
## event moving.
##
## Three rules hold for everything written here.
##
## *Variants.* The same kind of thing happens hundreds of times in six
## centuries, so it is told in several shapes, each carrying something that was
## true of this one: whose child, how many years, which land. Which shape is a
## hash of the world's seed, the tick and whom it is about — the same world is
## always told in the same words.
##
## *Names.* A surname is the house's, so somebody who marries or is taken into
## another house changes theirs in the middle of their own story. Where a line is
## about a person as a public figure — a head of a state, a guild or a faith, a
## great officer, somebody moving at court, a commander, an author — it goes
## through named(): if they no longer belong to the house they were born to, the
## line says once where they came from (「（ナニ家の出）」), and if they took the
## seat in question under yet another house, that one instead (「（もとナニ家）」).
## A head of state goes through ruler(), which is named() with their title and the
## house they took the crown under.
## A line that already says whose family it is about uses given(): the given name
## alone, unless somebody else alive bears it too.
##
## *Years.* year() is the one way a year is written, on every screen: the years
## before the founding are 開闢前, never negative.


# ===================================================================== years

## "612年", or "開闢前33年" for a tick before the founding.
static func year(tick: int) -> String:
	return year_label(year_of(tick))


static func year_label(y: int) -> String:
	return "%d年" % y if y >= 0 else "開闢前%d年" % -y


## The same year where there is no room to spell it out (a card, a table):
## "前33年".
static func year_short(tick: int) -> String:
	var y := year_of(tick)
	return "%d年" % y if y >= 0 else "前%d年" % -y


## The year a tick falls in. The last season before the founding is in the year
## before it, not in year 0.
static func year_of(tick: int) -> int:
	return floori(float(tick) / SimConfig.TICKS_PER_YEAR)


static func _years_between(from: int, to: int) -> int:
	return maxi(0, int((to - from) / SimConfig.TICKS_PER_YEAR))


# ================================================================== variants

## Which of `count` shapes to tell this one in. Never a random stream: a draw
## here would shift every later one and change the history being told.
static func variant(count: int, tick: int, subject: StringName, salt := "") -> int:
	if count <= 1:
		return 0
	return absi(hash("%d:%d:%s:%s" % [GameState.world.seed, tick, subject, salt])) % count


## The same for a second pick in one sentence. Two calls of variant() that differ only
## in their salt differ by a constant in their low bits, so with counts of two, four
## or eight the one settles the other; this one is stirred once more.
static func variant_apart(count: int, tick: int, subject: StringName, salt: String) -> int:
	if count <= 1:
		return 0
	return absi(hash(hash("%d:%d:%s:%s" % [GameState.world.seed, tick, subject, salt]))) % count


static func _tell(shapes: Array[String], words: Dictionary, tick: int, subject: StringName,
		salt := "") -> String:
	return shapes[variant(shapes.size(), tick, subject, salt)].format(words)


# ===================================================================== names

## Somebody in full, with where they came from if their surname no longer says
## it. `known_as` is the house they held the seat in question under.
static func named(person: NotableIndividual, known_as: StringName = &"") -> String:
	if person == null:
		return ""
	var note := origin_note(person, known_as)
	return person.full_name + ("（%s）" % note if note != "" else "")


## "ナニ家の出", or empty when the name itself says it already.
static func origin_note(person: NotableIndividual, known_as: StringName = &"") -> String:
	if known_as != &"" and known_as != person.house_org_id \
			and known_as != person.birth_house_org_id:
		var then := GameState.get_organization(known_as)
		if then != null:
			return "もと%s" % then.formal_name()
	if person.birth_house_org_id == &"" or person.birth_house_org_id == person.house_org_id:
		return ""
	var born := GameState.get_organization(person.birth_house_org_id)
	if born == null or HouseNaming.surname_of_name(born.display_name) == person.family_name:
		return ""
	return "%sの出" % born.formal_name()


## The given name alone, for a line that has already said whose family it is —
## or the name in full while somebody else alive bears the same one.
static func given(person: NotableIndividual) -> String:
	if person == null:
		return ""
	if _names_world != GameState.world or _names_people != GameState.people.size():
		_index_names()
	for other: NotableIndividual in _bearers.get(person.given_name, []):
		if other.person_id != person.person_id and other.is_alive():
			return person.full_name
	return person.given_name


## given name -> everybody who was alive under it when they were written down.
## Asked for every head of every house, so it is kept up by births rather than
## remade; the dead are passed over on reading. Made afresh for another world,
## or whenever somebody was born without note_birth() being told.
static func _index_names() -> void:
	_names_world = GameState.world
	_names_people = GameState.people.size()
	_bearers = {}
	for p in GameState.living_people():
		_write_down(p)


## Called by Demography once a birth is on the record.
static func note_birth(person_id: StringName) -> void:
	if _names_world == GameState.world and _names_people == GameState.people.size() - 1:
		_names_people += 1
		_write_down(GameState.people[person_id])


## For code that changes a given name behind the record's back (only tests do).
static func forget_names() -> void:
	_names_world = null


static func _write_down(p: NotableIndividual) -> void:
	if not _bearers.has(p.given_name):
		_bearers[p.given_name] = [] as Array[NotableIndividual]
	(_bearers[p.given_name] as Array[NotableIndividual]).append(p)


static var _names_world: WorldState = null
static var _names_people := -1
static var _bearers: Dictionary = {}


## What `a` is to `b`, in a word, as far as cousins. Empty beyond that.
static func kin(a: NotableIndividual, b: NotableIndividual) -> String:
	if a == null or b == null or a.person_id == b.person_id:
		return ""
	var man := a.sex == "m"
	if b.children_ids.has(a.person_id):
		return "息子" if man else "娘"
	if a.children_ids.has(b.person_id):
		return "父" if man else "母"
	if b.spouse_ids.has(a.person_id):
		return "夫" if man else "妻"
	if _siblings(a, b):
		if a.birth_tick <= b.birth_tick:
			return "兄" if man else "姉"
		return "弟" if man else "妹"
	for parent in _parents(a):
		if b.children_ids.has(parent.person_id):
			return "孫"
		if _siblings(parent, b):
			return "甥" if man else "姪"
	for parent in _parents(b):
		if a.children_ids.has(parent.person_id):
			return "祖父" if man else "祖母"
		if _siblings(a, parent):
			if a.birth_tick <= parent.birth_tick:
				return "伯父" if man else "伯母"
			return "叔父" if man else "叔母"
	for one in _parents(a):
		for other in _parents(b):
			if _siblings(one, other):
				return "いとこ"
	return ""


static func _parents(person: NotableIndividual) -> Array[NotableIndividual]:
	var out: Array[NotableIndividual] = []
	for id: StringName in [person.father_id, person.mother_id]:
		var parent := GameState.get_person(id)
		if parent != null:
			out.append(parent)
	return out


static func _siblings(a: NotableIndividual, b: NotableIndividual) -> bool:
	if a.person_id == b.person_id:
		return false
	return (a.father_id != &"" and a.father_id == b.father_id) \
		or (a.mother_id != &"" and a.mother_id == b.mother_id)


## "弟のロラム", or just the name.
static func _kin_and_name(person: NotableIndividual, to: NotableIndividual, name: String) -> String:
	var tie := kin(person, to)
	return "%sの%s" % [tie, name] if tie != "" else name


## The head of a body with their title in front: "会頭ホムガ氏ノヴィ・ジレイン".
static func _head_of(org: Organization) -> String:
	var head := GameState.get_current_leader(org.org_id)
	return "" if head == null else org.leadership_title + named(head)


static func _places(ids: Array[StringName]) -> String:
	var names: Array[String] = []
	for id in ids:
		var s: SettlementState = GameState.world.settlements.get(id)
		if s != null:
			names.append(s.display_name)
	return "・".join(names)


## A great house of the first day is called one where it matters that it falls.
static func _with_age(house: Organization) -> String:
	return ("建国以来の" if HouseNaming.founded_uji(house) else "") + house.formal_name()


# ================================================================ successions

## The last time somebody held this seat, or null.
static func _last_tenure(person: NotableIndividual, org: Organization) -> RoleTenure:
	var last: RoleTenure = null
	if person != null:
		for t in person.role_history:
			if t.org_id == org.org_id and (last == null or t.start_tick >= last.start_tick):
				last = t
	return last


## A seat filled without a quarrel: by blood, by a vote, or by the only one there.
static func succession(org: Organization, winner: NotableIndividual, previous: NotableIndividual,
		inherited: bool, candidates: int, tick: int) -> String:
	var is_house := org.kind == Organization.OrgKind.HOUSE
	var tenure := _last_tenure(previous, org)
	var words := {
		"org": org.formal_name(), "title": org.leadership_title, "n": candidates,
		"heir": given(winner) if is_house else named(winner), "age": winner.age_years(tick),
	}
	var shapes: Array[String] = []
	if previous == null or previous.person_id == winner.person_id \
			or previous.given_name == winner.given_name:
		if previous == null and not is_house:
			shapes = ["{org}は初めての{title}に{heir}を戴いた。", "{org}の初代の{title}には{heir}が就いた。"]
		else:
			shapes = ["{org}の{title}を{heir}が継いだ。"]
			if not inherited:
				shapes = ["{org}の{title}に{heir}が就いた。"]
		return _tell(shapes, words, tick, org.org_id) + _ruling_house_text(org, winner, previous)

	var empty := _years_between(tenure.end_tick, tick) if tenure != null and tenure.end_tick >= 0 else 0
	var served := _years_between(tenure.start_tick, tenure.end_tick if tenure.end_tick >= 0 else tick) \
		if tenure != null else 0
	var died := not previous.is_alive() and empty < 1
	var tie := kin(winner, previous)
	# Nobody knows whose child a guild's last head was: only a line that says
	# whose family it is about, or what the two were to each other, can be short.
	words["prev"] = given(previous) if is_house or (inherited and tie != "") \
		else named(previous, _house_at_accession(previous, org))
	words["years"] = served
	words["empty"] = empty
	words["tie"] = tie
	if empty >= 2:
		shapes = ["{empty}年のあいだ空いていた{org}の{title}に、{heir}が就いた。",
			"{prev}のあと{empty}年を経て、{heir}が{org}の{title}に就いた。"]
	elif inherited and tie != "":
		shapes = ["{org}の{title}を、先代{prev}の{tie}{heir}が継いだ。",
			"{prev}の跡は{tie}の{heir}が継ぎ、{org}の{title}となった。",
			"{org}の{title}は{prev}から{tie}の{heir}へと受け継がれた。",
			"{heir}が{age}歳で{org}の{title}となった。先代{prev}の{tie}である。"]
		if served >= 5:
			shapes.append("{org}では、{years}年{title}を務めた{prev}の跡に{tie}の{heir}が立った。")
	elif inherited:
		shapes = ["{org}の{title}は{prev}から{heir}に移った。",
			"{prev}の跡を{heir}が継ぎ、{org}の{title}となった。",
			"{heir}が{age}歳で{org}の{title}を継いだ。"]
	elif candidates > 1:
		shapes = ["{org}は{n}人のなかから{heir}を{title}に選んだ。",
			"{org}は{prev}の後の{title}に{heir}を選んだ。",
			"{org}の{title}に{heir}が選ばれた。{age}歳であった。"]
		if served >= 5:
			shapes.append("{years}年{title}を務めた{prev}に代わり、{org}は{heir}を選んだ。")
		if died:
			shapes.append("{title}の{prev}を亡くした{org}は、{heir}を後に立てた。")
	else:
		shapes = ["{org}の{title}に{heir}が就いた。{prev}の後を受けてのことである。",
			"{prev}に代わって{heir}が{org}の{title}に就いた。"]
	var kinship := "先代の%sに当たる。" % tie if tie != "" and (empty >= 2 or not inherited) else ""
	return _tell(shapes, words, tick, org.org_id) + kinship \
		+ _ruling_house_text(org, winner, previous, kinship != "")


## For a state, whether its head comes out of the same family again: the one
## thing about a change of ruler that outlasts the ruler. The late ruler counts
## as of the house they ended in: one who married during the reign took the
## crown into another family then, not now.
static func _ruling_house_text(org: Organization, winner: NotableIndividual,
		previous: NotableIndividual, kin_said := false) -> String:
	if org.kind != Organization.OrgKind.POLITICAL_SYSTEM or previous == null \
			or previous.person_id == winner.person_id:
		return ""
	var before := GameState.get_organization(previous.house_org_id)
	var now := GameState.get_organization(winner.house_org_id)
	if before == null or now == null:
		return ""
	if before == now:
		# Whose child it is says whose family, too.
		return "" if kin_said or (org.ideology != null and org.ideology.legitimacy_basis \
			== PoliticalSystemAxes.LegitimacyBasis.HEREDITARY) \
			else "先代に続いて%sの者である。" % now.formal_name()
	return "国の長は%sから%sに移った。" % [before.formal_name(), now.formal_name()]


## The house somebody belonged to when they took a seat. The succession says so;
## one written before it did is read as the house they are of now.
static func _house_at_accession(person: NotableIndividual, org: Organization) -> StringName:
	var tenure := _last_tenure(person, org)
	if tenure != null and tenure.start_event_id != &"":
		var e := HistoryLog.find_event(tenure.start_event_id)
		if e != null and String(e.payload.get("house", "")) != "":
			return StringName(e.payload["house"])
	return person.house_org_id


## The head of a state, as the reader last met them: with their title, and the
## house they ruled under if they have married out of it since.
static func ruler(polity: Organization, person: NotableIndividual) -> String:
	return polity.leadership_title + named(person, _house_at_accession(person, polity))


## A seat more than one person wanted. Who stood aside, walked out or was cut
## off, and what they were to whoever won. `child` is a child of the late head
## too young to be asked, when there was one.
static func contest(org: Organization, winner: NotableIndividual, loser: NotableIndividual,
		severity: String, sides: String, child: NotableIndividual, tick: int) -> String:
	var is_house := org.kind == Organization.OrgKind.HOUSE
	var words := {
		"org": org.formal_name(), "title": org.leadership_title,
		"heir": given(winner) if is_house else named(winner), "sides": sides,
	}
	var lead := "先代の子%sはまだ幼かった。" % given(child) if child != null else ""
	if loser == null:
		return lead + "{org}の{title}には{heir}が就いた。".format(words)
	var name := given(loser) if is_house else named(loser)
	words["other"] = _kin_and_name(loser, winner, name)
	# Said a second time, a name needs no more than itself.
	words["again"] = given(winner)
	words["bare"] = given(loser)
	var shapes: Array[String] = []
	match severity:
		"retirement":
			shapes = ["{org}の{title}には{heir}と{other}の名が挙がり、{again}が選ばれた。{bare}は身を引いた。",
				"{org}の{title}は{heir}に決まった。{other}も名が挙がっていたが、譲って退いた。",
				"{org}の{title}は{heir}のものとなった。{other}が譲り、身を引いたためである。",
				"{heir}が{org}の{title}となった。候補であった{other}は、これを受け入れて退いた。"]
		"departure":
			shapes = ["{org}の{title}をめぐって{heir}と{other}が争い、{again}が座に就いた。{sides}{bare}は%s。",
				"{org}の{title}をめぐる争いは{heir}が制した。{sides}敗れた{other}は%s。",
				"{org}は{title}の座をめぐって割れた。{sides}{heir}が座に就き、{other}は%s。"]
			var left := "家を出た" if is_house else "袂を分かった"
			for i in shapes.size():
				shapes[i] = shapes[i] % left
		_:
			shapes = ["{org}の{title}をめぐる争いの末、{heir}が座に就いた。{sides}{other}は廃嫡され、家を追われた。",
				"{org}の{title}を争った{heir}と{other}は、ついに折り合わなかった。{sides}{again}が座に就き、{bare}は廃嫡された。",
				"{heir}は{other}を廃嫡し、{org}の{title}に就いた。{sides}"]
			if not is_house:
				shapes = ["{org}の{title}をめぐる争いの末、{heir}が座に就いた。{sides}{other}は追放された。"]
	return lead + _tell(shapes, words, tick, org.org_id)


# ==================================================================== houses

## A cadet line leaving over a succession it lost, told as what followed from it.
static func breakaway_template(org: Organization, tick: int) -> String:
	var head := GameState.get_current_leader(org.org_id)
	return _tell(["争いに敗れた{leader}は{parent}を去り、{branch}を立てた。",
		"{leader}は%sを{title}と認めず、{parent}を割って{branch}を立てた。" % given(head)
			if head != null else "{leader}は裁定を認めず、{parent}を割って{branch}を立てた。",
		"{leader}は従う者を連れて{parent}を離れ、{branch}を興した。"],
		_keep_slots({"title": org.leadership_title}), tick, org.org_id, "breakaway")


## The slots SchismResolver fills in itself, left as they are.
static func _keep_slots(words: Dictionary) -> Dictionary:
	for slot: String in ["leader", "parent", "branch", "reason"]:
		words[slot] = "{%s}" % slot
	return words


## A passed-over sibling who will not serve the head there is.
static func unfit_heir_template(house: Organization, challenger: NotableIndividual,
		head: NotableIndividual, tick: int) -> String:
	return _tell(["{leader}は{head}を{title}の器でないと見て、{parent}を割って{branch}を立てた。",
		"{head}の下には立てぬと、{leader}は{parent}を出て{branch}を興した。",
		"{leader}は{title}である{head}に従うことを拒み、{parent}から分かれて{branch}を立てた。",
		"{head}が率いる{parent}に見切りをつけ、{leader}は{branch}を立てた。"],
		_keep_slots({"head": _kin_and_name(head, challenger, given(head)),
			"title": house.leadership_title}), tick, house.org_id, "unfit")


## A match the family would not have: who with, and from what sort of house.
## Asked before anybody is moved, while both still have the names they had.
static func elopement_template(house: Organization, partner: NotableIndividual, tick: int) -> String:
	var theirs := GameState.get_organization(partner.house_org_id)
	var rank := HouseRank.title_of_house(theirs)
	return _tell(["{leader}は{rank}{partner}と添うことを選び、これを許さぬ{parent}を出て{branch}を立てた。",
		"{parent}は{leader}と{rank}{partner}の縁組を認めなかった。二人は家を離れ、{branch}を名乗った。",
		"{leader}と{rank}{partner}が身分を越えて結ばれた。二人は{parent}から除かれ、{branch}となった。",
		"{rank}{partner}を伴侶に選んだ{leader}は、{parent}の籍を外されて{branch}を立てた。",
		"身分違いの縁組を咎められ、{leader}は{partner}とともに{parent}を追われた。二人の家は{branch}と呼ばれる。"],
		_keep_slots({"partner": partner.full_name, "rank": "%sの家の" % rank if rank != "" else ""}),
		tick, house.org_id, "elopement")


## Somebody of note changing their surname is the one marriage a reader has to
## be told the consequence of. Mirrors GameState._apply_marriage, which decides it.
static func marriage_move(a: NotableIndividual, b: NotableIndividual) -> String:
	var husband := a if a.sex == "m" else b
	var wife := b if a.sex == "m" else a
	if husband.sex != "m" or wife.sex != "f" or husband.house_org_id == wife.house_org_id:
		return ""
	var mover: NotableIndividual = null
	var into: StringName = &""
	if GameState._heads_house(wife):
		if not GameState._heads_house(husband):
			mover = husband
			into = wife.house_org_id
	elif husband.house_org_id != &"":
		mover = wife
		into = husband.house_org_id
	var house := GameState.get_organization(into)
	if mover == null or house == null \
			or not (mover.ever_held_office() or not mover.office_history.is_empty()):
		return ""
	return "%sは%sに入り、その名を名乗ることになった。" % [given(mover), house.formal_name()]


## A family with nobody left in it, or any other body with nobody left to it.
## `house_end` is what house_end_facts() found.
static func dissolution(org: Organization, facts: Dictionary, tick: int) -> String:
	var years := _years_between(org.founding_tick, tick)
	var words := {"org": org.formal_name(), "years": years}
	if years == 0:
		return "{org}は、興って一年に満たずに絶えた。".format(words)
	if org.kind == Organization.OrgKind.RELIGION:
		return _tell(["{org}に祈る者は絶え、{years}年続いた教えは途絶えた。",
			"{years}年のあいだ語り継がれた{org}を、伝える者はもういない。"], words, tick, org.org_id)
	if org.kind != Organization.OrgKind.HOUSE:
		return _tell(["{org}は人を失い、{years}年で姿を消した。",
			"加わる者のなくなった{org}は、{years}年の歩みを終えた。"], words, tick, org.org_id)

	var last := GameState.get_person(StringName(facts.get("last_person", "")))
	# Whoever closed the door behind them, when the house did not end by a death.
	var left := GameState.get_person(StringName(facts.get("left_person", "")))
	words["left"] = given(left) if left != null else ""
	var tail := ""
	if bool(facts.get("once_ruled", false)):
		tail = "かつて国の長を出した家であった。"
	if bool(facts.get("founding_house", false)):
		words["last"] = last.full_name if last != null else ""
		if last == null:
			return "建国以来の{org}が、{years}年の歴史を閉じた。残った者はみな他家に移っていた。".format(words) + tail
		if left != null:
			return _tell(["建国以来の{org}が絶えた。{last}を見送ったのち、残された{left}も家を離れ、{years}年の歴史を閉じた。",
				"{last}が没したのち{left}も去り、建国の日から続いた{org}はここに絶えた。{years}年の家であった。"],
				words, tick, org.org_id) + tail
		return _tell(["建国以来の{org}が絶えた。{last}の死で最後の一人を失い、{years}年の歴史を閉じた。",
			"{last}が没し、建国の日から続いた{org}はここに絶えた。{years}年の家であった。"],
			words, tick, org.org_id) + tail
	if last == null and left != null:
		return _tell(["{left}を最後に{org}の者は家を離れ、{years}年続いた家は絶えた。",
			"{left}が去って{org}には誰もいなくなり、{years}年続いた家は絶えた。",
			"{org}は{left}を他家に送り出し、{years}年でその名を失った。"],
			words, tick, org.org_id) + tail
	if last == null:
		return _tell(["{org}の者はみな他家に移り、{years}年続いた家は絶えた。",
			"継ぐ者を他家に送り出した{org}は、{years}年でその名を失った。"],
			words, tick, org.org_id) + tail
	var parent := GameState.get_organization(org.parent_org_id)
	words["last"] = given(last)
	if left != null:
		return _tell(["{last}を見送ったのち、残された{left}も家を離れ、{years}年続いた{org}は絶えた。",
			"{last}が没したのち{left}も{org}を去り、{years}年続いた家は絶えた。",
			"{last}亡きあとの{org}からは{left}も去り、{years}年の歴史が閉じた。"],
			words, tick, org.org_id) + tail
	words["age"] = last.age_years(tick)
	var shapes: Array[String] = ["{org}は{last}の死で人が絶え、{years}年の歴史を閉じた。",
		"{last}が{age}歳で世を去り、跡を継ぐ者のない{org}は{years}年で絶えた。",
		"{years}年続いた{org}は、{last}を最後に絶えた。",
		"{org}の名を継ぐ者はもういない。最後の一人は{last}、{years}年の家であった。"]
	if parent != null and org.uji_id != &"" and org.founding_tick > 0:
		words["parent"] = parent.formal_name()
		shapes.append("{parent}から分かれて{years}年、{org}は{last}の死とともに絶えた。")
	return _tell(shapes, words, tick, org.org_id) + tail


## What is worth knowing about a family at its end, worked out once as it ends
## and kept on the event: the last of it, whether it was there at the founding,
## and whether it ever gave a state its head.
##
## `last_person` is whoever's death left the house without its own; `left_person`
## is whoever then went out of it alive, a widow marrying again more often than
## not. Where one of the blood went out alive, no death ended the house and only
## they are named.
static func house_end_facts(org: Organization, tick: int) -> Dictionary:
	if org.kind != Organization.OrgKind.HOUSE:
		return {}
	var last := GameState.last_dead_of(org.org_id)
	var out := {"founding_house": HouseNaming.founded_uji(org),
		"once_ruled": _ever_ruled(org.org_id)}
	var went: NotableIndividual = null
	var blood_went := false
	for id: StringName in GameState.left_house(org.org_id):
		var p := GameState.get_person(id)
		if p == null or not p.is_alive() or p.house_org_id == org.org_id:
			continue
		var of_the_blood := HouseNaming.is_of_the_blood(p, org)
		if of_the_blood or not blood_went:
			went = p
		blood_went = blood_went or of_the_blood
	if went != null:
		out["left_person"] = String(went.person_id)
	if blood_went:
		return out
	# A household can linger a year or two after the last of its own; one that has
	# lingered longer was not ended by that death.
	if last != null and tick - last.death_tick <= 3 * SimConfig.TICKS_PER_YEAR:
		out["last_person"] = String(last.person_id)
	return out


## Every record that put somebody at the head of a state, read on from where it
## was last read: a history is long and this is asked at every family's end.
static func _accessions() -> Array[HistoryEvent]:
	if _accessions_of != GameState.world or _accessions_read > HistoryLog.backbone.size():
		_accession_events = []
		_accessions_read = 0
		_accessions_of = GameState.world
	for i in range(_accessions_read, HistoryLog.backbone.size()):
		var e := HistoryLog.backbone[i]
		if e.event_type != HistoryEvent.EventType.SUCCESSION \
				and e.event_type != HistoryEvent.EventType.FOUNDING:
			continue
		var org := GameState.get_organization(e.subject_org_id)
		if org != null and org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
			_accession_events.append(e)
	_accessions_read = HistoryLog.backbone.size()
	return _accession_events


static var _accession_events: Array[HistoryEvent] = []
static var _accessions_read := 0
static var _accessions_of: WorldState = null


static func _ever_ruled(house_id: StringName) -> bool:
	for e in _accessions():
		var head := GameState.get_person(e.subject_person_id)
		if head == null:
			continue
		var house := StringName(e.payload.get("house", ""))
		if house == &"":
			house = head.birth_house_org_id if e.event_type == HistoryEvent.EventType.FOUNDING \
				else head.house_org_id
		if house == house_id:
			return true
	return false


# ==================================================================== deaths

## What a death is put down to when it is put down to the times (the `cause` of a
## DEATH event), as the start of a sentence.
const _DEATH_CAUSES := {
	"plague": ["疫病のさなか、", "疫病の広がるなか、"],
	"famine": ["不作のさなか、", "実りの細るなか、"],
	"monsters": ["魔物の災いが続くなか、", "魔物の脅威のさなか、"],
	"unrest": ["世の乱れのなか、", "世情の荒れるなか、"],
	# These two are somebody's own doing (see Deeds).
	"beast": ["魔物に挑み、", "魔物と戦った傷がもとで、"],
	"vigil": ["疫病の町を離れず、", "病む民のもとに留まり、"],
}


## A death: the seats that empty with it, and for the head of a state how long
## they had held it.
static func death(p: NotableIndividual, age: int, tick: int, cause := "") -> String:
	return death_times(cause, tick, p.person_id) + _death(p, age, tick)


## "疫病のさなか、", or nothing for a death the times had no part in.
static func death_times(cause: String, tick: int, person_id: StringName) -> String:
	var shapes: Array = _DEATH_CAUSES.get(cause, [""])
	return shapes[variant(shapes.size(), tick, person_id, "times")]


static func _death(p: NotableIndividual, age: int, tick: int) -> String:
	var seat: Organization = null
	var tenure: RoleTenure = null
	for t in p.open_tenures():
		var org := GameState.get_organization(t.org_id)
		if org == null:
			continue
		if seat == null or _seat_order(org) < _seat_order(seat):
			seat = org
			tenure = t
	var words := {"age": age}
	if seat != null and seat.kind == Organization.OrgKind.POLITICAL_SYSTEM:
		words["who"] = "%sの%s" % [seat.formal_name(), ruler(seat, p)]
		words["years"] = _years_between(tenure.start_tick, tick)
		if int(words["years"]) == 0:
			return "{who}が{age}歳で没した。在位は一年に満たなかった。".format(words)
		return _tell(["{who}が{age}歳で没した。在位{years}年であった。",
			"{who}が世を去った。{years}年の在位、{age}歳であった。",
			"{who}が没した。{age}歳。国の長となって{years}年であった。"], words, tick, p.person_id)
	for record: Dictionary in p.office_history:
		if int(record.get("end", -1)) >= 0:
			continue
		var polity := GameState.get_organization(StringName(record.get("polity", "")))
		if polity == null:
			continue
		words["who"] = "%sの%s%s" % [polity.formal_name(), office(String(record["office"]), polity),
			named(p, StringName(record.get("house", "")))]
		words["years"] = _years_between(int(record.get("start", tick)), tick)
		var shapes: Array[String] = ["{who}が{age}歳で没した。",
			"{who}が職にあるまま没した。{age}歳であった。"]
		if int(words["years"]) > 0:
			shapes.append("{who}が在職{years}年、{age}歳で世を去った。")
		return _tell(shapes, words, tick, p.person_id)
	# Somebody who ruled once and does not any more is still remembered for it.
	for t in p.role_history:
		var ruled := GameState.get_organization(t.org_id)
		if ruled != null and ruled.kind == Organization.OrgKind.POLITICAL_SYSTEM:
			return "かつて%sの%sであった%sが%d歳で没した。" % [ruled.formal_name(), t.title,
				named(p, _house_at_accession(p, ruled)), age]
	if seat == null:
		return "%sが%d歳で没した。" % [p.full_name, age]
	if seat.kind == Organization.OrgKind.HOUSE:
		words["who"] = "%sの%s%s" % [seat.formal_name(), tenure.title, given(p)]
	else:
		words["who"] = "%sの%s%s" % [seat.formal_name(), tenure.title, named(p)]
	return _tell(["{who}が{age}歳で没した。", "{who}が世を去った。{age}歳であった。",
		"{who}が没した。享年{age}。"], words, tick, p.person_id)


static func _seat_order(org: Organization) -> int:
	match org.kind:
		Organization.OrgKind.POLITICAL_SYSTEM:
			return 0
		Organization.OrgKind.HOUSE:
			return 2
	return 1


# ====================================================================== rank

## A family a step up or down, and what it stood on or lost its footing over.
static func rank_change(house: Organization, previous: int, tick: int) -> String:
	var words := {
		"house": house.formal_name(),
		"was": HouseRank.tier_name(previous, house.standing),
		"now": HouseRank.tier_name(house.rank_tier, house.standing),
	}
	var risen := house.rank_tier > previous
	if house.standing != Organization.Standing.NOBLE:
		var liege := GameState.get_organization(house.liege_house_id)
		if liege == null:
			return "{house}は{was}から{now}に%s。".format(words) % ("進んだ" if risen else "下がった")
		words["liege"] = liege.formal_name()
		if risen:
			return _tell(["{house}は主家{liege}での働きを認められ、{was}から{now}に取り立てられた。",
				"{liege}に仕える{house}が名を上げ、{now}となった。",
				"{house}は{was}の列を抜け、{liege}の{now}に数えられた。",
				"{liege}の家中で、{house}が{was}から{now}に進んだ。"], words, tick, house.org_id)
		return _tell(["功も遠くなり、{liege}に仕える{house}は{was}から{now}に下がった。",
			"新たな働きのないまま、{house}は{was}の位を保てず{now}に戻った。",
			"{liege}の家中で{house}の声望が薄れ、{was}から{now}に落ちた。"], words, tick, house.org_id)
	var grounds := HouseRank.grounds_of(house)
	if risen:
		words["by"] = _what_raised(house, grounds, tick)
		if house.rank_tier == HouseRank.TIER_NAMES.size() - 1:
			return _tell(["{by}、{house}がついに{now}に上った。国にただ一つの席である。",
				"{house}が{by}、諸家の筆頭たる{now}に列せられた。",
				"{now}の位が{house}のものとなった。{by}、{was}から上ったのである。"],
				words, tick, house.org_id)
		return _tell(["{by}、{house}は{was}から{now}へ進んだ。",
			"{house}は{by}、{now}に列せられた。",
			"{by}、{house}は{was}の列を抜けて{now}となった。",
			"{by}、{was}の{house}が{now}に上がった。"], words, tick, house.org_id)
	words["by"] = _what_lowered(house, grounds, previous)
	return _tell(["{by}、{house}は{was}から{now}へ下がった。",
		"{house}は{was}の位を保てなかった。{by}、{now}に下がったのである。",
		"{by}、{house}は{was}の列を外れて{now}となった。",
		"{was}であった{house}は、{by}、{now}に落ちた。"], words, tick, house.org_id)


## A family that has laid down a crown, taking its place among the titled again.
static func titled_after_the_crown(house: Organization, tick: int) -> String:
	return _tell(["王冠を離れた{house}は、諸家に戻って{now}に列せられた。",
		"もはや王家ではない{house}に、{now}の位が与えられた。"], {"house": house.formal_name(),
			"now": HouseRank.tier_name(house.rank_tier, house.standing)}, tick, house.org_id)


## One of the three weightiest grounds a family's rank rests on, as the start of
## a sentence. Size and age are said only when there is nothing better to say.
static func _what_raised(house: Organization, grounds: Array, tick: int) -> String:
	var told: Array[String] = []
	var plain := "家勢の伸びに支えられて"
	for g: Dictionary in grounds:
		if float(g["value"]) <= 0.0 or told.size() >= 3:
			continue
		var phrase := _ground_phrase(house, g)
		if phrase != "":
			told.append(phrase)
	if told.is_empty():
		return plain
	return told[variant(told.size(), tick, house.org_id, "ground")]


static func _ground_phrase(house: Organization, ground: Dictionary) -> String:
	var label := String(ground["label"])
	match String(ground["kind"]):
		"crown":
			return "国の長を出す家として"
		"office":
			return "%sの職を後ろ盾に" % label.trim_suffix("（現任）")
		"hereditary":
			return "%sを家職とする家として" % label.trim_prefix("家職：")
		"history":
			var parts := label.split(" ")
			return "%sを%s出した家として" % [parts[0], parts[1]] \
				if parts.size() == 2 and parts[1] != HouseRank.ROMAN_COUNT[1] else ""
		"heir":
			return "跡目家に数えられて"
		"in_law":
			return "国の長の外戚として"
		"organization":
			for held: Dictionary in GameState.offices_of_house(house.org_id):
				var org: Organization = held["org"]
				if org.kind == Organization.OrgKind.GUILD or org.kind == Organization.OrgKind.FACTION:
					return "%sの長を出す家として" % org.formal_name()
		"merit":
			return "戦の功によって"
		"deed":
			return {"slain": "魔物を討った名によって", "both": "魔物を討った名によって",
				"driven": "魔物を退けた名によって",
				"open": "倉を開いた徳によって", "stay": "疫病の町に留まった徳によって"}.get(ground["deed"], "")
		"honour":
			return "賜った栄誉を支えに"
		"uji":
			return "%sとして" % label
		"land":
			return "%sを領する家として" % _places(house.held_settlement_ids)
	return ""


static func _what_lowered(house: Organization, grounds: Array, previous: int) -> String:
	# Its own standing still earns the old rank: somebody else has gone past it.
	var standing := HouseRank.standing_from(grounds) \
		+ HouseRank.TITLE_WEIGHT * float(previous - house.rank_tier)
	if standing >= HouseRank._bar(previous) - HouseRank.FALL_MARGIN:
		return "他家の伸びに席を譲り"
	for g: Dictionary in grounds:
		if float(g["value"]) > -0.15:
			continue
		match String(g["kind"]):
			"blemish":
				return "家名についた傷が響き"
			"honour":
				return "受けた咎めが重く"
			"merit":
				return "敗戦の責を引きずり"
	if house.held_settlement_ids.is_empty():
		return "所領を持たぬまま力を失い"
	return "家勢の衰えとともに"


## The crown putting a house down, with the king who did it.
static func stripped(royal: Organization, house: Organization, tick: int) -> String:
	var words := {"crown": _crown_of(royal), "house": house.formal_name(),
		"rank": HouseRank.title_of_house(house), "head": _head_given(house)}
	return _tell(["{crown}は{rank}{house}の不遜を咎め、その家格を削った。",
		"{rank}{house}は{crown}の不興を買い、家格を削られた。",
		"{crown}は{house}の振る舞いを見過ごさず、{rank}の家の誉れを削いだ。"], words, tick, house.org_id)


static func raised(royal: Organization, house: Organization, tick: int) -> String:
	var words := {"crown": _crown_of(royal), "house": house.formal_name(),
		"rank": HouseRank.title_of_house(house)}
	return _tell(["{crown}は{house}の功を賞し、その家格を引き上げた。",
		"{rank}{house}は{crown}の信を得て、家格を引き上げられた。",
		"{crown}が{house}に栄誉を授けた。長く王家に親しんだ家である。"], words, tick, house.org_id)


static func knighted(liege: Organization, house: Organization, tick: int) -> String:
	return _tell(["{liege}は家中の{house}を取り立て、位を授けた。",
		"{house}の忠勤に、主家{liege}は位をもって報いた。",
		"{liege}が、とりわけ忠実な{house}を引き立てた。"],
		{"liege": liege.formal_name(), "house": house.formal_name()}, tick, house.org_id)


## The king of a royal house's realm, or the house itself.
static func _crown_of(royal: Organization) -> String:
	var realm := GameState.get_organization(StringName(
		HouseRank.royal_house_ids().get(royal.org_id, "")))
	var king := GameState.get_current_leader(realm.org_id) if realm != null else null
	return royal.formal_name() if king == null else ruler(realm, king)


static func _head_given(house: Organization) -> String:
	var head := GameState.get_current_leader(house.org_id)
	return given(head) if head != null else ""


# ====================================================== lords and their servants

## A family in service taking its lord's land by force: why it had come to that,
## whether the land had been its own before, and what became of the lord.
static func seizure(house: Organization, liege: Organization, seized: StringName, ruined: bool,
		tick: int) -> String:
	var s: SettlementState = GameState.world.settlements.get(seized)
	var head := _head_given(house)
	var words := {
		"why": _what_turned(house, liege, tick), "house": house.formal_name(),
		"liege": liege.formal_name(), "land": s.display_name if s != null else "その領",
		"led": "%sの代に" % head if head != "" else "",
		"old": _with_age(liege),
	}
	var text := _tell(["{why}{house}は{liege}への忠義を捨て、{land}を実力で奪った。",
		"{land}の主が替わった。{why}{house}が主家{liege}に背き、領を奪ったのである。",
		"{liege}は{land}を守れなかった。奪ったのは、{why}家中の{house}である。",
		"{why}{house}は、{led}主家{liege}を見限り、{land}を力で奪い取った。"], words, tick, house.org_id)
	var lost := _last_lost(house.org_id, seized)
	if lost >= 0:
		text += "%d年ぶりに取り戻した領である。" % maxi(1, _years_between(lost, tick))
	var backers := Retainers.backers_of(house, liege)
	if not backers.is_empty():
		var names := "と".join(backers.slice(0, 2).map(func(b: Organization) -> String: return b.formal_name()))
		text += _tell(["{who}がこれに力を貸した。", "後ろには{who}がいた。", "{who}もその側に立った。"],
			{"who": names + ("ら" if backers.size() > 2 else "")}, tick, house.org_id, "backers")
	if ruined:
		text += _tell(["領を失った{old}は、かえって{house}に仕える身となった。",
			"{old}は貴族の座を失い、{house}の家中に下った。",
			"主従は入れ替わり、{old}が{house}に仕えることになった。"], words, tick, house.org_id, "ruin")
	return text


## Why a house in service turned, as words to put in front of its name. The
## same things its loyalty is read off; empty when nothing stands out.
static func _what_turned(house: Organization, liege: Organization, tick: int) -> String:
	var grudge := Grudges.between(house.org_id, liege.org_id, tick)
	if not grudge.is_empty() and Grudges.strength_of(grudge, tick) >= 0.2:
		# A quarrel older than the house, or one somebody brought into it.
		var own := StringName(grudge.get("holder", "")) == house.org_id \
			and int(grudge.get("since", 0)) >= house.founding_tick
		return "%s恨みを%s" % [_dated_why(grudge), "抱く" if own else "継ぐ"]
	if house.parent_org_id == liege.org_id and house.founding_tick > 0:
		var origin := HistoryLog.find_event(house.origin_event_id)
		var left := year(house.founding_tick)
		if origin != null:
			match String(origin.payload.get("schism_kind", "")):
				"elopement":
					return "%sに縁組を咎められて主家を出た" % left
				"succession_dispute":
					return "%sに跡目を争って分かれた" % left
				"unfit_heir":
					return "%sに主家と袂を分かった" % left
				"recognition":
					return "%sに主家を廃嫡された者が立てた" % left
	if liege.rank_tier >= 3 and house.held_settlement_ids.is_empty():
		return "長く報われることのなかった"
	if house.ideology != null and liege.ideology != null \
			and house.ideology.ideological_distance(liege.ideology) > 0.25:
		return "主家と考えを異にする"
	return ""


## "22年にハロ家の当主をめぐる争いに敗れた", from a grudge or from the state
## of a quarrel that carries one.
static func _dated_why(grudge: Dictionary) -> String:
	var called := _named_why(grudge)
	if called != "":
		return called
	# Two causes are written to stand alone and do not read on from a date.
	var why := String(grudge.get("why", "")).replace("戦の後、所領を", "戦後の裁きで所領を") \
		.replace("と信じている", "という")
	return "%sに%s" % [year(int(grudge.get("since", 0))), why]


## The same where what was done to them has a name: 「22年のハロ家督争いで家長の座を
## 逃した」.
static func _named_why(grudge: Dictionary) -> String:
	var cause := StringName(grudge.get("cause", ""))
	var name := EventNames.of_id(cause)
	if name == "":
		return ""
	var when := "%sの%s" % [year(int(grudge.get("since", 0))), name]
	var why := String(grudge.get("why", ""))
	match String(grudge.get("kind", "")):
		"succession", "seat":
			var e := HistoryLog.find_event(cause)
			var org := GameState.get_organization(e.subject_org_id) if e != null else null
			return "%sで%sの座を逃した" % [when, org.leadership_title if org != null else "長"]
		"estate":
			return "%sの後、%s" % [when, why.trim_prefix("戦の後、")]
	return "%sで%s" % [when, why.trim_prefix("政争で").replace("と信じている", "という")]


## When a family last lost this county, or -1 if it never held it.
static func _last_lost(house_id: StringName, settlement_id: StringName) -> int:
	return int((_losses().get(house_id, {}) as Dictionary).get(settlement_id, -1))


## Every family's lost lands, house -> {county -> the season it last lost it},
## read on from where the record was last read: most families asked about never
## held the place, and to find that out the whole of it had to be gone through.
static func _losses() -> Dictionary:
	if _losses_of != GameState.world or _losses_read > HistoryLog.backbone.size():
		_lost_lands = {}
		_losses_read = 0
		_losses_of = GameState.world
	for i in range(_losses_read, HistoryLog.backbone.size()):
		var e: HistoryEvent = HistoryLog.backbone[i]
		if e.event_type != HistoryEvent.EventType.POWER_TRANSFER:
			continue
		var loser := StringName(e.payload.get("from_house_id", ""))
		if loser == &"":
			continue
		var lost: Dictionary = _lost_lands.get_or_add(loser, {})
		for land: Variant in e.payload.get("settlement_ids", e.payload.get("lost_settlements", [])):
			lost[StringName(land)] = e.tick
		var seized := StringName(e.payload.get("seized_settlement", ""))
		if seized != &"":
			lost[seized] = e.tick
	_losses_read = HistoryLog.backbone.size()
	return _lost_lands


static var _lost_lands: Dictionary = {}
static var _losses_read := 0
static var _losses_of: WorldState = null


## A lord's house that has become its servants' by marriage, generation upon
## generation, until the land follows the blood.
static func infiltration(house: Organization, liege: Organization, tick: int) -> String:
	var words := {"house": house.formal_name(), "liege": liege.formal_name(),
		"land": _places(liege.held_settlement_ids)}
	if not liege.is_noble():
		# Another of its servants came into the lordship first.
		return "主家{liege}はすでに貴族の座を失っていた。縁組を重ねてその血を分けた{house}は、独り立ちして貴族に列した。".format(words)
	if liege.held_settlement_ids.is_empty():
		return _tell(["代々の縁組で、{liege}の人々の多くは{house}の血を引いていた。貴族の座は争いなく{house}に移り、{liege}はその家中に入った。",
			"縁組を重ねた{house}は、主家{liege}を内から継いで貴族となった。{liege}はその臣下に回った。"],
			words, tick, house.org_id)
	return _tell(["代々の縁組で、{liege}の人々の多くは{house}の血を引いていた。{land}は争いなく{house}のものとなり、{liege}はその家中に入った。",
		"{land}の領主の座が、剣を抜くことなく{liege}から{house}に移った。縁組を重ねるうち、主家は臣下の血筋になっていたのである。",
		"主家{liege}に娘や息子を縁づけてきた{house}が、ついに{land}を継いだ。{liege}は、かつての臣下に仕えることになった。"],
		words, tick, house.org_id)


## Land whose lords have died out, going to a household that served them there.
static func land_inherited(house: Organization, fallen: Organization, settlement: SettlementState,
		tick: int) -> String:
	var words := {"house": house.formal_name(), "land": settlement.display_name,
		"fallen": fallen.formal_name() if fallen != null else ""}
	if fallen == null:
		return "{land}は治める家を失っていた。この地に根を張る{house}が領主となり、貴族の列に加わった。".format(words)
	if house.liege_house_id != fallen.org_id:
		return "{land}の領主{fallen}は絶えた。この地に根を張る{house}が跡を継ぎ、貴族の列に加わった。".format(words)
	return _tell(["{land}は、絶えた{fallen}に仕えていた{house}が継いだ。{house}は貴族の列に加わった。",
		"主を失った{land}を{house}が継いだ。{fallen}の家臣が領主となったのである。",
		"{fallen}亡きあと、{land}の領主には家中の{house}が立ち、貴族に列した。",
		"{house}は主家{fallen}の最後を見届け、{land}の新しい領主となった。"], words, tick, house.org_id)


## Land whose lords have died out, with no household there to rise in their place:
## it goes to a noble house of the realm, or to nobody where there is none.
static func escheat(house: Organization, fallen: Organization, settlement: SettlementState,
		tick: int) -> String:
	var words := {"house": house.formal_name() if house != null else "", "land": settlement.display_name,
		"fallen": fallen.formal_name() if fallen != null else ""}
	if house == null:
		if fallen == null:
			return "{land}を治める家は、もうどこにもなかった。".format(words)
		return _tell(["{fallen}が絶え、{land}を継ぐべき貴族は国のどこにも残っていなかった。{land}は領主を失った。",
			"{land}の領主{fallen}は絶えた。跡に立つ貴族の家は一つもなく、{land}は主のない地となった。"],
			words, tick, settlement.id)
	if fallen == null:
		return _tell(["治める家のなかった{land}は、{house}の領に加えられた。",
			"主のない地であった{land}を、{house}が治めることとなった。"], words, tick, settlement.id)
	# Its own land come back to it, lost by it long since.
	var lost := _last_lost(house.org_id, settlement.id)
	if lost >= 0 and _years_between(lost, tick) >= 1:
		words["years"] = _years_between(lost, tick)
		return _tell(["{fallen}が絶え、{land}は{years}年ぶりに{house}の手に戻った。",
			"{land}は、かつて治めた{house}に返された。{fallen}が絶え、{years}年ぶりのことである。"],
			words, tick, settlement.id)
	if house.parent_org_id == fallen.org_id and house.founding_tick > 0:
		return _tell(["本家{fallen}が絶え、{land}は分家の{house}が継いだ。",
			"{land}を治めた{fallen}は絶えた。領は、その血を分けた{house}に渡った。"], words, tick, settlement.id)
	if fallen.parent_org_id == house.org_id and fallen.founding_tick > 0:
		return _tell(["分家の{fallen}が絶え、{land}は本家の{house}に帰した。",
			"{land}を治めた{fallen}は絶えた。領は、本家にあたる{house}が引き取った。"], words, tick, settlement.id)
	return _tell(["{fallen}の絶えた{land}は、{house}の領に加えられた。",
		"主を失った{land}は、{house}に与えられた。{fallen}が治めてきた地である。",
		"{fallen}が絶え、{land}には継ぐ者がなかった。領は{house}に預けられた。",
		"{land}の新しい領主は{house}と定まった。先の領主{fallen}に、跡を継ぐ者は残っていなかった。"],
		words, tick, settlement.id)


## A household whose master is gone finding another.
static func new_master(house: Organization, fallen: Organization, master: Organization,
		tick: int) -> String:
	if fallen == null:
		return "主家を失った%sは、%sに仕えることとなった。" % [house.formal_name(), master.formal_name()]
	return _tell(["主家{fallen}を失った{house}は、{master}に仕えることとなった。",
		"{house}は絶えた{fallen}のもとを離れ、{master}の家中に入った。",
		"{fallen}亡きあと、{house}は{master}に迎えられた。",
		"残された{house}は、{master}を新たな主と仰いだ。"],
		{"house": house.formal_name(), "fallen": fallen.formal_name(),
			"master": master.formal_name()}, tick, house.org_id)


# =================================================================== offices

## A seat's name in a sentence. A council keeps two aides, and two families
## holding "the" aide's seat by right at once reads as a mistake.
static func office(key: String, polity: Organization) -> String:
	var label := Offices.label_of(key, polity)
	if label == Offices.AUTOCRATIC_AIDE:
		return label
	match key:
		"aide_1":
			return "筆頭" + label
		"aide_2":
			return "次席" + label
	return label


## Somebody given a seat: whose it was before, or why there had to be one.
static func appointment(polity: Organization, key: String, person: NotableIndividual,
		house: Organization, extra: Dictionary, tick: int) -> String:
	var line: Array = polity.office_lines.get(key, [])
	var before := GameState.get_organization(StringName(line.back())) if not line.is_empty() else null
	var words := {"polity": polity.formal_name(), "office": office(key, polity),
		"who": named(person), "house": house.formal_name(),
		"before": before.formal_name() if before != null else ""}
	if key == "regent":
		return _regency(polity, words, String(extra.get("why", "")), tick)
	if Offices.WAR_SEATS.has(key):
		return _tell(["{polity}は{who}を{office}に任じた。", "{polity}は{office}の任を{who}に託した。"],
			words, tick, person.person_id)
	if StringName(polity.hereditary_offices.get(key, "")) == house.org_id:
		return _tell(["{polity}の{office}は家職により{who}が継いだ。",
			"{house}の家職である{polity}の{office}に、{who}が就いた。",
			"{who}が、{house}に代々伝わる{office}の職を継いだ。"], words, tick, person.person_id)
	if extra.has("intrigue"):
		return "空いた{office}の座には{who}が就いた。".format(words)
	if before == null:
		return _tell(["{polity}は初めての{office}に{who}を任じた。",
			"{polity}に{office}の職が置かれ、{who}がこれに就いた。"], words, tick, person.person_id)
	if before == house:
		return _tell(["{polity}の{office}には、{house}から続いて{who}が就いた。",
			"{polity}はふたたび{house}から{office}を選び、{who}を任じた。",
			"{who}が{polity}の{office}に就いた。{house}が手放さぬ職である。"],
			words, tick, person.person_id)
	return _tell(["{polity}は{who}を{office}に任じた。{before}に代わってのことである。",
		"{polity}の{office}は{before}から{house}に移り、{who}が就いた。",
		"{who}が{polity}の{office}となった。それまでは{before}の職であった。",
		"{polity}は{office}に{who}を迎えた。"], words, tick, person.person_id)


## Why somebody else sits in a seat that is this family's by right.
static func sits_in_for(house: Organization) -> String:
	return "これを家職とする%sに、いま務めを継げる者がいないためである。" % house.formal_name()


static func _regency(polity: Organization, words: Dictionary, why: String, tick: int) -> String:
	var head := GameState.get_current_leader(polity.org_id)
	words["ruler"] = ruler(polity, head) if head != null else polity.leadership_title
	match why:
		"幼君":
			return "{ruler}はまだ幼く、{who}が{office}に立った。{polity}の政はこの人が執る。".format(words)
		"老君":
			return "老いた{ruler}に代わり、{who}が{office}に立った。{polity}の政はこの人が執る。".format(words)
		"外戚":
			return _tell(["{ruler}の外戚の力は抑えがたく、{who}が{polity}の{office}に立った。",
				"{who}が{polity}の{office}に立ち、国の政を執る。{ruler}の外戚の威勢ゆえである。"],
				words, tick, polity.org_id)
	return "{polity}に{office}が立った。{who}が国の政を執る。".format(words)


## Why somebody is out of a seat.
static func vacancy(polity: Organization, key: String, reason: String,
		holder: NotableIndividual, house: Organization, successor: Organization, tick: int) -> String:
	var words := {"polity": polity.formal_name(), "office": office(key, polity),
		"who": named(holder, house.org_id if house != null else &"") if holder != null else "前任の者",
		"house": house.formal_name() if house != null else "その家",
		"next": successor.formal_name() if successor != null else "他家"}
	var subject := holder.person_id if holder != null else polity.org_id
	match reason:
		"abolished":
			return "{polity}の{office}は廃され、{who}はその座を去った。".format(words)
		"ended":
			return _tell(["{who}は{office}を退き、国の長が自ら政を執ることとなった。",
				"{office}の要はなくなった。{who}は政を国の長に返した。"], words, tick, subject)
		"replaced":
			return _tell(["{who}は{office}を解かれ、{next}に座を譲った。",
				"{who}は{polity}の{office}を外された。代わりを出すのは{next}である。",
				"{polity}は{who}を{office}から退け、{next}の者を望んだ。"], words, tick, subject)
		"unfit":
			words["cause"] = _why_unfit(polity, house)
			return _tell(["{cause}、{who}は{office}の座も失った。",
				"{who}は{office}の座を追われた。{cause}のことである。",
				"{cause}、{who}は{polity}の{office}を退いた。"], words, tick, subject)
		"intrigue":
			return _tell(["{who}は{office}の席を明け渡した。", "これにより、{who}は{office}の職を去った。",
				"政争に敗れた{who}は、{office}の座を降りた。"], words, tick, subject)
		"other_side":
			return "敵方の国の長となった{who}は、{polity}の{office}を解かれた。".format(words)
		"war_end":
			# The line on what the commander won or lost has just said it.
			return ""
	return "{who}は{office}を去った。".format(words)


static func _why_unfit(polity: Organization, house: Organization) -> String:
	if house == null or not house.is_active():
		return "家が絶えて"
	if CivilWar.realm_of_house(house) != polity.org_id:
		return "%sが敵方に回って" % house.formal_name() if CivilWar.is_at_war(polity.org_id) \
			else "%sが他の国に属して" % house.formal_name()
	if house.held_settlement_ids.is_empty() and not house.is_noble():
		return "%sが貴族の座を失って" % house.formal_name()
	return "%sの家格が及ばなくなって" % house.formal_name()


## A seat no longer a family's by right.
static func hereditary_lost(polity: Organization, key: String, house: Organization,
		tick: int) -> String:
	return _tell(["{polity}の{office}は{house}の手を離れ、家職ではなくなった。",
		"{house}が代々務めた{office}の家職も、ここに途切れた。",
		"{office}を{house}の家職とする習いは終わった。"],
		{"polity": polity.formal_name(), "office": office(key, polity),
			"house": house.formal_name() if house != null else "旧家"},
		tick, house.org_id if house != null else polity.org_id)


## The headship of a 氏 passing on: from whom, and that they are gone.
static func uji_chief(uji_id: StringName, chief: Organization, before: Organization,
		tick: int) -> String:
	var founder := GameState.get_organization(uji_id)
	var words := {"uji": HouseNaming.uji_label(uji_id),
		"years": _years_between(founder.founding_tick, tick) if founder != null else 0,
		"before": before.formal_name() if before != null else "",
		"chief": chief.formal_name() if chief != null else ""}
	if chief == null:
		return _tell(["{uji}の家はこれですべて絶えた。建国の日から{years}年続いた氏であった。",
			"{uji}を名乗る家はもう一つもない。{years}年続いた名がここに尽きた。"], words, tick, uji_id)
	if before == null or before.is_active():
		return "{uji}の長者は{chief}に移った。".format(words)
	return _tell(["{before}が絶え、{uji}の長者は{chief}が継いだ。",
		"{uji}を束ねる長者の座は、絶えた{before}から{chief}に移った。",
		"{before}亡きあと、{chief}が{uji}の長者となった。"], words, tick, uji_id)


# =============================================================== court quarrels

## A family beginning to move against another: what it is after, and what for.
static func intrigue_begins(state: Dictionary, polity: Organization, target: Organization,
		actor: NotableIndividual, grudge: Dictionary, tick: int) -> String:
	var words := {"polity": polity.formal_name(), "who": named(actor),
		"aim": _aim(state, polity, target)}
	if String(state.get("motive_kind", "")) == "":
		words["cause"] = "出世を望んで"
		words["because"] = "出世を望んでのことである"
	else:
		var hurt := GameState.get_person(StringName(grudge.get("holder_person", "")))
		if hurt != null and hurt.person_id != actor.person_id:
			words["cause"] = "%sが%s恨みを継いで" % [named(hurt), _dated_why(grudge)]
			words["because"] = words["cause"] + "のことである"
		else:
			words["cause"] = "%s恨みから" % _dated_why(grudge)
			words["because"] = words["cause"] + "である"
	return _tell(["{polity}の宮廷で、{who}が{aim}動き出した。{because}。",
		"{cause}、{who}は{polity}の宮廷で{aim}動きはじめた。",
		"{who}が{aim}、ひそかに人を集めはじめた。{because}。",
		"{polity}の宮廷に、{aim}動く者がある。{who}である。{because}。"], words, tick, actor.person_id)


static func _aim(state: Dictionary, polity: Organization, target: Organization) -> String:
	var prize := String(state.get("prize", ""))
	var house := target.formal_name()
	if prize.begins_with("office:"):
		return "%sから%sの座を奪おうと" % [house, office(prize.substr(7), polity)]
	if prize == "heir":
		return "%sを跡目の列から外そうと" % house
	if prize.begins_with("hereditary:"):
		return "%sから%sの家職を奪おうと" % [house, office(prize.substr(11), polity)]
	return "%sを失脚させようと" % house


## Halfway: what the one side has going for it, or the other. `factors` is
## Intrigue.outlook(), and the largest line on the leading side is the one told.
static func intrigue_goes(actor: NotableIndividual, state: Dictionary, target: Organization,
		factors: Dictionary, polity: Organization, tick: int) -> String:
	var lead := 0.0
	var best := ""
	for key: String in factors:
		lead += float(factors[key])
	for key: String in factors:
		var value := float(factors[key]) * (1.0 if lead >= 0.0 else -1.0)
		if value > 0.0 and (best == "" or value > absf(float(factors[best]))):
			best = key
	var head := GameState.get_current_leader(polity.org_id)
	var crown := ruler(polity, head) if head != null else polity.leadership_title
	var words := {"who": named(actor, StringName(state.get("instigator", ""))),
		"target": target.formal_name()}
	if lead >= 0.0:
		words["with"] = {"rank": "家格の高さを頼みに", "office": "要職の力を使って",
			"favour": "%sの信を頼みに" % crown, "allies": "味方の家々を集めて",
			"seats": "議場の派閥を固めて", "faith": "同じ信仰の縁を頼って", "wealth": "富を惜しまず使って",
			"character": "持ち前の才覚で", "reputation": "政争に強いという評判を背に"}.get(best, "味方を集めて")
		return _tell(["{who}は{with}、{target}を追い落とす工作を進めている。",
			"{who}が{with}、{target}を追いつめつつある。",
			"{target}への風当たりが強まった。{who}が{with}、工作を進めている。"], words, tick, actor.person_id)
	# Whose character it is: the person moved against, or the head of the house.
	var guard := Intrigue._actor(state, "target")
	var whose := "" if guard == null else "%s%sの" % [
		target.leadership_title if target.leader_person_id == guard.person_id else "", given(guard)]
	words["with"] = {"rank": "家格の高さ", "office": "要職の力", "favour": "%sの信" % crown,
		"allies": "味方する家々", "seats": "議場の派閥", "faith": "信仰の縁", "wealth": "富",
		"character": whose + "隙のない人柄", "reputation": "政争に強いという評判"}.get(best, "受けて立つ側の強み")
	return _tell(["{who}は{target}を追い落とす工作を続けているが、{with}に阻まれている。",
		"{target}を崩そうとする{who}の前に、{with}が立ちはだかっている。",
		"{who}の工作ははかどらない。{target}は{with}に守られている。"], words, tick, actor.person_id)


## How it ended. `losses` is what the loser lost, as sentences of their own.
static func intrigue_ends(state: Dictionary, a: Organization, b: Organization,
		pa: NotableIndividual, pb: NotableIndividual, outcome: String, losses: String,
		tick: int) -> String:
	var words := {"who": named(pa, a.org_id) if pa != null else a.formal_name(),
		"other": named(pb, b.org_id) if pb != null else b.formal_name(),
		"a": a.formal_name(), "b": b.formal_name(), "losses": losses,
		"why": "（%s）" % Intrigue.motive_phrase(state)}
	var shapes: Array[String] = []
	match outcome:
		"won":
			shapes = ["{who}の工作が実り、{losses}{why}",
				"{who}は{b}を追い落とした。{losses}{why}",
				"{b}は{who}の工作の前に屈した。{losses}{why}"]
		"backfired":
			shapes = ["{who}は{other}を陥れようとしたが露見し、かえって{losses}{why}",
				"{who}の企ては{other}に見破られた。{losses}{why}",
				"{b}を狙った{who}の工作は明るみに出た。{losses}{why}"]
		_:
			shapes = ["{a}と{b}の政争は決着がつかず、両家は遺恨を深めた。{why}",
				"{who}は{b}を崩しきれなかった。政争は痛み分けに終わり、恨みだけが残った。{why}",
				"{a}と{b}は互いに譲らず、政争は勝ち負けのないまま終わった。{why}"]
	return _tell(shapes, words, tick, a.org_id)


## A plain loss of face, when there was nothing else to take.
static func lost_face(loser: Organization, tick: int) -> String:
	return _tell(["{house}は家格を落とされた。", "{house}は宮廷での面目を失った。",
		"{house}の名は大きく傷ついた。", "{house}は諸家の列で席を下げられた。"],
		{"house": loser.formal_name()}, tick, loser.org_id)


static func intrigue_fades(a: Organization, b: Organization, why: String, tick: int) -> String:
	return _tell(["{why}{a}と{b}の政争は立ち消えになった。",
		"{why}{a}が{b}に向けた企ては、それきりとなった。"],
		{"why": why, "a": a.formal_name() if a != null else "一方",
			"b": b.formal_name() if b != null else "他方"}, tick, a.org_id if a != null else &"")


## The mark a lost quarrel leaves, told as what followed from it.
static func disgraced(loser: Organization, winner: Organization, tick: int) -> String:
	return _tell(["{winner}に敗れたことは、{loser}の家名に長く残る傷となった。",
		"この敗北ののち、{loser}は宮廷で軽んじられるようになった。",
		"諸家は{loser}から距離を置きはじめた。",
		"{loser}が失った信用は、すぐには戻らない。"],
		{"loser": loser.formal_name(), "winner": winner.formal_name()}, tick, loser.org_id, "mark")


# =================================================================== regimes

const _GROUNDS := {
	"議会": "議場の多数を握った",
	"実力": "国の富と人を握った",
	"民衆": "怒れる民を背にした",
	"信仰": "民の信仰を集めた",
	"武力": "兵をもって都を押さえた",
}


## Who brought a regime down: on what ground, and under whom.
static func claimant(winner: Organization, ground: String) -> String:
	var side := led_by(winner)
	return "%s%s%s" % [_GROUNDS.get(ground, "力を得た"),
		"、" if side != winner.formal_name() else "", side]


## "会頭ホムガ氏ノヴィ・ジレインの率いる白交易組合".
static func led_by(org: Organization) -> String:
	var head := _head_of(org)
	return ("%sの率いる" % head if head != "" else "") + org.formal_name()


## An armed body walking into the capital. On what ground is what the sentence is.
## The gates do not decide it where the country will not follow (`divided`).
static func capital_taken(army: Organization, place: String, divided: bool) -> String:
	return "%sが%sを制圧した。%s" % [led_by(army), place, "門は内から開かれたが、国のすべてが従いはしなかった。"
		if divided else "門は内から開かれ、誰も血を流さずに国の主が替わった。"]


## The country on its feet: against a state that falls to it, one that still has
## somebody to stand by it, or with nobody (`voice`) to say what is to come after.
static func risen(realm: Organization, place: String, voice: bool, divided: bool) -> String:
	var words := "%sの威令はもはやどこにも届かない。"
	if not voice:
		words = "だが声を束ねる者はなく、%sはなお立っている。"
	elif divided:
		words = "それでも%sに従う地方は残り、国は二つに裂けた。"
	return "%sを筆頭に、国じゅうが立ち上がった。%s" % [place, words % realm.formal_name()]


## A state that ends and the one that takes its place.
static func refounding(polity: Organization, heir: Organization, winner: Organization,
		ground: String, head: NotableIndividual, tick: int) -> String:
	var words := {"old": polity.formal_name(), "new": heir.display_name,
		"by": claimant(winner, ground), "years": _years_between(polity.founding_tick, tick)}
	if head == null:
		return "{by}が、{years}年続いた{old}を倒した。長のいない国に代わり、{new}が興った。".format(words)
	words["ruler"] = ruler(polity, head)
	if winner.leader_person_id == head.person_id:
		return "{by}が、{years}年続いた{old}を終わらせた。{ruler}は自らその座を降り、{new}が興った。".format(words)
	return _tell(["{by}が、{years}年続いた{old}を倒した。{ruler}は座を追われ、{new}が興った。",
		"{old}は{years}年で倒れた。倒したのは、{by}である。{ruler}は座を追われ、{new}が国を継いだ。"],
		words, tick, polity.org_id)


## A state that keeps its name but not its shape.
static func overturn(polity: Organization, winner: Organization, ground: String,
		head: NotableIndividual, deposed: bool) -> String:
	var fate := ""
	if head != null:
		fate = "%sは座を追われた。" % ruler(polity, head) if deposed \
			else "%sの座はかろうじて残された。" % ruler(polity, head)
	return "%sで政変が起きた。%sが、国の形を書き換えた。%s" \
		% [polity.formal_name(), claimant(winner, ground), fate]


# ====================================================================== wars

## 「7年に及ぶレス岬の乱」, or 「7年の戦」 for one without a name.
static func war_span(years: int, name: String) -> String:
	if name == "":
		return "%d年の戦" % years
	return "%d年に及ぶ%s" % [years, name] if years > 0 else name


## How the line on a war's end opens; who won it follows.
static func war_over(years: int, name: String) -> String:
	return "%sが終わった。" % war_span(years, name)


## `others` is whether a third state stands beside the two.
static func war_in_peace(a: Organization, b: Organization, years: int, name: String,
		others := false) -> String:
	return ("%sと%sは%sの末に矛を収めた。勝者はなく、どちらの国も残った。" if others
		else "%sと%sは%sの末に矛を収めた。勝者はなく、国は二つのまま残った。") % [
		a.formal_name(), b.formal_name(), war_span(years, name)]


## What a commander did in it.
static func commanded(name: String, result: String) -> String:
	match result:
		"victory":
			return "%sを勝ちに導いた" % (name if name != "" else "戦")
		"defeat":
			return "%s敗軍の将となった" % in_event(name)
	return "引き分けに終わった%sを戦い抜いた" % (name if name != "" else "戦")


## What one of the great did, from the plain account kept of it, with the event it
## was done in — the first of its grounds — called by its name.
static func citation(field: String, text: String, basis: Array) -> String:
	var ground := HistoryLog.find_event(StringName(basis[0])) if not basis.is_empty() else null
	var name := EventNames.of_event(ground)
	if name == "":
		return text
	if ground.event_type == HistoryEvent.EventType.CONFLICT_RESOLVED:
		var years := int(ground.payload.get("years", 0))
		var plain := war_span(years, "")
		var called := war_span(years, name)
		return text.replace("を破る" + plain, "を破って" + called).replace(plain, called)
	return in_event(name) + text if field == "change" else text


## 「レス岬の政変で」, to go before what somebody did in it.
static func in_event(name: String) -> String:
	return "%sで" % name if name != "" else ""


# ================================================================= doctrines

const _AXIS_TURNS := {
	"centralization": ["地方の自治を重んじる", "中央の力を重んじる"],
	"tradition_reform": ["古きに学ぶ", "変革を急ぐ"],
	"militarism_pacifism": ["戦を退ける", "武備を説く"],
	"isolationism_commerce": ["自給を尊ぶ", "交易を尊ぶ"],
	"secular_theocratic": ["政と祈りを分ける", "信仰に重きを置く"],
}


## Somebody rewriting a doctrine, and which way they bent it.
static func revision(home: Organization, thinker: NotableIndividual, work: String, d: Doctrine,
		moved: Dictionary, tick: int) -> String:
	var turn := ""
	var most := 0.05
	for a: StringName in PoliticalSystemAxes.AXIS_NAMES:
		var by := float(moved.get(String(a), 0.0)) - float(d.claims.get(String(a), 0.0))
		if absf(by) > most and _AXIS_TURNS.has(String(a)):
			most = absf(by)
			turn = _AXIS_TURNS[String(a)][1 if by > 0.0 else 0]
	var words := {"home": home.formal_name(), "who": named(thinker), "work": work, "name": d.name,
		"turn": turn}
	if turn == "":
		return "{home}の{who}が{work}を著し、{name}を説き直した。".format(words)
	return _tell(["{home}の{who}が{work}を著し、{name}を{turn}教えへと改めた。",
		"{home}の{who}は{work}で{name}を説き直し、{turn}向きを加えた。",
		"{name}に新しい書が加わった。{home}の{who}の{work}で、{turn}教えである。"],
		words, tick, thinker.person_id)


## What a faith says of a doctrine — and who says it, if it has anybody to.
static func faith_stance(faith: Organization, d: Doctrine, blessed: bool) -> String:
	var head := GameState.get_current_leader(faith.org_id)
	if head == null:
		return "%sに祈る人々は、%sを%s。" % [faith.display_name, d.name,
			"良き教えと受け入れた" if blessed else "神々を軽んじる教えとして忌み嫌った"]
	return "%sの%s%sは、%sを%s。" % [faith.display_name, faith.leadership_title, named(head),
		d.name, "祝福した" if blessed else "異端と断じた"]


# ===================================================================== deeds

## What each trait looks like in a deed, before a name (「武勇で知られた」) and as
## the end of a sentence of its own (「武勇で知られた人」) alike. Said only where it
## has something to do with what was done.
const _DEED_TRAITS := {
	&"martial": ["武勇で知られた", "剣に優れた", "武を好む"],
	&"just": ["公正で知られた", "筋を曲げぬ"],
	&"pious": ["信心深い", "祈りを欠かさぬ"],
	&"greedy": ["欲の深い", "財に執着する"],
	&"cautious": ["用心深い", "危うきを避ける"],
	&"scholarly": ["学識で知られた", "書を好む"],
}
const _SHOWS_IN := {&"martial": ["hunt"], &"just": ["open", "stay"], &"pious": ["open", "stay"],
	&"greedy": ["hoard", "flee"], &"cautious": ["flee"], &"scholarly": ["build"]}


static func trait_shows(tag: StringName, kind: String) -> bool:
	return _SHOWS_IN.has(tag) and (_SHOWS_IN[tag] as Array).has(kind)


const _BEAST_LOOKS := ["赤", "黒", "白", "灰", "青", "錆", "霜", "夜"]
const _BEAST_PARTS := ["牙", "爪", "角", "鱗", "翼", "目", "尾", "鬣"]


## 「ウド森の赤牙」. The nth beast of a place: a walk through all sixty-four that
## comes to each once, begun at a different one in every place.
static func beast_name(s: SettlementState, nth: int) -> String:
	var at := (variant(64, 0, s.id, "beast") + nth * 27) % 64
	return "%sの%s%s" % [s.display_name, _BEAST_LOOKS[at % 8], _BEAST_PARTS[int(at / 8.0)]]


## The beast without its place, for a line that has said where.
static func beast_short(beast: String) -> String:
	return beast.substr(beast.rfind("の") + 1)


const _VILLAGES := ["川下の村", "峠の村", "北の外れの村", "沢沿いの村", "丘向こうの村", "古井戸の村", "街道端の村",
	"森際の村"]


## One of the nameless places round a town, of those still lived in; empty if none is.
static func village_near(s: SettlementState, tick: int) -> String:
	var left := _VILLAGES.filter(func(name: String) -> bool: return not s.villages_lost.has(name))
	return "" if left.is_empty() else left[variant_apart(left.size(), tick, s.id, "village")]


const THINGS := {"bridge": "橋", "levee": "堤", "tower": "塔"}


## 「カマズ橋」, by its builder; by its place where there is one of that name already.
static func landmark_name(s: SettlementState, builder: NotableIndividual, thing: String, tick: int) -> String:
	var taken := {}
	for id: StringName in GameState.world.settlements:
		for l: Dictionary in (GameState.world.settlements[id] as SettlementState).landmarks:
			taken[l["name"]] = true
	var by_name := "%s%s%s" % [builder.given_name, "の" if thing == "tower" else "", THINGS[thing]]
	var by_place := "%s%s%s" % [s.display_name, ["大", "新"][variant(2, tick, s.id, "landmark")], THINGS[thing]]
	for name: String in [by_name, by_place]:
		if not taken.has(name):
			return name
	return EventNames.again(by_place)


## Whoever did it, as the reader is to know them: by the state, the house or the
## guild they led then, or as one of their house. A trait goes next to the person:
## in front of it all it would be the state's or the family's.
static func _doer(p: NotableIndividual, nature := "") -> String:
	var seat: Organization = null
	for t in p.open_tenures():
		var org := GameState.get_organization(t.org_id)
		if org != null and (seat == null or _seat_order(org) < _seat_order(seat)):
			seat = org
	if seat == null:
		var house := GameState.get_organization(p.house_org_id)
		# Somebody who has to be told from a namesake has the house in their name.
		return nature + ("%sの%s" % [house.formal_name(), p.given_name]
			if house != null and given(p) == p.given_name else p.full_name)
	if seat.kind == Organization.OrgKind.POLITICAL_SYSTEM:
		return "%sの%s%s" % [seat.formal_name(), nature, ruler(seat, p)]
	if seat.kind == Organization.OrgKind.HOUSE:
		return "%sの%s%s%s" % [seat.formal_name(), nature, seat.leadership_title, given(p)]
	return "%sの%s%s%s" % [seat.formal_name(), nature, seat.leadership_title, named(p)]


## What somebody did when the times came to them, or what came of nobody doing
## anything. `facts` is the payload the event is to carry (see Deeds).
static func deed(facts: Dictionary, s: SettlementState, p: NotableIndividual, tick: int) -> String:
	var kind := String(facts["kind"])
	var house := GameState.get_organization(s.ruling_house_id)
	var words := {"place": s.display_name, "beast": String(facts.get("beast", "")),
		"house": house.formal_name() if house != null else "領主のない地"}
	words["short"] = beast_short(words["beast"])
	var years := _years_between(int(facts.get("beast_since", tick)), tick)
	words["years"] = years
	var lead := _landmark_near(facts, s, tick) if facts.has("beast") else ""
	if lead != "":
		words["beast"] = words["short"]      # said in full a moment ago
	if p == null:
		return lead + _harm_told(facts, words, years, house, tick, s.id)
	words["who"] = _doer(p)
	words["age"] = int(facts["age"])
	var ways: Array = _DEED_TRAITS.get(StringName(facts.get("trait", "")), [""])
	var nature: String = ways[variant(ways.size(), tick, p.person_id, "trait")]
	words["lord"] = _doer(p, nature)
	# Or as a sentence of its own; somebody whose nature has no part in it leaves
	# it out.
	words["nature"] = "%s人であった。" % nature if nature != "" else ""
	var shapes: Array[String] = []
	match kind:
		"hunt":
			return lead + _hunt_told(facts, words, years, p, tick)
		"open":
			words["trouble"] = "飢饉" if facts.get("trouble") == "famine" else "干魃"
			shapes = ["{place}が{trouble}に苦しむなか、{lord}が自らの倉を開いた。",
				"{who}は{place}の民に倉の穀を分け与えた。{nature}{trouble}の年のことである。",
				"{trouble}の{place}で、{lord}は蓄えを惜しまず、倉の戸を開け放った。",
				"{place}の人々は、{trouble}を{who}の倉で食いつないだ。{nature}",
				"{lord}が{place}に炊き出しの列をつくらせた。倉は空になったが、{trouble}の民は生きのびた。"]
			if facts.has("again"):
				shapes = ["{trouble}の{place}で、{lord}はふたたび倉を開いた。",
					"{lord}は{place}の民のために、もう一度倉の戸を開け放った。{trouble}の年のことである。"]
		"hoard":
			words["trouble"] = "飢饉" if facts.get("trouble") == "famine" else "干魃"
			shapes = ["{place}が{trouble}に苦しむなか、{lord}は穀を買い占め、値を吊り上げた。",
				"{lord}は{trouble}の{place}で倉の戸を閉ざした。門前に立つ民は追い払われた。",
				"{trouble}の{place}で穀の値が跳ね上がった。買い占めたのは{lord}である。",
				"{who}は{place}の穀を残らず買い集め、{trouble}のあいだ高く売った。{nature}",
				"{place}の民が{trouble}にあえぐ横で、{lord}の倉だけが満ちていた。"]
			if facts.has("again"):
				shapes = ["{trouble}の{place}で、{lord}はまたも穀を買い占めた。",
					"{lord}は{trouble}の{place}で、このたびも倉の戸を閉ざした。"]
		"stay":
			shapes = ["疫病の広がる{place}を、{lord}は離れなかった。",
				"{who}は疫病の{place}にとどまり、病む者の家々を見舞った。{nature}",
				"疫病が{place}に及んでも、{lord}は門を閉ざさず、薬と水を配らせた。",
				"逃げる者が相次ぐ疫病の{place}で、{lord}は最後まで館に残った。",
				"{place}の病人のために、{lord}は自らの館を明け渡した。疫病の年のことである。"]
		"flee":
			words["town"] = ("都" if bool(facts.get("capital", false)) else "") + s.display_name
			shapes = ["疫病が広がると、{lord}は{town}を捨てて去った。",
				"{who}は疫病を恐れ、夜のうちに{town}を抜け出した。{nature}",
				"{town}に疫病が及ぶや、{lord}は館を閉ざし、民を残して立ち退いた。",
				"疫病の{town}に領主の姿はなかった。{lord}はすでに遠くへ逃れていた。",
				"{lord}は病む{town}を見捨てた。戻ったのは、疫病が去ってからである。"]
		"build":
			words["what"] = String(facts["landmark"])
			words["stuff"] = {"ore": "石", "wood": "材"}[facts["material"]]
			words["rose"] = {"bridge": "架かった", "levee": "築かれた", "tower": "立ち上がった"}[facts["thing"]]
			var use: Array = {"bridge": ["川の両岸が結ばれ、荷も人も絶えず行き交うようになった。", "渡し舟を待つことは、もうなくなった。"],
				"levee": ["春ごとの大水は、もう畑に届かない。", "川べりの低地が、よい畑に変わった。"],
				"tower": ["晴れた日には、隣の地からもその姿が見える。", "夜ごと灯がともり、旅人の目印となった。"]}[facts["thing"]]
			words["use"] = use[variant(use.size(), tick, s.id, "use")]
			shapes = ["{lord}が、{place}に{what}を築いた。{use}",
				"{place}に{what}が成った。{lord}が図面を引き、富を投じたものである。",
				"{who}は{place}の豊かな{stuff}を用いて{what}を築いた。{nature}{use}",
				"{lord}の指図のもと、{place}に{what}が{rose}。{use}",
				"栄える{place}に、{what}が姿を現した。築いたのは{lord}である。"]
	return _tell(shapes, words, tick, p.person_id, "deed")


static func _hunt_told(facts: Dictionary, words: Dictionary, years: int, p: NotableIndividual,
		tick: int) -> String:
	var shapes: Array[String] = []
	match String(facts["outcome"]):
		"slain":
			shapes = ["{lord}が{beast}を討ち取った。{age}歳であった。",
				"{beast}が、{who}の手で討たれた。{nature}{age}歳のときのことである。",
				"{place}の山野を荒らしていた{short}を、{lord}が追いつめて倒した。{age}歳の手柄である。",
				"{who}は{age}歳で{beast}に挑み、これを仕留めた。町に静かな夜が戻った。",
				"{who}が{beast}の首を持ち帰った。{age}歳のときのことである。{nature}"]
			if years >= 3:
				shapes = ["{years}年にわたって{place}を脅かした{short}が、ついに討たれた。討ったのは{lord}、{age}歳である。",
					"{lord}が{beast}を討ち取り、{years}年の災いを終わらせた。{age}歳であった。",
					"{beast}は{years}年のあいだ野を荒らしたすえ、{age}歳の{who}に討たれた。{nature}",
					"誰にも倒せなかった{beast}を、{years}年ののち、{lord}が{age}歳で仕留めた。"]
		"both":
			shapes = ["{lord}は、{beast}と相討ちになった。",
				"{who}は{beast}を仕留めたが、深手を負い、戻らなかった。{nature}",
				"{beast}は討たれた。{lord}が討ち、ともに倒れたのである。",
				"{who}が命と引き換えに{beast}を討った。町に静かな夜が戻った。{nature}"]
		"driven":
			shapes = ["{lord}が{beast}を野の奥へ追い返した。{age}歳であった。",
				"{who}は{beast}に深手を負わせ、町から退けた。{nature}とどめは刺せなかった。",
				"{beast}を、{lord}が食い止めた。討つには至らなかったが、町の門は破られなかった。",
				"押し寄せた{beast}と渡りあい、{who}がこれを追い払った。{age}歳のときのことである。{nature}"]
		_:
			shapes = ["{lord}は{beast}に挑み、戻らなかった。",
				"{beast}を追った{who}が討たれた。{nature}{short}はなお、その地を離れない。",
				"{lord}が{beast}の前に倒れた。町の人々は、夜の戸をいっそう固く閉ざした。",
				"{who}は{beast}を討とうとして果たせず、命を落とした。{nature}"]
	var avenged := ""
	if facts.has("avenged"):
		var lost := GameState.get_person(StringName(facts["avenged"]))
		avenged = "先に%sに倒れた%sの仇であった。" % [words["short"], _kin_and_name(lost, p, lost.given_name)]
	return _tell(shapes, words, tick, p.person_id, "deed") + avenged


static func _harm_told(facts: Dictionary, words: Dictionary, years: int, house: Organization, tick: int,
		place: StringName) -> String:
	var shapes: Array[String] = []
	if String(facts["loss"]) == "village":
		words["village"] = String(facts["village"])
		shapes = ["{beast}が{village}を襲い、一夜で滅ぼした。",
			"{place}の{village}が、{short}の群れに呑まれて絶えた。",
			"{place}で{village}が捨てられた。{short}を恐れ、残った者も町へ逃れたのである。",
			"{beast}に襲われた{village}から、煙の上がることは二度となかった。"]
	else:
		shapes = ["{short}の率いる群れが{place}を取り囲み、幾日も門を開けられなかった。",
			"{place}が{short}の群れに囲まれた。蓄えを食いつぶし、囲みの解けたときには多くが倒れていた。",
			"{beast}が、群れを連れて町の門まで押し寄せた。{place}は冬の備えを失った。",
			"{short}が{place}への道を塞いだ。荷は届かず、町は孤立した。"]
	var ends: Array[String] = ["討って出る者はなかった。"]
	if house != null:
		ends = ["{house}に、討って出る者はなかった。", "領主の{house}は、手をこまねいて見ているほかなかった。"]
		# Not said of a house that has somebody, if past the age for it or back from
		# a hunt of their own.
		if not GameState.house_members(house.org_id).any(func(p: NotableIndividual) -> bool:
				return p.has_tag(&"martial") and p.is_adult(tick)):
			ends.append("{house}には、剣を取れる者がいなかった。")
	if years >= 3:
		ends = ["{short}が現れて、もう{years}年になる。"]
	return _tell(shapes, words, tick, place, "deed") + ends[variant_apart(ends.size(), tick, place, "nobody")].format(words)


## What stands there, brought into a later story about half the time: a landmark
## nothing comes back to is only a line in a list.
static func _landmark_near(facts: Dictionary, s: SettlementState, tick: int) -> String:
	if s.landmarks.is_empty() or variant_apart(2, tick, s.id, "near") == 0:
		return ""
	var l: Dictionary = s.landmarks[variant_apart(s.landmarks.size(), tick, s.id, "which")]
	var shapes := ["{what}の近くまで、{beast}が下りてきていた。", "{what}のあたりに{beast}が出るようになっていた。",
		"{beast}の足跡が、{what}のそばに残されていた。"]
	return String(shapes[variant_apart(shapes.size(), tick, s.id, "lead")]).format(
		{"beast": String(facts["beast"]), "what": String(l["name"])})


# =================================================================== records

const _TYPE_LABELS := {
	"FOUNDING": "創立", "SCHISM": "分派", "SUCCESSION": "継承", "BIRTH": "誕生", "DEATH": "死去",
	"MARRIAGE": "婚姻", "POWER_TRANSFER": "力の移り変わり", "IDEOLOGY_SHIFT": "家格や気風の移り変わり",
	"DEED": "逸話", "DISASTER_OCCURRED": "天変", "RESOURCE_SHOCK": "物資の異変", "DISSOLVED": "断絶",
}


## The word for a kind of event, for the summaries old years are folded into.
static func type_label(type_name: String) -> String:
	return _TYPE_LABELS.get(type_name, "出来事")
