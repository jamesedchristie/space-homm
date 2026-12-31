extends TestCase
## Who joins whom (civilian ships only when told to) and what fleets are called (FleetNames).

var _data: DataRegistry


func before_each() -> void:
	_data = DataRegistry.get_default()


func _engine() -> GalaxyEngine:
	var e := GalaxyEngine.from_campaign(_data, "new_game", 3)
	e.start()
	return e


## A fleet of ours made of `units`, on a free hex `distance` from home.
func _add(e: GalaxyEngine, units: Array, distance: int = 2) -> Fleet:
	var home := e.state.home_planet("patrol")
	for c in e.state.grid.cells_within(home.cell, distance + 3):
		if e.state.grid.distance(c, home.cell) >= distance and e.state.grid.is_passable(c) and e.state.fleet_at(c) == null \
				and e.state.planet_at(c) == null and e.state.discovery_at(c).is_empty() and e.state.anomaly_at(c).is_empty():
			return _add_at(e, units, c)
	return null


func _add_at(e: GalaxyEngine, units: Array, cell: Vector2i) -> Fleet:
	var f := Fleet.new()
	f.id = e.state.make_uid("fleet")
	f.owner = "patrol"
	f.cell = cell
	for u: String in units:
		f.ships.append({"uid": e.state.make_uid("ship"), "unit": u, "name": FleetNames.ship(e, "patrol", u), "hull": 5})
	e.state.fleets[f.id] = f
	f.moves_left = 6
	FleetNames.settle(e, f)
	return f


func _beside(e: GalaxyEngine, fleet: Fleet) -> Vector2i:
	for c in e.state.grid.neighbors(fleet.cell):
		if e.state.grid.is_passable(c) and e.state.fleet_at(c) == null and e.state.planet_at(c) == null \
				and e.state.discovery_at(c).is_empty() and e.state.anomaly_at(c).is_empty():
			return c
	return fleet.cell


func test_new_ships_stay_out_of_each_others_fleets() -> void:
	var e := _engine()
	var home := e.state.home_planet("patrol")
	var guard := e.state.fleet_at(home.cell)
	if guard == null:
		guard = _add_at(e, ["interceptor"], home.cell)
	var before := guard.ship_total()
	for u in ["constructor", "constructor", "troop_transport"]:
		assert_true(e._launch_ship(home, u), u)
	assert_eq(guard.ship_total(), before, "none of them joined the warfleet in orbit")
	var own := e.state.fleets_of("patrol").filter(func(f: Fleet) -> bool:
		return f.is_civilian_only(_data) and e.state.grid.distance(f.cell, home.cell) <= 2)
	assert_true(own.size() >= 3, "%d" % own.size())
	assert_true(home.civilians.is_empty(), "none is hidden in orbit: %s" % [home.civilians.map(func(c: Dictionary) -> String: return c["name"])])
	for f: Fleet in own:
		assert_eq(f.ships.size(), 1, "each is a unit of its own")
	assert_true(e._launch_ship(home, "interceptor"))
	assert_eq(guard.ship_total(), before + 1, "warships still join the fleet in orbit")


func test_warships_dont_join_a_freighter_in_orbit() -> void:
	var e := _engine()
	var home := e.state.home_planet("patrol")
	var there := e.state.fleet_at(home.cell)
	if there != null:
		e.state.fleets.erase(there.id)
	var worker := _add_at(e, ["constructor"], home.cell)
	assert_true(e._launch_ship(home, "interceptor"))
	assert_eq(worker.ships.size(), 1)
	assert_true(e.state.fleets_of("patrol").any(func(f: Fleet) -> bool:
		return f != worker and f.ships.size() == 1 and f.ships[0]["unit"] == "interceptor" and e.state.grid.distance(f.cell, home.cell) == 1))


func test_civilians_join_only_when_told_to() -> void:
	var e := _engine()
	var war := _add(e, ["interceptor", "interceptor"])
	var worker := _add_at(e, ["constructor"], _beside(e, war))
	worker.order = {"action": "goto", "cell": war.cell}
	e._advance_order(worker)
	assert_true(e.state.fleets.has(worker.id), "a course set to its hex stops short")
	assert_eq(war.ships.size(), 2)
	assert_false(e.joins_unasked(worker, war))
	var name := war.name
	assert_true(e.submit(MoveFleetCommand.new("patrol", worker.id, war.cell)).ok)
	assert_eq(war.ships.size(), 3, "sent right into it, it joins")
	assert_eq(war.name, name)
	assert_true(e.joins_unasked(_add(e, ["corvette"], 4), war), "warfleets join each other as before")


func test_a_split_leaves_each_part_with_a_fitting_name() -> void:
	var e := _engine()
	var worker := _add(e, ["constructor"])
	assert_eq(worker.name, worker.ships[0]["name"])
	var war := _add_at(e, ["interceptor", "corvette"], _beside(e, worker))
	var war_name := war.name
	assert_false(war_name.begins_with("Constructor"))
	# The warships join the constructor's fleet: the escort's name wins.
	assert_true(e.submit(MoveFleetCommand.new("patrol", war.id, worker.cell)).ok)
	assert_eq(worker.name, war_name, "a fleet with warships is not called after its constructor")
	# The warships leave again and take their name with them.
	var warships: Array[String] = []
	for s in worker.ships:
		if s["unit"] != "constructor":
			warships.append(s["uid"])
	worker.moves_left = 5
	var to := e.split_targets(worker.id)
	assert_true(e.submit(SplitFleetCommand.new("patrol", worker.id, warships, to[0])).ok)
	var left := e.state.fleet_at(to[0])
	assert_eq(left.name, war_name)
	assert_eq(worker.name, worker.ships[0]["name"], "what stays behind is just the constructor")
	# Splitting a warfleet: one part keeps the name, the other gets a new one of its own.
	var second: Array[String] = [left.ships[0]["uid"]]
	left.moves_left = 5
	to = e.split_targets(left.id)
	assert_true(e.submit(SplitFleetCommand.new("patrol", left.id, second, to[0])).ok)
	var part := e.state.fleet_at(to[0])
	assert_eq(left.name, war_name)
	assert_true(part.name != war_name and not part.name.is_empty() and not part.name.begins_with("Detachment"))


func test_an_order_is_carried_out_past_the_fleet_in_orbit() -> void:
	var e := _engine()
	e.state.resources["patrol"]["credits"] = 5000
	e.state.resources["patrol"]["alloys"] = 5000
	for p: Planet in e.state.planets.values():
		var targets := SystemRules.development_targets(e, p, "patrol")
		if not p.owner.is_empty() or targets.is_empty() or e.state.fleet_at(p.cell) != null or not e.is_surveyed("patrol", p):
			continue
		var opts: Array = targets[0]["options"].filter(func(o: Dictionary) -> bool: return o["ok"])
		if opts.is_empty():
			continue
		var war := _add_at(e, ["interceptor"], p.cell)
		var worker := _add_at(e, ["constructor"], _beside(e, war))
		if worker.cell == war.cell:
			e.state.fleets.erase(worker.id)
			e.state.fleets.erase(war.id)
			continue
		var uid: String = worker.ships[0]["uid"]
		var r := e.submit(OrderShipCommand.new("patrol", uid, p.id, targets[0]["body"]["id"], OrderShipCommand.JOB, opts[0]["id"]))
		assert_true(r.ok, r.error)
		assert_eq(war.ships.size(), 1, "the constructor didn't join the warfleet")
		assert_eq(p.civilians.size(), 1, "it docked past it")
		assert_eq(p.civilians[0]["job"]["building"], opts[0]["id"], "and got to work")
		return
	assert_true(false, "no site to test with")


func test_old_saves_get_their_names_put_right() -> void:
	var e := _engine()
	var war := _add(e, ["interceptor", "constructor"])
	war.name = "Constructor 12"
	var save := GalaxySave.to_dict(e, "new_game")
	for f: Dictionary in save["state"]["fleets"]:
		f.erase("borrowed")
	var back: GalaxyEngine = GalaxySave.from_dict(_data, save)["engine"]
	assert_false(back.state.fleets[war.id].name.begins_with("Constructor"), back.state.fleets[war.id].name)
	var names := {}
	for f in back.state.fleets_of("patrol"):
		assert_false(names.has(f.name), "%s twice" % f.name)
		names[f.name] = true


func test_every_species_has_squadron_names() -> void:
	for id: String in _data.species:
		assert_true((_data.species[id]["names"]["squadrons"] as Array).size() >= 12, id)


func test_a_world_offers_the_ships_waiting_beside_it() -> void:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", 5)
	var me := e.current_faction_id()
	var home := e.state.planets_of(me)[0]
	home.civilians.clear()
	for f in e.state.fleets_of(me):
		if f.is_civilian_only(e.data):
			e.state.fleets.erase(f.id)
	assert_true(SystemRules.ships_near(e, home, me).is_empty())
	assert_true(e._launch_ship(home, "constructor"))
	var near := SystemRules.ships_near(e, home, me)
	assert_eq(near.size(), 1)
	assert_true(SystemRules.ships_here(e, home, me).is_empty(), "it is out on the map")
	var options := EmpireRules.constructor_options(e, me, home.bodies[0]).filter(func(o: Dictionary) -> bool: return o["ok"])
	assert_false(options.is_empty())
	var result := e.submit(OrderShipCommand.new(me, near[0]["ship"]["uid"], home.id, home.bodies[0]["id"], OrderShipCommand.JOB, options[0]["id"]))
	assert_true(result.ok, result.error)
	assert_eq(home.civilians.size(), 1, "docked and at work, whoever is in orbit")
	assert_eq(home.civilians[0]["job"]["building"], options[0]["id"])
