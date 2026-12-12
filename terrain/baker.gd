@tool
extends RefCounted

const N = 257
const STEP = 120.0 / 256
const DOMES = [[18,22,13,2.5],[31,39,14,3.1],[48,27,11,2.3],[39,53,10,1.8],[88,65,14,3.5],[105,78,13,3.1],[86,89,12,2.1],[104,55,11,2.3],[61,44,8,1.5],[51,82,10,1.7],[19,83,8,1.6]]
var hills = field(801,.017,4)
var ridges = field(122,.13,3)
var grit = field(71,.60,1)
var blocks = field(421,.48,1)
var fault_field = field(613,.21,1)
var rift = Curve2D.new()
var paths: Array[Curve2D] = []

func field(seed_value:int, frequency:float, octaves:int) -> FastNoiseLite:
	var n = FastNoiseLite.new()
	n.seed = seed_value
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n.frequency = frequency
	n.fractal_octaves = octaves
	return n

func path(a:Vector2,b:Vector2,wave:float,phase:float) -> Curve2D:
	var c = Curve2D.new()
	var delta = b-a
	for k in 13:
		var t = k/12.0
		var angle = t*TAU*1.25+phase
		var side = delta.normalized().orthogonal()
		var pos = a+delta*t+side*wave*sin(angle)
		var handle = (delta+side*wave*cos(angle)*TAU*1.25)/36.
		c.add_point(pos,-handle,handle)
	return c

func base(p:Vector2) -> float:
	var h = 3.5+3.5*hills.get_noise_2dv(p)
	for d in DOMES:
		h += d[3]*(1.-smoothstep(0.,d[2],p.distance_to(Vector2(d[0],d[1]))))
	var diagonal = (p.x+p.y)*.5
	var grade = lerpf(2.0,9.5,smoothstep(24.,96.,diagonal))
	var relief = h-3.5
	var room = 10.7-grade if relief > 0. else grade-1.4
	return grade+room*tanh(relief/room)

func elevation(p:Vector2,pad_height:float) -> float:
	var micro = grit.get_noise_2dv(p)
	var h = base(p)
	var offset = rift.get_closest_offset(p)
	var center = rift.sample_baked(offset)
	var tangent = rift.sample_baked(minf(offset+.5,rift.get_baked_length()))-rift.sample_baked(maxf(0.,offset-.5))
	# Coordinates here run east and north. The left normal points to the high bank.
	var northeast_distance = (p-center).dot(Vector2(-tangent.y,tangent.x).normalized())
	var r = p.distance_to(center)+.45*ridges.get_noise_2dv(p)
	var wall = 1.-smoothstep(1.5,5.,r)
	h -= wall*2.25
	var fracture = 1.-absf(ridges.get_noise_2dv(p))
	h += wall*(.62*(fracture-.65)+.16*roundf(2.*blocks.get_noise_2dv(p)))
	h = lerpf(h, snappedf(h,.38),.65*4.*wall*(1.-wall))
	var interior = 1.-smoothstep(2.,4.,r)
	if interior > 0.:
		# Offset neighboring slabs and cut narrow seams through the broken patches.
		var fault = fault_field.get_noise_2dv(p)
		var patch = .35+.65*smoothstep(-.45,.35,ridges.get_noise_2dv(p))
		var slab = .90*blocks.get_noise_2dv(p)+.31*snappedf(fault*2.,1.)
		var seam = .48*(1.-smoothstep(.04,.25,absf(fault)))
		h += interior*patch*(slab-seam)
	for c in paths:
		var d = p.distance_to(c.get_closest_point(p))
		if d < 2.:
			h += -.22*exp(-d*d/.24)+.05*exp(-pow(d-.68,2)/.045)
	# Carry the new ledge into the existing uphill grade near the high plain.
	h += 1.5*smoothstep(1.3,4.4,northeast_distance)*(1.-smoothstep(18.,40.,northeast_distance))
	var radius = p.distance_to(Vector2(102,102))
	h = lerpf(pad_height+.007*micro,h+.05*micro,smoothstep(8.8,13.8,radius))
	h += .15*exp(-pow(radius-8.9,2)/.35)
	h = lerpf(1.,h,smoothstep(.5,15.,p.distance_to(Vector2(30,30))))
	h = lerpf(11.,h,smoothstep(.5,15.,p.distance_to(Vector2(90,90))))
	return clampf(h,1.,11.)

func bake() -> void:
	rift = path(Vector2(18,108),Vector2(102,14),3.,0.)
	blocks.noise_type = FastNoiseLite.TYPE_CELLULAR
	blocks.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	paths.clear()
	for k in 4:
		var shift = Vector2(k*2.6,-k*1.1)
		paths.append(path(Vector2(88,103)+shift,Vector2(55,62)+shift,2.8,.6))
	for k in 2:
		paths.append(path(Vector2(21+k*3,5),Vector2(64+k*3,54),4.,.1))
	paths.append(path(Vector2(4,48),Vector2(29,97),3.,.4))
	paths.append(path(Vector2(115,33),Vector2(99,79),3.,.7))
	var raw = PackedFloat32Array()
	var heights = PackedFloat32Array()
	raw.resize(N*N)
	heights.resize(N*N)
	var pad_height = 10.45
	for z in N:
		for x in N:
			raw[z*N+x] = elevation(Vector2(x,256-z)*STEP,pad_height)
	for z in N:
		for x in N:
			var i = z*N+x
			heights[i] = .76*raw[i]+.06*(raw[z*N+maxi(0,x-1)]+raw[z*N+mini(256,x+1)]+raw[maxi(0,z-1)*N+x]+raw[mini(256,z+1)*N+x])
	var img = Image.create_from_data(N,N,false,Image.FORMAT_RF,heights.to_byte_array())
	assert(img.save_exr("res://terrain/heightmap.exr",true)==OK)
	var saved = Image.load_from_file("res://terrain/heightmap.exr")
	assert(saved.get_size() == Vector2i(N,N))
	saved.convert(Image.FORMAT_RF)
	build_assets(saved.get_data().to_float32_array())
	print("Baked ",N*N," height samples.")

# A rounded-square radial outline keeps the original survey bounds while
# leaving space for scalloped coves and projecting rock shoulders.
func boundary_radius(a:float) -> float:
	var norm = pow(pow(absf(cos(a)),5.)+pow(absf(sin(a)),5.),.2)
	return (54.7+1.8*sin(7.*a+.3)+1.3*sin(13.*a-.8)+.7*cos(21.*a))/norm

func bake_boundary(h:PackedFloat32Array) -> void:
	var rock = SurfaceTool.new()
	rock.begin(Mesh.PRIMITIVE_TRIANGLES)
	rock.set_smooth_group(-1)
	var rings:Array[PackedVector3Array] = []
	var sections = 379
	for j in sections:
		var a = TAU*j/sections
		var dir = Vector2.from_angle(a)
		var radius = boundary_radius(a)
		var depth = 4.6+2.4*sin(9.*a+.5)+1.2*cos(17.*a)
		var peak = 3.4+1.0*sin(11.*a)+.65*cos(29.*a)
		var section = PackedVector3Array()
		for k in 5:
			var inset:float = [-depth,-depth*.69,-depth*.42,.75,1.0][k]
			var p = dir*(radius+inset)
			var grid = (p+Vector2(60,60))/STEP
			var y = h[clampi(roundi(grid.y),0,256)*N+clampi(roundi(grid.x),0,256)]
			var fracture = blocks.get_noise_2dv(p)
			p += dir*(.65*fracture)
			var lift:float = [-.4,.52*peak,peak,.81*peak,-2.6][k]+.78*fracture
			section.append(Vector3(p.x,y+lift,p.y))
		rings.append(section)
	for j in sections:
		var left = rings[j]
		var right = rings[(j+1)%sections]
		for k in 4:
			for v in [left[k],left[k+1],right[k],left[k+1],right[k+1],right[k]]:
				rock.add_vertex(v)
	rock.generate_normals()
	var mesh = rock.commit()
	assert(ResourceSaver.save(mesh,"res://terrain/boundary.res",ResourceSaver.FLAG_COMPRESS)==OK)
	var shape = mesh.create_trimesh_shape()
	shape.backface_collision = true
	assert(ResourceSaver.save(shape,"res://terrain/boundary_collision.res",ResourceSaver.FLAG_COMPRESS)==OK)

func build_assets(h:PackedFloat32Array) -> void:
	bake_boundary(h)
	var verts = PackedVector3Array()
	var normals = PackedVector3Array()
	var idx = PackedInt32Array()
	for z in N:
		for x in N:
			var i = z*N+x
			verts.append(Vector3(x*STEP-60,h[i],z*STEP-60))
			var dx = (h[z*N+mini(x+1,256)]-h[z*N+maxi(x-1,0)])/(STEP*(mini(x+1,256)-maxi(x-1,0)))
			var dz = (h[mini(z+1,256)*N+x]-h[maxi(z-1,0)*N+x])/(STEP*(mini(z+1,256)-maxi(z-1,0)))
			normals.append(Vector3(-dx,1,-dz).normalized())
			var center = Vector2((x+.5)*STEP-60,(z+.5)*STEP-60)
			if x<256 and z<256 and center.length()<boundary_radius(center.angle()):
				idx.append_array(PackedInt32Array([i,i+1,i+N,i+1,i+N+1,i+N]))
	var arrays = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=verts
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_INDEX]=idx
	var mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	assert(ResourceSaver.save(mesh,"res://terrain/surface.res",ResourceSaver.FLAG_COMPRESS)==OK)
	var shape = mesh.create_trimesh_shape()
	assert(ResourceSaver.save(shape,"res://terrain/collision.res",ResourceSaver.FLAG_COMPRESS)==OK)
	var rng = RandomNumberGenerator.new()
	rng.seed=7103
	var stones = MultiMesh.new()
	stones.transform_format=MultiMesh.TRANSFORM_3D
	stones.mesh=BoxMesh.new()
	stones.instance_count=820
	for i in stones.instance_count:
		var offset = rng.randf()*rift.get_baked_length()
		var p = rift.sample_baked(offset)
		var tangent = (rift.sample_baked(minf(offset+.2,rift.get_baked_length()))-rift.sample_baked(maxf(0.,offset-.2))).normalized()
		p += tangent.orthogonal()*rng.randfn(0.,1.65)
		var y = h[roundi(256-p.y/STEP)*N+roundi(p.x/STEP)]
		var size = rng.randf_range(.12,1.05)
		var axis = Basis.from_euler(Vector3(rng.randf_range(-.45,.45),rng.randf()*TAU,rng.randf_range(-.45,.45)))
		axis = axis.scaled_local(Vector3(size,size*rng.randf_range(.32,.74),size*rng.randf_range(.48,1.4)))
		stones.set_instance_transform(i,Transform3D(axis,Vector3(p.x-60,y+size*.06,60-p.y)))
	assert(ResourceSaver.save(stones,"res://terrain/rubble.res",ResourceSaver.FLAG_COMPRESS)==OK)











