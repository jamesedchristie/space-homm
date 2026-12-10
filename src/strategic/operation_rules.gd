class_name OperationRules
extends RefCounted
## Hero operations: a fleet with a commander, within RANGE of a system, sends its commander's squad in on a
## mission (data/missions/*.json with an "operation" entry) whose success changes the strategic map:
##   "den"    take a raider den (factions listed in the operation): its raiders stop coming
##   "heist"  steal a technology a rival major power knows and you don't
##   "seize"  take an enemy outpost (a system with no colony) at war with you, defenses and all
## At peace a heist sours the victim on you (more if it fails); the rest need a war or raiders.

## How close (hexes) the fleet must be: its shuttles carry the squad the last stretch.
const RANGE := 2
## After an operation (won or lost) a power's agents need this many turns before the next one.
const COOLDOWN := 10
const HEIST_SUSPECT_OPINION := -10
const HEIST_CAUGHT_OPINION := -30


## The operation missions, by id.
static func missions(engine: GalaxyEngine) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id: String in engine.data.missions:
		if engine.data.missions[id].has("operation"):
			out.append(engine.data.missions[id])
	return out


## What `fleet` could do right now: [{mission, planet, label, effect}], or [] (no commander,
## no moves, in transit, or nothing within reach).
static func options(engine: GalaxyEngine, fleet: Fleet) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var s := engine.state
	if fleet == null or fleet.in_transit() or fleet.moves_left <= 0 or engine.mission_heroes(fleet).is_empty():
		return out
	if s.faction(fleet.owner).get("role", "major") != "major" or cooldown(engine, fleet.owner) > 0:
		return out
	for p: Planet in s.planets.values():
		if p.owner.is_empty() or p.owner == fleet.owner or s.grid.distance(fleet.cell, p.cell) > RANGE:
			continue
		for m in missions(engine):
			if target_error(engine, fleet.owner, m, p).is_empty():
				out.append({"mission": m["id"], "planet": p.id, "label": "%s: %s" % [m["operation"]["label"], p.name],
						"effect": m["operation"]["effect"]})
	return out


## Why `mission` can't target `planet` for `faction_id` ("" if it can).
static func target_error(engine: GalaxyEngine, faction_id: String, mission: Dictionary, planet: Planet) -> String:
	var s := engine.state
	var op: Dictionary = mission.get("operation", {})
	var owner := s.faction(planet.owner)
	match op.get("kind", ""):
		"den":
			if owner.get("role", "") != "barbarian" or planet.owner not in op.get("factions", [planet.owner]):
				return "Not their den"
		"heist":
			if owner.get("role", "major") != "major" or DiplomacyRules.allied(s, faction_id, planet.owner):
				return "Only rival great powers have research worth stealing"
			if planet.colonies().is_empty():
				return "Nothing to steal at an outpost"
			if stealable(engine, faction_id, planet.owner).is_empty():
				return "They know nothing you don't"
		"seize":
			if owner.get("role", "major") == "barbarian" or not s.at_war(faction_id, planet.owner):
				return "Only an enemy you are at war with"
			if not planet.colonies().is_empty():
				return "A colony can't be taken by a squad: blockade and invade it"
		_:
			return "Not an operation"
	return ""


## Turns until `faction_id` can mount another operation (0 = ready).
static func cooldown(engine: GalaxyEngine, faction_id: String) -> int:
	return maxi(0, int(engine.state.op_ready.get(faction_id, 0)) - engine.state.turn_number)


## Techs `victim` knows that `thief` doesn't, cheapest first.
static func stealable(engine: GalaxyEngine, thief: String, victim: String) -> Array[String]:
	var known := engine.state.known_techs(thief)
	var out: Array[String] = []
	for t: String in engine.state.known_techs(victim):
		if t not in known and engine.data.techs.has(t):
			out.append(t)
	out.sort_custom(func(a: String, b: String) -> bool:
		return ResearchRules.cost(engine, a) < ResearchRules.cost(engine, b))
	return out


static func error(engine: GalaxyEngine, cmd: OperationCommand) -> String:
	var fleet: Fleet = engine.state.fleets.get(cmd.fleet_id)
	if fleet == null or fleet.owner != cmd.faction_id:
		return "Not your fleet"
	if fleet.in_transit():
		return "In transit"
	if fleet.moves_left <= 0:
		return "No moves left this turn"
	if engine.mission_heroes(fleet).is_empty():
		return "Needs a commander fit for duty"
	if cooldown(engine, cmd.faction_id) > 0:
		return "Your agents are still regrouping: next operation in %d turns" % cooldown(engine, cmd.faction_id)
	var mission: Dictionary = engine.data.missions.get(cmd.mission_id, {})
	var planet: Planet = engine.state.planets.get(cmd.planet_id)
	if mission.is_empty() or planet == null:
		return "No such operation"
	if engine.state.grid.distance(fleet.cell, planet.cell) > RANGE:
		return "Fly next to %s first" % planet.name
	return target_error(engine, cmd.faction_id, mission, planet)


## Applies a successful operation; returns what it did for the mission report.
static func succeed(engine: GalaxyEngine, mission: Dictionary, planet: Planet, fleet: Fleet) -> Dictionary:
	var s := engine.state
	s.op_ready[fleet.owner] = s.turn_number + COOLDOWN
	var victim := planet.owner
	match mission["operation"]["kind"]:
		"den", "seize":
			engine._capture_planet(planet, fleet)
			engine._update_explored()
			engine._check_eliminations()
			return {"captured": planet.id}
		"heist":
			var techs := stealable(engine, fleet.owner, victim)
			if techs.is_empty():
				return {}
			# Not always the cheapest: the vault holds what it holds.
			var tech := techs[s.rng.randi_range(0, mini(2, techs.size() - 1))]
			s.research[fleet.owner]["known"].append(tech)
			if s.research[fleet.owner]["current"] == tech:
				s.research[fleet.owner]["current"] = ""
			if not s.at_war(fleet.owner, victim):
				DiplomacyRules.change_opinion(s, victim, fleet.owner, HEIST_SUSPECT_OPINION)
			engine.emit({"type": GalaxyEvents.TECH_RESEARCHED, "faction": fleet.owner, "tech": tech, "stolen_from": victim})
			return {"tech": tech}
	return {}


## A boarding action (after a space battle, see GalaxyEngine._queue_boarding): won, the ship
## changes sides and joins the boarders' fleet; lost, its crew keep it.
static func board(engine: GalaxyEngine, pm: Dictionary, fleet: Fleet, success: bool) -> Dictionary:
	var s := engine.state
	var holder: Fleet = s.fleets.get(pm.get("ship_fleet", ""))
	var ship := engine.pending_boarding_ship()
	if not success or holder == null or ship.is_empty():
		return {}
	holder.ships.erase(ship)
	ship.erase("count")
	fleet.ships.append(ship)
	engine.emit({"type": GalaxyEvents.SHIP_CAPTURED, "ship": ship["name"], "unit": ship["unit"], "fleet": fleet.id,
			"faction": fleet.owner, "from": holder.owner})
	DiplomacyRules.change_opinion(s, holder.owner, fleet.owner, DiplomacyRules.ATTACKED_OPINION)
	if holder.ships.is_empty():
		var hero := s.commander_of(holder)
		if hero != null:
			engine._release_command(hero)
			var home := s.home_planet(hero.owner)
			hero.planet_id = home.id if home != null else ""
		s.fleets.erase(holder.id)
		engine.emit({"type": GalaxyEvents.FLEET_DESTROYED, "fleet": holder.id, "owner": holder.owner, "name": holder.name})
	return {"ship": ship["name"], "unit": ship["unit"]}


## A failed operation: a heist at peace is a scandal.
static func fail(engine: GalaxyEngine, mission: Dictionary, planet: Planet, fleet: Fleet) -> void:
	engine.state.op_ready[fleet.owner] = engine.state.turn_number + COOLDOWN
	if mission["operation"]["kind"] == "heist" and not engine.state.at_war(fleet.owner, planet.owner):
		DiplomacyRules.change_opinion(engine.state, planet.owner, fleet.owner, HEIST_CAUGHT_OPINION)
