extends Node

## Drives simulation time from wall-clock seconds, independent of frame rate.
##
## Uses _process with its own accumulator rather than _physics_process, and
## never touches get_tree().paused — so a paused world still has a fully
## interactive UI, which matters in a game where pausing is how you read the
## chronicle and the family trees.

var seconds_per_tick: float = SimConfig.DEFAULT_SECONDS_PER_TICK
var time_scale: float = 0.0        # 0 = paused
var current_tick: int = 0
var running: bool = false

## Running ahead to the next thing worth stopping for (see begin_seek).
var seeking: bool = false
## What the seek under way is looking for. The clock does not know what the
## names mean; whoever listens to the events does, and calls end_seek.
var seek_target: StringName = &""
## The tick the seek under way began at.
var seek_from_tick: int = 0
## The tick it gives up at.
var seek_limit_tick: int = 0

var _accumulator: float = 0.0
## Asked for in the middle of a tick, and answered once that tick is whole.
var _seek_stop: String = ""
var _in_tick: bool = false

const SPEED_STEPS: Array[float] = [0.0, 1.0, 2.0, 4.0]
## Wall time one frame may spend on ticks. A tick cannot be split, so a frame
## always runs at least the one that is due and stops at the first that ends
## past this; what is still owed waits for the next frame, and input is read in
## between.
const FRAME_BUDGET_USEC := 12000
## The season of each ten in which the houses' feelings and everybody's ideals move.
const RELATIONS_AT := 3
const DRIFT_AT := 7
## A century: the longest a seek runs before saying that nothing happened.
const SEEK_MAX_TICKS := 100 * SimConfig.TICKS_PER_YEAR


func _process(delta: float) -> void:
	if not running:
		return
	if seeking:
		_seek_on()
		return
	if time_scale <= 0.0:
		return
	# Too far behind to catch up, the backlog is dropped rather than compounded.
	_accumulator = minf(_accumulator + delta * time_scale,
		seconds_per_tick * SimConfig.MAX_TICKS_PER_FRAME)
	var until := Time.get_ticks_usec() + FRAME_BUDGET_USEC
	while _accumulator >= seconds_per_tick:
		_accumulator -= seconds_per_tick
		_advance_one_tick()
		if Time.get_ticks_usec() >= until:
			break


# ------------------------------------------------------------ running ahead

## Runs the world as fast as the frame budget allows until somebody calls
## end_seek — because what `target` names has happened, or because the reader
## touched the screen — or until `max_ticks` have passed. The same ticks in the
## same order as any other play; only the waiting between them is left out.
##
## The ordinary clock is stopped first and stays stopped afterwards, so the
## world waits at the season the seek ended on.
func begin_seek(target: StringName, max_ticks: int = SEEK_MAX_TICKS) -> void:
	if not running or max_ticks <= 0:
		return
	if seeking:
		seek_target = target
		return
	set_time_scale(0.0)
	seeking = true
	seek_target = target
	seek_from_tick = current_tick
	seek_limit_tick = current_tick + max_ticks
	_seek_stop = ""
	EventBus.seek_changed.emit(true, "")


## Ends the seek under way. Called from inside a tick (the news that ends a
## seek arrives while the season is still being worked out), it takes effect
## when that tick is complete: no seek ever leaves half a season behind.
## `reason` is "found", "limit", "cancelled", "app_paused" or "reset".
func end_seek(reason: String) -> void:
	if not seeking:
		return
	if _in_tick:
		if _seek_stop.is_empty():
			_seek_stop = reason
		return
	seeking = false
	_seek_stop = ""
	_accumulator = 0.0
	EventBus.seek_changed.emit(false, reason)


func _seek_on() -> void:
	var until := Time.get_ticks_usec() + FRAME_BUDGET_USEC
	while seeking:
		_in_tick = true
		_advance_one_tick()
		_in_tick = false
		if not _seek_stop.is_empty():
			end_seek(_seek_stop)
		elif current_tick >= seek_limit_tick:
			end_seek("limit")
		if Time.get_ticks_usec() >= until:
			break


func _advance_one_tick() -> void:
	current_tick += 1
	GameState.step_resources(current_tick)
	Demography.step(current_tick)
	# The seats beside each head of state, each once a year, before the standings
	# they feed are read.
	Offices.step(current_tick)
	# Standing decides the rest, in the order the answers depend on each other: what
	# each family's name is worth, which guild matters where, who stands behind whom
	# and how that divides the chamber, whether the chamber is now strong enough to
	# overturn the regime, and what form of government the whole arrangement adds up
	# to afterwards. Each house, town and state goes through all of it once in ten
	# seasons, in a season of its own (see Phase): the country as a whole is always
	# partly reckoned, and never all at once.
	PowerCalculator.recalculate_all(current_tick, true)
	Religion.refresh_all(current_tick, true)
	HouseRank.refresh_all(current_tick, true)
	# Before the land is reassigned, not after: a county whose family has died
	# out is first claim of the households that were serving there, and only
	# what nobody claims falls to whichever great house is nearest. The other
	# order funnels every vacancy to the strongest survivor until one family
	# holds the entire country and the nobility is a single name.
	Retainers.refresh_all(current_tick, true)
	RegionalStanding.refresh_all(current_tick, true)
	SocialTies.refresh_all(current_tick, true)
	RegimeShift.consider_all(current_tick, true)
	PolityFormEvaluator.refresh_all(current_tick, true)
	# How the great families feel about each other and which way everybody's ideals
	# are drifting are read off the whole country in one pass, and neither writes a
	# line; so they are still done together, in seasons apart.
	if current_tick % SimConfig.POWER_RECALC_EPOCH_TICKS == RELATIONS_AT:
		HouseRelations.refresh_all(current_tick)
	if current_tick % SimConfig.IDEOLOGY_DRIFT_EPOCH_TICKS == DRIFT_AT:
		PoliticalSystemGenerator.drift_all(current_tick)
	# Precedence is granted last, once the standings it responds to are
	# current: the crown answers this season's friends and enemies, not the
	# ones it had before the chamber moved.
	Honours.consider_all(current_tick)
	HouseCharacter.refresh_all(current_tick, true)
	if current_tick % SimConfig.POWER_RECALC_EPOCH_TICKS == 0:
		EventBus.power_recalculated.emit(current_tick)
	# Ruptures are considered after everything that could have caused one has been
	# read for this season, and before the rules that react to the world it leaves.
	Incidents.consider_all(current_tick)
	# A war runs a campaign a year, once the season's ruptures are settled.
	CivilWar.step(current_tick)
	# Quarrels at court move a season on, and once a year a new one may start.
	Intrigue.step(current_tick)
	# Each in its own season of the year, thinkers write, states take up creeds or
	# let them go.
	Doctrines.step(current_tick)
	# And somebody answers the weather, or nobody does.
	Deeds.step(current_tick)
	# And history weighs who is to be remembered.
	Greatness.step(current_tick)
	HousePartition.step(current_tick)
	# Whoever lost its last member this season, by whatever cause, ends with it.
	PowerCalculator.end_the_empty(current_tick)
	RulesEngine.evaluate_tick(current_tick)
	# Last of all, and deciding nothing: how the world stands is noted down.
	Annals.step(current_tick)
	EventBus.tick_advanced.emit(current_tick)


## Fast-forwards without waiting for real time. Used by the headless invariant
## suite and the debug panel; never by normal play.
func advance_n_ticks_instant(n: int) -> void:
	for i in n:
		_advance_one_tick()


func set_time_scale(scale: float) -> void:
	# Taking hold of the clock is an answer to a seek like any other touch.
	end_seek("cancelled")
	time_scale = maxf(0.0, scale)
	_accumulator = 0.0
	EventBus.speed_changed.emit(time_scale)


func toggle_pause() -> void:
	set_time_scale(0.0 if time_scale > 0.0 else 1.0)


func is_paused() -> bool:
	return time_scale <= 0.0


func start(at_tick: int = 0) -> void:
	end_seek("reset")
	current_tick = at_tick
	_accumulator = 0.0
	running = true


func stop() -> void:
	end_seek("reset")
	running = false
	time_scale = 0.0


func year() -> int:
	return int(current_tick / SimConfig.TICKS_PER_YEAR)


## Formats a tick as an in-world date for the chronicle.
func format_tick(tick: int) -> String:
	var seasons := ["春", "夏", "秋", "冬"]
	return ChronicleText.year(tick) + seasons[posmod(tick, SimConfig.TICKS_PER_YEAR)]


func _notification(what: int) -> void:
	match what:
		# Android can kill a backgrounded app without any graceful-quit signal, so
		# the pause notification is the last reliable moment to persist progress.
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST:
			# A world left running ahead would be saved mid-flight and come back
			# still running; it is stopped where it stands first.
			end_seek("app_paused")
			if running:
				SaveManager.autosave()
		NOTIFICATION_APPLICATION_RESUMED:
			# The world does not run while the app is backgrounded. Clearing the
			# accumulator stops the time spent away from arriving as a burst of
			# ticks the moment the player comes back.
			_accumulator = 0.0
