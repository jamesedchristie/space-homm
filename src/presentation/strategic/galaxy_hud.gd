class_name GalaxyHud
extends Control
## Galaxy UI: turn bar (top), selection info + log (right), hint line (bottom)
## and a modal dialog for battles and reports. Emits signals only.

signal end_turn_pressed
## The main turn button: the next fleet or idle colony while something waits, else end the turn.
signal main_action_pressed
signal research_pressed
signal heroes_pressed
signal empire_pressed
signal menu_pressed
signal settings_closed
## Emitted when the player clicks one of the dialog's buttons.
signal dialog_choice(choice_id: String)
## A button on the selection card was pressed.
signal card_action(id: String)
## The Galaxy button (sector campaigns).
signal galaxy_pressed
## A star system's tab over the map was clicked.
signal system_tab_pressed(system_id: String)
signal renown_pressed

const TOP_H := 44.0
const BOTTOM_H := 36.0
const RIGHT_W := 300.0
const INFO_H := 300.0
const MINIMAP_H := 170.0

var _turn_label: Label
var _faction_label: Label
## Resource id -> {"value": Label, "delta": Label, "panel": Control}.
var _chips: Dictionary = {}
var _chip_row: HBoxContainer
var _research_button: Button
var _research_bar: SelectionCard._Bar
var _attention: VBoxContainer
var _attention_key := "-"
var _system_tabs: HBoxContainer
var _system_tabs_key := "-"
var _end_turn_button: Button  # the small "end it anyway" button, shown while something still waits
var _main_button: Button
var _turn_state := ""
var _pulse: Tween
var _card: SelectionCard
var _card_key := ""
var _log: RichTextLabel
var _hint: Label
var _keys: HBoxContainer
var _keys_shown: Array = []
var _dialog: DialogPanel
## Hero management overlay (shown by the galaxy screen).
var roster: HeroRoster
## Colonies / research / diplomacy overlay.
var empire: EmpirePanel
## A star system up close: bodies and building.
var system_view: SystemView
## Technology tree overlay.
var tech_tree: TechTreeView
## Whole-sector overview, bottom right.
var minimap: GalaxyMinimap
## Full-screen conversation with another faction's leader.
var diplomacy: DiplomacyScreen
var sector_map: SectorMapView
## The renown overlay: legacy cards to choose, or the ones held.
var legacy: LegacyView
## Inside a delve: doors, odds and the haul.
var delve: DelveView
## What finishes in the next few turns, along the bottom of the map.
var horizon: HorizonStrip
var toasts: ToastStack
## Warbands on their way, under the system tabs.
var incoming: IncomingPanel
var _alert: ColorRect
var _alert_level := 0.0
var _renown: RenownBadge
var _galaxy_button: Button


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	theme = GameTheme.get_theme()
	_build()


func _process(_delta: float) -> void:
	# The attention list steps aside for any overlay or dialog.
	var covered := empire.visible or roster.visible or system_view.visible or tech_tree.visible or sector_map.visible \
			or diplomacy.visible or is_dialog_open() or is_settings_open() or legacy.visible or delve.visible
	_attention.visible = _attention.get_child_count() > 0 and not covered
	horizon.visible = not covered
	toasts.visible = not covered
	incoming.visible = not covered
	var level := move_toward(float(_alert.get_meta("shown", 0.0)), 0.0 if system_view.visible else _alert_level, _delta * 1.5)
	_alert.set_meta("shown", level)
	_alert.visible = level > 0.001
	(_alert.material as ShaderMaterial).set_shader_parameter("strength", level)
	_system_tabs.visible = _system_tabs.get_child_count() > 0 and not covered


func map_area() -> Rect2:
	var s := get_viewport_rect().size
	return Rect2(Vector2(0, TOP_H), Vector2(s.x - RIGHT_W, s.y - TOP_H - BOTTOM_H))


func set_turn(turn: int, faction_name: String, color: Color) -> void:
	_turn_label.text = "Turn %d" % turn
	_faction_label.text = faction_name
	_faction_label.add_theme_color_override("font_color", color)


## The campaign objective, shown as the turn counter's tooltip.
func set_objective(text: String) -> void:
	_turn_label.tooltip_text = text
	_turn_label.mouse_filter = Control.MOUSE_FILTER_STOP


## One chip per resource in the top bar: a coloured pip, the stockpile and the
## per-turn change, with a breakdown as the tooltip. Chips are created on
## first use and keep their order. Strategic resources (`diamond`) get a diamond pip
## and a compact chip; `shown` false hides a chip (a strategic resource you neither
## have nor produce).
func set_resource_chip(id: String, color: Color, value: int, delta: int, tooltip: String, diamond := false,
		shown := true) -> void:
	if not _chips.has(id):
		var chip := UiKit.panel(Color(0.06, 0.08, 0.13, 0.9), Color(color, 0.45))
		chip.mouse_filter = Control.MOUSE_FILTER_STOP
		var box := HBoxContainer.new()
		box.add_theme_constant_override("separation", 4 if diamond else 5)
		chip.add_child(box)
		var pip := Pip.new()
		pip.color = color
		pip.diamond = diamond
		pip.custom_minimum_size = Vector2(11, 11) if diamond else Vector2(10, 10)
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.add_child(pip)
		var value_label := UiKit.label("", 13 if diamond else 14, Palette.TEXT)
		box.add_child(value_label)
		var delta_label := UiKit.label("", 11 if diamond else 12, Palette.TEXT_DIM)
		delta_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.add_child(delta_label)
		_chip_row.add_child(chip)
		_chips[id] = {"value": value_label, "delta": delta_label, "panel": chip}
	var c: Dictionary = _chips[id]
	_roll(c, value)
	var dl: Label = c["delta"]
	dl.text = "%+d" % delta
	dl.add_theme_color_override("font_color", Palette.BAD if delta < 0 else (Palette.GOOD.darkened(0.15) if delta > 0 else Palette.TEXT_DIM))
	(c["panel"] as Control).tooltip_text = tooltip
	(c["panel"] as Control).visible = shown


## Counts a chip's number up (or down) to its new value, lighting it up on the way.
func _roll(c: Dictionary, value: int) -> void:
	var label: Label = c["value"]
	var from := int(c.get("shown", value))
	if from == value and c.has("shown"):
		return
	c["shown"] = value
	if c.has("tween"):
		(c["tween"] as Tween).kill()
	label.modulate = Color.WHITE
	if from == value or not is_inside_tree():
		label.text = str(value)
		return
	label.custom_minimum_size.x = maxf(label.size.x, 0.0)  # no jitter while the digits run
	label.modulate = Color(0.6, 1.9, 0.8) if value > from else Color(2.0, 0.8, 0.6)
	var tw := create_tween().set_parallel()
	tw.tween_method(func(v: float) -> void: label.text = str(roundi(v)), float(from), float(value), 0.55).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(label, "modulate", Color.WHITE, 0.9)
	tw.chain().tween_callback(func() -> void: label.custom_minimum_size.x = 0.0)
	c["tween"] = tw


## Red alert at the screen's edges: 0 none .. 1 raiders at the door.
func set_alert(level: float) -> void:
	_alert_level = level


## Sweeps a big announcement across the map; await it.
func alarm(title: String, text: String, color: Color, stay := 1.9) -> void:
	var banner := AlarmBanner.new(title, text, color, stay)
	add_child(banner)
	await banner.finished


## The renown meter beside the turn number: its level, how far to the next, and whether a legacy waits.
func set_renown(level: int, points: int, needed: int, waiting: bool, shown := true) -> void:
	_renown.visible = shown
	_renown.set_state(level, float(points) / maxf(needed, 1.0), waiting)
	_renown.tooltip_text = "A legacy is waiting to be chosen (L)" if waiting else "Renown %d: %d of %d to the next legacy (L)" % [level, points, needed]


## Civ-style "needs your attention" list at the top left of the map: each
## item is {"text", "color", "action": Callable}. Empty hides it.
func set_attention(items: Array[Dictionary]) -> void:
	var texts := PackedStringArray()
	for item in items:
		texts.append(item["text"])
	var key := "|".join(texts)
	if key == _attention_key:
		return  # unchanged (refresh runs on every hover)
	_attention_key = key
	for c in _attention.get_children():
		c.queue_free()
	for item in items:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.text = item["text"]
		b.tooltip_text = item.get("tooltip", item["text"])  # clipped text: hover for all of it
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.custom_minimum_size = Vector2(250, 26)
		b.add_theme_font_size_override("font_size", 12)
		var color: Color = item.get("color", Palette.ACTIVE)
		b.add_theme_color_override("font_color", color)
		b.add_theme_color_override("font_hover_color", color.lightened(0.3))
		for state_name in ["normal", "hover", "pressed"]:
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.03, 0.05, 0.09, 0.88) if state_name == "normal" else Color(0.07, 0.1, 0.16, 0.95)
			sb.border_color = Color(color, 0.7)
			sb.border_width_left = 3
			sb.set_corner_radius_all(4)
			sb.content_margin_left = 10
			sb.content_margin_right = 8
			b.add_theme_stylebox_override(state_name, sb)
		var action: Callable = item["action"]
		b.pressed.connect(action)
		_attention.add_child(b)


## The star systems you're in, as tabs over the map: each {"id", "name", "color" (its star),
## "current", "waiting" (a fleet there needs orders), "inbound" (turns until a fleet of yours
## arrives, 0 = none), "tooltip"}. Empty hides them.
func set_system_tabs(tabs: Array[Dictionary]) -> void:
	var key := str(tabs)
	if key == _system_tabs_key:
		return
	_system_tabs_key = key
	for c in _system_tabs.get_children():
		_system_tabs.remove_child(c)
		c.queue_free()
	for tab in tabs:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.text = tab["name"]
		b.icon = _star_dot()
		b.tooltip_text = tab["tooltip"]
		b.add_theme_font_size_override("font_size", 13)
		b.add_theme_constant_override("h_separation", 6)
		var current: bool = tab["current"]
		var text_color := Color.WHITE if current else Palette.TEXT_DIM
		for state in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(state, Color.WHITE if state != "font_color" else text_color)
		for state in ["icon_normal_color", "icon_hover_color", "icon_pressed_color"]:
			b.add_theme_color_override(state, tab["color"])
		for state in ["normal", "hover", "pressed"]:
			var box := StyleBoxFlat.new()
			box.bg_color = Color(0.09, 0.17, 0.3, 0.92) if current else Color(0.03, 0.05, 0.09, 0.8 if state == "normal" else 0.95)
			box.border_color = Palette.PANEL_BORDER
			box.border_width_bottom = 2 if current else 0
			box.border_color = Palette.SHIELDS if current else Palette.PANEL_BORDER
			box.set_corner_radius_all(4)
			box.set_content_margin_all(4)
			box.content_margin_left = 10
			box.content_margin_right = 10
			b.add_theme_stylebox_override(state, box)
		if int(tab["inbound"]) > 0:
			b.text += "  → %d" % int(tab["inbound"])
		if tab["waiting"]:
			b.text += "  •"
		b.pressed.connect(func() -> void: system_tab_pressed.emit(tab["id"]))
		_system_tabs.add_child(b)


static var _dot: Texture2D

## A small white disc, tinted per star.
static func _star_dot() -> Texture2D:
	if _dot == null:
		var g := GradientTexture2D.new()
		g.width = 12
		g.height = 12
		g.fill = GradientTexture2D.FILL_RADIAL
		g.fill_from = Vector2(0.5, 0.5)
		g.fill_to = Vector2(1.0, 0.5)
		g.gradient = Gradient.new()
		g.gradient.offsets = PackedFloat32Array([0.0, 0.75, 1.0])
		g.gradient.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
		_dot = g
	return _dot


## The research chip: what's being researched (or a prompt to choose).
## Clicking it opens the tech tree.
func set_research_chip(text: String, color: Color, tooltip: String, needs_choice: bool, progress: float = -1.0) -> void:
	_research_button.text = text
	_research_bar.visible = progress >= 0.0
	_research_bar.frac = clampf(progress, 0.0, 1.0)
	_research_bar.queue_redraw()
	_research_button.tooltip_text = tooltip
	_research_button.add_theme_color_override("font_color", Palette.ACTIVE if needs_choice else color)
	_research_button.add_theme_color_override("font_hover_color", Palette.ACTIVE if needs_choice else color.lightened(0.3))


## Shows the Galaxy button (sector campaigns only).
func set_sector(on: bool) -> void:
	_galaxy_button.visible = on


## The main turn button, Civ style: "Fleet needs orders (n)" while fleets wait (hollow, blue),
## "Choose production (n)" while colonies build nothing (hollow, amber), and a lit, gently pulsing
## "End Turn" once nothing is waiting. The small End Turn beside it ends the turn anyway.
func set_turn_state(fleets: int, colonies: int, enabled: bool) -> void:
	var state := "fleets" if fleets > 0 else ("colonies" if colonies > 0 else "end")
	_main_button.disabled = not enabled
	_end_turn_button.disabled = not enabled
	_end_turn_button.visible = state != "end"
	match state:
		"fleets":
			_main_button.text = "Fleet needs orders (%d)" % fleets if fleets > 1 else "Fleet needs orders"
			_main_button.tooltip_text = "Go to the next fleet waiting for orders (Space / Tab). Z leaves the selected fleet be this turn.%s" \
					% ("\n%d colonies are also building nothing." % colonies if colonies > 0 else "")
		"colonies":
			_main_button.text = "Choose production (%d)" % colonies if colonies > 1 else "Choose production"
			_main_button.tooltip_text = "Open the next colony that is building nothing (Space)."
		_:
			_main_button.text = "End Turn"
			_main_button.tooltip_text = "Nothing is waiting for you: end the turn (Space)."
	if state == _turn_state and (_pulse != null) == (state == "end" and enabled):
		return
	_turn_state = state
	var colors := {"fleets": Color(0.45, 0.75, 1.0), "colonies": Palette.ACTIVE, "end": Color(0.85, 0.62, 0.12)}
	var c: Color = colors[state]
	for state_name in ["normal", "hover", "pressed"]:
		var sb: StyleBoxFlat
		if state == "end":
			sb = _flat_style(c if state_name == "normal" else Color(1.0, 0.75, 0.2, 1.0))
		else:
			# Hollow: something still needs you before the turn is done.
			sb = _flat_style(Color(c, 0.12 if state_name == "normal" else 0.25))
			sb.border_color = c
			sb.set_border_width_all(2)
		sb.set_corner_radius_all(4)
		_main_button.add_theme_stylebox_override(state_name, sb)
	var dark := Color(0.08, 0.06, 0.02)
	_main_button.add_theme_color_override("font_color", dark if state == "end" else c)
	_main_button.add_theme_color_override("font_hover_color", dark if state == "end" else c.lightened(0.3))
	if _pulse != null:
		_pulse.kill()
		_pulse = null
	_main_button.modulate = Color.WHITE
	if state == "end" and enabled:
		_pulse = create_tween().set_loops()
		_pulse.tween_property(_main_button, "modulate", Color(1.25, 1.25, 1.25), 0.8).set_trans(Tween.TRANS_SINE)
		_pulse.tween_property(_main_button, "modulate", Color.WHITE, 0.8).set_trans(Tween.TRANS_SINE)


## Shows a SelectionCard dictionary (rebuilt only when it changes: the screen refreshes often).
func show_card(card: Dictionary) -> void:
	var key := var_to_str(card)
	if key == _card_key:
		return
	_card_key = key
	_card.show_card(card)


func set_hint(text: String, keys: Array = []) -> void:
	_hint.text = text
	_hint.tooltip_text = text
	if keys == _keys_shown:
		return
	_keys_shown = keys.duplicate()
	for c in _keys.get_children():
		c.queue_free()
	for k: Array in keys:
		_keys.add_child(keycap(k[0], k[1]))


## A key and what it does: a small keycap chip and a dim word ("[Z] skip").
static func keycap(key: String, action: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var cap := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.2, 0.3)
	sb.border_color = Color(0.4, 0.48, 0.62)
	sb.set_border_width_all(1)
	sb.border_width_bottom = 2
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	cap.add_theme_stylebox_override("panel", sb)
	cap.add_child(UiKit.label(key, 11, Palette.TEXT))
	cap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(cap)
	row.add_child(UiKit.label(action, 12, Palette.TEXT_DIM))
	return row


func log_line(bbcode: String) -> void:
	_log.append_text(bbcode + "\n")


func clear_log() -> void:
	_log.clear()


## Shows a modal dialog. choices: [{"id": String, "label": String}].
## Await `dialog_choice` for the answer. size: dialog size in pixels.
func ask(title: String, body_bbcode: String, choices: Array[Dictionary], size := Vector2(520, 330), visual: Control = null) -> void:
	_dialog.place(size.x, size.y)
	_dialog.ask(title, body_bbcode, choices)
	if visual != null:
		_dialog.set_visual(visual)


func is_dialog_open() -> bool:
	return _dialog.is_open()


func is_diplomacy_open() -> bool:
	return diplomacy.visible


func set_dialog_body(body_bbcode: String) -> void:
	_dialog.set_body(body_bbcode)


## Settings overlay (from the in-game menu). Emits settings_closed when done.
func show_settings() -> void:
	SettingsPanel.open_overlay(self, func() -> void: settings_closed.emit())


func is_settings_open() -> bool:
	return SettingsPanel.is_open_in(self)


## Hides the dialog without answering it (e.g. when a game is loaded).
func close_dialog() -> void:
	_dialog.visible = false


func _build() -> void:
	_alert = ColorRect.new()
	_alert.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert.set_anchors_preset(Control.PRESET_FULL_RECT)
	_alert.visible = false
	var alert_mat := ShaderMaterial.new()
	alert_mat.shader = preload("res://src/presentation/shaders/alert_vignette.gdshader")
	_alert.material = alert_mat
	add_child(_alert)
	var top := UiKit.panel()
	UiKit.anchor(top, 0, 0, 1, 0, 0, 0, 0, TOP_H)
	add_child(top)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	top.add_child(row)
	# Turn number over the faction's name: one narrow block instead of two wide labels.
	var turn_box := VBoxContainer.new()
	turn_box.add_theme_constant_override("separation", -4)
	turn_box.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(turn_box)
	_turn_label = UiKit.header("Turn 1", 15, Palette.ACTIVE)
	turn_box.add_child(_turn_label)
	_faction_label = UiKit.label("", 11, Palette.TEXT)
	_faction_label.clip_text = true
	_faction_label.custom_minimum_size = Vector2(110, 0)
	turn_box.add_child(_faction_label)
	_renown = RenownBadge.new()
	_renown.visible = false
	_renown.pressed.connect(func() -> void: renown_pressed.emit())
	row.add_child(_renown)
	_chip_row = HBoxContainer.new()
	_chip_row.add_theme_constant_override("separation", 6)
	row.add_child(_chip_row)
	_research_button = UiKit.button("Research", func() -> void: research_pressed.emit())
	_research_button.clip_text = true
	_research_button.custom_minimum_size = Vector2(150, 0)
	_research_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_research_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_research_button.add_theme_stylebox_override("normal", _flat_style(Color(0.06, 0.08, 0.13, 0.9)))
	_research_button.add_theme_stylebox_override("hover", _flat_style(Color(0.1, 0.13, 0.2, 0.95)))
	_research_button.add_theme_stylebox_override("pressed", _flat_style(Color(0.1, 0.13, 0.2, 0.95)))
	row.add_child(_research_button)
	_research_bar = SelectionCard._Bar.new()
	_research_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_research_bar.color = Color(0.45, 0.75, 1.0)
	_research_button.add_child(_research_bar)
	_research_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_research_bar.offset_top = -9
	_research_bar.offset_bottom = -1
	_research_bar.offset_left = 8
	_research_bar.offset_right = -8
	_galaxy_button = UiKit.button("Galaxy", func() -> void: galaxy_pressed.emit())
	_galaxy_button.tooltip_text = "The star systems you know of and the fleets in transit you can see (G)"
	_galaxy_button.visible = false
	row.add_child(_galaxy_button)
	var empire_button := UiKit.button("Empire", func() -> void: empire_pressed.emit())
	empire_button.tooltip_text = "Systems, research, diplomacy and victory (E)"
	row.add_child(empire_button)
	var heroes_button := UiKit.button("Heroes", func() -> void: heroes_pressed.emit())
	heroes_button.tooltip_text = "Gear, levels and fleet commanders (H)"
	row.add_child(heroes_button)
	_end_turn_button = UiKit.button("End Turn", func() -> void: end_turn_pressed.emit())
	_end_turn_button.tooltip_text = "End the turn now, with things still waiting (Shift+Space)."
	row.add_child(_end_turn_button)
	_main_button = UiKit.button("End Turn", func() -> void: main_action_pressed.emit())
	_main_button.custom_minimum_size.x = 190
	_main_button.add_theme_stylebox_override("disabled", _flat_style(Color(0.2, 0.2, 0.24, 0.9)))
	row.add_child(_main_button)
	var menu_button := UiKit.button("Menu", func() -> void: menu_pressed.emit())
	menu_button.tooltip_text = "Save, load, settings (Esc)"
	row.add_child(menu_button)

	_attention = VBoxContainer.new()
	_attention.add_theme_constant_override("separation", 4)
	UiKit.anchor(_attention, 0, 0, 0, 0, 10, TOP_H + 10, 270, TOP_H + 200)
	_attention.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_attention)

	_system_tabs = HBoxContainer.new()
	_system_tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	_system_tabs.add_theme_constant_override("separation", 4)
	UiKit.anchor(_system_tabs, 0, 0, 1, 0, 280, TOP_H + 8, -RIGHT_W - 10, TOP_H + 38)
	_system_tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_system_tabs)

	var info_panel := UiKit.panel()
	UiKit.anchor(info_panel, 1, 0, 1, 0, -RIGHT_W, TOP_H, 0, TOP_H + INFO_H)
	add_child(info_panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	info_panel.add_child(scroll)
	_card = SelectionCard.new()
	_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card.action_pressed.connect(func(id: String) -> void: card_action.emit(id))
	scroll.add_child(_card)

	var log_panel := UiKit.panel()
	UiKit.anchor(log_panel, 1, 0, 1, 1, -RIGHT_W, TOP_H + INFO_H, 0, -MINIMAP_H)
	add_child(log_panel)
	minimap = GalaxyMinimap.new()
	UiKit.anchor(minimap, 1, 1, 1, 1, -RIGHT_W + 4, -MINIMAP_H + 4, -4, -4)
	add_child(minimap)
	_log = UiKit.rich_text(12)
	log_panel.add_child(_log)

	var bottom := UiKit.panel()
	UiKit.anchor(bottom, 0, 1, 1, 1, 0, -BOTTOM_H, -RIGHT_W, 0)
	add_child(bottom)
	var bottom_row := HBoxContainer.new()
	bottom_row.add_theme_constant_override("separation", 12)
	bottom.add_child(bottom_row)
	_hint = UiKit.label("", 13, Palette.TEXT)
	_hint.clip_text = true
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_row.add_child(_hint)
	_keys = HBoxContainer.new()
	_keys.add_theme_constant_override("separation", 10)
	bottom_row.add_child(_keys)

	incoming = IncomingPanel.new()
	UiKit.anchor(incoming, 0, 0, 1, 0, 280, TOP_H + 44, -RIGHT_W - 10, TOP_H + 44)
	add_child(incoming)
	horizon = HorizonStrip.new()
	UiKit.anchor(horizon, 0, 1, 0, 1, 10, -BOTTOM_H - 66, 10, -BOTTOM_H - 8)
	add_child(horizon)
	toasts = ToastStack.new()
	UiKit.anchor(toasts, 1, 0, 1, 1, -RIGHT_W - ToastStack.WIDTH - 12, TOP_H + 50, -RIGHT_W - 12, -BOTTOM_H - 74)
	add_child(toasts)

	roster = HeroRoster.new()
	UiKit.anchor(roster, 0, 0, 1, 1, 40, TOP_H + 16, -RIGHT_W - 40, -BOTTOM_H - 16)
	add_child(roster)
	empire = EmpirePanel.new()
	UiKit.anchor(empire, 0, 0, 1, 1, 40, TOP_H + 16, -RIGHT_W - 40, -BOTTOM_H - 16)
	add_child(empire)
	system_view = SystemView.new()
	UiKit.anchor(system_view, 0, 0, 1, 1, 14, TOP_H + 8, -14, -BOTTOM_H - 8)  # the system map takes the whole screen
	add_child(system_view)
	tech_tree = TechTreeView.new()
	UiKit.anchor(tech_tree, 0, 0, 1, 1, 16, TOP_H + 8, -16, -BOTTOM_H - 8)
	add_child(tech_tree)
	sector_map = SectorMapView.new()
	UiKit.anchor(sector_map, 0, 0, 1, 1, 16, TOP_H + 8, -RIGHT_W - 8, -BOTTOM_H - 8)
	add_child(sector_map)

	delve = DelveView.new()
	add_child(delve)
	delve.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	legacy = LegacyView.new()
	add_child(legacy)
	legacy.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dialog = DialogPanel.new()
	_dialog.place(520, 330)
	_dialog.choice_made.connect(func(id: String) -> void: dialog_choice.emit(id))
	add_child(_dialog)
	diplomacy = DiplomacyScreen.new()
	add_child(diplomacy)


static func _flat_style(bg: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(Palette.PANEL_BORDER, 0.6)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	return sb


## A small colour pip (resource chips): round, or a diamond for strategic resources.
class Pip:
	extends Control
	var color := Color.WHITE
	var diamond := false

	func _draw() -> void:
		var c := size / 2.0
		var r := minf(size.x, size.y) / 2.0
		if diamond:
			var pts := PackedVector2Array([c + Vector2(0, -r), c + Vector2(r * 0.8, 0), c + Vector2(0, r), c + Vector2(-r * 0.8, 0)])
			draw_colored_polygon(pts, color)
			pts.append(pts[0])
			draw_polyline(pts, Color(1, 1, 1, 0.4), 1.0, true)
			return
		draw_circle(c, r, color)
		draw_arc(c, r, 0, TAU, 16, Color(1, 1, 1, 0.35), 1.0, true)
