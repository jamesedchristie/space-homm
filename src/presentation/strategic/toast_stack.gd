class_name ToastStack
extends VBoxContainer
## Good news with pictures: what was finished, found or won slides in at the lower right of the map and
## leaves by itself. Click one to go there.

const WIDTH := 292.0
const MOST := 5
const STAY := 6.0

var _waiting: Array[Control] = []


func _init() -> void:
	alignment = BoxContainer.ALIGNMENT_END
	mouse_filter = MOUSE_FILTER_IGNORE
	add_theme_constant_override("separation", 6)


## art: any Control (HorizonStrip.picture). `big` is for the things worth a fanfare.
func push(art: Control, kicker: String, title: String, text: String, color: Color, action: Callable = Callable(), big := false) -> void:
	var b := Button.new()
	b.focus_mode = FOCUS_NONE
	b.clip_contents = true
	b.custom_minimum_size = Vector2(WIDTH, 82 if big else 58)
	for state_name in ["normal", "hover", "pressed"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(color.darkened(0.84), 0.95) if state_name == "normal" else Color(color.darkened(0.74), 0.98)
		sb.border_color = color
		sb.border_width_left = 4
		if big:
			sb.set_border_width_all(2)
			sb.border_width_left = 5
			sb.shadow_color = Color(color, 0.35)
			sb.shadow_size = 12
		sb.set_corner_radius_all(6)
		b.add_theme_stylebox_override(state_name, sb)
	var w := 104.0 if big else 78.0
	UiKit.anchor(art, 0, 0, 0, 1, 8, 4, w, -4)
	b.add_child(art)
	var box := VBoxContainer.new()
	box.mouse_filter = MOUSE_FILTER_IGNORE
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 0)
	UiKit.anchor(box, 0, 0, 1, 1, w + 8, 4, -8, -4)
	b.add_child(box)
	for part: Array in [[kicker.to_upper(), 10, color.lightened(0.2)], [title, 16 if big else 14, Color.WHITE], [text, 11, Palette.TEXT_DIM]]:
		if str(part[0]).is_empty():
			continue
		var l := UiKit.label(part[0], part[1], part[2])
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.mouse_filter = MOUSE_FILTER_IGNORE
		box.add_child(l)
	b.set_meta("stay", STAY * (1.6 if big else 1.0))
	b.pressed.connect(func() -> void:
		if action.is_valid():
			action.call()
		_leave(b))
	_waiting.append(b)


func clear() -> void:
	for c in get_children():
		c.queue_free()
	for c in _waiting:
		c.queue_free()
	_waiting.clear()


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	# One at a time, so a busy turn arrives as a run of good news rather than a wall.
	if not _waiting.is_empty() and get_child_count() < MOST and float(get_meta("gap", 0.0)) <= 0.0:
		var b: Control = _waiting.pop_front()
		add_child(b)
		b.modulate = Color(2.0, 2.0, 2.0, 0.0)
		create_tween().tween_property(b, "modulate", Color.WHITE, 0.35).set_ease(Tween.EASE_OUT)
		set_meta("gap", 0.16)
	set_meta("gap", maxf(float(get_meta("gap", 0.0)) - delta, 0.0))
	for b: Control in get_children():
		if b.get_global_rect().has_point(get_global_mouse_position()):
			continue  # being read
		var left := float(b.get_meta("stay", 0.0)) - delta * (2.0 if not _waiting.is_empty() else 1.0)
		b.set_meta("stay", left)
		if left <= 0.0:
			_leave(b)


func _leave(b: Control) -> void:
	if b.has_meta("leaving"):
		return
	b.set_meta("leaving", true)
	b.set_meta("stay", 99.0)
	var tw := b.create_tween()
	tw.tween_property(b, "modulate:a", 0.0, 0.25)
	tw.tween_callback(b.queue_free)
