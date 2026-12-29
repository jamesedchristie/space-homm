class_name DelveRules
extends RefCounted
## Delves (campaigns with "delves": true, data/strategic/delves.json): a find that is a place to go into. A
## warfleet that reaches one goes down chamber by chamber. Every chamber has two doors, a safe one and a
## bold one, with their risk and what lies behind them in plain sight. What is found is carried, not owned,
## until the fleet leaves: one bad door loses it all. Behind the last door lies a relic, one of a kind.
##
## State: GalaxyState.pending_delve = {"faction", "fleet", "find": discovery id, "site", "cell", "depth":
## chambers passed, "haul": [{"theme", "name", "rewards", "worth"}], "doors": [{"theme", "name", "bold",
## "risk", "rewards", "worth", "relic"?}]} while a fleet is inside; GalaxyState.relics[faction] = [relic ids].
##
## Doors and what happens behind them come from an RNG seeded by game seed + find + chamber + door, never
## the game's own, so loading a save changes nothing.

const LEAVE := -1


static func enabled(engine: GalaxyEngine) -> bool:
	return bool(engine.campaign.get("delves", false))


static func cfg(engine: GalaxyEngine) -> Dictionary:
	return engine.data.delves


static func site(engine: GalaxyEngine) -> Dictionary:
	return cfg(engine)["sites"][engine.state.pending_delve["site"]]


static func is_delve(engine: GalaxyEngine, find: Dictionary) -> bool:
	return not find.is_empty() and engine.data.discoveries.get(find["kind"], {}).has("delve")


## Whether `fleet` would go in: warfleets of the major powers, while nobody else is inside one.
static func can_enter(engine: GalaxyEngine, fleet: Fleet) -> bool:
	return enabled(engine) and engine.state.faction(fleet.owner).get("role", "major") == "major" and fleet.contract.is_empty() \
			and not fleet.is_civilian_only(engine.data) and engine.state.pending_delve.is_empty()


static func start(engine: GalaxyEngine, fleet: Fleet, find: Dictionary) -> void:
	var s := engine.state
	s.pending_delve = {"faction": fleet.owner, "fleet": fleet.id, "find": find["id"], "site": engine.data.discoveries[find["kind"]]["delve"],
			"cell": find["cell"], "depth": 0, "haul": [], "doors": []}
	s.pending_delve["doors"] = _doors(engine)
	engine.emit({"type": GalaxyEvents.DELVE_STARTED, "faction": fleet.owner, "fleet": fleet.id, "find": find["id"], "site": s.pending_delve["site"]})


# --- Doors -----------------------------------------------------------------------------

static func _rng(engine: GalaxyEngine, salt: String) -> RandomNumberGenerator:
	var d := engine.state.pending_delve
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d|%s|%d|%s" % [engine.state.seed_value, d["find"], int(d["depth"]), salt])
	return rng


## How much safer this fleet makes every door: its commander's experience and the empire's knack for it.
static func nerve(engine: GalaxyEngine) -> float:
	var d := engine.state.pending_delve
	var risk: Dictionary = cfg(engine)["risk"]
	var fleet: Fleet = engine.state.fleets.get(d["fleet"])
	var commander := engine.state.active_commander(fleet) if fleet != null else null
	var out := minf(float(risk["per_commander_level"]) * commander.level, float(risk["commander_max"])) if commander != null else 0.0
	return out - EmpireRules.modifier(engine, d["faction"], "delve_risk")


static func _doors(engine: GalaxyEngine) -> Array:
	var c := cfg(engine)
	var d := engine.state.pending_delve
	var depth := int(d["depth"])
	var rng := _rng(engine, "doors")
	var risk: Dictionary = c["risk"]
	var safer := nerve(engine)
	var least := float(risk["min"])
	var scale := (1.0 + float(c["worth_per_turn"]) * engine.state.turn_number) * (1.0 + EmpireRules.modifier(engine, d["faction"], "find_value"))
	if depth >= int(c["chambers"]):
		# The last door: a relic nobody holds yet, or a fortune if they are all gone.
		var free := free_relics(engine)
		var door := {"theme": "heart", "name": site(engine)["chambers"][depth], "bold": true, "risk": maxf(float(risk["heart"]) - safer, least),
				"rewards": {}, "worth": roundi(float(c["heart_worth"]) * scale)}
		if free.is_empty():
			door["rewards"] = {"credits": roundi(150.0 * scale), "exotic_matter": 10}
		else:
			door["relic"] = free[rng.randi() % free.size()]
		return [door]
	var out: Array = []
	var taken := ""
	for bold: bool in [false, true]:
		var pool: Array = []
		var total := 0
		for id: String in c["themes"]:
			var theme: Dictionary = c["themes"][id]
			if id == taken or depth < int(theme.get("from", 0)) or depth > int(theme.get("until", 99)) or (theme.get("bold", false) and not bold):
				continue
			var w := int(theme["weight"]) * (3 if theme.get("bold", false) else 1)
			pool.append([id, w])
			total += w
		var roll := rng.randi() % total
		for entry: Array in pool:
			roll -= int(entry[1])
			if roll < 0:
				taken = entry[0]
				break
		var worth := float(c["worth"][depth]) * (float(c["bold_worth"]) if bold else 1.0) * scale * rng.randf_range(0.85, 1.15)
		var def: Dictionary = c["themes"][taken]
		out.append({"theme": taken, "name": def["names"][rng.randi() % def["names"].size()], "bold": bold, "worth": roundi(worth),
				"risk": maxf(float(risk["bold" if bold else "safe"][depth]) - safer, least), "rewards": _rewards(engine, def, depth, worth, rng)})
	return out


static func _rewards(engine: GalaxyEngine, theme: Dictionary, depth: int, worth: float, rng: RandomNumberGenerator) -> Dictionary:
	match theme["gives"]:
		"ship":
			return {"ship": theme["ships"][mini(depth, theme["ships"].size() - 1)]}
		"item":
			var items := engine.data.items.keys()
			items.sort()
			return {"item": items[rng.randi() % items.size()], "xp": 10 * (depth + 1)}
		"intel":
			return {"intel": clampi(roundi(worth * float(theme["rate"])), 4, 9), "research": roundi(worth * 0.3)}
	return {theme["gives"]: maxi(roundi(worth * float(theme["rate"])), 1)}


## Relics no power holds yet, sorted.
static func free_relics(engine: GalaxyEngine) -> Array:
	var out: Array = cfg(engine)["relics"].keys()
	for held: Array in engine.state.relics.values():
		out = out.filter(func(id: String) -> bool: return id not in held)
	out.sort()
	return out


## The lasting effects of a power's relics.
static func effects(engine: GalaxyEngine, faction_id: String) -> Array:
	var out: Array = []
	for id: String in engine.state.relics.get(faction_id, []):
		out.append_array(engine.data.delves["relics"][id].get("effects", []))
	return out


static func haul_worth(engine: GalaxyEngine) -> int:
	var n := 0
	for h: Dictionary in engine.state.pending_delve["haul"]:
		n += int(h["worth"])
	return n


# --- Going on, or not (DelveCommand) -------------------------------------------------------

static func order_error(engine: GalaxyEngine, cmd: DelveCommand) -> String:
	var d := engine.state.pending_delve
	if d.is_empty() or d["faction"] != cmd.faction_id:
		return "Nobody of yours is in there"
	return "" if cmd.door == LEAVE or (cmd.door >= 0 and cmd.door < d["doors"].size()) else "No such door"


static func order(engine: GalaxyEngine, cmd: DelveCommand) -> void:
	var s := engine.state
	var d := s.pending_delve
	if cmd.door == LEAVE:
		_leave(engine, "left" if int(d["depth"]) > 0 else "passed", "")
		return
	var door: Dictionary = d["doors"][cmd.door]
	var rng := _rng(engine, "door%d" % cmd.door)
	var ok := rng.randf() >= float(door["risk"])
	var texts: Array = site(engine)["found" if ok else "lost"]
	engine.emit({"type": GalaxyEvents.DELVE_STEP, "faction": d["faction"], "depth": d["depth"], "door": cmd.door, "ok": ok,
			"text": texts[rng.randi() % texts.size()]})
	if not ok:
		_collapse(engine, rng)
		return
	if door.has("relic"):
		_leave(engine, "heart", door["relic"])
		return
	d["haul"].append({"theme": door["theme"], "name": door["name"], "rewards": door["rewards"], "worth": door["worth"]})
	d["depth"] = int(d["depth"]) + 1
	if door["theme"] == "heart":
		_leave(engine, "heart", "")
		return
	d["doors"] = _doors(engine)


## Out with everything. "passed": they never went in, and the place stays for another day.
static func _leave(engine: GalaxyEngine, outcome: String, relic: String) -> void:
	var s := engine.state
	var d := s.pending_delve
	s.pending_delve = {}
	var fleet: Fleet = s.fleets.get(d["fleet"])
	if outcome != "passed":
		s.discoveries.erase(d["find"])
		for h: Dictionary in d["haul"]:
			engine._grant(d["faction"], h["rewards"], fleet, d["cell"])
		engine._grant(d["faction"], {"xp": int(cfg(engine)["found_xp"]) * int(d["depth"])}, fleet, d["cell"])
	if not relic.is_empty():
		if not s.relics.has(d["faction"]):
			s.relics[d["faction"]] = []
		s.relics[d["faction"]].append(relic)
		engine.hex_cache.clear()
	engine.emit({"type": GalaxyEvents.DELVE_ENDED, "faction": d["faction"], "fleet": d["fleet"], "site": d["site"], "outcome": outcome, "depth": d["depth"],
			"haul": d["haul"], "relic": relic, "cell": d["cell"]})


## A bad door: the haul is gone, the ships are hurt, and something may have followed them out.
static func _collapse(engine: GalaxyEngine, rng: RandomNumberGenerator) -> void:
	var s := engine.state
	var d := s.pending_delve
	var c: Dictionary = cfg(engine)["lost"]
	s.pending_delve = {}
	s.discoveries.erase(d["find"])
	var fleet: Fleet = s.fleets.get(d["fleet"])
	var hurt := {"damage": float(c["damage"]) + float(c["damage_per_chamber"]) * int(d["depth"]), "xp": int(c["xp"])}
	engine._grant(d["faction"], hurt, fleet, d["cell"])
	if int(d["depth"]) >= int(c["ambush_from"]) and rng.randf() < float(c["ambush_chance"]) \
			and not EventRules.spawn_raiders(engine, d["faction"], 1, "", "scavengers", d["cell"]).is_empty():
		hurt["ambush"] = true
	engine.emit({"type": GalaxyEvents.DELVE_ENDED, "faction": d["faction"], "fleet": d["fleet"], "site": d["site"], "outcome": "lost", "depth": d["depth"],
			"haul": d["haul"], "relic": "", "cell": d["cell"], "rewards": hurt})


# --- AI --------------------------------------------------------------------------------------

## The door an AI would take, or LEAVE: on while a door is worth more than what it puts at stake.
static func ai_choice(engine: GalaxyEngine) -> int:
	var d := engine.state.pending_delve
	var held := float(haul_worth(engine))
	var best := LEAVE
	var best_worth := held * 1.05
	for i in d["doors"].size():
		var door: Dictionary = d["doors"][i]
		var worth := (1.0 - float(door["risk"])) * (held + float(door["worth"]))
		if worth > best_worth or (int(d["depth"]) == 0 and best == LEAVE):
			best_worth = worth
			best = i
	return best
