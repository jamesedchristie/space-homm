class_name HorizonStrip
extends PanelContainer
## "Coming up" along the bottom of the map: a picture for everything that finishes or arrives in the next
## few turns (HorizonRules), soonest first, with the turns on a badge. Click one to go there.

signal entry_pressed(entry: Dictionary)

const TILE := Vector2(74, 56)
const MOST := 9

var _row: HBoxContainer
var _key := ""


func _init() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", 5)
	_row.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_row)


func set_entries(engine: GalaxyEngine, faction_id: String, entries: Array[Dictionary]) -> void:
	var key := str(entries)
	if key == _key:
		return
	_key = key
	for c in _row.get_children():
		_row.remove_child(c)
		c.queue_free()
	for i in mini(entries.size(), MOST):
		_row.add_child(_tile(engine, faction_id, entries[i]))


func _tile(engine: GalaxyEngine, faction_id: String, e: Dictionary) -> Button:
	var color := color_of(engine, e)
	var turns := int(e["turns"])
	var b := Button.new()
	b.focus_mode = FOCUS_NONE
	b.custom_minimum_size = TILE
	b.clip_contents = true
	b.tooltip_text = "%s\n%s, %s" % [e["title"], e["text"], "next turn" if turns <= 1 else "in %d turns" % turns]
	for state_name in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.03, 0.05, 0.09, 0.9) if state_name == "normal" else Color(0.08, 0.13, 0.21, 0.97)
		if e.get("danger", false):
			sb.bg_color = Color(0.2, 0.03, 0.03, 0.92)
		sb.border_color = Color(color, 0.95 if turns <= 1 or state_name != "normal" else 0.4)
		sb.set_border_width_all(1)
		sb.border_width_bottom = 3
		sb.set_corner_radius_all(5)
		b.add_theme_stylebox_override(state_name, sb)
	var art := picture(engine, faction_id, e, Vector2(TILE.x - 6, TILE.y - 16))
	UiKit.anchor(art, 0, 0, 1, 1, 3, 2, -3, -14)
	b.add_child(art)
	var name_label := UiKit.label(str(e["title"]), 10, Palette.TEXT if turns <= 1 else Palette.TEXT_DIM)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.mouse_filter = MOUSE_FILTER_IGNORE
	UiKit.anchor(name_label, 0, 1, 1, 1, 3, -18, -3, -3)
	b.add_child(name_label)
	var badge := UiKit.label("NEXT" if turns <= 1 else str(turns), 10 if turns <= 1 else 12, Color(0.05, 0.05, 0.08) if turns <= 1 else color.lightened(0.4))
	badge.mouse_filter = MOUSE_FILTER_IGNORE
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var plate := StyleBoxFlat.new()
	plate.bg_color = color.lightened(0.2) if turns <= 1 else Color(0.02, 0.03, 0.06, 0.9)
	plate.set_corner_radius_all(3)
	plate.content_margin_left = 4
	plate.content_margin_right = 4
	badge.add_theme_stylebox_override("normal", plate)
	badge.position = Vector2(3, 3)
	b.add_child(badge)
	b.pressed.connect(func() -> void: entry_pressed.emit(e))
	return b


static func color_of(engine: GalaxyEngine, e: Dictionary) -> Color:
	match e["kind"]:
		"tech":
			return Color(0.45, 0.78, 1.0)
		"pop":
			return Palette.GOOD
		"threat":
			return Palette.BAD
		"renown", "megaproject":
			return Palette.ACTIVE
		"module":
			return Color(str(engine.data.modules[e["item"]]["color"]))
		"arrival":
			return Color(0.6, 0.85, 1.0)
	return Color(0.75, 0.82, 0.95)


## The picture of an entry (also used by toasts): what is being built, or a glyph.
static func picture(engine: GalaxyEngine, faction_id: String, e: Dictionary, px: Vector2) -> Control:
	var me := engine.state.faction(faction_id)
	var team := Palette.team_color(me["team"])
	var style: String = me.get("species", "")
	var tex: Texture2D = null
	var glyph := ""
	match e["kind"]:
		"building", "job":
			tex = Thumbnails.building(engine.data, e["item"], style, team, Vector2i(88, 56))
			glyph = "building"
		"module":
			tex = Thumbnails.module(engine.data, e["item"], team, Vector2i(88, 56))
			glyph = "building"
		"unit":
			tex = Thumbnails.unit(engine.data, e["item"], style, team, Vector2i(88, 56))
			glyph = "ship"
		"tech":
			glyph = TechIcon.kind_for(engine.data.techs[e["item"]])
		"megaproject":
			glyph = "megaproject"
		"pop":
			glyph = "growth"
		"renown":
			glyph = "megaproject"
		"salvage":
			glyph = "repair"
		"arrival", "threat", "fleet":
			var fleet: Fleet = engine.state.fleets.get(e.get("fleet", ""))
			glyph = "ship" if e["kind"] != "threat" else "weapon"
			if fleet != null and not fleet.ships.is_empty():
				var owner := engine.state.faction(fleet.owner)
				tex = Thumbnails.unit(engine.data, fleet.ships[0]["unit"], owner.get("species", ""), Palette.team_color(owner["team"]), Vector2i(88, 56))
	if tex != null:
		var rect := UiKit.thumb(tex, px)
		rect.mouse_filter = MOUSE_FILTER_IGNORE
		return rect
	var holder := CenterContainer.new()
	holder.mouse_filter = MOUSE_FILTER_IGNORE
	holder.add_child(UiKit.glyph(glyph, color_of(engine, e), minf(px.y - 4.0, 34.0)))
	return holder
