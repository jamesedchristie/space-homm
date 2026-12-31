class_name GalaxyBoard2D
extends GalaxyBoard
## The top-down 2D galaxy map: GridMapView with PlanetView, FleetView and
## AnomalyView markers and an FxLayer, all living in the screen's scene.

const FLEET_OFFSET := Vector2(13, 12)
const PLANET_OFFSET := Vector2(-4, -3)

var map_view: GridMapView
var planets_layer: Node2D
var fleets_layer: Node2D
var anomalies_layer: Node2D
var fx: FxLayer
var fleet_views: Dictionary = {}    # fleet id -> FleetView
var planet_views: Dictionary = {}   # planet id -> PlanetView
var anomaly_views: Dictionary = {}  # anomaly id -> AnomalyView
var discovery_views: Dictionary = {}  # discovery id -> DiscoveryView
var _area := Rect2()  # last fit()


func _init(p_map_view: GridMapView, p_planets: Node2D, p_fleets: Node2D, p_anomalies: Node2D, p_fx: FxLayer) -> void:
	map_view = p_map_view
	planets_layer = p_planets
	fleets_layer = p_fleets
	anomalies_layer = p_anomalies
	fx = p_fx


func setup(p_engine: GalaxyEngine, p_data: DataRegistry, p_player_faction: String) -> void:
	super.setup(p_engine, p_data, p_player_faction)
	_clear()
	map_view.visible = true
	map_view.mute = 0.65
	map_view.setup(engine.state.grid, "", _cells)
	for p: Planet in engine.state.planets.values():
		_add_planet_view(p)


func _add_planet_view(p: Planet) -> void:
	if not shows_cell(p.cell) or planet_views.has(p.id):
		return
	var pv := PlanetView.new()
	planets_layer.add_child(pv)
	pv.setup(p, data, engine.is_system_scale())
	pv.position = map_view.cell_center(p.cell) + PLANET_OFFSET
	planet_views[p.id] = pv


func teardown() -> void:
	_clear()
	map_view.visible = false


func _clear() -> void:
	for v: Node in fleet_views.values() + planet_views.values() + anomaly_views.values() + discovery_views.values():
		v.queue_free()
	fleet_views.clear()
	planet_views.clear()
	anomaly_views.clear()
	discovery_views.clear()


func show_system(system_id: String) -> bool:
	if not super.show_system(system_id):
		return false
	if _area.size != Vector2.ZERO:
		fit(_area)
	return true


func sync(visible_now: Dictionary, explored: Dictionary, selected_fleet: String) -> void:
	super.sync(visible_now, explored, selected_fleet)
	map_view.set_fog(explored, visible_now)
	for id: String in fleet_views.keys():
		if not engine.state.fleets.has(id) or not shows_cell(engine.state.fleets[id].cell):
			fleet_views[id].queue_free()
			fleet_views.erase(id)
	for fleet: Fleet in engine.state.fleets.values():
		if not shows_cell(fleet.cell):
			continue
		var view: FleetView = fleet_views.get(fleet.id)
		if view == null:
			view = FleetView.new()
			fleets_layer.add_child(view)
			view.setup(fleet, engine.state.faction(fleet.owner)["team"], data, fleet.owner == player_faction)
			fleet_views[fleet.id] = view
		view.refresh(fleet, data, engine.fleet_speed(fleet))
		view.position = map_view.cell_center(fleet.cell) + FLEET_OFFSET
		view.visible = not fleet.in_transit() and engine.can_see_fleet(player_faction, fleet, visible_now)
		view.set_selected(fleet.id == selected_fleet)
	var markers := {}
	for w: Dictionary in engine.state.wonders.values():
		if shows_cell(w["cell"]):
			markers[w["cell"]] = {"label": "★", "color": Color(str(data.wonders[w["kind"]]["color"])).lightened(0.3)}
	map_view.set_markers(markers)
	for id: String in planet_views.keys():
		if not engine.state.planets.has(id):
			planet_views[id].queue_free()
			planet_views.erase(id)
	for p: Planet in engine.state.planets.values():
		_add_planet_view(p)
	for id: String in planet_views:
		var p: Planet = engine.state.planets[id]
		planet_views[p.id].visible = engine.is_found(player_faction, p)
		planet_views[p.id].refresh(p, engine.state, engine.known_owner(player_faction, p, visible_now),
				engine.intel_level(player_faction, p, visible_now) != "charted")
	for id: String in anomaly_views.keys():
		if not engine.state.anomalies.has(id):
			anomaly_views[id].queue_free()
			anomaly_views.erase(id)
	for a: Dictionary in engine.state.anomalies.values():
		if not shows_cell(a["cell"]):
			continue
		var av: AnomalyView = anomaly_views.get(a["id"])
		if av == null:
			av = AnomalyView.new()
			anomalies_layer.add_child(av)
			anomaly_views[a["id"]] = av
		av.setup(a)
		av.position = map_view.cell_center(a["cell"]) + PLANET_OFFSET
		av.visible = explored.has(a["cell"])
	for id: String in discovery_views.keys():
		if not engine.state.discoveries.has(id):
			discovery_views[id].queue_free()
			discovery_views.erase(id)
	for d: Dictionary in engine.state.discoveries.values():
		if not shows_cell(d["cell"]):
			continue
		var dv: DiscoveryView = discovery_views.get(d["id"])
		if dv == null:
			dv = DiscoveryView.new()
			anomalies_layer.add_child(dv)
			dv.setup(d, data)
			discovery_views[d["id"]] = dv
		dv.position = map_view.cell_center(d["cell"])
		dv.visible = explored.has(d["cell"])


func is_fleet_shown(fleet_id: String) -> bool:
	return fleet_views.has(fleet_id) and fleet_views[fleet_id].visible


func move_fleet(fleet_id: String, path: Array) -> void:
	var view: FleetView = fleet_views.get(fleet_id)
	if view == null:
		return
	view.visible = true
	var points: Array[Vector2] = []
	for i in range(1, path.size()):
		points.append(map_view.cell_center(path[i]) + FLEET_OFFSET)
	await _animate(view, view.move_along.bind(points))


func destroy_fleet(fleet_id: String) -> void:
	var view: FleetView = fleet_views.get(fleet_id)
	if view == null or not view.visible:
		return
	fx.explode(view.position, 1.0)
	fx.play_sound("explosion")
	await _animate(view, view.play_destroyed)


func refresh_planet(planet_id: String) -> void:
	if not planet_views.has(planet_id):
		return  # in another system
	var planet: Planet = engine.state.planets[planet_id]
	planet_views[planet_id].refresh(planet, engine.state, engine.known_owner(player_faction, planet),
			engine.intel_level(player_faction, planet) != "charted")


func float_text_at_fleet(fleet_id: String, text: String, color: Color) -> void:
	if fleet_views.has(fleet_id):
		fx.float_text(fleet_views[fleet_id].position, text, color)


func float_text_at_planet(planet_id: String, text: String, color: Color) -> void:
	if planet_views.has(planet_id):
		fx.float_text(planet_views[planet_id].position, text, color)


func pulse(cell: Vector2i, color: Color) -> void:
	if not shows_cell(cell):
		return
	var pos := map_view.cell_center(cell)
	fx.play("pulse", pos, pos, color, 0.0, "Red")


func set_highlights(move: Array[Vector2i], attack: Array[Vector2i], path: Array[Vector2i]) -> void:
	map_view.set_highlights(_only_shown(move), _only_shown(attack), [], _only_shown(path))


func set_hover_only(path: Array[Vector2i]) -> void:
	map_view.set_path(_only_shown(path))


func set_hover(cell: Variant) -> void:
	map_view.set_hover(cell)


func set_active_cell(cell: Variant) -> void:
	map_view.set_active(cell)


func set_selected_fleet(fleet_id: String) -> void:
	for id: String in fleet_views:
		fleet_views[id].set_selected(id == fleet_id)


func cell_at_mouse() -> Variant:
	return map_view.cell_at_global(map_view.get_global_mouse_position())


func fit(area: Rect2) -> void:
	_area = area
	var b := map_view.bounds()
	var f := clampf(minf((area.size.x - 32.0) / b.size.x, (area.size.y - 32.0) / b.size.y), 0.4, 1.6)
	map_view.scale = Vector2(f, f)
	map_view.position = area.get_center() - b.get_center() * f
