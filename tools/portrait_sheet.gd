extends Control

## A contact sheet of portraits, for looking at the drawing without the game:
## two real families of a generated world over three generations, every
## headgear, the ages of a life, and a crowd of strangers — at the sizes the
## screens use.
##
##   xvfb-run -a --server-args="-screen 0 1500x2300x24" godot --path . \
##     --resolution 1500x2300 res://tools/PortraitSheet.tscn -- --out=/tmp/sheet.png
##
## --slot=N reads a saved world instead of making one; --seed and --ticks say
## which to make; --page=1 draws the strangers and a closer look instead.

const SIZES: Array[float] = [31.0, 50.0, 72.0, 160.0]
const GEARS: Array[StringName] = [&"", &"crown", &"circlet", &"mitre", &"helm", &"cap"]
const AGES: Array[int] = [5, 16, 30, 50, 75]

var _out := "/tmp/portrait_sheet.png"
var _page := 0
var _families: Array = []


func _ready() -> void:
	var slot := -1
	var world_seed := 41
	var ticks := 1600
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out = arg.split("=")[1]
		elif arg.begins_with("--slot="):
			slot = int(arg.split("=")[1])
		elif arg.begins_with("--seed="):
			world_seed = int(arg.split("=")[1])
		elif arg.begins_with("--ticks="):
			ticks = int(arg.split("=")[1])
		elif arg.begins_with("--page="):
			_page = int(arg.split("=")[1])
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	ContentRegistry.ensure_loaded()
	ToolWorld.keep_own_annals()
	if slot < 0 or not SaveManager.load_game(slot):
		WorldGenerator.generate(world_seed)
		SimClock.start(0)
		SimClock.advance_n_ticks_instant(ticks)
	SimClock.set_time_scale(0.0)
	_families = _two_families()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	queue_redraw()
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_out)
	print("%s  (%d portraits made, %d shapes spoiled)" % [_out, Portrait.built, Portrait.spoiled])
	get_tree().quit(0)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Palette.PANEL)
	if _page == 0:
		_draw_families()
		_draw_gear()
		_draw_ages()
	else:
		_draw_strangers()


func _label(at: Vector2, text: String, points := 15, colour := Palette.TEXT_MUTED) -> void:
	draw_string(get_theme_default_font(), at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, colour)


## Three generations of two families, side by side: a couple, their children
## with one child's spouse, and that child's children — everybody at thirty-five
## or whatever they lived to, so it is the features that are compared.
func _draw_families() -> void:
	for side in _families.size():
		var family: Array = _families[side]
		var left := 20.0 + side * 740.0
		var home := GameState.get_organization((family[0][0] as NotableIndividual).house_org_id)
		_label(Vector2(left, 26), home.formal_name() if home != null else "", 20, Palette.ACCENT)
		var y := 125.0
		for generation: Array in family:
			for k in generation.size():
				var p: NotableIndividual = generation[k]
				var at := Vector2(left + 85 + k * 142.0, y)
				var age := mini(35, p.age_years(SimClock.current_tick))
				Portrait.draw(self, p, at, 136.0, false, age)
				_label(at + Vector2(-60, 88), p.short_name, 14)
				Portrait.draw(self, p, at + Vector2(-46, 122), 50.0, false, age)
				Portrait.draw(self, p, at + Vector2(6, 122), 31.0, false, age)
				Portrait.draw(self, p, at + Vector2(46, 122), 31.0, true, age)
			y += 245.0


func _draw_gear() -> void:
	var y := 850.0
	_label(Vector2(20, y - 60), "冠・頭環・法冠・兜・帽", 18, Palette.ACCENT)
	var people := _sitters()
	for i in GEARS.size():
		for who in 2:
			var p: NotableIndividual = people[who]
			var at := Vector2(100 + (i * 2 + who) * 118.0, y + 10)
			_forced(p, 34 + who * 18, GEARS[i], at, 112.0)
			_forced(p, 34 + who * 18, GEARS[i], at + Vector2(-30, 86), 50.0)
			_forced(p, 34 + who * 18, GEARS[i], at + Vector2(24, 86), 31.0)


func _forced(p: NotableIndividual, age: int, gear: StringName, at: Vector2, side: float) -> void:
	var mesh := Portrait._build(p, age, gear, Portrait._houses_of(p), false, side)
	draw_mesh(mesh, null, Transform2D(0.0, Vector2(side, side) * 0.5, 0.0, at))
	Portrait._hold(self, mesh)


func _draw_ages() -> void:
	var y := 1030.0
	var people := _sitters()
	for who in people.size():
		var p: NotableIndividual = people[who]
		var row := y + 85 + who * 172.0
		_label(Vector2(20, row + 86), "%s（%s）" % [p.short_name, "男" if p.sex == "m" else "女"], 14)
		for i in AGES.size():
			Portrait.draw(self, p, Vector2(110 + i * 176.0, row), 160.0, false, AGES[i])
			Portrait.draw(self, p, Vector2(960 + i * 78.0, row - 38), 72.0, false, AGES[i])
			Portrait.draw(self, p, Vector2(960 + i * 78.0, row + 28), 50.0, false, AGES[i])
			Portrait.draw(self, p, Vector2(960 + i * 78.0, row + 72), 31.0, false, AGES[i])


## People of no relation, as the screens show them.
func _draw_strangers() -> void:
	var ids: Array = GameState.people.keys()
	ids.sort_custom(func(a, b): return String(a) < String(b))
	var step := maxi(1, ids.size() / 72)
	for i in 72:
		var p := GameState.get_person(ids[i * step])
		var at := Vector2(100 + (i % 9) * 162.0, 90 + (i / 9) * 168.0)
		if i < 72:
			Portrait.draw(self, p, at, 156.0, false)
	for i in 180:
		var p := GameState.get_person(ids[(i * 7) % ids.size()])
		var at := Vector2(40 + (i % 27) * 54.0, 1470 + (i / 27) * 56.0)
		Portrait.draw(self, p, at, 50.0, not p.is_alive())
	for i in 240:
		var p := GameState.get_person(ids[(i * 11) % ids.size()])
		var at := Vector2(30 + (i % 40) * 36.0, 1890 + (i / 40) * 38.0)
		Portrait.draw(self, p, at, 31.0, not p.is_alive())


## Two men and two women, no two of one family.
func _sitters() -> Array[NotableIndividual]:
	var out: Array[NotableIndividual] = []
	var ids: Array = GameState.people.keys()
	ids.sort_custom(func(a, b): return String(a) < String(b))
	for i in range(ids.size() - 1, -1, -37):
		var p := GameState.get_person(ids[i])
		if p == null or (out.size() % 2 == 0) != (p.sex == "m"):
			continue
		var known := false
		for q in out:
			known = known or q.birth_house_org_id == p.birth_house_org_id
		if not known:
			out.append(p)
		if out.size() == 4:
			break
	return out


func _two_families() -> Array:
	var out: Array = []
	var ids: Array = GameState.people.keys()
	ids.sort_custom(func(a, b): return String(a) < String(b))
	var houses := {}
	for id: StringName in ids:
		var p := GameState.get_person(id)
		if p.sex != "m" or p.children_ids.size() < 4 or p.spouse_ids.is_empty() \
				or houses.has(p.house_org_id) or p.birth_tick < 400:
			continue
		var children: Array = []
		var parent: NotableIndividual = null
		for child_id in p.children_ids:
			var c := GameState.get_person(child_id)
			if c.age_years(SimClock.current_tick) < 20:
				continue
			if parent == null and c.children_ids.size() >= 3 and not c.spouse_ids.is_empty():
				parent = c
				children.push_front(c)
			else:
				children.append(c)
		if parent == null:
			continue
		var grand: Array = []
		for id2 in parent.children_ids:
			var g := GameState.get_person(id2)
			if g.age_years(SimClock.current_tick) >= 18:
				grand.append(g)
		if children.size() < 3 or grand.size() < 3:
			continue
		var other := parent.children_ids[0]
		var first := GameState.get_person(other)
		var spouse_id := first.mother_id if first.father_id == parent.person_id else first.father_id
		children = children.slice(0, 4)
		children.insert(1, GameState.get_person(spouse_id))
		var one := GameState.get_person(p.children_ids[0])
		out.append([[p, GameState.get_person(one.mother_id)], children, grand.slice(0, 5)])
		houses[p.house_org_id] = true
		if out.size() == 2:
			break
	return out
