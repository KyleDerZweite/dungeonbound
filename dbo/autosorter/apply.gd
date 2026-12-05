extends RefCounted
# 1-Click Apply for the F6 inventory preview (Solo-PvE only).
# Uses only the game's own code paths:
#   1. SaveManager.inventory_block(inv) snapshots the board first.
#   2. The real "TRANSFER ALL TO INVENTORY" button's pressed handler empties the combat grid.
#   3. One public inventory.gd method that places a placement on a grid at an origin and rotation
#      puts every target piece back (found by its argument names, see _place_method).
#   4. After every step the live placements are checked. Any mismatch restores the snapshot with
#      SaveManager.restore_inventory_block(inv, block, char_id).
# Nothing here writes to placements, seals or stats directly.

const S = preload("res://dbo/state.gd")
const Auto = preload("res://dbo/auto.gd")
const COMBAT_GRID := 0
const TRANSFER_ALL_TEXT := "TRANSFER ALL TO INVENTORY"


## Why Apply is not allowed right now, or "" when it is.
static func blocked_reason(root: Window, inventory) -> String:
	var coop := root.get_node_or_null("Coop")
	if S.call0(coop, "is_active") == true:
		return "Apply works in Solo-PvE only (Co-op is active)."
	var global := root.get_node_or_null("Global")
	if S.call0(global, "in_daily_run") == true:
		return "Apply is off in Daily runs."
	if Auto.draft_run(root):
		return "Apply is off in Draft runs."
	if S.call0(root.get_node_or_null("Roguelite"), "in_ranked_climb") == true:
		return "Apply is off in Ranked climbs."
	if bool(S.battle_info(S.find_resolver(root)).get("fighting", false)):
		return "Apply is off during combat."
	if Auto.blocked(root):
		return "Finish the drag or close the open menu first."
	if inventory == null or S.p(inventory, "_restoring", false) == true:
		return "The inventory is busy. Try again shortly."
	if _save_manager(root) == null:
		return "SaveManager snapshot methods are missing, so Apply cannot roll back."
	if _transfer_button(root) == null:
		return "The TRANSFER ALL TO INVENTORY button is not available."
	if _place_method(inventory).is_empty():
		return "No inventory placement method found. Press F9 and send the dump."
	return ""


## Applies result["placements"] (from solver.gd) to the live inventory.
## data = InventorySnapshot.source(), snapshot = InventorySnapshot.capture().
## Returns {"ok": true} or {"error": String, "restored": bool}.
static func apply(root: Window, data: Dictionary, snapshot: Dictionary, result: Dictionary) -> Dictionary:
	var inv = data["inventory"]
	var reason := blocked_reason(root, inv)
	if not reason.is_empty():
		return {"error": reason, "restored": false}
	var saver := _save_manager(root)
	var block = saver.call("inventory_block", inv)
	if not block is Dictionary:
		return {"error": "Could not snapshot the inventory.", "restored": false}
	block = block.duplicate(true)
	var before := _layout(inv)

	var targets: Array = []
	for target in result.get("placements", []):
		var item = snapshot["items"][int(target["item_id"])]["resource"]
		targets.append({"item": item, "x": int(target["x"]), "y": int(target["y"]), "rot": int(target["rot"])})

	var failure := _run(root, inv, targets)
	if failure.is_empty():
		print("[DBO] apply: placed ", targets.size(), " pieces")
		return {"ok": true}
	print("[DBO] apply failed: ", failure, " -> restoring snapshot")
	saver.call("restore_inventory_block", inv, block, data["char_id"])
	var restored := _layout(inv) == before
	if not restored:
		print("[DBO] apply: restore did not reproduce the previous layout")
	return {"error": failure, "restored": restored}


static func _run(root: Window, inv, targets: Array) -> String:
	var button := _transfer_button(root)
	button.pressed.emit()
	for p in _placements(inv):
		if _grid_of(p) == COMBAT_GRID:
			return "TRANSFER ALL left pieces on the board (inventory full?)."
	var method := _place_method(inv)
	for t in targets:
		var placement = _find(inv, t["item"])
		if placement == null:
			return "Lost track of %s after the transfer." % S.name_of(t["item"])
		var args: Array = []
		for kind in method["args"]:
			match kind:
				"placement": args.append(placement)
				"grid": args.append(COMBAT_GRID)
				"origin": args.append(Vector2i(t["x"], t["y"]))
				"rot": args.append(t["rot"])
		inv.callv(method["name"], args)
		if not _placed_at(inv, t):
			return "The game refused to place %s at (%d, %d)." % [S.name_of(t["item"]), t["x"] + 1, t["y"] + 1]
	return ""


## One public inventory method whose arguments are exactly a placement, a grid, an origin and a
## rotation (matched by name). Returns {name, args: [kind...]} or {} if none or several match.
static func _place_method(inv) -> Dictionary:
	if typeof(inv) != TYPE_OBJECT or not is_instance_valid(inv):
		return {}
	var found: Array = []
	for m in inv.get_method_list():
		var name := String(m.name)
		if name.begins_with("_") or name.begins_with("can_") or name.begins_with("is_") or name.begins_with("has_"):
			continue
		var kinds: Array = []
		for a in m.args:
			kinds.append(_arg_kind(String(a.name)))
		if kinds.size() == 4 and not kinds.has("") and kinds.count("placement") == 1 and kinds.count("grid") == 1 \
				and kinds.count("origin") == 1 and kinds.count("rot") == 1:
			found.append({"name": name, "args": kinds})
	if found.size() != 1:
		if found.size() > 1:
			print("[DBO] apply: several placement methods match, refusing: ", found)
		return {}
	return found[0]


static func _arg_kind(arg: String) -> String:
	var a := arg.trim_prefix("_").to_lower()
	if a in ["placement", "entry", "from", "source", "src", "piece"]:
		return "placement"
	if a in ["grid", "to_grid", "target_grid", "grid_index"]:
		return "grid"
	if a in ["origin", "cell", "pos", "at", "coord"]:
		return "origin"
	if a in ["rot", "rotation", "r"]:
		return "rot"
	return ""


static func _save_manager(root: Node) -> Node:
	var saver := root.get_node_or_null("SaveManager")
	if saver != null and saver.has_method("inventory_block") and saver.has_method("restore_inventory_block"):
		return saver
	return null


static func _transfer_button(root: Node) -> BaseButton:
	for b in root.find_children("*", "BaseButton", true, false):
		if str(b.get("text")).strip_edges().to_upper() == TRANSFER_ALL_TEXT and b.is_visible_in_tree() \
				and not b.disabled and not b.get_signal_connection_list("pressed").is_empty():
			return b
	return null


static func _placements(inv) -> Array:
	var pl = S.p(inv, "placements", [])
	return pl if pl is Array else []


static func _grid_of(p) -> int:
	var g = S.p(p, "grid", S.p(p, "g", -1))
	return int(g) if S.is_num(g) else -1


## The first off-board placement of this item (pieces already placed are on the board).
static func _find(inv, item):
	for p in _placements(inv):
		if is_same(S.p(p, "item"), item) and _grid_of(p) != COMBAT_GRID:
			return p
	return null


static func _placed_at(inv, t: Dictionary) -> bool:
	for p in _placements(inv):
		if is_same(S.p(p, "item"), t["item"]) and _grid_of(p) == COMBAT_GRID and int(S.p(p, "x", -1)) == t["x"] \
				and int(S.p(p, "y", -1)) == t["y"] and posmod(int(S.p(p, "rot", S.p(p, "r", 0))), 4) == t["rot"]:
			return true
	return false


## Comparable layout: "item instance id grid x y rot" per placement, sorted.
static func _layout(inv) -> PackedStringArray:
	var out := PackedStringArray()
	for p in _placements(inv):
		var item = S.p(p, "item")
		out.append(str(item.get_instance_id() if item is Object else 0, " ", _grid_of(p), " ", S.p(p, "x"), " ",
			S.p(p, "y"), " ", S.p(p, "rot", S.p(p, "r"))))
	out.sort()
	return out
