class_name FoundStationCommand
extends GalaxyCommand
## A Colony Ship founds a space station (SiteRules): on the hex its fleet is on, or on `cell`, which
## it flies to by itself first (a standing order, like OrderShipCommand's). The ship is used up.

const HERE := Vector2i(-9999, -9999)
const ACTION := "station"

var fleet_id: String
var ship_uid: String
var cell := HERE


func _init(p_faction_id: String = "", p_fleet_id: String = "", p_ship_uid: String = "", p_cell: Vector2i = HERE) -> void:
	faction_id = p_faction_id
	fleet_id = p_fleet_id
	ship_uid = p_ship_uid
	cell = p_cell


func type_name() -> String:
	return "found_station"


func to_dict() -> Dictionary:
	return {"type": type_name(), "faction": faction_id, "fleet": fleet_id, "ship": ship_uid, "cell": [cell.x, cell.y]}
