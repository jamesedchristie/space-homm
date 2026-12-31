class_name SystemView
extends PanelContainer
## The system map: a star system up close. A big 3D view (SystemMap) whose bodies
## you click, with your civilian ships drawn at the bodies they sit at or work on,
## and a side panel for the selected body (what it is, what's built, the actions your
## Colony Ships and Constructors can take there), the ships in the system and the
## system's build queue. Emits commands only.
##
## Keys (while open): Tab / Left / Right or 1-9 pick a body, F founds a colony there
## with a Colony Ship, Esc or S closes.

signal command_requested(cmd: GalaxyCommand)
## "Send..." on an idle civilian ship: the galaxy screen lets you click a destination world.
signal send_ship_requested(ship_uid: String)
## Pick a hex on the map for this module.
signal place_module_requested(planet_id: String, module_id: String)
signal closed
## Space: end the turn from the system screen.
signal end_turn_requested
## Tab: open the next system that needs you (building nothing).
signal next_system_requested
## The player switched a colony's governor (Planet.auto_build) on or off.
signal governor_toggled(planet_id: String, on: bool)

const SIDE_W := 512.0

var _map: SystemMap
var _title: Label
var _subtitle: RichTextLabel
var _summary: RichTextLabel
var _stats: HFlowContainer
## The build menu tab shown (Buildings / Ships / Wonders), kept across refreshes.
var _build_tab := 1
var _scroll: ScrollContainer
var _side: VBoxContainer
var _planet_id := ""
var _engine: GalaxyEngine
var _viewer := ""
var _interactive := false
## Selected body id and civilian ship uid.
var _body := ""
var _ship := ""


func _init() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(Palette.PANEL_BG, 1.0)
	sb.border_color = Palette.PANEL_BORDER
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(10)
	add_theme_stylebox_override("panel", sb)
	visible = false
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	add_child(box)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 14)
	box.add_child(header)
	_title = UiKit.header("System", 22, Palette.ACTIVE)
	header.add_child(_title)
	_subtitle = UiKit.rich_text(13)
	_subtitle.fit_content = true
	_subtitle.scroll_active = false
	_subtitle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_subtitle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(_subtitle)
	header.add_child(UiKit.button("Close  [Esc]", close))
	# What matters at a glance: yields, population and growth, slots, defenses.
	_stats = HFlowContainer.new()
	_stats.add_theme_constant_override("h_separation", 6)
	_stats.add_theme_constant_override("v_separation", 4)
	box.add_child(_stats)

	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)
	box.add_child(row)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 4)
	row.add_child(left)
	_map = SystemMap.new()
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_map.body_clicked.connect(_select_body)
	_map.ship_clicked.connect(_select_ship)
	left.add_child(_map)
	_summary = UiKit.rich_text(13)
	_summary.fit_content = true
	_summary.scroll_active = false
	left.add_child(_summary)

	_scroll = ScrollContainer.new()
	_scroll.custom_minimum_size = Vector2(SIDE_W, 0)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	row.add_child(_scroll)
	_side = VBoxContainer.new()
	_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_side.add_theme_constant_override("separation", 8)
	_scroll.add_child(_side)


func close() -> void:
	visible = false
	_planet_id = ""
	closed.emit()


func shown_planet() -> String:
	return _planet_id if visible else ""


## Shows (or refreshes) a system. `interactive` is false while the AI moves or an animation plays.
func show_system(engine: GalaxyEngine, planet: Planet, viewer: String, interactive: bool) -> void:
	var first := _planet_id != planet.id
	_engine = engine
	_viewer = viewer
	_interactive = interactive
	_planet_id = planet.id
	if first:
		_body = _default_body(planet)
		_ship = ""
	elif planet.body(_body).is_empty():
		_body = _default_body(planet)
	if not _ship.is_empty() and _entry(_ship).is_empty():
		_ship = ""
	_map.show_planet(planet, engine)
	_refresh()
	visible = true


func _planet() -> Planet:
	return _engine.state.planets[_planet_id]


## The first thing worth looking at: a habitable world to settle if a Colony Ship is here, else the colony.
func _default_body(planet: Planet) -> String:
	var ships := _ships_around(planet)
	var has_colony_ship := ships.any(func(e: Dictionary) -> bool: return e["role"] == "colony")
	if has_colony_ship:
		var targets := SystemRules.colony_targets(_engine, planet, _viewer)
		if not targets.is_empty():
			var best := targets[0]
			for b in targets:
				if EmpireRules.pop_cap(_engine, b, _viewer) > EmpireRules.pop_cap(_engine, best, _viewer):
					best = b
			return best["id"]
	for b in planet.colonies():
		return b["id"]
	return planet.bodies[0]["id"] if not planet.bodies.is_empty() else ""


func _select_body(body_id: String) -> void:
	_body = body_id
	_refresh()


func _select_ship(uid: String) -> void:
	_ship = "" if _ship == uid else uid
	var planet := _planet()
	var entry := _entry(_ship)
	if not entry.is_empty():
		var loc: String = entry["ship"].get("loc", "")
		if not loc.is_empty():
			_body = loc
	_refresh()


func _unhandled_key_input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo:
		return
	var planet := _planet()
	var ids: Array[String] = []
	for b in planet.bodies:
		ids.append(b["id"])
	var index := ids.find(_body)
	var handled := true
	match event.keycode:
		KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
			end_turn_requested.emit()
		KEY_TAB:
			next_system_requested.emit()
		KEY_RIGHT, KEY_DOWN:
			_select_body(ids[(index + 1) % ids.size()])
		KEY_LEFT, KEY_UP:
			_select_body(ids[(index - 1 + ids.size()) % ids.size()])
		KEY_F:
			var colony := _pick("colony")
			if not colony.is_empty() and _interactive:
				_found_colony(colony)
			handled = not colony.is_empty()
		_:
			var n: int = event.keycode - KEY_1
			if n >= 0 and n < mini(ids.size(), 9):
				_select_body(ids[n])
			else:
				handled = false
	if handled:
		get_viewport().set_input_as_handled()


# --- Refresh -------------------------------------------------------------------------

func _refresh() -> void:
	var planet := _planet()
	var data := _engine.data
	var mine := planet.owner == _viewer
	var star: Dictionary = data.star_types.get(planet.star, {})
	var owner_text := UiKit.color_tag("Unclaimed: a colony or an outpost claims it; flying a fleet in doesn't", Palette.TEXT_DIM)
	if not planet.owner.is_empty():
		var f := _engine.state.faction(planet.owner)
		owner_text = UiKit.color_tag(f["name"], Palette.team_color(f["team"]))
	_title.text = planet.name
	_subtitle.clear()
	_subtitle.append_text("%s  ·  %s" % [UiKit.color_tag(star.get("name", planet.star), Color(star.get("color", "#ffffff"))), owner_text])

	var ships := SystemRules.ships_here(_engine, planet, _viewer)
	var around := _ships_around(planet)
	_map.selected_body = _body
	_map.labels = _body_labels(planet)
	_map.markers = _ship_markers(planet, ships)
	_map.banner = ""
	if planet.is_blockaded():
		var holder := _engine.state.faction(planet.blockade)
		_map.banner = "BLOCKADED by %s: no production, no growth" % holder.get("name", "an enemy fleet")
	_summary.clear()
	_summary.append_text(_summary_text(planet, mine, ships))
	_fill_stats(planet, mine)

	var scroll_to := _scroll.scroll_vertical
	for c in _side.get_children():
		_side.remove_child(c)
		c.queue_free()
	var body := planet.body(_body)
	# Your system: production first (what you came here to do), then the body and the ships.
	if mine and not planet.colonies().is_empty():
		_side.add_child(_queue_card(planet))
		_side.add_child(_build_card(planet))
	if not body.is_empty():
		_side.add_child(_body_card(planet, body, around))
	if not around.is_empty():
		_side.add_child(_ships_card(planet, around))
	if mine and planet.colonies().is_empty() and not EmpireRules.build_options(_engine, planet).is_empty():
		_side.add_child(_queue_card(planet))
		_side.add_child(_build_card(planet))
	_scroll.set_deferred("scroll_vertical", scroll_to)


func _body_labels(planet: Planet) -> Dictionary:
	var data := _engine.data
	var out := {}
	for b in planet.bodies:
		var def: Dictionary = data.body_types.get(b["type"], {})
		var info := ""
		var color := Palette.TEXT_DIM
		if "colony" in b["buildings"]:
			info = "Colony  ·  pop %d/%d" % [EmpireRules.pop(b), EmpireRules.pop_cap(_engine, b, planet.owner)]
			color = Palette.GOOD
		elif not b["buildings"].is_empty():
			info = data.buildings[b["buildings"][0]]["name"]
			color = Palette.SHIELDS
		else:
			var worker := SystemRules.job_on_body(planet, b["id"])
			if not worker.is_empty():
				info = "Building %s" % data.buildings[worker["job"]["building"]]["name"]
				color = Palette.ACTIVE
			elif EmpireRules.is_habitable(_engine, b):
				info = "Habitable  ·  unsettled"
				color = Color(0.55, 0.9, 0.6)
			else:
				info = def.get("name", b["type"])
		out[b["id"]] = {"name": b["name"], "info": info, "color": color}
	return out


func _ship_markers(planet: Planet, ships: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var color := Palette.team_color(_engine.state.faction(_viewer)["team"])
	var species: String = _engine.state.faction(_viewer).get("species", "")
	for e in ships:
		var s: Dictionary = e["ship"]
		var job: Dictionary = s.get("job", {})
		var at: String = job.get("body", s.get("loc", "")) if e["deployed"] else ""
		out.append({"uid": s["uid"], "body": at, "role": e["role"], "name": s["name"],
				"progress": (1.0 - float(job["turns_left"]) / maxf(float(job["turns"]), 1.0)) if not job.is_empty() else -1.0,
				"color": color, "selected": s["uid"] == _ship, "unit": s.get("unit", ""), "style": species,
				"deployed": e["deployed"]})
	return out


func _summary_text(planet: Planet, mine: bool, ships: Array[Dictionary]) -> String:
	var data := _engine.data
	var lines := PackedStringArray()
	if planet.owner.is_empty():
		lines.append(UiKit.color_tag("Unclaimed: nothing is produced until you settle or develop a body here.", Palette.TEXT_DIM))
	else:
		pass  # yields, population and defenses are the chips under the title
	for mp_id in planet.megaprojects:
		lines.append(UiKit.color_tag("Wonder: %s. %s" % [data.megaprojects[mp_id]["name"], data.megaprojects[mp_id].get("description", "")], Palette.ACTIVE))
	return "\n".join(lines)


# --- Cards ---------------------------------------------------------------------------

func _card(title: String, accent: Color = Palette.TEXT) -> VBoxContainer:
	var card := UiKit.panel(Color(0.08, 0.1, 0.16, 0.95))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 5)
	card.add_child(box)
	if not title.is_empty():
		box.add_child(UiKit.label(title, 15, accent))
	return box


## The finished card (the panel a card's content box sits in).
func _finish(box: VBoxContainer) -> Control:
	return box.get_parent()


func _text(box: Control, text: String, size: int = 13) -> RichTextLabel:
	var l := UiKit.rich_text(size)
	l.fit_content = true
	l.scroll_active = false
	l.append_text(text)
	box.add_child(l)
	return l


func _body_card(planet: Planet, b: Dictionary, ships: Array[Dictionary]) -> Control:
	var data := _engine.data
	var def: Dictionary = data.body_types.get(b["type"], {})
	var box := _card("")
	var surface := Color(def.get("surface", {}).get("accent", "#aaaaaa"))
	var known := _engine.known_traits(_viewer, planet, b)
	var text := "%s [b]%s[/b]   %s" % [UiKit.color_tag("●", surface), b["name"], UiKit.color_tag(def.get("name", b["type"]), Palette.TEXT_DIM)]
	_text(box, text, 16)
	if not _engine.is_surveyed(_viewer, planet):
		_text(box, UiKit.color_tag("Not surveyed: fly a ship to it (or next to it) to learn its traits and deposits.", Palette.TEXT_DIM), 12)
	elif not known.is_empty():
		var trait_lines := PackedStringArray()
		for t: String in known:
			trait_lines.append("%s: %s" % [UiKit.color_tag(data.planet_traits[t]["name"], Palette.ACTIVE), data.planet_traits[t].get("description", "")])
		_text(box, "\n".join(trait_lines), 12)
	_text(box, deposit_lines(_engine, _viewer, planet, b), 12)
	if EmpireRules.is_offline(_engine, b):
		_text(box, UiKit.color_tag("Raided: offline for %d more turn(s), no yields or extraction." % EmpireRules.offline_turns(_engine, b), Palette.BAD), 12)
	if b["buildings"].is_empty():
		_text(box, UiKit.color_tag(def.get("description", ""), Palette.TEXT_DIM), 12)
	else:
		# What stands here, as pictures (names in the tooltips), and what it yields.
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var owner_faction := _engine.state.faction(planet.owner)
		for building_id: String in b["buildings"]:
			var bdef: Dictionary = data.buildings[building_id]
			var tex := Thumbnails.building(data, building_id, owner_faction.get("species", ""),
					Palette.team_color(owner_faction.get("team", 0)), Vector2i(96, 64))
			var cell := VBoxContainer.new()
			cell.add_theme_constant_override("separation", 0)
			cell.tooltip_text = "%s\n%s" % [bdef["name"], bdef.get("description", "")]
			cell.mouse_filter = Control.MOUSE_FILTER_PASS
			if tex != null:
				cell.add_child(UiKit.thumb(tex, Vector2(72, 48)))
			var nl := UiKit.label(bdef["name"], 10, Palette.TEXT_DIM)
			nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			nl.custom_minimum_size = Vector2(72, 0)
			nl.clip_text = true
			nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			cell.add_child(nl)
			row.add_child(cell)
		box.add_child(row)
		box.add_child(UiKit.yield_chips(data, EmpireRules.body_yields(_engine, b, planet.owner)))
	if "colony" in b["buildings"]:
		_text(box, UiKit.color_tag(_population_text(_engine, b, planet.owner, planet), Palette.TEXT_DIM), 11)
	_body_actions(box, planet, b, ships)
	return _finish(box)


## The orders your civilian ships can carry out on this body.
func _body_actions(box: VBoxContainer, planet: Planet, b: Dictionary, ships: Array[Dictionary]) -> void:
	var data := _engine.data
	var worker := SystemRules.job_on_body(planet, b["id"])
	var may_work := SystemRules.may_work_in(planet, _viewer)
	var any_actions := false
	if not worker.is_empty():
		var job: Dictionary = worker["job"]
		var line := "%s is building %s here: %d turn%s left" % [worker["name"], data.buildings[job["building"]]["name"],
				job["turns_left"], "" if int(job["turns_left"]) == 1 else "s"]
		_text(box, UiKit.color_tag(line, Palette.ACTIVE), 13)
		if worker["owner"] == _viewer:
			var cancel := UiKit.button("Cancel the job (half the cost back)", func() -> void:
				command_requested.emit(CivilianCommand.new(_viewer, planet.id, worker["uid"], CivilianCommand.CANCEL)))
			cancel.disabled = not _interactive
			box.add_child(cancel)
		return
	if ships.is_empty() or not may_work:
		if may_work and b["buildings"].is_empty() and planet.owner == _viewer:
			_text(box, UiKit.color_tag("Undeveloped. A Constructor builds here; a colony of 2+ population can build one.", Palette.TEXT_DIM), 12)
		return
	var colony := _pick("colony")
	if not colony.is_empty() and EmpireRules.is_habitable(_engine, b) and not "colony" in b["buildings"]:
		var error := SystemRules.found_error(_engine, planet, b, _viewer)
		var btn := UiKit.button("%s: found a colony here  [F]" % colony["ship"]["name"], func() -> void: _found_colony(colony))
		btn.disabled = not _interactive or not error.is_empty()
		btn.tooltip_text = error if not error.is_empty() else "The ship is used up. The colony starts at 1 population%s." % (
				" and becomes your capital" if not planet.capital.is_empty() and planet.capital.get("faction", "") == _viewer else "")
		box.add_child(btn)
		any_actions = true
	var ctor := _pick("constructor")
	if not ctor.is_empty():
		var options := EmpireRules.constructor_options(_engine, _viewer, b)
		if not options.is_empty():
			box.add_child(UiKit.label("%s can build here" % ctor["ship"]["name"], 12, Palette.TEXT_DIM))
			var row := HFlowContainer.new()
			row.add_theme_constant_override("h_separation", 6)
			for o: Dictionary in options:
				var label := "%s  ·  %s, %dt" % [o["name"], EmpireRules.cost_text(_engine, o["cost"]), o["turns"]]
				var btn := UiKit.button(label, func() -> void:
					command_requested.emit(OrderShipCommand.new(_viewer, ctor["ship"]["uid"], planet.id, b["id"], OrderShipCommand.JOB, o["id"]) if ctor.has("near")
							else CivilianCommand.new(_viewer, planet.id, ctor["ship"]["uid"], CivilianCommand.JOB, b["id"], o["id"])))
				var tip: String = data.buildings[o["id"]].get("description", "")
				var taps := DepositRules.extraction(data, {"buildings": [o["id"]], "deposits": _engine.known_deposits(_viewer, planet, b)})
				for k: String in taps:
					tip += "\nHere it would extract %+d %s a turn." % [int(taps[k]), DepositRules.resource_name(data, k).to_lower()]
				if not taps.is_empty():
					btn.text = "%s  ·  +%s" % [label, ", ".join(taps.keys().map(func(k: String) -> String: return "%d %s" % [int(taps[k]), DepositRules.resource_name(data, k).to_lower()]))]
				if planet.owner.is_empty() and o["ok"]:
					tip += "\nFinishing it claims %s for you as an outpost." % planet.name
				btn.tooltip_text = tip + ("" if o["ok"] else "\n(%s)" % o["reason"])
				btn.disabled = not _interactive or not o["ok"]
				row.add_child(btn)
			box.add_child(row)
			any_actions = true
	if not any_actions and b["buildings"].is_empty():
		var hint := "Nothing your ships here can do on this body."
		if EmpireRules.is_habitable(_engine, b):
			hint = "Only a Colony Ship can settle this world."
		_text(box, UiKit.color_tag(hint, Palette.TEXT_DIM), 12)


## Civilian ships that could work here: those at the world, then those waiting beside it.
func _ships_around(planet: Planet) -> Array[Dictionary]:
	return SystemRules.ships_here(_engine, planet, _viewer) + SystemRules.ships_near(_engine, planet, _viewer)


func _entry(uid: String) -> Dictionary:
	for e in _ships_around(_planet()):
		if e["ship"]["uid"] == uid:
			return e
	return {}


## The ship to use for a role: the selected one if it fits, else the first idle one.
func _pick(role: String) -> Dictionary:
	var planet := _planet()
	var first: Dictionary = {}
	for e in _ships_around(planet):
		if e["role"] != role or not e["ship"].get("job", {}).is_empty():
			continue
		if e["ship"]["uid"] == _ship:
			return e
		if first.is_empty():
			first = e
	return first


func _found_colony(entry: Dictionary) -> void:
	if entry.has("near"):
		command_requested.emit(OrderShipCommand.new(_viewer, entry["ship"]["uid"], _planet_id, _body, OrderShipCommand.FOUND))
		return
	command_requested.emit(CivilianCommand.new(_viewer, _planet_id, entry["ship"]["uid"], CivilianCommand.FOUND, _body))


func _ships_card(planet: Planet, ships: Array[Dictionary]) -> Control:
	var data := _engine.data
	var box := _card("Ships here" if _engine.is_system_scale() else "Ships in the system", Palette.TEXT)
	if ships.is_empty():
		_text(box, UiKit.color_tag("No civilian ships here. A colony of 2+ population builds Colony Ships; any colony builds Constructors (see Production).", Palette.TEXT_DIM), 12)
	for e in ships:
		var s: Dictionary = e["ship"]
		var job: Dictionary = s.get("job", {})
		var status := "waiting beside it" if e.has("near") else "in orbit"
		if not job.is_empty():
			status = "building %s at %s, %d turn%s left" % [data.buildings[job["building"]]["name"], planet.body(job["body"]).get("name", "?"),
					job["turns_left"], "" if int(job["turns_left"]) == 1 else "s"]
		elif e["deployed"] and not s.get("loc", "").is_empty():
			status = "idle at %s" % planet.body(s["loc"]).get("name", "?")
		elif e["deployed"]:
			status = "idle in the system"
		var role_name: String = data.units[s["unit"]]["name"]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var select := UiKit.button("%s%s" % ["> " if s["uid"] == _ship else "", s["name"]], func() -> void: _select_ship(s["uid"]))
		select.tooltip_text = "Select (its orders show on the bodies)"
		row.add_child(select)
		var info := UiKit.rich_text(12)
		info.fit_content = true
		info.scroll_active = false
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		info.append_text("%s\n%s" % [role_name, UiKit.color_tag(status, Palette.ACTIVE if not job.is_empty() else Palette.TEXT_DIM)])
		row.add_child(info)
		if e["deployed"] and job.is_empty():
			var depart := UiKit.button("Depart", func() -> void:
				command_requested.emit(CivilianCommand.new(_viewer, planet.id, s["uid"], CivilianCommand.DEPART)))
			depart.tooltip_text = "Out onto the map, as a unit of its own"
			depart.disabled = not _interactive or SystemRules.command_error(_engine, CivilianCommand.new(_viewer, planet.id, s["uid"], CivilianCommand.DEPART)) != ""
			row.add_child(depart)
			if e["role"] in ["colony", "constructor"]:
				var uid: String = s["uid"]
				var send := UiKit.button("Send to...", func() -> void: send_ship_requested.emit(uid))
				send.tooltip_text = "Click a world on the map: the ship flies there on its own and gets to work"
				send.disabled = not _interactive
				row.add_child(send)
		box.add_child(row)
	return _finish(box)


# --- Production: the queue and the build menu ---------------------------------------

const TILE_W := 156.0
const TILE_H := 128.0
const KIND_COLORS := {"building": Color(0.45, 0.85, 0.6), "civilian": Color(0.5, 0.8, 1.0), "warship": Color(1.0, 0.62, 0.35),
		"megaproject": Color(1.0, 0.82, 0.35), ModuleRules.KIND: Color(0.45, 0.75, 1.0)}


## Yields, population and growth, slots and defenses as chips under the title.
func _fill_stats(planet: Planet, mine: bool) -> void:
	for c in _stats.get_children():
		_stats.remove_child(c)
		c.queue_free()
	var data := _engine.data
	if planet.owner.is_empty():
		_stats.add_child(UiKit.pill("Unclaimed", Palette.TEXT_DIM, "A colony or a development claims it; flying a fleet in doesn't."))
		return
	var yields := EmpireRules.planet_yields(_engine, planet)
	for k: String in yields:
		if int(yields[k]) != 0 and data.resources.has(k):
			_stats.add_child(UiKit.resource_chip(data, k, "%+d" % int(yields[k]),
					"%+d %s per turn from this system." % [int(yields[k]), DepositRules.resource_name(data, k).to_lower()]))
	for b in planet.colonies():
		var cap := EmpireRules.pop_cap(_engine, b, planet.owner)
		var pop := EmpireRules.pop(b)
		var grow := EmpireRules.turns_to_grow(_engine, b, planet.owner, planet)
		_stats.add_child(UiKit.icon_chip("pop", "%d/%d%s" % [pop, cap, "" if pop >= cap else "  +1 in %d" % grow], Palette.GOOD,
				"Population %d of %d%s. Growth fills over time; every 2 pop opens a building slot." % [pop, cap,
				"" if pop >= cap else ", the next in %d turns" % grow]))
		var used := EmpireRules.main_buildings(_engine, b).size() - 1
		var slots := EmpireRules.colony_slots(_engine, b, planet.owner)
		_stats.add_child(UiKit.icon_chip("building", "%d/%d" % [used, slots], Palette.ACTIVE if used < slots else Palette.TEXT_DIM,
				"Colony buildings %d of %d slots in use (the world holds %d at most)." % [used, slots, EmpireRules.world_slots(_engine, b, planet.owner)]))
	var guns := EmpireRules.defense_units(_engine, planet).size()
	if guns > 0:
		_stats.add_child(UiKit.icon_chip("weapon", str(guns), Palette.BAD if not mine else Palette.SHIELDS,
				"%d orbital gun%s (batteries and platforms): any attacker has to beat them." % [guns, "" if guns == 1 else "s"]))
	if planet.is_blockaded():
		_stats.add_child(UiKit.pill("BLOCKADED", Palette.BAD, "No production, no growth while an enemy fleet holds the system.", 13))
	if planet.auto_build:
		_stats.add_child(UiKit.pill("Governor", Palette.SHIELDS, "Picks the next build itself when the queue runs dry.", 13))


## What's being built and what's waiting, with controls.
func _queue_card(planet: Planet) -> Control:
	var data := _engine.data
	var box := _card("")
	var head := HBoxContainer.new()
	box.add_child(head)
	var title := UiKit.label("Production", 16, Palette.TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	if planet.has_colony():
		var gov := CheckButton.new()
		gov.text = "Governor"
		gov.button_pressed = planet.auto_build
		gov.disabled = not _interactive
		gov.focus_mode = Control.FOCUS_NONE
		gov.add_theme_font_size_override("font_size", 13)
		gov.tooltip_text = "On: whenever the queue runs dry, the colony chooses something sensible itself."
		gov.toggled.connect(func(on: bool) -> void:
			planet.auto_build = on
			governor_toggled.emit(planet.id, on))
		head.add_child(gov)
	var eta := 0
	if not planet.queue.is_empty():
		var q := planet.queue
		var left := int(q["turns"]) - int(q["progress"])
		eta = left
		var row := _queue_row(_queue_name(data, planet), _kind_color(q["kind"], q["item"]), "%d turn%s" % [left, "" if left == 1 else "s"],
				float(q["progress"]) / maxf(float(q["turns"]), 1.0), q["kind"], q["item"])
		var rush := rush_button(_engine, planet, _interactive, func(cmd: GalaxyCommand) -> void: command_requested.emit(cmd))
		if rush != null:
			row.add_child(rush)
		row.add_child(_mini_button("✕", "Cancel: all the cost back before any work went in, half after.", func() -> void:
			command_requested.emit(ManageQueueCommand.new(planet.owner, planet.id, "cancel"))))
		box.add_child(row)
		if planet.is_blockaded():
			box.add_child(UiKit.label("Paused by the blockade", 12, Palette.BAD))
	elif planet.backlog.is_empty():
		box.add_child(UiKit.label("Building nothing: pick something below.", 13, Palette.BAD))
	for i in planet.backlog.size():
		var e: Dictionary = planet.backlog[i]
		var name := _item_name(e["kind"], e["item"])
		var count := int(e.get("count", 1))
		var turns := _item_turns(e["kind"], e["item"])
		eta += turns
		var label := ("%d× %s" % [count, name]) if count > 1 else name
		var when := "in ~%dt" % eta
		if i == 0 and planet.queue.is_empty():
			var cost := _item_cost(e["kind"], e["item"])
			var short := EmpireRules.afford_error(_engine, planet.owner, cost)
			when = "waiting: " + short.trim_prefix(EmpireRules.NOT_ENOUGH).split(" (")[0] if not short.is_empty() else "next"
		eta += turns * (count - 1)
		var row := _queue_row(label, _kind_color(e["kind"], e["item"]), when, -1.0, e["kind"], e["item"])
		var idx := i
		var rep := _mini_button("⟳", "Repeat: keep building this for good (a production schedule).", func() -> void:
			command_requested.emit(ManageQueueCommand.new(planet.owner, planet.id, "repeat", idx)))
		if e.get("repeat", false):
			rep.add_theme_color_override("font_color", Palette.ACTIVE)
		row.add_child(rep)
		if i > 0:
			row.add_child(_mini_button("▲", "Move up.", func() -> void:
				command_requested.emit(ManageQueueCommand.new(planet.owner, planet.id, "up", idx))))
		row.add_child(_mini_button("✕", "Remove from the queue (nothing is paid until it starts).", func() -> void:
			command_requested.emit(ManageQueueCommand.new(planet.owner, planet.id, "remove", idx))))
		box.add_child(row)
	box.tooltip_text = "Click a tile to queue it. Shift: ×5. Ctrl: repeat forever."
	return _finish(box)


## "Rush 120 ●": pays to have the planet's build finished next turn. Null when there is nothing to skip
## (also used by the empire panel).
static func rush_button(engine: GalaxyEngine, planet: Planet, interactive: bool, submit: Callable) -> Button:
	if planet.queue.is_empty() or planet.queue["kind"] == "megaproject" or RushRules.turns_saved(planet) <= 0:
		return null
	var why := RushRules.error(engine, planet)
	var saved := RushRules.turns_saved(planet)
	var price := RushRules.price(engine, planet)
	var b := UiKit.button("Rush %d" % price, func() -> void:
		submit.call(ManageQueueCommand.new(planet.owner, planet.id, "rush")))
	b.disabled = not interactive or not why.is_empty()
	b.tooltip_text = "Pay %d credits to have it finished next turn, %d turn%s sooner. The price falls as work goes on, and isn't refunded if you cancel." \
			% [price, saved, "" if saved == 1 else "s"] + ("" if why.is_empty() else "\n" + why + ".")
	b.add_theme_font_size_override("font_size", 13)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var coin := UiKit.resource_pip(engine.data, "credits", 11.0)
	coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(coin)
	UiKit.anchor(coin, 1.0, 0.5, 1.0, 0.5, -20.0, -5.5, -9.0, 5.5)
	b.custom_minimum_size.x = b.get_theme_default_font().get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 40.0
	if b.disabled:
		coin.modulate.a = 0.4
	return b


## A small picture of a queued ship or building (null for wonders).
func _item_thumb(kind: String, item: String) -> Texture2D:
	var faction := _engine.state.faction(_viewer)
	var team := Palette.team_color(faction.get("team", 0))
	match kind:
		"unit":
			return Thumbnails.unit(_engine.data, item, faction.get("species", ""), team, Vector2i(88, 56))
		"building":
			return Thumbnails.building(_engine.data, item, faction.get("species", ""), team, Vector2i(88, 56))
		ModuleRules.KIND:
			return Thumbnails.module(_engine.data, item, team, Vector2i(88, 56))
	return null


func _queue_row(text: String, color: Color, right: String, progress: float, kind: String = "", item: String = "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var pic := _item_thumb(kind, item)
	if pic != null:
		row.add_child(UiKit.thumb(pic, Vector2(44, 28)))
	else:
		row.add_child(UiKit.label("■", 12, color))
	var l := UiKit.label(text, 14, Palette.TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	row.add_child(l)
	if progress >= 0.0:
		var bar := SelectionCard._Bar.new()
		bar.frac = progress
		bar.color = color
		bar.custom_minimum_size = Vector2(70, 14)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(bar)
	row.add_child(UiKit.label(right, 12, Palette.TEXT_DIM))
	return row


func _mini_button(text: String, tip: String, action: Callable) -> Button:
	var b := UiKit.button(text, action)
	b.tooltip_text = tip
	b.disabled = not _interactive
	b.custom_minimum_size = Vector2(28, 0)
	b.add_theme_font_size_override("font_size", 13)
	return b


## The build menu: tabs of tiles (Buildings / Ships / Wonders).
func _build_card(planet: Planet) -> Control:
	var data := _engine.data
	var box := _card("")
	var options := EmpireRules.build_options(_engine, planet)
	var tabs_def := [["Buildings", options.filter(func(o: Dictionary) -> bool: return o["kind"] == "building")],
			["Ships", options.filter(func(o: Dictionary) -> bool: return o["kind"] == "unit")],
			["Wonders", options.filter(func(o: Dictionary) -> bool: return o["kind"] == "megaproject")]]
	if HexRules.enabled(_engine) and planet.has_colony():
		tabs_def.insert(1, ["Modules", options.filter(func(o: Dictionary) -> bool: return o["kind"] == ModuleRules.KIND)])
	var bar := TabBar.new()
	bar.focus_mode = Control.FOCUS_NONE
	for t: Array in tabs_def:
		bar.add_tab("%s (%d)" % [t[0], t[1].size()])
	bar.current_tab = clampi(_build_tab, 0, tabs_def.size() - 1)
	var tab_name: String = tabs_def[bar.current_tab][0]
	bar.tab_changed.connect(func(i: int) -> void:
		_build_tab = i
		_refresh())
	box.add_child(bar)
	var list: Array = tabs_def[bar.current_tab][1]
	if list.is_empty():
		var why := "Nothing to build here yet."
		if tab_name == "Ships" and not EmpireRules.has_shipyard(_engine, planet):
			why = "Ships need a shipyard (a colony building)."
		elif tab_name == "Modules":
			why = "Every module you know stands already. Research brings more kinds."
		elif tab_name == "Wonders":
			why = "Wonders come with research (megaprojects)."
		box.add_child(UiKit.label(why, 12, Palette.TEXT_DIM))
		return _finish(box)
	if tab_name == "Modules":
		var have := ModuleRules.modules_of(planet).size()
		box.add_child(UiKit.label("%d of %d running  ·  you pick the hex; neighbours decide the yield" % [have, ModuleRules.room(_engine, planet)], 12, Palette.TEXT_DIM))
	if tab_name == "Ships":
		# Civilian ships first, then warships cheapest first.
		list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var ca := Fleet.is_civilian_unit(data, a["id"])
			var cb := Fleet.is_civilian_unit(data, b["id"])
			if ca != cb:
				return ca
			return RoleRules.unit_cost(data, a["id"]) < RoleRules.unit_cost(data, b["id"]))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	box.add_child(grid)
	for o: Dictionary in list:
		grid.add_child(_tile(planet, o))
	return _finish(box)


## One build tile: a picture of the ship or building, its name, and its cost as pips (the full
## description is in the tooltip). Click queues it.
func _tile(planet: Planet, o: Dictionary) -> Button:
	var data := _engine.data
	var color := _kind_color(o["kind"], o["id"])
	var tag := ""
	if o["kind"] == "unit":
		var def: Dictionary = data.units[o["id"]]
		tag = RoleRules.class_of(def) if not Fleet.is_civilian_unit(data, o["id"]) else "civilian"
	var faction := _engine.state.faction(planet.owner)
	var team := Palette.team_color(faction.get("team", 0))
	var style: String = faction.get("species", "")
	var art: Variant = null
	match o["kind"]:
		"unit":
			art = Thumbnails.unit(data, o["id"], style, team, Vector2i(150, 84))
		"building":
			art = Thumbnails.building(data, o["id"], style, team, Vector2i(150, 84))
		ModuleRules.KIND:
			art = Thumbnails.module(data, o["id"], team, Vector2i(150, 84))
	if art == null:
		var icon := TechIcon.new("megaproject" if o["kind"] == "megaproject" else "building", color)
		icon.custom_minimum_size = Vector2(54, 54)
		art = icon
	var probe := QueueBuildCommand.new(planet.owner, planet.id, o["kind"], o["id"], o["body"])
	var error := _engine.validate(probe)
	var blocked := not error.is_empty()
	if o["kind"] == ModuleRules.KIND and not str(o["body"]).is_empty():
		tag = _short_yields(ModuleRules.forecast(_engine, o["id"], ModuleRules.cell_of(o["body"]))["yields"])
	var b := UiKit.picture_tile(art, o["name"], UiKit.cost_row(data, o["cost"], int(o["turns"]), 12, blocked),
			color, Vector2(TILE_W, TILE_H), tag, color)
	b.disabled = not _interactive or blocked
	if blocked:
		b.modulate = Color(1, 1, 1, 0.55)
	b.tooltip_text = "%s\n%s\n\n%s" % [o["name"], EmpireRules.cost_text(_engine, o["cost"]) + "  ·  %d turns" % int(o["turns"]), _tile_tip(o)] \
			+ ("\n\n" + error if blocked else ("\n\nQueued behind the current build: paid when it starts." if not planet.queue.is_empty() else ""))
	if o["kind"] == ModuleRules.KIND:
		b.pressed.connect(func() -> void: place_module_requested.emit(planet.id, o["id"]))
		return b
	b.pressed.connect(func() -> void:
		var count: int = 5 if Input.is_key_pressed(KEY_SHIFT) and o["kind"] == "unit" else 1
		var repeat: bool = (Input.is_key_pressed(KEY_CTRL) or Input.is_key_pressed(KEY_META)) and o["kind"] == "unit"
		command_requested.emit(QueueBuildCommand.new(planet.owner, planet.id, o["kind"], o["id"], o["body"], count, repeat)))
	return b


## "+3 cr" style tag: the best a module can do here, its strongest yield only.
func _short_yields(yields: Dictionary) -> String:
	var best := ""
	for k: String in yields:
		if best.is_empty() or float(yields[k]) > float(yields[best]):
			best = k
	if best.is_empty():
		return "guns"
	return "up to +%s" % String.num(float(yields[best]), 1).trim_suffix(".0") if best != HexRules.GROWTH else "growth"


func _module_tip(o: Dictionary) -> String:
	var def: Dictionary = _engine.data.modules[o["id"]]
	var lines := PackedStringArray([def.get("description", "")])
	if not (def.get("yields", {}) as Dictionary).is_empty():
		lines.append("Gives %s" % SiteLens.yields_text(_engine.data, def["yields"]))
	if int(def.get("pop_cap", 0)) > 0:
		lines.append("Room for %d more people" % int(def["pop_cap"]))
	if float(def.get("growth", 0.0)) > 0.0:
		lines.append("+%d%% growth" % roundi(float(def["growth"]) * 100.0))
	if def.has("defense_unit"):
		lines.append("Guns: fights for the colony when it is attacked")
	for rule: Dictionary in def.get("adjacent", []):
		lines.append("%s for each neighbouring hex of %s" % [SiteLens.yields_text(_engine.data, rule["yields"]), rule["text"]])
	return "\n".join(lines)


func _tile_tip(o: Dictionary) -> String:
	var data := _engine.data
	match o["kind"]:
		"building":
			return data.buildings[o["id"]].get("description", "")
		"megaproject":
			return data.megaprojects[o["id"]].get("description", "")
		ModuleRules.KIND:
			return _module_tip(o)
	var def: Dictionary = data.units[o["id"]]
	var desc: String = def.get("description", "")
	var summary := RoleRules.summary(data, def)
	if not summary.is_empty() and not Fleet.is_civilian_unit(data, o["id"]):
		desc = "%s: %s\n%s" % [RoleRules.profile(data, def)["name"], summary, desc]
	var pop_cost := int(def.get("strategic", {}).get("pop_cost", 0))
	if pop_cost > 0:
		desc += "\nCosts %d population." % pop_cost
	return desc


func _kind_color(kind: String, item: String) -> Color:
	if kind == "unit":
		return KIND_COLORS["civilian"] if Fleet.is_civilian_unit(_engine.data, item) else KIND_COLORS["warship"]
	if kind == ModuleRules.KIND:
		return Color(_engine.data.modules[item]["color"])
	return KIND_COLORS.get(kind, Palette.TEXT)


func _item_name(kind: String, item: String) -> String:
	match kind:
		"building":
			return _engine.data.buildings[item]["name"]
		"megaproject":
			return _engine.data.megaprojects[item]["name"]
		ModuleRules.KIND:
			return _engine.data.modules[item]["name"]
	return _engine.data.units[item]["name"]


func _item_source(kind: String, item: String) -> Dictionary:
	match kind:
		"building":
			return _engine.data.buildings[item]
		"megaproject":
			return _engine.data.megaprojects[item]
		ModuleRules.KIND:
			return _engine.data.modules[item]
	return _engine.data.units[item].get("strategic", {})


func _item_turns(kind: String, item: String) -> int:
	var src := _item_source(kind, item)
	return int(src.get("turns", src.get("build_turns", 1)))


func _item_cost(kind: String, item: String) -> Dictionary:
	return EmpireRules.item_cost(_engine, kind, item)


static func _queue_name(data: DataRegistry, planet: Planet) -> String:
	var q := planet.queue
	match q["kind"]:
		"building":
			return data.buildings[q["item"]]["name"]
		"megaproject":
			return data.megaprojects[q["item"]]["name"]
		ModuleRules.KIND:
			return data.modules[q["item"]]["name"]
	return data.units[q["item"]]["name"]


## A deposit as a short tag: a diamond in the resource's colour, its name and richness pips
## ("◆ Rare Elements ●●○").
static func deposit_tag(data: DataRegistry, resource: String, richness: int) -> String:
	var pips := "●".repeat(richness) + "○".repeat(maxi(3 - richness, 0))
	return UiKit.color_tag("◆ %s %s" % [DepositRules.resource_name(data, resource), pips], DepositRules.color(data, resource))


## A body's deposits as the viewer knows them, one line each, with what taps them (or would):
## "Deposits: ?" until surveyed.
static func deposit_lines(engine: GalaxyEngine, viewer: String, planet: Planet, b: Dictionary) -> String:
	var data := engine.data
	if not engine.is_surveyed(viewer, planet):
		return UiKit.color_tag("Deposits: ?", Palette.TEXT_DIM)
	var deposits := engine.known_deposits(viewer, planet, b)
	if deposits.is_empty():
		return UiKit.color_tag("No strategic deposits.", Palette.TEXT_DIM)
	var lines := PackedStringArray()
	var extraction := DepositRules.extraction(data, b)
	for k: String in deposits:
		var richness := int(deposits[k])
		var line := "%s  %s" % [deposit_tag(data, k, richness), UiKit.color_tag("(%s)" % DepositRules.richness_word(richness), Palette.TEXT_DIM)]
		if extraction.has(k):
			var by: Array = b["buildings"].filter(func(x: String) -> bool: return k in data.buildings[x].get("extracts", []))
			line += "  tapped by %s: %s" % [data.buildings[by[0]]["name"], UiKit.color_tag("%+d a turn" % int(extraction[k]), Palette.GOOD)]
			if planet.is_blockaded():
				line += UiKit.color_tag(" (halted by the blockade)", Palette.BAD)
		else:
			var names := PackedStringArray()
			for id in DepositRules.extractors_for(engine, b, k):
				var req: String = data.buildings[id].get("requires_tech", "")
				var locked := not req.is_empty() and req not in engine.state.known_techs(viewer)
				names.append(data.buildings[id]["name"] + (" (needs %s)" % data.techs[req]["name"] if locked else ""))
			line += UiKit.color_tag("  untapped%s" % ((": " + " or ".join(names) + " would extract %d a turn" % richness) if not names.is_empty() else ""), Palette.TEXT_DIM)
		lines.append(line)
	return "\n".join(lines)


## "Population 5 / 8   ·   growth +0.8/turn, next in 4 turns" for a colony body.
static func _population_text(engine: GalaxyEngine, b: Dictionary, faction_id: String, planet: Planet = null) -> String:
	var cap := EmpireRules.pop_cap(engine, b, faction_id)
	var current := EmpireRules.pop(b)
	var text := "Population [b]%d / %d[/b]" % [current, cap]
	if current >= cap:
		return text + UiKit.color_tag("   ·   full", Palette.TEXT_DIM)
	var rate := EmpireRules.growth_rate(engine, b, faction_id, planet)
	var progress := "%d/%d" % [floori(float(b.get("growth", 0.0))), ceili(EmpireRules.growth_cost(engine, current))]
	return text + UiKit.color_tag("   ·   growth %+.1f/turn (%s), next pop in %d turns" % [rate, progress,
			EmpireRules.turns_to_grow(engine, b, faction_id, planet)], Palette.GOOD)
