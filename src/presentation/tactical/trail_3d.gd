class_name Trail3D
extends MeshInstance3D
## A glowing ribbon behind a moving object: follows its `target`, keeps the last
## `length` seconds of positions and draws them as a camera-facing strip that
## tapers and fades towards the tail. Lives in world space (add it beside the
## target, not under it); when the target is gone or `stop()` is called the
## tail drains away and the trail frees itself.

var target: Node3D
var color := Color.WHITE
var width := 0.08
var length := 0.35
var _points: Array[Vector3] = []
var _times: Array[float] = []
var _clock := 0.0
var _stopped := false
var _mesh := ImmediateMesh.new()


func _init(p_target: Node3D, p_color: Color, p_width: float = 0.08, p_length: float = 0.35) -> void:
	target = p_target
	color = p_color
	width = p_width
	length = p_length
	mesh = _mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.vertex_color_use_as_albedo = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = m


func stop() -> void:
	_stopped = true


func _process(delta: float) -> void:
	_clock += delta
	if not _stopped and is_instance_valid(target) and target.is_inside_tree() and target.visible:
		var p := target.global_position
		if _points.is_empty() or _points[-1].distance_to(p) > 0.01:
			_points.append(p)
			_times.append(_clock)
	elif _points.is_empty():
		queue_free()
		return
	while not _times.is_empty() and _clock - _times[0] > length:
		_points.pop_front()
		_times.pop_front()
	_rebuild()


func _rebuild() -> void:
	_mesh.clear_surfaces()
	if _points.size() < 2:
		return
	var cam := get_viewport().get_camera_3d()
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var n := _points.size()
	for i in n:
		var p := _points[i]
		var dir := (_points[mini(i + 1, n - 1)] - _points[maxi(i - 1, 0)])
		var view := (cam.global_position - p) if cam != null else Vector3.UP
		var side := dir.cross(view).normalized()
		if side == Vector3.ZERO:
			side = Vector3.RIGHT
		# 0 at the tail, 1 at the head: older points are thinner and dimmer.
		var age := clampf(1.0 - (_clock - _times[i]) / length, 0.0, 1.0)
		var c := color * (age * age)
		c.a = 1.0
		var w := width * (0.25 + 0.75 * age) / 2.0
		_mesh.surface_set_color(c)
		_mesh.surface_add_vertex(to_local(p - side * w))
		_mesh.surface_set_color(c)
		_mesh.surface_add_vertex(to_local(p + side * w))
	_mesh.surface_end()
