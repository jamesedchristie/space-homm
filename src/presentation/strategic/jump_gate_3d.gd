class_name JumpGate3D
extends RefCounted
## A jump gate: a ring on four field emitters, standing up and facing -Z (turn it with
## look_at). Active, its field shimmers blue and it lights its surroundings (the system view's
## gate, which ships fly through); dormant (the jump points of a system-scale map, before
## Hyperdrive), the field is dark, the emitters cold and the ring still. The field mesh is named
## "Field" so a caller can flash it.

const ACTIVE_FIELD := Color(0.06, 0.2, 0.32)
const DORMANT_FIELD := Color(0.012, 0.02, 0.03)


static func build(dormant: bool = false, size: float = 1.0) -> Node3D:
	var gate := Node3D.new()
	var hull := ModelFactory.material("hull")
	var dark := ModelFactory.material("dark")
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.2 * size
	torus.outer_radius = 0.255 * size
	torus.rings = 40
	torus.ring_segments = 10
	ring.mesh = torus
	ring.material_override = hull
	ring.rotation.x = PI / 2.0  # stand the ring up, facing the system
	gate.add_child(ring)
	# Four field emitters around the ring.
	for k in 4:
		var a := k * TAU / 4.0 + PI / 4.0
		var lamp := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.022 * size
		sm.height = 0.044 * size
		lamp.mesh = sm
		lamp.material_override = BoardGeometry.additive_material(Color(0.1, 0.16, 0.22) if dormant else Color(0.35, 0.85, 1.0))
		lamp.position = Vector3(cos(a), sin(a), 0.0) * 0.255 * size
		gate.add_child(lamp)
		var pod := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.03 * size
		cyl.bottom_radius = 0.04 * size
		cyl.height = 0.06 * size
		pod.mesh = cyl
		pod.material_override = dark
		pod.position = Vector3(cos(a), sin(a), 0.0) * 0.235 * size
		pod.rotation.z = a - PI / 2.0
		gate.add_child(pod)
	var field := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = 0.2 * size
	disc.bottom_radius = 0.2 * size
	disc.height = 0.004 * size
	disc.radial_segments = 32
	field.mesh = disc
	field.material_override = BoardGeometry.additive_material(DORMANT_FIELD if dormant else ACTIVE_FIELD)
	field.rotation.x = PI / 2.0
	field.name = "Field"
	gate.add_child(field)
	if dormant:
		return gate
	var spin := Tumbler.new()
	spin.spin = Vector3(0, 0, 0.25)
	ring.add_child(spin)
	var light := OmniLight3D.new()
	light.light_color = Color(0.4, 0.8, 1.0)
	light.light_energy = 0.8
	light.omni_range = 0.8 * size
	gate.add_child(light)
	return gate


## Wakes (or calms) a gate: something is coming through. The field pulses bright and the gate
## throws a flickering blue light round it, a few turns before the arrival.
static func set_waking(gate: Node3D, on: bool) -> void:
	var wake: Node = gate.get_node_or_null("Wake")
	if on and wake == null:
		var w := Wake.new()
		w.name = "Wake"
		gate.add_child(w)
		w.field = gate.get_node_or_null("Field") as MeshInstance3D
	elif not on and wake != null:
		(wake as Wake).calm()
		wake.queue_free()


## The pulse of a waking gate.
class Wake extends Node3D:
	const PULSE := Color(0.35, 0.8, 1.0)
	var field: MeshInstance3D
	var _base := Color.BLACK
	var _light: OmniLight3D
	var _glow: MeshInstance3D
	var _t := 0.0

	func _ready() -> void:
		if field != null and field.material_override is StandardMaterial3D:
			_base = (field.material_override as StandardMaterial3D).albedo_color
		_light = OmniLight3D.new()
		_light.light_color = PULSE
		_light.omni_range = 2.4
		add_child(_light)
		_glow = Fx3D.halo(self, PULSE, 2.0)
		# Over the board's fog and overlays, like a beacon; it swells and shrinks with the pulse.
		var gm := _glow.material_override as StandardMaterial3D
		gm.billboard_keep_scale = true
		gm.no_depth_test = true
		gm.render_priority = 10

	func _process(delta: float) -> void:
		_t += delta
		# A slow throb with a faster flicker on top.
		var k := 0.5 + 0.5 * sin(_t * 3.2)
		k = clampf(k * 0.85 + 0.15 * (0.5 + 0.5 * sin(_t * 17.0)), 0.0, 1.0)
		_light.light_energy = 0.6 + 2.2 * k
		_glow.scale = Vector3.ONE * (1.0 + 0.9 * k)
		(_glow.material_override as StandardMaterial3D).albedo_color = PULSE * (0.5 + 0.9 * k)
		if field != null and field.material_override is StandardMaterial3D:
			(field.material_override as StandardMaterial3D).albedo_color = _base.lerp(PULSE, 0.25 + 0.6 * k)

	func calm() -> void:
		if field != null and field.material_override is StandardMaterial3D:
			(field.material_override as StandardMaterial3D).albedo_color = _base
