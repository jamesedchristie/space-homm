extends TestCase
## Explosive scenery: fuel drums blow up when shot, hurting everyone nearby, and chain.


func _engine(units: Array, drums: Array) -> BattleEngine:
	var e := Fixtures.engine("test_open", units)
	for d: Vector2i in drums:
		e.state.grid.set_terrain(e.state.grid.cell_from_layout(d), "fuel_drum")
	e.start()
	return e


func _attack_id(e: BattleEngine, unit: BattleUnit) -> String:
	for a in unit.abilities:
		var def: Dictionary = e.data.abilities[a]
		if BattleEngine.deals_damage(def) and def.get("target", "enemy") == "enemy" and not def.get("melee", false) \
				and int(def.get("radius", 0)) == 0:
			return a
	return ""


func test_shoot_a_drum_and_it_blows() -> void:
	var e := _engine([[0, "test_dummy", 1, 2], [1, "test_dummy", 5, 2]], [])
	var shooter := e.state.active_unit()
	var victim: BattleUnit = e.state.living_enemies_of(shooter)[0]
	var attack := _attack_id(e, shooter)
	# Two drums beside the victim, the first one in the shooter's range.
	var drum := Vector2i(-99, -99)
	var second := Vector2i(-99, -99)
	for n in e.state.grid.neighbors(victim.cell):
		if e.state.unit_at(n) != null:
			continue
		if drum.x == -99 and e.state.grid.distance(shooter.cell, n) <= 3:
			drum = n
	for n in e.state.grid.neighbors(drum):
		if e.state.unit_at(n) == null and n != drum and second.x == -99 and e.state.grid.distance(shooter.cell, n) > 1:
			second = n
	e.state.grid.set_terrain(drum, "fuel_drum")
	e.state.grid.set_terrain(second, "fuel_drum")
	e.state.version += 1
	assert_true(drum in e.ability_targets(shooter.id, attack), "a visible drum can be targeted")
	var preview := e.preview_ability(shooter.id, attack, drum)
	var predicted := false
	for p in preview:
		if p["unit"] == victim.id and p["hull_damage"] + p["shield_damage"] > 0:
			predicted = true
	assert_true(predicted, "the preview shows the blast")
	var hull_before := victim.hull + victim.shields
	var r := e.submit(UseAbilityCommand.new(shooter.id, attack, drum))
	assert_true(r.ok, r.error)
	assert_true(victim.hull + victim.shields < hull_before or not victim.alive, "the blast hurt the target")
	assert_eq(e.state.grid.terrain_at(drum), "scorch")
	assert_eq(e.state.grid.terrain_at(second), "scorch", "the neighbour went up too")
	var blasts := 0
	for ev in r.events:
		if ev["type"] == BattleEvents.EXPLOSION:
			blasts += 1
	assert_eq(blasts, 2)


func test_fuel_depot_mission_is_winnable_by_sabotage() -> void:
	var data := DataRegistry.get_default()
	var mission: Dictionary = data.missions["fuel_depot"]
	assert_eq(mission["objectives"][0]["type"], "destroy")
	var wins := 0
	var tanks_blown := 0
	for seed_value in [11, 12, 13, 14, 15, 16, 17, 18]:
		var squad := MissionFactory.squad_for(data, mission, [] as Array[Hero])
		var e := BattleEngine.from_scenario(data, MissionFactory.scenario(data, mission, squad, 0, "Away", "ai"), seed_value)
		AutoResolver.resolve(e)
		if e.state.winner == 0:
			wins += 1
		if e.objective_targets(0).size() < 3:
			tanks_blown += 1
	assert_true(wins >= 1, "the squad can win it (%d/8)" % wins)
	assert_true(tanks_blown >= 1, "the AI goes for the tanks (%d/8)" % tanks_blown)
