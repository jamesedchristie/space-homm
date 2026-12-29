class_name Module3D
extends Node3D
## A module on its hex (StationKit), in scaffolding while it is being built. Modules belong to a
## colony or station nearby: GalaxyBoard3D draws the lanes between them.

const SIZE := 0.62
const HEIGHT := 0.34

## "id|owner|built": what this view shows (GalaxyBoard3D rebuilds it when that changes).
var key := ""
var display_name := ""
var color := Color.WHITE
var _model: Node3D


func setup(id: String, owner_id: String, built: bool, data: DataRegistry, team: Color) -> void:
	key = "%s|%s|%s" % [id, owner_id, built]
	var def: Dictionary = data.modules.get(id, {})
	display_name = def.get("name", id)
	color = Color(def.get("color", "#ffffff"))
	_model = Node3D.new()
	_model.position.y = HEIGHT
	_model.scale = Vector3.ONE * SIZE
	add_child(_model)
	var body := StationKit.module(id, color, team)
	_model.add_child(body)
	if not built:
		body.scale = Vector3.ONE * 0.45
		_model.add_child(StationKit.scaffold(team))
	# A pool of its colour on the board underneath.
	var glow := SpaceKit.instance(SpaceKit.quad(1.5), SpaceKit.shader_material(SpaceKit.MOTE,
			{"color": color, "accent": color, "energy": 0.16 if built else 0.07, "twinkle": 0.0}), Vector3(0, 0.04, 0))
	add_child(glow)


func pop_in() -> void:
	_model.scale = Vector3.ONE * 0.05
	var t := create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(_model, "scale", Vector3.ONE * SIZE, 0.6)


func _process(_delta: float) -> void:
	_model.position.y = HEIGHT + 0.025 * sin(Time.get_ticks_msec() / 1400.0 + position.x * 3.0)
