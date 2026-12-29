class_name SiteRules
extends RefCounted
## Space stations (campaigns with living space): a Colony Ship can found one on any open hex. A station
## is a Planet of body type "station" with a colony on it: it grows, builds, works the hexes round it
## and carries modules like any other colony. Where to found it is the whole question: SiteRules.survey
## says what a site would bring.

const TYPE := "station"
const MIN_DISTANCE := 3
## People counted when judging a site.
const JUDGED_POP := 5


## Why a station can't be founded there ("" if it can).
static func found_error(engine: GalaxyEngine, faction_id: String, cell: Vector2i) -> String:
	if not HexRules.enabled(engine):
		return "Stations can't be founded here"
	var grid := engine.state.grid
	if not grid.has_cell(cell) or not grid.is_passable(cell) or grid.terrain_at(cell) in ["void", "jump_point", "star"]:
		return "Not a place for a station"
	if engine.state.planet_at(cell) != null:
		return "There is a world here"
	if ModuleRules.all(engine).has(cell):
		return "A module stands here"
	for p: Planet in engine.state.planets.values():
		var d := grid.distance(p.cell, cell)
		if d < MIN_DISTANCE and p.has_colony() and not p.owner.is_empty():
			return "Too close to %s (stations stand %d hexes apart)" % [p.name, MIN_DISTANCE]
		if d < MIN_DISTANCE and not p.owner.is_empty() and p.owner != faction_id:
			return "Too close to %s, which isn't yours" % p.name
	return ""


## What a colony on `cell` would live on, as far as `faction_id` has explored:
## {"cells": [best hexes], "yields": {} (JUDGED_POP people at work), "wonder": kind or "", "unknown": n, "score"}.
static func survey(engine: GalaxyEngine, faction_id: String, cell: Vector2i) -> Dictionary:
	var known: Dictionary = engine.hex_cache.get_or_add("sites", {}).get_or_add(faction_id, {})
	var explored := engine.explored_cells(faction_id)
	var taken := HexRules.owners(engine)
	var grid := engine.state.grid
	var stamp := explored.size()
	if known.get(cell, {}).get("stamp", -1) == stamp:
		return known[cell]
	var here: Array = []
	var out := {"cells": [], "yields": {}, "wonder": "", "unknown": 0, "score": 0.0, "stamp": stamp}
	for c in grid.cells_within(cell, HexRules.reach(engine)):
		if c == cell or grid.terrain_at(c) == "void":
			continue
		if not explored.has(c):
			out["unknown"] += 1
			continue
		if taken.has(c) and grid.distance((engine.state.planets[taken[c]] as Planet).cell, c) <= grid.distance(cell, c):
			continue
		var y := HexRules.hex_yields(engine, c)
		if y.is_empty():
			continue
		here.append([HexRules.value(engine, y), c, y])
		if grid.terrain_at(c) == "landmark":
			out["wonder"] = engine.state.wonder_at(c).get("kind", "")
	here.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
	var score := 0.0
	for i in here.size():
		if i < JUDGED_POP:
			out["cells"].append(here[i][1])
			for k: String in here[i][2]:
				out["yields"][k] = float(out["yields"].get(k, 0.0)) + float(here[i][2][k])
			score += float(here[i][0])
		else:
			score += 0.25 * float(here[i][0])  # room to grow, neighbours for modules
	out["score"] = score + (6.0 if not str(out["wonder"]).is_empty() else 0.0)
	known[cell] = out
	return out


## "Rich" .. "Barren": the word and 0..1 grade for a site's score.
static func grade(score: float) -> Dictionary:
	for row: Array in [[22.0, "Superb", 1.0], [15.0, "Rich", 0.75], [9.0, "Good", 0.5], [4.0, "Thin", 0.25]]:
		if score >= float(row[0]):
			return {"text": row[1], "grade": row[2]}
	return {"text": "Barren", "grade": 0.0}


## The best place to found a station within `radius` hexes of `from` that the faction has explored:
## {"cell", "score"} (score less a little per hex of the way), or {}.
static func best_site(engine: GalaxyEngine, faction_id: String, from: Vector2i, radius: int) -> Dictionary:
	var best := {}
	var explored := engine.explored_cells(faction_id)
	for c in engine.state.grid.cells_within(from, radius):
		if not explored.has(c):
			continue
		var score := float(survey(engine, faction_id, c)["score"]) - 0.4 * engine.state.grid.distance(from, c)
		if (best.is_empty() or score > float(best["score"])) and found_error(engine, faction_id, c).is_empty():
			best = {"cell": c, "score": score}
	return best


## Founds the station: the new Planet, already in the state.
static func found(engine: GalaxyEngine, faction_id: String, cell: Vector2i) -> Planet:
	var s := engine.state
	var p := Planet.new()
	p.id = s.make_uid("station")
	p.cell = cell
	p.owner = faction_id
	p.system_id = engine.system_at(cell)
	for sys in engine.systems():
		if sys["id"] == p.system_id:
			p.star = sys.get("star", p.star)
	p.name = _name(engine, cell)
	p.bodies = [{"id": p.id + "_hub", "name": p.name, "type": TYPE, "traits": [] as Array[String], "buildings": [] as Array[String], "deposits": {}}]
	p.add_building(p.id + "_hub", "colony")
	s.planets[p.id] = p
	(s.surveyed.get_or_add(faction_id, {}) as Dictionary)[p.id] = true
	return p


## A name after what is nearby, else from the list (economy.json "station_names").
static func _name(engine: GalaxyEngine, cell: Vector2i) -> String:
	var used := {}
	for p: Planet in engine.state.planets.values():
		used[p.name] = true
	var names: Array = []
	for c in engine.state.grid.cells_within(cell, HexRules.reach(engine)):
		var w := engine.state.wonder_at(c)
		if not w.is_empty():
			names.append("%s Watch" % str(engine.data.wonders[w["kind"]]["name"]).trim_prefix("The "))
	var pool: Array = engine.data.economy.get("station_names", ["Station"])
	var from := absi(hash("%d:%s" % [engine.state.seed_value, cell])) % pool.size()
	for i in pool.size():
		names.append(pool[(from + i) % pool.size()])
	for n: String in names:
		if not used.has(n):
			return n
	return "Station %d" % engine.state.next_uid
