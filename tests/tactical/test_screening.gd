extends TestCase
## Screening: escorts covering a ship fire point defence at strike craft that attack it.


func _duel(west: Array, east: Array) -> BattleEngine:
	var data := DataRegistry.get_default()
	return BattleEngine.from_scenario(data, RoleRules.duel_scenario(data, west, east), 5)


func _team(e: BattleEngine, team: int, unit: String) -> BattleUnit:
	for u: BattleUnit in e.state.units.values():
		if u.team == team and u.def_id == unit:
			return u
	return null


## Puts the unit right next to the target so it's in range of anything.
func _close_in(e: BattleEngine, u: BattleUnit, near: Vector2i) -> void:
	for c in e.state.grid.cells():
		if e.state.grid.distance(c, near) == 1 and e.state.grid.is_passable(c) and e.state.unit_at(c) == null:
			u.cell = c
			return


func test_escorts_fire_on_strike_craft_attacking_what_they_cover() -> void:
	var e := _duel([{"unit": "bomber", "hull": 70, "count": 4}], [{"unit": "cruiser", "hull": 300}, {"unit": "corvette", "hull": 80, "count": 3}])
	var bomber := _team(e, 0, "bomber")
	var cruiser := _team(e, 1, "cruiser")
	var corvette := _team(e, 1, "corvette")
	_close_in(e, corvette, cruiser.cell)
	_close_in(e, bomber, cruiser.cell)
	var screen := e.screeners(bomber, e.data.abilities["torpedo_run"], cruiser.cell)
	assert_eq(screen.size(), 1, "the corvettes cover the cruiser")
	assert_eq(screen[0], corvette)
	var preview := e.preview_ability(bomber.id, "torpedo_run", cruiser.cell)
	var flak := preview.filter(func(p: Dictionary) -> bool: return p.get("screen", false))
	assert_eq(flak.size(), 1, "the preview shows the flak on the way in")
	assert_true(int(flak[0]["shield_damage"]) + int(flak[0]["hull_damage"]) > 0)
	# Fire for real: the point defence comes first, and only once a round.
	e.state.active_unit_id = bomber.id
	bomber.ap = bomber.stat_i("max_ap")
	var shields := bomber.shields
	var r := e.submit(UseAbilityCommand.new(bomber.id, "torpedo_run", cruiser.cell))
	assert_true(r.ok, r.error)
	var types := r.events.map(func(ev: Dictionary) -> String: return ev["type"])
	var first_use: Dictionary = r.events[types.find(BattleEvents.ABILITY_USED)]
	assert_eq(first_use["unit"], corvette.id, "point defence before the run lands")
	assert_true(first_use.get("screen", false))
	assert_true(bomber.shields < shields or bomber.count < 4)
	assert_true(e.screeners(bomber, e.data.abilities["torpedo_run"], cruiser.cell).is_empty(), "spent for the round")


func test_only_strike_craft_are_screened() -> void:
	var e := _duel([{"unit": "frigate", "hull": 120}], [{"unit": "cruiser", "hull": 300}, {"unit": "corvette", "hull": 80}])
	var frigate := _team(e, 0, "frigate")
	var cruiser := _team(e, 1, "cruiser")
	_close_in(e, _team(e, 1, "corvette"), cruiser.cell)
	assert_true(e.screeners(frigate, e.data.abilities["railgun"], cruiser.cell).is_empty())


func test_out_of_range_escorts_dont_screen() -> void:
	var e := _duel([{"unit": "interceptor", "hull": 60}], [{"unit": "cruiser", "hull": 300}, {"unit": "corvette", "hull": 80}])
	var cruiser := _team(e, 1, "cruiser")
	var corvette := _team(e, 1, "corvette")
	for c in e.state.grid.cells():
		if e.state.grid.distance(c, cruiser.cell) >= 4 and e.state.grid.is_passable(c) and e.state.unit_at(c) == null:
			corvette.cell = c
			break
	assert_true(e.screeners(_team(e, 0, "interceptor"), e.data.abilities["pulse_lasers"], cruiser.cell).is_empty())
