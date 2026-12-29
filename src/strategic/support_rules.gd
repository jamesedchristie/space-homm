class_name SupportRules
extends RefCounted
## Fleets that stand together (campaigns with "battle_support": true): when a fleet or a world is attacked,
## the defender's other fleets within one hex, and those of allies and of powers sent to help, join the
## battle on its side.

const REACH := 1
const MOST := 3


static func enabled(engine: GalaxyEngine) -> bool:
	return bool(engine.campaign.get("battle_support", false))


## The fleets that would join `defender` (a faction) against `attacker` in a battle at `cell`, strongest first.
static func fleets(engine: GalaxyEngine, cell: Vector2i, attacker: String, defender: String, except_id: String = "") -> Array[Fleet]:
	var out: Array[Fleet] = []
	if not enabled(engine) or defender.is_empty():
		return out
	for f: Fleet in engine.state.fleets.values():
		if f.id == except_id or f.in_transit() or engine.state.grid.distance(f.cell, cell) > REACH or f.is_civilian_only(engine.data):
			continue
		if sides_with(engine, f, defender) and engine.state.at_war(f.owner, attacker):
			out.append(f)
	out.sort_custom(func(a: Fleet, b: Fleet) -> bool:
		var sa := a.strength(engine.data)
		var sb := b.strength(engine.data)
		return sa > sb or (sa == sb and a.id < b.id))
	return out.slice(0, MOST)


static func sides_with(engine: GalaxyEngine, fleet: Fleet, defender: String) -> bool:
	return fleet.owner == defender or DiplomacyRules.allied(engine.state, fleet.owner, defender) \
			or engine.state.aid.get(fleet.id, {}).get("for", "") == defender


static func strength(engine: GalaxyEngine, cell: Vector2i, attacker: String, defender: String, except_id: String = "") -> float:
	var total := 0.0
	for f in fleets(engine, cell, attacker, defender, except_id):
		total += f.strength(engine.data)
	return total


## `count` more deployment cells ([x, y] pairs) round the ones a battle map gives the defender.
static func extra_slots(data: DataRegistry, map_def: Dictionary, count: int) -> Array:
	var grid := GridFactory.from_map(map_def, data.terrain)
	var used := {}
	var frontier: Array[Vector2i] = []
	for side: String in map_def["deployment"]:
		for pair: Array in map_def["deployment"][side]:
			var c := grid.cell_from_layout(Vector2i(int(pair[0]), int(pair[1])))
			used[c] = true
			if side == "east":
				frontier.append(c)
	var out: Array = []
	var i := 0
	while i < frontier.size() and out.size() < count:
		for n in grid.neighbors(frontier[i]):
			if used.has(n) or not grid.is_passable(n):
				continue
			used[n] = true
			frontier.append(n)
			var at := grid.layout_from_cell(n)
			out.append([at.x, at.y])
			if out.size() >= count:
				break
		i += 1
	return out
