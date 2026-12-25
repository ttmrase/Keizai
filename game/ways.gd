class_name Ways
extends RefCounted

## Where the rest of the game has more to say of somebody or something: 系譜で見る,
## 関係で見る, 年代記で読む, 年表で見る — only those that would find it there.
##
## Each is {text, focus}, the focus as ObservationShell.reveal takes it, so the
## way back is kept by whoever goes. `here` is the tab the reader is on, which is
## not offered again.

static func of(id: StringName, here := "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var person := GameState.get_person(id)
	var org := GameState.get_organization(id)
	var key := key_of(id)
	if key == "":
		return out
	if here != "lineage":
		out.append(_way("系譜で見る", {"tab": "lineage", key: id}))
	if here != "relations":
		var house := org if org != null else (GameState.get_organization(person.house_org_id)
			if person != null and person.is_alive() else null)
		if on_the_field(house):
			var focus := {"tab": "relations", "org": house.org_id}
			if person != null:
				focus["person"] = id
			out.append(_way("関係で見る", focus))
	if here != "chronicle":
		if key != "doctrine":
			out.append(_way("年代記で読む", {"tab": "chronicle", key: id}))
		var band := Timeline.band_of(id)
		if not band.is_empty():
			out.append(_way("年表で見る", {"tab": "chronicle", "mode": &"timeline", key: id,
				"band": band["event"], "group": band["group"]}))
	if here != "power" and org != null and org.is_active() and org.kind != Organization.OrgKind.HOUSE:
		out.append(_way("勢力で見る", {"tab": "power", "org": id}))
	return out


## The key a focus names this by, or "" for nothing there is.
static func key_of(id: StringName) -> String:
	if GameState.get_person(id) != null:
		return "person"
	if GameState.get_organization(id) != null:
		return "org"
	return "doctrine" if Doctrines.get_doctrine(id) != null else ""


## Whether a family is drawn in 関係: the great houses, and those in service.
static func on_the_field(house: Organization) -> bool:
	return house != null and house.is_active() and house.kind == Organization.OrgKind.HOUSE \
		and house.standing != Organization.Standing.COMMONER


static func _way(text: String, focus: Dictionary) -> Dictionary:
	return {"text": text, "focus": focus}
