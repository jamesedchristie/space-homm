class_name Fleet
extends RefCounted
## A stack of ships moving on the galaxy map. Ships persist between battles:
## hull damage carries over (shields recharge) until repaired at a friendly planet.
##
## Each ship is a Dictionary: {"uid", "unit" (unit def id), "name", "hull"}.

const DEFAULT_SPEED := 3
const DEFAULT_SENSOR := 2

var id: String
var name: String
## The name is that of a ship in it (civilian fleets), not one of the fleet's own (FleetNames).
var borrowed := false
var owner: String
var cell: Vector2i
var ships: Array[Dictionary] = []
var moves_left := 0
## Hook for step 3: the hero commanding this fleet.
var hero_id := ""
## A civilian ship's standing order (OrderShipCommand), carried by its own fleet:
## {"ship", "planet", "body", "action": "job"|"found", "item"}; {} for none.
var order: Dictionary = {}
## Automation (Automation): "explore" for a fleet that explores on its own, "" otherwise.
var auto := ""
## Sector campaigns: {"from", "to": system ids, "depart", "arrive": turns} while flying between star
## systems through the jump gates (the fleet is off the map: cell = GalaxyEngine.TRANSIT_CELL).
var transit: Dictionary = {}


## Hired help (WarbandRules privateers): {"warband", "until": the turn they leave}; {} for a fleet of one's own.
var contract: Dictionary = {}


func in_transit() -> bool:
	return not transit.is_empty()


## Slowest ship sets the pace.
func speed(data: DataRegistry) -> int:
	var s := 1 << 30
	for ship in ships:
		s = mini(s, int(_strategic(data, ship).get("speed", DEFAULT_SPEED)))
	return s if not ships.is_empty() else 0


## Best sensor in the fleet.
func sensor(data: DataRegistry) -> int:
	var s := 0
	for ship in ships:
		s = maxi(s, int(_strategic(data, ship).get("sensor", DEFAULT_SENSOR)))
	return s


## Whether a unit is a civilian ship (colony ship, constructor, troop transport).
static func is_civilian_unit(data: DataRegistry, unit_id: String) -> bool:
	return bool(data.units.get(unit_id, {}).get("strategic", {}).get("civilian", false))


## The unit's civilian role: "colony", "constructor", "transport" ("" for warships).
static func role_of(data: DataRegistry, unit_id: String) -> String:
	return data.units.get(unit_id, {}).get("strategic", {}).get("role", "")


## Which ship designs a faction flies (ModelFactory variant): "raider" (salvaged designs, the
## barbarians' default) or "" (its species' own designs; a faction's "ship_variant": "species").
static func model_variant(faction: Dictionary) -> String:
	var v: String = faction.get("ship_variant", "raider" if faction.get("role", "") == "barbarian" else "")
	return "" if v == "species" else v


## Only civilian ships (and at least one): such a fleet can't fight, and enemy warfleets destroy it.
func is_civilian_only(data: DataRegistry) -> bool:
	for ship in ships:
		if not is_civilian_unit(data, ship["unit"]):
			return false
	return not ships.is_empty()


## Carries a colony ship or constructor (which should not be dragged into battles).
func has_workers(data: DataRegistry) -> bool:
	return has_role(data, "colony") or has_role(data, "constructor")


func has_role(data: DataRegistry, role: String) -> bool:
	for ship in ships:
		if role_of(data, ship["unit"]) == role:
			return true
	return false


## Adds a ship (or a stack) to the fleet: a warship joins the stack of its class if there is one
## (their hull pools: damaged ships patch each other up into whole ones), anything else is a new entry.
func add_ship(data: DataRegistry, ship: Dictionary) -> void:
	if not is_civilian_unit(data, ship["unit"]):
		for entry in ships:
			if entry["unit"] == ship["unit"]:
				var max_hull := int(data.units[ship["unit"]].get("stats", {}).get("max_hull", 1))
				var count := count_of(entry) + count_of(ship)
				var total := int(entry_hull(data, entry) + entry_hull(data, ship))
				var top := total - (count - 1) * max_hull
				while top <= 0 and count > 1:
					count -= 1
					top += max_hull
				entry["count"] = count
				entry["hull"] = clampi(top, 1, max_hull)
				return
	ships.append(ship)


## Whether a ship of this class fits: an existing stack of it, or a free slot.
func can_take(data: DataRegistry, unit_id: String) -> bool:
	if not is_civilian_unit(data, unit_id):
		for entry in ships:
			if entry["unit"] == unit_id:
				return true
	return ships.size() < EmpireRules.MAX_FLEET_SIZE


## Entries this fleet would have after `other` joined it (warship stacks of a class combine).
func merged_size(data: DataRegistry, other: Fleet) -> int:
	var n := ships.size()
	for s in other.ships:
		var stacks := false
		if not is_civilian_unit(data, s["unit"]):
			for e in ships:
				stacks = stacks or e["unit"] == s["unit"]
		if not stacks:
			n += 1
	return n


## Ships in a fleet entry: a stack of `count` ships of one class (1 when not stacked).
static func count_of(ship: Dictionary) -> int:
	return maxi(int(ship.get("count", 1)), 1)


## Hull of a whole entry: its top ship's (ship["hull"]) plus every whole ship behind it.
static func entry_hull(data: DataRegistry, ship: Dictionary) -> float:
	var max_hull := float(data.units[ship["unit"]].get("stats", {}).get("max_hull", 1))
	return float(ship["hull"]) + float(count_of(ship) - 1) * max_hull


## Every ship in the fleet (stacks counted ship by ship).
func ship_total() -> int:
	var n := 0
	for ship in ships:
		n += count_of(ship)
	return n


## Rough combat power for AI decisions: effective hit points of the warships.
func strength(data: DataRegistry) -> float:
	var total := 0.0
	for ship in ships:
		if is_civilian_unit(data, ship["unit"]):
			continue
		var stats: Dictionary = data.units[ship["unit"]].get("stats", {})
		total += entry_hull(data, ship) + float(stats.get("max_shields", 0)) * 0.5 * count_of(ship)
	return total


func hull_ratio(data: DataRegistry) -> float:
	var hull := 0.0
	var max_hull := 0.0
	for ship in ships:
		hull += entry_hull(data, ship)
		max_hull += float(data.units[ship["unit"]].get("stats", {}).get("max_hull", 1)) * count_of(ship)
	return hull / max_hull if max_hull > 0.0 else 0.0


func _strategic(data: DataRegistry, ship: Dictionary) -> Dictionary:
	return data.units[ship["unit"]].get("strategic", {})
