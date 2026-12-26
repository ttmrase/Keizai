class_name LineageGraphView
extends PannableCanvas

## Draws a lineage, either as a tidy layered tree or — for a family, which is a
## graph rather than a forest — as one chart laid out by generation.
##
## Written by hand rather than with GraphEdit: the touch handling, focus mode and
## collapsing all need to work on a phone screen, which GraphEdit's
## editor-flavoured nodes do not, and neither layout is anything GraphEdit does.

signal node_selected(id: StringName)
## Held rather than tapped. The family tree answers it by opening that person's
## own chart; the institution trees have nothing extra to say and ignore it.
signal node_long_pressed(id: StringName)

## The size of a card, as whatever is being drawn wants it.
var _card := Vector2(336.0, 92.0)
const H_GAP := 26.0
## Spouses sit shoulder to shoulder, close enough to read as one household.
const SPOUSE_GAP := 10.0
## Deep enough that a descent line has room to turn twice between two rows
## without running along the top of the boxes below it.
const ROW_HEIGHT := 164.0
const CHEVRON_WIDTH := 46.0

var source: LineageSource
var selected_id: StringName = &""

## When set, only these ids are laid out — focus mode.
var _visible_ids: Dictionary = {}
var _focus_active := false
## Which kind of focus is showing: the ancestry-and-descendants view, or the
## one-step-from-the-line kinship chart.
var _kin_focus := false
## Rows to use in place of the source's own idea of a generation, for a chart
## whose rows mean descent from one person rather than a band of time.
var _row_hint: Dictionary = {}
## Draw only the line of house heads, without the people who married in. The
## whole record at once is a thousand boxes wide; this is the readable form of
## it, and any of those boxes opens the rest.
var spine_mode := false
## Whatever is being laid out this pass, for quick membership tests.
var _scope: Dictionary = {}
var _collapsed: Dictionary = {}

var _positions: Dictionary = {}      # id -> Vector2 (top-left, world space)
var _edges: Array = []               # [parent_id, child_id]
var _spouse_edges: Array = []        # [id, partner_id] drawn shoulder to shoulder
## Marriages to somebody who is not the partner drawn beside them: a second
## match after a widowing, or a spouse who is already in a household of their
## own. Without these the chart silently says a person married once.
var _distant_marriages: Array = []   # [id, partner_id]
var _partner_of: Dictionary = {}     # id -> the spouse drawn beside them
## Where a node's children hang from: the midpoint of the couple, if there is one.
var _child_anchor: Dictionary = {}
var _hidden_counts: Dictionary = {}  # id -> descendants folded away
var _cursor_x := 0.0
var _bounds := Rect2()
var _row_base := 0
## What each tree is a tree of, where several stand in one chart: [words, y].
var _headings: Array = []
const HEADING_LIFT := 52.0
var _deepest_row := 0


var _needs_framing := true
## The world and the season the chart was last laid out in.
var _laid_out_in: Array = []


func _ready() -> void:
	min_zoom = 0.18
	max_zoom = 1.8
	canvas_tapped.connect(_on_tapped)
	canvas_long_pressed.connect(_on_long_pressed)
	draw.connect(_draw_tree)
	resized.connect(_on_resized)


## The first layout happens before the control has been given a size, so framing
## it then would divide by nothing. Re-frame once a real size arrives — and again
## when that settles, for as long as the reader has not moved the chart: what missed
## fitting by a hair in the first may fit in the second.
func _on_resized() -> void:
	if not _focus_active and (_needs_framing or _is_as_opened()):
		frame_opening()


## `lay_out` false leaves the laying out to a rebuild() the caller is about to ask
## for: everybody who ever lived takes long enough to place once.
func set_source(new_source: LineageSource, lay_out := true) -> void:
	source = new_source
	_collapsed.clear()
	selected_id = &""
	clear_focus(lay_out)


func rebuild() -> void:
	if source == null:
		return
	_laid_out_in = [GameState.world, SimClock.current_tick]
	_card = source.card_size()
	_positions.clear()
	_edges.clear()
	_spouse_edges.clear()
	_distant_marriages.clear()
	_partner_of.clear()
	_child_anchor.clear()
	_hidden_counts.clear()
	_headings.clear()
	_cursor_x = 0.0

	if source.is_generational():
		_layout_generational()
		_settle_bounds()
		return

	var visited := {}
	var row_roots := _layout_roots()
	# Outside focus mode the roots are four unrelated trees — one per kind of
	# institution — so they stack down the screen instead of running off the side
	# of it. In focus mode the roots are all ancestors of one subject and belong
	# on the same row.
	var stack_vertically := not _focus_active and row_roots.size() > 1
	_row_base = 0
	for root_id in row_roots:
		if stack_vertically:
			_cursor_x = 0.0
			if source.root_heading(root_id) != "":
				_headings.append([source.root_heading(root_id), _row_base * ROW_HEIGHT])
		_deepest_row = _row_base
		_place(root_id, _row_base, visited)
		if stack_vertically:
			_row_base = _deepest_row + 2

	_settle_bounds()


func _settle_bounds() -> void:
	_bounds = Rect2()
	var first := true
	for id in _positions:
		var rect := Rect2(_positions[id], _card)
		_bounds = rect if first else _bounds.merge(rect)
		first = false
	if not _headings.is_empty():
		_bounds = _bounds.grow_side(SIDE_TOP, HEADING_LIFT)
	_sort_into_bands()
	_lit_for = &"?"
	queue_redraw()


## Cards and lines by where they are, so that a screenful is found without
## looking through everybody who ever lived, or through everybody of one age.
var _cards_in: Dictionary = {}       # row -> ids, from left to right
var _lefts_in: Dictionary = {}       # row -> the left edges of those cards
var _lines_in: Dictionary = {}       # Vector2i(column, row) -> indices into _edges
## Which of a couple stands on the left, and with whom.
var _beside: Dictionary = {}         # id -> partner to the right
## The course of every descent line, in the chart's own measure.
var _paths: Array[PackedVector2Array] = []
## How wide a stretch of a row one entry of _lines_in answers for.
const COLUMN := 700.0


func _band(y: float) -> int:
	return int(floorf(y / ROW_HEIGHT))


func _sort_into_bands() -> void:
	_cards_in.clear()
	_lefts_in.clear()
	_lines_in.clear()
	_beside.clear()
	for pair: Array in _spouse_edges:
		if _positions.has(pair[0]) and _positions.has(pair[1]):
			_beside[pair[0]] = pair[1]
	for id: StringName in _positions:
		var row := _band(_positions[id].y)
		if not _cards_in.has(row):
			_cards_in[row] = []
		_cards_in[row].append(id)
	for row: int in _cards_in:
		var ids: Array = _cards_in[row]
		ids.sort_custom(func(a: StringName, b: StringName) -> bool:
			return _positions[a].x < _positions[b].x)
		var lefts := PackedFloat32Array()
		for id: StringName in ids:
			lefts.append(_positions[id].x)
		_lefts_in[row] = lefts
	_find_paths()
	for i in _paths.size():
		var path := _paths[i]
		for k in range(1, path.size()):
			var a := path[k - 1].min(path[k])
			var b := path[k - 1].max(path[k])
			for row in range(_band(a.y), _band(b.y - 0.5) + 1):
				for column in range(int(floorf(a.x / COLUMN)), int(floorf(b.x / COLUMN)) + 1):
					var cell := Vector2i(column, row)
					if not _lines_in.has(cell):
						_lines_in[cell] = []
					var there: Array = _lines_in[cell]
					if there.is_empty() or there[-1] != i:
						there.append(i)


## The cards of a row that reach into a stretch of it, from left to right.
func _cards_between(row: int, from_x: float, to_x: float) -> Array:
	if not _cards_in.has(row):
		return []
	var lefts: PackedFloat32Array = _lefts_in[row]
	return (_cards_in[row] as Array).slice(lefts.bsearch(from_x - _card.x), lefts.bsearch(to_x, false))


# ------------------------------------------------------ the way of the lines

## A descent line goes down from the parents, level in the gap below them, and
## down into the child. If there are rows to pass on the way it goes between
## their cards: run straight behind them, it came out below a stranger's card
## and read as their child. And no two families' lines may lie on one another,
## level or upright, or two strangers seem to share a parent: every upright has a
## place of its own between the cards, and level runs that would meet are drawn
## at different heights.

## The least there is between a line and a card it passes.
const LINE_MARGIN := 7.0
## The least there is between two families' lines side by side.
const LINE_APART := 5.0
## How far a line may go out of its way to pass several rows in one straight
## drop. Beyond that it takes each row at the nearest opening.
const STRAIGHT_DETOUR := 300.0
## Level runs ending closer than this to one another are not put end to end at
## one height, where they would read as one.
const RUN_CLEARANCE := 40.0
## The part of the gap between two rows that level runs may use, from the top,
## and how far apart they are when there is room.
const RUNS_FROM := 0.17
const RUNS_TO := 0.84
const RUN_SPACING := 11.0

## Uprights placed so far: gap -> { x in steps of LINE_APART -> [[x, family], …] }.
var _uprights: Dictionary = {}
## How far beside the middle of its card a line comes down.
var _arrives := PackedFloat32Array()
const ARRIVALS: Array[float] = [0.0, 6.0, -6.0, 12.0, -12.0, 18.0, -18.0]


func _find_paths() -> void:
	_paths.clear()
	_paths.resize(_edges.size())
	_arrives.resize(_edges.size())
	_arrives.fill(0.0)
	_uprights.clear()
	# A family is whatever hangs from one point: the couple, not one of the two.
	var family_of := PackedInt32Array()
	family_of.resize(_edges.size())
	var families := {}
	var long: Array[int] = []
	for i in _edges.size():
		if not _positions.has(_edges[i][0]) or not _positions.has(_edges[i][1]):
			family_of[i] = -1
			continue
		var from := _hangs_from(i)
		if not families.has(from):
			families[from] = families.size()
		var family: int = families[from]
		family_of[i] = family
		_take(_band(from.y), from.x, family)
		if _band(_ends_at(i).y) - _band(from.y) > 1:
			long.append(i)
	# A line comes down into the middle of the card, or a little beside it if a
	# stranger's stands there already.
	for i in _edges.size():
		if family_of[i] < 0:
			continue
		var gap := _band(_ends_at(i).y) - 1
		# All but under the parents already: straight down, rather than a line with
		# a kink too small to be one on purpose.
		var aside := _hangs_from(i).x - _ends_at(i).x
		_arrives[i] = aside if absf(aside) <= ARRIVALS[-2] else 0.0
		if not _is_free(gap, _ends_at(i).x, family_of[i]):
			for shift: float in ARRIVALS:
				_arrives[i] = shift
				if _is_free(gap, _ends_at(i).x, family_of[i]):
					break
		_take(gap, _ends_at(i).x, family_of[i])
	# The shortest first: they have the least choice.
	long.sort_custom(func(a: int, b: int) -> bool:
		var da: float = _ends_at(a).y - _hangs_from(a).y
		var db: float = _ends_at(b).y - _hangs_from(b).y
		return da < db if da != db else a < b)
	var passes := {}         # edge -> x in every row it passes
	for i in long:
		passes[i] = _pass_rows(i, family_of[i])

	# The level runs of every gap: [from x, to x, family, edge, which of its runs].
	var runs_in := {}
	for i in _edges.size():
		if family_of[i] < 0:
			continue
		var x := _hangs_from(i).x
		var gap := _band(_hangs_from(i).y)
		var stops: PackedFloat32Array = passes.get(i, PackedFloat32Array())
		for k in stops.size() + 1:
			var next: float = stops[k] if k < stops.size() else _ends_at(i).x
			if not is_equal_approx(x, next):
				if not runs_in.has(gap + k):
					runs_in[gap + k] = []
				runs_in[gap + k].append([minf(x, next), maxf(x, next), family_of[i], i, k])
			x = next
	var heights := {}        # Vector2i(edge, which run) -> y
	for gap: int in runs_in:
		_set_heights(gap, runs_in[gap], heights)

	for i in _edges.size():
		if family_of[i] < 0:
			continue
		var from := _hangs_from(i)
		var to := _ends_at(i)
		var path := PackedVector2Array([from])
		var stops: PackedFloat32Array = passes.get(i, PackedFloat32Array())
		var x := from.x
		for k in stops.size() + 1:
			var key := Vector2i(i, k)
			if heights.has(key):
				var y: float = heights[key]
				path.append(Vector2(x, y))
				x = stops[k] if k < stops.size() else to.x
				path.append(Vector2(x, y))
		path.append(to)
		_paths[i] = path


## Where a line leaves its parents. Children descend from between them, not from
## one of them.
func _hangs_from(edge: int) -> Vector2:
	var parent: StringName = _edges[edge][0]
	var at: Vector2 = _positions[parent]
	return Vector2(_child_anchor.get(parent, at.x + _card.x * 0.5), at.y + _card.y)


func _ends_at(edge: int) -> Vector2:
	return _positions[_edges[edge][1]] + Vector2(_card.x * 0.5 + _arrives[edge], 0.0)


func _take(gap: int, x: float, family: int) -> void:
	if not _uprights.has(gap):
		_uprights[gap] = {}
	var step := int(floorf(x / LINE_APART))
	if not _uprights[gap].has(step):
		_uprights[gap][step] = []
	_uprights[gap][step].append([x, family])


func _is_free(gap: int, x: float, family: int) -> bool:
	var taken: Dictionary = _uprights.get(gap, {})
	var step := int(floorf(x / LINE_APART))
	for near in range(step - 1, step + 2):
		for other: Array in taken.get(near, []):
			if other[1] != family and absf(float(other[0]) - x) < LINE_APART - 0.01:
				return false
	return true


## Where a line crosses each row between its parents and its child.
func _pass_rows(edge: int, family: int) -> PackedFloat32Array:
	var top := _band(_hangs_from(edge).y) + 1
	var bottom := _band(_ends_at(edge).y)
	var wanted := _ends_at(edge).x
	var out := PackedFloat32Array()
	var straight := _opening_near(top, bottom, wanted, family)
	if absf(straight - wanted) <= STRAIGHT_DETOUR:
		for row in range(top, bottom):
			out.append(straight)
	else:
		# From the child upward, keeping to one upright as long as it will do.
		var x := wanted
		for row in range(bottom - 1, top - 1, -1):
			x = _opening_near(row, row + 1, x, family)
			out.append(x)
		out.reverse()
	for k in out.size():
		_take(top + k - 1, out[k], family)
		_take(top + k, out[k], family)
	return out


## The nearest place to `x` where a line can pass every row from `top` to before
## `bottom` without touching a card or lying on another family's line.
func _opening_near(top: int, bottom: int, x: float, family: int) -> float:
	var found := x
	var nearest := INF
	for side: float in [-1.0, 1.0]:
		var at := x
		for attempt in 400:
			var clear := _clear_of(top, bottom, at, side)
			if absf(clear - x) >= nearest:
				break
			if clear != at:
				at = clear
				continue
			var free := true
			for gap in range(top - 1, bottom):
				if not _is_free(gap, at, family):
					free = false
					break
			if free:
				found = at
				nearest = absf(at - x)
				break
			at += side * LINE_APART
	return found


## The nearest place on one side of `x`, or `x` itself, that no card covers.
func _clear_of(top: int, bottom: int, x: float, side: float) -> float:
	for step in 400:
		var moved := false
		for row in range(top, bottom):
			if not _lefts_in.has(row):
				continue
			var lefts: PackedFloat32Array = _lefts_in[row]
			var at := lefts.bsearch(x + LINE_MARGIN) - 1
			if at >= 0 and x < lefts[at] + _card.x + LINE_MARGIN - 0.01:
				x = lefts[at] - LINE_MARGIN if side < 0.0 else lefts[at] + _card.x + LINE_MARGIN
				moved = true
		if not moved:
			break
	return x


## Gives the level runs of one gap their heights: one height to a family's runs
## where they meet, different ones to strangers' runs that would touch.
func _set_heights(gap: int, runs: Array, heights: Dictionary) -> void:
	runs.sort_custom(func(a: Array, b: Array) -> bool:
		if a[2] != b[2]:
			return a[2] < b[2]
		return a[0] < b[0] if a[0] != b[0] else a[3] < b[3])
	var stretches: Array = []        # [from x, to x, runs, lane]
	var last_family := -1
	for run: Array in runs:
		if run[2] == last_family and run[0] <= stretches[-1][1] + LINE_APART:
			stretches[-1][1] = maxf(stretches[-1][1], run[1])
			stretches[-1][2].append(run)
		else:
			stretches.append([run[0], run[1], [run], 0])
		last_family = run[2]
	stretches.sort_custom(func(a: Array, b: Array) -> bool:
		return a[0] < b[0] if a[0] != b[0] else a[2][0][3] < b[2][0][3])
	# Taken from the left, each goes into the first lane that is free again. Where
	# nothing reaches across, the count starts afresh, so that one crowded place
	# does not press the lines of the whole row together.
	var crowd: Array = []
	var lane_ends: Array[float] = []
	var reach := -INF
	for stretch: Array in stretches:
		if stretch[0] > reach + RUN_CLEARANCE:
			_settle_crowd(gap, crowd, lane_ends.size(), heights)
			crowd = []
			lane_ends = []
		var lane := -1
		for k in lane_ends.size():
			if lane_ends[k] + RUN_CLEARANCE < stretch[0]:
				lane = k
				break
		if lane < 0:
			lane = lane_ends.size()
			lane_ends.append(0.0)
		lane_ends[lane] = stretch[1]
		stretch[3] = lane
		crowd.append(stretch)
		reach = maxf(reach, stretch[1])
	_settle_crowd(gap, crowd, lane_ends.size(), heights)


func _settle_crowd(gap: int, crowd: Array, lanes: int, heights: Dictionary) -> void:
	if crowd.is_empty():
		return
	var room := ROW_HEIGHT - _card.y
	var apart := minf(RUN_SPACING, room * (RUNS_TO - RUNS_FROM) / maxf(1.0, lanes - 1.0))
	var first := gap * ROW_HEIGHT + _card.y + room * (RUNS_FROM + RUNS_TO) * 0.5 \
		- apart * (lanes - 1) * 0.5
	for stretch: Array in crowd:
		for run: Array in stretch[2]:
			heights[Vector2i(run[3], run[4])] = first + apart * float(stretch[3])


# ------------------------------------------------------- generational layout

## Horizontal room between two households on the same row.
const GEN_H_GAP := 46.0
## Sweeps spent reducing crossings, and then straightening descent lines. Both
## are heuristics; a couple of passes buys most of the legibility.
const ORDER_SWEEPS := 4
const PLACE_PASSES := 8
## Guard against a record where somebody is their own remote in-law, which would
## otherwise keep pushing rows down forever.
const MAX_ROW_PASSES := 80


## Lays the whole family out by generation, as one chart.
##
## The old layout drew a tree per founding couple, and a person who married into
## another house appeared twice — once beside their partner and once at the head
## of their own line — so the marriage that joined the two families read as a
## coincidence of names. Here each person belongs to exactly one household, each
## household sits on the row of its latest-born member, and the marriage lines
## are what hold the houses together.
func _layout_generational() -> void:
	var ids := _generational_ids()
	if ids.is_empty():
		return

	# Who each person hangs from. Usually a parent, but when the parent is not
	# being drawn — the spine skips everyone who never held a house, and focus
	# mode skips everyone outside it — the line runs to the nearest ancestor who
	# is, so the chain stays connected instead of falling apart into fragments.
	var link_parent := {}
	for id in ids:
		var anchor := _nearest_drawn_ancestor(id)
		if anchor != &"":
			link_parent[id] = anchor

	var unit_of := {}          # person id -> index of the household they are in
	var units: Array = []      # each entry is one or two person ids
	var rows: Array[int] = []
	# A family that married back into itself can put a couple both above and
	# below their own kin, and then no row suits them. Such a pair is drawn
	# apart, joined by the broken line of any other marriage.
	var apart := {}
	for attempt in 6:
		unit_of = {}
		units = []
		_group_households(ids, apart, unit_of, units)
		rows = _unit_rows(units, unit_of, link_parent)
		var settled := true
		for child_id in link_parent:
			var i: int = unit_of[link_parent[child_id]]
			var j: int = unit_of[child_id]
			if rows[j] > rows[i]:
				continue
			for unit in [i, j]:
				if units[unit].size() > 1:
					settled = false
					for member in units[unit]:
						apart[member] = true
		if settled:
			break
	var parents_of := {}
	var children_of := {}
	_unit_links(unit_of, link_parent, parents_of, children_of)

	var by_row := {}
	for i in units.size():
		var list: Array = by_row.get(rows[i], [])
		list.append(i)
		by_row[rows[i]] = list
	var row_keys: Array = by_row.keys()
	row_keys.sort()

	var order := _order_rows(by_row, row_keys, parents_of, children_of)
	var widths: Array[float] = []
	for i in units.size():
		widths.append(_card.x * units[i].size() + SPOUSE_GAP * (units[i].size() - 1))
	var x := _place_rows(by_row, row_keys, parents_of, children_of, widths)

	_commit_units(units, unit_of, rows, x, widths, ids, link_parent)


func _group_households(ids: Array[StringName], apart: Dictionary, unit_of: Dictionary,
		units: Array) -> void:
	for id in ids:
		if unit_of.has(id):
			continue
		var members: Array[StringName] = [id]
		unit_of[id] = units.size()
		# The spine is the line of heads. The people who married into it are
		# exactly the ones it leaves out, so there is no partner to draw beside
		# anybody — which is most of what makes it readable.
		if not _spine_only() and not apart.has(id):
			for spouse_id in source.spouses(id):
				if unit_of.has(spouse_id) or apart.has(spouse_id) or not _in_scope(spouse_id):
					continue
				members.append(spouse_id)
				unit_of[spouse_id] = units.size()
				break          # one partner per household keeps the row honest
		units.append(members)


## True while the reduced view is the one being drawn. Settled once per layout in
## _generational_ids(), because it is asked once per person after that.
var _spine_active := false


func _spine_only() -> bool:
	return _spine_active


func _generational_ids() -> Array[StringName]:
	_scope.clear()
	_spine_active = false
	var out: Array[StringName] = []
	if _focus_active:
		for id in _visible_ids:
			if source.exists(id):
				out.append(id)
	elif spine_mode:
		for id in source.spine_ids():
			if source.exists(id):
				out.append(id)
		_spine_active = not out.is_empty()
	if out.is_empty():
		for id in source.all_ids():
			if source.exists(id):
				out.append(id)
	for id in out:
		_scope[id] = true
	return out


func _in_scope(id: StringName) -> bool:
	return _scope.has(id)


## The closest person above this one who is actually being drawn. In the full
## chart that is simply a parent; in the spine it may be a great-grandparent,
## because the generations in between never held anything.
const ANCESTOR_SEARCH_DEPTH := 10


func _nearest_drawn_ancestor(id: StringName) -> StringName:
	var frontier: Array = [[id, 0]]
	var seen := {}
	while not frontier.is_empty():
		var entry: Array = frontier.pop_front()
		var current: StringName = entry[0]
		var depth: int = entry[1]
		if depth > ANCESTOR_SEARCH_DEPTH or seen.has(current):
			continue
		seen[current] = true
		if depth > 0 and _in_scope(current):
			return current
		var parents := source.parents(current)
		if _kin_focus and parents.size() > 1 and parents[1] == source.line_parent(current):
			# A person's own chart follows the family they were born to, though it
			# came to them through their mother.
			parents.reverse()
		for parent_id in parents:
			frontier.append([parent_id, depth + 1])
	return &""


## A household sits one row below the household of its parents. That is not the
## same as the generation of the people in it: marrying someone a generation
## older puts the pair on one row, and their children have to clear both.
func _unit_rows(units: Array, unit_of: Dictionary, link_parent: Dictionary) -> Array[int]:
	var rows: Array[int] = []
	for members in units:
		var deepest := 0
		for member in members:
			deepest = maxi(deepest, _generation_of(member))
		rows.append(deepest)

	for pass_index in MAX_ROW_PASSES:
		var moved := false
		for child_id in link_parent:
			var j: int = unit_of.get(child_id, -1)
			var i: int = unit_of.get(link_parent[child_id], -1)
			if i < 0 or j < 0 or i == j:
				continue
			if rows[j] <= rows[i]:
				rows[j] = rows[i] + 1
				moved = true
		if not moved:
			break

	var earliest := 0
	for r in rows:
		earliest = mini(earliest, r)
	if earliest != 0:
		for i in rows.size():
			rows[i] -= earliest
	return rows


## Which row a person belongs on. Normally the band of time they were born in;
## in a kinship chart, their remove from the source of the line, so the rows are
## the generations of that one descent and nothing is left standing in a gap.
func _generation_of(id: StringName) -> int:
	if _row_hint.has(id):
		return int(_row_hint[id])
	return source.generation(id)


func _unit_links(unit_of: Dictionary, link_parent: Dictionary, parents_of: Dictionary,
		children_of: Dictionary) -> void:
	for child_id in link_parent:
		var j: int = unit_of.get(child_id, -1)
		var i: int = unit_of.get(link_parent[child_id], -1)
		if i < 0 or j < 0 or i == j:
			continue
		var kids: Array = children_of.get(i, [])
		if not kids.has(j):
			kids.append(j)
			children_of[i] = kids
		var folks: Array = parents_of.get(j, [])
		if not folks.has(i):
			folks.append(i)
			parents_of[j] = folks


## Orders each row so lines cross as little as they cheaply can: repeatedly sort
## every row by the average position of what it connects to on the row above,
## then on the row below.
func _order_rows(by_row: Dictionary, row_keys: Array, parents_of: Dictionary,
		children_of: Dictionary) -> Dictionary:
	var order := {}
	for key in row_keys:
		var list: Array = by_row[key]
		for k in list.size():
			order[list[k]] = k

	for sweep in ORDER_SWEEPS:
		var downward := sweep % 2 == 0
		var keys: Array = row_keys.duplicate()
		if not downward:
			keys.reverse()
		var neighbours: Dictionary = parents_of if downward else children_of
		for key in keys:
			var list: Array = by_row[key]
			list.sort_custom(func(a, b):
				return _barycentre(a, neighbours, order) < _barycentre(b, neighbours, order))
			for k in list.size():
				order[list[k]] = k
			by_row[key] = list
	return order


func _barycentre(unit: int, neighbours: Dictionary, order: Dictionary) -> float:
	var linked: Array = neighbours.get(unit, [])
	if linked.is_empty():
		return float(order.get(unit, 0))
	var total := 0.0
	for other in linked:
		total += float(order.get(other, 0))
	return total / float(linked.size())


## Places each row left to right, pulling every household toward the middle of
## what it is joined to without ever letting it overtake its neighbour.
func _place_rows(by_row: Dictionary, row_keys: Array, parents_of: Dictionary,
		children_of: Dictionary, widths: Array[float]) -> Dictionary:
	var x := {}
	for key in row_keys:
		var cursor := 0.0
		for i in by_row[key]:
			x[i] = cursor
			cursor += widths[i] + GEN_H_GAP

	for pass_index in PLACE_PASSES:
		var downward := pass_index % 2 == 0
		var keys: Array = row_keys.duplicate()
		if not downward:
			keys.reverse()
		var neighbours: Dictionary = parents_of if downward else children_of
		for key in keys:
			var list: Array = by_row[key]
			var desired := {}
			for i: int in list:
				desired[i] = _desired_x(i, neighbours, x, widths)
			# While there are passes to come the row may still change its order, to
			# stand as its kin stand now rather than as they were first counted.
			if pass_index < PLACE_PASSES - 2:
				list.sort_custom(func(a: int, b: int) -> bool:
					var ma: float = desired[a] + widths[a] * 0.5
					var mb: float = desired[b] + widths[b] * 0.5
					return ma < mb if ma != mb else a < b)
			_settle_row(list, desired, widths, x)
	return x


## Stands a row in its order as near as it can be to where each household wants
## to be. Those that want the same place share the difference between them, to
## both sides; pushed only to the right they walked the row further out at every
## pass, and left the chart mostly empty.
func _settle_row(list: Array, desired: Dictionary, widths: Array[float], x: Dictionary) -> void:
	var blocks: Array = []           # [sum of wishes, how many] with the spacing taken out
	var offset := 0.0
	for i: int in list:
		blocks.append([desired[i] - offset, 1])
		offset += widths[i] + GEN_H_GAP
		while blocks.size() > 1 \
				and blocks[-2][0] / blocks[-2][1] > blocks[-1][0] / blocks[-1][1]:
			var last: Array = blocks.pop_back()
			blocks[-1][0] += last[0]
			blocks[-1][1] += last[1]
	offset = 0.0
	var k := 0
	for block: Array in blocks:
		for n: int in block[1]:
			x[list[k]] = block[0] / block[1] + offset
			offset += widths[list[k]] + GEN_H_GAP
			k += 1


func _desired_x(unit: int, neighbours: Dictionary, x: Dictionary,
		widths: Array[float]) -> float:
	var linked: Array = neighbours.get(unit, [])
	if linked.is_empty():
		return float(x.get(unit, 0.0))
	var total := 0.0
	for other in linked:
		total += float(x.get(other, 0.0)) + widths[other] * 0.5
	return total / float(linked.size()) - widths[unit] * 0.5


func _commit_units(units: Array, unit_of: Dictionary, rows: Array[int], x: Dictionary,
		widths: Array[float], ids: Array[StringName], link_parent: Dictionary) -> void:
	var leftmost := INF
	for i in units.size():
		leftmost = minf(leftmost, float(x.get(i, 0.0)))
	if leftmost == INF:
		leftmost = 0.0

	for i in units.size():
		var members: Array = units[i]
		var left: float = float(x.get(i, 0.0)) - leftmost
		var y: float = rows[i] * ROW_HEIGHT
		for k in members.size():
			_positions[members[k]] = Vector2(left + k * (_card.x + SPOUSE_GAP), y)
		var centre: float = left + widths[i] * 0.5
		for member in members:
			_child_anchor[member] = centre
		if members.size() == 2:
			_spouse_edges.append([members[0], members[1]])
			_partner_of[members[0]] = members[1]
			_partner_of[members[1]] = members[0]

	# One descent line per person, hung from the middle of the household above.
	for id in ids:
		if not unit_of.has(id) or not link_parent.has(id):
			continue
		var anchor: StringName = link_parent[id]
		if unit_of.get(anchor, -1) == unit_of[id]:
			continue
		_edges.append([anchor, id])

	# Every other marriage: a second match after a widowing, or one to somebody
	# who heads a household of their own and is drawn there instead. Recorded
	# once per pair, from whichever of the two comes first by id.
	for id in ids:
		if not _positions.has(id):
			continue
		for spouse_id in source.spouses(id):
			if _partner_of.get(id, &"") == spouse_id or not _positions.has(spouse_id):
				continue
			if String(id) > String(spouse_id):
				continue
			_distant_marriages.append([id, spouse_id])


## In focus mode the tree is rooted at the highest visible ancestor rather than
## at the world's founders, so the subject sits in a readable amount of context.
func _layout_roots() -> Array[StringName]:
	if not _focus_active:
		return source.roots()
	var out: Array[StringName] = []
	for id in _visible_ids:
		var has_visible_parent := false
		for parent_id in source.parents(id):
			if _visible_ids.has(parent_id):
				has_visible_parent = true
				break
		if not has_visible_parent:
			out.append(id)
	return out


func _place(id: StringName, depth: int, visited: Dictionary) -> float:
	if visited.has(id) or not source.exists(id):
		return -1.0
	if _focus_active and not _visible_ids.has(id):
		return -1.0
	visited[id] = true
	_deepest_row = maxi(_deepest_row, depth)

	# A married pair is laid out as one unit, with their children hanging from
	# between them — which is what makes the tree read as a family rather than as
	# two unrelated lines that happen to produce the same child.
	var partner := _partner_to_draw(id, visited)
	if partner != &"":
		visited[partner] = true
		_partner_of[id] = partner
		_spouse_edges.append([id, partner])

	var unit_width: float = _card.x if partner == &"" \
		else _card.x * 2.0 + SPOUSE_GAP

	var child_centres: Array[float] = []
	if not _collapsed.has(id):
		for child_id in source.children(id):
			var cx := _place(child_id, depth + 1, visited)
			if cx >= 0.0:
				child_centres.append(cx)
				_edges.append([id, child_id])
	else:
		_hidden_counts[id] = _count_descendants(id)

	var centre_x: float
	if child_centres.is_empty():
		centre_x = _cursor_x + unit_width * 0.5
		_cursor_x += unit_width + H_GAP
	else:
		centre_x = (child_centres[0] + child_centres[child_centres.size() - 1]) * 0.5
		# A parent narrower than its children must not overlap the row beside it.
		_cursor_x = maxf(_cursor_x, centre_x + unit_width * 0.5 + H_GAP)

	var left := centre_x - unit_width * 0.5
	_positions[id] = Vector2(left, depth * ROW_HEIGHT)
	if partner != &"":
		_positions[partner] = Vector2(left + _card.x + SPOUSE_GAP, depth * ROW_HEIGHT)
	_child_anchor[id] = centre_x
	return centre_x


## The spouse to draw beside this person: one that exists, is not already placed
## elsewhere in the tree, and is visible under the current focus.
func _partner_to_draw(id: StringName, visited: Dictionary) -> StringName:
	for spouse_id in source.spouses(id):
		if visited.has(spouse_id) or not source.exists(spouse_id):
			continue
		if _focus_active and not _visible_ids.has(spouse_id):
			continue
		# Somebody with descendants of their own belongs at the head of their own
		# line rather than tucked beside a partner.
		if not source.children(spouse_id).is_empty():
			continue
		return spouse_id
	return &""


func _count_descendants(id: StringName) -> int:
	var total := 0
	var frontier: Array[StringName] = source.children(id)
	var seen := {}
	while not frontier.is_empty():
		var current: StringName = frontier.pop_back()
		if seen.has(current) or not source.exists(current):
			continue
		seen[current] = true
		total += 1
		frontier.append_array(source.children(current))
	return total


# -------------------------------------------------------------- focus mode

## Shows one subject with their ancestry and a bounded number of generations of
## descendants, instead of every branch in the world at once.
func focus_on(id: StringName, ancestor_depth: int = 12, descendant_depth: int = 3) -> void:
	if not source.exists(id):
		return
	_visible_ids.clear()
	_visible_ids[id] = true

	var up: Array = [[id, 0]]
	while not up.is_empty():
		var entry: Array = up.pop_front()
		if entry[1] >= ancestor_depth:
			continue
		for parent_id in source.parents(entry[0]):
			if not _visible_ids.has(parent_id) and source.exists(parent_id):
				_visible_ids[parent_id] = true
				up.append([parent_id, entry[1] + 1])

	var down: Array = [[id, 0]]
	while not down.is_empty():
		var entry: Array = down.pop_front()
		if entry[1] >= descendant_depth:
			continue
		for child_id in source.children(entry[0]):
			if not _visible_ids.has(child_id) and source.exists(child_id):
				_visible_ids[child_id] = true
				down.append([child_id, entry[1] + 1])

	# Siblings give a focused subject somewhere to sit; without them a lone
	# descendant line reads as though nobody else ever existed.
	for parent_id in source.parents(id):
		for sibling_id in source.children(parent_id):
			if source.exists(sibling_id):
				_visible_ids[sibling_id] = true

	# Nobody visible should be shown without the person they married — and with
	# their partner comes the partner's parents, because in a world where houses
	# only meet by marriage that line is the join between two families and the
	# reason the subject exists at all.
	for visible_id in _visible_ids.keys():
		for spouse_id in source.spouses(visible_id):
			if not source.exists(spouse_id):
				continue
			_visible_ids[spouse_id] = true
			for in_law_id in source.parents(spouse_id):
				if source.exists(in_law_id):
					_visible_ids[in_law_id] = true

	_focus_active = true
	_kin_focus = false
	_kin_of = &""
	_row_hint.clear()
	selected_id = id
	rebuild()
	# Focus mode exists to be legible, so it opens at reading zoom rather than
	# inheriting however far out the whole-tree view happened to be.
	view_zoom = clampf(1.0, min_zoom, max_zoom)
	center_on_node(id)


## How far a person's own chart reaches: every ancestor for this many generations
## up, and children's children below. Followed without a limit, both sides of six
## centuries of marriages are two thousand cards.
const KIN_UP := 3
const KIN_DOWN := 2
## Brothers and sisters are drawn beside the subject and beside the parents.
const KIN_SIBLINGS := 2
## And how much further one press goes back along the line itself.
const KIN_STEP := 4
const KIN_ZOOM := 0.8
const KIN_VERTICAL_ANCHOR := 0.46

## Whose chart it is, and how far back along their line it has been taken.
var _kin_of: StringName = &""
var _kin_line := KIN_UP


## The people a kinship chart shows, and the row each of them belongs on.
##
## Everybody within reach: parents, grandparents and theirs; brothers and
## sisters, aunts and uncles; those they married; children and children's
## children. Never cousins, because a chart that follows every uncle's children is
## the whole family tree again. Beyond the great-grandparents it goes on as one
## line — the family the subject was born to, a couple to a generation — for
## `line` generations in all.
##
## Rows mean remove from the top of the chart rather than a band of time, which
## keeps it from leaving a whole row empty whenever somebody married across the
## generations. Where two routes disagree — a family that married back into itself
## puts the same person at two different removes — the higher one wins, so the
## line only ever runs downward.
static func kin_scope(from: LineageSource, id: StringName, line := KIN_UP) -> Dictionary:
	var rows := {}
	if from == null or not from.exists(id):
		return rows

	var above := {id: 0}
	var frontier: Array = [id]
	while not frontier.is_empty():
		var current: StringName = frontier.pop_front()
		var step: int = int(above[current]) + 1
		for parent_id in from.parents(current):
			if not from.exists(parent_id) or parent_id == id:
				continue
			# Past the great-grandparents only the line goes on, and beside each of
			# it whoever they had the next one with.
			if step > KIN_UP and (step > line or not _on_the_line(from, id, current)):
				continue
			if above.has(parent_id) and int(above[parent_id]) >= step:
				continue
			above[parent_id] = step
			frontier.append(parent_id)

	var top := 0
	for ancestor_id: StringName in above:
		top = maxi(top, int(above[ancestor_id]))
	for ancestor_id: StringName in above:
		rows[ancestor_id] = top - int(above[ancestor_id])
	for ancestor_id: StringName in above:
		var step: int = above[ancestor_id]
		if step > KIN_SIBLINGS:
			continue
		var row: int = rows[ancestor_id]
		for child_id in from.children(ancestor_id):
			if not above.has(child_id) and from.exists(child_id):
				rows[child_id] = maxi(int(rows.get(child_id, row + 1)), row + 1)
		if step < KIN_SIBLINGS:
			_seat_spouses(from, ancestor_id, row, above, rows)

	# Downward from the subject: each generation, and whom it married.
	var generation: Array[StringName] = [id]
	for step in range(1, KIN_DOWN + 1):
		var next: Array[StringName] = []
		for parent_id in generation:
			for child_id in from.children(parent_id):
				if above.has(child_id) or not from.exists(child_id) or next.has(child_id):
					continue
				rows[child_id] = maxi(int(rows.get(child_id, top + step)), top + step)
				next.append(child_id)
				if step < KIN_DOWN:
					_seat_spouses(from, child_id, top + step, above, rows)
		generation = next
	return rows


static func _seat_spouses(from: LineageSource, id: StringName, row: int, above: Dictionary,
		rows: Dictionary) -> void:
	for spouse_id in from.spouses(id):
		if not above.has(spouse_id) and from.exists(spouse_id):
			rows[spouse_id] = maxi(int(rows.get(spouse_id, row)), row)


## Whether somebody is on the one line that runs up from the subject.
static func _on_the_line(from: LineageSource, id: StringName, wanted: StringName) -> bool:
	var walk := id
	var seen := {}
	while walk != &"" and not seen.has(walk):
		if walk == wanted:
			return true
		seen[walk] = true
		walk = from.line_parent(walk)
	return false


## One person's own chart.
func focus_on_kin(id: StringName) -> void:
	if source == null or not source.exists(id):
		return
	if not source.is_generational():
		focus_on(id)
		return
	if _kin_of != id:
		_kin_line = KIN_UP
	_kin_of = id
	if not _gather_kin():
		return
	_focus_active = true
	_kin_focus = true
	selected_id = id
	rebuild()
	# Opened far enough out to see several generations at once, and with the
	# subject below the middle, because the half worth reading first is the one
	# above them.
	view_zoom = clampf(KIN_ZOOM, min_zoom, max_zoom)
	center_on_node(id, KIN_VERTICAL_ANCHOR)


func _gather_kin() -> bool:
	var rows := kin_scope(source, _kin_of, _kin_line)
	if rows.is_empty():
		return false
	_visible_ids.clear()
	_row_hint.clear()
	for person_id: StringName in rows:
		_visible_ids[person_id] = true
		_row_hint[person_id] = rows[person_id]
	return true


## Whether the line goes further back than the chart does.
func can_reach_back() -> bool:
	if not is_kin_focus():
		return false
	var walk := _kin_of
	for step in _kin_line + 1:
		walk = source.line_parent(walk)
		if walk == &"" or not source.exists(walk):
			return false
	return true


## A few generations more along the line, and the view moved up to where they are.
func reach_back() -> void:
	if not can_reach_back():
		return
	var walk := _kin_of
	for step in _kin_line:
		walk = source.line_parent(walk)
	grow_above(walk, func():
		_kin_line += KIN_STEP
		_gather_kin())


## Lays the chart out again once `more` has made it reach further back than `top`,
## who stood highest in it until now, and goes up to where the new ones are.
func grow_above(top: StringName, more: Callable) -> void:
	var before: Vector2 = to_screen(_positions.get(top, Vector2(0.0, _bounds.position.y)))
	more.call()
	rebuild()
	if _positions.has(top):
		view_offset += before - to_screen(_positions[top])
		# Whoever stood at the top goes to the middle, with their forebears over them.
		_slide_to(Vector2(size.x * 0.5, size.y * 0.55) - before - _card * view_zoom * 0.5)


func clear_focus(lay_out := true) -> void:
	_focus_active = false
	_kin_focus = false
	_kin_of = &""
	_row_hint.clear()
	_visible_ids.clear()
	if not lay_out:
		return
	rebuild()
	frame_opening()


func is_focused() -> bool:
	return _focus_active


func is_kin_focus() -> bool:
	return _focus_active and _kin_focus


## Puts a node in the upper part of the view rather than the exact middle: the
## detail sheet covers the bottom, and a focused person's children are drawn
## below them, so dead-centring hides the half worth looking at.
const FOCUS_VERTICAL_ANCHOR := 0.30


func center_on_node(id: StringName, vertical_anchor: float = FOCUS_VERTICAL_ANCHOR) -> void:
	if not _positions.has(id):
		return
	# Centre the household, not one of its two halves.
	var anchor_x: float = _child_anchor.get(id, _positions[id].x + _card.x * 0.5)
	var target := Vector2(anchor_x, _positions[id].y + _card.y * 0.5)
	view_offset = Vector2(size.x * 0.5, size.y * vertical_anchor) - target * view_zoom
	queue_redraw()


## The zoom a chart opens at: the smallest text on a card is sixteen units there,
## the least a phone can show legibly.
const READABLE_ZOOM := 0.9
## Where a chart opens when it is too large to be seen whole: the middle, a
## little low, because what lies above somebody is their history.
const OPENING_ANCHOR := 0.62
## What is left clear above the first row.
const TOP_MARGIN := 28.0

## Whoever the chart should open on, set by the screen: the present ruler, the
## strongest family. A chart six centuries deep has no useful middle.
var opening_id: StringName = &""
var _opened_at := Transform2D()


## Shows the whole chart if it can be read whole, and otherwise the part of it
## that matters now.
func frame_opening() -> void:
	if size.x < 1.0 or size.y < 1.0 or _positions.is_empty():
		return
	var whole := (_bounds.size + Vector2(40.0, 56.0)) * READABLE_ZOOM
	if not _positions.has(opening_id) or (whole.x <= size.x and whole.y <= size.y):
		frame_all()
	else:
		view_zoom = READABLE_ZOOM
		center_on_node(opening_id, OPENING_ANCHOR)
		_keep_chart_in_view()
		_needs_framing = false
	_opened_at = Transform2D(0.0, Vector2.ONE * view_zoom, 0.0, view_offset)


## Lays the chart out again without losing the reader's place. Somebody who has
## not moved since it opened is shown the opening again, which may by now be on
## somebody else.
func rebuild_in_place() -> void:
	# No season has passed, so nobody has been born or married.
	if not _needs_framing and _laid_out_in == [GameState.world, SimClock.current_tick]:
		queue_redraw()
		return
	if is_kin_focus():
		_gather_kin()
	if _needs_framing or _positions.is_empty() or (not _focus_active and _is_as_opened()):
		rebuild()
		if not _focus_active:
			frame_opening()
		return
	var middle := to_world(size * 0.5) - _card * 0.5
	var nearest := &""
	var best := INF
	for id: StringName in _positions:
		var far: float = middle.distance_squared_to(_positions[id])
		if far < best:
			best = far
			nearest = id
	var before := to_screen(_positions[nearest])
	rebuild()
	if _positions.has(nearest):
		view_offset += before - to_screen(_positions[nearest])
	elif not _focus_active:
		frame_opening()


## Whether the chart stands where it was opened, untouched since.
func _is_as_opened() -> bool:
	return _opened_at == Transform2D(0.0, Vector2.ONE * view_zoom, 0.0, view_offset)


## Slides the view so there is no empty margin on a side where there is chart, nor
## ever one above it: a chart no taller than the screen is read from its top.
func _keep_chart_in_view() -> void:
	var from := to_screen(_bounds.position)
	var to := to_screen(_bounds.end)
	if to.y - from.y <= size.y - TOP_MARGIN:
		view_offset.y += TOP_MARGIN - from.y
	elif to.y < size.y - 48.0:
		view_offset.y += size.y - 48.0 - to.y
	elif from.y > TOP_MARGIN:
		view_offset.y += TOP_MARGIN - from.y
	if to.x - from.x > size.x:
		if to.x < size.x - 20.0:
			view_offset.x += size.x - 20.0 - to.x
		elif from.x > 20.0:
			view_offset.x += 20.0 - from.x
	queue_redraw()


## Moves the view, gently, if a card is off the screen or under something that
## covers the bottom of it.
func bring_into_view(id: StringName, covered: float = 0.0) -> void:
	if not _positions.has(id):
		return
	var rect := Rect2(to_screen(_positions[id]), _card * view_zoom)
	var free := Rect2(Vector2.ZERO, Vector2(size.x, size.y - covered)).grow(-12.0)
	var shift := Vector2.ZERO
	if rect.end.y > free.end.y or rect.position.y < free.position.y:
		shift.y = free.position.y + free.size.y * 0.42 - rect.get_center().y
	if rect.position.x < free.position.x:
		shift.x = free.position.x - rect.position.x
	elif rect.end.x > free.end.x:
		shift.x = free.end.x - rect.end.x
	_slide_to(shift)


func _slide_to(shift: Vector2) -> void:
	if shift == Vector2.ZERO:
		return
	_fling = Vector2.ZERO
	if not is_inside_tree():
		view_offset += shift
		return
	create_tween().tween_method(func(to: Vector2):
		view_offset = to
		queue_redraw(), view_offset, view_offset + shift, 0.2).set_ease(Tween.EASE_OUT)


## Fits the chart, but never shrinks it past the point where the names can be
## read — a tree small enough to fit a hundred boxes on a phone is a diagram of
## nothing — and never blows a small one up past full size.
func frame_all() -> void:
	if _bounds.size == Vector2.ZERO or size.x < 1.0 or size.y < 1.0:
		return
	var fit: float = minf(size.x / maxf(1.0, _bounds.size.x + 40.0),
		size.y / maxf(1.0, _bounds.size.y + 56.0))
	view_zoom = clampf(fit, READABLE_ZOOM, 1.0)

	var scaled := _bounds.size * view_zoom
	# Trees grow downward from their origin, so pin the top rather than centring
	# vertically and leaving the roots floating in the middle of the screen.
	view_offset = Vector2((size.x - scaled.x) * 0.5, TOP_MARGIN) - _bounds.position * view_zoom
	_needs_framing = false
	queue_redraw()


func toggle_collapse(id: StringName) -> void:
	if _collapsed.has(id):
		_collapsed.erase(id)
	else:
		_collapsed[id] = true
	rebuild()


# ------------------------------------------------------------------ drawing

## How long a redraw may spend making portraits. The rest follow over the next
## frames, their places held by their family's colour.
var portrait_budget_usec := 6000

## What the last redraw drew, for measuring.
var drawn_cards := 0
var drawn_lines := 0
## And how many it had to look at to find them.
var looked_at := 0

## Spent making portraits in this redraw. Only that is counted: on a slow
## phone the rest of a redraw may use up any allowance, and then no portrait
## would ever be made.
var _portraits_spent := 0
var _portraits_owed := false


func _draw_tree() -> void:
	if source == null:
		return
	drawn_cards = 0
	drawn_lines = 0
	looked_at = 0
	_portraits_spent = 0
	_portraits_owed = false
	_light_the_line()
	# Everything outside this, in the chart's own measure, is left alone.
	var seen := Rect2(to_world(Vector2.ZERO), size / view_zoom).grow(24.0 / view_zoom)
	var first_row := _band(seen.position.y)
	var last_row := _band(seen.end.y)

	# Marriages first, so descent lines cross over them rather than under. One
	# card further to the left is looked at, whose partner may be on the screen.
	var by_row := {}
	for row in range(first_row, last_row + 1):
		var cards := _cards_between(row, seen.position.x - SPOUSE_GAP, seen.end.x)
		by_row[row] = cards
		looked_at += cards.size()
		for id: StringName in cards:
			if not _beside.has(id):
				continue
			var left := to_screen(_positions[id] + Vector2(_card.x, _card.y * 0.5))
			var right := to_screen(_positions[_beside[id]] + Vector2(0, _card.y * 0.5))
			draw_line(left, right, Palette.ACCENT, maxf(1.5, 4.0 * view_zoom))

	# Only for whoever is picked out: forty families' worth of second marriages
	# drawn across the chart at once is a cross-hatch, not information.
	if selected_id != &"":
		for pair in _distant_marriages:
			if pair[0] == selected_id or pair[1] == selected_id:
				_draw_distant_marriage(pair[0], pair[1])

	var drawn := {}
	for row in range(first_row, last_row + 1):
		for column in range(int(floorf(seen.position.x / COLUMN)),
				int(floorf(seen.end.x / COLUMN)) + 1):
			for i: int in _lines_in.get(Vector2i(column, row), []):
				if drawn.has(i):
					continue
				drawn[i] = true
				looked_at += 1
				if not _lit.has(i):
					_draw_descent(i)
	# The line of whoever is picked out goes over all the others.
	for i: int in _lit:
		if drawn.has(i):
			_draw_descent(i)

	if source != null:
		for link in source.extra_links():
			if not _positions.has(link[0]) or not _positions.has(link[1]):
				continue
			var a: Vector2 = to_screen(_positions[link[0]] + _card * 0.5)
			var b: Vector2 = to_screen(_positions[link[1]] + _card * 0.5)
			draw_dashed_line(a, b, link[2], maxf(1.0, 2.0 * view_zoom), 8.0 * view_zoom)

	for heading: Array in _headings:
		_draw_heading(heading[0], float(heading[1]))

	for row in range(first_row, last_row + 1):
		for id: StringName in by_row[row]:
			var at: Vector2 = _positions[id]
			if at.x + _card.x < seen.position.x or at.x > seen.end.x \
					or at.y + _card.y < seen.position.y or at.y > seen.end.y:
				continue
			drawn_cards += 1
			_draw_node(id)
	# On the next frame, and not by call_deferred: a redraw asked for that way is
	# carried out within this same frame, over and over until nothing is owed.
	if _portraits_owed and is_inside_tree() \
			and not get_tree().process_frame.is_connected(queue_redraw):
		get_tree().process_frame.connect(queue_redraw, CONNECT_ONE_SHOT)


## The name of a tree, over its first card. It keeps to the left edge of the
## screen, because a wide tree's root may be a long way from what is looked at.
func _draw_heading(words: String, top: float) -> void:
	var at := to_screen(Vector2(_bounds.position.x, top - HEADING_LIFT * 0.45))
	if at.y < -30.0 or at.y > size.y + 30.0:
		return
	var points := maxi(SMALLEST_TEXT, int(22.0 * view_zoom))
	var x := maxf(16.0, at.x)
	var font := get_theme_default_font()
	var wide := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	draw_string(font, Vector2(x, at.y + points * 0.35), words, HORIZONTAL_ALIGNMENT_LEFT, -1, points, Palette.ACCENT)
	draw_line(Vector2(x + wide + 14.0, at.y), Vector2(size.x - 16.0, at.y), Color(Palette.ACCENT, 0.3), 1.0)


## The descent lines that belong to whoever is selected: up to the source of
## their line, and down to their own children. Everything else steps back.
var _lit: Dictionary = {}
var _lit_for: StringName = &"?"


func _light_the_line() -> void:
	# With nobody picked out on a person's own chart, it is still their line.
	var whose := selected_id if selected_id != &"" else (_kin_of if is_kin_focus() else &"")
	if _lit_for == whose:
		return
	_lit_for = whose
	_lit.clear()
	if whose == &"":
		return
	var up := {}
	for i in _edges.size():
		up[_edges[i][1]] = i
		if _edges[i][0] == whose or (_partner_of.has(whose)
				and _edges[i][0] == _partner_of[whose]):
			_lit[i] = true
	var walk := whose
	while up.has(walk) and not _lit.has(up[walk]):
		_lit[up[walk]] = true
		walk = _edges[up[walk]][0]


func _draw_descent(index: int) -> void:
	var edge: Array = _edges[index]
	drawn_lines += 1
	var colour := source.edge_colour(edge[0], edge[1])
	var width := maxf(1.0, 2.0 * view_zoom)
	if _lit.has(index):
		colour = Palette.ACCENT
		width = maxf(2.0, 3.5 * view_zoom)
	elif not _lit.is_empty():
		colour.a *= 0.45
	draw_polyline(Transform2D(0.0, Vector2(view_zoom, view_zoom), 0.0, view_offset) * _paths[index],
		colour, width)


## A marriage between two people who are not drawn side by side — a remarriage,
## or a match between the heads of two houses. Drawn as a link between the two
## boxes rather than the bar a couple gets, so it reads as "also married to"
## without pretending they share a household on the chart.
func _draw_distant_marriage(a_id: StringName, b_id: StringName) -> void:
	var a: Vector2 = _positions[a_id]
	var b: Vector2 = _positions[b_id]
	var left := a if a.x <= b.x else b
	var right := b if a.x <= b.x else a
	var from := to_screen(left + Vector2(_card.x, _card.y * 0.5))
	var to := to_screen(right + Vector2(0.0, _card.y * 0.5))
	var colour := Palette.ACCENT
	colour.a = 0.45
	var width := maxf(1.0, 2.0 * view_zoom)
	# Dashed by hand: a solid line at this weight is mistaken for descent.
	var span := to - from
	var steps := maxi(3, int(span.length() / (11.0 * maxf(view_zoom, 0.4))))
	for i in range(0, steps, 2):
		var s0 := from + span * (float(i) / float(steps))
		var s1 := from + span * (float(mini(i + 1, steps)) / float(steps))
		draw_line(s0, s1, colour, width)


var _node_box := StyleBoxFlat.new()
var _strip_box := StyleBoxFlat.new()

## Below the first of these a card says only a name; below the second it is a
## face or a shield with no words; below the third, a patch of family colour.
const WORDS_ZOOM := 0.72
const NAME_ZOOM := 0.42
const PICTURE_ZOOM := 0.27
## Nothing on a card is written smaller than this, whatever the zoom.
const SMALLEST_TEXT := 16
const PICTURE_SIDE := 74.0
const FADED_NAME := Color("bdb5a8")


func _draw_node(id: StringName) -> void:
	var rect := Rect2(to_screen(_positions[id]), _card * view_zoom)
	var accent: Color = source.colour(id)
	var faded: bool = source.is_faded(id)
	var chosen := id == selected_id
	if faded:
		accent = accent.darkened(0.25).lerp(Palette.TEXT_DIM, 0.25)

	if view_zoom < PICTURE_ZOOM and not chosen:
		draw_rect(rect, Color(accent, 0.55 if faded else 0.95))
		return

	# Rounded cards, the chosen one lifted with a gold glow; the leading edge
	# carries the colour, because a colour bar survives zooming out further
	# than text does. The dead are told by a flat, darker card and not by words
	# too dim to read: on a genealogy they are nearly everybody.
	var radius := int(maxf(3.0, 9.0 * view_zoom))
	_node_box.bg_color = Palette.PANEL_RAISED if not faded else Palette.PANEL
	_node_box.border_color = Palette.ACCENT if chosen else Color(accent, 0.55 if faded else 0.85)
	_node_box.set_border_width_all(int(maxf(1.0, (3.0 if chosen else 1.5) * view_zoom)))
	_node_box.set_corner_radius_all(radius)
	_node_box.shadow_color = Color(Palette.ACCENT, 0.35) if chosen else Color(0, 0, 0, 0.35)
	_node_box.shadow_size = int((14.0 if chosen else (0.0 if faded else 4.0)) * view_zoom)
	draw_style_box(_node_box, rect)
	_strip_box.bg_color = accent
	_strip_box.corner_radius_top_left = radius
	_strip_box.corner_radius_bottom_left = radius
	draw_style_box(_strip_box, Rect2(rect.position, Vector2(6.0 * view_zoom, rect.size.y)))

	var left := 14.0 * view_zoom
	var worded := view_zoom >= NAME_ZOOM
	var sitter: StringName = source.portrait(id)
	var arms: StringName = source.crest(id)
	if sitter != &"" or arms != &"":
		var side := PICTURE_SIDE * view_zoom
		var middle := rect.position + Vector2(left + side * 0.5, rect.size.y * 0.5) if worded \
			else rect.get_center()
		if not worded:
			side = 84.0 * view_zoom
		if sitter != &"":
			_draw_sitter(sitter, middle, side, faded, accent)
		else:
			side *= 0.82
			Crest.draw(self, GameState.get_organization(arms), middle, side, faded)
		left += side + 10.0 * view_zoom

	# Folding a subtree only means something in a tree. In the family chart a
	# person's descendants are also somebody else's, so there is nothing to fold
	# them into; focus mode and search are what make that view readable.
	var foldable := not source.is_generational() and not source.children(id).is_empty()
	var mark: StringName = source.badge(id)
	if mark != &"":
		var side := 24.0 * maxf(view_zoom, 0.6)
		var clear := CHEVRON_WIDTH * view_zoom if foldable and worded else 0.0
		Glyph.draw(self, mark, rect.position + Vector2(rect.size.x - clear - side * 0.8, side * 0.8),
			side, Palette.ACCENT)
	if not worded:
		return

	var room := rect.size.x - left - (CHEVRON_WIDTH if foldable else 12.0) * view_zoom
	var at := rect.position + Vector2(left, 0.0)
	var name_colour := FADED_NAME if faded else Palette.TEXT
	if view_zoom < WORDS_ZOOM:
		_write(at + Vector2(0, rect.size.y * 0.5 + 6.0), source.short_label(id), room,
			SMALLEST_TEXT, name_colour)
	else:
		# The 氏 goes above, small and muted, so the name itself keeps its size.
		var heading: String = source.overline(id)
		var small := int(18.0 * view_zoom)
		var drop := -11.0 if heading.is_empty() else 0.0
		if not heading.is_empty():
			_write(at + Vector2(0, 25.0 * view_zoom), heading,
				room - (24.0 * view_zoom if mark != &"" else 0.0), small,
				Palette.ACCENT if source.epithet(id) != ""
					else Palette.ACCENT_SOFT.lightened(0.12 if faded else 0.3))
		_write(at + Vector2(0, (52.0 + drop) * view_zoom), source.label(id), room,
			int(22.0 * view_zoom), name_colour)
		_write(at + Vector2(0, (78.0 + drop) * view_zoom), source.sublabel(id), room, small,
			Palette.TEXT_MUTED.lightened(0.0 if faded else 0.2))

	if foldable:
		var chip := rect.position + Vector2(rect.size.x - CHEVRON_WIDTH * view_zoom * 0.5,
			rect.size.y * 0.5)
		var folded := _collapsed.has(id)
		draw_circle(chip, 15.0 * view_zoom, Palette.BG)
		draw_arc(chip, 15.0 * view_zoom, 0.0, TAU, 24,
			Palette.ACCENT if folded else Palette.TEXT_DIM, maxf(1.0, 1.5 * view_zoom), true)
		var arm := 6.5 * view_zoom
		var ink := Palette.ACCENT if folded else Palette.TEXT_MUTED
		draw_line(chip - Vector2(arm, 0), chip + Vector2(arm, 0), ink, maxf(1.5, 2.2 * view_zoom))
		if folded:
			draw_line(chip - Vector2(0, arm), chip + Vector2(0, arm), ink, maxf(1.5, 2.2 * view_zoom))
			var font := get_theme_default_font()
			var count := "%d" % int(_hidden_counts.get(id, 0))
			var points := maxi(SMALLEST_TEXT, int(18.0 * view_zoom))
			var wide := font.get_string_size(count, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
			draw_string(font, Vector2(rect.end.x + 8.0 * view_zoom, rect.get_center().y + points * 0.35),
				count, HORIZONTAL_ALIGNMENT_LEFT, wide + 2.0, points, Palette.ACCENT)


func _draw_sitter(id: StringName, middle: Vector2, side: float, faded: bool, accent: Color) -> void:
	var person := GameState.get_person(id)
	if _portraits_spent < portrait_budget_usec:
		var before := Portrait.built
		var began := Time.get_ticks_usec()
		Portrait.draw(self, person, middle, side, faded)
		if Portrait.built > before:
			_portraits_spent += Time.get_ticks_usec() - began
		return
	if Portrait.draw_if_ready(self, person, middle, side, faded):
		return
	_portraits_owed = true
	if not Portrait.has_any(person, faded):
		draw_circle(middle, side * 0.5, accent.darkened(0.45), true, -1.0, true)


## A line of text that fits the room it is given: a little smaller if it must be,
## and cut with an ellipsis if that is not enough.
func _write(at: Vector2, text: String, room: float, points: int, colour: Color) -> void:
	var font := get_theme_default_font()
	points = maxi(SMALLEST_TEXT, points)
	if text.is_empty() or room < points:
		return
	var wide := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	if wide > room:
		var smaller := maxi(SMALLEST_TEXT, int(points * room / wide))
		if smaller != points:
			points = smaller
			wide = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
		while wide > room and text.length() > 1:
			text = text.trim_suffix("…").left(-1) + "…"
			wide = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
			if text == "…":
				return
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, colour)


## The least a finger can be trusted to hit, in screen units.
const TOUCH_SIDE := 64.0


## Whose card a finger came down on. A card drawn smaller than a fingertip
## answers for a little of the space around it.
func _card_at(world_position: Vector2) -> StringName:
	var slack := maxf(8.0, (TOUCH_SIDE - _card.y * view_zoom) * 0.5) / view_zoom
	var row := _band(world_position.y)
	var best := &""
	var nearest := INF
	for r in range(row - 1, row + 2):
		for id: StringName in _cards_between(r, world_position.x - slack, world_position.x + slack):
			var rect := Rect2(_positions[id], _card)
			if not rect.grow(slack).has_point(world_position):
				continue
			var far: float = 0.0 if rect.has_point(world_position) \
				else rect.get_center().distance_squared_to(world_position)
			if far < nearest:
				nearest = far
				best = id
	return best


func _on_tapped(world_position: Vector2) -> void:
	var id := _card_at(world_position)
	if id != &"" and not source.is_generational() and view_zoom >= NAME_ZOOM:
		var reach := maxf(CHEVRON_WIDTH, TOUCH_SIDE / view_zoom)
		if world_position.x > _positions[id].x + _card.x - reach \
				and not source.children(id).is_empty():
			toggle_collapse(id)
			return
	selected_id = id
	node_selected.emit(id)
	queue_redraw()


func _on_long_pressed(world_position: Vector2) -> void:
	var id := _card_at(world_position)
	if id != &"":
		selected_id = id
		node_long_pressed.emit(id)
