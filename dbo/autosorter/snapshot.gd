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
## The equipment preview beats the backpack; an exact inventory binding and grid index 0 add confidence.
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
	return best


## One line per grid-like Control: path, visibility, size, score and its scalar script variables.
static func describe_grids(root: Node, inventory) -> String:
	var lines := PackedStringArray()
	for node in _grid_nodes(root, true):
		var vars := PackedStringArray()
		for prop in node.get_property_list():
			if prop.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				var v = node.get(prop.name)
				var shown := str(v) if typeof(v) != TYPE_OBJECT else ("same_inv" if v == inventory else _short(v))
				vars.append("%s=%s" % [prop.name, shown.left(40)])
		lines.append("  %s vis=%s rect=%s cells=%s score=%d | %s" % [node.get_path(), node.is_visible_in_tree(),
			node.size, _grid_size(node), _grid_score(node, inventory), " ".join(vars)])
	return "\n".join(lines) if not lines.is_empty() else "  (no item_grid_ui or *Grid controls found)"


static func _short(o) -> String:
	if o == null or not is_instance_valid(o):
		return "null"
	var script = o.get_script()
	return "<%s %s>" % [o.get_class(), script.resource_path.get_file() if script != null else ""]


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


## 0 means "not the combat grid".
static func _grid_score(node: Control, inventory) -> int:
	if not node.is_visible_in_tree() or node.name == &"OwnedItemsGrid":
		return 0
	var item_grid := _is_item_grid(node)
	var bound = State.p(node, "inventory", State.p(node, "_inventory", State.p(node, "_inv")))
	var index = State.p(node, "grid_index", State.p(node, "_grid_index", State.p(node, "_grid_id")))
	if index == null:
		var grid = State.p(node, "grid", State.p(node, "_grid", State.p(node, "grid_id")))
		if State.is_num(grid):
			index = grid
	if State.is_num(index) and int(index) != COMBAT_GRID:
		return 0
	var in_preview := false
	var in_sidebar := false
	var parent := node.get_parent()
	while parent != null:
		if parent.name == &"EquippedPreviewRow":
			in_preview = true
		elif parent.name == &"Sidebar":
			in_sidebar = true
		parent = parent.get_parent()
	var score := 0
	if in_preview and item_grid:
		score += 8
	if bound != null and bound == inventory:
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
		item_grid and _has_combat_piece(node))


static func _has_combat_piece(node: Node) -> bool:
	for child in node.get_children():
		if child is CanvasItem and not child.is_visible_in_tree():
			continue
		var placement = State.p(child, "placement", State.p(child, "_placement"))
		if State.p(placement, "grid") == COMBAT_GRID and State.is_item(State.p(placement, "item")):
			return true
		if _has_combat_piece(child):
			return true
	return false


static func _grid_size(grid: Control) -> Vector2i:
	var dimensions = State.p(grid, "grid_cells")
	if not (dimensions is Vector2i or dimensions is Vector2):
		dimensions = State.p(grid, "_size")
	return Vector2i(dimensions) if dimensions is Vector2i or dimensions is Vector2 else Vector2i.ZERO


static func grid_geometry(grid: Control, inventory) -> Dictionary:
	var size := _grid_size(grid)
	var pitch = State.p(grid, "cell_size", State.p(grid, "_cell"))
	if size.x <= 0 or size.y <= 0:
		return {}
	var cell := Vector2.ZERO
	if pitch is Vector2 or pitch is Vector2i:
		cell = Vector2(pitch)
	elif State.is_num(pitch):
		cell = Vector2.ONE * float(pitch)
	if cell.x <= 0 or cell.y <= 0:
		return {}
	var offset = State.p(grid, "grid_origin", Vector2.ZERO)
	if not (offset is Vector2 or offset is Vector2i):
		return {}
	var blocked = State.p(grid, "blocked_cells", State.p(grid, "_blocked_cells", State.p(inventory, "blocked_cells")))
	var valid = State.p(grid, "valid_cells", State.p(grid, "_valid_cells", State.p(inventory, "valid_cells")))
	var blocked_cells = _cell_set(blocked)
	var valid_cells = _cell_set(valid)
	if blocked_cells == null or valid_cells == null:
		return {}
	var usable := {}
	var unusable: Array[Vector2i] = []
	for y in size.y:
		for x in size.x:
			var coord := Vector2i(x, y)
			if not blocked_cells.has(coord) and (valid == null or valid_cells.has(coord)):
				usable[coord] = true
			else:
				unusable.append(coord)
	return {"size": size, "cell": cell, "origin": Vector2(offset),
		"valid_cells": usable, "blocked_cells": unusable}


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
