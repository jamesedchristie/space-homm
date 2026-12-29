class_name ChooseLegacyCommand
extends GalaxyCommand
## Takes one of the three legacy cards a new level of renown offers (RenownRules).

var legacy_id: String


func _init(p_faction_id: String = "", p_legacy_id: String = "") -> void:
	faction_id = p_faction_id
	legacy_id = p_legacy_id


func type_name() -> String:
	return "choose_legacy"


func to_dict() -> Dictionary:
	return {"type": type_name(), "faction": faction_id, "legacy": legacy_id}
