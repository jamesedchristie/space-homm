class_name GameSettings
extends RefCounted
## Player preferences, stored in user://settings.cfg and applied at startup:
## fullscreen, master volume, and whether the galaxy map and battles open in
## 3D or 2D (V still toggles in game, and the choice is remembered).

const PATH := "user://settings.cfg"

static var fullscreen := false
## 0..1
static var volume := 0.8
static var galaxy_view := "3d"
static var battle_view := "3d"
## "high": the Forward+ look on the galaxy map, system view and battles (sky, nebulae, cloud
## cover, lit stars, soft shadows, ambient occlusion); "classic". Only on the Forward+ renderer.
static var battle_look := "high"
## Interface size: a multiplier on the 1600x900 layout (menus, text, HUD). 1.0 is the default.
static var ui_scale := 1.0
const UI_SCALES := [0.85, 1.0, 1.15, 1.3]
## How finely 3D is drawn (menus and text are always sharp). "balanced" draws the 3D scene at about
## 1920x1200 at most and scales it up, which is what makes high-density (Retina) screens affordable;
## "sharp" uses every pixel of the screen, finer edges and the sun's shadows; "fast" goes lowest.
static var detail := "balanced"
const DETAILS := ["sharp", "balanced", "fast"]
const PIXEL_BUDGET := {"sharp": 1 << 30, "balanced": 1920 * 1200, "fast": 1280 * 800}
## "balanced" and "fast" stop here on screens that refresh faster: nothing in the game needs more.
const FRAME_CAP := 60
static var _loaded := false


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(PATH) != OK:
		return
	fullscreen = bool(cfg.get_value("display", "fullscreen", fullscreen))
	volume = clampf(float(cfg.get_value("audio", "volume", volume)), 0.0, 1.0)
	galaxy_view = _view(cfg.get_value("display", "galaxy_view", galaxy_view))
	battle_view = _view(cfg.get_value("display", "battle_view", battle_view))
	ui_scale = clampf(float(cfg.get_value("display", "ui_scale", ui_scale)), 0.7, 1.6)
	detail = str(cfg.get_value("display", "detail", detail))
	if detail not in DETAILS:
		detail = "balanced"
	battle_look = "classic" if str(cfg.get_value("display", "battle_look", battle_look)) == "classic" else "high"


static func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("display", "galaxy_view", galaxy_view)
	cfg.set_value("display", "battle_view", battle_view)
	cfg.set_value("display", "battle_look", battle_look)
	cfg.set_value("display", "ui_scale", ui_scale)
	cfg.set_value("display", "detail", detail)
	cfg.set_value("audio", "volume", volume)
	cfg.save(PATH)


## Pushes the settings into the engine (window mode, audio bus).
static func apply() -> void:
	ensure_loaded()
	if OS.get_name() != "Web" and DisplayServer.get_name() != "headless":
		var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
		if DisplayServer.window_get_mode() != mode:
			DisplayServer.window_set_mode(mode)
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		tree.root.content_scale_factor = ui_scale
		apply_detail(tree.root)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(0, volume <= 0.001)


## Sets how the 3D scene is drawn in a window of this size (again whenever the window changes).
static func apply_detail(root: Window) -> void:
	ensure_loaded()
	var scale := scale_for(root.size, detail)
	root.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 1.0 and RenderingServer.get_current_rendering_method() == "forward_plus" \
			else Viewport.SCALING_3D_MODE_BILINEAR
	root.scaling_3d_scale = scale
	root.fsr_sharpness = 0.4
	root.msaa_3d = {"sharp": Viewport.MSAA_4X, "balanced": Viewport.MSAA_2X, "fast": Viewport.MSAA_DISABLED}[detail]
	root.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if detail == "fast" else Viewport.SCREEN_SPACE_AA_DISABLED
	if DisplayServer.get_name() != "headless":
		Engine.max_fps = FRAME_CAP if detail != "sharp" and DisplayServer.screen_get_refresh_rate() > FRAME_CAP + 10 else 0


## The share of the window's width and height the 3D scene is drawn at.
static func scale_for(window: Vector2i, p_detail: String) -> float:
	var pixels := maxf(float(window.x) * float(window.y), 1.0)
	return clampf(sqrt(float(PIXEL_BUDGET[p_detail]) / pixels), 0.4, 1.0)


static func toggle_fullscreen() -> void:
	ensure_loaded()
	fullscreen = not fullscreen
	apply()
	save()


static func _view(value: Variant) -> String:
	return "2d" if str(value) == "2d" else "3d"
