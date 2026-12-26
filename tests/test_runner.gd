extends Node

## Headless entry point for the invariant suite.
##
##   godot --headless --path . res://tests/TestRunner.tscn
##
## Exits non-zero if anything fails, so it works as a CI gate.

const SPEC_DIR := "res://tests/specs"


const TEST_ANNALS := "user://annals_test.cfg"


## A script error inside an awaited helper stops that helper and lets the spec
## carry on to finish(), so whatever it had yet to check would pass for checked.
## Every script error while a spec runs is therefore a failure of that spec.
class ScriptErrors extends Logger:
	var said: Array[String] = []

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ErrorType.ERROR_TYPE_SCRIPT:
			said.append("%s:%d %s" % [file, line, rationale if not rationale.is_empty() else code])


func _ready() -> void:
	# Worlds made here unlock feats like any other; they go in a record of their
	# own, never the player's.
	Oracle.use_annals(TEST_ANNALS)
	DirAccess.remove_absolute(TEST_ANNALS)
	var start := Time.get_ticks_msec()
	var total_checks := 0
	var failed_specs := 0
	var all_failures: Array[String] = []

	var paths := _spec_paths()
	if paths.is_empty():
		push_error("test_runner: no specs found under %s" % SPEC_DIR)
		get_tree().quit(1)
		return

	# Running one spec at a time matters once the suite takes twenty minutes:
	#   godot --headless --path . res://tests/TestRunner.tscn -- --spec=houses
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--spec="):
			only = arg.split("=")[1]
	if not only.is_empty():
		var filtered: Array[String] = []
		for path in paths:
			if path.get_file() == "test_%s.gd" % only:
				filtered.append(path)
		paths = filtered
		if paths.is_empty():
			print("  FAIL  %-34s there is no such spec" % only)
			get_tree().quit(1)
			return

	var errors := ScriptErrors.new()
	OS.add_logger(errors)
	print("running %d specs" % paths.size())
	for path in paths:
		errors.said.clear()
		var script: GDScript = load(path)
		# One that does not parse loads all the same, as a script nothing can be made of.
		if script == null or not script.can_instantiate():
			print("  FAIL  %-34s does not load" % path.get_file().get_basename())
			all_failures.append("%s: failed to load" % path)
			failed_specs += 1
			continue
		var spec: Spec = script.new()
		spec.run()
		await spec.run_in_tree(self)
		total_checks += spec.checks
		if not spec.completed:
			spec.failures.append("spec did not reach finish() — it aborted partway through")
		for error: String in errors.said.slice(0, 8):
			var line := "script error: %s" % error
			if not spec.failures.has(line):
				spec.failures.append(line)
		if spec.failures.is_empty():
			print("  PASS  %-34s %d checks" % [spec.spec_name(), spec.checks])
		else:
			failed_specs += 1
			print("  FAIL  %-34s %d checks, %d failures"
				% [spec.spec_name(), spec.checks, spec.failures.size()])
			for f in spec.failures:
				print("          - %s" % f)
				all_failures.append("%s: %s" % [spec.spec_name(), f])

	var elapsed := Time.get_ticks_msec() - start
	print("\n%d checks in %d specs, %d failing specs (%.1fs)"
		% [total_checks, paths.size(), failed_specs, elapsed / 1000.0])
	DirAccess.remove_absolute(TEST_ANNALS)
	get_tree().quit(1 if failed_specs > 0 else 0)


func _spec_paths() -> Array[String]:
	var out: Array[String] = []
	var dir := DirAccess.open(SPEC_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not dir.current_is_dir():
			var clean := name.trim_suffix(".remap")
			if clean.ends_with(".gd"):
				out.append(SPEC_DIR.path_join(clean))
		name = dir.get_next()
	dir.list_dir_end()
	out.sort()
	return out
