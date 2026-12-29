class_name LegacyCard
extends Control
## One legacy card (RenownRules): living art in the family's colour, a frame in the rarity's, name, effect
## and a line of flavour. Starts face down if asked and turns over (`flip`). Emits `picked` when clicked.

signal picked(legacy_id: String)

const SIZE := Vector2(268, 412)
const FAMILIES := ["commerce", "industry", "science", "growth", "war", "frontier"]
const ART := preload("res://src/presentation/shaders/legacy_art.gdshader")

var legacy_id := ""
var clickable := true

var _rarity := Color.WHITE
var _rank := 0
var _front: Control
var _back: Control
var _art: ShaderMaterial
var _hover := 0.0
var _face_up := true
var _time := 0.0


func _init() -> void:
	custom_minimum_size = SIZE
	size = SIZE
	pivot_offset = SIZE / 2.0
	mouse_filter = MOUSE_FILTER_STOP
	mouse_default_cursor_shape = CURSOR_POINTING_HAND


func setup(engine: GalaxyEngine, id: String, level: int, face_up := true) -> void:
	legacy_id = id
	var data := engine.data
	var card: Dictionary = data.renown["legacies"][id]
	var rarity: Dictionary = data.renown["rarity"][card["rarity"]]
	var family: Dictionary = data.renown["families"][card["family"]]
	var tint := Color(str(family["color"]))
	_rarity = Color(str(rarity["color"]))
	_rank = ["common", "rare", "epic"].find(card["rarity"])
	_front = _face(Color(0.035, 0.05, 0.09, 0.98))
	add_child(_front)
	var ship := ""
	for fx: Dictionary in card.get("now", []):
		if fx["type"] == "free_ship":
			ship = fx["unit"]
	_art = ShaderMaterial.new()
	_art.shader = ART
	_art.set_shader_parameter("family", FAMILIES.find(card["family"]))
	_art.set_shader_parameter("tint", tint)
	_art.set_shader_parameter("seed", float(hash(id) % 997) / 100.0)
	_art.set_shader_parameter("rank", float(_rank))
	_art.set_shader_parameter("dim", 0.0 if ship.is_empty() else 1.0)
	var art := ColorRect.new()
	art.material = _art
	art.mouse_filter = MOUSE_FILTER_IGNORE
	UiKit.anchor(art, 0, 0, 1, 0, 7, 7, -7, 203)
	_front.add_child(art)
	if not ship.is_empty():
		var me := engine.state.faction(engine.current_faction_id())
		var pic := UiKit.thumb(Thumbnails.unit(data, ship, me.get("species", ""), Palette.team_color(me["team"]), Vector2i(220, 150)), Vector2(220, 150))
		UiKit.anchor(pic, 0, 0, 1, 0, 24, 28, -24, 182)
		_front.add_child(pic)
	var title := UiKit.header(str(card["name"]).to_upper(), 16, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiKit.anchor(title, 0, 0, 1, 0, 14, 210, -14, 254)
	_front.add_child(title)
	var text := UiKit.label(RenownRules.text(engine, id, level), 16, Palette.TEXT)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiKit.anchor(text, 0, 0, 1, 0, 18, 258, -18, 322)
	_front.add_child(text)
	var flavor := UiKit.label("“%s”" % card["flavor"], 12, Palette.TEXT_DIM)
	flavor.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	flavor.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	flavor.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UiKit.anchor(flavor, 0, 0, 1, 0, 20, 326, -20, 372)
	_front.add_child(flavor)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 6)
	foot.mouse_filter = MOUSE_FILTER_IGNORE
	foot.add_child(UiKit.glyph(family["icon"], tint, 16.0))
	foot.add_child(UiKit.label(family["name"], 12, tint))
	foot.add_child(UiKit.label("·", 12, Palette.TEXT_DIM))
	foot.add_child(UiKit.label(rarity["name"], 12, _rarity))
	UiKit.anchor(foot, 0, 0, 1, 0, 14, 378, -14, 402)
	_front.add_child(foot)
	_ignore_mouse(_front)
	_back = _face(Color(0.05, 0.07, 0.13, 1.0))
	_back.draw.connect(_draw_back)
	add_child(_back)
	_face_up = face_up
	_front.visible = face_up
	_back.visible = not face_up


func _face(bg: Color) -> Panel:
	var p := Panel.new()
	p.mouse_filter = MOUSE_FILTER_IGNORE
	p.set_anchors_preset(PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = _rarity
	sb.set_border_width_all(2 + _rank)
	sb.set_corner_radius_all(10)
	sb.shadow_color = Color(_rarity, 0.16 + 0.12 * _rank)
	sb.shadow_size = 10 + 8 * _rank
	p.add_theme_stylebox_override("panel", sb)
	return p


static func _ignore_mouse(node: Node) -> void:
	for c in node.get_children():
		if c is Control:
			(c as Control).mouse_filter = MOUSE_FILTER_IGNORE
		_ignore_mouse(c)


## The back of the card: a star chart of rings in the rarity's colour (it gives the rarity away a moment early).
func _draw_back() -> void:
	var c := SIZE / 2.0
	for i in 4:
		_back.draw_arc(c, 34.0 + i * 26.0, i * 0.7, i * 0.7 + TAU * 0.8, 64, Color(_rarity, 0.6 - i * 0.12), 1.5, true)
	for i in 8:
		var d := Vector2.from_angle(i * TAU / 8.0 + 0.2)
		_back.draw_line(c + d * 16.0, c + d * (112.0 if i % 2 == 0 else 60.0), Color(_rarity, 0.45), 1.5, true)
	_back.draw_circle(c, 9.0, _rarity.lightened(0.4))


## Turns the card over after `delay` seconds.
func flip(delay: float) -> void:
	var tw := create_tween()
	tw.tween_interval(delay)
	tw.tween_property(self, "scale:x", 0.02, 0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		_face_up = true
		_front.visible = true
		_back.visible = false)
	tw.tween_property(self, "scale:x", 1.0, 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _process(delta: float) -> void:
	_time += delta
	if not _face_up or not clickable:
		return
	var over := get_global_rect().has_point(get_global_mouse_position()) and is_visible_in_tree()
	_hover = move_toward(_hover, 1.0 if over else 0.0, delta * 5.0)
	if scale.x > 0.98:
		scale = Vector2.ONE * (1.0 + 0.045 * smoothstep(0.0, 1.0, _hover))
		z_index = 1 if over else 0
	_art.set_shader_parameter("power", _hover)


func _gui_input(event: InputEvent) -> void:
	if clickable and _face_up and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		picked.emit(legacy_id)
