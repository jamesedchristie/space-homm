class_name RenownBadge
extends Button
## The renown meter in the top bar: a star with the level in it, and a ring that fills towards the next.
## It glows while a legacy waits to be chosen.

var level := 0
var frac := 0.0
var waiting := false

var _shown := 0.0
var _time := 0.0


func _init() -> void:
	focus_mode = FOCUS_NONE
	flat = true
	custom_minimum_size = Vector2(40, 38)


func set_state(p_level: int, p_frac: float, p_waiting: bool) -> void:
	if p_level != level:
		_shown = 0.0
	level = p_level
	frac = p_frac
	waiting = p_waiting


func _process(delta: float) -> void:
	_time += delta
	var before := _shown
	_shown = move_toward(_shown, frac, delta * 0.8)
	if waiting or before != _shown or is_hovered():
		queue_redraw()


func _draw() -> void:
	var c := size / 2.0
	var gold := Palette.ACTIVE
	if waiting:
		var glow := 0.5 + 0.5 * sin(_time * 4.0)
		for i in 5:
			draw_circle(c, 17.0 + i * 2.5, Color(gold, 0.09 * glow))
	draw_arc(c, 16.5, 0.0, TAU, 48, Color(gold, 0.18), 3.0, true)
	if _shown > 0.0:
		draw_arc(c, 16.5, -PI / 2.0, -PI / 2.0 + TAU * _shown, 48, gold, 3.0, true)
	var star := PackedVector2Array()
	for i in 10:
		star.append(c + Vector2.from_angle(i * TAU / 10.0 - PI / 2.0) * (13.5 if i % 2 == 0 else 7.6))
	draw_colored_polygon(star, gold.lightened(0.25) if waiting or is_hovered() else gold.darkened(0.25))
	var font := GameTheme.body_font(700)
	var text := str(level)
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	draw_string(font, c + Vector2(-w / 2.0, 5.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.08, 0.05, 0.0))
