class_name RuleBasedAI
extends RefCounted
## Simple utility AI for the active unit. It submits the same commands a human
## does, one per decide() call:
##   1. Use the best-scoring ability from where it stands.
##   2. Otherwise (once per turn) move to the cell that enables the best
##      ability, or approach the nearest enemy around obstacles.
##   3. Otherwise end the turn.
## Scores come from BattleEngine.preview_ability(), so new abilities are
## understood automatically. Statuses carry an "ai_value" in their JSON: how
## good the status is for whoever has it (negative for debuffs).

const KILL_BONUS := 40.0
const SHIELD_WEIGHT := 0.5
const HEAL_WEIGHT := 0.6
const FRIENDLY_FIRE_WEIGHT := 1.5
const SELF_IN_BLAST_PENALTY := 30.0
const THREAT_RANGE := 7
const MIN_SCORE := 1.0
## Bonus per nearby enemy for a firing position with cover from it
## (scaled by how much damage the cover stops).
const COVER_WEIGHT := 14.0
## Units tagged "rusher" (raiders, the infected) like hand to hand: melee abilities
## score this much higher for them, so they close in rather than hang back.
const RUSHER_MELEE_BONUS := 1.5
## Ship class counters (RoleRules): damage to a target this unit counters (x1.5) scores
## 1 + ROLE_FOCUS * 0.5 times its value, so strike craft go for capital ships and flak for fighters.
const ROLE_FOCUS := 0.6
## A status that skips the target's turn is worth its ai_value at this max hull, scaled up
## for bigger targets (x0.5 .. x3).
const SKIP_TURN_HULL := 120.0
## Escorts guarding capital ships: bonus for a firing position within ESCORT_RANGE of a
## friendly capital ship while enemy strike craft are on the field.
const ESCORT_GUARD := 8.0
const ESCORT_RANGE := 2

var _moved_turn_key := ""


func decide(engine: BattleEngine) -> BattleCommand:
	var unit := engine.state.active_unit()
	if unit == null:
		return null
	if not engine.state.pending_choice.is_empty():
		return ChooseOptionCommand.new(unit.id, _pick_choice(engine, unit))
	var best := best_action(engine, unit, unit.cell, unit.ap)
	if best["score"] >= MIN_SCORE:
		return UseAbilityCommand.new(unit.id, best["ability"], best["target"])

	var turn_key := "%d:%s" % [engine.state.round_number, unit.id]
	if _moved_turn_key != turn_key:
		_moved_turn_key = turn_key
		var dest := _choose_move(engine, unit)
		if dest != unit.cell:
			return MoveCommand.new(unit.id, dest)
	# Nothing better to do: stand watch if an enemy is close (abilities that end
	# the turn, like overwatch, are only ever a last resort).
	var watch := _turn_ending_option(engine, unit)
	if not watch.is_empty():
		return UseAbilityCommand.new(unit.id, watch, unit.cell)
	return EndTurnCommand.new(unit.id)


func _turn_ending_option(engine: BattleEngine, unit: BattleUnit) -> String:
	var threatened := false
	for e in engine.state.living_enemies_of(unit):
		if engine.state.grid.distance(e.cell, unit.cell) <= THREAT_RANGE:
			threatened = true
			break
	if not threatened:
		return ""
	for ability_id in unit.abilities:
		var ability: Dictionary = engine.data.abilities[ability_id]
		if ability.get("ends_turn", false) and engine.ability_error(unit.id, ability_id).is_empty():
			return ability_id
	return ""


## Story choices: the first option, unless it's a skill check the team will
## probably fail; then the first option without a check.
func _pick_choice(engine: BattleEngine, unit: BattleUnit) -> int:
	var trigger: Dictionary = engine.state.triggers[engine.state.pending_choice["trigger"]]
	var choices: Array = trigger.get("choices", [])
	for i in choices.size():
		var odds := engine.check_odds(choices[i], unit.team)
		if odds.is_empty() or float(odds["chance"]) >= 0.5:
			return i
	return 0


## Best ability use if `unit` stood on from_cell with ap_budget AP.
## Returns {"score": float, "ability": String, "target": Vector2i}.
const OBJECTIVE_TARGET_BONUS := 60.0
## How much the AI dislikes standing within a blast radius of explosive scenery (in cover-safety units).
const BLAST_ZONE_PENALTY := 12.0


func best_action(engine: BattleEngine, unit: BattleUnit, from_cell: Vector2i, ap_budget: int) -> Dictionary:
	var best := {"score": 0.0, "ability": "", "target": from_cell}
	var enemies := engine.state.living_enemies_of(unit)
	var threatened := false
	for e in enemies:
		if engine.state.grid.distance(e.cell, from_cell) <= THREAT_RANGE:
			threatened = true
			break

	for ability_id in unit.abilities:
		var ability: Dictionary = engine.data.abilities[ability_id]
		if int(ability.get("ap_cost", 0)) > ap_budget or unit.cooldown_of(ability_id) > 0:
			continue
		if ability.get("ends_turn", false):
			continue  # see _turn_ending_option
		if ability.get("target", "enemy") == "self" and not threatened:
			continue
		for target in _candidate_targets(engine, unit, ability_id, ability, from_cell, enemies):
			var s := score_action(engine, unit, ability_id, ability, target, from_cell)
			if s > best["score"]:
				best = {"score": s, "ability": ability_id, "target": target}
	return best


func score_action(engine: BattleEngine, unit: BattleUnit, ability_id: String, ability: Dictionary,
		target: Vector2i, from_cell: Vector2i) -> float:
	var score := 0.0
	for p in engine.preview_ability(unit.id, ability_id, target, from_cell):
		var other := engine.state.get_unit(p["unit"])
		if other.team != unit.team and other.has_flag("out_of_action"):
			continue  # a ship our boarders are taking: leave it be
		# Hypothetical position: the unit will not be on its current cell.
		if other == unit and from_cell != unit.cell and ability.get("target", "") != "self" and not p.get("screen", false):
			continue
		var harm: float = p["shield_damage"] * SHIELD_WEIGHT + p["hull_damage"]
		# Ship class counters: the damage already includes the multiplier; lean further
		# into targets this unit counters (and away from those it barely scratches).
		var role_mul: float = p.get("role_mul", 1.0)
		if other.team != unit.team and role_mul != 1.0:
			harm *= maxf(0.2, 1.0 + ROLE_FOCUS * (role_mul - 1.0))
		if p["lethal"] and p["hull_damage"] > 0:
			harm += KILL_BONUS
		var help: float = p["heal"] * HEAL_WEIGHT
		for st: Dictionary in p["statuses"]:
			if other.find_status(st["status"]) == null:
				var value: float = float(engine.data.statuses[st["status"]].get("ai_value", 0.0)) * float(st["chance"])
				# Losing a turn hurts a big ship more: scramble the capital ship, not the fighter.
				if "skip_turn" in engine.data.statuses[st["status"]].get("flags", []) and other.team != unit.team:
					value *= clampf(float(other.max_hull()) / SKIP_TURN_HULL, 0.5, 3.0)
				help += value
		var net := help - harm  # how good this is for `other`
		if other.team != unit.team:
			score -= net
		else:
			score += net * (FRIENDLY_FIRE_WEIGHT if net < 0.0 else 1.0)

	# Sabotage: blowing up a target the mission asks for is worth a lot.
	for c in engine.explosives_hit(unit, ability, target):
		if c in engine.objective_targets(unit.team):
			score += OBJECTIVE_TARGET_BONUS
	if score > 0.0 and ability.get("melee", false) and "rusher" in unit.tags:
		score *= RUSHER_MELEE_BONUS
	var radius := int(ability.get("radius", 0))
	var affects: String = ability.get("affects", AbilityRules.default_affects(ability.get("target", "enemy")))
	if from_cell != unit.cell and radius > 0 and affects != "enemies" \
			and engine.state.grid.distance(from_cell, target) <= radius:
		score -= SELF_IN_BLAST_PENALTY
	return score


## Cell-targeted (area) abilities could aim anywhere; only consider cells
## whose blast would touch an enemy.
func _candidate_targets(engine: BattleEngine, unit: BattleUnit, ability_id: String, ability: Dictionary,
		from_cell: Vector2i, enemies: Array[BattleUnit]) -> Array[Vector2i]:
	var cells := engine.ability_targets(unit.id, ability_id, from_cell)
	if ability.get("target", "enemy") != "cell":
		return cells
	var radius := int(ability.get("radius", 0))
	var out: Array[Vector2i] = []
	for c in cells:
		for e in enemies:
			if engine.state.grid.distance(c, e.cell) <= radius:
				out.append(c)
				break
	return out


## How well `cell` is covered against the enemies that could shoot at it.
func cover_safety(engine: BattleEngine, unit: BattleUnit, cell: Vector2i) -> float:
	var safety := 0.0
	for e in engine.state.living_enemies_of(unit):
		if engine.state.grid.distance(e.cell, cell) > THREAT_RANGE:
			continue
		var c := CoverRules.evaluate(engine.state, e.cell, cell)
		safety += (1.0 - float(c["multiplier"])) * COVER_WEIGHT
	# Cover behind a fuel drum is a trap: one shot at the drum and the blast ignores cover.
	if safety > 0.0:
		for n in engine.state.grid.cells_within(cell, 2):
			if engine.is_explosive(n):
				var radius := int(engine.state.grid.terrain_def(n)["explosive"].get("radius", 1))
				if engine.state.grid.distance(n, cell) <= radius:
					safety -= BLAST_ZONE_PENALTY
					break
	return safety


## The friendly capital ships an escort should screen: only for escort-class units, and
## only while the enemy has strike craft (the capital ships' bane) on the field.
func escort_wards(engine: BattleEngine, unit: BattleUnit) -> Array[BattleUnit]:
	var out: Array[BattleUnit] = []
	if RoleRules.class_of(unit.def) != "escort":
		return out
	var threat := false
	for e in engine.state.living_enemies_of(unit):
		if RoleRules.class_of(e.def) == "strike" and (not engine.state.fog_enabled or engine.state.is_visible(unit.team, e.cell)):
			threat = true
			break
	if not threat:
		return out
	for u in engine.state.living_units():
		if u.team == unit.team and u != unit and RoleRules.class_of(u.def) == "capital":
			out.append(u)
	return out


## Bonus for an escort standing at `cell`: close to a capital ship it screens.
func escort_bonus(engine: BattleEngine, cell: Vector2i, wards: Array[BattleUnit]) -> float:
	for w in wards:
		if engine.state.grid.distance(cell, w.cell) <= ESCORT_RANGE:
			return ESCORT_GUARD
	return 0.0


func _choose_move(engine: BattleEngine, unit: BattleUnit) -> Vector2i:
	var reach := engine.reachable_cells(unit.id)
	var best_cell := unit.cell
	var best_score := MIN_SCORE
	var wards := escort_wards(engine, unit)
	for cell: Vector2i in reach:
		if cell == unit.cell:
			continue
		var cost: int = reach[cell]["cost"]
		var s: float = best_action(engine, unit, cell, unit.ap - cost)["score"] - 0.01 * cost
		if s > 0.0:
			s += cover_safety(engine, unit, cell)
			s += escort_bonus(engine, cell, wards)
		if s > best_score:
			best_score = s
			best_cell = cell
	if best_cell != unit.cell:
		return best_cell

	# Nothing to shoot from anywhere reachable: head for what the mission wants blown up, else close
	# in on the nearest enemy.
	var sources: Array[Vector2i] = engine.objective_targets(unit.team)
	if sources.is_empty():
		for e in engine.state.living_enemies_of(unit):
			sources.append(e.cell)
	if sources.is_empty():
		return unit.cell
	var field := Pathfinding.distance_field(engine.state.grid, sources)
	var best_dist: int = field.get(unit.cell, 1 << 30)
	for cell: Vector2i in reach:
		var d: int = field.get(cell, 1 << 30)
		if d < best_dist or (d == best_dist and cell != unit.cell and best_cell != unit.cell
				and reach[cell]["cost"] < reach[best_cell]["cost"]):
			best_dist = d
			best_cell = cell
	return best_cell
