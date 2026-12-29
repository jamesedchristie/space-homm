class_name SiteLens
extends RefCounted
## What GalaxyBoard.set_lens shows, and the words that go with it: where a station would do well,
## what a module would give on each hex, what a colony lives on, and the yields of everything seen.

const GRADE_COLORS := {"Superb": Color("ffd75e"), "Rich": Color("63e88b"), "Good": Color("4cc7d9"), "Thin": Color("5a78b8"), "Barren": Color("3a4256")}
const GRADE_ALPHA := {"Superb": 0.42, "Rich": 0.3, "Good": 0.17, "Thin": 0.05, "Barren": 0.0}
## This many of the best sites are named on the map.
const NAMED_SITES := 4


## Every place a station could go, coloured by how good it is; the best few are named.
static func settling(engine: GalaxyEngine, faction_id: String, cells: Array[Vector2i]) -> Dictionary:
	var out := {}
	var ranked: Array = []
	var explored := engine.explored_cells(faction_id)
	for c in cells:
		if not explored.has(c):
			continue
		var score := float(SiteRules.survey(engine, faction_id, c)["score"])
		var grade: String = SiteRules.grade(score)["text"]
		if grade == "Barren" or not SiteRules.found_error(engine, faction_id, c).is_empty():
			continue
		out[c] = {"color": GRADE_COLORS[grade], "alpha": GRADE_ALPHA[grade]}
		ranked.append([score, c, grade])
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1]))
	var named: Array[Vector2i] = []
	for r: Array in ranked:
		if named.size() >= NAMED_SITES or r[2] == "Thin":
			break
		if named.any(func(n: Vector2i) -> bool: return engine.state.grid.distance(n, r[1]) < SiteRules.MIN_DISTANCE):
			continue  # next door to a better one
		named.append(r[1])
		out[r[1]]["outline"] = true
		out[r[1]]["text"] = r[2]
	return out


## The hexes a station on `cell` would live on, with what they give (laid over the settling lens).
static func site(engine: GalaxyEngine, faction_id: String, cell: Vector2i) -> Dictionary:
	var out := {}
	if not SiteRules.found_error(engine, faction_id, cell).is_empty():
		return out
	for c: Vector2i in SiteRules.survey(engine, faction_id, cell)["cells"]:
		out[c] = {"color": Color(1, 1, 1), "alpha": 0.1, "outline": true, "yields": HexRules.hex_yields(engine, c)}
	return out


static func site_text(engine: GalaxyEngine, faction_id: String, cell: Vector2i) -> String:
	var error := SiteRules.found_error(engine, faction_id, cell)
	if not error.is_empty():
		return error
	var s := SiteRules.survey(engine, faction_id, cell)
	var text := "%s site: %s with %d people" % [SiteRules.grade(s["score"])["text"], yields_text(engine.data, s["yields"]), SiteRules.JUDGED_POP]
	if not str(s["wonder"]).is_empty():
		text += ", and %s" % engine.data.wonders[s["wonder"]]["name"]
	if int(s["unknown"]) > 0:
		text += " (%d hexes still unseen)" % int(s["unknown"])
	return text


## The free hexes of a colony with what `module_id` would give on each; the best one glows.
static func placing(engine: GalaxyEngine, planet: Planet, module_id: String) -> Dictionary:
	var out := {}
	var def: Dictionary = engine.data.modules.get(module_id, {})
	var best := ModuleRules.best_cell(engine, planet, module_id)
	var top := 0.1
	for c in ModuleRules.open_cells(engine, planet):
		top = maxf(top, ModuleRules.value(engine, module_id, c))
	for c in ModuleRules.open_cells(engine, planet):
		var v := ModuleRules.value(engine, module_id, c) / top
		var is_best: bool = not best.is_empty() and best["cell"] == c
		out[c] = {"color": Color("ffe27a") if is_best else Color(def.get("color", "#ffffff")), "alpha": 0.05 + 0.22 * v * v,
				"yields": ModuleRules.forecast(engine, module_id, c)["yields"], "outline": is_best}
		if is_best:
			out[c]["text"] = "Best"
	return out


static func placing_text(engine: GalaxyEngine, planet: Planet, module_id: String, cell: Vector2i) -> String:
	var def: Dictionary = engine.data.modules.get(module_id, {})
	var error := ModuleRules.cell_error(engine, planet, cell)
	if not error.is_empty():
		return error
	var f := ModuleRules.forecast(engine, module_id, cell)
	var parts := PackedStringArray()
	for w: Dictionary in f["why"]:
		parts.append("%s from %d× %s" % [yields_text(engine.data, w["yields"]), int(w["count"]), w["text"]])
	var text := "%s here: %s" % [def.get("name", ""), yields_text(engine.data, f["yields"])]
	if not parts.is_empty():
		text += " (%s)" % ", ".join(parts)
	if cell in HexRules.worked(engine, planet)["cells"]:
		text += ". People work this hex now: they'd move to the next best"
	return text


## What a colony of ours lives on: the hexes its people work, brighter, and its modules.
static func colony(engine: GalaxyEngine, planet: Planet) -> Dictionary:
	var out := {}
	var worked: Array = HexRules.worked(engine, planet)["cells"]
	for h: Dictionary in HexRules.hexes_of(engine, planet):
		var on: bool = h["cell"] in worked
		out[h["cell"]] = {"color": Color("ffe6a0") if on else Color("8090b0"), "alpha": 0.13 if on else 0.03, "outline": on, "yields": h["yields"]}
	for m: Dictionary in ModuleRules.modules_of(planet):
		var c := ModuleRules.cell_of(m["at"])
		out[c] = {"color": Color(engine.data.modules.get(m["id"], {}).get("color", "#ffffff")), "alpha": 0.18, "outline": true,
				"yields": ModuleRules.forecast(engine, m["id"], c)["yields"]}
	return out


## Everything explored, with what it gives; what our people work is outlined.
static func all_yields(engine: GalaxyEngine, faction_id: String, cells: Array[Vector2i]) -> Dictionary:
	var out := {}
	var explored := engine.explored_cells(faction_id)
	var standing := ModuleRules.all(engine)
	for c in cells:
		if not explored.has(c):
			continue
		var y: Dictionary = ModuleRules.forecast(engine, standing[c]["id"], c)["yields"] if standing.has(c) else HexRules.hex_yields(engine, c)
		if not y.is_empty():
			out[c] = {"color": Color("ffe6a0"), "alpha": 0.0, "yields": y}
	for p: Planet in engine.state.planets_of(faction_id):
		if p.has_colony():
			for c: Vector2i in HexRules.worked(engine, p)["cells"]:
				if out.has(c):
					out[c]["outline"] = true
					out[c]["alpha"] = 0.1
	return out


## "+3 credits, +1 research, faster growth".
static func yields_text(data: DataRegistry, yields: Dictionary) -> String:
	var parts := PackedStringArray()
	for k: String in yields:
		var v := float(yields[k])
		if absf(v) < 0.05:
			continue
		if k == HexRules.GROWTH:
			parts.append("+%d%% growth" % roundi(v * 100.0))
		else:
			parts.append("%s%s %s" % ["+" if v > 0 else "", String.num(v, 1).trim_suffix(".0"), DepositRules.resource_name(data, k).to_lower()])
	return ", ".join(parts) if not parts.is_empty() else "nothing"
