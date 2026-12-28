class_name DiplomacyCommand
extends GalaxyCommand
## action: "propose_peace" (the target answers by DiplomacyRules),
##         "declare_war", or "gift" (credits, improves the target's opinion).
## An AI faction offers a player-run one peace with "offer_peace"; the player answers
## with "accept_peace" or "refuse_peace" (target = the offerer).
## Border disputes (BorderRules): "claim_border" claims a star system from the target (`system`, or the
## one that suits the claimant best if empty); the target
## answers with "cede_border", "pay_border" or "refuse_border" (target = the claimant).
## A trader's route offer (TraderRules) is answered with "accept_route" or "refuse_route" (target = the trader).

var target: String
var action: String
var system: String


func _init(p_faction_id: String = "", p_target: String = "", p_action: String = "", p_system: String = "") -> void:
	faction_id = p_faction_id
	target = p_target
	action = p_action
	system = p_system


func type_name() -> String:
	return "diplomacy"


func to_dict() -> Dictionary:
	return {"type": type_name(), "faction": faction_id, "target": target, "action": action, "system": system}
