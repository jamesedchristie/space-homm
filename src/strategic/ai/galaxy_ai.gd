class_name GalaxyAI
extends RefCounted
## Rule-based strategic AI. Plays fair: it uses the same fog-of-war queries as
## the player, so it only reacts to enemy fleets it can see.
## Each turn it first answers any galactic event (scoring each choice), then
## runs its empire (one command at a time):
##   research along a priority road (growth and economy first, then the eras,
##   then the road to the Ascension Gate); give every idle planet something to
##   build (ships when outgunned and the upkeep is affordable, megaprojects when
##   unlocked, growth/academy/exchange buildings otherwise); then diplomacy
##   (make peace with AI factions that will accept, declare war on hated weak ones).
## Then per fleet, in order:
##   1. Attack a visible fleet it is at war with and strong enough to beat.
##   2. If badly damaged, go home to the nearest friendly planet to repair;
##      a small fleet without a commander joins a friendly fleet within reach.
##   3. With a ready commander, investigate the nearest known anomaly (mission).
##   3b. Pick up a known discovery within 4 systems.
##   4. Otherwise head for the nearest enemy system it can take, skipping systems whose
##      defenses are too strong for it. Colonies need a Troop Transport: fleets pick one up first.
## Civilian ships (major powers): colony ships found the capital at once and then settle the
## best habitable world in reach; constructors develop bodies in the systems it holds and claim
## nearby empty ones as outposts; troop transports go to systems its warfleets are blockading.
## Civilian-only fleets keep away from visible warships.
## One move per fleet per turn, then it ends the turn.
##
## Personality: a campaign faction's "ai" entry can override attack_ratio,
## hunt_range, retreat_hull_ratio and war_ratio (how much stronger than a peaceful
## neighbour it must be before declaring war), e.g. cautious traders, reckless raiders.
## A rolled temperament (DiplomacyRules.TEMPERAMENTS) sets its war and alliance habits instead.

## Attack only if our strength is at least this multiple of theirs (default).
const ATTACK_RATIO := 0.9
const RETREAT_HULL_RATIO := 0.5
## Only hunt enemy fleets this close; further away, go take planets instead.
const HUNT_RANGE := 5
## Fleets smaller than this wait at their shipyard while a ship is being built
## there, instead of trickling out one ship at a time.
const MUSTER_SIZE := 3
## A warband this close to its target goes through whatever stands beside it.
const STRIKE_RANGE := 4
## Build order for economy buildings.
const BUILD_PRIORITY := ["colony", "mining_base", "gas_refinery", "research_station", "hydroponic_farm", "trade_hub",
		"defense_platform", "academy", "planetary_shield", "commerce_exchange", "orbital_habitat", "fleet_academy",
		"sensor_array", "jump_gate", "shipyard"]
## Buildings worth buying while saving up for a megaproject (they pay for themselves).
const SAVING_OK := ["colony", "mining_base", "gas_refinery", "research_station", "hydroponic_farm", "trade_hub",
		"academy", "commerce_exchange"]
## Megaprojects in the order the AI wants them.
const MEGAPROJECT_PRIORITY := ["ascension_gate", "grand_archive", "stellar_forge", "galactic_exchange", "fleet_command_nexus"]
## Techs in the order the AI likes them; anything not listed comes after, cheapest first.
const RESEARCH_PRIORITY := ["hydroponics", "automated_mining", "trade_protocols", "deep_space_sensors", "reinforced_hulls",
		"improved_drives", "colonial_medicine", "shield_harmonics", "terraforming", "orbital_defenses", "cryogenic_labs",
		"scientific_method", "strike_wings", "arcology_planning", "heavy_hulls", "galactic_commerce", "asteroid_refining", "logistics_corps",
		"archival_science", "orbital_habitats", "targeting_computers", "ion_weapons", "stellar_engineering", "deflector_grids", "exotic_physics",
		"fleet_doctrine", "field_repairs", "deep_core_taps", "quantum_computing", "nanofabrication", "genetic_uplift",
		"interstellar_banking", "ascension_theory", "capital_ships", "battleships", "command_doctrine"]
## In a campaign won by a tech, or while the AI still lacks the campaign's jump tech (Hyperdrive),
## the research economy comes first, then the road to that tech, then everything else in the usual order.
const GOAL_ECONOMY := ["automated_mining", "deep_space_sensors", "cryogenic_labs", "hydroponics", "scientific_method"]
## Researched first while a stronger enemy is at war with the AI.
const MILITARY_TECHS := ["reinforced_hulls", "shield_harmonics", "strike_wings", "targeting_computers", "heavy_hulls", "orbital_defenses", "ion_weapons"]
## Keep this much net credit income after paying for a new ship's upkeep.
const UPKEEP_MARGIN := 2
## A rich empire (this much in stock) builds ships up to FLEET_BASE + FLEET_PER_COLONY per colony.
const RICH_CREDITS := 140
## Rushing (RushRules): pay when the price is at most this share of what the treasury has to spare. More for
## warships while an enemy is about as strong as we are, and for a first shipyard.
const RUSH_SHARE := 0.1
const RUSH_SHARE_URGENT := 0.4
const RICH_ALLOYS := 90
const FLEET_BASE := 5
const FLEET_PER_COLONY := 2
## ... and one more for every this much of both credits and alloys banked, so money turns into fleets
## instead of piling up.
const FLEET_PER_BANKED := 150
## Opportunistic war: the AI attacks a peaceful major power this much weaker than itself.
const WAR_STRENGTH_RATIO := 2.5
const WAR_MIN_TURN := 45
## Balance of power: from CONTAIN_MIN_TURN the runaway score leader (this many times
## the AI's own score) faces war from everyone who is not allied to it.
const CONTAIN_RATIO := 2.0
const CONTAIN_MIN_TURN := 60
## A rival this close to the Ascension Gate (science progress 0..1) gets everyone's attention.
const SCIENCE_ALARM := 0.7

## A commander this seasoned crosses the gates to raid a raider den.
const REMOTE_OP_LEVEL := 3

## Fleets of at most this many ships scout when they have nothing else to do.
const SCOUT_SIZE := 2
## They look for unexplored space within this many systems.
const EXPLORE_RANGE := 9
## Colony ships and constructors only target systems this close to a system the faction holds.
const CIVILIAN_RANGE := 7
## Unarmed fleets stay away from visible enemy warfleets this close.
const CIVILIAN_DANGER := 3
## Most constructors a faction keeps (1 + one per this many systems, at most the cap).
const CONSTRUCTORS_PER_SYSTEMS := 3
const MAX_CONSTRUCTORS := 4
## What a development is worth to the AI, per resource (research counts most).
const YIELD_WEIGHTS := {"credits": 1.0, "alloys": 1.2, "research": 1.5,
		"volatiles": 1.5, "rare_elements": 2.0, "exotic_matter": 3.0}
## A strategic resource the faction needs for its goal (Hyperdrive's exotic matter, a wanted wonder)
## and lacks counts this many times more when choosing jobs.
const NEED_WEIGHT := 4.0
## Below this many rare elements in store, mines that dig them count a bit more (warships need them).
const RARE_LOW := 12
## System-scale campaigns (the whole map is one star system, every body its own Planet): every body
## is in reach, any marginal world is worth a colony, and idle warfleets chart the system.
const SYSTEM_CIVILIAN_RANGE := 99
const SYSTEM_COLONY_SCORE := 4.0
const COLONY_SCORE := 9.0
## Space stations: how far from our colonies to look for a site, the site score (SiteRules.survey) worth
## a Colony Ship, and what a station is worth before its surroundings, on the scale worlds are judged by.
const STATION_RADIUS := 6
const STATION_WORTH := 9.0
## ...and what a settler already waiting for a home puts up with.
const STATION_LAST_RESORT := 4.0
const STATION_BASE := 7.0
## A module has to be worth this much (ModuleRules.best_cell "value") to be built.
const MODULE_WORTH := 2.5
## Ship classes (choose_warship): every role's floor share of the wanted mix, how much a
## role the fleet is short of counts, and how much bigger hulls are preferred (exponent on hp).
const MIX_FLOOR := 0.25
const DEFICIT_WEIGHT := 2.0
const SIZE_WEIGHT := 0.35

var _turn_key := ""
## fleet id -> system id a civilian fleet is heading for (so two don't pick the same one).
var _targets := {}
var _done := {}
## "fleet:anomaly:mission" keys this AI has already sent a fleet to (so a
## declined or failed mission isn't retried forever).
var _tried := {}
var _planned := {}  # planet ids given a build order this turn
var _diplomacy_done := false
## Sector campaigns: fleet id -> the star system it wants to jump to (set by _step_towards).
var _jump_wish: Dictionary = {}
## strategic_need per faction, worked out once a turn.
var _needs := {}


## Visible cells per faction, memoised for one decide() call (vision is costly and many
## helpers ask for it while nothing changes).
var _vis_memo: Dictionary = {}
## Fleet id -> the hex a settler is going to found a station on; and this turn's list of good sites.
var _sites := {}
var _site_memo := {}


func _vis(engine: GalaxyEngine, faction_id: String) -> Dictionary:
	if not _vis_memo.has(faction_id):
		_vis_memo[faction_id] = engine.visible_cells(faction_id)
	return _vis_memo[faction_id]


func decide(engine: GalaxyEngine) -> GalaxyCommand:
	_vis_memo.clear()
	var faction_id := engine.current_faction_id()
	var key := "%d:%s" % [engine.state.turn_number, faction_id]
	if key != _turn_key:
		_turn_key = key
		_done.clear()
		_planned.clear()
		_diplomacy_done = false
		_needs.clear()
	if not engine.state.pending_delve.is_empty() and engine.state.pending_delve["faction"] == faction_id:
		return DelveCommand.new(faction_id, DelveRules.ai_choice(engine))
	if not engine.state.pending_event.is_empty() and engine.state.pending_event["faction"] == faction_id:
		return ResolveEventCommand.new(faction_id, choose_event_choice(engine))
	var legacy := RenownRules.ai_pick(engine, faction_id) if RenownRules.enabled(engine) else ""
	if not legacy.is_empty():
		return ChooseLegacyCommand.new(faction_id, legacy)
	var alarm := WarbandRules.ai_command(engine, faction_id)
	if alarm != null:
		return alarm
	var offer := TraderRules.pending_offer(engine, faction_id)
	if not offer.is_empty():
		return DiplomacyCommand.new(faction_id, offer["trader"], "accept_route")  # (when autoplaying a player)
	var empire_cmd := _empire_command(engine, faction_id)
	if empire_cmd != null:
		return empire_cmd
	var assign := _assign_hero(engine, faction_id)
	if assign != null:
		return assign
	for fleet in engine.state.fleets_of(faction_id):
		if _done.has(fleet.id) or fleet.moves_left <= 0 or engine.state.trade_visits.has(fleet.id):
			continue  # (a visiting freighter flies itself: TraderRules)
		var detach := _detach_workers(engine, fleet)
		if detach != null:
			return detach
		# Blockading an enemy system without troops: strip it while we wait.
		if engine.raid_error(faction_id, fleet.id).is_empty():
			_done[fleet.id] = true
			return RaidCommand.new(faction_id, fleet.id)
		if TraderRules.convoy_error(engine, faction_id, fleet.id).is_empty():
			_done[fleet.id] = true
			return TradeConvoyCommand.new(faction_id, fleet.id)
		var op := _operation(engine, fleet)
		if not op.is_empty():
			_done[fleet.id] = true
			return OperationCommand.new(faction_id, fleet.id, op["mission"], op["planet"])
		_done[fleet.id] = true
		_jump_wish.erase(fleet.id)
		var dest := _civilian_destination(engine, fleet) if fleet.is_civilian_only(engine.data) \
				else choose_destination(engine, fleet)
		if _jump_wish.has(fleet.id) and engine.at_gate(fleet):
			var jump := JumpCommand.new(faction_id, fleet.id, _jump_wish[fleet.id])
			_jump_wish.erase(fleet.id)
			if engine.validate(jump).is_empty():
				return jump
		if dest != fleet.cell:
			return MoveFleetCommand.new(faction_id, fleet.id, dest)
	return EndFactionTurnCommand.new(faction_id)


func choose_destination(engine: GalaxyEngine, fleet: Fleet) -> Vector2i:
	_vis_memo.clear()
	var s := engine.state
	var data := engine.data
	var vis := _vis(engine, fleet.owner)
	var target: Variant = null

	# 0. Part of a warband: straight for its target, whatever the odds.
	var band := WarbandRules.band_of(engine, fleet.id)
	if not band.is_empty():
		var goal := WarbandRules.destination(engine, fleet, band)
		if goal == fleet.cell or band.get("sacked", false):
			return fleet.cell
		# In range of the world, or of whoever stands in the way: strike.
		var strike: Variant = null
		if s.grid.distance(fleet.cell, goal) <= STRIKE_RANGE:
			for c in engine.attack_targets(fleet.id):
				if strike == null or s.grid.distance(c, goal) < s.grid.distance(strike, goal):
					strike = c
		return strike if strike != null else _step_towards(engine, fleet, goal)
	# A warband is nearly at one of our worlds, or a friend's we came to help: stand beside it.
	if not fleet.has_workers(data) and not fleet.is_civilian_only(data):
		var post: Variant = WarbandRules.ai_post(engine, fleet)
		if post != null:
			return _step_towards(engine, fleet, post) if post != fleet.cell else fleet.cell
	# Sent to help an ally (DiplomacyRules aid): get to their home system first.
	var task: Dictionary = s.aid.get(fleet.id, {})
	if not task.is_empty() and not task.has("warband"):
		var ally_home := s.home_planet(task["for"])
		if ally_home != null and engine.system_at(fleet.cell) != ally_home.system_id:
			return _step_towards(engine, fleet, ally_home.cell)

	# 0a. A hero waiting without a command in this system: the strongest fleet without one fetches them.
	var waiting := _idle_hero_planet(engine, fleet)
	if waiting != null:
		return _step_towards(engine, fleet, waiting.cell)

	# 0b. A commander seasoned enough for a hero operation in this system: go and stand next to it.
	var op_target := _operation_target(engine, fleet)
	if op_target != null:
		return _step_towards(engine, fleet, TraderRules._berth(engine, op_target, fleet))

	# 1. Attack something we can beat.
	var my_strength := fleet.strength(data)
	var attack_ratio := personality(engine, fleet.owner, "attack_ratio", ATTACK_RATIO)
	var hunt_range := int(personality(engine, fleet.owner, "hunt_range", HUNT_RANGE))
	var quarry := VictoryRules.objective(engine)
	var major: bool = s.faction(fleet.owner).get("role", "major") == "major"
	var best_score := INF
	for other: Fleet in s.fleets.values():
		if not s.at_war(fleet.owner, other.owner) or not vis.has(other.cell):
			continue
		# A fleet parked at its own planet fights alongside the planet's platforms.
		var their_strength := other.strength(data)
		var their_ships: Array = other.ships.duplicate()
		var at := s.planet_at(other.cell)
		if at != null and at.owner == other.owner:
			their_strength += defense_strength(engine, at)
			for unit_id in EmpireRules.defense_units(engine, at):
				their_ships.append({"unit": unit_id})
		their_strength += SupportRules.strength(engine, other.cell, fleet.owner, other.owner, other.id)
		# Ship classes: a fleet that counters the target (strike craft against capital
		# ships, ...) fights above its weight, one that is countered below it.
		var mine_eff := my_strength * RoleRules.matchup(data, fleet.ships, their_ships)
		var theirs_eff := their_strength * RoleRules.matchup(data, their_ships, fleet.ships)
		if mine_eff < theirs_eff * attack_ratio:
			continue
		var d := s.grid.distance(fleet.cell, other.cell)
		# The faction a scenario is won by eliminating ("victory": {"eliminate"}) is hunted anywhere:
		# its last fleets would otherwise loiter out of range until the turn limit.
		if d > hunt_range and not (other.owner == quarry and major):
			continue
		# Nearest first, but a target this fleet counters counts as closer.
		var edge := clampf(mine_eff / maxf(theirs_eff, 1.0), 1.0, 3.0)
		var score := float(d) / edge
		if score < best_score:
			best_score = score
			target = other.cell

	# 1a. In a system-scale campaign the whole map is home: a visible enemy warfleet loitering next to one
	# of our bodies (it pins our unarmed workers down) is hunted wherever it is, if we can beat it.
	if target == null and engine.is_system_scale() and s.faction(fleet.owner).get("role", "major") == "major" \
			and not fleet.has_workers(data):
		var own := s.planets_of(fleet.owner)
		var best_threat := 1 << 30
		for other: Fleet in s.fleets.values():
			if not s.at_war(fleet.owner, other.owner) or not vis.has(other.cell) or other.is_civilian_only(data) \
					or not _near_any(s, other.cell, own, CIVILIAN_DANGER):
				continue
			var their := other.strength(data)
			var at := s.planet_at(other.cell)
			if at != null and at.owner == other.owner:
				their += defense_strength(engine, at)
			var d := s.grid.distance(fleet.cell, other.cell)
			if my_strength >= their * attack_ratio and d < best_threat:
				best_threat = d
				target = other.cell

	# 1b. A rival at war with us is building the Ascension Gate: everything that can goes there.
	# Even without troops, a blockade stops the build.
	if target == null and s.faction(fleet.owner).get("role", "major") == "major" and not fleet.has_workers(data):
		var best_gate := 1 << 30
		for p: Planet in s.planets.values():
			if p.owner.is_empty() or not s.at_war(fleet.owner, p.owner):
				continue
			if p.queue.get("kind", "") != "megaproject" or p.queue.get("item", "") != "ascension_gate":
				continue
			if p.blockade == fleet.owner:
				if p.cell == fleet.cell:
					return fleet.cell  # hold the blockade: the gate stays stalled while we're here
				continue
			var d := s.grid.distance(fleet.cell, p.cell)
			if d < best_gate and defense_strength(engine, p) <= my_strength * attack_ratio * 1.5:
				best_gate = d
				target = p.cell

	# Muster: wait for the ship under construction here.
	var here := s.planet_at(fleet.cell)
	if target == null and here != null and here.owner == fleet.owner and fleet.ship_total() < MUSTER_SIZE \
			and here.queue.get("kind", "") == "unit":
		return fleet.cell

	# 2. Retreat to repair.
	if target == null and fleet.hull_ratio(data) < personality(engine, fleet.owner, "retreat_hull_ratio", RETREAT_HULL_RATIO):
		var home := _nearest(s, fleet.cell, s.planets_of(fleet.owner))
		if home != null:
			if home.cell == fleet.cell:
				return fleet.cell
			target = home.cell

	# 2b. Regroup: a small fleet with nothing to attack joins a friendly fleet
	# it can reach this turn (bigger fleets win more battles).
	# (Barbarians don't: they raid in small packs.)
	var scouting: bool = s.faction(fleet.owner).get("role", "major") == "major" and fleet.ship_total() <= SCOUT_SIZE \
			and fleet.hero_id.is_empty() and _unexplored_target(engine, fleet, vis, my_strength, attack_ratio) != null
	if target == null and fleet.ship_total() < MUSTER_SIZE and fleet.hero_id.is_empty() and not scouting \
			and s.faction(fleet.owner).get("role", "major") != "barbarian":
		var reach := engine.reachable_for(fleet.id)
		var best_join: Fleet = null
		for other: Fleet in s.fleets_of(fleet.owner):
			if other != fleet and reach.has(other.cell) and engine.can_merge(fleet, other) and not other.has_workers(data) \
					and (best_join == null or other.ship_total() > best_join.ship_total()):
				best_join = other
		if best_join != null:
			return best_join.cell

	# 3. Investigate anomalies the fleet is ready for.
	var anomaly_key := ""
	if target == null:
		var best_a := 1 << 30
		var explored := engine.explored_cells(fleet.owner)
		for a: Dictionary in s.anomalies.values():
			var key := "%s:%s:%s" % [fleet.id, a["id"], a["mission"]]
			if _tried.has(key) or a.get("faction", "") not in ["", fleet.owner] or not explored.has(a["cell"]):
				continue
			if not _ready_for(engine, fleet, data.missions[a["mission"]]):
				continue
			var d := s.grid.distance(fleet.cell, a["cell"])
			if d < best_a and s.fleet_at(a["cell"]) == null:
				best_a = d
				target = a["cell"]
				anomaly_key = key

	# 3b. Grab a discovery nearby (salvage, signals, caches): cheap, often rich.
	if target == null:
		var best_find := 5
		var explored_cells := engine.explored_cells(fleet.owner)
		for d: Dictionary in s.discoveries.values():
			var dist := s.grid.distance(fleet.cell, d["cell"])
			if DelveRules.is_delve(engine, d):
				if not DelveRules.can_enter(engine, fleet) or fleet.hull_ratio(data) < 0.7:
					continue
				dist = maxi(dist - 4, 0)  # worth a longer trip
			if dist < best_find and explored_cells.has(d["cell"]) and s.fleet_at(d["cell"]) == null \
					and not _dangerous(engine, fleet, d["cell"], vis, my_strength, attack_ratio):
				best_find = dist
				target = d["cell"]

	# 4. Attack the nearest enemy system we can take. (Entering an empty system claims nothing now:
	# settlers do that.) Barbarians raid whatever others hold; minor powers stay close to home
	# (within 4 systems of their capital).
	var role: String = s.faction(fleet.owner).get("role", "major")
	if target == null:
		var candidates: Array[Planet] = []
		var from_sys := engine.system_at(fleet.cell) if engine.is_sector() else ""
		for p: Planet in s.planets.values():
			if p.owner == fleet.owner or not s.at_war(fleet.owner, p.owner):
				continue
			if not engine.reachable(fleet.owner, p.system_id, from_sys):
				continue
			if defense_strength(engine, p) + SupportRules.strength(engine, p.cell, fleet.owner, p.owner) \
					> my_strength * _vs_defenses(engine, fleet, p) * attack_ratio:
				continue
			if role == "minor":
				var capital := s.home_planet(fleet.owner)
				if capital != null and s.grid.distance(capital.cell, p.cell) > 4:
					continue
			candidates.append(p)
		# Barbarians strike within their hunting range; farther targets they leave alone.
		if role == "barbarian":
			# "raid_from": the opening turns are quiet; raiders only start hitting systems from then on.
			if s.turn_number < int(s.faction(fleet.owner).get("barbarian", {}).get("raid_from", 0)):
				candidates.clear()
			# In a sector they also jump out to raid systems a short trip away (Gate Monitoring sees them coming).
			var here_sys := engine.system_at(fleet.cell)
			candidates = candidates.filter(func(p: Planet) -> bool:
				if engine.is_sector() and p.system_id != here_sys:
					return engine.knows_system(fleet.owner, p.system_id) and engine.jump_turns(fleet.owner, here_sys, p.system_id) <= 2
				return s.grid.distance(fleet.cell, p.cell) <= hunt_range + 2)
		# A war over a border: the claimed system first.
		if role == "major":
			var claimed := candidates.filter(func(p: Planet) -> bool: return BorderRules.is_war_goal(s, fleet.owner, p))
			if not claimed.is_empty():
				candidates = claimed
		var planet := _nearest(s, fleet.cell, candidates)
		if planet != null:
			target = planet.cell
			# A colony falls only to landing troops: collect a transport on the way if one is near.
			if not planet.colonies().is_empty() and not fleet.has_role(data, "transport") and planet.blockade != fleet.owner:
				var reach_t := engine.reachable_for(fleet.id)
				for other: Fleet in s.fleets_of(fleet.owner):
					if other != fleet and other.has_role(data, "transport") and reach_t.has(other.cell) and engine.can_merge(fleet, other):
						return other.cell

	# 4b. Nothing we can take alone: if an enemy system would fall to this fleet and our strongest
	# other fleet together, the weaker of the two goes to join the stronger (assaults need mass).
	if target == null and role == "major" and not fleet.has_workers(data):
		var partner: Fleet = null
		for other: Fleet in s.fleets_of(fleet.owner):
			if other == fleet or other.has_workers(data) or not engine.can_merge(fleet, other):
				continue
			if partner == null or other.strength(data) > partner.strength(data):
				partner = other
		if partner != null and my_strength <= partner.strength(data):
			var combined := my_strength + partner.strength(data)
			for p: Planet in s.planets.values():
				if p.owner.is_empty() or p.owner == fleet.owner or not s.at_war(fleet.owner, p.owner):
					continue
				if defense_strength(engine, p) <= combined * attack_ratio:
					target = partner.cell
					break

	# 5. Nothing to fight: small fleets scout the unexplored space around the empire (settlers need
	# to know where the worlds are, and finding them is how the map opens up). In a system-scale
	# campaign any idle warfleet surveys: the bodies' traits only show once a ship has been close.
	if target == null and role == "major" and engine.is_system_scale() and not fleet.has_workers(data):
		target = _unsurveyed_target(engine, fleet, vis, my_strength, attack_ratio)
	if target == null and role == "major" and (fleet.ship_total() <= SCOUT_SIZE and fleet.hero_id.is_empty() \
			or engine.is_system_scale()):
		target = _unexplored_target(engine, fleet, vis, my_strength, attack_ratio)
	if target == null:
		return fleet.cell
	var dest := _step_towards(engine, fleet, target)
	if not anomaly_key.is_empty() and dest == target:
		_tried[anomaly_key] = true
	return dest


## The nearest passable cell nobody of ours has seen yet, within EXPLORE_RANGE of the fleet and not
## next to a visible threat; null when the neighbourhood is charted.
func _unexplored_target(engine: GalaxyEngine, fleet: Fleet, vis: Dictionary, my_strength: float, attack_ratio: float) -> Variant:
	var s := engine.state
	var explored := engine.explored_cells(fleet.owner)
	var best: Variant = null
	var best_d := EXPLORE_RANGE + 1
	for c in s.grid.cells_within(fleet.cell, EXPLORE_RANGE):
		if explored.has(c) or not s.grid.is_passable(c):
			continue
		var d := s.grid.distance(fleet.cell, c)
		# Prefer frontier cells close to home, then close to the fleet.
		if d < best_d and s.fleet_at(c) == null and not _dangerous(engine, fleet, c, vis, my_strength, attack_ratio):
			best_d = d
			best = c
	return best


## The nearest body the faction hasn't surveyed yet (system-scale campaigns), not next to a visible
## threat, or null. Flying next to it is enough.
func _unsurveyed_target(engine: GalaxyEngine, fleet: Fleet, vis: Dictionary, my_strength: float, attack_ratio: float) -> Variant:
	var s := engine.state
	var best: Variant = null
	var best_d := 1 << 30
	var from_sys := engine.system_at(fleet.cell) if engine.is_sector() else ""
	for p: Planet in s.planets.values():
		if engine.is_surveyed(fleet.owner, p) or (not p.owner.is_empty() and s.at_war(fleet.owner, p.owner)):
			continue
		if not engine.reachable(fleet.owner, p.system_id, from_sys):
			continue
		var d := s.grid.distance(fleet.cell, p.cell)
		if d < best_d and not _dangerous(engine, fleet, p.cell, vis, my_strength, attack_ratio):
			best_d = d
			best = p.cell
	return best


## The AI only takes missions its away team is ready for: a ready commander
## of at least the recommended level (or none needed, e.g. rescues).
func _ready_for(engine: GalaxyEngine, fleet: Fleet, mission: Dictionary) -> bool:
	if not mission.get("requires_hero", true):
		return true
	var commander := engine.state.active_commander(fleet)
	return commander != null and commander.level >= int(mission.get("recommended_level", 1))


## Furthest useful cell this turn on the way to target.
func _step_towards(engine: GalaxyEngine, fleet: Fleet, target: Vector2i) -> Vector2i:
	if engine.is_sector():
		# Another star system: head for this system's jump gate and jump (decide() issues the jump).
		var there := engine.system_at(target)
		var here := engine.system_at(fleet.cell)
		if there != here and not there.is_empty() and engine.reachable(fleet.owner, there, here):
			_jump_wish[fleet.id] = there
			if engine.at_gate(fleet):
				return fleet.cell
			var gates := engine.gates_of(here)
			if gates.is_empty():
				return fleet.cell
			target = gates[0]
			for g in gates:
				if engine.state.grid.distance(fleet.cell, g) < engine.state.grid.distance(fleet.cell, target):
					target = g
	var reach := engine.reachable_for(fleet.id)
	if reach.has(target):
		return target
	var attackable := engine.attack_targets(fleet.id, reach)
	var field := Pathfinding.distance_field(engine.state.grid, [target])
	var best_cell := fleet.cell
	var best_dist: int = field.get(fleet.cell, 1 << 30)
	for c: Vector2i in reach:
		if c in attackable:
			continue  # don't blunder into fleets we decided not to fight
		var d: int = field.get(c, 1 << 30)
		if d < best_dist:
			best_dist = d
			best_cell = c
	# One of our Jump Gates here: jump if the far side is clearly closer than where we'd get
	# this turn (a jump takes the whole turn).
	for g: Vector2i in engine.gate_destinations(fleet.id):
		var d: int = field.get(g, 1 << 30)
		if d + 3 < best_dist:
			best_dist = d
			best_cell = g
	return best_cell


## Whether a visible enemy fleet that would beat us sits within 3 of `cell`
## (don't wander off for salvage into the jaws of a raider pack).
func _dangerous(engine: GalaxyEngine, fleet: Fleet, cell: Vector2i, vis: Dictionary, my_strength: float,
		attack_ratio: float) -> bool:
	for other: Fleet in engine.state.fleets.values():
		if engine.state.at_war(fleet.owner, other.owner) and vis.has(other.cell) \
				and engine.state.grid.distance(other.cell, cell) <= 3 \
				and other.strength(engine.data) * attack_ratio > my_strength:
			return true
	return false


## A faction's AI setting from its campaign "ai" entry, or the default.
static func personality(engine: GalaxyEngine, faction_id: String, key: String, default: float) -> float:
	return float(engine.state.faction(faction_id).get("ai", {}).get(key, default))


## Effective hit points of a planet's defense platforms.
func defense_strength(engine: GalaxyEngine, planet: Planet) -> float:
	var total := 0.0
	for unit_id in EmpireRules.defense_units(engine, planet):
		var stats: Dictionary = engine.data.units[unit_id]["stats"]
		total += float(stats["max_hull"]) + float(stats["max_shields"]) * 0.5
	return total


## How hard the fleet hits a system's defenses (ship class counters: bombers torpedo stations).
func _vs_defenses(engine: GalaxyEngine, fleet: Fleet, planet: Planet) -> float:
	var defenders: Array = []
	for unit_id in EmpireRules.defense_units(engine, planet):
		defenders.append({"unit": unit_id})
	return RoleRules.matchup(engine.data, fleet.ships, defenders)


# --- Ship classes: what to build -------------------------------------------------

## Strength per ship class (RoleRules) of the warfleets of factions at war with this one
## that it can see right now (it plays fair: no peeking through the fog).
static func enemy_mix(engine: GalaxyEngine, faction_id: String) -> Dictionary:
	var s := engine.state
	var vis := engine.visible_cells(faction_id)
	var ships: Array = []
	for f: Fleet in s.fleets.values():
		if f.owner != faction_id and s.at_war(faction_id, f.owner) and vis.has(f.cell):
			ships.append_array(f.ships)
	var mix := RoleRules.composition(engine.data, ships)
	mix.erase("")
	mix.erase("civilian")
	return mix


## Strength per ship class of the faction's own warships, counting ships in its queues.
static func own_mix(engine: GalaxyEngine, faction_id: String) -> Dictionary:
	var ships: Array = []
	for f in engine.state.fleets_of(faction_id):
		ships.append_array(f.ships)
	for p in engine.state.planets_of(faction_id):
		if p.queue.get("kind", "") == "unit":
			ships.append({"unit": p.queue["item"]})
	var mix := RoleRules.composition(engine.data, ships)
	mix.erase("")
	mix.erase("civilian")
	return mix


## Which warship to build from `unit_ids`, given the enemy's mix and our own (class ->
## strength): units that counter what the enemy flies score higher, and so do roles the
## fleet is short of compared with that counter mix (every role keeps a floor share, so
## the navy stays mixed). Bigger hulls win ties (fleets hold at most six ships).
## Pure, so tests can call it directly. "" if nothing fits.
static func choose_warship(data: DataRegistry, unit_ids: Array, enemy: Dictionary, own: Dictionary) -> String:
	if unit_ids.is_empty():
		return ""
	var foe := enemy.duplicate()
	var foe_total := 0.0
	for cls: String in foe:
		foe_total += float(foe[cls])
	if foe_total <= 0.0:
		foe = {"strike": 1.0, "escort": 1.0, "capital": 1.0}  # nothing seen: a balanced guess
		foe_total = 3.0
	# Desired share of each role: a floor, plus the share of the enemy fleet it counters.
	var available := {}
	for id: String in unit_ids:
		var cls := RoleRules.class_of(data.units.get(id, {}))
		if cls in RoleRules.ROLES:
			available[cls] = true
	var desired := {}
	var desired_total := 0.0
	for role: String in available:
		var beaten := ""
		for target: String in RoleRules.COUNTER:
			if RoleRules.COUNTER[target] == role:
				beaten = target
		desired[role] = MIX_FLOOR + float(foe.get(beaten, 0.0)) / foe_total
		desired_total += float(desired[role])
	var own_total := 0.0
	for cls: String in own:
		if cls in RoleRules.ROLES:
			own_total += float(own[cls])
	var best := ""
	var best_score := -INF
	for id: String in unit_ids:
		var def: Dictionary = data.units.get(id, {})
		var cls := RoleRules.class_of(def)
		var counter := RoleRules.counter_value(data, def, foe)
		var deficit := 0.0
		if desired.has(cls):
			var have := float(own.get(cls, 0.0)) / own_total if own_total > 0.0 else 0.0
			deficit = float(desired[cls]) / desired_total - have
		var stats: Dictionary = def.get("stats", {})
		var size := pow(float(stats.get("max_hull", 1)) + float(stats.get("max_shields", 0)) * 0.5, SIZE_WEIGHT)
		var score := counter * counter * (1.0 + DEFICIT_WEIGHT * clampf(deficit, -0.4, 1.0)) * size
		if score > best_score:
			best_score = score
			best = id
	return best


## The warship option (from build_options) this faction should build now.
func _pick_ship(engine: GalaxyEngine, faction_id: String, options: Array[Dictionary]) -> Dictionary:
	if options.size() <= 1:
		return options[0] if not options.is_empty() else {}
	var ids: Array = []
	for o in options:
		ids.append(o["id"])
	var pick := choose_warship(engine.data, ids, enemy_mix(engine, faction_id), own_mix(engine, faction_id))
	for o in options:
		if o["id"] == pick:
			return o
	return options[0]


# --- Empire management --------------------------------------------------------

## Next research/production/diplomacy command for this turn, or null when done.
func _empire_command(engine: GalaxyEngine, faction_id: String) -> GalaxyCommand:
	var s := engine.state
	if s.research[faction_id]["current"] == "":
		var options := ResearchRules.available(engine, faction_id)
		if not options.is_empty():
			var pressed := _outgunned(engine, faction_id)
			var goal := VictoryRules.tech_goal(engine)
			if goal.is_empty() and not engine.can_jump(faction_id):
				goal = str(engine.campaign.get("jump_tech", ""))  # the jump gates first
			var road: Array[String] = VictoryRules.tech_path(engine, goal) if not goal.is_empty() else ([] as Array[String])
			var gate := ResearchRules.era_wanted(engine, faction_id, ResearchRules.era_of(engine, goal)) if not goal.is_empty() else 0
			var rank := func(t: String) -> int:
				var r := RESEARCH_PRIORITY.find(t) if t in RESEARCH_PRIORITY else 999
				if not road.is_empty():
					if t in GOAL_ECONOMY:
						r = GOAL_ECONOMY.find(t) - 300
					elif t in road:
						r = -200 + ResearchRules.era_of(engine, t)
					elif ResearchRules.era_of(engine, t) == gate:
						r = -100  # the goal's era is still closed: any tech of the era that opens it helps
				return r
			options.sort_custom(func(a: String, b: String) -> bool:
				var ra: int = rank.call(a)
				var rb: int = rank.call(b)
				if pressed:
					ra = MILITARY_TECHS.find(a) - 100 if a in MILITARY_TECHS else ra
					rb = MILITARY_TECHS.find(b) - 100 if b in MILITARY_TECHS else rb
				if ra != rb:
					return ra < rb
				return ResearchRules.cost(engine, a) < ResearchRules.cost(engine, b))
			return SetResearchCommand.new(faction_id, options[0])
	if s.faction(faction_id).get("role", "major") == "major":
		var civilian := _civilian_command(engine, faction_id)
		if civilian != null:
			return civilian
	for planet in s.planets_of(faction_id):
		if not planet.queue.is_empty() or _planned.has(planet.id):
			continue
		_planned[planet.id] = true
		var choice := choose_build(engine, planet)
		if not choice.is_empty():
			return QueueBuildCommand.new(faction_id, planet.id, choice["kind"], choice["id"], choice.get("body", ""))
	var rush := _rush_command(engine, faction_id)
	if rush != null:
		return rush
	if not _diplomacy_done:
		_diplomacy_done = true
		var deal := _diplomacy(engine, faction_id)
		if deal != null:
			return deal
		return _market_command(engine, faction_id)
	return null


## Rush a build the treasury can easily pay for (each system once a turn: a rushed build has nothing left
## to skip), or null.
func _rush_command(engine: GalaxyEngine, faction_id: String) -> GalaxyCommand:
	var s := engine.state
	if s.faction(faction_id).get("role", "major") != "major":
		return null
	var spare := int(s.resources[faction_id].get("credits", 0)) - RICH_CREDITS \
			- int(_megaproject_reserve(engine, faction_id).get("credits", 0))
	if spare <= 0:
		return null
	var pressed := _outgunned(engine, faction_id)
	for planet in s.planets_of(faction_id):
		if planet.queue.is_empty() or not RushRules.error(engine, planet).is_empty():
			continue
		var item: String = planet.queue["item"]
		var urgent: bool = pressed and planet.queue["kind"] == "unit" and not Fleet.is_civilian_unit(engine.data, item) \
				or item == "shipyard" and EmpireRules.lacks_shipyard(engine, faction_id)
		if RushRules.price(engine, planet) <= spare * (RUSH_SHARE_URGENT if urgent else RUSH_SHARE):
			return ManageQueueCommand.new(faction_id, planet.id, "rush")
	return null


## Market (TradeRules): sell a strategic resource piled far beyond any need; buy one the goal is
## short of when the treasury is flush.
const MARKET_SURPLUS := 150
func _market_command(engine: GalaxyEngine, faction_id: String) -> GalaxyCommand:
	if TradeRules.market_for(engine, faction_id).is_empty():
		return null
	var stock: Dictionary = engine.state.resources[faction_id]
	var need := _need_of(engine, faction_id)
	for k in DepositRules.strategic(engine.data):
		var have := int(stock.get(k, 0))
		if need.has(k) and int(stock.get("credits", 0)) > 400:
			var cmd := MarketCommand.new(faction_id, k, 5)
			if engine.validate(cmd).is_empty():
				return cmd
		elif have > MARKET_SURPLUS and not need.has(k):
			return MarketCommand.new(faction_id, k, -(have - MARKET_SURPLUS / 2))
	return null


## What an idle planet should build: a megaproject when one is unlocked (and
## this is a good site), ships when outgunned by the factions we are at war
## with and the upkeep is affordable, otherwise economy buildings, otherwise more ships.
func choose_build(engine: GalaxyEngine, planet: Planet) -> Dictionary:
	var faction_id := planet.owner
	var ships: Array[Dictionary] = []
	var buildings := {}
	var megaprojects := {}
	var modules: Array[Dictionary] = []
	var saving := false
	var collider: Dictionary = {}
	for option in EmpireRules.build_options(engine, planet):
		if option["id"] == "particle_collider":
			collider = option
		if option["kind"] == "megaproject":
			if option["ok"]:
				megaprojects[option["id"]] = option
			elif (EmpireRules.lacks_resources(option["reason"]) and not _hopeless(engine, faction_id, option["cost"])) \
					or option["reason"] == "Already building something":
				saving = true
			continue
		if not option["ok"] or _spends_reserve(engine, faction_id, option["cost"]):
			continue
		if option["kind"] == "unit":
			if not Fleet.is_civilian_unit(engine.data, option["id"]):
				ships.append(option)
		elif option["kind"] == ModuleRules.KIND:
			modules.append(option)
		else:
			var keep: Dictionary = buildings.get(option["id"], {})
			if keep.is_empty() or _body_pop(planet, option["body"]) > _body_pop(planet, keep["body"]):
				if _building_sensible(engine, planet, option):
					buildings[option["id"]] = option
	# Without any shipyard a faction can never rebuild its fleet: fix that first.
	if buildings.has("shipyard") and EmpireRules.lacks_shipyard(engine, faction_id):
		return buildings["shipyard"]
	# Exotic matter is all that stands between us and Hyperdrive and nothing yields it: this colony
	# builds a Particle Collider, saving up for it rather than buying more ships unless enemies are at the door.
	if not collider.is_empty() and _needs_collider(engine, faction_id):
		if collider["ok"]:
			return collider
		if EmpireRules.lacks_resources(collider["reason"]) and not _warships_near(engine, faction_id, planet.cell):
			return {}
	ships.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return engine.data.units[a["id"]]["stats"]["max_hull"] > engine.data.units[b["id"]]["stats"]["max_hull"])
	var mine := DiplomacyRules.military_strength(engine, faction_id)
	var theirs := 0.0
	for f in engine.state.factions:
		if engine.state.at_war(faction_id, f["id"]) and not engine.state.is_eliminated(f["id"]):
			theirs = maxf(theirs, DiplomacyRules.military_strength(engine, f["id"]))
	var threatened := mine < theirs * 0.9
	# Megaprojects: the best site is one of the most populous systems.
	if not megaprojects.is_empty() and _good_megaproject_site(engine, planet):
		for mp_id in MEGAPROJECT_PRIORITY:
			if megaprojects.has(mp_id):
				return megaprojects[mp_id]
	var reserve := _megaproject_reserve(engine, faction_id)
	saving = saving or not reserve.is_empty()

	var affordable_ships: Array[Dictionary] = ships.filter(func(o: Dictionary) -> bool:
		return _can_support(engine, faction_id, o["id"], threatened))
	if not affordable_ships.is_empty() and mine < theirs * 0.9 and (not saving or threatened):
		return _pick_ship(engine, faction_id, affordable_ships)
	var civilian_option := _choose_civilian_build(engine, planet, saving)
	if not civilian_option.is_empty():
		return civilian_option
	# A rich empire keeps a navy (as far as its upkeep allows) rather than hoarding.
	var stock: Dictionary = engine.state.resources[faction_id]
	var banked := mini(int(stock.get("credits", 0)), int(stock.get("alloys", 0)))
	var navy := FLEET_BASE + FLEET_PER_COLONY * EmpireRules.colony_count(engine, faction_id) + maxi(0, banked) / FLEET_PER_BANKED
	if not affordable_ships.is_empty() and _ship_count(engine, faction_id) < navy:
		if int(stock.get("credits", 0)) >= RICH_CREDITS + int(reserve.get("credits", 0)) \
				and int(stock.get("alloys", 0)) >= RICH_ALLOYS + int(reserve.get("alloys", 0)):
			return _pick_ship(engine, faction_id, affordable_ships)
	var module := _best_module(engine, planet, modules)
	if not module.is_empty() and (not saving or float(module["score"]) >= 4.0):
		return module
	for b_id in BUILD_PRIORITY:
		if buildings.has(b_id) and (not saving or b_id in SAVING_OK):
			return buildings[b_id]
	if not affordable_ships.is_empty() and mine < theirs * 1.5 and not saving:
		return _pick_ship(engine, faction_id, affordable_ships)
	return {}


## The module that would bring this colony the most where it could stand (a Bastion counts for more on
## a colony that has been fought over or sits by a gate), or {} if none is worth its price.
func _best_module(engine: GalaxyEngine, planet: Planet, options: Array[Dictionary]) -> Dictionary:
	var best := {}
	for o in options:
		var site := ModuleRules.best_cell(engine, planet, o["id"])
		if site.is_empty():
			continue
		var score := float(site["value"])
		if o["id"] == "garden_ring" and planet.population() < EmpireRules.pop_cap(engine, ModuleRules.colony_body(planet), planet.owner) - 2:
			score *= 0.4  # there is still room
		if score >= MODULE_WORTH and (best.is_empty() or score > float(best["score"])):
			best = o.duplicate()
			best["score"] = score
	return best


## Whether an enemy the faction is at war with has a navy about as strong as its own or stronger.
static func _outgunned(engine: GalaxyEngine, faction_id: String) -> bool:
	var mine := DiplomacyRules.military_strength(engine, faction_id)
	for f in engine.state.factions:
		if engine.state.at_war(faction_id, f["id"]) and not engine.state.is_eliminated(f["id"]) \
				and DiplomacyRules.military_strength(engine, f["id"]) * 1.2 > mine:
			return true
	return false


## Population of a body of the planet (0 if none).
static func _body_pop(planet: Planet, body_id: String) -> int:
	return EmpireRules.pop(planet.body(body_id)) if not body_id.is_empty() else 0


## Extra rules so the AI doesn't waste slots on buildings that do nothing for it yet.
func _building_sensible(engine: GalaxyEngine, planet: Planet, option: Dictionary) -> bool:
	var b := planet.body(option["body"])
	var faction_id := planet.owner
	match option["id"]:
		"hydroponic_farm":
			return not b.is_empty() and EmpireRules.pop(b) < EmpireRules.pop_cap(engine, b, faction_id) - 1
		"orbital_habitat":
			return not b.is_empty() and EmpireRules.pop(b) >= EmpireRules.pop_cap(engine, b, faction_id) - 1 and EmpireRules.pop(b) >= 4
		"fleet_academy":
			if EmpireRules.hero_xp_per_turn(engine, faction_id) > 0:
				return false
			for h in engine.state.heroes_of(faction_id):
				if h.is_ready() and not h.fleet_id.is_empty():
					return true
			return false
		"academy":
			return EmpireRules.pop(b) >= 2
		"particle_collider":
			return _needs_collider(engine, faction_id)
		"commerce_exchange":
			return EmpireRules.pop(b) >= 2
		"sensor_array":
			return engine.state.turn_number > 50 and int(engine.state.resources[faction_id].get("credits", 0)) > 250
		"planetary_shield":
			return int(engine.state.resources[faction_id].get("credits", 0)) > 200
		"defense_platform":
			return engine.state.turn_number > 15
		"jump_gate":
			# A handful of gates, spread far apart, once the treasury allows.
			if int(engine.state.resources[faction_id].get("credits", 0)) < 200:
				return false
			var gates := 0
			for p: Planet in engine.state.planets_of(faction_id):
				if engine.gate_kind(p) == "jump" or p.queue.get("item", "") == "jump_gate":
					gates += 1
					if engine.state.grid.distance(p.cell, planet.cell) < 8:
						return false
			return gates < 4
	return true


## Whether the faction should build a Particle Collider: the goal needs exotic matter, it yields
## none, and it has no collider standing or under construction.
func _needs_collider(engine: GalaxyEngine, faction_id: String) -> bool:
	if not _need_of(engine, faction_id).has("exotic_matter") or int(EmpireRules.income(engine, faction_id).get("exotic_matter", 0)) > 0:
		return false
	for p: Planet in engine.state.planets_of(faction_id):
		if p.queue.get("item", "") == "particle_collider" or p.backlog.any(func(x: Dictionary) -> bool: return x["item"] == "particle_collider"):
			return false
		for b: Dictionary in p.bodies:
			if "particle_collider" in b.get("buildings", []):
				return false
	return true


## A system worth hosting a megaproject: among the faction's most populous idle systems.
func _good_megaproject_site(engine: GalaxyEngine, planet: Planet) -> bool:
	var best := 0
	for p in engine.state.planets_of(planet.owner):
		best = maxi(best, p.population())
	return planet.population() * 10 >= best * 6


## The cost of the megaproject the faction wants next (unlocked, not built or
## started, still available), or {} if none: other spending should hold back for it.
func _megaproject_reserve(engine: GalaxyEngine, faction_id: String) -> Dictionary:
	for mp_id in MEGAPROJECT_PRIORITY:
		if not engine.data.megaprojects.has(mp_id) or not EmpireRules.megaproject_unlocked(engine, faction_id, mp_id) \
				or EmpireRules.megaproject_hidden(engine, mp_id):
			continue
		if EmpireRules.megaproject_site(engine, mp_id, faction_id) != null \
				or EmpireRules.megaproject_under_construction(engine, mp_id, faction_id) != null:
			continue
		if engine.data.megaprojects[mp_id].get("scope", "empire") == "galaxy" \
				and (EmpireRules.megaproject_site(engine, mp_id) != null or EmpireRules.megaproject_under_construction(engine, mp_id) != null):
			continue
		var cost := EmpireRules.cost_of(engine, engine.data.megaprojects[mp_id].get("cost", {}))
		if _hopeless(engine, faction_id, cost):
			continue  # it needs a strategic resource we don't produce: don't hoard for it (yet)
		return cost
	return {}


## Whether a cost needs a strategic resource the faction is short of and has no income of.
static func _hopeless(engine: GalaxyEngine, faction_id: String, cost: Dictionary) -> bool:
	var stock: Dictionary = engine.state.resources.get(faction_id, {})
	var income := {}
	for k: String in cost:
		if DepositRules.is_strategic(engine.data, k) and int(stock.get(k, 0)) < int(cost[k]):
			if income.is_empty():
				income = EmpireRules.income(engine, faction_id)
			if int(income.get(k, 0)) <= 0:
				return true
	return false


## Strategic resources the faction keeps back for its goal: the goal tech's "cost_resources" (Hyperdrive)
## once it's in sight (its era is open). {resource: amount}
static func strategic_reserve(engine: GalaxyEngine, faction_id: String) -> Dictionary:
	var goal := VictoryRules.tech_goal(engine)
	if goal.is_empty() or goal in engine.state.known_techs(faction_id) \
			or not ResearchRules.era_open(engine, faction_id, ResearchRules.era_of(engine, goal)):
		return {}
	return ResearchRules.resource_cost(engine, goal)


## Whether paying `cost` would eat into the strategic reserve.
static func _spends_reserve(engine: GalaxyEngine, faction_id: String, cost: Dictionary) -> bool:
	var reserve := strategic_reserve(engine, faction_id)
	if reserve.is_empty():
		return false
	var stock: Dictionary = engine.state.resources.get(faction_id, {})
	for k: String in cost:
		if reserve.has(k) and int(stock.get(k, 0)) - int(cost[k]) < int(reserve[k]):
			return true
	return false


## How much more the faction wants each strategic resource ({resource: multiplier}): what its goal tech
## or its wanted wonder needs and it hasn't got counts NEED_WEIGHT times; rare elements a little more
## while the store is low.
static func strategic_need(engine: GalaxyEngine, faction_id: String) -> Dictionary:
	var out := {}
	var stock: Dictionary = engine.state.resources.get(faction_id, {})
	var goal := VictoryRules.tech_goal(engine)
	var wants := {}
	if not goal.is_empty() and goal not in engine.state.known_techs(faction_id):
		wants = ResearchRules.resource_cost(engine, goal)
	for mp_id in MEGAPROJECT_PRIORITY:
		var def: Dictionary = engine.data.megaprojects.get(mp_id, {})
		if def.is_empty() or EmpireRules.megaproject_hidden(engine, mp_id) \
				or EmpireRules.megaproject_site(engine, mp_id, faction_id) != null:
			continue
		if not EmpireRules.megaproject_unlocked(engine, faction_id, mp_id) \
				and def.get("requires_tech", "") not in ResearchRules.available(engine, faction_id):
			continue
		for k: String in EmpireRules.cost_of(engine, def.get("cost", {})):
			if DepositRules.is_strategic(engine.data, k):
				wants[k] = maxi(int(wants.get(k, 0)), int(EmpireRules.cost_of(engine, def["cost"])[k]))
		break
	for k: String in wants:
		if int(stock.get(k, 0)) < int(wants[k]):
			out[k] = NEED_WEIGHT
	if int(stock.get("rare_elements", 0)) < RARE_LOW:
		out["rare_elements"] = maxf(float(out.get("rare_elements", 1.0)), 1.5)
	return out


static func _ship_count(engine: GalaxyEngine, faction_id: String) -> int:
	var n := 0
	for f in engine.state.fleets_of(faction_id):
		n += f.ship_total()
	return n


## Whether the faction can pay upkeep for another ship of this class (queued ships count).
func _can_support(engine: GalaxyEngine, faction_id: String, unit_id: String, desperate: bool) -> bool:
	if engine.state.faction(faction_id).get("role", "major") != "major":
		return true
	var queued := 0
	for p in engine.state.planets_of(faction_id):
		if p.queue.get("kind", "") == "unit":
			queued += EmpireRules.ship_upkeep(engine, p.queue["item"])
	var gross_after := EmpireRules.fleet_upkeep(engine, faction_id) + queued + EmpireRules.ship_upkeep(engine, unit_id)
	var income := EmpireRules.income(engine, faction_id)
	var net_after := int(income["gross_credits"]) - EmpireRules.upkeep_for(engine, faction_id, gross_after)
	var credits := int(engine.state.resources[faction_id].get("credits", 0))
	if desperate:
		return net_after >= -2 and credits >= 40
	return net_after >= UPKEEP_MARGIN and credits >= 0


# --- Civilian ships -----------------------------------------------------------

## Colony ships, constructors and troop transports the faction owns or is building: deployed, in fleets, queued.
func _civilian_count(engine: GalaxyEngine, faction_id: String, role: String) -> int:
	var n := 0
	for f in engine.state.fleets_of(faction_id):
		for ship in f.ships:
			if Fleet.role_of(engine.data, ship["unit"]) == role:
				n += 1
	for p: Planet in engine.state.planets.values():
		for c in p.civilians:
			if c["owner"] == faction_id and Fleet.role_of(engine.data, c["unit"]) == role:
				n += 1
		if p.owner == faction_id and p.queue.get("kind", "") == "unit" and Fleet.role_of(engine.data, p.queue["item"]) == role:
			n += 1
	return n


## A civilian build for an idle system, or {}: constructors while there is work for them,
## a colony ship while there is a world to settle, a transport once we are fighting for colonies.
func _choose_civilian_build(engine: GalaxyEngine, planet: Planet, saving: bool) -> Dictionary:
	var faction_id := planet.owner
	if planet.colonies().is_empty() or planet.is_blockaded() or engine.state.faction(faction_id).get("role", "major") != "major":
		return {}
	var options := {}
	for o in EmpireRules.build_options(engine, planet):
		if o["kind"] == "unit" and o["ok"] and Fleet.is_civilian_unit(engine.data, o["id"]):
			options[Fleet.role_of(engine.data, o["id"])] = o
	if options.is_empty():
		return {}
	var turn := engine.state.turn_number
	var systems := engine.state.planets_of(faction_id).size()
	var stock: Dictionary = engine.state.resources[faction_id]
	var rich := int(stock.get("credits", 0)) >= RICH_CREDITS
	# Work for constructors: undeveloped bodies in our systems and empty systems worth an outpost.
	if options.has("constructor") and not (saving and not rich):
		var want := mini(1 + systems / CONSTRUCTORS_PER_SYSTEMS + (1 if rich else 0), MAX_CONSTRUCTORS)
		var have := _civilian_count(engine, faction_id, "constructor")
		if have < want and _development_work(engine, faction_id) > have:
			return options["constructor"]
	if options.has("colony") and _civilian_count(engine, faction_id, "colony") == 0 and not (saving and not rich):
		if _net_income_ok(engine, faction_id) and (not _colony_targets(engine, faction_id).is_empty() \
				or not _station_site(engine, faction_id, planet.cell).is_empty()):
			return options["colony"]
	# A trade convoy once the gates are open and someone friendly is out there to sell to.
	if options.has("trade") and rich and engine.can_jump(faction_id) and _civilian_count(engine, faction_id, "trade") == 0 \
			and not TraderRules.convoy_targets(engine, faction_id).is_empty():
		return options["trade"]
	if options.has("transport") and turn >= 15 and _civilian_count(engine, faction_id, "transport") < 1 + _blockades_of(engine, faction_id):
		if _wants_troops(engine, faction_id):
			return options["transport"]
	return {}


func _net_income_ok(engine: GalaxyEngine, faction_id: String) -> bool:
	return int(EmpireRules.income(engine, faction_id)["credits"]) >= 0


func _blockades_of(engine: GalaxyEngine, faction_id: String) -> int:
	var n := 0
	for p: Planet in engine.state.planets.values():
		if p.blockade == faction_id:
			n += 1
	return n


## Whether the faction is fighting a power that holds colonies (or already blockades one): troops are worth having.
func _wants_troops(engine: GalaxyEngine, faction_id: String) -> bool:
	var s := engine.state
	for p: Planet in s.planets.values():
		if not p.owner.is_empty() and s.at_war(faction_id, p.owner) and not p.colonies().is_empty() \
				and s.faction(p.owner).get("role", "major") == "major" and s.faction(faction_id).get("role", "major") == "major":
			return true
	return false


## How many bodies could use a constructor right now (in own systems, or empty systems near them).
func _development_work(engine: GalaxyEngine, faction_id: String) -> int:
	var n := 0
	for p: Planet in _work_systems(engine, faction_id):
		n += SystemRules.development_targets(engine, p, faction_id).size()
	return n


## Own systems and the explored empty ones within CIVILIAN_RANGE of them. (In a system-scale campaign
## the bodies of the home system are charted from the start: every empty one counts.)
func _work_systems(engine: GalaxyEngine, faction_id: String) -> Array[Planet]:
	var s := engine.state
	var own := s.planets_of(faction_id)
	var explored := engine.explored_cells(faction_id)
	var system := engine.is_system_scale()
	var reach := SYSTEM_CIVILIAN_RANGE if system else CIVILIAN_RANGE
	var out: Array[Planet] = []
	for p: Planet in s.planets.values():
		if not engine.reachable(faction_id, p.system_id):
			continue
		if p.owner == faction_id or (p.owner.is_empty() and (system or explored.has(p.cell)) and _near_any(s, p.cell, own, reach)):
			out.append(p)
	return out


func _near_any(s: GalaxyState, cell: Vector2i, planets: Array[Planet], radius: int) -> bool:
	for q in planets:
		if s.grid.distance(cell, q.cell) <= radius:
			return true
	return false


## Where to found a space station: the best known site near one of our colonies (nearest to `from`
## first), good enough to be worth a Colony Ship: {"cell", "score"} or {}. Looked up once a turn.
func _station_site(engine: GalaxyEngine, faction_id: String, from: Vector2i, worth: float = STATION_WORTH) -> Dictionary:
	if not HexRules.enabled(engine):
		return {}
	var stamp := "%d:%s" % [engine.state.turn_number, faction_id]
	if _site_memo.get("stamp", "") != stamp:
		_site_memo = {"stamp": stamp, "sites": []}
		var tried := {}
		for p: Planet in engine.state.planets_of(faction_id):
			if not p.has_colony() or p.is_blockaded():
				continue
			var near := SiteRules.best_site(engine, faction_id, p.cell, STATION_RADIUS)
			if not near.is_empty() and float(near["score"]) >= STATION_LAST_RESORT and not tried.has(near["cell"]):
				tried[near["cell"]] = true
				_site_memo["sites"].append(near)
	var best := {}
	for site: Dictionary in _site_memo["sites"]:
		if float(site["score"]) < worth:
			continue
		if not SiteRules.found_error(engine, faction_id, site["cell"]).is_empty() or _warships_near(engine, faction_id, site["cell"]):
			continue
		var score := float(site["score"]) - 0.3 * engine.state.grid.distance(from, site["cell"])
		if best.is_empty() or score > float(best["score"]):
			best = {"cell": site["cell"], "score": score}
	return best


## Systems with a habitable body a colony ship could settle: [{"planet", "body", "score"}], best first.
func _colony_targets(engine: GalaxyEngine, faction_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for p in _work_systems(engine, faction_id):
		var best := _best_colony_body(engine, p, faction_id)
		if not best.is_empty():
			out.append({"planet": p, "body": best["body"], "score": best["score"]})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["score"] > b["score"])
	return out


## The habitable body worth settling in a system: {"body", "score"} or {}.
func _best_colony_body(engine: GalaxyEngine, planet: Planet, faction_id: String) -> Dictionary:
	var best: Dictionary = {}
	for b in SystemRules.colony_targets(engine, planet, faction_id):
		var score := float(EmpireRules.pop_cap(engine, b, faction_id)) + float(EmpireRules.colony_slots(engine, b, faction_id))
		# pop_cap and colony_slots count the traits; take back the ones we haven't surveyed.
		for t: String in b["traits"]:
			if t not in engine.known_traits(faction_id, planet, b):
				var hidden: Dictionary = engine.data.planet_traits.get(t, {})
				score -= float(hidden.get("pop_cap", 0)) + float(hidden.get("slots", 0))
		for t: String in engine.known_traits(faction_id, planet, b):
			var def: Dictionary = engine.data.planet_traits.get(t, {})
			score += float(def.get("pop_cap", 0)) + float(def.get("slots", 0)) + 2.0 * _yield_value(def.get("yields", {}))
		score += _yield_value(engine.data.body_types.get(b["type"], {}).get("bonus", {}))
		score += _yield_value(_extraction_of(engine, "colony", engine.known_deposits(faction_id, planet, b)),
				_need_of(engine, faction_id))
		if HexRules.enabled(engine):
			score += 0.5 * float(SiteRules.survey(engine, faction_id, planet.cell)["score"])
		if best.is_empty() or score > float(best["score"]):
			best = {"body": b, "score": score}
	return best


## Worth of a yield bundle; `scarcity` (resource -> multiplier) lifts what the faction is short of.
static func _yield_value(yields: Dictionary, scarcity: Dictionary = {}) -> float:
	var v := 0.0
	for k: String in yields:
		v += float(yields[k]) * float(YIELD_WEIGHTS.get(k, 1.0)) * float(scarcity.get(k, 1.0))
	return v


## Alloys are what builds ships and settlers: when credits pile up beyond them, alloys count for more.
func _scarcity(engine: GalaxyEngine, faction_id: String) -> Dictionary:
	var stock: Dictionary = engine.state.resources[faction_id]
	var out := {}
	if int(stock.get("alloys", 0)) < 120 and int(stock.get("credits", 0)) > int(stock.get("alloys", 0)) * 2:
		out["alloys"] = 2.2
	return out


## The best development a constructor could start in this system: {"body", "building", "value"} or {}.
func _best_job(engine: GalaxyEngine, planet: Planet, faction_id: String) -> Dictionary:
	var best: Dictionary = {}
	var need := _need_of(engine, faction_id)
	for target in SystemRules.development_targets(engine, planet, faction_id):
		var b: Dictionary = target["body"]
		for o: Dictionary in target["options"]:
			if not o["ok"]:
				continue
			var def: Dictionary = engine.data.buildings[o["id"]]
			var scarcity := _scarcity(engine, faction_id)
			var deposits := engine.known_deposits(faction_id, planet, b)
			var value := _yield_value(def.get("yields", {}), scarcity) + _yield_value(engine.data.body_types.get(b["type"], {}).get("bonus", {}), scarcity) \
					+ _yield_value_traits(engine, engine.known_traits(faction_id, planet, b)) \
					+ _yield_value(_extraction_of(engine, o["id"], deposits), need)
			var replaced: Array = b["buildings"].filter(func(x: String) -> bool: return x != "outpost")
			if not replaced.is_empty():
				# Building over a working development: only the gain counts.
				value = _yield_value(def.get("yields", {}), scarcity) + _yield_value(_extraction_of(engine, o["id"], deposits), need)
				for old: String in replaced:
					value -= _yield_value(engine.data.buildings[old].get("yields", {}), scarcity) \
							+ _yield_value(_extraction_of(engine, old, deposits), need)
			if o["id"] == "outpost":
				value = 0.5 if planet.owner.is_empty() else 0.0  # only worth it to claim an empty system
			if value <= 0.0:
				continue
			if best.is_empty() or value > float(best["value"]):
				best = {"body": b["id"], "building": o["id"], "value": value}
	return best


func _need_of(engine: GalaxyEngine, faction_id: String) -> Dictionary:
	if not _needs.has(faction_id):
		_needs[faction_id] = strategic_need(engine, faction_id)
	return _needs[faction_id]


## What a development would extract from these deposits per turn ({resource: amount}).
static func _extraction_of(engine: GalaxyEngine, building_id: String, deposits: Dictionary) -> Dictionary:
	return DepositRules.extraction(engine.data, {"buildings": [building_id], "deposits": deposits})


func _yield_value_traits(engine: GalaxyEngine, traits: Array[String]) -> float:
	var v := 0.0
	for t: String in traits:
		v += _yield_value(engine.data.planet_traits.get(t, {}).get("yields", {}))
	return v


## One order for a settler or worker standing in a system, or null. Every command is checked
## with the engine first, so the AI never submits something it would reject.
func _civilian_command(engine: GalaxyEngine, faction_id: String) -> GalaxyCommand:
	var s := engine.state
	for f in s.fleets_of(faction_id):
		# A settler that has reached its site founds the station.
		if not f.in_transit() and _sites.get(f.id, null) == f.cell and f.has_role(engine.data, "colony"):
			_sites.erase(f.id)
			for ship in f.ships:
				if Fleet.role_of(engine.data, ship["unit"]) == "colony":
					var cmd := _checked(engine, FoundStationCommand.new(faction_id, f.id, ship["uid"]))
					if cmd != null:
						return cmd
	var has_colony := EmpireRules.colony_count(engine, faction_id) > 0
	for planet: Planet in s.planets.values():
		var here := SystemRules.ships_here(engine, planet, faction_id)
		if here.is_empty():
			continue
		for entry in here:
			var ship: Dictionary = entry["ship"]
			if entry["role"] == "colony":
				var best := _best_colony_body(engine, planet, faction_id)
				if best.is_empty():
					if entry["deployed"] and (not _colony_targets(engine, faction_id).is_empty() \
							or not _station_site(engine, faction_id, planet.cell, STATION_LAST_RESORT).is_empty()):
						var cmd := _checked(engine, CivilianCommand.new(faction_id, planet.id, ship["uid"], CivilianCommand.DEPART))
						if cmd != null:
							return cmd
					continue
				# The first colony founds the capital wherever we stand; later ones settle good worlds only
				# (in a home system, any world will do: there is nowhere else to go yet).
				var good := SYSTEM_COLONY_SCORE if engine.is_system_scale() else COLONY_SCORE
				if not has_colony or float(best["score"]) >= good or planet.owner == faction_id:
					var cmd := _checked(engine, CivilianCommand.new(faction_id, planet.id, ship["uid"], CivilianCommand.FOUND, best["body"]["id"]))
					if cmd != null:
						return cmd
			elif entry["role"] == "constructor":
				if not ship.get("job", {}).is_empty():
					continue
				var job := _best_job(engine, planet, faction_id)
				if not job.is_empty():
					var cmd := _checked(engine, CivilianCommand.new(faction_id, planet.id, ship["uid"], CivilianCommand.JOB, job["body"], job["building"]))
					if cmd != null:
						return cmd
				if entry["deployed"] and _development_work(engine, faction_id) > 0:
					var cmd := _checked(engine, CivilianCommand.new(faction_id, planet.id, ship["uid"], CivilianCommand.DEPART))
					if cmd != null:
						return cmd
	return null


func _checked(engine: GalaxyEngine, cmd: GalaxyCommand) -> GalaxyCommand:
	return cmd if engine.validate(cmd).is_empty() else null


## Whether a visible enemy warfleet is close enough to `cell` to threaten unarmed ships there.
func _warships_near(engine: GalaxyEngine, faction_id: String, cell: Vector2i) -> bool:
	var vis := _vis(engine, faction_id)
	for other: Fleet in engine.state.fleets.values():
		if engine.state.at_war(faction_id, other.owner) and vis.has(other.cell) and not other.is_civilian_only(engine.data) \
				and engine.state.grid.distance(other.cell, cell) <= CIVILIAN_DANGER:
			return true
	return false


## The system a settler or worker should head for, or null: colony ships to the best world to
## settle, constructors to a system with work, transports to a system we blockade.
## `skip_fleet` is the fleet asking (other civilian fleets' targets are taken).
func _civilian_goal(engine: GalaxyEngine, faction_id: String, role: String, from: Vector2i, skip_fleet: String) -> Planet:
	var s := engine.state
	var taken := {}
	for id: String in _targets:
		if id != skip_fleet:
			taken[_targets[id]] = true
	var target: Planet = null
	if role == "transport":
		var blockaded: Array[Planet] = []
		for p: Planet in s.planets.values():
			if p.blockade == faction_id:
				blockaded.append(p)
		return _nearest(s, from, blockaded)
	var best := -1.0e9
	if role == "colony":
		for t in _colony_targets(engine, faction_id):
			var p: Planet = t["planet"]
			if taken.has(p.id) or _warships_near(engine, faction_id, p.cell):
				continue
			var score := float(t["score"]) - 0.8 * float(s.grid.distance(from, p.cell))
			if score > best:
				best = score
				target = p
	elif role == "constructor":
		for p in _work_systems(engine, faction_id):
			if taken.has(p.id) or _warships_near(engine, faction_id, p.cell):
				continue
			var job := _best_job(engine, p, faction_id)
			if job.is_empty():
				continue
			var score := float(job["value"]) - 1.0 * float(s.grid.distance(from, p.cell)) + (2.0 if p.owner.is_empty() else 0.0)
			if score > best:
				best = score
				target = p
	return target


## Where a civilian-only fleet goes. Anything threatened by warships falls back to the nearest system of ours.
func _civilian_destination(engine: GalaxyEngine, fleet: Fleet) -> Vector2i:
	_vis_memo.clear()
	var s := engine.state
	var data := engine.data
	# Forget targets of fleets that are gone or have joined a warfleet (else a target stays
	# "taken" forever and no constructor goes there).
	for id: String in _targets.keys():
		if not s.fleets.has(id) or not (s.fleets[id] as Fleet).is_civilian_only(data):
			_targets.erase(id)
	if s.faction(fleet.owner).get("role", "major") != "major":
		return fleet.cell
	var home := _nearest(s, fleet.cell, s.planets_of(fleet.owner))
	var at_home := home != null and home.cell == fleet.cell
	if _warships_near(engine, fleet.owner, fleet.cell) and not at_home:
		return _step_towards(engine, fleet, home.cell) if home != null else fleet.cell
	# A mixed convoy (say a colony ship with constructors) goes wherever one of its roles has work:
	# troops first, then settlers, then workers (else constructors would idle with a settler that has
	# nowhere to go).
	var target: Planet = null
	for role: String in ["transport", "colony", "constructor"]:
		if fleet.has_role(data, role):
			target = _civilian_goal(engine, fleet.owner, role, fleet.cell, fleet.id)
			if role == "colony":
				# A good empty spot nearer than a good world: a station.
				var site := _station_site(engine, fleet.owner, fleet.cell,
						STATION_WORTH if engine.state.turn_number < 5 or target != null else STATION_LAST_RESORT)
				var keep: Variant = _sites.get(fleet.id, null)
				if keep != null and SiteRules.found_error(engine, fleet.owner, keep).is_empty():
					site = {"cell": keep, "score": 1000.0}
				var world := -1.0
				for t in _colony_targets(engine, fleet.owner):
					if target != null and t["planet"] == target:
						world = float(t["score"]) - 0.8 * float(s.grid.distance(fleet.cell, target.cell))
				if not site.is_empty() and STATION_BASE + 0.5 * float(site["score"]) > world:
					_sites[fleet.id] = site["cell"]
					_targets.erase(fleet.id)
					return _step_towards(engine, fleet, site["cell"]) if site["cell"] != fleet.cell else fleet.cell
				_sites.erase(fleet.id)
			if target != null:
				break
	if target == null and fleet.has_role(data, "trade"):
		return _convoy_step(engine, fleet)
	if target == null:
		_targets.erase(fleet.id)
		return fleet.cell
	_targets[fleet.id] = target.id
	var step := _step_towards(engine, fleet, target.cell)
	# Safe at home with raiders about: leave only if this turn's stop is clear of them.
	if at_home and _warships_near(engine, fleet.owner, step):
		return fleet.cell
	return step


## A trade convoy heads for the best market it can reach: the highest price, less a little per
## turn of travel; it stops beside the world (TradeConvoyCommand sells there).
func _convoy_step(engine: GalaxyEngine, fleet: Fleet) -> Vector2i:
	var s := engine.state
	var here := engine.system_at(fleet.cell)
	var best: Planet = null
	var best_score := -INF
	for p in TraderRules.convoy_targets(engine, fleet.owner):
		if not engine.reachable(fleet.owner, p.system_id, here):
			continue
		var trip := engine.jump_turns(fleet.owner, here, p.system_id) if p.system_id != here else 0
		var score := float(TraderRules.convoy_value(engine, fleet.owner, p)) - 8.0 * trip - 0.5 * s.grid.distance(fleet.cell, p.cell)
		if score > best_score:
			best_score = score
			best = p
	if best == null:
		return fleet.cell
	if best.system_id != here:
		return _step_towards(engine, fleet, best.cell)
	var berth := TraderRules._berth(engine, best, fleet)
	return fleet.cell if berth == best.cell else _step_towards(engine, fleet, berth)


## A warfleet carrying settlers or workers (they joined it when departing a system it was
## guarding) sets them off towards their goal: they split off to a free neighbouring system.
func _detach_workers(engine: GalaxyEngine, fleet: Fleet) -> GalaxyCommand:
	var data := engine.data
	if not fleet.has_workers(data) or fleet.is_civilian_only(data) or engine.state.faction(fleet.owner).get("role", "major") != "major":
		return null
	var uids: Array[String] = []
	var role := ""
	for ship in fleet.ships:
		if Fleet.role_of(data, ship["unit"]) in ["colony", "constructor"]:
			uids.append(ship["uid"])
			role = Fleet.role_of(data, ship["unit"])
	var goal := _civilian_goal(engine, fleet.owner, role, fleet.cell, "")
	if goal == null or uids.size() >= fleet.ships.size():
		return null
	var best: Variant = null
	var best_d := engine.state.grid.distance(fleet.cell, goal.cell)
	for c in engine.split_targets(fleet.id):
		var d := engine.state.grid.distance(c, goal.cell)
		if d < best_d:
			best_d = d
			best = c
	if best == null:
		return null
	return _checked(engine, SplitFleetCommand.new(fleet.owner, fleet.id, uids, best))


# --- Events -------------------------------------------------------------------

## Index of the event choice the AI takes: the one with the best estimated value.
func choose_event_choice(engine: GalaxyEngine) -> int:
	var pending := engine.state.pending_event
	var faction_id: String = pending["faction"]
	var def: Dictionary = engine.data.events[pending["event"]]
	var offered := EventRules.choices(engine, faction_id, pending)
	var best := 0
	var best_value := -1.0e9
	for o in offered:
		if not o["ok"]:
			continue
		var c: Dictionary = def["choices"][o["index"]]
		var chance := float(c.get("chance", 1.0))
		var value := chance * _effects_value(engine, faction_id, c.get("effects", []), pending)
		if chance < 1.0:
			value += (1.0 - chance) * _effects_value(engine, faction_id, c.get("fail_effects", []), pending)
		for k: String in c.get("cost", {}):
			value -= float(c["cost"][k])
		if value > best_value:
			best_value = value
			best = o["index"]
	return best


## Rough worth of event effects to the faction, in "credits".
func _effects_value(engine: GalaxyEngine, faction_id: String, effects: Array, pending: Dictionary) -> float:
	var total := 0.0
	var income := EmpireRules.income(engine, faction_id)
	var colonies := maxi(EmpireRules.colony_count(engine, faction_id), 1)
	for fx: Dictionary in effects:
		match fx["type"]:
			"resources":
				total += float(fx.get("credits", 0)) + float(fx.get("alloys", 0))
				# Strategic resources are scarce: worth a few credits each, more while the goal needs them.
				var need := strategic_need(engine, faction_id)
				for k in DepositRules.strategic(engine.data):
					total += float(fx.get(k, 0)) * 4.0 * float(need.get(k, 1.0))
			"offline":
				total -= 12.0 * int(fx.get("turns", 3))
			"research":
				total += float(fx.get("amount", 0)) * 1.2
			"pop":
				var n := float(colonies) if fx.get("target", "context") == "all" else 1.0
				total += float(fx.get("amount", 0)) * 25.0 * n
			"damage_building":
				total -= 45.0
			"free_building":
				total += 50.0
			"repair_fleets":
				total += 20.0
			"damage_fleets":
				total -= float(fx.get("amount", 0.2)) * 150.0
			"opinion":
				var weight := 1.5 if fx.get("with", "") == "minor" else (2.0 if fx.get("with", "") == "war_target" else 1.0)
				total += float(fx.get("amount", 0)) * weight
			"raiders":
				total -= 70.0 * int(fx.get("count", 1))
			"free_ship":
				total += 70.0
			"free_hero":
				total += 90.0
			"item":
				total += 30.0
			"modifier":
				var per_turn := 0.0
				for e: Dictionary in fx.get("effects", []):
					match e.get("type", ""):
						"yield":
							per_turn += (float(e.get("mul", 1.0)) - 1.0) * float(income.get(e.get("resource", ""), 0)) * 1.2
						"empire_modifier":
							match e.get("stat", ""):
								"growth":
									per_turn += float(e.get("add", 0.0)) * 10.0 * colonies
								"field_repair":
									per_turn += float(e.get("add", 0.0)) * 30.0
								_:
									per_turn += 5.0
				total += per_turn * int(fx.get("turns", 0))
	return total


func _diplomacy(engine: GalaxyEngine, faction_id: String) -> GalaxyCommand:
	var s := engine.state
	if s.faction(faction_id).get("always_hostile", false):
		return null
	var mine := DiplomacyRules.military_strength(engine, faction_id)
	var leader := VictoryRules.score_leader(engine)
	var my_score := EmpireRules.score(engine, faction_id)
	for f in s.factions:
		var other: String = f["id"]
		if other == faction_id or s.is_eliminated(other):
			continue
		var theirs := DiplomacyRules.military_strength(engine, other)
		var rival_major: bool = f.get("role", "major") == "major"
		var racing := rival_major and VictoryRules.enabled(engine, "science") \
				and VictoryRules.science_progress(engine, other) >= SCIENCE_ALARM
		var runaway: bool = rival_major and other == leader and s.turn_number >= CONTAIN_MIN_TURN \
				and float(EmpireRules.score(engine, other)) > float(my_score) * CONTAIN_RATIO
		# Hopelessly outgunned: even a rival about to win gets peace.
		if mine < theirs * 0.4:
			racing = false
			runaway = false
		# Allies: stand by them, or break off once the friendship has soured.
		if DiplomacyRules.allied(s, faction_id, other):
			if s.opinion(faction_id, other) < DiplomacyRules.ALLY_BREAK_OPINION:
				return DiplomacyCommand.new(faction_id, other, "break_alliance")
			continue
		var bloc := DiplomacyRules.bloc_strength(engine, other)
		# A peace offer waiting for us (we are AI-driven, e.g. autoplay): take it unless crushing them.
		if not DiplomacyRules.pending_offer(s, other, faction_id).is_empty():
			var take := (mine < theirs * 1.5 or BorderRules.war_over(engine, faction_id, other)) and not racing and not runaway
			return DiplomacyCommand.new(faction_id, other, "accept_peace" if take else "refuse_peace")
		# A border claim waiting for our answer (likewise).
		var claim := BorderRules.claim(s, other, faction_id)
		if claim.get("status", "") == "pending":
			return DiplomacyCommand.new(faction_id, other, BorderRules.ai_answer(engine, claim) + "_border")
		var truce := BorderRules.in_truce(s, faction_id, other)
		if s.at_war(faction_id, other):
			# Beaten in a war over a border: let them have it.
			if BorderRules.gives_up(engine, faction_id, other):
				return DiplomacyCommand.new(faction_id, other, "cede_border")
			# Make peace with AI factions that would accept, unless we're crushing them
			# or they are about to win by science.
			if f["controller"] != "player" and not racing and not runaway \
					and (mine < theirs * 1.5 or BorderRules.war_over(engine, faction_id, other)) \
					and not BorderRules.pressing(engine, faction_id, other) \
					and DiplomacyRules.peace_refusal(engine, other, faction_id).is_empty():
				return DiplomacyCommand.new(faction_id, other, "propose_peace")
			# Player-run factions can't be proposed to: offer them peace when losing or war-weary.
			if f["controller"] == "player" and not racing and not runaway \
					and DiplomacyRules.wants_to_offer_peace(engine, faction_id, other):
				return DiplomacyCommand.new(faction_id, other, "offer_peace")
		elif s.opinion(faction_id, other) <= int(DiplomacyRules.temper(s, faction_id, "hate_opinion", -40)) and mine > bloc * 1.5 \
				and not truce and not BorderRules.embattled(s, other):
			return DiplomacyCommand.new(faction_id, other, "declare_war")
		elif rival_major and BorderRules.wants_war(engine, faction_id, other):
			return DiplomacyCommand.new(faction_id, other, "declare_war")
		elif rival_major and BorderRules.wants_to_claim(engine, faction_id, other):
			return DiplomacyCommand.new(faction_id, other, "claim_border")
		elif engine.is_sector() and rival_major and f["controller"] != "player" and not s.at_war(faction_id, other) \
				and _needs_help(engine, faction_id, mine) and DiplomacyRules.aid_refusal(engine, other, faction_id).is_empty():
			return DiplomacyCommand.new(faction_id, other, "request_aid")
		elif rival_major and f["controller"] != "player" and not runaway and not racing \
				and not TradeRules.has_pact(s, faction_id, other) and s.has_met(faction_id, other) \
				and TradeRules.pact_refusal(engine, other, faction_id).is_empty() \
				and s.opinion(faction_id, other) >= TradeRules.PACT_OPINION:
			return DiplomacyCommand.new(faction_id, other, "propose_trade")
		elif rival_major and f["controller"] != "player" and not runaway and not racing \
				and s.opinion(faction_id, other) >= DiplomacyRules.ally_opinion(s, faction_id) \
				and DiplomacyRules.alliance_refusal(engine, other, faction_id).is_empty():
			return DiplomacyCommand.new(faction_id, other, "propose_alliance")
		elif runaway and mine > bloc * 0.6 and s.turn_number - int(s.relation(faction_id, other)["since"]) >= 10:
			return DiplomacyCommand.new(faction_id, other, "declare_war")
		elif rival_major and racing and mine > bloc * 0.5 and VictoryRules.science_progress(engine, faction_id) < SCIENCE_ALARM:
			return DiplomacyCommand.new(faction_id, other, "declare_war")
		elif rival_major and s.turn_number >= int(DiplomacyRules.temper(s, faction_id, "war_turn", WAR_MIN_TURN)) \
				and mine > bloc * _war_ratio(engine, faction_id) and not BorderRules.embattled(s, other) \
				and s.turn_number - int(s.relation(faction_id, other)["since"]) >= 20:
			return DiplomacyCommand.new(faction_id, other, "declare_war")
	return null


## Puts a hero who waits at a planet in command of a warfleet without a commander that is there.
func _assign_hero(engine: GalaxyEngine, faction_id: String) -> GalaxyCommand:
	var s := engine.state
	for h in s.heroes_of(faction_id):
		if not h.fleet_id.is_empty() or not s.planets.has(h.planet_id):
			continue
		for f in s.fleets_of(faction_id):
			if f.hero_id.is_empty() and not f.in_transit() and not f.is_civilian_only(engine.data) \
					and f.cell == s.planets[h.planet_id].cell:
				var cmd := AssignHeroCommand.new(faction_id, h.id, f.id)
				if engine.validate(cmd).is_empty():
					return cmd
	return null


## The planet of a hero waiting for a command in `fleet`'s system, if `fleet` is the strongest
## warfleet there without a commander (it goes to pick them up), else null.
func _idle_hero_planet(engine: GalaxyEngine, fleet: Fleet) -> Planet:
	var s := engine.state
	if not fleet.hero_id.is_empty() or fleet.is_civilian_only(engine.data) or s.faction(fleet.owner).get("role", "major") != "major":
		return null
	var here := engine.system_at(fleet.cell)
	for h in s.heroes_of(fleet.owner):
		var p: Planet = s.planets.get(h.planet_id)
		if not h.fleet_id.is_empty() or p == null or p.system_id != here or not h.can_be_managed():
			continue
		for f in s.fleets_of(fleet.owner):
			if f != fleet and f.hero_id.is_empty() and not f.in_transit() and not f.is_civilian_only(engine.data) \
					and engine.system_at(f.cell) == here and f.strength(engine.data) > fleet.strength(engine.data):
				return null
		return p
	return null


## The nearest system worth a hero operation (see _operation), or null: in the fleet's own system,
## or (a raider den, for a commander of level REMOTE_OP_LEVEL+) in any system it can reach.
func _operation_target(engine: GalaxyEngine, fleet: Fleet) -> Planet:
	var s := engine.state
	var heroes := engine.mission_heroes(fleet)
	if heroes.is_empty() or s.faction(fleet.owner).get("role", "major") != "major":
		return null
	var here := engine.system_at(fleet.cell)
	var best: Planet = null
	var best_d := 1 << 30
	for p: Planet in s.planets.values():
		if p.owner.is_empty() or p.owner == fleet.owner:
			continue
		var remote := p.system_id != here
		if remote and (heroes[0].level < REMOTE_OP_LEVEL or s.faction(p.owner).get("role", "") != "barbarian" \
				or not engine.reachable(fleet.owner, p.system_id, here)):
			continue
		for m in OperationRules.missions(engine):
			if heroes[0].level < int(m.get("recommended_level", 1)) \
					or not OperationRules.target_error(engine, fleet.owner, m, p).is_empty():
				continue
			if m["operation"]["kind"] == "heist" and not s.at_war(fleet.owner, p.owner) \
					and DiplomacyRules.temperament(s, fleet.owner) != "hostile":
				continue
			var d := s.grid.distance(fleet.cell, p.cell) + (1000 if remote else 0)
			if d < best_d:
				best = p
				best_d = d
	return best


## A hero operation worth trying from where the fleet is: its commander is seasoned enough, and a
## heist at peace only for a hostile power (it sours the victim).
func _operation(engine: GalaxyEngine, fleet: Fleet) -> Dictionary:
	var heroes := engine.mission_heroes(fleet)
	for op: Dictionary in OperationRules.options(engine, fleet):
		var m: Dictionary = engine.data.missions[op["mission"]]
		if heroes[0].level < int(m.get("recommended_level", 1)):
			continue
		var victim: String = engine.state.planets[op["planet"]].owner
		if m["operation"]["kind"] == "heist" and not engine.state.at_war(fleet.owner, victim) \
				and DiplomacyRules.temperament(engine.state, fleet.owner) != "hostile":
			continue
		return op
	return {}


## How much stronger than a peaceful rival (and its allies) the AI must be to attack it.
func _war_ratio(engine: GalaxyEngine, faction_id: String) -> float:
	var t := DiplomacyRules.temperament(engine.state, faction_id)
	if DiplomacyRules.TEMPERAMENTS.has(t):
		return float(DiplomacyRules.TEMPERAMENTS[t]["war_ratio"])
	return personality(engine, faction_id, "war_ratio", WAR_STRENGTH_RATIO)


## Losing a war against a clearly stronger enemy, with no help on the way yet.
func _needs_help(engine: GalaxyEngine, faction_id: String, mine: float) -> bool:
	var enemy := DiplomacyRules.aid_enemy(engine, faction_id)
	if enemy.is_empty() or engine.state.faction(enemy).get("role", "major") != "major":
		return false
	for task: Dictionary in engine.state.aid.values():
		if task["for"] == faction_id:
			return false
	return DiplomacyRules.military_strength(engine, enemy) > mine * 1.3


func _nearest(s: GalaxyState, from: Vector2i, planets: Array[Planet]) -> Planet:
	var best: Planet = null
	var best_d := 1 << 30
	for p in planets:
		var d := s.grid.distance(from, p.cell)
		if d < best_d:
			best_d = d
			best = p
	return best
