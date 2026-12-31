class_name GalaxyEngine
extends RefCounted
## Strategic layer rules: factions take turns moving fleets on a hex galaxy,
## with fog of war, planet capture and battles. Same shape as BattleEngine:
## submit(command) -> CommandResult with events; queries never change state.
##
## Battles: when a move runs into an enemy fleet (or a defended enemy planet),
## the engine sets state.pending_battle and refuses further commands until the
## battle is resolved, either by playing it (pending_battle_scenario() ->
## BattleEngine -> resolve_pending_battle()) or by auto_resolve_pending_battle().
##
## Empire (step 4): each faction's turn starts with income, research and
## production (see src/empire/). Diplomacy decides who is at war: only
## factions at war fight or take each other's planets.

## Fraction of max hull a ship repairs per turn at a friendly planet.
const REPAIR_RATE := 0.25
const DEFAULT_PLANET_SENSOR := 2

var state: GalaxyState
var data: DataRegistry
var campaign: Dictionary
var _events: Array[Dictionary] = []
## What HexRules worked out about the map (who works which hex, what it yields); emptied whenever
## something that changes it happens (see emit).
var hex_cache: Dictionary = {}
const HEX_EVENTS := {GalaxyEvents.COLONY_FOUNDED: true, GalaxyEvents.SYSTEM_CLAIMED: true, GalaxyEvents.PLANET_CAPTURED: true,
		GalaxyEvents.SYSTEM_INVADED: true, GalaxyEvents.SYSTEM_PLUNDERED: true, GalaxyEvents.JOB_COMPLETED: true,
		GalaxyEvents.BUILDING_COMPLETED: true, GalaxyEvents.POP_GREW: true, GalaxyEvents.MODULE_COMPLETED: true,
		GalaxyEvents.STATION_FOUNDED: true, GalaxyEvents.BORDER_ANSWERED: true,
		GalaxyEvents.FACTION_ELIMINATED: true, GalaxyEvents.EVENT_RESOLVED: true}


static func from_campaign(p_data: DataRegistry, campaign_ref: Variant, p_seed: int = 0) -> GalaxyEngine:
	var def: Dictionary = campaign_ref if campaign_ref is Dictionary else p_data.campaigns.get(campaign_ref, {})
	if def.is_empty():
		push_error("GalaxyEngine: unknown campaign '%s'" % str(campaign_ref))
		return null
	var engine := GalaxyEngine.new()
	engine.data = p_data
	var s := GalaxyState.new()
	engine.state = s
	s.seed_value = p_seed if p_seed != 0 else randi()
	s.rng.seed = s.seed_value
	if def.has("system_generate"):
		def = SystemLayout.generate(p_data, def, s.seed_value)
	elif def.has("sector_generate"):
		def = SectorLayout.generate(p_data, def, s.seed_value)
	engine.campaign = def
	s.max_turns = int(def.get("max_turns", 200))
	s.grid = HexGrid.from_map(def.get("map", {}), p_data.galaxy_terrain)

	var team := 0
	for f: Dictionary in def.get("factions", []):
		s.factions.append({
			"id": f["id"],
			"name": f.get("name", f["id"]),
			"controller": f.get("controller", "ai"),
			"team": team,
			"always_hostile": f.get("always_hostile", false) or f.get("role", "") == "barbarian",
			## Barbarians: {"spawn_every": turns, "max_fleets": n, "fleet": [unit ids], "den_loot": {credits, alloys}}
			"barbarian": f.get("barbarian", {}),
			"ai": f.get("ai", {}),
			"species": f.get("species", ""),
			## major: plays to win; barbarian: raids, never negotiates or wins; minor: a neutral power.
			"role": f.get("role", "major"),
			"leader": f.get("leader", ""),
			## A minor power that runs the market (TradeRules): buys and sells strategic resources.
			"market": f.get("market", false),
			## A barbarian faction that isn't on the map yet: never eliminated or picked for random raids
			## until something wakes it (a story step's raid on it, EventRules.spawn_raiders).
			"dormant": f.get("dormant", false),
			## Ship designs: "raider" (barbarians' default: salvaged ships), "species" (the species' own).
			"ship_variant": f.get("ship_variant", "raider" if f.get("role", "") == "barbarian" else ""),
		})
		s.explored[f["id"]] = {}
		var stock: Dictionary = def.get("resources", {}).get(f["id"], {})
		# Strategic resources: major powers start with a little (economy.json deposits.start_stock).
		var start: Dictionary = p_data.economy.get("deposits", {}).get("start_stock", {}) \
				if f.get("role", "major") == "major" else {}
		var pile := {}
		for k in DepositRules.stockpiled(p_data):
			pile[k] = int(stock.get(k, start.get(k, 0)))
		s.resources[f["id"]] = pile
		var known: Array[String] = []
		for tech_id: String in def.get("techs", {}).get(f["id"], []):
			known.append(tech_id)
		s.research[f["id"]] = {"current": "", "progress": 0, "known": known}
		s.opinions[f["id"]] = {}
		s.modifiers[f["id"]] = []
		s.event_log[f["id"]] = {"last": 0, "seen": {}}
		s.surveyed[f["id"]] = {}
		team += 1

	for p_def: Dictionary in def.get("planets", []):
		var p := Planet.new()
		p.id = p_def.get("id", s.make_uid("planet"))
		p.name = p_def.get("name", p.id)
		p.cell = s.grid.cell_from_layout(_layout(p_def.get("at", [0, 0])))
		p.owner = p_def.get("owner", "")
		p.sensor = int(p_def.get("sensor", DEFAULT_PLANET_SENSOR))
		p.star = p_def.get("star", SystemBuilder.random_star(p_data, s.rng))
		p.bodies = SystemBuilder.bodies_from_def(p_data, p_def, p.name, s.rng)
		p.description = p_def.get("description", "")
		p.system_id = str(p_def.get("system", ""))
		p.capital = p_def.get("capital", {}).duplicate(true)
		for c_def: Dictionary in p_def.get("civilians", []):
			var unit_def: Dictionary = p_data.units[c_def["unit"]]
			p.civilians.append({"uid": s.make_uid("ship"), "unit": c_def["unit"], "name": c_def.get("name", unit_def.get("name", c_def["unit"])),
					"hull": int(unit_def["stats"]["max_hull"]), "owner": c_def.get("owner", p.owner), "loc": "", "job": {}})
		s.planets[p.id] = p

	var fleet_by_name := {}
	for f_def: Dictionary in def.get("fleets", []):
		var fleet := Fleet.new()
		fleet.id = s.make_uid("fleet")
		fleet.name = f_def.get("name", fleet.id)
		fleet.owner = f_def["owner"]
		fleet.cell = s.grid.cell_from_layout(_layout(f_def.get("at", [0, 0])))
		for ship_def: Dictionary in f_def.get("ships", []):
			var unit_def: Dictionary = p_data.units[ship_def["unit"]]
			fleet.ships.append({
				"uid": s.make_uid("ship"),
				"unit": ship_def["unit"],
				"name": ship_def.get("name", unit_def.get("name", ship_def["unit"])),
				"hull": int(ship_def.get("hull", unit_def["stats"]["max_hull"])),
			})
			if ship_def.get("auto", false):
				fleet.ships[fleet.ships.size() - 1]["auto"] = true  # automation carried over
		s.fleets[fleet.id] = fleet
		fleet.borrowed = fleet.is_civilian_only(p_data)
		fleet_by_name[fleet.name] = fleet.id

	for h_def: Dictionary in def.get("heroes", []):
		var h := Hero.new()
		h.id = h_def["id"]
		h.name = h_def.get("name", h.id)
		h.class_id = h_def["class"]
		h.owner = h_def["owner"]
		h.level = int(h_def.get("level", 1))
		h.xp = maxi(HeroProgression.xp_for_level(p_data, h.level), int(h_def.get("xp", 0)))
		for t: String in h_def.get("traits", []):
			h.traits.append(t)
		h.gear = h_def.get("gear", {}).duplicate()
		h.loyalty = int(h_def.get("loyalty", 50))
		if h_def.has("fleet"):
			h.fleet_id = fleet_by_name[h_def["fleet"]]
			s.fleets[h.fleet_id].hero_id = h.id
		else:
			h.planet_id = h_def.get("planet", "")
		s.heroes[h.id] = h
	for f in s.factions:
		var items: Array[String] = []
		for item_id: String in def.get("inventory", {}).get(f["id"], []):
			items.append(item_id)
		s.inventory[f["id"]] = items
	for a_def: Dictionary in def.get("anomalies", []):
		s.anomalies[a_def["id"]] = {"id": a_def["id"], "name": a_def.get("name", a_def["id"]),
				"cell": s.grid.cell_from_layout(_layout(a_def.get("at", [0, 0]))), "mission": a_def["mission"]}
	for d_def: Dictionary in def.get("discoveries", []):
		var d_id: String = d_def.get("id", s.make_uid("discovery"))
		s.discoveries[d_id] = {"id": d_id, "kind": d_def["kind"], "cell": s.grid.cell_from_layout(_layout(d_def.get("at", [0, 0])))}
	for w_def: Dictionary in def.get("wonders", []):
		s.wonders[w_def["kind"]] = {"kind": w_def["kind"], "cell": s.grid.cell_from_layout(_layout(w_def["at"])), "found": {}, "first": ""}
	engine._roll_deposits()
	engine._roll_random_features(def.get("random", {}))
	if engine.is_system_scale():
		# Everyone can see their own sun: the star and its corona are charted from the start.
		for c in s.grid.cells():
			if s.grid.terrain_at(c) in ["star", "corona"]:
				for f in s.factions:
					s.explored[f["id"]][c] = true
	if engine.is_sector():
		# Every power knows the systems round its own (and can jump to them).
		for f in s.factions:
			var known: Dictionary = s.known_systems.get_or_add(f["id"], {})
			for p in s.planets_of(f["id"]):
				var here: Array = engine.system_def(p.system_id).get("galaxy", [0, 0])
				for sys: Dictionary in engine.systems():
					var g: Array = sys["galaxy"]
					if Vector2(float(g[0]), float(g[1])).distance_to(Vector2(float(here[0]), float(here[1]))) <= KNOW_RADIUS:
						known[sys["id"]] = true
	s.permadeath = def.get("permadeath", false)
	for r: Dictionary in def.get("relations", []):
		var pair: Array = r["factions"]
		s.set_relation(pair[0], pair[1], r.get("status", "war"))
		DiplomacyRules.change_opinion(s, pair[0], pair[1], int(r.get("opinion", 0)))
		DiplomacyRules.change_opinion(s, pair[1], pair[0], int(r.get("opinion", 0)))
	if def.get("temperaments", false):
		DiplomacyRules.roll_temperaments(s)
	return engine


## Seeded variety, so no two games of a campaign play the same:
##   "planet_traits": chance (0..1) that each unowned system's undeveloped bodies roll a trait
##                    (one that suits the body's category)
##   "discoveries": {"count", "kinds": [ids] (default all), "min_distance": from planets and fleets}
func _roll_random_features(random: Dictionary) -> void:
	var s := state
	var trait_ids := data.planet_traits.keys()
	trait_ids.sort()
	if not trait_ids.is_empty():
		var chance := float(random.get("planet_traits", 0.0))
		var ids := s.planets.keys()
		ids.sort()
		for id: String in ids:
			var p: Planet = s.planets[id]
			if not p.owner.is_empty():
				continue  # home systems stay fair
			for b: Dictionary in p.bodies:
				if not b["traits"].is_empty() or s.rng.randf() >= chance * 0.5:
					continue
				var category := EmpireRules.body_category(self, b)
				var fits: Array = trait_ids.filter(func(t: String) -> bool: return category in data.planet_traits[t].get("on", []))
				if not fits.is_empty():
					b["traits"].append(fits[s.rng.randi() % fits.size()])
	var spec: Dictionary = random.get("discoveries", {})
	var count := int(spec.get("count", 0))
	if count <= 0:
		return
	# Kinds flagged "listed_only" (home-system finds) only appear where a campaign names them.
	var kinds: Array = spec.get("kinds", data.discoveries.keys().filter(
			func(k: String) -> bool: return not data.discoveries[k].get("listed_only", false)))
	kinds.sort()
	var min_d := int(spec.get("min_distance", 2))
	var free: Array[Vector2i] = []
	for c in s.grid.cells():
		if not s.grid.is_passable(c) or not s.anomaly_at(c).is_empty() or not s.discovery_at(c).is_empty():
			continue
		var clear := true
		for p: Planet in s.planets.values():
			if s.grid.distance(p.cell, c) < min_d:
				clear = false
				break
		for f: Fleet in s.fleets.values():
			if clear and s.grid.distance(f.cell, c) < min_d:
				clear = false
		if clear:
			free.append(c)
	for i in count:
		if free.is_empty() or kinds.is_empty():
			break
		var cell: Vector2i = free[s.rng.randi() % free.size()]
		# Keep finds spread out.
		free = free.filter(func(c: Vector2i) -> bool: return s.grid.distance(c, cell) >= 2)
		var d_id := s.make_uid("discovery")
		s.discoveries[d_id] = {"id": d_id, "kind": kinds[s.rng.randi() % kinds.size()], "cell": cell}


## Strategic deposits for every body the campaign didn't place them on (system-scale layouts and
## hand-placed bodies with "deposits" keep theirs). Rolled from the body type's table with an RNG of
## their own (seeded from the campaign seed), so they don't change the rest of the campaign's dice.
## Home systems stay fair: a power's starting system (owned, or its capital-to-be) gets no rolls,
## only a modest deposit of rare elements on its first rock or belt and of volatiles on its first
## ice moon or gas giant.
func _roll_deposits() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = state.seed_value * 7741 + 101
	var ids := state.planets.keys()
	ids.sort()
	for id: String in ids:
		var p: Planet = state.planets[id]
		var home := not p.owner.is_empty() or not p.capital.is_empty()
		var gave := {}
		for b: Dictionary in p.bodies:
			if b.has("deposits"):
				continue
			if not home:
				b["deposits"] = DepositRules.roll(data, b["type"], rng)
				continue
			b["deposits"] = {}
			var category := EmpireRules.body_category(self, b)
			if category in ["rock", "belt"] and not gave.has("rare_elements"):
				b["deposits"]["rare_elements"] = 1
				gave["rare_elements"] = true
			elif category in ["ice", "gas"] and not gave.has("volatiles"):
				b["deposits"]["volatiles"] = 1
				gave["volatiles"] = true


static func _layout(at: Array) -> Vector2i:
	return Vector2i(int(at[0]), int(at[1]))


# =============================================================================
# Flow
# =============================================================================

func start() -> Array[Dictionary]:
	emit({"type": GalaxyEvents.CAMPAIGN_STARTED, "seed": state.seed_value})
	state.turn_number = 1
	state.current_faction_index = 0
	_begin_faction_turn()
	return _flush()


func submit(cmd: GalaxyCommand) -> CommandResult:
	var error := validate(cmd)
	if not error.is_empty():
		return CommandResult.failure(error)
	if cmd is MoveFleetCommand:
		# A move the player gives by hand replaces any standing order.
		var moving: Fleet = state.fleets.get(cmd.fleet_id)
		if moving != null:
			moving.order = {}
		_do_move(cmd)
	elif cmd is OrderShipCommand:
		_do_order(cmd)
	elif cmd is FoundStationCommand:
		_do_found_station(cmd)
	elif cmd is ChooseLegacyCommand:
		RenownRules.choose(self, cmd.faction_id, cmd.legacy_id)
	elif cmd is WarbandCommand:
		WarbandRules.order(self, cmd)
	elif cmd is DelveCommand:
		DelveRules.order(self, cmd)
	elif cmd is EndFactionTurnCommand:
		_end_faction_turn()
	elif cmd is AssignHeroCommand:
		_do_assign(cmd)
	elif cmd is UnassignHeroCommand:
		_do_unassign(cmd)
	elif cmd is EquipItemCommand:
		_do_equip(cmd)
	elif cmd is SetResearchCommand:
		var research: Dictionary = state.research[cmd.faction_id]
		if research["current"] != cmd.tech_id:
			research["turns"] = 0
			research.erase("waiting")
		research["current"] = cmd.tech_id
		emit({"type": GalaxyEvents.RESEARCH_SET, "faction": cmd.faction_id, "tech": cmd.tech_id})
	elif cmd is QueueBuildCommand:
		_do_queue(cmd)
	elif cmd is CivilianCommand:
		_do_civilian(cmd)
	elif cmd is MarketCommand:
		_do_market(cmd)
	elif cmd is JumpCommand:
		_do_jump_command(cmd)
	elif cmd is ManageQueueCommand:
		_do_manage_queue(cmd)
	elif cmd is RaidCommand:
		_do_raid(cmd)
	elif cmd is TradeConvoyCommand:
		TraderRules.deliver(self, state.fleets[cmd.fleet_id])
	elif cmd is OperationCommand:
		state.pending_mission = {"op": cmd.mission_id, "planet": cmd.planet_id, "fleet": cmd.fleet_id}
		emit({"type": GalaxyEvents.MISSION_OFFERED, "anomaly": "", "fleet": cmd.fleet_id, "mission": cmd.mission_id,
				"planet": cmd.planet_id})
	elif cmd is SplitFleetCommand:
		_do_split(cmd)
	elif cmd is DiplomacyCommand:
		_do_diplomacy(cmd)
	elif cmd is ResolveEventCommand:
		_do_resolve_event(cmd)
	return CommandResult.success(_flush())


func validate(cmd: GalaxyCommand) -> String:
	if state.is_over:
		return "The campaign is over"
	if not state.pending_battle.is_empty():
		return "Resolve the battle first"
	if not state.pending_mission.is_empty():
		return "Decide on the mission first"
	if cmd == null or cmd.faction_id != current_faction_id():
		return "It is not that faction's turn"
	if not state.pending_delve.is_empty():
		return DelveRules.order_error(self, cmd) if cmd is DelveCommand else "A fleet of yours is inside a delve: go on or leave first"
	if not state.pending_event.is_empty():
		if not cmd is ResolveEventCommand:
			return "Answer the event first"
		var offered := EventRules.choices(self, cmd.faction_id, state.pending_event)
		if cmd.choice < 0 or cmd.choice >= offered.size():
			return "No such choice"
		if not offered[cmd.choice]["ok"]:
			return offered[cmd.choice]["reason"]
		return ""
	if cmd is ResolveEventCommand:
		return "There is no event to answer"
	if cmd is MoveFleetCommand:
		var fleet: Fleet = state.fleets.get(cmd.fleet_id)
		if fleet == null or fleet.owner != cmd.faction_id:
			return "Not your fleet"
		if cmd.to == fleet.cell:
			return "Already there"
		if not reachable_for(fleet.id).has(cmd.to) and not gate_destinations(fleet.id).has(cmd.to):
			# Beyond this turn's reach: fine if there's a way there (a "go to" order, see _do_move).
			if not state.grid.is_passable(cmd.to) or not travel_turns(fleet, cmd.to) > 0:
				return "No way there"
	elif cmd is AssignHeroCommand or cmd is UnassignHeroCommand or cmd is EquipItemCommand:
		return _validate_hero_command(cmd)
	elif cmd is SetResearchCommand:
		if not data.techs.has(cmd.tech_id):
			return "Unknown technology"
		if ResearchRules.status(self, cmd.faction_id, cmd.tech_id) != ResearchRules.AVAILABLE:
			return "Can't research that yet"
	elif cmd is QueueBuildCommand:
		var planet: Planet = state.planets.get(cmd.planet_id)
		if planet == null or planet.owner != cmd.faction_id:
			return "Not your planet"
		var refusal := "Can't build that here"
		for option in EmpireRules.build_options(self, planet):
			if option["kind"] == cmd.kind and option["id"] == cmd.item_id \
					and (cmd.kind != "building" or cmd.body_id.is_empty() or option["body"] == cmd.body_id):
				if cmd.kind == ModuleRules.KIND and not cmd.body_id.is_empty():
					var why := ModuleRules.cell_error(self, planet, ModuleRules.cell_of(cmd.body_id))
					if not why.is_empty():
						return why
				if option["ok"]:
					return ""
				# Busy, or short of resources for now: it joins the backlog and starts when it can.
				# (Idle and short of resources: refused, so you know right away what's missing.)
				if option["reason"] == "Already building something" \
						or (EmpireRules.lacks_resources(option["reason"]) and not planet.queue.is_empty()):
					if cmd.kind != "unit" and _in_backlog(planet, cmd.kind, cmd.item_id):
						return "Already queued"
					if cmd.kind == "megaproject" and planet.queue.get("item", "") == cmd.item_id:
						return "Already being built"
					return ""
				# No body named: any body that fits will do, so report the first reason only if none does.
				if refusal == "Can't build that here":
					refusal = option["reason"]
		return refusal
	elif cmd is CivilianCommand:
		return SystemRules.command_error(self, cmd)
	elif cmd is OrderShipCommand:
		return SystemRules.order_error(self, cmd)
	elif cmd is WarbandCommand:
		return WarbandRules.order_error(self, cmd)
	elif cmd is DelveCommand:
		return DelveRules.order_error(self, cmd)
	elif cmd is ChooseLegacyCommand:
		return RenownRules.choose_error(self, cmd.faction_id, cmd.legacy_id)
	elif cmd is FoundStationCommand:
		if cmd.fleet_id.is_empty() and cmd.cell != FoundStationCommand.HERE:
			# A ship deployed at one of our worlds takes off for it.
			var where := SystemRules.locate_ship(self, cmd.faction_id, cmd.ship_uid)
			if not where.has("planet") or Fleet.role_of(data, where["ship"]["unit"]) != "colony":
				return "Only a Colony Ship can found a station"
			if not explored_cells(cmd.faction_id).has(cmd.cell):
				return "Uncharted: look before you settle"
			return SiteRules.found_error(self, cmd.faction_id, cmd.cell)
		var fleet: Fleet = state.fleets.get(cmd.fleet_id)
		if fleet == null or fleet.owner != cmd.faction_id or fleet.in_transit():
			return "Not your fleet"
		if not fleet.ships.any(func(x: Dictionary) -> bool: return x["uid"] == cmd.ship_uid and Fleet.role_of(data, x["unit"]) == "colony"):
			return "Only a Colony Ship can found a station"
		if cmd.cell != FoundStationCommand.HERE and cmd.cell != fleet.cell:
			if not state.grid.has_cell(cmd.cell) or not explored_cells(cmd.faction_id).has(cmd.cell):
				return "Uncharted: look before you settle"
			if travel_turns(fleet, cmd.cell) < 0:
				return "No way there"
			if fleet.ships.size() > 1 and _free_neighbor(fleet.cell, fleet.owner) == null:
				return "No room to leave the fleet"
			return SiteRules.found_error(self, cmd.faction_id, cmd.cell)
		return SiteRules.found_error(self, cmd.faction_id, fleet.cell)
	elif cmd is DiplomacyCommand:
		return _validate_diplomacy(cmd)
	elif cmd is SplitFleetCommand:
		var fleet: Fleet = state.fleets.get(cmd.fleet_id)
		if fleet == null or fleet.owner != cmd.faction_id:
			return "Not your fleet"
		if cmd.ship_uids.is_empty():
			return "Pick ships to detach"
		var partial := false
		for uid in cmd.ship_uids:
			var entry: Array = fleet.ships.filter(func(s: Dictionary) -> bool: return s["uid"] == uid)
			if entry.is_empty():
				return "That ship isn't in this fleet"
			var n := int(cmd.counts.get(uid, Fleet.count_of(entry[0])))
			if n < 1 or n > Fleet.count_of(entry[0]):
				return "Not that many ships in the stack"
			partial = partial or n < Fleet.count_of(entry[0])
		if cmd.ship_uids.size() >= fleet.ships.size() and not partial:
			return "At least one ship must stay"
		if cmd.to not in split_targets(fleet.id):
			return "Detached ships need a free neighbouring system they can reach this turn"
	elif cmd is MarketCommand:
		return TradeRules.deal_error(self, cmd.faction_id, cmd.resource, cmd.amount)
	elif cmd is JumpCommand:
		return jump_error(cmd)
	elif cmd is ManageQueueCommand:
		return manage_queue_error(cmd)
	elif cmd is RaidCommand:
		return raid_error(cmd.faction_id, cmd.fleet_id)
	elif cmd is TradeConvoyCommand:
		return TraderRules.convoy_error(self, cmd.faction_id, cmd.fleet_id)
	elif cmd is OperationCommand:
		return OperationRules.error(self, cmd)
	elif not cmd is EndFactionTurnCommand:
		return "Unknown command"
	return ""


func _validate_hero_command(cmd: GalaxyCommand) -> String:
	var hero: Hero = state.heroes.get(cmd.hero_id)
	if hero == null or hero.owner != cmd.faction_id:
		return "Not your hero"
	if not hero.can_be_managed():
		return "%s is unavailable" % hero.name
	if cmd is AssignHeroCommand:
		var fleet: Fleet = state.fleets.get(cmd.fleet_id)
		if fleet == null or fleet.owner != cmd.faction_id:
			return "Not your fleet"
		if not hero.fleet_id.is_empty():
			return "%s already commands a fleet" % hero.name
		if not fleet.hero_id.is_empty():
			return "%s already has a commander" % fleet.name
		var planet: Planet = state.planets.get(hero.planet_id)
		if planet == null or planet.cell != fleet.cell:
			return "The fleet must be at %s's planet to pick them up" % hero.name
	elif cmd is UnassignHeroCommand:
		var fleet: Fleet = state.fleets.get(hero.fleet_id)
		if fleet == null:
			return "%s has no fleet" % hero.name
		var planet := state.planet_at(fleet.cell)
		if planet == null or planet.owner != cmd.faction_id:
			return "The fleet must be at one of your planets"
	elif cmd is EquipItemCommand:
		if cmd.slot not in DataRegistry.ITEM_SLOTS:
			return "Unknown slot"
		if not cmd.item_id.is_empty():
			if cmd.item_id not in state.inventory.get(cmd.faction_id, []):
				return "Item not in inventory"
			if data.items.get(cmd.item_id, {}).get("slot", "") != cmd.slot:
				return "That item doesn't go in that slot"
		elif not hero.gear.has(cmd.slot):
			return "Nothing to unequip"
	return ""


# =============================================================================
# Queries
# =============================================================================

func current_faction_id() -> String:
	return state.current_faction()["id"]


func controller_of(faction_id: String) -> String:
	return state.faction(faction_id).get("controller", "ai")


## Cells the faction can see right now (around its fleets and planets).
func visible_cells(faction_id: String) -> Dictionary:
	var vis := {}
	var bonus := int(EmpireRules.modifier(self, faction_id, "sensor"))
	for f in state.fleets_of(faction_id):
		if f.in_transit():
			continue
		for c in state.grid.cells_within(f.cell, f.sensor(data) + bonus):
			vis[c] = true
	for p in state.planets_of(faction_id):
		for c in state.grid.cells_within(p.cell, EmpireRules.planet_sensor(self, p) + bonus):
			vis[c] = true
	return vis


# --- Intel -------------------------------------------------------------------------
## What a faction knows of a system, from least to most:
##   "charted"  - it exists: name, star (every system is on the map from the start)
##   "scanned"  - a ship or colony of yours has had it in sensor range: its bodies and developments,
##                and its owner as last seen (GalaxyState.intel)
##   "surveyed" - (campaigns with surveys) a ship has been at or next to it: deposits and traits
##   "live"     - in sensor range now (or yours): the current owner, fleets and battles
const INTEL_LEVELS := ["charted", "scanned", "surveyed", "live"]


## Pass the faction's visible cells when calling this for many systems (it computes them otherwise).
func intel_level(faction_id: String, planet: Planet, vis: Dictionary = {}) -> String:
	if planet.owner == faction_id and not faction_id.is_empty():
		return "live"
	if vis.is_empty():
		vis = visible_cells(faction_id)
	if vis.has(planet.cell):
		return "live"
	if not explored_cells(faction_id).has(planet.cell):
		return "charted"
	if campaign.get("survey", false) and is_surveyed(faction_id, planet):
		return "surveyed"
	return "scanned"


## Who the faction believes owns the system: the real owner when live, the owner as last seen when
## scanned, "?" when only charted.
func known_owner(faction_id: String, planet: Planet, vis: Dictionary = {}) -> String:
	var level := intel_level(faction_id, planet, vis)
	if level == "live":
		return planet.owner
	var seen: Dictionary = state.intel.get(faction_id, {}).get(planet.id, {})
	if not seen.is_empty():
		return str(seen["owner"])
	return "?" if level == "charted" else planet.owner


## Whether the faction knows this body is there at all. Campaigns with "hidden_worlds": true start with
## an empty chart: a world, moon or belt body shows once something of theirs has had it in sensor range.
func is_found(faction_id: String, planet: Planet) -> bool:
	if planet == null:
		return false
	if not campaign.get("hidden_worlds", false) or planet.owner == faction_id:
		return true
	return explored_cells(faction_id).has(planet.cell) or state.intel.get(faction_id, {}).has(planet.id)


## Whether the faction has seen this wonder of space (GalaxyState.wonders).
func has_found_wonder(faction_id: String, kind: String) -> bool:
	return state.wonders.get(kind, {}).get("found", {}).has(faction_id)


## The turn the faction last had eyes on the system (-1: never).
func last_seen(faction_id: String, planet: Planet) -> int:
	return int(state.intel.get(faction_id, {}).get(planet.id, {}).get("turn", -1))


func _record_intel(faction_id: String, cells: Dictionary) -> void:
	var book: Dictionary = state.intel.get_or_add(faction_id, {})
	for p: Planet in state.planets.values():
		if cells.has(p.cell):
			book[p.id] = {"owner": p.owner, "turn": state.turn_number}


## "system" for a system-scale campaign (the hex map is one star system and every body is its own
## Planet), else "galaxy".
func scale() -> String:
	return str(campaign.get("scale", "galaxy"))


func is_system_scale() -> bool:
	return scale() == "system"


## Whether the faction has surveyed this body: always, in campaigns without surveys ("survey": true).
func is_surveyed(faction_id: String, planet: Planet) -> bool:
	if planet == null or not campaign.get("survey", false):
		return true
	return planet.owner == faction_id or state.surveyed.get(faction_id, {}).has(planet.id)


## A body's strategic deposits as the faction knows them ({resource: richness}): none until surveyed.
func known_deposits(faction_id: String, planet: Planet, b: Dictionary) -> Dictionary:
	return DepositRules.of(b) if is_surveyed(faction_id, planet) else {}


## A body's traits as the faction knows them: none until the body is surveyed.
func known_traits(faction_id: String, planet: Planet, b: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if is_surveyed(faction_id, planet):
		out.assign(b.get("traits", []))
	return out


## Moves per turn: slowest ship, plus tech bonuses.
func fleet_speed(fleet: Fleet) -> int:
	return fleet.speed(data) + int(EmpireRules.modifier(self, fleet.owner, "fleet_speed"))


func fleet_sensor(fleet: Fleet) -> int:
	return fleet.sensor(data) + int(EmpireRules.modifier(self, fleet.owner, "sensor"))


## A system that will fight `faction_id` if entered: claimed by someone at war with them, with
## nothing of theirs on it and its garrison not already beaten by `faction_id` (blockade). Every
## claimed system fields at least its base garrison, so entering one always means a battle.
func is_defended_against(planet: Planet, faction_id: String) -> bool:
	return planet != null and state.at_war(faction_id, planet.owner) and planet.blockade != faction_id \
			and not EmpireRules.defense_units(self, planet).is_empty() and state.fleet_at(planet.cell) == null


func explored_cells(faction_id: String) -> Dictionary:
	return state.explored.get(faction_id, {})


func can_see_fleet(faction_id: String, fleet: Fleet, visible: Dictionary = {}) -> bool:
	if fleet.owner == faction_id:
		return true
	if fleet.in_transit():
		return sees_transit(faction_id, fleet)
	if visible.is_empty():
		visible = visible_cells(faction_id)
	return visible.has(fleet.cell)


## Where the fleet can go this turn, using only what its owner knows: own and
## friendly (at peace) fleets block; visible enemy fleets and defended enemy
## planets can be attacked but not passed; hidden enemies are unknown (and
## will intercept the move). Returns {cell: {"cost", "from"}}.
## Whether `fleet` may fly into `other` and join it: same owner, room for
## every ship, and at most one commander between them.
func can_merge(fleet: Fleet, other: Fleet) -> bool:
	return fleet != other and fleet.owner == other.owner and fleet.contract.is_empty() and other.contract.is_empty() \
			and other.merged_size(data, fleet) <= EmpireRules.MAX_FLEET_SIZE \
			and (fleet.hero_id.is_empty() or other.hero_id.is_empty())


## Whether two of our fleets that meet become one without being asked: warfleets do, civilian ships
## keep to themselves until the player (or the AI) sends one into the other.
func joins_unasked(fleet: Fleet, other: Fleet) -> bool:
	return can_merge(fleet, other) and not fleet.is_civilian_only(data) and not other.is_civilian_only(data)


## Free systems next to the fleet that detached ships could move to now.
func split_targets(fleet_id: String) -> Array[Vector2i]:
	var fleet: Fleet = state.fleets[fleet_id]
	var out: Array[Vector2i] = []
	if fleet.ships.size() < 2 or not fleet.contract.is_empty():
		return out
	for c in state.grid.neighbors(fleet.cell):
		if state.grid.is_passable(c) and state.fleet_at(c) == null and state.grid.move_cost(c) <= fleet.moves_left \
				and not is_defended_against(state.planet_at(c), fleet.owner):
			var planet := state.planet_at(c)
			if planet == null or planet.owner.is_empty() or planet.owner == fleet.owner:
				out.append(c)
	return out


# --- Jump Gates --------------------------------------------------------------

## "jump" if the system has a Jump Gate its owner built, else "".
func gate_kind(planet: Planet) -> String:
	if planet == null:
		return ""
	return "jump" if "jump_gate" in planet.buildings else ""


## Systems a fleet can jump to from the Jump Gate it is at: any other Jump Gate of the same owner.
## A jump takes the fleet's remaining moves (it needs at least one); the far gate must be free (or
## hold a fleet of ours to join) and not hostile.
func gate_destinations(fleet_id: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var fleet: Fleet = state.fleets.get(fleet_id)
	if fleet == null or fleet.moves_left <= 0:
		return out
	var here := state.planet_at(fleet.cell)
	var kind := gate_kind(here)
	if kind.is_empty() or here.owner != fleet.owner:
		return out
	for p: Planet in state.planets.values():
		if p == here or gate_kind(p) != kind or p.owner != fleet.owner:
			continue
		if not p.owner.is_empty() and p.owner != fleet.owner and state.at_war(fleet.owner, p.owner):
			continue
		if is_defended_against(p, fleet.owner):
			continue
		var other := state.fleet_at(p.cell)
		if other != null and not (other.owner == fleet.owner and can_merge(fleet, other)):
			continue
		out.append(p.cell)
	return out


func _do_jump(fleet: Fleet, to: Vector2i) -> void:
	var from := fleet.cell
	var occupant := state.fleet_at(to)
	fleet.moves_left = 0
	emit({"type": GalaxyEvents.FLEET_MOVED, "fleet": fleet.id, "path": [from, to] as Array[Vector2i],
			"moves_left": 0, "jump": true})
	if occupant != null and occupant != fleet:
		_merge(fleet, occupant)
		return
	fleet.cell = to
	_reveal_around(fleet)
	_detect_contacts()
	_update_blockades()
	_try_invade(state.planet_at(to), fleet)


func reachable_for(fleet_id: String) -> Dictionary:
	var fleet: Fleet = state.fleets[fleet_id]
	var vis := visible_cells(fleet.owner)
	# Civilian-only fleets can't fight: enemy fleets and hostile systems are walls to them
	# (except systems their own warfleet has already blockaded).
	var civil := fleet.is_civilian_only(data)
	return Pathfinding.reachable(state.grid, fleet.cell, fleet.moves_left,
		func(c: Vector2i) -> bool:
			var other := state.fleet_at(c)
			if civil:
				var planet := state.planet_at(c)
				if planet != null and state.at_war(fleet.owner, planet.owner) and planet.blockade != fleet.owner:
					return true
			if other == null or other == fleet:
				return false
			if other.owner == fleet.owner:
				return false  # flown past, or joined at the end of the move
			return vis.has(c) and (civil or not state.at_war(fleet.owner, other.owner)),
		func(c: Vector2i) -> bool:
			var other := state.fleet_at(c)
			if civil:
				return false
			if other != null and vis.has(c) and state.at_war(fleet.owner, other.owner):
				return true
			return is_defended_against(state.planet_at(c), fleet.owner),
		func(c: Vector2i) -> bool:
			# Our own fleets don't stand in the way; there's no stopping on one we can't join.
			var other := state.fleet_at(c)
			return other != null and other != fleet and other.owner == fleet.owner and not can_merge(fleet, other))


## Reachable cells holding a visible enemy fleet.
func attack_targets(fleet_id: String, reach: Dictionary = {}) -> Array[Vector2i]:
	var fleet: Fleet = state.fleets[fleet_id]
	var out: Array[Vector2i] = []
	if fleet.is_civilian_only(data):
		return out
	if reach.is_empty():
		reach = reachable_for(fleet_id)
	var vis := visible_cells(fleet.owner)
	for c: Vector2i in reach:
		var other := state.fleet_at(c)
		if other != null and vis.has(c) and state.at_war(fleet.owner, other.owner):
			out.append(c)
		elif other == null and is_defended_against(state.planet_at(c), fleet.owner):
			out.append(c)
	return out


func has_pending_battle() -> bool:
	return not state.pending_battle.is_empty()


func has_pending_delve() -> bool:
	return not state.pending_delve.is_empty()


func has_pending_event() -> bool:
	return not state.pending_event.is_empty()


## Tactical map for a battle at `cell`: planet type, then terrain, then default.
func battle_map_for(cell: Vector2i) -> String:
	var terrain := state.grid.terrain_def(cell)
	if terrain.has("battle_map"):
		return terrain["battle_map"]
	return campaign.get("default_battle_map", "open_space")


func location_name(cell: Vector2i) -> String:
	var planet := state.planet_at(cell)
	if planet != null:
		return planet.name
	var terrain := state.grid.terrain_def(cell)
	return "deep space" if terrain.is_empty() else "the %s" % terrain.get("name", "void").to_lower()


## "at Haven", "in deep space", "in the nebula": for sentences and titles. On a system-scale map,
## open space next to a body is "near Terra".
func location_phrase(cell: Vector2i) -> String:
	if state.planet_at(cell) != null:
		return "at %s" % location_name(cell)
	if is_system_scale() and state.grid.terrain_def(cell).is_empty():
		for n in state.grid.neighbors(cell):
			var near := state.planet_at(n)
			if near != null:
				return "near %s" % near.name
	return "in %s" % location_name(cell)


## Scenario dictionary for BattleEngine.from_scenario() describing the
## pending battle. Attacker deploys west, defender east.
func pending_battle_scenario() -> Dictionary:
	var b := state.pending_battle
	var cell: Vector2i = b["cell"]
	var map_id := battle_map_for(cell)
	var deployment: Dictionary = data.maps[map_id].get("deployment", {})
	var attacker: Fleet = state.fleets[b["attacker"]]
	var defender: Fleet = state.fleets.get(b.get("defender", ""))
	var planet := state.planet_at(cell)
	var defending_faction: String = defender.owner if defender != null else planet.owner
	var defended_planet: Planet = planet if planet != null and planet.owner == defending_faction else null
	var map_def: Dictionary = {}  # battles in a star system are fought inside it (SystemBattleMap)
	if is_system_scale():
		# The map is one star system: fight where the ships are, among the bodies around them,
		# the attacker coming in from the cell it attacked from (LocalBattleMap).
		map_def = LocalBattleMap.build_for(self, cell, attacker.cell, defended_planet)
		map_id = map_def["id"]
		deployment = map_def["deployment"]
	elif planet != null:
		map_def = SystemBattleMap.build(data, planet, defended_planet != null)
		map_id = map_def["id"]
		deployment = map_def["deployment"]
	var support: Array[Fleet] = []
	for id: String in b.get("support", []):
		if state.fleets.has(id):
			support.append(state.fleets[id])
	var east: Array = deployment.get("east", [])
	if not support.is_empty():
		var needed := 0
		for f in support:
			needed += f.ships.size()
		east = east + SupportRules.extra_slots(data, map_def if not map_def.is_empty() else data.maps[map_id], needed)
	var teams: Array = [
		_battle_side(attacker, attacker.owner, deployment.get("west", []), null),
		_battle_side(defender, defending_faction, east, defended_planet, support),
	]
	return {
		"id": "galaxy_battle",
		"name": "Battle %s" % location_phrase(cell),
		"map": map_id,
		"map_def": map_def,
		"max_rounds": int(campaign.get("battle_max_rounds", 30)),
		"teams": teams,
		"objectives": [{"type": "eliminate_all", "description": "Destroy the enemy fleet"}],
	}


## One side of a fleet battle: the fleet's ships (if any) plus, for the
## defender, the planet's defense platforms. Every unit starts with the
## faction's tech statuses and the commander's doctrine.
func _battle_side(fleet: Fleet, faction_id: String, slots: Array, planet: Planet, support: Array[Fleet] = []) -> Dictionary:
	var faction := state.faction(faction_id)
	var status_ids := EmpireRules.ship_statuses(self, faction_id)
	var commander := state.active_commander(fleet) if fleet != null else null
	if commander != null:
		status_ids.append(HeroBuilder.command_status(commander, data))
	var statuses: Array = []
	for st in status_ids:
		statuses.append({"status": st, "duration": 1})
	var units: Array = []
	if fleet != null:
		for ship in fleet.ships:
			if units.size() >= slots.size():
				break
			var entry := {"unit": ship["unit"], "name": ship["name"], "at": slots[units.size()],
					"hull": ship["hull"], "count": Fleet.count_of(ship), "ref": ship["uid"], "statuses": statuses}
			# The flagship (the first warship) carries the commander's hero order and boarding party.
			if commander != null and units.is_empty():
				var orders: Array = [] if HeroBuilder.command_order(commander, data).is_empty() \
						else [HeroBuilder.command_order(commander, data)]
				if data.abilities.has("board"):
					orders.append("board")
				entry["extra_abilities"] = orders
				entry["flagship"] = true
			units.append(entry)
	var names := PackedStringArray()
	if fleet != null:
		names.append(fleet.name if commander == null else "%s (%s)" % [fleet.name, commander.name])
	if planet != null:
		var defenses := EmpireRules.defense_units(self, planet)
		var built := EmpireRules.building_defense_units(self, planet).size()
		for i in defenses.size():
			if units.size() >= slots.size():
				break
			units.append({"unit": defenses[i], "name": "%s %s" % [planet.name, "Platform" if i < built else "Battery"],
					"at": slots[units.size()], "ref": "platform:%s:%d" % [planet.id, i], "statuses": statuses})
		if not defenses.is_empty():
			names.append("%s defenses" % planet.name)
	for f in support:
		for ship in f.ships:
			if units.size() >= slots.size() or Fleet.is_civilian_unit(data, ship["unit"]):
				continue
			units.append({"unit": ship["unit"], "name": ship["name"], "at": slots[units.size()], "hull": ship["hull"],
					"count": Fleet.count_of(ship), "ref": ship["uid"], "statuses": statuses})
		names.append(f.name if f.owner == faction_id else "%s (%s)" % [f.name, state.faction(f.owner)["name"]])
	var side := {"team": faction["team"], "name": " + ".join(names), "controller": faction["controller"], "units": units,
			"species": faction.get("species", ""), "role": faction.get("role", "major")}
	if faction.has("ship_variant"):
		side["model_variant"] = Fleet.model_variant(faction)
	return side


## Deterministic seed for the next battle (so campaigns replay exactly).
func next_battle_seed() -> int:
	return int(state.rng.randi() | 1)


# =============================================================================
# Battle resolution
# =============================================================================

## Writes a finished tactical battle back into the galaxy: surviving ships
## keep their hull damage, destroyed ships are removed, empty fleets vanish.
func resolve_pending_battle(battle: BattleEngine) -> Array[Dictionary]:
	var b := state.pending_battle
	var by_ref := {}
	for u: BattleUnit in battle.state.units.values():
		if not u.ref.is_empty():
			by_ref[u.ref] = u
	var losses := {}
	var fleet_ids: Array[String] = [b["attacker"]]
	if not b.get("defender", "").is_empty():
		fleet_ids.append(b["defender"])
	for id: String in b.get("support", []):
		if state.fleets.has(id):
			fleet_ids.append(id)
	var wrecks := {"attack": {}, "defend": {}}  # side -> {unit: ships destroyed} (salvage)
	for fleet_id in fleet_ids:
		var side_lost: Dictionary = wrecks["attack" if fleet_id == b["attacker"] else "defend"]
		for ship in state.fleets[fleet_id].ships:
			var u: BattleUnit = by_ref.get(ship["uid"])
			if u != null:
				var gone := Fleet.count_of(ship) - (u.count if u.alive else 0)
				side_lost[ship["unit"]] = int(side_lost.get(ship["unit"], 0)) + gone
		var fleet: Fleet = state.fleets[fleet_id]
		var survivors: Array[Dictionary] = []
		var lost: Array[String] = []
		for ship in fleet.ships:
			var u: BattleUnit = by_ref.get(ship["uid"])
			if u == null:
				survivors.append(ship)  # held in reserve, didn't fight
			elif u.alive:
				if u.count < Fleet.count_of(ship):
					lost.append("%d %s" % [Fleet.count_of(ship) - u.count, ship["name"]])
				ship["hull"] = u.hull
				ship["count"] = u.count
				survivors.append(ship)
			else:
				lost.append(ship["name"])
		fleet.ships = survivors
		losses[fleet_id] = lost

	# Destroyed defense platforms are gone from the planet.
	var planet := state.planet_at(b["cell"])
	var platforms_lost := 0
	if planet != null:
		# Defense buildings come first in the defender's list, then the base garrison (which
		# is never lost for good: it is simply beaten if the attacker wins).
		var built := EmpireRules.building_defense_units(self, planet).size()
		for u: BattleUnit in battle.state.units.values():
			if u.ref.begins_with("platform:%s:" % planet.id) and not u.alive \
					and int(u.ref.get_slice(":", 2)) < built:
				platforms_lost += 1
		for i in platforms_lost:
			for building_id in planet.buildings:
				if not data.buildings[building_id].get("defense_unit", "").is_empty():
					planet.remove_building(building_id)
					break

	var winner := ""
	if battle.state.winner >= 0:
		winner = state.faction_for_team(battle.state.winner).get("id", "")
	var attacker: Fleet = state.fleets[b["attacker"]]
	var defending: String = state.fleets[b["defender"]].owner if not b.get("defender", "").is_empty() else planet.owner
	var defender_name: String = state.fleets[b["defender"]].name if not b.get("defender", "").is_empty() else "%s defenses" % planet.name
	emit({"type": GalaxyEvents.BATTLE_RESOLVED, "attacker": b["attacker"], "defender": b.get("defender", ""),
			"attacker_name": attacker.name, "defender_name": defender_name, "platforms_lost": platforms_lost,
			"cell": b["cell"], "winner": winner, "losses": losses, "rounds": battle.state.round_number, "support": b.get("support", [])})
	_salvage(winner, wrecks["defend" if winner == attacker.owner else "attack"], b["cell"])
	var battle_xp: Dictionary = data.progression.get("battle_xp", {})
	for fleet_id in fleet_ids:
		var fleet: Fleet = state.fleets[fleet_id]
		var commander := state.active_commander(fleet)
		if commander != null:
			var won: bool = winner == (attacker.owner if fleet_id == b["attacker"] else defending) and not winner.is_empty()
			_grant_xp(commander, int(battle_xp.get("win" if won else "loss", 0)))
		if fleet.ships.is_empty():
			var hero := state.commander_of(fleet)
			if hero != null:
				# Escape pod: the commander makes it home, hurt.
				hero.fleet_id = ""
				var home := state.home_planet(hero.owner)
				hero.planet_id = home.id if home != null else ""
				_injure(hero)
			state.fleets.erase(fleet_id)
			emit({"type": GalaxyEvents.FLEET_DESTROYED, "fleet": fleet_id, "owner": fleet.owner, "name": fleet.name})
	# Storming a defended system: if the attacker won, the base garrison and every defense
	# building is beaten. The attacker moves in and takes an outpost or den, lands troops on a
	# colony (if a Troop Transport is along) or blockades it.
	if b.has("planet") and winner == attacker.owner and state.fleets.has(attacker.id) \
			and state.fleet_at(planet.cell) == null and EmpireRules.building_defense_units(self, planet).is_empty() \
			and state.at_war(attacker.owner, planet.owner):
		_conquer(planet, attacker)
	state.pending_battle = {}
	_update_blockades()
	_update_explored()
	_check_eliminations()
	if not state.is_over:
		_queue_boarding(battle, fleet_ids)
	WarbandRules.settle(self)
	return _flush()


## What the winner of a battle in space recovers from the enemy ships it destroyed: `wrecks` {unit: ships}
## (campaigns with "salvage": true; economy.json "salvage").
func _salvage(winner: String, wrecks: Dictionary, cell: Vector2i) -> void:
	if not campaign.get("salvage", false) or winner.is_empty() or state.faction(winner).get("role", "major") != "major":
		return
	var tuning: Dictionary = data.economy.get("salvage", {})
	var share := float(tuning.get("share", 0.3)) * (1.0 + EmpireRules.modifier(self, winner, "salvage"))
	var found := {}
	var ships := 0
	for unit_id: String in wrecks:
		var cost: Dictionary = data.units[unit_id].get("strategic", {}).get("cost", {})
		ships += int(wrecks[unit_id])
		for k: String in cost:
			found[k] = float(found.get(k, 0.0)) + float(cost[k]) * share * int(wrecks[unit_id]) * (0.5 if k == "credits" else 1.0)
	for k: String in found.keys():
		found[k] = roundi(found[k])
		if int(found[k]) <= 0:
			found.erase(k)
		else:
			state.resources[winner][k] = int(state.resources[winner].get(k, 0)) + int(found[k])
	if found.is_empty():
		return
	var item := ""
	if state.rng.randf() < 1.0 - pow(1.0 - float(tuning.get("item_chance", 0.0)), ships):
		var pool: Array = data.items.keys().filter(func(i: String) -> bool: return not data.items[i].get("starter", false))
		pool.sort()
		if not pool.is_empty():
			item = pool[state.rng.randi() % pool.size()]
			state.inventory[winner].append(item)
	emit({"type": GalaxyEvents.SALVAGED, "faction": winner, "cell": cell, "salvage": found, "item": item})


## A ship boarded in the battle (status "boarded") that came through it: if the boarding fleet did
## too, with its commander, the boarding action follows (OperationRules: the mission decides it).
func _queue_boarding(battle: BattleEngine, fleet_ids: Array[String]) -> void:
	if not data.missions.has("op_boarding"):
		return
	for u: BattleUnit in battle.state.units.values():
		if not u.alive or u.find_status("boarded") == null:
			continue
		var source := battle.state.get_unit(u.find_status("boarded").source_id)
		if source == null:
			continue
		var boarder: Fleet = null
		var holder: Fleet = null
		for fid in fleet_ids:
			var f: Fleet = state.fleets.get(fid)
			if f == null:
				continue
			for ship in f.ships:
				if ship["uid"] == source.ref:
					boarder = f
				if ship["uid"] == u.ref:
					holder = f
		if boarder == null or holder == null or boarder == holder or mission_heroes(boarder).is_empty():
			continue
		state.pending_mission = {"op": "op_boarding", "fleet": boarder.id, "ship": u.ref, "ship_fleet": holder.id}
		emit({"type": GalaxyEvents.MISSION_OFFERED, "anomaly": "", "fleet": boarder.id, "mission": "op_boarding",
				"ship": u.ref})
		return


## The ship a pending boarding action is for ({} if none): its fleet's ship entry.
func pending_boarding_ship() -> Dictionary:
	var holder: Fleet = state.fleets.get(state.pending_mission.get("ship_fleet", ""))
	if holder == null:
		return {}
	for ship in holder.ships:
		if ship["uid"] == state.pending_mission.get("ship", ""):
			return ship
	return {}


## Fights the pending battle with AI on both sides and applies the result.
func auto_resolve_pending_battle() -> Array[Dictionary]:
	var battle := BattleEngine.from_scenario(data, pending_battle_scenario(), next_battle_seed())
	AutoResolver.resolve(battle)
	return resolve_pending_battle(battle)


# =============================================================================
# Missions
# =============================================================================

func has_pending_mission() -> bool:
	return not state.pending_mission.is_empty()


## Heroes from this fleet who would join an away team: its commander, if ready.
func mission_heroes(fleet: Fleet) -> Array[Hero]:
	var out: Array[Hero] = []
	var commander := state.active_commander(fleet)
	if commander != null:
		out.append(commander)
	return out


func pending_mission_def() -> Dictionary:
	if state.pending_mission.has("op"):
		return data.missions[state.pending_mission["op"]]
	var anomaly: Dictionary = state.anomalies[state.pending_mission["anomaly"]]
	return data.missions[anomaly["mission"]]


## The system a pending hero operation targets (null for an anomaly's mission).
func pending_mission_target() -> Planet:
	return state.planets.get(state.pending_mission.get("planet", ""))


func pending_mission_fleet() -> Fleet:
	return state.fleets[state.pending_mission["fleet"]]


## Picks the pending mission's map (MissionMaps). A place stays the same place: coming back to an
## anomaly or an outpost finds the same rooms, and so does loading a save. Every ship is its own.
func pending_mission_map_seed() -> int:
	var pm := state.pending_mission
	var where: String = pm.get("anomaly", pm.get("planet", ""))
	if pm.has("ship"):
		where = "%s/%d" % [pm["ship"], state.turn_number]
	return maxi(1, ("%d/%s/%s" % [state.seed_value, pending_mission_def()["id"], where]).hash())


## Tactical scenario for the pending mission (away team vs the mission's hostiles).
func pending_mission_scenario() -> Dictionary:
	var fleet := pending_mission_fleet()
	var mission := pending_mission_def()
	var faction := state.faction(fleet.owner)
	var squad := MissionFactory.squad_for(data, mission, mission_heroes(fleet), faction.get("species", ""))
	var scenario := MissionFactory.scenario(data, mission, squad, faction["team"],
			"%s away team" % fleet.name, faction["controller"], pending_mission_map_seed())
	scenario["teams"][0]["species"] = faction.get("species", "")
	return scenario


func decline_pending_mission() -> Array[Dictionary]:
	emit({"type": GalaxyEvents.MISSION_DECLINED, "anomaly": state.pending_mission.get("anomaly", ""),
			"fleet": state.pending_mission["fleet"]})
	state.pending_mission = {}
	return _flush()


func auto_resolve_pending_mission() -> Array[Dictionary]:
	var battle := BattleEngine.from_scenario(data, pending_mission_scenario(), next_battle_seed())
	AutoResolver.resolve(battle)
	return resolve_pending_mission(battle)


## Applies a finished mission battle: XP and level-ups, items, loyalty and
## traits from choices, injuries/captures/deaths. Success clears the anomaly;
## failure with captured heroes turns it into the follow-up rescue mission.
func resolve_pending_mission(battle: BattleEngine) -> Array[Dictionary]:
	var pm := state.pending_mission
	var anomaly: Dictionary = state.anomalies.get(pm.get("anomaly", ""), {})
	var fleet: Fleet = state.fleets[pm["fleet"]]
	var mission := pending_mission_def()
	var target := pending_mission_target()
	var faction_id := fleet.owner
	var success: bool = battle.state.winner == state.faction(faction_id)["team"]

	var xp := 0
	var loyalty := 0
	var items: Array[String] = []
	var new_traits: Array[String] = []
	var rewards: Array[Dictionary] = battle.state.rewards.duplicate()
	var loot_text := ""
	if success:
		rewards.append(mission.get("rewards", {}))
		# Random bonus loot on success (a weighted table, rolled from the campaign seed).
		if not mission.get("loot", []).is_empty():
			var roll := BattleEngine.roll_weighted(mission["loot"], state.rng)
			rewards.append(roll.get("rewards", {}))
			loot_text = roll.get("text", "")
	var gains := {"research": 0, "intel": 0}
	for k in DepositRules.stockpiled(data):
		gains[k] = 0
	for r in rewards:
		for k: String in gains:
			gains[k] += int(r.get(k, 0))
		xp += int(r.get("xp", 0))
		loyalty += int(r.get("loyalty", 0))
		for item_id: String in r.get("items", []):
			items.append(item_id)
		if r.has("trait") and r["trait"] not in new_traits:
			new_traits.append(r["trait"])

	var outcomes := {}
	var injury_turns := int(data.progression.get("injury_turns", 3))
	for u: BattleUnit in battle.state.units.values():
		if not u.ref.begins_with("hero:"):
			continue
		var hero: Hero = state.heroes[u.ref.trim_prefix("hero:")]
		hero.loyalty = clampi(hero.loyalty + loyalty, 0, 100)
		for t in new_traits:
			if t not in hero.traits:
				hero.traits.append(t)
		if u.alive:
			hero.status = Hero.ON_MISSION
			hero.busy_until = state.turn_number + int(mission.get("duration", 2))
			outcomes[hero.id] = "returned"
		elif state.permadeath:
			_kill(hero)
			outcomes[hero.id] = "killed"
		elif success or anomaly.is_empty():
			# (A failed hero operation's team is dragged out by the fleet: hurt, not captured.)
			hero.status = Hero.INJURED
			hero.busy_until = state.turn_number + injury_turns
			outcomes[hero.id] = "injured"
		else:
			_capture(hero)
			outcomes[hero.id] = "captured"
		if hero.status != Hero.DEAD:
			_grant_xp(hero, xp)

	for item_id in items:
		state.inventory[faction_id].append(item_id)
	var stock: Dictionary = state.resources[faction_id]
	var strategic := {}
	for k in DepositRules.stockpiled(data):
		stock[k] = int(stock.get(k, 0)) + int(gains[k])
		if int(gains[k]) != 0 and DepositRules.is_strategic(data, k):
			strategic[k] = int(gains[k])
	state.research[faction_id]["progress"] = int(state.research[faction_id]["progress"]) + gains["research"]
	var revealed := _reveal_enemy_planets(faction_id, gains["intel"])
	fleet.moves_left = 0

	var op_result := {}
	if pm.has("ship"):
		op_result = OperationRules.board(self, pm, fleet, success)
	elif target != null and success:
		op_result = OperationRules.succeed(self, mission, target, fleet)
	elif target != null:
		OperationRules.fail(self, mission, target, fleet)
	emit({"type": GalaxyEvents.MISSION_RESOLVED, "anomaly": anomaly.get("id", ""), "mission": mission["id"],
			"planet": target.id if target != null else "", "operation": op_result,
			"fleet": fleet.id, "success": success, "heroes": outcomes, "xp": xp, "items": items,
			"loyalty": loyalty, "traits": new_traits, "credits": gains["credits"], "alloys": gains["alloys"],
			"research": gains["research"], "strategic": strategic, "intel": revealed, "loot_text": loot_text})

	if anomaly.is_empty():
		pass  # a hero operation: no anomaly to clear
	elif success:
		if mission.get("rewards", {}).get("free_captives", false):
			for h in state.heroes_of(faction_id):
				if h.status == Hero.CAPTURED:
					var home := state.home_planet(faction_id)
					h.planet_id = home.id if home != null else ""
					h.status = Hero.INJURED
					h.busy_until = state.turn_number + injury_turns
					emit({"type": GalaxyEvents.HERO_FREED, "hero": h.id})
		state.anomalies.erase(anomaly["id"])
		emit({"type": GalaxyEvents.ANOMALY_REMOVED, "anomaly": anomaly["id"]})
	elif "captured" in outcomes.values() and mission.has("on_failure"):
		anomaly["mission"] = mission["on_failure"]["mission"]
		anomaly["name"] = mission["on_failure"].get("name", anomaly["name"])
		# Only the faction whose heroes are held there can mount the rescue.
		anomaly["faction"] = faction_id
		emit({"type": GalaxyEvents.ANOMALY_CHANGED, "anomaly": anomaly["id"], "mission": anomaly["mission"],
				"name": anomaly["name"]})
	state.pending_mission = {}
	return _flush()


# =============================================================================
# Mutation helpers
# =============================================================================

## Experience from outside a battle or mission (RenownRules).
func grant_xp(hero: Hero, amount: int) -> void:
	_grant_xp(hero, amount)


func _grant_xp(hero: Hero, amount: int) -> void:
	for level in HeroProgression.add_xp(hero, amount, data):
		emit({"type": GalaxyEvents.HERO_LEVELED, "hero": hero.id, "level": level,
				"skills": HeroProgression.skills_unlocked_at(hero, level, data)})


func _injure(hero: Hero) -> void:
	if hero.status == Hero.DEAD or hero.status == Hero.CAPTURED:
		return
	hero.status = Hero.INJURED
	hero.busy_until = state.turn_number + int(data.progression.get("injury_turns", 3))
	emit({"type": GalaxyEvents.HERO_INJURED, "hero": hero.id, "until": hero.busy_until})


func _release_command(hero: Hero) -> void:
	var fleet: Fleet = state.fleets.get(hero.fleet_id)
	if fleet != null and fleet.hero_id == hero.id:
		fleet.hero_id = ""
	hero.fleet_id = ""


func _capture(hero: Hero) -> void:
	_release_command(hero)
	hero.status = Hero.CAPTURED
	emit({"type": GalaxyEvents.HERO_CAPTURED, "hero": hero.id})


func _kill(hero: Hero) -> void:
	_release_command(hero)
	hero.status = Hero.DEAD
	emit({"type": GalaxyEvents.HERO_KILLED, "hero": hero.id})


func _do_assign(cmd: AssignHeroCommand) -> void:
	var hero: Hero = state.heroes[cmd.hero_id]
	var fleet: Fleet = state.fleets[cmd.fleet_id]
	hero.fleet_id = fleet.id
	hero.planet_id = ""
	fleet.hero_id = hero.id
	emit({"type": GalaxyEvents.HERO_ASSIGNED, "hero": hero.id, "fleet": fleet.id})


func _do_unassign(cmd: UnassignHeroCommand) -> void:
	var hero: Hero = state.heroes[cmd.hero_id]
	var planet := state.planet_at(state.fleets[hero.fleet_id].cell)
	_release_command(hero)
	hero.planet_id = planet.id
	emit({"type": GalaxyEvents.HERO_UNASSIGNED, "hero": hero.id, "planet": planet.id})


func _do_equip(cmd: EquipItemCommand) -> void:
	var hero: Hero = state.heroes[cmd.hero_id]
	var inv: Array = state.inventory[cmd.faction_id]
	var previous: String = hero.gear.get(cmd.slot, "")
	if not previous.is_empty():
		inv.append(previous)
	if cmd.item_id.is_empty():
		hero.gear.erase(cmd.slot)
	else:
		inv.erase(cmd.item_id)
		hero.gear[cmd.slot] = cmd.item_id
	emit({"type": GalaxyEvents.ITEM_EQUIPPED, "hero": hero.id, "slot": cmd.slot, "item": cmd.item_id,
			"previous": previous})

func emit(event: Dictionary) -> void:
	if HEX_EVENTS.has(event["type"]):
		hex_cache.clear()
	if StoryRules.enabled(self):
		StoryRules.note(self, event)
	_events.append(event)
	if RenownRules.enabled(self):
		RenownRules.witness(self, event)


func _do_move(cmd: MoveFleetCommand) -> void:
	var fleet: Fleet = state.fleets[cmd.fleet_id]
	var reach := reachable_for(fleet.id)
	if not reach.has(cmd.to) and gate_destinations(fleet.id).has(cmd.to):
		_do_jump(fleet, cmd.to)
		return
	if not reach.has(cmd.to):
		# Too far for one turn: a standing "go to" order; the fleet flies on at each turn start.
		fleet.order = {"action": "goto", "cell": [cmd.to.x, cmd.to.y]}
		emit({"type": GalaxyEvents.ORDER_SET, "fleet": fleet.id, "action": "goto", "cell": cmd.to})
		_advance_order(fleet)
		return
	var planned := Pathfinding.path_to(reach, cmd.to)
	var walked: Array[Vector2i] = [fleet.cell]
	var enemy: Fleet = null
	var defended: Planet = null
	var ambush := false
	var civil := fleet.is_civilian_only(data)
	for i in range(1, planned.size()):
		var next := planned[i]
		var occupant := state.fleet_at(next)
		if occupant != null and occupant.owner == fleet.owner and next == cmd.to \
				and (can_merge(fleet, occupant) if cmd.join else joins_unasked(fleet, occupant)):
			fleet.moves_left -= state.grid.move_cost(next)
			walked.append(next)
			emit({"type": GalaxyEvents.FLEET_MOVED, "fleet": fleet.id, "path": walked, "moves_left": fleet.moves_left})
			_merge(fleet, occupant)
			_try_invade(state.planet_at(occupant.cell), occupant)
			return
		var wiped := false
		if occupant != null and occupant.owner != fleet.owner:
			if state.at_war(fleet.owner, occupant.owner):
				if civil:
					if occupant.is_civilian_only(data):
						break  # two unarmed convoys just stop short of each other
					# Unarmed ships flew into a hidden warfleet.
					if walked.size() > 1:
						emit({"type": GalaxyEvents.FLEET_MOVED, "fleet": fleet.id, "path": walked, "moves_left": fleet.moves_left})
					_destroy_fleet(fleet, occupant.owner)
					return
				if occupant.is_civilian_only(data):
					# No battle: warships simply destroy an unescorted convoy and take its place.
					_destroy_fleet(occupant, fleet.owner)
					occupant = null
					wiped = true
				else:
					enemy = occupant
					ambush = next != cmd.to
					break
			else:
				break  # a fleet we're at peace with blocks the way
		if occupant != null and occupant != fleet and next == cmd.to:
			break  # own fleet it can't join, or wasn't asked to: stop short
		if is_defended_against(state.planet_at(next), fleet.owner):
			defended = state.planet_at(next)
			break
		fleet.moves_left -= state.grid.move_cost(next)
		fleet.cell = next
		walked.append(next)
		_reveal_around(fleet)
		var find := state.discovery_at(next)
		if not find.is_empty():
			# Report the move so far first, so the find happens where the fleet is.
			emit({"type": GalaxyEvents.FLEET_MOVED, "fleet": fleet.id, "path": walked.duplicate(), "moves_left": fleet.moves_left})
			walked = [next]
			_claim_discovery(fleet, find)
		if wiped or not state.pending_delve.is_empty():
			break
	while walked.size() > 1 and _shares_cell(fleet):
		walked.pop_back()  # stopped while flying past one of our own fleets: hold short of it
		fleet.cell = walked[walked.size() - 1]
	if walked.size() > 1:
		emit({"type": GalaxyEvents.FLEET_MOVED, "fleet": fleet.id, "path": walked, "moves_left": fleet.moves_left})
	_detect_contacts()
	_update_blockades()

	if enemy != null:
		fleet.moves_left = 0
		var battle := {"attacker": fleet.id, "defender": enemy.id, "cell": enemy.cell, "ambush": ambush}
		var home := state.planet_at(enemy.cell)
		if home != null and home.owner == enemy.owner:
			battle["planet"] = home.id  # the fleet fights alongside its system's defenses
		battle["support"] = SupportRules.fleets(self, enemy.cell, fleet.owner, enemy.owner, enemy.id).map(func(f: Fleet) -> String: return f.id)
		state.pending_battle = battle
		DiplomacyRules.change_opinion(state, enemy.owner, fleet.owner, DiplomacyRules.ATTACKED_OPINION)
		emit({"type": GalaxyEvents.BATTLE_TRIGGERED, "attacker": fleet.id, "defender": enemy.id,
				"cell": enemy.cell, "ambush": ambush})
		return
	if defended != null:
		fleet.moves_left = 0
		state.pending_battle = {"attacker": fleet.id, "defender": "", "planet": defended.id,
				"cell": defended.cell, "ambush": false,
				"support": SupportRules.fleets(self, defended.cell, fleet.owner, defended.owner).map(func(f: Fleet) -> String: return f.id)}
		DiplomacyRules.change_opinion(state, defended.owner, fleet.owner, DiplomacyRules.ATTACKED_OPINION)
		emit({"type": GalaxyEvents.BATTLE_TRIGGERED, "attacker": fleet.id, "defender": "", "planet": defended.id,
				"cell": defended.cell, "ambush": false})
		return

	# Entering a system never claims it. At an enemy system whose guns are already silenced
	# (a blockade of ours, or nothing left to fight) the fleet may land troops.
	var planet := state.planet_at(fleet.cell)
	if planet != null and not civil and state.at_war(fleet.owner, planet.owner) and planet.blockade != fleet.owner:
		_conquer(planet, fleet)  # nothing defends it at all
	else:
		_try_invade(planet, fleet)

	# Ending a move on an anomaly offers its mission (if the fleet can field an away team).
	var anomaly := state.anomaly_at(fleet.cell)
	if not anomaly.is_empty() and fleet.cell == cmd.to and not state.is_over \
			and anomaly.get("faction", "") in ["", fleet.owner]:
		var mission: Dictionary = data.missions[anomaly["mission"]]
		if not mission_heroes(fleet).is_empty() or not mission.get("requires_hero", true):
			state.pending_mission = {"anomaly": anomaly["id"], "fleet": fleet.id}
			emit({"type": GalaxyEvents.MISSION_OFFERED, "anomaly": anomaly["id"], "fleet": fleet.id,
					"mission": anomaly["mission"]})


func _shares_cell(fleet: Fleet) -> bool:
	for f: Fleet in state.fleets.values():
		if f != fleet and f.cell == fleet.cell and not f.in_transit():
			return true
	return false


## Removes a fleet and everything on it (no battle): an unescorted convoy caught by warships.
func _destroy_fleet(fleet: Fleet, by_faction: String) -> void:
	var hero := state.commander_of(fleet)
	if hero != null:
		_release_command(hero)
	state.fleets.erase(fleet.id)
	emit({"type": GalaxyEvents.FLEET_DESTROYED, "fleet": fleet.id, "owner": fleet.owner, "name": fleet.name, "by": by_faction})
	DiplomacyRules.change_opinion(state, fleet.owner, by_faction, DiplomacyRules.ATTACKED_OPINION)
	_check_eliminations()


## `fleet` joins `into` (which keeps its name and position) and disappears.
func _merge(fleet: Fleet, into: Fleet) -> void:
	for ship in fleet.ships:
		into.add_ship(data, ship)
	into.moves_left = mini(into.moves_left, fleet.moves_left)
	if into.hero_id.is_empty() and not fleet.hero_id.is_empty():
		into.hero_id = fleet.hero_id
		state.heroes[fleet.hero_id].fleet_id = into.id
	state.fleets.erase(fleet.id)
	var joined := fleet.name
	fleet.ships = []
	FleetNames.hand_on(self, fleet, into)
	emit({"type": GalaxyEvents.FLEETS_MERGED, "fleet": fleet.id, "into": into.id, "name": joined,
			"into_name": into.name})


## Intel: charts the surroundings of up to `count` enemy planets the faction
## hasn't explored yet (nearest first). Returns the planet names.
func _reveal_enemy_planets(faction_id: String, count: int) -> Array[String]:
	var names: Array[String] = []
	if count <= 0:
		return names
	var explored: Dictionary = state.explored[faction_id]
	var home := state.home_planet(faction_id)
	var targets: Array[Planet] = []
	for p: Planet in state.planets.values():
		if not p.owner.is_empty() and p.owner != faction_id and not explored.has(p.cell):
			targets.append(p)
	if home != null:
		targets.sort_custom(func(a: Planet, b: Planet) -> bool:
			return state.grid.distance(home.cell, a.cell) < state.grid.distance(home.cell, b.cell))
	for p in targets.slice(0, count):
		for c in state.grid.cells_within(p.cell, 2):
			explored[c] = true
		names.append(p.name)
	return names


## Hands a faction rewards: credits, alloys and the strategic resources, "research" (progress on the
## current project), "ship" (joins the fleet if there's room, else becomes alloys), "item", "intel"
## (charts a radius round `cell`), "xp" (the fleet's commander), "damage" (fraction of every ship's
## hull). `rewards` is edited to what was really given.
func _grant(faction: String, rewards: Dictionary, fleet: Fleet, cell: Vector2i) -> void:
	var stock: Dictionary = state.resources[faction]
	for k in DepositRules.stockpiled(data):
		if rewards.has(k):
			stock[k] = int(stock.get(k, 0)) + int(rewards[k])
	if rewards.has("research"):
		var r: Dictionary = state.research[faction]
		r["progress"] = int(r["progress"]) + int(rewards["research"])
	if rewards.has("ship"):
		var unit_def: Dictionary = data.units[rewards["ship"]]
		if fleet != null and fleet.ships.size() < EmpireRules.MAX_FLEET_SIZE:
			fleet.ships.append({"uid": state.make_uid("ship"), "unit": rewards["ship"],
					"name": "%s %d" % [unit_def.get("name", rewards["ship"]), state.next_uid],
					"hull": int(unit_def["stats"]["max_hull"])})
		else:
			rewards.erase("ship")
			rewards["alloys"] = int(rewards.get("alloys", 0)) + 40
			stock["alloys"] = int(stock["alloys"]) + 40
	if rewards.has("item"):
		state.inventory[faction].append(rewards["item"])
	if rewards.has("intel"):
		var explored: Dictionary = state.explored[faction]
		for c in state.grid.cells_within(cell, int(rewards["intel"])):
			explored[c] = true
	if rewards.has("xp"):
		var commander := state.commander_of(fleet) if fleet != null else null
		if commander != null:
			_grant_xp(commander, int(rewards["xp"]))
		else:
			rewards.erase("xp")
	if rewards.has("damage") and fleet != null:
		for ship in fleet.ships:
			ship["hull"] = maxi(1, int(ship["hull"]) - ceili(int(ship["hull"]) * float(rewards["damage"])))


## The first fleet into a discovery rolls on its outcome table and gets the rewards (_grant), plus
## "ambush" (hostiles beside the fleet) and "event" (a find that asks for a decision).
func _claim_discovery(fleet: Fleet, find: Dictionary) -> void:
	if DelveRules.is_delve(self, find):
		if DelveRules.can_enter(self, fleet):
			DelveRules.start(self, fleet, find)
		return  # nobody else dares: it stays where it is
	state.discoveries.erase(find["id"])
	var def: Dictionary = data.discoveries.get(find["kind"], {})
	var outcomes: Array = def.get("outcomes", [])
	var total := 0
	for o: Dictionary in outcomes:
		total += int(o.get("weight", 1))
	var roll := state.rng.randi_range(1, maxi(total, 1))
	var outcome: Dictionary = outcomes[0] if not outcomes.is_empty() else {}
	for o: Dictionary in outcomes:
		roll -= int(o.get("weight", 1))
		if roll <= 0:
			outcome = o
			break
	var rewards: Dictionary = outcome.get("rewards", {}).duplicate()
	var faction := fleet.owner
	var luck := EmpireRules.modifier(self, faction, "find_value")
	if luck > 0.0:
		for k: String in rewards:
			if (data.resources.has(k) or k in ["research", "xp"]) and float(rewards[k]) > 0.0:
				rewards[k] = roundi(float(rewards[k]) * (1.0 + luck))
	_grant(faction, rewards, fleet, find["cell"])
	if rewards.has("ambush"):
		# Uh oh: it was bait, or something was sleeping in there. Hostiles appear right beside the fleet.
		var spec: Dictionary = rewards["ambush"] if rewards["ambush"] is Dictionary else {}
		var said := EventRules.spawn_raiders(self, faction, int(spec.get("count", 1)), "", spec.get("faction", ""), fleet.cell)
		if said.is_empty():
			rewards.erase("ambush")
	if rewards.has("event") and state.pending_event.is_empty() and data.events.has(rewards["event"]) \
			and state.faction(faction).get("role", "major") == "major":
		# A find that asks for a decision: its own event, about the nearest system of ours.
		var near := ""
		var best := 1 << 30
		for p in state.planets_of(faction):
			var d := state.grid.distance(p.cell, fleet.cell)
			if d < best:
				best = d
				near = p.id
		state.pending_event = {"faction": faction, "event": rewards["event"], "turn": state.turn_number, "planet": near}
		emit({"type": GalaxyEvents.EVENT_OFFERED, "faction": faction, "event": rewards["event"], "planet": near})
	emit({"type": GalaxyEvents.DISCOVERY_FOUND, "discovery": find["id"], "kind": find["kind"],
			"name": def.get("name", find["kind"]), "fleet": fleet.id, "faction": faction,
			"text": outcome.get("text", ""), "rewards": rewards})


func _do_split(cmd: SplitFleetCommand) -> void:
	var fleet: Fleet = state.fleets[cmd.fleet_id]
	var detached := Fleet.new()
	detached.id = state.make_uid("fleet")
	detached.owner = fleet.owner
	detached.cell = cmd.to
	detached.moves_left = fleet.moves_left - state.grid.move_cost(cmd.to)
	var names: Array[String] = []
	for ship in fleet.ships.duplicate():
		if ship["uid"] in cmd.ship_uids:
			var n := int(cmd.counts.get(ship["uid"], Fleet.count_of(ship)))
			if n < Fleet.count_of(ship):
				# Part of a stack: whole ships leave, the damaged top one stays behind.
				ship["count"] = Fleet.count_of(ship) - n
				detached.ships.append({"uid": state.make_uid("ship"), "unit": ship["unit"], "name": ship["name"],
						"hull": int(data.units[ship["unit"]]["stats"]["max_hull"]), "count": n})
				names.append("%d %s" % [n, ship["name"]])
			else:
				fleet.ships.erase(ship)
				detached.ships.append(ship)
				names.append(ship["name"])
	state.fleets[detached.id] = detached
	FleetNames.hand_on(self, fleet, detached)
	emit({"type": GalaxyEvents.FLEET_SPLIT, "fleet": fleet.id, "new_fleet": detached.id, "ships": names})
	emit({"type": GalaxyEvents.FLEET_MOVED, "fleet": detached.id, "path": [fleet.cell, cmd.to] as Array[Vector2i],
			"moves_left": detached.moves_left})
	_reveal_around(detached)
	var find := state.discovery_at(detached.cell)
	if not find.is_empty():
		_claim_discovery(detached, find)


## A fleet has beaten (or found no) defense at a system of someone it is at war with. Barbarians
## plunder. A system with no colony (an outpost), or a barbarian den, falls at once. A colony
## needs landing troops: a Troop Transport in the fleet is consumed and the system changes hands;
## without one the fleet blockades the system for as long as it stays.
func _conquer(planet: Planet, fleet: Fleet) -> void:
	if fleet.cell != planet.cell:
		emit({"type": GalaxyEvents.FLEET_MOVED, "fleet": fleet.id, "path": [fleet.cell, planet.cell] as Array[Vector2i],
				"moves_left": fleet.moves_left})
		fleet.cell = planet.cell
	var previous_role: String = state.faction(planet.owner).get("role", "major")
	if state.faction(fleet.owner).get("role", "") == "barbarian" or previous_role == "barbarian" \
			or planet.colonies().is_empty():
		_capture_planet(planet, fleet)
		return
	planet.blockade = fleet.owner  # the garrison is beaten; the colony itself holds out
	if not _try_invade(planet, fleet):
		emit({"type": GalaxyEvents.BLOCKADE_STARTED, "planet": planet.id, "faction": fleet.owner, "owner": planet.owner,
				"fleet": fleet.id})


## Lands troops if the fleet sits at an enemy colony its own blockade has silenced and carries a
## Troop Transport (one is used up). Returns whether the system fell.
func _try_invade(planet: Planet, fleet: Fleet) -> bool:
	if planet == null or planet.blockade != fleet.owner or planet.cell != fleet.cell \
			or not state.at_war(fleet.owner, planet.owner) or fleet.is_civilian_only(data):
		return false
	for ship in fleet.ships:
		if Fleet.role_of(data, ship["unit"]) == "transport":
			fleet.ships.erase(ship)
			emit({"type": GalaxyEvents.SYSTEM_INVADED, "planet": planet.id, "faction": fleet.owner,
					"previous_owner": planet.owner, "fleet": fleet.id, "ship": ship["name"]})
			_capture_planet(planet, fleet)
			return true
	return false


## Blockades last only while the blockader's warfleet stays in the system and the war goes on.
func _update_blockades() -> void:
	for planet: Planet in state.planets.values():
		if planet.blockade.is_empty():
			continue
		var holder := state.fleet_at(planet.cell)
		var holds := holder != null and holder.owner == planet.blockade and not holder.is_civilian_only(data) \
				and state.at_war(planet.blockade, planet.owner)
		if not holds:
			emit({"type": GalaxyEvents.BLOCKADE_LIFTED, "planet": planet.id, "faction": planet.blockade})
			planet.blockade = ""


func _capture_planet(planet: Planet, fleet: Fleet) -> void:
	var previous := planet.owner
	if state.faction(fleet.owner).get("role", "") == "barbarian":
		if not previous.is_empty():
			_plunder(planet, fleet)
		return  # nothing to take from an unclaimed system
	var loot: Dictionary = state.faction(previous).get("barbarian", {}).get("den_loot", {}).duplicate() if not previous.is_empty() else {}
	if not loot.is_empty() and state.faction(previous).get("barbarian", {}).get("hoard", false):
		# Their stolen goods are stored at their bases: this one's share comes back with it.
		var bases := state.planets_of(previous).size()
		var hoard: Dictionary = state.resources[previous]
		for k in DepositRules.stockpiled(data):
			var share := int(hoard.get(k, 0)) / maxi(bases, 1)
			if share > 0:
				hoard[k] = int(hoard[k]) - share
				loot[k] = int(loot.get(k, 0)) + share
	if not loot.is_empty() or state.faction(previous).get("role", "") == "barbarian":
		var stock: Dictionary = state.resources[fleet.owner]
		for k in DepositRules.stockpiled(data):
			if loot.has(k):
				stock[k] = int(stock.get(k, 0)) + int(loot[k])
		emit({"type": GalaxyEvents.DEN_CLEARED, "planet": planet.id, "faction": fleet.owner, "loot": loot,
				"previous_owner": previous})
	planet.owner = fleet.owner
	planet.queue = {}
	planet.backlog.clear()
	planet.blockade = ""
	_lose_civilians(planet, fleet.owner)
	if not previous.is_empty():
		_lose_population(planet, float(data.economy.get("growth", {}).get("capture_pop_loss", 0.25)), 0)
	_evacuate_heroes(planet, previous)
	DiplomacyRules.change_opinion(state, previous, fleet.owner, DiplomacyRules.PLANET_TAKEN_OPINION)
	emit({"type": GalaxyEvents.PLANET_CAPTURED, "planet": planet.id, "faction": fleet.owner,
			"previous_owner": previous, "fleet": fleet.id})
	_update_explored()
	_check_eliminations()


## Civilian ships deployed in a system that changes hands are lost unless they belong to the new owner.
func _lose_civilians(planet: Planet, new_owner: String) -> void:
	var lost: Dictionary = {}
	for c in planet.civilians.duplicate():
		if c["owner"] == new_owner:
			continue
		planet.civilians.erase(c)
		if not lost.has(c["owner"]):
			lost[c["owner"]] = []
		lost[c["owner"]].append(c["name"])
		if not c["job"].is_empty():
			pass  # the job's cost is gone with the ship
	for faction_id: String in lost:
		emit({"type": GalaxyEvents.CIVILIANS_LOST, "planet": planet.id, "faction": faction_id, "ships": lost[faction_id]})


## Conquest and plunder cost population: each colony loses `fraction` of its
## people (rounded up) plus `flat`, never dropping below 1, and its growth restarts.
func _lose_population(planet: Planet, fraction: float, flat: int) -> void:
	for b in planet.colonies():
		var current := EmpireRules.pop(b)
		b["pop"] = maxi(current - ceili(current * fraction) - flat, 1)
		b["growth"] = 0.0


## Heroes waiting at a system its owner just lost fall back to the owner's
## first remaining planet (with none left they stay put, ready for a recapture).
func _evacuate_heroes(planet: Planet, previous: String) -> void:
	var home := state.home_planet(previous) if not previous.is_empty() else null
	if home == null:
		return
	for h in state.heroes_of(previous):
		if h.planet_id == planet.id:
			h.planet_id = home.id


func _begin_faction_turn() -> void:
	var faction_id := current_faction_id()
	if not state.alliances.is_empty():
		_check_eliminations()  # an alliance may have just grown old enough to win together
	_update_blockades()
	BorderRules.update(self, faction_id)
	_run_economy(faction_id)
	_launch_waiting(faction_id)
	_barbarian_spawns(faction_id)
	var in_debt := int(state.resources[faction_id].get("credits", 0)) < 0
	var academy_xp := EmpireRules.hero_xp_per_turn(self, faction_id)
	if academy_xp > 0:
		for h in state.heroes_of(faction_id):
			if h.is_ready() and not h.fleet_id.is_empty():
				_grant_xp(h, academy_xp)
	for h in state.heroes_of(faction_id):
		if (h.status == Hero.ON_MISSION or h.status == Hero.INJURED) and state.turn_number >= h.busy_until:
			h.status = Hero.READY
			emit({"type": GalaxyEvents.HERO_RETURNED, "hero": h.id})
	var field_repair := EmpireRules.modifier(self, faction_id, "field_repair")
	_arrive_fleets(faction_id)
	WarbandRules.update(self, faction_id)
	for id: String in state.aid.keys():
		var task: Dictionary = state.aid[id]
		if task.has("warband") and state.fleets.has(id) and not state.at_war(state.fleets[id].owner, task["for"]):
			continue  # WarbandRules sends them home when it is over
		if not state.fleets.has(id) or state.turn_number > int(task["until"]) or state.at_war(state.fleets[id].owner, task["for"]):
			state.aid.erase(id)
	for fleet in state.fleets_of(faction_id):
		fleet.moves_left = fleet_speed(fleet) if not fleet.in_transit() else 0
		var planet := state.planet_at(fleet.cell)
		var at_home := planet != null and planet.owner == faction_id and not planet.is_blockaded()
		var rate := REPAIR_RATE if at_home else field_repair
		if rate > 0.0 and not in_debt:
			var repaired := 0
			for ship in fleet.ships:
				var max_hull := int(data.units[ship["unit"]]["stats"]["max_hull"])
				var amount := mini(max_hull - int(ship["hull"]), ceili(max_hull * rate))
				ship["hull"] = int(ship["hull"]) + amount
				repaired += amount
			if repaired > 0:
				emit({"type": GalaxyEvents.FLEET_REPAIRED, "fleet": fleet.id, "amount": repaired,
						"planet": planet.id if at_home else ""})
	_update_explored()
	emit({"type": GalaxyEvents.TURN_STARTED, "turn": state.turn_number, "faction": faction_id})
	TraderRules.run(self, faction_id)  # a trading power's freighters come and go
	# Civilian ships on standing orders travel on and set to work.
	for fleet in state.fleets_of(faction_id):
		if not fleet.order.is_empty() and state.fleets.has(fleet.id):
			_advance_order(fleet)
	if not state.is_over:
		var offered := EventRules.roll(self, faction_id)
		if not offered.is_empty():
			state.pending_event = offered
			emit({"type": GalaxyEvents.EVENT_OFFERED, "faction": faction_id, "event": offered["event"],
					"planet": offered["planet"]})


func _end_faction_turn() -> void:
	emit({"type": GalaxyEvents.TURN_ENDED, "turn": state.turn_number, "faction": current_faction_id()})
	for i in state.factions.size():
		state.current_faction_index = (state.current_faction_index + 1) % state.factions.size()
		if state.current_faction_index == 0:
			state.turn_number += 1
		if current_faction_id() not in state.eliminated:
			break
	if state.turn_number > state.max_turns:
		if VictoryRules.enabled(self, "score"):
			_finish(VictoryRules.score_leader(self), "score")
		else:
			_finish("", "max_turns")
		return
	_begin_faction_turn()


## Income, research and production at the start of a faction's turn.
func _run_economy(faction_id: String) -> void:
	var gained := EmpireRules.income(self, faction_id)
	var stock: Dictionary = state.resources[faction_id]
	for k in DepositRules.stockpiled(data):
		stock[k] = int(stock.get(k, 0)) + int(gained.get(k, 0))
	emit({"type": GalaxyEvents.INCOME, "faction": faction_id, "income": gained})
	if int(stock["credits"]) < 0:
		_budget_crisis(faction_id)

	# Research points flow into the current tech; unspent points carry over. However many are banked, a
	# tech takes at least its era's "min_turns".
	var r: Dictionary = state.research[faction_id]
	r["progress"] = int(r["progress"]) + int(gained["research"])
	var current: String = r["current"]
	if r.has("turns"):
		r["turns"] = int(r["turns"]) + 1
	var needs := ResearchRules.resource_cost(self, current) if not current.is_empty() else {}
	var done := ResearchRules.is_done(self, faction_id)
	if done and not EmpireRules.can_afford(self, faction_id, needs):
		# A tech with "cost_resources" (Hyperdrive burns exotic matter) completes only once they are in
		# store; points keep banking meanwhile. Reported the turn it first stalls.
		if not r.get("waiting", false):
			r["waiting"] = true
			emit({"type": GalaxyEvents.RESEARCH_WAITING, "faction": faction_id, "tech": current,
					"reason": EmpireRules.afford_error(self, faction_id, needs)})
	elif done:
		EmpireRules.pay(self, faction_id, needs)
		r["progress"] = int(r["progress"]) - ResearchRules.cost(self, current, faction_id)
		r.erase("waiting")
		r["known"].append(current)
		r["current"] = ""
		emit({"type": GalaxyEvents.TECH_RESEARCHED, "faction": faction_id, "tech": current})
		# Tech victory ({"victory": {"tech": id}}): the first major power to research it wins.
		if current == VictoryRules.tech_goal(self) and state.faction(faction_id).get("role", "major") == "major" \
				and not state.is_over:
			_finish(faction_id, VictoryRules.tech_reason(self))

	_tick_jobs(faction_id)
	for planet in state.planets_of(faction_id):
		if planet.is_blockaded():
			continue
		if planet.queue.is_empty():
			_start_next(planet, faction_id)  # a waiting order the treasury can now pay for
			continue
		planet.queue["progress"] = mini(int(planet.queue["progress"]) + 1, int(planet.queue["turns"]))
		if planet.queue["progress"] < planet.queue["turns"]:
			continue
		if planet.queue["kind"] == "building":
			planet.add_building(planet.queue.get("body", ""), planet.queue["item"])
			emit({"type": GalaxyEvents.BUILDING_COMPLETED, "planet": planet.id, "building": planet.queue["item"],
					"body": planet.queue.get("body", "")})
			planet.queue = {}
		elif planet.queue["kind"] == ModuleRules.KIND:
			var order := planet.queue
			planet.queue = {}
			if ModuleRules.cell_error(self, planet, ModuleRules.cell_of(order["body"])).is_empty():
				ModuleRules.finish(self, planet, order["item"], order["body"])
		elif planet.queue["kind"] == "megaproject":
			_complete_megaproject(planet, faction_id)
		elif _launch_ship(planet, planet.queue["item"]):
			planet.queue = {}
		# else: no room to launch (orbit full); it waits, finished, for next turn
		if planet.queue.is_empty():
			_start_next(planet, faction_id)

	# Colonies grow (not while the treasury is in debt).
	if int(stock["credits"]) >= 0:
		_grow_colonies(faction_id)

	# Temporary modifiers wear off.
	var active: Array = state.modifiers.get(faction_id, [])
	for i in range(active.size() - 1, -1, -1):
		active[i]["turns"] = int(active[i]["turns"]) - 1
		if int(active[i]["turns"]) <= 0:
			emit({"type": GalaxyEvents.MODIFIER_EXPIRED, "faction": faction_id, "modifier": active[i]["id"],
					"name": active[i]["name"]})
			active.remove_at(i)

	# Time at peace slowly builds trust, except between crowded neighbours (BorderRules.friction).
	for f in state.factions:
		if f["id"] != faction_id and not state.is_eliminated(f["id"]) and not state.at_war(faction_id, f["id"]):
			var cap := int(DiplomacyRules.temper(state, faction_id, "drift_cap", 100))
			var now := state.opinion(faction_id, f["id"])
			var drift := clampi(cap - now, 0, int(DiplomacyRules.temper(state, faction_id, "drift", DiplomacyRules.PEACE_DRIFT)))
			var rub := BorderRules.friction(self, faction_id, f["id"])
			if rub > 0:
				drift = -rub
			drift += int(EmpireRules.modifier(self, faction_id, "opinion_drift"))
			if DiplomacyRules.allied(state, faction_id, f["id"]):
				drift += DiplomacyRules.ALLY_DRIFT
			DiplomacyRules.change_opinion(state, faction_id, f["id"], drift)


## Population growth for a faction's colonies at the start of its turn.
func _grow_colonies(faction_id: String) -> void:
	for planet in state.planets_of(faction_id):
		if planet.is_blockaded():
			continue  # no growth under blockade
		for b in planet.colonies():
			var rate := EmpireRules.growth_rate(self, b, faction_id, planet)
			if rate <= 0.0:
				b["growth"] = 0.0
				continue
			b["growth"] = float(b.get("growth", 0.0)) + rate
			var cost := EmpireRules.growth_cost(self, EmpireRules.pop(b))
			if float(b["growth"]) >= cost:
				b["growth"] = float(b["growth"]) - cost
				var slots_before := EmpireRules.colony_slots(self, b, faction_id)
				b["pop"] = EmpireRules.pop(b) + 1
				# Growth can open a building slot: say so (the player otherwise has to keep checking).
				var new_slot := EmpireRules.colony_slots(self, b, faction_id) > slots_before
				emit({"type": GalaxyEvents.POP_GREW, "planet": planet.id, "body": b["id"], "pop": b["pop"], "new_slot": new_slot})


## Upkeep pushed the treasury below zero: colonies stop growing, fleets stop
## repairing and every ship loses a slice of hull until the books balance.
func _budget_crisis(faction_id: String) -> void:
	var loss := float(data.economy.get("debt", {}).get("hull_loss", 0.05))
	for fleet in state.fleets_of(faction_id):
		for ship in fleet.ships:
			var max_hull := int(data.units[ship["unit"]]["stats"]["max_hull"])
			ship["hull"] = maxi(1, int(ship["hull"]) - ceili(max_hull * loss))
	emit({"type": GalaxyEvents.BUDGET_CRISIS, "faction": faction_id, "credits": state.resources[faction_id]["credits"]})


## A megaproject's build finished: it stands in the system for good (and passes
## to whoever captures it). The great ones end the game.
func _complete_megaproject(planet: Planet, faction_id: String) -> void:
	var mp_id: String = planet.queue["item"]
	planet.queue = {}
	if mp_id not in planet.megaprojects:
		planet.megaprojects.append(mp_id)
	emit({"type": GalaxyEvents.MEGAPROJECT_COMPLETED, "planet": planet.id, "megaproject": mp_id, "faction": faction_id})
	var kind: String = data.megaprojects[mp_id].get("victory", "")
	if kind == "science" and VictoryRules.enabled(self, "science") and not state.is_over:
		_finish(faction_id, "science")


## Applies the faction's answer to the pending galactic event.
func _do_resolve_event(cmd: ResolveEventCommand) -> void:
	var pending := state.pending_event
	var def: Dictionary = data.events[pending["event"]]
	var result := EventRules.apply(self, cmd.faction_id, pending, cmd.choice)
	state.pending_event = {}
	emit({"type": GalaxyEvents.EVENT_RESOLVED, "faction": cmd.faction_id, "event": pending["event"],
			"choice": cmd.choice, "label": def["choices"][cmd.choice]["label"], "success": result["success"],
			"text": result["text"], "lines": result["lines"], "planet": pending.get("planet", "")})


## Barbarians don't hold what they take: they strip a system (credits from
## its owner, one building wrecked, a pop lost, the build queue lost) and move on. The system
## stays with its owner, unless nothing is left standing (an outpost whose only development
## was wrecked becomes unclaimed again).
##
## A barbarian with a "plunder" spec raids Planetarion-style instead:
##   {"credits": n (most stolen, default 40), "strategic_share": 0..1 of each strategic stockpile
##    (at least 1 while there is any), "strategic_max": n per resource, "offline_turns": n}
## Credits and strategic resources go into the raiders' hoard; the raided development is knocked
## offline for "offline_turns" turns (no yields, no extraction). Only a development raided again
## while still offline is wrecked. Colonies lose a pop and their build queue, no buildings.
func _plunder(planet: Planet, fleet: Fleet, spec_override: Dictionary = {}) -> void:
	var previous := planet.owner
	var spec: Dictionary = spec_override if not spec_override.is_empty() \
			else state.faction(fleet.owner).get("barbarian", {}).get("plunder", {})
	var stolen := 0
	var taken := {}
	if not previous.is_empty():
		var stock: Dictionary = state.resources[previous]
		var hoard: Dictionary = state.resources[fleet.owner]
		stolen = mini(maxi(int(stock.get("credits", 0)), 0), int(spec.get("credits", 40)))
		stock["credits"] = int(stock["credits"]) - stolen
		hoard["credits"] = int(hoard.get("credits", 0)) + stolen
		var share := float(spec.get("strategic_share", 0.0))
		if share > 0.0:
			for k in DepositRules.strategic(data):
				var have := int(stock.get(k, 0))
				if have <= 0:
					continue
				var n := mini(maxi(ceili(have * share), 1), int(spec.get("strategic_max", have)))
				stock[k] = have - n
				hoard[k] = int(hoard.get(k, 0)) + n
				taken[k] = n
	var wrecked := ""
	var offline := 0
	if spec.is_empty():
		for b_id: String in planet.buildings:
			if b_id != "colony":
				wrecked = b_id
	else:
		for b in planet.bodies:
			if b["buildings"].is_empty() or "colony" in b["buildings"]:
				continue
			if EmpireRules.is_offline(self, b):
				wrecked = b["buildings"].pop_back()  # hit again while down: wrecked for good (on this body)
				b.erase("offline_until")
			else:
				offline = int(spec.get("offline_turns", 3))
				b["offline_until"] = state.turn_number + offline
			break
	if spec.is_empty() and not wrecked.is_empty():
		planet.remove_building(wrecked)
	planet.queue = {}
	var razed := planet.buildings.is_empty()
	if razed:
		planet.owner = ""
		planet.blockade = ""
	_lose_population(planet, 0.0, int(data.economy.get("growth", {}).get("plunder_pop_loss", 1)))
	if razed:
		_evacuate_heroes(planet, previous)
	DiplomacyRules.change_opinion(state, previous, fleet.owner, DiplomacyRules.PLANET_TAKEN_OPINION)
	emit({"type": GalaxyEvents.SYSTEM_PLUNDERED, "planet": planet.id, "faction": fleet.owner, "previous_owner": previous,
			"credits": stolen, "stolen": taken, "building": wrecked, "offline": offline, "razed": razed})
	WarbandRules.sack(self, planet, fleet)
	_update_explored()
	_check_eliminations()


## Barbarian dens (systems a barbarian faction holds) launch a new raider
## fleet every `spawn_every` turns (from turn `first_spawn`) while the faction
## has fewer than `max_fleets` fleets.
func _barbarian_spawns(faction_id: String) -> void:
	var f := state.faction(faction_id)
	var spec: Dictionary = f.get("barbarian", {})
	if f.get("role", "") != "barbarian" or spec.is_empty():
		return
	var every := int(spec.get("spawn_every", 4))
	# "first_spawn": a grace period before the first new wave, so the opening isn't one raid after another.
	if state.turn_number % every != 0 or state.turn_number < int(spec.get("first_spawn", 0)):
		return
	for den in state.planets_of(faction_id):
		if state.fleets_of(faction_id).size() >= int(spec.get("max_fleets", 4)):
			return
		if state.fleet_at(den.cell) != null:
			continue
		var fleet := Fleet.new()
		fleet.id = state.make_uid("fleet")
		fleet.owner = faction_id
		fleet.cell = den.cell
		var label: String = spec.get("fleet_name", "%s Raiders" % den.name)
		fleet.name = "%s %d" % [label, state.next_uid]
		for unit_id: String in spec.get("fleet", ["interceptor", "interceptor"]):
			var def: Dictionary = data.units[unit_id]
			fleet.ships.append({"uid": state.make_uid("ship"), "unit": unit_id,
					"name": "%s %d" % [def.get("name", unit_id), state.next_uid], "hull": int(def["stats"]["max_hull"])})
		fleet.moves_left = 0
		state.fleets[fleet.id] = fleet
		emit({"type": GalaxyEvents.FLEET_CREATED, "fleet": fleet.id, "planet": den.id})


## A finished ship goes out on the map. A civilian ship is a unit of its own on a free hex beside the
## world (it waits in dock while raiders are near); a warship joins the warfleet in orbit, or forms one.
func _launch_ship(planet: Planet, unit_id: String) -> bool:
	if Fleet.is_civilian_unit(data, unit_id):
		var ship := {"uid": state.make_uid("ship"), "unit": unit_id, "name": FleetNames.ship(self, planet.owner, unit_id),
				"hull": int(data.units[unit_id]["stats"]["max_hull"]), "owner": planet.owner, "loc": "", "job": {}}
		planet.civilians.append(ship)
		var out: Fleet = _launch_civilian(planet, ship, true) if _safe_to_launch(planet, planet.owner) else null
		emit({"type": GalaxyEvents.SHIP_COMPLETED, "planet": planet.id, "unit": unit_id, "fleet": out.id if out != null else "",
				"ship": ship["name"], "uid": ship["uid"], "deployed": out == null})
		return true
	var fleet := state.fleet_at(planet.cell)
	var berth: Variant = planet.cell
	if fleet != null and fleet.owner == planet.owner and fleet.is_civilian_only(data):
		fleet = null  # it doesn't join a freighter that happens to be parked there
		berth = _berth_beside(planet, planet.owner)
		if berth == null:
			return false
	if fleet != null and (fleet.owner != planet.owner or not fleet.can_take(data, unit_id)):
		return false
	var unit_def: Dictionary = data.units[unit_id]
	if fleet == null:
		fleet = Fleet.new()
		fleet.id = state.make_uid("fleet")
		fleet.owner = planet.owner
		fleet.cell = berth
		fleet.name = FleetNames.fresh(self, fleet)
		state.fleets[fleet.id] = fleet
		emit({"type": GalaxyEvents.FLEET_CREATED, "fleet": fleet.id, "planet": planet.id})
	var ship_names: Array = data.species.get(state.faction(planet.owner).get("species", ""), {}).get("names", {}).get("ship_names", [])
	var ship_label: String = unit_def.get("name", unit_id)
	if not ship_names.is_empty():
		ship_label = ship_names[state.next_uid % ship_names.size()]
	var ship := {"uid": state.make_uid("ship"), "unit": unit_id,
			"name": "%s %d" % [ship_label, state.next_uid],
			"hull": int(unit_def["stats"]["max_hull"])}
	fleet.add_ship(data, ship)  # joins the stack of its class in orbit, if there is one
	emit({"type": GalaxyEvents.SHIP_COMPLETED, "planet": planet.id, "unit": unit_id, "fleet": fleet.id,
			"ship": ship["name"]})
	return true


func _do_queue(cmd: QueueBuildCommand) -> void:
	var planet: Planet = state.planets[cmd.planet_id]
	var entry := {"kind": cmd.kind, "item": cmd.item_id, "body": cmd.body_id, "count": cmd.count, "repeat": cmd.repeat}
	if not planet.queue.is_empty() or not _build_reason(planet, entry).is_empty():
		planet.backlog.append(entry)
		emit({"type": GalaxyEvents.BUILD_QUEUED, "planet": planet.id, "kind": cmd.kind, "item": cmd.item_id,
				"backlog": true, "count": cmd.count, "repeat": cmd.repeat})
		return
	_start_build(planet, cmd.faction_id, cmd.kind, cmd.item_id, cmd.body_id)
	if cmd.count > 1 or cmd.repeat:
		entry["count"] = cmd.count - 1 if cmd.count > 1 else 1
		planet.backlog.push_front(entry)


func _in_backlog(planet: Planet, kind: String, item: String) -> bool:
	for e: Dictionary in planet.backlog:
		if e["kind"] == kind and e["item"] == item:
			return true
	return false


## Why a backlog order can't start now: "" (it can), EmpireRules' "Not enough ..." (wait for it), or why
## it never will (dropped).
func _build_reason(planet: Planet, entry: Dictionary) -> String:
	var reason := "Can't build that here"
	for option in EmpireRules.build_options(self, planet):
		if option["kind"] == entry["kind"] and option["id"] == entry["item"] \
				and (entry["kind"] != "building" or str(entry.get("body", "")).is_empty() or option["body"] == entry["body"]):
			if entry["kind"] == ModuleRules.KIND and not str(entry.get("body", "")).is_empty() \
					and not ModuleRules.cell_error(self, planet, ModuleRules.cell_of(entry["body"])).is_empty():
				return "The hex is taken"
			if option["ok"]:
				return ""
			reason = option["reason"]
	return reason


## When nothing is being built, the next backlog order starts if the treasury allows (paid now);
## one that can never be built again is dropped.
func _start_next(planet: Planet, faction_id: String) -> void:
	while planet.queue.is_empty() and not planet.backlog.is_empty() and not planet.is_blockaded():
		var entry: Dictionary = planet.backlog[0]
		var why := _build_reason(planet, entry)
		if EmpireRules.lacks_resources(why):
			return  # waits for the money
		if not why.is_empty():
			planet.backlog.remove_at(0)
			emit({"type": GalaxyEvents.BUILD_DROPPED, "planet": planet.id, "item": entry["item"], "kind": entry["kind"], "reason": why})
			continue
		_start_build(planet, faction_id, entry["kind"], entry["item"], str(entry.get("body", "")))
		entry["count"] = int(entry["count"]) - 1
		if int(entry["count"]) <= 0:
			planet.backlog.remove_at(0)
			if entry.get("repeat", false):
				entry["count"] = 1
				planet.backlog.append(entry)  # round again, after anything else waiting
		return


func _do_manage_queue(cmd: ManageQueueCommand) -> void:
	var planet: Planet = state.planets[cmd.planet_id]
	match cmd.action:
		"remove":
			planet.backlog.remove_at(cmd.index)
		"up":
			var e: Dictionary = planet.backlog[cmd.index]
			planet.backlog.remove_at(cmd.index)
			planet.backlog.insert(cmd.index - 1, e)
		"repeat":
			planet.backlog[cmd.index]["repeat"] = not bool(planet.backlog[cmd.index].get("repeat", false))
		"cancel":
			var q := planet.queue
			var cost := EmpireRules.item_cost(self, q["kind"], q["item"])
			var share := 1.0 if int(q.get("progress", 0)) == 0 else 0.5
			var stock: Dictionary = state.resources[cmd.faction_id]
			for k: String in cost:
				stock[k] = int(stock.get(k, 0)) + int(floor(float(cost[k]) * share))
			planet.queue = {}
			_start_next(planet, cmd.faction_id)
		"rush":
			RushRules.rush(self, planet)
	emit({"type": GalaxyEvents.QUEUE_CHANGED, "planet": planet.id, "action": cmd.action})


func manage_queue_error(cmd: ManageQueueCommand) -> String:
	var planet: Planet = state.planets.get(cmd.planet_id)
	if planet == null or planet.owner != cmd.faction_id:
		return "Not your system"
	if cmd.action == "cancel":
		return "Nothing is being built" if planet.queue.is_empty() else ""
	if cmd.action == "rush":
		return RushRules.error(self, planet)
	if cmd.index < 0 or cmd.index >= planet.backlog.size():
		return "No such order"
	if cmd.action == "up" and cmd.index == 0:
		return "Already next"
	if cmd.action not in ["remove", "up", "repeat"]:
		return "Unknown action"
	return ""


func _start_build(planet: Planet, faction_id: String, kind: String, item_id: String, p_body_id: String) -> void:
	var cmd := QueueBuildCommand.new(faction_id, planet.id, kind, item_id, p_body_id)
	var source: Dictionary
	match cmd.kind:
		"building":
			source = data.buildings[cmd.item_id]
		"megaproject":
			source = data.megaprojects[cmd.item_id]
		ModuleRules.KIND:
			source = data.modules[cmd.item_id]
		_:
			source = data.units[cmd.item_id].get("strategic", {})
	var cost := EmpireRules.cost_of(self, source.get("cost", {}))
	EmpireRules.pay(self, cmd.faction_id, cost)
	if cmd.kind == "unit" and int(source.get("pop_cost", 0)) > 0:
		# Settlers come from the people: the biggest colony gives them up.
		var donor := EmpireRules.pop_donor(planet, int(source.get("min_pop", 1)))
		donor["pop"] = maxi(EmpireRules.pop(donor) - int(source["pop_cost"]), 1)
		donor["growth"] = 0.0
	var turns := int(source.get("turns", source.get("build_turns", 1)))
	var body_id := cmd.body_id
	if cmd.kind == "building" and body_id.is_empty():
		for option in EmpireRules.build_options(self, planet):
			if option["kind"] == "building" and option["id"] == cmd.item_id and option["ok"]:
				body_id = option["body"]
				break
	if cmd.kind == ModuleRules.KIND and body_id.is_empty():
		body_id = ModuleRules.key(ModuleRules.best_cell(self, planet, cmd.item_id)["cell"])
	planet.queue = {"kind": cmd.kind, "item": cmd.item_id, "body": body_id, "progress": 0, "turns": turns}
	emit({"type": GalaxyEvents.BUILD_QUEUED, "planet": planet.id, "kind": cmd.kind, "item": cmd.item_id,
			"turns": turns})
	if cmd.kind == "megaproject":
		emit({"type": GalaxyEvents.MEGAPROJECT_STARTED, "planet": planet.id, "megaproject": cmd.item_id,
				"faction": cmd.faction_id})


# =============================================================================
# The system layer: civilian ships at work
# =============================================================================

func _has_deployed_civilians(faction_id: String) -> bool:
	for planet: Planet in state.planets.values():
		for c in planet.civilians:
			if c["owner"] == faction_id:
				return true
	return false


func _do_civilian(cmd: CivilianCommand) -> void:
	var planet: Planet = state.planets[cmd.planet_id]
	var entry := SystemRules.find_ship(self, planet, cmd.faction_id, cmd.ship_uid)
	var ship: Dictionary = entry["ship"]
	match cmd.action:
		CivilianCommand.MOVE:
			if not entry["deployed"]:
				ship = _deploy(planet, entry["fleet"], ship)
			ship["loc"] = cmd.body_id
			emit({"type": GalaxyEvents.CIVILIAN_MOVED, "planet": planet.id, "ship": ship["uid"], "body": cmd.body_id})
		CivilianCommand.JOB:
			if not entry["deployed"]:
				ship = _deploy(planet, entry["fleet"], ship)
			var def: Dictionary = data.buildings[cmd.item_id]
			EmpireRules.pay(self, cmd.faction_id, EmpireRules.cost_of(self, def.get("cost", {})))
			var turns := int(def.get("turns", 1))
			ship["loc"] = cmd.body_id
			ship["job"] = {"body": cmd.body_id, "building": cmd.item_id, "turns_left": turns, "turns": turns}
			emit({"type": GalaxyEvents.JOB_STARTED, "planet": planet.id, "ship": ship["uid"], "body": cmd.body_id,
					"building": cmd.item_id, "turns": turns})
		CivilianCommand.FOUND:
			if entry["deployed"]:
				planet.civilians.erase(ship)
			else:
				_remove_ship(entry["fleet"], ship)
			_found_colony(planet, planet.body(cmd.body_id), cmd.faction_id)
		CivilianCommand.DEPART:
			_launch_civilian(planet, ship)
		CivilianCommand.CANCEL:
			var job: Dictionary = ship["job"]
			var refund := _refund(cmd.faction_id, EmpireRules.cost_of(self, data.buildings[job["building"]].get("cost", {})))
			ship["job"] = {}
			emit({"type": GalaxyEvents.JOB_CANCELLED, "planet": planet.id, "ship": ship["uid"], "building": job["building"],
					"refund": refund, "reason": "cancelled"})


## Moves a ship from a parked fleet into the system (its civilians list). The fleet vanishes
## if that was its last ship; a commander left without ships waits at the system.
func _deploy(planet: Planet, fleet: Fleet, ship: Dictionary) -> Dictionary:
	_remove_ship(fleet, ship)
	var deployed := ship.duplicate(true)
	deployed["owner"] = fleet.owner
	deployed["loc"] = ""
	deployed["job"] = {}
	planet.civilians.append(deployed)
	emit({"type": GalaxyEvents.CIVILIAN_DEPLOYED, "planet": planet.id, "ship": deployed["uid"], "fleet": fleet.id})
	return deployed


## Takes a ship out of a fleet; an emptied fleet is removed (its commander waits at the system).
func _remove_ship(fleet: Fleet, ship: Dictionary) -> void:
	fleet.ships.erase(ship)
	if not fleet.ships.is_empty():
		return
	var hero := state.commander_of(fleet)
	if hero != null:
		var planet := state.planet_at(fleet.cell)
		_release_command(hero)
		hero.planet_id = planet.id if planet != null else ""
	state.fleets.erase(fleet.id)
	emit({"type": GalaxyEvents.FLEET_DISBANDED, "fleet": fleet.id, "owner": fleet.owner})


# --- Standing orders (OrderShipCommand) -------------------------------------------

func _do_order(cmd: OrderShipCommand) -> void:
	var where := SystemRules.locate_ship(self, cmd.faction_id, cmd.ship_uid)
	var target: Planet = state.planets[cmd.planet_id]
	var item := cmd.item_id
	if cmd.action == OrderShipCommand.JOB and item.is_empty():
		item = SystemRules.default_job(self, cmd.faction_id, target.body(cmd.body_id), target)
	var order := {"ship": cmd.ship_uid, "planet": cmd.planet_id, "body": cmd.body_id, "action": cmd.action, "item": item}
	var fleet: Fleet = null
	if where.has("planet"):
		var here: Planet = where["planet"]
		if here.id == target.id:
			_execute_order(null, order)
			return
		fleet = _launch_civilian(here, where["ship"])
	else:
		fleet = where["fleet"]
		if fleet.ships.size() > 1:
			fleet = _detach_ship(fleet, cmd.ship_uid)
	if fleet == null:
		return
	fleet.order = order
	emit({"type": GalaxyEvents.ORDER_SET, "fleet": fleet.id, "ship": cmd.ship_uid, "planet": cmd.planet_id,
			"body": cmd.body_id, "action": cmd.action, "item": item})
	_advance_order(fleet)


## A deployed ship takes off in a fleet of its own: on the world's hex if it's free, else on a free one
## next to it; the other way round with `beside` (a ship nobody has sent anywhere yet leaves the orbit
## to warfleets, and is easier to see there). null if there's no room.
func _launch_civilian(planet: Planet, ship: Dictionary, beside: bool = false) -> Fleet:
	var near: Variant = _berth_beside(planet, ship["owner"]) if beside or state.fleet_at(planet.cell) != null else null
	if near == null and state.fleet_at(planet.cell) != null:
		return null
	var cell: Vector2i = near if near != null else planet.cell
	planet.civilians.erase(ship)
	var fleet := Fleet.new()
	fleet.id = state.make_uid("fleet")
	fleet.owner = ship["owner"]
	fleet.cell = cell
	fleet.name = ship["name"]
	var launched := {"uid": ship["uid"], "unit": ship["unit"], "name": ship["name"], "hull": ship["hull"]}
	if ship.get("auto", false):
		launched["auto"] = true  # an automated ship stays automated
	fleet.ships.append(launched)
	fleet.moves_left = fleet_speed(fleet) if cell == planet.cell else maxi(fleet_speed(fleet) - 1, 0)
	state.fleets[fleet.id] = fleet
	emit({"type": GalaxyEvents.FLEET_CREATED, "fleet": fleet.id, "planet": planet.id})
	emit({"type": GalaxyEvents.CIVILIAN_DEPARTED, "planet": planet.id, "ship": ship["uid"], "fleet": fleet.id})
	return fleet


## Splits one ship out of a fleet into a fleet of its own on a free neighbouring cell.
func _detach_ship(fleet: Fleet, uid: String) -> Fleet:
	var free: Variant = _free_neighbor(fleet.cell, fleet.owner)
	if free == null:
		return null
	var ship: Dictionary = {}
	for s in fleet.ships:
		if s["uid"] == uid:
			ship = s
	fleet.ships.erase(ship)
	var solo := Fleet.new()
	solo.id = state.make_uid("fleet")
	solo.owner = fleet.owner
	solo.cell = free
	solo.name = ship["name"]
	solo.ships.append(ship)
	solo.moves_left = maxi(mini(fleet.moves_left, fleet_speed(solo)) - state.grid.move_cost(free), 0)
	state.fleets[solo.id] = solo
	emit({"type": GalaxyEvents.FLEET_SPLIT, "fleet": fleet.id, "new_fleet": solo.id, "to": free, "ships": [ship["name"]]})
	return solo


## Where a ship from this world parks: the free hex next to it (or one further out, if those are taken)
## that is easiest to fly from, off other worlds and unclaimed finds, and away from anyone hostile.
## null if there is none.
func _berth_beside(planet: Planet, faction_id: String) -> Variant:
	var best: Variant = null
	var best_cost := INF
	for c in state.grid.cells_within(planet.cell, 2):
		if c == planet.cell or not state.grid.is_passable(c) or state.fleet_at(c) != null:
			continue
		var there := state.planet_at(c)
		if there != null and not there.owner in ["", faction_id]:
			continue
		var cost := float(state.grid.move_cost(c)) + 20.0 * state.grid.distance(c, planet.cell)
		cost += 4.0 if there != null else 0.0
		cost += 3.0 if not state.discovery_at(c).is_empty() else 0.0
		cost += 1.0 if not state.anomaly_at(c).is_empty() else 0.0
		for f: Fleet in state.fleets.values():
			if state.at_war(faction_id, f.owner) and state.grid.distance(f.cell, c) <= 2:
				cost += 5.0
		if cost < best_cost:
			best_cost = cost
			best = c
	return best


## Whether an unarmed ship may be put out beside this world: not under a blockade or raiders' guns.
func _safe_to_launch(planet: Planet, faction_id: String) -> bool:
	if planet.is_blockaded():
		return false
	var vis := visible_cells(faction_id)
	for f: Fleet in state.fleets.values():
		if state.at_war(faction_id, f.owner) and vis.has(f.cell) and state.grid.distance(f.cell, planet.cell) <= DOCK_DANGER \
				and not f.is_civilian_only(data):
			return false
	return true


## Idle ships left in dock (raiders were near, no room, home from a lost world) go out on the map.
func _launch_waiting(faction_id: String) -> void:
	for planet in state.planets_of(faction_id):
		if planet.civilians.is_empty() or not _safe_to_launch(planet, faction_id):
			continue
		for c in planet.civilians.duplicate():
			if c["owner"] == faction_id and c.get("job", {}).is_empty() and (str(c.get("loc", "")).is_empty() or is_system_scale()):
				_launch_civilian(planet, c, true)


func _free_neighbor(cell: Vector2i, faction_id: String) -> Variant:
	for c in state.grid.neighbors(cell):
		if state.grid.is_passable(c) and state.fleet_at(c) == null:
			var p := state.planet_at(c)
			if p == null or p.owner.is_empty() or p.owner == faction_id:
				return c
	return null


## Moves an order's fleet as far toward its target as it can this turn (around obstacles), and
## carries the order out if it gets there.
func _advance_order(fleet: Fleet) -> void:
	var order := fleet.order
	if order.get("action", "") == "goto":
		_advance_goto(fleet)
		return
	if order.get("action", "") == FoundStationCommand.ACTION:
		_advance_settler(fleet)
		return
	var target: Planet = state.planets.get(order.get("planet", ""))
	if target == null:
		_fail_order(fleet, "the target is gone")
		return
	if fleet.cell != target.cell and fleet.moves_left > 0:
		var field := Pathfinding.distance_field(state.grid, [target.cell] as Array[Vector2i])
		var reach := reachable_for(fleet.id)
		var best := fleet.cell
		var best_d: int = int(field.get(fleet.cell, 1 << 20))
		for c: Vector2i in reach:
			var there := state.fleet_at(c)
			if there != null and there != fleet:
				continue  # past our own fleets, not into them
			var d: int = int(field.get(c, 1 << 20))
			if d < best_d or (d == best_d and c == target.cell):
				best = c
				best_d = d
		if best != fleet.cell:
			_do_move(MoveFleetCommand.new(fleet.owner, fleet.id, best, false))
			if not state.fleets.has(fleet.id):
				return  # lost on the way
			fleet.order = order
	if fleet.cell == target.cell:
		_execute_order(fleet, order)
		return
	# A fleet of ours lies in orbit there: the ship docks past it and goes to work.
	var host := state.fleet_at(target.cell)
	if host != null and host.owner == fleet.owner and state.grid.distance(fleet.cell, target.cell) == 1 and fleet.moves_left > 0:
		_dock_and_work(fleet, target, order)


## Carries out an order at a world whose hex one of our own fleets holds.
func _dock_and_work(fleet: Fleet, target: Planet, order: Dictionary) -> void:
	var body := target.body(order["body"])
	var error := SystemRules.job_error(self, target, body, fleet.owner, order.get("item", "")) if order["action"] == OrderShipCommand.JOB \
			else SystemRules.found_error(self, target, body, fleet.owner)
	if EmpireRules.lacks_resources(error):
		return  # waits beside it until the treasury allows
	if not error.is_empty():
		_fail_order(fleet, error.to_lower())
		return
	for ship in fleet.ships:
		if ship["uid"] == order["ship"]:
			fleet.order = {}
			_deploy(target, fleet, ship)
			_execute_order(null, order)
			return


## Carries the order out at the target (the ship is in a fleet there, or deployed there already).
func _execute_order(fleet: Fleet, order: Dictionary) -> void:
	var cmd := CivilianCommand.new(fleet.owner if fleet != null else _ship_owner(order), order["planet"], order["ship"],
			CivilianCommand.JOB if order["action"] == OrderShipCommand.JOB else CivilianCommand.FOUND,
			order["body"], order.get("item", ""))
	var error := SystemRules.command_error(self, cmd)
	if error.is_empty():
		if fleet != null:
			fleet.order = {}
		_do_civilian(cmd)
	elif EmpireRules.lacks_resources(error) and fleet != null:
		pass  # waits at the site until the treasury allows
	elif fleet != null:
		_fail_order(fleet, error.to_lower())


func _ship_owner(order: Dictionary) -> String:
	var p: Planet = state.planets.get(order["planet"])
	if p != null:
		for c in p.civilians:
			if c["uid"] == order["ship"]:
				return c["owner"]
	return ""


## Turns a fleet needs to fly to `to` along open space (0: it is there; -1: no way there).
func travel_turns(fleet: Fleet, to: Vector2i) -> int:
	if fleet.cell == to:
		return 0
	var field := Pathfinding.distance_field(state.grid, [to] as Array[Vector2i])
	if not field.has(fleet.cell):
		return -1
	return ceili(float(field[fleet.cell]) / float(maxi(fleet_speed(fleet), 1)))


## A "go to" order: fly as far towards the cell as this turn allows; done on arrival. The last
## step is an ordinary move, so it attacks whatever enemy stands there; a blocked way cancels it.
func _advance_goto(fleet: Fleet) -> void:
	var to := Vector2i(int(fleet.order["cell"][0]), int(fleet.order["cell"][1]))
	if fleet.cell == to:
		fleet.order = {}
		return
	if fleet.moves_left <= 0:
		return
	var reach := reachable_for(fleet.id)
	var order := fleet.order
	if reach.has(to):
		fleet.order = {}
		_do_move(MoveFleetCommand.new(fleet.owner, fleet.id, to, false))
		return
	var field := Pathfinding.distance_field(state.grid, [to] as Array[Vector2i])
	var best := fleet.cell
	var best_d: int = int(field.get(fleet.cell, 1 << 20))
	for c: Vector2i in reach:
		if state.fleet_at(c) != null:
			continue  # don't merge or fight on the way: only at the destination
		var d: int = int(field.get(c, 1 << 20))
		if d < best_d:
			best = c
			best_d = d
	if best == fleet.cell:
		emit({"type": GalaxyEvents.ORDER_FAILED, "fleet": fleet.id, "ship": "", "planet": "", "reason": "the way is blocked"})
		fleet.order = {}
		return
	fleet.order = {}
	_do_move(MoveFleetCommand.new(fleet.owner, fleet.id, best, false))
	if state.fleets.has(fleet.id) and state.pending_battle.is_empty():
		fleet.order = order  # still on its way


## A Colony Ship on its way to found a station: it flies on, and founds it when it gets there.
func _advance_settler(fleet: Fleet) -> void:
	var order := fleet.order
	var to := Vector2i(int(order["cell"][0]), int(order["cell"][1]))
	var error := SiteRules.found_error(self, fleet.owner, to)
	if not error.is_empty():
		_fail_order(fleet, error.to_lower())
		return
	var id := fleet.id
	var owner := fleet.owner
	if fleet.cell != to:
		_advance_goto(fleet)
		if not state.fleets.has(id) or not state.pending_battle.is_empty():
			return
		var host := state.fleet_at(to)
		if fleet.cell != to and fleet.order.is_empty() and (fleet.moves_left <= 0 or (host != null and host.owner == owner)):
			fleet.order = order  # still flying, or waiting for our own fleet to clear the site
	if fleet.cell == to:
		fleet.order = {}
		_do_found_station(FoundStationCommand.new(owner, id, order["ship"]))
	elif not fleet.order.is_empty():
		fleet.order = order


func _fail_order(fleet: Fleet, reason: String) -> void:
	emit({"type": GalaxyEvents.ORDER_FAILED, "fleet": fleet.id, "ship": fleet.order.get("ship", ""),
			"planet": fleet.order.get("planet", ""), "reason": reason})
	fleet.order = {}


func _refund(faction_id: String, cost: Dictionary) -> Dictionary:
	var share := float(data.economy.get("jobs", {}).get("refund", 0.5))
	var back := {}
	for k: String in cost:
		back[k] = int(floor(float(cost[k]) * share))
		state.resources[faction_id][k] = int(state.resources[faction_id].get(k, 0)) + int(back[k])
	return back


## A Colony Ship founds a colony: the system becomes the faction's if it was unclaimed, and the
## body gets a colony of 1 pop. A power's very first colony in its undeveloped home system is the
## capital: it also gets the campaign's capital buildings and more people.
func _found_colony(planet: Planet, b: Dictionary, faction_id: String) -> void:
	var claimed := planet.owner.is_empty()
	var capital: bool = not planet.capital.is_empty() and planet.capital.get("faction", "") == faction_id \
			and EmpireRules.colony_count(self, faction_id) == 0
	if claimed:
		planet.owner = faction_id
		planet.queue = {}
	planet.add_building(b["id"], "colony")
	if capital:
		b["pop"] = int(planet.capital.get("pop", 3))
		for building_id: String in planet.capital.get("buildings", []):
			if building_id != "colony" and data.buildings.has(building_id) and b["buildings"].size() - 1 < 8:
				planet.add_building(b["id"], building_id)
		planet.capital = {}
	emit({"type": GalaxyEvents.COLONY_FOUNDED, "planet": planet.id, "body": b["id"], "faction": faction_id,
			"claimed": claimed, "capital": capital})
	if claimed:
		emit({"type": GalaxyEvents.SYSTEM_CLAIMED, "planet": planet.id, "faction": faction_id, "how": "colony"})
	_update_explored()


func _do_found_station(cmd: FoundStationCommand) -> void:
	var fleet: Fleet = null
	if cmd.fleet_id.is_empty():
		var where := SystemRules.locate_ship(self, cmd.faction_id, cmd.ship_uid)
		fleet = _launch_civilian(where["planet"], where["ship"])
		if fleet == null:
			return
	else:
		fleet = state.fleets[cmd.fleet_id]
	if cmd.cell != FoundStationCommand.HERE and cmd.cell != fleet.cell:
		if fleet.ships.size() > 1:
			fleet = _detach_ship(fleet, cmd.ship_uid)
		fleet.order = {"ship": cmd.ship_uid, "action": FoundStationCommand.ACTION, "cell": [cmd.cell.x, cmd.cell.y]}
		emit({"type": GalaxyEvents.ORDER_SET, "fleet": fleet.id, "ship": cmd.ship_uid, "action": FoundStationCommand.ACTION, "cell": cmd.cell})
		_advance_order(fleet)
		return
	var cell := fleet.cell
	for ship in fleet.ships.duplicate():
		if ship["uid"] == cmd.ship_uid:
			_remove_ship(fleet, ship)
			break
	var planet := SiteRules.found(self, cmd.faction_id, cell)
	emit({"type": GalaxyEvents.STATION_FOUNDED, "planet": planet.id, "faction": cmd.faction_id, "cell": cell, "fleet": cmd.fleet_id})
	emit({"type": GalaxyEvents.COLONY_FOUNDED, "planet": planet.id, "body": planet.bodies[0]["id"], "faction": cmd.faction_id,
			"claimed": true, "capital": false})
	_update_explored()


## Constructor jobs advance at the start of their owner's turn; a finished development is built
## (and claims an unclaimed system as an outpost).
func _tick_jobs(faction_id: String) -> void:
	for planet: Planet in state.planets.values():
		if planet.civilians.is_empty() or planet.is_blockaded():
			continue
		for c in planet.civilians.duplicate():
			if c["owner"] != faction_id or c["job"].is_empty():
				continue
			if not SystemRules.may_work_in(planet, faction_id):
				_cancel_job(planet, c, "the system changed hands")
				continue
			c["job"]["turns_left"] = int(c["job"]["turns_left"]) - 1
			if int(c["job"]["turns_left"]) <= 0:
				_finish_job(planet, c)


func _cancel_job(planet: Planet, c: Dictionary, reason: String) -> void:
	var job: Dictionary = c["job"]
	var refund := _refund(c["owner"], EmpireRules.cost_of(self, data.buildings[job["building"]].get("cost", {})))
	c["job"] = {}
	emit({"type": GalaxyEvents.JOB_CANCELLED, "planet": planet.id, "ship": c["uid"], "building": job["building"],
			"refund": refund, "reason": reason})


func _finish_job(planet: Planet, c: Dictionary) -> void:
	var job: Dictionary = c["job"]
	var b := planet.body(job["body"])
	var faction_id: String = c["owner"]
	c["job"] = {}
	if b.is_empty():
		return
	# A real development replaces the placeholder outpost (or whatever else it may replace); an
	# orbital structure goes up beside whatever is there.
	if not EmpireRules.is_orbital(self, job["building"]):
		for replaced: String in data.buildings.get(job["building"], {}).get("replaces", []) + ["outpost"]:
			b["buildings"].erase(replaced)
	planet.add_building(b["id"], job["building"])
	var claimed := planet.owner.is_empty()
	if claimed:
		planet.owner = faction_id
		planet.queue = {}
	emit({"type": GalaxyEvents.JOB_COMPLETED, "planet": planet.id, "ship": c["uid"], "body": b["id"],
			"building": job["building"], "faction": faction_id, "claimed": claimed})
	if claimed:
		emit({"type": GalaxyEvents.SYSTEM_CLAIMED, "planet": planet.id, "faction": faction_id, "how": "outpost"})
	_update_explored()
	# Its work done, the ship takes off again: back on the map as a unit awaiting orders (if there's
	# room; otherwise it waits in the system).
	if c in planet.civilians and _safe_to_launch(planet, faction_id):
		_launch_civilian(planet, c, true)


# --- Phase 6: raids and the market ---------------------------------------------

## Why this fleet can't raid where it is ("" if it can): it must be a warfleet with moves left,
## blockading an enemy system that hasn't been raided this turn.
func raid_error(faction_id: String, fleet_id: String) -> String:
	var fleet: Fleet = state.fleets.get(fleet_id)
	if fleet == null or fleet.owner != faction_id:
		return "Not your fleet"
	if fleet.is_civilian_only(data):
		return "Only warships raid"
	var planet := state.planet_at(fleet.cell)
	if planet == null or planet.blockade != faction_id:
		return "Raid a system your fleet is blockading (beat its defenses first)"
	if fleet.moves_left <= 0:
		return "No moves left this turn"
	if int(state.raided.get(planet.id, -1)) == state.turn_number:
		return "Already raided this turn"
	return ""


func _do_raid(cmd: RaidCommand) -> void:
	var fleet: Fleet = state.fleets[cmd.fleet_id]
	var planet := state.planet_at(fleet.cell)
	fleet.moves_left = 0
	state.raided[planet.id] = state.turn_number
	_plunder(planet, fleet, data.economy.get("raid", {"credits": 50, "strategic_share": 0.25, "strategic_max": 20, "offline_turns": 2}))


func _do_market(cmd: MarketCommand) -> void:
	var stock: Dictionary = state.resources[cmd.faction_id]
	var credits := TradeRules.deal_credits(self, cmd.resource, cmd.amount)
	stock["credits"] = int(stock.get("credits", 0)) + credits
	stock[cmd.resource] = int(stock.get(cmd.resource, 0)) + cmd.amount
	var market := TradeRules.market_for(self, cmd.faction_id)
	DiplomacyRules.change_opinion(state, market, cmd.faction_id, TradeRules.DEAL_OPINION)
	emit({"type": GalaxyEvents.MARKET_DEAL, "faction": cmd.faction_id, "resource": cmd.resource,
			"amount": cmd.amount, "credits": credits})


func _validate_diplomacy(cmd: DiplomacyCommand) -> String:
	var target := state.faction(cmd.target)
	if target.is_empty() or cmd.target == cmd.faction_id or state.is_eliminated(cmd.target):
		return "No such faction"
	match cmd.action:
		"propose_peace":
			if not state.at_war(cmd.faction_id, cmd.target):
				return "You are already at peace"
			if target["controller"] == "player":
				return "%s are run by a player: they decide for themselves" % target["name"]
		"offer_peace":
			if not state.at_war(cmd.faction_id, cmd.target):
				return "Already at peace"
			if target["controller"] != "player":
				return "Only player-run factions are offered peace; AI factions are proposed to"
			if not DiplomacyRules.pending_offer(state, cmd.faction_id, cmd.target).is_empty():
				return "An offer is already waiting"
		"accept_peace", "refuse_peace":
			if DiplomacyRules.pending_offer(state, cmd.target, cmd.faction_id).is_empty():
				return "No peace offer from %s" % target["name"]
		"declare_war":
			if state.at_war(cmd.faction_id, cmd.target):
				return "You are already at war"
			if DiplomacyRules.allied(state, cmd.faction_id, cmd.target):
				return "You are allies: break the alliance first"
		"propose_alliance":
			var why := DiplomacyRules.alliance_refusal(self, cmd.target, cmd.faction_id)
			if why in ["Only the great powers make alliances", "Not while we are at war", "We are already allies"]:
				return why
			if target["controller"] == "player":
				return "%s are run by a player: they decide for themselves" % target["name"]
		"break_alliance":
			if not DiplomacyRules.allied(state, cmd.faction_id, cmd.target):
				return "You are not allied with them"
		"gift":
			if int(state.resources[cmd.faction_id].get("credits", 0)) < DiplomacyRules.GIFT_CREDITS:
				return "Not enough credits (need %d)" % DiplomacyRules.GIFT_CREDITS
		"propose_trade":
			var why := TradeRules.pact_refusal(self, cmd.target, cmd.faction_id)
			if why in ["Only the great powers sign trade agreements", "Not while we are at war", "We already trade"]:
				return why
			if target["controller"] == "player":
				return "%s are run by a player: they decide for themselves" % target["name"]
		"cancel_trade":
			if not TradeRules.has_pact(state, cmd.faction_id, cmd.target):
				return "You have no trade agreement with them"
		"accept_route", "refuse_route":
			if TraderRules.pending_offer(self, cmd.faction_id).get("trader", "") != cmd.target:
				return "No trade route offer from %s" % target["name"]
		"request_aid":
			if not is_sector():
				return "Aid needs the jump gates (sector campaigns)"
			if state.at_war(cmd.faction_id, cmd.target):
				return "You are at war with them"
			if target["controller"] == "player":
				return "%s are run by a player: ask them yourself" % target["name"]
			if DiplomacyRules.aid_enemy(self, cmd.faction_id).is_empty():
				return "You are at war with nobody"
		"claim_border":
			return BorderRules.claim_error(self, cmd.faction_id, cmd.target, cmd.system)
		"cede_border", "pay_border", "refuse_border":
			return BorderRules.answer_error(self, BorderRules.claim(state, cmd.target, cmd.faction_id), cmd.action)
		_:
			return "Unknown diplomatic action"
	return ""


func _do_diplomacy(cmd: DiplomacyCommand) -> void:
	match cmd.action:
		"accept_route":
			TraderRules.accept_offer(self, cmd.faction_id)
		"refuse_route":
			TraderRules.refuse_offer(self, cmd.faction_id)
		"propose_peace":
			var refusal := DiplomacyRules.peace_refusal(self, cmd.target, cmd.faction_id)
			if refusal.is_empty():
				_sign_peace(cmd.faction_id, cmd.target)
			else:
				emit({"type": GalaxyEvents.PEACE_REFUSED, "faction": cmd.faction_id, "target": cmd.target,
						"reason": refusal})
		"offer_peace":
			state.peace_offers[DiplomacyRules.offer_key(cmd.faction_id, cmd.target)] = {
					"from": cmd.faction_id, "to": cmd.target, "turn": state.turn_number, "status": "pending"}
			emit({"type": GalaxyEvents.PEACE_OFFERED, "faction": cmd.faction_id, "target": cmd.target})
		"accept_peace":
			state.peace_offers.erase(DiplomacyRules.offer_key(cmd.target, cmd.faction_id))
			_sign_peace(cmd.faction_id, cmd.target)
		"claim_border":
			BorderRules.demand(self, cmd.faction_id, cmd.target, cmd.system)
		"cede_border":
			BorderRules.cede(self, BorderRules.claim(state, cmd.target, cmd.faction_id))
			if state.at_war(cmd.faction_id, cmd.target):
				_sign_peace(cmd.faction_id, cmd.target)
		"pay_border":
			BorderRules.pay(self, BorderRules.claim(state, cmd.target, cmd.faction_id))
		"refuse_border":
			BorderRules.refuse(self, BorderRules.claim(state, cmd.target, cmd.faction_id))
		"refuse_peace":
			state.peace_offers[DiplomacyRules.offer_key(cmd.target, cmd.faction_id)]["status"] = "refused"
			emit({"type": GalaxyEvents.PEACE_OFFER_REFUSED, "faction": cmd.faction_id, "target": cmd.target})
		"propose_trade":
			var refusal := TradeRules.pact_refusal(self, cmd.target, cmd.faction_id)
			if refusal.is_empty():
				state.trade_pacts[GalaxyState.relation_key(cmd.faction_id, cmd.target)] = state.turn_number
				emit({"type": GalaxyEvents.TRADE_SIGNED, "factions": [cmd.faction_id, cmd.target]})
			else:
				emit({"type": GalaxyEvents.TRADE_REFUSED, "faction": cmd.faction_id, "target": cmd.target, "reason": refusal})
		"request_aid":
			var why := DiplomacyRules.aid_refusal(self, cmd.target, cmd.faction_id)
			if not why.is_empty():
				emit({"type": GalaxyEvents.AID_REFUSED, "faction": cmd.faction_id, "target": cmd.target, "reason": why})
				return
			var enemy := DiplomacyRules.aid_enemy(self, cmd.faction_id)
			if not state.at_war(cmd.target, enemy):
				state.set_relation(cmd.target, enemy, "war")
				BorderRules.note_war(state, cmd.target, enemy)
				emit({"type": GalaxyEvents.WAR_DECLARED, "faction": cmd.target, "target": enemy})
			var best: Fleet = null
			for f in state.fleets_of(cmd.target):
				if f.is_civilian_only(data) or f.in_transit() or state.aid.has(f.id):
					continue
				if best == null or f.strength(data) > best.strength(data):
					best = f
			state.aid[best.id] = {"for": cmd.faction_id, "against": enemy, "until": state.turn_number + DiplomacyRules.AID_TURNS}
			var asker_home := state.home_planet(cmd.faction_id)
			if asker_home != null:
				state.known_systems.get_or_add(cmd.target, {})[asker_home.system_id] = true  # where to send it
			DiplomacyRules.change_opinion(state, cmd.target, cmd.faction_id, DiplomacyRules.AID_COST_OPINION)
			emit({"type": GalaxyEvents.AID_PROMISED, "faction": cmd.target, "for": cmd.faction_id, "against": enemy,
					"fleet": best.id, "ships": best.ships.size()})
		"cancel_trade":
			state.trade_pacts.erase(GalaxyState.relation_key(cmd.faction_id, cmd.target))
			DiplomacyRules.change_opinion(state, cmd.target, cmd.faction_id, -5)
			emit({"type": GalaxyEvents.TRADE_ENDED, "factions": [cmd.faction_id, cmd.target]})
		"declare_war":
			if TradeRules.has_pact(state, cmd.faction_id, cmd.target):
				emit({"type": GalaxyEvents.TRADE_ENDED, "factions": [cmd.faction_id, cmd.target]})
			state.set_relation(cmd.faction_id, cmd.target, "war")
			BorderRules.note_war(state, cmd.faction_id, cmd.target)
			DiplomacyRules.change_opinion(state, cmd.target, cmd.faction_id, DiplomacyRules.WAR_DECLARED_OPINION)
			emit({"type": GalaxyEvents.WAR_DECLARED, "faction": cmd.faction_id, "target": cmd.target})
			_call_allies(cmd.target, cmd.faction_id)
		"propose_alliance":
			var refusal := DiplomacyRules.alliance_refusal(self, cmd.target, cmd.faction_id)
			if refusal.is_empty():
				state.alliances[GalaxyState.relation_key(cmd.faction_id, cmd.target)] = state.turn_number
				emit({"type": GalaxyEvents.ALLIANCE_SIGNED, "factions": [cmd.faction_id, cmd.target]})
				_check_eliminations()
			else:
				emit({"type": GalaxyEvents.ALLIANCE_REFUSED, "faction": cmd.faction_id, "target": cmd.target, "reason": refusal})
		"break_alliance":
			state.alliances.erase(GalaxyState.relation_key(cmd.faction_id, cmd.target))
			DiplomacyRules.change_opinion(state, cmd.target, cmd.faction_id, DiplomacyRules.BREAK_ALLIANCE_OPINION)
			emit({"type": GalaxyEvents.ALLIANCE_ENDED, "faction": cmd.faction_id, "target": cmd.target})
		"gift":
			state.resources[cmd.faction_id]["credits"] -= DiplomacyRules.GIFT_CREDITS
			state.resources[cmd.target]["credits"] += DiplomacyRules.GIFT_CREDITS
			DiplomacyRules.change_opinion(state, cmd.target, cmd.faction_id, DiplomacyRules.GIFT_OPINION)
			emit({"type": GalaxyEvents.GIFT_SENT, "faction": cmd.faction_id, "target": cmd.target,
					"credits": DiplomacyRules.GIFT_CREDITS})


func _sign_peace(a: String, b: String) -> void:
	state.set_relation(a, b, "peace")
	BorderRules.note_peace(state, a, b)
	emit({"type": GalaxyEvents.PEACE_SIGNED, "factions": [a, b]})
	_check_eliminations()


## A world changes hands by agreement (BorderRules.cede): its people and buildings stay, what was under
## construction is lost, and the old owner's heroes and working ships there go home.
func hand_over(planet: Planet, new_owner: String) -> void:
	var previous := planet.owner
	planet.owner = new_owner
	planet.queue = {}
	planet.backlog.clear()
	planet.blockade = ""
	planet.auto_build = false
	_evacuate_heroes(planet, previous)
	var home := state.home_planet(previous)
	for ship in planet.civilians.duplicate():
		if ship["owner"] != previous:
			continue
		planet.civilians.erase(ship)
		if home != null:
			ship["loc"] = ""
			ship["job"] = {}
			home.civilians.append(ship)
	_update_explored()
	_check_eliminations()


## A defensive alliance: everyone allied with `victim` joins its war against `aggressor`. An ally of
## both sides stands by the victim and breaks with the aggressor.
func _call_allies(victim: String, aggressor: String) -> void:
	for ally in DiplomacyRules.allies_of(state, victim):
		if ally == aggressor or state.at_war(ally, aggressor):
			continue
		if DiplomacyRules.allied(state, ally, aggressor):
			emit({"type": GalaxyEvents.ALLIANCE_ENDED, "faction": ally, "target": aggressor})
		if TradeRules.has_pact(state, ally, aggressor):
			emit({"type": GalaxyEvents.TRADE_ENDED, "factions": [ally, aggressor]})
		state.set_relation(ally, aggressor, "war")
		BorderRules.note_war(state, ally, aggressor)
		DiplomacyRules.change_opinion(state, ally, aggressor, DiplomacyRules.WAR_DECLARED_OPINION)
		emit({"type": GalaxyEvents.ALLY_JOINED_WAR, "faction": ally, "for": victim, "against": aggressor})
		emit({"type": GalaxyEvents.WAR_DECLARED, "faction": ally, "target": aggressor})


# --- Sector campaigns: star systems, jump gates and transit -------------------------
## Several star systems on one grid with void between (SectorLayout). Fleets travel between them only
## through the jump gates: from next to a jump point a fleet jumps to any system its owner knows of,
## spends jump_turns in transit off the map and comes out beside a jump point of the target system.
## Fleets in transit are hidden (sees_transit): research "transit_intel" 1 shows those heading for
## your systems, 2 shows every one; you always see your trade partners' (allies') transits.
const TRANSIT_CELL := Vector2i(-9999, -9999)
## New civilian ships stay in dock while an enemy warfleet we can see is this near.
const DOCK_DANGER := 2
## Galaxy units a jump covers per turn (plus the "jump_range" modifier).
const JUMP_RANGE := 6.0
## A faction knows of the systems within this many galaxy units of a system it holds or has visited.
const KNOW_RADIUS := 13.0


func is_sector() -> bool:
	return campaign.has("systems")


func systems() -> Array:
	return campaign.get("systems", [])


func system_def(system_id: String) -> Dictionary:
	for s: Dictionary in systems():
		if s["id"] == system_id:
			return s
	return {}


## The system a map cell lies in ("" in the void, or outside sector campaigns).
func system_at(cell: Vector2i) -> String:
	if not is_sector() or cell == TRANSIT_CELL:
		return ""
	var l := state.grid.layout_from_cell(cell)
	for s: Dictionary in systems():
		var r: Array = s["region"]
		if l.x >= int(r[0]) and l.y >= int(r[1]) and l.x < int(r[0]) + int(r[2]) and l.y < int(r[1]) + int(r[3]):
			return s["id"]
	return ""


## The map cells of one star system (its region, without void).
func system_cells(system_id: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var r: Array = system_def(system_id).get("region", [])
	if r.is_empty():
		return out
	for y in range(int(r[1]), int(r[1]) + int(r[3])):
		for x in range(int(r[0]), int(r[0]) + int(r[2])):
			var c := state.grid.cell_from_layout(Vector2i(x, y))
			if state.grid.has_cell(c) and state.grid.terrain_at(c) != "void":
				out.append(c)
	return out


func system_of_fleet(fleet: Fleet) -> String:
	return str(fleet.transit["to"]) if fleet.in_transit() else system_at(fleet.cell)


func knows_system(faction_id: String, system_id: String) -> bool:
	return state.known_systems.get(faction_id, {}).has(system_id)


## Whether `faction_id` can send ships into `system_id` (from `from_system`, if given): always within
## the same system; elsewhere only to a known system, and a major power needs the jump tech first
## (without it, only systems where it already holds a world count).
func reachable(faction_id: String, system_id: String, from_system: String = "") -> bool:
	if not is_sector() or system_id == from_system:
		return true
	if not knows_system(faction_id, system_id):
		return false
	if can_jump(faction_id):
		return true
	return from_system.is_empty() and state.planets_of(faction_id).any(func(p: Planet) -> bool: return p.system_id == system_id)


## Turns a jump between two systems takes for this faction.
func jump_turns(faction_id: String, from_id: String, to_id: String) -> int:
	var a: Array = system_def(from_id).get("galaxy", [0, 0])
	var b: Array = system_def(to_id).get("galaxy", [0, 0])
	var dist := Vector2(float(a[0]), float(a[1])).distance_to(Vector2(float(b[0]), float(b[1])))
	var reach := JUMP_RANGE + EmpireRules.modifier(self, faction_id, "jump_range")
	return maxi(1, ceili(dist / maxf(reach, 1.0)))


## Jump points of a system (map cells).
func gates_of(system_id: String) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for c in state.grid.cells():
		if state.grid.terrain_at(c) == "jump_point" and system_at(c) == system_id:
			out.append(c)
	return out


## Whether the fleet stands at (next to) one of its system's jump points.
func at_gate(fleet: Fleet) -> bool:
	if fleet.in_transit():
		return false
	for n in state.grid.cells_within(fleet.cell, 1):
		if state.grid.has_cell(n) and state.grid.terrain_at(n) == "jump_point":
			return true
	return false


## Whether a faction's fleets may use the jump gates. A campaign's "jump_tech" (Hyperdrive) gates
## them for the major powers; raiders, traders and other lesser powers always know the way.
func can_jump(faction_id: String) -> bool:
	var tech := str(campaign.get("jump_tech", ""))
	if tech.is_empty() or state.faction(faction_id).get("role", "major") != "major":
		return true
	return state.known_techs(faction_id).has(tech)


func jump_error(cmd: JumpCommand) -> String:
	if not is_sector():
		return "There are no jump gates here"
	var fleet: Fleet = state.fleets.get(cmd.fleet_id)
	if fleet == null or fleet.owner != cmd.faction_id:
		return "Not your fleet"
	if fleet.in_transit():
		return "Already in transit"
	if not can_jump(fleet.owner):
		var tech := str(campaign.get("jump_tech", ""))
		return "Research %s to use the jump gates" % data.techs.get(tech, {}).get("name", tech)
	if fleet.moves_left <= 0:
		return "No moves left this turn"
	if not at_gate(fleet):
		return "Fly to the system's jump gate first"
	if system_def(cmd.system_id).is_empty() or not knows_system(cmd.faction_id, cmd.system_id):
		return "Unknown system"
	if cmd.system_id == system_at(fleet.cell):
		return "Already in that system"
	return ""


func _do_jump_command(cmd: JumpCommand) -> void:
	var fleet: Fleet = state.fleets[cmd.fleet_id]
	var from := system_at(fleet.cell)
	var turns := jump_turns(fleet.owner, from, cmd.system_id)
	fleet.transit = {"from": from, "to": cmd.system_id, "depart": state.turn_number, "arrive": state.turn_number + turns}
	fleet.order = {}
	emit({"type": GalaxyEvents.FLEET_JUMPED, "fleet": fleet.id, "from": from, "to": cmd.system_id,
			"arrive": state.turn_number + turns, "cell": fleet.cell})
	fleet.cell = TRANSIT_CELL
	fleet.moves_left = 0
	_update_blockades()


## Fleets whose transit is over come out beside a jump point of their target system.
func _arrive_fleets(faction_id: String) -> void:
	for fleet in state.fleets_of(faction_id):
		if not fleet.in_transit() or int(fleet.transit["arrive"]) > state.turn_number:
			continue
		var to: String = fleet.transit["to"]
		var straight: bool = fleet.transit.has("warband") or fleet.transit.has("planet")  # not by the gate (WarbandRules)
		var cell := WarbandRules.arrival_cell(self, fleet) if straight else _arrival_cell(to)
		if cell == TRANSIT_CELL:
			fleet.transit["arrive"] = state.turn_number + 1  # the gate is jammed: try again next turn
			continue
		var warband := str(fleet.transit.get("warband", ""))
		fleet.transit = {}
		fleet.cell = cell
		_learn_systems_near(faction_id, to)
		emit({"type": GalaxyEvents.FLEET_ARRIVED, "fleet": fleet.id, "system": to, "cell": cell})
		_reveal_around(fleet)
		WarbandRules.arrived(self, fleet, warband)


func _arrival_cell(system_id: String) -> Vector2i:
	for g in gates_of(system_id):
		var seen := {g: true}
		var frontier: Array[Vector2i] = [g]
		var i := 0
		while i < frontier.size() and i < 60:
			var c := frontier[i]
			i += 1
			for n in state.grid.neighbors(c):
				if seen.has(n) or not state.grid.is_passable(n) or system_at(n) != system_id:
					continue
				seen[n] = true
				if state.fleet_at(n) == null and state.planet_at(n) == null:
					return n
				frontier.append(n)
	return TRANSIT_CELL


## Learns the systems within KNOW_RADIUS galaxy units of `system_id` (and that one).
func _learn_systems_near(faction_id: String, system_id: String) -> void:
	var known: Dictionary = state.known_systems.get_or_add(faction_id, {})
	var here: Array = system_def(system_id).get("galaxy", [0, 0])
	for s: Dictionary in systems():
		var g: Array = s["galaxy"]
		if s["id"] == system_id or Vector2(float(g[0]), float(g[1])).distance_to(Vector2(float(here[0]), float(here[1]))) <= KNOW_RADIUS:
			if not known.has(s["id"]):
				known[s["id"]] = true
				emit({"type": GalaxyEvents.SYSTEM_CHARTED, "faction": faction_id, "system": s["id"]})


## Turns before an arrival that a jump gate visibly wakes up: anyone holding a world in the
## system sees it, though not who is coming or how many (Gate Monitoring tells them that, and earlier).
const GATE_WAKE_TURNS := 2


## Systems whose jump gate is waking for `viewer`: {system id: earliest arrival turn} for every fleet
## (not the viewer's own) due within GATE_WAKE_TURNS at a system where the viewer holds a world.
## Fleets the viewer can already see in transit are included too (their gate wakes all the same).
func gate_activity(viewer: String) -> Dictionary:
	var out := {}
	if not is_sector():
		return out
	var mine := {}
	for p in state.planets_of(viewer):
		mine[p.system_id] = true
	for f: Fleet in state.fleets.values():
		if not f.in_transit() or f.owner == viewer or f.transit.has("warband") or f.transit.has("planet"):
			continue
		var to := str(f.transit.get("to", ""))
		var arrive := int(f.transit.get("arrive", 0))
		if mine.has(to) and arrive - state.turn_number <= GATE_WAKE_TURNS:
			out[to] = mini(int(out.get(to, arrive)), arrive)
	return out


## Whether `viewer` can see a fleet in transit: its own, an ally's (trade partner), any with
## transit_intel 2, or one heading for a system where the viewer holds something with transit_intel 1.
func sees_transit(viewer: String, fleet: Fleet) -> bool:
	if fleet.owner == viewer:
		return true
	if fleet.transit.has("warband"):
		var band: Dictionary = state.warbands.get(fleet.transit["warband"], {})
		return not band.is_empty() and band["target"] == viewer and WarbandRules.intel(self, viewer, band) >= 2
	if TradeRules.has_pact(state, viewer, fleet.owner):
		return true
	if state.aid.get(fleet.id, {}).get("for", "") == viewer:
		return true  # help on the way
	var level := int(EmpireRules.modifier(self, viewer, "transit_intel"))
	if level >= 2:
		return true
	if level >= 1:
		for p in state.planets_of(viewer):
			if p.system_id == fleet.transit.get("to", ""):
				return true
	return false


func _reveal_around(fleet: Fleet) -> void:
	var explored: Dictionary = state.explored[fleet.owner]
	var seen := {}
	for c in state.grid.cells_within(fleet.cell, fleet_sensor(fleet)):
		explored[c] = true
		seen[c] = true
	_record_intel(fleet.owner, seen)
	_find_wonders(fleet.owner, seen, fleet)
	_update_survey(fleet.owner)


## After something charted hexes all at once (a legacy card).
func find_wonders_seen(faction_id: String) -> void:
	_find_wonders(faction_id, state.explored[faction_id])


## Wonders of space (data/strategic/wonders.json) a faction sets eyes on: every power that finds one is
## told; the first in the whole sector to find it also gets its "first" rewards.
func _find_wonders(faction_id: String, seen: Dictionary, fleet: Fleet = null) -> void:
	if state.faction(faction_id).get("role", "major") != "major":
		return
	for w: Dictionary in state.wonders.values():
		if w["found"].has(faction_id) or not seen.has(w["cell"]):
			continue
		w["found"][faction_id] = state.turn_number
		var first: bool = str(w["first"]).is_empty()
		var rewards := {}
		if first:
			w["first"] = faction_id
			rewards = data.wonders.get(w["kind"], {}).get("first", {}).duplicate(true)
			_grant(faction_id, rewards, fleet, w["cell"])
		emit({"type": GalaxyEvents.WONDER_FOUND, "faction": faction_id, "wonder": w["kind"], "cell": w["cell"],
				"first": first, "rewards": rewards, "fleet": fleet.id if fleet != null else ""})


## Surveys (campaigns with "survey": true): a major power learns a body's traits once one of its
## ships has been at or next to it, or it holds the body or has ships working there.
func _update_survey(only_faction: String = "") -> void:
	if not campaign.get("survey", false):
		return
	for f in state.factions:
		var fid: String = f["id"]
		if (not only_faction.is_empty() and fid != only_faction) or f.get("role", "major") != "major" or state.is_eliminated(fid):
			continue
		var known: Dictionary = state.surveyed.get_or_add(fid, {})
		var fleets := state.fleets_of(fid)
		for p: Planet in state.planets.values():
			if known.has(p.id):
				continue
			var seen := p.owner == fid
			for fl in fleets:
				if seen:
					break
				seen = state.grid.distance(fl.cell, p.cell) <= 1
			for c in p.civilians:
				seen = seen or c["owner"] == fid
			if not seen:
				continue
			known[p.id] = true
			if p.owner != fid:
				var traits: Array = []
				for b in p.bodies:
					traits.append_array(b["traits"])
				emit({"type": GalaxyEvents.BODY_SURVEYED, "faction": fid, "planet": p.id, "traits": traits})


func _update_explored() -> void:
	for f in state.factions:
		var explored: Dictionary = state.explored[f["id"]]
		var vis := visible_cells(f["id"])
		for c: Vector2i in vis:
			explored[c] = true
		_record_intel(f["id"], vis)
		_find_wonders(f["id"], vis)
	_update_survey()
	_detect_contacts()


## First contact: the first time a fleet or system of one faction is in view of the other
## (either way round), the pair is recorded in state.met and FIRST_CONTACT is emitted once.
## Cheap once everyone has met (it returns before computing any vision).
func _detect_contacts() -> void:
	var seen := {}
	for i in state.factions.size():
		for j in range(i + 1, state.factions.size()):
			var a: String = state.factions[i]["id"]
			var b: String = state.factions[j]["id"]
			if state.has_met(a, b) or state.is_eliminated(a) or state.is_eliminated(b):
				continue
			for id in [a, b]:
				if not seen.has(id):
					seen[id] = visible_cells(id)
			if _sees_any(seen[a], b) or _sees_any(seen[b], a):
				state.met[GalaxyState.relation_key(a, b)] = state.turn_number
				emit({"type": GalaxyEvents.FIRST_CONTACT, "factions": [a, b]})


func _sees_any(vis: Dictionary, faction_id: String) -> bool:
	for f in state.fleets_of(faction_id):
		if not f.in_transit() and vis.has(f.cell):
			return true
	for p in state.planets_of(faction_id):
		if vis.has(p.cell):
			return true
	return false


## A faction with no fleets and no planets is out; last one standing wins.
## If the survivors are all at peace with each other, the war is over and the
## highest score wins.
func _check_eliminations() -> void:
	if state.is_over:
		return
	for f in state.factions:
		var fid: String = f["id"]
		if fid in state.eliminated:
			continue
		if f.get("dormant", false):
			continue
		if state.fleets_of(fid).is_empty() and state.planets_of(fid).is_empty() and not _has_deployed_civilians(fid):
			state.eliminated.append(fid)
			emit({"type": GalaxyEvents.FACTION_ELIMINATED, "faction": fid})
	# Only major powers play to win: barbarians and minor powers neither win
	# nor keep the game going.
	var remaining: Array[String] = []
	for f in state.factions:
		if f["id"] not in state.eliminated and f.get("role", "major") == "major":
			remaining.append(f["id"])
	# Scenario goal: {"victory": {"eliminate": faction id}} ends the game, won by
	# the strongest surviving major power, once that faction is gone.
	var target: String = campaign.get("victory", {}).get("eliminate", "")
	if not target.is_empty():
		if target in state.eliminated:
			var winner := ""
			for f in remaining:
				if winner.is_empty() or EmpireRules.score(self, f) > EmpireRules.score(self, winner):
					winner = f
			_finish(winner, "objective")
		elif remaining.is_empty():
			_finish("", "elimination")
		return
	# A tech goal (Act 1: Hyperdrive) is the only way to win; losing everything ends it.
	if not VictoryRules.tech_goal(self).is_empty():
		if remaining.is_empty():
			_finish("", "elimination")
		return
	if remaining.size() <= 1:
		_finish(remaining[0] if remaining.size() == 1 else "", "elimination")
		return
	# The last powers standing are all long-standing allies: they win together.
	var bloc := true
	for a in remaining:
		for b in remaining:
			if a < b and DiplomacyRules.alliance_age(state, a, b) < DiplomacyRules.JOINT_VICTORY_TURNS:
				bloc = false
	if bloc:
		var lead := ""
		for f in remaining:
			if lead.is_empty() or EmpireRules.score(self, f) > EmpireRules.score(self, lead):
				lead = f
		_finish(lead, "alliance")
		return
	if not VictoryRules.enabled(self, "peace"):
		return
	for a in remaining:
		for b in remaining:
			if state.at_war(a, b):
				return
	var best := ""
	for f in remaining:
		if best.is_empty() or EmpireRules.score(self, f) > EmpireRules.score(self, best):
			best = f
	_finish(best, "peace")


func _finish(winner: String, reason: String) -> void:
	state.is_over = true
	state.winner = winner
	state.victory_reason = reason
	state.co_winners = DiplomacyRules.victory_partners(state, winner) if not winner.is_empty() else []
	emit({"type": GalaxyEvents.CAMPAIGN_ENDED, "winner": winner, "reason": reason, "co_winners": state.co_winners})


func _flush() -> Array[Dictionary]:
	if StoryRules.enabled(self):
		StoryRules.update(self)
	FleetNames.settle_all(self)
	var out := _events
	_events = []
	return out
