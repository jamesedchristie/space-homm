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


## Aid (sector campaigns): an ally asked for help sends its strongest fleet for AID_TURNS turns and
## joins the war against the requester's main enemy, if it likes the requester enough (AID_OPINION, or a
## trade agreement) and isn't hopelessly outmatched.
const AID_OPINION := 25
const AID_TURNS := 15
const AID_COST_OPINION := -10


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
	if s.opinion(helper, requester) < AID_OPINION and not TradeRules.has_pact(s, helper, requester):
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
	if s.opinion(target, proposer) >= PEACE_OPINION or losing or content:
		return ""
	return "%s refuse: they don't trust you enough (opinion %d, need %d). Gifts help." % [
			t["name"], s.opinion(target, proposer), PEACE_OPINION]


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
	var mine := military_strength(engine, ai)
	var theirs := military_strength(engine, target)
	return mine < theirs * OFFER_LOSING_RATIO or (war_turns >= OFFER_WEARY_TURNS and mine < theirs * 1.5)
