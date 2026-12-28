class_name ManageQueueCommand
extends GalaxyCommand
## Edits a system's backlog (Planet.backlog): action "remove" (index), "up" (index: one place
## earlier; index 0 swaps with nothing), "repeat" (index: toggle), "cancel" (the build in
## progress: half its cost back, or all of it if no turn of work went in yet), "rush" (pay credits to have
## the build in progress finished next turn, see RushRules).

var planet_id: String
var action: String
var index := 0


func _init(p_faction_id: String = "", p_planet_id: String = "", p_action: String = "", p_index: int = 0) -> void:
	faction_id = p_faction_id
	planet_id = p_planet_id
	action = p_action
	index = p_index


func type_name() -> String:
	return "manage_queue"


func to_dict() -> Dictionary:
	return {"type": type_name(), "faction": faction_id, "planet": planet_id, "action": action, "index": index}
