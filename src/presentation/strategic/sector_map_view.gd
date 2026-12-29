class_name SectorMapView
extends PanelContainer
## The galaxy level of a sector campaign: the star systems you know of, placed by their galaxy
## coordinates. Each is a sun with its worlds circling it as dots (in the colour of whoever you
## believe holds them), inside the glowing borders of the powers' territory, with the fleets you can
## see there and the ones in transit. The card on the right has the details of the system under the
## mouse (or the one whose map is open).
## Normal mode: click a system to open its map (system_selected). Jump mode (a fleet at a gate):
## click a system to jump there (jump_requested); every system shows how long the trip takes.

signal system_selected(system_id: String)
signal jump_requested(fleet_id: String, system_id: String)
signal closed

const SHADER := preload("res://src/presentation/shaders/galaxy_map.gdshader")
const CARD_W := 270.0
const SUN_R := 13.0
const ORBIT_R := 34.0
## The shader's array sizes.
const MAX_SYSTEMS := 16
const MAX_OWNERS := 8

var _engine: GalaxyEngine
var _player := ""
## The system whose map is open (ringed while just looking around).
var _showing := ""
var _fleet_id := ""   # jump mode when set
var _hover := ""
var _title: Label
var _hint: Label
var _sky: ColorRect
var _sky_mat := ShaderMaterial.new()
var _canvas: Control
var _card: VBoxContainer
var _card_key := "-"
## What the player knows of each known system (see _survey); refreshed twice a second while open.
var _info: Dictionary = {}
var _transits: Array[Fleet] = []
## Star systems the player and another power quarrel over (BorderRules): system id -> badge text.
var _disputed: Dictionary = {}
var _age := 0.0


func _init() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.01, 0.015, 0.035, 0.98)
	sb.border_color = Palette.PANEL_BORDER
	sb.set_border_width_all(1)
	sb.set_content_margin_all(1)
	add_theme_stylebox_override("panel", sb)
	clip_contents = true
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	add_child(row)

	_sky = ColorRect.new()
	_sky_mat.shader = SHADER
	_sky.material = _sky_mat
	_sky.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sky.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_sky)
	_canvas = Control.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.draw.connect(_draw_map)
	_canvas.gui_input.connect(_on_canvas_input)
	_canvas.mouse_exited.connect(func() -> void: _set_hover(""))
	_canvas.resized.connect(func() -> void:
		if visible and not _info.is_empty():
			_update_sky())  # the size isn't known yet when the map first opens
	_sky.add_child(_canvas)
	var head := VBoxContainer.new()
	head.position = Vector2(16, 10)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_theme_constant_override("separation", 0)
	_sky.add_child(head)
	_title = UiKit.header("Galaxy", 20, Palette.TEXT)
	head.add_child(_title)
	_hint = UiKit.label("", 13, Palette.TEXT_DIM)
	head.add_child(_hint)

	var side := PanelContainer.new()
	var side_box := StyleBoxFlat.new()
	side_box.bg_color = Color(0.025, 0.038, 0.07, 1.0)
	side_box.border_color = Palette.PANEL_BORDER
	side_box.border_width_left = 1
	side_box.set_content_margin_all(12)
	side.add_theme_stylebox_override("panel", side_box)
	side.custom_minimum_size.x = CARD_W
	row.add_child(side)
	var col := VBoxContainer.new()
	side.add_child(col)
	_card = VBoxContainer.new()
	_card.add_theme_constant_override("separation", 10)
	_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_card)
	col.add_child(UiKit.button("Close (G)", close))
	visible = false


## Opens the view; with a fleet id, in jump mode for that fleet.
func open(engine: GalaxyEngine, player: String, fleet_id: String = "", showing: String = "") -> void:
	_showing = showing
	_engine = engine
	_player = player
	_fleet_id = fleet_id
	_hover = ""
	_card_key = "-"
	visible = true
	_title.text = "Jump: pick a system" if _jumping() else "Galaxy"
	_survey()
	_set_hover("")
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.15)


func close() -> void:
	if visible:
		visible = false
		closed.emit()


func _process(delta: float) -> void:
	if not visible or _engine == null:
		return
	_age += delta
	if _age > 0.5:
		_survey()  # a turn may be running behind the map
		_build_card()
	_canvas.queue_redraw()


func _jumping() -> bool:
	return not _fleet_id.is_empty() and _engine.state.fleets.has(_fleet_id)


## Where trips are measured from: the jumping fleet's system, or the one whose map is open.
func _origin() -> String:
	if _jumping():
		return _engine.system_at((_engine.state.fleets[_fleet_id] as Fleet).cell)
	return _showing


# --- What you know ------------------------------------------------------------

## Collects, per known system: "bodies" [{"owner" ("" free, "?" uncharted), "colony"}], "owners"
## {faction: worlds}, "charted" bodies, "fleets" {faction: {"fleets", "ships"}}, "deposits"
## {resource: untapped deposits you know of}, "sites" (anomalies found), "waking" (turns until
## something comes through its gate, 0 = quiet) and "home_of" (whose homeworld you know is there).
func _survey() -> void:
	_age = 0.0
	_info.clear()
	_transits.clear()
	var s := _engine.state
	var vis := _engine.visible_cells(_player)
	var explored := _engine.explored_cells(_player)
	for sys: Dictionary in _known():
		_info[sys["id"]] = {"bodies": [], "owners": {}, "charted": 0, "fleets": {}, "deposits": {}, "sites": 0,
				"waking": 0, "home_of": ""}
	for p: Planet in s.planets.values():
		if not _info.has(p.system_id):
			continue
		if not _engine.is_found(_player, p):
			continue
		var info: Dictionary = _info[p.system_id]
		var owner := _engine.known_owner(_player, p, vis)
		info["bodies"].append({"owner": owner, "colony": owner not in ["", "?"] and p.has_colony()})
		if owner != "?":
			info["charted"] += 1
			if not owner.is_empty():
				info["owners"][owner] = int(info["owners"].get(owner, 0)) + 1
		for b in p.bodies:
			for k: String in _engine.known_deposits(_player, p, b):
				if not DepositRules.is_tapped(_engine.data, b, k):
					info["deposits"][k] = int(info["deposits"].get(k, 0)) + 1
	for f in s.factions:
		var home := s.home_planet(f["id"])
		if f.get("role", "major") == "major" and home != null and _info.has(home.system_id) \
				and int(_info[home.system_id]["owners"].get(f["id"], 0)) > 0:
			_info[home.system_id]["home_of"] = f["id"]
	for f: Fleet in s.fleets.values():
		if not _engine.can_see_fleet(_player, f, vis):
			continue
		if f.in_transit():
			_transits.append(f)
			continue
		var at := _engine.system_at(f.cell)
		if _info.has(at):
			var row: Dictionary = _info[at]["fleets"].get_or_add(f.owner, {"fleets": 0, "ships": 0})
			row["fleets"] += 1
			row["ships"] += f.ship_total()
	for a: Dictionary in s.anomalies.values():
		var at := _engine.system_at(a["cell"])
		if _info.has(at) and explored.has(a["cell"]):
			_info[at]["sites"] += 1
	_disputed.clear()
	for c: Dictionary in s.border_claims.values():
		if c["status"] in BorderRules.LIVE and _player in [c["from"], c["to"]]:
			_disputed[c["system"]] = "war" if c["status"] == "war" else "disputed"
	var waking := _engine.gate_activity(_player)
	for id: String in waking:
		if _info.has(id):
			_info[id]["waking"] = maxi(1, int(waking[id]) - s.turn_number)
	_update_sky()


## A system's owners as you know them, most worlds first.
func _owners(system_id: String) -> Array:
	var count: Dictionary = _info[system_id]["owners"]
	var out := count.keys()
	out.sort_custom(func(a: String, b: String) -> bool:
		return int(count[a]) > int(count[b]) if count[a] != count[b] else a < b)
	return out


func _color_of(faction: String) -> Color:
	return Palette.team_color(_engine.state.faction(faction)["team"])


func _star_type(sys: Dictionary) -> Dictionary:
	return _engine.data.star_types.get(str(sys.get("star", "yellow")), {})


# --- Layout -------------------------------------------------------------------

func _known() -> Array:
	return _engine.systems().filter(func(s: Dictionary) -> bool: return _engine.knows_system(_player, s["id"]))


## Galaxy coordinates -> canvas pixels (all systems fit the canvas with a margin).
func _xform() -> Transform2D:
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for s: Dictionary in _engine.systems():  # all systems: the frame doesn't jump as you learn more
		var g := _g(s)
		lo = lo.min(g)
		hi = hi.max(g)
	# Room for the title above and the name plates below.
	var area := Rect2(110, 130, maxf(_canvas.size.x - 220, 100), maxf(_canvas.size.y - 250, 100))
	var span := (hi - lo).max(Vector2(1, 1))
	var k := minf(area.size.x / span.x, area.size.y / span.y)
	return Transform2D(0.0, Vector2(k, k), 0.0, area.get_center() - (lo + hi) / 2.0 * k)


func _g(s: Dictionary) -> Vector2:
	return Vector2(float(s["galaxy"][0]), float(s["galaxy"][1]))


func _spot(system_id: String) -> Vector2:
	return _xform() * _g(_engine.system_def(system_id))


func _system_at(pos: Vector2) -> String:
	for s: Dictionary in _known():
		var c := _spot(s["id"])
		# The sun and its worlds, or the name plate below.
		if c.distance_to(pos) < ORBIT_R + 12.0 or Rect2(c + Vector2(-60, ORBIT_R), Vector2(120, 54)).has_point(pos):
			return s["id"]
	return ""


## Suns and territory for the backdrop shader.
func _update_sky() -> void:
	var suns := PackedVector4Array()
	var colors := PackedColorArray()
	var claims := PackedVector4Array()
	var owner_colors := PackedColorArray()
	var owner_index := {}
	for s: Dictionary in _known().slice(0, MAX_SYSTEMS):
		var c := _spot(s["id"])
		var star := _star_type(s)
		suns.append(Vector4(c.x, c.y, _sun_radius(s), 1.0))
		colors.append(Color(star.get("color", "#ffd88a")))
		var owners := _owners(s["id"])
		if owners.is_empty() or claims.size() >= MAX_SYSTEMS:
			continue
		# Whoever holds most of a system colours it.
		var o: String = owners[0]
		if not owner_index.has(o):
			if owner_index.size() >= MAX_OWNERS:
				continue
			owner_index[o] = owner_index.size()
			owner_colors.append(_color_of(o))
		var worlds := int(_info[s["id"]]["owners"][o])
		claims.append(Vector4(c.x, c.y, 104.0 + minf(worlds, 8) * 6.0, owner_index[o]))
	_sky_mat.set_shader_parameter("size_px", _canvas.size)
	_sky_mat.set_shader_parameter("seed", float(_engine.state.seed_value % 97) + 3.0)
	_sky_mat.set_shader_parameter("system_count", suns.size())
	_sky_mat.set_shader_parameter("claim_count", claims.size())
	suns.resize(MAX_SYSTEMS)
	colors.resize(MAX_SYSTEMS)
	claims.resize(MAX_SYSTEMS)
	owner_colors.resize(MAX_OWNERS)
	_sky_mat.set_shader_parameter("suns", suns)
	_sky_mat.set_shader_parameter("sun_colors", colors)
	_sky_mat.set_shader_parameter("claims", claims)
	_sky_mat.set_shader_parameter("owner_colors", owner_colors)


func _sun_radius(sys: Dictionary) -> float:
	return SUN_R * float(_star_type(sys).get("size", 1.0))


# --- Drawing ------------------------------------------------------------------

func _draw_map() -> void:
	if _engine == null or _info.is_empty():
		return
	var t := Time.get_ticks_msec() / 1000.0
	var origin := _origin()
	if _jumping() and not origin.is_empty():
		_draw_range(origin)
	if not _hover.is_empty() and not origin.is_empty() and _hover != origin:
		_draw_trip(_spot(origin), _spot(_hover), _engine.jump_turns(_player, origin, _hover), t)
	_draw_transits()
	for s: Dictionary in _known():
		if _info.has(s["id"]):
			_draw_system(s, origin, t)


## Jump mode: how far a jump goes in 1, 2, 3 turns.
func _draw_range(origin: String) -> void:
	var c := _spot(origin)
	var per_turn := (GalaxyEngine.JUMP_RANGE + EmpireRules.modifier(_engine, _player, "jump_range")) * _xform().get_scale().x
	for n in [1, 2, 3]:
		_canvas.draw_arc(c, per_turn * n, 0, TAU, 96, Color(0.45, 0.75, 1.0, 0.26 - n * 0.05), 1.2, true)
		_text(c + Vector2(0, -per_turn * n + 14.0), "%d turn%s" % [n, "" if n == 1 else "s"], 11, Color(0.55, 0.8, 1.0, 0.6))


## The trip you're pointing at: moving dashes and its length.
func _draw_trip(a: Vector2, b: Vector2, turns: int, t: float) -> void:
	var dir := (b - a).normalized()
	var from := a + dir * (ORBIT_R + 14.0)
	var to := b - dir * (ORBIT_R + 14.0)
	var length := from.distance_to(to)
	var d := fmod(t * 22.0, 16.0)
	while d < length:
		_canvas.draw_line(from + dir * d, from + dir * minf(d + 8.0, length), Color(Palette.ACTIVE, 0.75), 2.0, true)
		d += 16.0
	# The badge goes where the line is clear of other systems.
	var spots: Array = [0.5, 0.35, 0.65, 0.22, 0.78].map(func(u: float) -> Vector2: return from.lerp(to, u))
	var free := spots.filter(func(p: Vector2) -> bool:
		return _info.keys().all(func(id: String) -> bool: return _spot(id).distance_to(p) > ORBIT_R + 34.0))
	_badge(free[0] if not free.is_empty() else spots[0], "%d turn%s" % [turns, "" if turns == 1 else "s"], Palette.ACTIVE)


## Fleets under way that you can see: a curved course, bright where they've been, with the fleet on it.
func _draw_transits() -> void:
	var lanes := {}  # route -> how many drawn on it already
	for f in _transits:
		if not _engine.state.fleets.has(f.id) or not f.in_transit():
			continue
		var from_id := str(f.transit["from"])
		var to_id := str(f.transit["to"])
		if not _info.has(from_id) or not _info.has(to_id):
			continue
		var route := from_id + ">" + to_id
		var lane := int(lanes.get(route, 0))
		lanes[route] = lane + 1
		var a := _spot(from_id)
		var b := _spot(to_id)
		var bend := (b - a).orthogonal().normalized() * (30.0 + lane * 24.0)
		var mid := (a + b) / 2.0 + bend * 2.0
		var total := maxf(float(int(f.transit["arrive"]) - int(f.transit["depart"])), 1.0)
		var done := clampf((float(_engine.state.turn_number - int(f.transit["depart"])) + 0.35) / total, 0.12, 0.88)
		var color := _color_of(f.owner)
		var steps := 40
		for i in steps:
			var u := lerpf(0.08, 0.92, float(i) / steps)
			var v := lerpf(0.08, 0.92, float(i + 1) / steps)
			if u < done:
				_canvas.draw_line(_curve(a, mid, b, u), _curve(a, mid, b, v), Color(color, 0.85), 2.5, true)
			elif i % 2 == 0:
				_canvas.draw_line(_curve(a, mid, b, u), _curve(a, mid, b, v), Color(color, 0.45), 1.5, true)
		var at := _curve(a, mid, b, done)
		_ship(at, (_curve(a, mid, b, done + 0.02) - at).angle(), 9.0, color)
		var left := maxi(1, int(f.transit["arrive"]) - _engine.state.turn_number)
		var label := "%s · %d turn%s" % [f.name if f.owner == _player else _engine.state.faction(f.owner)["name"],
				left, "" if left == 1 else "s"]
		_text(at + bend.normalized() * 22.0 + Vector2(0, 4), label, 12, color.lightened(0.35))


static func _curve(a: Vector2, m: Vector2, b: Vector2, u: float) -> Vector2:
	return a.lerp(m, u).lerp(m.lerp(b, u), u)


func _draw_system(s: Dictionary, origin: String, t: float) -> void:
	var id: String = s["id"]
	var c := _spot(id)
	var info: Dictionary = _info[id]
	var phase := float(hash(id) % 628) / 100.0
	# Its worlds, circling the sun: filled in the colour of whoever holds them, bigger with a colony.
	_canvas.draw_arc(c, ORBIT_R, 0, TAU, 64, Color(0.7, 0.82, 1.0, 0.16), 1.0, true)
	var bodies: Array = info["bodies"]
	for i in bodies.size():
		var a := phase + t * 0.05 + TAU * i / maxf(bodies.size(), 1.0)
		var at := c + Vector2(cos(a), sin(a)) * ORBIT_R
		var owner: String = bodies[i]["owner"]
		if owner == "?":
			_dot(at, 1.6, Color(0.6, 0.7, 0.9, 0.45))
		elif owner.is_empty():
			_dot(at, 2.4, Color(0.82, 0.86, 0.95, 0.9))
		else:
			var color := _color_of(owner)
			var r := 4.6 if bodies[i]["colony"] else 3.2
			_dot(at, r + 1.5, Color(0, 0, 0, 0.75))
			_dot(at, r, color.lightened(0.1))
			if bodies[i]["colony"]:
				_dot(at, 1.6, Color.WHITE)
	if int(info["waking"]) > 0:
		for k in 2:
			var u := fmod(t * 0.6 + k * 0.5, 1.0)
			_canvas.draw_arc(c, ORBIT_R + 6.0 + u * 26.0, 0, TAU, 64, Color(0.4, 0.8, 1.0, 0.8 * (1.0 - u)), 2.0, true)
	# Where you are: slowly turning brackets. Under the mouse: a ring.
	if id == origin:
		for k in 4:
			var a := t * 0.35 + k * TAU / 4.0
			_canvas.draw_arc(c, ORBIT_R + 7.0, a, a + 0.75, 16, Palette.ACTIVE, 2.5, true)
	if id == _hover:
		_canvas.draw_arc(c, ORBIT_R + 11.0, 0, TAU, 72, Color(Palette.HOVER, 0.85), 1.5, true)
	# The name plate: your systems in your colour, then the fleets seen there.
	var y := ORBIT_R + 29.0
	var owners := _owners(id)
	var name_color: Color = Color.WHITE if owners.is_empty() else _color_of(owners[0]).lightened(0.45)
	_text(c + Vector2(0, y), s["name"], 16, name_color)
	y += 17.0
	var fleets: Dictionary = info["fleets"]
	if not fleets.is_empty():
		var x := -(fleets.size() - 1) * 17.0
		for fid: String in fleets:
			var color := _color_of(fid)
			_ship(c + Vector2(x - 6.0, y - 4.0), -PI / 2.0, 6.0, color)
			_text(c + Vector2(x + 8.0, y), str(fleets[fid]["fleets"]), 12, color.lightened(0.35))
			x += 34.0
		y += 18.0
	if _disputed.has(id):
		_badge(c + Vector2(0, -ORBIT_R - 20.0), _disputed[id], Palette.BAD)
	if _jumping() and id != origin:
		var turns := _engine.jump_turns(_player, origin, id)
		if id != _hover:
			_badge(c + Vector2(0, y), "%d turn%s" % [turns, "" if turns == 1 else "s"], Palette.SHIELDS)


func _dot(at: Vector2, r: float, color: Color) -> void:
	_canvas.draw_circle(at, r, color, true, -1.0, true)


## A small ship marker pointing along `angle`.
func _ship(at: Vector2, angle: float, r: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for p: Vector2 in [Vector2(1.25, 0), Vector2(-0.85, 0.85), Vector2(-0.4, 0), Vector2(-0.85, -0.85)]:
		pts.append(at + p.rotated(angle) * r)
	var closed_pts := pts.duplicate()
	closed_pts.append(pts[0])
	_canvas.draw_polyline(closed_pts, Color(0, 0, 0, 0.8), 4.0, true)
	_canvas.draw_colored_polygon(PackedVector2Array([pts[0], pts[1], pts[2]]), color.lightened(0.25))
	_canvas.draw_colored_polygon(PackedVector2Array([pts[0], pts[2], pts[3]]), color)


## Centred, outlined text with its baseline at `at`.
func _text(at: Vector2, text: String, font_size: int, color: Color) -> void:
	var font := ThemeDB.fallback_font
	var p := at - Vector2(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x / 2.0, 0)
	_canvas.draw_string_outline(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 5, Color(0, 0, 0, 0.85))
	_canvas.draw_string(font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _badge(at: Vector2, text: String, color: Color) -> void:
	var w := ThemeDB.fallback_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x + 16.0
	var box := StyleBoxFlat.new()
	box.bg_color = Color(0.02, 0.035, 0.07, 0.92)
	box.border_color = Color(color, 0.8)
	box.set_border_width_all(1)
	box.set_corner_radius_all(9)
	_canvas.draw_style_box(box, Rect2(at - Vector2(w / 2.0, 9), Vector2(w, 18)))
	_text(at + Vector2(0, 4), text, 12, color.lightened(0.3))


# --- The card -----------------------------------------------------------------

## The system under the mouse, or the one you're in.
func _build_card() -> void:
	var id := _hover if not _hover.is_empty() else _origin()
	var key := "%s|%s|%s" % [id, _fleet_id, str(_info.get(id, {}))]
	if key == _card_key:
		return
	_card_key = key
	for c in _card.get_children():
		_card.remove_child(c)
		c.queue_free()
	if not _info.has(id):
		return
	var data := _engine.data
	var sys := _engine.system_def(id)
	var info: Dictionary = _info[id]
	var star := _star_type(sys)
	var star_color := Color(star.get("color", "#ffd88a"))

	_card.add_child(_StarPicture.new(star_color, float(star.get("size", 1.0))))
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	titles.add_child(UiKit.header(sys["name"], 20, Color.WHITE))
	var line: String = star.get("name", "Star")
	if info["home_of"] == _player:
		line += " · your home"
	elif not str(info["home_of"]).is_empty():
		line += " · %s home" % _engine.state.faction(info["home_of"])["name"]
	titles.add_child(UiKit.label(line, 13, star_color.lerp(Palette.TEXT, 0.4)))
	_card.add_child(titles)

	var origin := _origin()
	if not origin.is_empty() and id != origin:
		var turns := _engine.jump_turns(_player, origin, id)
		_card.add_child(_flow([UiKit.icon_chip("turns", "%d turn%s from %s" % [turns, "" if turns == 1 else "s",
				_engine.system_def(origin).get("name", "?")], Palette.ACTIVE)]))
	if int(info["waking"]) > 0:
		_card.add_child(_flow([UiKit.icon_chip("gate", "Gate waking: %d turn%s" % [info["waking"], "" if info["waking"] == 1 else "s"],
				Color(0.45, 0.85, 1.0), "Ships are on their way through this system's gate.")]))

	# Who holds what, as a bar and one row per power.
	var total := (info["bodies"] as Array).size()
	var worlds := _section("WORLDS", "%d of %d charted" % [info["charted"], total])
	var bar := _ShareBar.new()
	for o: String in _owners(id):
		bar.parts.append([_color_of(o), float(info["owners"][o])])
	var taken := 0
	for o: String in info["owners"]:
		taken += int(info["owners"][o])
	bar.parts.append([Color(0.62, 0.68, 0.78, 0.55), float(int(info["charted"]) - taken)])
	bar.parts.append([Color(0.3, 0.36, 0.5, 0.25), float(total - int(info["charted"]))])
	worlds.add_child(bar)
	for o: String in _owners(id):
		worlds.add_child(_row(_color_of(o), _engine.state.faction(o)["name"], str(info["owners"][o])))
	if int(info["charted"]) - taken > 0:
		worlds.add_child(_row(Color(0.62, 0.68, 0.78), "Free", str(int(info["charted"]) - taken)))

	if not (info["fleets"] as Dictionary).is_empty():
		var fleets := _section("FLEETS IN SIGHT", "")
		for fid: String in info["fleets"]:
			var ships := int(info["fleets"][fid]["ships"])
			var hostile := fid != _player and _engine.state.at_war(_player, fid)
			fleets.add_child(_row(_color_of(fid), _engine.state.faction(fid)["name"],
					"%d ship%s" % [ships, "" if ships == 1 else "s"], Palette.BAD if hostile else Palette.TEXT))

	var finds: Array[Control] = []
	for k: String in info["deposits"]:
		finds.append(UiKit.resource_chip(data, k, "%s %d" % [DepositRules.resource_name(data, k), info["deposits"][k]], "%s: %d known deposit%s untapped" % [
				DepositRules.resource_name(data, k), info["deposits"][k], "" if info["deposits"][k] == 1 else "s"]))
	if int(info["sites"]) > 0:
		finds.append(UiKit.icon_chip("science", "%d site%s" % [info["sites"], "" if info["sites"] == 1 else "s"],
				Anomaly3D.COLOR.lightened(0.35), "Anomalies you've found here"))
	if not finds.is_empty():
		_section("FINDS", "").add_child(_flow(finds))


func _section(title: String, note: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var head := HBoxContainer.new()
	var l := UiKit.label(title, 11, Palette.TEXT_DIM)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(l)
	if not note.is_empty():
		head.add_child(UiKit.label(note, 11, Palette.TEXT_DIM))
	box.add_child(head)
	_card.add_child(box)
	return box


func _row(color: Color, text: String, value: String, value_color: Color = Palette.TEXT) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(UiKit.Pip.new(color, false, 10.0))
	var l := UiKit.label(text, 13, Palette.TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	row.add_child(l)
	row.add_child(UiKit.label(value, 13, value_color))
	return row


func _flow(items: Array[Control]) -> HFlowContainer:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 5)
	f.add_theme_constant_override("v_separation", 5)
	for i in items:
		f.add_child(i)
	return f


## The system's sun, large, at the top of the card.
class _StarPicture:
	extends Control
	var color := Color.WHITE
	var star_size := 1.0

	var _glow := GradientTexture2D.new()  # kept: a texture must outlive the draw call

	func _init(p_color: Color, p_size: float) -> void:
		color = p_color
		star_size = p_size
		_glow.width = 256
		_glow.height = 256
		_glow.fill = GradientTexture2D.FILL_RADIAL
		_glow.fill_from = Vector2(0.5, 0.5)
		_glow.fill_to = Vector2(1.0, 0.5)
		_glow.gradient = Gradient.new()
		_glow.gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
		_glow.gradient.offsets = PackedFloat32Array([0.0, 0.42, 0.62, 1.0])
		_glow.gradient.colors = PackedColorArray([Color(color, 0.95), Color(color, 0.75), Color(color, 0.24), Color(color, 0.0)])
		custom_minimum_size.y = 96.0
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.01, 0.014, 0.03))
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(color)
		for i in 50:
			draw_circle(Vector2(rng.randf() * size.x, rng.randf() * size.y), rng.randf_range(0.4, 1.1), Color(0.8, 0.88, 1.0, rng.randf_range(0.15, 0.6)))
		# Half below the edge, like a sunrise.
		var c := Vector2(size.x / 2.0, size.y + 26.0)
		var r := 62.0 * lerpf(1.0, star_size, 0.7)
		draw_texture_rect(_glow, Rect2(c - Vector2.ONE * r * 2.3, Vector2.ONE * r * 4.6), false)
		draw_circle(c, r, color, true, -1.0, true)
		for i in 14:
			draw_circle(c, r * (1.0 - i * 0.055), Color(1.0, 0.98, 0.92, 0.09), true, -1.0, true)


## Shares of a whole as one segmented bar: parts are [color, amount].
class _ShareBar:
	extends Control
	var parts: Array = []

	func _init() -> void:
		custom_minimum_size.y = 8.0
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var total := 0.0
		for p: Array in parts:
			total += p[1]
		var x := 0.0
		for p: Array in parts:
			var w: float = size.x * p[1] / maxf(total, 1.0)
			if w > 0.0:
				draw_rect(Rect2(x, 0, maxf(w - 2.0, 1.0), size.y), p[0])
			x += w


# --- Input --------------------------------------------------------------------

func _set_hover(id: String) -> void:
	_hover = id
	_canvas.mouse_default_cursor_shape = Control.CURSOR_ARROW if id.is_empty() else Control.CURSOR_POINTING_HAND
	if _engine != null:
		_update_hint()
		_build_card()


func _on_canvas_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var h := _system_at(event.position)
		if h != _hover:
			_set_hover(h)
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
			if _jumping() and id != _origin():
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
	var name: String = _engine.system_def(_hover).get("name", "")
	if _jumping():
		if name.is_empty():
			_hint.text = "Click a system to jump there. Right-click or Esc cancels."
		elif _hover == _origin():
			_hint.text = "%s: you are here." % name
		else:
			_hint.text = "Click to jump to %s: out beside its gate on turn %d." % [name,
					_engine.state.turn_number + _engine.jump_turns(_player, _origin(), _hover)]
	elif name.is_empty():
		_hint.text = "%d systems charted. Click one to open its map." % _info.size()
	else:
		_hint.text = "Click to open the map of %s." % name
