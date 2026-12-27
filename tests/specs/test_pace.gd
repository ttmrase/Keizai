extends Spec

## The pace of history: that every house, town and state does its reckoning in a
## season of its own and exactly once in its turn, that a family ends when its last
## member dies, and that what was gained or lost in politics stands for a while —
## a county, a title, an office held by right, a constitution, a way of thinking.
##
## How often things happen over centuries is measured by Census --pace; what is
## held here is the rules that make it so.

const Y := SimConfig.TICKS_PER_YEAR
const EPOCH := SimConfig.POWER_RECALC_EPOCH_TICKS
const SLOT := 9


func run() -> void:
	_check_each_is_reckoned_once()
	_check_an_old_save_joins_in()
	_check_a_house_ends_with_its_last()
	_check_the_newborn_are_weighed()
	_check_what_a_house_leaves()
	_check_a_title_stands()
	_check_titles_do_not_climb_in_step()
	_check_a_crown_laid_down()
	_check_land_is_not_passed_back_and_forth()
	_check_a_young_branch_waits()
	_check_an_office_by_right_stays()
	_check_a_constitution_stands()
	_check_a_character_lasts_a_lifetime()
	_check_a_character_does_not_waver()
	_check_an_age_has_two_doctrines()
	_check_the_year_has_no_day_of_reckoning()
	_check_a_crown_raises_too()
	_check_misrule_is_felt()
	_check_a_ripe_rupture_comes()
	_check_a_rest_has_no_fixed_length()
	_check_no_two_worlds_share_a_calendar()
	_check_what_is_there_or_is_not()
	finish()


func _houses(noble := true) -> Array[Organization]:
	var out: Array[Organization] = []
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		if house.is_noble() == noble and not HouseRank.is_royal(house):
			out.append(house)
	return out


func _state() -> Organization:
	return HouseRank.dominant_realm()


## Who was reckoned in a season is told by what the reckoning writes: it is wiped
## before every season, and whoever has it again afterwards had their turn.
func _count_turns(ticks: int) -> Dictionary:
	var turns := {}
	var there := {}
	for i in ticks:
		for org in GameState.active_organizations():
			org.power_drivers = {}
			there[org.org_id] = int(there.get(org.org_id, 0)) + 1
		for id: StringName in GameState.world.settlements:
			GameState.world.settlements[id].dominant_guild_id = &"nobody"
			there[id] = int(there.get(id, 0)) + 1
		SimTestHarness.advance(1)
		for org in GameState.active_organizations():
			# The newly founded are weighed once on their first day besides.
			if not org.power_drivers.is_empty() and org.founding_tick < SimClock.current_tick - 1:
				(turns.get_or_add(org.org_id, []) as Array).append(SimClock.current_tick)
		for id: StringName in GameState.world.settlements:
			if GameState.world.settlements[id].dominant_guild_id != &"nobody":
				(turns.get_or_add(id, []) as Array).append(SimClock.current_tick)
	turns["there"] = there
	return turns


## 400 seasons: everybody who was there throughout has had their turn forty
## times, ten seasons apart, and no season had them all.
func _check_each_is_reckoned_once() -> void:
	SimTestHarness.fresh_world(610)
	SimTestHarness.advance(200)
	var busy := {}
	var turns := _count_turns(400)
	_hold_to_the_turns(turns, busy)
	var most := 0
	for tick: int in busy:
		most = maxi(most, int(busy[tick]))
	var everybody := GameState.active_organizations().size() + GameState.world.settlements.size()
	check(most * 3 < everybody, "no season reckons more than a third of the country (%d of %d)" % [most, everybody])
	check_eq(busy.size(), 400, "and none reckons nobody")


func _hold_to_the_turns(turns: Dictionary, busy: Dictionary) -> void:
	var there: Dictionary = turns["there"]
	var kinds := {}
	var throughout := 0
	for id: StringName in there:
		throughout = maxi(throughout, int(there[id]))
	for id: StringName in there:
		var mine: Array = turns.get(id, [])
		for i in mine.size():
			busy[mine[i]] = int(busy.get(mine[i], 0)) + 1
			if i > 0:
				check_eq(int(mine[i]) - int(mine[i - 1]), EPOCH, "%s comes round every %d seasons" % [id, EPOCH])
		# Whoever was founded or ended on the way is held to the rounds they were there
		# for; the season somebody ends in leaves nothing to read, and the first day of
		# somebody founded is not counted as a turn (see _count_turns) though it may be one.
		var org := GameState.get_organization(id)
		var rounds := float(there[id]) / EPOCH
		var part_way := org != null and (not org.is_active() or int(there[id]) < throughout)
		check(mine.size() >= floori(rounds) - int(part_way) and mine.size() <= ceili(rounds),
			"%s is reckoned once in each round (%d in %.1f)" % [id, mine.size(), rounds])
		if rounds >= 5.0:
			kinds["town" if org == null else org.kind_name()] = true
	for kind: String in ["town", "HOUSE", "GUILD", "POLITICAL_SYSTEM", "RELIGION"]:
		check(kinds.has(kind), "a %s was among them" % kind)


## A save from before anybody had a turn of their own, taken up in the middle of a
## round: nobody is reckoned twice in it or left out, no line of titles, offices
## and ends falls in one season, and the years after it are like any others.
func _check_an_old_save_joins_in() -> void:
	SimTestHarness.fresh_world(611)
	SimTestHarness.advance(EPOCH * 60 + 3)
	check(SaveManager.save_game(SLOT), "saving should succeed")
	var saved := GameState.to_dict()
	for id: String in saved["organizations"]:
		var org: Dictionary = saved["organizations"][id]
		org.erase("dignity")
		for key: String in org["last_fired_tick"].keys():
			if key in ["rank", "lost_land", "crowned", "form", "character", "outgrown", "put_down", "raised_up"] \
					or key.begins_with("lost:") or key.begins_with("out_of_"):
				org["last_fired_tick"].erase(key)
	check(SaveManager.load_game(SLOT), "loading should succeed")
	var tick := SimClock.current_tick
	GameState.from_dict(JSON.parse_string(JSON.stringify(saved)))
	var before := HistoryLog.buffer.size()
	var turns := _count_turns(50 * Y)
	_hold_to_the_turns(turns, {})
	var lines := {}
	var ranks := {}
	var upheavals := {}
	for i in range(before, HistoryLog.buffer.size()):
		var e := HistoryLog.buffer[i]
		if e.event_type in [HistoryEvent.EventType.BIRTH, HistoryEvent.EventType.DEATH, HistoryEvent.EventType.MARRIAGE]:
			continue
		lines[e.tick] = int(lines.get(e.tick, 0)) + 1
		# A war's end or a state's fall is told in as many lines as it takes.
		if e.event_type == HistoryEvent.EventType.CONFLICT_RESOLVED or e.payload.has("war") \
				or String(e.payload.get("schism_kind", "")) in ["refounding", "civil_war"]:
			upheavals[e.tick] = true
		if e.payload.has("to_tier"):
			ranks[e.tick] = int(ranks.get(e.tick, 0)) + 1
	check(lines.size() > 30, "the fifty years after it have their news (%d seasons)" % lines.size())
	var gap := 0
	var last := tick
	for t: int in lines:
		gap = maxi(gap, t - last)
		last = t
	check(gap <= 8 * Y, "with no long silence (%d years)" % int(gap / Y))
	for t: int in lines:
		check(int(lines[t]) <= 12 or upheavals.has(t), "and no season with a heap of it (%d)" % lines[t])
	check(ranks.is_empty() or (ranks.values().max() as int) <= 4, "nor of titles")
	SaveManager.delete_save(SLOT)


## A body founded between two reckonings is weighed the season after, or a faith
## would find nobody to believe it and be gone before its first turn.
func _check_the_newborn_are_weighed() -> void:
	SimTestHarness.eventful_world(8106, 1400)
	var took := 0
	for faith in GameState.organizations_of_kind(Organization.OrgKind.RELIGION, false):
		if not faith.is_root() and (faith.is_active() or faith.dissolved_tick - faith.founding_tick > 2 * EPOCH):
			took += 1
	check_gt(float(took), 0.0, "a new faith takes hold somewhere")


func _check_a_house_ends_with_its_last() -> void:
	SimTestHarness.fresh_world(612)
	for i in 4:
		# Any house, met at whatever point of its round it happens to be.
		SimTestHarness.advance(3)
		var house := _houses(false)[i]
		for p in GameState.house_members(house.org_id):
			HistoryLog.emit_event(HistoryEvent.EventType.DEATH, SimClock.current_tick, "", {}, house.org_id, p.person_id)
		check(house.is_active(), "it stands until the season is out")
		SimTestHarness.advance(1)
		check_eq(house.dissolved_tick, SimClock.current_tick, "a house ends the season its last member is gone")
		check(GenealogyValidator.traces_to_root(house.org_id), "and still traces to its root")

	# Two where the head dies and only the widow is left, who marries again some
	# seasons later; the second is saved and taken up again on the way.
	for i in 2:
		SimTestHarness.fresh_world(612)
		var house := _houses(false)[5]
		var head := GameState.get_current_leader(house.org_id)
		var widow := Demography.living_spouse(head)
		widow.birth_house_org_id = _houses().filter(func(one: Organization) -> bool:
			return not one.is_root() and one.org_id != house.liege_house_id)[0].org_id
		for p in GameState.house_members(house.org_id):
			if p != widow:
				HistoryLog.emit_event(HistoryEvent.EventType.DEATH, 0, "", {}, house.org_id, p.person_id)
		SimClock.current_tick = 5
		PowerCalculator.end_the_empty(5)
		check(house.is_active(), "a house with somebody in it stands")
		HistoryLog.emit_event(HistoryEvent.EventType.MARRIAGE, 5, "", {}, &"", &"", &"",
			[widow.person_id, GameState.get_current_leader(widow.birth_house_org_id).person_id] as Array[StringName])
		if i == 1:
			GameState.from_dict(JSON.parse_string(JSON.stringify(GameState.to_dict())))
		PowerCalculator.end_the_empty(5)
		var e: HistoryEvent = HistoryLog.buffer.filter(func(one: HistoryEvent) -> bool:
			return one.event_type == HistoryEvent.EventType.DISSOLVED)[-1]
		check_eq(e.subject_org_id, house.org_id, "it ends when she goes")
		check_eq(String(e.payload.get("left_person", "")), String(widow.person_id), "by her going")
		check(String(e.payload.get("last_person", "")) != "", "and its own having died before")
		check(e.description.contains(widow.given_name) and e.description.contains(
			GameState.get_person(StringName(e.payload["last_person"])).given_name), "and says both: %s" % e.description)


func _check_a_title_stands() -> void:
	SimTestHarness.fresh_world(613)
	var house := _houses()[0]
	var tick := 40 * Y
	house.rank_tier = 1
	house.last_fired_tick[HouseRank.RANKED] = tick
	house.dignity = 9.0
	var peers: Array[Organization] = [house]
	var after := HouseRank.may_rise_from(house)
	check(after >= tick + HouseRank.RISE_AFTER, "a title just given is borne for a generation")
	HouseRank._settle_rank(house, peers, tick + EPOCH)
	HouseRank._settle_rank(house, peers, after - 1)
	check_eq(house.rank_tier, 1, "however well the family does")
	HouseRank._settle_rank(house, peers, after)
	check_eq(house.rank_tier, 2, "then it may go up a step")
	HouseRank._settle_rank(house, peers, after + EPOCH)
	check_eq(house.rank_tier, 2, "and only one")

	# One good season among poor ones is no reason to raise anybody.
	tick = after + 10 * HouseRank.RISE_AFTER
	house.dignity = HouseRank._bar(3)
	HouseRank._settle_rank(house, peers, tick)
	house.dignity = 9.0
	HouseRank._settle_rank(house, peers, tick + EPOCH)
	check_eq(house.rank_tier, 2, "a family is not raised for one good season")
	house.dignity = HouseRank._bar(3) + HouseRank.RISE_MARGIN * 0.5
	HouseRank._settle_rank(house, peers, tick + EPOCH + HouseRank.PROVEN_FOR)
	house.dignity = 9.0
	HouseRank._settle_rank(house, peers, tick + 2 * EPOCH + HouseRank.PROVEN_FOR)
	check_eq(house.rank_tier, 2, "nor for two far apart")
	tick += 3 * HouseRank.PROVEN_FOR
	GameState._note_lost_land(house, house.held_settlement_ids[0], tick)
	HouseRank._settle_rank(house, peers, tick)
	check_eq(house.rank_tier, 2, "nobody is raised in the season they are robbed of land")
	HouseRank._settle_rank(house, peers, tick + HouseRank.HOLD_AFTER_LOSS)
	check_eq(house.rank_tier, 3, "nor until ten years after")

	# Down is quicker, and still not at once.
	house.dignity = 0.0
	house.last_fired_tick[HouseRank.RANKED] = tick
	HouseRank._settle_rank(house, peers, tick + HouseRank.HOLD_TICKS - 1)
	check_eq(house.rank_tier, 3, "a family that has fallen on hard times keeps its title ten years")
	HouseRank._settle_rank(house, peers, tick + HouseRank.HOLD_TICKS)
	check_eq(house.rank_tier, 2, "and then loses a step of it")
	house.rank_tier = 3

	# One duke, and he is replaced only by somebody who has plainly outgrown him.
	var other := _houses()[1]
	other.rank_tier = 4
	other.dignity = 5.0
	other.last_fired_tick[HouseRank.RANKED] = -9999
	house.last_fired_tick[HouseRank.RANKED] = -9999
	house.last_fired_tick[HouseRank.OUTGROWN] = -9999
	house.last_fired_tick.erase(HouseRank.CROWNED)
	peers.append(other)
	house.dignity = other.dignity + HouseRank.DISPLACE_MARGIN * 0.5
	HouseRank._settle_rank(house, peers, tick * 2)
	check_eq([house.rank_tier, other.rank_tier], [3, 4], "a duke keeps his place against somebody much like him")
	house.dignity = other.dignity + HouseRank.DISPLACE_MARGIN * 1.5
	HouseRank._settle_rank(house, peers, tick * 2)
	check_eq([house.rank_tier, other.rank_tier], [4, 3], "and gives it up to somebody far above")

	# Even where there is one too many of a rank, whoever has just come to it stays.
	house.last_fired_tick[HouseRank.RANKED] = tick * 2
	other.rank_tier = 4
	other.dignity = house.dignity + 1.0
	HouseRank._settle_rank(house, peers, tick * 2 + EPOCH)
	check_eq(house.rank_tier, 4, "two dukes for a while")
	HouseRank._settle_rank(house, peers, tick * 2 + HouseRank.HOLD_TICKS)
	check_eq(house.rank_tier, 3, "and not for good")

	# A baronet is not a marquess the day he takes a county.
	var servant := _houses(false)[0]
	servant.rank_tier = 3
	HistoryLog.emit_event(HistoryEvent.EventType.POWER_TRANSFER, SimClock.current_tick, "",
		{"house_rising": true, "reason": "thin_nobility"}, servant.org_id, servant.leader_person_id)
	check_eq(servant.rank_tier, 0, "whoever comes up out of service begins as a baron")


func _check_a_crown_laid_down() -> void:
	SimTestHarness.fresh_world(614)
	var house := _houses()[0]
	house.rank_tier = 0
	house.dignity = 2.1
	house.last_fired_tick[HouseRank.CROWNED] = 100
	house.last_fired_tick[HouseRank.RANKED] = 20
	HouseRank._settle_rank(house, [house] as Array[Organization], 110)
	check_eq(house.rank_tier, 3, "a family that lays down a crown is given the rank it stands at, not the lowest")

	# In the country itself: the season it is no longer the ruler's house, and not
	# while the throne it left is waiting for whoever comes next.
	SimTestHarness.fresh_world(614)
	SimTestHarness.advance(3)
	var tick := SimClock.current_tick + 1
	while Phase.due(HouseRank.royal_house_id(), tick):
		tick += 1
	var crowned := GameState.get_organization(HouseRank.royal_house_id())
	HouseRank.refresh_all(tick - 1, true)
	var realm := _state()
	var king := realm.leader_person_id
	realm.leader_person_id = &""
	HouseRank.refresh_all(tick, true)
	check(int(crowned.last_fired_tick.get(HouseRank.RANKED, -1)) < tick, "an empty throne settles nothing")
	check(not HouseRank.is_royal(crowned), "nobody of it is on the throne")
	check_eq(HouseRank.title_of_house(crowned), HouseRank.ROYAL_TITLE, "and it is not a baron's for want of a title")
	realm.leader_person_id = king
	realm.ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.ELECTED
	HouseRank.refresh_all(tick, true)
	check_eq(int(crowned.last_fired_tick[HouseRank.RANKED]), tick, "a house that has laid its crown down has its title at once")
	check(HouseRank.title_of_house(crowned) in HouseRank.TIER_NAMES, "and is called by it")


func _check_land_is_not_passed_back_and_forth() -> void:
	SimTestHarness.fresh_world(615)
	var tick := SimClock.current_tick + 30 * Y
	var liege := _houses()[0]
	var servant := Retainers.retainers_of(liege.org_id)[0]
	var place: StringName = liege.held_settlement_ids[0]
	liege.held_settlement_ids = [place] as Array[StringName]
	servant.loyalty = 0.0
	servant.power_score = liege.power_score + 10.0
	check(Retainers._try_revolt(servant, tick), "a servant strong and bitter enough takes the county")
	check_eq(servant.held_settlement_ids, [place] as Array[StringName], "and holds it")
	check_eq(liege.liege_house_id, servant.org_id, "the old lord serves the new one")

	# The old lord is now the bitter servant.
	for years: int in [1, 10, 29]:
		liege.loyalty = 0.0
		liege.power_score = servant.power_score + 10.0
		liege.last_fired_tick.erase(&"revolt")
		check(not Retainers._try_revolt(liege, tick + years * Y), "it does not take it back %d years on" % years)
	var town: SettlementState = GameState.world.settlements[place]
	servant.dissolved_tick = tick
	check(Retainers._best_claimant_for(town, [liege] as Array[Organization], {}, tick + 10 * Y) == null,
		"nor come into it by having served there")
	servant.dissolved_tick = -1
	check(Retainers._try_revolt(liege, tick + Retainers.GENERATION), "a generation on, it may")


func _check_a_young_branch_waits() -> void:
	SimTestHarness.fresh_world(616)
	var tick := SimClock.current_tick + 100 * Y
	var liege := _houses()[0]
	var branch := Retainers.retainers_of(liege.org_id)[0]
	branch.founding_tick = tick - Retainers.REVOLT_AGE + 1
	branch.loyalty = 0.0
	branch.power_score = liege.power_score + 10.0
	check(not Retainers._try_revolt(branch, tick), "a house that left its master the other day takes nothing from him")
	var follower := Retainers.retainers_of(liege.org_id)[1]
	follower.liege_house_id = branch.org_id
	check(Retainers._try_revolt(branch, tick), "unless it has servants of its own")
	check(HistoryLog.buffer.back().description.contains(follower.formal_name()), "and the account says who they were")

	SimTestHarness.fresh_world(616)
	liege = _houses()[0]
	branch = Retainers.retainers_of(liege.org_id)[0]
	branch.founding_tick = tick - Retainers.REVOLT_AGE
	branch.loyalty = 0.0
	branch.power_score = liege.power_score + 10.0
	check(Retainers._try_revolt(branch, tick), "or has stood fifteen years")


func _check_an_office_by_right_stays() -> void:
	SimTestHarness.fresh_world(617)
	SimTestHarness.advance(8 * Y)
	var polity := _state()
	var key := "treasurer"
	check(polity.offices.has(key), "the state has a treasurer")
	var house := GameState.get_organization(StringName(polity.offices[key]["house"]))
	Offices._emit(polity, "hereditary", key, &"", SimClock.current_tick, {"house": String(house.org_id)}, "")
	# Brought down to service: far below what a treasurer's house has to be.
	house.standing = Organization.Standing.RETAINER
	house.rank_tier = 0
	house.liege_house_id = _houses()[0].org_id if _houses()[0] != house else _houses()[1].org_id
	Offices._refresh(polity, [key] as Array[String], false, SimClock.current_tick)
	check_eq(StringName(polity.offices[key]["house"]), house.org_id, "a lost county does not cost a family its own office")
	check_eq(StringName(polity.hereditary_offices.get(key, "")), house.org_id, "nor its right to it")

	# Nobody grown to send: somebody sits in for them, and the right waits.
	for p in GameState.house_members(house.org_id):
		p.birth_tick = SimClock.current_tick - Y
	Offices._vacate(polity, key, "unfit", SimClock.current_tick)
	Offices._refresh(polity, [key] as Array[String], false, SimClock.current_tick)
	check(polity.offices.has(key), "the seat is filled")
	check(StringName(polity.offices[key]["house"]) != house.org_id, "by another family")
	check_eq(StringName(polity.hereditary_offices.get(key, "")), house.org_id, "while the right stays where it was")
	var tick := SimClock.current_tick
	Offices._mind_the_right(polity, key, tick)
	Offices._mind_the_right(polity, key, tick + Offices.RIGHT_LAPSES - 1)
	check(polity.hereditary_offices.has(key), "for a generation")
	Offices._mind_the_right(polity, key, tick + Offices.RIGHT_LAPSES)
	check(not polity.hereditary_offices.has(key), "and no longer")


func _check_a_constitution_stands() -> void:
	SimTestHarness.fresh_world(618)
	SimTestHarness.advance(EPOCH)
	var polity := _state()
	polity.last_fired_tick.erase(&"regime_shift")
	polity.last_fired_tick.erase(&"war")
	var tick := SimClock.current_tick
	var now := PolityFormEvaluator.evaluate(polity).form_id
	var others: Array[StringName] = []
	for form in ContentRegistry.polity_forms():
		if form.form_id != now:
			others.append(form.form_id)
	polity.polity_form_id = others[0]
	# What it is called and what it has become are two things until its time is up.
	polity.last_fired_tick[&"form"] = tick
	var holding := PolityFormEvaluator.evaluate(polity).form_id
	if holding == others[0]:
		polity.polity_form_id = others[1]
	var called := polity.polity_form_id
	PolityFormEvaluator.refresh_all(tick + PolityFormEvaluator.FORM_STANDS - 1)
	check_eq(polity.polity_form_id, called, "a country does not change what it is twice in thirty years")
	polity.last_fired_tick[&"regime_shift"] = tick + 5
	PolityFormEvaluator.refresh_all(tick + 6)
	check(polity.polity_form_id != called, "unless its regime has fallen")


func _check_a_character_lasts_a_lifetime() -> void:
	SimTestHarness.fresh_world(619)
	SimTestHarness.advance(20 * Y)
	var house := _houses()[0]
	var head := GameState.get_current_leader(house.org_id)
	var since := head.tenure_in(house.org_id).start_tick
	check(not HouseCharacter._changed_under_this_head(house), "a family that never changed may")
	house.last_fired_tick[&"character"] = since + 1
	check(HouseCharacter._changed_under_this_head(house), "one that changed under this head may not again")
	house.last_fired_tick[&"character"] = since - 1
	check(not HouseCharacter._changed_under_this_head(house), "and under the next it may")


## Half its offices at court and half at the altar: a family like that is whatever it
## already was. It took turns at being both, every twenty years, for five centuries.
func _check_a_character_does_not_waver() -> void:
	SimTestHarness.fresh_world(619)
	SimTestHarness.advance(10 * Y)
	var house := _houses()[0]
	for p in GameState.role_holders_of(house.org_id):
		p.role_history = p.role_history.filter(func(t: RoleTenure) -> bool: return t.org_id == house.org_id)
	var state := _state()
	var temple := GameState.root_of_kind(Organization.OrgKind.RELIGION)
	var writer := GameState.get_current_leader(house.org_id)
	house.last_fired_tick.erase(&"character")
	for held: StringName in [HouseCharacter.NOBLE, HouseCharacter.CLERICAL]:
		house.character_id = held
		_hold_offices(writer, [state, state, state, temple, temple, temple])
		HouseCharacter.refresh_all(SimClock.current_tick)
		check_eq(house.character_id, held, "as many of one as of the other changes nothing")
	house.character_id = HouseCharacter.NOBLE
	_hold_offices(writer, [temple, temple, temple, temple, state])
	HouseCharacter.refresh_all(SimClock.current_tick)
	check_eq(house.character_id, HouseCharacter.CLERICAL, "and what plainly outweighs the rest does")

	# The next time is not a fixed number of years away.
	var waits := {}
	for last in 40:
		house.last_fired_tick[&"character"] = last - 4000
		var tick := last - 4000 + HouseCharacter.REDEFINE_REST
		check(not HouseCharacter._may_change(house, tick - 1), "it stays what it has become a good while")
		while not HouseCharacter._may_change(house, tick):
			tick += 1
		waits[tick - last] = true
	check_gt(float(waits.size()), 15.0, "and how long is different each time")


func _hold_offices(person: NotableIndividual, where: Array[Organization]) -> void:
	person.role_history = person.role_history.slice(0, 1)
	for org in where:
		var t := RoleTenure.new()
		t.org_id = org.org_id
		t.start_tick = person.role_history[0].start_tick
		t.end_tick = t.start_tick + 1
		person.role_history.append(t)


func _check_an_age_has_two_doctrines() -> void:
	SimTestHarness.fresh_world(620)
	SimTestHarness.advance(10 * Y)
	var polity := _state()
	var tick := SimClock.current_tick
	var rng := RngService.stream(&"doctrine")
	for i in Doctrines.MOST_IN_AN_AGE:
		check(Doctrines._is_the_age_open(tick), "there is room for %d" % (i + 1))
		Doctrines._birth(polity, Doctrines._thinker(polity, tick, rng, true), tick, rng, {})
	check(not Doctrines._is_the_age_open(tick + Doctrines.AGE_YEARS * Y - 1), "and not for a third within fifteen years")
	check(Doctrines._is_the_age_open(tick + Doctrines.AGE_YEARS * Y), "after which there is")


## Thinkers, creeds and the judgements of history came in one season of the year for
## the whole world.
func _check_the_year_has_no_day_of_reckoning() -> void:
	SimTestHarness.eventful_world(630, 400 * Y)
	# How many of each a world has seen by now is its own affair.
	while SimClock.current_tick < 800 * Y and [HistoryEvent.EventType.DOCTRINE, HistoryEvent.EventType.GREATNESS].any(
			func(type: int) -> bool: return HistoryLog.backbone.filter(
				func(e: HistoryEvent) -> bool: return e.event_type == type).size() <= 7):
		SimTestHarness.advance(20 * Y)
	var by_season := {HistoryEvent.EventType.DOCTRINE: [0, 0, 0, 0], HistoryEvent.EventType.GREATNESS: [0, 0, 0, 0]}
	for e in HistoryLog.backbone:
		if by_season.has(e.event_type):
			by_season[e.event_type][e.tick % Y] += 1
	for type: int in by_season:
		var counts: Array = by_season[type]
		var total: int = counts.reduce(func(sum: int, n: int) -> int: return sum + n, 0)
		check_gt(float(total), 7.0, "there is something to count")
		check((counts.max() as int) * 4 < total * 3, "no season has them all: %s" % [counts])
	# And still once a year for each: a creed is weighed on its own day.
	var realm := _state()
	var marks := []
	for i in 4 * Y:
		realm.reign_marks["ruler"] = "nobody"
		Greatness._watch_reigns(SimClock.current_tick + i)
		if realm.reign_marks["ruler"] != "nobody":
			marks.append(i)
	check_eq(marks.size(), 4, "a seat is looked at once a year")
	# And not on one day for everybody.
	var seats := GameState.active_organizations().filter(func(org: Organization) -> bool: return Greatness._watched(org))
	var seasons := {}
	for i in Y:
		for org: Organization in seats:
			org.reign_marks["ruler"] = "nobody"
		Greatness._watch_reigns(SimClock.current_tick + i)
		seasons[i] = seats.filter(func(org: Organization) -> bool: return org.reign_marks["ruler"] != "nobody").size()
	check_eq(seasons.values().reduce(func(sum: int, n: int) -> int: return sum + n, 0), seats.size(), "each of them once")
	check((seasons.values().max() as int) < seats.size(), "and not all in one season: %s" % seasons)


func _check_a_crown_raises_too() -> void:
	SimTestHarness.fresh_world(621)
	var royal := GameState.get_organization(HouseRank.royal_house_id())
	check(royal != null, "there is a crown")
	var peers := _houses()
	for house in peers:
		royal.house_relations[house.org_id] = -0.2
	royal.house_relations[peers[0].org_id] = -0.9
	royal.house_relations[peers[1].org_id] = -0.8
	royal.house_relations[peers[2].org_id] = 0.02
	var tick := SimClock.current_tick
	Honours._crown_honours_for(royal, &"", tick)
	check(peers[0].honour < 0.0, "it answers its worst enemy")
	Honours._crown_honours_for(royal, &"", tick + Honours.CROWN_INTERVAL)
	check_gt(peers[2].honour, 0.0, "then confirms whoever is not against it, though it has another enemy")
	check_eq(peers[1].honour, 0.0, "who waits")
	Honours._crown_honours_for(royal, &"", tick + 2 * Honours.CROWN_INTERVAL)
	check(peers[1].honour < 0.0, "for the time after")


func _check_misrule_is_felt() -> void:
	SimTestHarness.fresh_world(622)
	var polity := _state()
	polity.legitimacy = RegimeShift.MISRULE_FROM
	check_eq(RegimeShift.misrule_of(polity), 0.0, "a state still believed in rules a calm country")
	polity.legitimacy = 0.05
	var felt := RegimeShift.misrule_of(polity)
	check_gt(felt, Incidents.SEIZURE_UNREST, "one nobody believes in at all rules one that would open its gates")
	check_gt(SimConfig.HARDSHIP_CEILING, felt, "though it takes something more to bring it to its feet")
	SimTestHarness.advance(1)
	var calm: float = GameState.world.global_unrest
	for i in 40:
		polity.legitimacy = 0.05
		SimTestHarness.advance(1)
	check_gt(GameState.world.global_unrest, calm + 0.3, "and the towns under it come to feel it")
	# Whatever else is wrong is felt as well, not hidden behind it.
	for i in 40:
		_state().legitimacy = 0.05
		for id: StringName in GameState.world.settlements:
			GameState.world.settlements[id].food_stock = 0.0
		GameState.world.global_harvest_modifier = 0.3
		SimTestHarness.advance(1)
	check_gt(GameState.world.global_unrest, felt + 0.08, "hunger under a bad rule is worse than either")


## What reads as ripe and unbarred is what happens at the next asking.
func _check_a_ripe_rupture_comes() -> void:
	SimTestHarness.fresh_world(623)
	SimTestHarness.advance(EPOCH * 3)
	for p: Dictionary in Incidents.pressures():
		check(float(p["ready"]) < 1.0 and p["barred"] == "",
			"a country founded the other day waits on something happening, not on a date: %s" % p["state"])
	for id: StringName in GameState.world.settlements:
		GameState.world.settlements[id].unrest = 0.95
	_state().ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.HEREDITARY
	SimClock.current_tick += 1
	while not Phase.due(&"ruptures", SimClock.current_tick, Incidents.CHECK_INTERVAL):
		SimClock.current_tick += 1
	var ripe := &""
	var said := []
	for p: Dictionary in Incidents.pressures():
		said.append(p["state"])
		if float(p["ready"]) >= 1.0 and p["barred"] == "":
			ripe = p["kind"]
			break
	check_eq(ripe, Incidents.KIND_UPRISING, "a country on fire is ripe for a rising: %s" % [said])
	Incidents.consider_all(SimClock.current_tick)
	check_eq(Incidents.last_tick(ripe), SimClock.current_tick, "and it rises")
	for p: Dictionary in Incidents.pressures():
		check(String(p["barred"]) != "", "and after it %s is said to be barred" % p["label"])


## Ids are dealt in the same order in every world, so what is told from an id alone
## falls in the same season in all of them.
func _check_no_two_worlds_share_a_calendar() -> void:
	var calendars := {}
	var waits := {}
	for world_seed in range(41, 51):
		SimTestHarness.fresh_world(world_seed)
		var ledger := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
		ledger.last_fired_tick[Incidents._key(Incidents.KIND_UPRISING)] = 120
		ledger.last_fired_tick[&"regime_shift"] = 120
		var house := _houses()[0]
		house.last_fired_tick[HouseRank.RANKED] = 120
		house.last_fired_tick[&"character"] = -400
		var character := HouseCharacter.REDEFINE_REST - 400
		while not HouseCharacter._may_change(house, character):
			character += 1
		var mine := {"a rupture": Incidents.rest_over(), "one of the same kind": Incidents.open_again(Incidents.KIND_UPRISING),
			"a rise": HouseRank.may_rise_from(house), "an overturn": RegimeShift.open_again(ledger), "a change of character": character}
		for what: String in mine:
			(waits.get_or_add(what, {}) as Dictionary)[mine[what]] = true
		var turn := 0
		while not Phase.due(house.org_id, turn):
			turn += 1
		calendars[turn] = true
		var due := GameState.houses_due(turn)
		check(due.has(house) and due.all(func(h: Organization) -> bool: return Phase.due(h.org_id, turn)),
			"the houses of a season are those whose season it is")
	check_eq(calendars.size(), EPOCH, "ten seeds side by side reckon a house in ten different seasons")
	for what: String in waits:
		check_gt(float((waits[what] as Dictionary).size()), 7.0, "and wait for %s each its own time" % what)


## In a hard age something is always ripe, and what comes next comes when the last has
## been rested from: not every thirty years.
func _check_a_rest_has_no_fixed_length() -> void:
	SimTestHarness.fresh_world(625)
	var ledger := GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM)
	var rests := {}
	for past in 40:
		var tick := 1000 + 37 * past
		ledger.last_fired_tick[Incidents._key(Incidents.KIND_UPRISING)] = tick
		var rest := Incidents.rest_over() - tick
		check(rest <= Incidents.GLOBAL_COOLDOWN and rest > Incidents.GLOBAL_COOLDOWN - Incidents.GLOBAL_COOLDOWN_SPREAD,
			"a country rests a generation from a rupture (%d seasons)" % rest)
		var like := Incidents.open_again(Incidents.KIND_UPRISING) - tick
		check(like > rest and like > Incidents.KIND_COOLDOWN - Incidents.KIND_COOLDOWN_SPREAD and like <= Incidents.KIND_COOLDOWN,
			"and longer from another like it (%d seasons)" % like)
		rests[int(rest / Y)] = true
	check_gt(float(rests.size()), 12.0, "a long one or a short one")
	# What is foretold goes by the same calendar as what happens.
	SimClock.current_tick = 1000 + 37 * 39 + 4
	var left := Incidents.open_again(Incidents.KIND_UPRISING) - SimClock.current_tick
	check_eq(ProphecyBook._barred_years({"kind": ProphecyBook.INCIDENT, "target": String(Incidents.KIND_UPRISING)},
		SimClock.current_tick), ceili(float(left) / Y), "the oracle counts the years the 事件 page does")
	var realm := _state()
	realm.last_fired_tick[&"regime_shift"] = SimClock.current_tick
	check_eq(ProphecyBook._settled_years(SimClock.current_tick),
		ceili(float(RegimeShift.open_again(realm) - SimClock.current_tick) / Y), "and for a regime the same")
	# Ripe but resting is no omen.
	for id: StringName in GameState.world.settlements:
		GameState.world.settlements[id].unrest = 0.95
	check(not Portents.current(SimClock.current_tick, 100).any(func(item: Dictionary) -> bool: return item.has("rupture")),
		"and nothing that is barred is an omen")
	var shell: GDScript = load("res://ui/main/observation_shell.gd")
	check(not shell._is_a_rupture_near(), "or lights the mark on the 事件 tab")
	SimClock.current_tick = Incidents.open_again(Incidents.KIND_UPRISING)
	realm.ideology.legitimacy_basis = PoliticalSystemAxes.LegitimacyBasis.HEREDITARY
	check(shell._is_a_rupture_near(), "which it does once it could come")


## A dead house's ground does not lie about until somebody's turn comes, and its people
## no longer than that.
func _check_what_a_house_leaves() -> void:
	SimTestHarness.fresh_world(626)
	SimTestHarness.advance(7)
	var lord: Organization = null
	for house in _houses():
		if not house.held_settlement_ids.is_empty():
			lord = house
	var place: StringName = lord.held_settlement_ids[0]
	var served := Retainers.retainers_of(lord.org_id)
	for p in GameState.house_members(lord.org_id):
		HistoryLog.emit_event(HistoryEvent.EventType.DEATH, SimClock.current_tick, "", {}, lord.org_id, p.person_id)
	# Bitter and strong enough to turn on anybody the day they come to him.
	for house in served:
		house.loyalty = 0.0
	SimTestHarness.advance(2)
	check(not lord.is_active(), "the house is gone")
	var heir := GameState.get_organization(GameState.world.settlements[place].ruling_house_id)
	check(heir != null and heir.is_active(), "its county has a lord the season after")
	SimTestHarness.advance(EPOCH)
	for house in served:
		var master := GameState.get_organization(house.liege_house_id)
		check(house.standing != Organization.Standing.RETAINER or (master != null and master.is_active()),
			"and whoever served it serves somebody within one round")

	# Land nobody claims goes to a great house, but not back to one that lost it.
	var town: SettlementState = GameState.world.settlements[place]
	var great: Array[Organization] = _houses()
	town.ruling_house_id = lord.org_id
	RegionalStanding._verify_ruling_house(town, SimClock.current_tick)
	var first := GameState.get_organization(town.ruling_house_id)
	GameState._note_lost_land(first, place, SimClock.current_tick)
	town.ruling_house_id = lord.org_id
	RegionalStanding._verify_ruling_house(town, SimClock.current_tick + 20 * Y)
	check(town.ruling_house_id != first.org_id, "a town does not come home by default within a generation")
	check_gt(float(great.size()), 1.0, "where there is another to take it")


## All the families of the first day went up together thirty years on, and again
## thirty years after that.
func _check_titles_do_not_climb_in_step() -> void:
	SimTestHarness.fresh_world(627)
	var years := {}
	for house in _houses():
		years[int(HouseRank.may_rise_from(house) / Y)] = true
	check_gt(float(years.size()), 4.0, "each family's next step is years from the others': %s" % [years.keys()])


## A faith wide enough, a world divided enough and nobody to cut off: that is not
## nearly a ban, however long it lasts, and the mark on 事件 stays dark.
func _check_what_is_there_or_is_not() -> void:
	SimTestHarness.fresh_world(628)
	SimTestHarness.advance(3)
	var shell: GDScript = load("res://ui/main/observation_shell.gd")
	var root := Religion.root()
	var faith := Organization.from_dict(JSON.parse_string(JSON.stringify(root.to_dict())))
	faith.org_id = &"org_new_faith"
	faith.parent_org_id = root.org_id
	faith.archetype_id = &"harvest_cult"
	faith.display_name = "豊穣教"
	faith.power_score = 200.0
	GameState.organizations[faith.org_id] = faith
	var ids := GameState.world.settlements.keys()
	var crown := GameState.get_organization(HouseRank.royal_house_id())
	var towns := 0
	for id: StringName in ids:
		var s: SettlementState = GameState.world.settlements[id]
		s.unrest = 0.0
		s.religion_id = root.org_id
		var lord := GameState.get_organization(s.ruling_house_id)
		if towns < 4 and lord != crown:
			s.religion_id = faith.org_id
			towns += 1
	for house in GameState.organizations_of_kind(Organization.OrgKind.HOUSE):
		house.faith_id = faith.org_id
	Religion._settle_followings([root, faith] as Array[Organization])
	faith.leader_person_id = &""
	check(float(_ban()["ready"]) <= Incidents.LACKING and not Incidents._try_excommunication(SimClock.current_tick),
		"a faith nobody speaks for bans nobody: %s" % _ban()["state"])
	check(Incidents._faith_that_speaks() == faith and String(_ban()["missing"]).contains("座が空いている"),
		"though it is still the faith that would")
	faith.leader_person_id = _houses()[0].leader_person_id
	var seat := RoleTenure.new()
	seat.org_id = faith.org_id
	seat.start_tick = faith.founding_tick
	GameState.get_person(faith.leader_person_id).role_history.append(seat)
	check(float(_ban()["ready"]) <= Incidents.LACKING and String(_ban()["missing"]).contains("開祖の代"),
		"nor one still led by whoever had the revelation: %s" % _ban()["state"])
	seat.start_tick += 1
	var said := _ban()
	check(float(said["ready"]) <= Incidents.LACKING and String(said["missing"]).contains("大家がいない"),
		"with nobody to cut off it is not half there: %s" % said["state"])
	check(not shell._is_a_rupture_near(), "and lights no mark")
	check(not Incidents._try_excommunication(SimClock.current_tick), "nor happens")
	# The crown rules the faithful with the whole country, whose lands they are or not.
	crown.faith_id = root.org_id
	crown.honour = 0.0
	said = _ban()
	check(float(said["ready"]) >= 1.0 and String(said["state"]).contains(crown.formal_name()),
		"a king of another faith is somebody to cut off: %s" % said["state"])
	check(shell._is_a_rupture_near(), "and then the mark is lit")
	# Another faith with a pulpit of its own, and the bar is higher: also in the season
	# its prelate dies and the next is not named yet.
	var other := Organization.from_dict(JSON.parse_string(JSON.stringify(faith.to_dict())))
	other.org_id = &"org_other_faith"
	GameState.organizations[other.org_id] = other
	var rest_of_it: Array[SettlementState] = []
	for s: SettlementState in GameState.world.settlements.values():
		if s.religion_id == root.org_id and rest_of_it.size() < 3:
			rest_of_it.append(s)
	for s in rest_of_it:
		s.religion_id = other.org_id
	check(float(_ban()["ready"]) < 1.0, "a faith among others needs most of them: %s" % _ban()["state"])
	other.leader_person_id = &""
	check(float(_ban()["ready"]) < 1.0 and not Incidents._try_excommunication(SimClock.current_tick),
		"and an empty seat across the road does not lower that: %s" % _ban()["state"])
	for s in rest_of_it:
		s.religion_id = root.org_id
	GameState.organizations.erase(other.org_id)
	# A town short of enough.
	var towns_of_it := GameState.world.settlements.values().filter(
		func(s: SettlementState) -> bool: return s.religion_id == faith.org_id)
	for s: SettlementState in towns_of_it.slice(1):
		s.religion_id = root.org_id
	said = _ban()
	check(float(said["ready"]) <= Incidents.LACKING and String(said["missing"]).contains("が届くのは"),
		"a faith a town short may stay so for ages: %s" % said["state"])
	check(not shell._is_a_rupture_near(), "and lights no mark")
	check(Incidents.LACKING < Portents.PRESSURE_FLOOR and not Portents.current(SimClock.current_tick, 99).any(
		func(item: Dictionary) -> bool: return item.get("rupture", &"") == Incidents.KIND_EXCOMMUNICATION),
		"nor stands among the omens")
	check(not Incidents._try_excommunication(SimClock.current_tick), "and one town's preacher bans nobody")
	for s: SettlementState in towns_of_it:
		s.religion_id = faith.org_id
	check(Incidents._try_excommunication(SimClock.current_tick), "and it happens")
	for s: SettlementState in GameState.world.settlements.values():
		check_eq(s.unrest > 0.0, s.religion_id == faith.org_id, "%s rises if it prays with the faith, and only then" % s.display_name)
	# Restored to honour, and past every rest, it is not struck off again.
	crown.honour = 0.0
	GameState.root_of_kind(Organization.OrgKind.POLITICAL_SYSTEM).last_fired_tick.erase(Incidents._key(Incidents.KIND_EXCOMMUNICATION))
	check(Incidents._to_be_cut_out(faith) != crown and not Incidents._try_excommunication(SimClock.current_tick),
		"nobody is cut off by one faith twice")


func _ban() -> Dictionary:
	for p: Dictionary in Incidents.pressures():
		if p["kind"] == Incidents.KIND_EXCOMMUNICATION:
			return p
	return {}
