class_name MissionMaps
extends RefCounted
## Where a mission is fought this time. A mission names a hand-made map ("map"), and its guards,
## story beats and goals are written for that map. With "layouts" it can also be fought in other
## places: MissionLayouts draws a floor plan from the seed, and everything the mission has is moved
## to matching spots, by how far in it was on the original (as a share of the way to the goal),
## which side it was on, and whether it was in a doorway. The same seed always gives the same place.
##
##   "layouts": ["map", "spine", "halls"]   plans to pick from ("map" is the hand-made one)
##   "places": ["derelict", "station"]      looks to pick from for drawn plans (data/tactical/places.json);
##                                          without it, the hand-made map's own look

const TRIES := 24
## Terrain that belongs to the mission (it can be a target) rather than to the floor plan.
const HAZARDS := ["fuel_drum", "fuel_tank"]


## A floor plan with walking distances: what matching spots are compared by.
class Survey:
	extends RefCounted
	var w := 0
	var h := 0
	## Steps from the landing zone, for every cell that can be reached.
	var steps := {}
	## How many steps in the goal (or, without one, the farthest corner) is.
	var reach := 1.0
	var doors := {}
	## Cells on one shortest way to the goal.
	var route := {}

	func depth(c: Vector2i) -> float:
		if steps.has(c):
			return float(steps[c]) / reach
		# A spot nobody can stand on (a tank, a wall): the nearest one they can.
		var best := 1.0
		var best_d := INF
		for s: Vector2i in steps:
			var d := Vector2(s - c).length_squared()
			if d < best_d:
				best_d = d
				best = float(steps[s]) / reach
		return best

	func share(c: Vector2i) -> Vector2:
		return Vector2((c.x + 0.5) / w, (c.y + 0.5) / h)


## {"mission": the mission with its cells moved, "map_def": the map} for this seed.
## Seed 0, a mission without "layouts", or a pick of "map" gives the hand-made map untouched.
static func place(data: DataRegistry, mission: Dictionary, map_seed: int) -> Dictionary:
	var hand: Dictionary = data.maps[mission["map"]]
	var untouched := {"mission": mission, "map_def": hand}
	var layouts: Array = mission.get("layouts", [])
	if map_seed == 0 or layouts.is_empty():
		return untouched
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed
	var kind: String = layouts[rng.randi() % layouts.size()]
	if kind == "map":
		return untouched
	for i in TRIES:
		var made := _try(data, mission, hand, kind, rng)
		if not made.is_empty():
			return made
	return untouched


static func _cell(at: Array) -> Vector2i:
	return Vector2i(int(at[0]), int(at[1]))


static func _survey(plan: MissionLayouts.Plan, from: Array[Vector2i], goals: Array[Vector2i], blocked: Dictionary) -> Survey:
	var s := Survey.new()
	s.w = plan.w
	s.h = plan.h
	s.steps = plan.steps(from, blocked)
	var far := 1
	for c: Vector2i in s.steps:
		far = maxi(far, int(s.steps[c]))
		if plan.at(c) == MissionLayouts.DOOR:
			s.doors[c] = true
	s.reach = far
	var near: Variant = null
	for g in goals:
		if s.steps.has(g) and (near == null or int(s.steps[g]) < int(s.steps[near])):
			near = g
	if near != null and int(s.steps[near]) > 0:
		s.reach = s.steps[near]
		var c: Vector2i = near
		while int(s.steps[c]) > 0:
			s.route[c] = true
			for d in MissionLayouts.SIDES:
				if s.steps.has(c + d) and int(s.steps[c + d]) == int(s.steps[c]) - 1:
					c += d
					break
	return s


## The cells of the mission's reach goal (empty for other kinds).
static func _goal_cells(mission: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for o: Dictionary in mission.get("objectives", []):
		if o.get("type", "") == "reach_cells":
			for at: Array in o.get("cells", []):
				out.append(_cell(at))
	return out


## The hand-made map as a plan.
static func _read(map_def: Dictionary) -> MissionLayouts.Plan:
	var plan := MissionLayouts.Plan.new(int(map_def["width"]), int(map_def["height"]), MissionLayouts.FLOOR, RandomNumberGenerator.new())
	var kinds := {"wall": MissionLayouts.WALL, "door": MissionLayouts.DOOR, "crates": MissionLayouts.COVER}
	for id: String in map_def.get("terrain", {}):
		for at: Array in map_def["terrain"][id]:
			if kinds.has(id):
				plan.put(_cell(at), kinds[id])
	return plan


static func _hazards(map_def: Dictionary) -> Dictionary:
	var out := {}
	for id: String in HAZARDS:
		for at: Array in map_def.get("terrain", {}).get(id, []):
			out[_cell(at)] = id
	return out


static func _slots(map_def: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for at: Array in map_def.get("deployment", {}).get("squad", []):
		out.append(_cell(at))
	return out


## One attempt; {} if the plan turned out unfit for the mission.
static func _try(data: DataRegistry, mission: Dictionary, hand: Dictionary, kind: String, rng: RandomNumberGenerator) -> Dictionary:
	var w := clampi(int(hand["width"]) + rng.randi_range(-1, 2), 14, 20)
	var h := clampi(int(hand["height"]) + rng.randi_range(-1, 1), 9, 13)
	var plan := MissionLayouts.build(kind, w, h, rng)
	var squad_size := int(mission.get("squad_size", 4))
	_tidy(plan)

	var old_goals := _goal_cells(mission)
	var old_hazards := _hazards(hand)
	var old := _survey(_read(hand), _slots(hand), old_goals, old_hazards)

	# Landing zone: open floor around the start, nearest the way in first so nobody is boxed in.
	var start := _flood(plan, plan.start, maxi(squad_size, _slots(hand).size()), {})
	if start.size() < squad_size:
		return {}
	var goals: Array[Vector2i] = []
	if not old_goals.is_empty():
		var anchor := plan.goal
		if plan.goal == plan.start:  # a plan that starts in the middle: the goal is out at an edge
			anchor = _pick(plan, _survey(plan, start, [], {}), old, old_goals[0], {}, rng, 5.0)
		goals = _flood(plan, anchor, old_goals.size(), {})
		if goals.size() < old_goals.size():
			return {}
	var now := _survey(plan, start, goals, {})
	if not goals.is_empty():
		var steps := float(now.steps.get(goals[0], 0))
		if steps < maxf(9.0, old.reach * 0.75) or steps > old.reach * 1.7 + 4.0:
			return {}
	if now.steps.size() < w * h * 0.42:
		return {}
	var ahead: Array[Vector2i] = goals if not goals.is_empty() else ([Vector2i(w / 2, h - 1)] as Array[Vector2i])
	start.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var da := Vector2(a - ahead[0]).length_squared()
		var db := Vector2(b - ahead[0]).length_squared()
		return da < db if da != db else a < b)

	var used := {}
	for c in start + goals:
		used[c] = true
	var moved: Dictionary = mission.duplicate(true)
	for o: Dictionary in moved.get("objectives", []):
		if o.get("type", "") == "reach_cells":
			o["cells"] = goals.map(func(c: Vector2i) -> Array: return [c.x, c.y])

	# Fuel: targets and drums, never where they would seal off part of the map.
	var hazards := {}
	for from: Vector2i in old_hazards:
		var at := _pick(plan, now, old, from, used, rng, 2.0, func(c: Vector2i) -> bool:
			return plan.at(c) == MissionLayouts.FLOOR and not now.route.has(c) and not _near(hazards, c, 2) \
					and int(now.steps[c]) >= 4, func(c: Vector2i) -> bool: return _still_open(plan, start, hazards, c))
		if at == Vector2i(-1, -1):
			if old_hazards[from] == "fuel_tank":
				return {}
			continue
		hazards[at] = old_hazards[from]
		used[at] = true
		for o: Dictionary in moved.get("objectives", []):
			for spot: Array in o.get("cells", []):
				if o.get("type", "") == "destroy" and _cell(spot) == from:
					spot[0] = at.x
					spot[1] = at.y
	now = _survey(plan, start, goals, hazards)

	# Hostiles: as far in as they were, and never on top of the landing zone. The ones already
	# hunting the squad start at least as many steps away as on the original, and sleepers lie
	# deeper where there are no doors to keep them from noticing.
	var margin := 3 if now.doors.is_empty() else 0
	var watched := _in_sight(plan, start, 9)
	for e: Dictionary in moved.get("enemies", []):
		var from := _cell(e["at"])
		var steps := int(old.steps.get(from, 6))
		var room := clampi(steps, 5, 11) if e.get("alert", false) else clampi(steps - 1, 4, 7) + margin
		var at := _pick(plan, now, old, from, used, rng, 1.0, func(c: Vector2i) -> bool:
			return int(now.steps[c]) >= room and plan.at(c) != MissionLayouts.DOOR, Callable(), watched)
		if at == Vector2i(-1, -1):
			return {}
		e["at"] = [at.x, at.y]
		used[at] = true

	# Story beats: a patch of floor the size of the original, or a doorway for a doorway.
	var beats := {}
	for t: Dictionary in moved.get("triggers", []):
		var cells: Array = t.get("cells", [])
		if not cells.is_empty():
			var anchor := _cell(cells[cells.size() / 2])
			for at: Array in cells:
				if old.doors.has(_cell(at)):
					anchor = _cell(at)
			var at := _pick(plan, now, old, anchor, used.merged(beats), rng, 1.5, func(c: Vector2i) -> bool:
				return int(now.steps[c]) >= 2 and not _near(beats, c, 2))
			if at == Vector2i(-1, -1):
				return {}
			var patch := _flood(plan, at, cells.size(), used.merged(beats))
			t["cells"] = patch.map(func(c: Vector2i) -> Array: return [c.x, c.y])
			for c in patch:
				beats[c] = true
		_move_spawns(t.get("effects", []), plan, now, old, used, rng)
		for choice: Dictionary in t.get("choices", []):
			_move_spawns(choice.get("effects", []), plan, now, old, used, rng)
			_move_spawns(choice.get("fail_effects", []), plan, now, old, used, rng)

	_furnish(plan, now, hand, used.merged(beats), rng)
	return {"mission": moved, "map_def": _map_def(data, mission, hand, kind, plan, start, hazards, rng)}


static func _move_spawns(effects: Array, plan: MissionLayouts.Plan, now: Survey, old: Survey, used: Dictionary, rng: RandomNumberGenerator) -> void:
	for fx: Dictionary in effects:
		if fx.get("type", "") != "spawn":
			continue
		var taken := used.duplicate()
		for unit: Dictionary in fx.get("units", []):
			var from := _cell(unit["at"])
			var edge := from.x == 0 or from.y == 0 or from.x == old.w - 1 or from.y == old.h - 1
			var at := _pick(plan, now, old, from, taken, rng, 6.0 if edge else 2.0, func(c: Vector2i) -> bool:
				return int(now.steps[c]) >= 3)
			if at != Vector2i(-1, -1):
				unit["at"] = [at.x, at.y]
				taken[at] = true


## The free cell most like `from` on the old map; (-1, -1) if none will do. `side` weighs being on
## the same side of the map against being as far in. `fits` is a slower check, for the best ones only.
## Cells in `avoid` are taken only if nothing else comes close.
static func _pick(plan: MissionLayouts.Plan, now: Survey, old: Survey, from: Vector2i, used: Dictionary,
		rng: RandomNumberGenerator, side: float, allowed: Callable = Callable(), fits: Callable = Callable(),
		avoid: Dictionary = {}) -> Vector2i:
	var depth := old.depth(from)
	var share := old.share(from)
	var was_door := old.doors.has(from)
	var on_route := old.route.has(from)
	var ranked: Array = []
	for c: Vector2i in now.steps:
		if used.has(c) or (allowed.is_valid() and not allowed.call(c)):
			continue
		var score := 4.0 * absf(now.depth(c) - depth) + side * now.share(c).distance_to(share) + rng.randf() * 0.3
		if now.doors.has(c) != was_door:
			score += 1.5
		if on_route and now.route.has(c):
			score -= 0.4
		if avoid.has(c):
			score += 2.5
		ranked.append([score, c])
	ranked.sort()
	for entry: Array in ranked:
		if not fits.is_valid() or fits.call(entry[1]):
			return entry[1]
	return Vector2i(-1, -1)


## Cells in plain sight of the landing zone: nobody should start there, or they would open fire
## before the squad has done anything.
static func _in_sight(plan: MissionLayouts.Plan, start: Array[Vector2i], within: int) -> Dictionary:
	var out := {}
	for y in plan.h:
		for x in plan.w:
			var c := Vector2i(x, y)
			for s in start:
				var steps := maxi(absi(c.x - s.x), absi(c.y - s.y))
				if steps > within or out.has(c):
					continue
				var clear := true
				for i in range(1, steps):
					var p := Vector2(s).lerp(Vector2(c), float(i) / steps).round()
					if plan.at(Vector2i(p)) in [MissionLayouts.WALL, MissionLayouts.DOOR]:
						clear = false
						break
				if clear:
					out[c] = true
	return out


static func _near(spots: Dictionary, c: Vector2i, distance: int) -> bool:
	for s: Vector2i in spots:
		if maxi(absi(s.x - c.x), absi(s.y - c.y)) <= distance:
			return true
	return false


## Every cell that could be reached still can be with something solid on `c`.
static func _still_open(plan: MissionLayouts.Plan, start: Array[Vector2i], blocked: Dictionary, c: Vector2i) -> bool:
	var before := plan.steps(start, blocked).size()
	var after := blocked.duplicate()
	after[c] = true
	return plan.steps(start, after).size() == before - 1


## `count` open cells around `from`, nearest first (never through doors or walls).
static func _flood(plan: MissionLayouts.Plan, from: Vector2i, count: int, used: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var queue: Array[Vector2i] = [from]
	var seen := {from: true}
	var i := 0
	while i < queue.size() and out.size() < count:
		var c := queue[i]
		i += 1
		if plan.at(c) == MissionLayouts.WALL:
			continue
		if not used.has(c):
			out.append(c)
		if plan.at(c) == MissionLayouts.DOOR:
			continue
		# Square patches rather than long lines.
		for d: Vector2i in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, -1), Vector2i(-1, 0)]:
			var n := c + d
			if not seen.has(n) and plan.at(n) == MissionLayouts.FLOOR:
				seen[n] = true
				queue.append(n)
	return out


## Fills pockets nobody can reach, and takes out doors that lead nowhere or stand free of a wall.
static func _tidy(plan: MissionLayouts.Plan) -> void:
	for y in plan.h:
		for x in plan.w:
			var c := Vector2i(x, y)
			if plan.at(c) != MissionLayouts.DOOR:
				continue
			var ew := plan.at(c + Vector2i(1, 0)) == MissionLayouts.WALL and plan.at(c + Vector2i(-1, 0)) == MissionLayouts.WALL
			var ns := plan.at(c + Vector2i(0, 1)) == MissionLayouts.WALL and plan.at(c + Vector2i(0, -1)) == MissionLayouts.WALL
			if ew and ns:
				plan.put(c, MissionLayouts.WALL)
			elif not ew and not ns:
				plan.put(c, MissionLayouts.FLOOR)
	var reached := plan.steps([plan.start])
	for y in plan.h:
		for x in plan.w:
			if not reached.has(Vector2i(x, y)):
				plan.put(Vector2i(x, y), MissionLayouts.WALL)


## Cover on open floor, about as much as the hand-made map has, some of it in pairs.
static func _furnish(plan: MissionLayouts.Plan, now: Survey, hand: Dictionary, keep: Dictionary, rng: RandomNumberGenerator) -> void:
	var old_cells := float(int(hand["width"]) * int(hand["height"]) - (hand["terrain"].get("wall", []) as Array).size())
	var share := clampf((hand["terrain"].get("crates", []) as Array).size() / old_cells, 0.09, 0.24)
	var cells: Array[Vector2i] = []
	var have := 0
	for c: Vector2i in now.steps:
		if plan.at(c) == MissionLayouts.COVER:
			have += 1
		elif plan.at(c) == MissionLayouts.FLOOR and not keep.has(c) and int(now.steps[c]) > 1:
			cells.append(c)
	var want := roundi(now.steps.size() * share) - have
	var guard := 0
	while want > 0 and not cells.is_empty() and guard < 200:
		guard += 1
		var c: Vector2i = cells[rng.randi() % cells.size()]
		cells.erase(c)
		# Doorways stay clear, and cover is spread out.
		var bad := false
		var beside := 0
		for d in MissionLayouts.SIDES:
			if plan.at(c + d) == MissionLayouts.DOOR:
				bad = true
			if plan.at(c + d) == MissionLayouts.COVER:
				beside += 1
		if bad or beside > 1 or (beside == 1 and rng.randf() < 0.6):
			continue
		plan.put(c, MissionLayouts.COVER)
		want -= 1


static func _map_def(data: DataRegistry, mission: Dictionary, hand: Dictionary, kind: String, plan: MissionLayouts.Plan,
		start: Array[Vector2i], hazards: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var terrain := {"wall": [], "door": [], "crates": []}
	for y in plan.h:
		for x in plan.w:
			match plan.at(Vector2i(x, y)):
				MissionLayouts.WALL:
					terrain["wall"].append([x, y])
				MissionLayouts.DOOR:
					terrain["door"].append([x, y])
				MissionLayouts.COVER:
					terrain["crates"].append([x, y])
	for c: Vector2i in hazards:
		(terrain.get_or_add(hazards[c], []) as Array).append([c.x, c.y])
	var out := {
		"id": "%s_%s" % [mission["id"], kind], "name": hand.get("name", ""), "layout": kind, "grid": "square",
		"width": plan.w, "height": plan.h,
		"deployment": {"squad": start.map(func(c: Vector2i) -> Array: return [c.x, c.y])},
		"backdrop": hand.get("backdrop", {}), "floor": hand.get("floor", "deck"), "mood": hand.get("mood", {}),
		"terrain": terrain,
	}
	var places: Array = mission.get("places", [])
	if not places.is_empty():
		var look: Dictionary = data.places[places[rng.randi() % places.size()]]
		var base: Dictionary = data.maps.get(look.get("like", ""), hand)
		out["name"] = look.get("name", out["name"])
		out["backdrop"] = look.get("backdrop", base.get("backdrop", {}))
		out["mood"] = (base.get("mood", {}) as Dictionary).merged(look.get("mood", {}), true)
	if kind in ["cavern", "burrow"] and out["mood"].get("walls", "hull") not in ["rock", "ice", "resin"]:
		# A cave is a cave, whatever the place around it is built of.
		out["mood"] = (out["mood"] as Dictionary).merged({"walls": "rock", "around": "rock", "sun": 0.0}, true)
	return out
