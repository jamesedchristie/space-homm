class_name HorizonRules
extends RefCounted
## What an empire can look forward to: everything that finishes, arrives or grows in the next few turns,
## soonest first. The strip along the bottom of the map draws it (HorizonStrip).
## Each entry: {"turns", "kind", "item"?, "title", "text", "planet"?, "fleet"?, "cell"?, "danger"?: bool}.
## Kinds: tech, building, module, unit, megaproject, pop, job, arrival, course, threat, renown.

const WITHIN := 8


static func upcoming(engine: GalaxyEngine, faction_id: String, within: int = WITHIN) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var s := engine.state
	var income := EmpireRules.income(engine, faction_id)
	var research: Dictionary = s.research.get(faction_id, {})
	var tech: String = research.get("current", "")
	if not tech.is_empty():
		out.append({"turns": maxi(ResearchRules.turns_left(engine, faction_id, tech, int(income["research"])), 1), "kind": "tech",
				"item": tech, "title": engine.data.techs[tech]["name"], "text": "Research finished"})
	for planet in s.planets_of(faction_id):
		if planet.is_blockaded():
			continue
		if not planet.queue.is_empty():
			var q := planet.queue
			out.append({"turns": maxi(int(q["turns"]) - int(q["progress"]), 1), "kind": q["kind"], "item": q["item"],
					"title": item_name(engine, q["kind"], q["item"]), "text": "Finished at %s" % planet.name, "planet": planet.id})
		if int(s.resources[faction_id].get("credits", 0)) >= 0:
			for b in planet.colonies():
				var turns := EmpireRules.turns_to_grow(engine, b, faction_id, planet)
				if turns > 0:
					out.append({"turns": turns, "kind": "pop", "title": planet.name,
							"text": "Population grows to %d" % (EmpireRules.pop(b) + 1), "planet": planet.id})
		for c in planet.civilians:
			if c["owner"] == faction_id and not c.get("job", {}).is_empty():
				out.append({"turns": maxi(int(c["job"]["turns_left"]), 1), "kind": "job", "item": c["job"]["building"],
						"title": item_name(engine, "building", c["job"]["building"]), "text": "Built at %s" % planet.name, "planet": planet.id})
	var mine := {}
	for p in s.planets_of(faction_id):
		mine[p.system_id] = true
	for fleet: Fleet in s.fleets.values():
		if fleet.in_transit() and not fleet.transit.has("warband"):
			var there: String = engine.system_def(fleet.transit["to"]).get("name", "?")
			var turns := maxi(int(fleet.transit["arrive"]) - s.turn_number, 1)
			if fleet.owner == faction_id:
				out.append({"turns": turns, "kind": "arrival", "title": fleet.name, "text": "Arrives at %s" % there, "fleet": fleet.id})
			elif mine.has(fleet.transit["to"]) and engine.can_see_fleet(faction_id, fleet):
				var hostile := s.at_war(faction_id, fleet.owner)
				out.append({"turns": turns, "kind": "threat" if hostile else "arrival", "danger": hostile,
						"title": s.faction(fleet.owner)["name"], "text": "%d ships reach %s" % [fleet.ship_total(), there], "fleet": fleet.id})
	for band: Dictionary in WarbandRules.against(engine, faction_id):
		var target: Planet = s.planets.get(band["planet"])
		if target != null:
			out.append({"turns": maxi(WarbandRules.turns_left(engine, band), 1), "kind": "threat", "danger": true, "warband": band["id"],
					"title": band["name"], "text": "Raiders reach %s" % target.name, "cell": target.cell,
					"fleet": band["fleets"][0] if WarbandRules.intel(engine, faction_id, band) >= 2 else ""})
	if RenownRules.enabled(engine) and s.renown.has(faction_id):
		var r := RenownRules.of(engine, faction_id)
		var short := RenownRules.needed(engine, int(r["level"])) - int(r["points"])
		if short <= 6:
			out.append({"turns": 1, "kind": "renown", "title": "Renown %d" % (int(r["level"]) + 1), "text": "%d more points of renown" % short})
	var near: Array[Dictionary] = []
	for e in out:
		if int(e["turns"]) <= within:
			near.append(e)
	near.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _order(a) < _order(b))
	return near


static func _order(e: Dictionary) -> int:
	var rank: int = {"threat": 0, "tech": 1, "megaproject": 2, "renown": 3, "unit": 4, "module": 5, "building": 6, "arrival": 7,
			"job": 8, "pop": 9}.get(e["kind"], 9)
	return int(e["turns"]) * 100 + rank


static func item_name(engine: GalaxyEngine, kind: String, item: String) -> String:
	var table: Dictionary = {"building": engine.data.buildings, "unit": engine.data.units, "megaproject": engine.data.megaprojects,
			ModuleRules.KIND: engine.data.modules}.get(kind, {})
	return table.get(item, {}).get("name", item)
