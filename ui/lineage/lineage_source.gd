class_name LineageSource
extends RefCounted

## What a lineage tree needs to know about whatever it is drawing. Implemented
## once for organizations and once for people, so the focus, collapse and search
## behaviour is written a single time and both trees get it.

## Lighter than the rules between panels: on a chart the lines are the content.
const EDGE := Color("71675a")


func roots() -> Array[StringName]:
	return []


func children(_id: StringName) -> Array[StringName]:
	return []


func parents(_id: StringName) -> Array[StringName]:
	return []


## People a node is married to. Organizations have none; the family tree draws
## them beside their partner and hangs the children off the pair.
func spouses(_id: StringName) -> Array[StringName]:
	return []


func label(_id: StringName) -> String:
	return ""


func sublabel(_id: StringName) -> String:
	return ""


## A small heading set before the label, smaller and muted — for a family or a
## person, the 氏 they come from ("ネシ氏"), so a card can carry it without
## the whole name running off the edge. Empty for none.
func overline(_id: StringName) -> String:
	return ""


func colour(_id: StringName) -> Color:
	return Palette.TEXT


func is_faded(_id: StringName) -> bool:
	return false


## A small mark drawn in a node's corner — for a person, that they hold an office
## now. Empty for none.
func badge(_id: StringName) -> StringName:
	return &""


## The house whose arms a node should carry, if it is a house. Empty for none.
func crest(_id: StringName) -> StringName:
	return &""


## The person whose likeness a node should carry, if it is a person. Empty for
## none. A node has arms or a face, not both.
func portrait(_id: StringName) -> StringName:
	return &""


## The label for a chart seen from far off, where the whole of it no longer fits.
func short_label(id: StringName) -> String:
	return label(id)


## How large this source's cards are at full size. Wide enough by default for a
## generated regime name — "ヴァル峠の守旧的な世襲専制" and the like.
func card_size() -> Vector2:
	return Vector2(336.0, 92.0)


## BBCode shown when a node is tapped.
func detail(_id: StringName) -> String:
	return ""


func search(_query: String) -> Array[StringName]:
	return []


func exists(_id: StringName) -> bool:
	return false


## Every node, for a source whose shape is a graph rather than a forest of trees.
func all_ids() -> Array[StringName]:
	return []


## True when this source should be laid out by generation rather than as trees
## hanging from roots. A family tree has to be: the marriages between houses are
## edges of the same graph, so drawing each house as its own tree means drawing
## every married couple twice, once in each family. Organizations really are a
## forest — a guild has one parent guild — and stay that way.
func is_generational() -> bool:
	return false


## The generation a node sits in: 0 for the founding cohort, otherwise one below
## the deepest parent. Only meaningful for a generational source.
func generation(_id: StringName) -> int:
	return 0


## The nodes worth drawing when the whole record is too much to read at once.
## An empty array means there is no such reduction and everything is drawn.
func spine_ids() -> Array[StringName]:
	return []


## The colour of the line from a parent to a child. Plain unless a source has
## something to say about how the child came out of its parent.
func edge_colour(_parent_id: StringName, _child_id: StringName) -> Color:
	return EDGE


## Links beside the tree, drawn as broken lines: [from_id, to_id, colour]. For
## a node with a second parent the tree cannot hang it from.
func extra_links() -> Array:
	return []
