extends TestCase
## Visiting traders (TraderRules): freighters come through the gate, trade at a world, offer
## routes, and raiders cost you the route.


func _game() -> GalaxyEngine:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", 5)
	e.start()
	return e


## Sends a freighter to `host` right away (whatever the dice say).
func _send(e: GalaxyEngine, host: String) -> Fleet:
	var sp: Dictionary = e.data.economy["trader_visits"]
	var saved := [sp["chance"], sp["chance_max"]]
	sp["chance"] = 1.0
	sp["chance_max"] = 1.0
	TraderRules._maybe_send(e, "traders", host)
	sp["chance"] = saved[0]
	sp["chance_max"] = saved[1]
	for id: String in e.state.trade_visits:
		if e.state.trade_visits[id]["host"] == host:
			return e.state.fleets[id]
	return null


## Plays the trader's side until `done` holds (moves the freighter along its orders).
func _run_until(e: GalaxyEngine, fleet: Fleet, done: Callable, turns := 20) -> void:
	for i in turns:
		if done.call():
			return
		e.state.turn_number += 1
		if e.state.fleets.has(fleet.id) and not fleet.in_transit():
			fleet.moves_left = e.fleet_speed(fleet)
		TraderRules.run(e, "traders")
		if e.state.fleets.has(fleet.id) and not fleet.order.is_empty():
			e._advance_order(fleet)


func test_a_freighter_visits_trades_and_leaves() -> void:
	var e := _game()
	var s := e.state
	var fleet := _send(e, "patrol")
	assert_true(fleet != null, "a freighter set off")
	assert_true(fleet.in_transit())
	var visit: Dictionary = s.trade_visits[fleet.id]
	var planet: Planet = s.planets[visit["planet"]]
	assert_eq(planet.owner, "patrol")
	assert_eq(fleet.transit["to"], planet.system_id, "to the host's best world")
	# Out of the gate and on to the world.
	fleet.transit["arrive"] = s.turn_number
	e._arrive_fleets("traders")
	assert_false(fleet.in_transit())
	var credits := int(s.resources["patrol"]["credits"])
	_run_until(e, fleet, func() -> bool: return visit["stage"] != "inbound")
	assert_eq(visit["stage"], "docked", "it docked")
	assert_true(int(s.resources["patrol"]["credits"]) > credits, "and paid")
	assert_true(s.grid.distance(fleet.cell, planet.cell) <= 1)
	# Then home through the gate.
	_run_until(e, fleet, func() -> bool: return not s.fleets.has(fleet.id), 30)
	assert_false(s.fleets.has(fleet.id), "gone back through the gate")
	assert_false(s.trade_visits.has(fleet.id))


func test_routes_pay_and_raiders_suspend_them() -> void:
	var e := _game()
	var s := e.state
	var home := s.home_planet("patrol")
	var before := EmpireRules.trade_income(e, "patrol")
	s.trade_offers["patrol"] = {"trader": "traders", "planet": home.id, "income": 7, "expires": s.turn_number + 5}
	assert_false(e.submit(DiplomacyCommand.new("patrol", "kesh", "accept_route")).ok, "not their offer")
	var r := e.submit(DiplomacyCommand.new("patrol", "traders", "accept_route"))
	assert_true(r.ok, r.error)
	assert_eq(EmpireRules.trade_income(e, "patrol"), before + 7, "the route pays every turn")
	# A freighter on its way to us is destroyed: the route is suspended for a while.
	var fleet := _send(e, "patrol")
	s.fleets.erase(fleet.id)
	TraderRules.run(e, "traders")
	assert_true(TraderRules.is_suspended(e, TraderRules.route_of(e, "patrol", "traders")))
	assert_eq(EmpireRules.trade_income(e, "patrol"), before, "no income while suspended")
	s.turn_number += int(e.data.economy["trader_visits"]["suspend_turns"])
	assert_eq(EmpireRules.trade_income(e, "patrol"), before + 7, "back in business")


func test_buildings_draw_traders_and_goods() -> void:
	var e := _game()
	var home := e.state.home_planet("patrol")
	var base := TraderRules.attraction(e, home)
	assert_true(base > 0, "a colony with a shipyard draws some traders")
	home.add_building(home.bodies[0]["id"], "trade_hub")
	assert_eq(TraderRules.attraction(e, home), base + 3, "a trade hub draws more")
	home.add_building(home.bodies[0]["id"], "research_station")
	assert_true("research" in TraderRules.goods_of(e, home), "and a research station draws science traders")


func test_trade_state_survives_a_save() -> void:
	var e := _game()
	_send(e, "patrol")
	e.state.trade_routes["patrol"] = {"traders": {"planet": e.state.home_planet("patrol").id, "since": 1, "income": 5, "suspended_until": -1}}
	var e2: GalaxyEngine = GalaxySave.from_dict(e.data, GalaxySave.to_dict(e, "new_game"))["engine"]
	assert_eq(var_to_str(e2.state.trade_visits), var_to_str(e.state.trade_visits))
	assert_eq(EmpireRules.trade_income(e2, "patrol"), EmpireRules.trade_income(e, "patrol"))


func test_a_convoy_sells_far_from_home() -> void:
	var e := _game()
	var s := e.state
	var port := s.home_planet("traders")
	var fleet := Fleet.new()
	fleet.id = s.make_uid("fleet")
	fleet.owner = "patrol"
	fleet.name = "Convoy"
	fleet.ships.append({"uid": s.make_uid("ship"), "unit": "freighter", "name": "Bounty", "hull": 60})
	fleet.ships.append({"uid": s.make_uid("ship"), "unit": "frigate", "name": "Escort", "hull": 120})
	s.fleets[fleet.id] = fleet
	# At home: nobody to sell to.
	var home := s.home_planet("patrol")
	fleet.cell = TraderRules._berth(e, home, fleet)
	fleet.moves_left = 2
	assert_false(e.validate(TradeConvoyCommand.new("patrol", fleet.id)).is_empty(), "not at home")
	# Beside the traders' port, a jump or two away.
	fleet.cell = TraderRules._berth(e, port, fleet)
	var value := TraderRules.convoy_value(e, "patrol", port)
	assert_true(value > int(e.data.economy["trader_visits"]["convoy_credits"]), "distance pays")
	var credits := int(s.resources["patrol"]["credits"])
	var r := e.submit(TradeConvoyCommand.new("patrol", fleet.id))
	assert_true(r.ok, r.error)
	assert_eq(int(s.resources["patrol"]["credits"]), credits + value)
	assert_eq(fleet.ships.size(), 1, "the freighter is used up, the escort stays")
	assert_true(e.data.units["freighter"]["strategic"].has("cost"), "majors can build freighters")
