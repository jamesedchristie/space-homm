class_name HeroRoster
extends PanelContainer
## Hero management overlay: level/XP, status, traits, loyalty, gear slots and
## fleet postings. Emits commands for the galaxy screen to submit; it never
## changes state itself.

signal command_requested(cmd: GalaxyCommand)
signal closed

var _list: VBoxContainer
var _title: Label


func _init() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Palette.PANEL_BG
	sb.border_color = Palette.PANEL_BORDER
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(12)
	add_theme_stylebox_override("panel", sb)
	visible = false
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	var header := HBoxContainer.new()
	box.add_child(header)
	_title = UiKit.header("Heroes", 20, Palette.ACTIVE)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	header.add_child(UiKit.button("Close  [H]", func() -> void:
		visible = false
		closed.emit()))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 12)
	scroll.add_child(_list)


## Rebuilds the roster for `faction_id`. Controls are disabled unless `interactive`.
func show_roster(engine: GalaxyEngine, faction_id: String, interactive: bool) -> void:
	for c in _list.get_children():
		c.queue_free()
	var s := engine.state
	var data := engine.data
	var inv: Array = s.inventory.get(faction_id, [])
	_title.text = "Heroes  ·  %d item(s) in stores" % inv.size()
	for hero in s.heroes_of(faction_id):
		_list.add_child(_hero_card(engine, hero, inv, interactive))
	visible = true


func _hero_card(engine: GalaxyEngine, hero: Hero, inv: Array, interactive: bool) -> Control:
	var s := engine.state
	var data := engine.data
	var cls: Dictionary = data.hero_classes[hero.class_id]
	var card := UiKit.panel(Color(0.08, 0.1, 0.16, 0.95))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	# A face for the hero, in the owner's colours.
	var face := LeaderPortrait.new()
	face.custom_minimum_size = Vector2(112, 140)
	face.close_up = true
	face.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var owner_faction := s.faction(hero.owner)
	face.setup(HeroFaces.definition(data, owner_faction.get("species", "human"), hero.id,
			Palette.team_color(owner_faction["team"])), Palette.team_color(owner_faction["team"]))
	row.add_child(face)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(box)

	# Name and class, an XP bar and status, then badges: details live in the tooltips.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	head.add_child(UiKit.label(hero.name, 18, Palette.TEXT))
	head.add_child(UiKit.pill("%s · level %d" % [cls.get("name", ""), hero.level], Palette.ACTIVE, cls.get("description", ""), 12))
	var status := UiKit.rich_text(13)
	status.fit_content = true
	status.scroll_following = false
	status.autowrap_mode = TextServer.AUTOWRAP_OFF
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.append_text(_status_text(engine, hero))
	head.add_child(status)
	box.add_child(head)
	var next_xp := HeroProgression.xp_for_level(data, hero.level + 1)
	var xp_row := HBoxContainer.new()
	xp_row.add_theme_constant_override("separation", 8)
	var bar := SelectionCard._Bar.new()
	bar.frac = clampf(float(hero.xp) / maxf(float(next_xp), 1.0), 0.0, 1.0) if next_xp > 0 else 1.0
	bar.color = Palette.SHIELDS
	bar.custom_minimum_size = Vector2(200, 8)
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	xp_row.add_child(bar)
	xp_row.add_child(UiKit.label("XP %d / %d" % [hero.xp, next_xp] if next_xp > 0 else "XP %d · max level" % hero.xp, 11, Palette.TEXT_DIM))
	box.add_child(xp_row)
	var badges := HFlowContainer.new()
	badges.add_theme_constant_override("h_separation", 6)
	badges.add_theme_constant_override("v_separation", 6)
	var doctrine: Dictionary = data.statuses.get(HeroBuilder.command_status(hero, data), {})
	if not doctrine.is_empty():
		var veteran := "" if hero.level >= HeroBuilder.VETERAN_LEVEL or not cls.has("command_status_veteran") \
				else " (stronger from level %d)" % HeroBuilder.VETERAN_LEVEL
		badges.add_child(UiKit.icon_chip("shield", doctrine.get("name", ""), Palette.SHIELDS,
				"Fleet doctrine (passive, for the fleet this hero commands)%s:\n%s" % [veteran, doctrine.get("description", "")]))
	var order: Dictionary = data.abilities.get(HeroBuilder.command_order(hero, data), {})
	if not order.is_empty():
		badges.add_child(UiKit.icon_chip("megaproject", order.get("name", ""), Palette.ACTIVE,
				"Hero order (once per battle, from the flagship):\n%s" % order.get("description", "")))
	for ability_id in HeroBuilder.skills_at(cls, hero.level):
		var ab: Dictionary = data.abilities[ability_id]
		badges.add_child(UiKit.icon_chip("weapon", ab.get("name", ability_id), Palette.TEXT, "Skill (missions):\n%s" % ab.get("description", "")))
	for lvl: String in cls.get("skills", {}):
		if int(lvl) > hero.level:
			for ability_id: String in cls["skills"][lvl]:
				var ab: Dictionary = data.abilities[ability_id]
				badges.add_child(UiKit.icon_chip("logistics", "Lv %s: %s" % [lvl, ab.get("name", ability_id)], Palette.TEXT_DIM,
						"Unlocks at level %s:\n%s" % [lvl, ab.get("description", "")]))
			break
	for t in hero.traits:
		var tdef: Dictionary = data.traits.get(t, {})
		badges.add_child(UiKit.pill(tdef.get("name", t), Palette.GOOD, tdef.get("description", ""), 12))
	badges.add_child(UiKit.icon_chip("pop", "Loyalty %d" % hero.loyalty, Palette.TEXT_DIM, "Loyalty: how firmly this hero stands by you."))
	box.add_child(badges)

	var can_manage := interactive and hero.can_be_managed()
	var gear_row := HBoxContainer.new()
	gear_row.add_theme_constant_override("separation", 8)
	for slot in DataRegistry.ITEM_SLOTS:
		gear_row.add_child(UiKit.label(slot.capitalize() + ":", 12, Palette.TEXT_DIM))
		gear_row.add_child(_slot_picker(data, hero, slot, inv, can_manage))
	box.add_child(gear_row)

	var posting := HBoxContainer.new()
	posting.add_theme_constant_override("separation", 8)
	if not hero.fleet_id.is_empty() and s.fleets.has(hero.fleet_id):
		var fleet: Fleet = s.fleets[hero.fleet_id]
		var planet := s.planet_at(fleet.cell)
		var at_home := planet != null and planet.owner == hero.owner
		var relieve := UiKit.button("Relieve command at %s" % planet.name if at_home else "Relieve (fleet must be at a friendly planet)",
				func() -> void: command_requested.emit(UnassignHeroCommand.new(hero.owner, hero.id)))
		relieve.disabled = not can_manage or not at_home
		posting.add_child(relieve)
	elif s.planets.has(hero.planet_id):
		var planet: Planet = s.planets[hero.planet_id]
		var picker := OptionButton.new()
		picker.focus_mode = Control.FOCUS_NONE
		picker.add_item("Assign to a fleet at %s..." % planet.name)
		var fleet_ids: Array[String] = [""]
		for f in s.fleets_of(hero.owner):
			if f.cell == planet.cell and f.hero_id.is_empty():
				picker.add_item(f.name)
				fleet_ids.append(f.id)
		picker.disabled = not can_manage or fleet_ids.size() == 1
		if fleet_ids.size() == 1:
			picker.set_item_text(0, "No free fleet at %s" % planet.name)
		picker.item_selected.connect(func(index: int) -> void:
			if index > 0:
				command_requested.emit(AssignHeroCommand.new(hero.owner, hero.id, fleet_ids[index])))
		posting.add_child(picker)
	box.add_child(posting)
	return card


func _slot_picker(data: DataRegistry, hero: Hero, slot: String, inv: Array, enabled: bool) -> OptionButton:
	var picker := OptionButton.new()
	picker.focus_mode = Control.FOCUS_NONE
	var current: String = hero.gear.get(slot, "")
	var choices: Array[String] = [current]
	picker.add_item(data.items[current]["name"] if not current.is_empty() else "(empty)")
	for item_id: String in inv:
		if data.items.get(item_id, {}).get("slot", "") == slot and item_id not in choices:
			choices.append(item_id)
			picker.add_item(data.items[item_id]["name"])
	if not current.is_empty():
		choices.append("")
		picker.add_item("(unequip)")
	for i in choices.size():
		if not choices[i].is_empty():
			picker.set_item_tooltip(i, data.items[choices[i]].get("description", ""))
	picker.disabled = not enabled or choices.size() == 1
	picker.item_selected.connect(func(index: int) -> void:
		if index > 0:
			command_requested.emit(EquipItemCommand.new(hero.owner, hero.id, slot, choices[index])))
	return picker


func _status_text(engine: GalaxyEngine, hero: Hero) -> String:
	var s := engine.state
	match hero.status:
		Hero.READY:
			if s.fleets.has(hero.fleet_id):
				return UiKit.color_tag("Commanding %s" % s.fleets[hero.fleet_id].name, Palette.GOOD)
			return UiKit.color_tag("Waiting at %s" % s.planets.get(hero.planet_id, Planet.new()).name, Palette.TEXT)
		Hero.ON_MISSION:
			return UiKit.color_tag("Away on a mission until turn %d" % hero.busy_until, Palette.ACTIVE)
		Hero.INJURED:
			return UiKit.color_tag("Injured until turn %d" % hero.busy_until, Palette.BAD)
		Hero.CAPTURED:
			return UiKit.color_tag("Captured: a rescue mission is waiting", Palette.BAD)
		Hero.DEAD:
			return UiKit.color_tag("Killed in action", Palette.BAD)
	return hero.status
