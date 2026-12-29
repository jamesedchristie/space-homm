class_name Discovery3D
extends Node3D
## A one-time find on the 3D galaxy map (salvage, signals, caches, pods): a
## small tumbling object in the find's color over a faint ring. The name is
## drawn by GalaxyOverlay3D.

var discovery_id := ""
var display_name := ""
var color := Color.WHITE
var label_height := 0.8

var _object: Node3D
var _ring: MeshInstance3D
var _t := 0.0


func setup(find: Dictionary, data: DataRegistry) -> void:
	discovery_id = find["id"]
	var def: Dictionary = data.discoveries.get(find["kind"], {})
	display_name = def.get("name", find["kind"])
	color = Color(def.get("color", "#ffffff"))
	_t = randf() * TAU
	if def.has("delve"):
		_build_delve(def["delve"])
		return
	match find["kind"]:
		"derelict_hulk":
			_object = ModelFactory.build(data, "frigate", Color(0.35, 0.33, 0.3))
			_object.scale = Vector3.ONE * 0.45
			_object.rotation = Vector3(0.5, 0.3, 0.6)
		"supply_cache":
			_object = Node3D.new()
			for i in 3:
				var crate := MeshInstance3D.new()
				var box := BoxMesh.new()
				box.size = Vector3(0.14, 0.12, 0.14)
				crate.mesh = box
				var m := StandardMaterial3D.new()
				m.albedo_color = color.darkened(0.3)
				m.emission_enabled = true
				m.emission = color
				m.emission_energy_multiplier = 0.3
				crate.material_override = m
				crate.position = Vector3(cos(i * 2.1) * 0.12, i * 0.05, sin(i * 2.1) * 0.12)
				crate.rotation.y = i * 0.7
				_object.add_child(crate)
		"survivor_pods":
			_object = Node3D.new()
			for i in 3:
				var pod := MeshInstance3D.new()
				var capsule := CapsuleMesh.new()
				capsule.radius = 0.045
				capsule.height = 0.18
				pod.mesh = capsule
				var m := StandardMaterial3D.new()
				m.albedo_color = Color(0.85, 0.88, 0.92)
				m.emission_enabled = true
				m.emission = Color(1.0, 0.4, 0.3)
				m.emission_energy_multiplier = 0.4 if i == 1 else 0.0
				pod.material_override = m
				pod.position = Vector3(cos(i * 2.1) * 0.13, 0, sin(i * 2.1) * 0.13)
				pod.rotation = Vector3(1.2, i, 0.4)
				_object.add_child(pod)
		_:
			_object = MeshInstance3D.new()
			var orb := SphereMesh.new()
			orb.radius = 0.1
			orb.height = 0.2
			(_object as MeshInstance3D).mesh = orb
			(_object as MeshInstance3D).material_override = BoardGeometry.additive_material(color * 0.9)
	_object.position.y = 0.45
	add_child(_object)
	var halo := MeshInstance3D.new()
	var glow := SphereMesh.new()
	glow.radius = 0.28
	glow.height = 0.56
	halo.mesh = glow
	halo.material_override = BoardGeometry.additive_material(color * 0.12)
	halo.position.y = 0.45
	add_child(halo)
	_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.24
	torus.outer_radius = 0.27
	torus.rings = 24
	_ring.mesh = torus
	_ring.material_override = BoardGeometry.flat_material(Color(color, 0.55))
	_ring.position.y = 0.03
	_ring.scale = Vector3(1, 0.1, 1)
	add_child(_ring)


## An old place to go into (DelveRules): a small landmark with a shaft of light over it.
func _build_delve(site: String) -> void:
	label_height = 1.5
	_object = Node3D.new()
	var dark := StandardMaterial3D.new()
	dark.albedo_color = color.darkened(0.72)
	dark.metallic = 0.6
	dark.roughness = 0.45
	var lit := StandardMaterial3D.new()
	lit.albedo_color = color
	lit.emission_enabled = true
	lit.emission = color
	lit.emission_energy_multiplier = 1.6
	match site:
		"drowned_ark":
			var ice := StandardMaterial3D.new()
			ice.albedo_color = Color(0.75, 0.9, 1.0, 0.55)
			ice.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			ice.roughness = 0.1
			_part(_box(Vector3(0.86, 0.13, 0.2)), dark, Vector3.ZERO)
			_part(_box(Vector3(0.3, 0.12, 0.12)), dark, Vector3(-0.2, 0.12, 0))
			_part(_box(Vector3(0.8, 0.02, 0.21)), lit, Vector3(0, 0.02, 0))
			for i in 5:
				_part(_ball(0.13 + 0.03 * (i % 3)), ice, Vector3(-0.34 + i * 0.17, -0.05 + 0.05 * (i % 2), 0.05 * (i % 3 - 1)))
		"hollow_moon":
			_part(_ball(0.3), dark, Vector3.ZERO)
			for i in 3:
				var hoop := TorusMesh.new()
				hoop.inner_radius = 0.36 + i * 0.07
				hoop.outer_radius = 0.38 + i * 0.07
				_part(hoop, lit if i == 1 else dark, Vector3.ZERO, Vector3(0.3 + i * 0.5, 0, 0.2 * i))
			_part(_ball(0.1), lit, Vector3(0, 0.24, 0.08))
		"singing_vault":
			for i in 7:
				var shard := PrismMesh.new()
				var tall := 0.75 if i == 0 else 0.28 + 0.07 * (i % 4)
				shard.size = Vector3(0.15, tall, 0.13)
				var a := i * 0.9
				var out := 0.0 if i == 0 else 0.2
				_part(shard, lit if i % 2 == 0 else dark, Vector3(cos(a) * out, tall * 0.5 - 0.25, sin(a) * out), Vector3(sin(a) * 0.35 * minf(i, 1), a, -cos(a) * 0.35 * minf(i, 1)))
		"quiet_hive":
			for i in 9:
				var a := i * 2.4
				_part(_ball(0.17 - 0.008 * i), lit if i % 4 == 2 else dark, Vector3(cos(a) * 0.035 * i, 0.17 * sin(i * 1.3), sin(a) * 0.035 * i))
		_:
			_part(_box(Vector3(0.62, 0.1, 0.5)), dark, Vector3(0, -0.2, 0))
			for x: float in [-0.23, 0.23]:
				_part(_box(Vector3(0.13, 0.62, 0.32)), dark, Vector3(x, 0.1, 0))
			_part(_box(Vector3(0.62, 0.12, 0.36)), dark, Vector3(0, 0.45, 0))
			_part(_box(Vector3(0.3, 0.5, 0.04)), lit, Vector3(0, 0.08, 0))
	_object.position.y = 0.45
	add_child(_object)
	var beam := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.02
	cone.bottom_radius = 0.34
	cone.height = 2.6
	cone.cap_top = false
	cone.cap_bottom = false
	beam.mesh = cone
	beam.position.y = 1.3
	beam.material_override = BoardGeometry.additive_material(color * 0.16)
	add_child(beam)
	_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.5
	torus.outer_radius = 0.54
	_ring.mesh = torus
	_ring.material_override = BoardGeometry.flat_material(Color(color, 0.8))
	_ring.position.y = 0.03
	_ring.scale = Vector3(1, 0.1, 1)
	add_child(_ring)


func _part(mesh: Mesh, material: Material, at: Vector3, turn := Vector3.ZERO) -> void:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = material
	m.position = at
	m.rotation = turn
	_object.add_child(m)


static func _box(extent: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = extent
	return b


static func _ball(radius: float) -> SphereMesh:
	var b := SphereMesh.new()
	b.radius = radius
	b.height = radius * 2.0
	b.radial_segments = 24
	b.rings = 12
	return b


func _process(delta: float) -> void:
	if _object == null:
		return
	_t += delta
	_object.rotation.y += delta * 0.5
	_object.position.y = 0.45 + sin(_t * 1.4) * 0.04
	var pulse := 1.0 + 0.12 * sin(_t * 2.5)
	_ring.scale = Vector3(pulse, 0.1, pulse)
