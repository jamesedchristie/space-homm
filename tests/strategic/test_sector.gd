extends TestCase
## Sector campaigns (Act 2): star systems on one map, jump gates, transit and transit intel.


func _reach(seed_value: int = 3) -> GalaxyEngine:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", seed_value)
	e.start()
	for f in e.state.factions:  # everyone has Hyperdrive here
		if f.get("role", "major") == "major":
			e.state.research[f["id"]]["known"].append("hyperdrive")
	return e


func _warfleet(e: GalaxyEngine, faction: String) -> Fleet:
	for f: Fleet in e.state.fleets_of(faction):
		if not f.is_civilian_only(e.data):
			return f
	return null


## Puts the fleet next to a jump point of its system.
func _to_gate(e: GalaxyEngine, fleet: Fleet) -> void:
	var sys := e.system_at(fleet.cell)
	for g in e.gates_of(sys):
		for n in e.state.grid.neighbors(g):
			if e.state.grid.is_passable(n) and e.state.fleet_at(n) == null:
				fleet.cell = n
				return


func _end_round(e: GalaxyEngine, player: String) -> void:
	var ai := GalaxyAI.new()
	e.submit(EndFactionTurnCommand.new(player))
	var guard := 0
	while e.current_faction_id() != player and not e.state.is_over and guard < 800:
		guard += 1
		if e.has_pending_battle():
			e.auto_resolve_pending_battle()
		elif e.has_pending_mission():
			e.auto_resolve_pending_mission()
		elif not e.submit(ai.decide(e)).ok:
			e.submit(EndFactionTurnCommand.new(e.current_faction_id()))


func test_systems_are_separate_maps() -> void:
	var e := _reach()
	assert_true(e.is_sector())
	assert_eq(e.systems().size(), 9)
	for p: Planet in e.state.planets.values():
		assert_eq(e.system_at(p.cell), p.system_id, "%s lies in its system" % p.name)
	# No path between two systems' bodies: only the gates connect them.
	var home: Planet = e.state.planets_of("patrol")[0]
	var field := Pathfinding.distance_field(e.state.grid, [home.cell] as Array[Vector2i])
	for p: Planet in e.state.planets.values():
		assert_eq(field.has(p.cell), p.system_id == home.system_id, "%s reachable only within its system" % p.name)
	assert_true(e.knows_system("patrol", home.system_id))
	assert_true(e.state.known_systems["patrol"].size() > 1, "neighbours are known")


func test_jump_to_a_known_system_and_arrive() -> void:
	var e := _reach()
	var fleet := _warfleet(e, "patrol")
	var home := e.system_at(fleet.cell)
	var target := ""
	for id: String in e.state.known_systems["patrol"]:
		if id != home:
			target = id
			break
	assert_false(e.submit(JumpCommand.new("patrol", fleet.id, target)).ok, "not at the gate")
	_to_gate(e, fleet)
	fleet.moves_left = 1
	var r := e.submit(JumpCommand.new("patrol", fleet.id, target))
	assert_true(r.ok, r.error)
	assert_true(fleet.in_transit())
	var turns := e.jump_turns("patrol", home, target)
	assert_eq(int(fleet.transit["arrive"]), e.state.turn_number + turns)
	for i in turns + 1:
		if not fleet.in_transit():
			break
		_end_round(e, "patrol")
	if not e.state.fleets.has(fleet.id):
		return  # lost on arrival: allowed
	assert_false(fleet.in_transit(), "arrived")
	assert_eq(e.system_at(fleet.cell), target)


func test_transits_are_hidden_without_intel() -> void:
	var e := _reach()
	var fleet := _warfleet(e, "veltari")
	_to_gate(e, fleet)
	fleet.moves_left = 1
	var patrol_home := e.state.planets_of("patrol")[0].system_id
	e.state.known_systems["veltari"][patrol_home] = true
	e.state.current_faction_index = 0
	for i in e.state.factions.size():
		if e.state.factions[i]["id"] == "veltari":
			e.state.current_faction_index = i
	var r := e.submit(JumpCommand.new("veltari", fleet.id, patrol_home))
	assert_true(r.ok, r.error)
	assert_false(e.can_see_fleet("patrol", fleet), "hidden in transit")
	# Shortly before it arrives, patrol's gate wakes: something is coming, nobody knows what.
	var arrive := int(fleet.transit["arrive"])
	e.state.turn_number = arrive - GalaxyEngine.GATE_WAKE_TURNS - 1
	assert_false(e.gate_activity("patrol").has(patrol_home), "too early to tell")
	e.state.turn_number = arrive - GalaxyEngine.GATE_WAKE_TURNS
	assert_eq(int(e.gate_activity("patrol").get(patrol_home, -1)), arrive, "the gate is waking")
	assert_false(e.can_see_fleet("patrol", fleet), "but who it is stays hidden")
	assert_false(e.gate_activity("kesh").has(patrol_home), "only those with a world there see it")
	# Gate Monitoring: you see fleets heading for your systems.
	e.state.research["patrol"]["known"].append("gate_monitoring")
	assert_true(e.can_see_fleet("patrol", fleet), "incoming!")
	assert_false(e.can_see_fleet("kesh", fleet), "kesh can't see it")
	e.state.research["kesh"]["known"].append_array(["gate_monitoring", "subspace_tracking"])
	assert_true(e.can_see_fleet("kesh", fleet), "subspace tracking sees everything")


func test_sector_survives_a_save() -> void:
	var e := _reach()
	var fleet := _warfleet(e, "patrol")
	_to_gate(e, fleet)
	fleet.moves_left = 1
	var target := ""
	for id: String in e.state.known_systems["patrol"]:
		if id != e.system_at(fleet.cell):
			target = id
	e.submit(JumpCommand.new("patrol", fleet.id, target))
	var e2: GalaxyEngine = GalaxySave.from_dict(e.data, GalaxySave.to_dict(e, "new_game"))["engine"]
	assert_eq(e2.state.fleets[fleet.id].transit, fleet.transit)
	assert_eq(e2.state.known_systems, e.state.known_systems)
	assert_eq(e2.state.planets.values()[0].system_id, e.state.planets.values()[0].system_id)


func test_ask_an_ally_for_help() -> void:
	var e := _reach()
	var s := e.state
	s.met[GalaxyState.relation_key("patrol", "veltari")] = 1
	s.met[GalaxyState.relation_key("patrol", "kesh")] = 1
	s.set_relation("patrol", "kesh", "war")
	s.set_relation("patrol", "veltari", "peace")
	s.set_relation("veltari", "kesh", "peace")
	DiplomacyRules.change_opinion(s, "veltari", "patrol", -100)
	var r := e.submit(DiplomacyCommand.new("patrol", "veltari", "request_aid"))
	assert_true(r.ok, r.error)
	assert_true(s.aid.is_empty(), "they don't like us enough")
	DiplomacyRules.change_opinion(s, "veltari", "patrol", 200)
	r = e.submit(DiplomacyCommand.new("patrol", "veltari", "request_aid"))
	assert_true(r.ok, r.error)
	assert_eq(s.aid.size(), 1, "a fleet is promised")
	assert_true(s.at_war("veltari", "kesh"), "they join the war")
	var helper: Fleet = s.fleets[s.aid.keys()[0]]
	assert_eq(helper.owner, "veltari")
	# Their AI sends it our way: towards its gate, then through it.
	var ai := GalaxyAI.new()
	helper.moves_left = e.fleet_speed(helper)  # as on its owner's turn
	var dest := ai.choose_destination(e, helper)
	assert_true(e.at_gate(helper) or dest != helper.cell, "it sets off")
	assert_eq(ai._jump_wish.get(helper.id, ""), s.home_planet("patrol").system_id, "for our home system")
	helper.moves_left = 0
	var to_gate: Vector2i = helper.cell
	for g in e.gates_of(e.system_at(helper.cell)):
		for n in s.grid.neighbors(g):
			if s.grid.is_passable(n) and s.fleet_at(n) == null:
				to_gate = n
	helper.cell = to_gate
	helper.moves_left = 2
	helper.transit = {"from": e.system_at(helper.cell), "to": s.home_planet("patrol").system_id, "depart": 1, "arrive": 4}
	assert_true(e.can_see_fleet("patrol", helper), "we see help on the way")


## Each star system is its own map: its cells hold all its worlds and gates, and no cell is on two maps.
func test_system_cells_split_the_sector() -> void:
	var e := _reach()
	var on := {}  # cell -> system id
	for sys: Dictionary in e.systems():
		var cells := e.system_cells(sys["id"])
		assert_true(cells.size() > 100, "%s has a map" % sys["id"])
		for c in cells:
			assert_false(on.has(c), "%s is on one map only" % c)
			on[c] = sys["id"]
		for g in e.gates_of(sys["id"]):
			assert_eq(on.get(g, ""), sys["id"], "its gate is on it")
	for p: Planet in e.state.planets.values():
		assert_eq(on.get(p.cell, ""), p.system_id, "%s is on its system's map" % p.name)
	for f: Fleet in e.state.fleets.values():
		assert_true(on.has(f.cell), "every fleet starts on some system's map")
	assert_true(e.system_cells("nowhere").is_empty())


## Star types are looks only: home systems have the ones they name, the neutral ones vary.
func test_star_types() -> void:
	var e := _reach()
	var seen := {}
	for sys: Dictionary in e.systems():
		assert_true(e.data.star_types.has(sys["star"]), "%s is a star type" % sys["star"])
		assert_eq(sys["system"]["star"], sys["star"], "the system's own map agrees")
		seen[sys["star"]] = true
	assert_true(seen.size() >= 3, "not all the same sun")
	assert_eq(e.system_def(e.state.home_planet("patrol").system_id)["star"], "yellow")
	assert_eq(e.system_def(e.state.home_planet("kesh").system_id)["star"], "red")


## The galaxy map only tells what you know: no unknown systems, no owners you haven't scouted.
func test_galaxy_map_keeps_secrets() -> void:
	var e := _reach()
	var kesh_home := e.state.home_planet("kesh")
	var view := SectorMapView.new()
	view._engine = e
	view._player = "patrol"
	view._survey()
	assert_false(view._info.has(kesh_home.system_id), "their system isn't on your charts")
	e.state.known_systems["patrol"][kesh_home.system_id] = true
	view._survey()
	var info: Dictionary = view._info[kesh_home.system_id]
	assert_true(info["bodies"].is_empty(), "the star is on the charts, its worlds have to be found")
	assert_true(info["owners"].is_empty() and info["home_of"] == "" and info["fleets"].is_empty(), "but not who is there")
	e.state.explored["patrol"][kesh_home.cell] = true
	e._update_explored()
	view._survey()
	assert_eq(view._info[kesh_home.system_id]["home_of"], "kesh", "scouted: it's their homeworld")
	view.free()
