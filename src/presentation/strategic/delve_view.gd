class_name DelveView
extends Control
## Inside a delve (DelveRules): the shaft, two doors with their odds, the haul carried so far and the way
## out. The screen drives it: `show_state`, wait for `answered`, `play_step`, and at the end `show_end`.

signal answered(door: int)
signal continued

const SHAFT := preload("res://src/presentation/shaders/delve_shaft.gdshader")
const RELIC := preload("res://src/presentation/shaders/relic_art.gdshader")
const GOLD := Color(1.0, 0.86, 0.45)

## Plays a sound by FxLayer key; set by the screen.
var sound := Callable()

var _mat: ShaderMaterial
var _flash: ColorRect
var _stage: Control   # everything that changes from chamber to chamber
var _title: Label
var _line: Label
var _ladder: _Ladder
var _tint := Color.WHITE
var _travel := 0.0
var _waiting := false
var _keys := 0        # doors on offer
var _can_continue := false


func _init() -> void:
	visible = false
	mouse_filter = MOUSE_FILTER_STOP
	set_anchors_preset(PRESET_FULL_RECT)
	_mat = ShaderMaterial.new()
	_mat.shader = SHAFT
	var art := ColorRect.new()
	art.material = _mat
	art.mouse_filter = MOUSE_FILTER_IGNORE
	art.set_anchors_preset(PRESET_FULL_RECT)
	add_child(art)
	_title = UiKit.header("", 34, Color.WHITE)
	_line = UiKit.label("", 18, Palette.TEXT)
	for l: Label in [_title, _line]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("outline_size", 8)
		l.mouse_filter = MOUSE_FILTER_IGNORE
		add_child(l)
	UiKit.anchor(_title, 0, 0, 1, 0, 0, 44, 0, 92)
	UiKit.anchor(_line, 0, 0, 1, 0, 0, 96, 0, 126)
	_ladder = _Ladder.new()
	UiKit.anchor(_ladder, 0, 0.5, 0, 0.5, 34, -190, 290, 190)
	add_child(_ladder)
	_stage = Control.new()
	_stage.mouse_filter = MOUSE_FILTER_IGNORE
	_stage.set_anchors_preset(PRESET_FULL_RECT)
	add_child(_stage)
	_flash = ColorRect.new()
	_flash.color = Color(1, 1, 1, 0)
	_flash.mouse_filter = MOUSE_FILTER_IGNORE
	_flash.set_anchors_preset(PRESET_FULL_RECT)
	add_child(_flash)


func _process(_delta: float) -> void:
	if not visible:
		return
	_mat.set_shader_parameter("aspect", Vector2(maxf(size.x / maxf(size.y, 1.0), 0.1), 1.0))
	var m := (get_local_mouse_position() / size.max(Vector2.ONE) - Vector2(0.5, 0.5)).clamp(Vector2(-0.5, -0.5), Vector2(0.5, 0.5))
	var now := Time.get_ticks_msec() / 1000.0
	_mat.set_shader_parameter("sway", m + Vector2(sin(now * 0.4), cos(now * 0.31)) * 0.18)
	_mat.set_shader_parameter("travel", _travel + now * 0.02)


func _play(key: String) -> void:
	if sound.is_valid():
		sound.call(key)


func _clear() -> void:
	for c in _stage.get_children():
		_stage.remove_child(c)
		c.queue_free()


## The chamber the fleet stands in now: its doors, the haul and the way out.
func show_state(engine: GalaxyEngine) -> void:
	var d := engine.state.pending_delve
	var site := DelveRules.site(engine)
	var first := not visible
	_tint = Color(str(site["color"]))
	_mat.set_shader_parameter("motif", int(site["motif"]))
	_mat.set_shader_parameter("tint", _tint)
	var chambers := int(engine.data.delves["chambers"])
	var depth := int(d["depth"])
	_mat.set_shader_parameter("depth", float(depth) / chambers)
	_mat.set_shader_parameter("heart", 1.0 if depth >= chambers else 0.0)
	_mat.set_shader_parameter("alarm", 0.0)
	_mat.set_shader_parameter("hush", 0.0)
	_title.text = (str(site["name"]) if depth == 0 else str(site["chambers"][depth])).to_upper()
	_title.add_theme_color_override("font_color", _tint.lightened(0.55))
	_line.text = site["tagline"] if depth == 0 else site["enter"][depth]
	_ladder.names = site["chambers"]
	_ladder.depth = depth
	_ladder.color = _tint
	_ladder.visible = true
	_ladder.queue_redraw()
	_clear()

	var doors := HBoxContainer.new()
	doors.alignment = BoxContainer.ALIGNMENT_CENTER
	doors.add_theme_constant_override("separation", 56)
	doors.mouse_filter = MOUSE_FILTER_IGNORE
	UiKit.anchor(doors, 0, 0.5, 1, 0.5, 0, -270, 0, 130)
	_stage.add_child(doors)
	var held := DelveRules.haul_worth(engine)
	for i in d["doors"].size():
		var door := _Door.new()
		door.setup(engine, d["doors"][i], i, held > 0)
		door.pressed.connect(_answer.bind(i))
		doors.add_child(door)
		door.modulate.a = 0.0
		door.create_tween().tween_property(door, "modulate:a", 1.0, 0.35).set_delay((0.35 if first else 0.1) + 0.15 * i)

	_stage.add_child(_haul_bar(engine, d["haul"], depth))
	_keys = d["doors"].size()
	_waiting = true
	if first:
		_travel = 0.0
		visible = true
		modulate.a = 0.0
		create_tween().tween_property(self, "modulate:a", 1.0, 0.4)


## What is carried, tile by tile, and the button that makes it theirs.
func _haul_bar(engine: GalaxyEngine, haul: Array, depth: int) -> Control:
	var center := CenterContainer.new()
	center.mouse_filter = MOUSE_FILTER_IGNORE
	UiKit.anchor(center, 0, 1, 1, 1, 0, -210, 0, -24)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 10)
	box.mouse_filter = MOUSE_FILTER_IGNORE
	center.add_child(box)
	if depth > 0:
		var caption := UiKit.label("You are carrying", 13, Color(GOLD, 0.8))
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(caption)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)
	for i in haul.size():
		var tile := _tile(engine, haul[i])
		row.add_child(tile)
		if i == haul.size() - 1:
			tile.pivot_offset = Vector2(60, 30)
			tile.scale = Vector2.ONE * 1.5
			tile.modulate = Color(2.2, 2.0, 1.4)
			var tw := tile.create_tween().set_parallel()
			tw.tween_property(tile, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(tile, "modulate", Color.WHITE, 0.6)
	var leave := UiKit.button("Take it and leave" if depth > 0 else "Not today", _answer.bind(DelveRules.LEAVE))
	leave.size_flags_horizontal = SIZE_SHRINK_CENTER
	leave.custom_minimum_size = Vector2(260 if depth > 0 else 150, 46 if depth > 0 else 34)
	leave.add_theme_font_size_override("font_size", 18 if depth > 0 else 14)
	leave.tooltip_text = "Everything you carry is yours, and the way in closes behind you" if depth > 0 else "The place will still be here: fly in again any time"
	if depth > 0:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.32, 0.23, 0.05, 0.95)
		sb.border_color = GOLD
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(8)
		sb.shadow_color = Color(GOLD, 0.3)
		sb.shadow_size = 14
		leave.add_theme_stylebox_override("normal", sb)
		var over := sb.duplicate() as StyleBoxFlat
		over.bg_color = Color(0.5, 0.37, 0.09, 0.98)
		leave.add_theme_stylebox_override("hover", over)
	box.add_child(leave)
	return center


static func _tile(engine: GalaxyEngine, entry: Dictionary, lost := false) -> Control:
	var theme_def: Dictionary = engine.data.delves["themes"].get(entry["theme"], {"color": "#ffd070", "icon": "megaproject"})
	var color := Color(str(theme_def["color"]))
	var panel := UiKit.panel(Color(0.02, 0.025, 0.045, 0.88), Color(color if not lost else Palette.BAD, 0.75))
	panel.custom_minimum_size = Vector2(120, 56)
	var tip := PackedStringArray([entry["name"]])
	for k: String in entry["rewards"]:
		if engine.data.resources.has(k):
			tip.append("+%d %s" % [int(entry["rewards"][k]), DepositRules.resource_name(engine.data, k).to_lower()])
	panel.tooltip_text = "\n".join(tip)
	panel.add_child(reward_row(engine, entry["rewards"], 17, 34.0))
	if lost:
		panel.modulate = Color(1, 1, 1, 0.45)
	return panel


## Rewards as pictures and numbers.
static func reward_row(engine: GalaxyEngine, rewards: Dictionary, font_size: int, px: float, named := false) -> Control:
	var data := engine.data
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 7)
	row.mouse_filter = MOUSE_FILTER_IGNORE
	for k: String in rewards:
		if data.resources.has(k):
			row.add_child(UiKit.resource_pip(data, k, px * 0.42))
			row.add_child(UiKit.label("+%d%s" % [int(rewards[k]), " " + DepositRules.resource_name(data, k).to_lower() if named else ""], font_size, Color(str(data.resources[k]["color"])).lightened(0.3)))
		elif k == "ship":
			var me := engine.state.faction(engine.current_faction_id())
			row.add_child(UiKit.thumb(Thumbnails.unit(data, rewards[k], me.get("species", ""), Palette.team_color(me["team"]), Vector2i(220, 150)), Vector2(px * 2.4, px * 1.5)))
			row.add_child(UiKit.label(data.units[rewards[k]]["name"], font_size, Color.WHITE))
		elif k == "item":
			row.add_child(UiKit.glyph("weapon", Color("ff8a6a"), px * 0.7))
			row.add_child(UiKit.label(data.items[rewards[k]]["name"], font_size - 1, Color.WHITE))
		elif k == "intel":
			row.add_child(UiKit.glyph("sensor", Color("e8f0ff"), px * 0.6))
			row.add_child(UiKit.label("Charts", font_size, Color.WHITE))
	return row


func _answer(door: int) -> void:
	if not _waiting:
		return
	_waiting = false
	answered.emit(door)


## Through a door: held breath, then what happens. `d` is the state from before the step.
func play_step(engine: GalaxyEngine, d: Dictionary, e: Dictionary) -> void:
	var doors := _stage.get_child(0) as HBoxContainer
	for i in doors.get_child_count():
		var door := doors.get_child(i) as _Door
		door.active = false
		if i == int(e["door"]):
			door.open()
		else:
			door.create_tween().tween_property(door, "modulate:a", 0.0, 0.25)
	_stage.get_child(1).create_tween().tween_property(_stage.get_child(1), "modulate:a", 0.25, 0.3)
	_play("self")
	var risk := float(d["doors"][int(e["door"])]["risk"])
	var hold := lerpf(0.55, 1.5, clampf(risk * 1.8, 0.0, 1.0))  # the worse the odds, the longer the wait
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void: _mat.set_shader_parameter("hush", v), 0.0, 1.0, 0.3)
	tw.tween_interval(hold)
	await tw.finished
	_line.text = e["text"]
	if e["ok"]:
		_play("good")
		_mat.set_shader_parameter("hush", 0.0)
		_burst(Color(1.0, 0.92, 0.65, 0.65), 0.5)
		var on := create_tween().set_parallel()
		on.tween_property(self, "_travel", _travel + 2.4, 0.95).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		on.tween_property(doors, "modulate:a", 0.0, 0.35)
		await on.finished
	else:
		_play("explosion")
		_clear()
		_ladder.visible = false
		_burst(Color(1.0, 0.1, 0.02, 0.85), 0.9)
		var off := create_tween().set_parallel()
		off.tween_method(func(v: float) -> void: _mat.set_shader_parameter("alarm", v), 0.2, 1.0, 0.25)
		off.tween_method(func(v: float) -> void: _mat.set_shader_parameter("hush", v), 1.0, 0.0, 0.2)
		off.tween_property(self, "_travel", _travel - 3.2, 1.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		off.tween_method(_shake, 1.0, 0.0, 1.3)
		await off.finished
		position = Vector2.ZERO


func _shake(v: float) -> void:
	position = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * 16.0 * v


func _burst(color: Color, seconds: float) -> void:
	_flash.color = color
	create_tween().tween_property(_flash, "color:a", 0.0, seconds)


## How it ended (DELVE_ENDED): out with the haul, out with nothing, or up with a relic. Waits for a click.
func show_end(engine: GalaxyEngine, e: Dictionary) -> void:
	_clear()
	_ladder.visible = false
	_waiting = false
	var site: Dictionary = engine.data.delves["sites"][e["site"]]
	var center := CenterContainer.new()
	center.mouse_filter = MOUSE_FILTER_IGNORE
	UiKit.anchor(center, 0, 0, 1, 1, 0, 140, 0, -20)
	_stage.add_child(center)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 18)
	center.add_child(box)
	var row := HFlowContainer.new()
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.custom_minimum_size.x = 760
	row.add_theme_constant_override("h_separation", 10)
	row.add_theme_constant_override("v_separation", 10)
	var lost: bool = e["outcome"] == "lost"
	for h: Dictionary in e["haul"]:
		row.add_child(_tile(engine, h, lost))
	match e["outcome"]:
		"lost":
			_title.text = "%s KEEPS IT" % str(site["name"]).to_upper()
			_title.add_theme_color_override("font_color", Color(1.0, 0.5, 0.42))
			var hurt := UiKit.label("Your ships break free with %d%% of their hull gone%s" % [roundi(float(e["rewards"]["damage"]) * 100.0),
					". Something has followed them out." if e["rewards"].get("ambush", false) else "."], 17, Color(1.0, 0.72, 0.66))
			hurt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(hurt)
		"heart":
			_play("fanfare")
			_mat.set_shader_parameter("heart", 1.0)
			_title.text = str(site["chambers"][site["chambers"].size() - 1]).to_upper()
			_title.add_theme_color_override("font_color", GOLD)
			_burst(Color(1.0, 0.95, 0.8, 1.0), 1.2)
			if not str(e["relic"]).is_empty():
				box.add_child(relic_card(engine, e["relic"]))
		_:
			_play("good")
			_title.text = "OUT, WITH ALL OF IT"
			_title.add_theme_color_override("font_color", GOLD)
			_line.text = "The way in closes behind you."
	if not (e["haul"] as Array).is_empty():
		box.add_child(row)
	var ok := UiKit.button("Back to the fleet", _continue)
	ok.custom_minimum_size = Vector2(200, 42)
	ok.size_flags_horizontal = SIZE_SHRINK_CENTER
	box.add_child(ok)
	_can_continue = true
	await continued


func _continue() -> void:
	if _can_continue:
		_can_continue = false
		continued.emit()


func close() -> void:
	_waiting = false
	_can_continue = false
	if visible:
		var tw := create_tween()
		tw.tween_property(self, "modulate:a", 0.0, 0.25)
		await tw.finished
	visible = false
	_clear()


## A relic in its case: the thing itself, its name, what it does.
static func relic_card(engine: GalaxyEngine, id: String, art_px := 250.0) -> Control:
	var relic: Dictionary = engine.data.delves["relics"][id]
	var color := Color(str(relic["color"]))
	var big := art_px > 160.0
	var panel := UiKit.panel(Color(0.03, 0.03, 0.05, 0.96), color, 3 if big else 2)
	panel.size_flags_horizontal = SIZE_SHRINK_CENTER
	panel.mouse_filter = MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8 if big else 4)
	panel.add_child(box)
	var mat := ShaderMaterial.new()
	mat.shader = RELIC
	mat.set_shader_parameter("tint", color)
	mat.set_shader_parameter("seed", float(hash(id) % 997) / 100.0)
	mat.set_shader_parameter("aspect", Vector2(1.35 if big else 1.6, 1.0))
	var art := ColorRect.new()
	art.material = mat
	art.custom_minimum_size = Vector2(art_px * (1.35 if big else 1.6), art_px)
	art.mouse_filter = MOUSE_FILTER_IGNORE
	box.add_child(art)
	var title: Label = UiKit.header(str(relic["name"]).to_upper(), 20, color.lightened(0.4)) if big else UiKit.label(relic["name"], 13, color.lightened(0.4))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	if not big:
		panel.tooltip_text = "%s\n“%s”" % [relic["text"], relic["flavor"]]
		return panel
	for part: Array in [[relic["text"], 17, Palette.TEXT], ["“%s”" % relic["flavor"], 13, Palette.TEXT_DIM]]:
		var l := UiKit.label(part[0], part[1], part[2])
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = art.custom_minimum_size.x
		box.add_child(l)
	return panel


## 1, 2: the doors. 3: leave. Enter or Space: on, once it is over.
func key(event: InputEventKey) -> void:
	if _can_continue and event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_ESCAPE]:
		_continue()
	elif _waiting and event.keycode >= KEY_1 and event.keycode < KEY_1 + _keys:
		_answer(event.keycode - KEY_1)
	elif _waiting and event.keycode == KEY_3:
		_answer(DelveRules.LEAVE)


## How far down: a node per chamber, the light growing towards the last.
class _Ladder extends Control:
	var names: Array = []
	var depth := 0
	var color := Color.WHITE
	var _t := 0.0

	func _init() -> void:
		mouse_filter = MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		_t += delta
		queue_redraw()

	func _draw() -> void:
		if names.is_empty():
			return
		var font := GameTheme.body_font(600)
		var step := size.y / names.size()
		for i in names.size():
			var at := Vector2(18, step * (i + 0.5))
			var last := i == names.size() - 1
			if i > 0:
				draw_line(Vector2(18, step * (i - 0.5) + 13), at - Vector2(0, 13), Color(color, 0.75 if i <= depth else 0.25), 2.0, true)
			var here := i == depth
			var c := DelveView.GOLD if last else color
			if i < depth:
				draw_circle(at, 8.0, Color(c, 0.85))
				draw_polyline(PackedVector2Array([at + Vector2(-4, 0), at + Vector2(-1, 3), at + Vector2(4, -3)]), Color.BLACK, 2.0, true)
			else:
				draw_circle(at, 9.0, Color(0, 0, 0, 0.6))
				draw_arc(at, 9.0 + (1.5 * sin(_t * 4.0) if here else 0.0), 0, TAU, 32, Color(c, 1.0 if here else (0.75 if last else 0.4)), 2.5 if here else 1.5, true)
				if here:
					draw_circle(at, 4.0, c.lightened(0.4))
				elif last:
					for k in 4:
						var d := Vector2.from_angle(k * PI / 2.0 + _t * 0.4)
						draw_line(at + d * 12.0, at + d * 17.0, Color(c, 0.8), 1.5, true)
			var text: String = names[i] if i <= depth or last else "?"
			draw_string_outline(font, at + Vector2(26, 5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15 if here else 13, 5, Color(0, 0, 0, 0.8))
			draw_string(font, at + Vector2(26, 5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15 if here else 13,
					Color.WHITE if here else Color(c.lightened(0.3), 0.9 if i < depth or last else 0.5))


## One door: light leaking round its edges in the colour of what is behind it, its name and prize, and the
## odds as a ring.
class _Door extends Control:
	signal pressed

	const SIZE := Vector2(300, 392)

	var active := true
	var _color := Color.WHITE
	var _risk := 0.0
	var _bold := false
	var _heart := false
	var _number := 1
	var _gap := 0.0
	var _hover := 0.0
	var _t := 0.0

	func _init() -> void:
		custom_minimum_size = SIZE
		mouse_filter = MOUSE_FILTER_STOP
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
		pivot_offset = SIZE / 2.0

	func setup(engine: GalaxyEngine, door: Dictionary, index: int, holding: bool) -> void:
		_heart = door.has("relic") or door["theme"] == "heart"
		var def: Dictionary = engine.data.delves["themes"].get(door["theme"], {"color": "#ffd070", "icon": "megaproject"})
		_color = Color(str(engine.data.delves["relics"][door["relic"]]["color"])) if door.has("relic") else Color(str(def["color"]))
		_risk = float(door["risk"])
		_bold = door["bold"]
		_number = index + 1
		var col := VBoxContainer.new()
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_theme_constant_override("separation", 8)
		col.mouse_filter = MOUSE_FILTER_IGNORE
		UiKit.anchor(col, 0, 0, 1, 0, 22, 62, -22, 250)
		add_child(col)
		var icon := {"ship": "ship", "weapon": "weapon", "eye": "sensor", "volatiles": "industry", "rare_elements": "industry", "exotic_matter": "science"}
		var kind: String = icon.get(def["icon"], def["icon"])
		if door["rewards"].has("ship"):
			var me := engine.state.faction(engine.current_faction_id())
			var pic := UiKit.thumb(Thumbnails.unit(engine.data, door["rewards"]["ship"], me.get("species", ""), Palette.team_color(me["team"]), Vector2i(220, 150)), Vector2(170, 104))
			pic.size_flags_horizontal = SIZE_SHRINK_CENTER
			col.add_child(pic)
		else:
			var glyph := UiKit.glyph(kind, _color.lightened(0.25), 74.0)
			glyph.size_flags_horizontal = SIZE_SHRINK_CENTER
			col.add_child(glyph)
		var name_label := UiKit.label("The last door" if _heart else str(door["name"]), 19, Color.WHITE)
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(name_label)
		if door.has("relic"):
			var l := UiKit.label("A relic. One of a kind.", 16, _color.lightened(0.3))
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(l)
		elif door["rewards"].has("ship"):
			var l := UiKit.label("A %s" % engine.data.units[door["rewards"]["ship"]]["name"], 19, _color.lightened(0.35))
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			col.add_child(l)
		else:
			col.add_child(DelveView.reward_row(engine, door["rewards"], 19 if (door["rewards"] as Dictionary).size() == 1 else 16, 38.0, true))
		tooltip_text = "%d in 100 that it goes wrong%s" % [roundi(_risk * 100.0), ": you lose everything you carry, and the ships are hurt" if holding else ", and the ships are hurt"]
		for c in col.get_children():
			if c is Control:
				(c as Control).mouse_filter = MOUSE_FILTER_IGNORE

	func open() -> void:
		create_tween().tween_property(self, "_gap", 1.0, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	func _process(delta: float) -> void:
		_t += delta
		var over := active and get_global_rect().has_point(get_global_mouse_position())
		_hover = move_toward(_hover, 1.0 if over else 0.0, delta * 5.0)
		scale = Vector2.ONE * (1.0 + 0.04 * smoothstep(0.0, 1.0, _hover) + 0.1 * _gap)
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if active and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			accept_event()
			pressed.emit()

	func _arch(grow: float) -> PackedVector2Array:
		var pts := PackedVector2Array()
		var w := SIZE.x / 2.0 - 14.0 + grow
		var c := Vector2(SIZE.x / 2.0, 120.0)
		pts.append(Vector2(c.x - w, SIZE.y - 14.0 + grow))
		for i in 25:
			var a := PI + PI * i / 24.0
			pts.append(c + Vector2(cos(a) * w, sin(a) * (108.0 + grow)))
		pts.append(Vector2(c.x + w, SIZE.y - 14.0 + grow))
		return pts

	func _draw() -> void:
		var leak := 0.55 + 0.45 * _hover + 0.12 * sin(_t * 2.3 + _number)
		for i in 5:
			var glow := _arch(3.0 + i * 4.0)
			glow.append(glow[0])
			draw_polyline(glow, Color(_color, 0.22 * leak * (1.0 - i / 5.0)), 5.0, true)
		draw_colored_polygon(_arch(0.0), Color(0.018, 0.022, 0.038, 0.9))
		# Light pours in as it opens.
		var warm := _color.lerp(Color(1, 0.96, 0.85), 0.35)
		if _gap > 0.0 or _hover > 0.0:
			var wide := lerpf(3.0 * _hover, SIZE.x * 0.42, _gap)
			var mid := SIZE.x / 2.0
			for i in 6:
				var k := wide * (1.0 - i / 6.0)
				draw_rect(Rect2(mid - k, 26.0 + absf(k) * 0.3, k * 2.0, SIZE.y - 44.0 - absf(k) * 0.3), Color(warm, 0.05 * _hover + 0.16 * _gap))
		# Two leaves and their ribs.
		for side: float in [-1.0, 1.0]:
			for i in 3:
				var x := SIZE.x / 2.0 + side * (24.0 + i * 38.0 + 60.0 * _gap)
				if absf(x - SIZE.x / 2.0) < SIZE.x / 2.0 - 18.0:
					draw_line(Vector2(x, 34.0 + i * 16.0), Vector2(x, SIZE.y - 20.0), Color(_color, 0.07), 2.0, true)
		draw_line(Vector2(SIZE.x / 2.0, 14.0), Vector2(SIZE.x / 2.0, 54.0), Color(_color, 0.35 * leak), 2.0, true)
		var edge := _arch(0.0)
		edge.append(edge[0])
		draw_polyline(edge, Color(_color, 0.75 + 0.25 * _hover), 2.5, true)
		_draw_odds()

	## The odds: a ring filled by the risk, green through amber to red.
	func _draw_odds() -> void:
		var c := Vector2(SIZE.x / 2.0, SIZE.y - 78.0)
		var hue := Color("63d471").lerp(Color("ffc24a"), clampf(_risk / 0.25, 0.0, 1.0)).lerp(Color("ff4a38"), clampf((_risk - 0.22) / 0.25, 0.0, 1.0))
		var r := 38.0
		draw_circle(c, r + 7.0, Color(0, 0, 0, 0.55))
		draw_arc(c, r, 0, TAU, 64, Color(1, 1, 1, 0.13), 8.0, true)
		draw_arc(c, r, -PI / 2.0, -PI / 2.0 + TAU * maxf(_risk, 0.01), 64, hue, 8.0, true)
		var bold := GameTheme.body_font(700)
		var font := GameTheme.body_font(500)
		draw_string(bold, c + Vector2(-r, 6), "%d%%" % roundi(_risk * 100.0), HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, 21, hue.lightened(0.35))
		draw_string(font, c + Vector2(-r, 20), "risk", HORIZONTAL_ALIGNMENT_CENTER, r * 2.0, 11, Color(1, 1, 1, 0.6))
		draw_string(bold, Vector2(26, SIZE.y - 28), "BOLD" if _bold else "CAREFUL", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(hue, 0.9))
		draw_string(font, Vector2(SIZE.x - 66, SIZE.y - 28), "key %d" % _number, HORIZONTAL_ALIGNMENT_RIGHT, 40, 12, Color(1, 1, 1, 0.4))
