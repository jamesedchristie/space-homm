class_name RushRules
extends RefCounted
## Rush building: paying credits so that what a system is building is finished at the start of the
## owner's next turn (ManageQueueCommand "rush"). The price is economy.json "rush": `rate` times what the
## item is worth, for the share of its build time that is skipped, and at least `min_per_turn` for each
## turn skipped. Megaprojects can't be rushed (the Ascension Gate wins the game), nor can anything in a
## blockaded system. The credits are not part of a cancelled build's refund.


## Turns a rush would save: all that is left but the last one.
static func turns_saved(planet: Planet) -> int:
	return maxi(0, int(planet.queue.get("turns", 0)) - int(planet.queue.get("progress", 0)) - 1)


## What an item is worth in credits: alloys count one for one, strategic resources at the market's price.
static func value(engine: GalaxyEngine, kind: String, item: String) -> float:
	var total := 0.0
	var cost := EmpireRules.item_cost(engine, kind, item)
	for k: String in cost:
		total += int(cost[k]) * float(TradeRules.price(engine, k) if DepositRules.is_strategic(engine.data, k) else 1)
	return total


## Credits to finish the planet's current build next turn (0 if there is nothing to skip).
static func price(engine: GalaxyEngine, planet: Planet) -> int:
	var saved := turns_saved(planet)
	if saved <= 0:
		return 0
	var tuning: Dictionary = engine.data.economy.get("rush", {})
	var share := float(saved) / float(planet.queue["turns"])
	var full := value(engine, planet.queue["kind"], planet.queue["item"]) * float(tuning.get("rate", 2.0)) * share \
			* maxf(1.0 + EmpireRules.modifier(engine, planet.owner, "rush_cost"), 0.2)
	return maxi(ceili(full / 5.0) * 5, saved * int(tuning.get("min_per_turn", 10)))


## Why the planet's build can't be rushed ("" if it can).
static func error(engine: GalaxyEngine, planet: Planet) -> String:
	if planet.queue.is_empty():
		return "Nothing is being built"
	if planet.queue["kind"] == "megaproject":
		return "Wonders can't be rushed"
	if planet.is_blockaded():
		return "Blockaded: no work gets done here"
	if turns_saved(planet) <= 0:
		return "It is finished next turn anyway"
	return EmpireRules.afford_error(engine, planet.owner, {"credits": price(engine, planet)})


static func rush(engine: GalaxyEngine, planet: Planet) -> void:
	var credits := price(engine, planet)
	EmpireRules.pay(engine, planet.owner, {"credits": credits})
	planet.queue["progress"] = int(planet.queue["turns"]) - 1
	engine.emit({"type": GalaxyEvents.BUILD_RUSHED, "faction": planet.owner, "planet": planet.id,
			"kind": planet.queue["kind"], "item": planet.queue["item"], "credits": credits})
