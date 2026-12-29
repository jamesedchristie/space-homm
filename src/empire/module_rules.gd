class_name ModuleRules
extends RefCounted
## Modules (data/empire/modules.json; campaigns with living space): what a colony or station builds on
## the hexes round it. A module gives a base yield plus one for each neighbouring hex it likes (sunlit
## space for a Sun Farm, rubble for an Ore Works, other modules for a Trade Spindle...), so where it
## goes matters. Its hex is no longer worked by hand. Each colony has room for one of each kind, and
## for 1 + 1 per 2 people in all.
##
## They stand in the colony body's "modules": [{"id", "at": "q,r"}] and are built through the planet's
## queue (kind "module", the hex in "body").

const KIND := "module"
const POP_PER_MODULE := 2


static func key(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]


static func cell_of(text: String) -> Vector2i:
	var parts := text.split(",")
	return Vector2i(int(parts[0]), int(parts[1])) if parts.size() == 2 else Vector2i(-9999, -9999)


static func colony_body(planet: Planet) -> Dictionary:
	for b in planet.bodies:
		if "colony" in b["buildings"]:
			return b
	return {}


static func modules_of(planet: Planet) -> Array:
	return colony_body(planet).get("modules", [])


## cell -> {"id", "planet"}: every module on the map.
static func all(engine: GalaxyEngine) -> Dictionary:
	if engine.hex_cache.has("modules"):
		return engine.hex_cache["modules"]
	var out := {}
	for p: Planet in engine.state.planets.values():
		for m: Dictionary in modules_of(p):
			out[cell_of(m["at"])] = {"id": m["id"], "planet": p.id}
	engine.hex_cache["modules"] = out
	return out


static func room(engine: GalaxyEngine, planet: Planet) -> int:
	if not HexRules.enabled(engine) or not planet.has_colony():
		return 0
	return 1 + planet.population() / POP_PER_MODULE + int(EmpireRules.modifier(engine, planet.owner, "module_room"))


static func unlocked(engine: GalaxyEngine, faction_id: String, module_id: String) -> bool:
	var tech: String = engine.data.modules.get(module_id, {}).get("requires_tech", "")
	return tech.is_empty() or tech in engine.state.known_techs(faction_id)


# --- What a module would give -----------------------------------------------------

## Yields of `module_id` standing on `cell`: {"yields": {}, "why": [{"text", "count", "yields"}]}.
static func forecast(engine: GalaxyEngine, module_id: String, cell: Vector2i) -> Dictionary:
	var def: Dictionary = engine.data.modules[module_id]
	var total: Dictionary = def.get("yields", {}).duplicate()
	var why: Array[Dictionary] = []
	var s := engine.state
	var around: Array = []
	var others := all(engine)
	for c in s.grid.neighbors(cell):
		var tags := {s.grid.terrain_at(c): true}
		if s.grid.terrain_at(c) == "landmark":
			tags["wonder"] = true
		elif s.grid.terrain_at(c) == "jump_point":
			tags["gate"] = true
		var p := s.planet_at(c)
		if p != null and not p.bodies.is_empty():
			tags["body"] = true
			tags["body:" + str(p.bodies[0]["type"])] = true
		if others.has(c):
			tags["module"] = true
		around.append(tags)
	for rule: Dictionary in def.get("adjacent", []):
		var n := 0
		for tags: Dictionary in around:
			for want: String in rule["near"]:
				if tags.has(want):
					n += 1
					break
		if n > 0:
			var gain := {}
			for k: String in rule["yields"]:
				gain[k] = float(rule["yields"][k]) * n
				total[k] = float(total.get(k, 0.0)) + gain[k]
			why.append({"text": rule["text"], "count": n, "yields": gain})
	return {"yields": total, "why": why}


## One number for how good the module would be there (its yields, its people, its guns).
static func value(engine: GalaxyEngine, module_id: String, cell: Vector2i) -> float:
	var def: Dictionary = engine.data.modules[module_id]
	return HexRules.value(engine, forecast(engine, module_id, cell)["yields"]) + 1.5 * float(def.get("pop_cap", 0)) \
			+ HexRules.value(engine, {HexRules.GROWTH: float(def.get("growth", 0.0))}) + (2.0 if def.has("defense_unit") else 0.0)


## What all the colony's modules bring in: {"yields": {}, "growth": n}.
static func output(engine: GalaxyEngine, planet: Planet) -> Dictionary:
	var known: Dictionary = engine.hex_cache.get_or_add("module_output", {})
	if known.has(planet.id):
		return known[planet.id]
	var yields := {}
	var growth := 0.0
	for m: Dictionary in modules_of(planet):
		if not engine.data.modules.has(m["id"]) or int(m.get("offline_until", 0)) > engine.state.turn_number:
			continue
		var y: Dictionary = forecast(engine, m["id"], cell_of(m["at"]))["yields"]
		growth += float(engine.data.modules[m["id"]].get("growth", 0.0)) + float(y.get(HexRules.GROWTH, 0.0))
		for k: String in y:
			if k != HexRules.GROWTH:
				yields[k] = float(yields.get(k, 0.0)) + float(y[k])
	known[planet.id] = {"yields": yields, "growth": growth}
	return known[planet.id]


# --- Where it can go -----------------------------------------------------------------

## The hexes a colony could put a module on: its own hexes (HexRules.owners) that ships can fly
## through, with nothing on them.
static func open_cells(engine: GalaxyEngine, planet: Planet) -> Array[Vector2i]:
	var lists: Dictionary = engine.hex_cache.get_or_add("module_cells", {})
	if not lists.has(planet.id):
		var out: Array[Vector2i] = []
		var by := HexRules.owners(engine)
		var others := all(engine)
		for c in engine.state.grid.cells_within(planet.cell, HexRules.reach(engine)):
			if by.get(c, "") == planet.id and engine.state.grid.is_passable(c) and not others.has(c) \
					and engine.state.grid.terrain_at(c) != "jump_point" and engine.state.planet_at(c) == null:
				out.append(c)
		lists[planet.id] = out
	return lists[planet.id]


static func cell_error(engine: GalaxyEngine, planet: Planet, cell: Vector2i) -> String:
	if cell not in open_cells(engine, planet):
		return "Modules go on a free hex within %d of the colony" % HexRules.reach(engine)
	return ""


static func kind_error(engine: GalaxyEngine, planet: Planet, module_id: String) -> String:
	if not engine.data.modules.has(module_id):
		return "Unknown module"
	if modules_of(planet).any(func(m: Dictionary) -> bool: return m["id"] == module_id):
		return "Already built here"
	if modules_of(planet).size() >= room(engine, planet):
		return "Needs more people: %d living here run %d module%s" % [planet.population(), room(engine, planet), "" if room(engine, planet) == 1 else "s"]
	if open_cells(engine, planet).is_empty():
		return "No free hex near the colony"
	return ""


## The best hex for a module: {"cell", "value"} or {}.
static func best_cell(engine: GalaxyEngine, planet: Planet, module_id: String) -> Dictionary:
	var known: Dictionary = engine.hex_cache.get_or_add("best_cells", {})
	var id := planet.id + module_id
	if not known.has(id):
		var best := {}
		var worked := HexRules.worked(engine, planet)
		for c in open_cells(engine, planet):
			var v := value(engine, module_id, c)
			if c in worked["cells"]:
				v -= HexRules.value(engine, HexRules.hex_yields(engine, c))  # someone works there now
			if best.is_empty() or v > float(best["value"]):
				best = {"cell": c, "value": v}
		known[id] = best
	return known[id]


## Build options for the queue (EmpireRules.build_options): one per module kind the owner knows and
## this colony doesn't have yet; "body" is the best hex for it.
static func options(engine: GalaxyEngine, planet: Planet, busy: bool, blockaded: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not HexRules.enabled(engine) or not planet.has_colony():
		return out
	for id: String in engine.data.modules:
		var def: Dictionary = engine.data.modules[id]
		if not unlocked(engine, planet.owner, id):
			continue
		var reason := kind_error(engine, planet, id)
		if reason == "Already built here":
			continue
		var option := EmpireRules._option(engine, planet, KIND, id, def["name"], EmpireRules.cost_of(engine, def.get("cost", {})),
				int(def.get("turns", 1)), reason, busy, blockaded)
		var best := best_cell(engine, planet, id)
		option["body"] = key(best["cell"]) if not best.is_empty() else ""
		out.append(option)
	return out


static func finish(engine: GalaxyEngine, planet: Planet, module_id: String, at: String) -> void:
	var b := colony_body(planet)
	if b.is_empty():
		return
	(b.get_or_add("modules", []) as Array).append({"id": module_id, "at": at})
	engine.emit({"type": GalaxyEvents.MODULE_COMPLETED, "planet": planet.id, "module": module_id, "cell": cell_of(at),
			"faction": planet.owner})


static func pop_cap(engine: GalaxyEngine, b: Dictionary) -> int:
	var n := 0
	for m: Dictionary in b.get("modules", []):
		n += int(engine.data.modules.get(m["id"], {}).get("pop_cap", 0))
	return n
