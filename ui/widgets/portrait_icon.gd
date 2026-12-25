class_name PortraitIcon
extends Control

## A person's likeness in a box, for putting a face inside a container.

var person_id: StringName = &"":
	set(value):
		person_id = value
		queue_redraw()
## Shows them at another time of life; -1 for as they are, or are remembered.
var at_age := -1:
	set(value):
		at_age = value
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _draw() -> void:
	var person := GameState.get_person(person_id)
	if person != null:
		Portrait.draw(self, person, size * 0.5, minf(size.x, size.y), not person.is_alive(), at_age)


static func make(id: StringName, side: float) -> PortraitIcon:
	var icon := PortraitIcon.new()
	icon.person_id = id
	icon.custom_minimum_size = Vector2(side, side)
	return icon
