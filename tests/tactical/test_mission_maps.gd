extends TestCase
## Missions fought in drawn places (MissionMaps, MissionLayouts): every plan of every mission works.

const SEEDS := 6

var data: DataRegistry


func before_each() -> void:
	data = DataRegistry.get_default()


func _squad(mission: Dictionary) -> Array[Dictionary]:
	var heroes: Array[Hero] = []
	return MissionFactory.squad_for(data, mission, heroes)


func _scenario(mission: Dictionary, map_seed: int) -> Dictionary:
	return MissionFactory.scenario(data, mission, _squad(mission), 0, "Away Team", "player", map_seed)


func _spawn_cells(effects: Array) -> Array:
	var out: Array = []
	for fx: Dictionary in effects:
		for unit: Dictionary in fx.get("units", []):
			out.append(unit["at"])
	return out


func test_no_seed_is_the_hand_made_map() -> void:
	for id: String in data.missions:
		var mission: Dictionary = data.missions[id]
		var scenario := _scenario(mission, 0)
		assert_eq(scenario["map_def"], data.maps[mission["map"]], id)
		assert_eq(scenario["teams"][1]["units"][0]["at"], mission["enemies"][0]["at"], id)


func test_every_layout_of_every_mission_works() -> void:
	var fell_back := 0
	var made := 0
	for id: String in data.missions:
		var kinds := {}
		for kind: String in data.missions[id].get("layouts", []):
			if kind != "map":
				kinds[kind] = true
		assert_true(kinds.size() >= 1, "%s has other places to happen" % id)
		for kind: String in kinds:
			var mission: Dictionary = data.missions[id].duplicate(true)
			mission["layouts"] = [kind]
			for s in SEEDS:
				var scenario := _scenario(mission, 1000 + s * 17)
				if not scenario["map_def"].has("layout"):
					fell_back += 1
					continue
				made += 1
				_check(scenario, mission, "%s %s %d" % [id, kind, s])
	assert_true(fell_back <= made / 20, "plans rarely fail (%d of %d)" % [fell_back, made + fell_back])


func _check(scenario: Dictionary, mission: Dictionary, what: String) -> void:
	var battle := BattleEngine.from_scenario(data, scenario, 7)
	var grid := battle.state.grid
	var seen := {}
	for u: BattleUnit in battle.state.units.values():
		assert_true(grid.is_passable(u.cell), "%s: %s stands on floor" % [what, u.name])
		assert_false(seen.has(u.cell), "%s: one unit per cell" % what)
		seen[u.cell] = true
	assert_eq(battle.state.units.size(), int(mission.get("squad_size", 4)) + mission["enemies"].size(), what)

	# Everything can be walked to from the landing zone, sideways steps only.
	var squad := battle.state.living_units(0)
	var reached := {squad[0].cell: true}
	var queue: Array[Vector2i] = [squad[0].cell]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_back()
		for d in MissionLayouts.SIDES:
			var n: Vector2i = c + d
			if grid.has_cell(n) and grid.is_passable(n) and not reached.has(n):
				reached[n] = true
				queue.append(n)
	for c in grid.cells():
		if grid.is_passable(c):
			assert_true(reached.has(c), "%s: %s can be reached" % [what, c])
	var wanted: Array = []
	for t: Dictionary in scenario["triggers"]:
		var original: Array = mission["triggers"].filter(func(o: Dictionary) -> bool: return o["id"] == t["id"])
		assert_eq(t.has("cells"), original[0].has("cells"), what)
		assert_true(not t.has("cells") or not (t["cells"] as Array).is_empty(), "%s: %s is somewhere" % [what, t["id"]])
		wanted.append_array(t.get("cells", []))
		wanted.append_array(_spawn_cells(t.get("effects", [])))
		for choice: Dictionary in t.get("choices", []):
			wanted.append_array(_spawn_cells(choice.get("effects", []) + choice.get("fail_effects", [])))
	for o: Dictionary in scenario["objectives"]:
		for at: Array in o.get("cells", []):
			if o["type"] == "destroy":
				assert_eq(grid.terrain_at(Vector2i(int(at[0]), int(at[1]))), "fuel_tank", what)
			else:
				wanted.append(at)
				assert_true(grid.distance(squad[0].cell, Vector2i(int(at[0]), int(at[1]))) >= 4, "%s: the goal is not on the doorstep" % what)
	for at: Array in wanted:
		assert_true(reached.has(Vector2i(int(at[0]), int(at[1]))), "%s: %s is on open floor" % [what, at])

	# Someone can move on the first turn, and doors stand in walls (the map's edge is one).
	assert_true(squad.any(func(u: BattleUnit) -> bool:
		return grid.neighbors(u.cell).any(func(n: Vector2i) -> bool: return grid.is_passable(n) and not battle.state.is_occupied(n))), what)
	for at: Array in scenario["map_def"]["terrain"]["door"]:
		var c := Vector2i(int(at[0]), int(at[1]))
		var wall := func(d: Vector2i) -> bool: return not grid.has_cell(c + d) or not grid.is_passable(c + d)
		assert_true((wall.call(Vector2i(1, 0)) and wall.call(Vector2i(-1, 0))) or (wall.call(Vector2i(0, 1)) and wall.call(Vector2i(0, -1))),
				"%s: door %s is in a wall" % [what, c])


func test_places_differ_and_repeat() -> void:
	var mission: Dictionary = data.missions["derelict_station"]
	var looks := {}
	for s in range(1, 13):
		var a := _scenario(mission, s)
		assert_eq(a, _scenario(mission, s), "the same seed is the same place")
		looks[JSON.stringify(a["map_def"]["terrain"])] = true
	assert_true(looks.size() >= 6, "many different floor plans (%d)" % looks.size())
	assert_eq(data.missions["derelict_station"]["enemies"][0]["at"], [6.0, 2.0], "the mission itself is not changed")
