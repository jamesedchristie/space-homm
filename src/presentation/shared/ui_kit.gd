class_name UiKit
extends RefCounted
## Shared helpers for code-built UI so every screen looks the same. Colors and
## fonts come from Palette and GameTheme.


static func panel(bg: Color = Palette.PANEL_BG, border: Color = Palette.PANEL_BORDER, border_width: int = 1) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	sb.shadow_color = Color(border, 0.18)
	sb.shadow_size = 8
	p.add_theme_stylebox_override("panel", sb)
	return p


## A label in the display font, for titles.
static func header(text: String, font_size: int, color: Color) -> Label:
	var l := label(text, font_size, color)
	l.add_theme_font_override("font", GameTheme.header_font())
	return l


static func label(text: String, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


static func button(text: String, on_pressed: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(on_pressed)
	return b


static func rich_text(font_size: int = 12) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.scroll_following = true
	r.add_theme_font_size_override("normal_font_size", font_size)
	r.add_theme_font_size_override("bold_font_size", font_size + 1)
	r.add_theme_font_size_override("italics_font_size", font_size)
	r.add_theme_font_size_override("bold_italics_font_size", font_size + 1)
	return r


## Sets anchors (0..1 of parent) and pixel offsets in one call.
static func anchor(c: Control, left: float, top: float, right: float, bottom: float,
		off_left: float, off_top: float, off_right: float, off_bottom: float) -> void:
	c.anchor_left = left
	c.anchor_top = top
	c.anchor_right = right
	c.anchor_bottom = bottom
	c.offset_left = off_left
	c.offset_top = off_top
	c.offset_right = off_right
	c.offset_bottom = off_bottom


## A small rounded chip: tinted background, coloured border and text (stats, tags).
static func pill(text: String, color: Color, tooltip: String = "", font_size: int = 12) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(color, 0.13)
	style.border_color = Color(color, 0.5)
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 1
	style.content_margin_bottom = 1
	panel.add_theme_stylebox_override("panel", style)
	panel.add_child(label(text, font_size, color))
	panel.tooltip_text = tooltip
	panel.mouse_filter = Control.MOUSE_FILTER_PASS if not tooltip.is_empty() else Control.MOUSE_FILTER_IGNORE
	return panel


static func color_tag(text: String, color: Color) -> String:
	return "[color=#%s]%s[/color]" % [Palette.hex(color), text]


## A resource's colour pip: round, or a diamond for strategic resources (cost rows, chips).
class Pip:
	extends Control
	var color := Color.WHITE
	var diamond := false

	func _init(p_color: Color = Color.WHITE, p_diamond: bool = false, px: float = 10.0) -> void:
		color = p_color
		diamond = p_diamond
		custom_minimum_size = Vector2(px, px)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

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


## The pip for a resource id, coloured from data/empire/resources.json.
static func resource_pip(data: DataRegistry, resource: String, px: float = 10.0) -> Pip:
	var def: Dictionary = data.resources.get(resource, {})
	return Pip.new(Color(def.get("color", "#ffffff")), def.get("kind", "") == "strategic", px)


## A cost as pips and numbers ("● 25  ● 30  ◆ 8") instead of words; `turns` > 0 adds a clock.
## Each part's tooltip names the resource.
static func cost_row(data: DataRegistry, cost: Dictionary, turns: int = 0, font_size: int = 13, dim: bool = false) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k: String in cost:
		var part := HBoxContainer.new()
		part.add_theme_constant_override("separation", 4)
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		part.add_child(resource_pip(data, k, font_size * 0.75))
		var color := Color(data.resources.get(k, {}).get("color", "#ffffff"))
		part.add_child(label(str(int(cost[k])), font_size, color.lerp(Palette.TEXT_DIM, 0.5) if dim else color.lerp(Color.WHITE, 0.35)))
		row.add_child(part)
	if turns > 0:
		row.add_child(icon_stat("turns", str(turns), Palette.TEXT_DIM, font_size))
	return row


## A glyph (a TechIcon motif without its disc) and a value: compact stat chips instead of sentences.
static func icon_stat(kind: String, text: String, color: Color, font_size: int = 13, tooltip: String = "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var icon := TechIcon.new(kind, color)
	icon.plain = true
	icon.custom_minimum_size = Vector2.ONE * (font_size + 1)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	row.add_child(label(text, font_size, color))
	row.tooltip_text = tooltip
	row.mouse_filter = Control.MOUSE_FILTER_PASS if not tooltip.is_empty() else Control.MOUSE_FILTER_IGNORE
	return row


## A picture tile button: art on top (a Texture2D, or any Control such as a TechIcon), a title, and
## an optional footer row (e.g. cost_row). `accent` tints the border; a small tag can sit on the art.
static func picture_tile(art: Variant, title: String, footer: Control, accent: Color, size: Vector2,
		tag: String = "", tag_color: Color = Color.WHITE) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = size
	b.clip_contents = true
	for state_name in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.05, 0.08, 0.13, 0.96) if state_name != "hover" else Color(0.08, 0.13, 0.21, 0.98)
		sb.border_color = Color(accent, 0.9 if state_name == "hover" else (0.15 if state_name == "disabled" else 0.4))
		sb.set_border_width_all(1)
		sb.border_width_bottom = 3
		sb.set_corner_radius_all(6)
		b.add_theme_stylebox_override(state_name, sb)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 2)
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 6)
	b.add_child(box)
	var stage := Control.new()  # the art, over a soft spotlight
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.draw.connect(func() -> void:
		var c := stage.size / 2.0 + Vector2(0, stage.size.y * 0.12)
		for i in 6:
			var t := 1.0 - i / 6.0
			stage.draw_circle(c, stage.size.y * 0.55 * t, Color(accent, 0.035)))
	box.add_child(stage)
	if art is Texture2D:
		var pic := TextureRect.new()
		pic.texture = art
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		stage.add_child(pic)
	elif art is Control:
		var holder := CenterContainer.new()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		holder.add_child(art)
		stage.add_child(holder)
	if not tag.is_empty():
		var chip := pill(tag, tag_color, "", 10)
		chip.position = Vector2(0, 0)
		stage.add_child(chip)
	var name_label := label(title, 14, Palette.TEXT)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.clip_text = true
	box.add_child(name_label)
	if footer != null:
		footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(footer)
	return b


## A rounded chip holding any controls (a glyph or pip and a value): the icon version of pill().
static func chip(parts: Array, color: Color, tooltip: String = "") -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(color, 0.12)
	style.border_color = Color(color, 0.45)
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	style.content_margin_left = 7
	style.content_margin_right = 8
	style.content_margin_top = 1
	style.content_margin_bottom = 1
	panel.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for p: Control in parts:
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(p)
	panel.add_child(row)
	panel.tooltip_text = tooltip
	panel.mouse_filter = Control.MOUSE_FILTER_PASS if not tooltip.is_empty() else Control.MOUSE_FILTER_IGNORE
	return panel


## A chip with a glyph (TechIcon motif) and a value.
static func icon_chip(kind: String, text: String, color: Color, tooltip: String = "", font_size: int = 13) -> PanelContainer:
	var icon := TechIcon.new(kind, color)
	icon.plain = true
	icon.custom_minimum_size = Vector2.ONE * font_size
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return chip([icon, label(text, font_size, color)], color, tooltip)


## A chip with a resource pip and a value ("● +7").
static func resource_chip(data: DataRegistry, resource: String, text: String, tooltip: String = "", font_size: int = 13) -> PanelContainer:
	var color := Color(data.resources.get(resource, {}).get("color", "#ffffff"))
	return chip([resource_pip(data, resource, font_size * 0.75), label(text, font_size, color.lerp(Color.WHITE, 0.25))], color,
			tooltip if not tooltip.is_empty() else str(data.resources.get(resource, {}).get("name", resource)))


## Per-turn yields as resource chips ("● +6  ● +2"), skipping zeros.
static func yield_chips(data: DataRegistry, yields: Dictionary, font_size: int = 12) -> HFlowContainer:
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 5)
	row.add_theme_constant_override("v_separation", 4)
	for k: String in yields:
		if int(yields[k]) != 0 and data.resources.has(k):
			row.add_child(resource_chip(data, k, "%+d" % int(yields[k]), "%s per turn" % data.resources[k].get("name", k), font_size))
	return row


## A small thumbnail (Thumbnails texture) at a fixed size, e.g. for list rows.
static func thumb(tex: Texture2D, px: Vector2) -> TextureRect:
	var r := TextureRect.new()
	r.texture = tex
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = px
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## A headline number: an icon (pip or glyph) and a big value over a small caption, on a tinted tile.
## The explanation goes in the tooltip, not on the tile.
static func stat_tile(icon: Control, value: String, caption: String, color: Color, tooltip: String = "") -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color, 0.08)
	sb.border_color = Color(color, 0.35)
	sb.set_border_width_all(1)
	sb.border_width_top = 3
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 12
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	p.add_theme_stylebox_override("panel", sb)
	p.tooltip_text = tooltip
	p.mouse_filter = Control.MOUSE_FILTER_PASS
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if icon != null:
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(icon)
	var big := label(value, 20, color.lerp(Color.WHITE, 0.2))
	big.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(big)
	v.add_child(top)
	var cap := label(caption, 11, Palette.TEXT_DIM)
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(cap)
	p.add_child(v)
	return p


## A bare glyph control (a TechIcon motif with no disc) at `px` size.
static func glyph(kind: String, color: Color, px: float = 16.0) -> TechIcon:
	var icon := TechIcon.new(kind, color)
	icon.plain = true
	icon.custom_minimum_size = Vector2(px, px)
	return icon
