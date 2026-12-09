class_name OperationCommand
extends GalaxyCommand
## A hero operation (OperationRules): the fleet's commander leads a squad into the system next to it.
## It sets up the mission; the mission's result decides what happens.

var fleet_id: String
var mission_id: String
var planet_id: String


func _init(p_faction_id: String = "", p_fleet_id: String = "", p_mission_id: String = "", p_planet_id: String = "") -> void:
	faction_id = p_faction_id
	fleet_id = p_fleet_id
	mission_id = p_mission_id
	planet_id = p_planet_id


func type_name() -> String:
	return "operation"


func to_dict() -> Dictionary:
	return {"type": type_name(), "faction": faction_id, "fleet": fleet_id, "mission": mission_id, "planet": planet_id}
