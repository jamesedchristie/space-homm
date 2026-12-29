class_name DelveCommand
extends GalaxyCommand
## Answers a delve (DelveRules): a door to go through, or DelveRules.LEAVE.

var door: int


func _init(p_faction_id: String = "", p_door: int = DelveRules.LEAVE) -> void:
	faction_id = p_faction_id
	door = p_door


func type_name() -> String:
	return "delve"


func to_dict() -> Dictionary:
	return {"type": type_name(), "faction": faction_id, "door": door}
