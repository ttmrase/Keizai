class_name WorldCode
extends RefCounted

## A world's beginning, written down so it can be shared or begun again:
##
##   KZ1-0135282C-M-N     seed (hex), size (S/M/L), start (C/N/H)
##
## It brings back the beginning, not the history: what the god does to the world
## afterwards is not in it, and a later version of the game may make a different
## world from the same seed. The 1 is there so that a day when that matters can
## have a 2.

const PREFIX := "KZ1"
const MAX_SEED := 0xFFFFFFFF
const SIZE_LETTERS := {"small": "S", "medium": "M", "large": "L"}
const START_LETTERS := {"calm": "C", "normal": "N", "harsh": "H"}
const SIZE_LABELS := {"small": "小", "medium": "中", "large": "大"}
const START_LABELS := {"calm": "穏やか", "normal": "ふつう", "harsh": "厳しい"}


static func encode(world_seed: int, size: String = "medium", start: String = "normal") -> String:
	return "%s-%08X-%s-%s" % [PREFIX, world_seed & MAX_SEED,
		SIZE_LETTERS.get(size, "M"), START_LETTERS.get(start, "N")]


static func of_world() -> String:
	var world := GameState.world
	return encode(world.seed, world.start_size, world.start_kind)


## Reads whatever was typed into the seed field:
## * nothing: {} — the choice is left as it is;
## * a world code: {seed, size, start}, or {error} if it cannot be read;
## * a whole number up to the largest seed: {seed}, that number itself;
## * anything else: {seed} made from the words, the same every time.
static func parse(typed: String) -> Dictionary:
	var text := plain(typed)
	if text.is_empty():
		return {}
	if _looks_like_a_code(text):
		return _read_code(text)
	if text.is_valid_int() and not text.begins_with("-") and not text.begins_with("+") \
			and text.lstrip("0").length() <= 10:
		var number := text.to_int()
		if number <= MAX_SEED:
			return {"seed": number}
	return {"seed": text.hash()}


## Half-width letters and digits whatever the keyboard gave, with the ends trimmed.
static func plain(typed: String) -> String:
	var out := ""
	for i in typed.length():
		var c := typed.unicode_at(i)
		if c >= 0xFF01 and c <= 0xFF5E:
			c -= 0xFEE0
		elif c == 0x3000:
			c = 0x20
		out += char(c)
	return out.strip_edges()


## KZ, a version number and then a dash or a space: somebody meant a code, even
## one of a version this game does not know.
static func _looks_like_a_code(text: String) -> bool:
	return RegEx.create_from_string("^KZ[0-9]+[- ]").search(_dashed(text.to_upper())) != null


## The dashes a Japanese keyboard may leave in place of the plain one.
static func _dashed(text: String) -> String:
	for dash in ["ー", "−", "‐", "–", "—", "―"]:
		text = text.replace(dash, "-")
	return text


static func _read_code(text: String) -> Dictionary:
	var dashed := _dashed(text.to_upper())
	var parts := dashed.replace(" ", "").split("-", false)
	if parts.size() != 4:
		# Typed with spaces where the dashes go.
		parts = dashed.replace(" ", "-").split("-", false)
	if parts[0] != PREFIX:
		return {"error": "この版では読めない世界の符号"}
	var size: Variant = SIZE_LETTERS.find_key(parts[2]) if parts.size() == 4 else null
	var start: Variant = START_LETTERS.find_key(parts[3]) if parts.size() == 4 else null
	if size == null or start == null or parts[1].length() > 8 or not parts[1].is_valid_hex_number():
		return {"error": "世界の符号が途中で切れているか、間違っている"}
	return {"seed": parts[1].hex_to_int(), "size": size, "start": start}


static func title_of(world: WorldState) -> String:
	return world.world_name if not world.world_name.is_empty() else unnamed_title_of(world)


## What a world is called where nobody has named it: after its first town.
static func unnamed_title_of(world: WorldState) -> String:
	var first: SettlementState = world.settlements.get(&"stl_01")
	return "%sの世" % first.display_name if first != null else "名もなき世"
