class_name Portrait
extends RefCounted

## A person's likeness: a cameo in profile, like the head on a coin.
##
## Everything is worked out from numbers — the contour of the face from the
## genes in Lineaments, the hair from genes and habit, the years from age, the
## headgear from what the person is or was — and drawn as flat shapes in the
## palette the arms and glyphs use. There are no image files and nothing is
## saved.
##
##   Portrait.draw(self, person, centre, 72.0)
##
## is all a screen needs. The shapes are worked out once per person, stage of
## life and rough size, and kept as a mesh; drawing one again costs one call.
##
## Shapes are authored facing right on a box from -1 to 1, y downward, where the
## round ground has radius 1. Reads the world and never writes it.

## The ground's rim, and how far in the picture itself is cut.
const FIELD_RADIUS := 0.945
## Portraits kept at once. The oldest are let go of first.
const KEEP := 900

const SKIN: Array[Color] = [Color("efd0b1"), Color("e2b48e"), Color("cd9870"),
	Color("b17b53"), Color("8f5e3e"), Color("704a31")]
const HAIR := {
	&"black": Color("2c2629"), &"brown": Color("4d3527"), &"chestnut": Color("75492c"),
	&"auburn": Color("8c3d26"), &"copper": Color("bd6630"), &"gold": Color("c99a49"),
	&"flaxen": Color("dcc48c"),
}
const GREY := Color("cdc8bf")
const GOLD := Color("dcb757")
const GOLD_DARK := Color("a47d32")
const STEEL := Color("9aa1a8")
const STEEL_DARK := Color("666d76")
const CAP_CLOTH := Color("8d7396")
const LINEN := Color("e6dcc6")
const LINEN_DARK := Color("bfb194")
## The dead lose colour toward this rather than sinking into the dark, so the
## face survives.
const SEPIA := Color("8f7f68")

## What a state calls its head until the form of its government has been read for
## the first time. It says nothing about whether they are a king.
const UNNAMED_SEAT := "君主"
## Heads of state who are crowned; every other head of state wears the circlet,
## and the head of a church that is the state wears what its priests do.
const CROWNED := ["国王", "女王", "皇帝"]
const ENTHRONED_PRIESTS := ["教皇"]
## Seats beside the throne that carry a sword.
const MARTIAL_OFFICES := ["general", "strategist", "marshal"]
## Highest first: somebody who held several keeps the first of these.
const GEAR_ORDER: Array[StringName] = [&"crown", &"circlet", &"mitre", &"helm", &"cap"]

static var _meshes: Dictionary = {}
static var _first_titles: Dictionary = {}     # state id -> [title, season it was read in, or -1]
static var _world: WorldState
static var _world_seed := -1
static var built := 0          ## Meshes made since the start, for measuring.
static var spoiled := 0        ## Shapes that would not triangulate. Should stay 0.


# ------------------------------------------------------------------ drawing

## Draws somebody centred on a point, `size` across. `at_age` shows them at
## another time of life; left alone, the living are shown as they are and the
## dead as they are remembered (see shown_age). `faded` is for the dead.
static func draw(ci: CanvasItem, person: NotableIndividual, centre: Vector2, size: float,
		faded: bool = false, at_age: int = -1) -> void:
	if person == null or size < 1.0:
		return
	var mesh := mesh_of(person, size, faded, at_age)
	var r := size * 0.5
	ci.draw_mesh(mesh, null, Transform2D(0.0, Vector2(r, r), 0.0, centre))
	_hold(ci, mesh)


## The age somebody is shown at when nobody says: the living as they are, the
## dead in their time — the middle of the highest seat they held, or their prime
## if they held none. At their age of death almost everybody on a family chart
## would be grey, and hair is half of what can be followed down a line.
static func shown_age(person: NotableIndividual) -> int:
	if person == null:
		return 0
	var last := person.age_years(SimClock.current_tick)
	if person.is_alive():
		return last
	var best_rank := 99
	var best_span := -1
	var middle := -1
	for seat: Dictionary in _seats_of(person):
		var rank := GEAR_ORDER.find(seat["gear"])
		if rank < 0:
			rank = GEAR_ORDER.size()
		var ended := int(seat["end"])
		if ended < 0:
			ended = person.death_tick
		var span := ended - int(seat["start"])
		if rank < best_rank or (rank == best_rank and span > best_span):
			best_rank = rank
			best_span = span
			middle = int(floorf((int(seat["start"]) + span / 2.0 - person.birth_tick)
				/ SimConfig.TICKS_PER_YEAR))
	if middle < 0:
		middle = 26 + int(Lineaments.habit(person.person_id, &"remembered") * 26.0)
	return clampi(middle, 0, maxi(0, last))


## What somebody wears on their head. The living wear what they hold now, the
## dead the highest they ever held; shown younger than they became, only what
## they had come to by then.
static func headgear_of(person: NotableIndividual, at_age: int = -1) -> StringName:
	if person == null:
		return &""
	var by_tick := 1 << 60
	if at_age >= 0:
		by_tick = person.birth_tick + (at_age + 1) * SimConfig.TICKS_PER_YEAR
	var best := GEAR_ORDER.size()
	for seat: Dictionary in _seats_of(person):
		if int(seat["start"]) >= by_tick:
			continue
		if person.is_alive() and int(seat["end"]) >= 0 \
				and (at_age < 0 or int(seat["end"]) < by_tick - SimConfig.TICKS_PER_YEAR):
			continue
		var rank := GEAR_ORDER.find(seat["gear"])
		if rank >= 0:
			best = mini(best, rank)
	return GEAR_ORDER[best] if best < GEAR_ORDER.size() else &""


## Every seat a person has held and what it put on their head:
## [{gear, start, end, org}], gear empty for a seat that has none (a family's).
static func _seats_of(person: NotableIndividual) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for t in person.role_history:
		var org := GameState.get_organization(t.org_id)
		var gear := &""
		if org != null:
			match org.kind:
				Organization.OrgKind.POLITICAL_SYSTEM:
					gear = &"circlet"
					var title := t.title if t.title != UNNAMED_SEAT else _first_title_of(org)
					if title in CROWNED:
						gear = &"crown"
					elif title in ENTHRONED_PRIESTS:
						gear = &"mitre"
				Organization.OrgKind.RELIGION:
					gear = &"mitre"
				Organization.OrgKind.GUILD:
					if org.archetype_id == &"monster_hunters_guild":
						gear = &"helm"
		out.append({"gear": gear, "start": t.start_tick, "end": t.end_tick, "org": t.org_id})
	for record: Dictionary in person.office_history:
		var office := String(record.get("office", ""))
		out.append({"gear": &"helm" if office in MARTIAL_OFFICES else &"cap",
			"start": int(record.get("start", 0)), "end": int(record.get("end", -1)),
			"org": StringName(record.get("polity", ""))})
	return out


## What the head of a state was called once it had a name for them: the title of
## the first holder to be given one, or, while there has been none, the seat's own.
static func _first_title_of(state: Organization) -> String:
	_settle_world()
	var known: Array = _first_titles.get(state.org_id, [])
	# A holder's title is settled for good; the seat's own only for this season.
	if not known.is_empty() and (int(known[1]) < 0 or int(known[1]) == SimClock.current_tick):
		return known[0]
	var title := ""
	var since := 1 << 60
	for id: StringName in GameState.people:
		for t in GameState.get_person(id).role_history:
			if t.org_id == state.org_id and t.title != UNNAMED_SEAT and t.start_tick < since:
				since = t.start_tick
				title = t.title
	var settled := title != ""
	if not settled:
		title = state.leadership_title
	if title == UNNAMED_SEAT:
		title = PolityFormEvaluator.form_of(state).ruler_title
	_first_titles[state.org_id] = [title, -1 if settled else SimClock.current_tick]
	return title


# ------------------------------------------------------------------- caching

## Draws somebody only if that takes no working out, for a screen that shows many
## and wants to spread the work over a few frames. False if there is still a
## picture to be made; until then one made for another size stands in, if any.
static func draw_if_ready(ci: CanvasItem, person: NotableIndividual, centre: Vector2,
		size: float, faded: bool = false, at_age: int = -1) -> bool:
	if person == null:
		return true
	_settle_world()
	var key := _key_of(person, size, faded, at_age)
	var wanted: int = key[4]
	for step in 4:
		key[4] = (wanted + step) % 4
		var mesh: ArrayMesh = _meshes.get(key)
		if mesh != null:
			var r := size * 0.5
			ci.draw_mesh(mesh, null, Transform2D(0.0, Vector2(r, r), 0.0, centre))
			_hold(ci, mesh)
			return step == 0
	return false


## Whether there is any picture of somebody to show, at whatever size.
static func has_any(person: NotableIndividual, faded: bool = false) -> bool:
	_settle_world()
	var key := _key_of(person, 1.0, faded, -1)
	for bucket in 4:
		key[4] = bucket
		if _meshes.has(key):
			return true
	return false


static func mesh_of(person: NotableIndividual, size: float, faded: bool = false,
		at_age: int = -1) -> ArrayMesh:
	_settle_world()
	var key := _key_of(person, size, faded, at_age)
	var mesh: ArrayMesh = _meshes.get(key)
	if mesh != null:
		return mesh
	var age: int = key[1]
	mesh = _build(person, age, key[2], key[3], faded, _px_of(key[4]))
	built += 1
	if _meshes.size() >= KEEP:
		for old: Array in _meshes.keys().slice(0, KEEP / 4):
			_meshes.erase(old)
	_meshes[key] = mesh
	return mesh


## Forgets every drawing made so far.
static func forget() -> void:
	_meshes.clear()
	_first_titles.clear()


## Everything the picture depends on besides the genes. Ages are taken in steps
## so that a person is not drawn anew every birthday.
static func _key_of(person: NotableIndividual, size: float, faded: bool, at_age: int) -> Array:
	var age := at_age if at_age >= 0 else shown_age(person)
	var step := (age / 2) * 2 if age < 20 else (age / 4) * 4
	var bucket := 0
	if size > 40.0:
		bucket = 1 if size <= 64.0 else (2 if size <= 110.0 else 3)
	return [person.person_id, step, headgear_of(person, at_age), _houses_of(person), bucket, faded]


static func _px_of(bucket: int) -> float:
	return [31.0, 52.0, 84.0, 160.0][bucket]


## The house a person was born to and the one they live in now.
static func _houses_of(person: NotableIndividual) -> Array:
	var born := person.birth_house_org_id if person.birth_house_org_id != &"" \
		else person.house_org_id
	return [born, person.house_org_id if person.house_org_id != &"" else born]


## A canvas remembers the number of a mesh, not the mesh, so whatever was drawn
## this frame is kept alive on the item it was drawn on until it draws again.
static func _hold(ci: CanvasItem, mesh: ArrayMesh) -> void:
	var frame := Engine.get_process_frames()
	var held: Array = ci.get_meta(&"portraits", [-1, []])
	if int(held[0]) != frame:
		held = [frame, []]
		ci.set_meta(&"portraits", held)
	held[1].append(mesh)


static func _settle_world() -> void:
	var world := GameState.world
	var world_seed := world.seed if world != null else 0
	if world != _world or world_seed != _world_seed:
		_world = world
		_world_seed = world_seed
		_meshes.clear()
		_first_titles.clear()


# ------------------------------------------------------------------ the face

static func _build(person: NotableIndividual, age: int, gear: StringName, houses: Array,
		faded: bool, px: float) -> ArrayMesh:
	var pen := Pen.new()
	pen.feather = 1.7 / px
	pen.fine = px > 64.0
	pen.curve = 3 if px < 40.0 else (4 if px < 64.0 else 6)
	pen.wash = 0.20 if faded else 0.0

	var face := _face_of(person, age)
	face["gear"] = gear
	var born := _colour_of_house(houses[0])
	var worn := _colour_of_house(houses[1])

	# The ground: the house's colour, darkened, with a thin rim of the same.
	var rim := born.lerp(Palette.TEXT, 0.18)
	var ground := born.darkened(0.52)
	if faded:
		rim = rim.lerp(Color("5d5546"), 0.55)
		ground = ground.lerp(Color("25211b"), 0.42)
	pen.plain(_disc(1.0 - pen.feather, 48), rim)
	var field := FIELD_RADIUS if pen.fine else 0.915
	pen.plain(_disc(field, 48), ground)
	pen.window = _disc(field - pen.feather * 0.5, 48)

	_paint_back_hair(pen, face)
	_paint_bust(pen, face, worn, houses[1])
	_paint_head(pen, face)
	if float(face["beard"]) > 0.0:
		_paint_beard(pen, face)
	_paint_hair(pen, face)
	match gear:
		&"crown":
			_paint_crown(pen, face)
		&"circlet":
			_paint_circlet(pen, face)
		&"mitre":
			_paint_mitre(pen, face, worn)
		&"helm":
			_paint_helm(pen, face, worn)
		&"cap":
			_paint_cap(pen, face, worn)
	return pen.finish()


static func _colour_of_house(id: StringName) -> Color:
	var house := GameState.get_organization(id)
	return Heraldry.of_org(house) if house != null else Color("7d7464")


## The numbers a face is drawn from: genes, sex and years brought together, with
## the points of the profile already placed.
static func _face_of(person: NotableIndividual, age: int) -> Dictionary:
	var g := Lineaments.features_of(person.person_id)
	var id := person.person_id
	var man := person.sex == "m"
	var m := 1.0 if man else 0.0
	# 1 in infancy, 0 once grown; and 0 to 1 through old age.
	var child := 1.0 - smoothstep(5.0, 20.0, float(age))
	var old := smoothstep(48.0, 80.0, float(age))
	var grown := 1.0 - child
	var f := {"man": man, "child": child, "old": old, "age": age, "id": id}

	var skin_at: float = g[&"skin"] * float(SKIN.size() - 1)
	var skin := SKIN[int(skin_at)].lerp(SKIN[mini(int(skin_at) + 1, SKIN.size() - 1)],
		fmod(skin_at, 1.0))
	f["skin"] = skin
	f["shade"] = skin.darkened(0.17).lerp(Color("9a5238"), 0.17)
	f["blush"] = skin.lerp(Color("a8483c"), 0.34)
	f["ink"] = skin.darkened(0.62).lerp(Color("2a1a18"), 0.45)

	var hair: Color = HAIR[g[&"hair"]]
	hair = hair.lightened(0.05 * float(g[&"hair_shade"]))
	var fair: bool = g[&"hair"] in [&"copper", &"gold", &"flaxen"]
	hair = _apart(hair, skin, fair)
	if g[&"hair"] != &"black":
		hair = hair.lightened(0.05 * child)
	var greys_at: float = 50.0 + 9.0 * float(g[&"greying"])
	var grey := smoothstep(greys_at - 12.0, greys_at + 20.0, float(age))
	# Colour goes before darkness does; mixed straight into grey, red hair would
	# pass through the colour of skin.
	var ash := hair.get_luminance()
	hair = hair.lerp(Color(ash * 1.03, ash, ash * 0.95), smoothstep(0.0, 0.45, grey) * 0.85)
	hair = hair.lerp(GREY, grey * 0.94)
	f["hair"] = _apart(hair, skin, grey > 0.5) if grey > 0.05 else hair
	f["brow_ink"] = (f["hair"] as Color).darkened(0.32).lerp(f["ink"], 0.25)
	f["form"] = int(g[&"form"])
	f["recede"] = 0.0
	if man:
		# Some men keep their hair for life and some lose it by forty.
		var loss: float = clampf(0.5 + 0.75 * float(g[&"hairline"]), 0.0, 1.0)
		f["recede"] = loss * smoothstep(26.0, 74.0, float(age))
	f["hairline"] = float(g[&"hairline"])

	# --- the profile, from the brow down
	var brow: float = g[&"brow"]
	var bridge: float = g[&"nose_bridge"]
	var length: float = g[&"nose_length"]
	var tip_up: float = g[&"nose_tip"]
	var lips: float = g[&"lips"]
	var chin: float = g[&"chin"]
	var jaw: float = g[&"jaw"]
	var slope: float = g[&"forehead"]
	# How far everything under the eyes is drawn out or drawn in.
	var drop: float = (1.0 + 0.100 * float(g[&"face_length"])) * lerpf(1.0, 0.80, child)
	var eye_y := -0.10
	var low := func(y: float) -> float: return eye_y + (y - eye_y) * drop

	var nose := grown * (0.92 + 0.08 * m)
	var tip := Vector2(0.455 + 0.060 * length * nose + 0.012 * old - 0.055 * child,
		low.call(0.085 - 0.050 * tip_up * nose + 0.018 * old))
	var nasion := Vector2(0.320 - 0.016 * absf(brow) * grown + 0.004 * child, -0.118)
	var middle := nasion.lerp(tip, 0.5) + Vector2(0.050 * bridge * nose - 0.002 - 0.012 * child,
		-0.026 * bridge * nose)
	var mouth := 1.0 - 0.45 * old
	var chin_out: float = 0.350 + (0.072 * chin + 0.010 * m) * grown - 0.022 * child
	f["contour"] = [
		Vector2(0.205 - 0.085 * slope * grown + 0.015 * child, -0.545),
		Vector2(0.302 - 0.058 * slope * grown + 0.030 * child, -0.395),
		Vector2(0.340 + (0.030 * brow + 0.012 * m) * grown + 0.008 * child, -0.225),
		nasion,
		middle,
		tip + Vector2(-0.018, -0.030),
		tip,
		tip + Vector2(-0.030, 0.036),
		Vector2(0.362, low.call(0.150)),
		Vector2(0.385 + 0.026 * lips * mouth, low.call(0.206)),
		Vector2(0.358, low.call(0.243)),
		Vector2(0.377 + 0.028 * lips * mouth, low.call(0.284)),
		Vector2(0.330 + 0.010 * chin * grown, low.call(0.336)),
		Vector2(chin_out, low.call(0.408)),
		Vector2(chin_out - 0.075, low.call(0.480 + 0.022 * jaw)),
	]
	f["chin"] = Vector2(chin_out, low.call(0.408))
	f["chin_under"] = Vector2(chin_out - 0.075, low.call(0.480 + 0.022 * jaw))
	f["tip"] = tip
	f["lip_y"] = low.call(0.243)
	f["lip_low_y"] = low.call(0.300)
	f["nose_foot"] = Vector2(0.362, low.call(0.150))
	var angle_drop: float = 0.046 * jaw * grown + 0.020 * m * grown - 0.03 * child
	f["jaw_angle"] = Vector2(-0.105 - 0.015 * m * grown, low.call(0.285 + angle_drop))
	f["jaw_mid"] = Vector2(0.095, low.call(0.425 + angle_drop * 0.7) + 0.022 * old)
	f["skull_back"] = 0.042 * float(g[&"skull"]) + 0.012 * child
	f["skull_up"] = -0.032 * float(g[&"skull"]) + 0.012 * child
	f["eye"] = Vector2(0.232, -0.085 + 0.012 * child)
	f["eye_colour"] = _eye_colour(float(g[&"eye_colour"]))
	f["brow_out"] = Vector2(0.322 + 0.012 * brow * grown, -0.205 + 0.006 * brow)
	f["brow_heft"] = lerpf(0.016, 0.030, m * grown) * (1.0 + 0.35 * brow)
	f["ear"] = Vector2(-0.105, 0.010)

	# --- what they do with it
	f["style"] = _hair_style(id, man, age)
	f["fringe"] = 0.0
	if child > 0.3 or (not man and Lineaments.habit(id, &"fringe") < 0.30):
		f["fringe"] = 1.0
	f["beard"] = 0.0
	if man and age >= 20:
		var wish := Lineaments.habit(id, &"beard")
		var growth: float = 0.5 + 0.5 * float(g[&"beard"])
		# 1 a moustache, 2 a chin beard, 3 a trimmed full beard, 4 a long one.
		if growth > 0.24 and wish > 0.34:
			f["beard"] = 1.0 if growth < 0.42 else (2.0 if wish < 0.56 else 3.0)
			if growth > 0.62 and wish > 0.72 and age >= 34:
				f["beard"] = 4.0
	return f


## Hair kept a clear step lighter or darker than the skin under it, or at the
## size of a chart the two run together into one brown shape.
static func _apart(hair: Color, skin: Color, fair: bool) -> Color:
	var under := skin.get_luminance()
	var bright := hair.get_luminance()
	var gap := bright - under
	var step := 0.09 if fair else 0.13
	if absf(gap) >= step:
		return hair
	if fair and gap > -0.03 and under < 0.68:
		return hair.lightened(step - gap)
	return hair.darkened(clampf((step + gap) / maxf(0.05, bright), 0.0, 0.6))


static func _eye_colour(v: float) -> Color:
	if v < 0.05:
		return Color("3b2a22")
	if v < 0.45:
		return Color("6a4c2a")
	return Color("4a6a52") if v < 0.72 else Color("44637f")


## How somebody wears their hair is their own affair, not their parents'.
static func _hair_style(id: StringName, man: bool, age: int) -> StringName:
	var h := Lineaments.habit(id, &"hair")
	if age < 6:
		return &"crop" if man or h < 0.4 else &"bob"
	if man:
		if age < 14:
			return &"short" if h < 0.7 else &"jaw"
		return &"crop" if h < 0.36 else (&"short" if h < 0.72 else (&"jaw" if h < 0.84
			else (&"long" if h < 0.93 else &"tail")))
	if age < 14:
		return &"tail" if h < 0.35 else (&"bob" if h < 0.7 else &"loose")
	return &"loose" if h < 0.26 else (&"bun" if h < 0.48 else (&"knot" if h < 0.62
		else (&"braid" if h < 0.78 else (&"bob" if h < 0.88 else &"wreath"))))


# ------------------------------------------------------------- shoulders, head

static func _paint_bust(pen: Pen, f: Dictionary, worn: Color, house_id: StringName) -> void:
	var m := 1.0 if f["man"] else 0.0
	var c: float = f["child"]
	var broad := 0.04 * m * (1.0 - c) - 0.10 * c
	var neck := (0.030 * m - 0.016) * (1.0 - c) - 0.045 * c
	# A child's head sits low on its shoulders.
	var lift := Vector2(0, -0.13 * c)
	var skin_dark: Color = f["shade"]
	pen.shape([Vector2(0.02 + neck, 0.30), Vector2(0.025 + neck, 0.55), Vector2(0.10, 0.82),
		Vector2(-0.42, 0.86), Vector2(-0.36 - neck * 1.4, 0.55), Vector2(-0.40 - neck, 0.10),
		Vector2(-0.10, 0.0)], skin_dark)
	var cloth := worn.darkened(0.10)
	pen.shape([lift + Vector2(-0.38 - neck, 0.60), lift + Vector2(-0.16, 0.70),
		lift + Vector2(0.075 + neck, 0.70), lift + Vector2(0.24 + broad, 0.76),
		lift + Vector2(0.45 + broad, 0.90), Vector2(0.56 + broad, 1.15),
		Vector2(-1.02 - broad, 1.15), lift + Vector2(-0.86 - broad, 0.88),
		lift + Vector2(-0.60 - broad, 0.72)], cloth)
	# The far side of the garment, a tone down, so the shoulder turns.
	pen.shape([lift + Vector2(-0.30, 0.74), lift + Vector2(-0.20, 0.90), Vector2(-0.22, 1.15),
		Vector2(-1.02 - broad, 1.15), lift + Vector2(-0.86 - broad, 0.90),
		lift + Vector2(-0.60, 0.76)],
		cloth.darkened(0.18))
	# The collar carries the metal of the house's arms.
	var house := GameState.get_organization(house_id)
	var band := Crest.metal_of(house) if house != null else LINEN_DARK
	pen.stroke([lift + Vector2(-0.385 - neck, 0.605), lift + Vector2(-0.17, 0.705),
		lift + Vector2(0.085 + neck, 0.695)],
		0.062, band.darkened(0.12))


static func _paint_head(pen: Pen, f: Dictionary) -> void:
	var contour: Array = f["contour"]
	var back: float = f["skull_back"]
	var up: float = f["skull_up"]
	var angle: Vector2 = f["jaw_angle"]
	var outline: Array = contour.duplicate()
	outline.append_array([f["jaw_mid"], angle, Vector2(-0.175, 0.07), Vector2(-0.40, 0.10),
		Vector2(-0.535 - back, 0.02), Vector2(-0.575 - back, -0.20),
		Vector2(-0.50 - back, -0.455 - up), Vector2(-0.31, -0.625 - up),
		Vector2(-0.07, -0.685 - up), Vector2(0.105, -0.640 - up * 0.5)])
	pen.shape(outline, f["skin"])

	var ink: Color = f["ink"]
	var skin: Color = f["skin"]
	var shade: Color = f["shade"]
	var old: float = f["old"]
	var lip_y: float = f["lip_y"]
	if pen.fine:
		# A second tone where the cheek turns away toward the jaw.
		pen.shape([Vector2(-0.04, 0.10), Vector2(0.02, 0.22), Vector2(0.12, 0.335),
			(f["chin_under"] as Vector2) + Vector2(-0.030, -0.012),
			(f["jaw_mid"] as Vector2) + Vector2(0, -0.006), angle + Vector2(0.005, -0.004),
			Vector2(-0.170, 0.07)],
			skin.lerp(shade, 0.30))
		var warm: Color = skin.lerp(f["blush"], 0.34 - 0.18 * old)
		pen.shape(_oval(Vector2(0.135, 0.110), Vector2(0.085, 0.052), 12), warm)

	# Lips: a touch of colour at the edge of the face, and the line between them.
	var lip_x: float = (contour[9] as Vector2).x
	if pen.curve > 3:
		pen.shape([Vector2(lip_x - 0.006, lip_y - 0.040), Vector2(lip_x + 0.001, lip_y - 0.022),
			Vector2(0.352, lip_y), Vector2(lip_x - 0.010, lip_y + 0.030),
			Vector2(lip_x - 0.040, lip_y + 0.056), Vector2(0.268, lip_y + 0.006)],
			f["blush"])
	pen.stroke([Vector2(0.366, lip_y), Vector2(0.310, lip_y + 0.006),
		Vector2(0.256, lip_y - 0.004 + 0.014 * old)], 0.020, ink)

	# One eye, seen from the side: a wedge that opens toward the bridge.
	var eye: Vector2 = f["eye"]
	if pen.fine:
		pen.shape([eye + Vector2(0.044, -0.020), eye + Vector2(0.034, 0.024),
			eye + Vector2(-0.060, 0.006)], Color("e9e2d4").lerp(skin, 0.25))
		pen.shape(_oval(eye + Vector2(0.020, -0.001), Vector2(0.015, 0.024), 10), f["eye_colour"])
		pen.shape(_oval(eye + Vector2(0.025, -0.001), Vector2(0.008, 0.013), 8), Color("1c1614"))
		pen.stroke([eye + Vector2(0.054, -0.022), eye + Vector2(0.010, -0.034),
			eye + Vector2(-0.066, 0.004)], 0.019, ink)
		# The wing of the nose.
		var tip: Vector2 = f["tip"]
		pen.stroke([Vector2(tip.x - 0.095, tip.y - 0.018), Vector2(tip.x - 0.125, tip.y + 0.020),
			Vector2(tip.x - 0.088, tip.y + 0.044)], 0.013, shade.darkened(0.15))
	else:
		pen.shape([eye + Vector2(0.050, -0.028), eye + Vector2(0.036, 0.024),
			eye + Vector2(-0.058, 0.004)], ink)

	# The brow.
	var brow: Vector2 = f["brow_out"]
	var heft: float = f["brow_heft"]
	pen.stroke([brow, brow + Vector2(-0.075, -0.026), brow + Vector2(-0.185, 0.008)],
		heft * (1.0 if pen.fine else 1.25), f["brow_ink"])

	if pen.fine and old > 0.15:
		var line := skin.lerp(shade.darkened(0.15), 0.35 + 0.65 * old)
		var foot: Vector2 = f["nose_foot"]
		pen.stroke([foot + Vector2(-0.085, -0.035), foot + Vector2(-0.125, 0.040),
			Vector2(0.222, lip_y + 0.012)], 0.012, line)
		pen.stroke([eye + Vector2(0.024, 0.052), eye + Vector2(-0.030, 0.056)], 0.011, line)
		if old > 0.45:
			pen.stroke([eye + Vector2(-0.085, -0.008), eye + Vector2(-0.122, -0.022)], 0.010, line)
			pen.stroke([eye + Vector2(-0.085, 0.012), eye + Vector2(-0.124, 0.022)], 0.010, line)
			pen.stroke([Vector2(0.285, -0.345), Vector2(0.200, -0.350)], 0.010, line)

	var ear: Vector2 = f["ear"]
	pen.shape(_oval(ear, Vector2(0.050, 0.082), 14, -0.16), shade)
	if pen.fine:
		pen.shape(_oval(ear + Vector2(0.004, -0.010), Vector2(0.030, 0.052), 12, -0.16),
			skin.lerp(shade, 0.35))
		pen.stroke([ear + Vector2(0.012, -0.040), ear + Vector2(-0.014, -0.004),
			ear + Vector2(0.008, 0.032)], 0.012, shade.darkened(0.18))


static func _paint_beard(pen: Pen, f: Dictionary) -> void:
	var kind := int(f["beard"])
	var colour: Color = (f["hair"] as Color).darkened(0.10)
	var chin: Vector2 = f["chin"]
	var under: Vector2 = f["chin_under"]
	var angle: Vector2 = f["jaw_angle"]
	var lip_y: float = f["lip_y"]
	var foot: Vector2 = f["nose_foot"]
	if kind == 2:
		pen.shape([Vector2(0.330, lip_y + 0.075), Vector2(chin.x + 0.024, chin.y - 0.020),
			Vector2(chin.x + 0.020, chin.y + 0.090), Vector2(under.x + 0.020, under.y + 0.115),
			Vector2(under.x - 0.070, under.y + 0.030), Vector2(0.190, chin.y - 0.005),
			Vector2(0.255, lip_y + 0.080)], colour)
	elif kind >= 3:
		var hang := 0.050 if kind == 3 else 0.235
		var ear: Vector2 = f["ear"]
		pen.shape([ear + Vector2(0.050, -0.055), ear + Vector2(0.105, 0.070),
			Vector2(0.090, lip_y - 0.050), Vector2(0.215, lip_y + 0.010),
			Vector2(0.250, lip_y + 0.070), Vector2(0.330, lip_y + 0.072),
			Vector2(chin.x + 0.030, chin.y - 0.010),
			Vector2(chin.x + 0.030, chin.y + 0.055 + hang * 0.45),
			Vector2(under.x + 0.010, under.y + 0.045 + hang),
			Vector2(0.110, (f["jaw_mid"] as Vector2).y + 0.045 + hang * 0.55),
			angle + Vector2(-0.010, 0.040), angle + Vector2(-0.030, -0.080),
			ear + Vector2(0.005, 0.050)], colour)
		if pen.fine:
			var strand := colour.darkened(0.22)
			for i in 3:
				var x := 0.06 + 0.10 * i
				var top := lerpf(angle.y, chin.y, 0.35 + 0.28 * i) - 0.02
				pen.stroke([Vector2(x, top), Vector2(x + 0.035, top + 0.075 + hang * 0.55)],
					0.012, strand)
	# The moustache, worn alone or with either.
	pen.shape([foot + Vector2(0.002, 0.006), Vector2((f["contour"][9] as Vector2).x + 0.020,
		lip_y - 0.030), Vector2(0.360, lip_y - 0.006), Vector2(0.270, lip_y + 0.024),
		Vector2(0.205, lip_y + 0.052), Vector2(0.225, lip_y - 0.012), Vector2(0.300, foot.y + 0.012)],
		colour.lightened(0.04))


# --------------------------------------------------------------------- hair

## The line over the top of the head from the hairline to the nape, standing
## `t` clear of the skull.
static func _over_skull(f: Dictionary, t: float) -> Array:
	var back: float = f["skull_back"]
	var up: float = f["skull_up"]
	var pivot := Vector2(-0.14, -0.20)
	var skull := [Vector2(0.245, -0.490), Vector2(0.115, -0.632 - up * 0.5),
		Vector2(-0.075, -0.687 - up), Vector2(-0.31, -0.627 - up),
		Vector2(-0.50 - back, -0.457 - up), Vector2(-0.577 - back, -0.20),
		Vector2(-0.537 - back, 0.03), Vector2(-0.425, 0.175)]
	var out: Array = []
	for i in skull.size():
		var p: Vector2 = skull[i]
		# Rising from nothing at the forehead, and tucking in again at the neck.
		var lift := t * (0.35 if i == 0 else (0.85 if i == 1 or i == 7 else 1.0))
		out.append(p + (p - pivot).normalized() * lift)
	return out


static func _volume(f: Dictionary) -> float:
	var thick: float = [0.050, 0.070, 0.105][int(f["form"])]
	match f["style"]:
		&"crop":
			thick *= 0.62
		&"bun", &"knot", &"wreath", &"braid", &"tail":
			thick *= 0.80
	thick *= 1.0 - 0.30 * float(f["old"])
	if f["gear"] != &"":
		thick = minf(thick, 0.034)
	return thick


## Whatever hangs behind the neck and shoulders, painted before them.
static func _paint_back_hair(pen: Pen, f: Dictionary) -> void:
	var dark: Color = (f["hair"] as Color).darkened(0.24)
	var style: StringName = f["style"]
	var bulge := 0.03 * int(f["form"])
	if style == &"loose":
		pen.shape(_ripple([Vector2(-0.30, -0.10), Vector2(-0.62, -0.05),
			Vector2(-0.70 - bulge, 0.25), Vector2(-0.76 - bulge, 0.60), Vector2(-0.70, 1.05),
			Vector2(-0.10, 1.05), Vector2(-0.10, 0.45), Vector2(-0.12, 0.10)], f, 1, 5), dark)
	elif style == &"long":
		pen.shape(_ripple([Vector2(-0.30, -0.10), Vector2(-0.60, 0.0),
			Vector2(-0.64 - bulge, 0.30), Vector2(-0.63 - bulge, 0.62), Vector2(-0.46, 0.74),
			Vector2(-0.20, 0.62), Vector2(-0.12, 0.30), Vector2(-0.14, 0.05)], f, 1, 5), dark)


static func _paint_hair(pen: Pen, f: Dictionary) -> void:
	var colour: Color = f["hair"]
	var style: StringName = f["style"]
	var t := _volume(f)
	var gear: StringName = f["gear"]
	var recede: float = f["recede"]
	var line: float = f["hairline"]
	var top := _over_skull(f, t)

	# Where the hair begins on the forehead, and where its near edge runs from
	# there down to the ear. All of it draws back as a man loses it.
	var start := Vector2(0.250 - 0.030 * line, -0.480 - 0.030 * line)
	var temple := Vector2(0.140 - 0.020 * line, -0.375)
	var side := Vector2(0.050, -0.235)
	if float(f["fringe"]) > 0.0 and gear == &"":
		start = Vector2(0.322, -0.335)
		temple = Vector2(0.185, -0.270)
	if recede > 0.0:
		start = start.lerp(Vector2(-0.22, -0.655), recede * 0.95)
		temple = temple.lerp(Vector2(-0.20, -0.450), recede * 0.95)
		side = side.lerp(Vector2(-0.065, -0.205), recede)
	# Drop the part of the skull line in front of where the hair now starts.
	var outer: Array = [start]
	for i in top.size():
		var p: Vector2 = top[i]
		if i == 0 and float(f["fringe"]) > 0.0 and gear == &"":
			outer.append(Vector2(0.310, -0.450) + Vector2(t, -t) * 0.4)
			continue
		if p.x < start.x - 0.05 or (i > 0 and recede < 0.02):
			outer.append(p)

	var inner: Array = []
	var ear: Vector2 = f["ear"]
	match style:
		&"jaw", &"bob", &"long", &"loose":
			var end_y := 0.36 if style == &"jaw" else (0.42 if style == &"bob" else 0.62)
			var wide := 0.035 * int(f["form"])
			outer.pop_back()
			if style == &"loose":
				end_y = 1.02
				outer.append_array([Vector2(-0.655 - wide, 0.24), Vector2(-0.70 - wide, 0.58),
					Vector2(-0.66, end_y)])
				inner = [Vector2(-0.33, end_y), Vector2(-0.285, 0.70), Vector2(-0.265, 0.40),
					Vector2(-0.205, 0.17), Vector2(-0.172, 0.00), Vector2(-0.120, -0.090),
					Vector2(-0.035, -0.125)]
			elif style == &"long":
				outer.append_array([Vector2(-0.610 - wide, 0.26), Vector2(-0.590 - wide, 0.52),
					Vector2(-0.50, end_y)])
				inner = [Vector2(-0.36, 0.60), Vector2(-0.275, 0.40), Vector2(-0.205, 0.17),
					Vector2(-0.172, 0.00), Vector2(-0.120, -0.090), Vector2(-0.030, -0.100)]
			else:
				outer.append_array([Vector2(-0.590 - wide, 0.18), Vector2(-0.555 - wide, end_y - 0.06),
					Vector2(-0.42, end_y + 0.02)])
				inner = [Vector2(-0.22, end_y - 0.02), Vector2(-0.115, end_y - 0.13),
					Vector2(-0.050, 0.10), Vector2(-0.010, -0.080)]
		&"crop", &"short":
			inner = [Vector2(-0.350, 0.200 if style == &"short" else 0.120),
				Vector2(-0.235, 0.095), Vector2(-0.180, -0.020), ear + Vector2(-0.012, -0.095),
				ear + Vector2(0.050, -0.070), Vector2(-0.020, 0.040 if f["man"] else -0.02),
				Vector2(0.028, -0.060)]
		_:
			# Drawn back off the neck, the ear showing.
			inner = [Vector2(-0.360, 0.150), Vector2(-0.250, 0.060), Vector2(-0.190, -0.040),
				ear + Vector2(-0.008, -0.098), ear + Vector2(0.066, -0.085)]
	inner.append(side)
	if float(f["fringe"]) > 0.0 and gear == &"" and pen.curve > 3:
		inner.append_array([Vector2(0.105, -0.195), Vector2(0.130, -0.285),
			Vector2(0.205, -0.225), Vector2(0.225, -0.310)])
	else:
		inner.append(temple)

	var count := outer.size()
	pen.shape(_ripple(outer + inner, f, 1, count - 1), colour)
	_paint_sheen(pen, f, t, recede)
	_paint_dressing(pen, f, t)


## A lighter band where the crown of the head turns to the light, and on a
## large picture the run of the comb.
static func _paint_sheen(pen: Pen, f: Dictionary, t: float, recede: float) -> void:
	if f["gear"] != &"" or recede > 0.55:
		return
	var colour: Color = f["hair"]
	var pivot := Vector2(-0.14, -0.20)
	var top := _over_skull(f, t)
	var from := 1 if recede < 0.2 else 2
	var upper: Array = []
	var lower: Array = []
	for i in range(from, 6):
		var p: Vector2 = top[i]
		var swell := sin(PI * float(i - from + 0.35) / float(6 - from + 0.2))
		upper.append(pivot + (p - pivot) * 0.905)
		lower.push_front(pivot + (p - pivot) * (0.905 - 0.115 * swell))
	pen.shape(upper + lower, colour.lightened(0.13))
	if not pen.fine:
		return
	var strand := colour.darkened(0.20)
	for k in 3:
		var scale := 0.74 - 0.15 * k
		var run: Array = []
		for i in range(from, 7):
			var p: Vector2 = top[i]
			run.append(pivot + Vector2(-0.02 * k, 0.0) + (p - pivot) * (scale + 0.012 * i))
		pen.stroke(run, 0.012, strand)


## Buns, tails and braids, and the band somebody ties them with.
static func _paint_dressing(pen: Pen, f: Dictionary, t: float) -> void:
	var colour: Color = f["hair"]
	var style: StringName = f["style"]
	if f["gear"] != &"" and style in [&"knot", &"wreath"]:
		style = &"bun"
	if f["gear"] in [&"helm", &"mitre"]:
		return
	var tie := LINEN_DARK
	match style:
		&"bun":
			pen.shape(_oval(Vector2(-0.600, 0.140), Vector2(0.155, 0.135), 18, 0.5),
				colour.darkened(0.08))
			pen.shape(_oval(Vector2(-0.610, 0.110), Vector2(0.092, 0.070), 14, 0.5),
				colour.lightened(0.09))
			pen.stroke([Vector2(-0.505, 0.020), Vector2(-0.475, 0.140), Vector2(-0.500, 0.240)],
				0.026, tie)
		&"knot":
			pen.shape(_oval(Vector2(-0.430, -0.705), Vector2(0.160, 0.140), 18, -0.7),
				colour.darkened(0.08))
			pen.shape(_oval(Vector2(-0.450, -0.735), Vector2(0.092, 0.070), 14, -0.7),
				colour.lightened(0.09))
			pen.stroke([Vector2(-0.440, -0.545), Vector2(-0.325, -0.610), Vector2(-0.265, -0.690)],
				0.028, tie)
		&"tail":
			pen.shape(_ripple([Vector2(-0.480, -0.030), Vector2(-0.620, 0.030),
				Vector2(-0.735, 0.260), Vector2(-0.720, 0.560), Vector2(-0.640, 0.760),
				Vector2(-0.590, 0.520), Vector2(-0.560, 0.280), Vector2(-0.460, 0.130)], f, 1, 4),
				colour.darkened(0.08))
			pen.stroke([Vector2(-0.600, 0.000), Vector2(-0.500, 0.105)], 0.034, tie)
		&"braid":
			var path := [Vector2(-0.500, 0.130), Vector2(-0.510, 0.290), Vector2(-0.470, 0.440),
				Vector2(-0.400, 0.580), Vector2(-0.325, 0.710), Vector2(-0.265, 0.830)]
			for i in path.size():
				pen.shape(_oval(path[i], Vector2(0.098, 0.070) * (1.0 - 0.055 * i), 12,
					0.75 if i % 2 == 0 else 0.10), colour.darkened(0.05 if i % 2 == 0 else 0.17))
			pen.stroke([Vector2(-0.310, 0.885), Vector2(-0.205, 0.855)], 0.034, tie)
		&"wreath":
			# A braid carried round the head.
			var over := _over_skull(f, t * 0.6)
			var run: PackedVector2Array = pen.along(over.slice(1, 7), false)
			var beads := 11
			for i in beads:
				var at: Vector2 = run[int(float(i) / float(beads - 1) * float(run.size() - 1))]
				pen.shape(_oval(at, Vector2(0.092, 0.066), 12,
					(at - Vector2(-0.14, -0.20)).angle() + 0.95),
					colour.darkened(0.04) if i % 2 == 0 else colour.lightened(0.09))


## Lets the edge between two points of an outline follow the hair: straight hair
## runs smooth, wavy hair swells, curls stand out as scallops.
static func _ripple(points: Array, f: Dictionary, first: int, last: int) -> Array:
	var form := int(f["form"])
	if form == Lineaments.Form.STRAIGHT:
		return points
	var wavy := form == Lineaments.Form.WAVY
	var amount := 0.016 if wavy else 0.034
	var length := 0.200 if wavy else 0.125
	if f["gear"] != &"":
		amount *= 0.5
	var out: Array = points.slice(0, first)
	# Round swells with a crease between each and the next.
	for i in range(first, last):
		var a: Vector2 = points[i]
		var b: Vector2 = points[i + 1]
		var before: Vector2 = points[i - 1] if i > 0 else a
		var after: Vector2 = points[i + 2] if i + 2 < points.size() else b
		var swells := maxi(1, roundi(a.distance_to(b) / length))
		var away := (b - a).normalized().rotated(PI * 0.5)
		for k in swells * 4:
			var phase := float(k % 4) / 4.0
			out.append(a.cubic_interpolate(b, before, after, float(k) / float(swells * 4))
				+ away * amount * (sin(PI * phase) - 0.25))
	out.append_array(points.slice(last))
	return out


# ----------------------------------------------------------------- headgear

static func _paint_crown(pen: Pen, f: Dictionary) -> void:
	var up: float = f["skull_up"]
	var back: float = f["skull_back"]
	var a := Vector2(0.300, -0.430)
	var b := Vector2(-0.610 - back, -0.330)
	var wall := func(w: float, h: float) -> Vector2:
		# Flares a little, and dips in the middle as a ring seen from the side.
		var p := a.lerp(b, w) + Vector2(0, 0.045 * sin(PI * w))
		return p + Vector2(lerpf(0.055, -0.075, w) * h, (-0.42 - up) * h)
	var outline: Array = []
	for i in 5:
		outline.append(wall.call(i / 4.0, 0.0))
	var teeth := 5
	for i in range(teeth - 1, -1, -1):
		var w := float(i) / float(teeth - 1)
		if i < teeth - 1:
			outline.append(wall.call(w + 0.125, 0.46))
		outline.append(wall.call(w, 1.0 if i % 2 == 0 else 0.86))
	pen.sharp(outline, GOLD)
	for i in teeth:
		var w := float(i) / float(teeth - 1)
		pen.shape(_oval(wall.call(w, 1.03 if i % 2 == 0 else 0.89), Vector2(0.036, 0.036), 10), GOLD)
	var rim: Array = []
	var rim_top: Array = []
	for i in 5:
		rim.append(wall.call(i / 4.0, -0.02))
		rim_top.push_front(wall.call(i / 4.0, 0.21))
	pen.sharp(rim + rim_top, GOLD_DARK)
	for i in 4:
		var stone := Color("a8453c") if i % 2 == 0 else Color("4d7f9a")
		pen.shape(_oval(wall.call(0.10 + 0.27 * i, 0.10), Vector2(0.040, 0.027), 10), stone)


static func _paint_circlet(pen: Pen, f: Dictionary) -> void:
	var back: float = f["skull_back"]
	var run := [Vector2(0.322, -0.400), Vector2(0.10, -0.372), Vector2(-0.24, -0.320),
		Vector2(-0.625 - back, -0.240)]
	pen.stroke(run, 0.088, GOLD_DARK)
	pen.stroke([Vector2(0.322, -0.414), Vector2(0.10, -0.388), Vector2(-0.24, -0.336),
		Vector2(-0.625 - back, -0.256)], 0.050, GOLD)
	# A plate at the brow, so it reads as rank and not as a ribbon.
	pen.sharp([Vector2(0.352, -0.345), Vector2(0.338, -0.500), Vector2(0.275, -0.570),
		Vector2(0.205, -0.475), Vector2(0.215, -0.335)], GOLD)
	pen.shape(_oval(Vector2(0.283, -0.430), Vector2(0.034, 0.046), 10), Color("a8453c"))


static func _paint_mitre(pen: Pen, f: Dictionary, worn: Color) -> void:
	var back: float = f["skull_back"]
	# The veil falling behind, then the tall cap over it.
	pen.shape([Vector2(0.10, -0.40), Vector2(-0.30, -0.56), Vector2(-0.62 - back, -0.34),
		Vector2(-0.69 - back, 0.05), Vector2(-0.74, 0.48), Vector2(-0.80, 0.80),
		Vector2(-0.40, 0.86), Vector2(-0.30, 0.52), Vector2(-0.215, 0.20), Vector2(-0.120, -0.06),
		Vector2(0.000, -0.24)], LINEN_DARK)
	pen.shape([Vector2(-0.50 - back, -0.20), Vector2(-0.61 - back, 0.05), Vector2(-0.65, 0.48),
		Vector2(-0.70, 0.78), Vector2(-0.56, 0.80), Vector2(-0.51, 0.44), Vector2(-0.46, 0.08)],
		LINEN_DARK.darkened(0.16))
	pen.shape([Vector2(0.330, -0.385), Vector2(0.315, -0.560), Vector2(0.180, -0.800),
		Vector2(0.000, -0.930), Vector2(-0.220, -0.840), Vector2(-0.480, -0.640),
		Vector2(-0.620 - back, -0.420), Vector2(-0.625 - back, -0.230), Vector2(-0.24, -0.300),
		Vector2(0.09, -0.355)], LINEN)
	pen.shape([Vector2(-0.120, -0.340), Vector2(-0.170, -0.600), Vector2(-0.060, -0.905),
		Vector2(-0.220, -0.840), Vector2(-0.480, -0.640), Vector2(-0.620 - back, -0.420),
		Vector2(-0.625 - back, -0.230), Vector2(-0.34, -0.285)], LINEN.lerp(LINEN_DARK, 0.45))
	pen.stroke([Vector2(0.325, -0.415), Vector2(0.09, -0.385), Vector2(-0.24, -0.330),
		Vector2(-0.625 - back, -0.255)], 0.080, worn.lerp(GOLD_DARK, 0.35))
	pen.stroke([Vector2(0.245, -0.440), Vector2(0.200, -0.610), Vector2(0.055, -0.850)], 0.042, GOLD)


static func _paint_helm(pen: Pen, f: Dictionary, worn: Color) -> void:
	var back: float = f["skull_back"]
	var up: float = f["skull_up"]
	# The crest stands behind the bowl.
	pen.shape([Vector2(0.200, -0.700), Vector2(0.120, -0.880), Vector2(-0.140, -0.955 - up),
		Vector2(-0.480, -0.850), Vector2(-0.760, -0.560), Vector2(-0.860, -0.180),
		Vector2(-0.830, 0.140), Vector2(-0.680, 0.020), Vector2(-0.640, -0.300),
		Vector2(-0.420, -0.600), Vector2(-0.140, -0.720)], worn.lightened(0.10))
	if pen.fine:
		for i in 7:
			var a := lerpf(-1.25, -2.95, i / 6.0)
			var from := Vector2(-0.14, -0.20) + Vector2(cos(a), sin(a)) * 0.56
			pen.stroke([from, from + Vector2(cos(a - 0.10), sin(a - 0.10)) * 0.125], 0.013,
				worn.darkened(0.18))
	pen.shape([Vector2(0.350, -0.330), Vector2(0.285, -0.560), Vector2(0.110, -0.725 - up),
		Vector2(-0.100, -0.770 - up), Vector2(-0.360, -0.700 - up), Vector2(-0.570 - back, -0.500),
		Vector2(-0.650 - back, -0.200), Vector2(-0.640 - back, 0.080), Vector2(-0.720 - back, 0.260),
		Vector2(-0.500, 0.270), Vector2(-0.300, 0.175), Vector2(-0.180, 0.020),
		Vector2(-0.070, -0.170), Vector2(0.080, -0.290)], STEEL)
	# The turned-away back of the bowl and the neck guard.
	pen.shape([Vector2(-0.300, -0.700 - up), Vector2(-0.440, -0.480), Vector2(-0.470, -0.150),
		Vector2(-0.400, 0.120), Vector2(-0.500, 0.270), Vector2(-0.720 - back, 0.260),
		Vector2(-0.640 - back, 0.080), Vector2(-0.650 - back, -0.200),
		Vector2(-0.570 - back, -0.500)], STEEL.lerp(STEEL_DARK, 0.55))
	# The cheek piece.
	pen.shape([Vector2(-0.180, -0.150), Vector2(0.020, -0.160), Vector2(0.075, 0.020),
		Vector2(0.140, 0.190), Vector2(0.090, 0.330), Vector2(-0.040, 0.270),
		Vector2(-0.140, 0.100)], STEEL.lerp(STEEL_DARK, 0.30))
	pen.stroke([Vector2(0.350, -0.345), Vector2(0.080, -0.300), Vector2(-0.120, -0.180),
		Vector2(-0.400, -0.120), Vector2(-0.650 - back, -0.110)], 0.048, GOLD_DARK)


static func _paint_cap(pen: Pen, f: Dictionary, worn: Color) -> void:
	var back: float = f["skull_back"]
	var up: float = f["skull_up"]
	# The same cloth whatever the house, and light against every ground: cut from
	# the house's colour it was lost before the ground of the wearer's own house.
	var velvet := CAP_CLOTH
	pen.shape([Vector2(0.330, -0.420), Vector2(0.350, -0.590), Vector2(0.200, -0.765 - up),
		Vector2(-0.080, -0.840 - up), Vector2(-0.420, -0.810 - up), Vector2(-0.730, -0.640),
		Vector2(-0.835, -0.420), Vector2(-0.760, -0.250), Vector2(-0.600 - back, -0.250),
		Vector2(-0.24, -0.330), Vector2(0.09, -0.390)], velvet)
	pen.shape([Vector2(0.240, -0.600), Vector2(0.080, -0.725), Vector2(-0.220, -0.755),
		Vector2(-0.520, -0.650), Vector2(-0.300, -0.660), Vector2(-0.020, -0.630)],
		velvet.lightened(0.13))
	pen.stroke([Vector2(0.330, -0.412), Vector2(0.09, -0.380), Vector2(-0.24, -0.326),
		Vector2(-0.625 - back, -0.246)], 0.082, worn.lightened(0.10))
	pen.shape(_oval(Vector2(0.175, -0.490), Vector2(0.062, 0.066), 14), GOLD)
	pen.shape(_oval(Vector2(0.180, -0.490), Vector2(0.026, 0.030), 10), GOLD_DARK)


# ------------------------------------------------------------------- shapes

static func _disc(r: float, parts: int) -> PackedVector2Array:
	return PackedVector2Array(_oval(Vector2.ZERO, Vector2(r, r), parts))


static func _oval(centre: Vector2, radii: Vector2, parts: int, turn: float = 0.0) -> Array:
	var out: Array = []
	for i in parts:
		var a := TAU * float(i) / float(parts)
		out.append(centre + Vector2(cos(a) * radii.x, sin(a) * radii.y).rotated(turn))
	return out


## Collects filled shapes into one mesh. Every shape gets a soft edge one pixel
## wide, because the phone's renderer does not smooth the edges of polygons.
class Pen:
	var feather := 0.03
	var fine := true
	## Points laid between two given ones when a curve is drawn through them.
	var curve := 4
	## How far every colour is taken toward the colour of old pictures.
	var wash := 0.0
	## Everything drawn by shape() and stroke() is cut to this.
	var window := PackedVector2Array()
	var _points := PackedVector2Array()
	var _colours := PackedColorArray()
	var _indices := PackedInt32Array()

	## A closed curve through the points given.
	func shape(points: Array, colour: Color) -> void:
		var outline := PackedVector2Array(points) if points.size() > 8 and _is_round(points) \
			else along(points, true)
		_cut(outline, colour)

	## A closed outline with its corners left as they are.
	func sharp(points: Array, colour: Color) -> void:
		_cut(PackedVector2Array(points), colour)

	## A line of even width that tapers at both ends.
	func stroke(points: Array, width: float, colour: Color) -> void:
		var run := along(points, false)
		var left := PackedVector2Array()
		var right := PackedVector2Array()
		var last := run.size() - 1
		for i in run.size():
			var way := (run[mini(i + 1, last)] - run[maxi(i - 1, 0)]).normalized()
			var half := width * 0.5 * (0.55 if i == 0 or i == last else 1.0)
			var side := Vector2(-way.y, way.x) * half
			left.append(run[i] + side)
			right.append(run[i] - side)
		right.reverse()
		left.append_array(right)
		_cut(left, colour)

	## Straight onto the mesh, uncut and as it stands.
	func plain(outline: PackedVector2Array, colour: Color) -> void:
		_add(outline, colour)

	## Ovals come with enough points of their own; curving them again is waste.
	func _is_round(points: Array) -> bool:
		var centre := Vector2.ZERO
		for p: Vector2 in points:
			centre += p
		centre /= points.size()
		var half := points.size() / 2
		if points.size() % 2 == 1:
			return false
		for i in 2:
			if ((points[i] as Vector2) + points[i + half] - centre * 2.0).length() > 0.0005:
				return false
		return true

	## Catmull–Rom through the points, closed or open.
	func along(points: Array, closed: bool) -> PackedVector2Array:
		var out := PackedVector2Array()
		var n := points.size()
		var spans := n if closed else n - 1
		for i in spans:
			var a: Vector2 = points[i]
			var b: Vector2 = points[(i + 1) % n]
			var before: Vector2 = points[(i - 1 + n) % n] if closed or i > 0 else a
			var after: Vector2 = points[(i + 2) % n] if closed or i + 2 < n else b
			out.append(a)
			# Short spans are already as fine as the eye can see.
			var parts := curve if a.distance_to(b) > 0.09 else maxi(2, curve / 2)
			for k in range(1, parts):
				out.append(a.cubic_interpolate(b, before, after, float(k) / float(parts)))
		if not closed:
			out.append(points[n - 1])
		return out

	func _cut(outline: PackedVector2Array, colour: Color) -> void:
		var inside := true
		for p in outline:
			if p.length_squared() > 0.86:
				inside = false
				break
		if inside or window.is_empty():
			_add(outline, colour)
			return
		for piece in Geometry2D.intersect_polygons(outline, window):
			if piece.size() >= 3 and not Geometry2D.is_polygon_clockwise(piece):
				_add(piece, colour)

	func _add(outline: PackedVector2Array, colour: Color) -> void:
		var triangles := Geometry2D.triangulate_polygon(outline)
		if triangles.is_empty():
			_mend(outline, colour)
			return
		_lay(outline, triangles, colour)

	## A curve that crossed or touched itself: take the outer edge of what it
	## covers, a hair wider each time until it can be filled.
	func _mend(outline: PackedVector2Array, colour: Color) -> void:
		for wider: float in [0.001, 0.003, 0.006, 0.010]:
			var filled := false
			for piece in Geometry2D.offset_polygon(outline, wider):
				if piece.size() < 3 or Geometry2D.is_polygon_clockwise(piece):
					continue
				var triangles := Geometry2D.triangulate_polygon(piece)
				if not triangles.is_empty():
					_lay(piece, triangles, colour)
					filled = true
			if filled:
				return
		Portrait.spoiled += 1

	func _lay(outline: PackedVector2Array, triangles: PackedInt32Array, colour: Color) -> void:
		var tone := colour.lerp(Portrait.SEPIA, wash) if wash > 0.0 else colour
		tone.a = 1.0
		var clear := tone
		clear.a = 0.0
		var base := _points.size()
		var n := outline.size()
		_points.append_array(outline)
		for i in n:
			_colours.append(tone)
		for t in triangles:
			_indices.append(base + t)
		# The soft edge: a ring of the same colour running out to nothing.
		var outward := -1.0 if Geometry2D.is_polygon_clockwise(outline) else 1.0
		for i in n:
			var before := outline[(i - 1 + n) % n]
			var after := outline[(i + 1) % n]
			var here := outline[i]
			var d1 := (here - before).normalized()
			var d2 := (after - here).normalized()
			var normal := Vector2(d1.y + d2.y, -(d1.x + d2.x)).normalized() * outward
			_points.append(here + normal * feather)
			_colours.append(clear)
			var j := (i + 1) % n
			_indices.append_array(PackedInt32Array([base + i, base + j, base + n + j,
				base + i, base + n + j, base + n + i]))

	func finish() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _points
		arrays[Mesh.ARRAY_COLOR] = _colours
		arrays[Mesh.ARRAY_INDEX] = _indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh
