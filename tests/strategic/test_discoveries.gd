extends TestCase
## Exploration finds with surprises: ambushes and decisions.


func _engine() -> GalaxyEngine:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "solar_age", 2)
	e.start()
	return e


func _claim(e: GalaxyEngine, kind: String, outcome: int) -> Fleet:
	var fleet: Fleet = null
	for f: Fleet in e.state.fleets_of("patrol"):
		if not f.is_civilian_only(e.data):
			fleet = f
	var def: Dictionary = e.data.discoveries[kind]
	# Force the outcome: make it the only one.
	var saved: Array = def["outcomes"]
	def["outcomes"] = [saved[outcome]]
	var find := {"id": "test_find", "kind": kind, "cell": fleet.cell}
	e.state.discoveries["test_find"] = find
	e._claim_discovery(fleet, find)
	def["outcomes"] = saved
	return fleet


func test_solar_age_has_plenty_to_find() -> void:
	var e := _engine()
	assert_true(e.state.discoveries.size() >= 7, "found %d" % e.state.discoveries.size())


func test_an_ambush_spawns_hostiles_beside_the_fleet() -> void:
	var e := _engine()
	var before := e.state.fleets.size()
	var fleet := _claim(e, "distress_beacon", 2)
	assert_eq(e.state.fleets.size(), before + 1, "raiders appear")
	var near := false
	for f: Fleet in e.state.fleets.values():
		if f.owner != "patrol" and e.state.grid.distance(f.cell, fleet.cell) <= 2:
			near = true
	assert_true(near, "right beside the fleet")


func test_a_find_can_ask_for_a_decision() -> void:
	var e := _engine()
	_claim(e, "ancient_satellite", 0)
	assert_eq(e.state.pending_event.get("event", ""), "ancient_satellite")
	var r := e.submit(ResolveEventCommand.new("patrol", 1))  # strip it for parts
	assert_true(r.ok, r.error)
	assert_true(e.state.pending_event.is_empty())


func test_discovery_events_are_never_rolled() -> void:
	var e := _engine()
	e.state.turn_number = 50
	assert_false("egg_cluster" in EventRules.eligible(e, "patrol"))
