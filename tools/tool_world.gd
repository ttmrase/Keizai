class_name ToolWorld
extends RefCounted

## The world one of the reading tools (Book, Farewells, Lives) is to read:
##   --seed=N --years=N     which, and how far on
##   --quiet                left alone; otherwise the test harness's eventful one
##   --mode=monsters        monsters at 2.2 from the first day, and nothing else: the
##                          world with the most deeds in it
##   --keep=N               saved to slot N once it has been run, and opened from there
##                          the next time, so that a change of wording is read in seconds


const ANNALS := "user://tool_annals.cfg"


## Worlds made by a tool unlock feats like any other; they go in a record of their
## own, blank each time, never the player's. For every tool that makes a world.
static func keep_own_annals() -> void:
	Oracle.use_annals(ANNALS)
	DirAccess.remove_absolute(ANNALS)


static func live(args: Dictionary, flags: PackedStringArray) -> void:
	keep_own_annals()
	ContentRegistry.ensure_loaded()
	var slot := int(args.get("keep", -1))
	if slot >= 0 and SaveManager.has_save(slot) and SaveManager.load_game(slot):
		return
	var ticks := int(args["years"]) * SimConfig.TICKS_PER_YEAR
	if flags.has("--quiet"):
		SimTestHarness.fresh_world(args["seed"])
		SimTestHarness.advance(ticks)
	elif flags.has("--mode=monsters"):
		SimTestHarness.fresh_world(args["seed"])
		GodPowerAPI.set_monster_spawn_rate(2.2)
		SimTestHarness.advance(ticks)
	else:
		SimTestHarness.eventful_world(args["seed"], ticks)
	if slot >= 0:
		SaveManager.save_game(slot)
