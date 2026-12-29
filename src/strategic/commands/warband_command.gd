class_name WarbandCommand
extends GalaxyCommand
## What a power does about a warband (WarbandRules): "scan" it, "call" friends for relief, "hire"
## privateers, or "relieve" a friend it is heading for with one of its own fleets.

var warband_id: String
var action: String
var fleet_id: String


func _init(p_faction_id: String = "", p_warband_id: String = "", p_action: String = "", p_fleet_id: String = "") -> void:
	faction_id = p_faction_id
	warband_id = p_warband_id
	action = p_action
	fleet_id = p_fleet_id


func type_name() -> String:
	return "warband"


func to_dict() -> Dictionary:
	return {"type": type_name(), "faction": faction_id, "warband": warband_id, "action": action, "fleet": fleet_id}
