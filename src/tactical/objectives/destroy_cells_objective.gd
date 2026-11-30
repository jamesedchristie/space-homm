class_name DestroyCellsObjective
extends BattleObjective
## {"type": "destroy", "team": 0, "cells": [[c, r], ...], "description"}: `team` wins once none of
## the cells holds explosive scenery any more (shoot the fuel tanks, or blow them up with something
## else). Sabotage missions.

var _cells: Array[Vector2i] = []


func setup(state: BattleState) -> void:
	_cells.clear()
	for pos: Array in def.get("cells", []):
		_cells.append(state.grid.cell_from_layout(Vector2i(int(pos[0]), int(pos[1]))))


func marked_cells() -> Array[Vector2i]:
	return _cells.filter(func(c: Vector2i) -> bool: return true)


func remaining(state: BattleState) -> int:
	var n := 0
	for c in _cells:
		if state.grid.terrain_def(c).has("explosive"):
			n += 1
	return n


func evaluate(state: BattleState) -> int:
	if not _cells.is_empty() and remaining(state) == 0:
		return int(def.get("team", 0))
	return BattleState.NO_WINNER


func describe() -> String:
	return def.get("description", "Destroy the targets")
