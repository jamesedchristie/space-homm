class_name BorderRules
extends RefCounted
## Border disputes between the great powers of a sector, once there is little left to settle.
##
## While worlds are free, powers grow into empty space and get along. When a power is crowded (few
## unclaimed worlds left in the systems it knows), sharing star systems with a neighbour grates: its
## opinion of them slides instead of rising (friction()), and sooner or later it claims a system they
## share. A claim goes: demand -> answer (hand the system over, pay tribute, or refuse) -> a refused
## claim can become a war after GRACE turns -> the war is about that system: once the claimant holds it,
## or both are weary, they make peace (war_over()).
##
## State: GalaxyState.border_claims["from>to"] = {"from", "to", "system": star system id, "turn": of the
## demand, "tribute": credits, "status", "since": turn of that status}. Statuses: "pending" (waiting for
## an answer), "refused" (may turn into a war), "war"; then "ceded", "paid", "lapsed" or "settled" (over;
## the entry stays as a memory, so the same power doesn't ask again before COOLDOWN).
## AI powers claim by wants_to_claim(); a player claims what they like from claimable_systems(), and an AI
## target answers at once by the odds (ai_answer()). An AI that is losing the war gives the system up
## (gives_up()).

## A power is crowded when at most this share of the worlds it knows of is unclaimed.
const CROWDED_SHARE := 0.12
## A refused claim can turn into a war after this many turns...
const GRACE := 5
## ...and is dropped if it hasn't by then.
const LAPSE := 18
## An unanswered demand counts as refused after this many turns.
const ANSWER_TURNS := 4
## Turns before the same power claims something from the same neighbour again, by how the last one ended.
const COOLDOWN := {"ceded": 30, "paid": 25, "lapsed": 15, "settled": 25}
## After any peace, nobody presses a claim (or starts a war out of hatred) for this long.
const TRUCE := 20
## A border war this long ends where it stands.
const WEARY_TURNS := 22
## Tribute: this many turns of the target's gross credit income, at least TRIBUTE_MIN.
const TRIBUTE_TURNS := 5
const TRIBUTE_MIN := 100
## Opinion lost each turn by a crowded power towards a neighbour it shares systems with, and with
## TANGLED or more of them.
const FRICTION := 2
const FRICTION_TANGLED := 3
const TANGLED := 3

const EAGER_EASE := 0.4

## Opinion changes: the target's, on being asked at all and on handing a system over; the claimant's.
const CLAIMED_OPINION := -10
const REFUSED_OPINION := -15
const CEDED_OPINION := 25
const PAID_OPINION := 10
const RESENT_OPINION := -15
const LIVE := ["pending", "refused", "war"]


# --- Crowding and friction ----------------------------------------------------

## Whether `faction_id` has nearly run out of worlds to settle.
static func crowded(engine: GalaxyEngine, faction_id: String) -> bool:
	if not engine.is_sector():
		return false
	var known: Dictionary = engine.state.known_systems.get(faction_id, {})
	var free := 0
	var total := 0
	for p: Planet in engine.state.planets.values():
		if known.has(p.system_id):
			total += 1
			if p.owner.is_empty():
				free += 1
	return total > 0 and free <= total * CROWDED_SHARE


## How many bodies `faction_id` holds in each star system: {system id: n}.
static func holdings(engine: GalaxyEngine, faction_id: String) -> Dictionary:
	var out := {}
	for p in engine.state.planets_of(faction_id):
		out[p.system_id] = int(out.get(p.system_id, 0)) + 1
	return out


## Star systems where both powers hold something.
static func shared_systems(engine: GalaxyEngine, a: String, b: String) -> Array[String]:
	var theirs := holdings(engine, b)
	var out: Array[String] = []
	for id: String in holdings(engine, a):
		if theirs.has(id):
			out.append(id)
	return out


## How much `of` cools towards `about` each turn at peace: 0 unless `of` is crowded and they share systems.
static func friction(engine: GalaxyEngine, of: String, about: String) -> int:
	if not _major(engine, of) or not _major(engine, about) or not crowded(engine, of):
		return 0
	var shared := shared_systems(engine, of, about).size()
	return 0 if shared == 0 else (FRICTION_TANGLED if shared >= TANGLED else FRICTION)


# --- Claims -------------------------------------------------------------------

## The claim `from` has made on `to` ({} if none), whatever its status.
static func claim(s: GalaxyState, from: String, to: String) -> Dictionary:
	return s.border_claims.get(DiplomacyRules.offer_key(from, to), {})


## ... only while it is pending, refused or being fought over.
static func live_claim(s: GalaxyState, from: String, to: String) -> Dictionary:
	var c := claim(s, from, to)
	return c if c.get("status", "") in LIVE else {}


## Live claims against `faction_id`.
static func claims_on(s: GalaxyState, faction_id: String) -> Array[Dictionary]:
	return _live_claims(s, "to", faction_id)


## Live claims `faction_id` has made.
static func claims_by(s: GalaxyState, faction_id: String) -> Array[Dictionary]:
	return _live_claims(s, "from", faction_id)


static func _live_claims(s: GalaxyState, side: String, faction_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c: Dictionary in s.border_claims.values():
		if c[side] == faction_id and c["status"] in LIVE:
			out.append(c)
	return out


## Bodies `faction_id` holds in a star system.
static func worlds_in(engine: GalaxyEngine, faction_id: String, system_id: String) -> Array[Planet]:
	return engine.state.planets_of(faction_id).filter(func(p: Planet) -> bool: return p.system_id == system_id)


static func system_name(engine: GalaxyEngine, system_id: String) -> String:
	return str(engine.system_def(system_id).get("name", system_id))


## Turns until a refused claim may turn into a war (0: any turn now).
static func turns_to_war(s: GalaxyState, c: Dictionary) -> int:
	return maxi(0, int(c["since"]) + GRACE - s.turn_number)


static func tribute(engine: GalaxyEngine, from_faction: String) -> int:
	var gross := int(EmpireRules.income(engine, from_faction)["gross_credits"])
	return maxi(TRIBUTE_MIN, roundi(gross * TRIBUTE_TURNS / 10.0) * 10)


## The star systems `from` could claim from `to`, best first: ones they share, above all its own home
## system and those where it is the bigger holder; also small footholds of theirs it knows of. Never the
## target's home system, its last system, or one where it is building a wonder.
static func claimable_systems(engine: GalaxyEngine, from: String, to: String) -> Array[String]:
	var s := engine.state
	var theirs := holdings(engine, to)
	var out: Array[String] = []
	if theirs.size() < 2:
		return out
	var mine := holdings(engine, from)
	var scores := {}
	for id: String in theirs:
		var home_of: String = str(engine.system_def(id).get("home", ""))
		if home_of == to or not s.known_systems.get(from, {}).has(id):
			continue
		if worlds_in(engine, to, id).any(func(p: Planet) -> bool: return p.queue.get("kind", "") == "megaproject"):
			continue
		var score := 6.0 + mini(int(mine.get(id, 0)), 8) - 0.75 * int(theirs[id])
		if home_of == from:
			score += 10.0
		if not mine.has(id):
			score -= 4.0
		if score > 0.0:
			scores[id] = score
			out.append(id)
	out.sort_custom(func(x: String, y: String) -> bool: return scores[x] > scores[y] or (scores[x] == scores[y] and x < y))
	return out


## The one an AI power goes for ("" if there is none).
static func wanted_system(engine: GalaxyEngine, from: String, to: String) -> String:
	var options := claimable_systems(engine, from, to)
	return "" if options.is_empty() else options[0]


## Why `from` can't claim a system from `to` ("" if it can): `system`, or any at all if that is empty.
static func claim_error(engine: GalaxyEngine, from: String, to: String, system: String = "") -> String:
	var s := engine.state
	if not engine.is_sector() or not _major(engine, from) or not _major(engine, to):
		return "Only the great powers of a sector claim systems from each other"
	if s.at_war(from, to):
		return "You are already at war"
	if DiplomacyRules.allied(s, from, to):
		return "They are your allies"
	if not s.has_met(from, to):
		return "You haven't met them"
	if not live_claim(s, to, from).is_empty():
		return "They have a claim on you: settle that first"
	var last := claim(s, from, to)
	if last.get("status", "") in LIVE:
		return "Your claim on %s is still open" % system_name(engine, last["system"])
	var wait := 0 if last.is_empty() else int(last["since"]) + int(COOLDOWN[last["status"]]) - s.turn_number
	if in_truce(s, from, to):
		wait = maxi(wait, int(s.relation(from, to)["since"]) + TRUCE - s.turn_number)
	if wait > 0:
		return "Too soon after the last quarrel (%d more turn%s)" % [wait, "" if wait == 1 else "s"]
	if not system.is_empty() and system not in claimable_systems(engine, from, to):
		return "You can't claim that system from them"
	return "They hold no system you could claim" if wanted_system(engine, from, to).is_empty() else ""


## Why a claim can't be answered with `action` ("" if it can). A refusal can still be taken back (by
## paying or handing the system over) until the war, and handing it over ends the war as well.
static func answer_error(engine: GalaxyEngine, c: Dictionary, action: String) -> String:
	var open: Array = {"cede_border": LIVE, "pay_border": ["pending", "refused"], "refuse_border": ["pending"]}[action]
	if c.get("status", "") not in open:
		return "There is no claim to answer"
	if action == "pay_border" and int(engine.state.resources[c["to"]].get("credits", 0)) < int(c["tribute"]):
		return "Not enough credits (need %d)" % int(c["tribute"])
	return ""


## Whether AI power `from` presses a claim on `to` now: it is crowded, strong enough for its temperament,
## not too fond of them, and neither of the two has another war or dispute to settle first.
static func wants_to_claim(engine: GalaxyEngine, from: String, to: String) -> bool:
	var s := engine.state
	if not engine.is_sector() or s.turn_number < int(DiplomacyRules.temper(s, from, "war_turn", 45)) \
			or s.opinion(from, to) >= int(DiplomacyRules.temper(s, from, "border_friend", 50)):
		return false
	for c: Dictionary in s.border_claims.values():
		if c["status"] in LIVE and (c["from"] in [from, to] or c["to"] in [from, to]):
			return false
	if embattled(s, from) or embattled(s, to):
		return false
	return crowded(engine, from) and claim_error(engine, from, to).is_empty() and strong_enough(engine, from, to)


## Whether `faction_id` is at war with another great power already (nobody starts a second war with it out
## of greed or hatred; only a runaway leader, or one close to the Ascension Gate, is ganged up on).
static func embattled(s: GalaxyState, faction_id: String) -> bool:
	return s.factions.any(func(f: Dictionary) -> bool:
		return f["id"] != faction_id and f.get("role", "major") == "major" and not s.is_eliminated(f["id"]) \
				and s.at_war(faction_id, f["id"]))


## Whether `from` would risk a border war with `to` (and its allies). The worse it thinks of them, the
## less of an edge it wants (EAGER_EASE at most).
static func strong_enough(engine: GalaxyEngine, from: String, to: String) -> bool:
	var s := engine.state
	var bitter := clampf((int(DiplomacyRules.temper(s, from, "border_friend", 50)) - s.opinion(from, to)) / 100.0, 0.0, 1.0)
	return DiplomacyRules.military_strength(engine, from) > DiplomacyRules.bloc_strength(engine, to) \
			* float(DiplomacyRules.temper(s, from, "border_ratio", 1.15)) * (1.0 - EAGER_EASE * bitter)


## Whether AI power `from` goes to war over a claim `to` refused.
static func wants_war(engine: GalaxyEngine, from: String, to: String) -> bool:
	var c := claim(engine.state, from, to)
	return c.get("status", "") == "refused" and turns_to_war(engine.state, c) == 0 and strong_enough(engine, from, to) \
			and not DiplomacyRules.allied(engine.state, from, to)


## How an AI power answers a claim on it: "cede" (hopelessly outgunned), "pay" or "refuse".
static func ai_answer(engine: GalaxyEngine, c: Dictionary) -> String:
	var s := engine.state
	var to: String = c["to"]
	var odds := _odds(engine, c)
	var nerve := _nerve(s, to)
	if odds >= nerve and worlds_in(engine, to, c["system"]).size() <= 4:
		return "cede"
	if odds >= nerve * 0.75 and int(s.resources[to].get("credits", 0)) >= int(c["tribute"]) * 2:
		return "pay"
	return "refuse"


## Whether AI power `faction_id`, at war over a system `other` claims, is beaten and gives it up.
static func gives_up(engine: GalaxyEngine, faction_id: String, other: String) -> bool:
	var s := engine.state
	var c := claim(s, other, faction_id)
	return c.get("status", "") == "war" and s.turn_number - int(s.relation(faction_id, other)["since"]) >= DiplomacyRules.MIN_WAR_TURNS \
			and _odds(engine, c) >= _nerve(s, faction_id) and not worlds_in(engine, faction_id, c["system"]).is_empty()


## The claimant's strength over the target's (with its allies).
static func _odds(engine: GalaxyEngine, c: Dictionary) -> float:
	return DiplomacyRules.military_strength(engine, c["from"]) / maxf(1.0, DiplomacyRules.bloc_strength(engine, c["to"]))


static func _nerve(s: GalaxyState, faction_id: String) -> float:
	return float(DiplomacyRules.temper(s, faction_id, "border_nerve", 1.7))


## Whether a border war between the two has run its course: the claimant holds the system, or it has
## dragged on for WEARY_TURNS. Either side then agrees to peace.
static func war_over(engine: GalaxyEngine, a: String, b: String) -> bool:
	var s := engine.state
	for c: Dictionary in [claim(s, a, b), claim(s, b, a)]:
		if c.get("status", "") != "war":
			continue
		if s.turn_number - int(s.relation(a, b)["since"]) >= WEARY_TURNS or worlds_in(engine, c["to"], c["system"]).is_empty():
			return true
	return false


## Whether `faction_id` started a border war with `other` and still means to win it: no peace until it is
## over (war_over()), or `faction_id` is losing it.
static func pressing(engine: GalaxyEngine, faction_id: String, other: String) -> bool:
	return claim(engine.state, faction_id, other).get("status", "") == "war" and not war_over(engine, faction_id, other) \
			and DiplomacyRules.military_strength(engine, faction_id) >= DiplomacyRules.bloc_strength(engine, other) * DiplomacyRules.LOSING_RATIO


## The turn's bookkeeping for the claims `faction_id` has made: unanswered ones count as refused, stale
## ones lapse, and ones overtaken by events are closed.
static func update(engine: GalaxyEngine, faction_id: String) -> void:
	var s := engine.state
	for c: Dictionary in s.border_claims.values():
		if c["from"] != faction_id or c["status"] not in LIVE:
			continue
		var age := s.turn_number - int(c["since"])
		if s.is_eliminated(c["to"]) or worlds_in(engine, c["to"], c["system"]).is_empty() and c["status"] != "war" \
				or c["status"] == "war" and not s.at_war(c["from"], c["to"]):
			_set_status(s, c, "settled")
		elif c["status"] == "pending" and age >= ANSWER_TURNS:
			refuse(engine, c)
		elif c["status"] == "refused" and age >= LAPSE:
			_set_status(s, c, "lapsed")
			engine.emit({"type": GalaxyEvents.BORDER_CLAIM_DROPPED, "faction": c["from"], "target": c["to"], "system": c["system"]})


# --- Carrying it out (GalaxyEngine._do_diplomacy) -----------------------------

static func demand(engine: GalaxyEngine, from: String, to: String, system: String = "") -> void:
	var s := engine.state
	var c := {"from": from, "to": to, "system": system if not system.is_empty() else wanted_system(engine, from, to), "turn": s.turn_number,
			"tribute": tribute(engine, to), "status": "pending", "since": s.turn_number}
	s.border_claims[DiplomacyRules.offer_key(from, to)] = c
	DiplomacyRules.change_opinion(s, to, from, CLAIMED_OPINION)
	engine.emit({"type": GalaxyEvents.BORDER_DEMANDED, "faction": from, "target": to, "system": c["system"],
			"worlds": worlds_in(engine, to, c["system"]).size(), "tribute": c["tribute"]})
	if s.faction(to).get("controller", "") != "player":
		match ai_answer(engine, c):
			"cede":
				cede(engine, c)
			"pay":
				pay(engine, c)
			_:
				refuse(engine, c)


## The target hands the claimed system over: its worlds change hands as they stand, its working ships
## there go home. Ends the war if there was one.
static func cede(engine: GalaxyEngine, c: Dictionary) -> void:
	var s := engine.state
	var worlds: Array[String] = []
	for p in worlds_in(engine, c["to"], c["system"]):
		engine.hand_over(p, c["from"])
		worlds.append(p.id)
	_set_status(s, c, "ceded")
	DiplomacyRules.change_opinion(s, c["from"], c["to"], CEDED_OPINION)
	DiplomacyRules.change_opinion(s, c["to"], c["from"], RESENT_OPINION)
	_answered(engine, c, "ceded", {"worlds": worlds})


static func pay(engine: GalaxyEngine, c: Dictionary) -> void:
	var s := engine.state
	var credits := int(c["tribute"])
	s.resources[c["to"]]["credits"] = int(s.resources[c["to"]].get("credits", 0)) - credits
	s.resources[c["from"]]["credits"] = int(s.resources[c["from"]].get("credits", 0)) + credits
	_set_status(s, c, "paid")
	DiplomacyRules.change_opinion(s, c["from"], c["to"], PAID_OPINION)
	_answered(engine, c, "paid", {"credits": credits})


static func refuse(engine: GalaxyEngine, c: Dictionary) -> void:
	_set_status(engine.state, c, "refused")
	DiplomacyRules.change_opinion(engine.state, c["from"], c["to"], REFUSED_OPINION)
	_answered(engine, c, "refused")


## Called when the two go to war: any live claim between them is now what the war is about.
static func note_war(s: GalaxyState, a: String, b: String) -> void:
	for c: Dictionary in [live_claim(s, a, b), live_claim(s, b, a)]:
		if not c.is_empty():
			_set_status(s, c, "war")


## Called when the two make peace: the claim is closed, and old hatred cools enough to hold a truce.
static func note_peace(s: GalaxyState, a: String, b: String) -> void:
	for c: Dictionary in [live_claim(s, a, b), live_claim(s, b, a)]:
		if not c.is_empty():
			_set_status(s, c, "settled")
	for pair: Array in [[a, b], [b, a]]:
		var calm := int(DiplomacyRules.temper(s, pair[0], "hate_opinion", -40)) + 10
		DiplomacyRules.change_opinion(s, pair[0], pair[1], maxi(0, calm - s.opinion(pair[0], pair[1])))


## Whether `faction_id` is at war for the star system `planet` is in.
static func is_war_goal(s: GalaxyState, faction_id: String, planet: Planet) -> bool:
	var c := claim(s, faction_id, planet.owner)
	return c.get("status", "") == "war" and c["system"] == planet.system_id


## Whether the two made peace only recently.
static func in_truce(s: GalaxyState, a: String, b: String) -> bool:
	var r := s.relation(a, b)
	return int(r["since"]) > 1 and s.turn_number - int(r["since"]) < TRUCE


static func _set_status(s: GalaxyState, c: Dictionary, status: String) -> void:
	c["status"] = status
	c["since"] = s.turn_number


static func _answered(engine: GalaxyEngine, c: Dictionary, answer: String, extra: Dictionary = {}) -> void:
	var e := {"type": GalaxyEvents.BORDER_ANSWERED, "faction": c["to"], "target": c["from"], "system": c["system"], "answer": answer}
	e.merge(extra)
	engine.emit(e)


static func _major(engine: GalaxyEngine, faction_id: String) -> bool:
	return engine.state.faction(faction_id).get("role", "major") == "major"
