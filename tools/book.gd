extends Node

## Writes a world's book out as text, for somebody to read. This is how the prose
## of game/era_book.gd and game/world_book.gd was judged.
##
##   godot --headless --path . res://tools/Book.tscn -- --seed=42 --years=600
##
## The world is the test harness's eventful one; --quiet leaves it alone.
## --keep=N saves the world to slot N once it has been run, and opens it from
## there the next time, so that a change of wording can be read in seconds.
## --eras writes only the chapters of the 時代 screen; --turns adds every turning
## point under its chapter, to see what a chapter passed over. --time says how
## long the book took and how its work was divided.

var _args := {"seed": 42, "years": 600, "keep": -1}


func _ready() -> void:
	var flags := OS.get_cmdline_user_args()
	for arg in flags:
		var parts := arg.trim_prefix("--").split("=")
		if parts.size() == 2:
			_args[parts[0]] = int(parts[1])
	ContentRegistry.ensure_loaded()
	_live(flags.has("--quiet"))
	if flags.has("--eras") or flags.has("--turns"):
		_eras(flags.has("--turns"))
	else:
		await _book(flags.has("--time"))
	get_tree().quit()


## Written frame by frame by the reader itself, so that laying out its pages is
## counted with the writing.
func _book(timed: bool) -> void:
	# The register of people is made by the first screen or season after a load,
	# long before anybody could have opened a book.
	GameState.living_count()
	var host := Control.new()
	host.size = Vector2(720, 1300)
	add_child(host)
	var reader := BookReader.open(host)
	reader.set_process(false)
	var book := reader.book
	var started := Time.get_ticks_usec()
	var frames := 0
	var longest := 0
	var longest_at := 0
	var over := 0
	var said := ""
	while not book.is_finished() or not reader._to_lay.is_empty():
		var before := _worked()
		reader._process(0.0)
		var took := _worked() - before
		frames += 1
		if took > longest:
			longest = took
			longest_at = frames
		over += 1 if took > SimClock.FRAME_BUDGET_USEC else 0
		if frames % 8 == 1:
			said += " %d" % int(book.progress() * 100.0)
		await get_tree().process_frame
	var text := book.to_text()
	if not timed:
		print(text)
	else:
		print("進み具合%s" % said)
	print("%d件の記録から%d字、%.0fms、%d齣。一齣の最長%.1fms（%d齣目。%d齣が%dmsを超えた）、一手の最長%.1fms（%s）" % [HistoryLog.buffer.size(),
		text.length(), (Time.get_ticks_usec() - started) / 1000.0, frames, longest / 1000.0, longest_at, over,
		SimClock.FRAME_BUDGET_USEC / 1000, book.longest_usec / 1000.0, book.longest_was])
	for section in book.sections:
		print("  %5d字　%s" % [WorldBook.length_of(section), section["title"]])


## Microseconds this thread has worked, where the system counts them, so that what
## else the machine is doing is not taken for ours; otherwise the time of day.
static func _worked() -> int:
	var count := FileAccess.open("/proc/thread-self/schedstat", FileAccess.READ) if OS.has_feature("linux") else null
	return int(count.get_line().get_slice(" ", 0).to_int() / 1000) if count != null else Time.get_ticks_usec()


func _live(quiet: bool) -> void:
	var slot: int = _args["keep"]
	if slot >= 0 and SaveManager.has_save(slot) and SaveManager.load_game(slot):
		return
	var ticks: int = _args["years"] * SimConfig.TICKS_PER_YEAR
	if quiet:
		SimTestHarness.fresh_world(_args["seed"])
		SimTestHarness.advance(ticks)
	else:
		SimTestHarness.eventful_world(_args["seed"], ticks)
	if slot >= 0:
		SaveManager.save_game(slot)


func _eras(turns: bool) -> void:
	var chapters := EraBook.chapters()
	chapters.reverse()
	for c: Dictionary in chapters:
		print("\n第%d章　%s　（%d〜%d年）" % [c["number"], c["title"], c["start_year"], c["end_year"]])
		print("  〔%s〕" % c["gist"])
		for line: String in c["lines"]:
			print("  %s" % line)
		for e: HistoryEvent in c["moments"]:
			print("    ◦ %s　%s" % [ChronicleText.year(e.tick), EraTale.brief(e)])
		if not turns:
			continue
		for e in HistoryLog.buffer:
			if int(e.tick / EraBook.CHAPTER_TICKS) == int(c["index"]) and ChroniclePage.is_turning(e):
				var news := ChroniclePage.news_of(e)
				print("      - %s w%d %s [%s] %s ⇐ %s" % [ChronicleText.year(e.tick), news["weight"], news["label"],
					EventNames.of_event(e), e.description, ", ".join(CauseThread.causes(e).map(
						func(l: Dictionary) -> String: return "%s:%s" % [l["event"].tick / 4, l["why"]]))])
