class_name LegacyView
extends Control
## The renown overlay: with a level waiting, three cards to choose from; otherwise what the empire is
## famous for (its level, the cards it holds and the deeds behind them).

signal chosen(legacy_id: String)
signal closed

var _box: VBoxContainer
var _busy := false


func _init() -> void:
	visible = false
	mouse_filter = MOUSE_FILTER_STOP
	set_anchors_preset(PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.005, 0.02, 0.78)
	shade.set_anchors_preset(PRESET_FULL_RECT)
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(PRESET_FULL_RECT)
	center.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(center)
	_box = VBoxContainer.new()
	_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_box.add_theme_constant_override("separation", 16)
	center.add_child(_box)


func show_renown(engine: GalaxyEngine, faction_id: String, interactive: bool) -> void:
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	_busy = false
	visible = true
	var r := RenownRules.of(engine, faction_id)
	var three := RenownRules.offer(engine, faction_id)
	if three.is_empty() or not interactive:
		_show_held(engine, faction_id, r)
	else:
		_show_offer(engine, r, three)
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, 0.18)


func close() -> void:
	if visible:
		visible = false
		closed.emit()


func _title(text: String, sub: String) -> void:
	var t := UiKit.header(text, 30, Palette.ACTIVE)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(t)
	var s := UiKit.label(sub, 15, Palette.TEXT)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_box.add_child(s)


func _show_offer(engine: GalaxyEngine, r: Dictionary, three: Array) -> void:
	var waiting: int = r["offers"].size()
	var level := int(r["level"]) - waiting + 1
	_title("RENOWN %d" % level, "They tell stories about you now. Choose what they say.")
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 30)
	_box.add_child(row)
	for i in three.size():
		var card := LegacyCard.new()
		card.setup(engine, three[i], int(r["level"]), false)
		card.picked.connect(_pick.bind(card, row))
		row.add_child(card)
		card.flip(0.25 + 0.18 * i)
	var later := UiKit.button("Decide later", close)
	later.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_box.add_child(later)


## The chosen card swells and burns out; the others fall away.
func _pick(id: String, card: LegacyCard, row: HBoxContainer) -> void:
	if _busy:
		return
	_busy = true
	for other: LegacyCard in row.get_children():
		other.clickable = false
		if other != card:
			var fall := create_tween().set_parallel()
			fall.tween_property(other, "modulate:a", 0.0, 0.25)
			fall.tween_property(other, "scale", Vector2.ONE * 0.85, 0.25)
	var tw := create_tween()
	tw.tween_property(card, "scale", Vector2.ONE * 1.12, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(card, "modulate", Color(1.7, 1.6, 1.3), 0.22)
	tw.tween_property(card, "modulate", Color(1.4, 1.3, 1.1, 0.0), 0.28)
	await tw.finished
	visible = false
	chosen.emit(id)


func _show_held(engine: GalaxyEngine, faction_id: String, r: Dictionary) -> void:
	var needed := RenownRules.needed(engine, int(r["level"]))
	_title("RENOWN %d" % int(r["level"]), "%d of %d to the next legacy" % [int(r["points"]), needed])
	var held := {}
	for id: String in r["cards"]:
		held[id] = int(held.get(id, 0)) + 1
	var grid := HFlowContainer.new()
	grid.alignment = FlowContainer.ALIGNMENT_CENTER
	grid.custom_minimum_size = Vector2(mini(maxi(held.size(), 1), 6) * 178, 0)
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	for id: String in held:
		grid.add_child(_small(engine, id, int(held[id])))
	var relics: Array = engine.state.relics.get(faction_id, [])
	for id: String in relics:
		grid.add_child(DelveView.relic_card(engine, id, 92.0))
	grid.custom_minimum_size.x = mini(maxi(held.size() + relics.size(), 1), 6) * 178
	if held.is_empty() and relics.is_empty():
		var none := UiKit.label("No legacies yet. Find, build, win: people will talk.", 14, Palette.TEXT_DIM)
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		none.custom_minimum_size.x = 420
		grid.add_child(none)
	_box.add_child(grid)
	var deeds := HFlowContainer.new()
	deeds.alignment = FlowContainer.ALIGNMENT_CENTER
	deeds.custom_minimum_size = Vector2(860, 0)
	deeds.add_theme_constant_override("h_separation", 6)
	deeds.add_theme_constant_override("v_separation", 6)
	var table: Dictionary = engine.data.renown["deeds"]
	var ids := table.keys()
	ids.sort_custom(func(a: String, b: String) -> bool: return int(table[a]["points"]) > int(table[b]["points"]))
	for id: String in ids:
		var n := int(r["deeds"].get(id, 0))
		var label := "+%d %s" % [int(table[id]["points"]), table[id]["text"]]
		deeds.add_child(UiKit.pill(label + ("  ×%d" % n if n > 0 else ""), Palette.ACTIVE if n > 0 else Palette.TEXT_DIM))
	_box.add_child(deeds)
	var ok := UiKit.button("Close", close)
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_box.add_child(ok)


func _small(engine: GalaxyEngine, id: String, count: int) -> Control:
	var card: Dictionary = engine.data.renown["legacies"][id]
	var rarity := Color(str(engine.data.renown["rarity"][card["rarity"]]["color"]))
	var panel := UiKit.panel(Color(0.04, 0.06, 0.1, 0.96), Color(rarity, 0.8), 2)
	panel.custom_minimum_size = Vector2(166, 0)
	panel.tooltip_text = "%s\n%s" % [RenownRules.text(engine, id, 1) if card.has("effects") else "Taken and spent.", card["flavor"]]
	panel.mouse_filter = MOUSE_FILTER_STOP
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)
	var mat := ShaderMaterial.new()
	mat.shader = LegacyCard.ART
	mat.set_shader_parameter("family", LegacyCard.FAMILIES.find(card["family"]))
	mat.set_shader_parameter("tint", Color(str(engine.data.renown["families"][card["family"]]["color"])))
	mat.set_shader_parameter("seed", float(hash(id) % 997) / 100.0)
	mat.set_shader_parameter("rank", float(["common", "rare", "epic"].find(card["rarity"])))
	var art := ColorRect.new()
	art.material = mat
	art.custom_minimum_size = Vector2(150, 92)
	art.mouse_filter = MOUSE_FILTER_IGNORE
	box.add_child(art)
	var title := UiKit.label(str(card["name"]) + (" ×%d" % count if count > 1 else ""), 13, Color.WHITE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.clip_text = true
	box.add_child(title)
	return panel
