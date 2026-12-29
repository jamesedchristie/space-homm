class_name StationKit
extends RefCounted
## Space stations and modules as 3D models, built from code. A station grows with its people: a hub
## and a wheel at first, then a second wheel, gardens under glass, towers and solar wings. Each kind
## of module (data/empire/modules.json) has a shape of its own.

const SKIN := preload("res://src/presentation/shaders/habitat.gdshader")


static func skin(color: Color, lit: float = 0.55, density: float = 22.0) -> ShaderMaterial:
	return SpaceKit.shader_material(SKIN, {"team": color, "lit": lit, "density": density})


## Which look a station of this many people has (it is rebuilt when the stage changes).
static func stage(population: int) -> int:
	return clampi((population + 1) / 2, 1, 5)


## The station, about 0.9 across at its smallest and 1.5 at its largest, centred on the origin.
## Parts that turn are Tumbler nodes' parents, so it moves by itself.
static func station(p_stage: int, color: Color) -> Node3D:
	var root := Node3D.new()
	var hull := ModelFactory.material("hull", color)
	var dark := ModelFactory.material("dark")
	var trim := ModelFactory.material("trim")
	var stripe := ModelFactory.material("stripe", color)
	var skin_mat := skin(color)
	# The spindle: docks at the bottom, a tower that gets taller.
	var tall := 0.34 + 0.09 * p_stage
	_tube(root, [Vector3(0, -0.26, 0), Vector3(0, -0.2, 0), Vector3(0, tall * 0.55, 0), Vector3(0, tall, 0)], [0.05, 0.085, 0.07, 0.018], skin_mat, 12)
	_tube(root, [Vector3(0, tall, 0), Vector3(0, tall + 0.2, 0)], [0.008, 0.003], trim, 5)
	_dot(root, Vector3(0, tall + 0.21, 0), 0.016, color.lightened(0.4))
	for k in 3:
		var a := TAU * k / 3.0
		var arm := Vector3(cos(a), 0, sin(a))
		_tube(root, [arm * 0.05 + Vector3(0, -0.2, 0), arm * 0.2 + Vector3(0, -0.26, 0)], [0.02, 0.014], dark, 6)
		_dot(root, arm * 0.215 + Vector3(0, -0.262, 0), 0.012, Color(1.0, 0.45, 0.25) if k == 0 else Color(0.5, 1.0, 0.7))
	# The first wheel, spinning for weight.
	_wheel(root, 0.33, 0.052, 0.0, skin_mat, hull, 0.35, 4)
	if p_stage >= 2:
		_wheel(root, 0.47, 0.04, 0.15, skin_mat, hull, -0.22, 6)
	if p_stage >= 3:
		# Gardens under glass.
		for k in 3:
			var a := TAU * k / 3.0 + 0.5
			var at := Vector3(cos(a), 0, sin(a)) * 0.2 + Vector3(0, -0.06, 0)
			var dome := SphereMesh.new()
			dome.radius = 0.075
			dome.height = 0.15
			root.add_child(SpaceKit.instance(dome, _garden(), at))
			_tube(root, [at + Vector3(0, -0.05, 0), at + Vector3(0, -0.012, 0)], [0.05, 0.08], hull, 10)
	if p_stage >= 4:
		# Solar wings on long booms.
		for side in [-1.0, 1.0]:
			_tube(root, [Vector3(0, tall * 0.6, 0), Vector3(side * 0.42, tall * 0.6, 0)], [0.012, 0.01], dark, 5)
			for k in 2:
				var panel := BoxMesh.new()
				panel.size = Vector3(0.16, 0.008, 0.34)
				var wing := SpaceKit.instance(panel, _solar(), Vector3(side * (0.42 + k * 0.18), tall * 0.6, 0))
				wing.rotation.x = 0.35
				root.add_child(wing)
	if p_stage >= 5:
		_wheel(root, 0.6, 0.048, -0.12, skin_mat, stripe, 0.14, 8)
		for k in 4:
			var a := TAU * k / 4.0
			var at := Vector3(cos(a), 0, sin(a)) * 0.11
			_tube(root, [at + Vector3(0, 0.1, 0), at + Vector3(0, tall * 0.75, 0)], [0.035, 0.012], skin_mat, 7)
	root.add_child(SpaceKit.instance(SpaceKit.quad(0.9 + 0.12 * p_stage), SpaceKit.shader_material(SpaceKit.MOTE,
			{"color": color.lightened(0.3), "accent": color, "energy": 0.16, "twinkle": 0.05})))
	return root


## A module, about 1.1 across, centred on the origin.
static func module(id: String, module_color: Color, team: Color, halo: bool = true) -> Node3D:
	var root := Node3D.new()
	var hull := ModelFactory.material("hull", team)
	var dark := ModelFactory.material("dark")
	var trim := ModelFactory.material("trim")
	var skin_mat := skin(team, 0.5, 26.0)
	match id:
		"sun_farm":
			# A flower of mirrors round a boiler.
			for k in 8:
				var arm := Node3D.new()
				arm.rotation.y = TAU * k / 8.0
				root.add_child(arm)
				var panel := BoxMesh.new()
				panel.size = Vector3(0.3, 0.008, 0.2)
				var petal := SpaceKit.instance(panel, _solar(), Vector3(0.34, 0.05, 0))
				petal.rotation.z = 0.42
				arm.add_child(petal)
				_tube(arm, [Vector3(0.05, 0, 0), Vector3(0.24, 0.01, 0)], [0.012, 0.01], dark, 5)
			_tube(root, [Vector3(0, -0.12, 0), Vector3(0, 0.06, 0), Vector3(0, 0.16, 0)], [0.07, 0.085, 0.05], skin_mat, 10)
			_dot(root, Vector3(0, 0.27, 0), 0.055, Color(1.0, 0.8, 0.35), 1.6)
			_tumble(root, 0.08)
		"ore_works":
			# A smelter with a rock in its jaws.
			_tube(root, [Vector3(-0.42, 0, 0), Vector3(-0.3, 0, 0), Vector3(0.02, 0, 0), Vector3(0.1, 0, 0)], [0.07, 0.15, 0.17, 0.1], skin_mat, 8)
			for k in 3:
				var a := TAU * k / 3.0 + 0.5
				var d := Vector3(0, sin(a), cos(a))
				_tube(root, [Vector3(0.05, 0, 0) + d * 0.14, Vector3(0.22, 0, 0) + d * 0.25, Vector3(0.44, 0, 0) + d * 0.14], [0.03, 0.026, 0.012], dark, 6)
			var rock := SpaceKit.instance(SpaceKit.rock_meshes()[1], SpaceKit.shader_material(Wonder3D.SURFACE,
					{"style": 3, "color": Color(1.0, 0.45, 0.12), "energy": 1.0}), Vector3(0.32, 0, 0))
			rock.scale = Vector3.ONE * 0.14
			root.add_child(rock)
			var spin := Tumbler.new()
			spin.spin = Vector3(0.5, 0.3, 0)
			rock.add_child(spin)
			for k in 2:
				_tube(root, [Vector3(-0.22, 0.12, -0.08 + k * 0.16), Vector3(-0.26, 0.32, -0.08 + k * 0.16)], [0.03, 0.022], hull, 7)
				_dot(root, Vector3(-0.26, 0.335, -0.08 + k * 0.16), 0.024, Color(1.0, 0.5, 0.15), 1.5)
			_dot(root, Vector3(0.13, 0, 0), 0.07, Color(1.0, 0.45, 0.12), 0.9)
		"observatory":
			# A great dish and a long eye.
			var dish := _dish(0.36, 0.14, trim)
			dish.position = Vector3(0, 0.1, 0)
			dish.rotation = Vector3(0.0, 0.0, -0.6)
			root.add_child(dish)
			_dot(dish, Vector3(0, 0.3, 0), 0.022, Color(0.55, 0.85, 1.0), 1.6)
			for k in 3:
				var a := TAU * k / 3.0
				_tube(dish, [Vector3(cos(a) * 0.3, 0.1, sin(a) * 0.3), Vector3(0, 0.29, 0)], [0.006, 0.005], dark, 4)
			_tube(root, [Vector3(0, -0.24, 0), Vector3(0, -0.05, 0), Vector3(0, 0.1, 0)], [0.09, 0.1, 0.04], skin_mat, 10)
			_tube(root, [Vector3(-0.1, -0.16, 0.14), Vector3(0.24, 0.0, 0.3)], [0.05, 0.06], hull, 9)
			_dot(root, Vector3(0.25, 0.005, 0.305), 0.045, Color(0.45, 0.75, 1.0), 0.9)
			_tumble(root, 0.05)
		"garden_ring":
			# A wheel of green under glass.
			var wheel := Node3D.new()
			root.add_child(wheel)
			for spec: Array in [[0.4, 0.09, _garden()], [0.4, 0.05, hull]]:
				var t := TorusMesh.new()
				t.inner_radius = spec[0] - spec[1]
				t.outer_radius = spec[0] + spec[1]
				t.rings = 48
				t.ring_segments = 12
				wheel.add_child(SpaceKit.instance(t, spec[2], Vector3(0, 0.0 if spec[1] > 0.06 else -0.06, 0)))
			for k in 6:
				var a := TAU * k / 6.0
				_tube(wheel, [Vector3(cos(a), 0, sin(a)) * 0.06, Vector3(cos(a), 0, sin(a)) * 0.33], [0.012, 0.012], trim, 5)
			_tube(root, [Vector3(0, -0.14, 0), Vector3(0, 0.0, 0), Vector3(0, 0.16, 0)], [0.04, 0.08, 0.03], skin_mat, 10)
			_tumble(wheel, 0.18)
			root.rotation.x = 0.12
		"ice_harvester":
			# Nets spread wide, tanks amidships.
			for side in [-1.0, 1.0]:
				_tube(root, [Vector3(0, 0, side * 0.08), Vector3(0.12, 0.05, side * 0.42)], [0.018, 0.012], dark, 5)
				var net := QuadMesh.new()
				net.size = Vector2(0.42, 0.34)
				var sail := SpaceKit.instance(net, BoardGeometry.additive_material(Color(0.3, 0.8, 0.85) * 0.35), Vector3(0.16, 0.05, side * 0.32))
				sail.rotation.y = side * 0.5 + PI / 2.0
				root.add_child(sail)
			for k in 3:
				var tank := SphereMesh.new()
				tank.radius = 0.095
				tank.height = 0.19
				root.add_child(SpaceKit.instance(tank, SpaceKit.ice_material() if k == 1 else trim, Vector3(-0.18 + k * 0.17, 0.02, 0)))
			_tube(root, [Vector3(-0.42, 0, 0), Vector3(-0.28, 0, 0), Vector3(0.24, 0, 0), Vector3(0.32, 0, 0)], [0.05, 0.07, 0.05, 0.02], skin_mat, 8)
			var chunk := SpaceKit.instance(SpaceKit.rock_meshes()[2], SpaceKit.ice_material(), Vector3(0.45, 0.06, 0.02))
			chunk.scale = Vector3.ONE * 0.09
			root.add_child(chunk)
		"resonator":
			# A tuning fork round a singing crystal.
			var crystal := SpaceKit.instance(SpaceKit.shard_mesh(), SpaceKit.shader_material(SpaceKit.CRYSTAL,
					{"color": Color(1.0, 0.3, 0.75), "accent": Color(0.5, 0.9, 1.0), "energy": 1.2}), Vector3(0, 0.12, 0))
			crystal.scale = Vector3(0.6, 0.6, 0.6)
			root.add_child(crystal)
			_tumble(crystal, 0.8)
			for side in [-1.0, 1.0]:
				_tube(root, [Vector3(0, -0.24, 0), Vector3(side * 0.24, -0.14, 0), Vector3(side * 0.24, 0.36, 0)], [0.05, 0.035, 0.022], hull, 7)
				_dot(root, Vector3(side * 0.24, 0.375, 0), 0.02, Color(1.0, 0.5, 0.85), 1.4)
			for k in 2:
				var hoop := TorusMesh.new()
				hoop.inner_radius = 0.3 + k * 0.08
				hoop.outer_radius = hoop.inner_radius + 0.012
				var ring := SpaceKit.instance(hoop, BoardGeometry.additive_material(Color(1.0, 0.45, 0.85) * (0.8 - k * 0.3)), Vector3(0, 0.1, 0))
				root.add_child(ring)
		"trade_spindle":
			# A stack of docks with ships coming and going.
			_tube(root, [Vector3(0, -0.36, 0), Vector3(0, -0.28, 0), Vector3(0, 0.3, 0), Vector3(0, 0.44, 0)], [0.02, 0.06, 0.06, 0.012], skin_mat, 10)
			for k in 3:
				var y := -0.2 + k * 0.19
				var r := 0.3 - absf(k - 1) * 0.07
				_tube(root, [Vector3(0, y - 0.03, 0), Vector3(0, y, 0), Vector3(0, y + 0.03, 0)], [r * 0.8, r, r * 0.8], hull, 12)
				for q in 4:
					var a := TAU * q / 4.0 + k * 0.5
					_dot(root, Vector3(cos(a) * r, y, sin(a) * r), 0.018, Color(1.0, 0.85, 0.4), 1.2)
			var lane := Node3D.new()
			root.add_child(lane)
			for q in 5:
				var a := TAU * q / 5.0
				var hold := BoxMesh.new()
				hold.size = Vector3(0.07, 0.035, 0.035)
				var ship := SpaceKit.instance(hold, trim, Vector3(cos(a) * 0.44, 0.06 * sin(a * 2.0), sin(a) * 0.44))
				ship.rotation.y = -a + PI / 2.0
				lane.add_child(ship)
				_dot(lane, ship.position - Vector3(-sin(a), 0, cos(a)) * 0.05, 0.016, Color(0.5, 0.85, 1.0), 1.4)
			_tumble(lane, 0.45)
		"bastion":
			# An armoured star with turrets.
			_tube(root, [Vector3(0, -0.12, 0), Vector3(0, -0.02, 0), Vector3(0, 0.08, 0), Vector3(0, 0.14, 0)], [0.2, 0.32, 0.28, 0.12], ModelFactory.material("dark"), 6)
			_tube(root, [Vector3(0, 0.0, 0), Vector3(0, 0.03, 0)], [0.335, 0.33], ModelFactory.material("stripe", team), 6)
			for k in 3:
				var a := TAU * k / 3.0 + 0.3
				var turret := Node3D.new()
				turret.position = Vector3(cos(a) * 0.2, 0.12, sin(a) * 0.2)
				turret.rotation.y = -a
				root.add_child(turret)
				_tube(turret, [Vector3(0, -0.04, 0), Vector3(0, 0.05, 0)], [0.07, 0.05], hull, 8)
				for side in [-1.0, 1.0]:
					_tube(turret, [Vector3(0.02, 0.03, side * 0.022), Vector3(0.22, 0.06, side * 0.022)], [0.014, 0.011], trim, 6)
			_dot(root, Vector3(0, 0.2, 0), 0.03, Color(1.0, 0.4, 0.3), 1.5)
			var shield := SphereMesh.new()
			shield.radius = 0.46
			shield.height = 0.92
			root.add_child(SpaceKit.instance(shield, _shield()))
		_:
			_tube(root, [Vector3(0, -0.2, 0), Vector3(0, 0.2, 0)], [0.16, 0.16], skin_mat, 8)
	if halo:
		root.add_child(SpaceKit.instance(SpaceKit.quad(1.0), SpaceKit.shader_material(SpaceKit.MOTE,
				{"color": module_color, "accent": module_color, "energy": 0.16, "twinkle": 0.05})))
	return root


## Scaffolding round something being built.
static func scaffold(color: Color) -> Node3D:
	var root := Node3D.new()
	var mat := ModelFactory.material("hazard")
	for k in 4:
		var a := TAU * k / 4.0 + PI / 4.0
		var p := Vector3(cos(a), 0, sin(a)) * 0.34
		_tube(root, [p + Vector3(0, -0.2, 0), p + Vector3(0, 0.28, 0)], [0.012, 0.012], mat, 5)
	for y in [-0.18, 0.05, 0.27]:
		for k in 4:
			var a := TAU * k / 4.0 + PI / 4.0
			_tube(root, [Vector3(cos(a) * 0.34, y, sin(a) * 0.34), Vector3(cos(a + PI / 2.0) * 0.34, y, sin(a + PI / 2.0) * 0.34)], [0.009, 0.009], mat, 4)
	for k in 5:
		_dot(root, Vector3(cos(k * 2.4) * 0.3, -0.1 + k * 0.08, sin(k * 2.4) * 0.3), 0.02, color.lightened(0.3), 1.3)
	return root


# --- Parts -------------------------------------------------------------------------

static func _tube(parent: Node3D, points: Array, radii: Array, mat: Material, sides: int) -> void:
	parent.add_child(SpaceKit.instance(SpaceKit.tube(PackedVector3Array(points), PackedFloat32Array(radii), sides), mat))


static func _dot(parent: Node3D, at: Vector3, radius: float, color: Color, energy: float = 1.2) -> void:
	parent.add_child(SpaceKit.instance(SpaceKit.quad(radius * 5.0), SpaceKit.shader_material(SpaceKit.MOTE,
			{"color": color, "accent": color, "energy": energy, "twinkle": 0.3}), at))


static func _wheel(parent: Node3D, radius: float, thick: float, y: float, mat: Material, spoke: Material, spin: float, spokes: int) -> void:
	var wheel := Node3D.new()
	wheel.position.y = y
	parent.add_child(wheel)
	var pts := PackedVector3Array()
	var radii := PackedFloat32Array()
	for i in 49:
		var a := TAU * i / 48.0
		pts.append(Vector3(cos(a) * radius, 0, sin(a) * radius))
		radii.append(thick)
	wheel.add_child(SpaceKit.instance(SpaceKit.tube(pts, radii, 8), mat))
	for k in spokes:
		var a := TAU * k / spokes
		var d := Vector3(cos(a), 0, sin(a))
		_tube(wheel, [d * 0.05, d * (radius - thick * 0.5)], [0.014, 0.011], spoke, 5)
	_tumble(wheel, spin)


static func _tumble(node: Node3D, speed: float) -> void:
	var t := Tumbler.new()
	t.spin = Vector3(0, speed, 0)
	node.add_child(t)


static func _dish(radius: float, depth: float, mat: Material) -> Node3D:
	var root := Node3D.new()
	var pts := PackedVector3Array()
	var radii := PackedFloat32Array()
	for i in 7:
		var t := i / 6.0
		pts.append(Vector3(0, depth * t * t, 0))
		radii.append(maxf(radius * t, 0.01))
	root.add_child(SpaceKit.instance(SpaceKit.tube(pts, radii, 28), mat))
	return root


static func _garden() -> StandardMaterial3D:
	if not SpaceKit._cache.has("garden"):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.25, 0.75, 0.4, 0.78)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.metallic = 0.3
		m.roughness = 0.08
		m.emission_enabled = true
		m.emission = Color(0.2, 0.75, 0.35)
		m.emission_energy_multiplier = 0.5
		m.rim_enabled = true
		m.rim = 1.0
		SpaceKit._cache["garden"] = m
	return SpaceKit._cache["garden"]


static func _solar() -> StandardMaterial3D:
	if not SpaceKit._cache.has("solar"):
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.10, 0.18, 0.46)
		m.metallic = 0.7
		m.roughness = 0.2
		m.emission_enabled = true
		m.emission = Color(0.25, 0.4, 1.0)
		m.emission_energy_multiplier = 0.25
		m.rim_enabled = true
		m.rim = 0.8
		SpaceKit._cache["solar"] = m
	return SpaceKit._cache["solar"]


static func _shield() -> StandardMaterial3D:
	if not SpaceKit._cache.has("shield"):
		var m := BoardGeometry.additive_material(Color(0.9, 0.4, 0.3) * 0.05)
		m.rim_enabled = true
		m.cull_mode = BaseMaterial3D.CULL_BACK
		SpaceKit._cache["shield"] = m
	return SpaceKit._cache["shield"]
