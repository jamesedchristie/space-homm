class_name HexRules
extends RefCounted
## Living space (campaigns with "living_space": true): what the hexes of the map are worth. Terrain
## (data/strategic/terrain.json "yields"), bodies (body_types.json "hex_yields") and the wonders of
## space (wonders.json) all give their hex a yield; every colony works as many of the hexes round it
## as it has population, best first. A hex belongs to the nearest colony. Growing a colony therefore
## shows on the map, and where you settle matters.
##
## Everything is derived from the state and cached on the engine (GalaxyEngine.hex_cache), which
## GalaxyEngine.emit() clears whenever something that matters changes.

const GROWTH := "growth"


static func enabled(engine: GalaxyEngine) -> bool:
	return bool(engine.campaign.get("living_space", false))


static func reach(engine: GalaxyEngine) -> int:
	return int(engine.data.economy.get("hexes", {}).get("reach", 2))


# --- What a hex gives ----------------------------------------------------------

## Yields of one hex: its terrain, the body or wonder on it, and what the wonders beside it add.
## {"credits": 2, ..., "growth": 0.2}. Empty for open space.
static func hex_yields(engine: GalaxyEngine, cell: Vector2i) -> Dictionary:
	var all: Dictionary = engine.hex_cache.get_or_add("yields", {})
	if all.has(cell):
		return all[cell]
	var out := {}
	var s := engine.state
	_add(out, s.grid.terrain_def(cell).get("yields", {}))
	var p := s.planet_at(cell)
	if p != null:
		for b in p.bodies:
			_add(out, engine.data.body_types.get(b["type"], {}).get("hex_yields", {}))
	for w: Dictionary in s.wonders.values():
		var d := s.grid.distance(w["cell"], cell)
		if d == 0:
			_add(out, engine.data.wonders.get(w["kind"], {}).get("yields", {}))
		elif d == 1:
			_add(out, engine.data.wonders.get(w["kind"], {}).get("near", {}))
	all[cell] = out
	return out


## One number for how good a yield is (picking hexes to work, judging a site).
static func value(engine: GalaxyEngine, yields: Dictionary) -> float:
	var weights: Dictionary = engine.data.economy.get("hexes", {}).get("weights", {})
	var total := 0.0
	for k: String in yields:
		total += float(yields[k]) * float(weights.get(k, 1.0))
	return total


# --- Who works what -------------------------------------------------------------

## cell -> planet id: every hex within reach of a colony, given to the nearest one (the older colony
## on a tie). The colony's own cell and other colonies' cells are nobody's.
static func owners(engine: GalaxyEngine) -> Dictionary:
	if engine.hex_cache.has("owners"):
		return engine.hex_cache["owners"]
	var out := {}
	var best := {}
	var s := engine.state
	var r := reach(engine)
	var colonies: Array[Planet] = []
	for p: Planet in s.planets.values():
		if not p.owner.is_empty() and p.population() > 0:
			colonies.append(p)
	for p in colonies:
		for c in s.grid.cells_within(p.cell, r):
			if s.grid.terrain_at(c) == "void" or not _same_system(engine, c, p):
				continue
			var d := s.grid.distance(c, p.cell)
			if not best.has(c) or d < int(best[c]):
				best[c] = d
				out[c] = p.id
	for p in colonies:
		out.erase(p.cell)
	engine.hex_cache["owners"] = out
	return out


static func _same_system(engine: GalaxyEngine, cell: Vector2i, p: Planet) -> bool:
	return p.system_id.is_empty() or engine.system_at(cell) == p.system_id


## The hexes a colony may work, best first (nearest first among equals): [{"cell", "yields", "value"}].
static func hexes_of(engine: GalaxyEngine, planet: Planet) -> Array:
	var lists: Dictionary = engine.hex_cache.get_or_add("lists", {})
	if lists.has(planet.id):
		return lists[planet.id]
	var by := owners(engine)
	var out: Array = []
	var built := ModuleRules.all(engine)
	for c in engine.state.grid.cells_within(planet.cell, reach(engine)):
		if by.get(c, "") != planet.id or built.has(c):
			continue  # (a module does its own work)
		var y := hex_yields(engine, c)
		var v := value(engine, y)
		if v > 0.0:
			out.append({"cell": c, "yields": y, "value": v, "d": engine.state.grid.distance(c, planet.cell)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not is_equal_approx(a["value"], b["value"]):
			return a["value"] > b["value"]
		if a["d"] != b["d"]:
			return a["d"] < b["d"]
		return a["cell"] < b["cell"])
	lists[planet.id] = out
	return out


## What a colony's people bring in from the hexes: {"cells": [worked], "yields": {}, "growth": n}.
static func worked(engine: GalaxyEngine, planet: Planet) -> Dictionary:
	var empty := {"cells": [], "yields": {}, "growth": 0.0}
	if planet == null or planet.owner.is_empty() or not enabled(engine):
		return empty
	var people := planet.population()
	if people <= 0:
		return empty
	var known: Dictionary = engine.hex_cache.get_or_add("worked", {})
	if known.has(planet.id) and int(known[planet.id]["people"]) == people:
		return known[planet.id]
	var out := {"cells": [], "yields": {}, "growth": 0.0, "people": people}
	for h: Dictionary in hexes_of(engine, planet).slice(0, people):
		out["cells"].append(h["cell"])
		_add(out["yields"], h["yields"])
	out["growth"] = float(out["yields"].get(GROWTH, 0.0))
	out["yields"].erase(GROWTH)
	known[planet.id] = out
	return out


# --- Wonders ---------------------------------------------------------------------

## The wonders a faction holds: one of its colonies is the nearest within reach. [wonder kinds]
static func wonders_held(engine: GalaxyEngine, faction_id: String) -> Array:
	if engine.state.wonders.is_empty() or not enabled(engine):
		return []
	var held: Dictionary = engine.hex_cache.get_or_add("held", {})
	if held.is_empty():
		var by := owners(engine)
		held["-"] = []
		for w: Dictionary in engine.state.wonders.values():
			var p: Planet = engine.state.planets.get(by.get(w["cell"], ""))
			if p != null:
				(held.get_or_add(p.owner, []) as Array).append(w["kind"])
	return held.get(faction_id, [])


## The planet holding a wonder (null: nobody).
static func wonder_holder(engine: GalaxyEngine, wonder: Dictionary) -> Planet:
	return engine.state.planets.get(owners(engine).get(wonder["cell"], ""))


static func _add(into: Dictionary, values: Dictionary) -> void:
	for k: String in values:
		into[k] = float(into.get(k, 0.0)) + float(values[k])
