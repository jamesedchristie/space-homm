class_name GalaxyBoard
extends Node
## What the galaxy screen needs from a view of the galaxy map. The screen keeps
## all turn, input and HUD logic and talks to the board in terms of cells and
## ids, so the 2D (GalaxyBoard2D) and 3D (GalaxyBoard3D) maps are
## interchangeable. Methods returning void may be awaited (animations).
##
## In a sector campaign the engine keeps every star system on one big grid, but
## the board only ever builds and draws ONE of them (shown_system): each system
## is its own map, and you go from one to another through the galaxy map, the
## system tabs, or by focusing something that is there.

## Another star system is on show (after the board was rebuilt for it).
signal system_shown(system_id: String)

var engine: GalaxyEngine
var data: DataRegistry
var player_faction := ""
## The star system on show; "" outside sector campaigns (the whole map is shown).
var shown_system := ""

var _cells: Array[Vector2i] = []  # the cells on show
var _cell_set: Dictionary = {}
var _last_visible: Dictionary = {}
var _last_explored: Dictionary = {}
var _last_selected := ""


func setup(p_engine: GalaxyEngine, p_data: DataRegistry, p_player_faction: String) -> void:
	engine = p_engine
	data = p_data
	player_faction = p_player_faction
	if not engine.is_sector():
		shown_system = ""
	elif engine.system_def(shown_system).is_empty():
		var home := engine.state.home_planet(player_faction)
		shown_system = home.system_id if home != null else str(engine.systems()[0]["id"])
	_cells = engine.system_cells(shown_system) if engine.is_sector() else engine.state.grid.cells()
	_cell_set.clear()
	for c in _cells:
		_cell_set[c] = true


## The cells on show: one star system's, or the whole map outside sector campaigns.
func shown_cells() -> Array[Vector2i]:
	return _cells


func shows_cell(cell: Vector2i) -> bool:
	return _cell_set.has(cell)


## Switches to another star system (rebuilding the board). False if it is already on show or
## there is no such system.
func show_system(system_id: String) -> bool:
	if system_id == shown_system or engine == null or engine.system_def(system_id).is_empty():
		return false
	shown_system = system_id
	setup(engine, data, player_faction)
	sync(_last_visible, _last_explored, _last_selected)
	system_shown.emit(system_id)
	return true


## Plays an animation of a view (a coroutine) and waits for it, but only as long as the view is
## there: opening another system mid-move frees it, and waiting on it would hang the turn.
func _animate(view: Node, animation: Callable) -> void:
	var state := {"done": false}
	var run := func() -> void:
		await animation.call()
		state["done"] = true
	run.call()
	while not state["done"] and is_instance_valid(view) and is_inside_tree():
		await get_tree().process_frame


func _only_shown(cells: Array[Vector2i]) -> Array[Vector2i]:
	return cells.filter(shows_cell)


## Removes everything this board created (before switching views).
func teardown() -> void:
	pass


## Brings fleets, planets, anomalies and fog in line with the engine state, as
## seen by the player (visible_now: cells in sensor range; explored: ever seen).
func sync(visible_now: Dictionary, explored: Dictionary, selected_fleet: String) -> void:
	_last_visible = visible_now
	_last_explored = explored
	_last_selected = selected_fleet


## Whether the fleet's marker is currently shown.
func is_fleet_shown(_fleet_id: String) -> bool:
	return false


## path: cells from start to end. Shows the fleet while it moves.
func move_fleet(_fleet_id: String, _path: Array) -> void:
	pass


## Explodes the fleet's marker if it is shown.
func destroy_fleet(_fleet_id: String) -> void:
	pass


func refresh_planet(_planet_id: String) -> void:
	pass


func float_text_at_fleet(_fleet_id: String, _text: String, _color: Color) -> void:
	pass


func float_text_at_planet(_planet_id: String, _text: String, _color: Color) -> void:
	pass


## A ping on the map (e.g. where a battle starts).
func pulse(_cell: Vector2i, _color: Color) -> void:
	pass


func set_highlights(_move: Array[Vector2i], _attack: Array[Vector2i], _path: Array[Vector2i]) -> void:
	pass


## Colours hexes and says what they give (settling, placing a module, looking at a colony): cell ->
## {"color", "alpha" (0..1), "yields": {} (chips), "text", "outline": bool}. {} clears it.
func set_lens(_lens: Dictionary) -> void:
	pass


## Marks where trouble (and help) comes in: [{"cell", "from" (cell or null), "turns", "color", "text"}].
func set_threats(_threats: Array) -> void:
	pass


func set_hover(_cell: Variant) -> void:
	pass


func set_active_cell(_cell: Variant) -> void:
	pass


## Everything a refresh marks on the map, in one go.
func set_marks(move: Array[Vector2i], attack: Array[Vector2i], path: Array[Vector2i], active: Variant, hover: Variant) -> void:
	set_highlights(move, attack, path)
	set_active_cell(active)
	set_hover(hover)


## The mouse moved to another hex: only the outline there and the way to it change.
func set_hover_path(cell: Variant, path: Array[Vector2i]) -> void:
	set_hover_only(path)
	set_hover(cell)


## (2D map) The path alone.
func set_hover_only(_path: Array[Vector2i]) -> void:
	pass


func set_selected_fleet(_fleet_id: String) -> void:
	pass


## Brings `cell` into view: switches to its star system, and scrolls there if the map can (3D).
func focus_cell(cell: Vector2i) -> void:
	if not shows_cell(cell):
		show_system(engine.system_at(cell))


## Moves the view so `pixel` (grid pixel coordinates) is in the middle (minimap jumps).
func center_on_pixel(_pixel: Vector2) -> void:
	pass


## What the camera sees, as a polygon in grid pixel coordinates (minimap); empty if unknown.
func view_polygon() -> PackedVector2Array:
	return PackedVector2Array()


## Grid cell under the mouse, or null.
func cell_at_mouse() -> Variant:
	return null


## Frame the map inside this screen rectangle (the area not covered by HUD).
func fit(_area: Rect2) -> void:
	pass


## Camera controls etc. Return true if the event was used.
func handle_input(_event: InputEvent) -> bool:
	return false
