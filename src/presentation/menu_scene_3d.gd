class_name MenuScene3D
extends Node3D
## The title screen's live backdrop, drawn over the 2D starfield (the
## environment shows the canvas behind it): a slowly turning, sunlit world
## low on the right with a small moon, and a few warships cruising across in
## loose formation, engines glowing, looping round once they leave the frame.

const PLANET_SHADER := preload("res://src/presentation/shaders/planet_3d.gdshader")
const ATMOSPHERE_SHADER := preload("res://src/presentation/shaders/atmosphere.gdshader")
## Direction towards the sun: high and behind, so the world shows a lit limb over a dark,
## city-lit night side.
const TO_SUN := Vector3(0.1, 0.75, -0.65)
const SHIP_COLOR := Color(0.35, 0.7, 1.0)
## Flights: model, scale, start, speed (units/s), heading yaw; looping between LEFT and RIGHT.
const FLIGHTS := [
	["cruiser", 0.5, Vector3(-6.0, 5.9, -17.0), 0.5, -0.12],
	["frigate", 0.32, Vector3(-7.6, 6.6, -18.0), 0.5, -0.12],
	["frigate", 0.32, Vector3(-8.0, 5.2, -17.6), 0.5, -0.12],
	["interceptor", 0.26, Vector3(-8.0, -3.1, -9.0), 0.9, -0.25],
	["interceptor", 0.26, Vector3(-8.6, -2.75, -9.5), 0.9, -0.25],
	["interceptor", 0.26, Vector3(-8.7, -3.4, -9.3), 0.9, -0.25],
]
const LEFT := -16.0
const RIGHT := 16.0

var _ships: Array[Node3D] = []
var _speeds: Array[float] = []


func _ready() -> void:
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CANVAS
	env.background_canvas_max_layer = -1
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.3, 0.36, 0.55)
	env.ambient_light_energy = 0.2
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	env.glow_intensity = 0.9
	env.glow_bloom = 0.12
	env_node.environment = env
	add_child(env_node)

	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.5
	sun.light_color = Color(1.0, 0.95, 0.88)
	add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, -TO_SUN.normalized(), Vector3.UP)

	var camera := Camera3D.new()
	camera.fov = 50.0
	camera.current = true
	add_child(camera)

	_world(Vector3(11.0, -6.8, -19.0), 5.6, "terran", 0.7, 3.0)
	_world(Vector3(-12.5, 1.0, -26.0), 1.0, "barren", 0.0, 11.0)
	var data := DataRegistry.get_default()
	for f: Array in FLIGHTS:
		_ship(data, f[0], f[1], f[2], f[3], f[4])


func _process(delta: float) -> void:
	for i in _ships.size():
		var ship := _ships[i]
		ship.position += ship.basis.x.normalized() * _speeds[i] * delta  # models face +x
		if ship.position.x > RIGHT:
			ship.position.x = LEFT


func _world(center: Vector3, radius: float, kind: String, lights: float, seed_value: float) -> void:
	var data := DataRegistry.get_default()
	var surface: Dictionary = data.body_types.get(kind, {}).get("surface", {})
	var root := Node3D.new()
	root.position = center
	root.rotation.z = 0.3
	add_child(root)
	var ball := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 96
	sphere.rings = 48
	ball.mesh = sphere
	var mat := ShaderMaterial.new()
	mat.shader = PLANET_SHADER
	mat.set_shader_parameter("base_color", Color(surface.get("base", "#2c66a0")))
	mat.set_shader_parameter("accent_color", Color(surface.get("accent", "#4f9a5a")))
	mat.set_shader_parameter("atmosphere_color", Color(surface.get("atmosphere", "#7fc4ff")))
	mat.set_shader_parameter("ice_caps", float(surface.get("ice_caps", 0.0)))
	mat.set_shader_parameter("clouds", float(surface.get("clouds", 0.0)))
	mat.set_shader_parameter("seed", seed_value)
	mat.set_shader_parameter("city_lights", lights)
	mat.set_shader_parameter("light_dir", TO_SUN.normalized())
	ball.material_override = mat
	root.add_child(ball)
	var spin := Tumbler.new()
	spin.spin = Vector3(0, 0.025, 0)
	ball.add_child(spin)
	var atmosphere := Color(surface.get("atmosphere", "#00000000"))
	if atmosphere.a > 0.3:
		var shell := MeshInstance3D.new()
		var shell_mesh := SphereMesh.new()
		shell_mesh.radius = radius * 1.08
		shell_mesh.height = radius * 2.16
		shell_mesh.radial_segments = 64
		shell_mesh.rings = 32
		shell.mesh = shell_mesh
		var shell_mat := ShaderMaterial.new()
		shell_mat.shader = ATMOSPHERE_SHADER
		shell_mat.set_shader_parameter("atmosphere_color", atmosphere)
		shell_mat.set_shader_parameter("strength", 1.5)
		shell.material_override = shell_mat
		root.add_child(shell)


func _ship(data: DataRegistry, model_id: String, size: float, at: Vector3, speed: float, yaw: float) -> void:
	var holder := Node3D.new()
	holder.position = at
	holder.rotation.y = yaw
	add_child(holder)
	var body := ModelFactory.build(data, model_id, SHIP_COLOR)
	body.scale = Vector3.ONE * size
	holder.add_child(body)
	var trail := BoardGeometry.engine_trail(SHIP_COLOR, 2.0 * size)
	var box := ModelFactory.bounds(body)
	trail.position = Vector3(box.position.x * size, 0, 0)
	holder.add_child(trail)
	_ships.append(holder)
	_speeds.append(speed)
