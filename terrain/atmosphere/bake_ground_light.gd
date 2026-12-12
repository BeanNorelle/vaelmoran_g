extends RefCounted

# Bake diffuse spill at the basin height-field spacing. Only the small rectangle
# reached by each fixture needs work. Both receivers sample this same texture.
static func signature(field: Image, markers: Array[Node]) -> String:
	var state := HashingContext.new()
	state.start(HashingContext.HASH_SHA256)
	state.update(field.get_data())
	for marker: Node3D in markers:
		state.update(var_to_bytes([marker.global_position, marker.is_visible_in_tree(), marker.get_meta("radius"), marker.get_meta("energy"), marker.get_meta("tint")]))
	return state.finish().hex_encode()

static func from_markers(field: Image, markers: Array[Node]) -> Image:
	var size := field.get_width()
	var step_m := 120.0 / float(size - 1)
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBAH)
	for marker: Node3D in markers:
		if not marker.is_visible_in_tree():
			continue
		var lamp := marker.global_position
		var center := (Vector2(lamp.x, lamp.z) + Vector2(60, 60)) / step_m
		var radius := float(marker.get_meta("radius"))
		var tint: Color = marker.get_meta("tint")
		var energy := float(marker.get_meta("energy"))
		var pixels := Vector2.ONE * radius / step_m
		var begin := Vector2i((center - pixels).floor()).clampi(1, size - 2)
		var end := Vector2i((center + pixels).ceil()).clampi(1, size - 2)
		for z in range(begin.y, end.y + 1):
			for x in range(begin.x, end.x + 1):
				var surface := field.get_pixel(x, z)
				if surface.a < 0.98:
					continue
				var toward := lamp - Vector3(x * step_m - 60.0, surface.r, z * step_m - 60.0)
				if toward.length_squared() >= radius * radius:
					continue
				var normal := Vector3(field.get_pixel(x-1, z).r - field.get_pixel(x+1, z).r, 2.0 * step_m, field.get_pixel(x, z-1).r - field.get_pixel(x, z+1).r).normalized()
				var incidence := clampf(normal.dot(toward.normalized()), 0.0, 1.0)
				var falloff := 1.0 - smoothstep(0.0, radius, toward.length())
				var light := tint * (0.58 * minf(energy, 3.0) * incidence * falloff * falloff)
				image.set_pixel(x, z, image.get_pixel(x, z) + light)
	return image
