class_name JumpCommand
extends GalaxyCommand
## Sector campaigns: send a fleet standing at its system's jump gate to another star system the
## faction knows of. It vanishes into transit and arrives some turns later (GalaxyEngine.jump_turns).

var fleet_id: String
var system_id: String


func _init(p_faction_id: String = "", p_fleet_id: String = "", p_system_id: String = "") -> void:
	faction_id = p_faction_id
	fleet_id = p_fleet_id
	system_id = p_system_id


func type_name() -> String:
	return "jump"


func to_dict() -> Dictionary:
	return {"type": type_name(), "faction": faction_id, "fleet": fleet_id, "system": system_id}
