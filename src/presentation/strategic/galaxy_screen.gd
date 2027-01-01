extends Node2D
## Galaxy (strategic) screen. Wires a GalaxyEngine to input, AI and visuals,
## from the player's faction's point of view (fog of war).
##
## Battles: when one involves the player, a dialog offers Fight or
## Auto-resolve. "Fight" emits battle_requested; the owner (Game) shows the
## tactical BattleScreen and calls on_battle_finished() afterwards. Without an
## owner (running this scene alone with F6) battles are auto-resolved.

## Ask the owner to show a tactical battle.
signal battle_requested(scenario: Dictionary, battle_seed: int)
## Internal: the owner handed back a finished battle.
signal battle_returned(engine: BattleEngine)
## The player chose "Main menu" in the in-game menu.
signal main_menu_requested
## The player chose a save to load (the owner loads it via load_campaign()).
signal load_requested(slot: String)


@export var campaign_id := "new_game"
## 0 picks a random seed each campaign.
@export var rng_seed := 0
## Start a campaign on _ready (running this scene alone). Game turns it off.
@export var auto_start := true
## Autoplay: the AI also plays the player's faction (press A).
@export var autoplay := false
## In autoplay, play battles involving the player on the battle screen
## (with autoplay there too) instead of auto-resolving them.
@export var watch_battles := false

@onready var map_view: GridMapView = $MapView
@onready var planets_layer: Node2D = $MapView/Planets
@onready var fleets_layer: Node2D = $MapView/Fleets
@onready var anomalies_layer: Node2D = $MapView/Anomalies
@onready var fx: FxLayer = $MapView/Fx
@onready var hud: GalaxyHud = $HUD/Hud

var data: DataRegistry
var engine: GalaxyEngine
var ai := GalaxyAI.new()
var player_faction := ""
var board: GalaxyBoard
var selected_fleet := ""
var selected_planet := ""
var selected_anomaly := ""
## Species the player chose ("" = the campaign's). The player's faction takes
## its species and empire name; an AI faction of that species swaps with the
## player's original one so every species stays unique.
var player_species := ""
## Optional override of the campaign's permadeath setting (true/false), or null.
var permadeath_override: Variant = null

var _busy := false
## Renown levels whose legacy cards have been put before the player (RenownRules).
var _legacy_shown := 0
var _horizon_key := ""
## First contacts made during an AI turn, shown when the player's turn starts.
var _queued_contacts: Array[String] = []
## Rivals that gave up a system the player fought them for during their own turn: shown at the next one.
var _queued_yields: Array[String] = []
## Peace offers already presented ("from>to@turn").
var _offers_shown: Dictionary = {}
## True while the opening events play, before the campaign briefing is shown.
var _opening := false
## Story milestones whose briefing the player has seen (StoryRules).
var _story_shown: Dictionary = {}
var _last_autosave_turn := -1
## Ships picked for detaching (D); while non-empty, clicks place the new fleet.
var _split_ships: Array[String] = []
var _hover: Variant = null
## A campaign definition to start instead of campaign_id once.
var campaign_override: Dictionary = {}
## Player automation (automated ships, auto-explore, governors) and a per-turn safety cap.
var _automation := Automation.new()
## State changes seen (each played command), for caching per-refresh lookups.
var _state_version := 0
## Fleets told to sit out this turn (Z): fleet id -> turn.
var _skipped: Dictionary = {}
## Detaching part of a stack: uid -> ships going.
var _split_counts: Dictionary = {}
var _attention_key := ""
var _attention_cache: Array = []
var _auto_steps := 0
var _reach: Dictionary = {}
## Gate jump destinations of the selected fleet (its owner's Jump Gates).
var _gate_cells: Array[Vector2i] = []
var _attack_cells: Array[Vector2i] = []
var _visible: Dictionary = {}
## Bumped on restart so coroutines from the previous campaign stop.
var _token := 0


func _ready() -> void:
	data = DataRegistry.get_default()
	for e in data.errors:
		push_error("Content: " + e)
	hud.end_turn_pressed.connect(_on_end_turn_pressed)
	hud.galaxy_pressed.connect(func() -> void: _open_sector_map(""))
	hud.sector_map.system_selected.connect(_focus_system)
	hud.system_tab_pressed.connect(_focus_system)
	hud.sector_map.jump_requested.connect(func(fleet_id: String, system_id: String) -> void:
		_submit(JumpCommand.new(player_faction, fleet_id, system_id)))
	hud.sector_map.closed.connect(_refresh)
	hud.card_action.connect(func(id: String) -> void:
		if id == "open_planet" and not selected_planet.is_empty():
			_open_system(selected_planet)
		elif id == "governor" and engine.state.planets.has(selected_planet):
			var gp: Planet = engine.state.planets[selected_planet]
			gp.auto_build = not gp.auto_build
			_state_version += 1
			if not _busy and _is_human_turn():
				_continue(_token)
			else:
				_refresh()
		else:
			_on_card_action(id))
	hud.main_action_pressed.connect(func() -> void:
		if not hud.system_view.visible:
			_space_pressed(false))
	hud.heroes_pressed.connect(_toggle_roster)
	hud.empire_pressed.connect(_toggle_empire)
	hud.empire.command_requested.connect(_on_empire_command)
	hud.empire.closed.connect(_refresh)
	hud.empire.governor_toggled.connect(func(_id: String, _on: bool) -> void: _state_version += 1)
	hud.roster.command_requested.connect(_on_roster_command)
	hud.roster.closed.connect(_refresh)
	hud.system_view.command_requested.connect(_on_system_command)
	hud.system_view.send_ship_requested.connect(func(uid: String) -> void:
		hud.system_view.close()
		_start_send(uid))
	hud.system_view.place_module_requested.connect(_start_placing)
	hud.system_view.closed.connect(_refresh)
	hud.system_view.end_turn_requested.connect(func() -> void:
		if not _busy and _is_human_turn():
			hud.system_view.close()
			_on_end_turn_pressed())
	hud.system_view.next_system_requested.connect(func() -> void:
		# The next colony with nothing to build (after the one shown), else close.
		var shown := hud.system_view.shown_planet()
		var idle: Array = _attention_targets().filter(func(t: Variant) -> bool: return t is Planet)
		var next: Planet = null
		for i in idle.size():
			if (idle[i] as Planet).id == shown:
				next = idle[(i + 1) % idle.size()]
		if next == null and not idle.is_empty():
			next = idle[0]
		if next != null and next.id != shown:
			_open_system(next.id)
		else:
			hud.system_view.close())
	hud.system_view.governor_toggled.connect(func(_planet_id: String, on: bool) -> void:
		_state_version += 1
		if on and not _busy and _is_human_turn():
			_continue(_token))  # an idle colony picks something right away
	hud.research_pressed.connect(_toggle_tech_tree)
	hud.renown_pressed.connect(_open_legacy)
	hud.legacy.chosen.connect(func(id: String) -> void: _submit(ChooseLegacyCommand.new(player_faction, id)))
	hud.legacy.closed.connect(_refresh)
	hud.delve.sound = fx.play_sound
	hud.horizon.entry_pressed.connect(_go_to)
	hud.incoming.order_pressed.connect(func(id: String, action: String) -> void: _submit(WarbandCommand.new(player_faction, id, action)))
	hud.incoming.show_pressed.connect(func(cell: Vector2i) -> void:
		board.focus_cell(cell)
		_refresh())
	hud.minimap.jump_requested.connect(func(pixel: Vector2) -> void:
		if board != null:
			board.center_on_pixel(pixel))
	hud.tech_tree.command_requested.connect(_on_tech_command)
	hud.tech_tree.closed.connect(_refresh)
	hud.empire.tech_tree_requested.connect(_toggle_tech_tree)
	hud.empire.contact_requested.connect(_on_contact_requested)
	hud.diplomacy.command_requested.connect(_on_diplomacy_command)
	hud.empire.system_requested.connect(func(planet_id: String) -> void:
		hud.empire.visible = false
		_open_system(planet_id))
	hud.menu_pressed.connect(_open_menu)
	hud.settings_closed.connect(func() -> void:
		# Apply a changed map view right away.
		var look_changed: bool = board is GalaxyBoard3D and board._hq != BoardGeometry.high_quality()
		if engine != null and ((board is GalaxyBoard3D) != (GameSettings.galaxy_view == "3d") or look_changed):
			_build_board()
		_refresh())
	get_viewport().size_changed.connect(_fit_map)
	if auto_start:
		start_campaign()


func start_campaign() -> void:
	var token := _begin(GalaxyEngine.from_campaign(data, _campaign_with_species(), rng_seed))
	if permadeath_override != null:
		engine.state.permadeath = permadeath_override
	_busy = true
	_opening = true  # contacts made by the opening wait until after the campaign briefing
	await _play(engine.start(), token)
	_opening = false
	if token != _token:
		return
	_fit_map()  # now that the starting area is explored
	if not autoplay and engine.campaign.has("briefing"):
		hud.set_hint("")
		hud.ask(engine.campaign.get("name", campaign_id), engine.campaign["briefing"], [{"id": "begin", "label": "Begin"}],
				Vector2(640, 470))
		await hud.dialog_choice
		if token != _token:
			return
	await _continue(token)


func _campaign_with_species() -> Variant:
	if not campaign_override.is_empty():
		var def := campaign_override
		campaign_override = {}
		return def
	if player_species.is_empty():
		return campaign_id
	return SpeciesNaming.with_player_species(data.campaigns[campaign_id], player_species, data)


## Continues a saved campaign (see GalaxySave). Saves are made between turns,
## so play picks up at the start of the player's turn.
func load_campaign(loaded: GalaxyEngine, p_campaign_id: String, label: String = "") -> void:
	campaign_id = p_campaign_id
	autoplay = false
	var token := _begin(loaded)
	_last_autosave_turn = engine.state.turn_number
	_sync_views()
	_fit_map()
	hud.log_line("\n[b]Turn %d[/b]  %s" % [engine.state.turn_number, UiKit.color_tag("Loaded %s" % label, Palette.TEXT_DIM)])
	await _continue(token)


## Swaps in an engine and resets the screen around it. Returns the new token.
func _begin(new_engine: GalaxyEngine) -> int:
	_token += 1
	selected_fleet = ""
	selected_planet = ""
	selected_anomaly = ""
	_hover = null
	_last_autosave_turn = -1
	hud.roster.visible = false
	hud.empire.visible = false
	hud.diplomacy.visible = false
	_legacy_shown = 0
	_horizon_key = ""
	hud.legacy.visible = false
	hud.delve.visible = false
	hud.toasts.clear()
	_queued_contacts.clear()
	_queued_yields.clear()
	_offers_shown.clear()
	_story_shown.clear()
	hud.close_dialog()
	ai = GalaxyAI.new()
	engine = new_engine
	player_faction = engine.state.factions[0]["id"]
	for f in engine.state.factions:
		if f["controller"] == "player":
			player_faction = f["id"]
			break
	$Background/Backdrop.configure(engine.campaign.get("backdrop", {}), 5.0)
	_build_board()
	hud.clear_log()
	hud.set_objective(engine.campaign.get("description", ""))
	hud.log_line(UiKit.color_tag("%s  (seed %d)" % [engine.campaign.get("name", campaign_id), engine.state.seed_value], Palette.TEXT_DIM))
	return _token


## (Re)creates the map view for view_mode and brings it up to date.
func _build_board() -> void:
	var showing := ""
	if board != null:
		if board.engine == engine:
			showing = board.shown_system  # 2D <-> 3D: stay in the same star system
		board.teardown()
		board.queue_free()
	map_view.visible = false
	GameSettings.ensure_loaded()
	board = GalaxyBoard3D.new() if GameSettings.galaxy_view == "3d" \
			else GalaxyBoard2D.new(map_view, planets_layer, fleets_layer, anomalies_layer, fx)
	add_child(board)
	board.shown_system = showing
	board.setup(engine, data, player_faction)
	board.system_shown.connect(_on_system_shown)
	# The 3D map on Forward+ draws its own sky; the 2D nebula backdrop would cover it.
	$Background.visible = not (board is GalaxyBoard3D and BoardGeometry.high_quality())
	hud.minimap.setup(engine, board, player_faction)
	hud.set_sector(engine.is_sector())
	_sync_views()
	_fit_map()


func _switch_view() -> void:
	if _busy:
		hud.set_hint("Switch views between turns")
		return
	GameSettings.galaxy_view = "2d" if GameSettings.galaxy_view == "3d" else "3d"
	GameSettings.save()
	_build_board()
	_refresh()


## Called by the owner when a battle requested via battle_requested is over.
func on_battle_finished(battle: BattleEngine) -> void:
	battle_returned.emit(battle)


# --- Turn driving -------------------------------------------------------------

func _is_human_turn() -> bool:
	return not autoplay and engine.controller_of(engine.current_faction_id()) == "player"


## Runs AI turns and battles until the player has to act or the game ends.
func _continue(token: int) -> void:
	_busy = true
	_refresh()
	while token == _token and not engine.state.is_over:
		if player_faction in engine.state.eliminated and not autoplay:
			_busy = false
			_game_over()
			return
		if engine.has_pending_battle():
			await _resolve_battle(token)
			continue
		if engine.has_pending_mission():
			await _resolve_mission(token)
			continue
		if engine.has_pending_delve() and _is_human_turn():
			await _resolve_delve(token)
			continue
		if engine.has_pending_event() and _is_human_turn():
			await _resolve_event(token)
			continue
		if _is_human_turn():
			await _flush_diplomacy(token)
			if token != _token:
				return
			# Automated ships, explorers and governors act first (Automation).
			var auto_cmd: GalaxyCommand = _automation.next_command(engine, player_faction) if not autoplay and _auto_steps < 60 else null
			if auto_cmd != null:
				_auto_steps += 1
				var auto_result := engine.submit(auto_cmd)
				if auto_result.ok:
					await _play(auto_result.events, token)
				continue
			_auto_steps = 0
			break
		var result := engine.submit(ai.decide(engine))
		if not result.ok:
			result = engine.submit(EndFactionTurnCommand.new(engine.current_faction_id()))
		await _play(result.events, token)
		if is_inside_tree():
			await get_tree().process_frame
	if token != _token:
		return
	_busy = false
	if _is_human_turn() and not engine.state.is_over and engine.state.turn_number != _last_autosave_turn:
		_last_autosave_turn = engine.state.turn_number
		var error := GalaxySave.write(GalaxySave.AUTOSAVE, engine, campaign_id)
		if not error.is_empty():
			hud.log_line(UiKit.color_tag("Autosave failed: " + error, Palette.BAD))
	if _is_human_turn():
		_auto_next_fleet()
	_refresh()
	if _is_human_turn() and not engine.state.is_over and RenownRules.enabled(engine):
		var level: int = RenownRules.of(engine, player_faction)["level"]
		if level > _legacy_shown and not RenownRules.offer(engine, player_faction).is_empty() and not hud.system_view.visible:
			_legacy_shown = level
			_open_legacy()


## The renown overlay: cards to choose, or what the empire is known for.
func _open_legacy() -> void:
	if RenownRules.enabled(engine) and not hud.is_dialog_open():
		if not RenownRules.offer(engine, player_faction).is_empty():
			fx.play_sound("fanfare")
		hud.legacy.show_renown(engine, player_faction, not _busy and _is_human_turn())


## Jumps to what a horizon tile or a toast is about.
func _go_to(e: Dictionary) -> void:
	if e.get("kind", "") == "tech":
		_toggle_tech_tree()
	elif e.get("kind", "") == "renown":
		_open_legacy()
	elif e.has("cell"):
		board.focus_cell(e["cell"])
		_refresh()
	elif engine.state.planets.has(e.get("planet", "")):
		var planet: Planet = engine.state.planets[e["planet"]]
		if planet.owner == player_faction and not _busy:
			_open_system(planet.id)
		else:
			board.focus_cell(planet.cell)
	elif engine.state.fleets.has(e.get("fleet", "")):
		var fleet: Fleet = engine.state.fleets[e["fleet"]]
		if fleet.in_transit():
			_open_sector_map("")
		else:
			board.focus_cell(fleet.cell)
			if fleet.owner == player_faction:
				selected_fleet = fleet.id
				selected_planet = ""
			_refresh()


## Good news with a picture (ToastStack) for what one of the player's events brought.
func _toast(e: Dictionary) -> void:
	if autoplay or _opening:
		return
	var s := engine.state
	var entry := {}
	var kicker := ""
	var text := ""
	var big := false
	var planet: Planet = s.planets.get(e.get("planet", ""))
	var here := planet.name if planet != null else ""
	var ours: bool = e.get("faction", planet.owner if planet != null else "") == player_faction
	if not ours and e["type"] not in [GalaxyEvents.FLEET_ARRIVED, GalaxyEvents.HERO_LEVELED]:
		return
	match e["type"]:
		GalaxyEvents.TECH_RESEARCHED:
			entry = {"kind": "tech", "item": e["tech"], "title": data.techs[e["tech"]]["name"]}
			kicker = "Breakthrough"
			text = str(data.techs[e["tech"]].get("description", ""))
			big = true
		GalaxyEvents.BUILDING_COMPLETED:
			entry = {"kind": "building", "item": e["building"], "title": data.buildings[e["building"]]["name"]}
			kicker = "Built"
			text = here
		GalaxyEvents.MODULE_COMPLETED:
			entry = {"kind": "module", "item": e["module"], "title": data.modules[e["module"]]["name"]}
			kicker = "Module running"
			text = here
		GalaxyEvents.SHIP_COMPLETED:
			entry = {"kind": "unit", "item": e["unit"], "title": e["ship"] if Fleet.is_civilian_unit(data, e["unit"]) else data.units[e["unit"]]["name"]}
			kicker = "Launched"
			text = "from %s" % here
			if e.get("deployed", false):
				kicker = "Waits in dock"
				text = "Raiders near %s" % here if not engine._safe_to_launch(planet, player_faction) else "No room beside %s" % here
			elif Fleet.is_civilian_unit(data, e["unit"]):
				kicker = "Ready for orders"
				text = "beside %s" % here
			if s.fleets.has(e["fleet"]):
				entry["fleet"] = e["fleet"]
		GalaxyEvents.JOB_COMPLETED:
			entry = {"kind": "job", "item": e["building"], "title": data.buildings[e["building"]]["name"]}
			kicker = "Claimed" if e.get("claimed", false) else "Built"
			text = here
		GalaxyEvents.COLONY_FOUNDED, GalaxyEvents.STATION_FOUNDED:
			if e["type"] == GalaxyEvents.COLONY_FOUNDED and planet != null and planet.bodies[0]["type"] == SiteRules.TYPE:
				return
			entry = {"kind": "building", "item": "colony", "title": here}
			kicker = "New station" if e["type"] == GalaxyEvents.STATION_FOUNDED else "New colony"
			text = "The lights are on."
			big = true
		GalaxyEvents.POP_GREW:
			if not e.get("new_slot", false):
				return
			entry = {"kind": "pop", "title": "%s: %d people" % [here, int(e["pop"])]}
			kicker = "Growing"
			text = "Room for another building"
		GalaxyEvents.SYSTEM_CHARTED:
			entry = {"kind": "arrival", "title": engine.system_def(e["system"]).get("name", "?")}
			kicker = "Star system charted"
		GalaxyEvents.HERO_LEVELED:
			var hero: Hero = s.heroes[e["hero"]]
			if hero.owner != player_faction:
				return
			entry = {"kind": "renown", "title": "%s, level %d" % [hero.name, int(e["level"])], "fleet": hero.fleet_id}
			kicker = "Hero"
			text = "New skill" if not (e.get("skills", []) as Array).is_empty() else "Stronger"
		GalaxyEvents.FLEET_ARRIVED:
			var fleet: Fleet = s.fleets.get(e["fleet"])
			if fleet == null or fleet.owner != player_faction:
				return
			entry = {"kind": "arrival", "title": fleet.name, "fleet": fleet.id}
			kicker = "Arrived"
			text = engine.system_def(e["system"]).get("name", "?")
		GalaxyEvents.CONVOY_DELIVERED:
			entry = {"kind": "pop", "title": "+%d credits" % int(e["credits"])}
			kicker = "Convoy delivered"
			text = here
		GalaxyEvents.SALVAGED:
			entry = {"kind": "salvage", "title": ", ".join(_amounts(e["salvage"])), "cell": e["cell"]}
			kicker = "Salvage"
			text = "from the wrecks" if str(e["item"]).is_empty() else "and %s" % data.items[e["item"]]["name"]
		GalaxyEvents.PRIVATEERS_HIRED:
			entry = {"kind": "arrival", "title": "%d ships on turn %d" % [int(e["ships"]), int(e["arrive"])], "fleet": e["fleet"]}
			kicker = "Privateers hired"
			text = "They fight beside the world"
		GalaxyEvents.LEGACY_CHOSEN:
			var card: Dictionary = data.renown["legacies"][e["legacy"]]
			entry = {"kind": "renown", "title": card["name"]}
			kicker = "Your legacy"
			text = ", ".join(PackedStringArray(e["lines"])) if not (e["lines"] as Array).is_empty() else RenownRules.text(engine, e["legacy"], int(e["level"]))
			big = true
		_:
			return
	if planet != null and not entry.has("fleet"):
		entry["planet"] = planet.id
	hud.toasts.push(HorizonStrip.picture(engine, player_faction, entry, Vector2(88, 60) if big else Vector2(64, 44)), kicker, entry["title"], text,
			HorizonStrip.color_of(engine, entry), _go_to.bind(entry), big)
	if big:
		fx.play_sound("good")


func _amounts(amounts: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for k: String in amounts:
		if int(amounts[k]) != 0:
			out.append("+%d %s" % [int(amounts[k]), DepositRules.resource_name(data, k).to_lower()])
	return out


## Warbands (WarbandRules): the banners and what they say. Only the player's own business.
func _warband_news(e: Dictionary) -> void:
	if autoplay or engine.state.is_over:
		return
	var planet: Planet = engine.state.planets.get(e.get("planet", ""))
	var here := planet.name if planet != null else "?"
	if e["type"] == GalaxyEvents.RELIEF_SENT:
		if e["for"] == player_faction and e["faction"] != player_faction:
			fx.play_sound("good")
			await hud.alarm("%s to the rescue" % str(engine.state.faction(e["faction"])["name"]).to_upper(), "%d ships set course for %s: there on turn %d" % [
					int(e["ships"]), here, int(e["arrive"])], Color(0.35, 0.85, 1.0), 1.7)
		return
	if e["type"] == GalaxyEvents.RELIEF_REFUSED:
		if e["faction"] == player_faction:
			hud.ask("Nobody can come", "\n".join(e["reasons"] if not (e["reasons"] as PackedStringArray).is_empty() else PackedStringArray(["You haven't met anyone who could."])),
					[{"id": "ok", "label": "Then we stand alone"}], Vector2(560, 260))
			await hud.dialog_choice
		return
	if e["faction"] != player_faction:
		return
	match e["type"]:
		GalaxyEvents.WARBAND_SIGHTED:
			fx.play_sound("alarm")
			var turns := maxi(int(e["arrive"]) - engine.state.turn_number, 0)
			await hud.alarm("INCOMING", "%s are coming for %s: %s" % [e["name"], here, "%d turns" % turns if turns != 1 else "next turn"], IncomingPanel.RED, 2.4)
		GalaxyEvents.WARBAND_ARRIVED:
			fx.play_sound("alarm")
			board.focus_cell(e["cell"])
			_sync_views()
			await hud.alarm("THEY ARE HERE", "%s come out of the dark off %s" % [e["name"], here], IncomingPanel.RED)
		GalaxyEvents.WARBAND_OVER:
			_sync_views()
			match e["outcome"]:
				WarbandRules.BROKEN:
					fx.play_sound("fanfare")
					await hud.alarm("WARBAND BROKEN", "%s is beaten.  Bounty: %s" % [e["warlord"], ", ".join(_amounts(e["bounty"]))], Palette.GOOD, 2.6)
				WarbandRules.SACKED:
					await hud.alarm("%s SACKED" % here.to_upper(), "%s got through. Its modules are dark for %d turns." % [e["name"], int(data.warbands["sack"]["offline_turns"])], IncomingPanel.RED, 2.6)
				_:
					await hud.alarm("THEY TURN BACK", "%s has found no way in" % e["warlord"], Palette.ACTIVE)


## A friend's world is about to be raided: pick a fleet to send, or don't.
func _offer_relief(warband_id: String) -> void:
	var band: Dictionary = engine.state.warbands.get(warband_id, {})
	if band.is_empty() or _busy or hud.is_dialog_open():
		return
	var them := engine.state.faction(band["target"])
	var planet: Planet = engine.state.planets[band["planet"]]
	var r := WarbandRules.report(engine, player_faction, band)
	var choices: Array[Dictionary] = []
	var fleets := engine.state.fleets_of(player_faction)
	fleets.sort_custom(func(a: Fleet, b: Fleet) -> bool: return a.strength(data) > b.strength(data))
	for f in fleets:
		if choices.size() < 4 and WarbandRules.order_error(engine, WarbandCommand.new(player_faction, warband_id, "relieve", f.id)).is_empty():
			choices.append({"id": f.id, "label": "%s (%d)" % [f.name, roundi(f.strength(data))], "tooltip": "%d ships" % f.ship_total()})
	choices.append({"id": "", "label": "Not this time"})
	var body := "%s of raiders reaches [b]%s[/b] in %d turns.\n%s stand guard with a strength of %d.\n\nA fleet you send flies straight there and fights beside theirs. They will not forget it." % [
			r["size"], planet.name, int(r["turns"]), them["name"], roundi(float(r["guard"]))]
	if choices.size() == 1:
		body += "\n\n" + UiKit.color_tag(WarbandRules.order_error(engine, WarbandCommand.new(player_faction, warband_id, "relieve", fleets[0].id if not fleets.is_empty() else "")), Palette.BAD)
	hud.ask("%s ask for help" % them["name"], body, choices, Vector2(720, 300))
	var choice: String = await hud.dialog_choice
	if not choice.is_empty():
		_submit(WarbandCommand.new(player_faction, warband_id, "relieve", choice))


## Threat markers, the alert at the screen's edges and the incoming panel.
func _refresh_alert(human: bool) -> void:
	hud.incoming.set_bands(engine, player_faction, human)
	var marks: Array = []
	var level := 0.0
	for band: Dictionary in WarbandRules.against(engine, player_faction):
		var planet: Planet = engine.state.planets.get(band["planet"])
		if planet == null:
			continue
		var turns := WarbandRules.turns_left(engine, band)
		level = maxf(level, 1.0 if int(band["landed"]) > 0 or turns <= 0 else (0.7 if turns == 1 else (0.4 if turns == 2 else 0.0)))
		var lead: Fleet = engine.state.fleets.get(band["fleets"][0])
		marks.append({"cell": planet.cell, "reticle": true, "turns": turns, "color": IncomingPanel.RED, "text": band["name"],
				"from": WarbandRules.arrival_cell(engine, lead) if lead != null and lead.in_transit() else null})
		for f: Fleet in engine.state.fleets.values():
			if f.in_transit() and f.transit.get("relief", "") == band["id"]:
				var side := planet.cell + Vector2i(-3, 3) if marks.size() % 2 == 1 else planet.cell + Vector2i(3, 0)
				marks.append({"cell": planet.cell, "turns": maxi(int(f.transit["arrive"]) - engine.state.turn_number, 0),
						"color": Color(0.4, 0.9, 1.0), "text": f.name, "from": side if board.shows_cell(side) else null})
	board.set_threats(marks)
	hud.set_alert(level)


## Like Civ: once the selected fleet is done for the turn (out of moves, sent somewhere, or told to
## wait), hand over to the next fleet still waiting for orders. A fleet with moves left stays selected.
func _auto_next_fleet() -> void:
	if not selected_planet.is_empty() or hud.system_view.visible:
		return
	var current: Fleet = engine.state.fleets.get(selected_fleet)
	var waiting := _attention_targets().filter(func(t: Variant) -> bool: return t is Fleet)
	if current != null and (current.owner != player_faction or waiting.has(current)):
		return
	if waiting.is_empty():
		return
	_cycle(waiting)


func _submit(cmd: GalaxyCommand) -> void:
	if _busy:
		return
	var result := engine.submit(cmd)
	if not result.ok:
		hud.set_hint(result.error)
		return
	var token := _token
	_busy = true
	await _play(result.events, token)
	if token == _token:
		await _continue(token)


func _resolve_battle(token: int) -> void:
	var b := engine.state.pending_battle
	var attacker: Fleet = engine.state.fleets[b["attacker"]]
	var defender: Fleet = engine.state.fleets.get(b.get("defender", ""))
	var defending_faction: String = defender.owner if defender != null else engine.state.planet_at(b["cell"]).owner
	var involves_player := attacker.owner == player_faction or defending_faction == player_faction
	var ask_player := involves_player and not autoplay
	var fight := autoplay and watch_battles and involves_player
	if ask_player:
		board.focus_cell(b["cell"])  # it may be in another system
		var preview := _battle_preview(b, attacker, defender)
		hud.ask("Battle %s" % engine.location_phrase(b["cell"]), preview,
				[{"id": "fight", "label": "Fight"}, {"id": "auto", "label": "Auto-resolve"}], Vector2(700, 470),
				_versus_strip(attacker, defender, engine.state.planet_at(b["cell"])))
		_show_odds(engine.pending_battle_scenario(), engine.state.faction(player_faction)["team"], preview)
		var choice: String = await hud.dialog_choice
		if token != _token:
			return
		fight = choice == "fight"

	var events: Array[Dictionary]
	if fight and not battle_requested.get_connections().is_empty():
		battle_requested.emit(engine.pending_battle_scenario(), engine.next_battle_seed())
		var battle: BattleEngine = await battle_returned
		if token != _token:
			return
		events = engine.resolve_pending_battle(battle)
	else:
		events = engine.auto_resolve_pending_battle()
	await _play(events, token)
	if ask_player and token == _token and not engine.state.is_over:
		var resolved: Dictionary = {}
		for e in events:
			if e["type"] == GalaxyEvents.BATTLE_RESOLVED:
				resolved = e
				break
		var title := "Battle report"
		if not resolved.is_empty():
			title = "Victory" if resolved["winner"] == player_faction else ("Draw" if resolved["winner"] == "" else "Defeat")
		hud.ask(title, _battle_report(events), [{"id": "ok", "label": "Continue"}], Vector2(700, 340),
				_report_strip(resolved) if not resolved.is_empty() else null)
		await hud.dialog_choice


func _resolve_mission(token: int) -> void:
	var fleet := engine.pending_mission_fleet()
	var mission := engine.pending_mission_def()
	var players := fleet.owner == player_faction
	var ask_player := players and not autoplay
	var choice := "auto"
	if autoplay and watch_battles and players:
		choice = "launch"
	if ask_player:
		var briefing := _mission_briefing(fleet, mission)
		hud.ask(mission.get("name", "Mission"), briefing,
				[{"id": "launch", "label": "Launch mission"}, {"id": "auto", "label": "Auto-resolve"},
				 {"id": "leave", "label": "Not now"}], Vector2(760, 470), _mission_strip(fleet, mission))
		_show_odds(engine.pending_mission_scenario(), engine.state.faction(player_faction)["team"], briefing)
		choice = await hud.dialog_choice
		if token != _token:
			return

	var events: Array[Dictionary]
	if choice == "leave":
		events = engine.decline_pending_mission()
	elif choice == "launch" and not battle_requested.get_connections().is_empty():
		battle_requested.emit(engine.pending_mission_scenario(), engine.next_battle_seed())
		var battle: BattleEngine = await battle_returned
		if token != _token:
			return
		events = engine.resolve_pending_mission(battle)
	else:
		events = engine.auto_resolve_pending_mission()
	await _play(events, token)
	_refresh()
	if ask_player and choice != "leave" and token == _token and not engine.state.is_over:
		var resolved: Dictionary = {}
		for e in events:
			if e["type"] == GalaxyEvents.MISSION_RESOLVED:
				resolved = e
				break
		var title := "Mission report"
		if not resolved.is_empty():
			title = "Mission complete" if resolved["success"] else "Mission failed"
		hud.ask(title, _mission_report(events), [{"id": "ok", "label": "Continue"}], Vector2(680, 380),
				_mission_report_strip(resolved, fleet) if not resolved.is_empty() else null)
		await hud.dialog_choice


## The player's galactic event: a dialog with the choices (costs and effects in
## the hint), then a report of what happened.
func _resolve_event(token: int) -> void:
	var pending := engine.state.pending_event
	var def: Dictionary = data.events[pending["event"]]
	var offered := EventRules.choices(engine, player_faction, pending)
	var lines := PackedStringArray([EventRules.fill(engine, def["text"], pending.get("planet", "")), ""])
	var buttons: Array[Dictionary] = []
	for o in offered:
		var hint: String = o["hint"]
		var line := "[b]%d. %s[/b]" % [int(o["index"]) + 1, o["label"]]
		if not hint.is_empty():
			line += "  " + UiKit.color_tag(hint, Palette.TEXT_DIM)
		if not o["ok"]:
			line += "  " + UiKit.color_tag("(%s)" % o["reason"], Palette.BAD)
		lines.append(line)
		buttons.append({"id": str(o["index"]), "label": "%d. %s" % [int(o["index"]) + 1, o["label"]],
				"disabled": not o["ok"], "tooltip": o["reason"]})
	hud.ask(def["name"], "\n".join(lines), buttons, Vector2(700, 320))
	var choice := int(await hud.dialog_choice)
	if token != _token:
		return
	var result := engine.submit(ResolveEventCommand.new(player_faction, choice))
	if not result.ok:
		hud.set_hint(result.error)
		return
	await _play(result.events, token)
	if token != _token or engine.state.is_over:
		return
	for e in result.events:
		if e["type"] == GalaxyEvents.EVENT_RESOLVED:
			var body := PackedStringArray([e["text"], ""])
			for l: String in e["lines"]:
				body.append(UiKit.color_tag(l, Palette.ACTIVE))
			hud.ask(def["name"], "\n".join(body), [{"id": "ok", "label": "Continue"}], Vector2(560, 320))
			await hud.dialog_choice


## The player's fleet inside a delve: chamber by chamber until it leaves or is thrown out.
func _resolve_delve(token: int) -> void:
	board.focus_cell(engine.state.pending_delve["cell"])
	_sync_views()
	while engine.has_pending_delve():
		hud.delve.show_state(engine)
		var before := engine.state.pending_delve.duplicate(true)
		var door: int = await hud.delve.answered
		if token != _token:
			return
		var result := engine.submit(DelveCommand.new(player_faction, door))
		if not result.ok:
			hud.set_hint(result.error)
			break
		var rest: Array[Dictionary] = []
		for e: Dictionary in result.events:
			match e["type"]:
				GalaxyEvents.DELVE_STEP:
					await hud.delve.play_step(engine, before, e)
				GalaxyEvents.DELVE_ENDED:
					rest.append(e)
					if e["outcome"] != "passed":
						await hud.delve.show_end(engine, e)
				_:
					rest.append(e)
			if token != _token:
				return
		if not engine.has_pending_delve():
			await hud.delve.close()
		await _play(rest, token)
		if token != _token:
			return


## Fills in the open battle/mission dialog with auto-resolve odds as the
## simulations finish (in the background; the player can answer any time).
func _show_odds(scenario: Dictionary, team: int, body: String) -> void:
	# Single-threaded builds run one simulation per frame: keep it short there.
	var runs := 12 if OddsEstimator.threaded() else 6
	var odds := OddsEstimator.new(data, scenario, team, runs, engine.state.turn_number * 131)
	odds.start()
	var shown := -1
	var token := _token
	while is_inside_tree() and token == _token:
		odds.step()
		var dialog_up := hud.is_dialog_open()
		if dialog_up and odds.completed != shown:
			shown = odds.completed
			hud.set_dialog_body(body + "\n\n" + _odds_text(odds))
		if odds.is_done():
			break
		if not dialog_up and not OddsEstimator.threaded():
			break  # answered: no point spending frames on it
		await get_tree().process_frame
	odds.finish()


func _odds_text(odds: OddsEstimator) -> String:
	if not odds.is_done():
		return UiKit.color_tag("Estimating auto-resolve odds... %d/%d" % [odds.completed, odds.runs], Palette.TEXT_DIM)
	var pct := roundi(odds.ratio() * 100.0)
	var color := Palette.GOOD if pct >= 65 else (Palette.BAD if pct < 40 else Palette.ACTIVE)
	return "Auto-resolve: %s %s" % [UiKit.color_tag("about %d%% to win" % pct, color),
			UiKit.color_tag("(%d simulated battles; fighting it yourself can do better)" % odds.runs, Palette.TEXT_DIM)]


## Opens the system view (explored systems only; build only in your own).
func _open_system(planet_id: String) -> void:
	var planet: Planet = engine.state.planets.get(planet_id)
	if planet == null or not engine.explored_cells(player_faction).has(planet.cell):
		return
	hud.roster.visible = false
	hud.empire.visible = false
	hud.system_view.show_system(engine, planet, player_faction, not _busy and _is_human_turn())


func _on_system_command(cmd: GalaxyCommand) -> void:
	if _busy or not _is_human_turn():
		return
	var result := engine.submit(cmd)
	if not result.ok:
		hud.set_hint(result.error)
	else:
		# Busy while it plays, so a second click can't slip a command in under the animation.
		var token := _token
		_busy = true
		await _play(result.events, token)
		if token != _token:
			return
		if engine.has_pending_battle() or engine.has_pending_mission() or engine.has_pending_event() or engine.has_pending_delve():
			await _continue(token)
			if token != _token:
				return
		_busy = false
	_refresh_resources()
	var shown := hud.system_view.shown_planet()
	if not shown.is_empty():
		hud.system_view.show_system(engine, engine.state.planets[shown], player_faction, not _busy and _is_human_turn())


func _toggle_tech_tree() -> void:
	if hud.tech_tree.visible:
		hud.tech_tree.visible = false
		_refresh()
		return
	hud.empire.visible = false
	hud.roster.visible = false
	hud.tech_tree.show_tree(engine, player_faction, not _busy and _is_human_turn())


func _on_tech_command(cmd: GalaxyCommand) -> void:
	if _busy or not _is_human_turn():
		return
	var result := engine.submit(cmd)
	if not result.ok:
		hud.set_hint(result.error)
	_refresh_resources()


func _toggle_empire() -> void:
	hud.tech_tree.visible = false
	if hud.empire.visible:
		hud.empire.visible = false
		_refresh()
	else:
		hud.roster.visible = false
		hud.empire.show_panel(engine, player_faction, not _busy and _is_human_turn())


func _on_empire_command(cmd: GalaxyCommand) -> void:
	if _busy or not _is_human_turn():
		return
	var result := engine.submit(cmd)
	if not result.ok:
		hud.set_hint(result.error)
	else:
		await _play(result.events, _token)
		for e in result.events:
			if e["type"] == GalaxyEvents.PEACE_REFUSED:
				hud.set_hint(e["reason"])
	if engine.state.is_over:
		hud.empire.visible = false
		return
	hud.empire.show_panel(engine, player_faction, not _busy and _is_human_turn())
	_refresh_resources()


func _refresh_resources() -> void:
	var f := player_faction
	var stock: Dictionary = engine.state.resources[f]
	var income := EmpireRules.income(engine, f)
	var trade := EmpireRules.trade_income(engine, f)
	var gross := int(income.get("gross_credits", income["credits"]))
	var upkeep := int(income.get("upkeep", 0))
	var credit_tip := "Credits: %d in the treasury.\nPer turn: +%d from systems%s, -%d ship upkeep = %+d." % [
			stock["credits"], gross - trade, (", +%d from trade" % trade) if trade > 0 else "", upkeep, income["credits"]]
	if int(stock["credits"]) < 0:
		credit_tip += "\nIn debt: colonies don't grow, fleets don't repair and ships lose hull each turn."
	hud.set_resource_chip("credits", Color(data.resources["credits"]["color"]), stock["credits"], income["credits"], credit_tip)
	hud.set_resource_chip("alloys", Color(data.resources["alloys"]["color"]), stock["alloys"], income["alloys"],
			"Alloys: %d in store, %+d per turn from mining bases and refineries.\nShips, buildings and wonders need them." % [stock["alloys"], income["alloys"]])
	# Strategic resources: shown once you have some or produce some.
	for k in DepositRules.strategic(data):
		var have := int(stock.get(k, 0))
		var gain := int(income.get(k, 0))
		hud.set_resource_chip(k, DepositRules.color(data, k), have, gain, _strategic_tip(k, have, gain), true,
				have > 0 or gain != 0)
	var r: Dictionary = engine.state.research[f]
	var per_turn := int(income["research"])
	var color := Color(data.resources["research"]["color"])
	var waiting := ""
	if ResearchRules.is_done(engine, f):
		waiting = EmpireRules.afford_error(engine, f, ResearchRules.resource_cost(engine, r["current"]))
	if not waiting.is_empty():
		# Short, the bar is crowded: "Hyperdrive 4/16 exotic" (the first resource still missing).
		var needs := ResearchRules.resource_cost(engine, r["current"])
		var short := ""
		for k: String in needs:
			if int(stock.get(k, 0)) < int(needs[k]):
				short = "%d/%d %s" % [int(stock.get(k, 0)), int(needs[k]), DepositRules.resource_name(data, k).split(" ")[0].to_lower()]
				break
		hud.set_research_chip("%s %s" % [data.techs[r["current"]]["name"], short],
				Palette.BAD, "%s is researched, but it completes only with the resources in store: %s. Research points keep banking." % [
				data.techs[r["current"]]["name"], waiting], false)
	elif String(r["current"]).is_empty():
		hud.set_research_chip("Choose research", color,
				"Nothing is being researched: points are banked until you choose (%d banked). Click or press T." % r["progress"], true)
	else:
		var cost := ResearchRules.cost(engine, r["current"], f)
		var turns := ResearchRules.turns_left(engine, f, r["current"], per_turn)
		hud.set_research_chip("%s · %d turn%s" % [data.techs[r["current"]]["name"], turns, "" if turns == 1 else "s"], color,
				"Researching %s: %d of %d (+%d per turn, %d turn(s) left). Click or press T for the tech tree." % [
				data.techs[r["current"]]["name"], mini(int(r["progress"]), cost), cost, per_turn, turns], false, float(r["progress"]) / maxf(cost, 1.0))


## Tooltip for a strategic resource chip: stock and income, the bodies it comes from, where it is
## found, what extracts it and what it is for.
func _strategic_tip(k: String, have: int, gain: int) -> String:
	var res: Dictionary = data.resources[k]
	var lines := PackedStringArray()
	lines.append("%s: %d in store, %+d per turn. %s" % [res["name"], have, gain, res.get("description", "")])
	var sources := PackedStringArray()
	var untapped := 0
	for p: Planet in engine.state.planets.values():
		if not engine.is_found(player_faction, p):
			continue
		for b in p.bodies:
			var deposits := engine.known_deposits(player_faction, p, b)
			if not deposits.has(k):
				continue
			if p.owner == player_faction and DepositRules.is_tapped(data, b, k):
				var by: Array = b["buildings"].filter(func(x: String) -> bool: return k in data.buildings[x].get("extracts", []))
				sources.append("%s (%s, %+d)" % [b["name"], data.buildings[by[0]]["name"], int(DepositRules.extraction(data, b)[k])])
			elif p.owner.is_empty() or p.owner == player_faction:
				untapped += 1
	if not sources.is_empty():
		lines.append("From: " + ", ".join(sources))
	if untapped > 0:
		lines.append("%d known deposit%s still untapped." % [untapped, "" if untapped == 1 else "s"])
	lines.append("Found on %s; extracted by %s." % [res.get("found", "some bodies"), res.get("extracted_by", "a development")])
	var uses := DepositRules.uses(engine, k)
	if not uses.is_empty():
		lines.append("Needed for: " + ", ".join(uses) + ".")
	return "\n".join(lines)


func _toggle_roster() -> void:
	hud.empire.visible = false
	if hud.roster.visible:
		hud.roster.visible = false
		_refresh()
	else:
		hud.roster.show_roster(engine, player_faction, not _busy and _is_human_turn())


func _on_roster_command(cmd: GalaxyCommand) -> void:
	if _busy or not _is_human_turn():
		return
	var result := engine.submit(cmd)
	if not result.ok:
		hud.set_hint(result.error)
	else:
		await _play(result.events, _token)
	hud.roster.show_roster(engine, player_faction, not _busy and _is_human_turn())


# --- Event playback -----------------------------------------------------------

func _play(events: Array[Dictionary], token: int) -> void:
	_state_version += 1
	for e in events:
		if token != _token:
			return
		var line := _describe(e)
		if not line.is_empty():
			hud.log_line(line)
		if e["type"] != GalaxyEvents.SALVAGED or engine.current_faction_id() == player_faction:
			_toast(e)
		match e["type"]:
			GalaxyEvents.TURN_STARTED:
				_sync_views()
				_refresh()
			GalaxyEvents.FLEET_MOVED:
				await _animate_move(e)
				_sync_views()
			GalaxyEvents.FLEET_ARRIVED:
				_sync_views()
				var arrived: Fleet = engine.state.fleets.get(e["fleet"])
				# Out of the gate: over to the new system, with the fleet ready for orders.
				if arrived != null and arrived.owner == player_faction and not autoplay and not Automation.is_automated(engine, arrived):
					selected_fleet = arrived.id
					selected_planet = ""
					selected_anomaly = ""
					board.focus_cell(e["cell"])
					board.float_text_at_fleet(arrived.id, "Arrived", Palette.GOOD)
			GalaxyEvents.SYSTEM_PLUNDERED:
				board.refresh_planet(e["planet"])
				if _visible.has(engine.state.planets[e["planet"]].cell):
					var hit := "Wrecked!" if e.get("razed", false) or not str(e.get("building", "")).is_empty() \
							else ("Offline %d turns" % int(e["offline"]) if int(e.get("offline", 0)) > 0 else "Plundered!")
					board.float_text_at_planet(e["planet"], hit, Palette.BAD)
			GalaxyEvents.SHIP_COMPLETED:
				# Out on the map from the start: show where the new ship is.
				var launched: Fleet = engine.state.fleets.get(e["fleet"])
				if launched != null and launched.owner == player_faction and not autoplay:
					_sync_views()
					board.pulse(launched.cell, Palette.ACTIVE)
					board.float_text_at_fleet(launched.id, "New: %s" % data.units[e["unit"]]["name"], Palette.GOOD)
			GalaxyEvents.STATION_FOUNDED:
				if e["faction"] == player_faction or _visible.has(e["cell"]):
					_sync_views()
					board.pulse(e["cell"], Palette.team_color(engine.state.faction(e["faction"])["team"]))
			GalaxyEvents.MODULE_COMPLETED:
				if e["faction"] == player_faction:
					_sync_views()
					board.pulse(e["cell"], Color(data.modules[e["module"]]["color"]))
					board.float_text_at_planet(e["planet"], "%s running" % data.modules[e["module"]]["name"], Palette.GOOD)
			GalaxyEvents.COLONY_FOUNDED, GalaxyEvents.JOB_COMPLETED:
				board.refresh_planet(e["planet"])
				if e["faction"] == player_faction and _visible.has(engine.state.planets[e["planet"]].cell):
					board.float_text_at_planet(e["planet"], "Colony founded" if e["type"] == GalaxyEvents.COLONY_FOUNDED \
							else data.buildings[e["building"]]["name"], Palette.GOOD)
			GalaxyEvents.SYSTEM_CLAIMED:
				board.refresh_planet(e["planet"])
				if _visible.has(engine.state.planets[e["planet"]].cell) or e["faction"] == player_faction:
					board.float_text_at_planet(e["planet"], "Claimed", Palette.team_color(engine.state.faction(e["faction"])["team"]))
			GalaxyEvents.BLOCKADE_STARTED, GalaxyEvents.BLOCKADE_LIFTED:
				board.refresh_planet(e["planet"])
				if _visible.has(engine.state.planets[e["planet"]].cell) and e["type"] == GalaxyEvents.BLOCKADE_STARTED:
					board.float_text_at_planet(e["planet"], "Blockaded", Palette.BAD)
			GalaxyEvents.SYSTEM_INVADED:
				board.refresh_planet(e["planet"])
			GalaxyEvents.PLANET_CAPTURED:
				board.refresh_planet(e["planet"])
				if _visible.has(engine.state.planets[e["planet"]].cell) or e["faction"] == player_faction:
					board.float_text_at_planet(e["planet"], "Captured", Palette.team_color(engine.state.faction(e["faction"])["team"]))
			GalaxyEvents.BORDER_ANSWERED:
				for id: String in e.get("worlds", []):
					board.refresh_planet(id)
					if _visible.has(engine.state.planets[id].cell):
						board.float_text_at_planet(id, "Handed over", Palette.team_color(engine.state.faction(e["target"])["team"]))
				if e["target"] == player_faction and e["answer"] == "ceded" and engine.current_faction_id() != player_faction and not autoplay:
					_queued_yields.append(e["faction"])
			GalaxyEvents.BATTLE_TRIGGERED:
				board.pulse(e["cell"], Palette.BAD)
			GalaxyEvents.FLEET_DESTROYED:
				await board.destroy_fleet(e["fleet"])
			GalaxyEvents.FLEET_REPAIRED:
				if engine.state.fleets[e["fleet"]].owner == player_faction:
					board.float_text_at_fleet(e["fleet"], "+%d hull" % e["amount"], Palette.GOOD)
			GalaxyEvents.HERO_LEVELED:
				var hero: Hero = engine.state.heroes[e["hero"]]
				if hero.owner == player_faction and engine.state.fleets.has(hero.fleet_id):
					board.float_text_at_fleet(hero.fleet_id, "Level up!", Palette.ACTIVE)
			GalaxyEvents.ANOMALY_REMOVED, GalaxyEvents.ANOMALY_CHANGED:
				_sync_views()
			GalaxyEvents.ANOMALY_ADDED:
				_sync_views()
			GalaxyEvents.STORY_STEP_COMPLETED, GalaxyEvents.STORY_STEP_STARTED:
				if e["faction"] == player_faction and not autoplay and not engine.state.is_over:
					await _show_story(e)
			GalaxyEvents.DISCOVERY_FOUND:
				_sync_views()
				if e["faction"] == player_faction:
					board.float_text_at_fleet(e["fleet"], e["name"], Color(data.discoveries.get(e["kind"], {}).get("color", "#ffffff")))
					if not autoplay:
						hud.ask(e["name"], "%s\n\n%s" % [e["text"], _reward_text(e["rewards"])], [{"id": "ok", "label": "Continue"}])
						await hud.dialog_choice
			GalaxyEvents.WONDER_FOUND:
				if e["faction"] == player_faction:
					_sync_views()
					if not autoplay:
						await _wonder_card(e)
			GalaxyEvents.WARBAND_SIGHTED, GalaxyEvents.WARBAND_ARRIVED, GalaxyEvents.WARBAND_OVER, GalaxyEvents.RELIEF_SENT, GalaxyEvents.RELIEF_REFUSED:
				await _warband_news(e)
			GalaxyEvents.POP_GREW:
				if engine.state.planets[e["planet"]].owner == player_faction and _visible.has(engine.state.planets[e["planet"]].cell):
					board.float_text_at_planet(e["planet"], "+1 pop" + (" · room to build" if e.get("new_slot", false) else ""), Palette.GOOD)
			GalaxyEvents.MEGAPROJECT_COMPLETED:
				board.refresh_planet(e["planet"])
				board.float_text_at_planet(e["planet"], data.megaprojects[e["megaproject"]]["name"],
						Palette.team_color(engine.state.faction(e["faction"])["team"]))
				if e["faction"] == player_faction and not autoplay \
						and data.megaprojects[e["megaproject"]].get("victory", "") != "science":
					hud.ask("Megaproject complete", "The [b]%s[/b] at %s is finished.\n\n%s" % [
							data.megaprojects[e["megaproject"]]["name"], engine.state.planets[e["planet"]].name,
							data.megaprojects[e["megaproject"]].get("description", "")], [{"id": "ok", "label": "Continue"}])
					await hud.dialog_choice
			GalaxyEvents.FIRST_CONTACT:
				var met := _contact_partner(e["factions"])
				if not met.is_empty() and not autoplay:
					if engine.current_faction_id() == player_faction and not _opening:
						await _show_diplomacy(met, "first_contact")
					else:
						_queued_contacts.append(met)
			GalaxyEvents.WAR_DECLARED:
				if e["target"] == player_faction and not autoplay and not engine.state.is_over:
					await _show_diplomacy(e["faction"], "war_on_you")
			GalaxyEvents.CAMPAIGN_ENDED:
				_sync_views()
				_game_over()
	_sync_views()


# --- Story ---------------------------------------------------------------------

## A milestone of the campaign's story (StoryRules): the briefing when one starts, the debriefing
## and reward (with the next briefing folded in) when one is done; "recall" re-opens the current one
## from the attention list. The very first briefing is part of the campaign briefing, so it is skipped.
func _show_story(e: Dictionary) -> void:
	var list := StoryRules.steps(engine)
	var i := int(e.get("index", -1))
	if i < 0 or i >= list.size() or hud.is_dialog_open():
		return
	var kind: String = e.get("type", "")
	var step: Dictionary = list[i]
	var title: String = step.get("title", "")
	var parts := PackedStringArray()
	var brief: Dictionary = {}  # the milestone whose briefing to show
	if kind == GalaxyEvents.STORY_STEP_STARTED:
		if e.get("first", false) or _story_shown.has(step.get("id", "")):
			return
		brief = step
	elif kind == GalaxyEvents.STORY_STEP_COMPLETED:
		title = "Milestone: %s" % title
		if not str(step.get("done_text", "")).is_empty():
			parts.append(step["done_text"])
		var gained: Array = e.get("reward", [])
		if not gained.is_empty():
			parts.append(UiKit.color_tag("Reward: " + ", ".join(gained), Palette.GOOD))
		var upcoming := StoryRules.current(engine, player_faction)
		if StoryRules.is_active(engine, player_faction) and upcoming.get("id", "") == e.get("next", ""):
			brief = upcoming
		if parts.is_empty() and brief.is_empty():
			return
	else:
		brief = step  # re-opened from the attention list
	if not brief.is_empty():
		_story_shown[brief.get("id", "")] = true
		if not parts.is_empty():
			parts.append("")
			parts.append("[b]Next: %s[/b]" % brief.get("title", ""))
		parts.append(brief.get("briefing", ""))
		parts.append("")
		parts.append(UiKit.color_tag("Objective: ", Palette.ACTIVE) + StoryRules.objective_text(engine, player_faction, brief))
		if not str(brief.get("hint", "")).is_empty():
			parts.append(UiKit.color_tag(brief["hint"], Palette.TEXT_DIM))
		if not brief.get("reward", {}).is_empty():
			parts.append(UiKit.color_tag("Reward: " + _story_reward_text(brief["reward"]), Palette.TEXT_DIM))
	hud.ask(title, "
".join(parts), [{"id": "ok", "label": "Continue"}], Vector2(620, 440))
	await hud.dialog_choice


func _story_reward_text(r: Dictionary) -> String:
	var out := PackedStringArray()
	for k in DepositRules.stockpiled(data):
		if r.has(k):
			out.append("%d %s" % [int(r[k]), DepositRules.resource_name(data, k).to_lower()])
	if r.has("research"):
		out.append("%d research" % int(r["research"]))
	if r.has("xp"):
		out.append("%d XP for your heroes" % int(r["xp"]))
	for item_id: String in r.get("items", []):
		out.append(data.items.get(item_id, {}).get("name", item_id))
	return ", ".join(out)


# --- Diplomacy screens ---------------------------------------------------------

## The faction the player met in a FIRST_CONTACT pair, or "" if the player isn't in it.
func _contact_partner(pair: Array) -> String:
	if player_faction not in pair:
		return ""
	return pair[1] if pair[0] == player_faction else pair[0]


## Opens the leader screen and waits until it is closed. Skipped in autoplay.
func _show_diplomacy(other: String, mode: String) -> void:
	if autoplay or engine.state.is_over or hud.diplomacy.visible or not engine.state.faction(other).has("id"):
		return
	var can_act := engine.current_faction_id() == player_faction and engine.state.pending_event.is_empty()
	hud.diplomacy.open(engine, player_faction, other, mode, can_act)
	await hud.diplomacy.closed
	_refresh()


## At the start of the player's turn: first contacts made during AI turns, then any
## peace offers and border claims waiting for an answer.
func _flush_diplomacy(token: int) -> void:
	if autoplay:
		_queued_contacts.clear()
		_queued_yields.clear()
		return
	while not _queued_contacts.is_empty() and token == _token:
		var met: String = _queued_contacts.pop_front()
		if not engine.state.is_eliminated(met):
			await _show_diplomacy(met, "first_contact")
	while not _queued_yields.is_empty() and token == _token:
		await _show_diplomacy(_queued_yields.pop_front(), "border_yield")
	for offer: Dictionary in engine.state.peace_offers.values().duplicate():
		if token != _token or engine.state.is_over:
			return
		var key := "%s>%s@%d" % [offer["from"], offer["to"], int(offer["turn"])]
		if offer["to"] != player_faction or _offers_shown.has(key) \
				or DiplomacyRules.pending_offer(engine.state, offer["from"], player_faction).is_empty():
			continue
		_offers_shown[key] = true
		await _show_diplomacy(offer["from"], "peace_offer")
	for c in BorderRules.claims_on(engine.state, player_faction):
		var key := "claim:%s@%d" % [c["from"], int(c["turn"])]
		if token != _token or engine.state.is_over:
			return
		if c["status"] == "pending" and not _offers_shown.has(key):
			_offers_shown[key] = true
			await _show_diplomacy(c["from"], "border_claim")


## A log line about a border claim: bright when it is the player's business, dim gossip about powers
## the player has met, nothing otherwise.
func _border_text(e: Dictionary, what: String, color: Color) -> String:
	var s := engine.state
	for id: String in [e["faction"], e["target"]]:
		if id != player_faction and not s.has_met(player_faction, id):
			return ""
	var mine: bool = player_faction in [e["faction"], e["target"]]
	var text := "%s %s %s" % ["You" if e["faction"] == player_faction else s.faction(e["faction"])["name"], what,
			"you" if e["target"] == player_faction else s.faction(e["target"])["name"]]
	return UiKit.color_tag("[b]%s[/b]" % text if mine else text, color if mine else Palette.TEXT_DIM)


func _on_contact_requested(other: String) -> void:
	if _busy or engine == null or not _is_human_turn():
		return
	await _show_diplomacy(other, "hail")
	if hud.empire.visible:
		hud.empire.show_panel(engine, player_faction, not _busy and _is_human_turn())


## A button on the leader screen: run the command, then let the leader answer.
func _on_diplomacy_command(cmd: GalaxyCommand) -> void:
	var result := engine.submit(cmd)
	if not result.ok:
		hud.diplomacy.show_result([], result.error)
		return
	var token := _token
	await _play(result.events, token)
	if token != _token:
		return
	hud.diplomacy.show_result(result.events)
	_refresh_resources()


func _animate_move(e: Dictionary) -> void:
	var fleet: Fleet = engine.state.fleets.get(e["fleet"])
	if fleet == null and not board.is_fleet_shown(e["fleet"]):
		return  # gone and never seen (a merged fleet we couldn't see)
	var path: Array = e["path"]
	var seen := fleet == null or fleet.owner == player_faction
	var now_visible := engine.visible_cells(player_faction)
	for c: Vector2i in path:
		if _visible.has(c) or now_visible.has(c):
			seen = true
	if not seen or not is_inside_tree():
		return
	await board.move_fleet(e["fleet"], path)


func _game_over() -> void:
	var s := engine.state
	var title := "Draw"
	var player_out := player_faction in s.eliminated and not s.is_over
	if player_out and not autoplay:
		title = "Defeat"
	elif s.winner == player_faction and not autoplay:
		title = "Victory"
	elif player_faction in s.co_winners and not autoplay:
		title = "Joint victory"
	elif s.winner != "" and not autoplay:
		title = "Defeat"
	elif s.winner != "":
		title = "%s wins" % s.faction(s.winner)["name"]
	var majors_left := s.factions.filter(func(f: Dictionary) -> bool:
		return f.get("role", "major") == "major" and not s.is_eliminated(f["id"])).size()
	var endings := {"science": "by ascension: the Ascension Gate was completed", "score": "by score at the turn limit",
			"objective": "the objective was met", "peace": "by treaty", "max_turns": "at the turn limit",
			"act1": "Act 1 complete: Hyperdrive wakes the jump points, and the galaxy beyond awaits",
			"tech": "by technology", "alliance": "by alliance: the last powers standing were old friends"}
	var how: String = "your empire has fallen" if player_out else endings.get(s.victory_reason,
			"by conquest" if majors_left <= 1 else "by treaty")
	var lines := PackedStringArray(["The campaign is over after %d turns (%s)." % [s.turn_number, how], ""])
	if not s.co_winners.is_empty() and not s.winner.is_empty():
		var names := PackedStringArray()
		for id in [s.winner] + s.co_winners:
			names.append("you" if id == player_faction and not autoplay else s.faction(id)["name"])
		lines.insert(1, "A shared victory for the alliance: %s." % ", ".join(names))
	for f in s.factions:
		if not s.is_eliminated(f["id"]):
			lines.append("%s: score %d" % [UiKit.color_tag(f["name"], Palette.team_color(f["team"])), EmpireRules.score(engine, f["id"])])
	var ending: Dictionary = engine.campaign.get("story", {}).get("ending", {})
	# The story's ending crowns its own win: the goal tech, or else the Ascension Gate.
	var story_win := VictoryRules.tech_reason(engine) if not VictoryRules.tech_goal(engine).is_empty() else "science"
	if not ending.is_empty() and s.winner == player_faction and s.victory_reason == story_win:
		title = ending.get("title", title)
		lines.insert(0, ending.get("text", ""))
		lines.insert(1, "")
	var options: Array[Dictionary] = [{"id": "new", "label": "New game"}, {"id": "menu", "label": "Main menu"}]
	hud.ask(title, "\n".join(lines), options)
	var token := _token
	var choice: String = await hud.dialog_choice
	if token != _token:
		return
	if choice == "menu" and not main_menu_requested.get_connections().is_empty():
		main_menu_requested.emit()
	else:
		start_campaign()


## Asks the player about a trader's route offer and answers it.
func _answer_route_offer() -> void:
	var offer := TraderRules.pending_offer(engine, player_faction)
	if offer.is_empty():
		return
	var trader: String = offer["trader"]
	hud.ask("Trade route", "%s offer a permanent trade route at %s: +%d credits a turn.\n\nTheir freighters will come and go through the gate. If raiders destroy one bound for us, the route is suspended for %d turns." % [
			engine.state.faction(trader)["name"], engine.state.planets[offer["planet"]].name, int(offer["income"]),
			int(TraderRules.spec(engine).get("suspend_turns", 12))],
			[{"id": "yes", "label": "Accept"}, {"id": "no", "label": "Decline"}])
	var token := _token
	var choice: String = await hud.dialog_choice
	if token != _token:
		return
	_submit(DiplomacyCommand.new(player_faction, trader, "accept_route" if choice == "yes" else "refuse_route"))


# --- View sync ----------------------------------------------------------------

## Updates fog, fleet markers and planet owners from engine state.
func _sync_views() -> void:
	_visible = engine.visible_cells(player_faction)
	board.sync(_visible, engine.explored_cells(player_faction), selected_fleet)
	hud.minimap.sync(engine.explored_cells(player_faction), _visible)


## Recomputes highlights, info panel and hints.
func _refresh() -> void:
	_refresh_resources()
	var s := engine.state
	var current := s.current_faction()
	hud.set_turn(s.turn_number, current["name"], Palette.team_color(current["team"]))
	var human := not _busy and _is_human_turn()
	var waiting := _attention_targets()
	var waiting_fleets := waiting.filter(func(t: Variant) -> bool: return t is Fleet).size()
	hud.set_turn_state(waiting_fleets, waiting.size() - waiting_fleets, human)
	_refresh_progress()
	_refresh_system_tabs()

	var move_cells: Array[Vector2i] = []
	_reach = {}
	_attack_cells = []
	_gate_cells = []
	var fleet: Fleet = s.fleets.get(selected_fleet)
	var mine := fleet != null and fleet.owner == player_faction
	if not (human and mine):
		_split_ships.clear()
	if human and mine and not _split_ships.is_empty():
		move_cells = engine.split_targets(fleet.id)
	elif human and mine:
		_reach = engine.reachable_for(fleet.id)
		_attack_cells = engine.attack_targets(fleet.id, _reach)
		for c: Vector2i in _reach:
			if c != fleet.cell and c not in _attack_cells:
				move_cells.append(c)
		_gate_cells = engine.gate_destinations(fleet.id)
		for c: Vector2i in _gate_cells:
			if c not in move_cells:
				move_cells.append(c)

	_update_lens()
	if not _placing.is_empty():
		move_cells.clear()
	board.set_marks(move_cells, _attack_cells, _hover_path(), fleet.cell if fleet != null and board.is_fleet_shown(fleet.id) else null, _hover)
	board.set_selected_fleet(selected_fleet)

	if fleet != null:
		hud.show_card(_fleet_card(fleet))
	elif s.anomalies.has(selected_anomaly):
		hud.show_card(_anomaly_card(s.anomalies[selected_anomaly]))
	elif s.planets.has(selected_planet):
		hud.show_card(_planet_card(s.planets[selected_planet]))
	else:
		hud.show_card({"title": "Nothing selected", "notes": [{"text": "Click a fleet or a system. Tab: next fleet that can move."}]})
	hud.set_hint(_hint_text(human, fleet if mine else null), _hint_keys(human, fleet if mine else null))
	_refresh_attention(human)


## Whether another of our fleets is close enough, and has room, for this one to join.
func _joinable(fleet: Fleet) -> bool:
	for f in engine.state.fleets_of(player_faction):
		if f != fleet and _reach.has(f.cell) and engine.can_merge(fleet, f):
			return true
	return false


## The way to the hovered hex, if the selected fleet can get there this turn.
func _hover_path() -> Array[Vector2i]:
	var fleet: Fleet = engine.state.fleets.get(selected_fleet)
	if _hover == null or fleet == null or not _split_ships.is_empty() or not _reach.has(_hover) or _hover == fleet.cell:
		return [] as Array[Vector2i]
	return Pathfinding.path_to(_reach, _hover)


## The mouse is over another hex. Only what depends on it: the path, the outline, the lens and the hint
## (a full _refresh() for every hex the mouse crosses made the map stutter).
func _refresh_hover() -> void:
	if not is_instance_valid(board) or engine == null:
		return
	var human := not _busy and _is_human_turn()
	var fleet: Fleet = engine.state.fleets.get(selected_fleet)
	if fleet != null and fleet.owner != player_faction:
		fleet = null
	_update_lens()
	var path: Array[Vector2i] = []
	if human:  # (not `x if human else []`: the empty list would lose its type)
		path = _hover_path()
	board.set_hover_path(_hover, path)
	hud.set_hint(_hint_text(human, fleet), _hint_keys(human, fleet))


## The renown meter and the strip of what is coming up (only when something changed since the last refresh).
func _refresh_progress() -> void:
	var key := "%d:%d:%s:%s" % [_state_version, engine.state.turn_number, engine.current_faction_id(), _busy]
	if key == _horizon_key:
		return
	_horizon_key = key
	var on := RenownRules.enabled(engine)
	if on:
		var r := RenownRules.of(engine, player_faction)
		hud.set_renown(int(r["level"]), int(r["points"]), RenownRules.needed(engine, int(r["level"])), not (r["offers"] as Array).is_empty())
	else:
		hud.set_renown(0, 0, 1, false, false)
	_refresh_alert(not _busy and _is_human_turn())
	if _is_human_turn():
		hud.horizon.set_entries(engine, player_faction, HorizonRules.upcoming(engine, player_faction))


## What needs the player this turn, Civ-style: research to choose, systems
## building nothing, heroes waiting for a ride, debt. Each item jumps there.
func _refresh_attention(human: bool) -> void:
	var items: Array[Dictionary] = []
	if not human or engine.state.is_over or hud.empire.visible or hud.roster.visible or hud.tech_tree.visible \
			or hud.system_view.visible:
		hud.set_attention(items)
		return
	var f := player_faction
	if StoryRules.is_active(engine, f):
		var step := StoryRules.current(engine, f)
		items.append({"text": "◆ " + StoryRules.objective_text(engine, f, step), "color": Palette.ACTIVE,
				"action": func() -> void: _show_story({"faction": f, "step": step.get("id", ""),
						"index": StoryRules.step_index(engine, step.get("id", "")), "recall": true})})
	if RenownRules.enabled(engine) and not RenownRules.offer(engine, f).is_empty():
		items.append({"text": "★ Choose your legacy", "color": Palette.ACTIVE, "action": _open_legacy})
	if int(engine.state.resources[f]["credits"]) < 0:
		items.append({"text": "In debt: no growth, no repairs, hull loss", "color": Palette.BAD, "action": _toggle_empire})
	for c in BorderRules.claims_on(engine.state, f):
		items.append(_claim_item(c))
	for c in BorderRules.claims_by(engine.state, f):
		items.append(_our_claim_item(c))
	if String(engine.state.research[f]["current"]).is_empty():
		items.append({"text": "Choose a research project", "color": Palette.ACTIVE, "action": _toggle_tech_tree})
	# Settlers and workers waiting for orders.
	var founded := EmpireRules.colony_count(engine, f) > 0
	for p: Planet in engine.state.planets.values():
		var pid := p.id
		for entry in SystemRules.ships_here(engine, p, f):
			var ship: Dictionary = entry["ship"]
			if not ship.get("job", {}).is_empty():
				continue
			if entry["role"] == "colony" and not SystemRules.colony_targets(engine, p, f).is_empty():
				items.append({"text": "Found %s with %s" % ["your capital" if not founded else "a colony at " + p.name, ship["name"]],
						"color": Palette.GOOD, "action": func() -> void: _open_system(pid)})
			elif entry["role"] == "constructor" and entry["deployed"] and not Automation.is_automated_ship(ship) \
					and not SystemRules.development_targets(engine, p, f).is_empty():
				var idle_uid: String = ship["uid"]
				items.append({"text": "%s is idle at %s" % [ship["name"], p.name], "color": Palette.ACTIVE,
						"action": func() -> void: _start_send(idle_uid)})
	# Civilian ships on the map with nothing to do (automated ones look after themselves).
	if true:
		for fl in engine.state.fleets_of(f):
			if not fl.order.is_empty() or not fl.is_civilian_only(data):
				continue
			for s in fl.ships:
				if Fleet.role_of(data, s["unit"]) in ["colony", "constructor"] and not Automation.is_automated_ship(s):
					var send_uid: String = s["uid"]
					items.append({"text": "%s awaits orders" % s["name"], "color": Palette.GOOD,
							"action": func() -> void: _start_send(send_uid)})
	for band: Dictionary in WarbandRules.friends_in_need(engine, f):
		if engine.state.planets.has(band["planet"]) and f not in band["helpers"]:
			var band_id: String = band["id"]
			items.append({"text": "⚑ %s: raiders reach %s in %d" % [engine.state.faction(band["target"])["name"], engine.state.planets[band["planet"]].name,
					WarbandRules.turns_left(engine, band)], "color": Color(0.55, 0.85, 1.0), "tooltip": "A friend asks for help: send a fleet",
					"action": func() -> void: _offer_relief(band_id)})
	# Fleets in transit towards our systems that we can see (Gate Monitoring, allies).
	if engine.is_sector():
		var mine_sys := {}
		for p: Planet in engine.state.planets_of(f):
			mine_sys[p.system_id] = true
		var seen_coming := {}
		for tf: Fleet in engine.state.fleets.values():
			if not tf.in_transit() or tf.transit.has("warband") or tf.owner == f or not mine_sys.has(tf.transit["to"]) or not engine.can_see_fleet(f, tf):
				continue
			seen_coming[tf.transit["to"]] = true
			var hostile := engine.state.at_war(f, tf.owner)
			var sys_name: String = engine.system_def(tf.transit["to"]).get("name", "?")
			items.append({"text": "%s %s (%d ships) reach %s on turn %d" % ["⚠" if hostile else "→", engine.state.faction(tf.owner)["name"],
					tf.ship_total(), sys_name, int(tf.transit["arrive"])], "color": Palette.BAD if hostile else Palette.GOOD,
					"action": func() -> void: _open_sector_map("")})
		var offer := TraderRules.pending_offer(engine, f)
		if not offer.is_empty():
			items.append({"text": "$ %s offer a trade route" % engine.state.faction(offer["trader"])["name"], "color": Palette.GOOD,
					"tooltip": "A permanent route at %s: +%d credits a turn. Lose one of their freighters to raiders and it is suspended for a while." % [
						engine.state.planets[offer["planet"]].name, int(offer["income"])],
					"action": func() -> void: _answer_route_offer()})
		# A waking gate with nothing we can identify behind it: someone is coming, friend or foe.
		var waking := engine.gate_activity(f)
		for sys_id: String in waking:
			if seen_coming.has(sys_id):
				continue
			var gates := engine.gates_of(sys_id)
			var turns := int(waking[sys_id]) - engine.state.turn_number
			items.append({"text": "◎ %s gate waking: ships %s" % [
					engine.system_def(sys_id).get("name", "?"), "next turn" if turns <= 1 else "in %d turns" % turns],
					"color": Palette.ACTIVE, "tooltip": "Ships are on their way through the gate: we can't tell whose, or how many. Research Gate Monitoring to know, and sooner.",
					"action": func() -> void:
						if not gates.is_empty():
							board.focus_cell(gates[0])
							_refresh()})
	var idle: Array[Planet] = []
	for p: Planet in engine.state.planets_of(f):
		if not p.queue.is_empty() or not p.backlog.is_empty() or p.auto_build:
			continue
		var can_build := false
		for o: Dictionary in EmpireRules.build_options(engine, p):
			if o.get("ok", false):
				can_build = true
				break
		if can_build:
			idle.append(p)
	for i in mini(idle.size(), 3):
		var pid := idle[i].id
		items.append({"text": "%s is building nothing" % idle[i].name, "color": Palette.SHIELDS,
				"action": func() -> void: _open_system(pid)})
	if idle.size() > 3:
		items.append({"text": "+%d more idle %s" % [idle.size() - 3, "bodies" if engine.is_system_scale() else "systems"],
				"color": Palette.SHIELDS, "action": _toggle_empire})
	for hero: Hero in engine.state.heroes.values():
		if hero.owner == f and hero.status == Hero.READY and hero.fleet_id.is_empty() and not hero.planet_id.is_empty() \
				and engine.state.planets.has(hero.planet_id):
			items.append({"text": "%s is waiting at %s" % [hero.name, engine.state.planets[hero.planet_id].name],
					"color": Palette.GOOD, "action": _toggle_roster})
	hud.set_attention(items)


## The attention entry for a border claim on the player: answer it, settle it, or (at war) go and look.
func _claim_item(c: Dictionary) -> Dictionary:
	var system := BorderRules.system_name(engine, c["system"])
	var who: String = engine.state.faction(c["from"])["name"]
	var from: String = c["from"]
	match c["status"]:
		"pending":
			return {"text": "⚑ %s claimed: answer by turn %d" % [system, int(c["since"]) + BorderRules.ANSWER_TURNS],
					"color": Palette.BAD, "tooltip": "%s want %s. No answer counts as a refusal." % [who, system],
					"action": func() -> void: _open_claim(from, "border_claim")}
		"refused":
			var left := BorderRules.turns_to_war(engine.state, c)
			return {"text": "⚑ %s disputed: war %s" % [system, "any turn" if left <= 0 else "from turn %d" % (engine.state.turn_number + left)],
					"color": Palette.BAD, "tooltip": "%s may attack: you refused their claim. Defend %s, or contact them to pay or hand it over." % [who, system],
					"action": func() -> void: _open_claim(from, "hail")}
	var worlds := BorderRules.worlds_in(engine, player_faction, c["system"])
	return {"text": "⚔ War over %s" % system, "color": Palette.BAD,
			"tooltip": "%s want %s. The war ends when they hold it, when you hand it over, or when they tire of it." % [who, system],
			"action": func() -> void:
				if not worlds.is_empty():
					board.focus_cell(worlds[0].cell)
					_refresh()}


## ... and for one the player has made: go to war over it before it lapses, or finish the war.
func _our_claim_item(c: Dictionary) -> Dictionary:
	var system := BorderRules.system_name(engine, c["system"])
	var who: String = engine.state.faction(c["to"])["name"]
	var target: String = c["to"]
	if c["status"] != "war":
		return {"text": "⚑ %s: your claim lapses on turn %d" % [system, int(c["since"]) + BorderRules.LAPSE], "color": Palette.ACTIVE,
				"tooltip": "%s refused to hand %s over. Declare war over it, or let it go." % [who, system],
				"action": func() -> void: _open_claim(target, "hail")}
	var left: Array[Planet] = []
	for p in BorderRules.worlds_in(engine, target, c["system"]):
		if engine.known_owner(player_faction, p, _visible) == target:
			left.append(p)
	return {"text": "⚔ War over %s: %s" % [system, "%d world%s to take" % [left.size(), "" if left.size() == 1 else "s"] if not left.is_empty() else "won"],
			"color": Palette.BAD, "tooltip": "%s make peace once you hold all of %s, and give it up if they are badly beaten." % [who, system],
			"action": func() -> void:
				if not left.is_empty():
					board.focus_cell(left[0].cell)
					_refresh()}


func _open_claim(from: String, mode: String) -> void:
	if not _busy and _is_human_turn():
		await _show_diplomacy(from, mode)


## The keyboard shortcuts shown as keycaps on the right of the hint bar.
func _hint_keys(human: bool, fleet: Fleet) -> Array:
	if engine.state.is_over or not human or not _order_hint().is_empty():
		return []
	if fleet == null:
		return [["Space", "next"], ["Shift+Space", "end turn"], ["C", "colonies"], ["G", "galaxy"], ["Q/R", "rotate"]]
	var keys: Array = [["Space", "next"], ["Z", "skip"], ["D", "detach"], ["B", "build"], ["F", "found"], ["Shift+Click", "join"]]
	if _own_system_under_fleet() != null:
		keys.append(["S", "open"])
	return keys


func _hint_text(human: bool, fleet: Fleet) -> String:
	if engine.state.is_over:
		return "The campaign is over."
	if not human:
		return "Autoplay: the AI plays every faction. Press A to take back control." if autoplay \
				else "%s is moving..." % engine.state.current_faction()["name"]
	var text := ""
	var order_text := _order_hint()
	if not _placing.is_empty():
		return _lens_text()
	if not order_text.is_empty():
		text = order_text
	elif fleet == null:
		text = "Click a fleet or a system."
	elif not _split_ships.is_empty():
		text = "Click a highlighted neighbouring system for the detached ships. Esc or right-click cancels."
	elif _hover != null and _reach.has(_hover) and engine.state.fleet_at(_hover) != null \
			and engine.state.fleet_at(_hover).owner == player_faction and _hover != fleet.cell:
		text = ("Click: join %s (%d moves)" if _joining else "Click: select %s.  Shift-click: join it (%d moves)") \
				% [engine.state.fleet_at(_hover).name, _reach[_hover]["cost"]]
	elif _joining:
		text = "Click one of your fleets in reach for %s to join. Esc cancels." % fleet.name
	elif _hover != null and _hover in _attack_cells:
		var target_fleet := engine.state.fleet_at(_hover)
		var target_system := _planet_seen_at(_hover)
		if target_fleet != null:
			text = "Attack %s here" % target_fleet.name
		elif target_system != null:
			text = "Assault %s: %d gun(s) defend it, always a battle. %s" % [target_system.name,
					EmpireRules.defense_units(engine, target_system).size(), _assault_outcome_text(fleet, target_system)]
	elif _hover != null and _reach.has(_hover) and _hover != fleet.cell:
		text = "Move here: %d of %d moves" % [_reach[_hover]["cost"], fleet.moves_left]
	elif _hover != null and _hover != fleet.cell and engine.state.grid.has_cell(_hover) and engine.state.grid.is_passable(_hover):
		var turns := engine.travel_turns(fleet, _hover)
		if turns > 0:
			text = "Click: set course here, %d turn%s away (it flies on by itself each turn)" % [turns, "" if turns == 1 else "s"]
	elif _hover != null and _hover in _gate_cells:
		var far := engine.state.planet_at(_hover)
		text = "Jump through the Jump Gate to %s (ends this fleet's move)" % far.name
	elif _hover != null and _hover == fleet.cell and _own_system_under_fleet() != null:
		text = ("Click again (or press S) to open %s" if engine.is_system_scale() else "Click again (or press S) to open the %s system") \
				% _own_system_under_fleet().name
	else:
		text = "%s: click anywhere to move (far away sets a course)" % fleet.name
	if _hover != null:
		var planet := _planet_seen_at(_hover)
		if planet != null and engine.is_system_scale():
			var bdef: Dictionary = data.body_types.get(planet.bodies[0]["type"], {}) if not planet.bodies.is_empty() else {}
			text += "   ·   %s, %s%s" % [planet.name, bdef.get("name", "body").to_lower(),
					_deposit_hint(planet) if engine.is_surveyed(player_faction, planet) else " (not surveyed: deposits ?)"]
		elif planet != null:
			text += "   ·   %s system, %d bodies" % [planet.name, planet.bodies.size()]
		var anomaly := engine.state.anomaly_at(_hover)
		if not anomaly.is_empty() and engine.explored_cells(player_faction).has(_hover):
			text += "   ·   %s: end a move here with a commanded fleet to launch a mission" % anomaly["name"]
		var find := engine.state.discovery_at(_hover)
		if not find.is_empty() and engine.explored_cells(player_faction).has(_hover):
			var fdef: Dictionary = data.discoveries.get(find["kind"], {})
			text += "   ·   %s: %s" % [fdef.get("name", ""), fdef.get("description", "")]
		var standing: Dictionary = ModuleRules.all(engine).get(_hover, {}) if HexRules.enabled(engine) else {}
		if not standing.is_empty() and engine.explored_cells(player_faction).has(_hover):
			text += "   ·   %s of %s: %s" % [data.modules[standing["id"]]["name"], engine.state.planets[standing["planet"]].name,
					SiteLens.yields_text(data, ModuleRules.forecast(engine, standing["id"], _hover)["yields"])]
		var terrain := engine.state.grid.terrain_def(_hover)
		if standing.is_empty() and not terrain.is_empty() and engine.explored_cells(player_faction).has(_hover):
			var wonder := engine.state.wonder_at(_hover)
			if wonder.is_empty():
				text += "   ·   %s: %s" % [terrain.get("name", ""), terrain.get("description", "")]
			else:
				var wdef: Dictionary = data.wonders[wonder["kind"]]
				text += "   ·   %s, a wonder of space. Colony within 2 hexes: %s" % [wdef["name"], wdef.get("effect_text", "")]
	return text


## The body on a hex, if the player has found it yet.
func _planet_seen_at(cell: Vector2i) -> Planet:
	var p := engine.state.planet_at(cell)
	return p if p != null and engine.is_found(player_faction, p) else null


## ", volatiles (good), exotic matter (rich)" for a surveyed body's deposits in the hover hint.
func _deposit_hint(planet: Planet) -> String:
	var parts := PackedStringArray()
	for b in planet.bodies:
		var deposits := engine.known_deposits(player_faction, planet, b)
		for k: String in deposits:
			parts.append("%s (%s)" % [DepositRules.resource_name(data, k).to_lower(), DepositRules.richness_word(int(deposits[k]))])
	return (": " + ", ".join(parts)) if not parts.is_empty() else ""


func _select_next_fleet() -> void:
	_cycle(_attention_targets())


## Things waiting for you, in order: fleets that can move and have no orders (not automated), then
## colonies building nothing (without a governor). Tab and the main turn button step through them.
func _attention_targets() -> Array:
	var key := "%d:%d:%s:%s" % [engine.state.turn_number, _state_version, selected_fleet, selected_planet]
	if key == _attention_key:
		return _attention_cache.filter(func(t: Variant) -> bool: return is_instance_valid(t) and (t is Planet or engine.state.fleets.has(t.id)))
	_attention_key = key
	var out: Array = []
	for f in engine.state.fleets_of(player_faction):
		if f.moves_left > 0 and f.order.is_empty() and not Automation.is_automated(engine, f) \
				and int(_skipped.get(f.id, -1)) != engine.state.turn_number:
			out.append(f)
	for p: Planet in engine.state.planets_of(player_faction):
		if p.queue.is_empty() and p.backlog.is_empty() and not p.auto_build and p.has_colony() and not p.is_blockaded() \
				and EmpireRules.build_options(engine, p).any(func(o: Dictionary) -> bool: return o.get("ok", false)):
			out.append(p)
	_attention_cache = out
	return out


## Selects the target after the current selection (fleets and planets), focusing the camera on it.
func _cycle(targets: Array) -> void:
	if targets.is_empty():
		selected_fleet = ""
		return
	var start := 0
	for i in targets.size():
		var t: Variant = targets[i]
		if (t is Fleet and t.id == selected_fleet) or (t is Planet and t.id == selected_planet):
			start = i + 1
	var next: Variant = targets[start % targets.size()]
	selected_anomaly = ""
	if next is Fleet:
		selected_fleet = next.id
		selected_planet = ""
		board.focus_cell(next.cell)
	else:
		selected_planet = next.id
		selected_fleet = ""
		board.focus_cell(next.cell)


## C: step through your colonies.
func _cycle_colonies() -> void:
	_cycle(engine.state.planets_of(player_faction).filter(func(p: Planet) -> bool: return p.has_colony()))
	_refresh()


# --- The lens: settling, placing modules, what hexes give (SiteLens) -----------------

## The module being placed on the map: {"planet", "module"} or {}.
var _placing := {}
## Y: what every explored hex gives.
var _yield_lens := false
var _lens_key := ""
var _lens := {}


func _sending_settler() -> bool:
	var ship := _order_ship()
	return not ship.is_empty() and Fleet.role_of(data, ship["unit"]) == "colony"


## Picks a hex for a module of `planet_id` (from the colony screen's Modules tab).
func _start_placing(planet_id: String, module_id: String) -> void:
	var planet: Planet = engine.state.planets.get(planet_id)
	if planet == null or _busy or not _is_human_turn():
		return
	hud.system_view.close()
	_placing = {"planet": planet_id, "module": module_id}
	_send_uid = ""
	selected_fleet = ""
	selected_planet = planet_id
	board.focus_cell(planet.cell)
	hud.log_line(UiKit.color_tag("Pick a hex for the %s: the pips say what it would bring (Esc cancels)." % data.modules[module_id]["name"], Palette.TEXT_DIM))
	_refresh()


func _update_lens() -> void:
	if not HexRules.enabled(engine):
		return
	var human := not _busy and _is_human_turn()
	var hovered: Variant = _hover if _hover != null and engine.explored_cells(player_faction).has(_hover) else null
	if not human:
		_placing = {}
	if not _placing.is_empty() and engine.state.planets.has(_placing["planet"]):
		board.set_lens(SiteLens.placing(engine, engine.state.planets[_placing["planet"]], _placing["module"]))
		return
	var settling := human and _sending_settler()
	var key := "%s|%s|%d|%d|%s|%s" % [settling, _yield_lens, _state_version, engine.state.turn_number, board.shown_system, selected_planet]
	if key != _lens_key or engine.hex_cache.is_empty():
		_lens_key = key
		var colony: Planet = engine.state.planets.get(selected_planet)
		if settling:
			_lens = SiteLens.settling(engine, player_faction, board.shown_cells())
		elif _yield_lens:
			_lens = SiteLens.all_yields(engine, player_faction, board.shown_cells())
		elif colony != null and colony.owner == player_faction and colony.has_colony():
			_lens = SiteLens.colony(engine, colony)
		else:
			_lens = {}
	if settling and hovered != null and engine.state.planet_at(hovered) == null:
		var over := _lens.duplicate()
		over.merge(SiteLens.site(engine, player_faction, hovered), true)
		board.set_lens(over)
		return
	board.set_lens(_lens)


## The hint line while placing or settling, "" otherwise.
func _lens_text() -> String:
	if _hover == null:
		return "Pick a hex for the %s. Esc cancels." % data.modules[_placing["module"]]["name"] if not _placing.is_empty() else ""
	if not _placing.is_empty() and engine.state.planets.has(_placing["planet"]):
		return SiteLens.placing_text(engine, engine.state.planets[_placing["planet"]], _placing["module"], _hover)
	if HexRules.enabled(engine) and _sending_settler() and _planet_seen_at(_hover) == null and engine.explored_cells(player_faction).has(_hover):
		return SiteLens.site_text(engine, player_faction, _hover)
	return ""


# --- One-click orders for civilian ships (OrderShipCommand) ------------------------

## A ship picked with "Send to..." (or an idle-worker attention item): the next click on a world
## sends it there. "" when not targeting.
var _send_uid := ""
## "Join..." on a fleet's card: the next click on another of your fleets sends the selected one into it.
var _join_from := ""
var _joining: bool:
	get:
		return not _join_from.is_empty() and _join_from == selected_fleet  # selecting anything else drops it
	set(on):
		_join_from = selected_fleet if on else ""


func _start_send(uid: String) -> void:
	_send_uid = uid
	_placing = {}
	# Show the ship the order is for.
	var where := SystemRules.locate_ship(engine, player_faction, uid)
	if where.has("fleet") and selected_fleet != where["fleet"].id:
		selected_fleet = where["fleet"].id
		selected_planet = ""
		selected_anomaly = ""
		board.focus_cell(where["fleet"].cell)
	if _sending_settler():
		hud.log_line(UiKit.color_tag("Pick a world, or a bright hex for a space station (Esc cancels).", Palette.TEXT_DIM))
		_refresh()
		return
	hud.log_line(UiKit.color_tag("Click a world for it to work on (Esc cancels).", Palette.TEXT_DIM))
	_refresh()


## The civilian ship an order would go to now: the one being sent, or the only colony ship /
## constructor in the selected fleet. {} if none.
func _order_ship() -> Dictionary:
	if not _send_uid.is_empty():
		var where := SystemRules.locate_ship(engine, player_faction, _send_uid)
		return where.get("ship", {})
	var fleet: Fleet = engine.state.fleets.get(selected_fleet)
	if fleet == null or fleet.owner != player_faction or not fleet.is_civilian_only(data):
		return {}
	for s in fleet.ships:
		if Fleet.role_of(data, s["unit"]) in ["colony", "constructor"]:
			return s
	return {}


## What clicking `cell` would order: {"ship", "planet", "body", "action", "label"} or {}.
## Only for bodies where the ship can do its job (found a colony / build something).
func _order_at(cell: Variant) -> Dictionary:
	if cell == null or engine == null:
		return {}
	var ship := _order_ship()
	if ship.is_empty():
		return {}
	var planet := _planet_seen_at(cell)
	if planet == null and not _send_uid.is_empty() and Fleet.role_of(data, ship["unit"]) == "colony" and HexRules.enabled(engine):
		# An open hex: fly there and found a station.
		var where := SystemRules.locate_ship(engine, player_faction, ship["uid"])
		var found := FoundStationCommand.new(player_faction, where["fleet"].id if where.has("fleet") else "", ship["uid"], cell)
		return {"ship": ship["uid"], "station": found, "label": "Found a station"} if engine.validate(found).is_empty() else {}
	if planet == null or planet.bodies.size() != 1 and not engine.is_system_scale():
		return {}
	if planet == null or planet.bodies.is_empty():
		return {}
	var fleet: Fleet = engine.state.fleets.get(selected_fleet)
	# Clicking the selected fleet's own cell keeps its old meaning (open the body).
	if _send_uid.is_empty() and fleet != null and fleet.cell == cell:
		return {}
	var role := Fleet.role_of(data, ship["unit"])
	var b: Dictionary = planet.bodies[0]
	var label := SystemRules.order_label(engine, player_faction, role, planet, b)
	if label.is_empty():
		return {}
	return {"ship": ship["uid"], "planet": planet.id, "body": b["id"], "label": label,
			"action": OrderShipCommand.FOUND if role == "colony" else OrderShipCommand.JOB}


func _order_hint() -> String:
	if _send_uid.is_empty():
		return ""
	var ship := _order_ship()
	if ship.is_empty():
		return ""
	var order := _order_at(_hover)
	if order.has("station"):
		var away := _turns_to(_hover)
		return "Click: found a station (%s). %s" % ["here" if away == 0 else ("%d turn%s away" % [away, "" if away == 1 else "s"]), _lens_text()]
	if not order.is_empty():
		var planet: Planet = engine.state.planets[order["planet"]]
		var turns := _turns_to(planet.cell)
		return "Click: %s at %s (%s)%s" % [order["label"], planet.name,
				"here" if turns == 0 else ("%d turn%s away" % [turns, "" if turns == 1 else "s"]),
				"" if not _send_uid.is_empty() else ". Shift-click just moves."]
	if not _send_uid.is_empty():
		var why := _lens_text()
		return why if not why.is_empty() else "Click a world%s for %s. Esc or right-click cancels." % [" or a bright hex" if _sending_settler() else " to work on", ship["name"]]
	return ""


## Rough travel time for the order ship to `cell` (turns).
func _turns_to(cell: Vector2i) -> int:
	var where := SystemRules.locate_ship(engine, player_faction, _order_ship().get("uid", ""))
	var from: Vector2i = where["fleet"].cell if where.has("fleet") else (where["planet"].cell if where.has("planet") else cell)
	if from == cell:
		return 0
	var field := Pathfinding.distance_field(engine.state.grid, [cell] as Array[Vector2i])
	var speed := 3
	if where.has("fleet"):
		speed = maxi(engine.fleet_speed(where["fleet"]), 1)
	return ceili(float(field.get(from, 99)) / float(speed))


## The system under the selected fleet that its owner can open: their own, or an unclaimed one
## (where a Colony Ship or Constructor can start work).
func _own_system_under_fleet() -> Planet:
	var fleet: Fleet = engine.state.fleets.get(selected_fleet)
	if fleet == null or fleet.owner != player_faction:
		return null
	var planet := engine.state.planet_at(fleet.cell)
	return planet if planet != null and planet.owner in [player_faction, ""] else null


## Whether clicking this system opens the system map: it is yours, or you have ships working in it.
func _opens_system(planet: Planet) -> bool:
	if planet.owner == player_faction:
		return true
	for c in planet.civilians:
		if c["owner"] == player_faction:
			return true
	return false


func _fit_map() -> void:
	if engine != null and board != null:
		board.fit(hud.map_area())


# --- Text ---------------------------------------------------------------------

func _fleet_name(fleet: Fleet) -> String:
	return UiKit.color_tag(fleet.name, Palette.team_color(engine.state.faction(fleet.owner)["team"]))


func _resource_pills(yields: Dictionary) -> Array:
	var out: Array = []
	for k: String in yields:
		if not data.resources.has(k) or int(yields[k]) == 0:
			continue
		out.append({"resource": k, "text": "%+d" % int(yields[k]),
				"tooltip": "%+d %s per turn" % [int(yields[k]), DepositRules.resource_name(data, k).to_lower()]})
	return out


func _fleet_card(fleet: Fleet) -> Dictionary:
	var faction := engine.state.faction(fleet.owner)
	var mine := fleet.owner == player_faction
	var card := {"title": fleet.name, "subtitle": faction["name"],
			"subtitle_color": Palette.team_color(faction["team"]), "pills": [], "rows": [], "notes": [], "actions": []}
	if mine and Automation.is_automated(engine, fleet):
		card["pills"].append({"text": {"explore": "Exploring", "hold": "Holding"}.get(fleet.auto, "Automated"), "color": Palette.SHIELDS,
				"tooltip": "Acts on its own at the start of each turn."})
	if mine:
		card["pills"].append({"icon": "engine", "text": "%d/%d" % [fleet.moves_left, engine.fleet_speed(fleet)],
				"color": Palette.ACTIVE if fleet.moves_left > 0 else Palette.TEXT_DIM,
				"tooltip": "Moves: %d of %d hexes left this turn." % [fleet.moves_left, engine.fleet_speed(fleet)]})
		card["pills"].append({"icon": "sensor", "text": str(engine.fleet_sensor(fleet)), "color": Palette.TEXT_DIM,
				"tooltip": "Sensors: sees %d hexes." % engine.fleet_sensor(fleet)})
		var here := engine.state.planet_at(fleet.cell)
		if here != null and here.owner == fleet.owner:
			card["pills"].append({"icon": "repair", "text": "Repairing", "color": Palette.GOOD,
					"tooltip": "At your own system: %d%% hull repaired per turn." % roundi(GalaxyEngine.REPAIR_RATE * 100)})
	var commander := engine.state.commander_of(fleet)
	if commander != null:
		var cls: Dictionary = data.hero_classes[commander.class_id]
		var doctrine: Dictionary = data.statuses.get(HeroBuilder.command_status(commander, data), {})
		var order: Dictionary = data.abilities.get(HeroBuilder.command_order(commander, data), {})
		var tip := "%s: %s" % [doctrine.get("name", ""), doctrine.get("description", "")]
		if not order.is_empty():
			tip += "\nHero order, from the flagship: %s. %s" % [order.get("name", ""), order.get("description", "")]
		card["pills"].append({"text": "%s · %s %d" % [commander.name, cls.get("name", ""), commander.level],
				"color": Palette.GOOD if commander.is_ready() else Palette.BAD,
				"tooltip": tip if commander.is_ready()
						else "Away (%s) until turn %d: no doctrine bonus or hero order." % [commander.status.replace("_", " "), commander.busy_until]})
	elif mine and not fleet.is_civilian_only(data):
		card["pills"].append({"text": "No commander", "color": Palette.TEXT_DIM, "tooltip": "Assign a hero at a system you own (Heroes, H)."})
	card["section"] = "Ships"
	var team_color := Palette.team_color(faction["team"])
	for ship in fleet.ships:
		var def: Dictionary = data.units[ship["unit"]]
		var max_hull := int(def["stats"]["max_hull"])
		var cls := RoleRules.class_of(def)
		var n := Fleet.count_of(ship)
		var frac := Fleet.entry_hull(data, ship) / maxf(float(max_hull * n), 1.0)
		var row := {"text": ("%d× %s" % [n, ship["name"]]) if n > 1 else ship["name"], "bar": frac,
				"bar_color": Palette.HULL if frac > 0.5 else Palette.BAD,
				"value": ("%d/%d" % [ship["hull"], max_hull]) if n == 1 else "%d ships" % n,
				"tooltip": "%s\n%s" % [def.get("name", ""), RoleRules.summary(data, def)],
				"thumb": Thumbnails.unit(data, ship["unit"], faction.get("species", ""), team_color, Vector2i(92, 56))}
		if not cls.is_empty():
			row["tag"] = {"strike": "strike", "escort": "escort", "capital": "capital", "station": "station"}.get(cls, def.get("name", ""))
			row["tag_color"] = {"strike": Color("ff9a5a"), "escort": Color("6ad0ff"), "capital": Color("d8a8ff")}.get(cls, Palette.TEXT_DIM)
		var role := Fleet.role_of(data, ship["unit"])
		if role in ["colony", "constructor", "transport", "trade"] and str(ship["name"]).begins_with(str(def.get("name", role))):
			row.erase("tag")  # its name says what it is
		elif role in ["colony", "constructor", "transport", "trade"]:
			row["tag"] = def.get("name", role)
			row["tag_color"] = Palette.GOOD
		card["rows"].append(row)
	if mine and fleet.order.get("action", "") == FoundStationCommand.ACTION:
		var to := Vector2i(int(fleet.order["cell"][0]), int(fleet.order["cell"][1]))
		card["notes"].append({"text": "Orders: found a station, %d turn%s away. A manual move cancels them." % [
				maxi(engine.travel_turns(fleet, to), 1), "" if engine.travel_turns(fleet, to) == 1 else "s"], "color": Palette.ACTIVE})
	elif mine and fleet.order.get("action", "") == "goto":
		var to := Vector2i(int(fleet.order["cell"][0]), int(fleet.order["cell"][1]))
		var dest := engine.state.planet_at(to)
		card["notes"].append({"text": "On course%s: %d turn%s to go. It flies on by itself each turn." % [
				" for " + dest.name if dest != null else "", maxi(engine.travel_turns(fleet, to), 1),
				"" if engine.travel_turns(fleet, to) == 1 else "s"], "color": Palette.ACTIVE})
		if _is_human_turn() and not _busy:
			card["actions"].append({"id": "cancel_course", "label": "Cancel course"})
	elif mine and not fleet.order.is_empty() and engine.state.planets.has(fleet.order.get("planet", "")):
		var target: Planet = engine.state.planets[fleet.order["planet"]]
		var what := "found a colony" if fleet.order["action"] == OrderShipCommand.FOUND \
				else "build %s" % data.buildings.get(fleet.order.get("item", ""), {}).get("name", "a development")
		card["notes"].append({"text": "Orders: %s at %s. A manual move cancels them." % [what, target.name], "color": Palette.ACTIVE})
	if mine and _is_human_turn() and not _busy:
		card["actions"].append_array(_civilian_actions(fleet))
		if _own_system_under_fleet() != null:
			card["actions"].append({"id": "open", "label": "Open %s (S)" % _own_system_under_fleet().name})
		if fleet.ships.size() > 1:
			card["actions"].append({"id": "detach", "label": "Detach (D)", "tooltip": "Split ships off into a new fleet."})
		if _joinable(fleet):
			card["actions"].append({"id": "join", "label": "Join...", "tooltip": "Then click another of your fleets in reach: they fly on as one.\nWarships can escort civilian ships that way. (Shift-click does the same.)"})
		var civilians := fleet.ships.filter(func(x: Dictionary) -> bool: return Fleet.role_of(data, x["unit"]) in ["colony", "constructor"])
		if not civilians.is_empty():
			var all_auto := civilians.all(func(x: Dictionary) -> bool: return Automation.is_automated_ship(x))
			card["actions"].append({"id": "auto_civ", "label": "Stop automating" if all_auto else "Automate",
					"tooltip": "Let the ship pick its jobs and fly to them on its own, every turn." if not all_auto else "Give it orders yourself again."})
		card["actions"].append({"id": "skip", "label": "Skip turn (Z)", "tooltip": "Leave it be this turn: it stops asking for orders."})
		card["actions"].append({"id": "hold", "label": "Release" if fleet.auto == "hold" else "Hold",
				"tooltip": "Hold: it stays where it is and stops asking for orders until you release it (guard duty)." if fleet.auto != "hold" else "Give it orders yourself again."})
		if not fleet.is_civilian_only(data):
			card["actions"].append({"id": "auto_explore", "label": "Stop exploring" if fleet.auto == "explore" else "Auto-explore",
					"tooltip": "Fly to the nearest uncharted space every turn, avoiding fights it can't win." if fleet.auto != "explore" else "Give it orders yourself again."})
		if engine.is_sector():
			if engine.at_gate(fleet):
				card["actions"].push_front({"id": "jump", "label": "Jump to... (J)", "disabled": fleet.moves_left <= 0,
						"tooltip": "Through the jump gate to any system you know of: the fleet is in transit for a few turns."})
			else:
				card["actions"].append({"id": "to_gate", "label": "Fly to the gate",
						"tooltip": "Set course for this system's jump gate (then jump from there)."})
		if TraderRules.freighters_in(engine, fleet) > 0:
			var market := TraderRules.convoy_planet(engine, fleet)
			var why_not := TraderRules.convoy_error(engine, player_faction, fleet.id)
			card["actions"].push_front({"id": "sell", "disabled": not why_not.is_empty(),
					"label": ("Sell cargo at %s (+%d)" % [market.name, TraderRules.convoy_value(engine, player_faction, market) * TraderRules.freighters_in(engine, fleet)])
						if market != null else "Sell cargo",
					"tooltip": why_not if not why_not.is_empty() else "The freighters sell their cargo and are used up; any escort stays. The farther from home, the better the price."})
		for op: Dictionary in OperationRules.options(engine, fleet):
			var m: Dictionary = data.missions[op["mission"]]
			card["actions"].push_front({"id": "op:%s:%s" % [op["mission"], op["planet"]], "label": op["label"],
					"tooltip": "Hero operation: %s leads a squad in (a mission, recommended level %d).\n%s" % [
						engine.mission_heroes(fleet)[0].name, int(m.get("recommended_level", 1)), op["effect"]]})
		var blockaded := engine.state.planet_at(fleet.cell)
		if blockaded != null and blockaded.blockade == player_faction:
			var why := engine.raid_error(player_faction, fleet.id)
			card["actions"].push_front({"id": "raid", "label": "Raid %s" % blockaded.name, "disabled": not why.is_empty(),
					"tooltip": why if not why.is_empty() else "Strip the system: credits and strategic resources into your stores, a development knocked offline. Ends this fleet's move; once a turn. Bring a Troop Transport to take it instead."})
	return card


## Card buttons for the colony ships and constructors in a fleet: found / build on the body (or the
## bodies of the system) it stands at, and "Send to..." for a standing order elsewhere.
func _civilian_actions(fleet: Fleet) -> Array:
	var out: Array = []
	var here := engine.state.planet_at(fleet.cell)
	# In open space: the worlds next door (a new ship starts beside the one that built it).
	var worlds: Array[Planet] = []
	if here != null:
		worlds.append(here)
	else:
		for c in engine.state.grid.neighbors(fleet.cell):
			var next_door := _planet_seen_at(c)
			if next_door != null and next_door.owner in ["", player_faction]:
				worlds.append(next_door)
	for ship in fleet.ships:
		var role := Fleet.role_of(data, ship["unit"])
		if role not in ["colony", "constructor"]:
			continue
		if role == "colony" and here == null and HexRules.enabled(engine) and SiteRules.found_error(engine, player_faction, fleet.cell).is_empty():
			var worth := SiteRules.survey(engine, player_faction, fleet.cell)
			out.append({"id": "found:station:%s" % ship["uid"], "label": "Found station here (F)",
					"tooltip": "%s becomes a space station on this hex.\n%s" % [ship["name"], SiteLens.site_text(engine, player_faction, fleet.cell)],
					"color": SiteLens.GRADE_COLORS[SiteRules.grade(worth["score"])["text"]]})
		for planet in worlds:
			var at := "" if here != null else " at %s" % planet.name
			if role == "colony":
				for b in SystemRules.colony_targets(engine, planet, player_faction):
					out.append({"id": "found:%s:%s:%s" % [ship["uid"], planet.id, b["id"]], "label": "Found colony" + at if planet.bodies.size() == 1 else "Found colony on %s" % b["name"],
							"tooltip": "%s settles %s: the ship becomes the colony. (F)" % [ship["name"], b["name"]]})
			else:
				for t: Dictionary in SystemRules.development_targets(engine, planet, player_faction):
					var b: Dictionary = t["body"]
					var opts: Array = t["options"]
					if planet.bodies.size() > 1:  # a whole system: the default job per body, the rest via the system view
						var best := SystemRules.default_job(engine, player_faction, b, planet)
						opts = opts.filter(func(o: Dictionary) -> bool: return o["id"] == best)
					for o: Dictionary in opts:
						out.append({"id": "job:%s:%s:%s:%s" % [ship["uid"], planet.id, b["id"], o["id"]],
								"label": ("Build %s" % o["name"]) + (at if planet.bodies.size() == 1 else " on %s" % b["name"]),
								"disabled": not o["ok"], "tooltip": "%s, %d turns%s. (B builds the first)" % [EmpireRules.cost_text(engine, o["cost"]),
									o["turns"], "" if o["ok"] else "\n" + str(o["reason"])]})
		out.append({"id": "send:%s" % ship["uid"], "label": "Send %s to..." % ship["name"] if fleet.ships.size() > 1 else "Send to...",
				"tooltip": "Pick a world anywhere: the ship flies there and gets to work on its own."})
	return out


# --- Sector campaigns: the galaxy view and jumps -------------------------------

func _open_sector_map(fleet_id: String) -> void:
	if engine == null or not engine.is_sector():
		return
	hud.sector_map.open(engine, player_faction, fleet_id, board.shown_system)


## Opens a star system's map (picked on the galaxy map or a system tab).
func _focus_system(system_id: String) -> void:
	if engine == null or engine.system_def(system_id).is_empty():
		return
	# What was selected stays behind in its own system.
	var fleet: Fleet = engine.state.fleets.get(selected_fleet)
	if fleet != null and engine.system_at(fleet.cell) != system_id:
		selected_fleet = ""
		_send_uid = ""
		_split_ships.clear()
	if engine.state.planets.has(selected_planet) and engine.state.planets[selected_planet].system_id != system_id:
		selected_planet = ""
	if engine.state.anomalies.has(selected_anomaly) and engine.system_at(engine.state.anomalies[selected_anomaly]["cell"]) != system_id:
		selected_anomaly = ""
	board.show_system(system_id)
	_refresh()


## The board switched to another star system: the minimap and tabs follow.
func _on_system_shown(_system_id: String) -> void:
	_hover = null
	hud.minimap.setup(engine, board, player_faction)
	hud.minimap.sync(engine.explored_cells(player_faction), _visible)
	_refresh_system_tabs()


## One tab per star system you hold worlds in or have fleets in (or on the way to), plus the one on
## show; home first. The rest are a click away on the galaxy map.
func _refresh_system_tabs() -> void:
	if not engine.is_sector():
		hud.set_system_tabs([])
		return
	var worlds := {}
	var fleets := {}
	var waiting := {}
	var inbound := {}  # system id -> turns until the first of your fleets arrives
	for p: Planet in engine.state.planets_of(player_faction):
		worlds[p.system_id] = int(worlds.get(p.system_id, 0)) + 1
	for f: Fleet in engine.state.fleets_of(player_faction):
		if f.in_transit():
			var turns := maxi(1, int(f.transit["arrive"]) - engine.state.turn_number)
			inbound[f.transit["to"]] = mini(turns, int(inbound.get(f.transit["to"], turns)))
		else:
			var at := engine.system_at(f.cell)
			fleets[at] = int(fleets.get(at, 0)) + 1
	for t: Variant in _attention_targets():
		if t is Fleet:
			waiting[engine.system_at(t.cell)] = true
	var home := engine.state.home_planet(player_faction)
	var tabs: Array[Dictionary] = []
	for sys: Dictionary in engine.systems():
		var id: String = sys["id"]
		if not (worlds.has(id) or fleets.has(id) or inbound.has(id) or id == board.shown_system):
			continue
		var tip := PackedStringArray()
		if worlds.has(id):
			tip.append("%d world%s of yours" % [worlds[id], "" if worlds[id] == 1 else "s"])
		if fleets.has(id):
			tip.append("%d fleet%s%s" % [fleets[id], "" if fleets[id] == 1 else "s", " (waiting for orders)" if waiting.has(id) else ""])
		if inbound.has(id):
			tip.append("a fleet arrives in %d turn%s" % [inbound[id], "" if inbound[id] == 1 else "s"])
		tabs.append({"id": id, "name": sys.get("name", "?"), "current": id == board.shown_system,
				"color": Color(data.star_types.get(str(sys.get("star", "yellow")), {}).get("color", "#ffd88a")),
				"waiting": waiting.has(id), "inbound": int(inbound.get(id, 0)),
				"tooltip": "%s: %s" % [sys.get("name", "?"), ", ".join(tip) if not tip.is_empty() else "nothing of yours here"],
				"home": home != null and home.system_id == id})
	tabs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["home"] and not b["home"] if a["home"] != b["home"] else str(a["name"]) < str(b["name"]))
	hud.set_system_tabs(tabs)


## A free cell beside the nearest jump gate of the fleet's system (its own cell if none).
func _gate_spot(fleet: Fleet) -> Vector2i:
	if fleet == null:
		return Vector2i.ZERO
	var best := fleet.cell
	var best_d := 1 << 30
	for g in engine.gates_of(engine.system_at(fleet.cell)):
		for n in engine.state.grid.neighbors(g):
			if engine.state.grid.is_passable(n) and engine.state.fleet_at(n) == null:
				var d := engine.travel_turns(fleet, n)
				if d >= 0 and d < best_d:
					best_d = d
					best = n
	return best


func _on_card_action(id: String) -> void:
	if _busy or not _is_human_turn():
		return
	var parts := id.split(":")
	match parts[0]:
		"found":
			if parts[1] == "station":
				_submit(FoundStationCommand.new(player_faction, selected_fleet, parts[2]))
				return
			_submit(OrderShipCommand.new(player_faction, parts[1], parts[2], parts[3], OrderShipCommand.FOUND))
		"job":
			_submit(OrderShipCommand.new(player_faction, parts[1], parts[2], parts[3], OrderShipCommand.JOB, parts[4]))
		"send":
			_start_send(parts[1])
		"open":
			var under := _own_system_under_fleet()
			if under != null:
				_open_system(under.id)
		"detach":
			_start_split()
		"join":
			_joining = true
			_refresh()
		"raid":
			_submit(RaidCommand.new(player_faction, selected_fleet))
		"sell":
			_submit(TradeConvoyCommand.new(player_faction, selected_fleet))
		"op":
			_submit(OperationCommand.new(player_faction, selected_fleet, parts[1], parts[2]))
		"jump":
			_open_sector_map(selected_fleet)
		"to_gate":
			var gf: Fleet = engine.state.fleets.get(selected_fleet)
			var spot := _gate_spot(gf)
			if gf != null and spot != gf.cell:
				_submit(MoveFleetCommand.new(player_faction, gf.id, spot))
		"skip":
			_skip_selected()
		"hold":
			var hf: Fleet = engine.state.fleets.get(selected_fleet)
			if hf != null:
				hf.auto = "" if hf.auto == "hold" else "hold"
				_state_version += 1
				if hf.auto == "hold":
					_select_next_fleet()
				_refresh()
		"cancel_course":
			var cf: Fleet = engine.state.fleets.get(selected_fleet)
			if cf != null:
				cf.order = {}
				_state_version += 1
				_refresh()
		"auto_civ", "auto_explore":
			var fleet: Fleet = engine.state.fleets.get(selected_fleet)
			if fleet == null:
				return
			if parts[0] == "auto_explore":
				fleet.auto = "" if fleet.auto == "explore" else "explore"
			else:
				var civilians := fleet.ships.filter(func(x: Dictionary) -> bool: return Fleet.role_of(data, x["unit"]) in ["colony", "constructor"])
				var on := not civilians.all(func(x: Dictionary) -> bool: return Automation.is_automated_ship(x))
				for x: Dictionary in civilians:
					x["auto"] = on
				fleet.order = {}
			_state_version += 1
			_continue(_token)  # let it act right away


## B / F: the first build / found button of the selected fleet's card.
func _card_hotkey(prefix: String) -> void:
	var fleet: Fleet = engine.state.fleets.get(selected_fleet)
	if fleet == null or fleet.owner != player_faction:
		return
	for a: Dictionary in _civilian_actions(fleet):
		if str(a["id"]).begins_with(prefix) and not a.get("disabled", false):
			_on_card_action(a["id"])
			return


func _anomaly_card(a: Dictionary) -> Dictionary:
	var mission: Dictionary = data.missions[a["mission"]]
	var needs := "A fleet with a ready commander can launch it." if mission.get("requires_hero", true) else "Any fleet can launch it."
	return {"title": a["name"], "subtitle": mission.get("name", ""), "subtitle_color": Palette.ACTIVE,
			"pills": [{"text": "Away team %d" % int(mission.get("squad_size", 4)), "color": Palette.TEXT},
				{"text": "%d turns" % int(mission.get("duration", 2)), "color": Palette.TEXT_DIM, "tooltip": "Heroes are away this long."},
				{"text": "Level %d+" % int(mission.get("recommended_level", 1)), "color": Palette.TEXT_DIM, "tooltip": "Recommended hero level."}],
			"notes": [{"text": mission.get("description", ""), "color": Palette.TEXT}, {"text": needs + " End a move on it."}]}


func _planet_card(planet: Planet) -> Dictionary:
	var level := engine.intel_level(player_faction, planet, _visible)
	var who := engine.known_owner(player_faction, planet, _visible)
	var owner := "Unclaimed"
	var color := Palette.NEUTRAL
	if who == "?":
		owner = "Owner unknown"
	elif not who.is_empty():
		var f := engine.state.faction(who)
		owner = f["name"]
		color = Palette.team_color(f["team"])
	var star: Dictionary = data.star_types.get(planet.star, {})
	var card := {"title": planet.name, "subtitle": "%s · %s" % [owner, star.get("name", "")], "subtitle_color": color,
			"pills": _resource_pills(EmpireRules.planet_yields(engine, planet)) if planet.owner == player_faction else [],
			"section": "Bodies" if planet.bodies.size() > 1 else "Body", "rows": [], "notes": [], "actions": []}
	if planet.owner != player_faction:
		var seen := engine.last_seen(player_faction, planet)
		card["pills"].append({
			"live": {"text": "Live", "color": Palette.GOOD, "tooltip": "In sensor range now: what you see is current."},
			"surveyed": {"text": "Surveyed · turn %d" % seen, "color": Palette.ACTIVE,
					"tooltip": "Deposits and traits are known. The owner and developments are as last seen on turn %d." % seen},
			"scanned": {"text": "Scanned · turn %d" % seen if seen >= 0 else "Scanned", "color": Palette.SHIELDS,
					"tooltip": "Developments and owner as last seen. Fly a ship to or next to it to survey deposits and traits."},
			"charted": {"text": "Charted", "color": Palette.TEXT_DIM,
					"tooltip": "On the star charts only: send a ship within sensor range to learn who holds it and what's there."},
		}[level])
	if level == "charted":
		card.erase("section")
		card["rows"] = []
		card["notes"].append({"text": "Uncharted territory: scout it to learn who holds it and what's there."})
		return card
	if not planet.owner.is_empty() and engine.state.faction(planet.owner).get("market", false):
		card["pills"].append({"text": "Trading port", "color": Palette.GOOD,
				"tooltip": "Visiting traders sail from here. A Freighter sells its cargo here for half again more (+%d)." \
						% TraderRules.convoy_value(engine, player_faction, planet)})
	if not planet.owner.is_empty() and planet.owner != player_faction:
		for m: Dictionary in OperationRules.missions(engine):
			if OperationRules.target_error(engine, player_faction, m, planet).is_empty():
				var wait := OperationRules.cooldown(engine, player_faction)
				card["notes"].append({"text": "Hero operation: %s. %s Bring a fleet with a commander within 2 hexes of it.%s" % [
						m["operation"]["label"], m["operation"]["effect"],
						" (Your agents are regrouping: ready in %d turns.)" % wait if wait > 0 else ""]})
	if engine.gate_kind(planet) == "jump":
		card["pills"].append({"text": "Jump Gate", "color": Color(0.4, 0.95, 1.0), "tooltip": "Its owner's fleets jump between their Jump Gates."})
	var defenses := EmpireRules.defense_units(engine, planet).size()
	if defenses > 0:
		card["pills"].append({"text": "%d gun%s" % [defenses, "" if defenses == 1 else "s"], "color": Palette.BAD,
				"tooltip": "Attackers always have to fight the defenses."})
	if planet.is_blockaded():
		card["pills"].append({"text": "Blockaded", "color": Palette.BAD,
				"tooltip": "Blockaded by %s: no production, no growth." % engine.state.faction(planet.blockade)["name"]})
	for b in planet.bodies:
		var bdef: Dictionary = data.body_types.get(b["type"], {})
		var text: String = b.get("name", bdef.get("name", b["type"])) if planet.bodies.size() > 1 else bdef.get("name", b["type"])
		var row := {"text": text, "color": Color(bdef.get("surface", {}).get("accent", "#cccccc")).lerp(Palette.TEXT, 0.5)}
		var tips := PackedStringArray([bdef.get("name", b["type"])])
		var main := ""
		for x: String in b["buildings"]:
			if main.is_empty() or x == "colony":
				main = x
		if not main.is_empty():
			row["tag"] = data.buildings[main]["name"] if main != "colony" else "Colony %d/%d" % [EmpireRules.pop(b), EmpireRules.pop_cap(engine, b, planet.owner)]
			row["tag_color"] = Palette.GOOD if planet.owner == player_faction else color
			tips.append("Buildings: " + ", ".join(b["buildings"].map(func(x: String) -> String: return data.buildings[x]["name"])))
		var deposits := engine.known_deposits(player_faction, planet, b)
		var dep := PackedStringArray()
		for k: String in deposits:
			dep.append("%s%d" % [DepositRules.resource_name(data, k).substr(0, 1).to_upper(), int(deposits[k])])
			tips.append("%s deposit, richness %d%s" % [DepositRules.resource_name(data, k), int(deposits[k]),
					" (tapped)" if DepositRules.is_tapped(data, b, k) else ""])
		var known := engine.known_traits(player_faction, planet, b)
		for t: String in known:
			tips.append("%s: %s" % [data.planet_traits[t]["name"], data.planet_traits[t].get("description", "")])
		if not engine.is_surveyed(player_faction, planet):
			row["value"] = "?"
			tips.append("Not surveyed: fly a ship to or next to it to see deposits and traits.")
		elif not dep.is_empty():
			row["value"] = " ".join(dep)
			row["value_color"] = Palette.ACTIVE
		if EmpireRules.is_offline(engine, b):
			row["value"] = "raided"
			row["value_color"] = Palette.BAD
		row["tooltip"] = "\n".join(tips)
		card["rows"].append(row)
	for mp_id in planet.megaprojects:
		card["notes"].append({"text": "Wonder: %s" % data.megaprojects[mp_id]["name"], "color": Palette.ACTIVE})
	if planet.owner == player_faction:
		if planet.queue.is_empty() and planet.backlog.is_empty():
			card["notes"].append({"text": "Building nothing: open it to choose.", "color": Palette.BAD})
		elif planet.queue.is_empty():
			card["notes"].append({"text": "Next order waiting for resources.", "color": Palette.ACTIVE})
		else:
			card["notes"].append({"text": "Building %s (%d/%d turns)" % [SystemView._queue_name(data, planet), planet.queue["progress"], planet.queue["turns"]],
					"color": Palette.ACTIVE})
		card["actions"].append({"id": "open_planet", "label": "Open (S)"})
		if not planet.colonies().is_empty():
			card["actions"].append({"id": "governor", "label": "Governor: on" if planet.auto_build else "Governor: off",
					"tooltip": "With the governor on, the colony picks its next build itself whenever it is idle."})
		if planet.auto_build:
			card["pills"].append({"text": "Governor", "color": Palette.SHIELDS, "tooltip": "Picks its own builds when idle."})
	elif planet.owner.is_empty():
		card["notes"].append({"text": "Unclaimed: a Colony Ship (habitable world) or a Constructor claims it."})
	elif not engine.state.at_war(player_faction, planet.owner):
		card["notes"].append({"text": "At peace with you: can't be captured."})
	var mine_here := planet.civilians.filter(func(c: Dictionary) -> bool: return c["owner"] == player_faction)
	for c: Dictionary in mine_here:
		var job: Dictionary = c.get("job", {})
		card["notes"].append({"text": "%s: %s" % [c["name"], "building %s (%d turns left)" % [data.buildings[job["building"]]["name"], int(job.get("turns_left", 0))]
				if not job.is_empty() else "idle"], "color": Palette.GOOD})
	var waiting := PackedStringArray()
	for h in engine.state.heroes_of(player_faction):
		if h.planet_id == planet.id and h.fleet_id.is_empty() and h.status != Hero.CAPTURED and h.status != Hero.DEAD:
			waiting.append(h.name)
	if not waiting.is_empty():
		card["notes"].append({"text": "Heroes waiting here: %s (assign them with H)" % ", ".join(waiting)})
	return card


func _mission_briefing(fleet: Fleet, mission: Dictionary) -> String:
	var lines := PackedStringArray([mission.get("description", "")])
	var target := engine.pending_mission_target()
	if target != null:
		lines.append(UiKit.color_tag("[b]Target: %s[/b] (%s). On success: %s" % [target.name,
				engine.state.faction(target.owner).get("name", "?"), mission["operation"]["effect"]], Palette.GOOD))
	var prize := engine.pending_boarding_ship()
	if not prize.is_empty():
		var holder: Fleet = engine.state.fleets[engine.state.pending_mission["ship_fleet"]]
		lines.append(UiKit.color_tag("[b]Prize: %s[/b] (%s, %s). Take the bridge and she joins %s." % [prize["name"],
				data.units[prize["unit"]].get("name", prize["unit"]), engine.state.faction(holder.owner).get("name", "?"), fleet.name], Palette.GOOD))
	return "\n\n".join(lines)


## The mission dialog's picture: the away team against the hostiles, then the stakes as chips.
func _mission_strip(fleet: Fleet, mission: Dictionary) -> Control:
	var faction := engine.state.faction(fleet.owner)
	var style: String = faction.get("species", "")
	var color := Palette.team_color(faction["team"])
	var heroes := engine.mission_heroes(fleet)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)

	# Away team: each hero with class and level, then the marines as one group.
	var team_cells: Array[Control] = []
	for h in heroes:
		var def := HeroBuilder.unit_def(h, data)
		var cls: String = data.hero_classes[h.class_id].get("name", "")
		team_cells.append(_figure(Thumbnails.model(data, Unit3D.model_id_for(data, def, style), style, color, Vector2i(110, 110)),
				h.name, "%s %d" % [cls, h.level], Palette.ACTIVE, "%s, level %d %s" % [h.name, h.level, cls]))
	var marines := int(mission.get("squad_size", 4)) - heroes.size()
	if marines > 0:
		var marine: String = mission.get("marine_unit", "marine")
		team_cells.append(_figure(Thumbnails.unit(data, marine, style, color, Vector2i(110, 110)),
				data.units[marine].get("name", "Marine"), "%d×" % marines, Palette.TEXT_DIM, ""))
	row.add_child(_figure_panel("%s away team" % fleet.name, color, team_cells))
	var vs := UiKit.header("VS", 22, Palette.ACTIVE)
	vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(vs)

	# Hostiles, grouped by kind.
	var counts := {}
	var order: Array[String] = []
	for e: Dictionary in mission.get("enemies", []):
		var unit_id: String = e.get("unit", "")
		if not data.units.has(unit_id):
			continue
		if not counts.has(unit_id):
			order.append(unit_id)
		counts[unit_id] = int(counts.get(unit_id, 0)) + 1
	var foe_cells: Array[Control] = []
	for unit_id in order:
		var def: Dictionary = data.units[unit_id]
		foe_cells.append(_figure(Thumbnails.unit(data, unit_id, "", Palette.BAD, Vector2i(110, 110)), def.get("name", unit_id),
				"%d×" % counts[unit_id], Palette.TEXT_DIM, def.get("description", "")))
	if foe_cells.is_empty():
		foe_cells.append(UiKit.label("Unknown", 13, Palette.TEXT_DIM))
	row.add_child(_figure_panel(mission.get("enemy_name", "Hostiles"), Palette.BAD, foe_cells))

	# The stakes: recommended level, time away, what happens to the fallen.
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 6)
	chips.add_theme_constant_override("v_separation", 4)
	var rec := int(mission.get("recommended_level", 1))
	var under := not heroes.is_empty() and heroes[0].level < rec
	chips.add_child(UiKit.icon_chip("growth", "Level %d recommended" % rec, Palette.BAD if under else Palette.TEXT_DIM,
			"Your hero is below the recommended level." if under else "Recommended hero level", 12))
	chips.add_child(UiKit.icon_chip("turns", "%d turns away" % int(mission.get("duration", 2)), Palette.TEXT_DIM,
			"%s will be away for %d turns: %s loses its doctrine bonus meanwhile." % [
				heroes[0].name if not heroes.is_empty() else "The team", int(mission.get("duration", 2)), fleet.name], 12))
	var risk := "Heroes who fall will be killed (permadeath)." if engine.state.permadeath \
			else "Heroes who fall are injured on success, or captured if the mission fails (a rescue mission follows)."
	if engine.pending_mission_target() != null and not engine.state.permadeath:
		risk = "Heroes who fall are injured: the fleet pulls the team out either way."
	chips.add_child(UiKit.icon_chip("shield", "Permadeath" if engine.state.permadeath else "Fallen heroes survive",
			Palette.BAD if engine.state.permadeath else Palette.TEXT_DIM, risk, 12))
	box.add_child(chips)
	return box


## A figure in a mission strip: a picture over a name and a small caption.
func _figure(tex: Texture2D, title: String, caption: String, caption_color: Color, tooltip: String) -> Control:
	var cell := VBoxContainer.new()
	cell.add_theme_constant_override("separation", 0)
	cell.tooltip_text = tooltip
	cell.mouse_filter = Control.MOUSE_FILTER_PASS
	cell.add_child(UiKit.thumb(tex, Vector2(72, 72)))
	var name_label := UiKit.label(title, 11, Palette.TEXT)
	name_label.custom_minimum_size = Vector2(100, 0)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	cell.add_child(name_label)
	var cap := UiKit.label(caption, 11, caption_color)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cell.add_child(cap)
	return cell


func _figure_panel(title: String, color: Color, cells: Array[Control]) -> Control:
	var card := UiKit.panel(Color(color.darkened(0.8), 0.9), Color(color, 0.6))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)
	box.add_child(UiKit.label(title, 15, color))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	for c in cells:
		flow.add_child(c)
	box.add_child(flow)
	return card


## The mission report's picture: each hero with what became of them, then the rewards as chips.
func _mission_report_strip(e: Dictionary, fleet: Fleet) -> Control:
	var faction := engine.state.faction(player_faction)
	var style: String = faction.get("species", "")
	var color := Palette.team_color(faction["team"])
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	var cells: Array[Control] = []
	for hero_id: String in e["heroes"]:
		var h: Hero = engine.state.heroes[hero_id]
		var fate := String(e["heroes"][hero_id])
		var fig := _figure(Thumbnails.model(data, Unit3D.model_id_for(data, HeroBuilder.unit_def(h, data), style), style, color, Vector2i(110, 110)),
				h.name, fate.capitalize(), Palette.GOOD if fate == "returned" else Palette.BAD, "%s: %s" % [h.name, fate])
		cells.append(fig)
	if not cells.is_empty():
		var team_name := "%s away team" % fleet.name if fleet != null else "Away team"
		box.add_child(_figure_panel(team_name, Palette.GOOD if e["success"] else Palette.BAD, cells))
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 6)
	chips.add_theme_constant_override("v_separation", 4)
	if int(e.get("xp", 0)) > 0:
		chips.add_child(UiKit.icon_chip("growth", "+%d XP" % e["xp"], Palette.ACTIVE, "Experience for the heroes", 13))
	if int(e.get("loyalty", 0)) != 0:
		chips.add_child(UiKit.icon_chip("shield", "Loyalty %+d" % e["loyalty"], Palette.GOOD if e["loyalty"] > 0 else Palette.BAD, "", 13))
	for k in ["credits", "alloys"]:
		if int(e.get(k, 0)) != 0:
			chips.add_child(UiKit.resource_chip(data, k, "%+d" % int(e[k]), "", 13))
	for k: String in e.get("strategic", {}):
		chips.add_child(UiKit.resource_chip(data, k, "%+d" % int(e["strategic"][k]), DepositRules.resource_name(data, k), 13))
	if int(e.get("research", 0)) != 0:
		chips.add_child(UiKit.resource_chip(data, "research", "%+d" % int(e["research"]), "Research progress", 13))
	if chips.get_child_count() > 0:
		box.add_child(chips)
	return box


func _mission_report(events: Array[Dictionary]) -> String:
	var lines := PackedStringArray()
	for e in events:
		match e["type"]:
			GalaxyEvents.MISSION_RESOLVED:
				if not e.get("loot_text", "").is_empty():
					lines.append(UiKit.color_tag(e["loot_text"], Palette.TEXT_DIM))
				var op: Dictionary = e.get("operation", {})
				if op.has("captured"):
					lines.append(UiKit.color_tag("[b]%s is yours[/b]" % engine.state.planets[op["captured"]].name, Palette.GOOD))
				if op.has("ship"):
					lines.append(UiKit.color_tag("[b]Captured: %s[/b] (%s) joins your fleet" % [op["ship"], data.units[op["unit"]].get("name", op["unit"])], Palette.GOOD))
				if op.has("tech"):
					lines.append(UiKit.color_tag("[b]Stolen: %s[/b] (you know it now)" % data.techs[op["tech"]]["name"], Palette.GOOD))
				if not e.get("intel", []).is_empty():
					lines.append("Intel: star charts around %s" % ", ".join(e["intel"]))
				for item_id: String in e["items"]:
					lines.append("Recovered: [b]%s[/b] (equip it in the Heroes panel)" % data.items[item_id]["name"])
				for t: String in e["traits"]:
					lines.append("New trait: %s (%s)" % [data.traits[t]["name"], data.traits[t]["description"]])
			GalaxyEvents.HERO_LEVELED:
				var skills := PackedStringArray()
				for ability_id: String in e["skills"]:
					skills.append(data.abilities[ability_id]["name"])
				lines.append(UiKit.color_tag("%s reached level %d%s" % [engine.state.heroes[e["hero"]].name, e["level"],
						(": learned " + ", ".join(skills)) if not skills.is_empty() else ""], Palette.ACTIVE))
			GalaxyEvents.ANOMALY_CHANGED:
				lines.append(UiKit.color_tag("New mission: %s" % e["name"], Palette.BAD))
			GalaxyEvents.HERO_FREED:
				lines.append(UiKit.color_tag("%s has been rescued" % engine.state.heroes[e["hero"]].name, Palette.GOOD))
	return "\n".join(lines)


## "+45 alloys, Interceptor joins the fleet, map revealed (radius 4)".
## The card that greets a wonder: the thing itself turning in 3D, what it is, what being first
## brought you and what settling near it would.
func _wonder_card(e: Dictionary) -> void:
	var def: Dictionary = data.wonders[e["wonder"]]
	var color := Color(str(def["color"])).lightened(0.35)
	board.focus_cell(e["cell"])
	var picture := WonderShowcase.new()
	picture.setup(e["wonder"], data)
	var lines := PackedStringArray(["[i]%s[/i]" % def["lore"]])
	if e.get("first", false):
		lines.append(UiKit.color_tag("First to find it:", Palette.ACTIVE) + " " + _reward_text(e["rewards"]))
	else:
		lines.append(UiKit.color_tag("Someone has been here before you.", Palette.TEXT_DIM))
	var yields := PackedStringArray()
	for k: String in def.get("yields", {}):
		yields.append("+%s %s" % [str(int(def["yields"][k])), DepositRules.resource_name(data, k).to_lower() if data.resources.has(k) else k])
	lines.append("%s a colony within 2 hexes. %s%s" % [UiKit.color_tag("Hold it with", color), def.get("effect_text", ""),
			(" (and %s from its hex)" % ", ".join(yields)) if not yields.is_empty() else ""])
	hud.ask("Wonder of space: %s" % def["name"], "\n\n".join(lines), [{"id": "ok", "label": "Marvellous"}], Vector2(640, 540), picture)
	await hud.dialog_choice


func _reward_text(r: Dictionary) -> String:
	var parts := PackedStringArray()
	for k in DepositRules.stockpiled(data):
		if r.has(k):
			parts.append(UiKit.color_tag("+%d %s" % [r[k], DepositRules.resource_name(data, k).to_lower()], Color(data.resources[k]["color"])))
	if r.has("research"):
		parts.append(UiKit.color_tag("+%d research progress" % r["research"], Color(data.resources["research"]["color"])))
	if r.has("ship"):
		parts.append("a %s joins the fleet" % data.units[r["ship"]].get("name", r["ship"]))
	if r.has("item"):
		parts.append("found: [b]%s[/b] (equip it in the Heroes panel)" % data.items[r["item"]]["name"])
	if r.has("intel"):
		parts.append("star charts for the surrounding systems")
	if r.has("xp"):
		parts.append("+%d XP for the commander" % r["xp"])
	if r.has("damage"):
		parts.append(UiKit.color_tag("every ship loses %d%% hull" % roundi(float(r["damage"]) * 100.0), Palette.BAD))
	if r.has("ambush"):
		parts.append(UiKit.color_tag("hostiles close in!", Palette.BAD))
	if r.has("event"):
		parts.append(UiKit.color_tag("a decision awaits", Palette.ACTIVE))
	return ", ".join(parts) if not parts.is_empty() else "Nothing of use."


func _battle_preview(b: Dictionary, attacker: Fleet, defender: Fleet) -> String:
	var lines := PackedStringArray()
	var planet := engine.state.planet_at(b["cell"])
	if defender == null:
		lines.append("[b]%s[/b] attacks the defenses of [b]%s[/b] (%d gun%s)." % [_fleet_name(attacker), planet.name,
				EmpireRules.defense_units(engine, planet).size(), "" if EmpireRules.defense_units(engine, planet).size() == 1 else "s"])
		lines.append(UiKit.color_tag(_assault_outcome_text(attacker, planet), Palette.TEXT_DIM))
		return "\n".join(lines)
	if planet != null and planet.owner == defender.owner and not EmpireRules.defense_units(engine, planet).is_empty():
		lines.append(UiKit.color_tag("%s's defense platforms join the fight." % planet.name, Palette.BAD))
	for fleet in [attacker, defender]:
		var cmdr := engine.state.active_commander(fleet)
		if cmdr != null:
			lines.append(UiKit.color_tag("%s commands %s (%s)" % [cmdr.name, (fleet as Fleet).name,
					data.statuses[HeroBuilder.command_status(cmdr, data)].get("name", "")], Palette.TEXT_DIM))
	if b.get("ambush", false) or attacker.owner != player_faction and defender.owner == player_faction:
		lines.append(UiKit.color_tag("Enemy contact!", Palette.BAD))
	var map_name: String = BattleEngine.map_def_for(data, engine.pending_battle_scenario()).get("name", "")
	lines.append("")
	lines.append(UiKit.color_tag("Battlefield: %s. Damage to hulls carries over after the battle." % map_name, Palette.TEXT_DIM))
	return "\n".join(lines)


## Both sides of a coming battle as pictures: each fleet's ships (with hull bars) and, at a defended
## system, its gun platforms, with "VS" between.
func _versus_strip(attacker: Fleet, defender: Fleet, planet: Planet) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.add_child(_side_panel(attacker, null))
	var vs := UiKit.header("VS", 22, Palette.ACTIVE)
	vs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(vs)
	var guarded := planet if planet != null and not EmpireRules.defense_units(engine, planet).is_empty() \
			and (defender == null or planet.owner == defender.owner) else null
	var ours := _side_panel(defender, guarded)
	row.add_child(ours)
	# Everyone who stands with the defender (SupportRules).
	for id: String in engine.state.pending_battle.get("support", []):
		var friend: Fleet = engine.state.fleets.get(id)
		if friend != null:
			ours.get_child(0).add_child(UiKit.pill("+ %s (%d ships)" % [friend.name, friend.ship_total()], Palette.team_color(engine.state.faction(friend.owner)["team"]),
					"Fights on this side: it stands within one hex"))
	return row


## The battle report's picture: each side's survivors (hull bars) and the names of the ships it lost.
func _report_strip(e: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	for side: Array in [[e["attacker"], e["attacker_name"]], [e["defender"], e["defender_name"]]]:
		var fleet: Fleet = engine.state.fleets.get(side[0])
		var card: Control
		if fleet != null and not fleet.ships.is_empty():
			card = _side_panel(fleet, null)
		else:
			card = UiKit.panel(Color(0.12, 0.05, 0.06, 0.9), Color(Palette.BAD, 0.6))
			card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var vb := VBoxContainer.new()
			vb.add_child(UiKit.label(side[1], 15, Palette.TEXT_DIM))
			var planet_side := String(side[0]).is_empty()
			vb.add_child(UiKit.label("%d defense platform(s) destroyed" % int(e.get("platforms_lost", 0)) if planet_side else "No survivors", 13, Palette.BAD))
			card.add_child(vb)
			if planet_side:
				row.add_child(card)
				continue
		var lost: Array = e["losses"].get(side[0], [])
		var box := card.get_child(0) as VBoxContainer
		var flow := HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 4)
		flow.add_theme_constant_override("v_separation", 4)
		if lost.is_empty():
			flow.add_child(UiKit.pill("No losses", Palette.GOOD, "", 11))
		for name: String in lost:
			flow.add_child(UiKit.pill("✕ " + name, Palette.BAD, "Destroyed", 11))
		box.add_child(flow)
		row.add_child(card)
	return row


func _side_panel(fleet: Fleet, planet: Planet) -> Control:
	var owner_id := fleet.owner if fleet != null else planet.owner
	var faction := engine.state.faction(owner_id)
	var color := Palette.team_color(faction.get("team", 0))
	var card := UiKit.panel(Color(color.darkened(0.8), 0.9), Color(color, 0.6))
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	card.add_child(box)
	box.add_child(UiKit.label(fleet.name if fleet != null else planet.name, 15, color))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	box.add_child(flow)
	var style: String = faction.get("species", "")
	if fleet != null:
		for ship in fleet.ships:
			var def: Dictionary = data.units[ship["unit"]]
			var n := Fleet.count_of(ship)
			var max_hull := int(def["stats"]["max_hull"]) * n
			var cell := VBoxContainer.new()
			cell.add_theme_constant_override("separation", 1)
			cell.tooltip_text = "%s (%s)\nHull %d / %d" % [ship["name"], def.get("name", ""), int(Fleet.entry_hull(data, ship)), max_hull]
			cell.mouse_filter = Control.MOUSE_FILTER_PASS
			cell.add_child(UiKit.thumb(Thumbnails.unit(data, ship["unit"], style, color, Vector2i(120, 76)), Vector2(70, 44)))
			var bar := SelectionCard._Bar.new()
			var frac := Fleet.entry_hull(data, ship) / maxf(float(max_hull), 1.0)
			bar.frac = frac
			bar.color = Palette.HULL if frac > 0.5 else Palette.BAD
			bar.custom_minimum_size = Vector2(70, 5)
			cell.add_child(bar)
			if n > 1:
				cell.add_child(UiKit.label("%d×" % n, 11, Palette.TEXT_DIM))
			flow.add_child(cell)
	if planet != null:
		var guns := EmpireRules.defense_units(engine, planet).size()
		var cell := VBoxContainer.new()
		cell.tooltip_text = "%d orbital gun%s" % [guns, "" if guns == 1 else "s"]
		cell.mouse_filter = Control.MOUSE_FILTER_PASS
		cell.add_child(UiKit.thumb(Thumbnails.building(data, "defense_platform", style, color, Vector2i(120, 76)), Vector2(70, 44)))
		cell.add_child(UiKit.label("%d× guns" % guns, 11, Palette.TEXT_DIM))
		flow.add_child(cell)
	return card


## What winning an assault on a system gets the attacker.
func _assault_outcome_text(fleet: Fleet, planet: Planet) -> String:
	if planet.colonies().is_empty() or engine.state.faction(planet.owner).get("role", "") == "barbarian":
		return "Win and the fleet takes the system."
	if fleet.has_role(data, "transport"):
		return "Win and the Troop Transport lands: the system changes hands."
	return "Win and the fleet blockades the system (no production or growth while it stays). Taking a colony needs a Troop Transport in the fleet."


func _battle_report(events: Array[Dictionary]) -> String:
	for e in events:
		if e["type"] != GalaxyEvents.BATTLE_RESOLVED:
			continue
		var lines := PackedStringArray()
		if e["winner"] == "":
			lines.append("Both fleets withdraw.")
		lines.append(UiKit.color_tag("After %d round%s." % [int(e.get("rounds", 0)), "" if int(e.get("rounds", 0)) == 1 else "s"], Palette.TEXT_DIM))
		if e.get("platforms_lost", 0) > 0:
			lines.append("%d defense platform(s) destroyed" % e["platforms_lost"])
		for ev in events:
			match ev["type"]:
				GalaxyEvents.SALVAGED:
					if ev["faction"] == player_faction:
						lines.append(UiKit.color_tag("Salvage: %s%s" % [", ".join(_amounts(ev["salvage"])),
								"" if str(ev["item"]).is_empty() else " and %s" % data.items[ev["item"]]["name"]], Palette.ACTIVE))
				GalaxyEvents.PLANET_CAPTURED:
					lines.append(UiKit.color_tag("%s now belongs to %s" % [engine.state.planets[ev["planet"]].name,
							engine.state.faction(ev["faction"])["name"]], Palette.GOOD if ev["faction"] == player_faction else Palette.BAD))
				GalaxyEvents.BLOCKADE_STARTED:
					lines.append(UiKit.color_tag("%s is blockaded: no production or growth while the fleet stays. Bring a Troop Transport to take it." % engine.state.planets[ev["planet"]].name, Palette.ACTIVE))
		return "\n".join(lines)
	return ""


func _describe(e: Dictionary) -> String:
	var s := engine.state
	match e["type"]:
		GalaxyEvents.WARBAND_SIGHTED:
			return UiKit.color_tag("⚠ %s set out for %s" % [e["name"], s.planets[e["planet"]].name], Palette.BAD) if e["faction"] == player_faction else ""
		GalaxyEvents.WARBAND_OVER:
			if e["faction"] != player_faction and not s.has_met(player_faction, e["faction"]):
				return ""
			var what: String = {"broken": "%s break %s", "sacked": "%s are sacked by %s", "left": "%s hold against %s"}[e["outcome"]]
			return UiKit.color_tag(what % [s.faction(e["faction"])["name"], e["name"]], Palette.GOOD if e["outcome"] == "broken" else Palette.BAD)
		GalaxyEvents.WARBAND_SCANNED:
			return "Scan complete: %s" % ["nothing yet", "their numbers", "their classes and strength", "every ship of them"][clampi(int(e["level"]), 0, 3)] if e["faction"] == player_faction else ""
		GalaxyEvents.RELIEF_SENT:
			return UiKit.color_tag("%s send %d ships to %s" % [s.faction(e["faction"])["name"], int(e["ships"]), s.planets[e["planet"]].name], Palette.GOOD) \
					if player_faction in [e["for"], e["faction"]] else ""
		GalaxyEvents.PRIVATEERS_LEFT:
			return "The privateers take their pay and go" if e["faction"] == player_faction else ""
		GalaxyEvents.SALVAGED:
			return "Salvage: %s" % ", ".join(_amounts(e["salvage"])) if e["faction"] == player_faction else ""
		GalaxyEvents.DELVE_ENDED:
			var place: String = data.delves["sites"][e["site"]]["name"]
			if e["faction"] != player_faction:
				return UiKit.color_tag("%s bring up %s from %s" % [s.faction(e["faction"])["name"], data.delves["relics"][e["relic"]]["name"], place], Palette.ACTIVE) \
						if not str(e["relic"]).is_empty() and s.has_met(player_faction, e["faction"]) else ""
			match e["outcome"]:
				"passed":
					return "%s is left alone, for now" % place
				"lost":
					return UiKit.color_tag("%s keeps what we found" % place, Palette.BAD)
			return UiKit.color_tag("Out of %s with %s" % [place, data.delves["relics"][e["relic"]]["name"] if not str(e["relic"]).is_empty() else "the haul"], Palette.GOOD)
		GalaxyEvents.RENOWN_LEVEL:
			return UiKit.color_tag("★ Renown %d: choose a legacy" % int(e["level"]), Palette.ACTIVE) if e["faction"] == player_faction else ""
		GalaxyEvents.LEGACY_CHOSEN:
			var who := s.faction(e["faction"])
			if e["faction"] != player_faction and not s.has_met(player_faction, e["faction"]):
				return ""
			return "%s: [b]%s[/b]" % [UiKit.color_tag("★ " + who["name"], Palette.team_color(who["team"])), data.renown["legacies"][e["legacy"]]["name"]]
		GalaxyEvents.TURN_STARTED:
			var f := s.faction(e["faction"])
			return "\n[b]Turn %d[/b]  %s" % [e["turn"], UiKit.color_tag(f["name"], Palette.team_color(f["team"]))]
		GalaxyEvents.ORDER_SET:
			if not s.fleets.has(e["fleet"]) or s.fleets[e["fleet"]].owner != player_faction:
				return ""
			if e.get("action", "") == "goto":
				var dest := s.planet_at(e["cell"])
				return "%s sets course%s (%d turns)" % [s.fleets[e["fleet"]].name, " for " + dest.name if dest != null else "",
						maxi(engine.travel_turns(s.fleets[e["fleet"]], e["cell"]), 1)]
			if e.get("action", "") == FoundStationCommand.ACTION:
				return "%s sets out to found a station (%d turns)" % [s.fleets[e["fleet"]].name, maxi(engine.travel_turns(s.fleets[e["fleet"]], e["cell"]), 1)]
			return "%s sets course for %s" % [s.fleets[e["fleet"]].name, s.planets[e["planet"]].name]
		GalaxyEvents.ORDER_FAILED:
			if not s.fleets.has(e["fleet"]) or s.fleets[e["fleet"]].owner != player_faction:
				return ""
			if str(e["planet"]).is_empty():
				return UiKit.color_tag("%s: orders dropped (%s)" % [s.fleets[e["fleet"]].name, e["reason"]], Palette.BAD)
			return UiKit.color_tag("%s: orders for %s dropped (%s)" % [s.fleets[e["fleet"]].name,
					s.planets[e["planet"]].name if s.planets.has(e["planet"]) else "?", e["reason"]], Palette.BAD)
		GalaxyEvents.PLANET_CAPTURED:
			var f := s.faction(e["faction"])
			return "%s captures %s" % [UiKit.color_tag(f["name"], Palette.team_color(f["team"])), s.planets[e["planet"]].name]
		GalaxyEvents.COLONY_FOUNDED:
			if s.planets[e["planet"]].owner != player_faction:
				return ""
			var body_name: String = s.planets[e["planet"]].body(e["body"]).get("name", "")
			if s.planets[e["planet"]].bodies[0]["type"] == SiteRules.TYPE:
				return ""  # (STATION_FOUNDED says it)
			return UiKit.color_tag("   %s founded on %s (%s)" % ["Capital" if e["capital"] else "Colony", body_name, s.planets[e["planet"]].name], Palette.GOOD)
		GalaxyEvents.BODY_SURVEYED:
			if e["faction"] != player_faction:
				return ""
			var found := PackedStringArray()
			for t: String in e.get("traits", []):
				found.append(data.planet_traits.get(t, {}).get("name", t))
			for b in s.planets[e["planet"]].bodies:
				for k: String in DepositRules.of(b):
					found.append("%s (%s)" % [DepositRules.resource_name(data, k), DepositRules.richness_word(int(DepositRules.of(b)[k]))])
			return UiKit.color_tag("   Surveyed %s: %s" % [s.planets[e["planet"]].name,
					", ".join(found) if not found.is_empty() else "nothing special"], Palette.SHIELDS if found.is_empty() else Palette.ACTIVE)
		GalaxyEvents.SYSTEM_CLAIMED:
			if e["faction"] != player_faction:
				return ""
			return UiKit.color_tag("   %s is yours (%s)" % [s.planets[e["planet"]].name, "outpost" if e["how"] == "outpost" else "colony"], Palette.GOOD)
		GalaxyEvents.JOB_COMPLETED:
			if e["faction"] != player_faction:
				return ""
			return "   %s finished at %s" % [data.buildings[e["building"]]["name"], s.planets[e["planet"]].name]
		GalaxyEvents.JOB_CANCELLED:
			if s.planets[e["planet"]].owner != player_faction and s.planets[e["planet"]].owner != "":
				return ""
			return UiKit.color_tag("   %s job dropped (%s)" % [data.buildings[e["building"]]["name"], e["reason"]], Palette.TEXT_DIM)
		GalaxyEvents.CIVILIANS_LOST:
			if e["faction"] != player_faction:
				return ""
			return UiKit.color_tag("   Lost with %s: %s" % [s.planets[e["planet"]].name, ", ".join(e["ships"])], Palette.BAD)
		GalaxyEvents.BLOCKADE_STARTED:
			var p: Planet = s.planets[e["planet"]]
			if e["faction"] != player_faction and p.owner != player_faction:
				return ""
			return UiKit.color_tag("   %s is blockaded by %s: no production, no growth%s" % [p.name, s.faction(e["faction"])["name"],
					"" if e["faction"] != player_faction else ". Bring a Troop Transport to take it"], Palette.BAD if p.owner == player_faction else Palette.ACTIVE)
		GalaxyEvents.BLOCKADE_LIFTED:
			var p: Planet = s.planets[e["planet"]]
			if e["faction"] != player_faction and p.owner != player_faction:
				return ""
			return UiKit.color_tag("   The blockade of %s is lifted" % p.name, Palette.GOOD)
		GalaxyEvents.SYSTEM_INVADED:
			var p: Planet = s.planets[e["planet"]]
			if e["faction"] != player_faction and e["previous_owner"] != player_faction:
				return ""
			return UiKit.color_tag("   Troops land on %s" % p.name, Palette.ACTIVE)
		GalaxyEvents.BATTLE_TRIGGERED:
			var a: Fleet = s.fleets[e["attacker"]]
			var d: Fleet = s.fleets.get(e["defender"])
			if d == null:
				var target: Planet = s.planets[e["planet"]]
				if a.owner != player_faction and target.owner != player_faction:
					return ""
				return "%s assaults the defenses of %s" % [_fleet_name(a), target.name]
			if a.owner != player_faction and d.owner != player_faction:
				return ""
			if e["ambush"]:
				return "%s is ambushed by %s %s" % [_fleet_name(a), _fleet_name(d), engine.location_phrase(e["cell"])]
			return "%s engages %s %s" % [_fleet_name(a), _fleet_name(d), engine.location_phrase(e["cell"])]
		GalaxyEvents.BATTLE_RESOLVED:
			var winner: String = e["winner"]
			return "   Battle won by %s (%d rounds)" % [s.faction(winner).get("name", "nobody"), e["rounds"]]
		GalaxyEvents.FLEET_DESTROYED:
			if not e.get("by", "").is_empty():
				return UiKit.color_tag("   %s caught and destroyed without a fight" % e["name"], Palette.BAD)
			return UiKit.color_tag("   %s destroyed" % e["name"], Palette.BAD)
		GalaxyEvents.SYSTEM_PLUNDERED:
			if e["previous_owner"] != player_faction:
				return ""
			var losses := PackedStringArray()
			if int(e["credits"]) > 0:
				losses.append("%d credits stolen" % e["credits"])
			for k: String in e.get("stolen", {}):
				losses.append("%d %s stolen" % [int(e["stolen"][k]), DepositRules.resource_name(data, k).to_lower()])
			if int(e.get("offline", 0)) > 0:
				losses.append("the development is offline for %d turns" % int(e["offline"]))
			if not e["building"].is_empty():
				losses.append("%s wrecked" % data.buildings[e["building"]]["name"])
			if e.get("razed", true):
				losses.append("nothing is left, so it is no longer yours (a Constructor can rebuild there)")
			return UiKit.color_tag("   Raiders plundered %s: %s" % [s.planets[e["planet"]].name, ", ".join(losses)], Palette.BAD)
		GalaxyEvents.SHIP_CAPTURED:
			if e["faction"] == player_faction:
				return UiKit.color_tag("[b]Boarders take the %s (%s): she flies for you now[/b]" % [e["ship"], data.units[e["unit"]].get("name", e["unit"])], Palette.GOOD)
			if e["from"] == player_faction:
				return UiKit.color_tag("[b]The %s board and take your %s[/b]" % [s.faction(e["faction"])["name"], e["ship"]], Palette.BAD)
			return ""
		GalaxyEvents.DEN_CLEARED:
			if e["faction"] != player_faction:
				return ""
			if e["loot"].is_empty():
				return UiKit.color_tag("   Raider den taken: no more raiders from %s" % s.planets[e["planet"]].name, Palette.GOOD)
			return UiKit.color_tag("   Raider den cleared: ", Palette.GOOD) + _reward_text(e["loot"]) + UiKit.color_tag(" in loot", Palette.GOOD)
		GalaxyEvents.WONDER_FOUND:
			if e["faction"] != player_faction:
				return ""
			return UiKit.color_tag("[b]Wonder found: %s[/b]" % data.wonders[e["wonder"]]["name"], Palette.ACTIVE)
		GalaxyEvents.DISCOVERY_FOUND:
			if e["faction"] != player_faction:
				return ""
			return UiKit.color_tag("   %s: %s" % [e["name"], _reward_text(e["rewards"])], Palette.ACTIVE)
		GalaxyEvents.FLEETS_MERGED:
			if s.fleets.has(e["into"]) and s.fleets[e["into"]].owner == player_faction:
				return "   %s joins %s" % [e["name"], e["into_name"]]
			return ""
		GalaxyEvents.FLEET_SPLIT:
			if s.fleets.has(e["fleet"]) and s.fleets[e["fleet"]].owner == player_faction:
				return "   %s detached from %s" % [", ".join(e.get("ships", [])), s.fleets[e["fleet"]].name]
			return ""
		GalaxyEvents.FACTION_ELIMINATED:
			return "[b]%s eliminated[/b]" % s.faction(e["faction"])["name"]
		GalaxyEvents.CAMPAIGN_ENDED:
			return "\n[b]Campaign over[/b]"
		GalaxyEvents.MISSION_RESOLVED:
			if s.fleets.has(e["fleet"]) and s.fleets[e["fleet"]].owner != player_faction:
				return ""
			return "[b]%s[/b]: %s" % [data.missions[e["mission"]]["name"], "success" if e["success"] else "failed"]
		GalaxyEvents.HERO_LEVELED, GalaxyEvents.HERO_RETURNED, GalaxyEvents.HERO_INJURED, \
				GalaxyEvents.HERO_CAPTURED, GalaxyEvents.HERO_KILLED, GalaxyEvents.HERO_FREED:
			var hero: Hero = s.heroes[e["hero"]]
			if hero.owner != player_faction:
				return ""
			var what := {
				GalaxyEvents.HERO_LEVELED: "reaches level %d" % e.get("level", 0),
				GalaxyEvents.HERO_RETURNED: "is back on duty",
				GalaxyEvents.HERO_INJURED: "is injured until turn %d" % e.get("until", 0),
				GalaxyEvents.HERO_CAPTURED: "has been captured",
				GalaxyEvents.HERO_KILLED: "has been killed",
				GalaxyEvents.HERO_FREED: "has been rescued",
			}
			return UiKit.color_tag("   %s %s" % [hero.name, what[e["type"]]], Palette.ACTIVE)
		GalaxyEvents.ANOMALY_CHANGED:
			return UiKit.color_tag("New mission available: %s" % e["name"], Palette.BAD)
		GalaxyEvents.ANOMALY_ADDED:
			if e.get("faction", "") != player_faction:
				return ""
			return UiKit.color_tag("New mission site on the map: %s" % e["name"], Palette.ACTIVE)
		GalaxyEvents.STORY_STEP_STARTED:
			if e["faction"] != player_faction:
				return ""
			return UiKit.color_tag("[b]Objective:[/b] %s" % StoryRules.steps(engine)[e["index"]].get("title", ""), Palette.ACTIVE)
		GalaxyEvents.STORY_STEP_COMPLETED:
			if e["faction"] != player_faction:
				return ""
			var gained: Array = e.get("reward", [])
			return UiKit.color_tag("[b]Milestone reached:[/b] %s%s" % [StoryRules.steps(engine)[e["index"]].get("title", ""),
					(" (" + ", ".join(gained) + ")") if not gained.is_empty() else ""], Palette.GOOD)
		GalaxyEvents.TECH_RESEARCHED:
			if e.has("stolen_from") and e["stolen_from"] == player_faction:
				return UiKit.color_tag("[b]Spies of the %s stole %s from you[/b]" % [s.faction(e["faction"])["name"], data.techs[e["tech"]]["name"]], Palette.BAD)
			if e["faction"] != player_faction:
				return ""
			if e.has("stolen_from"):
				return UiKit.color_tag("Stolen from the %s: %s" % [s.faction(e["stolen_from"])["name"], data.techs[e["tech"]]["name"]], Color(data.resources["research"]["color"]))
			return UiKit.color_tag("Research complete: %s" % data.techs[e["tech"]]["name"], Color(data.resources["research"]["color"]))
		GalaxyEvents.RESEARCH_WAITING:
			if e["faction"] != player_faction:
				return ""
			var how := "Extract more (points keep banking)."
			if "exotic matter" in str(e["reason"]).to_lower():
				how = "Tap the exotic matter deposit with Exotic Containment, or build a Particle Collider on a colony (points keep banking)."
			return UiKit.color_tag("%s is researched but can't complete: %s. %s" % [
					data.techs[e["tech"]]["name"], e["reason"].to_lower(), how], Palette.BAD)
		GalaxyEvents.STATION_FOUNDED:
			if e["faction"] != player_faction:
				return ""
			return UiKit.color_tag("[b]%s founded[/b]: a new home among the stars" % s.planets[e["planet"]].name, Palette.GOOD)
		GalaxyEvents.MODULE_COMPLETED:
			if e["faction"] != player_faction:
				return ""
			return UiKit.color_tag("   %s of %s is running: %s" % [data.modules[e["module"]]["name"], s.planets[e["planet"]].name,
					SiteLens.yields_text(data, ModuleRules.forecast(engine, e["module"], e["cell"])["yields"])], Palette.GOOD)
		GalaxyEvents.BUILDING_COMPLETED:
			if s.planets[e["planet"]].owner != player_faction:
				return ""
			return "   %s completed at %s" % [data.buildings[e["building"]]["name"], s.planets[e["planet"]].name]
		GalaxyEvents.SHIP_COMPLETED:
			if s.planets[e["planet"]].owner != player_faction:
				return ""
			if e.get("deployed", false):
				return "   %s waits in dock at %s" % [e["ship"], s.planets[e["planet"]].name]
			if Fleet.is_civilian_unit(data, e["unit"]):
				return "   %s is ready beside %s" % [e["ship"], s.planets[e["planet"]].name]
			return "   New %s launched at %s" % [data.units[e["unit"]]["name"], s.planets[e["planet"]].name]
		GalaxyEvents.MEGAPROJECT_STARTED:
			var mp: Dictionary = data.megaprojects[e["megaproject"]]
			var builder := s.faction(e["faction"])
			if e["faction"] != player_faction and mp.get("victory", "") != "science" and mp.get("scope", "empire") != "galaxy":
				return ""
			return UiKit.color_tag("%s begins the %s at %s" % [builder["name"], mp["name"], s.planets[e["planet"]].name],
					Palette.BAD if e["faction"] != player_faction else Palette.ACTIVE)
		GalaxyEvents.MEGAPROJECT_COMPLETED:
			var mp: Dictionary = data.megaprojects[e["megaproject"]]
			return UiKit.color_tag("[b]%s completes the %s at %s[/b]" % [s.faction(e["faction"])["name"], mp["name"],
					s.planets[e["planet"]].name], Palette.ACTIVE)
		GalaxyEvents.BUDGET_CRISIS:
			if e["faction"] != player_faction:
				return ""
			return UiKit.color_tag("Budget crisis: upkeep has emptied the treasury (%d credits). Colonies stop growing, fleets stop repairing and ships lose hull until you are in the black again." % e["credits"], Palette.BAD)
		GalaxyEvents.EVENT_RESOLVED:
			if e["faction"] != player_faction:
				return ""
			return "   %s: %s" % [data.events[e["event"]]["name"], ", ".join(e["lines"]) if not e["lines"].is_empty() else e["label"]]
		GalaxyEvents.MODIFIER_EXPIRED:
			if e["faction"] != player_faction:
				return ""
			return UiKit.color_tag("   %s has worn off" % e["name"], Palette.TEXT_DIM)
		GalaxyEvents.WAR_DECLARED:
			return UiKit.color_tag("[b]%s declares war on %s[/b]" % [s.faction(e["faction"])["name"], s.faction(e["target"])["name"]], Palette.BAD)
		GalaxyEvents.PEACE_SIGNED:
			return UiKit.color_tag("[b]Peace: %s and %s[/b]" % [s.faction(e["factions"][0])["name"], s.faction(e["factions"][1])["name"]], Palette.GOOD)
		GalaxyEvents.PEACE_REFUSED:
			return UiKit.color_tag(e["reason"], Palette.TEXT_DIM) if e["faction"] == player_faction else ""
		GalaxyEvents.FIRST_CONTACT:
			if player_faction not in e["factions"]:
				return ""
			var other := _contact_partner(e["factions"])
			return UiKit.color_tag("[b]First contact: %s[/b]" % s.faction(other)["name"], Palette.ACTIVE)
		GalaxyEvents.PEACE_OFFERED:
			if e["target"] != player_faction:
				return ""
			return UiKit.color_tag("[b]%s offers you peace[/b]" % s.faction(e["faction"])["name"], Palette.GOOD)
		GalaxyEvents.PEACE_OFFER_REFUSED:
			if e["faction"] != player_faction:
				return ""
			return UiKit.color_tag("You refuse peace with %s" % s.faction(e["target"])["name"], Palette.TEXT_DIM)
		GalaxyEvents.BORDER_DEMANDED:
			return _border_text(e, "claim %s from" % BorderRules.system_name(engine, e["system"]), Palette.BAD)
		GalaxyEvents.BORDER_CLAIM_DROPPED:
			return _border_text(e, "no longer claim %s from" % BorderRules.system_name(engine, e["system"]), Palette.GOOD)
		GalaxyEvents.BORDER_ANSWERED:
			var did: String = {"ceded": "hand %s over to", "paid": "pay tribute for %s to", "refused": "refuse to give %s to"}[e["answer"]]
			return _border_text(e, did % BorderRules.system_name(engine, e["system"]), Palette.ACTIVE)
		GalaxyEvents.POP_GREW:
			var gp: Planet = s.planets[e["planet"]]
			if gp.owner != player_faction or not e.get("new_slot", false):
				return ""
			return UiKit.color_tag("[b]%s has grown to %d pop: room for a new building[/b]" % [gp.name, int(e["pop"])], Palette.GOOD)
		GalaxyEvents.GIFT_SENT:
			if e["faction"] != player_faction and e["target"] != player_faction:
				return ""
			return "   %s sends %s a gift of %d credits" % [s.faction(e["faction"])["name"], s.faction(e["target"])["name"], e["credits"]]
		GalaxyEvents.TRADE_SIGNED:
			if player_faction not in e["factions"]:
				return ""
			var partner: String = e["factions"][1] if e["factions"][0] == player_faction else e["factions"][0]
			return UiKit.color_tag("[b]Trade agreement with %s: +%d credits a turn[/b]" % [s.faction(partner)["name"],
					TradeRules.pact_income(engine, player_faction, partner)], Palette.GOOD)
		GalaxyEvents.TRADE_REFUSED:
			return UiKit.color_tag(str(e["reason"]), Palette.TEXT_DIM) if e["faction"] == player_faction else ""
		GalaxyEvents.TRADER_VISITED:
			if e["host"] != player_faction:
				return ""
			var bought := "" if str(e.get("goods", "")).is_empty() else " and %d %s" % [int(e["amount"]),
					"research" if e["goods"] == "research" else DepositRules.resource_name(data, e["goods"]).to_lower()]
			return UiKit.color_tag("A %s freighter trades at %s: +%d credits%s" % [s.faction(e["trader"])["name"],
					s.planets[e["planet"]].name, int(e["credits"]), bought], Palette.GOOD)
		GalaxyEvents.TRADER_LOST:
			if e["host"] != player_faction:
				return ""
			return UiKit.color_tag("[b]A %s freighter bound for %s was lost%s[/b]" % [s.faction(e["trader"])["name"],
					s.planets[e["planet"]].name if s.planets.has(e["planet"]) else "us",
					(": our trade route is suspended until turn %d" % int(e["until"])) if e.get("route_suspended", false)
					else ". Keep the raiders off the space lanes"], Palette.BAD)
		GalaxyEvents.CONVOY_DELIVERED:
			if e["faction"] != player_faction:
				return ""
			return UiKit.color_tag("[b]Our convoy sells its cargo at %s: +%d credits[/b]" % [s.planets[e["planet"]].name, int(e["credits"])], Palette.GOOD)
		GalaxyEvents.TRADE_ROUTE_OPENED:
			if e["host"] != player_faction:
				return ""
			return UiKit.color_tag("[b]Trade route with %s at %s: +%d credits a turn[/b]" % [s.faction(e["trader"])["name"],
					s.planets[e["planet"]].name, int(e["income"])], Palette.GOOD)
		GalaxyEvents.TRADE_ROUTE_OFFERED:
			if e["host"] != player_faction:
				return ""
			return UiKit.color_tag("%s offer a permanent trade route at %s (+%d credits a turn): see the list on the left" % [
					s.faction(e["trader"])["name"], s.planets[e["planet"]].name, int(e["income"])], Palette.ACTIVE)
		GalaxyEvents.ALLIANCE_SIGNED:
			var mine: bool = player_faction in e["factions"]
			return UiKit.color_tag("[b]Alliance: %s and %s[/b]%s" % [s.faction(e["factions"][0])["name"], s.faction(e["factions"][1])["name"],
					". War on one is war on both; stay allied %d turns to share a victory" % DiplomacyRules.JOINT_VICTORY_TURNS if mine else ""],
					Palette.GOOD if mine else Palette.TEXT_DIM)
		GalaxyEvents.ALLIANCE_REFUSED:
			if e["faction"] != player_faction:
				return ""
			return UiKit.color_tag("The %s decline an alliance: %s" % [s.faction(e["target"])["name"], e["reason"]], Palette.TEXT_DIM)
		GalaxyEvents.ALLIANCE_ENDED:
			return UiKit.color_tag("[b]The %s break their alliance with the %s[/b]" % [s.faction(e["faction"])["name"], s.faction(e["target"])["name"]],
					Palette.BAD if player_faction in [e["faction"], e["target"]] else Palette.TEXT_DIM)
		GalaxyEvents.ALLY_JOINED_WAR:
			return UiKit.color_tag("[b]The %s honour their alliance with the %s and go to war against the %s[/b]" % [
					s.faction(e["faction"])["name"], s.faction(e["for"])["name"], s.faction(e["against"])["name"]],
					Palette.GOOD if e["for"] == player_faction else (Palette.BAD if e["against"] == player_faction else Palette.TEXT_DIM))
		GalaxyEvents.TRADE_ENDED:
			if player_faction not in e["factions"]:
				return ""
			return UiKit.color_tag("Trade between %s and %s has ended" % [s.faction(e["factions"][0])["name"], s.faction(e["factions"][1])["name"]], Palette.BAD)
		GalaxyEvents.AID_PROMISED:
			if e["for"] != player_faction:
				return ""
			return UiKit.color_tag("[b]%s send %d ship(s) to help you against the %s[/b]" % [s.faction(e["faction"])["name"], int(e["ships"]),
					s.faction(e["against"])["name"]], Palette.GOOD)
		GalaxyEvents.AID_REFUSED:
			return UiKit.color_tag(str(e["reason"]), Palette.TEXT_DIM) if e["faction"] == player_faction else ""
		GalaxyEvents.FLEET_JUMPED:
			var jf: Fleet = s.fleets.get(e["fleet"])
			if jf == null or not engine.can_see_fleet(player_faction, jf):
				return ""
			var dest: String = engine.system_def(e["to"]).get("name", "?")
			if jf.owner == player_faction:
				return "   %s jumps to %s (arrives turn %d)" % [jf.name, dest, int(e["arrive"])]
			return UiKit.color_tag("[b]%s fleet in transit to %s: arrives turn %d[/b]" % [s.faction(jf.owner)["name"], dest, int(e["arrive"])],
					Palette.BAD if s.at_war(player_faction, jf.owner) else Palette.ACTIVE)
		GalaxyEvents.FLEET_ARRIVED:
			var af: Fleet = s.fleets.get(e["fleet"])
			if af == null or af.owner != player_faction:
				return ""
			return "   %s arrives at %s" % [af.name, engine.system_def(e["system"]).get("name", "?")]
		GalaxyEvents.BUILD_RUSHED:
			if e["faction"] != player_faction:
				return ""
			var hurried: Dictionary = data.buildings[e["item"]] if e["kind"] == "building" else data.modules[e["item"]] if e["kind"] == ModuleRules.KIND \
					else data.units[e["item"]]
			return "   %s at %s rushed for %d credits: finished next turn" % [hurried["name"], s.planets[e["planet"]].name, int(e["credits"])]
		GalaxyEvents.MARKET_DEAL:
			if e["faction"] != player_faction:
				return ""
			return "   %s %d %s for %d credits" % ["Bought" if int(e["amount"]) > 0 else "Sold", absi(int(e["amount"])),
					DepositRules.resource_name(data, e["resource"]).to_lower(), absi(int(e["credits"]))]
	return ""


# --- Input --------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if engine == null or hud.is_dialog_open() or hud.is_settings_open() or hud.is_diplomacy_open():
		return
	if hud.delve.visible:
		if event is InputEventKey and event.pressed and not event.echo:
			hud.delve.key(event)
		return
	if hud.legacy.visible:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ESCAPE, KEY_L]:
			hud.legacy.close()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_L:
				_open_legacy()
				return
			KEY_F5:
				_quick_save()
				return
			KEY_F9:
				_request_load(GalaxySave.QUICKSAVE)
				return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_H:
		_toggle_roster()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_E:
		_toggle_empire()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_T:
		_toggle_tech_tree()
		return
	if hud.tech_tree.visible:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			_toggle_tech_tree()
		return
	if hud.system_view.visible:
		if event is InputEventKey and event.pressed and not event.echo and event.keycode in [KEY_ESCAPE, KEY_S]:
			hud.system_view.close()
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_S:
		if not selected_planet.is_empty():
			_open_system(selected_planet)
			return
		var under := _own_system_under_fleet()
		if under != null:
			_open_system(under.id)
			return
	if hud.roster.visible or hud.empire.visible or hud.sector_map.visible:
		return
	if board.handle_input(event):
		_update_hover()
		return
	if event is InputEventMouseMotion:
		_update_hover()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_on_left_click()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			_placing = {}
			_deselect()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_Y:
				_yield_lens = not _yield_lens
				_refresh()
			KEY_ESCAPE:
				if not _placing.is_empty():
					_placing = {}
					_refresh()
				elif _send_uid.is_empty() and _split_ships.is_empty() and selected_fleet.is_empty() and selected_planet.is_empty() and selected_anomaly.is_empty():
					_open_menu()
				else:
					_deselect()
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
				_space_pressed(event.shift_pressed)
			KEY_Z:
				_skip_selected()
			KEY_TAB:
				_select_next_fleet()
				_refresh()
			KEY_C:
				_cycle_colonies()
			KEY_G:
				if engine.is_sector():
					_open_sector_map("")
			KEY_J:
				var jf: Fleet = engine.state.fleets.get(selected_fleet)
				if engine.is_sector() and jf != null and jf.owner == player_faction and engine.at_gate(jf):
					_open_sector_map(jf.id)
			KEY_A:
				_toggle_autoplay()
			KEY_D:
				_start_split()
			KEY_B:
				_card_hotkey("job:")
			KEY_F:
				_card_hotkey("found:")
			KEY_V:
				_switch_view()


func _update_hover() -> void:
	var cell: Variant = board.cell_at_mouse()
	if cell != _hover:
		_hover = cell
		_refresh_hover()


func _on_left_click() -> void:
	if _hover == null:
		return
	var cell: Vector2i = _hover
	var fleet: Fleet = engine.state.fleets.get(selected_fleet)
	if not _placing.is_empty() and not _busy and _is_human_turn():
		var site: Planet = engine.state.planets.get(_placing["planet"])
		var wrong := ModuleRules.cell_error(engine, site, cell) if site != null else "?"
		if wrong.is_empty():
			var build := QueueBuildCommand.new(player_faction, site.id, ModuleRules.KIND, _placing["module"], ModuleRules.key(cell))
			_placing = {}
			_submit(build)
		else:
			hud.set_hint(wrong)
		return
	if _joining and (engine.state.fleet_at(cell) == null or engine.state.fleet_at(cell).owner != player_faction):
		_joining = false  # clicked something else: drop it
	if not _busy and _is_human_turn():
		var order := _order_at(cell) if not _send_uid.is_empty() else {}
		if not order.is_empty():
			_send_uid = ""
			if order.has("station"):
				_submit(order["station"])
				return
			_submit(OrderShipCommand.new(player_faction, order["ship"], order["planet"], order["body"], order["action"]))
			return
		if not _send_uid.is_empty():
			_send_uid = ""  # clicked somewhere no order fits: drop the targeting
	if not _busy and _is_human_turn() and fleet != null and fleet.owner == player_faction:
		if not _split_ships.is_empty():
			if cell in engine.split_targets(fleet.id):
				var ships := _split_ships.duplicate()
				_split_ships.clear()
				_submit(SplitFleetCommand.new(player_faction, fleet.id, ships, cell, _split_counts.duplicate()))
			return
		var own := engine.state.fleet_at(cell)
		if own != null and own != fleet and own.owner == player_faction:
			if _joining or Input.is_key_pressed(KEY_SHIFT):
				_joining = false
				if _reach.has(cell):
					_submit(MoveFleetCommand.new(player_faction, fleet.id, own.cell))  # Join... or Shift-click: merge
				else:
					hud.set_hint("%s can't join %s this turn (too far, or no room in it)" % [fleet.name, own.name])
				return
			# Clicking another of your fleets just selects it.
			selected_fleet = own.id
			selected_planet = ""
			selected_anomaly = ""
			_refresh()
			return
		if cell in _attack_cells or (_reach.has(cell) and cell != fleet.cell) or cell in _gate_cells:
			_submit(MoveFleetCommand.new(player_faction, fleet.id, cell))
			return
		# Further than this turn's moves: a standing course (unless clicking a system to select it).
		if cell != fleet.cell and engine.state.grid.is_passable(cell) and engine.travel_turns(fleet, cell) > 0 \
				and engine.state.fleet_at(cell) == null and (_planet_seen_at(cell) == null or Input.is_key_pressed(KEY_SHIFT) \
				or not _planet_seen_at(cell).owner in [player_faction]):
			_submit(MoveFleetCommand.new(player_faction, fleet.id, cell))
			return
		# Clicking the selected fleet again opens the system it's parked in.
		var under := _own_system_under_fleet()
		if cell == fleet.cell and under != null:
			_open_system(under.id)
			return
	var other := engine.state.fleet_at(cell)
	var anomaly := engine.state.anomaly_at(cell)
	selected_anomaly = ""
	if other != null and engine.can_see_fleet(player_faction, other, _visible):
		selected_fleet = other.id
		selected_planet = ""
	elif _planet_seen_at(cell) != null:
		selected_planet = _planet_seen_at(cell).id
		selected_fleet = ""
		# Like a city screen: clicking your own system opens it.
		if _opens_system(engine.state.planet_at(cell)):
			_refresh()
			_open_system(selected_planet)
			return
	elif not anomaly.is_empty() and engine.explored_cells(player_faction).has(cell):
		selected_anomaly = anomaly["id"]
		selected_fleet = ""
		selected_planet = ""
	else:
		_deselect()
		return
	_refresh()


## D: pick ships to detach into a new fleet next to this one.
func _start_split() -> void:
	var fleet: Fleet = engine.state.fleets.get(selected_fleet)
	if _busy or not _is_human_turn() or fleet == null or fleet.owner != player_faction:
		return
	if fleet.ship_total() < 2:
		hud.set_hint("A one-ship fleet can't be split")
		return
	if engine.split_targets(fleet.id).is_empty():
		hud.set_hint("No free neighbouring system to detach into (or no moves left)")
		return
	var choices: Array[Dictionary] = []
	var lines := PackedStringArray()
	for ship in fleet.ships:
		var def: Dictionary = data.units[ship["unit"]]
		var n := Fleet.count_of(ship)
		if fleet.ships.size() > 1:
			choices.append({"id": ship["uid"], "label": ship["name"] + ("  (all %d)" % n if n > 1 else "")})
		if n > 1:
			choices.append({"id": "stack:" + ship["uid"], "label": "%d of %s" % [n / 2, ship["name"]]})
		lines.append("%s%s  %s  %d/%d hull" % [("%d× " % n) if n > 1 else "", ship["name"], UiKit.color_tag(def.get("name", ""), Palette.TEXT_DIM),
				ship["hull"], int(def["stats"]["max_hull"])])
	if fleet.ships.size() > 2:
		choices.append({"id": "half", "label": "Half the fleet"})
	choices.append({"id": "cancel", "label": "Cancel"})
	hud.ask("Detach ships from %s" % fleet.name, "\n".join(lines) + "\n\n" + UiKit.color_tag(
			"Pick a ship (or half the fleet), then a neighbouring system for it. The commander stays.", Palette.TEXT_DIM),
			choices, Vector2(620, 340))
	var token := _token
	var choice: String = await hud.dialog_choice
	if token != _token or choice == "cancel":
		_refresh()
		return
	_split_ships.clear()
	_split_counts.clear()
	if choice.begins_with("stack:"):
		var uid := choice.trim_prefix("stack:")
		_split_ships.append(uid)
		for ship in fleet.ships:
			if ship["uid"] == uid:
				_split_counts[uid] = Fleet.count_of(ship) / 2
	elif choice == "half":
		for i in range(fleet.ships.size() / 2, fleet.ships.size()):
			_split_ships.append(fleet.ships[i]["uid"])
	else:
		_split_ships.append(choice)
	_refresh()


func _deselect() -> void:
	if _joining:
		_joining = false
		_refresh()
		return
	if not _send_uid.is_empty():
		_send_uid = ""
		_refresh()
		return
	if not _split_ships.is_empty():
		_split_ships.clear()
		_refresh()
		return
	selected_fleet = ""
	selected_planet = ""
	selected_anomaly = ""
	_refresh()


## Space does the next thing: while fleets wait for orders or colonies sit idle, it takes you to the
## next one (an idle colony opens); when nothing is waiting it ends the turn. Shift+Space (and the
## End Turn button) always end it.
func _space_pressed(force_end: bool) -> void:
	if _busy or not _is_human_turn():
		return
	var targets := _attention_targets()
	if force_end or targets.is_empty():
		_on_end_turn_pressed()
		return
	_select_next_fleet()
	if not selected_planet.is_empty():
		_open_system(selected_planet)
	else:
		_refresh()


## Z: leave the selected fleet be this turn (it stops asking for orders until next turn).
func _skip_selected() -> void:
	if selected_fleet.is_empty() or _busy or not _is_human_turn():
		return
	_skipped[selected_fleet] = engine.state.turn_number
	_state_version += 1
	_select_next_fleet()
	_refresh()


func _on_end_turn_pressed() -> void:
	if not _busy and _is_human_turn():
		_submit(EndFactionTurnCommand.new(player_faction))


func _toggle_autoplay() -> void:
	autoplay = not autoplay
	hud.log_line("[i]Autoplay %s[/i]" % ("on" if autoplay else "off"))
	if autoplay and not _busy and not engine.state.is_over:
		_continue(_token)
	else:
		_refresh()


# --- Menu, saving and loading -------------------------------------------------

func _can_save() -> bool:
	return engine != null and not _busy and _is_human_turn() and not engine.state.is_over


func _quick_save() -> void:
	if not _can_save():
		hud.set_hint("You can save on your own turn, between moves")
		return
	var error := GalaxySave.write(GalaxySave.QUICKSAVE, engine, campaign_id)
	hud.set_hint("Quicksaved (F9 to load)" if error.is_empty() else error)


func _request_load(slot: String) -> void:
	if not FileAccess.file_exists(GalaxySave.path_for(slot)):
		hud.set_hint("No %s yet" % MainMenu.slot_label(slot).to_lower())
		return
	if _busy and not hud.is_dialog_open() and not _is_human_turn():
		hud.set_hint("Wait for the other factions to finish their turns")
		return
	if load_requested.get_connections().is_empty():
		var loaded := GalaxySave.load_slot(data, slot)
		if loaded.has("error"):
			hud.set_hint(loaded["error"])
		else:
			load_campaign(loaded["engine"], loaded["campaign"], MainMenu.slot_label(slot))
	else:
		load_requested.emit(slot)


## Esc / Menu button: resume, save, load, main menu, quit.
func _open_menu() -> void:
	if engine == null or hud.is_dialog_open() or (_busy and not engine.state.is_over):
		return
	hud.roster.visible = false
	hud.empire.visible = false
	var choices: Array[Dictionary] = [{"id": "resume", "label": "Resume"}]
	if _can_save():
		choices.append({"id": "save", "label": "Save"})
	if not GalaxySave.list().is_empty():
		choices.append({"id": "load", "label": "Load"})
	choices.append({"id": "settings", "label": "Settings"})
	if not main_menu_requested.get_connections().is_empty():
		choices.append({"id": "menu", "label": "Main menu"})
	if OS.get_name() != "Web":
		choices.append({"id": "quit", "label": "Quit"})
	var body := "%s, turn %d.\n\n%s" % [engine.campaign.get("name", campaign_id), engine.state.turn_number,
			UiKit.color_tag("The game autosaves at the start of each of your turns. F5 quicksaves, F9 loads the quicksave.", Palette.TEXT_DIM)]
	hud.ask("Menu", body, choices)
	var token := _token
	var choice: String = await hud.dialog_choice
	if token != _token:
		return
	match choice:
		"save":
			_save_menu()
		"load":
			_load_menu()
		"settings":
			hud.show_settings()
		"menu":
			main_menu_requested.emit()
		"quit":
			get_tree().quit()
		_:
			_refresh()


func _save_menu() -> void:
	var slots := ["slot_1", "slot_2", "slot_3"]
	var existing := {}
	for s in GalaxySave.list():
		existing[s["slot"]] = s
	var lines := PackedStringArray()
	var choices: Array[Dictionary] = []
	for slot: String in slots:
		var label := MainMenu.slot_label(slot)
		lines.append("[b]%s[/b]  %s" % [label, MainMenu._describe(existing[slot]).split("  ·  ", true, 1)[1]
				if existing.has(slot) else UiKit.color_tag("empty", Palette.TEXT_DIM)])
		choices.append({"id": slot, "label": label})
	choices.append({"id": "cancel", "label": "Cancel"})
	hud.ask("Save game", "\n".join(lines), choices)
	var token := _token
	var choice: String = await hud.dialog_choice
	if token != _token or choice == "cancel":
		_refresh()
		return
	var error := GalaxySave.write(choice, engine, campaign_id)
	hud.set_hint("Saved to %s" % MainMenu.slot_label(choice) if error.is_empty() else error)


func _load_menu() -> void:
	var saves := GalaxySave.list()
	var lines := PackedStringArray()
	var choices: Array[Dictionary] = []
	for s in saves.slice(0, 5):
		lines.append(MainMenu._describe(s))
		choices.append({"id": s["slot"], "label": MainMenu.slot_label(s["slot"])})
	choices.append({"id": "cancel", "label": "Cancel"})
	hud.ask("Load game", "\n".join(lines) + "\n\n" + UiKit.color_tag("Progress since your last save will be lost.", Palette.TEXT_DIM), choices)
	var token := _token
	var choice: String = await hud.dialog_choice
	if token != _token or choice == "cancel":
		_refresh()
		return
	_request_load(choice)
