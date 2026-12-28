class_name DiplomacyRules
extends RefCounted
## War and peace between factions, and how AI-run factions answer proposals.
## Opinion (-100..100) is how one faction feels about another; it drops when
## attacked or robbed of planets and rises with gifts and time at peace.
##
## Rules while at peace: fleets can't attack each other or pass through each
## other, and planets can't be captured from each other.

const GIFT_CREDITS := 50
const GIFT_OPINION := 10
const ATTACKED_OPINION := -15
const PLANET_TAKEN_OPINION := -20
const WAR_DECLARED_OPINION := -30
const PEACE_DRIFT := 1
const MIN_WAR_TURNS := 3
## AI accepts peace at this opinion or better...
const PEACE_OPINION := 10
## ...or when it is clearly losing (its strength below this fraction of yours)...
const LOSING_RATIO := 0.7
## ...or when it has been at war this long and is this far ahead of you on score.
const CONTENT_WAR_TURNS := 12
const CONTENT_SCORE_RATIO := 1.4
## An AI offers a player-run faction peace when its fleets are below this fraction of theirs...
const OFFER_LOSING_RATIO := 0.8
## ...or when the war has dragged on this long (and it isn't winning clearly).
const OFFER_WEARY_TURNS := 10
## Offers lapse after this many turns; any offer blocks a new one for OFFER_COOLDOWN turns.
const OFFER_TTL := 4
const OFFER_COOLDOWN := 8
## A rival this close to the Ascension Gate (science progress 0..1) is a threat to everyone else.
const SCIENCE_ALARM := 0.7


## Aid (sector campaigns): an ally asked for help sends its strongest fleet for AID_TURNS turns and
## joins the war against the requester's main enemy, if it likes the requester enough (AID_OPINION, or a
## trade agreement) and isn't hopelessly outmatched.
const AID_OPINION := 25
const AID_TURNS := 15
const AID_COST_OPINION := -10

## Temperament (campaigns with "temperaments": true): each AI-run major power rolls one at the start
## of every game, so some rivals are easy neighbours and some are trouble. It sets the opinion they
## start with of the other powers, how fast and how far time at peace alone builds their trust (past
## drift_cap it takes gifts, convoys, aid or an alliance), how much stronger than
## a rival they must be to start a war and from which turn, how far they must trust you to make peace,
## and how far to ally with you. border_friend, border_ratio and border_nerve are for BorderRules: the
## opinion that keeps them from claiming your systems, how strong they must be to risk a war over one,
## and how badly outgunned they must be to give one up.
const TEMPERAMENTS := {
	"peaceful": {"name": "Peaceful", "weight": 35, "opinion": 15, "drift": 2, "drift_cap": 60, "war_ratio": 4.0, "war_turn": 80, "hate_opinion": -60,
			"peace_opinion": 0, "ally_opinion": 45,
			"border_friend": 25, "border_ratio": 1.5, "border_nerve": 1.4,
			"text": "Slow to anger and quick to forgive. They seldom start wars and make good allies."},
	"pragmatic": {"name": "Pragmatic", "weight": 40, "opinion": 0, "drift": 1, "drift_cap": 40, "war_ratio": 2.5, "war_turn": 45, "hate_opinion": -40,
			"peace_opinion": 10, "ally_opinion": 60,
			"border_friend": 45, "border_ratio": 1.15, "border_nerve": 1.8,
			"text": "They weigh every deal. They attack the weak and ally with friends who have earned it."},
	"hostile": {"name": "Hostile", "weight": 25, "opinion": -15, "drift": 1, "drift_cap": 20, "war_ratio": 1.6, "war_turn": 30, "hate_opinion": -20,
			"peace_opinion": 25, "ally_opinion": 75,
			"border_friend": 70, "border_ratio": 0.85, "border_nerve": 2.6,
			"text": "Expansionist and suspicious. They start wars early and need a lot of persuading to ally."},
}

## Alliances: two major powers at peace, trading, and trusting each other enough. Allies defend each
## other (war on one is war on all of them), grow closer over time, and an alliance at least
## JOINT_VICTORY_TURNS old shares a victory: if one ally wins, they all do.
const JOINT_VICTORY_TURNS := 20
const ALLY_DRIFT := 1
## An AI breaks off an alliance when it likes its ally less than this.
const ALLY_BREAK_OPINION := 20
const BREAK_ALLIANCE_OPINION := -30


## The temperament id of an AI faction ("" for player-run factions and campaigns without them).
static func temperament(s: GalaxyState, faction_id: String) -> String:
	return str(s.faction(faction_id).get("temperament", ""))


## A temperament setting for `faction_id` (`default` when it has no temperament).
static func temper(s: GalaxyState, faction_id: String, key: String, default: Variant) -> Variant:
	var t := temperament(s, faction_id)
	return TEMPERAMENTS[t][key] if TEMPERAMENTS.has(t) else default


## Strength of `faction_id` and everyone allied with it: what attacking it means taking on.
static func bloc_strength(engine: GalaxyEngine, faction_id: String) -> float:
	var total := military_strength(engine, faction_id)
	for a in allies_of(engine.state, faction_id):
		total += military_strength(engine, a)
	return total


## Gives each AI-run major power a temperament (unless the campaign fixed one) and its starting
## opinions. Seeded from the game, separately from the game's own random numbers.
static func roll_temperaments(s: GalaxyState) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("temperament:%d" % s.seed_value)
	var total := 0
	for t: String in TEMPERAMENTS:
		total += int(TEMPERAMENTS[t]["weight"])
	for f: Dictionary in s.factions:
		if f.get("role", "major") != "major" or f.get("controller", "") == "player":
			continue
		if not TEMPERAMENTS.has(str(f.get("temperament", ""))):
			var roll := rng.randi_range(1, total)
			for t: String in TEMPERAMENTS:
				roll -= int(TEMPERAMENTS[t]["weight"])
				if roll <= 0:
					f["temperament"] = t
					break
		for g: Dictionary in s.factions:
			if g != f and g.get("role", "major") == "major":
				change_opinion(s, f["id"], g["id"], int(TEMPERAMENTS[f["temperament"]]["opinion"]))


static func allied(s: GalaxyState, a: String, b: String) -> bool:
	return s.alliances.has(GalaxyState.relation_key(a, b))


## Turns `a` and `b` have been allied (-1 if they aren't).
static func alliance_age(s: GalaxyState, a: String, b: String) -> int:
	var key := GalaxyState.relation_key(a, b)
	return s.turn_number - int(s.alliances[key]) if s.alliances.has(key) else -1


## The factions allied with `faction_id`.
static func allies_of(s: GalaxyState, faction_id: String) -> Array[String]:
	var out: Array[String] = []
	for f: Dictionary in s.factions:
		if f["id"] != faction_id and not s.is_eliminated(f["id"]) and allied(s, faction_id, f["id"]):
			out.append(f["id"])
	return out


## Allies of long enough standing to share `faction_id`'s victory.
static func victory_partners(s: GalaxyState, faction_id: String) -> Array[String]:
	return allies_of(s, faction_id).filter(func(a: String) -> bool:
		return alliance_age(s, faction_id, a) >= JOINT_VICTORY_TURNS)


## The opinion `target` needs of `proposer` to ally with it.
static func ally_opinion(s: GalaxyState, target: String) -> int:
	return int(temper(s, target, "ally_opinion", 60))


## Why `target` won't ally with `proposer` ("" if it will). Player-run targets decide for
## themselves, so only the hard rules apply to them.
static func alliance_refusal(engine: GalaxyEngine, target: String, proposer: String) -> String:
	var s := engine.state
	var t := s.faction(target)
	if t.get("role", "major") != "major" or s.faction(proposer).get("role", "major") != "major":
		return "Only the great powers make alliances"
	if s.at_war(target, proposer):
		return "Not while we are at war"
	if allied(s, target, proposer):
		return "We are already allies"
	if not TradeRules.has_pact(s, target, proposer):
		return "Trade with us first: allies start as partners"
	for a in allies_of(s, target):
		if s.at_war(proposer, a):
			return "You are at war with our ally, the %s" % s.faction(a)["name"]
	if t.get("controller", "") == "player":
		return ""
	if s.opinion(target, proposer) < ally_opinion(s, target):
		return "We don't trust you enough yet (opinion %d, we want %d)" % [s.opinion(target, proposer), ally_opinion(s, target)]
	return ""


## The enemy a request for help is against: the strongest power at war with the requester.
static func aid_enemy(engine: GalaxyEngine, requester: String) -> String:
	var best := ""
	var best_s := -1.0
	for f in engine.state.factions:
		var id: String = f["id"]
		if id == requester or engine.state.is_eliminated(id) or not engine.state.at_war(requester, id) or f.get("dormant", false):
			continue
		var st := military_strength(engine, id)
		if st > best_s:
			best_s = st
			best = id
	return best


## Why `helper` won't send aid to `requester` ("" if it will).
static func aid_refusal(engine: GalaxyEngine, helper: String, requester: String) -> String:
	var s := engine.state
	if s.at_war(helper, requester):
		return "We are at war with you"
	var enemy := aid_enemy(engine, requester)
	if enemy.is_empty():
		return "You have no enemies we could help with"
	if enemy == helper:
		return "Help against ourselves?"
	if TradeRules.has_pact(s, helper, enemy):
		return "We trade with them: we won't fight them"
	if s.opinion(helper, requester) < AID_OPINION and not TradeRules.has_pact(s, helper, requester) \
			and not allied(s, helper, requester):
		return "We don't owe you that much (opinion %d, %d needed or a trade agreement)" % [s.opinion(helper, requester), AID_OPINION]
	if military_strength(engine, helper) < military_strength(engine, enemy) * 0.4:
		return "They would crush us"
	for f in s.fleets_of(helper):
		if not f.is_civilian_only(engine.data) and not f.in_transit() and not s.aid.has(f.id):
			return ""
	return "We have no fleet to spare"


static func change_opinion(state: GalaxyState, of_faction: String, about: String, delta: int) -> void:
	if of_faction.is_empty() or about.is_empty() or of_faction == about:
		return
	var row: Dictionary = state.opinions.get_or_add(of_faction, {})
	row[about] = clampi(int(row.get(about, 0)) + delta, -100, 100)


## Total effective hit points of the faction's fleets.
static func military_strength(engine: GalaxyEngine, faction_id: String) -> float:
	var total := 0.0
	for f in engine.state.fleets_of(faction_id):
		total += f.strength(engine.data)
	return total


## Why `target` (AI-run) refuses peace with `proposer`, or "" if it accepts.
static func peace_refusal(engine: GalaxyEngine, target: String, proposer: String) -> String:
	var s := engine.state
	var t := s.faction(target)
	if t.get("always_hostile", false):
		return "%s don't negotiate." % t["name"]
	if s.turn_number - int(s.relation(target, proposer)["since"]) < MIN_WAR_TURNS:
		return "%s won't talk peace so soon after the war began." % t["name"]
	var losing := military_strength(engine, target) < military_strength(engine, proposer) * LOSING_RATIO
	# A power well ahead on score is content once a war has dragged on: it takes the peace.
	var content := s.turn_number - int(s.relation(target, proposer)["since"]) >= CONTENT_WAR_TURNS \
			and float(EmpireRules.score(engine, target)) > float(EmpireRules.score(engine, proposer)) * CONTENT_SCORE_RATIO
	if t.get("controller", "") != "player" and BorderRules.pressing(engine, target, proposer):
		return "%s refuse: this war is about %s. Hand it over and it ends." % [t["name"],
				BorderRules.system_name(engine, BorderRules.claim(s, target, proposer)["system"])]
	var need := int(temper(s, target, "peace_opinion", PEACE_OPINION))
	# A rival about to finish the Ascension Gate gets no peace while there is a chance to stop it.
	if t.get("controller", "") != "player" and s.faction(proposer).get("role", "major") == "major" \
			and VictoryRules.enabled(engine, "science") and VictoryRules.science_progress(engine, proposer) >= SCIENCE_ALARM \
			and not military_strength(engine, target) < military_strength(engine, proposer) * 0.4:
		return "%s refuse: you are too close to the Ascension Gate." % t["name"]
	if s.opinion(target, proposer) >= need or losing or content or BorderRules.war_over(engine, target, proposer):
		return ""
	return "%s refuse: they don't trust you enough (opinion %d, need %d). Gifts help." % [
			t["name"], s.opinion(target, proposer), need]


static func offer_key(from_faction: String, to_faction: String) -> String:
	return "%s>%s" % [from_faction, to_faction]


## The live peace offer `from_faction` made to `to_faction` ({} if none, answered or lapsed).
static func pending_offer(s: GalaxyState, from_faction: String, to_faction: String) -> Dictionary:
	var offer: Dictionary = s.peace_offers.get(offer_key(from_faction, to_faction), {})
	if offer.is_empty() or offer.get("status", "") != "pending" \
			or s.turn_number - int(offer["turn"]) > OFFER_TTL or not s.at_war(from_faction, to_faction):
		return {}
	return offer


## Whether AI faction `ai` would like to offer peace to player-run `target`: at war a while,
## no offer lately, and either losing or war-weary without being the clear winner.
static func wants_to_offer_peace(engine: GalaxyEngine, ai: String, target: String) -> bool:
	var s := engine.state
	if not s.at_war(ai, target) or s.faction(ai).get("always_hostile", false):
		return false
	var war_turns := s.turn_number - int(s.relation(ai, target)["since"])
	if war_turns < MIN_WAR_TURNS:
		return false
	var last: Dictionary = s.peace_offers.get(offer_key(ai, target), {})
	if not last.is_empty() and s.turn_number - int(last["turn"]) < OFFER_COOLDOWN:
		return false
	if BorderRules.war_over(engine, ai, target):
		return true
	if BorderRules.pressing(engine, ai, target):
		return false
	var mine := military_strength(engine, ai)
	var theirs := military_strength(engine, target)
	return mine < theirs * OFFER_LOSING_RATIO or (war_turns >= OFFER_WEARY_TURNS and mine < theirs * 1.5)
