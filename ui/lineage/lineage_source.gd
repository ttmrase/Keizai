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


## The parent whose line a node carries on — for a person, the one of the family
## they were born to. A chart reaching far back follows this one line.
func line_parent(id: StringName) -> StringName:
	var both := parents(id)
	return both[0] if not both.is_empty() else &""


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


## What there is to read of somebody or something, a section to a chip of the
## sheet, the one to open on first and only those with something to say:
##
##   {id: StringName, chip: String, blocks: Array or a Callable giving one}
##
## A Callable is only asked when its chip is chosen. A block is a heading and one
## of (`kind`):
##
##   text    text: BBCode
##   prose   text: BBCode, set larger, to be read rather than looked up
##   rows    rows: [{tick, text}], a year to a line
##   links   links: [{id, text, sub}], names that open what they name
##   bars    bars: [{label, value, text?}], most: float, what the full width stands for
func sections(_id: StringName) -> Array[Dictionary]:
	return []


## One line under the name: when they lived and where they stand.
func standing(id: StringName) -> String:
	return sublabel(id)


## The name in full, for the head of the sheet.
func title(id: StringName) -> String:
	return label(id)


## Those beside them whose faces belong on the sheet: [{id, caption}].
func kin(_id: StringName) -> Array[Dictionary]:
	return []


## What they are called by those who come after ("返り討ちの"), or nothing.
func epithet(_id: StringName) -> String:
	return ""


## The sheet's record as one text, for whoever wants it in one piece. The 伝 is
## prose and stays where it is.
func detail(id: StringName) -> String:
	var lines: Array[String] = []
	for section in sections(id):
		if section["id"] == &"life":
			continue
		var blocks: Variant = section["blocks"]
		if blocks is Callable:
			blocks = (blocks as Callable).call()
		for block: Dictionary in blocks:
			var said := ""
			match String(block.get("kind", "text")):
				"text", "prose":
					said = block["text"]
				"rows":
					said = "\n".join((block["rows"] as Array).map(func(r: Dictionary) -> String:
						return "%s %s" % [ChronicleText.year(int(r["tick"])), r["text"]]))
				"links":
					said = "、".join((block["links"] as Array).map(func(l: Dictionary) -> String: return l["text"]))
				"bars":
					said = "、".join((block["bars"] as Array).map(func(b: Dictionary) -> String:
						return "%s %+.2f" % [b["label"], b["value"]]))
			lines.append("[color=#9a9080]%s[/color]  %s" % [block.get("heading", ""), said])
	return "\n".join(lines)


static func text_block(heading: String, text: String) -> Dictionary:
	return {"kind": "text", "heading": heading, "text": text}


static func links_block(heading: String, links: Array) -> Dictionary:
	return {"kind": "links", "heading": heading, "links": links}


## A section, if there is anything in it.
static func add_section(out: Array[Dictionary], id: StringName, chip: String, blocks: Variant) -> void:
	if blocks is Callable or not (blocks as Array).is_empty():
		out.append({"id": id, "chip": chip, "blocks": blocks})


## What a tree outside focus is headed with, when a chart holds several kinds of
## thing. Empty when it holds one.
func root_heading(_id: StringName) -> String:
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
