class_name Thumbnails
extends RefCounted
## Small rendered pictures of ships and buildings for menus (build tiles, cards, lists).
## A picture is an ImageTexture handed out at once (blank) and filled in when it has rendered:
## each render is a short-lived SubViewport (own world, transparent background) under one holder
## node at the scene root, copied into the image and then freed. Only a few render at a time, so
## a menu full of pictures never keeps dozens of 3D worlds alive. Cached by model, colour and size.

const HOLDER := "ThumbnailHolder"
## Renders running at once.
const MAX_ACTIVE := 6
## How long a render runs before it is copied out: a single render right as a screen starts can
## catch the camera before its transform settles (the picture comes out as an extreme close-up).
const SETTLE_SECONDS := 0.15

static var _cache: Dictionary = {}  # key -> ImageTexture
static var _queue: Array[Dictionary] = []
static var _active := 0


## The picture of a ship class as `faction_species` builds it, in `color`.
static func unit(data: DataRegistry, unit_id: String, style: String, color: Color, size := Vector2i(160, 110)) -> Texture2D:
	var def: Dictionary = data.units.get(unit_id, {})
	if def.is_empty():
		return null
	return _picture(data, Unit3D.model_id_for(data, def, style), style, color, size, false)


## The picture of a building ("bld_<id>" in data/models/buildings.json; the defense platform is the
## station model), in the owner's `color`.
static func building(data: DataRegistry, building_id: String, style: String, color: Color, size := Vector2i(160, 110)) -> Texture2D:
	var model_id := "bld_" + building_id
	if building_id == "defense_platform":
		model_id = ModelFactory.model_for(data, "station", style)
	if not data.models.has(model_id):
		return null
	return _picture(data, model_id, style, color, size, true)


## A colony module (StationKit).
static func module(data: DataRegistry, module_id: String, color: Color, size := Vector2i(160, 110)) -> Texture2D:
	return _picture(data, "module:" + module_id, "", color, size, true) if data.modules.has(module_id) else null


## Any model by id (e.g. a battle unit's species or raider variant from Unit3D.model_id_for).
static func model(data: DataRegistry, model_id: String, style: String, color: Color, size := Vector2i(160, 110)) -> Texture2D:
	if not data.models.has(model_id):
		return null
	return _picture(data, model_id, style, color, size, false)


static func _picture(data: DataRegistry, model_id: String, style: String, color: Color, size: Vector2i, structure: bool) -> Texture2D:
	var key := "%s|%s|%s|%s" % [model_id, style, color.to_html(), size]
	var cached: ImageTexture = _cache.get(key)
	if cached != null:
		return cached
	if DisplayServer.get_name() == "headless":
		return null  # nothing renders without a display
	var tex := ImageTexture.create_from_image(Image.create_empty(size.x * 2, size.y * 2, false, Image.FORMAT_RGBA8))
	_cache[key] = tex
	_queue.append({"data": data, "model": model_id, "style": style, "color": color, "size": size,
			"structure": structure, "tex": tex})
	_pump()
	return tex


static func _pump() -> void:
	while _active < MAX_ACTIVE and not _queue.is_empty():
		_render(_queue.pop_front())


static func _render(job: Dictionary) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	var holder := tree.root.get_node_or_null(HOLDER)
	if holder == null:
		holder = Node.new()
		holder.name = HOLDER
		tree.root.add_child.call_deferred(holder)
	var size: Vector2i = job["size"]
	var structure: bool = job["structure"]
	var vp := SubViewport.new()
	vp.size = size * 2  # rendered at twice the size it is shown: crisp on high-DPI screens
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var world := Node3D.new()
	vp.add_child(world)
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.5, 0.65)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env_node.environment = env
	world.add_child(env_node)
	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-40, -50, 0)
	key_light.light_energy = 1.5
	key_light.light_color = Color(1.0, 0.96, 0.9)
	world.add_child(key_light)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-15, 140, 0)
	rim.light_energy = 0.7
	rim.light_color = Color(0.55, 0.75, 1.0)
	world.add_child(rim)
	var model_id: String = job["model"]
	var model: Node3D = null
	if model_id.begins_with("module:"):
		var def: Dictionary = (job["data"] as DataRegistry).modules[model_id.trim_prefix("module:")]
		model = StationKit.module(model_id.trim_prefix("module:"), Color(def["color"]), job["color"], false)
		_solid_lights(model)
	else:
		model = ModelFactory.build(job["data"], model_id, job["color"], job["style"])
	world.add_child(model)
	var box := _bounds(model, Transform3D.IDENTITY)
	var center := box.get_center()
	var radius := maxf(box.size.length() * 0.5, 0.1)
	var cam := Camera3D.new()
	cam.fov = 30.0
	# Ships: a three-quarter view from ahead and above (the nose is +X). Structures: a little higher.
	var dir := Vector3(0.75, 0.55 if structure else 0.42, 0.85).normalized()
	var aspect := float(size.x) / float(size.y)
	var fit := radius / sin(deg_to_rad(cam.fov * 0.5)) * (1.0 if aspect >= 1.0 else 1.0 / aspect)
	var eye := center + dir * fit * (0.86 if structure else 0.66)  # ships are long: their bounding sphere is mostly empty
	cam.transform = Transform3D(Basis.looking_at(center - eye, Vector3.UP), eye)
	cam.current = true
	world.add_child(cam)
	holder.add_child.call_deferred(vp)
	_active += 1
	var tex: ImageTexture = job["tex"]
	tree.create_timer(SETTLE_SECONDS).timeout.connect(func() -> void:
		if is_instance_valid(vp):
			var img := vp.get_texture().get_image()
			if img != null and not img.is_empty():
				if img.get_format() != Image.FORMAT_RGBA8:
					img.convert(Image.FORMAT_RGBA8)
				tex.set_image(img)
			vp.queue_free()
		_active -= 1
		_pump())


## Additive glows leave black squares on a transparent picture: little bright balls stand in for them.
static func _solid_lights(node: Node) -> void:
	for child in node.get_children():
		_solid_lights(child)
		var mi := child as MeshInstance3D
		var mat := mi.material_override as ShaderMaterial if mi != null else null
		if mat != null and mat.shader == SpaceKit.MOTE:
			var ball := SphereMesh.new()
			ball.radius = (mi.mesh as QuadMesh).size.x * 0.1
			ball.height = ball.radius * 2.0
			mi.mesh = ball
			mi.material_override = BoardGeometry.flat_material((mat.get_shader_parameter("color") as Color).lightened(0.35))
		elif mi != null and mi.material_override is StandardMaterial3D and (mi.material_override as StandardMaterial3D).blend_mode == BaseMaterial3D.BLEND_MODE_ADD:
			var glass := StandardMaterial3D.new()
			glass.albedo_color = Color((mi.material_override as StandardMaterial3D).albedo_color, 0.22)
			glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mi.material_override = glass


## Bounds of every mesh under `node` (spinning rings included), in the model's space.
static func _bounds(node: Node3D, xf: Transform3D) -> AABB:
	var box := AABB()
	var first := true
	for child in node.get_children():
		var n := child as Node3D
		if n == null:
			continue
		var cxf := xf * n.transform
		var b := AABB()
		var mi := n as MeshInstance3D
		if mi != null and mi.mesh != null:
			if mi.material_override is ShaderMaterial and (mi.material_override as ShaderMaterial).shader == ModelFactory.PLUME:
				continue
			b = cxf * mi.mesh.get_aabb()
		elif n.get_child_count() > 0:
			b = _bounds(n, cxf)
			if b.size == Vector3.ZERO:
				continue
		else:
			continue
		box = b if first else box.merge(b)
		first = false
	return box
