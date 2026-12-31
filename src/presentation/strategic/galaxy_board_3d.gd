class_name GalaxyBoard3D
extends GalaxyBoard
## The 2.5D galaxy map: translucent hex tiles over the nebula backdrop,
## spinning planets (Planet3D), fleets as small models of their ships
## (Fleet3D), anomaly crystals (Anomaly3D), and unexplored space as a dark
## slab. Names, bars and pips are 2D (GalaxyOverlay3D).
## Grid pixel coordinates map to the XZ plane like on the battle board:
## world = Vector3(px.x, 0, px.y) * SCALE.
##
## Camera (BoardCamera3D): mouse wheel zooms, Q/R or right-drag rotate,
## middle-drag or arrow keys pan. (E is taken by the Empire panel.)

const SCALE := 1.0 / GridMapView.CELL_SIZE
## Where planets and fleets sit inside their hex (back-left / front-right).
const PLANET_OFFSET := Vector3(-0.12, 0, -0.1)
const FLEET_OFFSET := Vector3(0.44, 0, 0.4)
const FOG_HEIGHT := 0.32
const FOG_SHADER := preload("res://src/presentation/shaders/fog_3d.gdshader")
const LANE_SHADER := preload("res://src/presentation/shaders/lane.gdshader")
const CLOUD_SHADER := preload("res://src/presentation/shaders/galaxy_cloud_cover.gdshader")
const NEBULA_SHADER := preload("res://src/presentation/shaders/galaxy_nebula_layer.gdshader")
const NOISE := preload("res://assets/noise/space_noise.png")
## Mask resolution (pixels per world unit) for the high-quality cloud cover and nebulae.
const MASK_PPU := 5.0
## System-scale maps (one star system, every body its own Planet): bodies sit near the middle of
## their hex as one big sphere (Body3D), fleets beside them.
const BODY_OFFSET := Vector3(-0.2, 0, -0.16)
const SYSTEM_FLEET_OFFSET := Vector3(0.52, 0, 0.44)
## A fleet in orbit at a system (galaxy maps): pushed this much further out from the
## system and drawn this much smaller, so it doesn't sit on the star and its name.
const DOCKED_PUSH := 1.3
const DOCKED_SCALE := 0.8

var camera: Camera3D
var fleet_views: Dictionary = {}    # fleet id -> Fleet3D
var planet_views: Dictionary = {}   # planet id -> Planet3D
var anomaly_views: Dictionary = {}  # anomaly id -> Anomaly3D
var discovery_views: Dictionary = {}  # discovery id -> Discovery3D
var wonder_views: Dictionary = {}   # wonder kind -> Wonder3D
var module_views: Dictionary = {}   # hex -> Module3D
var _lanes: MeshInstance3D  # traffic between colonies and the hexes they work
var _lanes_key := ""

var _world: Node3D
var _rig: BoardCamera3D
var _canvas: CanvasLayer
var _fx: Fx3D
var _fx2d: FxLayer
var _overlay_mesh: MeshInstance3D
## The path and the outlines of the active and hovered hexes: redrawn as the mouse moves.
var _hover_mesh: MeshInstance3D
var _lens_source := {}
var _fog_mesh: MeshInstance3D
var _fog_edge_mesh: MeshInstance3D
var _territory_mesh: MeshInstance3D
## High-quality (Forward+) look: sky, cloud cover over unexplored space, volumetric nebulae.
var _hq := false
var _mask_rect := Rect2()  # world x/z covered by the masks
var _explored_tex: ImageTexture
## The explored mask as it was before the last change: the cover melts from one to the other.
var _before_tex: ImageTexture
var _explored_image: Image
var _cloud_mat: ShaderMaterial
var _nebula_mat: ShaderMaterial
var _reveal_tween: Tween
var _mask_drawn := false
var _territory_key := ""

## System-scale map: the sun, orbits and jump gates (SolarSystem3D) of the system on show; null
## on a galaxy map.
var solar: SolarSystem3D
var _fleet_offset := FLEET_OFFSET
## World bounds of the cells on show.
var _lo := Vector3.ZERO
var _hi := Vector3.ZERO

var _move: Array[Vector2i] = []
var _attack: Array[Vector2i] = []
var _path: Array[Vector2i] = []
## Hexes coloured by set_lens (GalaxyOverlay3D writes the numbers on them).
var lens: Dictionary = {}
var _hover: Variant = null
var _active: Variant = null
var _fog_key := ""
var _explored: Dictionary = {}
## cell -> Node3D: nebula puffs (the classic look), hidden while unexplored.
var _decor: Dictionary = {}
## Rocks, ice, crystals: the small scenery of every hex.
var _field: DecorField


## Counts up whenever the map is brought up to date: what is worked out from the state is stale then.
var changes := 0
## Where raiders and relief come in (GalaxyOverlay3D draws them).
var threats: Array = []


func setup(p_engine: GalaxyEngine, p_data: DataRegistry, p_player_faction: String) -> void:
	super.setup(p_engine, p_data, p_player_faction)
	teardown()
	_world = Node3D.new()
	_world.name = "Galaxy3D"
	add_child(_world)
	_hq = BoardGeometry.high_quality()
	var system_scale := engine.is_system_scale()
	_fleet_offset = SYSTEM_FLEET_OFFSET if system_scale else FLEET_OFFSET
	var env := BoardGeometry.build_environment(_world, true, "solar" if system_scale else "galaxy")
	if _hq and system_scale:
		_paint_sky(env)
	_rig = BoardCamera3D.new()
	_rig.pitch = deg_to_rad(55.0)
	_rig.rotate_right_key = KEY_R
	_world.add_child(_rig)
	camera = _rig.camera
	_build_board()
	var lo := Vector3(INF, 0, INF)
	var hi := Vector3(-INF, 0, -INF)
	for c in _cells:
		var w := world(c)
		lo = Vector3(minf(lo.x, w.x), 0, minf(lo.z, w.z))
		hi = Vector3(maxf(hi.x, w.x), 0, maxf(hi.z, w.z))
	_lo = lo
	_hi = hi
	_rig.pivot_limits = Rect2(lo.x, lo.z, hi.x - lo.x, hi.z - lo.z)
	if not _hq:  # (the high-quality sky has stars of its own)
		BoardGeometry.space_scenery(_world, (lo + hi) / 2.0, Vector2(hi.x - lo.x, hi.z - lo.z) / 2.0,
				engine.state.seed_value if shown_system.is_empty() else hash("%d:%s" % [engine.state.seed_value, shown_system]))
	else:
		_build_hq_layers(lo, hi)
	_overlay_mesh = BoardGeometry.mesh_node(_world, BoardGeometry.overlay_material())
	_hover_mesh = BoardGeometry.mesh_node(_world, BoardGeometry.overlay_material())
	_lens_source = {}
	var fog_mat := ShaderMaterial.new()
	fog_mat.shader = FOG_SHADER
	_fog_mesh = BoardGeometry.mesh_node(_world, fog_mat)
	_fog_edge_mesh = BoardGeometry.mesh_node(_world, BoardGeometry.overlay_material())
	if system_scale:
		solar = SolarSystem3D.new()
		_world.add_child(solar)
		if engine.is_sector():
			solar.build(self, engine.system_def(shown_system).get("system", {}), shown_system)
		else:
			solar.build(self)
	for p: Planet in engine.state.planets.values():
		_add_planet_view(p)
	_fx = Fx3D.new()
	_world.add_child(_fx)

	_canvas = CanvasLayer.new()
	_canvas.layer = 0
	add_child(_canvas)
	var overlay := GalaxyOverlay3D.new()
	overlay.board = self
	_canvas.add_child(overlay)
	_fx2d = FxLayer.new()
	_canvas.add_child(_fx2d)


func _add_planet_view(p: Planet) -> void:
	if not shows_cell(p.cell) or planet_views.has(p.id):
		return
	var pv: Planet3D = Body3D.new() if engine.is_system_scale() else Planet3D.new()
	_world.add_child(pv)
	pv.setup(p, data)
	pv.position = body_position(p)
	planet_views[p.id] = pv
	if pv is Body3D:
		(pv as Body3D).aim_light(solar.star_world)


## Every star system hangs in a sky of its own: two nebula colours taken from what fills it.
func _paint_sky(env: Environment) -> void:
	if env.sky == null or not env.sky.sky_material is ShaderMaterial:
		return
	var counts := {}
	var grid := engine.state.grid
	for c in _cells:
		var def := grid.terrain_def(c)
		if def.has("style") and str(def["style"]) != "light":
			counts[grid.terrain_at(c)] = int(counts.get(grid.terrain_at(c), 0)) + 1
	var kinds := counts.keys()
	kinds.sort_custom(func(a: String, b: String) -> bool: return counts[a] > counts[b] or (counts[a] == counts[b] and a < b))
	if kinds.is_empty():
		return
	var first := Color(str(data.galaxy_terrain[kinds[0]]["color"]))
	var second := Color(str(data.galaxy_terrain[kinds[mini(1, kinds.size() - 1)]].get("accent", "#4060c0")))
	var mat := env.sky.sky_material as ShaderMaterial
	mat.set_shader_parameter("nebula_a", Color(0.10, 0.16, 0.42).lerp(second * 0.6, 0.45))
	mat.set_shader_parameter("nebula_b", Color(0.30, 0.10, 0.34).lerp(first * 0.55, 0.6))
	mat.set_shader_parameter("nebula_strength", 0.32)  # a backdrop, not a sight of its own
	mat.set_shader_parameter("star_light", 0.3)
	mat.set_shader_parameter("seed", float(absi(hash("%d:%s" % [engine.state.seed_value, shown_system])) % 970) * 0.013)


func teardown() -> void:
	fleet_views.clear()
	wonder_views.clear()
	module_views.clear()
	_lanes = null
	_lanes_key = ""
	lens = {}
	_nebula_mat = null
	_explored_tex = null
	_explored_image = null
	_mask_drawn = false
	_synced = false
	planet_views.clear()
	solar = null
	anomaly_views.clear()
	discovery_views.clear()
	_fog_key = ""
	_territory_key = ""
	_explored = {}
	_decor.clear()
	_field = null
	if _world != null:
		_world.queue_free()
		_world = null
	if _canvas != null:
		_canvas.queue_free()
		_canvas = null
	camera = null
	_rig = null


# --- Coordinates and construction --------------------------------------------

func world(cell: Vector2i, y: float = 0.0) -> Vector3:
	var p := engine.state.grid.to_pixel(cell, GridMapView.CELL_SIZE) * SCALE
	return Vector3(p.x, y, p.y)


## Where a planet's view stands on the board (a system sits back-left in its hex; a body of a
## system-scale map near the middle).
## Where a fleet in this cell is drawn.
func fleet_spot(cell: Vector2i) -> Vector3:
	return world(cell) + _fleet_offset * (DOCKED_PUSH if _docked(cell) else 1.0)


func _docked(cell: Vector2i) -> bool:
	return not engine.is_system_scale() and engine.state.planet_at(cell) != null


func body_position(p: Planet) -> Vector3:
	return world(p.cell) + (BODY_OFFSET if engine.is_system_scale() else PLANET_OFFSET)


func _cell_poly(cell: Vector2i, inset: float = 1.0) -> PackedVector3Array:
	var center := world(cell)
	var out := PackedVector3Array()
	for p in engine.state.grid.cell_polygon(cell, GridMapView.CELL_SIZE):
		var w := Vector3(p.x * SCALE, 0, p.y * SCALE)
		out.append(center + (w - center) * inset)
	return out


func _build_board() -> void:
	var grid := engine.state.grid
	var glass := SurfaceTool.new()
	glass.begin(Mesh.PRIMITIVE_TRIANGLES)
	var polys: Array = []
	var rift := BoardGeometry.buffer()
	_field = DecorField.new()
	_world.add_child(_field)
	for c in _cells:
		var terrain := grid.terrain_def(c)
		if grid.terrain_at(c) in ["star", "jump_point", "void", "landmark"]:
			continue  # the sun and the dormant gates are SolarSystem3D's; the void between lanes stays empty
		if not terrain.get("passable", true):
			# A rift: a dark well with a faint violet lip.
			BoardGeometry.fill_poly(rift, _cell_poly(c, 1.0), Color(0.0, 0.0, 0.01, 0.92), -0.03)
			BoardGeometry.outline(rift, _cell_poly(c, 0.92), -0.02, 0.05, Color(0.45, 0.25, 0.7, 0.45))
			continue
		# Open space stays open: only terrain gets a tint; borders show who owns what.
		# (High quality: nebulae and storms are volumetric clouds instead.)
		if terrain.has("color") and not _hq:
			var fill := Color(terrain["color"])
			fill.a = 0.16
			BoardGeometry.prism(glass, _cell_poly(c, 0.95), -0.02, 0.0, fill.darkened(0.3), fill)
		polys.append(_cell_poly(c, 0.95))
		RegionProps.fill(_field, terrain, c, world(c), hash(c) & 0x7fffffff, _hq)
		if terrain.has("color") and terrain.get("move_cost", 1) > 1 and terrain.get("decoration", "") != "rocks" \
				and not _hq and grid.terrain_at(c) != "corona":
			var puffs := Node3D.new()
			BoardGeometry.nebula_puffs(puffs, world(c), Color(terrain["color"]).lightened(0.1), hash(c) + 7)
			_world.add_child(puffs)
			_decor[c] = puffs
	BoardGeometry.mesh_node(_world, BoardGeometry.tile_material(true)).mesh = glass.commit()
	BoardGeometry.mesh_node(_world, BoardGeometry.line_material(0.055 if _hq else 0.05)).mesh = BoardGeometry.grid_lines(polys, 0.005)
	BoardGeometry.mesh_node(_world, BoardGeometry.overlay_material()).mesh = BoardGeometry.commit(rift)
	_territory_mesh = BoardGeometry.mesh_node(_world, BoardGeometry.overlay_material())


## Civ-style borders: each owned system claims its hex and the ring around it
## (nearest system wins), drawn as a faint wash with a crisp edge in the
## owner's color. Rebuilt only when ownership changes.
func _draw_territory(visible_now: Dictionary = {}) -> void:
	var owners := PackedStringArray()
	var known := {}  # planet id -> owner as the player knows it (intel)
	for id: String in planet_views:
		var p: Planet = engine.state.planets[id]
		known[p.id] = engine.known_owner(player_faction, p, visible_now) if not visible_now.is_empty() else p.owner
		owners.append(p.id + "=" + str(known[p.id]) + ":" + engine.gate_kind(p))
	var key := ",".join(owners)
	if key == _territory_key or _territory_mesh == null:
		return
	_territory_key = key
	var grid := engine.state.grid
	var claim: Dictionary = {}  # cell -> [owner, distance]
	for id: String in known:
		var p: Planet = engine.state.planets[id]
		var p_owner: String = known[id]
		if p_owner in ["", "?"]:
			continue
		var around := grid.neighbors(p.cell)
		around.append(p.cell)
		for c in around:
			if not grid.terrain_def(c).get("passable", true):
				continue
			var d := grid.distance(c, p.cell)
			if not claim.has(c) or d < int(claim[c][1]):
				claim[c] = [p_owner, d]
	var buf := BoardGeometry.buffer()
	for c: Vector2i in claim:
		var owner: String = claim[c][0]
		var color := Palette.team_color(engine.state.faction(owner)["team"])
		BoardGeometry.fill_poly(buf, _cell_poly(c, 1.0), Color(color, 0.035 if _hq else 0.07), 0.004)
		var poly := _cell_poly(c, 1.0)
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			var outside := world(c) + ((a + b) / 2.0 - world(c)) * 1.6
			var n := grid.from_pixel(Vector2(outside.x, outside.z) / SCALE, GridMapView.CELL_SIZE)
			if claim.has(n) and claim[n][0] == owner:
				continue
			# Pull the edge slightly inside so two neighbors' borders sit side by side.
			var ia := a + (world(c) - a) * 0.04
			var ib := b + (world(c) - b) * 0.04
			BoardGeometry.ribbon(buf, Vector3(ia.x, 0.008, ia.z), Vector3(ib.x, 0.008, ib.z), 0.035, Color(color.lightened(0.15), 0.75))
	# Jump Gates: a cyan ring (above the cloud cover).
	for id: String in known:
		var p: Planet = engine.state.planets[id]
		var kind := engine.gate_kind(p)
		if kind.is_empty() or str(known[p.id]) == "?":
			continue  # a Jump Gate shows once you've scouted the system
		var ring_color := Color(0.4, 0.95, 1.0, 0.85)
		var ring := BoardGeometry.disc(world(p.cell, FOG_HEIGHT + 0.04), 0.78, 24)
		BoardGeometry.outline(buf, ring, FOG_HEIGHT + 0.04, 0.06, ring_color)
		BoardGeometry.outline(buf, BoardGeometry.disc(world(p.cell, FOG_HEIGHT + 0.04), 0.9, 24), FOG_HEIGHT + 0.04, 0.16, Color(ring_color, 0.15))
	_territory_mesh.mesh = BoardGeometry.commit(buf)


# --- High-quality layers (Forward+) -------------------------------------------

## A cloud-cover quad over the whole map (unexplored space) and one quiet wash of colour under the hexes
## for what fills space, both driven by world-space masks.
func _build_hq_layers(lo: Vector3, hi: Vector3) -> void:
	_mask_rect = Rect2(Vector2(lo.x, lo.z), Vector2(hi.x - lo.x, hi.z - lo.z)).grow(2.0)
	# What fills space, as three textures (see galaxy_nebula_layer.gdshader): main colour and density,
	# second colour, and features. Colours are premultiplied so neighbours melt into each other.
	var grid := engine.state.grid
	var region := _paint_mask(func(c: Vector2i) -> Color:
		var t := grid.terrain_def(c)
		if (not t.has("style") and grid.terrain_at(c) != "asteroid_belt") or t.get("style", "") == "light":
			return Color(0, 0, 0, 0)
		var d := float(t.get("density", 0.35))
		var col := Color(str(t["color"])) if t.has("style") else Color("8a5f3a")
		return Color(col.r * d, col.g * d, col.b * d, d), Color(0, 0, 0, 0))
	_soften(region)
	var region_tex := ImageTexture.create_from_image(region)
	var accent := _paint_mask(func(c: Vector2i) -> Color:
		var t := grid.terrain_def(c)
		if (not t.has("style") and grid.terrain_at(c) != "asteroid_belt") or t.get("style", "") == "light":
			return Color(0, 0, 0, 0)
		var d := float(t.get("density", 0.35))
		var col := Color(str(t.get("accent", "#c08a55")))
		return Color(col.r * d, col.g * d, col.b * d, d), Color(0, 0, 0, 0))
	_soften(accent)
	var accent_tex := ImageTexture.create_from_image(accent)
	var feature_tex := ImageTexture.create_from_image(_paint_mask(func(c: Vector2i) -> Color:
		match str(grid.terrain_def(c).get("style", "")):
			"storm":
				return Color(1, 0, 0, 0)
			"ember":
				return Color(0, 1, 0, 0)
		return Color(0, 0, 0, 0), Color(0, 0, 0, 0)))
	_explored_image = _paint_mask(func(_c: Vector2i) -> Color: return Color(0, 0, 0, 1))
	_explored_tex = ImageTexture.create_from_image(_explored_image)
	_before_tex = ImageTexture.create_from_image(_explored_image)
	var bounds := Vector4(_mask_rect.position.x, _mask_rect.position.y, _mask_rect.size.x, _mask_rect.size.y)

	var quad := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = _mask_rect.size + Vector2(60, 60)  # past the edges: the uncharted beyond the map
	quad.mesh = plane
	quad.position = Vector3(_mask_rect.get_center().x, FOG_HEIGHT, _mask_rect.get_center().y)
	_cloud_mat = ShaderMaterial.new()
	_cloud_mat.shader = CLOUD_SHADER
	_cloud_mat.set_shader_parameter("mask", _explored_tex)
	_cloud_mat.set_shader_parameter("mask_before", _before_tex)
	_cloud_mat.set_shader_parameter("noise_tex", NOISE)
	# Blurred, so what shines through the cover is a hint and not a map.
	region.resize(maxi(2, region.get_width() / 14), maxi(2, region.get_height() / 14), Image.INTERPOLATE_LANCZOS)
	region.resize(region.get_width() * 4, region.get_height() * 4, Image.INTERPOLATE_CUBIC)
	_cloud_mat.set_shader_parameter("rumour_tex", ImageTexture.create_from_image(region))
	_cloud_mat.set_shader_parameter("rumour", 1.0)
	_cloud_mat.set_shader_parameter("bounds", bounds)
	quad.material_override = _cloud_mat
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(quad)

	# The regions themselves: one wash of colour under the hexes, on a dark plate.
	var star := world(_star_cell())
	var reach := 0.0
	for c in _cells:
		if grid.terrain_def(c).get("style", "") == "light":
			reach = maxf(reach, world(c).distance_to(star))
	var wash := MeshInstance3D.new()
	var sheet := PlaneMesh.new()
	sheet.size = _mask_rect.size
	wash.mesh = sheet
	wash.position = Vector3(_mask_rect.get_center().x, -0.12, _mask_rect.get_center().y)
	_nebula_mat = ShaderMaterial.new()
	_nebula_mat.shader = NEBULA_SHADER
	_nebula_mat.render_priority = -10  # under everything else on the board
	_nebula_mat.set_shader_parameter("noise_tex", NOISE)
	_nebula_mat.set_shader_parameter("region_tex", region_tex)
	_nebula_mat.set_shader_parameter("accent_tex", accent_tex)
	_nebula_mat.set_shader_parameter("feature_tex", feature_tex)
	_nebula_mat.set_shader_parameter("explored_mask", _explored_tex)
	_nebula_mat.set_shader_parameter("explored_before", _before_tex)
	_nebula_mat.set_shader_parameter("sun", Vector3(star.x, star.z, maxf(reach, 3.0) * 1.35))
	_nebula_mat.set_shader_parameter("bounds", bounds)
	wash.material_override = _nebula_mat
	wash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(wash)


func _star_cell() -> Vector2i:
	for c in _cells:
		if engine.state.grid.terrain_at(c) == "star":
			return c
	return Vector2i.ZERO


## Smears a painted mask by about a third of a hex, so regions fade out instead of ending.
func _soften(img: Image) -> void:
	var size := img.get_size()
	img.resize(maxi(2, size.x / 4), maxi(2, size.y / 4), Image.INTERPOLATE_BILINEAR)
	img.resize(size.x, size.y, Image.INTERPOLATE_CUBIC)


## An image over _mask_rect: each pixel gets fn(cell under it), or `off` off the map.
func _paint_mask(fn: Callable, off: Color = Color(0, 0, 0, 1)) -> Image:
	var grid := engine.state.grid
	var w := maxi(8, int(_mask_rect.size.x * MASK_PPU))
	var h := maxi(8, int(_mask_rect.size.y * MASK_PPU))
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(off)
	var painted := {}  # cell -> colour: fn runs once per hex, not once per pixel
	for y in h:
		for x in w:
			var p := _mask_rect.position + Vector2(x + 0.5, y + 0.5) / MASK_PPU
			var c := grid.from_pixel(p / SCALE, GridMapView.CELL_SIZE)
			if not _cell_set.has(c):
				continue
			if not painted.has(c):
				painted[c] = fn.call(c)
			img.set_pixel(x, y, painted[c])
	return img


func _update_explored_mask(explored: Dictionary, visible_now: Dictionary) -> void:
	if _explored_tex == null:
		return
	var fresh := _explored_image.get_used_rect().size == Vector2i.ZERO or not _mask_drawn
	_before_tex.update(_explored_image)
	_explored_image = _paint_mask(func(c: Vector2i) -> Color:
		return Color(1.0 if explored.has(c) else 0.0, 1.0 if visible_now.has(c) else 0.0, 0.0, 1.0))
	_explored_tex.update(_explored_image)
	if _reveal_tween != null:
		_reveal_tween.kill()
		_reveal_tween = null
	if fresh or not is_inside_tree():
		_mask_drawn = true
		_set_reveal(1.0)
		return
	# The cover melts away from what was just charted.
	_set_reveal(0.0)
	_reveal_tween = create_tween()
	_reveal_tween.tween_method(_set_reveal, 0.0, 1.0, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _set_reveal(t: float) -> void:
	if _cloud_mat != null:
		_cloud_mat.set_shader_parameter("reveal", t)
	if _nebula_mat != null:
		_nebula_mat.set_shader_parameter("reveal", t)


# --- Sync ---------------------------------------------------------------------

func sync(visible_now: Dictionary, explored: Dictionary, selected_fleet: String) -> void:
	super.sync(visible_now, explored, selected_fleet)
	changes += 1
	_set_fog(explored, visible_now)
	_draw_territory(visible_now)
	if engine.is_sector():
		solar.set_waking(engine.gate_activity(player_faction).has(shown_system))
	# Only what is in the system on show has a view; fleets that jumped away lose theirs.
	for id: String in fleet_views.keys():
		if not engine.state.fleets.has(id) or not shows_cell(engine.state.fleets[id].cell):
			fleet_views[id].queue_free()
			fleet_views.erase(id)
	for fleet: Fleet in engine.state.fleets.values():
		if not shows_cell(fleet.cell):
			continue
		var view: Fleet3D = fleet_views.get(fleet.id)
		if view == null:
			view = Fleet3D.new()
			_world.add_child(view)
			var faction := engine.state.faction(fleet.owner)
			view.setup(fleet, faction["team"], data, fleet.owner == player_faction, faction.get("species", ""),
					Fleet.model_variant(faction))
			fleet_views[fleet.id] = view
		view.refresh(fleet, data, engine.fleet_speed(fleet))
		view.position = fleet_spot(fleet.cell)
		# In orbit at a system: a little smaller and further out, clear of the star and its name.
		view.scale = Vector3.ONE * (DOCKED_SCALE if _docked(fleet.cell) else 1.0)
		view.visible = not fleet.in_transit() and engine.can_see_fleet(player_faction, fleet, visible_now)
		view.set_selected(fleet.id == selected_fleet)
	for id: String in planet_views.keys():
		if not engine.state.planets.has(id):
			planet_views[id].queue_free()
			planet_views.erase(id)
	for p: Planet in engine.state.planets.values():
		if shows_cell(p.cell) and not planet_views.has(p.id):
			_add_planet_view(p)  # founded since the board was built
	for id: String in planet_views:
		var p: Planet = engine.state.planets[id]
		planet_views[p.id].refresh(p, engine.state, engine.known_owner(player_faction, p, visible_now),
				engine.intel_level(player_faction, p, visible_now) != "charted")
		_show(planet_views[p.id], engine.is_found(player_faction, p))
		# Planets are charted: unexplored ones rest on top of the fog.
		planet_views[p.id].position.y = 0.0 if explored.has(p.cell) else FOG_HEIGHT
	_sync_modules(explored, visible_now)
	for id: String in anomaly_views.keys():
		if not engine.state.anomalies.has(id):
			anomaly_views[id].queue_free()
			anomaly_views.erase(id)
	for a: Dictionary in engine.state.anomalies.values():
		if not shows_cell(a["cell"]):
			continue
		var av: Anomaly3D = anomaly_views.get(a["id"])
		if av == null:
			av = Anomaly3D.new()
			_world.add_child(av)
			anomaly_views[a["id"]] = av
		av.setup(a)
		av.position = world(a["cell"]) + PLANET_OFFSET
		av.visible = explored.has(a["cell"])
	for id: String in discovery_views.keys():
		if not engine.state.discoveries.has(id):
			discovery_views[id].queue_free()
			discovery_views.erase(id)
	for d: Dictionary in engine.state.discoveries.values():
		if not shows_cell(d["cell"]):
			continue
		var dv: Discovery3D = discovery_views.get(d["id"])
		if dv == null:
			dv = Discovery3D.new()
			_world.add_child(dv)
			dv.setup(d, data)
			discovery_views[d["id"]] = dv
		dv.position = world(d["cell"])
		_show(dv, explored.has(d["cell"]))
	for w: Dictionary in engine.state.wonders.values():
		if not shows_cell(w["cell"]) or not explored.has(w["cell"]) or wonder_views.has(w["kind"]):
			continue
		var wv := Wonder3D.new()
		_world.add_child(wv)
		wv.setup(w["kind"], data, _hq)
		wv.position = world(w["cell"])
		wonder_views[w["kind"]] = wv
		wv.visible = false
		_show(wv, true)
	if solar != null:
		solar.show_found(engine, player_faction)
	_synced = true


## Modules on their hexes (what's being built stands in scaffolding), and the traffic of every
## colony: lanes of little lights to the hexes its people work and to its modules.
func _sync_modules(explored: Dictionary, visible_now: Dictionary) -> void:
	if not HexRules.enabled(engine):
		return
	var want := {}
	var standing := ModuleRules.all(engine)
	for c: Vector2i in standing:
		var m: Dictionary = standing[c]
		var home: Planet = engine.state.planets[m["planet"]]
		if shows_cell(c) and explored.has(c) and (home.owner == player_faction or visible_now.has(c) or module_views.has(c)):
			want[c] = {"id": m["id"], "owner": home.owner, "built": true}
	for p: Planet in engine.state.planets_of(player_faction):
		if p.queue.get("kind", "") == ModuleRules.KIND and not str(p.queue.get("body", "")).is_empty():
			var c := ModuleRules.cell_of(p.queue["body"])
			if shows_cell(c) and not want.has(c):
				want[c] = {"id": p.queue["item"], "owner": p.owner, "built": false}
	for c: Vector2i in module_views.keys():
		var key := "" if not want.has(c) else "%s|%s|%s" % [want[c]["id"], want[c]["owner"], want[c]["built"]]
		if module_views[c].key != key:
			module_views[c].queue_free()
			module_views.erase(c)
	for c: Vector2i in want:
		if not module_views.has(c):
			var view := Module3D.new()
			_world.add_child(view)
			view.setup(want[c]["id"], want[c]["owner"], want[c]["built"], data,
					Palette.team_color(engine.state.faction(want[c]["owner"]).get("team", 0)))
			view.position = world(c)
			module_views[c] = view
			if _synced:
				view.pop_in()
	# What floats in a hex makes way for the world, or the module, that is there.
	var clear := func(c: Vector2i) -> bool: return explored.has(c) and not want.has(c) and engine.state.planet_at(c) == null
	_field.show_where(clear)
	for c: Vector2i in _decor:
		_decor[c].visible = clear.call(c)
	_draw_lanes(explored)


func _draw_lanes(explored: Dictionary) -> void:
	var parts := PackedStringArray()
	var runs: Array = []
	for p: Planet in engine.state.planets_of(player_faction):
		if not shows_cell(p.cell) or not p.has_colony():
			continue
		var color := Palette.team_color(engine.state.faction(p.owner).get("team", 0))
		for c: Vector2i in HexRules.worked(engine, p)["cells"]:
			runs.append([p.cell, c, Color(0.95, 0.9, 0.75) * 0.55, 1.0])
			parts.append("%s-%s" % [p.cell, c])
		for m: Dictionary in ModuleRules.modules_of(p):
			var c := ModuleRules.cell_of(m["at"])
			runs.append([p.cell, c, color.lightened(0.25), 2.0])
			parts.append("%s=%s" % [p.cell, c])
	var key := "|".join(parts)
	if key == _lanes_key and _lanes != null:
		return
	_lanes_key = key
	if _lanes == null:
		_lanes = MeshInstance3D.new()
		_lanes.material_override = SpaceKit.shader_material(LANE_SHADER, {})
		_lanes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_world.add_child(_lanes)
	if runs.is_empty():
		_lanes.mesh = null
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for run: Array in runs:
		var a := world(run[0], 0.1) + (BODY_OFFSET if engine.is_system_scale() else Vector3.ZERO)
		var b := world(run[1], 0.1)
		var flat := (b - a)
		var length := flat.length()
		var side := Vector3(-flat.z, 0, flat.x).normalized() * 0.05 * (0.7 + 0.3 * float(run[3]))
		var steps := 10
		for i in steps:
			var t0 := float(i) / steps
			var t1 := float(i + 1) / steps
			var p0 := a.lerp(b, t0) + Vector3(0, sin(t0 * PI) * 0.18, 0)
			var p1 := a.lerp(b, t1) + Vector3(0, sin(t1 * PI) * 0.18, 0)
			for v: Array in [[p0 - side, t0, 0.0], [p1 - side, t1, 0.0], [p1 + side, t1, 1.0], [p0 - side, t0, 0.0], [p1 + side, t1, 1.0], [p0 + side, t0, 1.0]]:
				st.set_color(run[2])
				st.set_uv(Vector2(float(v[1]) * length, float(v[2])))
				st.set_uv2(Vector2(float(v[1]), float(run[3])))
				st.set_normal(Vector3.UP)
				st.add_vertex(v[0])
	_lanes.mesh = st.commit()


var _synced := false


## Shows or hides a thing on the map; one that appears while you watch swells into place.
func _show(view: Node3D, on: bool) -> void:
	if view.visible == on:
		return
	view.visible = on
	if on and _synced and is_inside_tree():
		var full := view.scale
		view.scale = full * 0.05
		create_tween().tween_property(view, "scale", full, 0.9).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.25)


## Unexplored space is a dark slab with a soft rim; explored cells out of
## sensor range are dimmed.
func _set_fog(explored: Dictionary, visible_now: Dictionary) -> void:
	# Only what changed here: exploring another system doesn't redraw this one.
	var known_here := _cells.filter(func(c: Vector2i) -> bool: return explored.has(c))
	var seen_here := _cells.filter(func(c: Vector2i) -> bool: return visible_now.has(c))
	var key := "%d:%d" % [known_here.size(), hash(seen_here)]
	if key == _fog_key:
		return
	_fog_key = key
	_explored = explored
	if _hq:
		_update_explored_mask(explored, visible_now)
		return
	var grid := engine.state.grid
	var solid := BoardGeometry.buffer()
	var edges := BoardGeometry.buffer()
	var top := Color.WHITE
	var side := Color(0.55, 0.6, 0.75)
	for c in _cells:
		var poly := _cell_poly(c, 1.0)
		if not explored.has(c):
			BoardGeometry.fill_poly(solid, poly, top, FOG_HEIGHT)
			# Faint hex outlines: "charted grid, unknown contents" rather than open space.
			BoardGeometry.outline(edges, _cell_poly(c, 0.96), FOG_HEIGHT + 0.003, 0.025, Color(0.32, 0.45, 0.8, 0.07))
			for i in poly.size():
				var a := poly[i]
				var b := poly[(i + 1) % poly.size()]
				var outside := world(c) + ((a + b) / 2.0 - world(c)) * 1.6
				var n := grid.from_pixel(Vector2(outside.x, outside.z) / SCALE, GridMapView.CELL_SIZE)
				if shows_cell(n) and not explored.has(n):
					continue
				_wall(solid, a, b, -0.05, FOG_HEIGHT, side)
				BoardGeometry.ribbon(edges, Vector3(a.x, FOG_HEIGHT + 0.004, a.z), Vector3(b.x, FOG_HEIGHT + 0.004, b.z),
						0.05, Color(0.35, 0.5, 0.85, 0.2))
		elif not visible_now.has(c):
			BoardGeometry.fill_poly(edges, _cell_poly(c, 0.95), Color(0.0, 0.0, 0.03, 0.45), 0.012)
	_fog_mesh.mesh = BoardGeometry.commit(solid)
	_fog_edge_mesh.mesh = BoardGeometry.commit(edges)


func _wall(buf: Dictionary, a: Vector3, b: Vector3, y0: float, y1: float, color: Color) -> void:
	for v in [Vector3(a.x, y0, a.z), Vector3(b.x, y0, b.z), Vector3(b.x, y1, b.z),
			Vector3(a.x, y0, a.z), Vector3(b.x, y1, b.z), Vector3(a.x, y1, a.z)]:
		buf["c"].append(color)
		buf["v"].append(v)


# --- Fleets, planets, effects ------------------------------------------------

func is_fleet_shown(fleet_id: String) -> bool:
	return fleet_views.has(fleet_id) and fleet_views[fleet_id].visible


func move_fleet(fleet_id: String, path: Array) -> void:
	var view: Fleet3D = fleet_views.get(fleet_id)
	if view == null:
		return
	view.visible = true
	var points: Array[Vector3] = []
	for i in range(1, path.size()):
		points.append(fleet_spot(path[i]))
	await _animate(view, view.move_along.bind(points))


func destroy_fleet(fleet_id: String) -> void:
	var view: Fleet3D = fleet_views.get(fleet_id)
	if view == null or not view.visible:
		return
	_fx.explode(view.aim_point(), 0.8)
	_fx2d.play_sound("explosion")
	_rig.shake(0.25)
	await _animate(view, view.play_destroyed)


func refresh_planet(planet_id: String) -> void:
	if not planet_views.has(planet_id):
		return  # in another system
	changes += 1
	var planet: Planet = engine.state.planets[planet_id]
	planet_views[planet_id].refresh(planet, engine.state, engine.known_owner(player_faction, planet),
			engine.intel_level(player_faction, planet) != "charted")


func float_text_at_fleet(fleet_id: String, text: String, color: Color) -> void:
	if fleet_views.has(fleet_id):
		var view: Fleet3D = fleet_views[fleet_id]
		_float_text(view.global_position + Vector3(0, view.label_height, 0), text, color)


func float_text_at_planet(planet_id: String, text: String, color: Color) -> void:
	if not planet_views.has(planet_id):
		return  # in another system
	var view: Planet3D = planet_views[planet_id]
	_float_text(view.global_position + Vector3(0, view.label_height, 0), text, color)


func _float_text(at: Vector3, text: String, color: Color) -> void:
	if camera != null and not camera.is_position_behind(at):
		_fx2d.float_text(camera.unproject_position(at) + Vector2(0, -12), text, color)


func pulse(cell: Vector2i, color: Color) -> void:
	if not shows_cell(cell):
		return
	_fx.play("self", world(cell, 0.4), world(cell, 0.4), color, 0.0)


# --- Highlights ---------------------------------------------------------------

func set_highlights(move: Array[Vector2i], attack: Array[Vector2i], path: Array[Vector2i]) -> void:
	_move = _only_shown(move)
	_attack = _only_shown(attack)
	_path = _only_shown(path)
	_redraw_overlays()
	_redraw_hover()


func set_marks(move: Array[Vector2i], attack: Array[Vector2i], path: Array[Vector2i], active: Variant, hover: Variant) -> void:
	_active = active
	_hover = hover
	set_highlights(move, attack, path)


func set_hover_path(cell: Variant, path: Array[Vector2i]) -> void:
	_hover = cell
	_path = _only_shown(path)
	_redraw_hover()


func cell_of_view(view: Node3D) -> Vector2i:
	return engine.state.grid.from_pixel(Vector2(view.position.x, view.position.z) / SCALE, GridMapView.CELL_SIZE)


func set_lens(p_lens: Dictionary) -> void:
	if (p_lens.is_empty() and lens.is_empty()) or is_same(p_lens, _lens_source):
		return
	_lens_source = p_lens
	lens = {}
	for c: Vector2i in p_lens:
		if shows_cell(c):
			lens[c] = p_lens[c]
	_redraw_overlays()


func set_threats(p_threats: Array) -> void:
	threats = p_threats


func set_hover(cell: Variant) -> void:
	_hover = cell
	_redraw_hover()


## The hovered cell (null if none): the overlay shows full names there.
func hover_cell() -> Variant:
	return _hover


## Camera distance (zoom): labels get fuller as you zoom in.
func zoom_distance() -> float:
	return _rig.distance if _rig != null else 0.0


func set_active_cell(cell: Variant) -> void:
	_active = cell
	_redraw_overlays()
	_redraw_hover()


func set_selected_fleet(fleet_id: String) -> void:
	for id: String in fleet_views:
		fleet_views[id].set_selected(id == fleet_id)


func _redraw_overlays() -> void:
	if _overlay_mesh == null:
		return
	var buf := BoardGeometry.buffer()
	var y := 0.02
	for c: Vector2i in lens:
		var l: Dictionary = lens[c]
		var lc: Color = l.get("color", Color.WHITE)
		var a := float(l.get("alpha", 0.2))
		if a > 0.0:
			BoardGeometry.fill_poly(buf, _cell_poly(c, 0.93), Color(lc, a), y - 0.004)
		if l.get("outline", false):
			BoardGeometry.outline(buf, _cell_poly(c, 0.93), y + 0.004, 0.045, Color(lc.lightened(0.2), 0.9))
	# Movement range: a light wash with a crisp outline around its edge.
	var in_range: Dictionary = {}
	for c in _move:
		in_range[c] = true
	if _active != null:
		in_range[_active] = true
	for c in _move:
		BoardGeometry.fill_poly(buf, _cell_poly(c, 1.0), Color(Palette.REACHABLE, 0.025 if _hq else 0.06), y)
	for c: Vector2i in in_range:
		var poly := _cell_poly(c, 1.0)
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			var outside := world(c) + ((a + b) / 2.0 - world(c)) * 1.6
			var n := engine.state.grid.from_pixel(Vector2(outside.x, outside.z) / SCALE, GridMapView.CELL_SIZE)
			if not in_range.has(n):
				BoardGeometry.ribbon(buf, Vector3(a.x, y + 0.003, a.z), Vector3(b.x, y + 0.003, b.z), 0.03, Color(Palette.REACHABLE, 0.55))
	for c in _attack:
		BoardGeometry.fill_poly(buf, _cell_poly(c, 0.9), Color(Palette.TARGET, 0.32), y + 0.002)
	_overlay_mesh.mesh = BoardGeometry.commit(buf)


func _redraw_hover() -> void:
	if _hover_mesh == null:
		return
	var buf := BoardGeometry.buffer()
	var y := 0.02
	for i in range(1, _path.size()):
		BoardGeometry.ribbon(buf, world(_path[i - 1], y + 0.01), world(_path[i], y + 0.01), 0.07, Palette.PATH)
	if not _path.is_empty():
		BoardGeometry.fill_poly(buf, BoardGeometry.disc(world(_path[_path.size() - 1], y + 0.012), 0.14), Palette.PATH)
	if _active != null:
		BoardGeometry.outline(buf, _cell_poly(_active, 0.95), y + 0.015, 0.07, Palette.ACTIVE)
	if _hover != null:
		BoardGeometry.outline(buf, _cell_poly(_hover, 0.95), y + 0.016, 0.05, Palette.HOVER)
	_hover_mesh.mesh = BoardGeometry.commit(buf)


# --- Camera and input ---------------------------------------------------------

## Another system is another map: its board is built afresh, framed like the last one was, so
## switching keeps your angle and zoom.
func show_system(system_id: String) -> bool:
	var old := _rig
	var area := old.get_area() if old != null else Rect2()
	if not super.show_system(system_id):
		return false
	if old != null and area.size != Vector2.ZERO:
		_rig.pitch = old.pitch
		_rig.yaw = old.yaw
		frame_system(area)
	return true


## Frames the whole map (one star system in a sector).
func frame_system(area: Rect2) -> void:
	_limit_zoom(area)
	_rig.fit(_lo, _hi, area, Vector2(2.0, 1.5))


## Zooming out stops a little past the point where the whole map is on screen.
func _limit_zoom(area: Rect2) -> void:
	_rig.max_distance = _rig.fit_distance(_lo, _hi, area, Vector2(2.0, 1.5)) * 1.15


## Switches to the cell's star system if need be, and glides the camera to `cell` when it's off
## screen or near the edge of the map area.
func focus_cell(cell: Vector2i) -> void:
	if _rig == null or not _rig.camera.is_inside_tree():
		return
	if not shows_cell(cell):
		var zoom := _rig.distance
		if not show_system(engine.system_at(cell)):
			return  # in transit: nowhere to look
		# Straight there: a glide only makes sense within one map.
		_rig.distance = minf(zoom, _rig.max_distance)
		_rig.pivot = world(cell)
		_rig.update()
		return
	var at := world(cell)
	var area := _rig.get_area()
	if not _rig.camera.is_position_behind(at) and area.size != Vector2.ZERO:
		var inner := area.grow_individual(-area.size.x * 0.15, -area.size.y * 0.15, -area.size.x * 0.15, -area.size.y * 0.15)
		if inner.has_point(_rig.camera.unproject_position(at)):
			return
	var tw := _rig.create_tween()
	tw.tween_method(func(p: Vector3) -> void:
		_rig.pivot = p
		_rig.update(), _rig.pivot, Vector3(at.x, 0.0, at.z), 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)

func center_on_pixel(pixel: Vector2) -> void:
	if _rig == null:
		return
	_rig.pivot = _rig.clamp_pivot(Vector3(pixel.x * SCALE, 0.0, pixel.y * SCALE))
	_rig.update()


func view_polygon() -> PackedVector2Array:
	var out := PackedVector2Array()
	if _rig == null or not _rig.camera.is_inside_tree():
		return out
	var area := _rig.get_area()
	if area.size == Vector2.ZERO:
		return out
	for corner in [area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)]:
		var origin := _rig.camera.project_ray_origin(corner)
		var dir := _rig.camera.project_ray_normal(corner)
		if dir.y > -0.02:
			dir.y = -0.02  # a corner above the horizon: clamp to far away
		var t := -origin.y / dir.y
		var hit := origin + dir * minf(t, 400.0)
		out.append(Vector2(hit.x, hit.z) / SCALE)
	return out


func cell_at_mouse() -> Variant:
	if _rig == null:
		return null
	var hit: Variant = _rig.pick(0.0)
	if hit == null:
		return null
	var cell := engine.state.grid.from_pixel(Vector2(hit.x, hit.z) / SCALE, GridMapView.CELL_SIZE)
	return cell if shows_cell(cell) else null


## Frames what the player has explored of the map (plus a margin) rather than all of it, so the
## game opens close to home; zoom out to see the whole system.
func fit(area: Rect2) -> void:
	if _rig == null:
		return
	_limit_zoom(area)
	var lo := Vector3(INF, 0, INF)
	var hi := Vector3(-INF, 0, -INF)
	for c in _cells:
		var w := world(c)
		if _explored.has(c):
			lo = Vector3(minf(lo.x, w.x), 0, minf(lo.z, w.z))
			hi = Vector3(maxf(hi.x, w.x), 0, maxf(hi.z, w.z))
	if lo.x == INF:
		lo = _lo
		hi = _hi
	# At least ~9 x 6 hexes, but never more than the map.
	var min_size := Vector3(12.0, 0, 7.0)
	var center := (lo + hi) / 2.0
	var half := Vector3(maxf(hi.x - lo.x + 2.0, min_size.x), 0, maxf(hi.z - lo.z + 2.0, min_size.z)) / 2.0
	half = Vector3(minf(half.x, (_hi.x - _lo.x) / 2.0), 0, minf(half.z, (_hi.z - _lo.z) / 2.0))
	_rig.fit(center - half, center + half, area, Vector2(2.0, 1.5))
	_rig.distance *= 0.9
	_rig.update()


func handle_input(event: InputEvent) -> bool:
	return _rig != null and _rig.handle_input(event)
