extends TestCase
## Living space: coloured regions whose hexes give yields, wonders of space, worlds hidden until found.

const PLAYER := "patrol"


func _game(seed_value: int = 5) -> GalaxyEngine:
	return GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", seed_value)


func test_every_system_has_its_own_wonder_and_mix() -> void:
	for sd in [3, 5, 8]:
		var e := _game(sd)
		var kinds := {}
		for sys in e.systems():
			var here := e.state.wonders.values().filter(func(w: Dictionary) -> bool: return e.system_at(w["cell"]) == sys["id"])
			assert_eq(here.size(), 1, "one wonder in %s (seed %d)" % [sys["name"], sd])
			var w: Dictionary = here[0]
			kinds[w["kind"]] = true
			assert_eq(e.state.grid.terrain_at(w["cell"]), "landmark")
			assert_false(e.state.grid.is_passable(w["cell"]), "nothing flies through a wonder")
			var styled := 0
			var cells := e.system_cells(sys["id"])
			for c in cells:
				styled += int(e.state.grid.terrain_def(c).has("yields"))
			assert_true(styled > cells.size() / 5, "%s has plenty of regions (%d of %d)" % [sys["name"], styled, cells.size()])
		assert_eq(kinds.size(), e.systems().size(), "all wonders differ")


func test_generation_is_deterministic() -> void:
	var a := _game(11)
	var b := _game(11)
	assert_eq(a.state.wonders, b.state.wonders)
	for c in a.state.grid.cells():
		assert_eq(a.state.grid.terrain_at(c), b.state.grid.terrain_at(c))
	var other := _game(12)
	assert_true(other.state.wonders != a.state.wonders, "another seed, another sky")


func test_colony_works_as_many_hexes_as_it_has_people() -> void:
	var e := _game()
	e.start()
	var home := e.state.home_planet(PLAYER)
	var w := HexRules.worked(e, home)
	assert_eq(w["cells"].size(), mini(home.population(), HexRules.hexes_of(e, home).size()))
	for c: Vector2i in w["cells"]:
		assert_true(e.state.grid.distance(c, home.cell) <= HexRules.reach(e))
	var before := EmpireRules.planet_yields(e, home)
	var next: Dictionary = HexRules.hexes_of(e, home)[home.population()]
	home.bodies[0]["pop"] = home.population() + 1
	var grown := HexRules.worked(e, home)
	assert_eq(grown["cells"].size(), w["cells"].size() + 1, "one more person, one more hex")
	assert_true(next["cell"] in grown["cells"], "the next best hex")
	var after := EmpireRules.planet_yields(e, home)
	var gained := false
	for k: String in after:
		gained = gained or float(after[k]) > float(before.get(k, 0))
	assert_true(gained, "it brings something in")


func test_best_hexes_are_worked_first() -> void:
	var e := _game()
	var home := e.state.home_planet(PLAYER)
	var list := HexRules.hexes_of(e, home)
	for i in range(1, list.size()):
		assert_true(list[i - 1]["value"] >= list[i]["value"] - 0.001)


func test_hexes_go_to_the_nearest_colony() -> void:
	var e := _game()
	var home := e.state.home_planet(PLAYER)
	var near: Planet = null
	for p: Planet in e.state.planets.values():
		if p != home and p.system_id == home.system_id and (near == null \
				or e.state.grid.distance(p.cell, home.cell) < e.state.grid.distance(near.cell, home.cell)):
			near = p
	near.owner = PLAYER
	near.bodies[0]["buildings"] = ["colony"]
	near.bodies[0]["pop"] = 2
	e.hex_cache.clear()
	var by := HexRules.owners(e)
	assert_false(by.has(home.cell))
	assert_false(by.has(near.cell))
	for c: Vector2i in by:
		var other := near if by[c] == home.id else home
		var mine: Planet = e.state.planets[by[c]]
		assert_true(e.state.grid.distance(c, mine.cell) <= e.state.grid.distance(c, other.cell))


## Puts a grown colony of `faction_id` beside the wonder of its home system.
func _settle_wonder(e: GalaxyEngine, faction_id: String) -> Dictionary:
	var home := e.state.home_planet(faction_id)
	for w: Dictionary in e.state.wonders.values():
		if e.system_at(w["cell"]) == home.system_id:
			home.cell = e.state.grid.neighbors(w["cell"]).filter(func(c: Vector2i) -> bool: return e.state.grid.is_passable(c))[0]
			e.hex_cache.clear()
			return w
	return {}


func test_wonder_is_held_by_the_colony_beside_it() -> void:
	var e := _game(5)  # the Maw: +10% research
	var plain := EmpireRules.tech_effects(e, PLAYER, "yield").size()
	assert_true(HexRules.wonders_held(e, PLAYER).is_empty())
	var w := _settle_wonder(e, PLAYER)
	assert_eq(HexRules.wonders_held(e, PLAYER), [w["kind"]])
	assert_eq(HexRules.wonder_holder(e, w).id, e.state.home_planet(PLAYER).id)
	assert_eq(EmpireRules.tech_effects(e, PLAYER, "yield").size(), plain + 1, "its effect reaches the whole empire")


func test_finding_a_wonder_rewards_only_the_first() -> void:
	var e := _game(5)
	e.start()
	var w: Dictionary = e.state.wonders.values()[0]
	var seen := {w["cell"]: true}
	var before: int = e.state.resources[PLAYER]["credits"]
	e._flush()
	e._find_wonders("kesh", seen)
	e._find_wonders(PLAYER, seen)
	e._find_wonders(PLAYER, seen)
	var events := e._flush().filter(func(ev: Dictionary) -> bool: return ev["type"] == GalaxyEvents.WONDER_FOUND)
	assert_eq(events.size(), 2, "once for each power")
	assert_true(events[0]["first"])
	assert_false(events[1]["first"])
	assert_true(events[1]["rewards"].is_empty())
	assert_eq(int(e.state.resources[PLAYER]["credits"]), before)


func test_worlds_are_hidden_until_found() -> void:
	var e := _game()
	e.start()
	var found := 0
	var hidden: Planet = null
	for p: Planet in e.state.planets.values():
		if e.is_found(PLAYER, p):
			found += 1
			assert_true(p.owner == PLAYER or e.explored_cells(PLAYER).has(p.cell))
		elif hidden == null:
			hidden = p
	assert_true(found >= 1)
	assert_true(hidden != null, "some worlds are still out there")
	e.state.explored[PLAYER][hidden.cell] = true
	assert_true(e.is_found(PLAYER, hidden))


func test_wonders_survive_a_save() -> void:
	var e := _game(8)
	e.start()
	var w: Dictionary = e.state.wonders.values()[0]
	e._find_wonders(PLAYER, {w["cell"]: true})
	var back: GalaxyEngine = GalaxySave.from_dict(DataRegistry.get_default(), bytes_to_var(var_to_bytes(GalaxySave.to_dict(e, "new_game"))))["engine"]
	assert_eq(back.state.wonders.size(), e.state.wonders.size())
	var again: Dictionary = back.state.wonders[w["kind"]]
	assert_eq(again["cell"], w["cell"])
	assert_eq(again["first"], PLAYER)
	assert_eq(HexRules.worked(back, back.state.home_planet(PLAYER))["cells"], HexRules.worked(e, e.state.home_planet(PLAYER))["cells"])
