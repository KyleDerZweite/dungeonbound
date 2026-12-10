extends RefCounted

const DIRECTIONS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]
const BUDGET_MS := 180
const SEARCH_ROUNDS := 64
const SCORE_EPSILON := 0.00001

var _items: Dictionary
var _valid: Dictionary
var _size: Vector2i
var _deadline: int


## Each solver instance runs on copied inventory data and can run off the main thread.
func solve(input: Dictionary, budget_ms := BUDGET_MS) -> Dictionary:
	var start := Time.get_ticks_usec()
	var budget := maxi(budget_ms, 0) * 1000
	_deadline = start + budget
	_items = {}
	_valid = input["valid_cells"]
	_size = input["size"]

	var current := {}
	var occupied := {}
	var fixed := {}
	var movable: Array = []
	for item in input["items"]:
		var id: int = item["item_id"]
		_items[id] = item
		if item["movable"]:
			movable.append(id)
		if item["container"] != "combat":
			continue
		var placement := _placement(item["shape_cells"][item["rot"]], Vector2i(item["x"], item["y"]), item["rot"])
		if placement.is_empty() or not _fits(placement, occupied):
			return {"error": "The current loadout does not fit the detected inventory grid."}
		_put(current, occupied, id, placement)
		if not item["movable"]:
			fixed[id] = placement

	var baseline := _measure(current, occupied)
	var best := current
	var best_value := baseline
	var candidates := {}
	var area := {}
	var density := {}
	for id in movable:
		var item: Dictionary = _items[id]
		area[id] = item["shape_cells"][0].size()
		density[id] = float(item["base_score"]) / area[id]
	movable.sort_custom(func(a, b):
		return a < b if density[a] == density[b] else density[a] > density[b])
	# Reserve search time even when there are more candidates than we can enumerate.
	var enumeration_deadline := start + budget / 2.0
	# Placement geometry is shared by pieces with the same shape and starting rotation.
	var by_shape := {}
	for id in movable:
		if Time.get_ticks_usec() >= enumeration_deadline:
			break
		var item: Dictionary = _items[id]
		var key := [item["shape_cells"], item["rot"]]
		if not by_shape.has(key):
			by_shape[key] = _placements(item["shape_cells"], item["rot"], enumeration_deadline)
		candidates[id] = by_shape[key]

	var rng := RandomNumberGenerator.new()
	rng.seed = 70241
	for round_index in SEARCH_ROUNDS:
		if _expired() or candidates.is_empty():
			break
		var order := movable
		var seed_layout: Dictionary
		if round_index == 0:
			seed_layout = current
		elif round_index <= 2:
			seed_layout = fixed
			if round_index == 2:
				# Give large pieces a chance before small pieces split up the free space.
				order = movable.duplicate()
				order.sort_custom(func(a, b):
					if area[a] != area[b]:
						return area[a] > area[b]
					return a < b if density[a] == density[b] else density[a] > density[b])
		else:
			seed_layout = best.duplicate()
			var removable := best.keys().filter(func(id): return not fixed.has(id))
			var remove_count := mini(removable.size(), 1 + (round_index % 5))
			for i in remove_count:
				var index := rng.randi_range(0, removable.size() - 1)
				seed_layout.erase(removable.pop_at(index))
			# Some repairs prioritize a different item, allowing swaps and different rotations.
			if not movable.is_empty():
				order = movable.duplicate()
				order.push_front(order.pop_at(rng.randi_range(0, order.size() - 1)))
		var trial := _fill(seed_layout, order, candidates)
		if _better(trial["value"], best_value):
			best = trial["layout"]
			best_value = trial["value"]
	return _result(current, best, baseline, best_value)


func _expired() -> bool:
	return Time.get_ticks_usec() >= _deadline


func _placements(shapes: Array, current_rot: int, deadline: float) -> Array:
	var result: Array = []
	var seen := {}
	for quarter_turn in 4:
		# Prefer the current orientation when a symmetric shape covers the same cells.
		var rot := posmod(current_rot + quarter_turn, 4)
		var shape: Array = shapes[rot]
		var key := shape.duplicate()
		key.sort()
		if seen.has(key):
			continue
		seen[key] = true
		var low: Vector2i = shape[0]
		var high := low
		for cell in shape:
			low = low.min(cell)
			high = high.max(cell)
		for y in range(-low.y, _size.y - high.y):
			for x in range(-low.x, _size.x - high.x):
				if Time.get_ticks_usec() >= deadline:
					return result
				var placement := _placement(shape, Vector2i(x, y), rot)
				if not placement.is_empty():
					result.append(placement)
	return result


func _placement(shape: Array, origin: Vector2i, rot: int) -> Dictionary:
	var cells: Array[Vector2i] = []
	var covered := {}
	for offset in shape:
		var cell: Vector2i = origin + offset
		if not _valid.has(cell):
			return {}
		cells.append(cell)
		covered[cell] = true
	if cells.is_empty():
		return {}
	var border := {}
	for cell in cells:
		for side in DIRECTIONS.size():
			var neighbor: Vector2i = cell + DIRECTIONS[side]
			if _valid.has(neighbor) and not covered.has(neighbor):
				border[neighbor] = int(border.get(neighbor, 0)) | (1 << side)
	return {"x": origin.x, "y": origin.y,
		"rot": rot, "cells": cells, "border": border}


func _fits(placement: Dictionary, occupied: Dictionary) -> bool:
	for cell in placement["cells"]:
		if occupied.has(cell):
			return false
	return true


func _put(layout: Dictionary, occupied: Dictionary, id: int, placement: Dictionary) -> void:
	layout[id] = placement
	for cell in placement["cells"]:
		occupied[cell] = id


func _fill(seed_layout: Dictionary, order: Array, candidates: Dictionary) -> Dictionary:
	var layout := {}
	var occupied := {}
	for id in seed_layout:
		_put(layout, occupied, id, seed_layout[id])
	for id in order:
		if _expired():
			break
		if layout.has(id) or not candidates.has(id):
			continue
		var item: Dictionary = _items[id]
		var choice := {}
		var value := []
		var neighbor_counts := {}
		for placement in candidates[id]:
			if _expired():
				break
			if not _fits(placement, occupied):
				continue
			var power: float = item["base_score"] + _adjacency_gain(item, placement, layout, occupied, neighbor_counts)
			if power < -SCORE_EPSILON:
				continue
			# For equal gain, prefer placements that touch walls or other items.
			var proposal := [power, -_open_neighbors(placement, occupied), _stability(item, placement)]
			if choice.is_empty() or _better(proposal, value):
				choice = placement
				value = proposal
		if not choice.is_empty():
			_put(layout, occupied, id, choice)
	return {"layout": layout, "value": _measure(layout, occupied)}


func _open_neighbors(placement: Dictionary, occupied: Dictionary) -> int:
	var count := 0
	for cell in placement["border"]:
		if not occupied.has(cell):
			count += 1
	return count


func _adjacency_gain(item: Dictionary, placement: Dictionary, layout: Dictionary, occupied: Dictionary, counts: Dictionary) -> float:
	var rules: Dictionary = item["adjacency"]
	var touches := _touches(placement, occupied)
	var own_matches := 0
	var gain := 0.0
	for other_id in touches:
		var other: Dictionary = _items[other_id]
		var directions: int = touches[other_id]
		if _matches(rules, other, directions):
			own_matches += 1
		var reverse := ((directions & 5) << 1) | ((directions & 10) >> 1)
		if _matches(other["adjacency"], item, reverse):
			if not counts.has(other_id):
				counts[other_id] = _matching_neighbors(other["adjacency"], layout[other_id], occupied)
			var count: int = counts[other_id]
			gain += _bonus(other["adjacency"], count + 1) - _bonus(other["adjacency"], count)
	return gain + _bonus(rules, own_matches)


## Combine touching edges by instance so a wide item counts as one neighbor.
func _touches(placement: Dictionary, occupied: Dictionary) -> Dictionary:
	var touches := {}
	var border: Dictionary = placement["border"]
	for cell in border:
		if occupied.has(cell):
			var id: int = occupied[cell]
			touches[id] = int(touches.get(id, 0)) | int(border[cell])
	return touches


func _matching_neighbors(rule: Dictionary, placement: Dictionary, occupied: Dictionary) -> int:
	if rule.is_empty():
		return 0
	var count := 0
	var touches := _touches(placement, occupied)
	for id in touches:
		if _matches(rule, _items[id], touches[id]):
			count += 1
	return count


func _matches(rule: Dictionary, neighbor: Dictionary, directions: int) -> bool:
	if rule.is_empty() or (int(rule["directions"]) & directions) == 0:
		return false
	var tags: Array = rule["tags"]
	return tags.is_empty() or tags.any(func(tag): return neighbor["tags"].has(tag))


func _bonus(rule: Dictionary, count: int) -> float:
	return float(rule["points"]) * count if not rule.is_empty() and count >= rule["minimum"] else 0.0


func _measure(layout: Dictionary, occupied: Dictionary) -> Array:
	var power := 0.0
	var stability := 0
	for id in layout:
		var item: Dictionary = _items[id]
		var placement: Dictionary = layout[id]
		var rule: Dictionary = item["adjacency"]
		power += float(item["base_score"]) + _bonus(rule, _matching_neighbors(rule, placement, occupied))
		stability += _stability(item, placement)
	return [power, layout.size(), stability]


func _stability(item: Dictionary, placement: Dictionary) -> int:
	if item["container"] != "combat":
		return 0
	return 2 if _same_position(item, placement) else 1


func _same_position(a: Dictionary, b: Dictionary) -> bool:
	return a["x"] == b["x"] and a["y"] == b["y"] and a["rot"] == b["rot"]


func _better(a: Array, b: Array) -> bool:
	var power_diff: float = a[0] - b[0]
	if absf(power_diff) > SCORE_EPSILON:
		return power_diff > 0.0
	if a[1] != b[1]:
		return a[1] > b[1]
	return a[2] > b[2]


func _result(current: Dictionary, best: Dictionary, baseline: Array, value: Array) -> Dictionary:
	var placements: Array = []
	var added: Array = []
	var removed: Array = []
	var moves := PackedStringArray()
	for id in current:
		if not best.has(id):
			var old: Dictionary = current[id].duplicate()
			old.erase("border")
			old["item_id"] = id
			removed.append(old)
			moves.append("Stow %s from (%d, %d)" % [_items[id]["display_name"], old["x"] + 1, old["y"] + 1])
	for id in best:
		var target: Dictionary = best[id].duplicate()
		target.erase("border")
		target["item_id"] = id
		var item: Dictionary = _items[id]
		target["change"] = "keep"
		if not current.has(id):
			added.append(id)
			target["change"] = "add"
		elif not _same_position(current[id], target):
			target["change"] = "move"
		if target["change"] != "keep":
			var number := moves.size() + 1
			target["move_number"] = number
			var action := "Bring in %s" % item["display_name"] if target["change"] == "add" else (
				"Move %s from (%d, %d)" % [item["display_name"], item["x"] + 1, item["y"] + 1])
			moves.append("%d. %s to (%d, %d), %d°" % [number, action, target["x"] + 1, target["y"] + 1, target["rot"] * 90])
		placements.append(target)
	return {"placements": placements, "added": added, "removed": removed, "moves": moves,
		"score_delta": value[0] - baseline[0], "item_delta": value[1] - baseline[1]}
