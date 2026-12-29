class_name WonderShowcase
extends Control
## A wonder of space turning slowly in its own little sky: the picture in the discovery card.

var _viewport: SubViewport
var _pivot: Node3D


func _init() -> void:
	custom_minimum_size = Vector2(560, 300)
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var container := SubViewportContainer.new()
	container.stretch = true
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(container)
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	container.add_child(_viewport)


func setup(kind: String, data: DataRegistry) -> void:
	var world := Node3D.new()
	_viewport.add_child(world)
	var env := BoardGeometry.build_environment(world, true, "solar")
	var def: Dictionary = data.wonders[kind]
	if env.sky != null and env.sky.sky_material is ShaderMaterial:
		var mat := env.sky.sky_material as ShaderMaterial
		mat.set_shader_parameter("nebula_b", Color(str(def["color"])) * 0.5)
		mat.set_shader_parameter("nebula_strength", 1.3)
		mat.set_shader_parameter("seed", float(absi(hash(kind)) % 700) * 0.01)
	_pivot = Node3D.new()
	world.add_child(_pivot)
	var wonder := Wonder3D.new()
	_pivot.add_child(wonder)
	wonder.setup(kind, data)
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.fov = 34.0
	var middle := Vector3(0, wonder.label_height * 0.42, 0)
	camera.look_at_from_position(middle + Vector3(0, 1.9, 5.4 + wonder.label_height * 0.35), middle, Vector3.UP)
	camera.current = true


func _process(delta: float) -> void:
	if _pivot != null:
		_pivot.rotate_y(delta * 0.16)
