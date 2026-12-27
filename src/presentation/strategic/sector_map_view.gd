class_name SectorMapView
extends PanelContainer
## The galaxy level of a sector campaign: the star systems you know of, placed by their
## galaxy coordinates, coloured by who you believe holds their worlds (intel), with the fleets in
## transit you can see (yours, allies', and others' once researched) and when they arrive.
## Normal mode: click a system to look at it (system_selected). Jump mode (a fleet at a gate):
## click a system to jump there (jump_requested), hovering shows the trip's length.

signal system_selected(system_id: String)
signal jump_requested(fleet_id: String, system_id: String)
signal closed

var _engine: GalaxyEngine
var _player := ""
## The system whose map is open (ringed while just looking around).
var _showing := ""
var _fleet_id := ""   # jump mode when set
var _hover := ""
var _title: Label
var _hint: Label
var _canvas: Control


func _init() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.01, 0.015, 0.035, 0.96)
	sb.border_color = Palette.PANEL_BORDER
	sb.set_border_width_all(1)
	add_theme_stylebox_override("panel", sb)
	var box := VBoxContainer.new()
	add_child(box)
	var header := HBoxContainer.new()
	box.add_child(header)
	_title = UiKit.header("Galaxy", 18, Palette.TEXT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	header.add_child(UiKit.button("Close (G)", close))
	_hint = UiKit.label("", 13, Palette.TEXT_DIM)
	box.add_child(_hint)
	_canvas = Control.new()
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.draw.connect(_draw_map)
	_canvas.gui_input.connect(_on_canvas_input)
	box.add_child(_canvas)
	visible = false


## Opens the view; with a fleet id, in jump mode for that fleet.
func open(engine: GalaxyEngine, player: String, fleet_id: String = "", showing: String = "") -> void:
	_showing = showing
	_engine = engine
	_player = player
	_fleet_id = fleet_id
	_hover = ""
	visible = true
	_title.text = "Jump: pick a system" if not fleet_id.is_empty() else "Galaxy"
	_update_hint()
	_canvas.queue_redraw()


func close() -> void:
	if visible:
		visible = false
		closed.emit()


func _process(_delta: float) -> void:
	if visible:
		_canvas.queue_redraw()  # transit dots move with the turn clock only, but hover needs redraws


# --- Layout -------------------------------------------------------------------

func _known() -> Array:
	var out: Array = []
	for s: Dictionary in _engine.systems():
		if _engine.knows_system(_player, s["id"]):
			out.append(s)
	return out


## Galaxy coordinates -> canvas pixels (the known systems fill the canvas with a margin).
func _xform() -> Transform2D:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for s: Dictionary in _engine.systems():  # all systems: the frame doesn't jump as you learn more
		var g := _g(s)
		lo = lo.min(g)
		hi = hi.max(g)
	var area := _canvas.size - Vector2(160, 120)
	var span := (hi - lo).max(Vector2(1, 1))
	var k := minf(area.x / span.x, area.y / span.y)
	var offset := (_canvas.size - span * k) / 2.0 - lo * k
	return Transform2D(0.0, Vector2(k, k), 0.0, offset)


func _g(s: Dictionary) -> Vector2:
	return Vector2(float(s["galaxy"][0]), float(s["galaxy"][1]))


func _system_at(pos: Vector2) -> String:
	var xf := _xform()
	for s: Dictionary in _known():
		if (xf * _g(s)).distance_to(pos) < 26.0:
			return s["id"]
	return ""


# --- Drawing ------------------------------------------------------------------

func _draw_map() -> void:
	if _engine == null:
		return
	var xf := _xform()
	var font := ThemeDB.fallback_font
	var vis := _engine.visible_cells(_player)
	var here := ""
	var fleet: Fleet = _engine.state.fleets.get(_fleet_id)
	if fleet != null:
		here = _engine.system_at(fleet.cell)
	# Jump-mode range rings: how far a jump goes in 1, 2, 3 turns.
	if fleet != null and not here.is_empty():
		var c := xf * _g(_engine.system_def(here))
		var per_turn := (GalaxyEngine.JUMP_RANGE + EmpireRules.modifier(_engine, _player, "jump_range")) * xf.get_scale().x
		for t in [1, 2, 3]:
			_canvas.draw_arc(c, per_turn * t, 0, TAU, 64, Color(0.4, 0.7, 1.0, 0.12), 1.0)
	# Fleets in transit you can see: a line from origin to target, a dot for how far along.
	for f: Fleet in _engine.state.fleets.values():
		if not f.in_transit() or not _engine.can_see_fleet(_player, f):
			continue
		var a := xf * _g(_engine.system_def(f.transit["from"]))
		var b := xf * _g(_engine.system_def(f.transit["to"]))
		var total := maxf(float(int(f.transit["arrive"]) - int(f.transit["depart"])), 1.0)
		var t := clampf(float(_engine.state.turn_number - int(f.transit["depart"])) / total, 0.0, 1.0)
		var color := Palette.team_color(_engine.state.faction(f.owner)["team"])
		_canvas.draw_dashed_line(a, b, Color(color, 0.5), 2.0, 8.0)
		var at := a.lerp(b, t)
		_canvas.draw_circle(at, 6.0, color)
		var label := "%s · %d ship%s · arrives T%d" % [f.name if f.owner == _player else _engine.state.faction(f.owner)["name"],
				f.ship_total(), "" if f.ship_total() == 1 else "s", int(f.transit["arrive"])]
		_canvas.draw_string_outline(font, at + Vector2(10, -8), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 4, Color(0, 0, 0, 0.9))
		_canvas.draw_string(font, at + Vector2(10, -8), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, color.lightened(0.3))
	# The systems.
	for s: Dictionary in _known():
		var c := xf * _g(s)
		var star: Dictionary = _engine.data.star_types.get(str(s.get("star", "yellow")), {})
		var star_color := Color(star.get("color", "#ffd88a"))
		var owners := _owners(s["id"], vis)
		var r := 14.0
		_canvas.draw_circle(c, r + 10.0, Color(star_color, 0.08))
		_canvas.draw_circle(c, r * 0.55, star_color)
		var i := 0
		for o: String in owners:
			var col := Palette.team_color(_engine.state.faction(o)["team"])
			_canvas.draw_arc(c, r + 3.0 + i * 4.0, 0, TAU, 40, col, 3.0)
			i += 1
		if s["id"] == _hover:
			_canvas.draw_arc(c, r + 8.0 + i * 4.0, 0, TAU, 40, Palette.HOVER, 2.0)
		if s["id"] == (here if fleet != null else _showing):
			_canvas.draw_arc(c, r + 12.0 + i * 4.0, 0, TAU, 40, Palette.ACTIVE, 2.0)
		var name: String = s["name"]
		var nw := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
		_canvas.draw_string_outline(font, c + Vector2(-nw / 2.0, r + 26.0), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, 4, Color(0, 0, 0, 0.9))
		_canvas.draw_string(font, c + Vector2(-nw / 2.0, r + 26.0), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Palette.TEXT)
		if fleet != null and s["id"] != here:
			var turns := _engine.jump_turns(_player, here, s["id"])
			var tt := "%d turn%s" % [turns, "" if turns == 1 else "s"]
			var tw := font.get_string_size(tt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
			_canvas.draw_string(font, c + Vector2(-tw / 2.0, r + 42.0), tt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Palette.ACTIVE)


## Who the player believes holds worlds in the system (known owners, most bodies first).
func _owners(system_id: String, vis: Dictionary) -> Array:
	var count := {}
	for p: Planet in _engine.state.planets.values():
		if p.system_id != system_id:
			continue
		var o := _engine.known_owner(_player, p, vis)
		if o in ["", "?"]:
			continue
		count[o] = int(count.get(o, 0)) + 1
	var out := count.keys()
	out.sort_custom(func(a: String, b: String) -> bool: return int(count[a]) > int(count[b]))
	return out


# --- Input --------------------------------------------------------------------

func _on_canvas_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var h := _system_at(event.position)
		if h != _hover:
			_hover = h
			_update_hint()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			close()
			return
		if event.button_index != MOUSE_BUTTON_LEFT:
			return
		var id := _system_at(event.position)
		if id.is_empty():
			return
		if not _fleet_id.is_empty():
			var fleet: Fleet = _engine.state.fleets.get(_fleet_id)
			if fleet != null and id != _engine.system_at(fleet.cell):
				jump_requested.emit(_fleet_id, id)
				visible = false
				closed.emit()
		else:
			system_selected.emit(id)
			visible = false
			closed.emit()


func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and event.keycode in [KEY_ESCAPE, KEY_G]:
		close()
		get_viewport().set_input_as_handled()


func _update_hint() -> void:
	if _engine == null:
		return
	if _hover.is_empty():
		_hint.text = "Click a system to jump there. Right-click or Esc cancels." if not _fleet_id.is_empty() \
				else "The systems you know of. Click one to open its map. Fleets in transit you can see are drawn on their way."
		return
	var s := _engine.system_def(_hover)
	var fleet: Fleet = _engine.state.fleets.get(_fleet_id)
	if fleet != null:
		var here := _engine.system_at(fleet.cell)
		if _hover == here:
			_hint.text = "%s: you are here." % s["name"]
		else:
			var turns := _engine.jump_turns(_player, here, _hover)
			_hint.text = "Jump to %s: %d turn%s in transit, then out beside its gate." % [s["name"], turns, "" if turns == 1 else "s"]
	else:
		_hint.text = "%s: click to open its map." % s["name"]
