extends RefCounted

const State = preload("res://dbo/state.gd")
const Score = preload("res://dbo/score.gd")
const COMBAT_GRID := 0
const EDGE_SIDES := {
	"left": 1, "right": 2, "up": 4, "top": 4, "above": 4,
	"down": 8, "bottom": 8, "below": 8, "horizontal": 3, "vertical": 12,
}


static func source(root: Node) -> Dictionary:
	var global := root.get_node_or_null("Global")
	var run = State.p(global, "current_run")
	var player = State.p(run, "player")
	if player == null:
		return {}
	var char_id := str(State.p(run, "character_id", State.p(global, "selected_character_id", "")))
	var inventory = State.inventory_of(root, char_id)
	var placements = State.p(inventory, "placements")
	if not placements is Array:
		return {}
	return {"inventory": inventory, "placements": placements, "player": player,
		"char_id": char_id, "run_seed": State.p(run, "run_seed", 0)}


## Ranks every visible grid and returns the best combat-grid match.
## The EQUIPMENT preview (item_grid_ui under EquippedPreviewRow) wins; an exact inventory binding,
## a combat grid index and combat pieces add confidence. Every check is type-safe: in the release
## build a script error silently aborts the function, which is what broke F6 before.
static func find_grid(root: Node, inventory) -> Control:
	if inventory == null:
		return null
	var best: Control = null
	var best_score := 0
	for node in _grid_nodes(root):
		var score := _grid_score(node, inventory)
		if score > best_score:
			best = node
			best_score = score
	if best == null:
		print("[DBO] find_grid: no combat grid. Candidates:\n", describe_grids(root, inventory))
	else:
		print("[DBO] find_grid: ", best.get_path(), " score=", best_score)
	return best


## One line per grid-like Control: path, visibility, size, score and its scalar script variables.
## Built with str() only, so one odd value cannot blank the whole line.
static func describe_grids(root: Node, inventory) -> String:
	var lines := PackedStringArray()
	for node in _grid_nodes(root, true):
		var vars := PackedStringArray()
		for prop in node.get_property_list():
			if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				var v = node.get(prop.name)
				var shown := _short(v) if typeof(v) == TYPE_OBJECT else str(v)
				if typeof(v) == TYPE_OBJECT and is_same(v, inventory):
					shown = "same_inv"
				vars.append(str(prop.name, "=", shown.left(40)))
		lines.append(str("  ", node.get_path(), " vis=", node.is_visible_in_tree(), " rect=", node.size,
			" cells=", _grid_size(node), " score=", _grid_score(node, inventory), " | ", " ".join(vars)))
	return "\n".join(lines) if not lines.is_empty() else "  (no item_grid_ui or *Grid controls found)"


static func _short(o) -> String:
	if o == null or not is_instance_valid(o):
		return "null"
	var script = o.get_script()
	return str("<", o.get_class(), " ", script.resource_path.get_file() if script != null else "", ">")


static func _is_item_grid(node: Node) -> bool:
	var script = node.get_script()
	return script != null and script.resource_path.get_file() == "item_grid_ui.gd"


static func _grid_nodes(root: Node, include_hidden := false) -> Array[Control]:
	var out: Array[Control] = []
	for node in root.find_children("*", "Control", true, false):
		if node.name == &"OwnedItemsGrid" or not (include_hidden or node.is_visible_in_tree()):
			continue
		if _is_item_grid(node) or String(node.name).to_lower().ends_with("grid"):
			out.append(node)
	return out


static func _has_ancestor(node: Node, names: Array) -> bool:
	var parent := node.get_parent()
	while parent != null:
		if StringName(parent.name) in names:
			return true
		parent = parent.get_parent()
	return false


## 0 means "not the combat grid".
static func _grid_score(node: Control, inventory) -> int:
	if not node.is_visible_in_tree() or node.name == &"OwnedItemsGrid":
		return 0
	var item_grid := _is_item_grid(node)
	var bound = State.p(node, "inventory", State.p(node, "_inventory", State.p(node, "_inv")))
	var index = State.p(node, "grid_index", State.p(node, "_grid_index", State.p(node, "_grid_id")))
	if not State.is_num(index):
		index = State.p(node, "grid", State.p(node, "_grid", State.p(node, "grid_id")))
	if State.is_num(index) and int(index) != COMBAT_GRID:
		return 0
	# Shop wares, loot drops and pick options never hold the equipped board.
	if _has_ancestor(node, [&"ShopEncounter", &"SellZoneOverlay", &"LootEncounter"]):
		return 0
	var in_preview := _has_ancestor(node, [&"EquippedPreviewRow"])
	var in_sidebar := _has_ancestor(node, [&"Sidebar"])
	var score := 0
	if in_preview and item_grid:
		score += 8
	if typeof(bound) == TYPE_OBJECT and is_same(bound, inventory):
		score += 4
	if State.is_num(index):
		score += 2
	if _looks_like_combat_grid(node, item_grid):
		score += 2
	if score == 0 and not (item_grid and in_sidebar):
		return 0
	if in_sidebar:
		score += 1
	if _grid_size(node) != Vector2i.ZERO:
		score += 1
	return score


static func _looks_like_combat_grid(node: Control, item_grid: bool) -> bool:
	var grid_name := String(node.name).to_lower().replace("_", "")
	return grid_name in ["inventorygrid", "combatgrid", "equipgrid", "loadoutgrid", "grid0"] or (
		item_grid and _has_combat_piece(node, 0))


static func _has_combat_piece(node: Node, depth: int) -> bool:
	if depth > 4:
		return false
	for child in node.get_children():
		if child is CanvasItem and not child.is_visible_in_tree():
			continue
		var placement = State.p(child, "placement", State.p(child, "_placement"))
		var grid = State.p(placement, "grid", State.p(placement, "g"))
		if State.is_num(grid) and int(grid) == COMBAT_GRID and State.is_item(State.p(placement, "item")):
			return true
		if _has_combat_piece(child, depth + 1):
			return true
	return false


## Cell pitch in grid-local pixels. item_grid_ui calls it cell_px (64.0 in the live game).
static func _cell_pitch(grid: Control) -> Vector2:
	for key in ["cell_px", "cell_size", "_cell", "cell"]:
		var v = State.p(grid, key)
		if v is Vector2 or v is Vector2i:
			return Vector2(v)
		if State.is_num(v) and float(v) > 0.0:
			return Vector2.ONE * float(v)
	return Vector2.ZERO


## Grid dimensions in cells: an explicit property if the grid has one, else the control size divided
## by the cell pitch (live: 384x256 at 64 px = the 6x4 drop tray, 320x320 = 5x5 pick grids).
static func _grid_size(grid: Control) -> Vector2i:
	for key in ["grid_cells", "_size", "grid_size", "cells_size"]:
		var v = State.p(grid, key)
		if (v is Vector2i or v is Vector2) and v.x > 0 and v.y > 0:
			return Vector2i(v)
	var pitch := _cell_pitch(grid)
	if pitch.x <= 0.0 or pitch.y <= 0.0:
		return Vector2i.ZERO
	return Vector2i(int(round(grid.size.x / pitch.x)), int(round(grid.size.y / pitch.y)))


static func _call1(o, method: String, arg):
	if typeof(o) != TYPE_OBJECT or not is_instance_valid(o) or not o.has_method(method):
		return null
	return o.call(method, arg)


## Equipment rows the run has not opened yet ("Unlocks at Floor N"). Global.equip_rows_open(char)
## only counts the character's base and bought rows; floor progress opens more rows on top, reported
## by Roguelite.open_equip_rows(floor) and per row by Roguelite.row_unlock_floor(row). A row is open
## when any of these sources opens it. Returns the set of locked row indexes.
static func _locked_rows(root: Node, rows: int, char_id: String) -> Dictionary:
	var global := root.get_node_or_null("Global")
	var roguelite := root.get_node_or_null("Roguelite")
	var open_count := 0
	var known := false
	var bought = _call1(global, "equip_rows_open", char_id)
	if State.is_num(bought) and int(bought) > 0:
		open_count = int(bought)
		known = true
	var floor_number = State.p(State.p(global, "current_run"), "floor_number")
	if State.is_num(floor_number):
		var by_floor = _call1(roguelite, "open_equip_rows", int(floor_number))
		if State.is_num(by_floor) and int(by_floor) > 0:
			open_count = maxi(open_count, int(by_floor))
			known = true
	var locked := {}
	for y in rows:
		if y < open_count:
			continue
		var unlock = _call1(roguelite, "row_unlock_floor", y) if State.is_num(floor_number) else null
		if State.is_num(unlock):
			known = true
			if int(unlock) <= int(floor_number):
				continue
		elif not known:
			continue
		locked[y] = true
	return locked


static func grid_geometry(grid: Control, inventory, char_id := "") -> Dictionary:
	if not is_instance_valid(grid):
		return {}
	var size := _grid_size(grid)
	var cell := _cell_pitch(grid)
	if size.x <= 0 or size.y <= 0 or cell.x <= 0 or cell.y <= 0:
		print("[DBO] grid_geometry: no size/pitch on ", grid.get_path(), " size=", size, " cell=", cell)
		return {}
	var offset = State.p(grid, "grid_origin", Vector2.ZERO)
	if not (offset is Vector2 or offset is Vector2i):
		offset = Vector2.ZERO
	var blocked = State.p(grid, "blocked_cells", State.p(grid, "_blocked_cells", State.p(inventory, "blocked_cells")))
	var valid = State.p(grid, "valid_cells", State.p(grid, "_valid_cells", State.p(inventory, "valid_cells")))
	var blocked_cells = _cell_set(blocked)
	var valid_cells = _cell_set(valid)
	if blocked_cells == null:
		blocked_cells = {}
	if valid_cells == null:
		valid = null
		valid_cells = {}
	var locked := _locked_rows(grid.get_tree().root, size.y, char_id) if grid.is_inside_tree() else {}
	var usable := {}
	var unusable: Array[Vector2i] = []
	for y in size.y:
		for x in size.x:
			var coord := Vector2i(x, y)
			if not locked.has(y) and not blocked_cells.has(coord) and (valid == null or valid_cells.has(coord)):
				usable[coord] = true
			else:
				unusable.append(coord)
	return {"size": size, "cell": cell, "origin": Vector2(offset),
		"valid_cells": usable, "blocked_cells": unusable, "locked_rows": locked.keys()}


## Accept coordinate lists and coordinate-keyed masks. Reject unknown mask encodings.
static func _cell_set(raw):
	var cells := {}
	if raw == null:
		return cells
	if raw is Dictionary:
		for coord in raw:
			if not (coord is Vector2i or coord is Vector2) or not raw[coord] is bool:
				return null
			if raw[coord]:
				cells[Vector2i(coord)] = true
		return cells
	if raw is PackedVector2Array:
		raw = Array(raw)
	if not raw is Array:
		return null
	if not raw.is_empty() and State.is_num(raw[0]):
		if raw.size() % 2 != 0:
			return null
		for i in range(0, raw.size(), 2):
			if not (State.is_num(raw[i]) and State.is_num(raw[i + 1])):
				return null
			cells[Vector2i(int(raw[i]), int(raw[i + 1]))] = true
		return cells
	for coord in raw:
		if coord is Vector2 or coord is Vector2i:
			cells[Vector2i(coord)] = true
		elif coord is Array and coord.size() == 2 and State.is_num(coord[0]) and State.is_num(coord[1]):
			cells[Vector2i(int(coord[0]), int(coord[1]))] = true
		else:
			return null
	return cells


## A placement identifies an instance even when two placements share one item resource.
## Compare the live state before publishing a result and while the preview is open.
static func placement_signature(data: Dictionary) -> Array:
	if data.is_empty():
		return []
	var inventory = data["inventory"]
	var signature: Array = [data["char_id"], data["run_seed"], inventory.get_instance_id() if inventory is Object else 0]
	for placement in data["placements"]:
		var item = State.p(placement, "item")
		if State.is_item(item):
			signature.append([item.get_instance_id(), State.p(placement, "grid", State.p(placement, "g")),
				State.p(placement, "x"), State.p(placement, "y"), State.p(placement, "rot", State.p(placement, "r")),
				State.p(item, "level")])
	return signature


static func capture(data: Dictionary, geometry: Dictionary, ctx: Dictionary, weights: Dictionary) -> Dictionary:
	var items: Array = []
	for index in data["placements"].size():
		var placement = data["placements"][index]
		var item = State.p(placement, "item")
		if not State.is_item(item):
			return {"error": "An inventory item could not be read."}
		var grid = State.p(placement, "grid", State.p(placement, "g"))
		var x = State.p(placement, "x")
		var y = State.p(placement, "y")
		var rotation = State.p(placement, "rot", State.p(placement, "r"))
		var combat: bool = grid == COMBAT_GRID
		if not grid is int or (combat and not (x is int and y is int and rotation is int)):
			return {"error": "An inventory placement could not be read."}
		var movable := State.is_gear(item)
		var rot := posmod(rotation, 4) if rotation is int else 0
		var shapes := _rotations(item)
		if shapes[rot].is_empty() or (movable and shapes.any(func(cells): return cells.is_empty())):
			return {"error": "Could not read the shape of %s." % State.name_of(item)}
		var tags: Array[String] = []
		var raw_tags = State.p(item, "tags", [])
		if raw_tags is Array or raw_tags is PackedStringArray:
			for tag in raw_tags:
				tags.append(State.name_of(tag).strip_edges().to_lower())
		var slot := int(State.p(item, "slot", -1))
		if slot == 0 and not tags.has("weapon"):
			tags.append("weapon")
		var base_score := 0.0
		if movable:
			var stats := Score.analyze(item, ctx, weights)
			base_score = float(stats["score"]) - float(stats["pos"]["value"])
		items.append({"item_id": index, "resource": item, "display_name": State.name_of(item),
			"tags": tags, "slot": slot,
			"shape_cells": shapes, "container": "combat" if combat else "backpack",
			"grid": grid, "x": x, "y": y, "rot": rot, "base_score": base_score,
			"movable": movable,
			"adjacency": _adjacency(item, ctx, weights) if movable else {}})
	return {"size": geometry["size"], "valid_cells": geometry["valid_cells"],
		"blocked_cells": geometry["blocked_cells"], "items": items}


static func _rotations(item: Resource) -> Array:
	var shapes: Array = [[], [], [], []]
	if item.has_method("shape_cells"):
		for rot in 4:
			var cells = _cell_set(item.call("shape_cells", rot))
			if cells != null:
				shapes[rot] = cells.keys()
	return shapes


static func _adjacency(item: Resource, ctx: Dictionary, weights: Dictionary) -> Dictionary:
	var stat := str(State.p(item, "adjacent_stat", ""))
	var amount = State.p(item, "adjacent_amount", 0)
	if stat.is_empty() or not State.is_num(amount) or amount == 0:
		return {}
	var points: Array = Score._pos_value(stat, float(amount), ctx, weights)
	if not points[1]:
		return {}
	var side := str(State.p(item, "adjacent_side", "")).strip_edges().to_lower()
	var directions: int = 15 if side.is_empty() else EDGE_SIDES.get(side, 0)
	if directions == 0:
		return {}
	var tags: Array[String] = []
	for field in ["adjacent_tag", "adjacent_also_tag"]:
		var tag := State.name_of(State.p(item, field)).strip_edges().to_lower()
		if not tag.is_empty():
			tags.append("weapon" if tag == "weapons" else tag)
	return {"tags": tags, "directions": directions,
		"minimum": maxi(1, int(State.p(item, "adjacent_min", 1))), "points": float(points[0])}


static func solver_input(snapshot: Dictionary) -> Dictionary:
	var input := snapshot.duplicate()
	input["items"] = []
	for item in snapshot["items"]:
		var entry: Dictionary = item.duplicate()
		entry.erase("resource")
		input["items"].append(entry)
	return input
