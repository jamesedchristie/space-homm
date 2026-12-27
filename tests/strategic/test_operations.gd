extends TestCase
## Hero operations (OperationRules): a commander's squad raids a den, steals research or seizes an
## outpost from the fleet's position next to the system.


func _game() -> GalaxyEngine:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", 5)
	e.start()
	return e


## The Patrol's warfleet (it carries their commander), parked next to `planet`.
func _hero_fleet_beside(e: GalaxyEngine, planet: Planet) -> Fleet:
	for f in e.state.fleets_of("patrol"):
		if not e.mission_heroes(f).is_empty():
			f.cell = TraderRules._berth(e, planet, f)
			f.moves_left = 2
			return f
	return null


## Runs the pending mission with the given outcome.
func _finish_mission(e: GalaxyEngine, won: bool) -> Array[Dictionary]:
	var battle := BattleEngine.from_scenario(e.data, e.pending_mission_scenario(), 1)
	var team: int = e.state.faction("patrol")["team"]
	battle.state.winner = team if won else team + 1
	return e.resolve_pending_mission(battle)


func _option(e: GalaxyEngine, fleet: Fleet, mission_id: String, planet: Planet) -> bool:
	for op in OperationRules.options(e, fleet):
		if op["mission"] == mission_id and op["planet"] == planet.id:
			return true
	return false


func test_operation_missions_load() -> void:
	var e := _game()
	var kinds := {}
	for m in OperationRules.missions(e):
		kinds[m["operation"]["kind"]] = true
		var scenario := MissionFactory.scenario(e.data, m, [], 0, "t", "player")
		assert_false(scenario.is_empty(), m["id"])
	assert_eq(kinds.keys().size(), 4, "den, heist, seize and board")


func test_raiding_a_den_takes_it() -> void:
	var e := _game()
	var s := e.state
	var den := s.planets_of("scavengers")[0]
	var fleet := _hero_fleet_beside(e, den)
	assert_true(_option(e, fleet, "op_raid_nest", den), "the nest is a target")
	assert_false(_option(e, fleet, "op_raid_front", den), "the Front's raid is for their bases")
	var r := e.submit(OperationCommand.new("patrol", fleet.id, "op_raid_nest", den.id))
	assert_true(r.ok, r.error)
	assert_true(e.has_pending_mission())
	assert_eq(e.pending_mission_target(), den)
	_finish_mission(e, true)
	assert_false(e.has_pending_mission())
	assert_eq(den.owner, "patrol", "the den is ours: no more raiders from it")


func test_a_heist_steals_a_tech() -> void:
	var e := _game()
	var s := e.state
	var target := s.home_planet("veltari")
	var tech := ""
	for t: String in e.data.techs:
		if t not in s.known_techs("patrol"):
			tech = t
			break
	s.research["veltari"]["known"].append(tech)
	var fleet := _hero_fleet_beside(e, target)
	assert_true(_option(e, fleet, "op_tech_heist", target))
	var opinion := s.opinion("veltari", "patrol")
	assert_true(e.submit(OperationCommand.new("patrol", fleet.id, "op_tech_heist", target.id)).ok)
	var events := _finish_mission(e, true)
	var stolen := ""
	for ev in events:
		if ev["type"] == GalaxyEvents.TECH_RESEARCHED and ev.get("stolen_from", "") == "veltari":
			stolen = ev["tech"]
	assert_ne(stolen, "", "a tech was stolen")
	assert_true(stolen in s.known_techs("patrol"))
	assert_true(s.opinion("veltari", "patrol") < opinion, "at peace they suspect you")


func test_a_caught_heist_is_a_scandal_and_the_team_comes_home_hurt() -> void:
	var e := _game()
	var s := e.state
	var target := s.home_planet("kesh")
	for t: String in e.data.techs:
		if t not in s.known_techs("patrol"):
			s.research["kesh"]["known"].append(t)
			break
	var fleet := _hero_fleet_beside(e, target)
	var hero := e.mission_heroes(fleet)[0]
	var opinion := s.opinion("kesh", "patrol")
	assert_true(e.submit(OperationCommand.new("patrol", fleet.id, "op_tech_heist", target.id)).ok)
	var battle := BattleEngine.from_scenario(e.data, e.pending_mission_scenario(), 1)
	for u: BattleUnit in battle.state.units.values():
		if u.ref == "hero:" + hero.id:
			u.alive = false
	battle.state.winner = int(s.faction("patrol")["team"]) + 1
	e.resolve_pending_mission(battle)
	assert_eq(s.opinion("kesh", "patrol"), opinion + OperationRules.HEIST_CAUGHT_OPINION)
	assert_eq(hero.status, Hero.INJURED, "pulled out hurt, not captured")


func test_seizing_an_enemy_outpost() -> void:
	var e := _game()
	var s := e.state
	var outpost: Planet = null
	for p: Planet in s.planets.values():
		if p.owner.is_empty() and p.colonies().is_empty() and p.system_id != s.home_planet("patrol").system_id:
			outpost = p
			break
	outpost.owner = "kesh"
	var fleet := _hero_fleet_beside(e, outpost)
	assert_false(_option(e, fleet, "op_seize_outpost", outpost), "not at peace")
	s.set_relation("patrol", "kesh", "war")
	assert_true(_option(e, fleet, "op_seize_outpost", outpost))
	var port := s.home_planet("traders")
	s.set_relation("patrol", "traders", "war")
	assert_false(port.colonies().is_empty())
	assert_true("invade" in OperationRules.target_error(e, "patrol", e.data.missions["op_seize_outpost"], port), "colonies need an invasion")
	assert_true(e.submit(OperationCommand.new("patrol", fleet.id, "op_seize_outpost", outpost.id)).ok)
	_finish_mission(e, true)
	assert_eq(outpost.owner, "patrol")


func test_no_operation_without_a_commander() -> void:
	var e := _game()
	var s := e.state
	var den := s.planets_of("scavengers")[0]
	for f in s.fleets_of("patrol"):
		if e.mission_heroes(f).is_empty() and not f.is_civilian_only(e.data):
			f.cell = TraderRules._berth(e, den, f)
			f.moves_left = 2
			assert_true(OperationRules.options(e, f).is_empty())
			assert_false(e.validate(OperationCommand.new("patrol", f.id, "op_raid_nest", den.id)).is_empty())


# --- Boarding -----------------------------------------------------------------

## The Patrol's hero fleet and a Kesh cruiser fleet side by side, at war, with the battle set up.
func _boarding_battle(e: GalaxyEngine) -> Dictionary:
	var s := e.state
	s.set_relation("patrol", "kesh", "war")
	var ours: Fleet = null
	for f in s.fleets_of("patrol"):
		if not e.mission_heroes(f).is_empty():
			ours = f
	var theirs := Fleet.new()
	theirs.id = s.make_uid("fleet")
	theirs.owner = "kesh"
	theirs.name = "Prize Fleet"
	theirs.ships.append({"uid": s.make_uid("ship"), "unit": "cruiser", "name": "Gorehammer", "hull": 300})
	theirs.ships.append({"uid": s.make_uid("ship"), "unit": "frigate", "name": "Picket", "hull": 120})
	theirs.cell = s.grid.neighbors(ours.cell).filter(func(c: Vector2i) -> bool:
		return s.grid.is_passable(c) and s.fleet_at(c) == null and s.planet_at(c) == null)[0]
	s.fleets[theirs.id] = theirs
	s.pending_battle = {"attacker": ours.id, "defender": theirs.id, "cell": theirs.cell, "ambush": false}
	var battle := BattleEngine.from_scenario(e.data, e.pending_battle_scenario(), 1)
	var flagship: BattleUnit = null
	var cruiser: BattleUnit = null
	for u: BattleUnit in battle.state.units.values():
		if u.ref == ours.ships[0]["uid"]:
			flagship = u
		if u.ref == theirs.ships[0]["uid"]:
			cruiser = u
	return {"ours": ours, "theirs": theirs, "battle": battle, "flagship": flagship, "cruiser": cruiser}


func test_board_needs_a_capital_ship_with_its_shields_down() -> void:
	var e := _game()
	var b := _boarding_battle(e)
	var board: Dictionary = e.data.abilities["board"]
	assert_true(b["flagship"].abilities.has("board"), "the commander's flagship carries a boarding party")
	var cruiser: BattleUnit = b["cruiser"]
	assert_false(AbilityRules.target_ok(board, cruiser), "shields up")
	cruiser.shields = 0
	assert_true(AbilityRules.target_ok(board, cruiser))
	for u: BattleUnit in b["battle"].state.units.values():
		if u.def_id == "frigate" and u.team == cruiser.team:
			u.shields = 0
			assert_false(AbilityRules.target_ok(board, u), "frigates are too small to board")


func test_a_boarded_ship_is_taken_after_the_battle() -> void:
	var e := _game()
	var s := e.state
	var b := _boarding_battle(e)
	var battle: BattleEngine = b["battle"]
	var cruiser: BattleUnit = b["cruiser"]
	battle.add_status(cruiser, "boarded", 99, b["flagship"])
	assert_true(cruiser.has_flag("out_of_action"))
	# The picket is sunk; the boarded cruiser doesn't keep the Kesh in the fight.
	for u: BattleUnit in battle.state.units.values():
		if u.team == cruiser.team and u != cruiser:
			u.alive = false
	assert_eq(battle.state.teams_alive().size(), 1)
	battle.state.is_over = true
	battle.state.winner = s.faction("patrol")["team"]
	e.resolve_pending_battle(battle)
	assert_true(e.has_pending_mission(), "the boarding action follows")
	assert_eq(e.pending_mission_def()["id"], "op_boarding")
	assert_eq(e.pending_boarding_ship()["name"], "Gorehammer")
	var ours: Fleet = b["ours"]
	var before := ours.ships.size()
	_finish_mission(e, true)
	assert_eq(ours.ships.size(), before + 1)
	assert_eq(ours.ships[-1]["unit"], "cruiser", "she flies for us now")
	assert_false(s.fleets.has(b["theirs"].id), "nothing left of their fleet")
	# Every ship is its own floor plan, and asking again (the odds, then the battle) gives the same one.
	var seeds := {}
	for ref in ["a", "b", "c"]:
		e.state.pending_mission = {"op": "op_boarding", "fleet": ours.id, "ship": ref, "ship_fleet": ours.id}
		seeds[e.pending_mission_map_seed()] = true
		assert_eq(e.pending_mission_scenario()["map_def"], e.pending_mission_scenario()["map_def"])
	assert_eq(seeds.size(), 3)
