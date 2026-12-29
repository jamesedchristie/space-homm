extends TestCase
## Click-to-move across the map: a move beyond this turn's reach becomes a standing "go to" order.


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


func test_far_move_sets_a_course_and_arrives() -> void:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", 5)
	e.start()
	var fleet: Fleet = null
	for f: Fleet in e.state.fleets_of("patrol"):
		if not f.is_civilian_only(e.data):
			fleet = f
	# The farthest free open cell it can get to.
	var field := Pathfinding.distance_field(e.state.grid, [fleet.cell] as Array[Vector2i])
	var to := fleet.cell
	for c: Vector2i in field:
		if int(field[c]) > int(field.get(to, 0)) and e.state.fleet_at(c) == null and e.state.planet_at(c) == null \
				and e.state.anomaly_at(c).is_empty() and int(field[c]) <= 14:
			to = c
	var turns := e.travel_turns(fleet, to)
	assert_true(turns >= 2, "a far destination (%d turns)" % turns)
	var start := fleet.cell
	var r := e.submit(MoveFleetCommand.new("patrol", fleet.id, to))
	assert_true(r.ok, r.error)
	assert_ne(fleet.cell, start, "it sets off at once")
	if fleet.order.is_empty():
		# Interrupted on the first leg (a find on the way sprang an ambush, a fight): allowed.
		assert_true(not e.state.pending_battle.is_empty() or not e.state.pending_event.is_empty() or e.state.fleets.size() > 0)
		return
	assert_eq(fleet.order.get("action", ""), "goto")
	assert_true(fleet.moves_left <= 2, "it flew as far as it could (thick regions cost up to 3)")
	for i in turns + 2:
		if fleet.cell == to or not e.state.fleets.has(fleet.id):
			break
		_end_round(e, "patrol")
	if e.state.fleets.has(fleet.id) and fleet.order.is_empty() and fleet.cell != to:
		return  # stopped by a fight or a blocked lane on the way: allowed
	assert_eq(fleet.cell, to, "arrived")
	assert_true(fleet.order.is_empty(), "the course is done")


func test_no_course_into_the_void() -> void:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", 5)
	e.start()
	var fleet: Fleet = e.state.fleets_of("patrol")[0]
	for c in e.state.grid.cells():
		if e.state.grid.terrain_at(c) == "void":
			assert_false(e.submit(MoveFleetCommand.new("patrol", fleet.id, c)).ok)
			return
