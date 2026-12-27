class_name DeckTerrain
extends RefCounted
## Natural ground for squad missions on the high-quality look: caves, ice, Vrask resin and the
## dusty surface of a moon, sculpted as one faceted mesh. Walls are banks of rock that rise from
## the floor, not boxes, and the ground runs on past the edge of the map into the dark.
## DeckKit decides what a place is made of (DeckMood "walls", "ground", "around").

## base / high: rock faces and their tops. floor: the ground. rough: roughness. lumps: how uneven.
## bumps: how much fine relief (1 if absent).
## steep: how far in from a wall's foot its top is reached (world units).
const LOOKS := {
	"rock": {"base": Color(0.30, 0.235, 0.185), "high": Color(0.40, 0.33, 0.27), "floor": Color(0.27, 0.225, 0.19),
			"rough": 0.88, "lumps": 0.34, "steep": 0.42, "vein": 0.0, "smooth": false},
	"ice": {"base": Color(0.27, 0.43, 0.53), "high": Color(0.58, 0.70, 0.76), "floor": Color(0.36, 0.46, 0.54),
			"rough": 0.3, "lumps": 0.26, "steep": 0.3, "vein": 0.0, "smooth": false, "bumps": 0.3},
	"resin": {"base": Color(0.38, 0.235, 0.125), "high": Color(0.46, 0.31, 0.17), "floor": Color(0.15, 0.125, 0.105),
			"rough": 0.32, "lumps": 0.46, "steep": 0.6, "vein": 1.0, "smooth": true, "bumps": 0.7},
	"dust": {"base": Color(0.25, 0.235, 0.225), "high": Color(0.30, 0.28, 0.265), "floor": Color(0.25, 0.235, 0.225),
			"rough": 0.95, "lumps": 0.3, "steep": 0.5, "vein": 0.0, "smooth": false},
}
## Cells of ground beyond the map's edge.
const MARGIN := 5
const SPLIT := 5  # facets along a cell
const CELL := 1.8

var _kit: DeckKit
var _noise := FastNoiseLite.new()
var _fine := FastNoiseLite.new()
var _size := Vector2i.ONE
var _origin := Vector3.ZERO  # the corner of cell (0, 0)
var _verts := PackedVector3Array()
var _norms := PackedVector3Array()
var _cols := PackedColorArray()


static func has(look: String) -> bool:
	return LOOKS.has(look)


## walls: the look of the map's wall cells, "" if DeckKit builds them. ground: the look of the
## floor, "" if DeckKit lays it. around: what lies past the map's edge, "" for open space.
static func build(kit: DeckKit, parent: Node3D, size: Vector2i, walls: String, ground: String, around: String) -> void:
	var t := DeckTerrain.new()
	t._kit = kit
	t._size = size
	t._origin = kit._board.world(Vector2i.ZERO) - Vector3(CELL, 0, CELL) / 2.0
	var map_seed: int = kit._board.engine.state.seed_value
	t._noise.seed = map_seed
	t._noise.frequency = 0.42
	t._noise.fractal_octaves = 2
	t._fine.seed = map_seed + 9
	t._fine.frequency = 1.3
	t._fine.fractal_octaves = 1
	if has(ground) or has(walls):
		# Under built floors the bare ground only shows at the foot of the walls.
		var look := ground if has(ground) else walls
		t._floor(LOOKS[look], DeckKit.DECK_H - 0.004 if has(ground) else 0.0)
		t._commit(parent, look, kit.mood, false)
	if has(walls):
		t._banks(LOOKS[walls], walls, false)
		t._commit(parent, walls, kit.mood, true)
	if has(around):
		t._banks(LOOKS[around], around, true)
		t._commit(parent, around, kit.mood, true)


func _outside(c: Vector2i) -> bool:
	return c.x < 0 or c.y < 0 or c.x >= _size.x or c.y >= _size.y


## How far (x, z) is from the nearest floor, up to one cell.
func _to_floor(x: float, z: float, cell: Vector2i) -> float:
	var best := CELL
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var c := cell + Vector2i(dx, dy)
			if _outside(c) or _kit._is_wall(c):
				continue
			var lo := Vector2(_origin.x + c.x * CELL, _origin.z + c.y * CELL)
			var gap := Vector2(maxf(maxf(lo.x - x, x - lo.x - CELL), 0.0), maxf(maxf(lo.y - z, z - lo.y - CELL), 0.0))
			best = minf(best, gap.length())
	return best


## How far (x, z) is beyond the map's edge.
func _beyond(x: float, z: float) -> float:
	var hi := _origin + Vector3(_size.x, 0, _size.y) * CELL
	return Vector2(maxf(maxf(_origin.x - x, x - hi.x), 0.0), maxf(maxf(_origin.z - z, z - hi.z), 0.0)).length()


## Banks of rock: the map's wall cells, or (outer) the ground past its edge, which starts low so
## it never hides the squad from the camera.
func _banks(look: Dictionary, id: String, outer: bool) -> void:
	var step := CELL / SPLIT
	var steep: float = look["steep"]
	var lumps: float = look["lumps"]
	var m := MARGIN if outer else 0
	for cy in range(-m, _size.y + m):
		for cx in range(-m, _size.x + m):
			var cell := Vector2i(cx, cy)
			if _outside(cell) != outer or (not outer and not _kit._is_wall(cell)):
				continue
			var pts: Array[Vector3] = []
			for j in SPLIT + 1:
				for i in SPLIT + 1:
					var x := _origin.x + cx * CELL + i * step
					var z := _origin.z + cy * CELL + j * step
					var d := _to_floor(x, z, cell)
					var n := _noise.get_noise_2d(x, z)
					var f := _fine.get_noise_2d(x, z)
					var out := _beyond(x, z)
					var top := _kit.wall_h * lerpf(1.0, 0.42, smoothstep(0.0, 0.5, out))
					var rise := smoothstep(0.0, steep, d) if d < CELL else 1.0
					if id == "dust" and outer:
						# Open ground: it carries on level, then rises into dunes and ridges.
						lumps = float(look["lumps"]) * smoothstep(0.4, 3.0, out)
						top = maxf(0.0, n + 0.1) * minf(out, 4.0) * 0.45
					var h := DeckKit.DECK_H + rise * (top + n * lumps + f * lumps * 0.35 + minf(d, 0.9) * (0.12 if lumps > 0.05 else 0.0))
					# Falls away far out, where the light has gone.
					h -= smoothstep(MARGIN * CELL * 0.55, MARGIN * CELL, out) * 1.6
					var sway := 0.16 * smoothstep(0.0, 0.3, d)
					pts.append(Vector3(x + _fine.get_noise_2d(x + 40.0, z) * sway, h if d > 0.001 else (0.0 if id != "dust" else DeckKit.DECK_H - 0.004), z + _fine.get_noise_2d(x, z + 40.0) * sway))
			_facets(pts, look, id, true)


func _floor(look: Dictionary, y: float) -> void:
	var step := CELL / SPLIT
	for cy in _size.y:
		for cx in _size.x:
			var pts: Array[Vector3] = []
			for j in SPLIT + 1:
				for i in SPLIT + 1:
					var x := _origin.x + cx * CELL + i * step
					var z := _origin.z + cy * CELL + j * step
					var dip := absf(_fine.get_noise_2d(x * 0.8, z * 0.8)) * 0.05 + absf(_noise.get_noise_2d(x, z)) * 0.03
					pts.append(Vector3(x, y - dip, z))
			_facets(pts, look, "", false)


func _facets(pts: Array[Vector3], look: Dictionary, id: String, bank: bool) -> void:
	var row := SPLIT + 1
	for j in SPLIT:
		for i in SPLIT:
			var a := pts[j * row + i]
			var b := pts[j * row + i + 1]
			var c := pts[(j + 1) * row + i + 1]
			var d := pts[(j + 1) * row + i]
			if (i + j) % 2 == 0:
				_facet(a, b, c, look, id, bank)
				_facet(a, c, d, look, id, bank)
			else:
				_facet(a, b, d, look, id, bank)
				_facet(b, c, d, look, id, bank)


func _facet(a: Vector3, b: Vector3, c: Vector3, look: Dictionary, id: String, bank: bool) -> void:
	var n := (c - a).cross(b - a).normalized()
	if n.y < 0.0:
		n = -n
	var mid := (a + b + c) / 3.0
	var col: Color = look["floor"]
	if bank:
		col = (look["base"] as Color).lerp(look["high"], smoothstep(0.55, 0.92, n.y))
		if id == "rock":
			# Bands in the rock face.
			col = col.lightened(0.10 * maxf(0.0, sin(mid.y * 13.0 + _noise.get_noise_2d(mid.x, mid.z) * 5.0)) * (1.0 - n.y))
		col = col.darkened(0.5 * (1.0 - smoothstep(0.0, 0.55, mid.y)))
	var shade := _fine.get_noise_2d(mid.x * 1.7 + 9.0, mid.z * 1.7) * (0.22 if bank else 0.12)
	col = col.lightened(shade) if shade > 0.0 else col.darkened(-shade)
	# Into the dark past the edge of the map.
	var out := _beyond(mid.x, mid.z)
	col = col.lerp(Color.BLACK, smoothstep(CELL * 0.5, CELL * (MARGIN - 0.6), out))
	for p: Vector3 in [a, b, c]:
		_verts.append(p)
		_norms.append(n)
		_cols.append(col)


func _commit(parent: Node3D, id: String, mood: DeckMood, bank: bool) -> void:
	if _verts.is_empty():
		return
	var look: Dictionary = LOOKS[id]
	if look["smooth"]:
		_soften()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _norms
	arrays[Mesh.ARRAY_COLOR] = _cols
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var m := _kit._surface(look["rough"] if bank else maxf(look["rough"], 0.62), 0.0, {
		"natural": float(look.get("bumps", 1.0)) * (1.0 if bank else 0.6), "grime": 0.0, "wear": 0.0, "scorch": 0.0 if bank else mood.scorch * 0.6,
		"vein": float(look["vein"]) * (1.0 if bank else 0.0), "vein_color": mood.accent, "tint": mood.stone,
	})
	BoardGeometry.mesh_node(parent, m).mesh = mesh
	_verts = PackedVector3Array()
	_norms = PackedVector3Array()
	_cols = PackedColorArray()


## Rounded instead of faceted: corners that meet share their normal.
func _soften() -> void:
	var sums := {}
	for i in _verts.size():
		var key := Vector3i((_verts[i] * 200.0).round())
		sums[key] = (sums.get(key, Vector3.ZERO) as Vector3) + _norms[i]
	for i in _verts.size():
		_norms[i] = (sums[Vector3i((_verts[i] * 200.0).round())] as Vector3).normalized()
