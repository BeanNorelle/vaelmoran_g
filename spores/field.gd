extends Node3D

signal terrain_refreshed
signal footprint_created(at: Vector3, strength: float)
signal airborne_disturbance(at: Vector3, detection_radius: float)

@export_range(0.05,1.2,.01) var maximum_depth := 0.6
@export_range(0.,1.,.01) var base_compaction := .12
@export_range(.001,.1,.001) var recovery_m_per_second := .012
@export_range(0.,3.,.1) var particle_intensity := 1.
@export_range(2.,30.,1.) var detailed_radius := 9.
@export var powder_casts_shadows := false
@export_group("Ground textures")

const STEP := 120./256.
const CHUNK := 15.
const RES := 128
const SHADER = preload("res://spores/powder.gdshader")
var field: Image
var chunks: Dictionary = {}
var stamps: Dictionary = {}
var meshes: Array[PlaneMesh] = []
var deposited := 0.
var clean_material := ShaderMaterial.new()
var lod_timer := 0.
var walker: CharacterBody3D

func _ready() -> void:
	var scene = get_parent()
	var mesh:Mesh = scene.get_node("Terrain").mesh
	var terrain = scene.get_node_or_null("Terrain3D")
	if terrain and not terrain.is_visible_in_tree():
		terrain = null
	var cache_path := "user://powder_%s.bin" % scene.scene_file_path.sha256_text().left(16)
	var key := cache_key(mesh,terrain)
	if not read_cache(cache_path,key):
		build_field(mesh,terrain)
		write_cache(cache_path,key)
	build_chunks()
	walker = get_node("Walker")
	walker.start(self)

# Hash saved inputs so a sculpt edit still invalidates the cache when the region
# file keeps its name and size. Bump the format if accumulation math changes.
func cache_key(mesh:Mesh,terrain) -> String:
	var inputs := PackedStringArray(["powder-v3",str(maximum_depth),str(base_compaction)])
	for clear in clearings():
		inputs.append("%s,%s,%s" % [clear.global_position.snapped(Vector3.ONE*.01),clear.get_meta("radius",4.),clear.get_meta("strength",1.)])
	var files := PackedStringArray([mesh.resource_path])
	if terrain:
		if terrain.data_directory.is_empty(): return ""
		inputs.append(str(terrain.vertex_spacing))
		var regions := ResourceLoader.list_directory(terrain.data_directory)
		regions.sort()
		for name in regions:
			if name.begins_with("terrain3d") and name.ends_with(".res"):
				files.append(terrain.data_directory.path_join(name))
		if files.size()==1: return ""
	for path in files:
		if not FileAccess.file_exists(path): return ""
		var digest := FileAccess.get_sha256(path)
		if digest.is_empty(): return ""
		inputs.append(path+digest)
	return "|".join(inputs).sha256_text()

func read_cache(path:String,key:String) -> bool:
	if key.is_empty() or not FileAccess.file_exists(path): return false
	var file := FileAccess.open(path,FileAccess.READ)
	if not file or file.get_length()!=64+257*257*16: return false
	if file.get_buffer(64).get_string_from_ascii()!=key: return false
	var pixels := file.get_buffer(257*257*16)
	if pixels.size()!=257*257*16: return false
	field = Image.create_from_data(257,257,false,Image.FORMAT_RGBAF,pixels)
	return true

func write_cache(path:String,key:String) -> void:
	if key.is_empty(): return
	var temporary := path+".%s.tmp" % OS.get_process_id()
	var file := FileAccess.open(temporary,FileAccess.WRITE)
	if not file: return
	var written := file.store_buffer(key.to_ascii_buffer()) and file.store_buffer(field.get_data())
	file.close()
	if not written or DirAccess.rename_absolute(temporary,path)!=OK:
		DirAccess.remove_absolute(temporary)

# Places where something has pushed the powder back, such as thick mycelium:
# Node3D markers in the "powder_clear" group, with a "radius" (m) and an
# optional "strength" (0..1, how much of the depth is removed at the centre).
func clearings() -> Array[Node3D]:
	var found: Array[Node3D] = []
	for node in get_tree().get_nodes_in_group(&"powder_clear"):
		if node is Node3D: found.append(node)
	return found

func build_field(mesh:Mesh,terrain) -> void:
	var clears := clearings()
	var source = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var heights := PackedFloat32Array()
	heights.resize(257*257)
	for z in 257:
		for x in 257:
			var i = z*257+x
			heights[i] = terrain.data.get_height(source[i]) if terrain else source[i].y
	field = Image.create_empty(257,257,false,Image.FORMAT_RGBAF)
	var outline = preload("res://terrain/baker.gd").new()
	var variation := FastNoiseLite.new()
	variation.seed = 3147
	variation.frequency = .048
	for z in 257:
		for x in 257:
			var p := Vector2(x*STEP-60,z*STEP-60)
			var y := heights[z*257+x]
			var edge_distance:float = outline.boundary_radius(p.angle())-p.length()
			if not is_finite(y) or edge_distance<.7:
				continue
			var gradient := Vector2.ZERO
			var shelter := 0.
			for dir in [Vector2i.RIGHT,Vector2i.LEFT,Vector2i.UP,Vector2i.DOWN]:
				var near_y := neighbor(heights,x+dir.x,z+dir.y,y)
				gradient += Vector2(dir)*(near_y-y)/(2.*STEP)
				shelter += neighbor(heights,x+dir.x*7,z+dir.y*7,y)-y
			var low := smoothstep(-65.,65.,p.y-p.x)
			var grain := variation.get_noise_2dv(p)
			var pocket := clampf(shelter*.25,-1.,1.5)
			var rock_shelter := .15*(1.-smoothstep(3.,10.,edge_distance))
			var catchment := .17+.71*low+.27*grain+.42*pocket-.03*(y-5.)+rock_shelter
			var exposure := smoothstep(.14,1.05,gradient.length())
			var depth := maximum_depth*clampf(catchment,0.,1.)*(1.-.97*exposure)
			for clear in clears:
				var radius := float(clear.get_meta("radius",4.))
				var reach := p.distance_to(Vector2(clear.global_position.x,clear.global_position.z))
				depth *= 1.-float(clear.get_meta("strength",1.))*(1.-smoothstep(radius*.55,radius,reach))
			var compaction := clampf(base_compaction+.32*exposure+.15*(1.-low)+.10*grain,0.,.9)
			field.set_pixel(x,z,Color(y,depth,compaction,1.))

func build_chunks() -> void:
	# Keep near-field vertices close to the footprint map's texel spacing.
	# At midrange, one interval per terrain height sample is sufficient.
	for subdivisions in [95,31,7]:
		var plane := PlaneMesh.new()
		plane.size = Vector2(CHUNK,CHUNK)
		plane.subdivide_width = subdivisions
		plane.subdivide_depth = subdivisions
		meshes.append(plane)
	var shared_field := ImageTexture.create_from_image(field)
	clean_material.shader = SHADER

	clean_material.set_shader_parameter("terrain_field",shared_field)
	clean_material.set_shader_parameter("noise_lattice",preload("res://spores/powder_noise.png"))
	clean_material.set_shader_parameter("prints",ImageTexture.create_from_image(Image.create_empty(1,1,false,Image.FORMAT_RGBAF)))
	for z in 8:
		for x in 8:
			var chunk := MeshInstance3D.new()
			chunk.position = Vector3(-60+(x+.5)*CHUNK,0,-60+(z+.5)*CHUNK)
			chunk.mesh = meshes[2]
			chunk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if powder_casts_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			chunk.custom_aabb = AABB(Vector3(-7.5,-5,-7.5),Vector3(15,25,15))
			chunk.material_override = clean_material
			add_child(chunk)
			chunks[Vector2i(x,z)] = chunk

# Construction Mode hook: the powder map is derived from the terrain, so a sculpt
# or a depth change needs a rebuild. Chunk meshes stay put; only the shared image
# and the footprint stamps, which are keyed to the old depths, are replaced.
func refresh() -> void:
	var scene = get_parent()
	var terrain = scene.get_node_or_null("Terrain3D")
	if terrain and not terrain.is_visible_in_tree():
		terrain = null
	build_field(scene.get_node("Terrain").mesh,terrain)
	var texture = clean_material.get_shader_parameter("terrain_field")
	if texture is ImageTexture:
		texture.update(field)
	else:
		clean_material.set_shader_parameter("terrain_field",ImageTexture.create_from_image(field))
	for k in stamps.keys():
		chunks[k].material_override = clean_material
	stamps.clear()
	terrain_refreshed.emit()

func neighbor(h:PackedFloat32Array,x:int,z:int,fallback:float) -> float:
	var v := h[clampi(z,0,256)*257+clampi(x,0,256)]
	return v if is_finite(v) else fallback

func sample(p:Vector3) -> Color:
	var uv := (Vector2(p.x,p.z)+Vector2(60,60))/STEP
	var x := clampi(floori(uv.x),0,255)
	var z := clampi(floori(uv.y),0,255)
	var f := (uv-Vector2(x,z)).clamp(Vector2.ZERO,Vector2.ONE)
	return field.get_pixel(x,z).lerp(field.get_pixel(x+1,z),f.x).lerp(field.get_pixel(x,z+1).lerp(field.get_pixel(x+1,z+1),f.x),f.y)

func tile(p:Vector2) -> Vector2i:
	return Vector2i(((p+Vector2(60,60))/CHUNK).floor())

func pixel_position(p:Vector2,k:Vector2i) -> Vector2:
	return ((p+Vector2(60,60))/CHUNK-Vector2(k))*RES+Vector2(.5,.5)

# Remaining indentation in metres is also a queryable trail for creature AI.
func track_strength(at:Vector3) -> float:
	var p := Vector2(at.x,at.z)
	var k := tile(p)
	if not stamps.has(k):
		return 0.
	var pixel := Vector2i(pixel_position(p,k).round())
	var value:Color = stamps[k].image.get_pixelv(pixel)
	return maxf(0.,value.r-(deposited-value.b))

func stamp(at:Vector3,forward:Vector2,strength:float,running:bool) -> void:
	var p := Vector2(at.x,at.z)
	var lower := tile(p-Vector2(.48,.48))
	var upper := tile(p+Vector2(.48,.48))
	for z in range(lower.y,upper.y+1):
		for x in range(lower.x,upper.x+1):
			var k := Vector2i(x,z)
			if not chunks.has(k): continue
			if not stamps.has(k):
				var img := Image.create_empty(RES+2,RES+2,false,Image.FORMAT_RGBAF)
				var tex := ImageTexture.create_from_image(img)
				stamps[k] = {"image":img,"texture":tex,"expires":deposited}
				chunks[k].material_override = clean_material.duplicate()
				chunks[k].material_override.set_shader_parameter("has_prints",true)
				chunks[k].material_override.set_shader_parameter("prints",tex)
			var img:Image = stamps[k].image
			var center := pixel_position(p,k)
			for j in range(maxi(0,floori(center.y)-4),mini(RES+2,ceili(center.y)+5)):
				for i in range(maxi(0,floori(center.x)-4),mini(RES+2,ceili(center.x)+5)):
					var d := (Vector2(i,j)-center)*CHUNK/RES
					var r := Vector2(d.dot(forward)/.32,d.dot(forward.orthogonal())/.175).length()
					if r>1.45: continue
					var old := img.get_pixel(i,j)
					var remain := maxf(0.,old.r-(deposited-old.b))
					var press := strength*(1.-smoothstep(.18,1.,r))
					var rim := strength*.12*exp(-pow((r-1.)/.22,2))
					var depth := maxf(remain,press)+.001
					img.set_pixel(i,j,Color(depth,maxf(old.g*remain/maxf(old.r,.001),rim),deposited,1))
					stamps[k].expires = maxf(stamps[k].expires,deposited+depth)
			stamps[k].texture.update(img)
	footprint_created.emit(at,strength)
	airborne_disturbance.emit(at,(2.+strength*9.)*(1.6 if running else 1.)*particle_intensity)

func _process(delta:float) -> void:
	deposited += delta*recovery_m_per_second
	for k in stamps.keys():
		if deposited >= stamps[k].expires:
			chunks[k].material_override = clean_material
			stamps.erase(k)
		else:
			chunks[k].material_override.set_shader_parameter("deposited",deposited)
	lod_timer -= delta
	if lod_timer>0. or not walker: return
	lod_timer=.25
	for k in chunks:
		var chunk:MeshInstance3D = chunks[k]
		var offset := Vector2(chunk.position.x-walker.position.x,chunk.position.z-walker.position.z).abs()
		var dist := (offset-Vector2.ONE*CHUNK*.5).max(Vector2.ZERO).length()
		var lod := 2
		if dist<detailed_radius: lod=0
		elif dist<detailed_radius+CHUNK: lod=1
		if chunk.mesh!=meshes[lod]: chunk.mesh=meshes[lod]
