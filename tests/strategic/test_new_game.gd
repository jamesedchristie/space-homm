extends TestCase
## The one game mode ("new_game"): every power starts at the dawn of its space age in its own
## system; the jump gates need Hyperdrive for major powers, raiders and traders use them from turn 1.


func _game(seed_value: int = 5) -> GalaxyEngine:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", seed_value)
	e.start()
	return e


func _warfleet(e: GalaxyEngine, faction: String) -> Fleet:
	for f: Fleet in e.state.fleets_of(faction):
		if not f.is_civilian_only(e.data):
			return f
	return null


func _to_gate(e: GalaxyEngine, fleet: Fleet) -> void:
	for g in e.gates_of(e.system_at(fleet.cell)):
		for n in e.state.grid.neighbors(g):
			if e.state.grid.is_passable(n) and e.state.fleet_at(n) == null:
				fleet.cell = n
				return


func _other_known(e: GalaxyEngine, faction: String, here: String) -> String:
	for id: String in e.state.known_systems[faction]:
		if id != here:
			return id
	return ""


func test_every_power_starts_at_the_dawn() -> void:
	var e := _game()
	assert_true(e.is_sector())
	for major in ["patrol", "veltari", "kesh"]:
		var home: Planet = e.state.home_planet(major)
		assert_true(home != null, "%s has a homeworld" % major)
		var units := {}
		for f: Fleet in e.state.fleets_of(major):
			for sh in f.ships:
				units[sh["unit"]] = true
		assert_true(units.has("constructor") and units.has("colony_ship"), "%s starts with a constructor and a colony ship" % major)
		assert_true(e.state.heroes_of(major).size() >= 1, "%s has a hero" % major)
		assert_false(e.can_jump(major), "%s needs Hyperdrive" % major)
		# A Free Colonies Front stronghold in every home system.
		var front := e.state.planets_of("separatists").filter(func(p: Planet) -> bool: return p.system_id == home.system_id)
		assert_eq(front.size(), 1, "a Front base in %s's system" % major)
	assert_true(e.can_jump("scavengers"), "raiders use the gates from the start")
	assert_true(e.can_jump("traders"))


func test_story_sites_belong_to_their_power() -> void:
	var e := _game()
	var sites: Array = e.campaign.get("story_anomalies", [])
	assert_true(sites.size() >= 6, "a set of story sites per power")
	for site: Dictionary in sites:
		var owner := str(site["for"])
		var home: Planet = e.state.home_planet(owner)
		var cell := e.state.grid.cell_from_layout(Vector2i(int(site["at"][0]), int(site["at"][1])))
		assert_eq(e.system_at(cell), home.system_id, "%s lies in %s's home system" % [site["id"], owner])


func test_no_jump_without_hyperdrive() -> void:
	var e := _game()
	var fleet := _warfleet(e, "patrol")
	var here := e.system_at(fleet.cell)
	var target := _other_known(e, "patrol", here)
	assert_false(target.is_empty())
	_to_gate(e, fleet)
	var r := e.submit(JumpCommand.new("patrol", fleet.id, target))
	assert_false(r.ok, "the gate is closed to us")
	assert_true("Hyperdrive" in r.error)
	assert_false(e.reachable("patrol", target, here), "the AI won't plan for it either")
	e.state.research["patrol"]["known"].append("hyperdrive")
	assert_true(e.reachable("patrol", target, here))
	assert_true(e.submit(JumpCommand.new("patrol", fleet.id, target)).ok, "Hyperdrive opens the gate")
	assert_true(fleet.in_transit())


func test_story_skips_what_is_already_done() -> void:
	var e := _game()
	var before := StoryRules.step_index(e, "the_wardens")
	var st := StoryRules.state_of(e, "patrol")
	st["step"] = before
	st["active"] = true
	st["flags"]["beat:wardens"] = 2
	e.state.research["patrol"]["known"].append("hyperdrive")  # ahead of its chapter
	var banked := int(e.state.research["patrol"]["progress"])
	StoryRules.update(e)
	assert_eq(StoryRules.current(e, "patrol")["id"], "beyond_the_sun", "no order to research what we know")
	assert_true(st["active"])
	assert_true(st["done"].has("the_wardens") and st["done"].has("hyperdrive"))
	var steps := StoryRules.steps(e)
	assert_eq(int(e.state.research["patrol"]["progress"]), banked + int(steps[before]["reward"]["research"])
			+ int(steps[before + 1]["reward"]["research"]), "both rewards are paid")
