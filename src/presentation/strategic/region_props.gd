class_name RegionProps
extends RefCounted
## The few small things floating in a coloured region of the map (terrain "style" in
## data/strategic/terrain.json): crystal shards, comet ice, living bells, cinders, belt rocks. They hint
## at what the region is and no more: small, low, and round the rim of the hex, so the middle is clear
## for the ship or world that matters. (Nebulae, storms and sunlight are colour alone.)


static func fill(field: DecorField, terrain: Dictionary, cell: Vector2i, center: Vector3, seed_value: int, hq: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var color := Color(str(terrain.get("color", "#ffffff")))
	var accent := Color(str(terrain.get("accent", terrain.get("color", "#ffffff"))))
	if terrain.get("decoration", "") == "rocks":
		for i in (5 if hq else 3):
			var r := rng.randf_range(0.09, 0.17) if i == 0 else rng.randf_range(0.03, 0.09)
			field.add(SpaceKit.rock_meshes()[rng.randi() % 4], ModelFactory.material("rock"), cell,
					Transform3D(_any_turn(rng).scaled(Vector3.ONE * r), center + _rim(rng, 0.3, 0.8)))
		return
	match str(terrain.get("style", "")):
		"crystal":
			var glass := SpaceKit.shader_material(SpaceKit.CRYSTAL, {"color": color, "accent": accent, "energy": 0.4})
			for i in 3:
				var tall := rng.randf_range(0.34, 0.46) if i == 0 else rng.randf_range(0.14, 0.26)
				var lean := Basis.from_euler(Vector3(rng.randf_range(-0.5, 0.5), rng.randf() * TAU, rng.randf_range(-0.5, 0.5)))
				field.add(SpaceKit.shard_mesh(), glass, cell, Transform3D(lean.scaled(Vector3.ONE * tall), center + _rim(rng, 0.5, 0.8)),
						Color(rng.randf(), 0, 0, 0))
		"ice":
			for i in 4:
				var s := rng.randf_range(0.07, 0.11) if i == 0 else rng.randf_range(0.025, 0.06)
				field.add(SpaceKit.rock_meshes()[rng.randi() % 4], SpaceKit.ice_material(), cell,
						Transform3D(_any_turn(rng).scaled(Vector3(s, s * 0.8, s)), center + _rim(rng, 0.45, 0.8)))
		"bloom":
			var jelly := SpaceKit.shader_material(SpaceKit.JELLY, {"color": color, "accent": accent, "energy": 0.5})
			for i in 2:
				field.add(SpaceKit.bell_mesh(), jelly, cell, Transform3D(Basis().scaled(Vector3.ONE * rng.randf_range(0.12, 0.22)),
						center + _rim(rng, 0.45, 0.75) + Vector3(0, 0.15, 0)), Color(rng.randf(), rng.randf(), rng.randf(), 0))
		"ember":
			var coal := SpaceKit.shader_material(Wonder3D.SURFACE, {"style": 3, "color": Color(1.0, 0.42, 0.1), "energy": 0.55})
			for i in 2:
				field.add(SpaceKit.rock_meshes()[rng.randi() % 4], coal, cell,
						Transform3D(_any_turn(rng).scaled(Vector3.ONE * rng.randf_range(0.045, 0.1)), center + _rim(rng, 0.45, 0.8)),
						Color(rng.randf(), 0, 0, 0))


## A spot round the hex, between `near` and `far` from its middle, just above the board.
static func _rim(rng: RandomNumberGenerator, near: float, far: float) -> Vector3:
	var a := rng.randf() * TAU
	var r := rng.randf_range(near, far)
	return Vector3(cos(a) * r, rng.randf_range(0.0, 0.14), sin(a) * r * 0.9)


static func _any_turn(rng: RandomNumberGenerator) -> Basis:
	return Basis.from_euler(Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU))
