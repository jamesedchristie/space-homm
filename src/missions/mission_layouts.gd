class_name MissionLayouts
extends RefCounted
## Seeded floor plans for squad missions: each kind is a different sort of place to fight through.
## MissionMaps picks one, checks it, and puts the mission's people and story beats into it.
##
##   spine       a long central corridor with rooms off both sides (ships, stations)
##   halls       columns of rooms joined by doors, several ways through
##   ring        a corridor looping around a sealed core; the goal is inside the core
##   hold        big open bays full of stacked containers
##   cavern      natural caves: no doors, winding, uneven
##   burrow      round chambers joined by narrow tunnels
##   temple      a pillared nave with side chapels and a vault at the far end
##   yard        open ground with huts and broken hull sections
##   bunker      (start in the middle) a strongpoint in open ground, three doors to hold
##   crossroads  (start in the middle) two corridors crossing, rooms in the corners

const FLOOR := 0
const WALL := 1
const DOOR := 2
const COVER := 3

const KINDS := ["spine", "halls", "ring", "hold", "cavern", "burrow", "temple", "yard", "bunker", "crossroads"]
const SIDES: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## A floor plan being drawn. `start` and `goal` are the middles of the landing zone and of the
## far end (goal is start itself for plans that begin in the middle).
class Plan:
	extends RefCounted
	var w := 0
	var h := 0
	var cells := PackedByteArray()
	var start := Vector2i.ZERO
	var goal := Vector2i.ZERO
	var rng: RandomNumberGenerator

	func _init(p_w: int, p_h: int, fill: int, p_rng: RandomNumberGenerator) -> void:
		w = p_w
		h = p_h
		rng = p_rng
		cells.resize(w * h)
		cells.fill(fill)

	func has(c: Vector2i) -> bool:
		return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h

	func at(c: Vector2i) -> int:
		return cells[c.y * w + c.x] if has(c) else WALL

	func put(c: Vector2i, what: int) -> void:
		if has(c):
			cells[c.y * w + c.x] = what

	func rect(r: Rect2i, what: int) -> void:
		for y in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				put(Vector2i(x, y), what)

	func blob(center: Vector2i, rx: float, ry: float, what: int) -> void:
		for y in h:
			for x in w:
				var d := Vector2((x - center.x) / rx, (y - center.y) / ry)
				if d.length() <= 1.0 + rng.randf_range(-0.12, 0.12):
					put(Vector2i(x, y), what)

	func range_i(lo: int, hi: int) -> int:
		return rng.randi_range(lo, maxi(lo, hi))

	func chance(p: float) -> bool:
		return rng.randf() < p

	## Walking steps from `from` to every cell that can be reached (sideways moves only, so a plan
	## that works here also works for units that may cut corners).
	func steps(from: Array[Vector2i], blocked: Dictionary = {}) -> Dictionary:
		var out := {}
		var queue: Array[Vector2i] = []
		for c in from:
			if at(c) != WALL:
				out[c] = 0
				queue.append(c)
		var i := 0
		while i < queue.size():
			var c := queue[i]
			i += 1
			for d in SIDES:
				var n := c + d
				if at(n) != WALL and not out.has(n) and not blocked.has(n):
					out[n] = int(out[c]) + 1
					queue.append(n)
		return out


static func build(kind: String, w: int, h: int, rng: RandomNumberGenerator) -> Plan:
	match kind:
		"spine":
			return _spine(w, h, rng)
		"ring":
			return _ring(w, h, rng)
		"hold":
			return _hold(w, h, rng)
		"cavern":
			return _cavern(w, h, rng)
		"burrow":
			return _burrow(w, h, rng)
		"temple":
			return _temple(w, h, rng)
		"yard":
			return _yard(w, h, rng)
		"bunker":
			return _bunker(w, h, rng)
		"crossroads":
			return _crossroads(w, h, rng)
	return _halls(w, h, rng)


## Cuts `length` cells into pieces of lo..hi cells with one wall cell between; returns [start, size] pairs.
static func _pieces(length: int, lo: int, hi: int, rng: RandomNumberGenerator) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var x := 0
	while x < length:
		var size := rng.randi_range(lo, hi)
		var left := length - x - size - 1
		if left < lo:
			size = length - x
			if size > hi + 1 and size >= lo * 2 + 1:
				size = (length - x - 1) / 2
		out.append(Vector2i(x, size))
		x += size + 1
	return out


static func _spine(w: int, h: int, rng: RandomNumberGenerator) -> Plan:
	var p := Plan.new(w, h, FLOOR, rng)
	var tall := 2 if h < 11 or p.chance(0.5) else 3
	var top := (h - tall) / 2 + p.range_i(-1, 1)
	for side in 2:
		var wall_y := top - 1 if side == 0 else top + tall
		p.rect(Rect2i(0, wall_y, w, 1), WALL)
		var y0 := 0 if side == 0 else wall_y + 1
		var depth := wall_y if side == 0 else h - wall_y - 1
		var rooms := _pieces(w, 3, 5, rng)
		for i in rooms.size():
			var r := rooms[i]
			if i > 0:
				p.rect(Rect2i(r.x - 1, y0, 1, depth), WALL)
				if p.chance(0.45):
					p.put(Vector2i(r.x - 1, y0 + p.range_i(0, depth - 1)), DOOR)
			p.put(Vector2i(r.x + p.range_i(0, r.y - 1), wall_y), DOOR)
			if r.y >= 5 and p.chance(0.5):
				p.put(Vector2i(r.x + p.range_i(0, r.y - 1), wall_y), DOOR)
	# The far end of the corridor is closed off; the rooms beside it are ways around.
	var gate := w - 4
	p.rect(Rect2i(gate, top, 1, tall), WALL)
	p.put(Vector2i(gate, top + p.range_i(0, tall - 1)), DOOR)
	p.start = Vector2i(1, top + tall / 2)
	p.goal = Vector2i(w - 2, top + tall / 2)
	return p


static func _halls(w: int, h: int, rng: RandomNumberGenerator) -> Plan:
	var p := Plan.new(w, h, FLOOR, rng)
	var columns := _pieces(w, 3, 5, rng)
	var rooms: Array = []
	for i in columns.size():
		var col := columns[i]
		var split := _pieces(h, 3, 5, rng)
		rooms.append(split)
		for j in range(1, split.size()):
			p.rect(Rect2i(col.x, split[j].x - 1, col.y, 1), WALL)
			if p.chance(0.6):
				p.put(Vector2i(col.x + p.range_i(0, col.y - 1), split[j].x - 1), DOOR)
	for i in range(1, columns.size()):
		var x := columns[i].x - 1
		p.rect(Rect2i(x, 0, 1, h), WALL)
		for a: Vector2i in rooms[i - 1]:
			for b: Vector2i in rooms[i]:
				var lo := maxi(a.x, b.x)
				var hi := mini(a.x + a.y, b.x + b.y) - 1
				if hi - lo >= 1 and p.chance(0.85):
					p.put(Vector2i(x, p.range_i(lo, hi)), DOOR)
	p.start = Vector2i(1, _middle_room(rooms[0], h))
	p.goal = Vector2i(w - 2, _middle_room(rooms[-1], h))
	return p


## The row through the middle of the room nearest the middle of a column.
static func _middle_room(column: Array, h: int) -> int:
	var best := h / 2
	var best_d := INF
	for r: Vector2i in column:
		var mid := r.x + r.y / 2
		if absf(mid - h / 2.0) < best_d:
			best_d = absf(mid - h / 2.0)
			best = mid
	return best


static func _ring(w: int, h: int, rng: RandomNumberGenerator) -> Plan:
	var p := Plan.new(w, h, FLOOR, rng)
	var mx := 4 if w >= 16 else 3
	var core := Rect2i(mx, 2, w - mx * 2, h - 4)
	p.rect(core, WALL)
	p.rect(core.grow(-1), FLOOR)
	# The core is split in two: the way in is at the back, or through the front half.
	var split := core.position.x + core.size.x / 2 + p.range_i(-1, 0)
	p.rect(Rect2i(split, core.position.y, 1, core.size.y), WALL)
	p.put(Vector2i(split, core.position.y + p.range_i(1, core.size.y - 2)), DOOR)
	p.put(Vector2i(p.range_i(core.position.x + 1, split - 1), core.position.y if p.chance(0.5) else core.end.y - 1), DOOR)
	p.put(Vector2i(core.end.x - 1, core.position.y + p.range_i(1, core.size.y - 2)), DOOR)
	if p.chance(0.6):
		p.put(Vector2i(p.range_i(split + 1, core.end.x - 2), core.end.y - 1 if p.chance(0.5) else core.position.y), DOOR)
	# Pressure doors break up the loop.
	for x: int in [core.position.x + p.range_i(1, 2), core.end.x - p.range_i(2, 3)]:
		for y0: int in [0, h - 2]:
			if p.chance(0.75):
				p.rect(Rect2i(x, y0, 1, 2), WALL)
				p.put(Vector2i(x, y0 + p.range_i(0, 1)), DOOR)
	p.start = Vector2i(1, h / 2)
	p.goal = Vector2i(core.end.x - 3, h / 2)
	return p


static func _hold(w: int, h: int, rng: RandomNumberGenerator) -> Plan:
	var p := Plan.new(w, h, FLOOR, rng)
	var bays := _pieces(w, 5, 7, rng)
	for i in bays.size():
		var bay := bays[i]
		if i > 0:
			p.rect(Rect2i(bay.x - 1, 0, 1, h), WALL)
			var doors: Array[int] = [p.range_i(1, h / 2 - 2), p.range_i(h / 2 + 1, h - 2)]
			for y in doors:
				p.put(Vector2i(bay.x - 1, y), DOOR)
				if p.chance(0.4):
					p.put(Vector2i(bay.x - 1, y + 1), DOOR)
		# Stacks in rows, staggered, with lanes between them.
		var upright := p.chance(0.5)
		var x := bay.x + (3 if i == 0 else 1)
		while x < bay.x + bay.y - 1:
			var y := p.range_i(0, 2)
			while y < h - 1:
				var size := p.range_i(1, 3)
				var stack := Rect2i(x, y, 1, size) if upright else Rect2i(x, y, mini(size, bay.x + bay.y - 1 - x), 1)
				p.rect(stack.intersection(Rect2i(bay.x, 0, bay.y, h)), WALL if p.chance(0.6) else COVER)
				y += stack.size.y + p.range_i(1, 2)
			x += 2 if upright else 4
	p.start = Vector2i(1, h / 2)
	p.goal = Vector2i(w - 2, h / 2)
	p.rect(Rect2i(0, h / 2 - 1, 3, 3), FLOOR)
	p.rect(Rect2i(w - 3, h / 2 - 1, 3, 3), FLOOR)
	return p


static func _cavern(w: int, h: int, rng: RandomNumberGenerator) -> Plan:
	var p := Plan.new(w, h, FLOOR, rng)
	for y in h:
		for x in w:
			var edge := x == 0 or y == 0 or x == w - 1 or y == h - 1
			if p.chance(0.62 if edge else 0.4):
				p.put(Vector2i(x, y), WALL)
	for pass_i in 3:
		var next := p.cells.duplicate()
		for y in h:
			for x in w:
				var n := 0
				for dy in range(-1, 2):
					for dx in range(-1, 2):
						if p.at(Vector2i(x + dx, y + dy)) == WALL:
							n += 1
				next[y * w + x] = WALL if n >= 5 else FLOOR
		p.cells = next
	p.start = Vector2i(1, p.range_i(3, h - 4))
	p.goal = Vector2i(w - 2, p.range_i(3, h - 4))
	p.blob(p.start, 2.3, 2.0, FLOOR)
	p.blob(p.goal, 2.3, 2.0, FLOOR)
	_tunnel(p, p.start, p.goal)
	return p


static func _burrow(w: int, h: int, rng: RandomNumberGenerator) -> Plan:
	var p := Plan.new(w, h, WALL, rng)
	p.start = Vector2i(2, h / 2 + p.range_i(-2, 2))
	p.goal = Vector2i(w - 3, h / 2 + p.range_i(-2, 2))
	var rooms: Array[Vector2i] = [p.start]
	var across := maxi(2, roundi(w / 6.5))
	for i in range(1, across + 1):
		var x := roundi(lerpf(2.0, w - 3.0, float(i) / (across + 1)))
		rooms.append(Vector2i(x, p.range_i(2, h / 2 - 1)))
		rooms.append(Vector2i(x + p.range_i(-1, 1), p.range_i(h / 2 + 1, h - 3)))
	rooms.append(p.goal)
	for c in rooms:
		p.blob(c, p.rng.randf_range(2.3, 3.2), p.rng.randf_range(1.9, 2.6), FLOOR)
	# Two ways through, and cross tunnels between them.
	var prev: Array[Vector2i] = [p.start, p.start]
	for i in across:
		for k in 2:
			_tunnel(p, prev[k], rooms[1 + i * 2 + k])
			prev[k] = rooms[1 + i * 2 + k]
		if p.chance(0.6):
			_tunnel(p, prev[0], prev[1])
	_tunnel(p, prev[0], p.goal)
	_tunnel(p, prev[1], p.goal)
	return p


## Digs a wandering passage between two points.
static func _tunnel(p: Plan, from: Vector2i, to: Vector2i) -> void:
	var c := from
	var guard := 0
	while c != to and guard < 200:
		guard += 1
		var d := to - c
		var step := Vector2i(signi(d.x), 0) if absi(d.x) > absi(d.y) or d.y == 0 else Vector2i(0, signi(d.y))
		if p.chance(0.3):
			step = Vector2i(0, 1 if p.chance(0.5) else -1) if step.y == 0 else Vector2i(signi(d.x), 0)
		var n := c + step
		if n.x < 1 or n.y < 1 or n.x > p.w - 2 or n.y > p.h - 2:
			continue
		c = n
		if p.at(c) == WALL:
			p.put(c, FLOOR)
		if p.chance(0.35) and p.at(c + Vector2i(0, 1)) == WALL and c.y + 1 < p.h - 1:
			p.put(c + Vector2i(0, 1), FLOOR)


static func _temple(w: int, h: int, rng: RandomNumberGenerator) -> Plan:
	var p := Plan.new(w, h, FLOOR, rng)
	var nave := 5 if h >= 11 else 4
	var top := (h - nave) / 2
	var vault := w - 4
	for y: int in [top - 1, top + nave]:
		p.rect(Rect2i(0, y, vault, 1), WALL)
	# Side chapels, mirrored across the nave.
	var x := 0
	while x < vault:
		var size := p.range_i(3, 5)
		if vault - x - size < 4:
			size = vault - x
		var door := x + p.range_i(0, size - 1)
		for y: int in [top - 1, top + nave]:
			p.put(Vector2i(door, y), DOOR)
		if x > 0:
			p.rect(Rect2i(x - 1, 0, 1, top), WALL)
			p.rect(Rect2i(x - 1, top + nave + 1, 1, h - top - nave - 1), WALL)
			if p.chance(0.5):
				p.put(Vector2i(x - 1, p.range_i(0, top - 2)), DOOR)
		x += size + 1
	# Pillars down the nave, then the vault wall.
	var gap := p.range_i(2, 3)
	x = 4
	while x < vault - 1:
		p.put(Vector2i(x, top), WALL if gap == 2 else COVER)
		p.put(Vector2i(x, top + nave - 1), WALL if gap == 2 else COVER)
		if gap == 3:
			p.put(Vector2i(x, top + 1), WALL)
			p.put(Vector2i(x, top + nave - 2), WALL)
		x += gap + 1
	p.rect(Rect2i(vault, 0, 1, h), WALL)
	p.put(Vector2i(vault, top + nave / 2), DOOR)
	p.put(Vector2i(vault, p.range_i(0, top - 2) if p.chance(0.5) else p.range_i(top + nave + 1, h - 1)), DOOR)
	p.start = Vector2i(1, top + nave / 2)
	p.goal = Vector2i(w - 2, top + nave / 2)
	return p


## Huts (walls with doors) and broken hull sections on open ground, away from `keep`.
static func _scatter_ruins(p: Plan, keep: Rect2i, huts: int, fragments: int) -> void:
	var taken: Array[Rect2i] = [keep]
	for i in huts * 6:
		if huts <= 0:
			break
		var size := Vector2i(p.range_i(4, 5), p.range_i(4, 5))
		var r := Rect2i(Vector2i(p.range_i(0, p.w - size.x), p.range_i(0, p.h - size.y)), size)
		if taken.any(func(t: Rect2i) -> bool: return t.grow(1).intersects(r)):
			continue
		taken.append(r)
		huts -= 1
		p.rect(r, WALL)
		p.rect(r.grow(-1), FLOOR)
		_hut_doors(p, r, p.range_i(1, 2))
	for i in fragments * 5:
		if fragments <= 0:
			break
		var flat := p.chance(0.5)
		var length := p.range_i(2, 4)
		var r := Rect2i(p.range_i(1, p.w - 3), p.range_i(1, p.h - 3), length if flat else 1, 1 if flat else mini(length, 3))
		if taken.any(func(t: Rect2i) -> bool: return t.grow(1).intersects(r)):
			continue
		taken.append(r)
		fragments -= 1
		p.rect(r, WALL)
		# A broken end.
		p.put(r.position if p.chance(0.5) else r.end - Vector2i.ONE, COVER)


static func _hut_doors(p: Plan, r: Rect2i, count: int) -> void:
	var sides := [0, 1, 2, 3]
	for i in range(3, 0, -1):
		var j := p.range_i(0, i)
		var t: int = sides[i]
		sides[i] = sides[j]
		sides[j] = t
	var made := 0
	for side: int in sides:
		if made >= count:
			return
		var c := Vector2i(p.range_i(r.position.x + 1, r.end.x - 2), r.position.y if side == 0 else r.end.y - 1)
		if side >= 2:
			c = Vector2i(r.position.x if side == 2 else r.end.x - 1, p.range_i(r.position.y + 1, r.end.y - 2))
		var out := c + (Vector2i(0, -1 if side == 0 else 1) if side < 2 else Vector2i(-1 if side == 2 else 1, 0))
		if not p.has(out):
			continue  # never a door onto the edge of the map
		p.put(c, DOOR)
		made += 1


static func _yard(w: int, h: int, rng: RandomNumberGenerator) -> Plan:
	var p := Plan.new(w, h, FLOOR, rng)
	# The place worth reaching: a bigger building at the far side.
	var size := Vector2i(p.range_i(5, 6), p.range_i(5, 6))
	var main := Rect2i(Vector2i(w - size.x - p.range_i(0, 1), p.range_i(1, h - size.y - 1)), size)
	p.start = Vector2i(1, h / 2 + p.range_i(-2, 2))
	p.goal = main.position + main.size / 2
	_scatter_ruins(p, main, p.range_i(2, 3), p.range_i(3, 5))
	p.rect(main, WALL)
	p.rect(main.grow(-1), FLOOR)
	_hut_doors(p, main, 2)
	p.rect(Rect2i(0, p.start.y - 1, 3, 3), FLOOR)
	return p


static func _bunker(w: int, h: int, rng: RandomNumberGenerator) -> Plan:
	var p := Plan.new(w, h, FLOOR, rng)
	var size := Vector2i(p.range_i(7, 9), p.range_i(5, 6))
	var fort := Rect2i((Vector2i(w, h) - size) / 2 + Vector2i(p.range_i(-1, 1), 0), size)
	_scatter_ruins(p, fort.grow(1), p.range_i(0, 1), p.range_i(4, 6))
	p.rect(fort, WALL)
	p.rect(fort.grow(-1), FLOOR)
	# Three doors to watch, sometimes an inner wall, and rubble outside to fight from.
	var doors: Array[Vector2i] = [
		Vector2i(p.range_i(fort.position.x + 1, fort.end.x - 2), fort.position.y),
		Vector2i(p.range_i(fort.position.x + 1, fort.end.x - 2), fort.end.y - 1),
		Vector2i(fort.position.x, p.range_i(fort.position.y + 1, fort.end.y - 2)),
		Vector2i(fort.end.x - 1, p.range_i(fort.position.y + 1, fort.end.y - 2))]
	doors.remove_at(p.range_i(0, 3))
	for c in doors:
		p.put(c, DOOR)
	if size.x >= 8 and p.chance(0.6):
		var x := fort.position.x + (2 if p.chance(0.5) else size.x - 3)
		p.put(Vector2i(x, fort.position.y + 1), WALL)
		p.put(Vector2i(x, fort.end.y - 2), WALL)
	p.start = fort.position + size / 2
	p.goal = p.start
	p.rect(Rect2i(p.start - Vector2i.ONE, Vector2i(3, mini(3, size.y - 2))), FLOOR)
	return p


static func _crossroads(w: int, h: int, rng: RandomNumberGenerator) -> Plan:
	var p := Plan.new(w, h, FLOOR, rng)
	var cx := w / 2 + p.range_i(-1, 1)
	var cy := h / 2
	var wide := 3
	var x0 := cx - 1
	var y0 := cy - 1
	for corner: Rect2i in [Rect2i(0, 0, x0, y0), Rect2i(x0 + wide, 0, w - x0 - wide, y0),
			Rect2i(0, y0 + wide, x0, h - y0 - wide), Rect2i(x0 + wide, y0 + wide, w - x0 - wide, h - y0 - wide)]:
		var left := corner.position.x == 0
		var up := corner.position.y == 0
		var wall_x := corner.end.x - 1 if left else corner.position.x
		var wall_y := corner.end.y - 1 if up else corner.position.y
		p.rect(Rect2i(wall_x, corner.position.y, 1, corner.size.y), WALL)
		p.rect(Rect2i(corner.position.x, wall_y, corner.size.x, 1), WALL)
		var in_x := Vector2i(corner.position.x, corner.end.x - 2) if left else Vector2i(corner.position.x + 1, corner.end.x - 1)
		var in_y := Vector2i(corner.position.y, corner.end.y - 2) if up else Vector2i(corner.position.y + 1, corner.end.y - 1)
		p.put(Vector2i(p.range_i(in_x.x, in_x.y), wall_y), DOOR)
		if p.chance(0.6):
			p.put(Vector2i(wall_x, p.range_i(in_y.x, in_y.y)), DOOR)
	# Barricades across the corridors.
	for c: Vector2i in [Vector2i(x0 - 2, cy), Vector2i(x0 + wide + 1, cy), Vector2i(cx, 1), Vector2i(cx, h - 2)]:
		if p.chance(0.8):
			p.put(c, COVER)
	p.start = Vector2i(cx, cy)
	p.goal = p.start
	return p
