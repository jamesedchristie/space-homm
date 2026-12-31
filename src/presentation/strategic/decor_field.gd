class_name DecorField
extends Node3D
## The small scenery of a whole map (rocks, ice, crystals...), drawn as one swarm per kind instead of a
## few nodes in every hex: a map has hundreds of these hexes. add() what stands where while building the
## board, then show_where() decides which hexes show theirs.

var _groups := {}  # "mesh|material" -> {"mesh", "material", "items": [[cell, Transform3D, custom Color]], "node"}


func add(mesh: Mesh, material: Material, cell: Vector2i, at: Transform3D, custom: Color = Color(0, 0, 0, 0)) -> void:
	var key := "%d|%d" % [mesh.get_instance_id(), material.get_instance_id()]
	var group: Dictionary = _groups.get_or_add(key, {"mesh": mesh, "material": material, "items": []})
	(group["items"] as Array).append([cell, at, custom])


## Shows the scenery of the hexes for which `wanted` (cell -> bool) says yes.
func show_where(wanted: Callable) -> void:
	var known := {}
	for key: String in _groups:
		var group: Dictionary = _groups[key]
		var items: Array = []
		for item: Array in group["items"]:
			if not known.has(item[0]):
				known[item[0]] = wanted.call(item[0])
			if known[item[0]]:
				items.append([item[1], item[2]])
		if group.has("node"):
			if group["shown"] == items.size():
				continue
			(group["node"] as Node).queue_free()
			group.erase("node")
		group["shown"] = items.size()
		if not items.is_empty():
			group["node"] = SpaceKit.swarm(group["mesh"], group["material"], items)
			add_child(group["node"])
