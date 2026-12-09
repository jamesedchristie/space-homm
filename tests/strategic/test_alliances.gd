extends TestCase
## AI temperaments, alliances (defensive pacts) and joint victories (DiplomacyRules).


func _game(seed_value: int = 5) -> GalaxyEngine:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", seed_value)
	e.start()
	return e


## Patrol (the player) and the Vel'tari, trading and fond of each other.
func _friends(e: GalaxyEngine) -> void:
	var s := e.state
	s.trade_pacts[GalaxyState.relation_key("patrol", "veltari")] = s.turn_number
	s.opinions.get_or_add("veltari", {})["patrol"] = 90
	s.opinions.get_or_add("patrol", {})["veltari"] = 90


func test_ai_powers_roll_a_temperament_per_game() -> void:
	var seen := {}
	for seed_value in range(1, 13):
		var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", seed_value)
		assert_eq(DiplomacyRules.temperament(e.state, "patrol"), "", "the player has none")
		for id in ["veltari", "kesh"]:
			var t := DiplomacyRules.temperament(e.state, id)
			assert_true(DiplomacyRules.TEMPERAMENTS.has(t), "%s rolled %s" % [id, t])
			seen[t] = true
		assert_eq(DiplomacyRules.temperament(e.state, "traders"), "", "minor powers have none")
		var again := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", seed_value)
		assert_eq(DiplomacyRules.temperament(again.state, "kesh"), DiplomacyRules.temperament(e.state, "kesh"), "seeded")
	assert_eq(seen.size(), DiplomacyRules.TEMPERAMENTS.size(), "every temperament turns up over a dozen games")


func test_an_alliance_needs_trade_and_trust() -> void:
	var e := _game()
	var s := e.state
	assert_ne(DiplomacyRules.alliance_refusal(e, "veltari", "patrol"), "", "strangers don't ally")
	s.trade_pacts[GalaxyState.relation_key("patrol", "veltari")] = s.turn_number
	DiplomacyRules.change_opinion(s, "veltari", "patrol", -100)
	assert_true("trust" in DiplomacyRules.alliance_refusal(e, "veltari", "patrol"))
	_friends(e)
	var r := e.submit(DiplomacyCommand.new("patrol", "veltari", "propose_alliance"))
	assert_true(r.ok, r.error)
	assert_true(DiplomacyRules.allied(s, "patrol", "veltari"))
	assert_eq(DiplomacyRules.allies_of(s, "veltari"), ["patrol"] as Array[String])
	assert_false(e.validate(DiplomacyCommand.new("patrol", "veltari", "declare_war")).is_empty(), "no war on an ally")
	assert_true(e.submit(DiplomacyCommand.new("patrol", "veltari", "break_alliance")).ok)
	assert_false(DiplomacyRules.allied(s, "patrol", "veltari"))


func test_war_on_an_ally_is_war_on_both() -> void:
	var e := _game()
	var s := e.state
	_friends(e)
	assert_true(e.submit(DiplomacyCommand.new("patrol", "veltari", "propose_alliance")).ok)
	assert_false(s.at_war("veltari", "kesh"))
	# The Kesh attack the Patrol: the Vel'tari join in.
	DiplomacyRules.change_opinion(s, "kesh", "patrol", -100)
	e._do_diplomacy(DiplomacyCommand.new("kesh", "patrol", "declare_war"))
	assert_true(s.at_war("kesh", "patrol"))
	assert_true(s.at_war("veltari", "kesh"), "the ally honours the pact")
	assert_true(DiplomacyRules.allied(s, "patrol", "veltari"), "war doesn't break the alliance")
	assert_true(DiplomacyRules.bloc_strength(e, "patrol") > DiplomacyRules.military_strength(e, "patrol"))


func test_long_standing_allies_share_a_victory() -> void:
	var e := _game()
	var s := e.state
	_friends(e)
	assert_true(e.submit(DiplomacyCommand.new("patrol", "veltari", "propose_alliance")).ok)
	assert_eq(DiplomacyRules.victory_partners(s, "veltari"), [] as Array[String], "too new to share")
	s.alliances[GalaxyState.relation_key("patrol", "veltari")] = s.turn_number - DiplomacyRules.JOINT_VICTORY_TURNS
	e._finish("veltari", "science")
	assert_eq(s.winner, "veltari")
	assert_eq(s.co_winners, ["patrol"])


func test_the_last_allies_standing_win_together() -> void:
	var e := _game()
	var s := e.state
	_friends(e)
	assert_true(e.submit(DiplomacyCommand.new("patrol", "veltari", "propose_alliance")).ok)
	s.eliminated.append("kesh")
	e._check_eliminations()
	assert_false(s.is_over, "a young alliance doesn't win yet")
	s.alliances[GalaxyState.relation_key("patrol", "veltari")] = s.turn_number - DiplomacyRules.JOINT_VICTORY_TURNS
	e._check_eliminations()
	assert_true(s.is_over)
	assert_eq(s.victory_reason, "alliance")
	assert_eq(([s.winner] + s.co_winners).size(), 2)
	assert_true("patrol" in [s.winner] + s.co_winners)


func test_alliances_survive_a_save() -> void:
	var e := _game()
	_friends(e)
	assert_true(e.submit(DiplomacyCommand.new("patrol", "veltari", "propose_alliance")).ok)
	var e2: GalaxyEngine = GalaxySave.from_dict(DataRegistry.get_default(), GalaxySave.to_dict(e, "new_game"))["engine"]
	assert_true(DiplomacyRules.allied(e2.state, "veltari", "patrol"))
	assert_eq(DiplomacyRules.temperament(e2.state, "kesh"), DiplomacyRules.temperament(e.state, "kesh"))


func test_no_peace_for_a_rival_about_to_ascend() -> void:
	var e := _game()
	var s := e.state
	s.set_relation("kesh", "veltari", "war")
	s.turn_number += DiplomacyRules.MIN_WAR_TURNS + 1
	DiplomacyRules.change_opinion(s, "kesh", "veltari", 100)
	assert_eq(DiplomacyRules.peace_refusal(e, "kesh", "veltari"), "", "a friend gets peace")
	var mp: Dictionary = e.data.megaprojects[VictoryRules.science_megaproject(e)]
	for t in VictoryRules.tech_path(e, mp.get("requires_tech", "")):
		s.research["veltari"]["known"].append(t)
	assert_true(VictoryRules.science_progress(e, "veltari") >= DiplomacyRules.SCIENCE_ALARM)
	assert_true("Ascension" in DiplomacyRules.peace_refusal(e, "kesh", "veltari"))
