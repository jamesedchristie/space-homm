class_name EmpirePanel
extends PanelContainer
## Empire management overlay with four tabs: Systems (yields, population,
## buildings, build queue), Research (tech tree by era), Diplomacy (war/peace,
## opinion, gifts) and Victory (how close everyone is to winning). Like the
## hero roster, it only emits commands.

signal command_requested(cmd: GalaxyCommand)
signal closed
## "Open" on a system in the Colonies tab.
signal system_requested(planet_id: String)
## "Tech tree" in the Research tab.
signal tech_tree_requested
## "Contact" on a faction in the Diplomacy tab: open the leader's screen.
signal contact_requested(faction_id: String)
## A colony's governor was switched from the economy overview.
signal governor_toggled(planet_id: String, on: bool)

const TABS := ["Economy", "Research", "Diplomacy", "Victory"]

var _tabs: TabContainer
var _lists: Array[VBoxContainer] = []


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
	add_child(box)
	var header := HBoxContainer.new()
	box.add_child(header)
	var title := UiKit.header("Empire", 20, Palette.ACTIVE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	header.add_child(UiKit.button("Close  [E]", func() -> void:
		visible = false
		closed.emit()))
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(_tabs)
	for tab_name in TABS:
		var scroll := ScrollContainer.new()
		scroll.name = tab_name
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_tabs.add_child(scroll)
		var list := VBoxContainer.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_theme_constant_override("separation", 10)
		scroll.add_child(list)
		_lists.append(list)


func show_panel(engine: GalaxyEngine, faction_id: String, interactive: bool) -> void:
	for list in _lists:
		for c in list.get_children():
			c.queue_free()
	_build_colonies(engine, faction_id, interactive)
	_build_research(engine, faction_id, interactive)
	_build_diplomacy(engine, faction_id, interactive)
	_build_victory(engine, faction_id)
	visible = true


# --- Colonies -----------------------------------------------------------------

func _build_colonies(engine: GalaxyEngine, faction_id: String, interactive: bool) -> void:
	var list := _lists[0]
	var data := engine.data
	var income := EmpireRules.income(engine, faction_id)
	# Headline tiles: every resource in store with its income, then population and upkeep.
	var tiles := HFlowContainer.new()
	tiles.add_theme_constant_override("h_separation", 8)
	tiles.add_theme_constant_override("v_separation", 8)
	for k: String in data.resources:
		var res: Dictionary = data.resources[k]
		var have := int(engine.state.resources[faction_id].get(k, 0))
		var per := int(income.get(k, 0))
		var color := Color(res.get("color", "#ffffff"))
		var value := str(have) if res.get("kind", "") != "flow" else "%+d" % per
		var caption := ("%s  %+d/turn" % [res.get("name", k), per]) if res.get("kind", "") != "flow" else "%s / turn" % res.get("name", k)
		tiles.add_child(UiKit.stat_tile(UiKit.resource_pip(data, k, 14), value, caption, color, res.get("description", "")))
	var upkeep := int(income["upkeep"])
	var fleet_cost := EmpireRules.fleet_upkeep(engine, faction_id)
	tiles.add_child(UiKit.stat_tile(UiKit.glyph("pop", Palette.GOOD), str(EmpireRules.total_population(engine, faction_id)),
			"Population · %d colonies" % EmpireRules.colony_count(engine, faction_id), Palette.GOOD))
	tiles.add_child(UiKit.stat_tile(UiKit.glyph("ship", Palette.TEXT_DIM), ("-%d" % upkeep) if upkeep > 0 else "0", "Fleet upkeep / turn", Palette.TEXT_DIM,
			"Ships cost %d credits a turn to keep; your colonies support %d for free, so you pay %d (already counted in credits income)." % [
			fleet_cost, EmpireRules.free_upkeep(engine, faction_id), upkeep]))
	list.add_child(tiles)
	if int(engine.state.resources[faction_id]["credits"]) < 0:
		list.add_child(_text(UiKit.color_tag("Budget crisis: the treasury is in debt. Colonies don't grow, fleets don't repair and ships lose hull until you are in the black.", Palette.BAD)))
	var active: Array = engine.state.modifiers.get(faction_id, [])
	for m: Dictionary in active:
		list.add_child(_text(UiKit.color_tag("Active: %s (%d turns left)" % [m["name"], int(m["turns"])], Palette.ACTIVE)))
	for mp_id in EmpireRules.megaprojects_of(engine, faction_id):
		list.add_child(_text(UiKit.color_tag("Wonder: %s. %s" % [engine.data.megaprojects[mp_id]["name"],
				engine.data.megaprojects[mp_id].get("description", "")], Palette.ACTIVE)))
	# Colonies: one row each with what matters for running the economy.
	var colonies := engine.state.planets_of(faction_id).filter(func(p: Planet) -> bool: return p.has_colony())
	var others := engine.state.planets_of(faction_id).filter(func(p: Planet) -> bool: return not p.has_colony())
	list.add_child(UiKit.label("COLONIES  (%d)" % colonies.size(), 12, Palette.TEXT_DIM))
	for planet: Planet in colonies:
		list.add_child(_colony_row(engine, planet, faction_id, interactive))
	if not others.is_empty():
		list.add_child(UiKit.label("DEVELOPMENTS AND OUTPOSTS  (%d)" % others.size(), 12, Palette.TEXT_DIM))
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 6)
		flow.add_theme_constant_override("v_separation", 6)
		for planet: Planet in others:
			var names := PackedStringArray()
			for b in planet.buildings:
				names.append(data.buildings[b]["name"])
			var y := EmpireRules.planet_yields(engine, planet)
			var parts := PackedStringArray()
			for k: String in y:
				if int(y[k]) != 0 and data.resources.has(k):
					parts.append("%+d %s" % [int(y[k]), DepositRules.resource_name(data, k).to_lower()])
			var pid := planet.id
			var chip := UiKit.button("", func() -> void: system_requested.emit(pid))
			chip.tooltip_text = "%s: %s\n%s" % [planet.name, ", ".join(names) if not names.is_empty() else "outpost", " ".join(parts)]
			var inner := HBoxContainer.new()
			inner.add_theme_constant_override("separation", 6)
			inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
			inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 4)
			var owner_f := engine.state.faction(faction_id)
			for b in planet.buildings:
				inner.add_child(UiKit.thumb(Thumbnails.building(data, b, owner_f.get("species", ""),
						Palette.team_color(owner_f.get("team", 0)), Vector2i(72, 48)), Vector2(40, 28)))
			inner.add_child(UiKit.label(planet.name, 13, Palette.TEXT))
			var yc := UiKit.yield_chips(data, y, 11)
			yc.mouse_filter = Control.MOUSE_FILTER_IGNORE
			inner.add_child(yc)
			chip.add_child(inner)
			chip.custom_minimum_size = Vector2(0, 38)
			inner.resized.connect(func() -> void: chip.custom_minimum_size = Vector2(inner.get_combined_minimum_size().x + 8, 38))
			flow.add_child(chip)
		list.add_child(flow)


## A colony's row: name, population and growth, yields, the build in progress and the queue, governor.
func _colony_row(engine: GalaxyEngine, planet: Planet, faction_id: String, interactive: bool) -> Control:
	var data := engine.data
	var card := UiKit.panel(Color(0.07, 0.1, 0.16, 0.95), Color(Palette.PANEL_BORDER, 0.5))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var name := UiKit.label(planet.name, 16, Palette.TEXT)
	name.custom_minimum_size = Vector2(130, 0)
	name.clip_text = true
	row.add_child(name)
	var pills := HFlowContainer.new()
	pills.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pills.add_theme_constant_override("h_separation", 4)
	for b in planet.colonies():
		var grow := EmpireRules.turns_to_grow(engine, b, faction_id, planet)
		pills.add_child(UiKit.icon_chip("pop", "%d/%d%s" % [EmpireRules.pop(b), EmpireRules.pop_cap(engine, b, faction_id),
				("  +1 in %d" % grow) if grow > 0 else ""], Palette.GOOD, "Population (next in %d turns)" % grow if grow > 0 else "Population"))
	var y := EmpireRules.planet_yields(engine, planet)
	for k: String in y:
		if int(y[k]) != 0 and data.resources.has(k):
			pills.add_child(UiKit.resource_chip(data, k, "%+d" % int(y[k])))
	row.add_child(pills)
	# Now building: name, progress and what's queued after it.
	var building := VBoxContainer.new()
	building.custom_minimum_size = Vector2(190, 0)
	row.add_child(building)
	var faction := engine.state.faction(faction_id)
	var team := Palette.team_color(faction.get("team", 0))
	var now: Dictionary = planet.queue if not planet.queue.is_empty() else (planet.backlog[0] if not planet.backlog.is_empty() else {})
	var pic: Texture2D = null
	match str(now.get("kind", "")):
		"unit":
			pic = Thumbnails.unit(data, now["item"], faction.get("species", ""), team, Vector2i(88, 56))
		ModuleRules.KIND:
			pic = Thumbnails.module(data, now["item"], team, Vector2i(88, 56))
		"building":
			pic = Thumbnails.building(data, now["item"], faction.get("species", ""), team, Vector2i(88, 56))
	var art := UiKit.thumb(pic, Vector2(58, 38))
	row.add_child(art)
	row.move_child(art, row.get_child_count() - 2)
	if not planet.queue.is_empty():
		var q := planet.queue
		building.add_child(UiKit.label(SystemView._queue_name(data, planet), 13, Palette.ACTIVE))
		var bar := SelectionCard._Bar.new()
		bar.frac = float(q["progress"]) / maxf(float(q["turns"]), 1.0)
		bar.color = Palette.ACTIVE
		bar.custom_minimum_size = Vector2(160, 8)
		building.add_child(bar)
		var more := planet.backlog.size()
		var under := HBoxContainer.new()
		var turns := UiKit.label("%d/%d turns%s" % [q["progress"], q["turns"], ("  ·  %d more" % more) if more > 0 else ""], 11, Palette.TEXT_DIM)
		turns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		under.add_child(turns)
		var rush := SystemView.rush_button(engine, planet, interactive, func(cmd: GalaxyCommand) -> void: command_requested.emit(cmd))
		if rush != null:
			under.add_child(rush)
		building.add_child(under)
	elif not planet.backlog.is_empty():
		building.add_child(UiKit.label("Waiting for resources", 13, Palette.ACTIVE))
	elif planet.auto_build:
		building.add_child(UiKit.label("Governor choosing", 13, Palette.SHIELDS))
	else:
		building.add_child(UiKit.label("Building nothing", 13, Palette.BAD))
	var gov := CheckButton.new()
	gov.text = "Gov"
	gov.tooltip_text = "Governor: the colony picks its next build when the queue runs dry."
	gov.button_pressed = planet.auto_build
	gov.disabled = not interactive
	gov.focus_mode = Control.FOCUS_NONE
	gov.toggled.connect(func(on: bool) -> void:
		planet.auto_build = on
		governor_toggled.emit(planet.id, on))
	row.add_child(gov)
	var pid := planet.id
	row.add_child(UiKit.button("Open", func() -> void: system_requested.emit(pid)))
	return card


# --- Research -----------------------------------------------------------------

func _build_research(engine: GalaxyEngine, faction_id: String, interactive: bool) -> void:
	var list := _lists[1]
	var data := engine.data
	var r: Dictionary = engine.state.research[faction_id]
	var per_turn := int(EmpireRules.income(engine, faction_id)["research"])
	if r["current"].is_empty():
		list.add_child(_text(UiKit.color_tag("Choose a technology. Research points are banked until you do (%d banked, +%d per turn)." % [r["progress"], per_turn], Palette.ACTIVE)))
	else:
		var points := ResearchRules.cost(engine, r["current"], faction_id)
		list.add_child(_text("Researching [b]%s[/b]: %d / %d (+%d per turn)" % [data.techs[r["current"]]["name"],
				mini(int(r["progress"]), points), points, per_turn]))
	list.add_child(UiKit.button("Open the tech tree  [T]", func() -> void: tech_tree_requested.emit()))
	var era := ResearchRules.current_era(engine, faction_id)
	list.add_child(_text(UiKit.color_tag("Current era: %s. Each era opens once enough techs of the one before are known." % ResearchRules.era_name(engine, era), Palette.TEXT_DIM)))
	var shown_era := 0
	for tech_id: String in _tech_order(engine):
		var tech: Dictionary = data.techs[tech_id]
		if ResearchRules.era_of(engine, tech_id) != shown_era:
			shown_era = ResearchRules.era_of(engine, tech_id)
			var need: Dictionary = data.eras.get(str(shown_era), {}).get("requires", {})
			var open := ResearchRules.era_open(engine, faction_id, shown_era)
			var era_text := "%s%s" % [ResearchRules.era_name(engine, shown_era), "" if need.is_empty() else
					("  (needs %d %s techs: %d known)" % [int(need["count"]), ResearchRules.era_name(engine, int(need["era"])),
					ResearchRules.known_in_era(engine, faction_id, int(need["era"]))])]
			list.add_child(UiKit.label(era_text + ("" if open else "  - locked"), 15, Palette.ACTIVE if open else Palette.TEXT_DIM))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var status := ResearchRules.status(engine, faction_id, tech_id)
		var info := _text("[b]%s[/b]  %s\n%s" % [tech["name"], UiKit.color_tag("%d research" % ResearchRules.cost(engine, tech_id, faction_id), Palette.TEXT_DIM),
				tech.get("description", "")])
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info)
		match status:
			ResearchRules.KNOWN:
				row.add_child(UiKit.label("Researched", 13, Palette.GOOD))
			ResearchRules.LOCKED:
				var reason := UiKit.label(ResearchRules.lock_reason(engine, faction_id, tech_id), 12, Palette.TEXT_DIM)
				reason.custom_minimum_size = Vector2(260, 0)
				reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				row.add_child(reason)
			_:
				var b := UiKit.button("Researching" if r["current"] == tech_id else "Research",
						func() -> void: command_requested.emit(SetResearchCommand.new(faction_id, tech_id)))
				b.disabled = not interactive or r["current"] == tech_id
				row.add_child(b)
		list.add_child(row)


# --- Diplomacy ----------------------------------------------------------------

const ROLE_PILLS := {
	"major": ["Major power", "Competes for victory."],
	"minor": ["Minor power", "Neutral traders who don't compete for victory. At peace they pay trade income to friends (opinion 30+: +3, 60+: +6 credits)."],
	"barbarian": ["Raiders", "They raid and plunder, never negotiate and can't win. Their dens launch new raiders; clearing one pays loot."],
}

func _build_diplomacy(engine: GalaxyEngine, faction_id: String, interactive: bool) -> void:
	var list := _lists[2]
	var s := engine.state
	# Your own species and trade income as chips; the rules live in a tooltip.
	var top := HFlowContainer.new()
	top.add_theme_constant_override("h_separation", 6)
	top.add_theme_constant_override("v_separation", 4)
	var me := s.faction(faction_id)
	var mine: Dictionary = engine.data.species.get(me.get("species", ""), {})
	if not mine.is_empty():
		top.add_child(UiKit.pill(mine["name"], Palette.team_color(me["team"]), "Your species", 13))
		_bonus_chips(top, mine, Palette.ACTIVE)
	var trade := EmpireRules.trade_income(engine, faction_id)
	if trade > 0:
		top.add_child(UiKit.resource_chip(engine.data, "credits", "+%d trade" % trade, "Trade income from minor powers, per turn"))
	var rules := UiKit.label("How diplomacy works ⓘ", 12, Palette.TEXT_DIM)
	rules.mouse_filter = Control.MOUSE_FILTER_PASS
	rules.tooltip_text = "At peace, fleets can't attack each other or take each other's systems.\n" \
			+ "Only major powers compete for victory: the game ends when one is left,\nor when none are at war (highest score wins).\n" \
			+ "Minor powers pay trade income to friends at peace (opinion 30+: +3, 60+: +6 credits).\n" \
			+ "When the free worlds run out, powers that share star systems with you grow colder every turn\nand may claim one. Gifts, trade and strong fleets keep them off."
	top.add_child(rules)
	list.add_child(top)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_child(grid)
	for f in s.factions:
		if f["id"] != faction_id:
			grid.add_child(_faction_card(engine, faction_id, f, interactive))


func _faction_card(engine: GalaxyEngine, faction_id: String, f: Dictionary, interactive: bool) -> Control:
	var s := engine.state
	var other: String = f["id"]
	var color := Palette.team_color(f["team"])
	var gone := s.is_eliminated(other)
	var card := UiKit.panel(Color(0.08, 0.1, 0.16, 0.95), Color(color, 0.5) if not gone else Palette.PANEL_BORDER)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)
	var pic := UiKit.thumb(_faction_ship(engine, f), Vector2(120, 80))
	if gone:
		pic.modulate = Color(1, 1, 1, 0.3)
	row.add_child(pic)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	var name_label := UiKit.label(f["name"], 16, color if not gone else Palette.TEXT_DIM)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(name_label)
	box.add_child(head)
	if gone:
		head.add_child(UiKit.pill("Eliminated", Palette.TEXT_DIM))
		return card
	var war := s.at_war(faction_id, other)
	head.add_child(UiKit.pill("WAR" if war else "PEACE", Palette.BAD if war else Palette.GOOD))
	var tags := HFlowContainer.new()
	tags.add_theme_constant_override("h_separation", 5)
	tags.add_theme_constant_override("v_separation", 4)
	var role: Array = ROLE_PILLS.get(f.get("role", "major"), ROLE_PILLS["major"])
	tags.add_child(UiKit.pill(role[0], Palette.TEXT_DIM, role[1], 11))
	var dispute := BorderRules.live_claim(s, other, faction_id)
	if not dispute.is_empty():
		tags.add_child(UiKit.pill("Claims " + BorderRules.system_name(engine, dispute["system"]), Palette.BAD,
				"They want this system. Contact them to pay, or to hand it over.", 11))
	var our_claim := BorderRules.live_claim(s, faction_id, other)
	if not our_claim.is_empty():
		tags.add_child(UiKit.pill("You claim " + BorderRules.system_name(engine, our_claim["system"]), Palette.ACTIVE,
				"They refused. Declare war over it, or let the claim lapse." if not war else "They make peace once you hold all of it.", 11))
	if f.get("market", false):
		tags.add_child(UiKit.icon_chip("credits", "Market", Palette.ACTIVE, "They run the market: contact them to buy and sell strategic resources.", 11))
	if f.get("role", "major") == "major":
		tags.add_child(UiKit.icon_chip("megaproject", str(EmpireRules.score(engine, other)), Palette.TEXT, "Score", 11))
	var sp: Dictionary = engine.data.species.get(f.get("species", ""), {})
	if not sp.is_empty():
		_bonus_chips(tags, sp, Palette.TEXT_DIM, 11)
	box.add_child(tags)
	# Opinion: a red-to-green bar with the number and its word.
	var opinion := s.opinion(other, faction_id)
	var mood := HBoxContainer.new()
	mood.add_theme_constant_override("separation", 6)
	mood.add_child(UiKit.label("Opinion", 11, Palette.TEXT_DIM))
	var bar := ProgressBar.new()
	bar.min_value = -100
	bar.max_value = 100
	bar.value = opinion
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(110, 8)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var fill := StyleBoxFlat.new()
	fill.set_corner_radius_all(3)
	fill.bg_color = Palette.BAD.lerp(Palette.GOOD, (opinion + 100) / 200.0)
	bar.add_theme_stylebox_override("fill", fill)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.1, 0.12, 0.18)
	bg.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", bg)
	mood.add_child(bar)
	mood.add_child(UiKit.label("%+d %s" % [opinion, DiplomacyScreen.opinion_word(opinion)], 12, fill.bg_color.lerp(Color.WHITE, 0.3)))
	box.add_child(mood)
	var buttons := HFlowContainer.new()
	buttons.add_theme_constant_override("h_separation", 6)
	buttons.add_theme_constant_override("v_separation", 4)
	var met := s.has_met(faction_id, other)
	var contact := UiKit.button("Contact", func() -> void: contact_requested.emit(other))
	contact.disabled = not met
	contact.tooltip_text = "Speak with their leader" if met else "You haven't met them yet: find one of their fleets or systems first."
	buttons.add_child(contact)
	if war and not f.get("always_hostile", false) and f["controller"] != "player":
		var peace := UiKit.button("Propose peace", func() -> void:
			command_requested.emit(DiplomacyCommand.new(faction_id, other, "propose_peace")))
		peace.disabled = not interactive
		buttons.add_child(peace)
	if not war:
		var declare := UiKit.button("Declare war", func() -> void:
			command_requested.emit(DiplomacyCommand.new(faction_id, other, "declare_war")))
		declare.disabled = not interactive
		buttons.add_child(declare)
	var gift := UiKit.button("Gift %d credits" % DiplomacyRules.GIFT_CREDITS, func() -> void:
		command_requested.emit(DiplomacyCommand.new(faction_id, other, "gift")))
	gift.tooltip_text = "Give them %d credits to improve their opinion of you" % DiplomacyRules.GIFT_CREDITS
	gift.disabled = not interactive or int(s.resources[faction_id]["credits"]) < DiplomacyRules.GIFT_CREDITS
	buttons.add_child(gift)
	box.add_child(buttons)
	return card


## A species' bonus text ("+10% credits. Ships: +1 sensor range. Squads: Mark Target.") as one chip per sentence.
static func _bonus_chips(flow: Control, species: Dictionary, color: Color, font_size: int = 12) -> void:
	for part in String(species.get("bonus_text", "")).split(".", false):
		var t := part.strip_edges()
		if not t.is_empty():
			flow.add_child(UiKit.pill(t, color, "%s trait" % species.get("name", ""), font_size))


## A picture for a faction: its biggest ship in service, in its own colours and style.
static func _faction_ship(engine: GalaxyEngine, f: Dictionary) -> Texture2D:
	var best := ""
	var best_hull := -1
	for fleet: Fleet in engine.state.fleets.values():
		if fleet.owner != f["id"]:
			continue
		for ship: Dictionary in fleet.ships:
			var hull := int(engine.data.units.get(ship["unit"], {}).get("stats", {}).get("max_hull", 0))
			if hull > best_hull:
				best_hull = hull
				best = ship["unit"]
	if best.is_empty():
		best = "destroyer"
	var style: String = f.get("species", "")
	var def: Dictionary = engine.data.units.get(best, {})
	return Thumbnails.model(engine.data, Unit3D.model_id_for(engine.data, def, style, Fleet.model_variant(f)), style,
			Palette.team_color(f["team"]), Vector2i(180, 120))


# --- Victory ------------------------------------------------------------------

const VICTORY_GLYPHS := {"tech": "science", "conquest": "weapon", "science": "gate", "score": "megaproject"}

func _build_victory(engine: GalaxyEngine, faction_id: String) -> void:
	var list := _lists[3]
	var s := engine.state
	if StoryRules.enabled(engine):
		list.add_child(_milestone_track(engine, faction_id))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_child(grid)
	for entry: Dictionary in VictoryRules.progress(engine):
		var enabled: bool = entry["enabled"]
		var accent := Palette.ACTIVE if enabled else Palette.TEXT_DIM
		var card := UiKit.panel(Color(0.08, 0.1, 0.16, 0.95), Color(accent, 0.45))
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.tooltip_text = entry["text"]
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 6)
		card.add_child(box)
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 8)
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_child(UiKit.glyph(VICTORY_GLYPHS.get(entry["id"], "megaproject"), accent, 24))
		var title := UiKit.header(entry["name"], 18, accent)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(title)
		var leader: String = entry["leader"]
		if enabled and not leader.is_empty():
			var lf := s.faction(leader)
			head.add_child(UiKit.pill("Leader: " + ("you" if leader == faction_id else lf["name"]), Palette.team_color(lf["team"])))
		box.add_child(head)
		var blurb := UiKit.label(entry["text"], 12, Palette.TEXT_DIM)
		blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(blurb)
		for row_data: Dictionary in entry["rows"]:
			var f := s.faction(row_data["faction"])
			var tc := Palette.team_color(f["team"])
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			row.tooltip_text = row_data["text"]
			row.mouse_filter = Control.MOUSE_FILTER_PASS
			var name_label := UiKit.label(f["name"] + (" (you)" if f["id"] == faction_id else ""), 13, tc)
			name_label.custom_minimum_size = Vector2(150, 0)
			name_label.clip_text = true
			name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			row.add_child(name_label)
			var bar := ProgressBar.new()
			bar.min_value = 0.0
			bar.max_value = 1.0
			bar.value = float(row_data["value"])
			bar.show_percentage = false
			bar.custom_minimum_size = Vector2(120, 10)
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var fill := StyleBoxFlat.new()
			fill.bg_color = tc
			fill.set_corner_radius_all(3)
			bar.add_theme_stylebox_override("fill", fill)
			var bg := StyleBoxFlat.new()
			bg.bg_color = Color(0.1, 0.12, 0.18)
			bg.set_corner_radius_all(3)
			bar.add_theme_stylebox_override("background", bg)
			row.add_child(bar)
			row.add_child(UiKit.label("%d%%" % roundi(float(row_data["value"]) * 100.0), 12, Palette.TEXT_DIM))
			box.add_child(row)
		grid.add_child(card)


## The campaign's story milestones as a row of steps: done, current, still to come.
func _milestone_track(engine: GalaxyEngine, faction_id: String) -> Control:
	var card := UiKit.panel(Color(0.08, 0.1, 0.16, 0.95))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)
	box.add_child(UiKit.header("Milestones", 16, Palette.ACTIVE))
	var track := HBoxContainer.new()
	track.add_theme_constant_override("separation", 4)
	box.add_child(track)
	var current := ""
	var items: Array = StoryRules.overview(engine, faction_id)
	for i in items.size():
		var m: Dictionary = items[i]
		var def: Dictionary = m["def"]
		var state: String = m["state"]
		var col: Color = {"done": Palette.GOOD, "active": Palette.ACTIVE, "waiting": Palette.TEXT_DIM}.get(state, Color(Palette.TEXT_DIM, 0.5))
		var step := UiKit.pill({"done": "✔", "active": "◆", "waiting": "◇"}.get(state, "?"), col,
				def.get("title", "") if state != "hidden" and state in ["done", "active", "waiting"] else "Still to be discovered", 14)
		step.custom_minimum_size = Vector2(34, 0)
		track.add_child(step)
		if i < items.size() - 1:
			var line := ColorRect.new()
			line.color = Color(col, 0.5) if state == "done" else Color(Palette.TEXT_DIM, 0.25)
			line.custom_minimum_size = Vector2(0, 2)
			line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			line.mouse_filter = Control.MOUSE_FILTER_IGNORE
			track.add_child(line)
		if state == "active":
			current = "[b]%s[/b]   %s" % [UiKit.color_tag(def.get("title", ""), Palette.ACTIVE), StoryRules.objective_text(engine, faction_id, def)]
	if not current.is_empty():
		box.add_child(_text(current))
	return card


# --- Helpers ------------------------------------------------------------------

## Tech ids ordered by era, then cost.
static func _tech_order(engine: GalaxyEngine) -> Array[String]:
	var ids: Array[String] = []
	ids.assign(ResearchRules.tech_ids(engine))
	ids.sort_custom(func(a: String, b: String) -> bool:
		var ea := ResearchRules.era_of(engine, a)
		var eb := ResearchRules.era_of(engine, b)
		if ea != eb:
			return ea < eb
		if ResearchRules.cost(engine, a) != ResearchRules.cost(engine, b):
			return ResearchRules.cost(engine, a) < ResearchRules.cost(engine, b)
		return a < b)
	return ids



func _text(bbcode: String) -> RichTextLabel:
	var t := UiKit.rich_text(13)
	t.fit_content = true
	t.scroll_following = false
	t.append_text(bbcode)
	return t


static func _resource_text(engine: GalaxyEngine, amounts: Dictionary, signed: bool) -> String:
	var parts := PackedStringArray()
	for k: String in engine.data.resources:
		if roundi(float(amounts.get(k, 0))) == 0:
			continue
		var res: Dictionary = engine.data.resources.get(k, {})
		var fmt := "%+d %s" if signed else "%d %s"
		parts.append(UiKit.color_tag(fmt % [roundi(float(amounts[k])), res.get("name", k).to_lower()], Color(res.get("color", "#ffffff"))))
	return ", ".join(parts) if not parts.is_empty() else UiKit.color_tag("nothing", Palette.TEXT_DIM)
