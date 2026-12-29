class_name Wonder3D
extends Node3D
## A wonder of space (data/strategic/wonders.json) as a 3D set piece: on the galaxy board, and turning
## slowly in the card that announces its discovery. Everything is built from code: a black hole with a
## burning disc, a pulsar, the ribs of a dead giant, a world blown apart...

const SURFACE := preload("res://src/presentation/shaders/wonder_surface.gdshader")
const ACCRETION := preload("res://src/presentation/shaders/accretion.gdshader")
const PILLAR := preload("res://src/presentation/shaders/pillar.gdshader")
const STAR := preload("res://src/presentation/shaders/star_surface.gdshader")

var kind := ""
var display_name := ""
var color := Color.WHITE
var label_height := 1.5

## [{"node", "spin": Vector3 rad/s}] parts that turn.
var _spinners: Array[Dictionary] = []
var _rng := RandomNumberGenerator.new()


## `lights`: add the wonder's own glow to the scene round it (high quality boards, cards).
func setup(p_kind: String, data: DataRegistry, lights: bool = true) -> void:
	kind = p_kind
	var def: Dictionary = data.wonders.get(kind, {})
	display_name = def.get("name", kind)
	color = Color(str(def.get("color", "#ffffff")))
	_rng.seed = hash(kind)
	match kind:
		"maw":
			_maw()
		"metronome":
			_metronome()
		"leviathan":
			_leviathan()
		"broken_anvil":
			_broken_anvil()
		"singing_spire":
			_singing_spire()
		"broken_crown":
			_broken_crown()
		"quiet_armada":
			_quiet_armada(data)
		"cradle":
			_cradle()
		"dancers":
			_dancers()
		"listener":
			_listener()
		"lantern_shoal":
			_lantern_shoal()
	if lights:
		var light := OmniLight3D.new()
		light.light_color = color.lerp(Color.WHITE, 0.2)
		light.light_energy = 1.6
		light.omni_range = 4.5
		light.position.y = 0.9
		add_child(light)


func _process(delta: float) -> void:
	for s in _spinners:
		(s["node"] as Node3D).rotate_object_local(Vector3.UP, float(s["spin"]) * delta)


func _spin(node: Node3D, speed: float) -> void:
	_spinners.append({"node": node, "spin": speed})


func _ball(radius: float, mat: Material, at: Vector3 = Vector3.ZERO, segments: int = 40) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = segments
	s.rings = segments / 2
	return SpaceKit.instance(s, mat, at)


func _glow(size: float, tint: Color, energy: float, at: Vector3, rays: float = 0.0) -> MeshInstance3D:
	return SpaceKit.instance(SpaceKit.quad(size),
			SpaceKit.shader_material(SpaceKit.MOTE, {"color": tint, "accent": tint, "energy": energy, "twinkle": 0.12, "rays": rays}), at)


# --- The Maw: a black hole in its disc -------------------------------------------

func _maw() -> void:
	label_height = 1.7
	var root := Node3D.new()
	root.position.y = 0.72
	root.rotation = Vector3(0.24, 0.0, 0.2)
	add_child(root)
	var black := StandardMaterial3D.new()
	black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	black.albedo_color = Color.BLACK
	root.add_child(_ball(0.4, black))
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * 3.5
	root.add_child(SpaceKit.instance(plane, SpaceKit.shader_material(ACCRETION, {"energy": 2.3, "inner": 0.25})))
	var lens := SpaceKit.instance(SpaceKit.quad(3.2), SpaceKit.shader_material(ACCRETION, {"energy": 1.5, "inner": 0.25, "mode": 1}))
	root.add_child(lens)
	var motes := SpaceKit.motes(_rng, 26, Vector3(1.7, 0.12, 1.7), Vector2(0.05, 0.12), Color(1.0, 0.6, 0.25), Color(1.0, 0.85, 0.6), 1.0, 0.2)
	root.add_child(motes)
	_spin(motes, 0.5)


# --- The Metronome: a pulsar -------------------------------------------------------

func _metronome() -> void:
	label_height = 1.9
	var root := Node3D.new()
	root.position.y = 0.85
	add_child(root)
	var core := ShaderMaterial.new()
	core.shader = STAR
	core.set_shader_parameter("star_color", Color(0.7, 0.88, 1.0))
	core.set_shader_parameter("energy", 4.5)
	root.add_child(_ball(0.16, core))
	root.add_child(_glow(1.9, Color(0.55, 0.8, 1.0), 1.1, Vector3.ZERO, 0.5))
	var beams := Node3D.new()
	root.add_child(beams)
	_spin(beams, 1.9)
	var mat := SpaceKit.shader_material(SpaceKit.BEAM, {"color": Color(0.5, 0.8, 1.0), "energy": 3.4, "fade": 0.8, "ripple": 0.35})
	for side in [0.0, PI]:
		var beam := SpaceKit.instance(SpaceKit.beam_mesh(2.9, 0.05, 0.34), mat)
		beam.rotation = Vector3(0, 0, 1.05 + side)
		beams.add_child(beam)
	for k in 3:
		var hoop := TorusMesh.new()
		hoop.inner_radius = 0.42 + k * 0.24
		hoop.outer_radius = hoop.inner_radius + 0.014
		hoop.rings = 56
		var band := SpaceKit.instance(hoop, BoardGeometry.additive_material(Color(0.4, 0.7, 1.0) * (0.75 - k * 0.2)))
		band.rotation = Vector3(0.35 + k * 0.3, k * 0.9, 0.2 * k)
		root.add_child(band)
		_spin(band, 0.6 - k * 0.45)


# --- The Sleeping Leviathan: ribs and skull -----------------------------------------

func _leviathan() -> void:
	label_height = 1.6
	var root := Node3D.new()
	root.position.y = 0.55
	root.rotation = Vector3(0.1, 0.55, 0.12)
	add_child(root)
	var bone := SpaceKit.shader_material(SURFACE, {"style": 2, "accent": Color(0.35, 1.0, 0.62), "energy": 1.0})
	# The spine: a long shallow S from the skull to the whip of the tail.
	var spine := PackedVector3Array()
	var widths := PackedFloat32Array()
	for i in 23:
		var t := i / 22.0
		spine.append(Vector3(lerpf(-1.25, 1.75, t), 0.42 * sin(t * PI * 0.95) - 0.12 * t, 0.34 * sin(t * PI * 1.7)))
		widths.append(lerpf(0.075, 0.012, pow(t, 0.8)))
	root.add_child(SpaceKit.instance(SpaceKit.tube(spine, widths, 7), bone))
	for i in range(3, 17):
		var t := i / 22.0
		var at := spine[i]
		var dir := (spine[i + 1] - spine[i - 1]).normalized()
		var out := dir.cross(Vector3.UP).normalized()
		var size := 0.62 * sin(clampf((t - 0.05) / 0.72, 0.0, 1.0) * PI) + 0.08
		# A knuckle on the spine, and a pair of ribs curling down and in.
		root.add_child(_ball(0.05 + 0.03 * (1.0 - t), bone, at, 10))
		for side in [-1.0, 1.0]:
			if i == 9 and side > 0.0:
				continue  # one rib is long gone
			var pts := PackedVector3Array()
			var rad := PackedFloat32Array()
			for k in 8:
				var u := k / 7.0
				var a := u * 2.35
				pts.append(at + out * side * sin(a) * size * 0.85 - Vector3.UP * (1.0 - cos(a)) * size * 0.62 - dir * 0.10 * u)
				rad.append(lerpf(0.034, 0.008, u))
			root.add_child(SpaceKit.instance(SpaceKit.tube(pts, rad, 6), bone))
	# The skull: a long wedge, brow ridge, hollow eyes, open jaw.
	var skull := Node3D.new()
	skull.position = spine[0] + Vector3(-0.2, 0.02, -0.02)
	skull.rotation = Vector3(0.0, 0.15, 0.1)
	root.add_child(skull)
	var cranium := _ball(0.2, bone, Vector3.ZERO, 18)
	cranium.scale = Vector3(1.5, 0.8, 0.95)
	skull.add_child(cranium)
	for part: Array in [[Vector3(-0.28, 0.03, 0), Vector3(-0.78, -0.05, 0), 0.13, 0.035], [Vector3(-0.1, -0.1, 0), Vector3(-0.68, -0.27, 0), 0.075, 0.025]]:
		var a: Vector3 = part[0]
		var b: Vector3 = part[1]
		skull.add_child(SpaceKit.instance(SpaceKit.tube(PackedVector3Array([a, a.lerp(b, 0.5) + Vector3(0, 0.03, 0), b]),
				PackedFloat32Array([part[2], lerpf(part[2], part[3], 0.45), part[3]]), 8), bone))
	for side in [-1.0, 1.0]:
		var eye := _ball(0.055, BoardGeometry.additive_material(Color(0.25, 1.0, 0.55) * 1.3), Vector3(-0.17, 0.05, side * 0.155), 10)
		skull.add_child(eye)
		var horn := PackedVector3Array([Vector3(0.08, 0.1, side * 0.13), Vector3(0.28, 0.16, side * 0.24), Vector3(0.52, 0.12, side * 0.2)])
		skull.add_child(SpaceKit.instance(SpaceKit.tube(horn, PackedFloat32Array([0.05, 0.03, 0.006]), 6), bone))
	# What lives in the ribcage now.
	var spores := SpaceKit.motes(_rng, 34, Vector3(1.0, 0.35, 0.5), Vector2(0.05, 0.16), Color(0.3, 1.0, 0.55), Color(0.8, 1.0, 0.4), 0.9, 1.0)
	spores.position = Vector3(0.1, 0.05, 0.1)
	root.add_child(spores)


# --- The Broken Anvil: a shattered world ----------------------------------------------

func _broken_anvil() -> void:
	label_height = 1.7
	var root := Node3D.new()
	root.position.y = 0.72
	root.rotation = Vector3(0.2, 0.0, -0.35)
	add_child(root)
	_spin(root, 0.07)
	var lava := ShaderMaterial.new()
	lava.shader = STAR
	lava.set_shader_parameter("star_color", Color(1.0, 0.42, 0.12))
	lava.set_shader_parameter("energy", 1.3)
	root.add_child(_ball(0.33, lava, Vector3(0.02, 0, 0)))
	root.add_child(_glow(2.4, Color(1.0, 0.4, 0.12), 0.75, Vector3.ZERO))
	var crust := SpaceKit.shader_material(SURFACE, {"style": 3, "color": Color(1.0, 0.38, 0.08), "energy": 1.0})
	# Pieces of the shell, still roughly where they were, flung wider on the side it was hit.
	var pieces := 26
	for i in pieces:
		var y := 1.0 - 2.0 * (i + 0.5) / pieces
		var a := i * 2.39996
		var dir := Vector3(sqrt(1.0 - y * y) * cos(a), y, sqrt(1.0 - y * y) * sin(a))
		var hit := maxf(dir.dot(Vector3(0.85, 0.35, 0.4).normalized()), 0.0)
		var far := 0.52 + _rng.randf_range(0.0, 0.05) + 0.9 * pow(hit, 1.6)
		var size := _rng.randf_range(0.21, 0.3) * (1.0 - 0.45 * hit)
		var chunk := SpaceKit.instance(SpaceKit.rock_meshes()[i % 4], crust, dir * far)
		chunk.basis = Basis.looking_at(dir, Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).scaled(Vector3(size, size, size * (0.5 + hit * 0.5)))
		root.add_child(chunk)
	var dust: Array = []
	for i in 70:
		var a := _rng.randf() * TAU
		var r := _rng.randf_range(0.85, 1.75)
		var s := _rng.randf_range(0.01, 0.045)
		dust.append([Transform3D(Basis.from_euler(Vector3(_rng.randf() * TAU, a, 0)).scaled(Vector3.ONE * s),
				Vector3(cos(a) * r, _rng.randf_range(-0.07, 0.07) * r, sin(a) * r)), Color(_rng.randf(), 0, 0, 0)])
	root.add_child(SpaceKit.swarm(SpaceKit.rock_meshes()[1], crust, dust))


# --- The Singing Spire ------------------------------------------------------------------

func _singing_spire() -> void:
	label_height = 2.3
	var mat := SpaceKit.shader_material(SpaceKit.CRYSTAL, {"color": Color(1.0, 0.28, 0.75), "accent": Color(0.45, 0.8, 1.0), "energy": 0.95})
	var root := Node3D.new()
	root.position.y = 0.35
	add_child(root)
	var items: Array = [[Transform3D(Basis.from_euler(Vector3(0.05, 0.3, -0.06)).scaled(Vector3(1.75, 2.5, 1.75)), Vector3(0, 0.75, 0)), Color(0, 0, 0, 0)]]
	for i in 13:
		var a := i * 2.39996
		var lean := 0.28 + 0.05 * i
		var tall := 1.75 - i * 0.105
		var dir := Vector3(cos(a), 0, sin(a))
		var basis := Basis(Vector3(dir.z, 0, -dir.x).normalized(), lean) * Basis(Vector3.UP, a)
		items.append([Transform3D(basis.scaled(Vector3(tall * 0.8, tall, tall * 0.8)), dir * (0.2 + i * 0.045) + Vector3(0, tall * 0.28 - 0.1, 0)),
				Color(_rng.randf(), 0, 0, 0)])
	root.add_child(SpaceKit.swarm(SpaceKit.shard_mesh(), mat, items))
	for i in 6:
		var a := TAU * i / 6.0 + 0.2
		var rock := SpaceKit.instance(SpaceKit.rock_meshes()[i % 4], ModelFactory.material("rock"), Vector3(cos(a) * 0.42, -0.14, sin(a) * 0.42))
		rock.scale = Vector3.ONE * _rng.randf_range(0.16, 0.3)
		root.add_child(rock)
	# The song: a shaft of light, and shards orbiting to its beat.
	var ray := SpaceKit.instance(SpaceKit.beam_mesh(3.2, 0.2, 0.05), SpaceKit.shader_material(SpaceKit.BEAM,
			{"color": Color(0.75, 0.6, 1.0), "energy": 0.55, "fade": 1.0, "ripple": 0.7}), Vector3(0, 0.6, 0))
	ray.rotation.z = PI
	root.add_child(ray)
	var ring: Array = []
	for i in 18:
		var a := TAU * i / 18.0
		var s := _rng.randf_range(0.1, 0.22)
		ring.append([Transform3D(Basis.from_euler(Vector3(_rng.randf() - 0.5, a, _rng.randf() - 0.5)).scaled(Vector3(s, s * 1.3, s)),
				Vector3(cos(a) * 1.05, 0.9 + 0.14 * sin(a * 3.0), sin(a) * 1.05)), Color(i / 18.0, 0, 0, 0)])
	var orbit := SpaceKit.swarm(SpaceKit.shard_mesh(), mat, ring)
	root.add_child(orbit)
	_spin(orbit, 0.35)
	root.add_child(_glow(2.6, Color(1.0, 0.4, 0.85), 0.5, Vector3(0, 0.7, 0)))


# --- The Broken Crown: a piece of an inhabited ring -----------------------------------------

func _broken_crown() -> void:
	label_height = 2.1
	var root := Node3D.new()
	root.position = Vector3(0, 1.15, -0.1)
	root.rotation = Vector3(-0.12, 0.35, 0.14)
	add_child(root)
	var radius := 1.4
	var land := SpaceKit.shader_material(SURFACE, {"style": 1, "color": Color(1.0, 0.8, 0.45), "energy": 1.0})
	var from := PI - 0.12
	var to := TAU + 0.3
	root.add_child(SpaceKit.instance(_band(radius, 0.56, 0.0, from, to, true), land))
	root.add_child(SpaceKit.instance(_band(radius + 0.09, 0.62, 0.0, from, to, false), ModelFactory.material("hull")))
	for z in [-0.31, 0.31]:
		root.add_child(SpaceKit.instance(_band(radius - 0.09, 0.03, z, from, to, true), ModelFactory.material("trim")))
		root.add_child(SpaceKit.instance(_wall(radius - 0.1, radius + 0.09, z, from, to), ModelFactory.material("dark")))
	# Atmosphere held in by the walls, and lights along the rim.
	root.add_child(SpaceKit.instance(_band(radius - 0.05, 0.58, 0.0, from, to, true), BoardGeometry.additive_material(Color(0.2, 0.55, 0.75) * 0.35)))
	var lamps: Array = []
	for i in 34:
		var a := lerpf(from, to, i / 33.0)
		for z in [-0.315, 0.315]:
			lamps.append([Transform3D(Basis().scaled(Vector3.ONE * 0.075), Vector3(cos(a) * (radius + 0.05), sin(a) * (radius + 0.05), z)),
					Color(_rng.randf(), 0.0 if _rng.randf() < 0.7 else 1.0, 0, 0)])
	root.add_child(SpaceKit.swarm(SpaceKit.quad(), SpaceKit.shader_material(SpaceKit.MOTE,
			{"color": Color(0.5, 0.95, 1.0), "accent": Color(1.0, 0.35, 0.25), "energy": 1.6, "twinkle": 0.7}), lamps))
	# Where it broke: plates and girders tumbling away from both ends.
	for end in [from, to]:
		for i in 9:
			var a: float = end + (-1.0 if end == from else 1.0) * _rng.randf_range(0.03, 0.62)
			var r := radius + _rng.randf_range(-0.2, 0.25)
			var plate := BoxMesh.new()
			plate.size = Vector3(_rng.randf_range(0.04, 0.2), _rng.randf_range(0.02, 0.05), _rng.randf_range(0.04, 0.22))
			var piece := SpaceKit.instance(plate, ModelFactory.material("hull" if i % 2 == 0 else "dark"),
					Vector3(cos(a) * r, sin(a) * r, _rng.randf_range(-0.3, 0.3)))
			piece.rotation = Vector3(_rng.randf() * TAU, _rng.randf() * TAU, 0)
			root.add_child(piece)


## A strip of a wheel's rim round Z: `radius`, `width` along Z centred on `z`, facing in or out.
func _band(radius: float, width: float, z: float, from: float, to: float, inward: bool) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 64
	for i in steps:
		var a0 := lerpf(from, to, i / float(steps))
		var a1 := lerpf(from, to, (i + 1) / float(steps))
		var n0 := Vector3(cos(a0), sin(a0), 0)
		var n1 := Vector3(cos(a1), sin(a1), 0)
		var lo := Vector3(0, 0, z - width / 2.0)
		var hi := Vector3(0, 0, z + width / 2.0)
		for v: Array in [[n0, lo], [n1, lo], [n1, hi], [n0, lo], [n1, hi], [n0, hi]]:
			st.set_normal(-v[0] if inward else v[0])
			st.add_vertex(v[0] * radius + v[1])
	return st.commit()


func _wall(inner: float, outer: float, z: float, from: float, to: float) -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := 64
	for i in steps:
		var a0 := lerpf(from, to, i / float(steps))
		var a1 := lerpf(from, to, (i + 1) / float(steps))
		var n0 := Vector3(cos(a0), sin(a0), 0)
		var n1 := Vector3(cos(a1), sin(a1), 0)
		for v: Vector3 in [n0 * inner, n1 * inner, n1 * outer, n0 * inner, n1 * outer, n0 * outer]:
			st.set_normal(Vector3(0, 0, signf(z)))
			st.add_vertex(v + Vector3(0, 0, z))
	return st.commit()


# --- The Quiet Armada ---------------------------------------------------------------------

func _quiet_armada(data: DataRegistry) -> void:
	label_height = 1.4
	var root := Node3D.new()
	root.position.y = 0.5
	root.rotation.y = 0.5
	add_child(root)
	var ghost := Color(0.45, 0.6, 0.95)
	var styles := ["", "veltari", "kesh", "raider"]
	var classes := ["cruiser", "frigate", "corvette", "destroyer", "frigate", "corvette"]
	var n := 0
	for row in 4:
		for k in range(-row, row + 1, 2):
			var unit: String = classes[n % classes.size()]
			if not data.units.has(unit):
				unit = "frigate"
			var ship := ModelFactory.build(data, Unit3D.model_id_for(data, data.units[unit], styles[n % styles.size()]), Color(0.3, 0.34, 0.45),
					styles[n % styles.size()], true)
			var size := ModelFactory.bounds(ship).size.x
			ship.scale = Vector3.ONE * (0.62 if row == 0 else 0.46) / maxf(size, 0.1)
			ship.position = Vector3(0.95 - row * 0.58, 0.16 * sin(n * 1.9), k * 0.36)
			ship.rotation = Vector3(_rng.randf_range(-0.12, 0.12), _rng.randf_range(-0.06, 0.06), 0)
			root.add_child(ship)
			root.add_child(_glow(0.42, ghost, 0.5, ship.position + Vector3(-0.2, 0.04, 0)))
			n += 1
	var mist := SpaceKit.motes(_rng, 34, Vector3(1.5, 0.25, 1.2), Vector2(0.05, 0.13), ghost, Color(0.8, 0.9, 1.0), 0.7, 0.6)
	root.add_child(mist)


# --- The Cradle: a pillar of newborn suns ----------------------------------------------------

func _cradle() -> void:
	label_height = 2.7
	for k in 3:
		var quad := QuadMesh.new()
		quad.size = Vector2(1.0, 1.0)
		var sheet := SpaceKit.instance(quad, SpaceKit.shader_material(PILLAR, {"color": [Color(1.0, 0.42, 0.72), Color(1.0, 0.62, 0.45), Color(0.6, 0.45, 1.0)][k],
				"accent": Color(0.3, 0.5, 1.0), "energy": 0.85, "seed": k * 7.3}),
				Vector3([0.0, 0.4, -0.45][k], [1.15, 0.85, 0.75][k], [0.0, 0.2, 0.15][k]))
		sheet.scale = Vector3([2.0, 1.5, 1.4][k], [2.7, 1.9, 1.6][k], 1.0)
		sheet.custom_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
		add_child(sheet)
	var suns: Array = []
	for i in 9:
		suns.append([Transform3D(Basis().scaled(Vector3.ONE * _rng.randf_range(0.35, 0.95)),
				Vector3(_rng.randf_range(-0.5, 0.5), 0.35 + i * 0.22, _rng.randf_range(-0.1, 0.35))), Color(_rng.randf(), _rng.randf(), 0.1, 0)])
	add_child(SpaceKit.swarm(SpaceKit.quad(), SpaceKit.shader_material(SpaceKit.MOTE,
			{"color": Color(1.0, 0.9, 0.75), "accent": Color(0.7, 0.85, 1.0), "energy": 1.3, "twinkle": 0.25, "rays": 0.9}), suns))


# --- The Dancers: twin comets -------------------------------------------------------------------

func _dancers() -> void:
	label_height = 1.5
	var root := Node3D.new()
	root.position.y = 0.62
	root.rotation = Vector3(0.22, 0.0, 0.16)
	add_child(root)
	var pair := Node3D.new()
	root.add_child(pair)
	_spin(pair, 0.55)
	var tail := SpaceKit.shader_material(SpaceKit.BEAM, {"color": Color(0.45, 0.85, 1.0), "energy": 0.95, "fade": 1.6, "ripple": 0.12})
	var wisp := SpaceKit.shader_material(SpaceKit.BEAM, {"color": Color(0.85, 0.7, 1.0), "energy": 0.6, "fade": 2.0})
	for side in [0.0, PI]:
		var arm := Node3D.new()
		arm.rotation.y = side
		pair.add_child(arm)
		var ice := SpaceKit.instance(SpaceKit.rock_meshes()[0 if side == 0.0 else 2], SpaceKit.ice_material(), Vector3(0.62, 0, 0))
		ice.scale = Vector3.ONE * 0.17
		arm.add_child(ice)
		arm.add_child(_glow(1.0, Color(0.6, 0.9, 1.0), 1.1, Vector3(0.62, 0, 0), 0.3))
		for t: Array in [[2.35, 0.17, 0.95, tail], [1.7, 0.1, 1.15, wisp]]:
			var pts := PackedVector3Array()
			var rad := PackedFloat32Array()
			for i in 26:
				var u := i / 25.0  # 0: the tail's tip .. 1: the comet
				var a: float = (1.0 - u) * float(t[0])
				var r := 0.62 + (1.0 - u) * 0.75 * float(t[2])
				pts.append(Vector3(cos(a) * r, 0.05 * sin(a * 3.0) * (1.0 - u), sin(a) * r))
				rad.append(lerpf(float(t[1]) * 1.5, float(t[1]) * 0.55, u))
			arm.add_child(SpaceKit.instance(SpaceKit.tube(pts, rad, 12), t[3]))


# --- The Listener: a mirror that looks back ---------------------------------------------------------

func _listener() -> void:
	label_height = 1.9
	var root := Node3D.new()
	root.position.y = 0.85
	add_child(root)
	root.add_child(_ball(0.62, SpaceKit.shader_material(SURFACE, {"style": 0, "color": Color(1.0, 0.8, 0.3), "accent": Color(0.6, 0.55, 1.0), "energy": 1.0}),
			Vector3.ZERO, 64))
	root.add_child(_glow(2.5, Color(1.0, 0.75, 0.3), 0.32, Vector3.ZERO))
	# Rings of small black stones circling it at impossible angles.
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.03, 0.03, 0.05)
	stone.metallic = 0.8
	stone.roughness = 0.2
	stone.emission_enabled = true
	stone.emission = Color(1.0, 0.7, 0.25)
	stone.emission_energy_multiplier = 0.12
	for k in 2:
		var ring: Array = []
		for i in 26:
			var a := TAU * i / 26.0
			var box := Basis.from_euler(Vector3(0, -a, 0)).scaled(Vector3(0.035, 0.12, 0.07))
			ring.append([Transform3D(box, Vector3(cos(a), 0, sin(a)) * (0.95 + k * 0.2)), Color(0, 0, 0, 0)])
		var mesh := BoxMesh.new()
		var swarm := SpaceKit.swarm(mesh, stone, ring)
		var tilt := Node3D.new()
		tilt.rotation = Vector3(0.45 - k * 1.1, 0, 0.5 - k * 0.8)
		tilt.add_child(swarm)
		root.add_child(tilt)
		_spin(swarm, 0.22 - k * 0.5)


# --- The Lantern Shoal ----------------------------------------------------------------------------------

func _lantern_shoal() -> void:
	label_height = 1.7
	var root := Node3D.new()
	root.position.y = 0.6
	add_child(root)
	var items: Array = []
	for i in 74:
		var t := i / 73.0
		var arm := i % 3
		var a := t * 4.6 + arm * TAU / 3.0
		var r := 0.18 + 1.5 * t
		var s := _rng.randf_range(0.09, 0.2) * (1.35 - 0.5 * t)
		items.append([Transform3D(Basis.from_euler(Vector3(_rng.randf_range(-0.3, 0.3), a, _rng.randf_range(-0.3, 0.3))).scaled(Vector3.ONE * s),
				Vector3(cos(a) * r, _rng.randf_range(-0.1, 0.16) + 0.35 * (1.0 - t), sin(a) * r)), Color(_rng.randf(), _rng.randf(), t * 0.2, 0)])
	var shoal := SpaceKit.swarm(SpaceKit.bell_mesh(), SpaceKit.shader_material(SpaceKit.JELLY,
			{"color": Color(1.0, 0.62, 0.2), "accent": Color(1.0, 0.35, 0.6), "energy": 1.5}), items)
	root.add_child(shoal)
	_spin(shoal, 0.13)
	var sparks := SpaceKit.motes(_rng, 60, Vector3(1.5, 0.3, 1.5), Vector2(0.05, 0.15), Color(1.0, 0.75, 0.35), Color(1.0, 0.5, 0.75), 1.0, 0.8)
	root.add_child(sparks)
	_spin(sparks, 0.08)
	root.add_child(_glow(2.6, Color(1.0, 0.6, 0.25), 0.4, Vector3(0, 0.15, 0)))
