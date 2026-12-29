extends TestCase
## Warbands (WarbandRules), fleets that stand together (SupportRules) and salvage.

const ME := "patrol"
const RAIDERS := "scavengers"


func _engine(seed_value := 3) -> GalaxyEngine:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", seed_value)
	e.start()
	for f in [ME, "veltari", "kesh", "traders"]:
		e.state.resources[f] = {"credits": 2000, "alloys": 1000}
	return e


func _reload(e: GalaxyEngine) -> GalaxyEngine:
	return GalaxySave.from_dict(e.data, bytes_to_var(var_to_bytes(GalaxySave.to_dict(e, "new_game"))))["engine"]


func _fleet(e: GalaxyEngine, owner: String, cell: Vector2i, units: Array) -> Fleet:
	var f := Fleet.new()
	f.id = e.state.make_uid("fleet")
	f.owner = owner
	f.name = "%s %s" % [owner, f.id]
	f.cell = cell
	for unit: String in units:
		f.add_ship(e.data, {"uid": e.state.make_uid("ship"), "unit": unit, "name": unit, "hull": int(e.data.units[unit]["stats"]["max_hull"])})
	f.moves_left = 5
	e.state.fleets[f.id] = f
	return f


func _free_near(e: GalaxyEngine, cell: Vector2i, distance: int) -> Vector2i:
	for c in e.state.grid.cells_within(cell, distance):
		if e.state.grid.distance(c, cell) == distance and e.state.grid.is_passable(c) and e.state.fleet_at(c) == null and e.state.planet_at(c) == null:
			return c
	return GalaxyEngine.TRANSIT_CELL


## Ends turns until it is `faction`'s turn on `turn` (nobody else does anything).
func _pass_to(e: GalaxyEngine, faction: String, turn: int) -> void:
	var guard := 0
	while (e.state.turn_number < turn or e.current_faction_id() != faction) and guard < 200:
		guard += 1
		if e.has_pending_battle():
			e.auto_resolve_pending_battle()
		elif e.has_pending_mission():
			e.auto_resolve_pending_mission()
		elif not e.state.pending_event.is_empty():
			e.submit(ResolveEventCommand.new(e.current_faction_id(), 0))
		else:
			e.submit(EndFactionTurnCommand.new(e.current_faction_id()))
	assert_eq([e.current_faction_id(), e.state.turn_number], [faction, turn], "got there")


func _errand(e: GalaxyEngine, band: Dictionary, action: String, who := ME, fleet := "") -> CommandResult:
	return e.submit(WarbandCommand.new(who, band["id"], action, fleet))


func test_a_warband_is_sighted_and_comes_out_beside_its_target() -> void:
	var e := _engine()
	var band := WarbandRules.launch(e, ME, RAIDERS)
	assert_false(band.is_empty())
	assert_eq(WarbandRules.turns_left(e, band), int(e.data.warbands["notice"]))
	assert_eq(WarbandRules.against(e, ME).size(), 1)
	assert_true(WarbandRules.against(e, "veltari").is_empty())
	var planet: Planet = e.state.planets[band["planet"]]
	assert_eq(planet.owner, ME)
	for id: String in band["fleets"]:
		assert_true(e.state.fleets[id].in_transit())
	_pass_to(e, RAIDERS, int(band["arrive"]))
	assert_eq(int(band["landed"]), int(band["arrive"]))
	for id: String in band["fleets"]:
		var f: Fleet = e.state.fleets[id]
		assert_false(f.in_transit())
		assert_eq(e.system_at(f.cell), planet.system_id)
		assert_true(e.state.grid.distance(f.cell, planet.cell) >= 4, "not on top of the world")


func test_the_clock_sends_one_and_starts_again() -> void:
	var e := _engine()
	e.state.warband_clock[ME] = 2
	_pass_to(e, ME, 2)
	assert_eq(WarbandRules.against(e, ME).size(), 1)
	assert_true(int(e.state.warband_clock[ME]) >= 2 + int(e.data.warbands["every"][0]))


func test_no_den_no_warband() -> void:
	var e := _engine()
	for by in WarbandRules.senders(e, ME):
		for p in e.state.planets_of(by):
			p.owner = ""
	assert_true(WarbandRules.senders(e, ME).is_empty())
	assert_true(WarbandRules.launch(e, ME).is_empty(), "clearing every den ends it")


func test_more_is_known_the_more_you_scan() -> void:
	var e := _engine()
	var band := WarbandRules.launch(e, ME, RAIDERS)
	var r := WarbandRules.report(e, ME, band)
	assert_eq(int(r["level"]), 1)
	assert_true(float(r["strength"]) < 0.0 and (r["ships"] as Dictionary).is_empty(), "strength and classes stay unknown")
	var cost := WarbandRules.scan_cost(e, ME, band)
	var credits := int(e.state.resources[ME]["credits"])
	assert_true(_errand(e, band, "scan").ok)
	assert_eq(int(e.state.resources[ME]["credits"]), credits - cost)
	r = WarbandRules.report(e, ME, band)
	assert_near(float(r["strength"]), float(band["strength"]), 0.5)
	for unit: String in r["ships"]:
		assert_eq(int(r["ships"][unit]), 0, "not how many of each")
	assert_true(WarbandRules.scan_cost(e, ME, band) > cost, "the next one costs more")
	assert_true(_errand(e, band, "scan").ok)
	r = WarbandRules.report(e, ME, band)
	var n := 0
	for unit: String in r["ships"]:
		n += int(r["ships"][unit])
	assert_eq(n, int(r["high"]))
	assert_false(_errand(e, band, "scan").ok, "nothing left to learn")


func test_a_broken_warband_leaves_a_bounty_and_renown() -> void:
	var e := _engine()
	var band := WarbandRules.launch(e, ME, RAIDERS)
	var credits := int(e.state.resources[ME]["credits"])
	var renown := int(RenownRules.of(e, ME)["points"])
	for id: String in band["fleets"]:
		e.state.fleets.erase(id)
	WarbandRules.settle(e)
	assert_true(e.state.warbands.is_empty())
	assert_true(int(e.state.resources[ME]["credits"]) > credits)
	assert_eq(int(RenownRules.of(e, ME)["points"]) - renown, int(e.data.renown["deeds"]["warband_over"]["points"]))


func test_a_warband_that_gets_through_sacks_and_leaves() -> void:
	var e := _engine()
	var band := WarbandRules.launch(e, ME, RAIDERS)
	var planet: Planet = e.state.planets[band["planet"]]
	_pass_to(e, RAIDERS, int(band["arrive"]))
	var credits := int(e.state.resources[ME]["credits"])
	var renown := int(RenownRules.of(e, ME)["points"])
	WarbandRules.sack(e, planet, e.state.fleets[band["fleets"][0]])
	assert_true(int(e.state.resources[ME]["credits"]) < credits)
	WarbandRules.settle(e)
	assert_true(e.state.warbands.is_empty())
	for id: String in band["fleets"]:
		assert_false(e.state.fleets.has(id), "they go home with it")
	assert_eq(int(RenownRules.of(e, ME)["points"]), renown, "no renown for that")


func test_a_warband_gives_up_in_the_end() -> void:
	var e := _engine()
	var band := WarbandRules.launch(e, ME, RAIDERS)
	_pass_to(e, RAIDERS, int(band["arrive"]) + int(e.data.warbands["linger"]) + 1)
	assert_true(e.state.warbands.is_empty())
	for id: String in band["fleets"]:
		assert_false(e.state.fleets.has(id))


func test_friends_answer_a_call_for_help_and_go_home_after() -> void:
	var e := _engine()
	e.state.set_relation(ME, "veltari", "peace")
	e.state.met[e.state.relation_key(ME, "veltari")] = true
	e.state.alliances[e.state.relation_key(ME, "veltari")] = 1
	e.campaign = e.campaign.duplicate()
	e.campaign.erase("jump_tech")  # everyone can leave their system
	var home := e.state.home_planet("veltari")
	_fleet(e, "veltari", _free_near(e, home.cell, 2), ["frigate", "frigate", "frigate"])
	var big := _fleet(e, "veltari", _free_near(e, home.cell, 3), ["destroyer", "destroyer"])
	var band := WarbandRules.launch(e, ME, RAIDERS)
	assert_true(_errand(e, band, "call").ok)
	assert_eq(band["helpers"], ["veltari"])
	assert_false(_errand(e, band, "call").ok, "once is enough")
	var sent: Fleet = null
	for f in e.state.fleets_of("veltari"):
		if f.transit.get("relief", "") == band["id"]:
			sent = f
	assert_true(sent != null)
	assert_near(WarbandRules.coming(e, band), sent.strength(e.data) if int(sent.transit["arrive"]) <= int(band["arrive"]) + 1 else 0.0, 0.5)
	assert_eq(sent.id, big.id, "the strongest they can spare")
	_pass_to(e, "veltari", int(sent.transit["arrive"]))
	assert_eq(e.system_at(sent.cell), band["system"])
	for id: String in band["fleets"]:
		e.state.fleets.erase(id)
	WarbandRules.settle(e)
	_pass_to(e, "veltari", e.state.turn_number + 1)
	assert_true(not e.state.aid.has(sent.id), "the job is done")
	assert_eq(str(sent.transit.get("to", "")), home.system_id, "and they fly home")


func test_strangers_do_not_come() -> void:
	var e := _engine()
	var band := WarbandRules.launch(e, ME, RAIDERS)
	assert_true(_errand(e, band, "call").ok)
	assert_true((band["helpers"] as Array).is_empty())
	assert_false(WarbandRules.relief_refusal(e, "veltari", ME, band, null).is_empty())


func test_privateers_come_fight_and_leave() -> void:
	var e := _engine()
	var band := WarbandRules.launch(e, ME, RAIDERS)
	var upkeep := EmpireRules.fleet_upkeep(e, ME)
	var cost := WarbandRules.privateer_cost(e, band)
	var credits := int(e.state.resources[ME]["credits"])
	assert_true(_errand(e, band, "hire").ok)
	assert_eq(int(e.state.resources[ME]["credits"]), credits - cost)
	assert_eq(EmpireRules.fleet_upkeep(e, ME), upkeep, "paid up front")
	assert_false(_errand(e, band, "hire").ok, "one lot per warband")
	var hired: Fleet = null
	for f in e.state.fleets_of(ME):
		if not f.contract.is_empty():
			hired = f
	assert_true(hired != null)
	_pass_to(e, ME, e.state.turn_number + int(e.data.warbands["privateers"]["turns"]))
	var planet: Planet = e.state.planets[band["planet"]]
	assert_false(hired.in_transit())
	assert_true(e.state.grid.distance(hired.cell, planet.cell) <= 2, "right beside the world")
	assert_true(e.split_targets(hired.id).is_empty())
	assert_eq(_reload(e).state.fleets[hired.id].contract, hired.contract)
	for id: String in band["fleets"]:
		e.state.fleets.erase(id)
	WarbandRules.settle(e)
	_pass_to(e, ME, e.state.turn_number + int(e.data.warbands["privateers"]["stay"]) + 1)
	assert_false(e.state.fleets.has(hired.id), "the contract is up")


func test_you_can_ride_to_a_friends_aid() -> void:
	var e := _engine()
	e.state.set_relation(ME, "veltari", "peace")
	var home := e.state.home_planet(ME)
	var mine := _fleet(e, ME, _free_near(e, home.cell, 2), ["frigate"])
	var band := WarbandRules.launch(e, "veltari", RAIDERS)
	assert_false(_errand(e, band, "relieve", ME, mine.id).ok, "no jump drive yet")
	e.campaign = e.campaign.duplicate()
	e.campaign.erase("jump_tech")
	assert_false(WarbandRules.order_error(e, WarbandCommand.new(ME, band["id"], "hire")).is_empty(), "not our fight to pay for")
	assert_true(_errand(e, band, "relieve", ME, mine.id).ok)
	assert_true(mine.in_transit())
	_pass_to(e, ME, int(mine.transit["arrive"]))
	assert_eq(e.system_at(mine.cell), band["system"])
	assert_true(SupportRules.sides_with(e, mine, "veltari"))
	var before := e.state.opinion("veltari", ME)
	assert_true(e.state.warbands.has(band["id"]))
	for id: String in band["fleets"]:
		e.state.fleets.erase(id)
	WarbandRules.settle(e)
	assert_true(e.state.opinion("veltari", ME) > before, "they remember it")


func test_fleets_side_by_side_fight_together() -> void:
	var e := _engine()
	var home := e.state.home_planet(ME)
	for f: Fleet in e.state.fleets.values():
		if e.state.grid.distance(f.cell, home.cell) <= 6:
			e.state.fleets.erase(f.id)
	var at := _free_near(e, home.cell, 4)
	var front := _fleet(e, ME, at, ["frigate"])
	var beside := _fleet(e, ME, _free_near(e, at, 1), ["corvette", "corvette"])
	var far := _fleet(e, ME, _free_near(e, home.cell, 1), ["destroyer"])
	assert_true(e.state.grid.distance(far.cell, at) > 1)
	var raider := _fleet(e, RAIDERS, _free_near(e, at, 2), ["interceptor"])
	var names := SupportRules.fleets(e, at, RAIDERS, ME, front.id).map(func(f: Fleet) -> String: return f.id)
	assert_eq(names, [beside.id])
	e.state.pending_battle = {"attacker": raider.id, "defender": front.id, "cell": at, "ambush": false, "support": names}
	var scenario := e.pending_battle_scenario()
	var refs: Array = scenario["teams"][1]["units"].map(func(u: Dictionary) -> String: return u["ref"])
	var cells := {}
	for u: Dictionary in scenario["teams"][1]["units"]:
		cells[str(u["at"])] = true
	assert_eq(cells.size(), refs.size(), "every ship on its own hex")
	for ship in beside.ships:
		assert_true(ship["uid"] in refs)
	for ship in far.ships:
		assert_false(ship["uid"] in refs)
	var alloys := int(e.state.resources[ME]["alloys"])
	e.auto_resolve_pending_battle()
	assert_false(e.state.fleets.has(raider.id), "three against one")
	assert_true(int(e.state.resources[ME]["alloys"]) > alloys, "salvage from the wreck")


func test_extra_slots_are_new_open_hexes() -> void:
	var e := _engine()
	var home := e.state.home_planet(ME)
	var map_def := SystemBattleMap.build(e.data, home, true)
	var used := {}
	for side: String in map_def["deployment"]:
		for pair: Array in map_def["deployment"][side]:
			used[str(pair)] = true
	var extra := SupportRules.extra_slots(e.data, map_def, 12)
	assert_eq(extra.size(), 12)
	for pair: Array in extra:
		assert_false(used.has(str(pair)))
		used[str(pair)] = true


func test_warbands_survive_a_save() -> void:
	var e := _engine()
	e.state.warband_clock["kesh"] = 31
	WarbandRules.launch(e, ME, RAIDERS)
	var copy := _reload(e)
	assert_eq(copy.state.warbands, e.state.warbands)
	assert_eq(copy.state.warband_clock, e.state.warband_clock)


func test_threats_show_on_the_horizon() -> void:
	var e := _engine()
	var band := WarbandRules.launch(e, ME, RAIDERS)
	var found := HorizonRules.upcoming(e, ME).filter(func(x: Dictionary) -> bool: return x.get("warband", "") == band["id"])
	assert_eq(found.size(), 1)
	assert_true(found[0]["danger"])
