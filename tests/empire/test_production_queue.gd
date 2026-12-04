extends TestCase
## Production queues: batches, repeat orders (schedules), waiting for resources, editing the backlog.


func _engine() -> GalaxyEngine:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "solar_age", 2)
	e.start()
	e.state.resources["patrol"]["credits"] = 2000
	e.state.resources["patrol"]["alloys"] = 2000
	var home: Planet = e.state.planets_of("patrol")[0]
	home.queue = {}
	return e


func _home(e: GalaxyEngine) -> Planet:
	return e.state.planets_of("patrol")[0]


func _next_turn(e: GalaxyEngine) -> void:
	var ai := GalaxyAI.new()
	if not e.state.pending_event.is_empty() and e.state.pending_event["faction"] == "patrol":
		e.submit(ResolveEventCommand.new("patrol", 0))
	e.submit(EndFactionTurnCommand.new("patrol"))
	var guard := 0
	while e.current_faction_id() != "patrol" and not e.state.is_over and guard < 500:
		guard += 1
		if e.has_pending_battle():
			e.auto_resolve_pending_battle()
		elif e.has_pending_mission():
			e.auto_resolve_pending_mission()
		elif not e.submit(ai.decide(e)).ok:
			e.submit(EndFactionTurnCommand.new(e.current_faction_id()))


func _corvettes(e: GalaxyEngine) -> int:
	var n := 0
	for f: Fleet in e.state.fleets_of("patrol"):
		for s in f.ships:
			if s["unit"] == "corvette":
				n += Fleet.count_of(s)
	return n


func test_a_batch_builds_one_after_another() -> void:
	var e := _engine()
	var home := _home(e)
	var r := e.submit(QueueBuildCommand.new("patrol", home.id, "unit", "corvette", "", 3))
	assert_true(r.ok, r.error)
	assert_eq(home.queue["item"], "corvette", "the first starts at once")
	assert_eq(home.backlog.size(), 1)
	assert_eq(int(home.backlog[0]["count"]), 2, "two more to come")
	for i in 12:
		_next_turn(e)
		if _corvettes(e) >= 3:
			break
	assert_true(_corvettes(e) >= 3, "all three were built (%d)" % _corvettes(e))
	assert_true(home.backlog.is_empty())


func test_a_repeat_order_keeps_going() -> void:
	var e := _engine()
	var home := _home(e)
	assert_true(e.submit(QueueBuildCommand.new("patrol", home.id, "unit", "corvette", "", 1, true)).ok)
	for i in 10:
		_next_turn(e)
	assert_true(_corvettes(e) >= 3, "a standing order (%d built)" % _corvettes(e))
	assert_false(home.backlog.is_empty(), "still scheduled")


func test_busy_orders_wait_and_unaffordable_ones_wait_for_money() -> void:
	var e := _engine()
	var home := _home(e)
	assert_true(e.submit(QueueBuildCommand.new("patrol", home.id, "unit", "corvette")).ok)
	assert_true(e.submit(QueueBuildCommand.new("patrol", home.id, "unit", "frigate")).ok, "busy: queued behind")
	assert_eq(home.backlog.size(), 1)
	e.state.resources["patrol"]["credits"] = 0
	e.state.resources["patrol"]["alloys"] = 0
	for i in 4:
		_next_turn(e)
		e.state.resources["patrol"]["credits"] = 0
		e.state.resources["patrol"]["alloys"] = 0
	assert_eq(home.backlog.size(), 1, "the frigate waits for the money")
	e.state.resources["patrol"]["credits"] = 500
	e.state.resources["patrol"]["alloys"] = 500
	_next_turn(e)
	assert_true(home.backlog.is_empty(), "and starts once it can pay")
	assert_eq(home.queue.get("item", ""), "frigate")


func test_edit_the_backlog_and_cancel() -> void:
	var e := _engine()
	var home := _home(e)
	e.submit(QueueBuildCommand.new("patrol", home.id, "unit", "corvette"))
	e.submit(QueueBuildCommand.new("patrol", home.id, "unit", "frigate"))
	e.submit(QueueBuildCommand.new("patrol", home.id, "unit", "constructor"))
	assert_eq(home.backlog.map(func(x: Dictionary) -> String: return x["item"]), ["frigate", "constructor"])
	assert_true(e.submit(ManageQueueCommand.new("patrol", home.id, "up", 1)).ok)
	assert_eq(home.backlog[0]["item"], "constructor")
	assert_true(e.submit(ManageQueueCommand.new("patrol", home.id, "repeat", 1)).ok)
	assert_true(home.backlog[1]["repeat"])
	assert_true(e.submit(ManageQueueCommand.new("patrol", home.id, "remove", 0)).ok)
	assert_eq(home.backlog.size(), 1)
	assert_false(e.submit(ManageQueueCommand.new("patrol", home.id, "up", 0)).ok, "already next")
	assert_true(e.submit(ManageQueueCommand.new("patrol", home.id, "cancel")).ok)
	assert_eq(home.queue.get("item", ""), "frigate", "the next order starts")
	home.backlog.clear()
	var credits := int(e.state.resources["patrol"]["credits"])
	assert_true(e.submit(ManageQueueCommand.new("patrol", home.id, "cancel")).ok)
	assert_true(int(e.state.resources["patrol"]["credits"]) > credits, "refunded")
	assert_true(home.queue.is_empty())


func test_backlog_survives_a_save() -> void:
	var e := _engine()
	var home := _home(e)
	e.submit(QueueBuildCommand.new("patrol", home.id, "unit", "corvette", "", 4, true))
	var e2: GalaxyEngine = GalaxySave.from_dict(e.data, GalaxySave.to_dict(e, "solar_age"))["engine"]
	assert_eq(e2.state.planets[home.id].backlog, home.backlog)
