class_name NewsFeed
extends Control

## News from the world while you are looking at something else.
##
## The chronicle records everything and the map ripples where it happens, but
## both have to be looked at. At four times speed a kingdom can fall between two
## glances at the family tree, and an observation game whose drama happens
## off-screen is not much of one. So the things a history will remember come to
## the reader instead: a headline in the news bar above the dock, and — for the
## ruptures — the whole screen, with the clock stopped so nothing is missed
## while it is read.
##
## It decides nothing about the world. It listens, sorts what it hears by how
## much it will matter in a century, and holds back the rest, so a fast hour of
## play reads as a sequence of headlines rather than a firehose.
##
## Headlines are handed on (`headline`) rather than drawn here: this control
## lies over the open screen, and anything it drew there would sit on top of
## that screen's own controls.

## The reader wants to go where a headline points. `focus` says where and at
## what (see ObservationShell.reveal for the keys).
signal follow_requested(focus: Dictionary)
## Something worth a line in the news bar.
signal headline(item: Dictionary)
## A rupture has taken the screen: `item` is what it is.
signal rupture(item: Dictionary)
## Fifty years have closed and been given a name.
signal chapter_closed(chapter: Dictionary)
## News that went by while the clock ran ahead, too small to stop it.
signal passed(item: Dictionary)
## The reader wants to run on from the card a seek ended with.
signal seek_again
## Somebody is being seen off: `item` is the banner's, with its farewell.
signal farewell_shown(item: Dictionary)

enum Weight { NONE, NOTABLE, MAJOR }

## At most one new banner in this many seconds, so a burst reads as a
## sequence rather than arriving in one heap.
const SPACING := 0.9
## After a seek, at most this many farewells are shown one after another; the rest
## wait in 追憶 with whatever else went by unread.
const FAREWELLS_AFTER_SEEK := 3
## A farewell nobody stopped the clock for withdraws after this long (a card takes
## some thirty seconds to read) since it was last touched, and is left unread: a
## game being watched from across the room is not to be found standing behind a card.
const LINGER := 40.0
## With a card open this many more may wait behind it.
const MOST_WAITING := 4
## Where whoever wants to read the news again finds this.
const GROUP := &"news_feed"
## How much of what has been told is kept to be read again.
const HISTORY := 40

var _waiting: Array = []
## The chapter that has closed and has not been told of yet, or -1.
var _closing := -1
var _since_last := 99.0
var _banner: Control
## Where the banner that is open keeps its text, so a rupture that brings down
## a regime in the same season reads as one story rather than two banners.
var _banner_rows: VBoxContainer
## What the banner that is open is called, so what follows does not say it again.
var _banner_name := ""
## The season the open banner is about, and how long it has been up.
var _banner_at := -1
var _banner_item := {}
var _banner_age := 0.0
## The speed the reader was watching at before a rupture stopped the clock.
var _resume_speed := 0.0
## What a seek stopped for: everything of that weight in the season it ended on.
var _found: Array = []
## The last few smaller things that went by on the way there.
var _passed: Array = []
## The farewells that fell due on the way there.
var _missed: Array = []
## When each watched house last had its slight news told (see Watching.mark).
var _told := {}
## What has been told since this world was opened, the oldest first, just as it was
## told: read out of the record later, a headline would go by who is the head of a
## house now rather than who was then.
var history: Array[Dictionary] = []
## The last entry of the record from before that; null if all of it has been heard.
var heard_after: HistoryEvent
## Says that the clock is stopped, on the card that is open.
var _pause_note: Label


func _ready() -> void:
	add_to_group(GROUP)
	_start_listening()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	EventBus.event_recorded.connect(_on_event)
	EventBus.world_reset.connect(_clear)
	EventBus.game_loaded.connect(_clear)
	EventBus.tick_advanced.connect(_on_tick)
	Oracle.prophecy_resolved.connect(_on_prophecy)
	Oracle.prophecy_nearing.connect(_on_prophecy_nearing)
	Oracle.prophecy_pressing.connect(_on_prophecy_pressing)
	Oracle.feat_unlocked.connect(_on_feat)
	EventBus.seek_changed.connect(_on_seek_changed)


func _start_listening() -> void:
	history.clear()
	heard_after = HistoryLog.buffer.back() if not HistoryLog.buffer.is_empty() else null


func _clear() -> void:
	_start_listening()
	_waiting.clear()
	_closing = -1
	if _banner != null:
		_banner.queue_free()
		_banner = null
	_banner_rows = null
	_resume_speed = 0.0
	_found.clear()
	_passed.clear()
	_missed.clear()
	_told.clear()


func _process(delta: float) -> void:
	_since_last += delta
	if _banner != null:
		_banner_age += delta
		if _banner_age >= LINGER and _banner_item.has("farewell") and SimClock.time_scale > 0.0:
			Watchlist.leave_unread(_banner_item["farewell"]["event"])
			_close_banner(0.0)
	if _closing >= 0:
		_close_chapter()
	if SimClock.seeking or _waiting.is_empty() or _since_last < SPACING:
		return
	if _banner == null or not is_instance_valid(_banner_rows):
		_since_last = 0.0
		_show_banner(_take_head(_waiting))
		return
	# What belongs to the same season goes on the card that is open; anything
	# else waits its turn, or a century of endings would be one tall heap.
	for item: Dictionary in _waiting:
		if int(item.get("at", -1)) == _banner_at:
			_waiting.erase(item)
			_since_last = 0.0
			_follow_up(item)
			return
	if _waiting.size() > MOST_WAITING:
		_give_way()


## A finger on the screen is somebody reading.
func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		_banner_age = 0.0


## Too much is waiting behind an open card: the oldest farewell goes to 追憶 to be
## read there. A rupture is never let go of; with nothing else to give way, the
## oldest is told on the open card, in its own year.
func _give_way() -> void:
	for item: Dictionary in _waiting:
		if item.has("farewell"):
			_waiting.erase(item)
			Watchlist.leave_unread(item["farewell"]["event"])
			return
	_since_last = 0.0
	_follow_up(_waiting.pop_front())


## Out of what is waiting, the weightiest of its earliest season: the rest of
## that season follows on the same card.
func _take_head(from: Array) -> Dictionary:
	var head: Dictionary = from[0]
	for item: Dictionary in from:
		if int(item.get("at", -1)) == int(from[0].get("at", -1)) and _rank(item) > _rank(head):
			head = item
	from.erase(head)
	return head


## Which of a season's news heads the card: a rupture, whether or not somebody is
## seen off in it; then whoever the reader was following.
static func _rank(item: Dictionary) -> int:
	if int(item["weight"]) == Weight.MAJOR:
		return 5
	if not item.has("farewell"):
		return 0
	if Watchlist.is_watched(item["farewell"]["subject"]):
		return 4
	return {Farewells.REIGN: 3, Farewells.PERSON: 2}.get(item["farewell"]["kind"], 1)


# ---------------------------------------------------------------- sorting

func _on_event(e: HistoryEvent) -> void:
	var item := Watching.mark(e, classify(e), _told)
	var farewell := Farewells.due(e)
	if farewell.is_empty():
		# The histories take somebody up long after their death, so this is the first
		# there is to read of a great: the headline opens it.
		if e.event_type == HistoryEvent.EventType.GREATNESS:
			var great := Farewells.of_subject(e.subject_person_id)
			if not great.is_empty():
				item["remembered"] = great
				if great["kind"] == Farewells.PERSON:
					Watchlist.leave_unread(great["event"])
		_queue(item)
		return
	# The death of a ruler, or the end of a house, is told by its farewell. Where
	# somebody loses a seat to an event that is news in itself — a regime
	# overturned, a successor chosen — each is told, and the card holds both.
	if e.event_type == HistoryEvent.EventType.DEATH or farewell["kind"] == Farewells.HOUSE:
		if int(item["weight"]) == Weight.NONE:
			item = _item(e, Weight.NOTABLE, Farewells.LABELS[farewell["kind"]], Palette.TEXT_MUTED,
				&"candle", "lineage")
		item["farewell"] = farewell
		_queue(item)
		return
	# Where no card will be shown for it, the event's own line opens the reign.
	if not Farewells.takes_the_screen(farewell):
		item["remembered"] = farewell
	_queue(item)
	var parting := _item(e, Weight.NOTABLE, Farewells.LABELS[farewell["kind"]], Palette.POLITY, &"crown", "lineage")
	parting["farewell"] = farewell
	parting["name"] = ""
	# The event has its own headline: this is only for the card.
	parting["silent"] = true
	_queue(parting)


## The god's own news: a prophecy fulfilled is as large a moment as any rupture,
## and is announced like one, and so is an oath broken. A prophecy that was only
## spoken fails in a line. Each leads to its story in the god's book.
func _on_prophecy(p: Dictionary) -> void:
	var fulfilled: bool = p["state"] == "fulfilled"
	var sworn := bool(p.get("sworn", false))
	var item := {"tab": "god", "subject": &"", "prophecy": int(p.get("id", -1)), "oracle": "resolved",
		"year": int(int(p["resolved"]) / SimConfig.TICKS_PER_YEAR)}
	if fulfilled or sworn:
		var ended := String(p.get("end", ""))
		item.merge({"weight": Weight.MAJOR, "kicker": ProphecyTale.span(p),
			"text": "「%s」\n%s%s" % [p["text"], ended + "\n" if not ended.is_empty() else "",
				ProphecyTale.outcome(p)]})
	if fulfilled:
		item.merge({"label": "神託成就", "colour": Palette.ACCENT, "glyph": &"sun"})
	elif sworn:
		item.merge({"label": "誓い破れる", "colour": Palette.DANGER, "glyph": &"candle"})
	else:
		item.merge({"weight": Weight.NOTABLE, "label": "神託外れ", "colour": Palette.TEXT_MUTED,
			"glyph": &"scroll", "text": "%s「%s」は果たされなかった" % [
				# First, where a long line cannot cut it off.
				"連なり%dが途切れた　" % int(p["chain"]) if ProphecyTale.ended_the_run(p) else "", p["text"]]})
	_queue(item)


## The race between a prophecy and its deadline, told as it turns: when the
## world draws near to bearing it out, and when the time is nearly gone.
func _on_prophecy_nearing(p: Dictionary, closeness: float) -> void:
	var where := ProphecyBook.progress(p, SimClock.current_tick)
	_queue({"weight": Weight.NOTABLE, "label": "神託近づく", "colour": Palette.ACCENT,
		"glyph": &"sparkle", "tab": "god", "subject": &"", "year": SimClock.year(),
		"oracle": "nearing",
		"text": "「%s」まであと一歩%s" % [ProphecyBook.headline(p),
			"（%s）" % where if not where.is_empty() else ""] if closeness >= 0.85
			else "「%s」に世が傾きはじめた%s" % [ProphecyBook.headline(p),
			"（%s）" % where if not where.is_empty() else ""]})


func _on_prophecy_pressing(p: Dictionary, years_left: int) -> void:
	_queue({"weight": Weight.NOTABLE, "label": "刻限迫る", "colour": Palette.DANGER,
		"glyph": &"sparkle", "tab": "god", "subject": &"", "year": SimClock.year(),
		"oracle": "pressing",
		"text": "「%s」——残り%d年" % [ProphecyBook.headline(p), years_left]})


func _on_feat(feat: Dictionary) -> void:
	_queue({"weight": Weight.NOTABLE, "label": "史録　%s" % feat["title"],
		"colour": Palette.ACCENT, "glyph": feat["glyph"], "tab": "god", "subject": &"",
		"year": int(feat.get("year", SimClock.year())), "text": feat["text"]})


## Every fifty years the chronicle closes a chapter and names it.
func _on_tick(tick: int) -> void:
	if tick <= 0 or tick % EraBook.CHAPTER_TICKS != 0:
		return
	_closing = int(tick / EraBook.CHAPTER_TICKS) - 1
	_close_chapter()


## Tells of the chapter that is over once what it is written from has been read. In
## a long world just opened that is a third of a second, far too long to hold up a
## season with, and the news of a half-century can wait for a few frames.
func _close_chapter() -> void:
	if not EraBook.make_ready(Time.get_ticks_usec() + int(SimClock.FRAME_BUDGET_USEC * 0.3)):
		return
	var chapter := EraBook.chapter(_closing)
	_closing = -1
	if chapter.is_empty():
		return
	chapter_closed.emit(chapter)
	_queue({"weight": Weight.NOTABLE, "label": "第%d章　閉幕" % chapter["number"],
		"colour": Palette.ACCENT_SOFT.lightened(0.3), "glyph": &"scroll", "tab": "chronicle",
		"subject": &"", "year": int(chapter["end_year"]),
		"text": "「%s」　%s" % [chapter["title"], chapter["gist"]]})


func _queue(item: Dictionary) -> void:
	if item["weight"] == Weight.NONE:
		return
	if not item.has("at"):
		item["at"] = SimClock.current_tick
	if not item.has("silent"):
		history.append(item)
		if history.size() > HISTORY:
			history.pop_front()
	if SimClock.seeking:
		_queue_while_seeking(item)
		return
	var parting: Dictionary = item.get("farewell", {})
	if item["weight"] != Weight.MAJOR and parting.is_empty():
		headline.emit(item)
		return
	if item["weight"] != Weight.MAJOR and not Farewells.takes_the_screen(parting):
		Watchlist.leave_unread(parting["event"])
		# One whose event has a line of its own opens the card from that one.
		if not item.has("silent"):
			headline.emit(item)
		return
	# A rupture is never dropped, and is told in the order it happened.
	_waiting.append(item)
	if not UiSettings.auto_pause() or not (parting.is_empty() or bool(parting["pauses"])):
		return
	if SimClock.time_scale > 0.0:
		_resume_speed = SimClock.time_scale
		SimClock.set_time_scale(0.0)
		item["paused"] = true
	elif _resume_speed > 0.0:
		# Another card has stopped the clock already, and it stays stopped for this one.
		item["paused"] = true


## How much an event will matter to anybody reading the history later, and how
## to present it. Static so the map and the tests can ask the same question.
static func classify(e: HistoryEvent) -> Dictionary:
	var none := {"weight": Weight.NONE}
	match e.event_type:
		HistoryEvent.EventType.INCIDENT:
			return _item(e, Weight.MAJOR,
				Incidents.label_of(StringName(e.payload.get("incident_kind", ""))),
				Palette.DANGER, &"flame", "incidents")
		HistoryEvent.EventType.SCHISM:
			var kind := String(e.payload.get("schism_kind", ""))
			if kind == "refounding":
				return _item(e, Weight.MAJOR, "国の興亡", Palette.POLITY, &"crown", "lineage")
			if kind == "civil_war":
				return _item(e, Weight.MAJOR, "国が割れた", Palette.DANGER, &"split", "incidents")
			var org := GameState.get_organization(e.subject_org_id)
			if org == null:
				return none
			if org.kind == Organization.OrgKind.HOUSE:
				# A line founded by whoever lost a succession follows from that
				# quarrel, which has had its own headline.
				if org.standing == Organization.Standing.RETAINER and kind != "elopement":
					return none
				return _item(e, Weight.NOTABLE, "分家", Palette.HOUSE, &"tree", "lineage")
			if org.kind == Organization.OrgKind.RELIGION:
				return _item(e, Weight.NOTABLE, "新たな信仰", Palette.RELIGION, &"altar", "lineage")
			return _item(e, Weight.NOTABLE, "分派", Palette.ACCENT, &"tree", "lineage")
		HistoryEvent.EventType.CONFLICT_DECLARED:
			if e.payload.has("war"):
				var renewal: bool = String(e.payload["war"].get("cause", "")) == "renewal" \
					and not Timeline.is_first_war(e)
				return _item(e, Weight.MAJOR, "再戦" if renewal else "開戦", Palette.DANGER,
					&"swords", "incidents")
		HistoryEvent.EventType.CONFLICT_RESOLVED:
			if e.payload.has("war_id"):
				var item := _item(e, Weight.MAJOR,
					CivilWar.outcome_label(String(e.payload.get("outcome", ""))),
					Palette.ACCENT, &"swords", "incidents")
				var lines: Array = e.payload.get("aftermath", [])
				if not lines.is_empty():
					var listed: Array[String] = []
					for line in lines:
						listed.append("・" + String(line))
					item["text"] = "%s\n%s" % [e.description, "\n".join(listed)]
				return item
		HistoryEvent.EventType.GREATNESS:
			return _item(e, Weight.NOTABLE, "偉人", Palette.ACCENT, &"laurel", "lineage")
		HistoryEvent.EventType.DEED:
			# Everything here but a hunt is a lord's doing, and somebody of no seat
			# who kills a beast is known by nothing else.
			var look := Glyph.deed_look(e.payload)
			return _item(e, Weight.NOTABLE, look["label"], look["colour"], look["glyph"],
				"map" if e.subject_person_id == &"" or e.payload.has("landmark") else "lineage")
		HistoryEvent.EventType.OFFICE:
			match String(e.payload.get("action", "")):
				"appoint":
					if String(e.payload.get("office", "")) == "regent":
						return _item(e, Weight.NOTABLE, "摂政", Palette.POLITY, &"crown", "power")
				"hereditary":
					if String(e.payload.get("house", "")) != "":
						return _item(e, Weight.NOTABLE,
							"摂関政治" if String(e.payload.get("office", "")) == "regent" else "家職",
							Palette.ACCENT, &"seal", "power")
				"uji_chief":
					if String(e.payload.get("house", "")) == "":
						return _item(e, Weight.NOTABLE, "氏の断絶", Palette.TEXT_MUTED, &"banner", "lineage")
				"heirs":
					# Struck out by a quarrel at court: the quarrel is the news.
					if not e.payload.has("intrigue") and bool(e.payload.get("reordered", false)):
						return _item(e, Weight.NOTABLE, "跡目", Palette.HOUSE, &"crown", "power")
		HistoryEvent.EventType.DOCTRINE:
			match String(e.payload.get("action", "")):
				"born":
					var item := _item(e, Weight.NOTABLE,
						"思想の誕生" if GameState.doctrines.size() <= 1 else "新しい思想",
						Palette.RELIGION, &"scroll", "lineage")
					item["subject"] = StringName(e.payload.get("doctrine_id", ""))
					return item
				"adopted":
					return _item(e, Weight.NOTABLE, "国是", Palette.POLITY, &"scroll", "power")
				"suppressed":
					return _item(e, Weight.NOTABLE, "思想弾圧", Palette.DANGER, &"scroll", "lineage")
				"state":
					if String(e.payload.get("state", "")) == "faded":
						var item := _item(e, Weight.NOTABLE, "思想の衰退", Palette.TEXT_MUTED, &"scroll",
							"lineage")
						item["subject"] = StringName(e.payload.get("doctrine_id", ""))
						return item
		HistoryEvent.EventType.INTRIGUE:
			if String(e.payload.get("action", "")) == "resolve":
				var outcome := String(e.payload.get("outcome", ""))
				if outcome == "faded":
					return none
				# Only a fall from the very top stops the world for it.
				if bool(e.payload.get("major", false)):
					return _item(e, Weight.MAJOR, "失脚", Palette.DANGER, &"dagger", "incidents")
				return _item(e, Weight.NOTABLE,
					"政争" if outcome != "backfired" else "返り討ち", Palette.HOUSE, &"dagger",
					"incidents")
		HistoryEvent.EventType.DEATH:
			if bool(e.payload.get("killed_in_battle", false)):
				return _item(e, Weight.NOTABLE, "討死", Palette.DANGER, &"swords", "incidents")
			if bool(e.payload.get("executed", false)):
				return _item(e, Weight.NOTABLE, "処刑", Palette.DANGER, &"swords", "incidents")
			if not bool(e.payload.get("assassinated", false)) \
					and Retainers.has_ruled(GameState.get_person(e.subject_person_id)):
				return _item(e, Weight.NOTABLE, "訃報", Palette.POLITY, &"crown", "chronicle")
		HistoryEvent.EventType.POWER_TRANSFER:
			if e.payload.has("war_id"):
				# The aftermath of a war is listed on the banner that ends it.
				if e.payload.has("battle"):
					return _item(e, Weight.NOTABLE, "合戦", Palette.DANGER, &"swords", "incidents")
				if e.payload.has("defector_house_id"):
					return _item(e, Weight.NOTABLE, "寝返り", Palette.HOUSE, &"banner", "incidents")
				return none
			if bool(e.payload.get("escheat", false)):
				# The end of the family was the news. Who has its land is told only of a
				# capital — and, of any place, to whoever watches either house.
				return _item(e, Weight.NOTABLE, "都の領主", Palette.HOUSE, &"banner", "map") \
					if bool(e.payload.get("capital", false)) else none
			if bool(e.payload.get("regime_change", false)):
				return _item(e, Weight.MAJOR, "政変", Palette.POLITY, &"crown", "power")
			if bool(e.payload.get("house_rising", false)):
				return _item(e, Weight.NOTABLE, "台頭", Palette.HOUSE, &"banner", "relations")
			if bool(e.payload.get("honour", false)):
				if e.payload.has("intrigue"):
					return none
				return _item(e, Weight.NOTABLE,
					"降格" if bool(e.payload.get("stripped", false)) else "叙勲",
					Palette.ACCENT, &"sparkle", "relations")
			# Where people and households went after a fall is what followed from
			# it, and ranks below it — unless it is a ruler, or a family that has
			# dropped out of society altogether.
			if Retainers.has_ruled(GameState.get_person(e.subject_person_id)) \
					and e.payload.has("person_fate") or bool(e.payload.get("lost_standing", false)):
				return _item(e, Weight.NOTABLE, "その後", Palette.TEXT_MUTED, &"people", "chronicle")
		HistoryEvent.EventType.SUCCESSION:
			var org := GameState.get_organization(e.subject_org_id)
			if org == null:
				return none
			if org.kind == Organization.OrgKind.POLITICAL_SYSTEM:
				return _item(e, Weight.NOTABLE, "国の長", Palette.POLITY, &"crown", "chronicle")
			# A seat somebody stood aside from was not fought over.
			if bool(e.payload.get("contested", false)) \
					and String(e.payload.get("severity", "")) != "retirement" and org.kind == Organization.OrgKind.HOUSE \
					and org.standing == Organization.Standing.NOBLE:
				return _item(e, Weight.NOTABLE, "家督争い", Palette.HOUSE, &"banner", "chronicle")
		HistoryEvent.EventType.DISASTER_OCCURRED:
			var def := ContentRegistry.get_disaster(StringName(e.payload.get("definition_id", "")))
			var good: bool = def != null and def.is_benevolent
			return _item(e, Weight.NOTABLE, def.display_name if def != null else "災厄",
				Palette.GOOD if good else Palette.HOUSE,
				Glyph.DISASTER_GLYPHS.get(def.definition_id if def != null else &"", &"sun"), "map")
		HistoryEvent.EventType.DISSOLVED:
			var org := GameState.get_organization(e.subject_org_id)
			if org == null or org.kind != Organization.OrgKind.HOUSE:
				return none
			# A house of the first day, or one that gave a state its head, is not
			# measured by what it had come down to.
			if HouseNaming.founded_uji(org) or bool(e.payload.get("once_ruled", false)):
				return _item(e, Weight.MAJOR, "名家断絶", Palette.HOUSE, &"banner", "lineage")
			if org.standing == Organization.Standing.NOBLE:
				return _item(e, Weight.NOTABLE, "断絶", Palette.TEXT_MUTED, &"banner", "chronicle")
	return none


static func _item(e: HistoryEvent, weight: int, label: String, colour: Color,
		glyph: StringName, tab: String) -> Dictionary:
	return {"weight": weight, "label": label, "name": EventNames.of_event(e), "colour": colour,
		"glyph": glyph, "tab": tab, "text": e.description, "subject": subject_of(e),
		"year": int(e.tick / SimConfig.TICKS_PER_YEAR), "source": e}


## Who an event is about, for following it into the family tree. Births, deaths,
## marriages and successions are about a person; a founding, a split or an end
## is about the organization (and a split's subject is the new branch), and so is a
## creed taken up or let go, whoever ruled at the time.
static func subject_of(e: HistoryEvent) -> StringName:
	var org_first := e.event_type in [HistoryEvent.EventType.FOUNDING,
		HistoryEvent.EventType.SCHISM, HistoryEvent.EventType.DISSOLVED,
		HistoryEvent.EventType.POWER_TRANSFER, HistoryEvent.EventType.IDEOLOGY_SHIFT,
		HistoryEvent.EventType.INCIDENT] \
		or String(e.payload.get("action", "")) in ["adopted", "abandoned"]
	var org_id := e.subject_org_id if GameState.get_organization(e.subject_org_id) != null else &""
	var person_id := e.subject_person_id if GameState.get_person(e.subject_person_id) != null else &""
	if person_id == &"":
		for id in e.related_person_ids:
			if GameState.get_person(id) != null:
				person_id = id
				break
	if org_first:
		return org_id if org_id != &"" else person_id
	return person_id if person_id != &"" else org_id


## Goes where a headline points, carrying what it is about, so that the screen
## it opens can show the thing itself rather than the top of its list.
## Somebody's end leads to their farewell.
func follow(item: Dictionary) -> void:
	var farewell: Dictionary = item.get("farewell", item.get("remembered", {}))
	if not farewell.is_empty() and FarewellSheet.open(FarewellSheet.host_of(self), farewell) != null:
		return
	follow_requested.emit(focus_of(item))


# ----------------------------------------------------------------- ruptures

## The whole screen, for the things a history is remembered by.
func _show_banner(item: Dictionary) -> void:
	if _banner != null:
		_banner.queue_free()
	var said := Farewells.read(item["farewell"]) if item.has("farewell") else {}
	_banner_at = int(item.get("at", -1))
	_banner_item = item
	_banner_age = 0.0
	# Whatever on the card it was that stopped the clock, and it may come later.
	var holds: bool = item.get("paused", false) or _waiting.any(func(other: Dictionary) -> bool:
		return other.get("paused", false) and int(other.get("at", -1)) == _banner_at)
	if holds and SimClock.time_scale > 0.0:
		# The reader set the clock going between two cards that it was stopped for.
		_resume_speed = SimClock.time_scale
		SimClock.set_time_scale(0.0)
	var veil := ColorRect.new()
	veil.color = Color(0.02, 0.01, 0.01, 0.72)
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(veil)
	_banner = veil
	if not said.is_empty():
		Watchlist.mark_read(item["farewell"]["event"])
		farewell_shown.emit(item)
	elif item["weight"] == Weight.MAJOR:
		rupture.emit(item)

	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(centre)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(minf(620.0, size.x - 40.0), 0)
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.09, 0.06, 0.05, 0.98)
	box.border_color = item["colour"] if said.is_empty() else said["colour"]
	box.set_border_width_all(2)
	box.border_width_top = 6
	box.set_corner_radius_all(14)
	box.shadow_color = Color(0, 0, 0, 0.6)
	box.shadow_size = 24
	box.content_margin_left = 26
	box.content_margin_right = 26
	box.content_margin_top = 24
	box.content_margin_bottom = 22
	card.add_theme_stylebox_override("panel", box)
	centre.add_child(card)

	# The words scroll if there are more than the screen has room for; the answers
	# under them never leave it.
	var frame := VBoxContainer.new()
	frame.add_theme_constant_override("separation", 12)
	card.add_child(frame)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 12)
	scroll.add_child(rows)
	_banner_rows = rows
	_banner_name = String(item.get("name", ""))
	if said.is_empty():
		_tell(item, rows)
	else:
		rows.add_child(FarewellSheet.card(said, func(focus: Dictionary):
			_leave_farewells()
			_close_banner(0.0)
			follow_requested.emit(focus)))

	_pause_note = Palette.label("時は止められている。読み終えたら再び流そう。", Palette.FONT_CAPTION, Palette.TEXT_MUTED)
	_pause_note.visible = holds
	frame.add_child(_pause_note)

	# Everything the reader can answer with, kept as one block at the foot of the
	# card.
	var sought: bool = item.get("sought", false)
	var answers := VBoxContainer.new()
	answers.add_theme_constant_override("separation", 10)
	answers.add_child(Control.new())       # a breath between the words and them
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	answers.add_child(buttons)
	var close := _banner_button("ここで見る" if sought else ("見届ける" if said.is_empty() else "見送る"), false)
	close.pressed.connect(func(): _close_banner(_resume_speed))
	buttons.add_child(close)
	if not String(item["tab"]).is_empty():
		var go := _banner_button("詳しく見る", not sought)
		go.pressed.connect(func():
			_leave_farewells()
			_close_banner(0.0)
			if said.is_empty():
				follow(item)
			else:
				follow_requested.emit(said["focus"]))
		buttons.add_child(go)
	if sought:
		var on := _banner_button("続けて進める　▸▸", true)
		on.pressed.connect(func():
			_close_banner(0.0)
			seek_again.emit())
		answers.add_child(on)
	if not said.is_empty():
		var pass_on := FarewellSheet.pass_on_button(item["farewell"]["subject"], said["heir"])
		if pass_on != null:
			pass_on.pressed.connect(func(): _close_banner(_resume_speed))
			answers.add_child(pass_on)
	frame.add_child(answers)
	var fit := func():
		if is_instance_valid(scroll) and is_instance_valid(answers):
			scroll.custom_minimum_size.y = minf(rows.get_combined_minimum_size().y,
				size.y - answers.get_combined_minimum_size().y - 140.0)
	rows.minimum_size_changed.connect(fit)
	fit.call()

	veil.modulate.a = 0.0
	card.scale = Vector2(0.94, 0.94)
	await get_tree().process_frame
	if not is_instance_valid(card):
		return
	card.pivot_offset = card.size * 0.5
	var tween := veil.create_tween().set_parallel(true)
	tween.tween_property(veil, "modulate:a", 1.0, 0.25)
	tween.tween_property(card, "scale", Vector2.ONE, 0.32) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## The head of a card and what happened, for whatever is not a farewell. Where it
## is about somebody, their face stands where the mark of its kind would.
func _tell(item: Dictionary, rows: VBoxContainer) -> void:
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 16)
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	var who := face_of(item)
	if who != &"":
		var likeness := Control.new()
		likeness.custom_minimum_size = Vector2(112, 104)
		likeness.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var face := FarewellSheet.Likeness.make(who, 100, _age_then(who, item))
		likeness.add_child(face)
		face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		face.offset_right = -12
		var colour: Color = item["colour"]
		var badge := GlyphIcon.make(item["glyph"], colour.lightened(0.1), 24)
		badge.position = Vector2(80, 72)
		badge.size = Vector2(30, 30)
		badge.draw.connect(func():
			badge.draw_set_transform(Vector2.ZERO)
			badge.draw_arc(Vector2(15, 15), 19.0, 0, TAU, 32, colour, 2.0, true))
		var disc := Control.new()
		disc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		disc.draw.connect(func(): disc.draw_circle(Vector2(95, 87), 19.0, Color(0.09, 0.06, 0.05), true, -1.0, true))
		likeness.add_child(disc)
		likeness.add_child(badge)
		top.add_child(likeness)
	else:
		top.add_child(GlyphIcon.make(item["glyph"], item["colour"], 58))
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.alignment = BoxContainer.ALIGNMENT_CENTER
	var kicker := Label.new()
	# What it is called, if it is called anything, with what it was above it.
	var name := String(item.get("name", ""))
	kicker.text = item.get("kicker", "%s　歴史が動いた" % ChronicleText.year_label(item["year"]))
	if name != "":
		kicker.text = "%s　%s" % [kicker.text.get_slice("　", 0), item["label"]]
	kicker.add_theme_font_size_override("font_size", Palette.FONT_CAPTION)
	kicker.add_theme_color_override("font_color", Palette.TEXT_MUTED)
	titles.add_child(kicker)
	var title := Label.new()
	title.text = name if name != "" else item["label"]
	var narrow := who != &""
	title.add_theme_font_size_override("font_size", 40 if title.text.length() <= (9 if narrow else 11) else 30)
	if title.text.length() > (12 if narrow else 15):
		title.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		title.custom_minimum_size.x = 400.0 if narrow else 440.0
	title.add_theme_color_override("font_color", item["colour"].lightened(0.15))
	titles.add_child(title)
	if who != &"":
		var epithet := Biography.epithet_of(who)
		titles.add_child(Palette.label(epithet if epithet != "" else GameState.get_person(who).full_name,
			Palette.FONT_CAPTION + 1, Palette.TEXT))
	top.add_child(titles)
	rows.add_child(top)
	rows.add_child(FarewellSheet.rule(item["colour"]))

	var body := Label.new()
	body.text = item["text"]
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 20)
	body.add_theme_color_override("font_color", Palette.TEXT)
	rows.add_child(body)


## Whose face belongs on the card of an event: whoever fell in a rupture or at
## court, whoever the histories took up, whoever took the seat of a state. &""
## where it is about a country or a crowd.
static func face_of(item: Dictionary) -> StringName:
	var e: HistoryEvent = item.get("source")
	if e == null:
		return &""
	var id := &""
	match e.event_type:
		HistoryEvent.EventType.INCIDENT:
			id = StringName(e.payload.get("victim_person_id", ""))
			if id == &"":
				id = e.subject_person_id
		HistoryEvent.EventType.INTRIGUE:
			var falls: Array = e.payload.get("falls", [])
			id = StringName((falls[0] as Dictionary).get("person", "")) if not falls.is_empty() else e.subject_person_id
		HistoryEvent.EventType.GREATNESS, HistoryEvent.EventType.DEATH, HistoryEvent.EventType.BIRTH:
			id = e.subject_person_id
		HistoryEvent.EventType.OFFICE:
			if String(e.payload.get("action", "")) in ["appoint", "vacate", "merit"]:
				id = e.subject_person_id
		HistoryEvent.EventType.SUCCESSION, HistoryEvent.EventType.DEED:
			# Where monsters came and nobody went there is no face to show.
			id = e.subject_person_id
		HistoryEvent.EventType.CONFLICT_RESOLVED:
			id = StringName(e.payload.get("winner_ruler_id", ""))
	return id if GameState.get_person(id) != null else &""


## Somebody is shown as old as they were when it happened, unless they were long
## dead: a great is shown as they are remembered.
static func _age_then(id: StringName, item: Dictionary) -> int:
	var p := GameState.get_person(id)
	var tick := (item["source"] as HistoryEvent).tick
	return -1 if not p.is_alive() and p.death_tick < tick else \
		int((tick - p.birth_tick) / SimConfig.TICKS_PER_YEAR)


func _banner_button(text: String, primary: bool) -> Button:
	var button := Button.new()
	button.text = text
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	Palette.style_action(button, primary)
	return button


## What followed from the rupture on the screen, in the same season: added to
## the open banner rather than replacing it before it has been read.
func _follow_up(item: Dictionary) -> void:
	if item.get("paused", false):
		_pause_note.visible = true
	if item.has("farewell"):
		var farewell: Dictionary = item["farewell"]
		if Farewells.read(farewell).is_empty():
			return
		# In one line here, and in full for whoever touches it; until then it is
		# one more to be read in 追憶.
		_banner_rows.add_child(FarewellSheet.line(farewell, func():
			FarewellSheet.open(FarewellSheet.host_of(self), farewell, func():
				_leave_farewells()
				_close_banner(0.0))))
		Watchlist.leave_unread(farewell["event"])
		return
	var rule := FarewellSheet.rule(item["colour"], 0.3)
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	var who := face_of(item)
	var icon: Control = GlyphIcon.make(item["glyph"], item["colour"], 26) if who == &"" \
		else FarewellSheet.Likeness.make(who, 52, _age_then(who, item))
	icon.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	line.add_child(icon)
	var text := Label.new()
	var name := String(item.get("name", ""))
	text.text = "%s　%s%s" % [item["label"], name + "　" if name != "" and name != _banner_name
		else "", item["text"]]
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_font_size_override("font_size", Palette.FONT_BODY)
	text.add_theme_color_override("font_color", Palette.TEXT_MUTED)
	line.add_child(text)
	_banner_rows.add_child(rule)
	_banner_rows.add_child(line)


## Resuming is left to the reader, except when they dismiss a rupture that
## stopped the clock — then the clock picks up at the speed they were watching at.
func _close_banner(resume_at: float) -> void:
	if _banner == null:
		return
	var closing := _banner
	_banner = null
	_banner_rows = null
	var tween := closing.create_tween()
	tween.tween_property(closing, "modulate:a", 0.0, 0.2)
	tween.tween_callback(closing.queue_free)
	# Another card is waiting that the clock was stopped for: it is read first.
	if resume_at > 0.0 and _waiting.any(func(item: Dictionary) -> bool: return item.get("paused", false)):
		return
	if resume_at > 0.0 and SimClock.time_scale <= 0.0:
		SimClock.set_time_scale(resume_at)
	_resume_speed = 0.0


## The reader has gone off after something: no other farewell follows them there.
func _leave_farewells() -> void:
	for item: Dictionary in _waiting.duplicate():
		if item.has("farewell"):
			_waiting.erase(item)
			Watchlist.leave_unread(item["farewell"]["event"])


## Whether a card has the screen.
func has_banner() -> bool:
	return _banner != null


## Puts the open card away as its own 見届ける would. False if there was none.
func dismiss() -> bool:
	if _banner == null:
		return false
	_close_banner(_resume_speed)
	return true


## Where a headline points, in the shell's terms: the screen, and whatever of
## the event a screen could look for in what it shows.
static func focus_of(item: Dictionary) -> Dictionary:
	var focus := {"tab": String(item["tab"])}
	if item.has("prophecy"):
		focus["prophecy"] = item["prophecy"]
	var subject := StringName(item.get("subject", &""))
	if GameState.get_person(subject) != null:
		focus["person"] = subject
	elif GameState.get_organization(subject) != null:
		focus["org"] = subject
		# 関係 shows the living. News of a family that has since ended is read where
		# the dead are kept.
		if focus["tab"] == "relations" and not GameState.get_organization(subject).is_active():
			focus["tab"] = "lineage"
	elif Doctrines.get_doctrine(subject) != null:
		focus["doctrine"] = subject
	var e: HistoryEvent = item.get("source")
	if e == null:
		return focus
	if e.event_id != &"":
		focus["event"] = e.event_id
	var war := String(e.payload.get("war_id", ""))
	if e.payload.get("war") is Dictionary:
		war = String(e.payload["war"].get("war_id", war))
	if not war.is_empty():
		focus["war"] = StringName(war)
	for key: String in ["settlement_id", "target_settlement_id", "seized_settlement"]:
		var place := String(e.payload.get(key, ""))
		if not place.is_empty():
			focus["settlement"] = StringName(place)
			break
	# The map opens the place an event happened at, and is asked for it by name: or
	# the way back would not know that it shows what was followed.
	if focus["tab"] == "map" and not focus.has("settlement"):
		var where := LandRecord.place_of(e)
		if where != &"":
			focus["settlement"] = where
	return focus


# ------------------------------------------------------------- running ahead

## What the clock can be asked to run ahead to. A new kind of stop is a line
## here and an arm in `stops_seek`; the chooser and the overlay read this list.
## `button` is what the button in the news bar reads while it is the choice,
## `running` is what the overlay says meanwhile, `quiet` what is said when a
## century passed without one.
const SEEK_TARGETS := [
	{"id": &"turning", "label": "転機", "button": "次の転機", "glyph": &"sparkle",
		"running": "次の転機まで進めている",
		"hint": "国の長の交代、新しい思想や信仰、分派、偉人などで止まる。",
		"quiet": "百年、大きな転機はなかった"},
	{"id": &"major", "label": "大事件だけ", "button": "大事件へ", "glyph": &"flame",
		"running": "次の大事件まで進めている",
		"hint": "政変・戦・破局・失脚と、神託が決した時だけ止まる。",
		"quiet": "百年、大事件は起きなかった"},
	{"id": &"oracle", "label": "神託の行方", "button": "神託へ", "glyph": &"sun",
		"running": "神託が動くまで進めている",
		"hint": "告げた未来が近づく・刻限が迫る・決する時と、大事件で止まる。",
		"quiet": "百年、神託に動きはなかった"},
	{"id": &"watched", "label": "見守る者の知らせ", "short": "見守る者", "button": "見守る者", "glyph": &"eye",
		"running": "見守る者に何か起きるまで進めている",
		"hint": "見守る者の代替わり・婚姻・誕生・争い・別れと、大事件で止まる。",
		"idle": "まだ誰も見守っていない。家か人に印を付けると選べる。",
		"quiet": "百年、見守る者に知らせはなかった"},
]
## Smaller news kept from a seek, to be told in the bar once it has ended.
const PASSED_KEEP := 3


static func seek_target_named(id: StringName) -> Dictionary:
	for target: Dictionary in SEEK_TARGETS:
		if target["id"] == id:
			return target
	return SEEK_TARGETS[0]


## What a seek for `id` will really run to: with nothing foretold there is no
## news of a prophecy to wait for (nor, with nobody watched, of them), and it runs
## as the usual one.
static func seek_target_in_effect(id: StringName) -> StringName:
	return &"turning" if seek_is_idle(id) else id


## Whether there is nothing a target could stop for just now.
static func seek_is_idle(id: StringName) -> bool:
	match id:
		&"oracle":
			return Oracle.prophecies.is_empty()
		&"watched":
			return Watchlist.living_count() == 0
	return false


## Whether a headline is one of the hinges a later century would be explained
## by: more than every notable line (there is one of those every other year), far
## less rare than a rupture (which can be a lifetime away). Asked of the event
## rather than of the words it is announced in, so the wording is free to change.
static func is_turning_point(item: Dictionary) -> bool:
	if int(item["weight"]) == Weight.NONE:
		return false
	if int(item["weight"]) == Weight.MAJOR:
		return true
	if item.has("oracle"):
		return item["oracle"] in ["resolved", "pressing"]
	var e: HistoryEvent = item.get("source")
	if e == null:
		return false
	match e.event_type:
		HistoryEvent.EventType.GREATNESS:
			return true
		HistoryEvent.EventType.DOCTRINE:
			return String(e.payload.get("action", "")) in ["born", "adopted", "suppressed"]
		HistoryEvent.EventType.DEED:
			var seat := String(e.payload.get("seat", ""))
			if not seat in ["ruler", "head"]:
				return false
			# Somebody somewhere raises a bridge every other decade. What is told of a
			# century later is a ruler's, and the first a town ever had.
			return bool(e.payload.get("dead", false)) \
				or e.payload.has("landmark") and (seat == "ruler" or _is_first_work(e))
		HistoryEvent.EventType.OFFICE:
			# The regency becoming a family's by right, not every regent.
			return String(e.payload.get("action", "")) == "hereditary" \
				and String(e.payload.get("office", "")) == "regent"
		HistoryEvent.EventType.SCHISM, HistoryEvent.EventType.SUCCESSION:
			var org := GameState.get_organization(e.subject_org_id)
			if org == null:
				return false
			if e.event_type == HistoryEvent.EventType.SUCCESSION:
				return org.kind == Organization.OrgKind.POLITICAL_SYSTEM
			return org.kind != Organization.OrgKind.HOUSE
	return false


## town -> the event of the first work ever raised there, which never changes.
static var _first_works: Dictionary[String, StringName] = {}


## Read out of what is kept of the record for good, not off the town, which loses the
## oldest of its works when there are too many: the answer is the same in any century.
static func _is_first_work(e: HistoryEvent) -> bool:
	var place := String(e.payload.get("settlement_id", ""))
	if not _first_works.has(place):
		for other in HistoryLog.backbone:
			if other.event_type == HistoryEvent.EventType.DEED and other.payload.has("landmark") \
					and String(other.payload.get("settlement_id", "")) == place:
				_first_works[place] = other.event_id
				break
	return e.event_id != &"" and _first_works.get(place, &"") == e.event_id


## Whether a headline ends a seek for `target`. A rupture ends any of them, and
## so does a prophecy being settled: a god who is run past its own deadline, or
## past the fall of a kingdom, has been cheated of the thing it was watching for.
static func stops_seek(target: StringName, item: Dictionary) -> bool:
	if int(item["weight"]) == Weight.NONE:
		return false
	if int(item["weight"]) == Weight.MAJOR or item.get("oracle", "") == "resolved":
		return true
	match target:
		&"major":
			return false
		&"oracle":
			return item.has("oracle")
		&"watched":
			return item.has("watched") and not bool(item.get("slight", false))
	return is_turning_point(item)


func _queue_while_seeking(item: Dictionary) -> void:
	if stops_seek(SimClock.seek_target, item):
		_found.append(item)
		# Takes effect when this season is whole, so whatever else it brings is
		# still heard here and told on the same card.
		SimClock.end_seek("found")
		return
	if item.has("farewell"):
		if Farewells.takes_the_screen(item["farewell"]):
			_missed.append(item)
		else:
			Watchlist.leave_unread(item["farewell"]["event"])
		if item.has("silent"):
			return
	_passed.append(item)
	if _passed.size() > PASSED_KEEP:
		_passed.pop_front()
	passed.emit(item)


func _on_seek_changed(active: bool, reason: String) -> void:
	if active:
		# A card left open has been read: the reader has asked for the next one.
		_close_banner(0.0)
		_resume_speed = 0.0
		for item: Dictionary in _waiting:
			if item.has("farewell"):
				Watchlist.leave_unread(item["farewell"]["event"])
			if not item.has("silent"):
				headline.emit(item)
		_waiting.clear()
		_found.clear()
		_passed.clear()
		_missed.clear()
		return
	for item: Dictionary in _passed:
		headline.emit(item)
	_passed.clear()
	# What it stopped for is news like any other, and the newest: the bar is left
	# resting on it when the card is gone. A rupture is told on its card alone, as
	# in ordinary play.
	for item: Dictionary in _found:
		if int(item["weight"]) != Weight.MAJOR and not item.has("silent"):
			headline.emit(item)
	# What it stopped for heads the card, the largest first; the rest of the season is
	# under it in the order it happened.
	var story := _found.duplicate()
	_found.clear()
	var head: Dictionary = _take_head(story) if not story.is_empty() else {}
	if reason == "found":
		# Whoever was lost in the very season it stopped on is part of the story.
		for item: Dictionary in _missed.duplicate():
			if int(item["at"]) == SimClock.current_tick:
				story.append(item)
				_missed.erase(item)
	_line_up_missed(reason)
	if reason == "limit":
		var target := seek_target_named(SimClock.seek_target)
		story.clear()
		head = {"weight": Weight.NOTABLE, "label": "静かな百年", "colour": Palette.ACCENT_SOFT.lightened(0.3),
			"glyph": &"scroll", "tab": "", "subject": &"", "year": SimClock.year(),
			"kicker": "%d年〜%d年" % [int(SimClock.seek_from_tick / SimConfig.TICKS_PER_YEAR),
				SimClock.year()],
			"text": "%s。" % target["quiet"]}
	elif reason != "found" or head.is_empty():
		return
	head = head.duplicate()
	head["sought"] = true
	if not head.has("kicker"):
		head["kicker"] = "%s　%s" % [SimClock.format_tick(SimClock.current_tick),
			"歴史が動いた" if int(head["weight"]) == Weight.MAJOR else "転機"]
	_show_banner(head)
	for item: Dictionary in story:
		_follow_up(item)


## The farewells a seek ran past. A few are given once the reader has seen what it
## stopped for — whoever they were watching first, then rulers — and the others
## are left in 追憶: nobody wants a century of endings one after another.
func _line_up_missed(reason: String) -> void:
	var missed := _missed.duplicate()
	_missed.clear()
	if reason == "reset":
		return
	missed.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if _rank(a) != _rank(b):
			return _rank(a) > _rank(b)
		return a["at"] > b["at"] if a["at"] != b["at"] else String(a["farewell"]["event"]) < String(b["farewell"]["event"]))
	for item: Dictionary in missed.slice(FAREWELLS_AFTER_SEEK):
		Watchlist.leave_unread(item["farewell"]["event"])
	var told := missed.slice(0, FAREWELLS_AFTER_SEEK)
	told.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["at"] < b["at"] if a["at"] != b["at"] else String(a["farewell"]["event"]) < String(b["farewell"]["event"]))
	_waiting.append_array(told)
