extends TestCase
## The map screen itself, without a window: the mouse moves over it in every state the game can be in,
## also while something plays or another faction has its turn.

const SCREEN := "res://src/presentation/strategic/galaxy_screen.tscn"
const VIEWS := [["3d", "high"], ["3d", "classic"], ["2d", "classic"]]


func _open(view: Array) -> Node:
	GameSettings.ensure_loaded()
	GameSettings.galaxy_view = view[0]
	GameSettings.battle_look = view[1]
	var screen: Node = load(SCREEN).instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(screen)
	var engine := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", 5)
	engine.start()
	screen.load_campaign(engine, "new_game")
	return screen


## Every kind of hex near home, one far off, and off the map.
func _sweep(screen: Node, home: Planet) -> void:
	var cells: Array = screen.engine.state.grid.cells_within(home.cell, 2)
	for cell: Variant in cells + [screen.engine.state.grid.cell_from_layout(Vector2i(0, 0)), null]:
		screen._hover = cell
		screen._refresh_hover()


func test_the_mouse_moves_over_the_map_in_every_state() -> void:
	var look := [GameSettings.galaxy_view, GameSettings.battle_look]
	for view: Array in VIEWS:
		var screen := _open(view)
		var engine: GalaxyEngine = screen.engine
		var me: String = screen.player_faction
		var home := engine.state.home_planet(me)
		for fleet_id: String in [""] + engine.state.fleets_of(me).map(func(f: Fleet) -> String: return f.id):
			screen.selected_fleet = fleet_id
			for busy in [false, true]:
				screen._busy = busy
				screen._refresh()
				_sweep(screen, home)
			screen._busy = false
			if fleet_id.is_empty():
				continue
			var ship: String = engine.state.fleets[fleet_id].ships[0]["uid"]
			screen._joining = true
			_sweep(screen, home)
			screen._joining = false
			screen._start_send(ship)
			_sweep(screen, home)
			screen._send_uid = ""
			screen._split_ships.append(ship)
			_sweep(screen, home)
			screen._split_ships.clear()
		screen._start_placing(home.id, "sun_farm")
		_sweep(screen, home)
		screen._placing = {}
		# Another faction's turn.
		screen.selected_fleet = engine.state.fleets_of(me)[0].id
		engine.state.current_faction_index = (engine.state.current_faction_index + 1) % engine.state.factions.size()
		_sweep(screen, home)
		assert_eq(screen._hover, null, "got to the end of the sweep")
		screen.free()
	GameSettings.galaxy_view = look[0]
	GameSettings.battle_look = look[1]
