class_name IncomingPanel
extends VBoxContainer
## Warbands on their way to the player (WarbandRules): the countdown, what is known of their ships, their
## strength against what stands guard, and what can still be done about it.

signal order_pressed(warband_id: String, action: String)
signal show_pressed(cell: Vector2i)

const WIDTH := 640.0
const RED := Color("ff4a38")

var _key := ""


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_BEGIN
	add_theme_constant_override("separation", 6)


func set_bands(engine: GalaxyEngine, faction_id: String, interactive: bool) -> void:
	var rows: Array = []
	for band: Dictionary in WarbandRules.against(engine, faction_id):
		if engine.state.planets.has(band["planet"]):
			rows.append([band, WarbandRules.report(engine, faction_id, band)])
	var key := str(rows) + str(interactive) + str(engine.state.resources[faction_id].get("credits", 0)) + str(engine.state.turn_number)
	if key == _key:
		return
	_key = key
	for c in get_children():
		remove_child(c)
		c.queue_free()
	for row: Array in rows.slice(0, 2):
		add_child(_card(engine, faction_id, row[0], row[1], interactive))


func _card(engine: GalaxyEngine, faction_id: String, band: Dictionary, r: Dictionary, interactive: bool) -> Control:
	var here := int(band["landed"]) > 0
	var turns := int(r["turns"])
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = WIDTH
	panel.size_flags_horizontal = SIZE_SHRINK_CENTER
	panel.mouse_filter = MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.018, 0.022, 0.94)
	sb.border_color = Color(RED, 0.9)
	sb.set_border_width_all(1)
	sb.border_width_left = 4
	sb.set_corner_radius_all(6)
	sb.shadow_color = Color(RED, 0.22)
	sb.shadow_size = 12
	sb.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", sb)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	panel.add_child(row)

	# The clock.
	var clock := VBoxContainer.new()
	clock.alignment = BoxContainer.ALIGNMENT_CENTER
	clock.custom_minimum_size.x = 74
	clock.add_theme_constant_override("separation", -6)
	row.add_child(clock)
	var digits := UiKit.header("HERE" if here else ("NOW" if turns <= 0 else str(turns)), 22 if here or turns <= 0 else 42, Color(1.0, 0.75, 0.68))
	digits.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clock.add_child(digits)
	if not here and turns > 0:
		var unit := UiKit.label("turn" if turns == 1 else "turns", 12, Color(1.0, 0.55, 0.48))
		unit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		clock.add_child(unit)
	clock.tooltip_text = "They come out beside the world on turn %d, in the raiders' move after yours." % int(band["arrive"])

	# Who, where, with what.
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 3)
	row.add_child(mid)
	var planet: Planet = engine.state.planets[band["planet"]]
	var title := HBoxContainer.new()
	title.add_theme_constant_override("separation", 6)
	mid.add_child(title)
	title.add_child(UiKit.label(band["name"], 16, Color.WHITE))
	title.add_child(UiKit.label("→  %s" % planet.name, 16, Palette.ACTIVE))
	var sub := UiKit.label("%s · %s" % [band["warlord"], engine.state.faction(band["by"])["name"]], 11, Color(0.85, 0.62, 0.6))
	mid.add_child(sub)
	mid.add_child(_ships(engine, band, r))

	# Them against us, and what to do.
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 268
	right.add_theme_constant_override("separation", 5)
	row.add_child(right)
	var meter := _Meter.new()
	meter.them = float(r["strength"])
	meter.us = float(r["guard"])
	meter.coming = float(r["coming"])
	meter.custom_minimum_size = Vector2(268, 34)
	meter.tooltip_text = "Red: their strength (scan them to know it).\nBlue: the world's guns, the fleet in orbit and every fleet of yours or a friend's within one hex; they all fight together.\nPale: friends who will be there in time."
	right.add_child(meter)
	var orders := HBoxContainer.new()
	orders.add_theme_constant_override("separation", 5)
	right.add_child(orders)
	var show := _button("Show", "Look at %s on the map" % planet.name, true)
	show.pressed.connect(func() -> void: show_pressed.emit(planet.cell))
	orders.add_child(show)
	for spec: Array in [
			["scan", "Scan %d" % WarbandRules.scan_cost(engine, faction_id, band), "Point every dish at them: know more of their ships"],
			["call", "Call friends", "Ask allies, trade partners and friends for a relief fleet"],
			["hire", "Privateers %d" % WarbandRules.privateer_cost(engine, band), "Hired guns, about half as strong as the warband. They come in %d turns, fight beside the world and leave when it is over." % int(engine.data.warbands["privateers"]["turns"])]]:
		if spec[0] == "scan" and int(r["level"]) >= 3 or spec[0] == "call" and band["called"] or spec[0] == "hire" and band["hired"]:
			continue
		var why := WarbandRules.order_error(engine, WarbandCommand.new(faction_id, band["id"], spec[0]))
		var b := _button(spec[1], spec[2] if why.is_empty() else "%s\n%s" % [spec[2], why], interactive and why.is_empty())
		var action: String = spec[0]
		b.pressed.connect(func() -> void: order_pressed.emit(band["id"], action))
		orders.add_child(b)
	return panel


func _button(text: String, tip: String, on: bool) -> Button:
	var b := UiKit.button(text, func() -> void: pass)
	b.add_theme_font_size_override("font_size", 12)
	b.tooltip_text = tip
	b.disabled = not on
	return b


## The ships as far as they are known: pictures with counts, dark shapes while only their number is guessed.
func _ships(engine: GalaxyEngine, band: Dictionary, r: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	var by := engine.state.faction(band["by"])
	var variant := Fleet.model_variant(by)
	var color := Palette.team_color(by["team"])
	if int(r["level"]) >= 2:
		for unit: String in r["ships"]:
			var n := int(r["ships"][unit])
			row.add_child(UiKit.thumb(Thumbnails.unit(engine.data, unit, by.get("species", "") if variant.is_empty() else variant, color, Vector2i(88, 56)), Vector2(52, 32)))
			row.add_child(UiKit.label("×%d" % n if n > 0 else "×?", 13, Color.WHITE if n > 0 else Color(1, 0.7, 0.65)))
	else:
		for i in 3:
			var t := UiKit.thumb(Thumbnails.unit(engine.data, "interceptor", "raider", color, Vector2i(88, 56)), Vector2(44, 28))
			t.modulate = Color(0.0, 0.0, 0.0, 0.75 - i * 0.18)
			row.add_child(t)
	var size_text: String = r["size"]
	if int(r["level"]) < 3 and int(r["level"]) >= 1:
		size_text += " (%d to %d)" % [int(r["low"]), int(r["high"])]
	elif int(r["level"]) >= 3:
		size_text = "%d ships" % int(r["high"])
	var l := UiKit.label("  " + size_text, 12, Color(1.0, 0.78, 0.72))
	l.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_child(l)
	return row


## Two bars, theirs over ours, on one scale.
class _Meter extends Control:
	var them := -1.0
	var us := 0.0
	var coming := 0.0
	var _time := 0.0

	func _process(delta: float) -> void:
		_time += delta
		queue_redraw()

	func _draw() -> void:
		var font := GameTheme.body_font(600)
		var top := maxf(maxf(them, us + coming), 200.0) * 1.08
		var x0 := 38.0
		var w := size.x - x0 - 46.0
		var h := 12.0
		for i in 2:
			var y := 2.0 + i * 17.0
			draw_string(font, Vector2(0, y + 10), "Them" if i == 0 else "Us", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Palette.TEXT_DIM)
			draw_rect(Rect2(x0, y, w, h), Color(1, 1, 1, 0.07))
			if i == 0:
				if them < 0.0:
					# Unknown: static.
					for k in 26:
						var a := 0.12 + 0.3 * absf(sin(_time * 3.0 + k * 1.7) * sin(k * 12.9))
						draw_rect(Rect2(x0 + k * w / 26.0, y, w / 26.0 - 1.0, h), Color(1.0, 0.3, 0.22, a))
					draw_string(font, Vector2(x0 + w + 6, y + 10), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, IncomingPanel.RED)
				else:
					draw_rect(Rect2(x0, y, w * them / top, h), IncomingPanel.RED)
					draw_string(font, Vector2(x0 + w + 6, y + 10), str(roundi(them)), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 0.7, 0.65))
			else:
				var solid := w * us / top
				draw_rect(Rect2(x0, y, solid, h), Palette.SHIELDS)
				if coming > 0.0:
					draw_rect(Rect2(x0 + solid, y, w * coming / top, h), Color(0.5, 0.9, 1.0, 0.3 + 0.2 * sin(_time * 4.0)))
				draw_string(font, Vector2(x0 + w + 6, y + 10), str(roundi(us + coming)), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.7, 0.88, 1.0))
