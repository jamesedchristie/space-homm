extends TestCase
## Border disputes between crowded powers (BorderRules): friction, claims, answers and limited wars.

const RIVAL := "kesh"
const PLAYER := "patrol"


## Turn 100 of a sector with every world taken. The rival and the player share one neutral system
## ("border"): the rival holds most of it, the player three worlds. Everyone has met, at peace.
func _crowded_game(temperament: String = "pragmatic", opinion: int = 0) -> Dictionary:
	var e := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", 3)
	e.start()
	var s := e.state
	s.turn_number = 100
	s.faction(RIVAL)["temperament"] = temperament
	var homes := {}
	for sys in e.systems():
		if sys.has("home"):
			homes[sys["id"]] = sys["home"]
	for f in s.factions:
		if f.get("role", "major") == "major":
			for g in s.factions:
				if g != f and g.get("role", "major") == "major":
					s.met[GalaxyState.relation_key(f["id"], g["id"])] = 5
					s.set_relation(f["id"], g["id"], "peace")
					s.relation(f["id"], g["id"])["since"] = 10
	var border := ""
	for sys in e.systems():
		if not homes.has(sys["id"]) and s.planets.values().filter(func(p: Planet) -> bool: return p.system_id == sys["id"] and p.owner.is_empty()).size() >= 6:
			border = sys["id"]
			break
	var given := 0
	for p: Planet in s.planets.values():
		if not p.owner.is_empty():
			continue
		p.owner = homes.get(p.system_id, "veltari")
		if p.system_id == border:
			given += 1
			p.owner = PLAYER if given <= 3 else RIVAL
	for f in s.factions:
		s.known_systems[f["id"]] = {}
		for sys in e.systems():
			s.known_systems[f["id"]][sys["id"]] = true
	s.opinions = {RIVAL: {PLAYER: opinion, "veltari": 100}, PLAYER: {RIVAL: opinion}, "veltari": {}}
	s.alliances[GalaxyState.relation_key(RIVAL, "veltari")] = 90  # (so the rival has no other quarrels)
	_arm(e, "veltari", 1.0)
	_arm(e, PLAYER, 1.0)
	_arm(e, RIVAL, 1.0)
	return {"e": e, "border": border}


## Gives a power fleets of `times` a fixed strength (its first warfleet gets all of it).
func _arm(e: GalaxyEngine, faction: String, times: float) -> void:
	var fleets := e.state.fleets_of(faction).filter(func(f: Fleet) -> bool: return not f.is_civilian_only(e.data))
	var fleet: Fleet = fleets[0]
	for f: Fleet in fleets.slice(1):
		e.state.fleets.erase(f.id)
	var ship: Dictionary = fleet.ships[0]
	fleet.ships.clear()
	while DiplomacyRules.military_strength(e, faction) < 3000.0 * times:
		var copy := ship.duplicate(true)
		copy["uid"] = e.state.make_uid("ship")
		fleet.ships.append(copy)


func _as(e: GalaxyEngine, faction_id: String) -> void:
	for i in e.state.factions.size():
		if e.state.factions[i]["id"] == faction_id:
			e.state.current_faction_index = i
	e.state.pending_event = {}


func _do(e: GalaxyEngine, from: String, to: String, action: String, system: String = "") -> CommandResult:
	_as(e, from)
	return e.submit(DiplomacyCommand.new(from, to, action, system))


func _action(e: GalaxyEngine, faction_id: String) -> String:
	var cmd: GalaxyCommand = GalaxyAI.new()._diplomacy(e, faction_id)
	return "%s %s" % [cmd.action, cmd.target] if cmd is DiplomacyCommand else ""


func test_powers_are_crowded_only_when_the_free_worlds_run_out() -> void:
	var fresh := GalaxyEngine.from_campaign(DataRegistry.get_default(), "new_game", 3)
	fresh.start()
	assert_false(BorderRules.crowded(fresh, RIVAL), "plenty of room at the start")
	assert_eq(BorderRules.friction(fresh, RIVAL, PLAYER), 0)
	var g := _crowded_game()
	assert_true(BorderRules.crowded(g["e"], RIVAL))
	assert_eq(BorderRules.shared_systems(g["e"], RIVAL, PLAYER), [g["border"]] as Array[String])
	assert_eq(BorderRules.friction(g["e"], RIVAL, PLAYER), BorderRules.FRICTION)


func test_sharing_a_system_sours_a_crowded_neighbour_instead_of_building_trust() -> void:
	var g := _crowded_game("pragmatic", 20)
	var e: GalaxyEngine = g["e"]
	_as(e, RIVAL)
	e._run_economy(RIVAL)
	assert_eq(e.state.opinion(RIVAL, PLAYER), 18)
	for p in BorderRules.worlds_in(e, PLAYER, g["border"]):
		p.owner = RIVAL
	e._run_economy(RIVAL)
	assert_eq(e.state.opinion(RIVAL, PLAYER), 19, "nothing shared: trust grows again")


func test_a_crowded_rival_claims_the_shared_system() -> void:
	var g := _crowded_game()
	var e: GalaxyEngine = g["e"]
	_arm(e, RIVAL, 1.4)
	assert_eq(BorderRules.wanted_system(e, RIVAL, PLAYER), g["border"])
	assert_eq(_action(e, RIVAL), "claim_border " + PLAYER)
	assert_true(_do(e, RIVAL, PLAYER, "claim_border").ok)
	var c := BorderRules.claim(e.state, RIVAL, PLAYER)
	assert_eq(c["status"], "pending", "a player answers for themselves")
	assert_eq(c["system"], g["border"])
	assert_true(int(c["tribute"]) >= BorderRules.TRIBUTE_MIN)
	assert_false(_do(e, RIVAL, PLAYER, "claim_border").ok, "one claim at a time")


func test_friends_allies_the_weak_and_those_with_room_make_no_claims() -> void:
	var g := _crowded_game()
	var e: GalaxyEngine = g["e"]
	_arm(e, RIVAL, 1.4)
	assert_true(BorderRules.wants_to_claim(e, RIVAL, PLAYER))
	e.state.opinions[RIVAL][PLAYER] = 50
	assert_false(BorderRules.wants_to_claim(e, RIVAL, PLAYER), "too fond of you")
	e.state.opinions[RIVAL][PLAYER] = 0
	_arm(e, RIVAL, 0.6)
	assert_false(BorderRules.wants_to_claim(e, RIVAL, PLAYER), "too weak")
	_arm(e, RIVAL, 1.4)
	e.state.alliances[GalaxyState.relation_key(RIVAL, PLAYER)] = 50
	assert_false(BorderRules.wants_to_claim(e, RIVAL, PLAYER), "allied")
	e.state.alliances.clear()
	e.state.set_relation(PLAYER, "veltari", "war")
	assert_false(BorderRules.wants_to_claim(e, RIVAL, PLAYER), "nobody piles on")
	e.state.set_relation(PLAYER, "veltari", "peace")
	for p: Planet in e.state.planets_of("veltari").slice(3):
		p.owner = ""
	assert_false(BorderRules.wants_to_claim(e, RIVAL, PLAYER), "room to settle elsewhere")


func test_your_home_system_is_never_claimed() -> void:
	var g := _crowded_game()
	var e: GalaxyEngine = g["e"]
	var home: String = e.systems().filter(func(sys: Dictionary) -> bool: return sys.get("home", "") == PLAYER)[0]["id"]
	for p in BorderRules.worlds_in(e, PLAYER, home).slice(1):
		p.owner = RIVAL
	assert_eq(BorderRules.wanted_system(e, RIVAL, PLAYER), g["border"])
	for p in BorderRules.worlds_in(e, PLAYER, g["border"]):
		p.owner = RIVAL
	assert_eq(BorderRules.wanted_system(e, RIVAL, PLAYER), "")


func test_handing_the_system_over() -> void:
	var g := _crowded_game()
	var e: GalaxyEngine = g["e"]
	var worlds := BorderRules.worlds_in(e, PLAYER, g["border"])
	worlds[0].civilians.append({"uid": "worker", "unit": "constructor", "name": "Digger", "hull": 10, "owner": PLAYER,
			"loc": worlds[0].bodies[0]["id"], "job": {}})
	worlds[1].queue = {"kind": "unit", "item": "scout"}
	_do(e, RIVAL, PLAYER, "claim_border")
	assert_true(_do(e, PLAYER, RIVAL, "cede_border").ok)
	for p in worlds:
		assert_eq(p.owner, RIVAL)
	assert_true(worlds[1].queue.is_empty())
	assert_true(worlds[0].civilians.is_empty())
	assert_true(e.state.home_planet(PLAYER).civilians.any(func(c: Dictionary) -> bool: return c["uid"] == "worker"), "your ship came home")
	assert_true(e.state.opinion(RIVAL, PLAYER) > 0, "they are pleased")
	assert_false(BorderRules.wants_to_claim(e, RIVAL, PLAYER), "and leave you alone for a while")


func test_paying_and_refusing() -> void:
	var g := _crowded_game()
	var e: GalaxyEngine = g["e"]
	_arm(e, RIVAL, 1.4)
	_do(e, RIVAL, PLAYER, "claim_border")
	var c := BorderRules.claim(e.state, RIVAL, PLAYER)
	e.state.resources[PLAYER]["credits"] = int(c["tribute"]) - 1
	assert_false(_do(e, PLAYER, RIVAL, "pay_border").ok, "can't afford it")
	assert_true(_do(e, PLAYER, RIVAL, "refuse_border").ok)
	assert_eq(_action(e, RIVAL), "", "they think it over")
	e.state.turn_number += BorderRules.GRACE
	assert_eq(_action(e, RIVAL), "declare_war " + PLAYER)
	e.state.resources[PLAYER]["credits"] = int(c["tribute"])
	assert_true(_do(e, PLAYER, RIVAL, "pay_border").ok, "you can still pay after refusing")
	assert_eq(int(e.state.resources[PLAYER]["credits"]), 0)
	assert_eq(_action(e, RIVAL), "")


func test_no_answer_counts_as_a_refusal_and_old_quarrels_lapse() -> void:
	var g := _crowded_game()
	var e: GalaxyEngine = g["e"]
	_do(e, RIVAL, PLAYER, "claim_border")
	var c := BorderRules.claim(e.state, RIVAL, PLAYER)
	e.state.turn_number += BorderRules.ANSWER_TURNS
	BorderRules.update(e, RIVAL)
	assert_eq(c["status"], "refused")
	e.state.turn_number += BorderRules.LAPSE
	BorderRules.update(e, RIVAL)
	assert_eq(c["status"], "lapsed")
	assert_true(BorderRules.claims_on(e.state, PLAYER).is_empty())


func test_ai_powers_answer_by_the_odds() -> void:
	for case: Array in [[1.0, "refused"], [1.6, "paid"], [2.6, "ceded"]]:
		var g := _crowded_game()
		var e: GalaxyEngine = g["e"]
		e.state.faction(PLAYER)["controller"] = "ai"
		e.state.faction(PLAYER)["temperament"] = "pragmatic"
		e.state.resources[PLAYER]["credits"] = 5000
		_arm(e, RIVAL, case[0])
		_do(e, RIVAL, PLAYER, "claim_border")
		assert_eq(BorderRules.claim(e.state, RIVAL, PLAYER)["status"], case[1], "at %s to 1" % case[0])


func test_a_border_war_is_about_the_claimed_system() -> void:
	var g := _crowded_game("peaceful", 0)
	var e: GalaxyEngine = g["e"]
	_arm(e, RIVAL, 1.4)
	_do(e, RIVAL, PLAYER, "claim_border")
	_do(e, PLAYER, RIVAL, "refuse_border")
	_do(e, RIVAL, PLAYER, "declare_war")
	var worlds := BorderRules.worlds_in(e, PLAYER, g["border"])
	assert_true(BorderRules.is_war_goal(e.state, RIVAL, worlds[0]))
	assert_false(BorderRules.is_war_goal(e.state, RIVAL, e.state.planets_of(PLAYER).filter(func(p: Planet) -> bool: return p.system_id != g["border"])[0]))
	e.state.turn_number += 6
	e.state.opinions[RIVAL][PLAYER] = 40
	assert_true(DiplomacyRules.peace_refusal(e, RIVAL, PLAYER).contains(BorderRules.system_name(e, g["border"])), "no peace before they have it")
	assert_false(DiplomacyRules.wants_to_offer_peace(e, RIVAL, PLAYER))
	for p in worlds:
		p.owner = RIVAL
	assert_eq(DiplomacyRules.peace_refusal(e, RIVAL, PLAYER), "", "content once they hold it")
	assert_true(DiplomacyRules.wants_to_offer_peace(e, RIVAL, PLAYER))


func test_a_border_war_ends_by_surrendering_the_system_or_from_weariness() -> void:
	for surrender: bool in [true, false]:
		var g := _crowded_game()
		var e: GalaxyEngine = g["e"]
		_arm(e, RIVAL, 1.4)
		_do(e, RIVAL, PLAYER, "claim_border")
		_do(e, PLAYER, RIVAL, "refuse_border")
		_do(e, RIVAL, PLAYER, "declare_war")
		if surrender:
			assert_true(_do(e, PLAYER, RIVAL, "cede_border").ok)
		else:
			e.state.turn_number += BorderRules.WEARY_TURNS
			assert_true(_do(e, PLAYER, RIVAL, "propose_peace").ok)
		assert_false(e.state.at_war(PLAYER, RIVAL))
		assert_true(BorderRules.live_claim(e.state, RIVAL, PLAYER).is_empty())
		assert_true(e.state.opinion(RIVAL, PLAYER) > int(DiplomacyRules.temper(e.state, RIVAL, "hate_opinion", 0)))
		e.state.opinions[RIVAL][PLAYER] = -100
		_arm(e, RIVAL, 3.0)
		assert_eq(_action(e, RIVAL), "", "a truce holds even between enemies")
		e.state.turn_number += BorderRules.TRUCE
		assert_eq(_action(e, RIVAL), "declare_war " + PLAYER)


func test_claims_survive_a_save() -> void:
	var g := _crowded_game()
	var e: GalaxyEngine = g["e"]
	_do(e, RIVAL, PLAYER, "claim_border")
	var back: GalaxyEngine = GalaxySave.from_dict(e.data, GalaxySave.to_dict(e, "new_game"))["engine"]
	assert_eq(BorderRules.claim(back.state, RIVAL, PLAYER)["system"], g["border"])
	assert_eq(BorderRules.wanted_system(back, RIVAL, PLAYER), g["border"], "homes are still known")
	assert_true(_do(back, PLAYER, RIVAL, "cede_border").ok)
	assert_true(BorderRules.worlds_in(back, PLAYER, g["border"]).is_empty())


func test_an_empire_without_a_shipyard_can_build_one_on_a_full_colony() -> void:
	var g := _crowded_game()
	var e: GalaxyEngine = g["e"]
	var home: Planet = e.state.planets_of(RIVAL).filter(func(p: Planet) -> bool: return p.has_colony())[0]
	var b: Dictionary = home.colonies()[0]
	b["buildings"].erase("shipyard")
	var spare: Array = e.data.buildings.keys().filter(func(id: String) -> bool:
		var def: Dictionary = e.data.buildings[id]
		return def.get("needs", "") == "colony" and not def.get("shipyard", false) and not EmpireRules.is_orbital(e, id) and id not in b["buildings"])
	while EmpireRules.main_buildings(e, b).size() - 1 < EmpireRules.colony_slots(e, b, RIVAL):
		b["buildings"].append(spare.pop_back())
	assert_eq(EmpireRules.body_build_error(e, b, spare[0], RIVAL), "No free colony slots")
	assert_true(EmpireRules.lacks_shipyard(e, RIVAL))
	assert_eq(EmpireRules.body_build_error(e, b, "shipyard", RIVAL), "")
	e.state.resources[RIVAL] = {"credits": 5000, "alloys": 5000}
	home.queue = {}
	assert_eq(GalaxyAI.new().choose_build(e, home).get("id", ""), "shipyard", "and the AI does so before anything else")
	home.queue = {"kind": "building", "item": "shipyard"}
	assert_false(EmpireRules.lacks_shipyard(e, RIVAL), "one is enough")


# --- The player's own claims ----------------------------------------------------

func test_the_player_claims_a_system_and_the_rival_answers_by_the_odds() -> void:
	for case: Array in [[1.0, "refused"], [1.6, "paid"], [2.6, "ceded"]]:
		var g := _crowded_game()
		var e: GalaxyEngine = g["e"]
		for p in BorderRules.worlds_in(e, RIVAL, g["border"]).slice(2):
			p.owner = PLAYER
		e.state.alliances.clear()  # (on its own)
		_arm(e, PLAYER, case[0])
		e.state.resources[RIVAL]["credits"] = 5000
		var before := int(e.state.resources[PLAYER]["credits"])
		var result := _do(e, PLAYER, RIVAL, "claim_border", g["border"])
		assert_true(result.ok, result.error)
		var c := BorderRules.claim(e.state, PLAYER, RIVAL)
		assert_eq(c["status"], case[1], "at %s to 1" % case[0])
		assert_eq(BorderRules.worlds_in(e, RIVAL, g["border"]).is_empty(), case[1] == "ceded")
		if case[1] == "paid":
			assert_eq(int(e.state.resources[PLAYER]["credits"]) - before, int(c["tribute"]))
		assert_true(e.state.opinion(RIVAL, PLAYER) < 0, "nobody likes being asked")


func test_what_the_player_cannot_claim() -> void:
	var g := _crowded_game()
	var e: GalaxyEngine = g["e"]
	var home: String = e.systems().filter(func(sys: Dictionary) -> bool: return sys.get("home", "") == RIVAL)[0]["id"]
	assert_false(BorderRules.claim_error(e, PLAYER, RIVAL, home).is_empty(), "not their home")
	for p in BorderRules.worlds_in(e, RIVAL, g["border"]).slice(4):
		p.owner = PLAYER
	assert_eq(BorderRules.claim_error(e, PLAYER, RIVAL, g["border"]), "")
	_do(e, RIVAL, PLAYER, "claim_border")
	assert_true(BorderRules.claim_error(e, PLAYER, RIVAL, g["border"]).contains("settle that first"))
	_do(e, PLAYER, RIVAL, "refuse_border")
	e.state.border_claims.clear()
	_do(e, PLAYER, RIVAL, "claim_border")
	assert_true(BorderRules.claim_error(e, PLAYER, RIVAL).contains("still open"))
	e.state.turn_number += BorderRules.LAPSE
	BorderRules.update(e, PLAYER)
	assert_true(BorderRules.claim_error(e, PLAYER, RIVAL).contains("Too soon"))
	e.state.turn_number += int(BorderRules.COOLDOWN["lapsed"])
	assert_eq(BorderRules.claim_error(e, PLAYER, RIVAL), "")


func test_a_beaten_rival_gives_up_the_system_the_player_fights_for() -> void:
	var g := _crowded_game("hostile")
	var e: GalaxyEngine = g["e"]
	for p in BorderRules.worlds_in(e, RIVAL, g["border"]).slice(2):
		p.owner = PLAYER
	_do(e, PLAYER, RIVAL, "claim_border")
	e.state.alliances.clear()  # (on its own)
	_do(e, PLAYER, RIVAL, "declare_war")
	e.state.turn_number += DiplomacyRules.MIN_WAR_TURNS
	assert_ne(_action(e, RIVAL), "cede_border " + PLAYER, "it fights on while it can")
	_arm(e, PLAYER, 3.0)
	assert_eq(_action(e, RIVAL), "cede_border " + PLAYER)
	assert_true(_do(e, RIVAL, PLAYER, "cede_border").ok)
	assert_false(e.state.at_war(PLAYER, RIVAL))
	assert_true(BorderRules.worlds_in(e, RIVAL, g["border"]).is_empty())
