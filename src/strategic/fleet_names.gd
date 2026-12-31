class_name FleetNames
extends RefCounted
## What fleets are called. A warfleet has a name of its own (its species' "squadrons" in
## data/strategic/species.json); a fleet of civilian ships goes by its first ship ("Constructor 2",
## "Constructor 2 +1"). `Fleet.borrowed` says which of the two its name is, and settle() puts it right
## whenever ships have joined or left, so warships never fly under a constructor's name.


static func settle_all(engine: GalaxyEngine) -> void:
	for fleet: Fleet in engine.state.fleets.values():
		settle(engine, fleet)


static func settle(engine: GalaxyEngine, fleet: Fleet) -> void:
	if fleet.ships.is_empty():
		return
	if fleet.is_civilian_only(engine.data):
		var more := fleet.ships.size() - 1
		var lead: String = fleet.ships[0]["name"]
		fleet.name = lead if more == 0 else "%s +%d" % [lead, more]
		fleet.borrowed = true
	elif fleet.borrowed or fleet.name.is_empty():
		fleet.name = fresh(engine, fleet)
		fleet.borrowed = false


## `from` gives its ships (some or all) to `to`: the name goes where the warships are.
static func hand_on(engine: GalaxyEngine, from: Fleet, to: Fleet) -> void:
	var needs := to.borrowed or to.name.is_empty()
	if needs and not from.borrowed and not to.is_civilian_only(engine.data) \
			and (from.ships.is_empty() or from.is_civilian_only(engine.data)):
		to.name = from.name
		to.borrowed = false
		from.borrowed = true
	settle(engine, to)
	settle(engine, from)


## A squadron name no other fleet of the faction flies under. The same fleet always gets the same one.
static func fresh(engine: GalaxyEngine, fleet: Fleet) -> String:
	var s := engine.state
	var used := {}
	for f in s.fleets_of(fleet.owner):
		if f != fleet:
			used[f.name] = true
	var faction := s.faction(fleet.owner)
	var pool: Array = engine.data.species.get(faction.get("species", ""), {}).get("names", {}).get("squadrons", [])
	if faction.get("role", "major") != "major":
		pool = []
	var start := absi(hash("%d:%s:%s" % [s.seed_value, fleet.owner, fleet.id]))
	for i in pool.size():
		var candidate: String = pool[(start + i) % pool.size()]
		if not used.has(candidate):
			return candidate
	var base := "%s Squadron" % faction.get("adjective", str(faction.get("name", "")).get_slice(" ", 0))
	return base if not used.has(base) else _numbered(base, used, 2)


## A civilian ship's name: "Constructor 3", the lowest number no other ship of the faction has.
static func ship(engine: GalaxyEngine, faction_id: String, unit_id: String) -> String:
	var used := {}
	for f in engine.state.fleets_of(faction_id):
		for x in f.ships:
			used[x["name"]] = true
	for p: Planet in engine.state.planets.values():
		for c in p.civilians:
			if c["owner"] == faction_id:
				used[c["name"]] = true
	return _numbered(str(engine.data.units[unit_id].get("name", unit_id)), used, 1)


static func _numbered(base: String, used: Dictionary, from: int) -> String:
	var n := from
	while used.has("%s %d" % [base, n]):
		n += 1
	return "%s %d" % [base, n]


## Saves from before fleets kept track of it: a warfleet still flying under a civilian ship's name.
static func looks_borrowed(data: DataRegistry, fleet: Fleet) -> bool:
	if fleet.is_civilian_only(data):
		return true
	if fleet.name.begins_with("Detachment "):
		return true
	for id: String in data.units:
		if Fleet.is_civilian_unit(data, id) and fleet.name.begins_with(str(data.units[id].get("name", id))):
			return true
	return fleet.ships.any(func(s: Dictionary) -> bool: return Fleet.is_civilian_unit(data, s["unit"]) and s["name"] == fleet.name)
