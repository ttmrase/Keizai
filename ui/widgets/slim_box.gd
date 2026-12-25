class_name SlimBox
extends StyleBox

## A rounded pill drawn inside the control it dresses, with nothing painted in
## the strip above and below: the whole control answers a finger, and only the
## middle of it takes up the picture behind.

const INSET := 7.0

var fill := Color(0.06, 0.05, 0.04, 0.88)
var edge := Color(1, 1, 1, 0.14)
var _box: StyleBoxFlat


func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	if _box == null:
		_box = StyleBoxFlat.new()
		_box.set_corner_radius_all(25)
		_box.set_border_width_all(1)
	_box.bg_color = fill
	_box.border_color = edge
	_box.draw(to_canvas_item, rect.grow_individual(0, -INSET, 0, -INSET))
