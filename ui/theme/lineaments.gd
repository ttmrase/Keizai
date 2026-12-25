class_name Lineaments
extends RefCounted

## What a person's face is made of, and where they had it from.
##
## Nobody's features are rolled and stored: they follow from the world's seed,
## who the person is and who their parents were. Every gene is a pair of alleles
## and a child takes one of each parent's two, so a nose can be followed down a
## line, a trait can skip a generation, and a bride brings another family's look
## into the house she marries into. Averaging the parents instead would give the
## whole world one face within a few generations.
##
## A person the record begins with has no parents to take from. One of their two
## alleles is their own and the other is their family's, so the houses of the
## first day already look like houses. The wives of that day are written down
## under their husbands' names; both their alleles are their own, or every
## founding couple would look like brother and sister.
##
## WHAT IS HASHED IS A CONTRACT. Changing a gene's name, the string hashed for a
## person or how the bits are spent gives everybody in every existing world
## another face. New genes are added at the end of GENES under names of their
## own; each is drawn from its own name, so adding one moves nothing.
##
## Reads the world and never writes it.

const GENES: Array[StringName] = [
	&"skin", &"hair_colour", &"hair_form", &"hairline", &"greying", &"eye_colour",
	&"forehead", &"brow", &"nose_bridge", &"nose_length", &"nose_tip", &"lips",
	&"chin", &"jaw", &"face_length", &"skull", &"beard",
]

## A gene is copied wrongly about once in this many times.
const MUTATION_ONE_IN := 40
## How much of a shape the more pronounced of two alleles decides. A strong chin
## wins over a plain one, which is what makes a family's chin a family's chin.
const STRONG_SHARE := 0.76

## Hair, darkest first: a darker allele hides a lighter one, so fair and red
## hair turn up again after generations of dark.
const HAIR_CLASSES: Array[StringName] = [
	&"black", &"brown", &"chestnut", &"auburn", &"copper", &"gold", &"flaxen"]
## Where each class ends on an allele's 0–255.
const HAIR_LIMITS: Array[int] = [40, 88, 136, 160, 178, 216, 256]
## Curl hides wave, and wave hides straight.
const FORM_LIMITS: Array[int] = [120, 196, 256]

enum Form { STRAIGHT, WAVY, CURLY }

static var _genes: Dictionary = {}          # person id -> PackedByteArray, two per gene
static var _gene_hash: PackedInt64Array = []
static var _world: WorldState
static var _world_seed := -1


## Both alleles of every gene, in the order of GENES: [a0, b0, a1, b1, …], the
## first of each pair from the father. Empty for somebody nobody knows.
static func genes_of(id: StringName) -> PackedByteArray:
	_settle_world()
	if _genes.has(id):
		return _genes[id]
	if GameState.get_person(id) == null:
		return PackedByteArray()
	# Oldest undone ancestor first, on a list of our own rather than by calling
	# ourselves: six centuries of descent is deep, and a damaged record in which
	# somebody is their own forebear must still come to an end.
	var stack: Array[StringName] = [id]
	var waiting := {}
	while not stack.is_empty():
		var current: StringName = stack[stack.size() - 1]
		if _genes.has(current):
			stack.pop_back()
			continue
		var p := GameState.get_person(current)
		if not waiting.has(current):
			waiting[current] = true
			var held_up := false
			for parent_id: StringName in [p.father_id, p.mother_id]:
				if parent_id != &"" and not _genes.has(parent_id) and not waiting.has(parent_id) \
						and GameState.get_person(parent_id) != null:
					stack.append(parent_id)
					held_up = true
			if held_up:
				continue
		_genes[current] = _draw_genes(p)
		stack.pop_back()
	return _genes[id]


static func _draw_genes(p: NotableIndividual) -> PackedByteArray:
	if _gene_hash.is_empty():
		for gene in GENES:
			_gene_hash.append(String(gene).hash())
	var father: PackedByteArray = _genes.get(p.father_id, PackedByteArray())
	var mother: PackedByteArray = _genes.get(p.mother_id, PackedByteArray())
	var own := ("%d|%s" % [_world_seed, String(p.person_id)]).hash()
	# The family's own allele, for somebody with no parents on record.
	var house := own
	if father.is_empty() and mother.is_empty() and p.birth_house_org_id != &"" \
			and not (p.is_founder_generation and p.sex == "f"):
		house = ("%d|house|%s" % [_world_seed, String(p.birth_house_org_id)]).hash()
	var out := PackedByteArray()
	out.resize(GENES.size() * 2)
	for g in GENES.size():
		var bits := _mix(own ^ _gene_hash[g])
		var a: int
		var b: int
		# Bit 0 and 1 choose, 2–7 and 24–31 say whether it was miscopied, 8–15 and
		# 16–23 are alleles of the person's own.
		if father.is_empty():
			a = (bits >> 8) & 0xff
		else:
			a = father[g * 2 + (bits & 1)]
		if mother.is_empty():
			b = (_mix(house ^ _gene_hash[g] ^ 0x5bd1e995) >> 8) & 0xff
		else:
			b = mother[g * 2 + ((bits >> 1) & 1)]
		if not (father.is_empty() and mother.is_empty()):
			var slip := ((bits >> 2) & 0x3f) | ((bits >> 24) << 6)
			if slip % MUTATION_ONE_IN == 0:
				if (slip / MUTATION_ONE_IN) & 1 == 0:
					a = (bits >> 16) & 0xff
				else:
					b = (bits >> 16) & 0xff
		out[g * 2] = a
		out[g * 2 + 1] = b
	return out


## How the genes come out in the flesh. Shapes run from -1 to 1; `skin` from 0
## (fair) to 1 (dark), and is the one trait that blends: were the stronger allele
## to win there too, a child could be far darker or fairer than both parents, and
## at the size of a card that is all anybody sees. `hair` is one of HAIR_CLASSES with `hair_shade` telling
## one black from another.
static func features_of(id: StringName) -> Dictionary:
	var genes := genes_of(id)
	if genes.is_empty():
		return {}
	var f := {}
	for g in GENES.size():
		f[GENES[g]] = _expressed(genes[g * 2], genes[g * 2 + 1])
	f[&"skin"] = float(genes[0] + genes[1]) / 510.0
	var hair := mini(genes[2], genes[3])
	f[&"hair"] = HAIR_CLASSES[_class_of(hair, HAIR_LIMITS)]
	f[&"hair_shade"] = float((hair * 7) % 32) / 31.0
	f[&"form"] = _class_of(maxi(genes[4], genes[5]), FORM_LIMITS)
	return f


static func _expressed(a: int, b: int) -> float:
	var x := float(a) / 127.5 - 1.0
	var y := float(b) / 127.5 - 1.0
	if absf(x) < absf(y):
		return x * (1.0 - STRONG_SHARE) + y * STRONG_SHARE
	return x * STRONG_SHARE + y * (1.0 - STRONG_SHARE)


static func _class_of(allele: int, limits: Array[int]) -> int:
	for i in limits.size():
		if allele < limits[i]:
			return i
	return limits.size() - 1


## Something about a person that is theirs alone and not inherited — how they
## wear their hair, whether they shave — as a number from 0 up to 1.
static func habit(id: StringName, what: StringName) -> float:
	_settle_world()
	var own := ("%d|%s" % [_world_seed, String(id)]).hash()
	return float(_mix(own ^ ("habit|" + String(what)).hash()) & 0xffff) / 65536.0


## Forgets everybody. Only ever costs time: the same people come back the same.
static func forget() -> void:
	_genes.clear()


static func _settle_world() -> void:
	var world := GameState.world
	var world_seed := world.seed if world != null else 0
	if world != _world or world_seed != _world_seed:
		_world = world
		_world_seed = world_seed
		_genes.clear()


## String.hash() leaves neighbouring ids with neighbouring numbers; this spreads
## every bit of the input over all 32 of the output.
static func _mix(value: int) -> int:
	var h := value & 0xffffffff
	h ^= h >> 16
	h = (h * 0x85ebca6b) & 0xffffffff
	h ^= h >> 13
	h = (h * 0xc2b2ae35) & 0xffffffff
	h ^= h >> 16
	return h
