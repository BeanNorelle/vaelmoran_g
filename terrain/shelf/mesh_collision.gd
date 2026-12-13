extends StaticBody3D
class_name VaelmoraMeshCollision

# Collision for a long imported model (the fallen fungal trunk): add this as a
# child StaticBody3D of the model's instance. At runtime it cuts the parent's
# meshes into slices along their longest axis and wraps each in a convex hull,
# so the player walks around the shape (and can't walk through a flared end)
# wherever the model is moved or scaled in the editor.

## Convex slices along the model's long axis. More fit curves better.
@export_range(1, 16) var slices := 6
## Directions sampled per slice; each keeps its farthest vertex as a hull point.
@export_range(12, 96) var hull_points := 40


func _ready() -> void:
	var model := get_parent() as Node3D
	if model == null:
		return
	var points: Array[Vector3] = []
	for mesh_node in model.find_children("*", "MeshInstance3D", true, false):
		var mi := mesh_node as MeshInstance3D
		var to_model := _local_to(model, mi)
		for i in mi.mesh.get_surface_count():
			for v: Vector3 in mi.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
				points.append(to_model * v)
	if points.is_empty():
		return
	# This body sits at the model's origin, so model space is body space.
	var box := AABB(points[0], Vector3.ZERO)
	for p in points:
		box = box.expand(p)
	var axis := box.get_longest_axis_index()
	var lo_all := box.position[axis]
	var length := box.size[axis]
	var overlap := length * 0.02
	var dirs := _directions(hull_points)
	for k in slices:
		var lo := lo_all + length * k / slices - overlap
		var hi := lo_all + length * (k + 1) / slices + overlap
		var best := {}
		for p in points:
			if p[axis] < lo or p[axis] > hi:
				continue
			for j in dirs.size():
				var reach: float = p.dot(dirs[j])
				if not best.has(j) or reach > best[j][0]:
					best[j] = [reach, p]
		if best.size() < 8:
			continue
		var hull := PackedVector3Array()
		for j in best:
			hull.append(best[j][1])
		var shape := ConvexPolygonShape3D.new()
		shape.points = hull
		var col := CollisionShape3D.new()
		col.name = "Hull %d" % (k + 1)
		col.shape = shape
		add_child(col)


func _local_to(top: Node3D, node: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = node
	while n != top and n is Node3D:
		t = (n as Node3D).transform * t
		n = n.get_parent()
	return t


func _directions(count: int) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var golden := PI * (3.0 - sqrt(5.0))
	for i in count:
		var y := 1.0 - 2.0 * (i + 0.5) / count
		var r := sqrt(1.0 - y * y)
		out.append(Vector3(cos(golden * i) * r, y, sin(golden * i) * r))
	return out
