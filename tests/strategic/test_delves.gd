extends TestCase
## Delves (DelveRules): doors, odds, the haul, relics.

const ME := "patrol"


func _engine(seed_value := 3) -> GalaxyEngine:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", seed_value)
	e.start()
	return e


func _reload(e: GalaxyEngine) -> GalaxyEngine:
	return GalaxySave.from_dict(e.data, bytes_to_var(var_to_bytes(GalaxySave.to_dict(e, "new_game"))))["engine"]


func _warfleet(e: GalaxyEngine, faction := ME) -> Fleet:
	for f in e.state.fleets_of(faction):
		if not f.is_civilian_only(e.data):
			return f
	return null


## Puts a delve on a free hex beside the fleet and flies in.
func _enter(e: GalaxyEngine, id := "test_delve") -> Fleet:
	var fleet := _warfleet(e)
	for c in e.state.grid.neighbors(fleet.cell):
		if e.state.grid.is_passable(c) and e.state.fleet_at(c) == null and e.state.planet_at(c) == null and e.state.discovery_at(c).is_empty():
			e.state.discoveries[id] = {"id": id, "kind": "delve_hollow_moon", "cell": c}
			var r := e.submit(MoveFleetCommand.new(ME, fleet.id, c))
			assert_true(r.ok, r.error)
			return fleet
	assert_true(false, "no free hex beside the fleet")
	return fleet


func _go(e: GalaxyEngine, door: int) -> CommandResult:
	return e.submit(DelveCommand.new(ME, door))


## Makes every door on offer safe (or deadly).
func _rig(e: GalaxyEngine, risk: float) -> void:
	for door: Dictionary in e.state.pending_delve["doors"]:
		door["risk"] = risk


func test_every_system_has_one() -> void:
	var e := _engine()
	var found := {}
	for d: Dictionary in e.state.discoveries.values():
		if DelveRules.is_delve(e, d):
			found[e.system_at(d["cell"])] = true
	assert_eq(found.size(), e.systems().size())


func test_a_warfleet_goes_in_and_everything_else_waits() -> void:
	var e := _engine()
	_enter(e)
	assert_true(e.has_pending_delve())
	var doors: Array = e.state.pending_delve["doors"]
	assert_eq(doors.size(), 2)
	assert_true(float(doors[1]["risk"]) > float(doors[0]["risk"]), "the bold door is the riskier one")
	assert_true(doors[0]["theme"] != doors[1]["theme"])
	assert_false(e.submit(EndFactionTurnCommand.new(ME)).ok, "decide first")
	assert_false(_go(e, 2).ok, "there is no third door")
	assert_false(e.submit(DelveCommand.new("kesh", 0)).ok, "not their fleet")


func test_civilians_do_not_go_in() -> void:
	var e := _engine()
	var fleet: Fleet = null
	for f in e.state.fleets_of(ME):
		if f.is_civilian_only(e.data):
			fleet = f
	assert_true(fleet != null)
	e._claim_discovery(fleet, {"id": "x", "kind": "delve_hollow_moon", "cell": fleet.cell})
	assert_false(e.has_pending_delve())


func test_not_today_leaves_it_for_another_day() -> void:
	var e := _engine()
	_enter(e)
	assert_true(_go(e, DelveRules.LEAVE).ok)
	assert_false(e.has_pending_delve())
	assert_true(e.state.discoveries.has("test_delve"), "still there")


func test_the_haul_is_only_yours_once_you_leave() -> void:
	var e := _engine()
	_enter(e)
	e.state.pending_delve["doors"][0]["rewards"] = {"credits": 77}
	_rig(e, 0.0)
	var before := int(e.state.resources[ME]["credits"])
	assert_true(_go(e, 0).ok)
	assert_eq(int(e.state.pending_delve["depth"]), 1)
	assert_eq(int(e.state.resources[ME]["credits"]), before, "carried, not banked")
	assert_true(_go(e, DelveRules.LEAVE).ok)
	assert_eq(int(e.state.resources[ME]["credits"]), before + 77)
	assert_false(e.state.discoveries.has("test_delve"), "and it is closed")


func test_a_bad_door_loses_it_all() -> void:
	var e := _engine()
	var fleet := _enter(e)
	e.state.pending_delve["doors"][0]["rewards"] = {"credits": 77}
	_rig(e, 0.0)
	_go(e, 0)
	_rig(e, 1.0)
	var before := int(e.state.resources[ME]["credits"])
	var hull := fleet.hull_ratio(e.data)
	var r := _go(e, 1)
	assert_true(r.ok)
	assert_false(e.has_pending_delve())
	assert_eq(int(e.state.resources[ME]["credits"]), before)
	assert_true(fleet.hull_ratio(e.data) < hull, "the ships are hurt")
	assert_true(fleet.hull_ratio(e.data) > 0.0, "but not lost")
	var ended := r.events.filter(func(x: Dictionary) -> bool: return x["type"] == GalaxyEvents.DELVE_ENDED)
	assert_eq(ended[0]["outcome"], "lost")


func test_the_last_door_holds_a_relic_that_lasts() -> void:
	var e := _engine()
	_enter(e)
	for i in int(e.data.delves["chambers"]):
		_rig(e, 0.0)
		assert_true(_go(e, 0).ok)
	var doors: Array = e.state.pending_delve["doors"]
	assert_eq(doors.size(), 1)
	doors[0]["relic"] = "golden_abacus"
	_rig(e, 0.0)
	var points := int(RenownRules.of(e, ME)["level"]) * 1000 + int(RenownRules.of(e, ME)["points"])
	assert_true(_go(e, 0).ok)
	assert_eq(e.state.relics[ME], ["golden_abacus"])
	assert_true(DelveRules.effects(e, ME)[0] in EmpireRules.tech_effects(e, ME, "yield"))
	assert_false("golden_abacus" in DelveRules.free_relics(e), "one of a kind")
	assert_true(int(RenownRules.of(e, ME)["level"]) * 1000 + int(RenownRules.of(e, ME)["points"]) > points)
	assert_eq(_reload(e).state.relics, e.state.relics)


func test_loading_a_save_changes_nothing() -> void:
	var e := _engine()
	_enter(e)
	var copy := _reload(e)
	assert_eq(copy.state.pending_delve, e.state.pending_delve)
	e.state.rng.randi()
	var a := _go(e, 1)
	var b := _go(copy, 1)
	assert_eq(a.events.filter(func(x: Dictionary) -> bool: return x["type"] == GalaxyEvents.DELVE_STEP),
			b.events.filter(func(x: Dictionary) -> bool: return x["type"] == GalaxyEvents.DELVE_STEP))
	assert_eq(copy.state.pending_delve, e.state.pending_delve)


func test_the_old_key_makes_doors_safer() -> void:
	var e := _engine()
	_enter(e)
	e.state.pending_delve["depth"] = 2
	var before: Array = DelveRules._doors(e)
	e.state.relics[ME] = ["old_key"]
	var after: Array = DelveRules._doors(e)
	assert_near(float(before[1]["risk"]) - float(after[1]["risk"]), 0.1, 0.001)


func test_the_ai_weighs_the_odds() -> void:
	var e := _engine()
	_enter(e)
	var d := e.state.pending_delve
	assert_true(DelveRules.ai_choice(e) != DelveRules.LEAVE, "it always tries the first door")
	d["depth"] = 2
	d["haul"] = [{"theme": "cargo", "name": "x", "rewards": {"alloys": 500}, "worth": 500}]
	_rig(e, 0.6)
	assert_eq(DelveRules.ai_choice(e), DelveRules.LEAVE)
	_rig(e, 0.02)
	assert_true(DelveRules.ai_choice(e) != DelveRules.LEAVE)
