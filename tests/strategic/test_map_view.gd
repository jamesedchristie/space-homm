extends TestCase
## What keeps the map quick and readable: the 3D resolution budget, scenery in swarms, a free middle.


func test_3d_is_drawn_within_a_pixel_budget() -> void:
	assert_eq(GameSettings.scale_for(Vector2i(1600, 900), "balanced"), 1.0, "small windows are drawn in full")
	var retina := Vector2i(3024, 1964)
	var scale := GameSettings.scale_for(retina, "balanced")
	assert_true(scale < 0.7, "%.2f" % scale)
	assert_true(absf(retina.x * scale * retina.y * scale - 1920 * 1200) < 5000)
	assert_true(GameSettings.scale_for(retina, "fast") < scale)
	assert_eq(GameSettings.scale_for(retina, "sharp"), 1.0)


func test_scenery_is_one_swarm_per_kind_and_shows_only_where_wanted() -> void:
	var field := DecorField.new()
	var terrain: Dictionary = DataRegistry.get_default().galaxy_terrain["crystal_shoal"]
	for q in 20:
		RegionProps.fill(field, terrain, Vector2i(q, 0), Vector3(q * 2.0, 0, 0), 100 + q, true)
	field.show_where(func(_c: Vector2i) -> bool: return true)
	assert_eq(field.get_child_count(), 1, "20 hexes, one draw")
	assert_eq((field.get_child(0) as MultiMeshInstance3D).multimesh.instance_count, 60)
	field.show_where(func(c: Vector2i) -> bool: return c.x < 5)
	var shown := field.get_children().filter(func(n: Node) -> bool: return not n.is_queued_for_deletion())
	assert_eq(shown.size(), 1)
	assert_eq((shown[0] as MultiMeshInstance3D).multimesh.instance_count, 15)
	field.free()


func test_scenery_leaves_the_middle_of_a_hex_free() -> void:
	for id in ["crystal_shoal", "ice_drift", "verdant_bloom", "ember_nebula"]:
		var field := DecorField.new()
		RegionProps.fill(field, DataRegistry.get_default().galaxy_terrain[id], Vector2i.ZERO, Vector3.ZERO, 7, true)
		for group: Dictionary in field._groups.values():
			for item: Array in group["items"]:
				var at: Vector3 = (item[1] as Transform3D).origin
				assert_true(Vector2(at.x, at.z).length() > 0.38, "%s at %s" % [id, at])
		field.free()
