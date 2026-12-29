class_name WarbandRules
extends RefCounted
## Warbands (campaigns with "warbands": true, data/strategic/warbands.json): raiders on their way.
## Every major power has a clock; when it runs out a raider faction with a den left sends a warband at one
## of its worlds. It is sighted turns ahead, and how much is known of it depends on scans, observatories and
## Gate Monitoring. Until it comes the target can gather its fleets beside the world (SupportRules), call
## friends (their fleets fly straight there), or hire privateers. A warband that is beaten leaves a bounty;
## one that gets through sacks the world and goes home.
##
## State: GalaxyState.warbands[id] = {"id", "by": raiders, "target": faction, "planet", "system", "warlord",
## "name", "sent", "arrive", "fleets": [ids], "strength": at launch, "seen": bool, "scans": {faction: n},
## "called": bool, "hired": bool, "helpers": [factions], "landed": turn or 0};
## GalaxyState.warband_clock[faction] = turn of the next one.

const BROKEN := "broken"
const SACKED := "sacked"
const LEFT := "left"


static func enabled(engine: GalaxyEngine) -> bool:
	return bool(engine.campaign.get("warbands", false))


static func cfg(engine: GalaxyEngine) -> Dictionary:
	return engine.data.warbands


static func against(engine: GalaxyEngine, faction_id: String) -> Array:
	return engine.state.warbands.values().filter(func(b: Dictionary) -> bool: return b["target"] == faction_id and b["seen"])


## The warband a fleet belongs to, or {}.
static func band_of(engine: GalaxyEngine, fleet_id: String) -> Dictionary:
	for b: Dictionary in engine.state.warbands.values():
		if fleet_id in b["fleets"]:
			return b
	return {}


static func turns_left(engine: GalaxyEngine, band: Dictionary) -> int:
	return maxi(int(band["arrive"]) - engine.state.turn_number, 0)


# --- Their turn and ours ----------------------------------------------------------

## At the start of every faction's turn.
static func update(engine: GalaxyEngine, faction_id: String) -> void:
	if not enabled(engine):
		return
	settle(engine)
	var s := engine.state
	var role: String = s.faction(faction_id).get("role", "major")
	if role == "barbarian":
		for band: Dictionary in s.warbands.values():
			if band["by"] == faction_id and int(band["landed"]) > 0 \
					and s.turn_number > int(band["landed"]) + int(cfg(engine).get("linger", 6)):
				_finish(engine, band, LEFT)
	elif role == "major":
		_dismiss(engine, faction_id)
		_tick_clock(engine, faction_id)
		for band: Dictionary in s.warbands.values():
			if band["target"] == faction_id and not band["seen"] and turns_left(engine, band) <= _notice(engine, faction_id):
				_sight(engine, band)


static func _notice(engine: GalaxyEngine, faction_id: String) -> int:
	return int(cfg(engine).get("notice", 6)) + 2 * int(EmpireRules.modifier(engine, faction_id, "transit_intel"))


static func _sight(engine: GalaxyEngine, band: Dictionary) -> void:
	band["seen"] = true
	engine.emit({"type": GalaxyEvents.WARBAND_SIGHTED, "faction": band["target"], "warband": band["id"], "by": band["by"],
			"planet": band["planet"], "arrive": band["arrive"], "name": band["name"], "warlord": band["warlord"]})


static func _tick_clock(engine: GalaxyEngine, faction_id: String) -> void:
	var s := engine.state
	if s.home_planet(faction_id) == null:
		return
	if not s.warband_clock.has(faction_id):
		s.warband_clock[faction_id] = _roll(engine, cfg(engine)["first_turn"])
	if s.turn_number < int(s.warband_clock[faction_id]):
		return
	s.warband_clock[faction_id] = s.turn_number + _roll(engine, cfg(engine)["every"])
	launch(engine, faction_id)


static func _roll(engine: GalaxyEngine, between: Array) -> int:
	return engine.state.rng.randi_range(int(between[0]), int(between[1]))


# --- Sending one --------------------------------------------------------------------

## Raider factions with a den left that are at war with `target`.
static func senders(engine: GalaxyEngine, target: String) -> Array[String]:
	var out: Array[String] = []
	for f in engine.state.factions:
		if f.get("role", "") == "barbarian" and not f.get("dormant", false) and engine.state.at_war(f["id"], target) \
				and not engine.state.is_eliminated(f["id"]) and not engine.state.planets_of(f["id"]).is_empty():
			out.append(f["id"])
	return out


## Sends a warband at `target` now; returns it, or {} if nobody is left to send one.
static func launch(engine: GalaxyEngine, target: String, by: String = "") -> Dictionary:
	var s := engine.state
	var from := senders(engine, target)
	if by.is_empty():
		if from.is_empty():
			return {}
		by = from[s.rng.randi() % from.size()]
	var planet := _pick_target(engine, target)
	if planet == null:
		return {}
	var lords: Array = cfg(engine)["warlords"].get(by, cfg(engine)["warlords"][""])
	var lord: Array = lords[s.rng.randi() % lords.size()]
	var id := s.make_uid("warband")
	var notice := _notice(engine, target)
	var band := {"id": id, "by": by, "target": target, "planet": planet.id, "system": planet.system_id, "warlord": lord[0], "name": lord[1],
			"sent": s.turn_number, "arrive": s.turn_number + notice, "fleets": [], "strength": 0.0, "seen": false, "scans": {},
			"called": false, "hired": false, "helpers": [], "landed": 0}
	var budget := strength_for(engine, target, by, planet)
	var parts := clampi(ceili(budget / float(cfg(engine)["fleet_strength"])), 1, int(cfg(engine)["max_fleets"]))
	for i in parts:
		var fleet := _muster(engine, by, budget / parts, _tier(engine)["ships"], str(lord[1]) if i == 0 else "%s, %s wing" % [lord[1], ["second", "third", "fourth"][mini(i - 1, 2)]])
		fleet.transit = {"from": _den_system(engine, by, planet.system_id), "to": planet.system_id, "depart": s.turn_number,
				"arrive": band["arrive"], "warband": id}
		band["fleets"].append(fleet.id)
		band["strength"] = float(band["strength"]) + fleet.strength(engine.data)
	s.warbands[id] = band
	_sight(engine, band)
	return band


## How strong a warband against `target` is now: in step with the turn and with what the target can muster,
## and a little stronger for every den left standing.
static func strength_for(engine: GalaxyEngine, target: String, by: String, planet: Planet) -> float:
	var c: Dictionary = cfg(engine)["strength"]
	var t := float(engine.state.turn_number)
	var low := float(c["floor"][0]) + float(c["floor"][1]) * t
	var high := float(c["ceiling"][0]) + float(c["ceiling"][1]) * t
	var theirs := DiplomacyRules.military_strength(engine, target) + planet_strength(engine, planet)
	var dens := mini(engine.state.planets_of(by).size(), int(c["dens_max"]))
	return clampf(theirs * float(c["vs_target"]), low, high) * (1.0 + float(c["per_den"]) * (dens - 1))


static func planet_strength(engine: GalaxyEngine, planet: Planet) -> float:
	var total := 0.0
	for unit_id in EmpireRules.defense_units(engine, planet):
		var stats: Dictionary = engine.data.units[unit_id]["stats"]
		total += float(stats["max_hull"]) + float(stats["max_shields"]) * 0.5
	return total


## A world worth sacking: colonies above all, the capital less often than the rest.
static func _pick_target(engine: GalaxyEngine, faction_id: String) -> Planet:
	var s := engine.state
	var home := s.home_planet(faction_id)
	var pool: Array = []
	var total := 0.0
	for p in s.planets_of(faction_id):
		if p.is_blockaded():
			continue
		var w := 1.0 + p.population() * 0.6 + ModuleRules.modules_of(p).size()
		if not p.has_colony():
			w = 0.5
		elif p == home:
			w *= 0.45
		pool.append([p, w])
		total += w
	var roll := s.rng.randf() * total
	for entry: Array in pool:
		roll -= float(entry[1])
		if roll <= 0.0:
			return entry[0]
	return pool[pool.size() - 1][0] if not pool.is_empty() else null


static func _tier(engine: GalaxyEngine) -> Dictionary:
	var out := {}
	for tier: Dictionary in cfg(engine)["tiers"]:
		if engine.state.turn_number >= int(tier["from"]):
			out = tier
	return out


static func _den_system(engine: GalaxyEngine, by: String, not_this: String) -> String:
	var any := ""
	for p in engine.state.planets_of(by):
		any = p.system_id
		if p.system_id != not_this:
			return any
	return any


## A new fleet of about `budget` strength from a weighted table of ship classes, off the map.
static func _muster(engine: GalaxyEngine, owner: String, budget: float, table: Dictionary, fleet_name: String) -> Fleet:
	var s := engine.state
	var fleet := Fleet.new()
	fleet.id = s.make_uid("fleet")
	fleet.owner = owner
	fleet.name = fleet_name
	fleet.cell = GalaxyEngine.TRANSIT_CELL
	var kinds := table.keys()
	var left := budget
	while fleet.ships.is_empty() or left > 40.0:
		var total := 0
		for k: String in kinds:
			total += int(table[k])
		var roll := s.rng.randi() % total
		var unit: String = kinds[0]
		for k: String in kinds:
			roll -= int(table[k])
			if roll < 0:
				unit = k
				break
		var stats: Dictionary = engine.data.units[unit]["stats"]
		var worth := float(stats["max_hull"]) + float(stats["max_shields"]) * 0.5
		if worth > left * 1.35 and not fleet.ships.is_empty():
			left -= 40.0  # too big for what is left: try again for something smaller
			continue
		left -= worth
		fleet.add_ship(engine.data, {"uid": s.make_uid("ship"), "unit": unit,
				"name": "%s %d" % [engine.data.units[unit].get("name", unit), s.next_uid], "hull": int(stats["max_hull"])})
	s.fleets[fleet.id] = fleet
	return fleet


# --- Coming in -----------------------------------------------------------------------

## Where a fleet flying straight to a world comes out (GalaxyEngine._arrive_fleets): raiders a few hexes
## off, on the side of the jump gate; friends right beside it.
static func arrival_cell(engine: GalaxyEngine, fleet: Fleet) -> Vector2i:
	var s := engine.state
	var band: Dictionary = s.warbands.get(fleet.transit.get("warband", ""), {})
	var planet: Planet = s.planets.get(band.get("planet", fleet.transit.get("planet", "")))
	if planet == null:
		return engine._arrival_cell(fleet.transit["to"])
	var hostile: bool = fleet.id in band.get("fleets", [])
	var near := 4 if hostile else 1
	var gate := planet.cell
	for g in engine.gates_of(planet.system_id):
		gate = g
	var best := GalaxyEngine.TRANSIT_CELL
	var best_worth := INF
	for c in s.grid.cells_within(planet.cell, near + 3):
		var d := s.grid.distance(c, planet.cell)
		if d < near or not s.grid.is_passable(c) or s.fleet_at(c) != null or s.planet_at(c) != null or engine.system_at(c) != planet.system_id:
			continue
		var worth := float(d - near) * 100.0 + float(s.grid.distance(c, gate))
		if worth < best_worth:
			best_worth = worth
			best = c
	return best


## A fleet has come out of transit (GalaxyEngine._arrive_fleets).
static func arrived(engine: GalaxyEngine, fleet: Fleet, warband_id: String) -> void:
	var band: Dictionary = engine.state.warbands.get(warband_id, {})
	if band.is_empty() or fleet.id not in band["fleets"] or int(band["landed"]) > 0:
		return
	band["landed"] = engine.state.turn_number
	if not band["seen"]:
		_sight(engine, band)
	engine.emit({"type": GalaxyEvents.WARBAND_ARRIVED, "faction": band["target"], "warband": band["id"], "by": band["by"],
			"planet": band["planet"], "cell": fleet.cell, "name": band["name"]})


## Where a warband's fleet goes: its target, or the next of the victim's worlds in the system if that one
## is no longer theirs.
static func destination(engine: GalaxyEngine, fleet: Fleet, band: Dictionary) -> Vector2i:
	var s := engine.state
	var planet: Planet = s.planets.get(band["planet"])
	if band.get("sacked", false):
		return fleet.cell
	if planet != null and planet.owner == band["target"]:
		return planet.cell
	var best := fleet.cell
	var best_d := 1 << 30
	for p in s.planets_of(band["target"]):
		var d := s.grid.distance(p.cell, fleet.cell)
		if p.system_id == band["system"] and d < best_d:
			best_d = d
			best = p.cell
	return best


# --- How it ends ----------------------------------------------------------------------

## Closes every warband whose fleets are all gone, or that has what it came for (called after battles and
## at each turn's start).
static func settle(engine: GalaxyEngine) -> void:
	if not enabled(engine):
		return
	for band: Dictionary in engine.state.warbands.values():
		if band.get("sacked", false):
			_finish(engine, band, SACKED)
			continue
		var left: Array = band["fleets"].filter(func(id: String) -> bool: return engine.state.fleets.has(id))
		if left.is_empty():
			_finish(engine, band, BROKEN)


## The raiders got through (GalaxyEngine._plunder): more gold gone and every module dark for a while.
static func sack(engine: GalaxyEngine, planet: Planet, fleet: Fleet) -> void:
	var band := band_of(engine, fleet.id)
	if band.is_empty():
		return
	var c: Dictionary = cfg(engine)["sack"]
	var stock: Dictionary = engine.state.resources[band["target"]]
	var taken := clampi(int(stock.get("credits", 0)), 0, int(c["credits"]))
	stock["credits"] = int(stock["credits"]) - taken
	for m: Dictionary in ModuleRules.modules_of(planet):
		m["offline_until"] = engine.state.turn_number + int(c["offline_turns"])
	band["sacked"] = true  # settle() sends them home


static func _finish(engine: GalaxyEngine, band: Dictionary, outcome: String) -> void:
	var s := engine.state
	s.warbands.erase(band["id"])
	for id: String in band["fleets"]:
		s.fleets.erase(id)
	var bounty := {}
	if outcome == BROKEN:
		var c: Dictionary = cfg(engine)["bounty"]
		for k: String in c:
			bounty[k] = roundi((float(c[k][0]) + float(c[k][1]) * float(band["strength"])) / 5.0) * 5
			s.resources[band["target"]][k] = int(s.resources[band["target"]].get(k, 0)) + int(bounty[k])
		for helper: String in band["helpers"]:
			var thanks := int(cfg(engine)["relief"]["thanks"])
			DiplomacyRules.change_opinion(s, band["target"], helper, thanks)
			DiplomacyRules.change_opinion(s, helper, band["target"], roundi(thanks / 2.0))
	for id: String in s.aid.keys():
		if s.aid[id].get("warband", "") == band["id"]:
			s.aid[id]["until"] = s.turn_number  # their work is done: home
	for f: Fleet in s.fleets.values():
		if f.contract.get("warband", "") == band["id"]:
			f.contract["until"] = mini(int(f.contract["until"]), s.turn_number + int(cfg(engine)["privateers"]["stay"]))
	engine._update_blockades()
	engine.emit({"type": GalaxyEvents.WARBAND_OVER, "faction": band["target"], "warband": band["id"], "by": band["by"], "outcome": outcome,
			"planet": band["planet"], "name": band["name"], "warlord": band["warlord"], "bounty": bounty, "helpers": band["helpers"]})


## Privateers whose contract is up leave; relief fleets whose task is done fly home.
static func _dismiss(engine: GalaxyEngine, faction_id: String) -> void:
	var s := engine.state
	for f in s.fleets_of(faction_id):
		if not f.contract.is_empty() and s.turn_number > int(f.contract["until"]):
			s.fleets.erase(f.id)
			engine.emit({"type": GalaxyEvents.PRIVATEERS_LEFT, "faction": faction_id, "fleet": f.id, "name": f.name})
		elif s.aid.get(f.id, {}).has("warband") and not f.in_transit() and s.turn_number > int(s.aid[f.id]["until"]):
			s.aid.erase(f.id)
			if s.faction(faction_id)["controller"] == "player":
				continue  # theirs to command
			var home := s.home_planet(faction_id)
			if home != null and engine.system_at(f.cell) != home.system_id:
				_fly(engine, f, home, "", 1)


# --- What is known --------------------------------------------------------------------

## 0: something is coming. 1: how many, roughly. 2: which classes and how strong. 3: every ship.
static func intel(engine: GalaxyEngine, viewer: String, band: Dictionary) -> int:
	var level := 1 + int(EmpireRules.modifier(engine, viewer, "transit_intel")) + int(band["scans"].get(viewer, 0))
	if turns_left(engine, band) <= 1:
		level += 1
	for p in engine.state.planets_of(viewer):
		if p.system_id == band["system"] and ModuleRules.modules_of(p).any(func(m: Dictionary) -> bool: return m["id"] == "observatory"):
			level += 1
			break
	return clampi(level, 0, 3)


## What `viewer` knows of a warband: {"level", "turns", "size": text, "low", "high": ships, "ships": {unit:
## count or 0 for unknown}, "strength": -1 while unknown, "guard": what stands beside the world,
## "coming": friends on the way in time}.
static func report(engine: GalaxyEngine, viewer: String, band: Dictionary) -> Dictionary:
	var level := intel(engine, viewer, band)
	var n := 0
	var ships := {}
	var strength := 0.0
	for id: String in band["fleets"]:
		var f: Fleet = engine.state.fleets.get(id)
		if f == null:
			continue
		n += f.ship_total()
		strength += f.strength(engine.data)
		for ship in f.ships:
			ships[ship["unit"]] = int(ships.get(ship["unit"], 0)) + Fleet.count_of(ship)
	var out := {"level": level, "turns": turns_left(engine, band), "size": "Unknown", "low": 0, "high": 0, "ships": {}, "strength": -1.0}
	if level >= 1:
		for row: Array in cfg(engine)["sizes"]:
			if n <= int(row[1]) or row == cfg(engine)["sizes"].back():
				out["size"] = row[2]
				out["low"] = row[0]
				out["high"] = row[1]
				break
	if level >= 2:
		out["strength"] = strength
		for k: String in ships:
			out["ships"][k] = int(ships[k]) if level >= 3 else 0
	if level >= 3:
		out["low"] = n
		out["high"] = n
	var planet: Planet = engine.state.planets.get(band["planet"])
	out["guard"] = guard(engine, band) if planet != null else 0.0
	out["coming"] = coming(engine, band)
	return out


## What would meet the warband at the world now: its guns, the fleet in orbit and those beside it.
static func guard(engine: GalaxyEngine, band: Dictionary) -> float:
	var planet: Planet = engine.state.planets[band["planet"]]
	var total := planet_strength(engine, planet)
	var there := engine.state.fleet_at(planet.cell)
	if there != null and SupportRules.sides_with(engine, there, band["target"]):
		total += there.strength(engine.data)
	return total + SupportRules.strength(engine, planet.cell, band["by"], band["target"], there.id if there != null else "")


## Friends in transit who will be there in time.
static func coming(engine: GalaxyEngine, band: Dictionary) -> float:
	var total := 0.0
	for f: Fleet in engine.state.fleets.values():
		if f.in_transit() and f.transit.get("relief", "") == band["id"] and int(f.transit["arrive"]) <= int(band["arrive"]) + 1:
			total += f.strength(engine.data)
	return total


static func scan_cost(engine: GalaxyEngine, viewer: String, band: Dictionary) -> int:
	var c: Dictionary = cfg(engine)["scan"]
	return int(c["base"]) + int(c["per_level"]) * int(band["scans"].get(viewer, 0))


# --- Orders (WarbandCommand) -----------------------------------------------------------

static func order_error(engine: GalaxyEngine, cmd: WarbandCommand) -> String:
	var band: Dictionary = engine.state.warbands.get(cmd.warband_id, {})
	if band.is_empty() or not band["seen"]:
		return "That warband is gone"
	var mine: bool = band["target"] == cmd.faction_id
	match cmd.action:
		"scan":
			if intel(engine, cmd.faction_id, band) >= 3:
				return "We already know every ship of it"
			return EmpireRules.afford_error(engine, cmd.faction_id, {"credits": scan_cost(engine, cmd.faction_id, band)})
		"call":
			if not mine:
				return "It isn't coming for you"
			if band["called"]:
				return "You have already called for help"
			return "" if int(band["landed"]) == 0 else "Too late: they are here"
		"hire":
			if not mine:
				return "It isn't coming for you"
			if band["hired"]:
				return "The privateers are already on their way"
			return EmpireRules.afford_error(engine, cmd.faction_id, {"credits": privateer_cost(engine, band)})
		"relieve":
			if mine:
				return "It is your own world: just fly there"
			var fleet: Fleet = engine.state.fleets.get(cmd.fleet_id)
			if fleet == null or fleet.owner != cmd.faction_id or fleet.in_transit() or fleet.is_civilian_only(engine.data):
				return "Pick a warfleet of yours"
			if not engine.can_jump(cmd.faction_id):
				return "Your ships can't leave the system yet"
			if engine.state.at_war(cmd.faction_id, band["target"]):
				return "You are at war with them"
			if not engine.state.at_war(cmd.faction_id, band["by"]):
				return "You are not at war with these raiders"
			return ""
	return "Unknown order"


static func order(engine: GalaxyEngine, cmd: WarbandCommand) -> void:
	var s := engine.state
	var band: Dictionary = s.warbands[cmd.warband_id]
	var planet: Planet = s.planets[band["planet"]]
	match cmd.action:
		"scan":
			s.resources[cmd.faction_id]["credits"] = int(s.resources[cmd.faction_id]["credits"]) - scan_cost(engine, cmd.faction_id, band)
			band["scans"][cmd.faction_id] = int(band["scans"].get(cmd.faction_id, 0)) + 1
			engine.emit({"type": GalaxyEvents.WARBAND_SCANNED, "faction": cmd.faction_id, "warband": band["id"], "level": intel(engine, cmd.faction_id, band)})
		"call":
			band["called"] = true
			var reasons := PackedStringArray()
			var sent := 0
			for f in s.factions:
				if f.get("role", "major") == "barbarian" or f["id"] == cmd.faction_id or s.is_eliminated(f["id"]) or f["controller"] == "player" \
						or not s.has_met(cmd.faction_id, f["id"]):
					continue
				var fleet := spare_fleet(engine, f["id"])
				var why := relief_refusal(engine, f["id"], cmd.faction_id, band, fleet)
				if why.is_empty():
					_send_relief(engine, fleet, band, planet)
					sent += 1
				else:
					reasons.append("%s: %s" % [f["name"], why])
			if sent == 0:
				engine.emit({"type": GalaxyEvents.RELIEF_REFUSED, "faction": cmd.faction_id, "warband": band["id"], "reasons": reasons})
		"hire":
			var price := privateer_cost(engine, band)
			s.resources[cmd.faction_id]["credits"] = int(s.resources[cmd.faction_id]["credits"]) - price
			band["hired"] = true
			var c: Dictionary = cfg(engine)["privateers"]
			var fleet := _muster(engine, cmd.faction_id, float(band["strength"]) * float(c["share"]), c["ships"], "Privateers")
			fleet.contract = {"warband": band["id"], "until": int(band["arrive"]) + int(cfg(engine)["linger"]) + int(c["stay"])}
			fleet.transit = {"from": planet.system_id, "to": planet.system_id, "planet": planet.id, "depart": s.turn_number,
					"arrive": s.turn_number + int(c["turns"]), "relief": band["id"]}
			engine.emit({"type": GalaxyEvents.PRIVATEERS_HIRED, "faction": cmd.faction_id, "warband": band["id"], "fleet": fleet.id,
					"ships": fleet.ship_total(), "credits": price, "arrive": fleet.transit["arrive"]})
		"relieve":
			_send_relief(engine, s.fleets[cmd.fleet_id], band, planet)


static func privateer_cost(engine: GalaxyEngine, band: Dictionary) -> int:
	var c: Dictionary = cfg(engine)["privateers"]
	return roundi((float(c["base"]) + float(c["per_strength"]) * float(band["strength"])) / 5.0) * 5


## Why `helper` won't come ("" if it will, with `fleet`).
static func relief_refusal(engine: GalaxyEngine, helper: String, target: String, band: Dictionary, fleet: Fleet) -> String:
	var s := engine.state
	var c: Dictionary = cfg(engine)["relief"]
	if s.at_war(helper, target):
		return "at war with you"
	if not s.at_war(helper, band["by"]):
		return "they have no quarrel with these raiders"
	var owed := DiplomacyRules.allied(s, helper, target) \
			or (TradeRules.has_pact(s, helper, target) and s.opinion(helper, target) >= int(c["pact_opinion"])) \
			or s.opinion(helper, target) >= int(c["opinion"])
	if not owed:
		return "they don't know you well enough (opinion %d, %d or a trade agreement needed)" % [s.opinion(helper, target), int(c["opinion"])]
	if not engine.can_jump(helper):
		return "their ships can't leave their system yet"
	if not against(engine, helper).is_empty():
		return "raiders are at their own door"
	if fleet == null:
		return "no fleet to spare"
	return ""


## The strongest warfleet a power can part with: free, sound and not all it has.
static func spare_fleet(engine: GalaxyEngine, faction_id: String) -> Fleet:
	var s := engine.state
	var best: Fleet = null
	var total := DiplomacyRules.military_strength(engine, faction_id)
	if s.faction(faction_id).get("role", "major") == "minor":
		total = INF  # a small power with one good fleet sends it
	for f in s.fleets_of(faction_id):
		if f.is_civilian_only(engine.data) or f.has_workers(engine.data) or f.in_transit() or s.aid.has(f.id) or not f.contract.is_empty() \
				or f.hull_ratio(engine.data) < 0.6 or f.strength(engine.data) > total * float(cfg(engine)["relief"]["spare"]):
			continue
		if best == null or f.strength(engine.data) > best.strength(engine.data):
			best = f
	return best


static func _send_relief(engine: GalaxyEngine, fleet: Fleet, band: Dictionary, planet: Planet) -> void:
	var s := engine.state
	if fleet.owner not in band["helpers"]:
		band["helpers"].append(fleet.owner)
	s.aid[fleet.id] = {"for": band["target"], "against": band["by"], "warband": band["id"],
			"until": int(band["arrive"]) + int(cfg(engine)["linger"]) + 2}
	_fly(engine, fleet, planet, band["id"], int(cfg(engine)["relief"]["min_turns"]))
	engine.emit({"type": GalaxyEvents.RELIEF_SENT, "faction": fleet.owner, "for": band["target"], "warband": band["id"], "fleet": fleet.id,
			"ships": fleet.ship_total(), "arrive": fleet.transit["arrive"], "planet": planet.id})


## Straight from where it is to a world, without the detour by the gates.
static func _fly(engine: GalaxyEngine, fleet: Fleet, planet: Planet, relief: String, least: int) -> void:
	var s := engine.state
	var from := engine.system_at(fleet.cell)
	var turns := maxi(engine.jump_turns(fleet.owner, from, planet.system_id) + 1, least) if from != planet.system_id else least
	fleet.transit = {"from": from, "to": planet.system_id, "planet": planet.id, "depart": s.turn_number, "arrive": s.turn_number + turns}
	if not relief.is_empty():
		fleet.transit["relief"] = relief
	fleet.order = {}
	fleet.cell = GalaxyEngine.TRANSIT_CELL
	fleet.moves_left = 0
	engine._update_blockades()


## Warbands on their way to powers that would tell `viewer` about it (allies, trade partners, friends).
static func friends_in_need(engine: GalaxyEngine, viewer: String) -> Array:
	var s := engine.state
	return s.warbands.values().filter(func(b: Dictionary) -> bool:
		return b["target"] != viewer and b["seen"] and s.has_met(viewer, b["target"]) and not s.at_war(viewer, b["target"]) \
				and (DiplomacyRules.allied(s, viewer, b["target"]) or TradeRules.has_pact(s, viewer, b["target"]) \
				or s.opinion(b["target"], viewer) >= 25))


# --- AI ------------------------------------------------------------------------------------

## What an AI power does about warbands coming for it (or null).
static func ai_command(engine: GalaxyEngine, faction_id: String) -> WarbandCommand:
	if not enabled(engine):
		return null
	for band: Dictionary in against(engine, faction_id):
		var need := float(band["strength"]) * 1.1
		var have := guard(engine, band) + coming(engine, band)
		if have >= need or turns_left(engine, band) > 4:
			continue
		var orders: Array[String] = ["call"]
		if int(engine.state.resources[faction_id].get("credits", 0)) >= privateer_cost(engine, band) * 1.6:
			orders.append("hire")
		for action in orders:
			var cmd := WarbandCommand.new(faction_id, band["id"], action)
			if order_error(engine, cmd).is_empty():
				return cmd
	return null


## Where an AI warfleet should wait for a warband that is nearly there: beside the world it is coming for.
static func ai_post(engine: GalaxyEngine, fleet: Fleet) -> Variant:
	if not enabled(engine):
		return null
	var s := engine.state
	var friend: String = s.aid.get(fleet.id, {}).get("for", "")
	for band: Dictionary in s.warbands.values():
		if not band["seen"] or (band["target"] != fleet.owner and band["target"] != friend):
			continue
		var planet: Planet = s.planets.get(band["planet"])
		if planet == null or engine.system_at(fleet.cell) != planet.system_id:
			continue
		var d := s.grid.distance(fleet.cell, planet.cell)
		var needed := ceili(float(maxi(d - 1, 0)) / maxf(engine.fleet_speed(fleet), 1.0))
		if turns_left(engine, band) > needed + 1 and int(band["landed"]) == 0:
			continue
		if d <= 1:
			return fleet.cell
		var orbit := s.fleet_at(planet.cell)
		if orbit == null and planet.owner == fleet.owner:
			return planet.cell
		var best: Variant = null
		for c in s.grid.neighbors(planet.cell):
			if s.grid.is_passable(c) and s.fleet_at(c) == null and s.planet_at(c) == null \
					and (best == null or s.grid.distance(c, fleet.cell) < s.grid.distance(best, fleet.cell)):
				best = c
		if best != null:
			return best
	return null
