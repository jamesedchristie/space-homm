class_name BoardOverlay3D
extends Node2D
## 2D layer over the 3D board: health/shield bars, names and status tags for
## each visible unit, and labels for objective/trigger markers, projected from
## 3D positions every frame so text stays crisp at any camera angle.

var board: BattleBoard3D


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if board == null or board.camera == null:
		return
	var cam := board.camera
	var font := ThemeDB.fallback_font
	for m: Dictionary in board.marker_labels:
		var pos: Vector3 = m["pos"]
		if cam.is_position_behind(pos):
			continue
		var p := cam.unproject_position(pos)
		draw_string_outline(font, p + Vector2(-30, 0), m["label"], HORIZONTAL_ALIGNMENT_CENTER, 60, 22, 5, Color(0, 0, 0, 0.8))
		draw_string(font, p + Vector2(-30, 0), m["label"], HORIZONTAL_ALIGNMENT_CENTER, 60, 22, m["color"])
	# Units: bars, name and status, staggered so neighbours don't overlap.
	var shown: Array[Unit3D] = []
	var anchors: Array[Vector2] = []
	var boxes: Array[Rect2] = []
	for view: Unit3D in board.views.values():
		if not view.visible or not view.is_inside_tree():
			continue
		var anchor := view.global_position + Vector3(0, view.label_height, 0)
		if cam.is_position_behind(anchor):
			continue
		var p := cam.unproject_position(anchor)
		var w := maxf(46.0, font.get_string_size(view.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x)
		var top := -32.0 if not view.status_text.is_empty() else -18.0
		shown.append(view)
		anchors.append(p)
		boxes.append(Rect2(p + Vector2(-w / 2.0, top), Vector2(w, 12.0 - top)))
	var offsets := LabelLayout.resolve(boxes)
	for i in shown.size():
		var view := shown[i]
		var p := anchors[i] + Vector2(0, offsets[i])
		if offsets[i] < -1.0:
			draw_line(anchors[i] + Vector2(0, 10), p + Vector2(0, 12), Color(1, 1, 1, 0.25), 1.0)
		var w := 46.0
		_bar(p + Vector2(-w / 2.0, 0), w, float(view.shields) / view.max_shields, Palette.SHIELDS)
		_bar(p + Vector2(-w / 2.0, 6), w, float(view.hull) / view.max_hull, Palette.HULL)
		if view.count > 1:
			# The stack's size, Heroes-style, beside the bars.
			var tag := "×%d" % view.count
			var tw := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 10.0
			var r := Rect2(p + Vector2(w / 2.0 + 4, -3), Vector2(tw, 17))
			draw_rect(r, Color(0.02, 0.04, 0.08, 0.9))
			draw_rect(r, view.team_color, false, 1.5)
			draw_string(font, r.position + Vector2(5, 13), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)
		if board.screened.has(view.unit_id):
			draw_screen_badge(self, p + Vector2(-w / 2.0 - 13, 3), int(board.screened[view.unit_id]))
		var name_color := Palette.ACTIVE if view.is_active else Palette.TEXT
		draw_string_outline(font, p + Vector2(-70, -6), view.display_name, HORIZONTAL_ALIGNMENT_CENTER, 140, 12, 4, Color(0, 0, 0, 0.85))
		draw_string(font, p + Vector2(-70, -6), view.display_name, HORIZONTAL_ALIGNMENT_CENTER, 140, 12, name_color)
		if not view.status_text.is_empty():
			draw_string_outline(font, p + Vector2(-80, -20), view.status_text, HORIZONTAL_ALIGNMENT_CENTER, 160, 10, 4, Color(0, 0, 0, 0.85))
			draw_string(font, p + Vector2(-80, -20), view.status_text, HORIZONTAL_ALIGNMENT_CENTER, 160, 10, Palette.ACTIVE)


## A small shield: this unit is screened by point defence (n escorts would fire first).
static func draw_screen_badge(ci: CanvasItem, c: Vector2, n: int) -> void:
	var s := 7.0
	var pts := PackedVector2Array([c + Vector2(-s, -s), c + Vector2(s, -s), c + Vector2(s, s * 0.15),
			c + Vector2(0, s * 1.25), c + Vector2(-s, s * 0.15)])
	ci.draw_colored_polygon(pts, Color(0.03, 0.04, 0.08, 0.92))
	var closed := pts.duplicate()
	closed.append(pts[0])
	ci.draw_polyline(closed, Palette.BAD, 1.6, true)
	var font := ThemeDB.fallback_font
	ci.draw_string(font, c + Vector2(-s, 4), str(n) if n > 1 else "PD", HORIZONTAL_ALIGNMENT_CENTER, s * 2.0, 8 if n <= 1 else 10, Palette.BAD.lightened(0.3))


func _bar(origin: Vector2, width: float, ratio: float, color: Color) -> void:
	draw_rect(Rect2(origin - Vector2(1, 1), Vector2(width + 2, 5.5)), Color(0, 0, 0, 0.75))
	draw_rect(Rect2(origin, Vector2(width * clampf(ratio, 0.0, 1.0), 3.5)), color)
	draw_rect(Rect2(origin, Vector2(width * clampf(ratio, 0.0, 1.0), 1.2)), color.lightened(0.4))
