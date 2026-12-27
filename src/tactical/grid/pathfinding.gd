class_name Pathfinding
extends RefCounted
## Grid-agnostic movement search (Dijkstra; terrain can cost more than 1 AP).


## All cells reachable from `start` within `budget` movement cost.
## `is_blocked(cell) -> bool` adds dynamic blockers such as other units.
## `is_terminal(cell) -> bool` (optional) marks cells that can be entered but
## not passed through, e.g. an enemy fleet you can attack but not fly past.
## `is_pass_only(cell) -> bool` (optional) marks cells that can be passed through but not stopped
## on, e.g. a squadmate: they are left out of the result, and a cell reached through one carries
## its whole route as "path" (path_to uses it).
## Returns { cell: {"cost": int, "from": Vector2i} }, including start (cost 0).
static func reachable(grid: TacticalGrid, start: Vector2i, budget: int, is_blocked: Callable,
		is_terminal: Callable = Callable(), is_pass_only: Callable = Callable()) -> Dictionary:
	var result := {start: {"cost": 0, "from": start}}
	var frontier: Array[Vector2i] = [start]
	while not frontier.is_empty():
		var best_i := 0
		for i in range(1, frontier.size()):
			if result[frontier[i]]["cost"] < result[frontier[best_i]]["cost"]:
				best_i = i
		var current: Vector2i = frontier[best_i]
		frontier.remove_at(best_i)
		if current != start and is_terminal.is_valid() and is_terminal.call(current):
			continue
		var base_cost: int = result[current]["cost"]
		for n in grid.neighbors(current):
			if not grid.is_passable(n) or is_blocked.call(n):
				continue
			var cost := base_cost + grid.move_cost(n)
			if cost > budget:
				continue
			if not result.has(n) or cost < result[n]["cost"]:
				result[n] = {"cost": cost, "from": current}
				if not frontier.has(n):
					frontier.append(n)
	if not is_pass_only.is_valid():
		return result
	var passed: Array[Vector2i] = []
	for c: Vector2i in result:
		if c != start and is_pass_only.call(c):
			passed.append(c)
	if passed.is_empty():
		return result
	var out := {}
	for c: Vector2i in result:
		if c in passed:
			continue
		var entry: Dictionary = result[c].duplicate()
		var route: Array[Vector2i] = [c]
		var cur := c
		var through := false
		while result[cur]["from"] != cur:
			cur = result[cur]["from"]
			through = through or cur in passed
			route.append(cur)
		if through:
			route.reverse()
			entry["path"] = route
		out[c] = entry
	return out


## Path from the search start to `target` (both inclusive), or [] if unreachable.
static func path_to(reach: Dictionary, target: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = []
	if not reach.has(target):
		return path
	if reach[target].has("path"):
		path.assign(reach[target]["path"])
		return path
	var current := target
	path.append(current)
	while reach[current]["from"] != current:
		current = reach[current]["from"]
		path.append(current)
	path.reverse()
	return path


## Movement cost from any of `sources` to every passable cell, ignoring units.
## Used by AI to approach targets around obstacles. Dijkstra with a bucket queue (move costs are
## small integers): linear in the cells reached, which matters on big maps.
static func distance_field(grid: TacticalGrid, sources: Array[Vector2i]) -> Dictionary:
	var dist := {}
	var buckets: Array = [[]]
	for s in sources:
		dist[s] = 0
		buckets[0].append(s)
	var d := 0
	while d < buckets.size():
		var bucket: Array = buckets[d]
		var i := 0
		while i < bucket.size():
			var current: Vector2i = bucket[i]
			i += 1
			if int(dist[current]) != d:
				continue  # reached more cheaply since it was queued
			for n in grid.neighbors(current):
				if not grid.is_passable(n):
					continue
				var cost: int = d + grid.move_cost(n)
				if not dist.has(n) or cost < int(dist[n]):
					dist[n] = cost
					while buckets.size() <= cost:
						buckets.append([])
					buckets[cost].append(n)
		d += 1
	return dist
