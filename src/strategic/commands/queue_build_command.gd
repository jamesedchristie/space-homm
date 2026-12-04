class_name QueueBuildCommand
extends GalaxyCommand
## Start building something in one of the faction's systems. The cost is paid
## up front; it completes after the item's build turns. kind: "building" | "unit".
## body_id: which body a building goes on ("" = the first body it fits).

var planet_id: String
var kind: String
var item_id: String
var body_id: String
## How many to build (ships: a batch), and whether the order repeats for good (a production schedule).
## While the system is busy the order joins its backlog (Planet.backlog) and is paid for when it starts.
var count := 1
var repeat := false


func _init(p_faction_id: String = "", p_planet_id: String = "", p_kind: String = "", p_item_id: String = "",
		p_body_id: String = "", p_count: int = 1, p_repeat: bool = false) -> void:
	faction_id = p_faction_id
	planet_id = p_planet_id
	kind = p_kind
	item_id = p_item_id
	body_id = p_body_id
	count = maxi(p_count, 1)
	repeat = p_repeat


func type_name() -> String:
	return "queue_build"


func to_dict() -> Dictionary:
	return {"type": type_name(), "faction": faction_id, "planet": planet_id, "kind": kind, "item": item_id, "body": body_id,
			"count": count, "repeat": repeat}
