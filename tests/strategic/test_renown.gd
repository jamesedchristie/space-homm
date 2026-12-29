extends TestCase
## Renown (RenownRules), legacy cards and the horizon strip's list (HorizonRules).

const ME := "patrol"


func _engine(seed_value := 3) -> GalaxyEngine:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", seed_value)
	e.start()
	return e


func _reload(e: GalaxyEngine) -> GalaxyEngine:
	return GalaxySave.from_dict(e.data, bytes_to_var(var_to_bytes(GalaxySave.to_dict(e, "new_game"))))["engine"]


func _offer(e: GalaxyEngine, cards: Array) -> void:
	RenownRules.of(e, ME)["offers"] = [cards]


func test_deeds_raise_the_level_and_offer_three_cards() -> void:
	var e := _engine()
	RenownRules.earn(e, ME, RenownRules.needed(e, 0) - 1 - int(RenownRules.of(e, ME)["points"]))
	assert_eq(int(RenownRules.of(e, ME)["level"]), 0)
	assert_true(RenownRules.offer(e, ME).is_empty(), "nothing to choose yet")
	RenownRules.earn(e, ME, 1, "colony_founded")
	assert_eq(int(RenownRules.of(e, ME)["level"]), 1)
	assert_eq(int(RenownRules.of(e, ME)["points"]), 0)
	var three := RenownRules.offer(e, ME)
	assert_eq(three.size(), 3)
	assert_true(three[0] != three[1] and three[1] != three[2] and three[0] != three[2], "three different cards")
	assert_true(RenownRules.needed(e, 5) > RenownRules.needed(e, 1), "later levels take more")


func test_events_are_witnessed() -> void:
	var e := _engine()
	var before := int(RenownRules.of(e, ME)["points"])
	e.emit({"type": GalaxyEvents.TECH_RESEARCHED, "faction": ME, "tech": "hydroponics"})
	assert_eq(int(RenownRules.of(e, ME)["points"]) - before, int(e.data.renown["deeds"]["tech_researched"]["points"]))
	assert_eq(int(RenownRules.of(e, ME)["deeds"]["tech_researched"]), 1)


func test_loading_a_save_does_not_reroll_the_cards() -> void:
	var e := _engine()
	RenownRules.earn(e, ME, RenownRules.needed(e, 0) - int(RenownRules.of(e, ME)["points"]) - 1)
	var copy := _reload(e)
	RenownRules.earn(e, ME, 1)
	e.state.rng.randi()
	RenownRules.earn(copy, ME, 1)
	assert_eq(RenownRules.offer(copy, ME), RenownRules.offer(e, ME))
	assert_eq(_reload(e).state.renown, e.state.renown)


func test_a_lasting_card_pays_for_good() -> void:
	var e := _engine()
	var home := e.state.home_planet(ME)
	var before := float(EmpireRules.planet_yields(e, home).get("credits", 0))
	_offer(e, ["open_ledgers", "fixers", "honeycomb"])
	assert_false(e.submit(ChooseLegacyCommand.new(ME, "eureka")).ok, "not on offer")
	assert_true(e.submit(ChooseLegacyCommand.new(ME, "open_ledgers")).ok)
	assert_true(RenownRules.offer(e, ME).is_empty())
	assert_near(float(EmpireRules.planet_yields(e, home).get("credits", 0)), before * 1.1, 0.6)
	var rooms := ModuleRules.room(e, home)
	_offer(e, ["honeycomb"])
	e.submit(ChooseLegacyCommand.new(ME, "honeycomb"))
	assert_eq(ModuleRules.room(e, home), rooms + 1)
	assert_false(RenownRules.available(e, ME, "honeycomb"), "one time only")


func test_eureka_finishes_the_research() -> void:
	var e := _engine()
	e.submit(SetResearchCommand.new(ME, ResearchRules.available(e, ME)[0]))
	var tech: String = e.state.research[ME]["current"]
	assert_false(tech.is_empty())
	_offer(e, ["eureka"])
	e.submit(ChooseLegacyCommand.new(ME, "eureka"))
	assert_true(ResearchRules.is_done(e, ME))


func test_every_card_can_be_taken() -> void:
	var e := _engine()
	for id: String in e.data.renown["legacies"]:
		assert_false("{" in RenownRules.text(e, id, 4), "%s: every number filled in" % id)
		_offer(e, [id])
		var r := e.submit(ChooseLegacyCommand.new(ME, id))
		assert_true(r.ok, "%s: %s" % [id, r.error])
		var card: Dictionary = e.data.renown["legacies"][id]
		if card.has("now"):
			var chosen: Dictionary = r.events.filter(func(ev: Dictionary) -> bool: return ev["type"] == GalaxyEvents.LEGACY_CHOSEN)[0]
			assert_eq((chosen["lines"] as Array).size(), (card["now"] as Array).size(), "%s says what it brought" % id)


func test_ai_answers_its_offers_first() -> void:
	var e := _engine()
	_offer(e, ["windfall", "open_archives", "far_sight"])
	var cmd := GalaxyAI.new().decide(e)
	assert_true(cmd is ChooseLegacyCommand)
	assert_eq((cmd as ChooseLegacyCommand).legacy_id, "open_archives")


func test_horizon_lists_what_is_coming_soonest_first() -> void:
	var e := _engine()
	var home := e.state.home_planet(ME)
	e.submit(SetResearchCommand.new(ME, ResearchRules.available(e, ME)[0]))
	home.queue = {"kind": "unit", "item": "frigate", "body": "", "progress": 1, "turns": 3}
	var list := HorizonRules.upcoming(e, ME, 99)
	var kinds := {}
	var last := 0
	for entry in list:
		kinds[entry["kind"]] = entry
		assert_true(int(entry["turns"]) >= last, "in order")
		last = int(entry["turns"])
	assert_eq(int(kinds["unit"]["turns"]), 2)
	assert_true(kinds.has("tech") and kinds.has("pop"), "research and people")
	assert_true(HorizonRules.upcoming(e, ME, 1).all(func(x: Dictionary) -> bool: return int(x["turns"]) == 1))


func test_many_colonies_cost_credits_to_run() -> void:
	var e := _engine()
	assert_eq(EmpireRules.administration(e, ME), 0)
	var home := e.state.home_planet(ME)
	for i in int(e.data.economy["administration"]["free"]) + 3:
		var b: Dictionary = home.bodies[0].duplicate(true)
		b["id"] = "extra%d" % i
		home.bodies.append(b)
	assert_true(EmpireRules.administration(e, ME) > 0)
