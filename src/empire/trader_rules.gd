class_name TraderRules
extends RefCounted
## Visiting traders. A trading power (a faction with "market": true, e.g. the Ceres Free Traders)
## sends freighters through the jump gates to the major powers it is at peace with. A freighter
## comes out of the gate, flies to the host's best trading world, docks for a turn (paying the host
## credits and the goods its buildings draw), sometimes offers a permanent trade route, and leaves
## through the gate again. Raiders prey on freighters: lose one in your system and your route with
## that trader is suspended for a while.
##
## Tuning lives in economy.json "trader_visits":
##   "chance": per trader turn, a host without a freighter on the way gets one with this chance,
##   "chance_per_attraction", "chance_max", "route_chance": the host's chance when it has a route,
##   "attraction": {building id: n} (draws more traders), "goods": {building id: resource} (draws
##   traders who pay in that resource as well as credits), "pay_credits", "pay_per_attraction",
##   "goods_amount": {resource: n}, "dock_turns", "offer_chance", "route_income", "route_per_attraction",
##   "suspend_turns" (route suspended after a freighter is lost), "offer_turns" (an offer stays open),
##   "expire_turns" (a freighter that can't get anywhere gives up).
##
## State: GalaxyState.trade_visits {fleet id: {"trader", "host", "planet", "stage": "inbound" |
## "docked" | "outbound", "until", "goods", "expires"}}, trade_routes {host: {trader id: {"planet",
## "since", "income", "suspended_until"}}}, trade_offers {host: {"trader", "planet", "income", "expires"}}.

const FREIGHTER := "freighter"


static func spec(engine: GalaxyEngine) -> Dictionary:
	return engine.data.economy.get("trader_visits", {})


static func is_trader(engine: GalaxyEngine, faction_id: String) -> bool:
	return bool(engine.state.faction(faction_id).get("market", false)) and engine.is_sector()


## How strongly a world draws traders: the "attraction" of its buildings, summed.
static func attraction(engine: GalaxyEngine, planet: Planet) -> int:
	var table: Dictionary = spec(engine).get("attraction", {})
	var n := 0
	for b in planet.bodies:
		for building: String in b.get("buildings", []):
			n += int(table.get(building, 0))
	return n


## The goods a world's traders bring (resources its buildings draw), one entry per building.
static func goods_of(engine: GalaxyEngine, planet: Planet) -> Array[String]:
	var table: Dictionary = spec(engine).get("goods", {})
	var out: Array[String] = []
	for b in planet.bodies:
		for building: String in b.get("buildings", []):
			if table.has(building):
				out.append(str(table[building]))
	return out


## A trader's turn: move its visits along, then maybe send new freighters out.
static func run(engine: GalaxyEngine, trader: String) -> void:
	if not is_trader(engine, trader):
		return
	var s := engine.state
	for fleet_id: String in s.trade_visits.keys():
		var visit: Dictionary = s.trade_visits[fleet_id]
		if visit["trader"] == trader:
			_advance(engine, fleet_id, visit)
	_expire_offers(engine)
	for f in s.factions:
		var host: String = f["id"]
		if f.get("role", "major") == "major" and not s.is_eliminated(host) and not s.at_war(trader, host) \
				and not _has_visit(engine, trader, host):
			_maybe_send(engine, trader, host)


static func _has_visit(engine: GalaxyEngine, trader: String, host: String) -> bool:
	for v: Dictionary in engine.state.trade_visits.values():
		if v["trader"] == trader and v["host"] == host:
			return true
	return false


## The host's best trading world outside the trader's own system, or null.
static func best_world(engine: GalaxyEngine, trader: String, host: String) -> Planet:
	var s := engine.state
	var trader_home := s.home_planet(trader)
	var best: Planet = null
	var best_score := -1
	for p in s.planets_of(host):
		if not p.has_colony() or p.is_blockaded() or engine.gates_of(p.system_id).is_empty():
			continue
		if trader_home != null and p.system_id == trader_home.system_id:
			continue
		var pop := 0
		for b in p.colonies():
			pop += EmpireRules.pop(b)
		var score := attraction(engine, p) * 10 + pop
		if score > best_score:
			best_score = score
			best = p
	return best


static func _maybe_send(engine: GalaxyEngine, trader: String, host: String) -> void:
	var s := engine.state
	var sp := spec(engine)
	var planet := best_world(engine, trader, host)
	var home := s.home_planet(trader)
	if planet == null or home == null:
		return
	var chance := float(sp.get("chance", 0.08)) + float(sp.get("chance_per_attraction", 0.04)) * attraction(engine, planet)
	var route := route_of(engine, host, trader)
	if not route.is_empty() and not is_suspended(engine, route):
		chance = maxf(chance, float(sp.get("route_chance", 0.35)))
	if s.rng.randf() >= minf(chance, float(sp.get("chance_max", 0.5))):
		return
	var fleet := Fleet.new()
	fleet.id = s.make_uid("fleet")
	fleet.owner = trader
	fleet.name = "%s Freighter %d" % [s.faction(trader).get("name", trader).split(" ")[0], s.next_uid]
	var def: Dictionary = engine.data.units[FREIGHTER]
	fleet.ships.append({"uid": s.make_uid("ship"), "unit": FREIGHTER, "name": fleet.name,
			"hull": int(def["stats"]["max_hull"])})
	var arrive := s.turn_number + engine.jump_turns(trader, home.system_id, planet.system_id)
	fleet.transit = {"from": home.system_id, "to": planet.system_id, "depart": s.turn_number, "arrive": arrive}
	fleet.cell = GalaxyEngine.TRANSIT_CELL
	fleet.moves_left = 0
	s.fleets[fleet.id] = fleet
	var goods := goods_of(engine, planet)
	s.trade_visits[fleet.id] = {"trader": trader, "host": host, "planet": planet.id, "stage": "inbound", "until": 0,
			"goods": goods[s.rng.randi_range(0, goods.size() - 1)] if not goods.is_empty() else "",
			"expires": arrive + int(sp.get("expire_turns", 20))}
	engine.emit({"type": GalaxyEvents.TRADER_COMING, "fleet": fleet.id, "trader": trader, "host": host,
			"planet": planet.id, "arrive": arrive})


static func _advance(engine: GalaxyEngine, fleet_id: String, visit: Dictionary) -> void:
	var s := engine.state
	var fleet: Fleet = s.fleets.get(fleet_id)
	var planet: Planet = s.planets.get(visit["planet"])
	if fleet == null:
		_lost(engine, fleet_id, visit)
		return
	if fleet.in_transit():
		return
	if planet == null or planet.owner != visit["host"] or s.turn_number > int(visit["expires"]) \
			or s.at_war(visit["trader"], visit["host"]):
		visit["stage"] = "outbound"
	match visit["stage"]:
		"inbound":
			if s.grid.distance(fleet.cell, planet.cell) <= 1:
				_dock(engine, fleet, visit, planet)
			else:
				_go(engine, fleet, _berth(engine, planet, fleet))
		"docked":
			if s.turn_number >= int(visit["until"]):
				visit["stage"] = "outbound"
				_go(engine, fleet, _gate_cell(engine, fleet))
		"outbound":
			if engine.at_gate(fleet):
				s.fleets.erase(fleet_id)
				s.trade_visits.erase(fleet_id)
				engine.emit({"type": GalaxyEvents.TRADER_LEFT, "fleet": fleet_id, "trader": visit["trader"], "host": visit["host"]})
			else:
				_go(engine, fleet, _gate_cell(engine, fleet))


static func _go(engine: GalaxyEngine, fleet: Fleet, cell: Vector2i) -> void:
	if cell != fleet.cell and cell != GalaxyEngine.TRANSIT_CELL:
		fleet.order = {"action": "goto", "cell": [cell.x, cell.y]}


## A free cell beside the planet for the freighter to dock at.
static func _berth(engine: GalaxyEngine, planet: Planet, fleet: Fleet) -> Vector2i:
	var s := engine.state
	var best := planet.cell
	var best_d := 1 << 20
	for c in s.grid.neighbors(planet.cell):
		if not s.grid.is_passable(c) or (s.fleet_at(c) != null and s.fleet_at(c) != fleet) or s.planet_at(c) != null:
			continue
		var d := s.grid.distance(c, fleet.cell)
		if d < best_d:
			best_d = d
			best = c
	return best


static func _gate_cell(engine: GalaxyEngine, fleet: Fleet) -> Vector2i:
	var sys := engine.system_at(fleet.cell)
	var best := GalaxyEngine.TRANSIT_CELL
	var best_d := 1 << 20
	for g in engine.gates_of(sys):
		for c in engine.state.grid.neighbors(g):
			if engine.state.grid.is_passable(c) and (engine.state.fleet_at(c) == null or engine.state.fleet_at(c) == fleet):
				var d := engine.state.grid.distance(c, fleet.cell)
				if d < best_d:
					best_d = d
					best = c
	return best


## Docked at the host's world: pay, maybe offer a route.
static func _dock(engine: GalaxyEngine, fleet: Fleet, visit: Dictionary, planet: Planet) -> void:
	var s := engine.state
	var sp := spec(engine)
	var host: String = visit["host"]
	var trader: String = visit["trader"]
	visit["stage"] = "docked"
	visit["until"] = s.turn_number + int(sp.get("dock_turns", 1))
	fleet.order = {}
	var credits := int(sp.get("pay_credits", 12)) + int(sp.get("pay_per_attraction", 3)) * attraction(engine, planet)
	var stock: Dictionary = s.resources[host]
	stock["credits"] = int(stock.get("credits", 0)) + credits
	var goods: String = visit.get("goods", "")
	var amount := int(sp.get("goods_amount", {}).get(goods, 0))
	if amount > 0:
		if goods == "research":
			s.research[host]["progress"] = int(s.research[host]["progress"]) + amount
		else:
			stock[goods] = int(stock.get(goods, 0)) + amount
	DiplomacyRules.change_opinion(s, trader, host, 2)
	engine.emit({"type": GalaxyEvents.TRADER_VISITED, "fleet": fleet.id, "trader": trader, "host": host,
			"planet": planet.id, "credits": credits, "goods": goods if amount > 0 else "", "amount": amount})
	if route_of(engine, host, trader).is_empty() and not s.trade_offers.has(host) \
			and s.rng.randf() < float(sp.get("offer_chance", 0.4)):
		var income := int(sp.get("route_income", 4)) + int(sp.get("route_per_attraction", 1)) * attraction(engine, planet)
		s.trade_offers[host] = {"trader": trader, "planet": planet.id, "income": income,
				"expires": s.turn_number + int(sp.get("offer_turns", 5))}
		engine.emit({"type": GalaxyEvents.TRADE_ROUTE_OFFERED, "trader": trader, "host": host, "planet": planet.id, "income": income})
		if s.faction(host).get("controller", "") != "player":
			accept_offer(engine, host)  # the AI always takes the money


## The freighter is gone before it got home: destroyed on the way (raiders, a war).
static func _lost(engine: GalaxyEngine, fleet_id: String, visit: Dictionary) -> void:
	var s := engine.state
	s.trade_visits.erase(fleet_id)
	var route := route_of(engine, visit["host"], visit["trader"])
	var until := s.turn_number + int(spec(engine).get("suspend_turns", 12))
	if not route.is_empty():
		route["suspended_until"] = until
	DiplomacyRules.change_opinion(s, visit["trader"], visit["host"], -2)
	engine.emit({"type": GalaxyEvents.TRADER_LOST, "trader": visit["trader"], "host": visit["host"],
			"planet": visit["planet"], "route_suspended": not route.is_empty(), "until": until})


static func _expire_offers(engine: GalaxyEngine) -> void:
	var s := engine.state
	for host: String in s.trade_offers.keys():
		if s.turn_number > int(s.trade_offers[host]["expires"]):
			s.trade_offers.erase(host)


static func pending_offer(engine: GalaxyEngine, host: String) -> Dictionary:
	return engine.state.trade_offers.get(host, {})


static func accept_offer(engine: GalaxyEngine, host: String) -> void:
	var s := engine.state
	var offer: Dictionary = s.trade_offers.get(host, {})
	if offer.is_empty():
		return
	s.trade_offers.erase(host)
	var routes: Dictionary = s.trade_routes.get_or_add(host, {})
	routes[offer["trader"]] = {"planet": offer["planet"], "since": s.turn_number, "income": int(offer["income"]),
			"suspended_until": -1}
	engine.emit({"type": GalaxyEvents.TRADE_ROUTE_OPENED, "trader": offer["trader"], "host": host,
			"planet": offer["planet"], "income": int(offer["income"])})


static func refuse_offer(engine: GalaxyEngine, host: String) -> void:
	engine.state.trade_offers.erase(host)


static func route_of(engine: GalaxyEngine, host: String, trader: String) -> Dictionary:
	return engine.state.trade_routes.get(host, {}).get(trader, {})


static func is_suspended(engine: GalaxyEngine, route: Dictionary) -> bool:
	return engine.state.turn_number < int(route.get("suspended_until", -1))


## Credits a turn from the faction's trade routes (suspended ones, or with a trader now at war, pay nothing).
static func routes_income(engine: GalaxyEngine, host: String) -> int:
	var s := engine.state
	var total := 0
	var routes: Dictionary = s.trade_routes.get(host, {})
	for trader: String in routes:
		var route: Dictionary = routes[trader]
		var p: Planet = s.planets.get(route["planet"])
		if is_suspended(engine, route) or s.is_eliminated(trader) or s.at_war(trader, host) or p == null or p.owner != host:
			continue
		total += int(route["income"])
	return total


# --- Trade convoys (the major powers' own freighters) ---------------------------------------

## Worlds a faction's convoys can trade at: colonies of powers at peace with it (not raiders),
## outside its home system. A trading power's port pays best.
static func convoy_targets(engine: GalaxyEngine, faction_id: String) -> Array[Planet]:
	var s := engine.state
	var home := s.home_planet(faction_id)
	var out: Array[Planet] = []
	for p: Planet in s.planets.values():
		if p.owner.is_empty() or p.owner == faction_id or not p.has_colony() or s.at_war(faction_id, p.owner):
			continue
		if s.faction(p.owner).get("role", "major") == "barbarian":
			continue
		if home != null and p.system_id == home.system_id:
			continue
		out.append(p)
	return out


## The planet a fleet could trade at right now (next to or at it), or null.
static func convoy_planet(engine: GalaxyEngine, fleet: Fleet) -> Planet:
	for p in convoy_targets(engine, fleet.owner):
		if engine.state.grid.distance(fleet.cell, p.cell) <= 1:
			return p
	return null


static func freighters_in(engine: GalaxyEngine, fleet: Fleet) -> int:
	var n := 0
	for ship in fleet.ships:
		if Fleet.role_of(engine.data, ship["unit"]) == "trade":
			n += Fleet.count_of(ship)
	return n


## Credits one freighter earns selling at `planet`: more the farther from home it came, more at a
## world that draws traders, half again at a trading power's port.
static func convoy_value(engine: GalaxyEngine, faction_id: String, planet: Planet) -> int:
	var sp := spec(engine)
	var home := engine.state.home_planet(faction_id)
	var trip := engine.jump_turns(faction_id, home.system_id, planet.system_id) if home != null and engine.is_sector() else 1
	var value := int(sp.get("convoy_credits", 30)) + int(sp.get("convoy_per_turn", 15)) * trip \
			+ int(sp.get("pay_per_attraction", 3)) * attraction(engine, planet)
	if engine.state.faction(planet.owner).get("market", false):
		value = roundi(value * float(sp.get("convoy_port_mul", 1.5)))
	return value


static func convoy_error(engine: GalaxyEngine, faction_id: String, fleet_id: String) -> String:
	var fleet: Fleet = engine.state.fleets.get(fleet_id)
	if fleet == null or fleet.owner != faction_id:
		return "Not your fleet"
	if freighters_in(engine, fleet) == 0:
		return "No freighters in this fleet"
	if fleet.in_transit():
		return "In transit"
	if convoy_planet(engine, fleet) == null:
		return "Fly next to a trading port, or a colony of a power at peace with you, outside your home system"
	if fleet.moves_left <= 0:
		return "No moves left this turn"
	return ""


## Sells every freighter's cargo; the freighters are used up (an escort stays).
static func deliver(engine: GalaxyEngine, fleet: Fleet) -> void:
	var s := engine.state
	var planet := convoy_planet(engine, fleet)
	var n := freighters_in(engine, fleet)
	var credits := convoy_value(engine, fleet.owner, planet) * n
	s.resources[fleet.owner]["credits"] = int(s.resources[fleet.owner].get("credits", 0)) + credits
	DiplomacyRules.change_opinion(s, planet.owner, fleet.owner, 3 * n)
	var kept: Array[Dictionary] = []
	for ship in fleet.ships:
		if Fleet.role_of(engine.data, ship["unit"]) != "trade":
			kept.append(ship)
	fleet.ships = kept
	fleet.moves_left = 0
	engine.emit({"type": GalaxyEvents.CONVOY_DELIVERED, "faction": fleet.owner, "fleet": fleet.id, "planet": planet.id,
			"partner": planet.owner, "freighters": n, "credits": credits})
	if fleet.ships.is_empty():
		s.fleets.erase(fleet.id)
