class_name AlarmBanner
extends Control
## The strip that sweeps across the map when something big happens: raiders sighted, a warband broken, a
## world sacked. Plays once and frees itself; a click hurries it along.

signal finished

const HEIGHT := 168.0

var _age := 0.0
var _stay := 1.9
var _mat: ShaderMaterial
var _title: Label
var _done := false


func _init(title: String = "", text: String = "", color: Color = Palette.BAD, stay: float = 1.9) -> void:
	_stay = stay
	mouse_filter = MOUSE_FILTER_STOP
	UiKit.anchor(self, 0, 0.5, 1, 0.5, 0, -HEIGHT / 2.0 - 60, 0, HEIGHT / 2.0 - 60)
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://src/presentation/shaders/hazard.gdshader")
	_mat.set_shader_parameter("tint", color)
	var band := ColorRect.new()
	band.material = _mat
	band.set_anchors_preset(PRESET_FULL_RECT)
	band.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(band)
	_title = UiKit.header(title, 46, color.lightened(0.55))
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiKit.anchor(_title, 0, 0, 1, 0, 0, 30, 0, 90)
	add_child(_title)
	var sub := UiKit.label(text, 19, Color.WHITE)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiKit.anchor(sub, 0, 0, 1, 0, 0, 98, 0, 130)
	add_child(sub)


func _ready() -> void:
	pivot_offset = Vector2(size.x / 2.0, HEIGHT / 2.0)
	scale.y = 0.02
	create_tween().tween_property(self, "scale:y", 1.0, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	_age += delta
	_mat.set_shader_parameter("age", _age)
	_mat.set_shader_parameter("size", Vector2(maxf(size.x, 1.0), HEIGHT))
	_title.modulate = Color.WHITE * (1.0 + 0.35 * maxf(sin(_age * 9.0), 0.0))
	if _age > _stay:
		close()


func close() -> void:
	if _done:
		return
	_done = true
	var tw := create_tween()
	tw.tween_property(self, "scale:y", 0.0, 0.16)
	tw.tween_callback(func() -> void:
		finished.emit()
		queue_free())


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		accept_event()
		close()
