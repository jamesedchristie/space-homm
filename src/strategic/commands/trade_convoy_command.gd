class_name TradeConvoyCommand
extends GalaxyCommand
## A trade convoy delivers: the fleet's freighters sell their cargo at the world they are docked
## beside (a trading port, or a colony of a power at peace with you, in another system) and are
## used up. The farther from home, the better the price (TraderRules.convoy_value).

var fleet_id: String


func _init(p_faction_id: String = "", p_fleet_id: String = "") -> void:
	faction_id = p_faction_id
	fleet_id = p_fleet_id


func type_name() -> String:
	return "trade_convoy"


func to_dict() -> Dictionary:
	return {"type": type_name(), "faction": faction_id, "fleet": fleet_id}
