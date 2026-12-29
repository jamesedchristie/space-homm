extends TestCase
## Space stations founded on open hexes, and the modules colonies build round them.

const P := "patrol"


func _engine(game_seed: int = 5) -> GalaxyEngine:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", game_seed)
	e.start()
	return e


## A home colony of `people`, and everything in the home system charted.
func _settled(people: int = 4) -> GalaxyEngine:
	var e := _engine()
	var home := e.state.home_planet(P)
	if not home.has_colony():
		home.add_building(home.bodies[0]["id"], "colony")
	home.bodies[0]["pop"] = people
	for c in e.system_cells(home.system_id):
		e.state.explored[P][c] = true
	for k: String in e.state.resources[P]:
		e.state.resources[P][k] = 1000
	e.hex_cache.clear()
	return e


func _colony_ship(e: GalaxyEngine, cell: Vector2i, uid: String = "seed1") -> Fleet:
	var f := Fleet.new()
	f.id = "settlers_" + uid
	f.owner = P
	f.name = "Settlers"
	f.cell = cell
	f.ships.append({"uid": uid, "unit": "colony_ship", "name": "Hope", "hull": 10})
	f.moves_left = 9
	e.state.fleets[f.id] = f
	return f


func _open_site(e: GalaxyEngine) -> Vector2i:
	return SiteRules.best_site(e, P, e.state.home_planet(P).cell, 8)["cell"]


func test_a_station_can_be_founded_on_an_open_hex() -> void:
	var e := _settled()
	var site := _open_site(e)
	var f := _colony_ship(e, site)
	var r := e.submit(FoundStationCommand.new(P, f.id, "seed1"))
	assert_true(r.ok, r.error)
	var p := e.state.planet_at(site)
	assert_true(p != null)
	assert_eq(p.owner, P)
	assert_eq(p.bodies[0]["type"], SiteRules.TYPE)
	assert_true(p.has_colony())
	assert_eq(p.population(), 1)
	assert_false(e.state.fleets.has(f.id), "the ship is used up")
	assert_true(r.events.any(func(x: Dictionary) -> bool: return x["type"] == GalaxyEvents.STATION_FOUNDED))
	assert_false(EmpireRules.build_options(e, p).is_empty(), "it builds like any colony")


func test_stations_keep_their_distance() -> void:
	var e := _settled()
	var home := e.state.home_planet(P)
	for c in e.state.grid.neighbors(home.cell):
		assert_ne(SiteRules.found_error(e, P, c), "")
	var site := _open_site(e)
	assert_true(e.submit(FoundStationCommand.new(P, _colony_ship(e, site).id, "seed1")).ok)
	for c in e.state.grid.cells_within(site, SiteRules.MIN_DISTANCE - 1):
		assert_ne(SiteRules.found_error(e, P, c), "")


func test_a_settler_sent_to_a_far_hex_flies_there_and_founds_it() -> void:
	var e := _settled()
	var home := e.state.home_planet(P)
	var site := Vector2i(-9999, -9999)
	var ship := _colony_ship(e, home.cell)
	for c in e.system_cells(home.system_id):
		if SiteRules.found_error(e, P, c).is_empty() and e.state.fleet_at(c) == null and e.travel_turns(ship, c) in [2, 3]:
			site = c
			break
	var free: Vector2i = e._free_neighbor(home.cell, P)
	ship.cell = free
	ship.moves_left = 1
	var r := e.submit(FoundStationCommand.new(P, ship.id, "seed1", site))
	assert_true(r.ok, r.error)
	assert_eq(ship.order.get("action", ""), FoundStationCommand.ACTION)
	for i in 12:
		if e.state.planet_at(site) != null:
			break
		ship.moves_left = 4
		e._advance_order(ship)
	assert_true(e.state.planet_at(site) != null, "founded on arrival")


func test_uncharted_hexes_cannot_be_settled() -> void:
	var e := _engine()
	var home := e.state.home_planet(P)
	var ship := _colony_ship(e, e._free_neighbor(home.cell, P))
	for c in e.system_cells(home.system_id):
		if not e.explored_cells(P).has(c):
			assert_false(e.submit(FoundStationCommand.new(P, ship.id, "seed1", c)).ok)
			return


func test_a_survey_rates_a_site_by_what_is_round_it() -> void:
	var e := _settled()
	var best := SiteRules.best_site(e, P, e.state.home_planet(P).cell, 12)
	var s := SiteRules.survey(e, P, best["cell"])
	assert_true((s["cells"] as Array).size() <= SiteRules.JUDGED_POP)
	assert_true(float(s["score"]) > 0.0)
	assert_eq(SiteRules.grade(30.0)["text"], "Superb")
	assert_eq(SiteRules.grade(0.0)["text"], "Barren")


func test_a_module_is_built_on_the_chosen_hex() -> void:
	var e := _settled()
	var home := e.state.home_planet(P)
	var at := ModuleRules.open_cells(e, home)[0]
	home.queue = {}
	var r := e.submit(QueueBuildCommand.new(P, home.id, ModuleRules.KIND, "sun_farm", ModuleRules.key(at)))
	assert_true(r.ok, r.error)
	assert_eq(home.queue.get("kind", ""), ModuleRules.KIND)
	home.queue["progress"] = int(home.queue["turns"]) - 1
	var turn := e.state.turn_number
	while e.state.turn_number == turn or e.current_faction_id() != P:
		if e.has_pending_battle():
			e.auto_resolve_pending_battle()
		else:
			e.submit(EndFactionTurnCommand.new(e.current_faction_id()))
	assert_eq(ModuleRules.modules_of(home).size(), 1)
	assert_true(ModuleRules.all(e).has(at))
	assert_false(at in HexRules.worked(e, home)["cells"], "nobody works a module's hex by hand")
	assert_true(float(ModuleRules.output(e, home)["yields"].get("credits", 0)) >= 1.0)


func test_neighbours_make_a_module_better() -> void:
	var e := _settled()
	var home := e.state.home_planet(P)
	var at := ModuleRules.open_cells(e, home)[0]
	var before := float(ModuleRules.forecast(e, "sun_farm", at)["yields"].get("credits", 0.0))
	var changed := 0
	for c in e.state.grid.neighbors(at):
		if e.state.grid.has_cell(c) and e.state.grid.is_passable(c) and e.state.grid.terrain_at(c) not in ["sunlit", "corona", "landmark"]:
			e.state.grid.set_terrain(c, "sunlit")
			changed += 1
	e.hex_cache.clear()
	assert_true(changed > 0)
	assert_eq(float(ModuleRules.forecast(e, "sun_farm", at)["yields"]["credits"]), before + changed)


func test_a_colony_runs_one_of_each_and_no_more_than_its_people_can() -> void:
	var e := _settled(1)
	var home := e.state.home_planet(P)
	assert_eq(ModuleRules.room(e, home), 1)
	ModuleRules.finish(e, home, "sun_farm", ModuleRules.key(ModuleRules.open_cells(e, home)[0]))
	e.hex_cache.clear()
	assert_ne(ModuleRules.kind_error(e, home, "ore_works"), "")
	home.bodies[0]["pop"] = 6
	e.hex_cache.clear()
	assert_eq(ModuleRules.kind_error(e, home, "ore_works"), "")
	assert_eq(ModuleRules.kind_error(e, home, "sun_farm"), "Already built here")


func test_modules_stay_off_taken_hexes() -> void:
	var e := _settled(6)
	var home := e.state.home_planet(P)
	var at := ModuleRules.open_cells(e, home)[0]
	ModuleRules.finish(e, home, "sun_farm", ModuleRules.key(at))
	e.hex_cache.clear()
	assert_ne(ModuleRules.cell_error(e, home, at), "")
	assert_ne(ModuleRules.cell_error(e, home, home.cell), "")
	assert_ne(ModuleRules.cell_error(e, home, home.cell + Vector2i(9, 0)), "")


func test_a_knocked_out_module_brings_nothing_in() -> void:
	var e := _settled(6)
	var home := e.state.home_planet(P)
	ModuleRules.finish(e, home, "sun_farm", ModuleRules.key(ModuleRules.open_cells(e, home)[0]))
	e.hex_cache.clear()
	assert_true(float(ModuleRules.output(e, home)["yields"].get("credits", 0.0)) > 0.0)
	ModuleRules.modules_of(home)[0]["offline_until"] = e.state.turn_number + 3
	e.hex_cache.clear()
	assert_true((ModuleRules.output(e, home)["yields"] as Dictionary).is_empty())


func test_stations_and_modules_survive_a_save() -> void:
	var e := _settled()
	var site := _open_site(e)
	e.submit(FoundStationCommand.new(P, _colony_ship(e, site).id, "seed1"))
	var p := e.state.planet_at(site)
	ModuleRules.finish(e, p, "sun_farm", ModuleRules.key(ModuleRules.open_cells(e, p)[0]))
	var got := GalaxySave.from_dict(DataRegistry.get_default(), bytes_to_var(var_to_bytes(GalaxySave.to_dict(e, "new_game"))))
	assert_false(got.has("error"), str(got.get("error", "")))
	var back: GalaxyEngine = got["engine"]
	var q := back.state.planet_at(site)
	assert_true(q != null)
	assert_eq(q.name, p.name)
	assert_eq(ModuleRules.modules_of(q).size(), 1)
	assert_eq(str(EmpireRules.planet_yields(back, q)), str(EmpireRules.planet_yields(e, p)))
	assert_eq(var_to_str(GalaxySave.to_dict(back, "new_game")["state"]), var_to_str(GalaxySave.to_dict(e, "new_game")["state"]),
			"a loaded game is the same down to the types")


func test_a_bastion_defends_its_station() -> void:
	var e := _settled(6)
	var home := e.state.home_planet(P)
	var before := EmpireRules.defense_units(e, home).size()
	ModuleRules.finish(e, home, "bastion", ModuleRules.key(ModuleRules.open_cells(e, home)[0]))
	e.hex_cache.clear()
	assert_eq(EmpireRules.defense_units(e, home).size(), before + 1)


func test_the_lens_shows_sites_and_module_yields() -> void:
	var e := _settled()
	var home := e.state.home_planet(P)
	var lens := SiteLens.settling(e, P, e.system_cells(home.system_id))
	assert_false(lens.is_empty())
	var named := lens.values().filter(func(l: Dictionary) -> bool: return l.has("text"))
	assert_true(named.size() >= 1 and named.size() <= SiteLens.NAMED_SITES)
	var placing := SiteLens.placing(e, home, "sun_farm")
	assert_eq(placing.size(), ModuleRules.open_cells(e, home).size())
	assert_false(SiteLens.colony(e, home).is_empty())
	assert_ne(SiteLens.placing_text(e, home, "sun_farm", ModuleRules.open_cells(e, home)[0]), "")


func test_ai_founds_stations_and_builds_modules() -> void:
	var e := _engine(5)
	var ai := GalaxyAI.new()
	var stations := 0
	var modules := 0
	while e.state.turn_number < 34:
		if e.has_pending_battle():
			e.auto_resolve_pending_battle()
		elif e.has_pending_mission():
			e.auto_resolve_pending_mission()
		else:
			var r := e.submit(ai.decide(e))
			assert_true(r.ok, r.error)
			if not r.ok:
				return
	for p: Planet in e.state.planets.values():
		if not p.bodies.is_empty() and p.bodies[0]["type"] == SiteRules.TYPE:
			stations += 1
		modules += ModuleRules.modules_of(p).size()
	assert_true(stations >= 1, "no station by turn 34")
	assert_true(modules >= 2, "only %d modules by turn 34" % modules)
