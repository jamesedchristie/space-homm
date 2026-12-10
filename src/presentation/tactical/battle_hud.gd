class_name BattleHud
extends Control
## Battle UI: turn order (top), the acting unit, its abilities and the unit under the mouse
## (bottom), a live feed of events over the map with the full log in a drawer (L), a tip by the
## cursor with attack previews, and the result overlay. Built in code to keep the prototype easy to change.
## Emits signals; never touches the engine directly.

signal ability_pressed(ability_id: String)
signal end_turn_pressed
## The result overlay's button ("Play again", or "Continue" inside a campaign).
signal restart_pressed
## Answer from the story/choice dialog.
signal dialog_choice(choice_id: String)
## Answer from the pause menu (separate from story dialogs).
signal menu_choice(choice_id: String)
signal menu_pressed
## The settings overlay closed.
signal settings_closed

## The mouse is over a turn-order chip (or left one: ""), to show that unit on the target card.
signal unit_hovered(unit_id: String)
## The log drawer opened or closed: the map area changed.
signal layout_changed

const TOP_H := 48.0
const BOTTOM_H := 176.0
const LOG_W := 320.0
const FEED_LINES := 5
const TILE_W := 178.0

var _round_label: Label
var _objective_label: Label
var _order_box: HBoxContainer
var _info_box: VBoxContainer
var _name_label: Label
var _shield_title: Label
var _hull_title: Label
var _dialog: DialogPanel
var _menu: DialogPanel
var _shield_bar: ProgressBar
var _shield_value: Label
var _hull_bar: ProgressBar
var _hull_value: Label
var _ap_pips: HBoxContainer
var _info_thumb: TextureRect
var _info_chips: HFlowContainer
## func(unit: BattleUnit, px: Vector2i) -> Texture2D: the unit's picture (set by the battle screen).
var unit_thumb: Callable
var _ability_box: HFlowContainer
var _end_turn_button: Button
var _hint_label: Label
var _target_card: PanelContainer
var _target_name: Label
var _target_shield: Array
var _target_hull: Array
var _target_thumb: TextureRect
var _target_chips: HFlowContainer
var _target_note: Label
var _log: RichTextLabel
var _log_panel: PanelContainer
var _log_button: Button
var _log_open := false
var _bottom: PanelContainer
var _feed: VBoxContainer
var _tip: PanelContainer
var _tip_text: RichTextLabel
var _result_panel: PanelContainer
var _result_label: Label
var _result_button: Button


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	theme = GameTheme.get_theme()
	_build()


func _process(_delta: float) -> void:
	if _tip.visible:
		_place_tip()


## Screen area not covered by HUD panels, for fitting the map.
func map_area() -> Rect2:
	var s := get_viewport_rect().size
	var right := LOG_W if _log_open else 0.0
	return Rect2(Vector2(0, TOP_H), Vector2(s.x - right, s.y - TOP_H - BOTTOM_H))


# --- Updates ------------------------------------------------------------------

func set_round(n: int) -> void:
	_round_label.text = "Round %d" % n


func set_objective(text: String) -> void:
	_objective_label.text = text


## Turn order: the acting unit first (highlighted), then who acts after it. Stacks show their
## size; each chip has a hull bar. Hovering a chip shows that unit on the target card.
func set_turn_order(units: Array[BattleUnit], active_id: String) -> void:
	for c in _order_box.get_children():
		c.queue_free()
	for u in units:
		var active := u.id == active_id
		var col := Palette.team_color(u.team)
		var chip := _panel(col.darkened(0.72 if not active else 0.55), col if active else Color(col, 0.55), 2 if active else 1)
		chip.mouse_filter = Control.MOUSE_FILTER_STOP
		chip.tooltip_text = "%s%s: hull %d%%" % [("%d× " % u.count) if u.count > 1 else "", u.name,
				roundi(100.0 * u.total_hull() / maxf(u.max_hull() * u.count, 1.0))]
		var outer := HBoxContainer.new()
		outer.add_theme_constant_override("separation", 4)
		outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		chip.add_child(outer)
		var pic := _thumb_of(u, Vector2i(72, 44))
		if pic != null:
			outer.add_child(UiKit.thumb(pic, Vector2(36, 22)))
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 1)
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		outer.add_child(box)
		var text := ("%d× " % u.count if u.count > 1 else "") + u.name
		var label := _label(text, 13 if active else 12, Palette.ACTIVE if active else Palette.TEXT)
		box.add_child(label)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 3)
		bar.max_value = maxi(u.max_hull() * u.count, 1)
		bar.value = u.total_hull()
		_style_bar(bar, Palette.HULL)
		box.add_child(bar)
		var id := u.id
		chip.mouse_entered.connect(func() -> void: unit_hovered.emit(id))
		chip.mouse_exited.connect(func() -> void: unit_hovered.emit(""))
		_order_box.add_child(chip)


## The acting (or inspected) unit, on the left of the bottom panel.
func show_unit(unit: BattleUnit, data: DataRegistry) -> void:
	_info_box.visible = unit != null
	if unit == null:
		return
	var def: Dictionary = unit.def if not unit.def.is_empty() else data.units.get(unit.def_id, {})
	var stat_names: Dictionary = def.get("stat_names", {})
	_hull_title.text = stat_names.get("hull", "Hull")
	_shield_title.text = stat_names.get("shields", "Shields")
	_name_label.text = _unit_title(unit, data)
	_name_label.add_theme_color_override("font_color", Palette.team_color(unit.team))
	_fill_bars([_shield_bar, _shield_value], [_hull_bar, _hull_value], unit)
	for c in _ap_pips.get_children():
		c.queue_free()
	for i in unit.stat_i("max_ap"):
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(12, 12)
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		pip.color = Palette.ACTIVE if i < unit.ap else Color(1, 1, 1, 0.12)
		_ap_pips.add_child(pip)
	_info_thumb.texture = _thumb_of(unit, Vector2i(220, 140))
	_fill_chips(_info_chips, unit, data, true)


## The unit under the mouse (or a hovered turn-order chip), on the right of the bottom panel.
## null hides the card.
func show_target(unit: BattleUnit, data: DataRegistry, viewer_team: int, note: String = "") -> void:
	_target_note.text = note
	_target_note.visible = not note.is_empty() and unit != null
	# The card keeps its place (the abilities don't reflow as the mouse moves); empty, it says what it's for.
	_target_card.modulate.a = 1.0 if unit != null else 0.45
	_target_shield[2].visible = unit != null
	_target_hull[2].visible = unit != null
	_target_chips.visible = unit != null
	_target_thumb.visible = unit != null
	if unit == null:
		_target_card.add_theme_stylebox_override("panel", _card_style(Palette.PANEL_BORDER))
		_target_name.text = "Inspect"
		_target_name.add_theme_color_override("font_color", Palette.TEXT_DIM)
		_target_name.tooltip_text = "Hover a unit (or a turn-order chip) to see it here."
		return
	var def: Dictionary = unit.def if not unit.def.is_empty() else data.units.get(unit.def_id, {})
	var col := Palette.team_color(unit.team)
	_target_card.add_theme_stylebox_override("panel", _card_style(col))
	_target_name.text = ("" if unit.team == viewer_team else "Enemy  ·  ") + _unit_title(unit, data)
	_target_name.add_theme_color_override("font_color", col)
	_fill_bars(_target_shield, _target_hull, unit)
	_target_thumb.texture = _thumb_of(unit, Vector2i(180, 110))
	_fill_chips(_target_chips, unit, data, false)


func _unit_title(unit: BattleUnit, data: DataRegistry) -> String:
	var def: Dictionary = unit.def if not unit.def.is_empty() else data.units.get(unit.def_id, {})
	var kind: String = def.get("description", def.get("name", unit.def_id)) if "hero" in unit.tags else def.get("name", unit.def_id)
	var title := ("%d× " % unit.count if unit.count > 1 else "") + unit.name
	return title if kind == unit.name else "%s  ·  %s" % [title, kind]


func _fill_bars(shield: Array, hull: Array, unit: BattleUnit) -> void:
	shield[0].max_value = maxi(unit.max_shields(), 1)
	shield[0].value = unit.shields
	shield[1].text = "%d / %d" % [unit.shields, unit.max_shields()]
	hull[0].max_value = maxi(unit.max_hull(), 1)
	hull[0].value = unit.hull
	hull[1].tooltip_text = "" if unit.count <= 1 else "The top ship's hull; %d ships, %d hull in all. Damage past the top ship's hull destroys it and carries on to the next." % [unit.count, unit.total_hull()]
	hull[1].mouse_filter = Control.MOUSE_FILTER_PASS
	hull[1].text = "%d / %d" % [unit.hull, unit.max_hull()] if unit.count <= 1 \
			else "%d / %d · %d ships · %d" % [unit.hull, unit.max_hull(), unit.count, unit.total_hull()]


func _thumb_of(u: BattleUnit, px: Vector2i) -> Texture2D:
	return unit_thumb.call(u, px) if unit_thumb.is_valid() else null


## Stat chips for a unit: armor, initiative (and AP for others), its class with what it is strong and
## weak against, and its statuses. Explanations are in the tooltips.
func _fill_chips(flow: HFlowContainer, unit: BattleUnit, data: DataRegistry, own: bool) -> void:
	for c in flow.get_children():
		c.queue_free()
	var def: Dictionary = unit.def if not unit.def.is_empty() else data.units.get(unit.def_id, {})
	flow.add_child(UiKit.icon_chip("armor", str(unit.stat_i("armor")), Palette.TEXT_DIM, "Armor %d: blocks that much of every hit." % unit.stat_i("armor"), 12))
	flow.add_child(UiKit.icon_chip("turns", str(unit.stat_i("initiative")), Palette.TEXT_DIM, "Initiative %d: higher acts earlier in the round." % unit.stat_i("initiative"), 12))
	if not own:
		flow.add_child(UiKit.icon_chip("engine", "%d AP" % unit.stat_i("max_ap"), Palette.TEXT_DIM, "Action points per turn.", 12))
	var p := RoleRules.profile(data, def)
	if not p.is_empty():
		var cls_color: Color = {"strike": Color("ff9a5a"), "escort": Color("6ad0ff"), "capital": Color("d8a8ff")}.get(str(p["class"]), Palette.ACTIVE)
		flow.add_child(UiKit.pill(str(p["name"]), cls_color, role_tooltip(data, def), 12))
		for e: Dictionary in p["strong"]:
			flow.add_child(UiKit.icon_chip("weapon", "%s ×%s" % [RoleRules.class_name_of(data, e["class"], true), RoleRules.mul_text(e["mul"])],
					Palette.GOOD, "Deals ×%s damage to %s." % [RoleRules.mul_text(e["mul"]), RoleRules.class_name_of(data, e["class"], true)], 11))
		for e: Dictionary in p["weak"]:
			flow.add_child(UiKit.icon_chip("shield", "%s ×%s" % [RoleRules.class_name_of(data, e["class"], true), RoleRules.mul_text(e["mul"])],
					Palette.BAD, "Takes ×%s damage from %s." % [RoleRules.mul_text(e["mul"]), RoleRules.class_name_of(data, e["class"], true)], 11))
	for st in unit.statuses:
		if st.def.get("hidden", false):
			continue  # tech bonuses are listed in the Empire panel instead
		var label: String = st.def.get("name", st.id)
		var good := float(st.def.get("ai_value", 0)) >= 0.0
		flow.add_child(UiKit.pill(label if st.is_permanent() else "%s %d" % [label, st.remaining], Palette.ACTIVE if good else Palette.BAD,
				str(st.def.get("description", "")), 11))


## Tooltip for a ship's class: what the class and its specialty do, and every counter with its multiplier.
static func role_tooltip(data: DataRegistry, def: Dictionary) -> String:
	var p := RoleRules.profile(data, def)
	if p.is_empty():
		return ""
	var lines := PackedStringArray()
	lines.append("%s: %s" % [RoleRules.class_name_of(data, p["class"]),
			data.roles.get("classes", {}).get(p["class"], {}).get("description", "")])
	if not str(p["specialty"]).is_empty():
		var spec: Dictionary = data.roles.get("specialties", {}).get(p["specialty"], {})
		lines.append("%s: %s" % [spec.get("name", p["specialty"]), spec.get("description", "")])
	for e: Dictionary in p["strong"]:
		lines.append("Deals x%s damage to %s" % [RoleRules.mul_text(e["mul"]), RoleRules.class_name_of(data, e["class"], true)])
	for e: Dictionary in p["poor"]:
		lines.append("Deals x%s damage to %s" % [RoleRules.mul_text(e["mul"]), RoleRules.class_name_of(data, e["class"], true)])
	for e: Dictionary in p["weak"]:
		lines.append("Takes x%s damage from %s" % [RoleRules.mul_text(e["mul"]), RoleRules.class_name_of(data, e["class"], true)])
	return "\n".join(lines)


## entries: [{id, name, ap_cost, cooldown, enabled, reason, description, selected, hotkey}]
## Each ability is a tile: hotkey, name, cost, and why it can't be used right now.
func set_abilities(entries: Array[Dictionary], interactive: bool) -> void:
	for c in _ability_box.get_children():
		c.queue_free()
	for e in entries:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(TILE_W, 50)
		b.tooltip_text = e["description"] + ("" if e["enabled"] else "\n(%s)" % e["reason"])
		b.disabled = not interactive or not e["enabled"]
		var col := Palette.ACTIVE if e["selected"] else Palette.PANEL_BORDER
		for state in ["normal", "hover", "pressed", "disabled"]:
			var st := _card_style(col, 2 if e["selected"] else 1)
			if state == "hover":
				st.bg_color = Color(Palette.ACTIVE, 0.16)
			elif state == "disabled":
				st.bg_color = Color(0, 0, 0, 0.35)
				st.border_color = Color(1, 1, 1, 0.08)
			elif e["selected"]:
				st.bg_color = Color(Palette.ACTIVE, 0.22)
			b.add_theme_stylebox_override(state, st)
		var on := interactive and bool(e["enabled"])
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 7)
		UiKit.anchor(row, 0, 0, 1, 1, 6, 4, -6, -4)
		b.add_child(row)
		var icon := TechIcon.new(_ability_icon(e), Palette.ACTIVE if e["selected"] else (Palette.TEXT if on else Palette.TEXT_DIM))
		icon.custom_minimum_size = Vector2(34, 34)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(icon)
		var box := VBoxContainer.new()
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override("separation", 2)
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_child(box)
		var name := _label(e["name"], 13, Palette.TEXT if on else Palette.TEXT_DIM)
		name.clip_text = true
		name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(name)
		# AP cost as pips, then the one-word state (cooldown, hero order, why not).
		var sub := HBoxContainer.new()
		sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sub.add_theme_constant_override("separation", 2)
		for i in int(e["ap_cost"]):
			var pip := ColorRect.new()
			pip.custom_minimum_size = Vector2(7, 7)
			pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			pip.color = Palette.ACTIVE if on else Color(Palette.TEXT_DIM, 0.5)
			pip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			sub.add_child(pip)
		var state := ""
		if e.get("hero_order", false):
			state = "given" if e["cooldown"] > 0 else "hero order"
		elif e["cooldown"] > 0:
			state = "ready in %d" % e["cooldown"]
		elif not e["enabled"]:
			state = str(e["reason"]).to_lower()
		if not state.is_empty():
			var st_label := _label("  " + state, 10, Palette.TEXT_DIM if on else Color(Palette.TEXT_DIM, 0.75))
			st_label.clip_text = true
			st_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			st_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			st_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
			sub.add_child(st_label)
		box.add_child(sub)
		var key := _label(str(e["hotkey"]), 11, Palette.ACTIVE if on else Palette.TEXT_DIM)
		key.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		key.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(key)
		b.pressed.connect(func() -> void: ability_pressed.emit(e["id"]))
		_ability_box.add_child(b)
	_end_turn_button.disabled = not interactive


## A glyph for an ability: weapons for attacks, a cross for repairs, a shield for buffs on yourself or
## allies, a sensor for marks and debuffs, a star for hero orders.
func _ability_icon(e: Dictionary) -> String:
	if e.get("hero_order", false):
		return "megaproject"
	var def: Dictionary = DataRegistry.get_default().abilities.get(e["id"], {})
	var kinds: Array = def.get("effects", []).map(func(x: Dictionary) -> String: return str(x.get("type", "")))
	if "damage" in kinds:
		return "weapon"
	if "heal" in kinds:
		return "repair"
	if str(def.get("target", "")) in ["self", "ally", "allies", "friendly"]:
		return "shield"
	return "sensor"


func set_hint(text: String) -> void:
	_hint_label.text = text


## A small panel by the mouse (attack previews, move costs). "" hides it.
func set_tip(bbcode: String) -> void:
	_tip.visible = not bbcode.is_empty()
	if _tip.visible:
		_tip_text.text = bbcode
		_tip.reset_size()
		_place_tip()


func _place_tip() -> void:
	var m := get_viewport().get_mouse_position()
	var view := get_viewport_rect().size
	var sz := _tip.get_combined_minimum_size()
	var pos := m + Vector2(22, 18)
	if pos.x + sz.x > view.x - 8:
		pos.x = m.x - sz.x - 16
	if pos.y + sz.y > view.y - BOTTOM_H - 4:
		pos.y = m.y - sz.y - 12
	_tip.position = pos


func log_line(bbcode: String) -> void:
	_log.append_text(bbcode + "\n")
	# The live feed: the last few lines over the map, fading out unless the log drawer is open.
	var line := RichTextLabel.new()
	line.bbcode_enabled = true
	line.fit_content = true
	line.scroll_active = false
	line.autowrap_mode = TextServer.AUTOWRAP_OFF
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_font_size_override("normal_font_size", 13)
	line.add_theme_font_size_override("bold_font_size", 13)
	line.add_theme_font_size_override("italics_font_size", 13)
	line.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	line.add_theme_constant_override("outline_size", 4)
	line.text = bbcode
	_feed.add_child(line)
	while _feed.get_child_count() > FEED_LINES:
		var old := _feed.get_child(0)
		_feed.remove_child(old)
		old.queue_free()
	if is_inside_tree():
		var tw := line.create_tween()
		tw.tween_interval(6.0)
		tw.tween_property(line, "modulate:a", 0.0, 1.5)


func clear_log() -> void:
	_log.clear()
	for c in _feed.get_children():
		c.queue_free()


func toggle_log() -> void:
	_log_open = not _log_open
	_log_panel.visible = _log_open
	_feed.visible = not _log_open
	_log_button.text = ("Hide log" if _log_open else "Log") + "  [L]"
	_anchor(_bottom, 0, 1, 1, 1, 0, -BOTTOM_H, -LOG_W if _log_open else 0.0, 0)
	layout_changed.emit()


func show_result(title: String, color: Color, button_text: String = "Play again") -> void:
	_result_button.text = button_text
	_result_label.text = title
	_result_label.add_theme_color_override("font_color", color)
	_result_panel.visible = true


func hide_result() -> void:
	_result_panel.visible = false


# --- Construction -------------------------------------------------------------

func _build() -> void:
	# Top bar: round, turn order, objective.
	var top := _panel()
	_anchor(top, 0, 0, 1, 0, 0, 0, 0, TOP_H)
	add_child(top)
	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 12)
	top.add_child(top_row)
	_round_label = UiKit.header("Round 1", 16, Palette.ACTIVE)
	top_row.add_child(_round_label)
	var order_scroll := ScrollContainer.new()
	order_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	order_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	order_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	top_row.add_child(order_scroll)
	_order_box = HBoxContainer.new()
	_order_box.add_theme_constant_override("separation", 5)
	order_scroll.add_child(_order_box)
	_objective_label = _label("", 13, Palette.TEXT_DIM)
	top_row.add_child(_objective_label)
	_log_button = UiKit.button("Log  [L]", toggle_log)
	top_row.add_child(_log_button)
	top_row.add_child(UiKit.button("Menu  [Esc]", func() -> void: menu_pressed.emit()))

	# Bottom panel: the acting unit | abilities and hints | the unit under the mouse.
	_bottom = _panel()
	_anchor(_bottom, 0, 1, 1, 1, 0, -BOTTOM_H, 0, 0)
	add_child(_bottom)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_bottom.add_child(row)

	var info := VBoxContainer.new()
	info.custom_minimum_size = Vector2(380, 0)
	info.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	info.add_theme_constant_override("separation", 3)
	row.add_child(info)
	_info_box = info
	_name_label = UiKit.label("", 17, Palette.TEXT)
	_name_label.clip_text = true
	info.add_child(_name_label)
	var mid := HBoxContainer.new()
	mid.add_theme_constant_override("separation", 8)
	info.add_child(mid)
	_info_thumb = UiKit.thumb(null, Vector2(110, 70))
	mid.add_child(_info_thumb)
	var bars := VBoxContainer.new()
	bars.add_theme_constant_override("separation", 3)
	bars.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_child(bars)
	var shield_row := _bar_row("Shields", Palette.SHIELDS, 120)
	_shield_bar = shield_row[0]
	_shield_value = shield_row[1]
	_shield_title = shield_row[3]
	bars.add_child(shield_row[2])
	var hull_row := _bar_row("Hull", Palette.HULL, 120)
	_hull_bar = hull_row[0]
	_hull_value = hull_row[1]
	_hull_title = hull_row[3]
	bars.add_child(hull_row[2])
	var ap_row := HBoxContainer.new()
	ap_row.add_theme_constant_override("separation", 6)
	bars.add_child(ap_row)
	var ap_title := _label("AP", 12, Palette.TEXT_DIM)
	ap_title.custom_minimum_size = Vector2(52, 0)
	ap_row.add_child(ap_title)
	_ap_pips = HBoxContainer.new()
	_ap_pips.add_theme_constant_override("separation", 3)
	ap_row.add_child(_ap_pips)
	_info_chips = HFlowContainer.new()
	_info_chips.add_theme_constant_override("h_separation", 4)
	_info_chips.add_theme_constant_override("v_separation", 3)
	info.add_child(_info_chips)

	row.add_child(VSeparator.new())

	var actions := VBoxContainer.new()
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_theme_constant_override("separation", 6)
	row.add_child(actions)
	_ability_box = HFlowContainer.new()
	_ability_box.add_theme_constant_override("h_separation", 6)
	_ability_box.add_theme_constant_override("v_separation", 6)
	actions.add_child(_ability_box)
	_hint_label = _label("", 13, Palette.TEXT)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hint_label.max_lines_visible = 3
	_hint_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	actions.add_child(_hint_label)
	var foot := HBoxContainer.new()
	actions.add_child(foot)
	var keys := _label("Controls  ⓘ", 12, Palette.TEXT_DIM)
	keys.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	keys.mouse_filter = Control.MOUSE_FILTER_PASS
	keys.tooltip_text = "1-4: abilities · Tab: next target · Space: fire / end turn · Right-click: cancel\nL: log · A: autoplay · V: 2D / 3D\n\nCamera: wheel, pinch or +/- zoom · right-drag or Q/E turn · right-drag or Page Up/Down tilt\nmiddle-drag, two-finger drag or arrows pan"
	foot.add_child(keys)
	_end_turn_button = Button.new()
	_end_turn_button.text = "End Turn  [Space]"
	_end_turn_button.focus_mode = Control.FOCUS_NONE
	_end_turn_button.custom_minimum_size = Vector2(150, 30)
	_end_turn_button.pressed.connect(func() -> void: end_turn_pressed.emit())
	foot.add_child(_end_turn_button)

	_target_card = PanelContainer.new()
	_target_card.custom_minimum_size = Vector2(330, 0)
	row.add_child(_target_card)
	var tbox := VBoxContainer.new()
	tbox.add_theme_constant_override("separation", 3)
	_target_card.add_child(tbox)
	_target_name = _label("", 15, Palette.TEXT)
	_target_name.clip_text = true
	tbox.add_child(_target_name)
	var tmid := HBoxContainer.new()
	tmid.add_theme_constant_override("separation", 8)
	tbox.add_child(tmid)
	_target_thumb = UiKit.thumb(null, Vector2(90, 56))
	tmid.add_child(_target_thumb)
	var tbars := VBoxContainer.new()
	tbars.alignment = BoxContainer.ALIGNMENT_CENTER
	tmid.add_child(tbars)
	_target_shield = _bar_row("Shields", Palette.SHIELDS, 90)
	tbars.add_child(_target_shield[2])
	_target_hull = _bar_row("Hull", Palette.HULL, 90)
	tbars.add_child(_target_hull[2])
	_target_chips = HFlowContainer.new()
	_target_chips.add_theme_constant_override("h_separation", 4)
	_target_chips.add_theme_constant_override("v_separation", 3)
	tbox.add_child(_target_chips)
	_target_note = _label("", 12, Palette.BAD)
	_target_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_target_note.visible = false
	tbox.add_child(_target_note)

	# Live feed over the map (top right), and the full combat log drawer (L).
	_feed = VBoxContainer.new()
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feed.alignment = BoxContainer.ALIGNMENT_END
	_anchor(_feed, 1, 0, 1, 0, -460, TOP_H + 8, -12, TOP_H + 8 + 22 * FEED_LINES)
	add_child(_feed)
	_log_panel = _panel()
	_anchor(_log_panel, 1, 0, 1, 1, -LOG_W, TOP_H, 0, 0)
	_log_panel.visible = false
	add_child(_log_panel)
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.add_theme_font_size_override("normal_font_size", 12)
	_log.add_theme_font_size_override("bold_font_size", 13)
	_log.add_theme_font_size_override("italics_font_size", 12)
	_log.add_theme_font_size_override("bold_italics_font_size", 13)
	_log_panel.add_child(_log)

	# Cursor tip.
	_tip = PanelContainer.new()
	_tip.add_theme_stylebox_override("panel", _card_style(Palette.ACTIVE))
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.visible = false
	add_child(_tip)
	_tip_text = RichTextLabel.new()
	_tip_text.bbcode_enabled = true
	_tip_text.fit_content = true
	_tip_text.scroll_active = false
	_tip_text.autowrap_mode = TextServer.AUTOWRAP_OFF
	_tip_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip_text.add_theme_font_size_override("normal_font_size", 13)
	_tip_text.add_theme_font_size_override("bold_font_size", 14)
	_tip.add_child(_tip_text)

	# Result overlay.
	_result_panel = _panel(Palette.PANEL_BG, Palette.ACTIVE, 2)
	_anchor(_result_panel, 0.5, 0.5, 0.5, 0.5, -170, -80, 170, 80)
	_result_panel.visible = false
	add_child(_result_panel)
	var result_box := VBoxContainer.new()
	result_box.alignment = BoxContainer.ALIGNMENT_CENTER
	result_box.add_theme_constant_override("separation", 14)
	_result_panel.add_child(result_box)
	_result_label = UiKit.header("", 30, Palette.TEXT)
	_result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_box.add_child(_result_label)
	_result_button = UiKit.button("Play again", func() -> void: restart_pressed.emit())
	_result_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	result_box.add_child(_result_button)

	_dialog = DialogPanel.new()
	_dialog.place(480, 280)
	_dialog.choice_made.connect(func(id: String) -> void: dialog_choice.emit(id))
	add_child(_dialog)
	_menu = DialogPanel.new()
	_menu.place(520, 260)
	_menu.choice_made.connect(func(id: String) -> void: menu_choice.emit(id))
	add_child(_menu)


func _card_style(border: Color, width: int = 1) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.02, 0.04, 0.08, 0.92)
	st.border_color = Color(border, 0.8)
	st.set_border_width_all(width)
	st.set_corner_radius_all(6)
	st.content_margin_left = 10
	st.content_margin_right = 10
	st.content_margin_top = 6
	st.content_margin_bottom = 6
	return st


## Story beats and choices from mission triggers. Await `dialog_choice`.
func ask(title: String, body_bbcode: String, choices: Array[Dictionary]) -> void:
	_dialog.ask(title, body_bbcode, choices)


func is_dialog_open() -> bool:
	return _dialog.is_open() or _menu.is_open() or SettingsPanel.is_open_in(self)


## The pause menu. Await `menu_choice`.
func show_menu(body_bbcode: String, choices: Array[Dictionary]) -> void:
	_menu.ask("Menu", body_bbcode, choices)


func is_story_dialog_open() -> bool:
	return _dialog.is_open()


func show_settings() -> void:
	SettingsPanel.open_overlay(self, func() -> void: settings_closed.emit())


func _bar_row(title: String, color: Color, width: float = 170.0) -> Array:
	var row := HBoxContainer.new()
	var label := _label(title, 12, Palette.TEXT_DIM)
	label.custom_minimum_size = Vector2(52, 0)
	row.add_child(label)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(width, 12)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_style_bar(bar, color)
	row.add_child(bar)
	var value := _label("", 13, Palette.TEXT)
	row.add_child(value)
	return [bar, value, row, label]


func _style_bar(bar: ProgressBar, color: Color) -> void:
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(2)
	bar.add_theme_stylebox_override("fill", fill)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.5)
	bg.set_corner_radius_all(2)
	bar.add_theme_stylebox_override("background", bg)


func _panel(bg: Color = Palette.PANEL_BG, border: Color = Palette.PANEL_BORDER, border_width: int = 1) -> PanelContainer:
	return UiKit.panel(bg, border, border_width)


func _label(text: String, font_size: int, color: Color) -> Label:
	return UiKit.label(text, font_size, color)


func _anchor(c: Control, left: float, top: float, right: float, bottom: float,
		off_left: float, off_top: float, off_right: float, off_bottom: float) -> void:
	UiKit.anchor(c, left, top, right, bottom, off_left, off_top, off_right, off_bottom)
