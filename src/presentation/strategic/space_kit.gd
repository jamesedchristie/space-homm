class_name SpaceKit
extends RefCounted
## Building blocks for the scenery of living space (RegionProps, Wonder3D): crystal shards, tubes
## that follow a curve, instanced clouds of small things, and materials for their shaders.
## Meshes and materials are shared through a cache.

const CRYSTAL := preload("res://src/presentation/shaders/crystal.gdshader")
const JELLY := preload("res://src/presentation/shaders/jelly.gdshader")
const MOTE := preload("res://src/presentation/shaders/mote.gdshader")
const BEAM := preload("res://src/presentation/shaders/beam.gdshader")

static var _cache: Dictionary = {}


static func shader_material(shader: Shader, params: Dictionary = {}) -> ShaderMaterial:
	var key := "%s|%s" % [shader.resource_path, var_to_str(params)]
	if _cache.has(key):
		return _cache[key]
	var m := ShaderMaterial.new()
	m.shader = shader
	for k: String in params:
		m.set_shader_parameter(k, params[k])
	_cache[key] = m
	return m


## A six-sided crystal: prism with pointed ends, 1 tall (-0.5..0.5), about 0.3 wide, flat facets.
static func shard_mesh() -> Mesh:
	if _cache.has("shard"):
		return _cache["shard"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := 0.15
	for i in 6:
		var a0 := TAU * i / 6.0
		var a1 := TAU * (i + 1) / 6.0
		var p0 := Vector3(cos(a0) * r, -0.3, sin(a0) * r)
		var p1 := Vector3(cos(a1) * r, -0.3, sin(a1) * r)
		var q0 := Vector3(p0.x * 0.86, 0.22, p0.z * 0.86)
		var q1 := Vector3(p1.x * 0.86, 0.22, p1.z * 0.86)
		var top := Vector3(0.02, 0.5, 0.0)
		var bottom := Vector3(0.0, -0.5, 0.0)
		for tri: Array in [[p0, q0, q1], [p0, q1, p1], [q0, top, q1], [p0, p1, bottom]]:
			_flat(st, tri[0], tri[1], tri[2])
	_cache["shard"] = st.commit()
	return _cache["shard"]


static func _flat(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (c - a).cross(b - a).normalized()
	var out := (a + b + c) / 3.0
	var order := [a, b, c]
	if n.dot(Vector3(out.x, out.y * 0.3, out.z)) < 0.0:
		n = -n
		order = [a, c, b]
	for v: Vector3 in order:
		st.set_normal(n)
		st.add_vertex(v)


## A tube along `points` with a radius at each of them. UV.y runs 0 (first point) .. 1 (last).
static func tube(points: PackedVector3Array, radii: PackedFloat32Array, sides: int = 8) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rings: Array = []
	var side := Vector3.RIGHT
	for i in points.size():
		var dir := (points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]).normalized()
		side = side - dir * side.dot(dir)
		if side.length() < 0.01:
			side = dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.FORWARD)
		side = side.normalized()
		var other := dir.cross(side)
		var ring: Array = []
		for k in sides:
			var a := TAU * k / sides
			ring.append(side * cos(a) + other * sin(a))
		rings.append(ring)
	for i in points.size() - 1:
		for k in sides:
			var k1 := (k + 1) % sides
			var quad := [[i, k], [i + 1, k], [i + 1, k1], [i, k], [i + 1, k1], [i, k1]]
			for q: Array in quad:
				var n: Vector3 = rings[q[0]][q[1]]
				st.set_normal(n)
				st.set_uv(Vector2(float(q[1]) / sides, float(q[0]) / (points.size() - 1)))
				st.add_vertex(points[q[0]] + n * radii[q[0]])
	return st.commit()


## A cone of light pointing along -Y from the origin: wide at the far end, for beams.
static func beam_mesh(length: float, near: float, far: float) -> Mesh:
	var pts := PackedVector3Array()
	var radii := PackedFloat32Array()
	for i in 9:
		var t := i / 8.0
		pts.append(Vector3(0, -length * (1.0 - t), 0))  # UV.y 0 = the far end
		radii.append(lerpf(far, near, t))
	return tube(pts, radii, 14)


static func quad(size: float = 1.0) -> Mesh:
	var key := "quad%s" % size
	if not _cache.has(key):
		var q := QuadMesh.new()
		q.size = Vector2.ONE * size
		_cache[key] = q
	return _cache[key]


static func instance(mesh: Mesh, mat: Material, at: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = at
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## Many copies of one mesh: `items` is [[Transform3D, Color custom data]...].
static func swarm(mesh: Mesh, mat: Material, items: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = items.size()
	for i in items.size():
		mm.set_instance_transform(i, items[i][0])
		mm.set_instance_custom_data(i, items[i][1])
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


## Points of light: `count` motes in a box round the origin.
static func motes(rng: RandomNumberGenerator, count: int, half: Vector3, size: Vector2, color: Color, accent: Color,
		energy: float = 1.0, drift: float = 1.0, rays: float = 0.0) -> MultiMeshInstance3D:
	var items: Array = []
	for i in count:
		var at := Vector3(rng.randf_range(-half.x, half.x), rng.randf_range(-half.y, half.y), rng.randf_range(-half.z, half.z))
		var s := rng.randf_range(size.x, size.y)
		items.append([Transform3D(Basis().scaled(Vector3.ONE * s), at), Color(rng.randf(), rng.randf(), rng.randf() * drift, 0)])
	return swarm(quad(), shader_material(MOTE, {"color": color, "accent": accent, "energy": energy, "rays": rays}), items)


## Jelly bells floating in a box round the origin.
static func bells(rng: RandomNumberGenerator, count: int, half: Vector3, size: Vector2, color: Color, accent: Color,
		energy: float = 1.0) -> MultiMeshInstance3D:
	var items: Array = []
	for i in count:
		var at := Vector3(rng.randf_range(-half.x, half.x), rng.randf_range(-half.y, half.y), rng.randf_range(-half.z, half.z))
		items.append([Transform3D(Basis().scaled(Vector3.ONE * rng.randf_range(size.x, size.y)), at),
				Color(rng.randf(), rng.randf(), rng.randf(), 0)])
	return swarm(bell_mesh(), shader_material(JELLY, {"color": color, "accent": accent, "energy": energy}), items)


## A jelly's bell with a few trailing threads, 1 across.
static func bell_mesh() -> Mesh:
	if _cache.has("bell"):
		return _cache["bell"]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs := 14
	var rows := 6
	var point := func(row: int, k: int) -> Vector3:
		var polar := (row / float(rows)) * PI * 0.58
		var a := TAU * k / segs
		return Vector3(sin(polar) * cos(a) * 0.5, cos(polar) * 0.42, sin(polar) * sin(a) * 0.5)
	for row in rows:
		for k in segs:
			var quad_pts := [point.call(row, k), point.call(row + 1, k), point.call(row + 1, k + 1),
					point.call(row, k), point.call(row + 1, k + 1), point.call(row, k + 1)]
			for v: Vector3 in quad_pts:
				st.set_normal(Vector3(v.x, v.y * 1.4 + 0.05, v.z).normalized())
				st.add_vertex(v)
	for k in 5:
		var a := TAU * k / 5.0 + 0.3
		var root := Vector3(cos(a) * 0.3, -0.05, sin(a) * 0.3)
		var tip := Vector3(cos(a + 0.5) * 0.16, -0.85 - 0.2 * (k % 2), sin(a + 0.5) * 0.16)
		var wide := Vector3(-sin(a), 0, cos(a)) * 0.035
		for v: Vector3 in [root - wide, root + wide, tip]:
			st.set_normal(Vector3(cos(a), 0, sin(a)))
			st.add_vertex(v)
	_cache["bell"] = st.commit()
	return _cache["bell"]


## Chunks of rock or ice: [mesh] a few shapes shared by every field.
static func rock_meshes() -> Array:
	if not _cache.has("rocks"):
		var list: Array = []
		for i in 4:
			var rock := ModelFactory.build_rock(1000 + i * 17, 1.0)
			list.append(rock.mesh)
			rock.free()
		_cache["rocks"] = list
	return _cache["rocks"]


static func ice_material() -> StandardMaterial3D:
	if not _cache.has("ice"):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color("7fb4c8")
		m.metallic = 0.2
		m.roughness = 0.12
		m.metallic_specular = 0.9
		m.emission_enabled = true
		m.emission = Color("3fa9d8")
		m.emission_energy_multiplier = 0.12
		m.rim_enabled = true
		m.rim = 1.0
		m.rim_tint = 0.2
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_cache["ice"] = m
	return _cache["ice"]
