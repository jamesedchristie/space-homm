class_name ActTransition
extends RefCounted
## Act 1 -> Act 2. When the player wins Solar Age (Hyperdrive), the game goes on in a sector of star
## systems (The Reach template, SectorLayout) whose home system IS the Act 1 system, as it stands:
## every body with its deposits, traits, developments and population, the player's fleets where they
## are, deployed civilians, heroes and items, known techs and part of the treasury. The hostile bases
## of Act 1 are gone (their worlds are free). The rival empires arrive just as far along: the same techs.
## Pure: builds a campaign definition that GalaxyEngine.from_campaign generates from a seed.

const TEMPLATE := "the_reach"
## How much of the Act 1 treasury makes the jump (the rest paid for the voyage).
const CARRY_CAP := {"credits": 500, "alloys": 400, "volatiles": 60, "rare_elements": 60, "exotic_matter": 30}


## Whether this finished campaign continues into Act 2 for `player`.
static func can_continue(engine: GalaxyEngine, player: String) -> bool:
	return engine.is_system_scale() and not engine.is_sector() and engine.state.is_over and engine.state.winner == player \
			and engine.state.victory_reason == VictoryRules.tech_reason(engine) \
			and engine.data.campaigns.has(TEMPLATE)


static func act2_campaign(data: DataRegistry, act1: GalaxyEngine, player: String) -> Dictionary:
	var s := act1.state
	var species: String = s.faction(player).get("species", "")
	var def: Dictionary = data.campaigns[TEMPLATE].duplicate(true)
	if not species.is_empty():
		def = SpeciesNaming.with_player_species(def, species, data)
		for f: Dictionary in def["factions"]:
			if f["id"] == player:
				f["species"] = species
	def["name"] = "Act 2: The Reach"
	def["act"] = 2
	var majors: Array = []
	for f: Dictionary in def["factions"]:
		if f.get("role", "major") == "major":
			majors.append(f["id"])
	var gen: Dictionary = def["sector_generate"]
	var prebuilt := _home_system(act1, player)
	var home: Dictionary = gen["homes"].get(player, {"slot": 0})
	home["prebuilt"] = prebuilt
	gen["homes"][player] = home

	# The player's fleets come with the home system; their template ones don't.
	gen["fleets"] = (gen.get("fleets", []) as Array).filter(func(f: Dictionary) -> bool: return f["owner"] != player)
	var fleet_names := {}
	for f: Fleet in s.fleets_of(player):
		fleet_names[f.id] = f.name
	var heroes: Array = (gen.get("heroes", []) as Array).filter(func(h: Dictionary) -> bool: return h["owner"] != player)
	var home_planet := s.home_planet(player)
	for h: Hero in s.heroes_of(player):
		if h.status in [Hero.DEAD, Hero.CAPTURED]:
			continue
		var h_def := {"id": h.id, "name": h.name, "class": h.class_id, "owner": player, "level": h.level, "xp": h.xp,
				"traits": h.traits.duplicate(), "gear": h.gear.duplicate(), "loyalty": h.loyalty}
		if fleet_names.has(h.fleet_id):
			h_def["fleet"] = fleet_names[h.fleet_id]
		else:
			h_def["planet"] = h.planet_id if s.planets.has(h.planet_id) and s.planets[h.planet_id].owner == player \
					else (home_planet.id if home_planet != null else "home")
		heroes.append(h_def)
	gen["heroes"] = heroes

	# Techs, treasury and items. Rivals know what we know (minus Act 1's own techs, like Hyperdrive).
	var techs: Array = []
	for t: String in s.known_techs(player):
		if data.techs.has(t) and t != "hyperdrive":
			techs.append(t)
	var tech_table := {}
	for fid: String in majors:
		tech_table[fid] = techs.duplicate()
	def["techs"] = tech_table
	var stock: Dictionary = s.resources.get(player, {})
	var carried := {}
	for k: String in CARRY_CAP:
		carried[k] = mini(int(stock.get(k, 0)), int(CARRY_CAP[k]))
	var resources: Dictionary = def.get("resources", {})
	for fid: String in majors:
		var base: Dictionary = resources.get(fid, {})
		var mine := carried.duplicate()
		for k: String in base:
			mine[k] = maxi(int(mine.get(k, 0)), int(base[k]))
		resources[fid] = mine
	def["resources"] = resources
	var inventory: Dictionary = def.get("inventory", {})
	inventory[player] = (s.inventory.get(player, []) as Array).duplicate()
	def["inventory"] = inventory
	var star_name: String = prebuilt["star_name"]
	def["briefing"] = ("[b]Act 2: the Reach.[/b] Hyperdrive wakes the jump gate of %s, and beyond it lies a handful of other "
			+ "star systems, each with worlds of its own. Ships travel between systems only through the jump gates: fly a "
			+ "fleet to your gate and jump to any system you know of (the farther, the longer the trip). [b]G[/b] opens the "
			+ "galaxy view.\n\nYou are not alone: the [b]Vel'tari Concord[/b] and the [b]Kesh Dominion[/b] have reached the "
			+ "stars too, raiders prowl and the Free Traders deal with whoever treats them well. Fleets in transit are "
			+ "invisible: research [b]Gate Monitoring[/b] to be warned of fleets heading for your systems, and later "
			+ "[b]Subspace Tracking[/b] to see every fleet on the move. Friends can send help: ask in the diplomacy screen."
			+ "\n\n[b]Goal:[/b] outgrow, outwit or outfight your rivals.") % star_name
	return def


## The Act 1 system as a ready-made sector system (SectorLayout "prebuilt"), in its own layout coordinates.
static func _home_system(act1: GalaxyEngine, player: String) -> Dictionary:
	var s := act1.state
	var system: Dictionary = act1.campaign.get("system", {})
	var planets: Array = []
	for p: Planet in s.planets.values():
		var at := s.grid.layout_from_cell(p.cell)
		var mine := p.owner == player
		var bodies: Array = []
		for b: Dictionary in p.bodies:
			var entry := {"type": b["type"], "name": b["name"], "traits": (b.get("traits", []) as Array).duplicate(),
					"deposits": (b.get("deposits", {}) as Dictionary).duplicate()}
			if mine:
				entry["buildings"] = (b.get("buildings", []) as Array).duplicate()
				if "colony" in entry["buildings"]:
					entry["pop"] = int(b.get("pop", Planet.START_POP))
			bodies.append(entry)
		var p_def := {"id": p.id, "name": p.name, "at": [at.x, at.y], "star": p.star, "bodies": bodies,
				"description": p.description if mine else ""}
		if mine:
			p_def["owner"] = player
			p_def["sensor"] = p.sensor
			var civilians: Array = []
			for c: Dictionary in p.civilians:
				if c.get("owner", player) == player:
					civilians.append({"unit": c["unit"], "name": c.get("name", c["unit"]), "owner": player})
			if not civilians.is_empty():
				p_def["civilians"] = civilians
		planets.append(p_def)
	# The home world first: it stays the faction's home planet.
	var home := s.home_planet(player)
	if home != null:
		planets.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["id"] == home.id and b["id"] != home.id)
	var fleets: Array = []
	for f: Fleet in s.fleets_of(player):
		if f.in_transit() or f.ships.is_empty():
			continue
		var ships: Array = []
		for ship: Dictionary in f.ships:
			var entry := {"unit": ship["unit"], "name": ship.get("name", ship["unit"]), "hull": int(ship.get("hull", 1))}
			if ship.get("auto", false):
				entry["auto"] = true
			ships.append(entry)
		var at := s.grid.layout_from_cell(f.cell)
		fleets.append({"name": f.name, "owner": player, "at": [at.x, at.y], "ships": ships})
	return {"map": act1.campaign.get("map", {}).duplicate(true), "planets": planets, "fleets": fleets,
			"system": system.duplicate(true), "star_name": str(system.get("name", "Home"))}
