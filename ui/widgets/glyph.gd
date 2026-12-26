class_name Glyph
extends RefCounted

## Small vector icons, drawn rather than loaded.
##
## A phone screen spans everything from a 16px status-bar mark to a 60px card
## header, and a font of symbols that covers both the shapes this game needs and
## Japanese is not something the bundled font is. So each icon is a handful of
## strokes and polygons in a unit box, drawn at whatever size is asked for, in
## whatever colour the caller is using — which also means they inherit the
## palette rather than fighting it.
##
## Every shape is authored on a box from -1 to 1 and scaled by half the size.

static func draw(ci: CanvasItem, glyph: StringName, centre: Vector2, size: float,
		colour: Color, weight: float = 1.0) -> void:
	var r := size * 0.5
	var w: float = maxf(1.0, size * 0.085 * weight)
	match glyph:
		&"map":
			_poly_line(ci, centre, r, [Vector2(-0.9, -0.6), Vector2(-0.3, -0.85),
				Vector2(0.3, -0.6), Vector2(0.9, -0.85), Vector2(0.9, 0.6),
				Vector2(0.3, 0.85), Vector2(-0.3, 0.6), Vector2(-0.9, 0.85),
				Vector2(-0.9, -0.6)], colour, w)
			_line(ci, centre, r, Vector2(-0.3, -0.85), Vector2(-0.3, 0.6), colour, w * 0.7)
			_line(ci, centre, r, Vector2(0.3, -0.6), Vector2(0.3, 0.85), colour, w * 0.7)
		&"scroll":
			_poly_line(ci, centre, r, [Vector2(-0.6, -0.8), Vector2(0.7, -0.8),
				Vector2(0.7, 0.8), Vector2(-0.6, 0.8), Vector2(-0.6, -0.8)], colour, w)
			for y in [-0.4, 0.0, 0.4]:
				_line(ci, centre, r, Vector2(-0.3, y), Vector2(0.45, y), colour, w * 0.7)
			ci.draw_arc(centre + Vector2(-0.6, -0.8) * r, r * 0.22, PI * 0.5, PI * 2.0, 10,
				colour, w)
		&"tree":
			var top := Vector2(0, -0.7)
			for leaf in [Vector2(-0.65, 0.65), Vector2(0, 0.65), Vector2(0.65, 0.65)]:
				_line(ci, centre, r, top + Vector2(0, 0.25), Vector2(leaf.x, 0.15), colour, w * 0.8)
				_line(ci, centre, r, Vector2(leaf.x, 0.15), leaf, colour, w * 0.8)
			for node in [top, Vector2(-0.65, 0.65), Vector2(0, 0.65), Vector2(0.65, 0.65)]:
				ci.draw_circle(centre + node * r, r * 0.2, colour)
		&"web":
			var a := Vector2(0, -0.65)
			var b := Vector2(-0.68, 0.5)
			var c := Vector2(0.68, 0.5)
			_line(ci, centre, r, a, b, colour, w * 0.8)
			_line(ci, centre, r, b, c, colour, w * 0.8)
			_line(ci, centre, r, c, a, colour, w * 0.8)
			for node in [a, b, c]:
				ci.draw_circle(centre + node * r, r * 0.26, colour)
		&"flame":
			_fill(ci, centre, r, [Vector2(0, -0.95), Vector2(0.35, -0.35),
				Vector2(0.62, 0.15), Vector2(0.5, 0.65), Vector2(0, 0.9),
				Vector2(-0.5, 0.65), Vector2(-0.62, 0.15), Vector2(-0.2, -0.15),
				Vector2(-0.05, -0.5)], colour)
			_fill(ci, centre, r, [Vector2(0.05, -0.05), Vector2(0.28, 0.35),
				Vector2(0.2, 0.68), Vector2(0, 0.78), Vector2(-0.2, 0.68),
				Vector2(-0.25, 0.4)], colour.darkened(0.45))
		&"bars":
			for i in 3:
				var x: float = -0.6 + 0.6 * i
				var h: float = [0.6, 1.2, 0.9][i]
				ci.draw_rect(Rect2(centre + Vector2(x - 0.2, 0.8 - h) * r,
					Vector2(0.4, h) * r), colour)
		&"sun":
			ci.draw_circle(centre, r * 0.38, colour)
			for i in 8:
				var angle := TAU * i / 8.0
				var dir := Vector2(cos(angle), sin(angle))
				ci.draw_line(centre + dir * r * 0.58, centre + dir * r * 0.92, colour, w)
		&"claw":
			for i in 3:
				var x: float = -0.5 + 0.5 * i
				var points: Array = []
				for t in 7:
					var f := float(t) / 6.0
					points.append(Vector2(x + 0.35 * f - 0.15, -0.85 + 1.7 * f
						+ 0.0) + Vector2(sin(f * PI) * -0.12, 0))
				_poly_line(ci, centre, r, points, colour, w * (1.1 - 0.15 * absf(i - 1)))
		&"unrest":
			var points: Array = []
			for i in 16:
				var angle := TAU * i / 16.0 - PI / 2.0
				var reach: float = 0.92 if i % 2 == 0 else 0.48
				points.append(Vector2(cos(angle), sin(angle)) * reach)
			_fill(ci, centre, r, points, colour)
		&"wheat":
			_line(ci, centre, r, Vector2(0, 0.95), Vector2(0, -0.55), colour, w)
			for i in 4:
				var y: float = -0.7 + 0.32 * i
				_leaf(ci, centre, r, Vector2(0, y), Vector2(-0.38, y - 0.22), colour)
				_leaf(ci, centre, r, Vector2(0, y), Vector2(0.38, y - 0.22), colour)
			_leaf(ci, centre, r, Vector2(0, -0.6), Vector2(0, -0.98), colour)
		&"gem":
			_fill(ci, centre, r, [Vector2(-0.55, -0.55), Vector2(0.55, -0.55),
				Vector2(0.9, -0.1), Vector2(0, 0.88), Vector2(-0.9, -0.1)], colour)
			_poly_line(ci, centre, r, [Vector2(-0.9, -0.1), Vector2(0.9, -0.1)],
				colour.darkened(0.45), w * 0.6)
			_poly_line(ci, centre, r, [Vector2(-0.3, -0.55), Vector2(-0.25, -0.1),
				Vector2(0, 0.88), Vector2(0.25, -0.1), Vector2(0.3, -0.55)],
				colour.darkened(0.45), w * 0.6)
		&"pine":
			_fill(ci, centre, r, [Vector2(0, -0.95), Vector2(0.45, -0.3),
				Vector2(0.22, -0.3), Vector2(0.65, 0.35), Vector2(-0.65, 0.35),
				Vector2(-0.22, -0.3), Vector2(-0.45, -0.3)], colour)
			ci.draw_rect(Rect2(centre + Vector2(-0.12, 0.35) * r, Vector2(0.24, 0.55) * r),
				colour.darkened(0.3))
		&"crown":
			_fill(ci, centre, r, [Vector2(-0.85, 0.55), Vector2(-0.85, -0.45),
				Vector2(-0.42, 0.0), Vector2(0, -0.75), Vector2(0.42, 0.0),
				Vector2(0.85, -0.45), Vector2(0.85, 0.55)], colour)
			ci.draw_rect(Rect2(centre + Vector2(-0.85, 0.6) * r, Vector2(1.7, 0.25) * r),
				colour)
		&"coin":
			ci.draw_circle(centre, r * 0.85, colour)
			ci.draw_arc(centre, r * 0.55, 0, TAU, 20, colour.darkened(0.4), w * 0.8)
		&"tower":
			_fill(ci, centre, r, [Vector2(-0.45, 0.9), Vector2(-0.35, -0.4),
				Vector2(-0.55, -0.4), Vector2(-0.55, -0.85), Vector2(-0.3, -0.85),
				Vector2(-0.3, -0.65), Vector2(-0.1, -0.65), Vector2(-0.1, -0.85),
				Vector2(0.1, -0.85), Vector2(0.1, -0.65), Vector2(0.3, -0.65),
				Vector2(0.3, -0.85), Vector2(0.55, -0.85), Vector2(0.55, -0.4),
				Vector2(0.35, -0.4), Vector2(0.45, 0.9)], colour)
		&"keep":
			_fill(ci, centre, r, [Vector2(-0.9, 0.85), Vector2(-0.9, -0.2),
				Vector2(-0.6, -0.2), Vector2(-0.6, -0.75), Vector2(-0.3, -0.75),
				Vector2(-0.3, -0.45), Vector2(0.3, -0.45), Vector2(0.3, -0.75),
				Vector2(0.6, -0.75), Vector2(0.6, -0.2), Vector2(0.9, -0.2),
				Vector2(0.9, 0.85)], colour)
			_fill(ci, centre, r, [Vector2(-0.2, 0.85), Vector2(-0.2, 0.3),
				Vector2(0, 0.12), Vector2(0.2, 0.3), Vector2(0.2, 0.85)],
				colour.darkened(0.55))
		&"mountain":
			_fill(ci, centre, r, [Vector2(-0.95, 0.75), Vector2(-0.3, -0.6),
				Vector2(0.05, 0.05), Vector2(0.4, -0.35), Vector2(0.95, 0.75)], colour)
			_fill(ci, centre, r, [Vector2(-0.3, -0.6), Vector2(-0.12, -0.25),
				Vector2(-0.3, -0.18), Vector2(-0.45, -0.3)], colour.lightened(0.35))
		&"plague":
			for i in 3:
				var angle := TAU * i / 3.0
				var dir := Vector2(cos(angle), sin(angle))
				ci.draw_arc(centre + dir * r * 0.32, r * 0.42, angle + 0.6, angle + 3.6,
					12, colour, w)
			ci.draw_circle(centre, r * 0.16, colour)
		&"drought":
			ci.draw_arc(centre + Vector2(0, -0.15) * r, r * 0.42, PI, TAU, 14, colour, w)
			for i in 5:
				var angle := PI + PI * i / 4.0
				var dir := Vector2(cos(angle), sin(angle))
				ci.draw_line(centre + Vector2(0, -0.15) * r + dir * r * 0.58,
					centre + Vector2(0, -0.15) * r + dir * r * 0.82, colour, w * 0.8)
			_poly_line(ci, centre, r, [Vector2(-0.9, 0.25), Vector2(-0.4, 0.25),
				Vector2(-0.15, 0.6), Vector2(0.1, 0.3), Vector2(0.4, 0.75),
				Vector2(0.9, 0.25)], colour, w * 0.8)
		&"sparkle":
			_fill(ci, centre, r, [Vector2(0, -0.95), Vector2(0.2, -0.2),
				Vector2(0.95, 0), Vector2(0.2, 0.2), Vector2(0, 0.95),
				Vector2(-0.2, 0.2), Vector2(-0.95, 0), Vector2(-0.2, -0.2)], colour)
		&"pause":
			ci.draw_rect(Rect2(centre + Vector2(-0.55, -0.7) * r, Vector2(0.35, 1.4) * r), colour)
			ci.draw_rect(Rect2(centre + Vector2(0.2, -0.7) * r, Vector2(0.35, 1.4) * r), colour)
		&"play":
			_fill(ci, centre, r, [Vector2(-0.5, -0.75), Vector2(0.75, 0),
				Vector2(-0.5, 0.75)], colour)
		&"people":
			ci.draw_circle(centre + Vector2(0, -0.5) * r, r * 0.3, colour)
			_fill(ci, centre, r, [Vector2(-0.7, 0.85), Vector2(-0.55, 0.05),
				Vector2(0, -0.12), Vector2(0.55, 0.05), Vector2(0.7, 0.85)], colour)
		&"banner":
			_line(ci, centre, r, Vector2(-0.6, -0.95), Vector2(-0.6, 0.95), colour, w)
			_fill(ci, centre, r, [Vector2(-0.55, -0.85), Vector2(0.75, -0.85),
				Vector2(0.45, -0.45), Vector2(0.75, -0.05), Vector2(-0.55, -0.05)], colour)
		&"altar":
			_line(ci, centre, r, Vector2(0, -0.95), Vector2(0, 0.4), colour, w)
			_line(ci, centre, r, Vector2(-0.45, -0.5), Vector2(0.45, -0.5), colour, w)
			ci.draw_rect(Rect2(centre + Vector2(-0.75, 0.45) * r, Vector2(1.5, 0.4) * r), colour)
		&"rings":
			ci.draw_arc(centre + Vector2(-0.3, 0.1) * r, r * 0.5, 0.0, TAU, 20, colour, w)
			ci.draw_arc(centre + Vector2(0.3, 0.1) * r, r * 0.5, 0.0, TAU, 20, colour, w)
			_fill(ci, centre, r, [Vector2(0.3, -0.95), Vector2(0.48, -0.72),
				Vector2(0.3, -0.52), Vector2(0.12, -0.72)], colour)
		&"candle":
			ci.draw_rect(Rect2(centre + Vector2(-0.28, -0.2) * r, Vector2(0.56, 1.0) * r), colour)
			ci.draw_rect(Rect2(centre + Vector2(-0.6, 0.78) * r, Vector2(1.2, 0.18) * r), colour)
			_fill(ci, centre, r, [Vector2(0, -0.95), Vector2(0.17, -0.55),
				Vector2(0, -0.35), Vector2(-0.17, -0.55)], colour)
		&"split":
			_line(ci, centre, r, Vector2(0, 0.95), Vector2(0, 0.1), colour, w)
			_line(ci, centre, r, Vector2(0, 0.1), Vector2(-0.6, -0.6), colour, w)
			_line(ci, centre, r, Vector2(0, 0.1), Vector2(0.6, -0.6), colour, w)
			ci.draw_circle(centre + Vector2(-0.6, -0.65) * r, r * 0.22, colour)
			ci.draw_circle(centre + Vector2(0.6, -0.65) * r, r * 0.22, colour)
		&"seal":
			ci.draw_arc(centre, r * 0.78, 0.0, TAU, 24, colour, w)
			_fill(ci, centre, r, [Vector2(0, -0.45), Vector2(0.13, -0.13),
				Vector2(0.45, -0.1), Vector2(0.2, 0.12), Vector2(0.28, 0.45),
				Vector2(0, 0.27), Vector2(-0.28, 0.45), Vector2(-0.2, 0.12),
				Vector2(-0.45, -0.1), Vector2(-0.13, -0.13)], colour)
		&"swords":
			# Two blades crossed: war.
			for flip: float in [1.0, -1.0]:
				_fill(ci, centre, r, [Vector2(-0.78 * flip, -0.92), Vector2(-0.62 * flip, -0.92),
					Vector2(0.55 * flip, 0.28), Vector2(0.43 * flip, 0.4)], colour)
				_line(ci, centre, r, Vector2(0.28 * flip, 0.48), Vector2(0.66 * flip, 0.1),
					colour, w * 1.1)
				_line(ci, centre, r, Vector2(0.55 * flip, 0.42), Vector2(0.8 * flip, 0.7),
					colour, w * 1.3)
				ci.draw_circle(_p(centre, r, Vector2(0.86 * flip, 0.78)), r * 0.1, colour)
		&"laurel":
			# A wreath open at the top: a name the histories keep.
			for flip: float in [1.0, -1.0]:
				ci.draw_arc(centre + Vector2(0, 0.05) * r, r * 0.72,
					PI * 0.5 - flip * 0.15, PI * 0.5 + flip * 2.3, 14, colour, w * 0.8)
				for i in 5:
					var angle := PI * 0.5 + flip * (0.35 + 0.42 * i)
					var at := Vector2(cos(angle), sin(angle)) * 0.72 + Vector2(0, 0.05)
					var out := at + Vector2(cos(angle + flip * 1.2), sin(angle + flip * 1.2)) * 0.32
					_leaf(ci, centre, r, at, out, colour)
			ci.draw_circle(centre + Vector2(0, -0.05) * r, r * 0.16, colour)
		&"dagger":
			# A short blade held point down, half hidden behind a sleeve: a quarrel
			# fought at court rather than in the field.
			_fill(ci, centre, r, [Vector2(-0.08, -0.25), Vector2(0.08, -0.25),
				Vector2(0.06, 0.62), Vector2(0.0, 0.92), Vector2(-0.06, 0.62)], colour)
			_line(ci, centre, r, Vector2(-0.34, -0.25), Vector2(0.34, -0.25), colour, w * 1.2)
			_line(ci, centre, r, Vector2(0, -0.3), Vector2(0, -0.7), colour, w * 1.4)
			ci.draw_circle(_p(centre, r, Vector2(0, -0.8)), r * 0.11, colour)
			ci.draw_arc(centre + Vector2(-0.2, -0.45) * r, r * 0.62, PI * 0.95, PI * 1.6, 10,
				colour, w * 0.8)
		&"cart":
			# A loaded wagon: what goes along the roads, or does not.
			_fill(ci, centre, r, [Vector2(-0.6, -0.1), Vector2(-0.38, -0.62), Vector2(0.3, -0.62),
				Vector2(0.52, -0.1)], colour.lightened(0.2))
			_fill(ci, centre, r, [Vector2(-0.78, -0.1), Vector2(0.7, -0.1), Vector2(0.62, 0.3),
				Vector2(-0.7, 0.3)], colour)
			_line(ci, centre, r, Vector2(0.66, 0.05), Vector2(1.0, 0.3), colour, w)
			for x: float in [-0.38, 0.32]:
				ci.draw_circle(_p(centre, r, Vector2(x, 0.45)), r * 0.28, colour)
				ci.draw_circle(_p(centre, r, Vector2(x, 0.45)), r * 0.12, colour.darkened(0.6))
		&"hamlet":
			# Two gabled roofs: a place too small for walls.
			for at: Vector2 in [Vector2(-0.42, 0.1), Vector2(0.4, 0.3)]:
				_fill(ci, centre, r, [at + Vector2(-0.4, 0.55), at + Vector2(-0.4, -0.05),
					at + Vector2(0, -0.45), at + Vector2(0.4, -0.05), at + Vector2(0.4, 0.55)], colour)
				_fill(ci, centre, r, [at + Vector2(-0.12, 0.55), at + Vector2(-0.12, 0.15),
					at + Vector2(0.12, 0.15), at + Vector2(0.12, 0.55)], colour.darkened(0.55))
		&"city":
			# The keep, with a great tower behind it and roofs crowding its walls.
			_fill(ci, centre, r, [Vector2(-0.2, 0.0), Vector2(-0.2, -0.8), Vector2(0, -1.05),
				Vector2(0.2, -0.8), Vector2(0.2, 0.0)], colour.darkened(0.12))
			_fill(ci, centre, r, [Vector2(-1.0, 0.85), Vector2(-1.0, 0.1), Vector2(-0.82, -0.1),
				Vector2(-0.66, 0.05), Vector2(-0.66, -0.62), Vector2(-0.34, -0.62), Vector2(-0.34, -0.25),
				Vector2(0.34, -0.25), Vector2(0.34, -0.62), Vector2(0.66, -0.62), Vector2(0.66, 0.05),
				Vector2(0.82, -0.1), Vector2(1.0, 0.1), Vector2(1.0, 0.85)], colour)
			_fill(ci, centre, r, [Vector2(-0.18, 0.85), Vector2(-0.18, 0.35),
				Vector2(0, 0.18), Vector2(0.18, 0.35), Vector2(0.18, 0.85)], colour.darkened(0.55))
			for x: float in [-0.5, 0.5]:
				_fill(ci, centre, r, [Vector2(x - 0.07, 0.3), Vector2(x - 0.07, 0.05),
					Vector2(x + 0.07, 0.05), Vector2(x + 0.07, 0.3)], colour.darkened(0.55))
		&"beast":
			# A horned head seen from the front.
			for flip: float in [1.0, -1.0]:
				_fill(ci, centre, r, [Vector2(0.3 * flip, -0.35), Vector2(0.95 * flip, -0.95),
					Vector2(0.72 * flip, -0.1)], colour)
			_fill(ci, centre, r, [Vector2(-0.62, -0.38), Vector2(0.62, -0.38), Vector2(0.72, 0.05),
				Vector2(0.34, 0.4), Vector2(0.28, 0.85), Vector2(-0.28, 0.85), Vector2(-0.34, 0.4),
				Vector2(-0.72, 0.05)], colour)
			for flip: float in [1.0, -1.0]:
				_fill(ci, centre, r, [Vector2(0.14 * flip, 0.08), Vector2(0.5 * flip, -0.16),
					Vector2(0.42 * flip, 0.14)], colour.darkened(0.7))
				_line(ci, centre, r, Vector2(0.12 * flip, 0.5), Vector2(0.12 * flip, 0.85),
					colour.darkened(0.6), w * 0.6)
		&"ruin":
			# A roof broken open, and nobody under it.
			_poly_line(ci, centre, r, [Vector2(-0.95, 0.05), Vector2(-0.3, -0.6), Vector2(-0.12, -0.2),
				Vector2(0.08, -0.42)], colour, w)
			_poly_line(ci, centre, r, [Vector2(0.42, -0.1), Vector2(0.95, 0.25)], colour, w)
			_line(ci, centre, r, Vector2(-0.68, -0.1), Vector2(-0.68, 0.82), colour, w)
			_line(ci, centre, r, Vector2(0.66, 0.2), Vector2(0.66, 0.82), colour, w)
			_line(ci, centre, r, Vector2(-0.95, 0.85), Vector2(0.95, 0.85), colour, w)
			for stone: Vector2 in [Vector2(-0.2, 0.66), Vector2(0.14, 0.7), Vector2(0.32, 0.5)]:
				ci.draw_circle(_p(centre, r, stone), r * 0.12, colour)
		&"granary", &"granary_shut":
			# A storehouse with its door open and light in it, or barred.
			_fill(ci, centre, r, [Vector2(-0.95, -0.25), Vector2(0, -0.92), Vector2(0.95, -0.25)], colour)
			_poly_line(ci, centre, r, [Vector2(-0.72, -0.2), Vector2(-0.72, 0.85), Vector2(0.72, 0.85),
				Vector2(0.72, -0.2)], colour, w)
			if glyph == &"granary":
				_fill(ci, centre, r, [Vector2(-0.3, 0.85), Vector2(-0.3, 0.05), Vector2(0.3, 0.05),
					Vector2(0.3, 0.85)], colour)
			else:
				_line(ci, centre, r, Vector2(-0.42, 0.1), Vector2(0.42, 0.68), colour, w)
				_line(ci, centre, r, Vector2(0.42, 0.1), Vector2(-0.42, 0.68), colour, w)
		&"vigil":
			# A lamp under a roof.
			_poly_line(ci, centre, r, [Vector2(-0.9, -0.1), Vector2(0, -0.85), Vector2(0.9, -0.1)], colour, w)
			_line(ci, centre, r, Vector2(-0.66, -0.05), Vector2(-0.66, 0.85), colour, w)
			_line(ci, centre, r, Vector2(0.66, -0.05), Vector2(0.66, 0.85), colour, w)
			_fill(ci, centre, r, [Vector2(0, -0.2), Vector2(0.24, 0.24), Vector2(0.14, 0.52),
				Vector2(-0.14, 0.52), Vector2(-0.24, 0.24)], colour)
			_line(ci, centre, r, Vector2(-0.3, 0.72), Vector2(0.3, 0.72), colour, w)
		&"leaving":
			# An arched gate, and somebody walking away from it under a bundle.
			_line(ci, centre, r, Vector2(-0.95, 0.85), Vector2(-0.95, -0.3), colour, w)
			_line(ci, centre, r, Vector2(-0.25, 0.85), Vector2(-0.25, -0.3), colour, w)
			ci.draw_arc(_p(centre, r, Vector2(-0.6, -0.3)), r * 0.35, PI, TAU, 12, colour, w)
			ci.draw_circle(_p(centre, r, Vector2(0.56, -0.5)), r * 0.19, colour)
			ci.draw_circle(_p(centre, r, Vector2(0.2, -0.16)), r * 0.2, colour)
			_line(ci, centre, r, Vector2(0.52, -0.3), Vector2(0.44, 0.3), colour, w * 1.5)
			_line(ci, centre, r, Vector2(0.44, 0.3), Vector2(0.14, 0.85), colour, w)
			_line(ci, centre, r, Vector2(0.44, 0.3), Vector2(0.78, 0.85), colour, w)
			_line(ci, centre, r, Vector2(0.52, -0.12), Vector2(0.9, 0.18), colour, w)
		&"bridge":
			_line(ci, centre, r, Vector2(-0.95, -0.25), Vector2(0.95, -0.25), colour, w * 1.4)
			for x: float in [-0.48, 0.48]:
				ci.draw_arc(_p(centre, r, Vector2(x, 0.55)), r * 0.42, PI, TAU, 14, colour, w)
			for x: float in [-0.93, 0.0, 0.93]:
				_line(ci, centre, r, Vector2(x, -0.25), Vector2(x, 0.62), colour, w)
			_line(ci, centre, r, Vector2(-0.95, 0.88), Vector2(0.95, 0.88), Color(colour, colour.a * 0.6), w * 0.7)
		&"levee":
			# A bank with the water held behind it.
			_fill(ci, centre, r, [Vector2(-0.35, -0.45), Vector2(0.05, -0.45), Vector2(0.95, 0.8),
				Vector2(-0.35, 0.8)], colour)
			for y: float in [-0.2, 0.15, 0.5]:
				_poly_line(ci, centre, r, [Vector2(-0.98, y), Vector2(-0.82, y - 0.12), Vector2(-0.66, y),
					Vector2(-0.5, y - 0.12)], colour, w * 0.8)
		&"onward":
			# The › at the end of whatever leads somewhere.
			_poly_line(ci, centre, r, [Vector2(-0.3, -0.75), Vector2(0.35, 0.0), Vector2(-0.3, 0.75)], colour, maxf(2.0, w))
		&"hunger":
			# An ear with nothing on one side of it, struck through.
			_line(ci, centre, r, Vector2(0, 0.9), Vector2(0, -0.6), colour, w)
			for i in 2:
				var y: float = -0.35 + 0.55 * i
				_leaf(ci, centre, r, Vector2(0, y), Vector2(-0.7, y - 0.5), colour)
				_leaf(ci, centre, r, Vector2(0, y), Vector2(0.7, y - 0.5), colour)
			_line(ci, centre, r, Vector2(-0.8, 0.85), Vector2(0.8, -0.05), colour.darkened(0.75), w * 2.4)
			_line(ci, centre, r, Vector2(-0.8, 0.85), Vector2(0.8, -0.05), colour, w)
		&"hills":
			for hill: Array in [[-0.42, 0.52], [0.42, 0.42]]:
				ci.draw_arc(centre + Vector2(hill[0], 0.45) * r, r * float(hill[1]), PI, TAU, 12, colour, w * 1.3, true)
		&"grass":
			for tuft: Vector2 in [Vector2(-0.55, 0.35), Vector2(0.45, 0.5), Vector2(0.0, -0.15)]:
				for lean: float in [-0.22, 0.0, 0.22]:
					_line(ci, centre, r, tuft, tuft + Vector2(lean, -0.45), colour, w)
		&"waves":
			for row in 3:
				var points: Array = []
				for t in 9:
					points.append(Vector2(-0.8 + 0.2 * t + (0.12 if row == 1 else 0.0),
						-0.45 + 0.45 * row + sin(t * PI * 0.5) * 0.13))
				_poly_line(ci, centre, r, points, colour, w)
		&"river":
			for bank: float in [-0.2, 0.2]:
				var points: Array = []
				for t in 11:
					points.append(Vector2(-0.95 + 0.19 * t, sin(t * 0.63) * 0.42 + bank))
				_poly_line(ci, centre, r, points, colour, w)
		&"eye":
			# An open eye: what the reader is watching.
			for flip: float in [1.0, -1.0]:
				var lid := PackedVector2Array()
				for i in 13:
					var x := -0.95 + 1.9 * i / 12.0
					lid.append(_p(centre, r, Vector2(x, flip * 0.62 * (1.0 - pow(absf(x) / 0.95, 1.7)))))
				ci.draw_polyline(lid, colour, w, true)
			ci.draw_circle(centre, r * 0.3, colour)
		_:
			ci.draw_circle(centre, r * 0.5, colour)


static func _p(centre: Vector2, r: float, p: Vector2) -> Vector2:
	return centre + p * r


static func _line(ci: CanvasItem, centre: Vector2, r: float, a: Vector2, b: Vector2,
		colour: Color, w: float) -> void:
	ci.draw_line(_p(centre, r, a), _p(centre, r, b), colour, w, true)


static func _poly_line(ci: CanvasItem, centre: Vector2, r: float, points: Array,
		colour: Color, w: float) -> void:
	var scaled := PackedVector2Array()
	for p in points:
		scaled.append(_p(centre, r, p))
	ci.draw_polyline(scaled, colour, w, true)


static func _fill(ci: CanvasItem, centre: Vector2, r: float, points: Array,
		colour: Color) -> void:
	var scaled := PackedVector2Array()
	for p in points:
		scaled.append(_p(centre, r, p))
	ci.draw_colored_polygon(scaled, colour)


static func _leaf(ci: CanvasItem, centre: Vector2, r: float, from: Vector2, to: Vector2,
		colour: Color) -> void:
	var mid := (from + to) * 0.5
	var side := (to - from).orthogonal().normalized() * 0.1
	_fill(ci, centre, r, [from, mid + side, to, mid - side], colour)


## Which icon belongs to each disaster and blessing.
const DISASTER_GLYPHS := {
	&"drought": &"drought",
	&"plague": &"plague",
	&"wildfire": &"flame",
	&"monster_incursion": &"claw",
	&"bountiful_harvest": &"wheat",
	&"mineral_strike": &"gem",
	&"blessed_grove": &"pine",
}

## How a deed is shown wherever one is: its mark, its colour and the word for it.
static func deed_look(payload: Dictionary) -> Dictionary:
	match String(payload.get("kind", "")):
		"hunt":
			if String(payload.get("outcome", "")) == "fell":
				return {"glyph": &"beast", "colour": Palette.DANGER, "label": "魔物に倒れる"}
			if String(payload.get("outcome", "")) == "driven":
				return {"glyph": &"beast", "colour": Palette.ACCENT, "label": "魔物を退ける"}
			return {"glyph": &"beast", "colour": Palette.ACCENT, "label": "魔物討ち"}
		"harm":
			return {"glyph": &"ruin", "colour": Palette.DANGER, "label": "魔物の害"}
		"open":
			return {"glyph": &"granary", "colour": Palette.GOOD, "label": "倉を開く"}
		"hoard":
			return {"glyph": &"granary_shut", "colour": Palette.HOUSE, "label": "買い占め"}
		"stay":
			return {"glyph": &"vigil", "colour": Palette.GOOD, "label": "疫病に留まる"}
		"flee":
			return {"glyph": &"leaving", "colour": Palette.HOUSE,
				"label": "都を捨てる" if bool(payload.get("capital", false)) else "町を捨てる"}
		"build":
			return {"glyph": thing_glyph(String(payload.get("thing", ""))), "colour": Palette.ACCENT,
				"label": "普請"}
	return {"glyph": &"scroll", "colour": Palette.TEXT_MUTED, "label": "逸話"}


## The marks the ground under a town is drawn with.
const GROUND_GLYPHS := {
	Terrain.RIVER: &"river", Terrain.PLAIN: &"grass", Terrain.HILLS: &"hills", Terrain.MOUNTAIN: &"mountain",
	Terrain.FOREST: &"pine", Terrain.COAST: &"waves", Terrain.LAKE: &"waves",
}


static func thing_glyph(thing: String) -> StringName:
	return {"bridge": &"bridge", "levee": &"levee"}.get(thing, &"tower")


## And to each kind of land.
const INDUSTRY_GLYPHS := {
	&"mining": &"mountain",
	&"forestry": &"pine",
	&"farming": &"wheat",
	&"trade": &"coin",
	&"frontier": &"tower",
}
