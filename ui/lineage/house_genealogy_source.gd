class_name HouseGenealogySource
extends GenealogySource

## One family's own tree, rather than the whole world's.
##
## The seamless chart is the truthful view — everyone appears once, and the
## marriages between houses are visible as the joins they are — but it is also
## four centuries wide, and reading one family out of it means tracing a surname
## across a hundred boxes. This is that family on its own.
##
## Membership is exactly what the world already tracks: a person belongs to the
## house whose name they carry. So a bride who married in is here under her new
## surname, and a daughter who married out is not — she is in her husband's tree
## now, which is where the record says she belongs. The one addition is a spouse
## who kept their own house (a woman who heads hers, or a man who married one):
## they never joined, but the marriage did, and a household drawn with one half
## missing is not a household.

var house_id: StringName = &""

## How many of the house's heads the chart goes back, each with whoever they
## married and their children; 0 for everybody who was ever of it. A great family
## has seven hundred people and thirty of them to a generation, which is a chart
## twenty screens wide; the households of its heads are one or two, however far
## back they are taken.
var heads_shown := 0
## How many it opens with, and how many more a press adds.
const HEADS_AT_ONCE := 4


func members() -> Array[StringName]:
	var out: Array[StringName] = []
	if house_id == &"":
		return out
	var seen := {}
	for id in GameState.people:
		var p: NotableIndividual = GameState.people[id]
		if p.house_org_id != house_id:
			continue
		out.append(id)
		seen[id] = true
	for id in out.duplicate():
		var p := GameState.get_person(id)
		if p == null:
			continue
		for spouse_id in p.spouse_ids:
			if seen.has(spouse_id) or GameState.get_person(spouse_id) == null:
				continue
			seen[spouse_id] = true
			out.append(spouse_id)
	return out


func all_ids() -> Array[StringName]:
	if heads_shown <= 0:
		return members()
	var inside := {}
	for id in members():
		inside[id] = true
	var out: Array[StringName] = []
	var seen := {}
	for head_id in _heads(inside).slice(0, heads_shown):
		var household: Array[StringName] = [head_id]
		household.append_array(spouses(head_id))
		household.append_array(children(head_id))
		for id in household:
			if inside.has(id) and not seen.has(id):
				seen[id] = true
				out.append(id)
	return out


## Whoever led the house and is still of it, the latest first.
func _heads(inside: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for entry: Dictionary in GameState.leader_roll(house_id):
		var id: StringName = (entry["person"] as NotableIndividual).person_id
		if inside.has(id):
			# Somebody who came back to the seat stands where they last held it.
			out.erase(id)
			out.append(id)
	out.reverse()
	return out


## The earliest head the chart holds, while it holds only some.
func earliest_shown() -> StringName:
	var heads := _all_heads()
	return heads[mini(heads_shown, heads.size()) - 1] if heads_shown > 0 and not heads.is_empty() else &""


## Whether going further back would show anybody: the heads not reached yet may all be
## here already, as children or partners of later ones.
func can_reach_back() -> bool:
	if heads_shown <= 0:
		return false
	var heads := _all_heads().size()
	if heads <= heads_shown:
		return false
	var now := heads_shown
	var here := all_ids().size()
	heads_shown = heads
	var there := all_ids().size()
	heads_shown = now
	return there > here


## Goes back as many heads as a press does, and on until that has shown somebody.
func reach_back() -> void:
	var here := all_ids().size()
	var heads := _all_heads().size()
	while heads_shown < heads:
		heads_shown += HEADS_AT_ONCE
		if all_ids().size() > here:
			return


func _all_heads() -> Array[StringName]:
	var inside := {}
	for id in members():
		inside[id] = true
	return _heads(inside)


## The heads of this house, in the order they held it. A family of two hundred
## years is still a long chart, and the line of heads is its backbone.
func spine_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in members():
		var p := GameState.get_person(id)
		if p == null:
			continue
		for t in p.role_history:
			if t.org_id == house_id:
				out.append(id)
				break
	return out


func roots() -> Array[StringName]:
	var out: Array[StringName] = []
	var inside := {}
	for id in members():
		inside[id] = true
	for id in inside:
		var p := GameState.get_person(id)
		if p == null:
			continue
		if not inside.has(p.father_id) and not inside.has(p.mother_id):
			out.append(id)
	return out


func search(query: String) -> Array[StringName]:
	return _found_among(members(), query)
