class_name Fx3D
extends Node3D
## 3D combat effects: glowing bolts, beams, torpedoes, explosions with sparks
## and light flashes, shockwave rings. Additive, unshaded materials so they
## read as light. Each effect owns its material so it can fade independently.
## On the high-quality look, shots also flash light at the muzzle and carry a
## brighter, wider glow, so gunfire lights up dark station decks.

var _hq := false
static var _glow_tex: Texture2D


func _ready() -> void:
	_hq = BoardGeometry.high_quality()


func play(kind: String, from: Vector3, to: Vector3, color: Color, blast_radius: float) -> void:
	if _hq and kind in ["projectile", "beam", "slug", "pulse"]:
		_muzzle(from, color)
	match kind:
		"beam":
			await _beam(from, to, color, 0.035)
			_flash(to, 0.22, color)
		"torpedo":
			# A salvo: three torpedoes on curving, smoking paths, staggered.
			for i in 2:
				_torpedo_arc(from, to, color, i)
				await get_tree().create_timer(0.12).timeout
			await _torpedo_arc(from, to, color, 2)
			explode(to, maxf(blast_radius, 0.8), color)
			await _ring(to, maxf(blast_radius, 0.8), color)
		"slug":
			# Railgun: a hypersonic slug with a lingering ionised streak.
			_beam(from, to, color.lightened(0.3), 0.012)
			await _bolt(from, to, Color(1.0, 0.95, 0.85), 0.05, 40.0)
			_flash(to, 0.3, color)
			_sparks(to, color, 18)
		"pulse":
			await _beam(from, to, color, 0.02)
			await _ring(to, 0.7, color)
		"melee":
			melee_impact(to, color)
		"self":
			_flash(from, 0.4, color)
			await _ring(from - Vector3(0, from.y - 0.05, 0), 0.9, color)
		_:
			await _bolt(from, to, color, 0.045, 16.0)
			_flash(to, 0.2, color)


## High quality: a brief, bright pulse of light where a shot leaves the gun.
func _muzzle(at: Vector3, color: Color) -> void:
	var light := OmniLight3D.new()
	light.light_color = color.lerp(Color(1.0, 0.9, 0.7), 0.4)
	light.light_energy = 5.0
	light.omni_range = 3.2
	light.light_volumetric_fog_energy = 2.0
	light.position = at
	add_child(light)
	var core := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.07
	sphere.height = 0.14
	sphere.radial_segments = 8
	sphere.rings = 4
	core.mesh = sphere
	core.material_override = _additive(color.lightened(0.6) * 2.5)
	core.position = at
	add_child(core)
	var tw := create_tween().set_parallel()
	tw.tween_property(light, "light_energy", 0.0, 0.16).set_ease(Tween.EASE_IN)
	tw.tween_property(core, "scale", Vector3.ONE * 2.0, 0.1)
	tw.tween_property(core.material_override, "albedo_color", Color.BLACK, 0.12)
	tw.chain().tween_callback(func() -> void:
		light.queue_free()
		core.queue_free())


## Muzzle flash: a small, quick flare.
func flash_small(at: Vector3, color: Color) -> void:
	_flash(at, 0.09, color.lightened(0.4))


## Energy gathering at a gun's mouth before a heavy shot.
func charge(at: Vector3, color: Color, duration: float) -> void:
	var ball := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.12
	sphere.height = 0.24
	ball.mesh = sphere
	var mat := _additive(color * 0.2)
	ball.material_override = mat
	ball.position = at
	ball.scale = Vector3.ONE * 0.2
	add_child(ball)
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 0.0
	light.omni_range = 1.5
	ball.add_child(light)
	var tw := create_tween().set_parallel()
	tw.tween_property(ball, "scale", Vector3.ONE, duration).set_ease(Tween.EASE_IN)
	tw.tween_property(mat, "albedo_color", color.lightened(0.5) * 1.5, duration)
	tw.tween_property(light, "light_energy", 2.5, duration)
	await tw.finished
	ball.queue_free()


## One torpedo on a curved path (up and off to one side, then down onto the
## target), trailing glowing exhaust.
func _torpedo_arc(from: Vector3, to: Vector3, color: Color, index: int) -> void:
	var dir := to - from
	var flat := Vector3(dir.x, 0, dir.z)
	var side := flat.cross(Vector3.UP).normalized() if flat.length() > 0.01 else Vector3.RIGHT
	var lateral := (float(index) - 1.0) * 0.45
	var control := (from + to) / 2.0 + Vector3(0, 0.6 + 0.15 * index, 0) + side * lateral
	var torp := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.04
	capsule.height = 0.2
	torp.mesh = capsule
	torp.material_override = _additive(color.lightened(0.4) * 1.5)
	torp.position = from
	add_child(torp)
	halo(torp, color.lightened(0.2) * 1.6, 1.0)
	var trail := CPUParticles3D.new()
	var mote := SphereMesh.new()
	mote.radius = 0.045
	mote.height = 0.09
	mote.radial_segments = 6
	mote.rings = 3
	var mm := _additive(Color.WHITE)
	mm.vertex_color_use_as_albedo = true
	mote.material = mm
	trail.mesh = mote
	trail.local_coords = false
	trail.amount = 45
	trail.lifetime = 0.75
	trail.gravity = Vector3.ZERO
	trail.initial_velocity_min = 0.0
	trail.initial_velocity_max = 0.05
	trail.scale_amount_min = 0.6
	trail.scale_amount_max = 1.4
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	ramp.colors = PackedColorArray([color * 0.7, color * 0.3, Color(0, 0, 0)])
	var shrink := Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(1.0, 0.25))
	trail.scale_amount_curve = shrink
	trail.color_ramp = ramp
	torp.add_child(trail)
	trail.emitting = true
	# A continuous glowing exhaust streak under the smoke puffs.
	var streak := Trail3D.new(torp, color * 0.85, 0.08, 0.14)
	add_child(streak)
	var duration := clampf(from.distance_to(to) / 4.5, 0.35, 0.9)
	var tw := create_tween()
	tw.tween_method(func(t: float) -> void:
		var a := from.lerp(control, t)
		var b := control.lerp(to, t)
		var p := a.lerp(b, t)
		if torp.position.distance_to(p) > 0.0001:
			torp.basis = _basis_along(p - torp.position)
		torp.position = p, 0.0, 1.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	await tw.finished
	trail.emitting = false
	streak.stop()
	torp.visible = false
	_sparks(to, color, 10)
	get_tree().create_timer(0.6).timeout.connect(torp.queue_free)


## A one-shot burst of sparks.
func _sparks(at: Vector3, tint: Color, amount: int) -> void:
	var sparks := CPUParticles3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.025
	mesh.height = 0.05
	mesh.radial_segments = 6
	mesh.rings = 3
	var mat := _additive(Color.WHITE)
	mat.vertex_color_use_as_albedo = true
	mesh.material = mat
	sparks.mesh = mesh
	sparks.one_shot = true
	sparks.explosiveness = 0.95
	sparks.amount = amount
	sparks.lifetime = 0.5
	sparks.spread = 180.0
	sparks.gravity = Vector3.ZERO
	sparks.initial_velocity_min = 0.8
	sparks.initial_velocity_max = 2.2
	sparks.damping_min = 2.0
	sparks.damping_max = 4.0
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 1.0, 0.9))
	ramp.set_color(1, Color(0, 0, 0))
	ramp.add_point(0.3, tint)
	sparks.color_ramp = ramp
	sparks.position = at
	add_child(sparks)
	sparks.emitting = true
	get_tree().create_timer(1.0).timeout.connect(sparks.queue_free)


## Hand-to-hand contact: a white-hot flash, a spray of sparks and two
## crossing slash streaks at `at`. Returns immediately (it is part of the lunge).
func melee_impact(at: Vector3, color: Color) -> void:
	_flash(at, 0.09, Color(1.0, 0.95, 0.8), 1.0)
	_spark_burst(at, 0.6, color)
	for angle in [35.0, -40.0]:
		var streak := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.7, 0.025, 0.025)
		streak.mesh = box
		streak.material_override = _additive(color.lightened(0.5))
		streak.position = at
		streak.rotation_degrees = Vector3(randf_range(-20.0, 20.0), randf_range(0.0, 180.0), angle)
		streak.scale = Vector3(0.2, 1.0, 1.0)
		add_child(streak)
		var tw := create_tween().set_parallel()
		tw.tween_property(streak, "scale", Vector3(1.0, 1.0, 1.0), 0.1).set_ease(Tween.EASE_OUT)
		tw.tween_property(streak.material_override, "albedo_color", Color.BLACK, 0.22)
		tw.chain().tween_callback(streak.queue_free)


func explode(at: Vector3, size: float = 1.0, tint: Color = Color(1.0, 0.6, 0.25)) -> void:
	_flash(at, 0.45 * size, Color(1.0, 0.85, 0.6))
	_fireball(at, size, tint)
	_spark_burst(at, size, tint)
	_ring(at, 1.1 * size, tint)


## The fireball: a white-hot glow that swells and cools to the tint, over a wider,
## slower bloom of coloured light, then a few embers drifting off as it fades.
func _fireball(at: Vector3, size: float, tint: Color) -> void:
	var holder := Node3D.new()
	holder.position = at
	add_child(holder)
	var hot := halo(holder, Color(1.0, 0.95, 0.8) * 1.6, 1.1 * size)
	var bloom := halo(holder, tint * 2.2, 1.6 * size)
	hot.scale = Vector3.ONE * 0.4
	bloom.scale = Vector3.ONE * 0.5
	var tw := create_tween().set_parallel()
	tw.tween_property(hot, "scale", Vector3.ONE * 1.2, 0.18).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(hot.material_override, "albedo_color", tint * 0.8, 0.18)
	tw.chain().tween_property(hot.material_override, "albedo_color", Color.BLACK, 0.25)
	tw.parallel().tween_property(bloom, "scale", Vector3.ONE * 1.8, 0.7).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.parallel().tween_property(bloom.material_override, "albedo_color", Color.BLACK, 0.95).set_ease(Tween.EASE_IN)
	var embers := CPUParticles3D.new()
	var mote := SphereMesh.new()
	mote.radius = 0.025
	mote.height = 0.05
	mote.radial_segments = 4
	mote.rings = 2
	var mat := _additive(Color.WHITE)
	mat.vertex_color_use_as_albedo = true
	mote.material = mat
	embers.mesh = mote
	embers.one_shot = true
	embers.explosiveness = 0.7
	embers.amount = int(14 * clampf(size, 0.6, 2.0))
	embers.lifetime = 1.6
	embers.spread = 180.0
	embers.gravity = Vector3.ZERO
	embers.initial_velocity_min = 0.2 * size
	embers.initial_velocity_max = 0.8 * size
	embers.damping_min = 0.3
	embers.damping_max = 0.8
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.3, 1.0])
	ramp.colors = PackedColorArray([Color(1.0, 0.9, 0.6), tint * 0.8, Color(0, 0, 0)])
	embers.color_ramp = ramp
	holder.add_child(embers)
	embers.emitting = true
	get_tree().create_timer(2.0).timeout.connect(holder.queue_free)


## Explosion-sized spark spray (scaled by size).
func _spark_burst(at: Vector3, size: float, tint: Color) -> void:
	var sparks := CPUParticles3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.035
	mesh.height = 0.07
	mesh.radial_segments = 6
	mesh.rings = 3
	var mat := _additive(Color.WHITE)
	mat.vertex_color_use_as_albedo = true
	mesh.material = mat
	sparks.mesh = mesh
	sparks.one_shot = true
	sparks.explosiveness = 0.95
	sparks.amount = int(36 * clampf(size, 0.6, 2.0))
	sparks.lifetime = 0.9
	sparks.direction = Vector3.UP
	sparks.spread = 180.0
	sparks.gravity = Vector3(0, -1.5, 0)
	sparks.initial_velocity_min = 1.0 * size
	sparks.initial_velocity_max = 3.6 * size
	sparks.damping_min = 1.5
	sparks.damping_max = 3.0
	sparks.scale_amount_min = 0.6
	sparks.scale_amount_max = 1.8
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1.0, 1.0, 0.85))
	ramp.set_color(1, Color(0, 0, 0))
	ramp.add_point(0.35, tint)
	sparks.color_ramp = ramp
	sparks.position = at
	add_child(sparks)
	sparks.emitting = true
	get_tree().create_timer(1.6).timeout.connect(sparks.queue_free)


func _bolt(from: Vector3, to: Vector3, color: Color, radius: float, speed: float) -> void:
	var bolt := MeshInstance3D.new()
	var capsule := CapsuleMesh.new()
	capsule.radius = radius
	capsule.height = radius * 12.0
	bolt.mesh = capsule
	bolt.material_override = _additive(color.lightened(0.35) * 1.4)
	bolt.basis = _basis_along(to - from)
	bolt.position = from
	add_child(bolt)
	halo(bolt, color * 1.4, radius * 18.0)
	add_child(Trail3D.new(bolt, color * 0.8, radius * 2.5, 0.06))
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 1.2 if not _hq else 2.2
	light.omni_range = 1.4 if not _hq else 2.6
	bolt.add_child(light)
	var tw := create_tween()
	tw.tween_property(bolt, "position", to, maxf(0.12, from.distance_to(to) / speed))
	await tw.finished
	bolt.queue_free()


func _beam(from: Vector3, to: Vector3, color: Color, radius: float) -> void:
	var length := from.distance_to(to)
	var pieces: Array[MeshInstance3D] = []
	for layer in [[radius, color.lightened(0.6)], [radius * 3.0, color * 0.5]]:
		var mi := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = layer[0]
		cyl.bottom_radius = layer[0]
		cyl.height = length
		cyl.radial_segments = 8
		mi.mesh = cyl
		mi.material_override = _additive(layer[1])
		mi.basis = _basis_along(to - from)
		mi.position = (from + to) / 2.0
		add_child(mi)
		pieces.append(mi)
	var tw := create_tween().set_parallel()
	for mi in pieces:
		tw.tween_property(mi.material_override, "albedo_color", Color.BLACK, 0.35)
	await tw.finished
	for mi in pieces:
		mi.queue_free()


func _flash(at: Vector3, radius: float, color: Color, energy: float = 3.0) -> void:
	var ball := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	ball.mesh = sphere
	ball.material_override = _additive(color)
	ball.position = at
	add_child(ball)
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = radius * 10.0
	ball.add_child(light)
	var glow := halo(ball, color, radius * 7.0)
	var tw := create_tween().set_parallel()
	tw.tween_property(ball, "scale", Vector3.ONE * 2.2, 0.3).set_ease(Tween.EASE_OUT)
	tw.tween_property(ball.material_override, "albedo_color", Color.BLACK, 0.35)
	tw.tween_property(glow.material_override, "albedo_color", Color.BLACK, 0.45)
	tw.tween_property(light, "light_energy", 0.0, 0.35)
	tw.chain().tween_callback(ball.queue_free)


func _ring(at: Vector3, radius: float, color: Color) -> void:
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = radius * 0.9
	torus.outer_radius = radius
	torus.rings = 32
	ring.mesh = torus
	ring.material_override = _additive(color)
	ring.position = at
	ring.scale = Vector3(0.2, 0.05, 0.2)
	add_child(ring)
	var tw := create_tween().set_parallel()
	tw.tween_property(ring, "scale", Vector3(1, 0.05, 1), 0.32).set_ease(Tween.EASE_OUT)
	tw.tween_property(ring.material_override, "albedo_color", Color.BLACK, 0.38)
	await tw.finished
	ring.queue_free()


## Basis whose Y axis points along `dir` (meshes like cylinders run along Y).
static func _basis_along(dir: Vector3) -> Basis:
	var y := dir.normalized()
	var helper := Vector3.UP if absf(y.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x := helper.cross(y).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


## A soft round glow that always faces the camera, so a shot reads as light at any zoom.
## A soft additive glow, always facing the camera (also used by waking jump gates).
static func halo(parent: Node3D, color: Color, size: float) -> MeshInstance3D:
	if _glow_tex == null:
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.22, 0.55, 1.0])
		# Additive blending: the falloff lives in the brightness (black adds nothing).
		g.colors = PackedColorArray([Color(1, 1, 1), Color(0.6, 0.6, 0.6), Color(0.16, 0.16, 0.16), Color(0, 0, 0)])
		var tex := GradientTexture2D.new()
		tex.gradient = g
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		tex.width = 64
		tex.height = 64
		_glow_tex = tex
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var m := _additive(color)
	m.albedo_texture = _glow_tex
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.no_depth_test = false
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _additive(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = color
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m
