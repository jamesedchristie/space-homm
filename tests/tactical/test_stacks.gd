extends TestCase
## Fleet stacks (Heroes-style): one battle unit per stack, damage scaled by ships, losses ship by ship.


func test_a_stack_hits_harder_and_loses_ships() -> void:
	var data := DataRegistry.get_default()
	var scenario := RoleRules.duel_scenario(data, [{"unit": "frigate", "hull": 120, "count": 5}], [{"unit": "frigate", "hull": 120}])
	scenario["teams"][0]["units"][0]["count"] = 5
	var e := BattleEngine.from_scenario(data, scenario, 3)
	var big: BattleUnit = null
	var small: BattleUnit = null
	for u: BattleUnit in e.state.units.values():
		if u.team == 0:
			big = u
		else:
			small = u
	assert_eq(big.count, 5)
	assert_eq(big.total_hull(), 600)
	assert_eq(big.max_shields(), int(data.units["frigate"]["stats"].get("max_shields", 0)) * 5, "shields for every ship")
	# Damage past the top ship's hull destroys whole ships.
	var lost := big.take_hull_damage(250)
	assert_eq(lost, 2, "120 + 120 hull gone: two ships")
	assert_eq(big.count, 3)
	assert_eq(big.hull, 110)
	# The stack's volley scales with its ships.
	var attack := ""
	for a in big.abilities:
		var def: Dictionary = data.abilities[a]
		if BattleEngine.deals_damage(def) and def.get("target", "enemy") == "enemy":
			attack = a
			break
	var one := e.preview_ability(small.id, attack, big.cell) if small.abilities.has(attack) else []
	var many := e.preview_ability(big.id, attack, small.cell)
	if not one.is_empty() and not many.is_empty():
		var d1: float = one[0]["hull_damage"] + one[0]["shield_damage"]
		var d3: float = many[0]["hull_damage"] + many[0]["shield_damage"]
		assert_true(d3 > d1 * 2.0, "three ships hit much harder than one (%s vs %s)" % [d3, d1])


func test_fleets_stack_ships_of_a_class() -> void:
	var data := DataRegistry.get_default()
	var f := Fleet.new()
	f.add_ship(data, {"uid": "a", "unit": "frigate", "name": "A", "hull": 120})
	f.add_ship(data, {"uid": "b", "unit": "frigate", "name": "B", "hull": 60})
	f.add_ship(data, {"uid": "c", "unit": "interceptor", "name": "C", "hull": 60})
	assert_eq(f.ships.size(), 2, "frigates stack, the interceptor has its own entry")
	assert_eq(Fleet.count_of(f.ships[0]), 2)
	assert_eq(int(Fleet.entry_hull(data, f.ships[0])), 180, "hull pools")
	assert_eq(f.ship_total(), 3)
	f.add_ship(data, {"uid": "d", "unit": "constructor", "name": "D", "hull": 45})
	f.add_ship(data, {"uid": "e", "unit": "constructor", "name": "E", "hull": 45})
	assert_eq(f.ships.size(), 4, "civilian ships never stack (each has its own job)")


func test_battle_losses_come_back_as_smaller_stacks() -> void:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "random_sector", 3)
	e.start()
	var mine: Fleet = null
	for f: Fleet in e.state.fleets_of("patrol"):
		if not f.is_civilian_only(e.data):
			mine = f
	mine.ships = [{"uid": "stack1", "unit": "frigate", "name": "Line", "hull": 120, "count": 6}] as Array[Dictionary]
	var before := mine.ship_total()
	assert_eq(before, 6)
	var split_to: Array[Vector2i] = e.split_targets(mine.id)
	if split_to.is_empty():
		return
	var r := e.submit(SplitFleetCommand.new("patrol", mine.id, ["stack1"] as Array[String], split_to[0], {"stack1": 2}))
	assert_true(r.ok, r.error)
	assert_eq(mine.ship_total(), 4, "four stay")
	var detached: Fleet = e.state.fleet_at(split_to[0])
	assert_eq(detached.ship_total(), 2, "two go")
