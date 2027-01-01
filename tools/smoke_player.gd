extends SceneTree
## A clumsy player: plays a campaign on the real screens by moving the mouse about, clicking, pressing keys
## and pushing any button in sight, at random, whosever turn it is. Fails on any script error.
##   godot --headless --path . -s res://tools/smoke_player.gd -- --seed=1 --seconds=60
## --state=<file> starts from a saved engine state (GalaxySave.to_dict as var_to_bytes).
## Saves are written as in a normal game: don't run it where you keep your own.

const KEYS := [KEY_SPACE, KEY_Z, KEY_TAB, KEY_C, KEY_G, KEY_J, KEY_D, KEY_B, KEY_F, KEY_Y, KEY_S, KEY_H, KEY_E, KEY_T, KEY_L,
		KEY_ESCAPE, KEY_ESCAPE, KEY_ESCAPE, KEY_V, KEY_1, KEY_2, KEY_3]
## Buttons that leave the game being tested.
const AVOID := ["quit", "main menu", "load", "restart", "new game", "fullscreen", "autoplay", "play again", "save"]


class ErrorCounter extends Logger:
	var found: Dictionary = {}

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool,
			error_type: int, backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_SCRIPT:
			return
		var text := "%s (%s:%d)" % [rationale if not rationale.is_empty() else code, file, line]
		if not found.has(text):
			found[text] = [0, backtraces[0].format(4) if not backtraces.is_empty() else ""]
		found[text][0] += 1


var _errors := ErrorCounter.new()
var _rng := RandomNumberGenerator.new()
var _game: Node
var _seconds := 60.0
var _state := ""
var _frames := 0
var _battle: Node
var _battle_frames := 0
var _battles := 0
var _last_turn := -1
var _stuck := 0
var _pushed: Dictionary = {}
var _turns := 0


func _initialize() -> void:
	OS.add_logger(_errors)
	Engine.time_scale = 20.0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="):
			_rng.seed = int(arg.trim_prefix("--seed="))
		elif arg.begins_with("--seconds="):
			_seconds = float(arg.trim_prefix("--seconds="))
		elif arg.begins_with("--state="):
			_state = arg.trim_prefix("--state=")
	_game = load("res://src/presentation/main.tscn").instantiate()
	_game.skip_menu = true
	root.add_child(_game)


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false
	if _frames == 3:
		_start()
		return false
	if Time.get_ticks_msec() > _seconds * 1000.0:
		_report()
		return true
	if _game.battle != null:
		_play_battle(_game.battle)
		return false
	_battle = null
	var galaxy: Node = _game.galaxy
	if galaxy == null or galaxy.engine == null or galaxy.engine.state.is_over:
		_start()
		return false
	_play_galaxy(galaxy)
	return false


func _start() -> void:
	if _state.is_empty() or _turns > 0:
		_game.new_campaign({"campaign": "new_game", "seed": _rng.randi_range(1, 99999)})
		return
	var loaded := GalaxySave.from_dict(DataRegistry.get_default(), bytes_to_var(FileAccess.get_file_as_bytes(_state)))
	_game._show_galaxy()
	_game.galaxy.load_campaign(loaded["engine"], "new_game")


func _play_galaxy(galaxy: Node) -> void:
	var turn: int = galaxy.engine.state.turn_number
	_stuck = 0 if turn != _last_turn else _stuck + 1
	if turn != _last_turn:
		_turns += 1
	_last_turn = turn
	if _stuck == 6000:
		print("no new turn for 6000 frames: turn %d, busy %s, dialog %s" % [turn, galaxy._busy, galaxy.hud.is_dialog_open()])
	galaxy._hover = _some_cell(galaxy)
	galaxy._refresh_hover()
	var roll := _rng.randf()
	if roll < 0.15:
		if not (galaxy.hud.is_dialog_open() or galaxy.hud.system_view.visible or galaxy.hud.is_diplomacy_open()):
			galaxy._on_left_click()
	elif roll < 0.25:
		_press_key(galaxy)
	elif roll < 0.45:
		_push_button(galaxy)
	elif roll < 0.47:
		galaxy._on_end_turn_pressed()


func _some_cell(galaxy: Node) -> Variant:
	var s: GalaxyState = galaxy.engine.state
	if _rng.randf() < 0.03:
		return null
	var around: Array = s.fleets_of(galaxy.player_faction) + s.planets_of(galaxy.player_faction)
	if around.is_empty() or _rng.randf() < 0.2:
		around = s.fleets.values() + s.planets.values()
	var cells := s.grid.cells_within(around[_rng.randi() % around.size()].cell, _rng.randi_range(0, 4))
	return cells[_rng.randi() % cells.size()] if not cells.is_empty() else null


func _play_battle(battle: Node) -> void:
	if battle != _battle:
		_battle = battle
		_battles += 1
		_battle_frames = 0
		battle.ai_step_delay = 0.0
	_battle_frames += 1
	if battle.engine == null:
		return
	if _battle_frames == 1500 and not battle.autoplay:
		battle._toggle_autoplay()  # long enough: let it finish by itself
	var cells: Array = battle.engine.state.grid.cells()
	battle._hover = cells[_rng.randi() % cells.size()] if _rng.randf() > 0.05 else null
	if not battle.hud.is_dialog_open():
		battle._refresh()
	var roll := _rng.randf()
	if roll < 0.3 and not battle.hud.is_dialog_open():
		battle._on_left_click()
	elif roll < 0.4:
		_press_key(battle)
	elif roll < 0.6:
		_push_button(battle)


func _press_key(screen: Node) -> void:
	var event := InputEventKey.new()
	event.keycode = KEYS[_rng.randi() % KEYS.size()]
	event.pressed = true
	screen._unhandled_input(event)


func _push_button(screen: Node) -> void:
	var buttons: Array = screen.find_children("*", "BaseButton", true, false).filter(func(b: BaseButton) -> bool:
		if not b.is_visible_in_tree() or b.disabled:
			return false
		var text: String = (b.text if b is Button else "").to_lower()
		return not AVOID.any(func(word: String) -> bool: return text.contains(word)))
	if buttons.is_empty():
		return
	var button: BaseButton = buttons[_rng.randi() % buttons.size()]
	var label: String = button.text if button is Button else button.name
	_pushed[label] = int(_pushed.get(label, 0)) + 1
	if button.toggle_mode:
		button.button_pressed = not button.button_pressed
	else:
		button.pressed.emit()


func _report() -> void:
	print("played %d turns and %d battles in %d frames, pushed %d different buttons" % [_turns, _battles, _frames, _pushed.size()])
	for text: String in _errors.found:
		print("SCRIPT ERROR x%d: %s\n%s" % [_errors.found[text][0], text, _errors.found[text][1]])
	quit(0 if _errors.found.is_empty() else 1)
