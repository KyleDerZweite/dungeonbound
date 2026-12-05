extends RefCounted
# 1-Click Apply for the F6 inventory preview (Solo-PvE, or Co-op with "also in Co-op" on).
# Uses only the game's own code paths:
#   1. SaveManager.inventory_block(inv) snapshots the board first.
#   2. The real "TRANSFER ALL TO INVENTORY" button's pressed handler empties the combat grid.
#   3. inventory.gd's move(placement, grid, origin, rot) puts every target piece on the combat grid.
#   4. After every step the live placements are checked. Any mismatch restores the snapshot with
#      SaveManager.restore_inventory_block(inv, block, char_id).
# Nothing here writes to placements, seals or stats directly.

const S = preload("res://dbo/state.gd")
const Auto = preload("res://dbo/auto.gd")
const COMBAT_GRID := 0
const MOVE_METHOD := "move"
const TRANSFER_ALL_TEXT := "TRANSFER ALL TO INVENTORY"


## Why Apply is not allowed right now, or "" when it is.
static func blocked_reason(root: Window, inventory, allow_coop := false) -> String:
	var coop := root.get_node_or_null("Coop")
	if S.call0(coop, "is_active") == true and not allow_coop:
		return "Apply is off in Co-op (enable \"also in Co-op\" in DBO → General)."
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
	if not _has_move(inventory):
		return "inventory.move() is missing (game update?). Press F9 and send the dump."
	return ""


## Applies result["placements"] (from solver.gd) to the live inventory.
## data = InventorySnapshot.source(), snapshot = InventorySnapshot.capture().
## Returns {"ok": true} or {"error": String, "restored": bool}.
static func apply(root: Window, data: Dictionary, snapshot: Dictionary, result: Dictionary, allow_coop := false) -> Dictionary:
	var inv = data["inventory"]
	var reason := blocked_reason(root, inv, allow_coop)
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
		_refresh_ui(root)
		return {"ok": true}
	print("[DBO] apply failed: ", failure, " -> restoring snapshot")
	saver.call("restore_inventory_block", inv, block, data["char_id"])
	_refresh_ui(root)
	var restored := _layout(inv) == before
	if not restored:
		print("[DBO] apply: restore did not reproduce the previous layout")
	return {"error": failure, "restored": restored}


## The F9 dump lists no signals on inventory.gd and no methods of item_grid_ui.gd / crawl.gd,
## so this emits the EventBus signals the game uses for board changes and calls whichever
## refresh method the grid and crawl screens expose. Every call is guarded and logged.
const BUS_SIGNALS := [["equipment_changed", [-1]], ["equip_pieces_redraw", []], ["player_stat_changed", []]]
const UI_METHODS := ["refresh", "_refresh", "rebuild", "_rebuild", "redraw", "_redraw", "refresh_items",
	"_refresh_items", "refresh_grid", "_refresh_grid", "rebuild_grid", "_rebuild_grid", "refresh_inventory",
	"_refresh_inventory", "_refresh_grids", "_rebuild_grids", "_on_inventory_changed", "_on_equipment_changed"]
const UI_SCRIPTS := ["item_grid_ui.gd", "crawl.gd"]


static func _refresh_ui(root: Window) -> void:
	var used := PackedStringArray()
	var bus := root.get_node_or_null("EventBus")
	if bus != null:
		for entry in BUS_SIGNALS:
			if bus.has_signal(entry[0]):
				bus.callv("emit_signal", [entry[0]] + entry[1])
				used.append("EventBus." + entry[0])
	for node in root.find_children("*", "Control", true, false):
		var script = node.get_script()
		if script == null or not String(script.resource_path).get_file() in UI_SCRIPTS:
			continue
		for m in UI_METHODS:
			if node.has_method(m) and _arg_count(node, m) == 0:
				node.call(m)
				used.append(String(script.resource_path).get_file() + "." + m)
		node.queue_redraw()
	print("[DBO] apply: UI refresh via ", used)


static func _arg_count(node: Object, method: String) -> int:
	for m in node.get_method_list():
		if String(m.name) == method:
			return m.args.size() - m.default_args.size()
	return -1


static func _run(root: Window, inv, targets: Array) -> String:
	var button := _transfer_button(root)
	button.pressed.emit()
	for p in _placements(inv):
		if _grid_of(p) == COMBAT_GRID:
			return "TRANSFER ALL left pieces on the board (inventory full?)."
	for t in targets:
		var placement = _find(inv, t["item"])
		if placement == null:
			return "Lost track of %s after the transfer." % S.name_of(t["item"])
		var moved = inv.call(MOVE_METHOD, placement, COMBAT_GRID, Vector2i(t["x"], t["y"]), int(t["rot"]))
		if moved != true or not _placed_at(inv, t):
			return "The game refused to place %s at (%d, %d)." % [S.name_of(t["item"]), t["x"] + 1, t["y"] + 1]
	return ""


## inventory.gd's move(placement: Dictionary, grid: int, origin: Vector2i, rot: int) -> bool,
## confirmed by the F9 dump. Checked by name and argument count so a game update fails closed.
static func _has_move(inv) -> bool:
	if typeof(inv) != TYPE_OBJECT or not is_instance_valid(inv):
		return false
	for m in inv.get_method_list():
		if String(m.name) == MOVE_METHOD:
			return m.args.size() == 4
	return false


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
