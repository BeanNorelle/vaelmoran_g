extends RefCounted
class_name VaelmoraItemGlyphs

# Thin line-art item glyphs, drawn rather than imported so they stay crisp at any
# slot size and match the fibre-thin borders. Coordinates are in a 0..1 box.


static func draw(ci: CanvasItem, kind: String, rect: Rect2, color: Color, width := 1.5) -> void:
	var p := func(x: float, y: float) -> Vector2:
		return rect.position + Vector2(x, y) * rect.size
	var line := func(points: Array) -> void:
		var pts := PackedVector2Array()
		for q in points:
			pts.append(p.call(q.x, q.y))
		ci.draw_polyline(pts, color, width, true)
	var ring := func(cx: float, cy: float, r: float) -> void:
		ci.draw_arc(p.call(cx, cy), r * rect.size.x, 0.0, TAU, 28, color, width, true)
	var V := func(x: float, y: float) -> Vector2: return Vector2(x, y)

	match kind:
		"hood":
			line.call([V.call(.22, .82), V.call(.24, .44), V.call(.36, .24), V.call(.5, .18), V.call(.64, .24), V.call(.76, .44), V.call(.78, .82)])
			line.call([V.call(.34, .82), V.call(.36, .52), V.call(.5, .4), V.call(.64, .52), V.call(.66, .82)])
		"mask":
			line.call([V.call(.2, .38), V.call(.5, .3), V.call(.8, .38), V.call(.74, .62), V.call(.5, .76), V.call(.26, .62), V.call(.2, .38)])
			for i in 3:
				var y := .44 + i * .08
				line.call([V.call(.32, y), V.call(.68, y)])
		"wrap":
			line.call([V.call(.3, .2), V.call(.18, .34), V.call(.24, .82), V.call(.76, .82), V.call(.82, .34), V.call(.7, .2), V.call(.5, .28), V.call(.3, .2)])
			line.call([V.call(.32, .44), V.call(.5, .5), V.call(.68, .44)])
			line.call([V.call(.3, .6), V.call(.5, .66), V.call(.7, .6)])
		"tunic":
			line.call([V.call(.34, .14), V.call(.2, .28), V.call(.26, .4), V.call(.32, .36), V.call(.3, .88), V.call(.7, .88), V.call(.68, .36), V.call(.74, .4), V.call(.8, .28), V.call(.66, .14), V.call(.5, .22), V.call(.34, .14)])
			line.call([V.call(.31, .52), V.call(.69, .52)])
		"cloak":
			line.call([V.call(.5, .12), V.call(.36, .2), V.call(.32, .34), V.call(.18, .88), V.call(.82, .88), V.call(.68, .34), V.call(.64, .2), V.call(.5, .12)])
			line.call([V.call(.4, .36), V.call(.5, .28), V.call(.6, .36), V.call(.56, .88)])
		"glove":
			line.call([V.call(.32, .84), V.call(.3, .44), V.call(.34, .2), V.call(.42, .2), V.call(.44, .4), V.call(.46, .16), V.call(.54, .16), V.call(.56, .4), V.call(.6, .2), V.call(.68, .22), V.call(.66, .5), V.call(.76, .4), V.call(.8, .46), V.call(.66, .66), V.call(.64, .84)])
			line.call([V.call(.32, .72), V.call(.64, .72)])
		"legs":
			line.call([V.call(.3, .16), V.call(.7, .16), V.call(.72, .86), V.call(.56, .86), V.call(.5, .36), V.call(.44, .86), V.call(.28, .86), V.call(.3, .16)])
		"boot":
			line.call([V.call(.3, .2), V.call(.3, .66), V.call(.2, .76), V.call(.22, .84), V.call(.8, .84), V.call(.8, .74), V.call(.52, .64), V.call(.5, .2)])
		"lantern":
			line.call([V.call(.42, .14), V.call(.58, .14)])
			line.call([V.call(.5, .14), V.call(.5, .24)])
			ring.call(.5, .52, .24)
			line.call([V.call(.38, .8), V.call(.62, .8)])
			ci.draw_circle(p.call(.5, .52), rect.size.x * .07, Color(color, color.a * 0.6))
		"satchel":
			line.call([V.call(.2, .4), V.call(.8, .4), V.call(.76, .84), V.call(.24, .84), V.call(.2, .4)])
			line.call([V.call(.3, .4), V.call(.36, .18), V.call(.64, .18), V.call(.7, .4)])
			line.call([V.call(.2, .52), V.call(.5, .6), V.call(.8, .52)])
		"knife":
			line.call([V.call(.2, .82), V.call(.38, .64)])
			line.call([V.call(.32, .58), V.call(.44, .7)])
			line.call([V.call(.38, .64), V.call(.78, .18), V.call(.6, .5), V.call(.44, .7)])
		"flask":
			line.call([V.call(.44, .14), V.call(.56, .14), V.call(.56, .34), V.call(.72, .5), V.call(.72, .84), V.call(.28, .84), V.call(.28, .5), V.call(.44, .34), V.call(.44, .14)])
			line.call([V.call(.32, .62), V.call(.68, .62)])
		"waterskin":
			line.call([V.call(.46, .14), V.call(.56, .14), V.call(.56, .26), V.call(.72, .4), V.call(.76, .7), V.call(.6, .86), V.call(.4, .86), V.call(.24, .7), V.call(.3, .44), V.call(.46, .28), V.call(.46, .14)])
		"cap":
			line.call([V.call(.16, .5), V.call(.24, .32), V.call(.4, .22), V.call(.6, .22), V.call(.76, .32), V.call(.84, .5), V.call(.16, .5)])
			line.call([V.call(.42, .5), V.call(.4, .82), V.call(.6, .82), V.call(.58, .5)])
		"jar":
			line.call([V.call(.32, .2), V.call(.68, .2), V.call(.68, .3), V.call(.32, .3), V.call(.32, .2)])
			line.call([V.call(.3, .3), V.call(.26, .4), V.call(.26, .82), V.call(.74, .82), V.call(.74, .4), V.call(.7, .3)])
			line.call([V.call(.36, .54), V.call(.64, .54)])
		"thread":
			ring.call(.5, .5, .3)
			ring.call(.5, .5, .2)
			line.call([V.call(.8, .5), V.call(.88, .78)])
		"resin":
			line.call([V.call(.5, .14), V.call(.64, .4), V.call(.72, .6), V.call(.66, .78), V.call(.5, .86), V.call(.34, .78), V.call(.28, .6), V.call(.36, .4), V.call(.5, .14)])
			line.call([V.call(.42, .62), V.call(.44, .72)])
		"shard":
			line.call([V.call(.3, .82), V.call(.22, .44), V.call(.5, .14), V.call(.8, .36), V.call(.62, .84), V.call(.3, .82)])
			line.call([V.call(.5, .14), V.call(.46, .5), V.call(.62, .84)])
		"guano":
			line.call([V.call(.14, .8), V.call(.26, .58), V.call(.4, .44), V.call(.52, .4), V.call(.66, .46), V.call(.78, .6), V.call(.86, .8), V.call(.14, .8)])
			line.call([V.call(.34, .62), V.call(.44, .56)])
			line.call([V.call(.56, .58), V.call(.66, .64)])
		_:
			ring.call(.5, .5, .3)
