extends TestCase
## Orbital structures: a second, constructor-built structure around a developed body.


func _setup() -> Array:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "solar_age", 3)
	e.start()
	e.state.resources["patrol"]["credits"] = 999
	e.state.resources["patrol"]["alloys"] = 999
	var home: Planet = e.state.planets_of("patrol")[0]
	return [e, home]


func test_orbital_needs_a_developed_body_and_one_per_body() -> void:
	var setup := _setup()
	var e: GalaxyEngine = setup[0]
	var bare: Dictionary = {}
	for p: Planet in e.state.planets.values():
		if p.owner.is_empty() and EmpireRules.body_category(e, p.bodies[0]) in ["rock", "belt"]:
			bare = p.bodies[0]
			break
	assert_ne(EmpireRules.body_build_error(e, bare, "solar_array", "patrol"), "", "nothing to build around yet")
	bare["buildings"].append("mining_base")
	assert_eq(EmpireRules.body_build_error(e, bare, "solar_array", "patrol"), "")
	assert_eq(EmpireRules.body_build_error(e, bare, "mining_base", "patrol"), "This world is already developed")
	bare["buildings"].append("solar_array")
	assert_ne(EmpireRules.body_build_error(e, bare, "defense_satellite", "patrol"), "", "one orbital per body")
	assert_eq(EmpireRules.main_buildings(e, bare), ["mining_base"])


func test_orbital_doesnt_use_a_colony_slot() -> void:
	var setup := _setup()
	var e: GalaxyEngine = setup[0]
	var home: Planet = setup[1]
	var colony: Dictionary = home.colonies()[0]
	var before := EmpireRules.main_buildings(e, colony).size()
	colony["buildings"].append("solar_array")
	assert_eq(EmpireRules.main_buildings(e, colony).size(), before)
	var defenses := EmpireRules.defense_units(e, home).size()
	colony["buildings"].erase("solar_array")
	colony["buildings"].append("defense_satellite")
	assert_eq(EmpireRules.defense_units(e, home).size(), defenses + 1, "a defense satellite adds a gun")


func test_constructor_builds_an_orbital_beside_an_outpost() -> void:
	var setup := _setup()
	var e: GalaxyEngine = setup[0]
	var target: Planet = null
	for p: Planet in e.state.planets.values():
		if p.owner.is_empty() and EmpireRules.body_category(e, p.bodies[0]) in ["rock", "belt", "ice"] and e.state.fleet_at(p.cell) == null:
			target = p
			break
	target.owner = "patrol"
	target.bodies[0]["buildings"].append("outpost")
	var foreman: Fleet = null
	for f: Fleet in e.state.fleets_of("patrol"):
		if f.name == "Foreman":
			foreman = f
	foreman.cell = target.cell
	var r := e.submit(CivilianCommand.new("patrol", target.id, foreman.ships[0]["uid"], CivilianCommand.JOB,
			target.bodies[0]["id"], "solar_array"))
	assert_true(r.ok, r.error)
	for i in 4:
		e._tick_jobs("patrol")
	assert_true("solar_array" in target.bodies[0]["buildings"])
	assert_true("outpost" in target.bodies[0]["buildings"], "the outpost stays")
