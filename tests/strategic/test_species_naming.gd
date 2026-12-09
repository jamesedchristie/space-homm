extends TestCase
## Species-specific names for homes, fleets, ships and heroes when the player
## picks a species other than the campaign's default.


func _hero(def: Dictionary, hero_id: String) -> Dictionary:
	for h: Dictionary in def["sector_generate"]["heroes"]:
		if h["id"] == hero_id:
			return h
	return {}


func _fleets_of(def: Dictionary, owner: String) -> Array:
	return def["sector_generate"]["fleets"].filter(func(f: Dictionary) -> bool: return f["owner"] == owner)


func test_kesh_player_gets_kesh_names() -> void:
	var data := DataRegistry.get_default()
	var def := SpeciesNaming.with_player_species(data.campaigns["new_game"], "kesh", data)
	var fleets := _fleets_of(def, "patrol")
	assert_eq(fleets[0]["name"], "Dominion Warband")
	assert_eq(fleets[1]["name"], "Foreman", "civilian ships keep their names")
	assert_eq(_hero(def, "reyes")["name"], "Warlord Drakh")
	assert_eq(_hero(def, "reyes")["fleet"], "Dominion Warband", "hero follows the renamed fleet")
	assert_eq(_hero(def, "reyes")["class"], "vanguard", "class and gear are kept")
	# The swapped AI faction plays the player's original species.
	var kesh_ai: Dictionary = def["factions"].filter(func(f: Dictionary) -> bool: return f["id"] == "kesh")[0]
	assert_eq(kesh_ai["species"], "human")
	assert_eq(_hero(def, "drakh")["name"], "Cmdr. Ana Reyes")
	assert_eq(_hero(def, "drakh")["fleet"], _fleets_of(def, "kesh")[0]["name"])
	# Other factions are untouched.
	assert_eq(_hero(def, "ithrenne")["name"], "Sael Ithrenne")
	# The home system takes the species' names.
	var e := GalaxyEngine.from_campaign(data, def, 9)
	assert_eq(e.state.home_planet("patrol").name, data.species["kesh"]["names"]["homeworld"])


func test_source_campaign_is_not_modified() -> void:
	var data := DataRegistry.get_default()
	SpeciesNaming.with_player_species(data.campaigns["new_game"], "sorn", data)
	assert_eq(_hero(data.campaigns["new_game"], "reyes")["name"], "Cmdr. Ana Reyes")


func test_every_species_builds_a_valid_engine() -> void:
	var data := DataRegistry.get_default()
	for species_id: String in data.species:
		var def := SpeciesNaming.with_player_species(data.campaigns["new_game"], species_id, data)
		var engine := GalaxyEngine.from_campaign(data, def, 1234)
		assert_true(engine != null, "engine for %s" % species_id)
		var names: Dictionary = data.species[species_id].get("names", {})
		if names.has("homeworld"):
			assert_eq(engine.state.home_planet("patrol").name, names["homeworld"])
		var reyes: Hero = engine.state.heroes["reyes"]
		assert_false(reyes.fleet_id.is_empty(), "commander still leads a fleet")
		if names.has("fleets") and species_id != "human":  # the campaign's own species keeps its names
			assert_eq(engine.state.fleets[reyes.fleet_id].name, names["fleets"][0])
