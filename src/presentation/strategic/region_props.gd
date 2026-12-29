class_name RegionProps
extends RefCounted
## The things floating in a coloured region of the map (terrain "style" in data/strategic/terrain.json):
## crystal shards, comet ice, living bells, smouldering cinders, young stars, lightning. One Node3D per
## hex, hidden by GalaxyBoard3D until the hex is explored.

const BOLT := preload("res://src/presentation/shaders/bolt.gdshader")


## null when a style has nothing standing in it.
static func build(terrain: Dictionary, seed_value: int, hq: bool) -> Node3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var color := Color(str(terrain.get("color", "#ffffff")))
	var accent := Color(str(terrain.get("accent", terrain.get("color", "#ffffff"))))
	var root := Node3D.new()
	match str(terrain.get("style", "")):
		"crystal":
			var items: Array = []
			var big := Vector3(rng.randf_range(-0.3, 0.3), 0.05, rng.randf_range(-0.3, 0.3))
			for i in (7 if hq else 4):
				var at := big if i == 0 else Vector3(rng.randf_range(-0.72, 0.72), rng.randf_range(-0.12, 0.2), rng.randf_range(-0.7, 0.7))
				var tall := rng.randf_range(0.75, 1.05) if i == 0 else rng.randf_range(0.16, 0.5)
				var basis := Basis.from_euler(Vector3(rng.randf_range(-0.55, 0.55), rng.randf() * TAU, rng.randf_range(-0.55, 0.55)))
				items.append([Transform3D(basis.scaled(Vector3(tall * 0.8, tall, tall * 0.8)), at), Color(rng.randf(), 0, 0, 0)])
			root.add_child(SpaceKit.swarm(SpaceKit.shard_mesh(),
					SpaceKit.shader_material(SpaceKit.CRYSTAL, {"color": color, "accent": accent, "energy": 0.8}), items))
		"ice":
			var by_mesh := {}
			for i in (11 if hq else 5):
				var at := Vector3(rng.randf_range(-0.8, 0.8), rng.randf_range(-0.12, 0.3), rng.randf_range(-0.75, 0.75))
				var s := rng.randf_range(0.03, 0.09) if i > 1 else rng.randf_range(0.12, 0.2)
				var basis := Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU))
				(by_mesh.get_or_add(rng.randi() % 4, []) as Array).append(
						[Transform3D(basis.scaled(Vector3(s, s * rng.randf_range(0.6, 1.0), s)), at), Color(rng.randf(), 0, 0, 0)])
			for k: int in by_mesh:
				root.add_child(SpaceKit.swarm(SpaceKit.rock_meshes()[k], SpaceKit.ice_material(), by_mesh[k]))
		"bloom":
			var bells := SpaceKit.bells(rng, 6 if hq else 3, Vector3(0.7, 0.18, 0.65), Vector2(0.1, 0.34), color, accent, 1.0)
			bells.position.y = 0.35
			root.add_child(bells)
			var spores := SpaceKit.motes(rng, 9 if hq else 4, Vector3(0.85, 0.35, 0.8), Vector2(0.05, 0.14), accent, color, 0.8)
			spores.position.y = 0.35
			root.add_child(spores)
		"ember":
			var cinders: Array = []
			for i in 3:
				var s := rng.randf_range(0.06, 0.17)
				cinders.append([Transform3D(Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, 0)).scaled(Vector3.ONE * s),
						Vector3(rng.randf_range(-0.7, 0.7), rng.randf_range(0.0, 0.3), rng.randf_range(-0.65, 0.65))), Color(rng.randf(), 0, 0, 0)])
			root.add_child(SpaceKit.swarm(SpaceKit.rock_meshes()[seed_value % 4],
					SpaceKit.shader_material(Wonder3D.SURFACE, {"style": 3, "color": Color(1.0, 0.42, 0.1), "energy": 1.0}), cinders))
			var embers := SpaceKit.motes(rng, 12 if hq else 5, Vector3(0.85, 0.35, 0.8), Vector2(0.04, 0.11), Color(1.0, 0.45, 0.12), accent, 1.3, 1.6)
			embers.position.y = 0.35
			root.add_child(embers)
		"cloud":
			if rng.randf() < 0.55:
				var stars := SpaceKit.motes(rng, rng.randi_range(1, 3), Vector3(0.7, 0.25, 0.7), Vector2(0.25, 0.6), Color(0.85, 0.8, 1.0),
						accent.lightened(0.4), 0.8, 0.15, 0.6)
				stars.position.y = 0.35
				root.add_child(stars)
		"storm":
			if rng.randf() < 0.6:
				var quad := QuadMesh.new()
				quad.size = Vector2(1.5, 1.1)
				var bolt := SpaceKit.instance(quad, SpaceKit.shader_material(BOLT, {"color": accent.lightened(0.5), "seed": float(rng.randi() % 40)}),
						Vector3(rng.randf_range(-0.3, 0.3), 0.4, rng.randf_range(-0.3, 0.3)))
				root.add_child(bolt)
		"light":
			if rng.randf() < 0.7:
				var dust := SpaceKit.motes(rng, 5, Vector3(0.8, 0.3, 0.8), Vector2(0.03, 0.08), color.lightened(0.3), accent, 0.9, 1.0)
				dust.position.y = 0.3
				root.add_child(dust)
	if root.get_child_count() == 0:
		root.free()
		return null
	return root
