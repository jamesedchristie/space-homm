class_name RenownRules
extends RefCounted
## Renown (campaigns with "renown": true, data/empire/renown.json): whatever an empire does that people
## will talk about earns points; every level offers three legacy cards, and it keeps the one it picks.
## Cards give lasting effects (the same kinds techs have, through EmpireRules.tech_effects) or something
## right away.
##
## State: GalaxyState.renown[faction] = {"points": since the last level, "level", "cards": [ids, repeats
## included], "offers": [[three ids], ...] still to be answered, "deeds": {event type: how many}}.
## The three cards come from the game's seed, the faction and the level: loading a save changes nothing.

const CHOICES := 3


static func enabled(engine: GalaxyEngine) -> bool:
	return bool(engine.campaign.get("renown", false))


static func of(engine: GalaxyEngine, faction_id: String) -> Dictionary:
	return engine.state.renown.get_or_add(faction_id, {"points": 0, "level": 0, "cards": [], "offers": [], "deeds": {}})


## Points the next level takes.
static func needed(engine: GalaxyEngine, level: int) -> int:
	var cfg: Dictionary = engine.data.renown.get("levels", {})
	return roundi(float(cfg.get("first", 20)) + float(cfg.get("step", 10)) * pow(level, float(cfg.get("curve", 1.1))))


static func offer(engine: GalaxyEngine, faction_id: String) -> Array:
	var offers: Array = of(engine, faction_id)["offers"]
	return offers[0] if not offers.is_empty() else []


# --- Earning it ----------------------------------------------------------------

## Called for every event (GalaxyEngine.emit).
static func witness(engine: GalaxyEngine, event: Dictionary) -> void:
	var deed: Dictionary = engine.data.renown.get("deeds", {}).get(event["type"], {})
	if deed.is_empty():
		return
	for faction_id in _doers(engine, event):
		if engine.state.faction(faction_id).get("role", "major") != "major":
			continue
		var points := int(deed["points"]) + (int(deed.get("first", 0)) if event.get("first", false) else 0)
		earn(engine, faction_id, points, event["type"])


static func _doers(engine: GalaxyEngine, event: Dictionary) -> Array:
	match event["type"]:
		GalaxyEvents.BATTLE_RESOLVED:
			return [event["winner"]] if engine.state.factions.any(func(f: Dictionary) -> bool: return f["id"] == event.get("winner", "")) else []
		GalaxyEvents.DELVE_ENDED:
			return [event["faction"]] if event["outcome"] == "heart" else []
		GalaxyEvents.WARBAND_OVER:
			return [event["faction"]] + event["helpers"] if event["outcome"] == WarbandRules.BROKEN else []
		GalaxyEvents.MISSION_RESOLVED:
			var fleet: Fleet = engine.state.fleets.get(event.get("fleet", ""))
			return [fleet.owner] if event.get("success", false) and fleet != null else []
		GalaxyEvents.HERO_LEVELED:
			var hero: Hero = engine.state.heroes.get(event["hero"])
			return [hero.owner] if hero != null and not hero.owner.is_empty() else []
	if event.has("factions"):
		return event["factions"]
	if event.has("faction"):
		return [event["faction"]]
	var planet: Planet = engine.state.planets.get(event.get("planet", ""))
	return [planet.owner] if planet != null and not planet.owner.is_empty() else []


static func earn(engine: GalaxyEngine, faction_id: String, points: int, deed: String = "") -> void:
	var r := of(engine, faction_id)
	r["points"] = int(r["points"]) + points
	if not deed.is_empty():
		r["deeds"][deed] = int(r["deeds"].get(deed, 0)) + 1
	while int(r["points"]) >= needed(engine, int(r["level"])):
		r["points"] = int(r["points"]) - needed(engine, int(r["level"]))
		r["level"] = int(r["level"]) + 1
		var three := draw(engine, faction_id, int(r["level"]))
		if three.is_empty():
			continue
		(r["offers"] as Array).append(three)
		engine.emit({"type": GalaxyEvents.RENOWN_LEVEL, "faction": faction_id, "level": r["level"], "cards": three})


# --- The cards --------------------------------------------------------------------

## Three different cards for this level.
static func draw(engine: GalaxyEngine, faction_id: String, level: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d|%s|%d" % [engine.state.seed_value, faction_id, level])
	var out: Array = []
	var waiting: Array = []
	for o: Array in of(engine, faction_id)["offers"]:
		waiting.append_array(o)
	var families := {}
	for i in CHOICES:
		var pool: Array = []
		var total := 0.0
		for id: String in engine.data.renown.get("legacies", {}):
			if id in out or id in waiting or not available(engine, faction_id, id):
				continue
			var w := weight(engine, id, level) * (0.35 if families.has(engine.data.renown["legacies"][id]["family"]) else 1.0)
			pool.append([id, w])
			total += w
		if pool.is_empty():
			break
		var roll := rng.randf() * total
		var pick: String = pool[pool.size() - 1][0]
		for entry: Array in pool:
			roll -= float(entry[1])
			if roll <= 0.0:
				pick = entry[0]
				break
		out.append(pick)
		families[engine.data.renown["legacies"][pick]["family"]] = true
	return out


static func weight(engine: GalaxyEngine, id: String, level: int) -> float:
	var card: Dictionary = engine.data.renown["legacies"][id]
	var row: Dictionary = engine.data.renown["rarity"][card["rarity"]]
	var share := maxf(float(row["weight"]) + float(row["per_level"]) * level, float(row["min"]))
	var peers := 0
	for other: Dictionary in engine.data.renown["legacies"].values():
		peers += int(other["rarity"] == card["rarity"])
	return share / peers


static func available(engine: GalaxyEngine, faction_id: String, id: String) -> bool:
	var card: Dictionary = engine.data.renown["legacies"][id]
	var r := of(engine, faction_id)
	if (r["cards"] as Array).count(id) >= int(card.get("times", 1)):
		return false
	for fx: Dictionary in card.get("now", []):
		if fx["type"] == "chart_home" and int(r["level"]) > 6:
			return false  # nothing left to chart by then
		if fx["type"] == "free_ship" and fx["unit"] == "destroyer" and int(r["level"]) < 4:
			return false
	return true


## A card's text with its numbers at this level filled in.
static func text(engine: GalaxyEngine, id: String, level: int) -> String:
	var card: Dictionary = engine.data.renown["legacies"][id]
	var values := {}
	for fx: Dictionary in _now(card, level):
		for k: String in fx:
			if fx[k] is int or fx[k] is float:
				values[k] = int(fx[k])
	return str(card["text"]).format(values)


static func _now(card: Dictionary, level: int) -> Array:
	var out: Array = []
	var mul := 1.0 + float(card.get("scale", 0.0)) * maxi(level - 1, 0)
	for fx: Dictionary in card.get("now", []):
		var scaled := fx.duplicate(true)
		if mul > 1.0:
			for k: String in scaled:
				if scaled[k] is float or scaled[k] is int:
					scaled[k] = int(round(float(scaled[k]) * mul / 5.0) * 5)
		out.append(scaled)
	return out


static func choose_error(engine: GalaxyEngine, faction_id: String, id: String) -> String:
	if not enabled(engine):
		return "No renown in this campaign"
	return "" if id in offer(engine, faction_id) else "That legacy isn't on offer"


## Takes a card: returns what it brought right away, as lines.
static func choose(engine: GalaxyEngine, faction_id: String, id: String) -> void:
	var r := of(engine, faction_id)
	(r["offers"] as Array).pop_front()
	(r["cards"] as Array).append(id)
	var card: Dictionary = engine.data.renown["legacies"][id]
	var lines: Array[String] = []
	for fx: Dictionary in _now(card, int(r["level"])):
		var line := _apply(engine, faction_id, fx)
		if not line.is_empty():
			lines.append(line)
	engine.hex_cache.clear()
	engine.emit({"type": GalaxyEvents.LEGACY_CHOSEN, "faction": faction_id, "legacy": id, "level": r["level"], "lines": lines})


static func _apply(engine: GalaxyEngine, faction_id: String, fx: Dictionary) -> String:
	var s := engine.state
	match fx["type"]:
		"research_done":
			var research: Dictionary = s.research[faction_id]
			var tech: String = research.get("current", "")
			if tech.is_empty():
				research["progress"] = int(research["progress"]) + 60
				return "+60 research"
			var left := maxi(ResearchRules.cost(engine, tech, faction_id) - int(research["progress"]), 0)
			research["progress"] = int(research["progress"]) + left
			research["turns"] = maxi(int(research.get("turns", 0)), 99)
			return "%s is finished next turn" % engine.data.techs[tech]["name"]
		"chart_home":
			var home := s.home_planet(faction_id)
			if home == null:
				return ""
			for c in (engine.system_cells(home.system_id) if engine.is_sector() else s.grid.cells()):
				s.explored[faction_id][c] = true
			engine.find_wonders_seen(faction_id)
			return "The home system is charted"
		"hero_xp":
			for hero: Hero in s.heroes.values():
				if hero.owner == faction_id and hero.status not in [Hero.DEAD, Hero.CAPTURED]:
					engine.grant_xp(hero, int(fx["amount"]))
			return "Heroes gain %d experience" % int(fx["amount"])
		"random_item":
			var pool: Array = engine.data.items.keys().filter(func(i: String) -> bool: return not engine.data.items[i].get("starter", false))
			pool.sort()
			if pool.is_empty():
				return ""
			var item: String = pool[s.rng.randi() % pool.size()]
			s.inventory[faction_id].append(item)
			return "Received %s" % engine.data.items[item].get("name", item)
	return EventRules.apply_effect(engine, faction_id, fx)


## The lasting effects of the cards a faction holds.
static func effects(engine: GalaxyEngine, faction_id: String) -> Array:
	var out: Array = []
	if engine.state.renown.has(faction_id):
		for id: String in engine.state.renown[faction_id]["cards"]:
			out.append_array(engine.data.renown.get("legacies", {}).get(id, {}).get("effects", []))
	return out


# --- AI ----------------------------------------------------------------------------

## The card an AI takes: what its empire has little of, rarer cards first.
static func ai_pick(engine: GalaxyEngine, faction_id: String) -> String:
	var best := ""
	var best_worth := -1.0
	var early := engine.state.turn_number < 60
	for id: String in offer(engine, faction_id):
		var card: Dictionary = engine.data.renown["legacies"][id]
		var worth: float = {"common": 1.0, "rare": 1.6, "epic": 2.6}[card["rarity"]]
		worth *= {"growth": 1.3 if early else 0.8, "science": 1.2, "industry": 1.1, "commerce": 1.15, "war": 0.8 if early else 1.2,
				"frontier": 0.9 if early else 0.6}.get(card["family"], 1.0)
		if worth > best_worth:
			best_worth = worth
			best = id
	return best
