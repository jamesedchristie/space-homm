class_name Fleet3D
extends Node3D
## A fleet on the 3D galaxy board: a small task group in its species' ship
## designs (ModelFactory.model_for): the biggest ship leads and up to four more
## fly escort in a V behind it, hovering over a team-colored ring. Name, hull
## bar, ship count and move pips are drawn in 2D by GalaxyOverlay3D.

const ALTITUDE := 0.32
## Escort slots behind the lead (model space: +x forward).
const ESCORT_SLOTS := [Vector3(-0.3, -0.04, -0.27), Vector3(-0.3, -0.04, 0.27), Vector3(-0.55, 0.02, -0.5),
		Vector3(-0.55, 0.02, 0.5)]

var fleet_id := ""
var display_name := ""
var color := Color.WHITE
var ship_count := 0
var moves_left := 0
var max_moves := 0
var hull_ratio := 1.0
var selected := false
var show_moves := false
var label_height := 1.15

var _data: DataRegistry
var _models: Node3D
var _select_ring: MeshInstance3D
var _composition := ""
var _t := 0.0
var _trail: CPUParticles3D
var _ring_material: StandardMaterial3D
var _disc_material: StandardMaterial3D


var _style := ""
var _variant := ""


## variant: "raider" for raider fleets (their scrappy designs where there are some).
func setup(fleet: Fleet, team: int, data: DataRegistry, owned_by_player: bool, style: String = "", variant: String = "") -> void:
	fleet_id = fleet.id
	_style = style
	_variant = variant
	_data = data
	color = Palette.team_color(team)
	show_moves = owned_by_player
	_t = randf() * TAU
	_models = Node3D.new()
	_models.position.y = ALTITUDE
	add_child(_models)
	_trail = BoardGeometry.engine_trail(color)
	_trail.position = Vector3(0, ALTITUDE, 0)
	add_child(_trail)

	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.3
	torus.outer_radius = 0.33
	torus.rings = 32
	ring.mesh = torus
	_ring_material = BoardGeometry.flat_material(Color(color, 0.8))
	ring.material_override = _ring_material
	ring.position.y = 0.03
	ring.scale = Vector3(1, 0.1, 1)
	add_child(ring)
	var disc := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.31
	cyl.bottom_radius = 0.31
	cyl.height = 0.005
	cyl.radial_segments = 24
	disc.mesh = cyl
	_disc_material = BoardGeometry.flat_material(Color(color, 0.12))
	disc.material_override = _disc_material
	disc.position.y = 0.025
	add_child(disc)

	_select_ring = MeshInstance3D.new()
	var sel := TorusMesh.new()
	sel.inner_radius = 0.38
	sel.outer_radius = 0.43
	sel.rings = 32
	_select_ring.mesh = sel
	_select_ring.material_override = BoardGeometry.flat_material(Palette.ACTIVE)
	_select_ring.position.y = 0.04
	_select_ring.scale = Vector3(1, 0.12, 1)
	_select_ring.visible = false
	add_child(_select_ring)
	face_angle(0.0 if team == 0 else PI)
	refresh(fleet, data)


## max_moves_override: moves per turn including tech bonuses (-1 = base speed).
func refresh(fleet: Fleet, data: DataRegistry, max_moves_override: int = -1) -> void:
	display_name = fleet.name
	ship_count = fleet.ship_total()
	moves_left = fleet.moves_left
	max_moves = max_moves_override if max_moves_override >= 0 else fleet.speed(data)
	hull_ratio = fleet.hull_ratio(data)
	# Your fleets that have moved this turn fade back; ones that can still move stay bright.
	var spent := show_moves and moves_left <= 0
	if _ring_material != null:
		_ring_material.albedo_color = Color(color.darkened(0.55), 0.45) if spent else Color(color, 0.8)
		_disc_material.albedo_color = Color(color, 0.04) if spent else Color(color, 0.12)
	var units := PackedStringArray()
	for ship in fleet.ships:
		units.append(ship["unit"])
	units.sort()
	var composition := ",".join(units)
	if composition != _composition:
		_composition = composition
		_build_models(fleet)


func _build_models(fleet: Fleet) -> void:
	for child in _models.get_children():
		child.queue_free()
	# Biggest ship leads; the next biggest fly escort in a V behind it.
	var defs: Array[Dictionary] = []
	for ship in fleet.ships:
		defs.append(_data.units[ship["unit"]])
	defs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["stats"]["max_hull"] > b["stats"]["max_hull"])
	for i in mini(defs.size(), ESCORT_SLOTS.size() + 1):
		var visual: Dictionary = defs[i].get("visual", {})
		var model := ModelFactory.build(_data, Unit3D.model_id_for(_data, defs[i], _style, _variant), color, _style, i > 0)
		var s := float(visual.get("size", 1.0)) * (0.55 if i == 0 else 0.34)
		model.scale = Vector3(s, s, s)
		model.position = Vector3(0.12, 0, 0) if i == 0 else ESCORT_SLOTS[i - 1]
		_models.add_child(model)


## One of your fleets with moves left this turn.
func is_ready() -> bool:
	return show_moves and moves_left > 0


func set_selected(value: bool) -> void:
	selected = value
	_select_ring.visible = value


## Heading as an angle in the grid's pixel plane.
func face_angle(angle: float) -> void:
	_models.rotation.y = -angle


func _process(delta: float) -> void:
	_t += delta
	_models.position.y = ALTITUDE + sin(_t * 1.5) * 0.025
	if selected:
		_select_ring.rotation.y += delta * 0.8


func move_along(points: Array[Vector3], step_time: float = 0.14) -> void:
	if points.is_empty():
		return
	# One smooth flight along a curve through the cells (no stop at each hex), turning
	# into the bends, with a glowing ribbon of exhaust behind.
	var pts: Array[Vector3] = [position]
	pts.append_array(points)
	var streak: Trail3D = null
	if get_parent() != null:
		streak = Trail3D.new(_models, Color(color, 1.0) * 0.7, 0.07, 0.45)
		get_parent().add_child(streak)
	_trail.emitting = true
	var segments := pts.size() - 1
	var tw := create_tween()
	tw.tween_method(func(u: float) -> void:
		var x := u * segments
		var i := mini(int(x), segments - 1)
		var f := x - i
		var p0 := pts[maxi(i - 1, 0)]
		var p1 := pts[i]
		var p2 := pts[i + 1]
		var p3 := pts[mini(i + 2, segments)]
		var p := _catmull(p0, p1, p2, p3, f)
		var ahead := _catmull(p0, p1, p2, p3, minf(f + 0.05, 1.0)) if f < 0.95 else p2 + (p2 - p1) * 0.05
		var d := ahead - p
		if Vector2(d.x, d.z).length() > 0.0005:
			face_angle(atan2(d.z, d.x))
		position = p, 0.0, 1.0, step_time * segments + 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished
	_trail.emitting = false
	if streak != null:
		streak.stop()


static func _catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3)


func play_destroyed() -> void:
	var tw := create_tween().set_parallel()
	tw.tween_property(_models, "scale", Vector3.ONE * 0.01, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_property(_models, "rotation:y", _models.rotation.y + 2.5, 0.45)
	await tw.finished
	visible = false


func aim_point() -> Vector3:
	return global_position + Vector3(0, ALTITUDE, 0)
