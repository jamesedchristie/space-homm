class_name SectorLayout
extends RefCounted
## Builds a SECTOR campaign (the game) from a template with a "sector_generate" block: several star
## systems, each a full system map (SystemLayout), laid side by side on ONE hex grid with impassable
## void between them. Nothing flies across the void: ships travel between systems through the jump
## gates (JumpCommand), in transit for some turns. The galaxy itself is a set of points
## ("galaxy" coordinates) that set the travel times; there are no lanes. Pure and deterministic.
##
## "sector_generate": {
##   "cols", "rows": systems in a block layout (cols x rows), "region": [w, h] each system's hex map,
##   "gutter": void hexes between regions (keep region h + gutter even: hex rows alternate),
##   "spacing": galaxy units between neighbouring systems (travel time: GalaxyEngine.jump_turns),
##   "star_names": [names for the neutral systems],
##   "system": a system_generate spec used for every system (orbits, one marked "home"; jump_points;
##             discoveries; anomalies...). Neutral systems drop the "home" flag (their best world is free),
##   "homes": {faction id: {"slot": block index, "home_buildings", "home_pop", "homeworld_name"?, "star_name"?,
##             "star"? (star type)}},
##   "archetypes"?: [system_generate keys that replace the common ones]: each system nobody lives in takes one,
##   "home_system"?: extra system_generate keys for every major power's home system:
##             "dens" (added to the system's, e.g. a separatist stronghold), "anomalies", "story_anomalies"
##             (placed per home, ids prefixed with the system, "for": that power: StoryRules reveals a
##             site only to the power it is for),
##   "dens": [{"faction", "buildings", "description"}]: one barbarian/minor base each in a neutral system,
##   "minors": {faction id: {"home_buildings", "home_pop"}}: minor powers settle a neutral system,
##   "wonders"?: true: every system gets one wonder of space (wonders.json), no kind twice,
##   "fleets": [fleet defs with "at": "home" (the owner's home system) | "den"], "heroes": [...]
## }
## Output: an ordinary system-scale campaign (planets, fleets, map...) plus
## "systems": [{"id", "name", "star", "region": [x, y, w, h] (layout), "galaxy": [x, y], "home"?: faction,
##              "system": SystemLayout's presentation info (offset)}]
## and every planet def carries "system": its system id.

static func generate(data: DataRegistry, template: Dictionary, seed_value: int) -> Dictionary:
	var gen: Dictionary = template["sector_generate"]
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 104729 + 7
	var cols := int(gen.get("cols", 3))
	var rows := int(gen.get("rows", 3))
	var region: Array = gen.get("region", [25, 17])
	var rw := int(region[0])
	var rh := int(region[1])
	var gutter := int(gen.get("gutter", 3))
	if (rh + gutter) % 2 == 1:
		gutter += 1  # odd-r hex rows: shift regions by an even number of rows
	var spacing := float(gen.get("spacing", 10.0))
	var out := template.duplicate(true)
	out.erase("sector_generate")
	out["generated"] = true
	out["scale"] = "system"
	var width := cols * (rw + gutter) - gutter
	var height := rows * (rh + gutter) - gutter
	var terrain := {}
	var planets: Array = []
	var fleets: Array = []
	var discoveries: Array = []
	var anomalies: Array = []
	var story_sites: Array = []
	var systems: Array = []
	var homes: Dictionary = gen.get("homes", {})
	var minors: Dictionary = gen.get("minors", {})
	var by_slot := {}  # block index -> faction id (home systems)
	for fid: String in homes:
		by_slot[int(homes[fid].get("slot", 0))] = fid
	var names: Array = (gen.get("star_names", []) as Array).duplicate()
	_shuffle(names, rng)
	# Neutral slots get the dens and the minor powers, spread out.
	var neutral: Array = []
	for i in cols * rows:
		if not by_slot.has(i):
			neutral.append(i)
	_shuffle(neutral, rng)
	# Dens go first to the neutral systems beside the most home systems (a gate jump away), so every
	# power has raiders within reach; the minor powers take what is left.
	var homes_beside := func(i: int) -> int:
		var n := 0
		for j: int in by_slot:
			if absi(i % cols - j % cols) + absi(i / cols - j / cols) == 1:
				n += 1
		return n
	neutral.sort_custom(func(a: int, b: int) -> bool:
		var na: int = homes_beside.call(a)
		var nb: int = homes_beside.call(b)
		return na > nb)
	var den_at := {}    # slot -> den def
	var minor_at := {}  # slot -> faction id
	var k := 0
	for den: Dictionary in gen.get("dens", []):
		if k < neutral.size():
			den_at[neutral[k]] = den
			k += 1
	for fid: String in minors:
		if k < neutral.size():
			minor_at[neutral[k]] = fid
			k += 1
	var occupied := {}  # layout cell -> true, for fleets placed later
	# Star types (looks only): homes may name theirs, neutral systems roll one. Its own generator, so
	# the rest of the sector doesn't depend on it.
	var star_rng := RandomNumberGenerator.new()
	star_rng.seed = seed_value * 7919 + 13
	# One wonder of space per system, each kind at most once in the sector (their own dice too).
	var wonders: Array = []
	var wonder_kinds: Array = []
	if gen.get("wonders", false):
		var wonder_rng := RandomNumberGenerator.new()
		wonder_rng.seed = seed_value * 6101 + 41
		wonder_kinds = data.wonders.keys()
		wonder_kinds.sort()
		_shuffle(wonder_kinds, wonder_rng)
	# The systems nobody lives in take a character each ("archetypes"), no two alike while they last.
	var archetype_rng := RandomNumberGenerator.new()
	archetype_rng.seed = seed_value * 3571 + 5
	var archetypes: Array = []
	for i in cols * rows:
		var col := i % cols
		var row := i / cols
		var origin := Vector2i(col * (rw + gutter), row * (rh + gutter))
		var spec: Dictionary = (gen.get("system", {}) as Dictionary).duplicate(true)
		spec["width"] = rw
		spec["height"] = rh
		var owner: String = by_slot.get(i, minor_at.get(i, ""))
		var star_name := ""
		if not owner.is_empty():
			var conf: Dictionary = homes.get(owner, minors.get(owner, {}))
			var sp: Dictionary = data.species.get(_species_of(template, owner), {}).get("names", {})
			star_name = conf.get("star_name", sp.get("home_star", "")) if homes.has(owner) else ""
			spec["home_owner"] = owner
			spec["home_buildings"] = conf.get("home_buildings", ["colony"])
			spec["home_pop"] = int(conf.get("home_pop", 3))
			if homes.has(owner) and not sp.get("homeworld", "").is_empty():
				spec["homeworld_name"] = conf.get("homeworld_name", sp["homeworld"])
		else:
			for o: Dictionary in spec.get("orbits", []):
				o.erase("home")
			if archetypes.is_empty():
				archetypes = (gen.get("archetypes", []) as Array).duplicate()
				_shuffle(archetypes, archetype_rng)
			if not archetypes.is_empty():
				var kind: Dictionary = archetypes.pop_back()
				for key: String in kind:
					if key != "id":
						spec[key] = (kind[key] as Variant).duplicate(true) if kind[key] is Array or kind[key] is Dictionary else kind[key]
		if star_name.is_empty():
			star_name = names.pop_back() if not names.is_empty() else "System %d" % (i + 1)
		spec["star_name"] = star_name
		if i < wonder_kinds.size():
			spec["wonder"] = wonder_kinds[i]
		var rolled := SystemBuilder.random_star(data, star_rng)
		spec["star"] = homes[owner].get("star", "yellow") if homes.has(owner) else spec.get("star", rolled)
		spec["dens"] = [den_at[i]] if den_at.has(i) else []
		var home_extra: Dictionary = gen.get("home_system", {}) if homes.has(owner) else {}
		for key: String in home_extra:
			if key == "dens":
				spec["dens"].append_array((home_extra["dens"] as Array).duplicate(true))
			else:
				spec[key] = (home_extra[key] as Variant).duplicate(true) if home_extra[key] is Array or home_extra[key] is Dictionary \
						else home_extra[key]
		spec.erase("fleets")
		spec.erase("heroes")
		spec.erase("civilians")
		var sys_template := {"system_generate": spec, "factions": template.get("factions", [])}
		var sys := SystemLayout.generate(data, sys_template, seed_value * 31 + i * 7 + 1)
		var sys_id: String = star_name.to_snake_case()
		# Offset everything into this system's block.
		var sys_terrain: Dictionary = sys.get("map", {}).get("terrain", {})
		for t: String in sys_terrain:
			var list: Array = terrain.get_or_add(t, [])
			for c: Array in sys_terrain[t]:
				list.append([int(c[0]) + origin.x, int(c[1]) + origin.y])
		for p: Dictionary in sys.get("planets", []):
			p["at"] = [int(p["at"][0]) + origin.x, int(p["at"][1]) + origin.y]
			p["system"] = sys_id
			planets.append(p)
			occupied[Vector2i(int(p["at"][0]), int(p["at"][1]))] = true
		for list_key in ["discoveries", "anomalies"]:
			for item: Dictionary in sys.get(list_key, []):
				item["at"] = [int(item["at"][0]) + origin.x, int(item["at"][1]) + origin.y]
				if list_key == "anomalies":
					item["id"] = "%s_%s" % [sys_id, item.get("id", "site")]
					anomalies.append(item)
				else:
					discoveries.append(item)
				occupied[Vector2i(int(item["at"][0]), int(item["at"][1]))] = true
		for w: Dictionary in sys.get("wonders", []):
			var placed_at := [int(w["at"][0]) + origin.x, int(w["at"][1]) + origin.y]
			wonders.append({"kind": w["kind"], "at": placed_at})
			occupied[Vector2i(placed_at[0], placed_at[1])] = true
		for site: Dictionary in sys.get("story_anomalies", []):
			var placed := site.duplicate(true)
			placed["at"] = [int(site["at"][0]) + origin.x, int(site["at"][1]) + origin.y]
			placed["id"] = "%s_%s" % [sys_id, site.get("id", "site")]
			placed["for"] = owner
			story_sites.append(placed)
			occupied[Vector2i(int(placed["at"][0]), int(placed["at"][1]))] = true
		var info: Dictionary = sys.get("system", {}).duplicate(true)
		if info.has("at"):
			info["at"] = [int(info["at"][0]) + origin.x, int(info["at"][1]) + origin.y]
		var galaxy := Vector2(col * spacing + rng.randf_range(-0.25, 0.25) * spacing,
				row * spacing + rng.randf_range(-0.25, 0.25) * spacing)
		var entry := {"id": sys_id, "name": star_name, "star": info.get("star", "yellow"),
				"region": [origin.x, origin.y, rw, rh], "galaxy": [snappedf(galaxy.x, 0.1), snappedf(galaxy.y, 0.1)], "system": info}
		if by_slot.has(i):
			entry["home"] = by_slot[i]
		systems.append(entry)
	# The void: every cell outside the systems' regions.
	var void_cells: Array = []
	var in_region := {}
	for s: Dictionary in systems:
		var r: Array = s["region"]
		for y in range(int(r[1]), int(r[1]) + int(r[3])):
			for x in range(int(r[0]), int(r[0]) + int(r[2])):
				in_region[Vector2i(x, y)] = true
	for y in height:
		for x in width:
			if not in_region.has(Vector2i(x, y)):
				void_cells.append([x, y])
	terrain["void"] = void_cells
	out["map"] = {"grid": "hex", "width": width, "height": height, "terrain": terrain}
	out["systems"] = systems
	out["planets"] = planets
	out["discoveries"] = discoveries
	out["wonders"] = wonders
	out["anomalies"] = anomalies
	if not story_sites.is_empty():
		out["story_anomalies"] = story_sites
	# Fleets: "home" -> beside the owner's homeworld; "den" -> beside the owner's base.
	var grid := HexGrid.from_map(out["map"], data.galaxy_terrain)
	for f_def: Dictionary in gen.get("fleets", []):
		var anchor := Vector2i(-1, -1)
		for p: Dictionary in planets:
			if p.get("owner", "") == f_def["owner"]:
				anchor = Vector2i(int(p["at"][0]), int(p["at"][1]))
				break
		if anchor.x < 0:
			continue
		var at := _free_near(grid, anchor, occupied)
		occupied[at] = true
		var fleet := f_def.duplicate(true)
		fleet.erase("at")
		fleet["at"] = [at.x, at.y]
		fleets.append(fleet)
	out["fleets"] = fleets
	var heroes: Array = []
	for h: Dictionary in gen.get("heroes", []):
		var hero := h.duplicate(true)
		if hero.get("planet", "") == "home":
			for p: Dictionary in planets:
				if p.get("owner", "") == hero["owner"]:
					hero["planet"] = p["id"]
					break
		heroes.append(hero)
	out["heroes"] = heroes
	return out


static func _species_of(template: Dictionary, faction_id: String) -> String:
	for f: Dictionary in template.get("factions", []):
		if f["id"] == faction_id:
			return str(f.get("species", ""))
	return ""


## The nearest free passable layout cell to `at` (breadth-first).
static func _free_near(grid: HexGrid, at: Vector2i, occupied: Dictionary) -> Vector2i:
	var start := grid.cell_from_layout(at)
	var seen := {start: true}
	var frontier: Array[Vector2i] = [start]
	var i := 0
	while i < frontier.size() and i < 500:
		var c := frontier[i]
		i += 1
		for n in grid.neighbors(c):
			if seen.has(n) or not grid.is_passable(n):
				continue
			seen[n] = true
			var l := grid.layout_from_cell(n)
			if not occupied.has(l):
				return l
			frontier.append(n)
	return at


static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = arr[i]
		arr[i] = arr[j]
		arr[j] = t
