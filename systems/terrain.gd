class_name Terrain
extends RefCounted

## 風土 — what the ground under a town is good for.
##
## Industry says what a place does; the ground says how well it does it, and how
## many people it can carry at all. A town on a river flat grows into a city and
## one on a mountain pass stays a village whatever the god does with the dials,
## which is what makes one place worth more than another — to the families who
## hold them, and to whoever is turning the harvest down.
##
## The land is dealt once, at the making of the world, from a stream of its own,
## so a seed keeps the families and the names it always had. It follows the name
## the place was given: 港 stands by the sea and 峠 in the mountains.

const RIVER := &"river"
const PLAIN := &"plain"
const HILLS := &"hills"
const MOUNTAIN := &"mountain"
const FOREST := &"forest"
const COAST := &"coast"
const LAKE := &"lake"

const LABELS := {
	RIVER: "川沿い",
	PLAIN: "平野",
	HILLS: "丘陵",
	MOUNTAIN: "山地",
	FOREST: "森林",
	COAST: "海辺",
	LAKE: "水辺",
}

## What a harvest, a mine and a stand of timber yield here against the ordinary,
## and how many people there is room for.
const LAND := {
	RIVER:    {"food": 1.20, "ore": 0.70, "wood": 0.90, "room": 1.35},
	PLAIN:    {"food": 1.15, "ore": 0.60, "wood": 0.75, "room": 1.25},
	HILLS:    {"food": 0.98, "ore": 1.15, "wood": 1.00, "room": 0.90},
	MOUNTAIN: {"food": 0.90, "ore": 1.45, "wood": 1.00, "room": 0.55},
	FOREST:   {"food": 0.93, "ore": 0.80, "wood": 1.45, "room": 0.70},
	COAST:    {"food": 0.96, "ore": 0.75, "wood": 0.80, "room": 1.20},
	LAKE:     {"food": 1.08, "ore": 0.85, "wood": 1.05, "room": 1.00},
}

## The last character of a place's name, and the ground it speaks of.
const BY_NAME := {
	"川": RIVER, "野": PLAIN, "丘": HILLS, "谷": HILLS, "峠": MOUNTAIN, "塞": MOUNTAIN,
	"門": MOUNTAIN, "森": FOREST, "港": COAST, "岬": COAST, "湖": LAKE, "泉": LAKE,
}

## A market draws people and the march drives them off.
const ROOM_BY_INDUSTRY := {
	Industry.MINING: 0.85,
	Industry.FORESTRY: 0.85,
	Industry.FARMING: 1.10,
	Industry.TRADE: 1.30,
	Industry.FRONTIER: 0.65,
}

## How many people an ordinary stretch of ground carries.
const ORDINARY_ROOM := 6500.0


static func label(terrain: StringName) -> String:
	return LABELS.get(terrain, "")


## Deals every town its ground. Called once, by the making of a world.
static func deal(world: WorldState) -> void:
	var rng := RngService.stream(&"terrain")
	for id: StringName in world.settlements:
		var s: SettlementState = world.settlements[id]
		s.terrain = BY_NAME.get(s.display_name.right(1), HILLS)
		var land: Dictionary = LAND[s.terrain]
		s.fertility = float(land["food"]) * rng.randf_range(0.94, 1.06)
		s.ore_vein = float(land["ore"]) * rng.randf_range(0.8, 1.2)
		s.timber = float(land["wood"]) * rng.randf_range(0.8, 1.2)
		s.capacity = ORDINARY_ROOM * float(land["room"]) \
			* float(ROOM_BY_INDUSTRY.get(s.industry, 1.0)) * rng.randf_range(0.75, 1.30)
