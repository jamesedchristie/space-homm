class_name TechIcon
extends Control
## A small vector icon for a technology card, drawn in the card's accent colour
## on a soft disc. The motif comes from the tech's "icon" field if it has one,
## else from what its effects do (kind_for).

var kind := "science"
var color := Color.WHITE
## No disc behind the motif: a bare glyph for inline stats (UiKit.icon_stat).
var plain := false


func _init(p_kind: String = "science", p_color: Color = Color.WHITE) -> void:
	kind = p_kind
	color = p_color
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(38, 38)
	size = custom_minimum_size


## The icon motif for a tech definition.
static func kind_for(tech: Dictionary) -> String:
	if tech.has("icon"):
		return str(tech["icon"])
	for e: Dictionary in tech.get("effects", []):
		var k := _effect_kind(e)
		if not k.is_empty():
			return k
	return "science"


static func _effect_kind(e: Dictionary) -> String:
	match str(e.get("type", "")):
		"unlock_unit":
			return "ship"
		"unlock_megaproject":
			return "megaproject"
		"ship_status":
			var st := str(e.get("status", ""))
			if "shield" in st:
				return "shield"
			if "target" in st or "weapon" in st:
				return "weapon"
			return "armor"
		"empire_modifier":
			match str(e.get("stat", e.get("modifier", ""))):
				"fleet_speed", "jump_range":
					return "engine"
				"sensor", "transit_intel":
					return "sensor"
				"field_repair":
					return "repair"
				"growth":
					return "growth"
				"upkeep":
					return "logistics"
		"yield":
			match str(e.get("resource", "")):
				"credits":
					return "credits"
				"research":
					return "science"
			return "industry"
		"body_bonus":
			if str(e.get("building", "")) == "mining_base":
				return "industry"
			if str(e.get("building", "")) == "research_station":
				return "science"
			return "colony"
		"unlock_building":
			match str(e.get("building", "")):
				"planetary_shield":
					return "shield"
				"academy", "exotic_containment":
					return "science"
				"commerce_exchange":
					return "credits"
				"jump_gate":
					return "gate"
				"hydroponic_farm":
					return "growth"
				"orbital_habitat":
					return "colony"
			return "building"
	return ""


func _draw() -> void:
	var c := size / 2.0
	var r := minf(size.x, size.y) / 2.0 - 1.0
	if not plain:
		draw_circle(c, r, Color(color, 0.12))
		draw_arc(c, r, 0, TAU, 32, Color(color, 0.55), 1.5, true)
	var s := r * (0.92 if plain else 0.62)  # motif radius
	var w := 2.0 if size.x >= 30.0 else 1.5
	match kind:
		"weapon":
			draw_arc(c, s * 0.72, 0, TAU, 24, color, w, true)
			for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				draw_line(c + d * s * 0.4, c + d * s * 1.05, color, w, true)
			draw_circle(c, 1.8, color)
		"armor":
			draw_polyline(_ngon(c, s, 6, PI / 6.0, true), color, w, true)
			draw_polyline(_ngon(c, s * 0.5, 6, PI / 6.0, true), Color(color, 0.7), 1.5, true)
		"shield":
			var pts := PackedVector2Array([c + Vector2(-s * 0.8, -s * 0.75), c + Vector2(0, -s * 0.95), c + Vector2(s * 0.8, -s * 0.75),
					c + Vector2(s * 0.75, s * 0.05), c + Vector2(0, s), c + Vector2(-s * 0.75, s * 0.05)])
			draw_colored_polygon(pts, Color(color, 0.25))
			pts.append(pts[0])
			draw_polyline(pts, color, w, true)
		"engine":
			for i in 2:
				var x := c.x - s * 0.55 + i * s * 0.6
				draw_polyline(PackedVector2Array([Vector2(x, c.y - s * 0.6), Vector2(x + s * 0.5, c.y), Vector2(x, c.y + s * 0.6)]), color, w + 0.5, true)
		"sensor":
			var o := c + Vector2(-s * 0.6, s * 0.6)
			draw_circle(o, 2.2, color)
			for i in 3:
				draw_arc(o, s * (0.5 + 0.42 * i), -PI / 2.0, 0, 12, Color(color, 1.0 - 0.22 * i), w, true)
		"industry":
			for i in 8:
				var a := TAU * i / 8.0
				var d := Vector2(cos(a), sin(a))
				draw_line(c + d * s * 0.55, c + d * s * 0.95, color, 3.5)
			draw_arc(c, s * 0.6, 0, TAU, 24, color, w + 0.5, true)
			draw_circle(c, s * 0.22, color)
		"colony":
			draw_circle(c, s * 0.55, Color(color, 0.35))
			draw_arc(c, s * 0.55, 0, TAU, 24, color, w, true)
			draw_polyline(_ellipse(c, Vector2(s, s * 0.32), -0.35), color, 1.5, true)
		"growth":
			var leaf := PackedVector2Array()
			for i in 13:
				var t := float(i) / 12.0
				leaf.append(c + Vector2(lerpf(-s * 0.7, s * 0.7, t), -sin(t * PI) * s * 0.55).rotated(-0.6))
			for i in range(12, -1, -1):
				var t := float(i) / 12.0
				leaf.append(c + Vector2(lerpf(-s * 0.7, s * 0.7, t), sin(t * PI) * s * 0.25).rotated(-0.6))
			draw_colored_polygon(leaf, Color(color, 0.3))
			leaf.append(leaf[0])
			draw_polyline(leaf, color, w, true)
			draw_line(c + Vector2(-s * 0.9, 0).rotated(-0.6), c + Vector2(s * 0.6, 0).rotated(-0.6), Color(color, 0.8), 1.2, true)
		"science":
			for i in 3:
				draw_polyline(_ellipse(c, Vector2(s, s * 0.36), PI * i / 3.0), color, 1.5, true)
			draw_circle(c, 2.6, color)
		"credits":
			for i in 3:
				var y := c.y + s * 0.5 - i * s * 0.42
				draw_polyline(_ellipse(Vector2(c.x, y), Vector2(s * 0.7, s * 0.26), 0.0), color, w, true)
		"building":
			draw_rect(Rect2(c + Vector2(-s * 0.55, -s * 0.2), Vector2(s * 1.1, s * 0.8)), color, false, w)
			draw_rect(Rect2(c + Vector2(-s * 0.2, -s * 0.6), Vector2(s * 0.4, s * 0.4)), color, false, w)
			draw_line(c + Vector2(0, -s * 0.6), c + Vector2(0, -s), color, 1.5, true)
			draw_circle(c + Vector2(0, -s), 1.8, color)
		"ship":
			var hull := PackedVector2Array([c + Vector2(s, 0), c + Vector2(-s * 0.2, -s * 0.38), c + Vector2(-s * 0.55, -s * 0.85),
					c + Vector2(-s * 0.75, -s * 0.85), c + Vector2(-s * 0.6, -s * 0.2), c + Vector2(-s * 0.9, 0),
					c + Vector2(-s * 0.6, s * 0.2), c + Vector2(-s * 0.75, s * 0.85), c + Vector2(-s * 0.55, s * 0.85),
					c + Vector2(-s * 0.2, s * 0.38)])
			draw_colored_polygon(hull, Color(color, 0.3))
			hull.append(hull[0])
			draw_polyline(hull, color, 1.6, true)
		"megaproject":
			var star := PackedVector2Array()
			for i in 8:
				var a := TAU * i / 8.0 - PI / 2.0
				star.append(c + Vector2(cos(a), sin(a)) * (s if i % 2 == 0 else s * 0.35))
			draw_colored_polygon(star, Color(color, 0.35))
			star.append(star[0])
			draw_polyline(star, color, w, true)
		"repair":
			draw_rect(Rect2(c - Vector2(s * 0.22, s * 0.8), Vector2(s * 0.44, s * 1.6)), Color(color, 0.35))
			draw_rect(Rect2(c - Vector2(s * 0.8, s * 0.22), Vector2(s * 1.6, s * 0.44)), Color(color, 0.35))
			draw_polyline(PackedVector2Array([c + Vector2(-s * 0.22, -s * 0.8), c + Vector2(s * 0.22, -s * 0.8), c + Vector2(s * 0.22, -s * 0.22),
					c + Vector2(s * 0.8, -s * 0.22), c + Vector2(s * 0.8, s * 0.22), c + Vector2(s * 0.22, s * 0.22),
					c + Vector2(s * 0.22, s * 0.8), c + Vector2(-s * 0.22, s * 0.8), c + Vector2(-s * 0.22, s * 0.22),
					c + Vector2(-s * 0.8, s * 0.22), c + Vector2(-s * 0.8, -s * 0.22), c + Vector2(-s * 0.22, -s * 0.22),
					c + Vector2(-s * 0.22, -s * 0.8)]), color, 1.5, true)
		"logistics":
			var box := Rect2(c - Vector2(s * 0.7, s * 0.7), Vector2(s * 1.4, s * 1.4))
			draw_rect(box, color, false, w)
			draw_line(box.position, box.end, Color(color, 0.7), 1.5, true)
			draw_line(Vector2(box.end.x, box.position.y), Vector2(box.position.x, box.end.y), Color(color, 0.7), 1.5, true)
		"turns":
			draw_arc(c, s * 0.85, 0, TAU, 24, color, w, true)
			draw_line(c, c + Vector2(0, -s * 0.6), color, w, true)
			draw_line(c, c + Vector2(s * 0.42, 0), color, w, true)
		"pop":
			draw_circle(c + Vector2(0, -s * 0.45), s * 0.32, color)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.7, s * 0.9), c + Vector2(-s * 0.55, s * 0.05),
					c + Vector2(0, -s * 0.05), c + Vector2(s * 0.55, s * 0.05), c + Vector2(s * 0.7, s * 0.9)]), color)
		"gate":
			draw_arc(c, s * 0.8, 0, TAU, 32, color, 3.0, true)
			draw_circle(c, s * 0.45, Color(color, 0.3))
			for i in 4:
				var a := TAU * i / 4.0 + PI / 4.0
				draw_line(c + Vector2(cos(a), sin(a)) * s * 0.8, c + Vector2(cos(a), sin(a)) * s * 1.05, color, 3.0)
		_:
			draw_circle(c, s * 0.4, color)


static func _ngon(c: Vector2, r: float, n: int, phase: float, closed: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n + (1 if closed else 0):
		var a := TAU * i / n + phase
		out.append(c + Vector2(cos(a), sin(a)) * r)
	return out


static func _ellipse(c: Vector2, radii: Vector2, angle: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 33:
		var a := TAU * i / 32.0
		out.append(c + Vector2(cos(a) * radii.x, sin(a) * radii.y).rotated(angle))
	return out
