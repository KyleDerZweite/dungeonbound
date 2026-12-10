extends RefCounted
# Opt-in automation for the post-battle loot screen: Auto-Collect (CLAIM ALL),
# Smart Auto-Pick (the overlay's BEST "Pick one" option) and Auto-Continue.
# Everything here only finds controls and checks that acting is safe; main.gd decides when.

const S = preload("res://dbo/state.gd")
const Build = preload("res://dbo/build.gd")

## A pick is taken only if the best option beats the runner-up by this much (absolute and relative).
const PICK_MIN_LEAD := 3.0
const PICK_MIN_LEAD_SHARE := 0.15


## The visible crawl screen, or null outside a run.
static func crawl(root: Node) -> Control:
	for node in root.find_children("Crawl2", "Control", true, false):
		if node.is_visible_in_tree() and not node.is_queued_for_deletion():
			return node
	return null


## Draft runs make every pick part of the draft strategy, so Auto-Pick stays out of them.
static func draft_run(root: Node) -> bool:
	var global := root.get_node_or_null("Global")
	if global != null and global.has_method("in_draft_run") and bool(global.call("in_draft_run")):
		return true
	return bool(S.p(root.get_node_or_null("Coop"), "draft", false))


## Anything that should stop automation: pause menu, modal windows, a drag in progress.
static func blocked(root: Window) -> bool:
	if root.get_tree().paused or S.pause_menu_open(root):
		return true
	for window in root.get_embedded_subwindows():
		if window.visible and window.exclusive:
			return true
	var modal := root.find_child("BattleModal", true, false)
	if modal is CanvasItem and modal.is_visible_in_tree():
		return true
	if bool(S.p(root.get_node_or_null("Global"), "is_paused", false)):
		return true
	if root.gui_is_dragging() or bool(S.p(root.get_node_or_null("Pad"), "_dragging", false)):
		return true
	return false


## A shop, altar or other encounter panel is open on the crawl screen.
static func encounter_open(screen: Control) -> bool:
	for name in ["ShopEncounter", "AltarEncounter"]:
		var panel := screen.find_child(name, true, false)
		if panel is CanvasItem and panel.is_visible_in_tree() and S.p(panel, "_closed", false) != true:
			return true
	return false


static func ready_button(button) -> bool:
	return button is BaseButton and button.is_visible_in_tree() and not button.disabled and (
		not button.is_queued_for_deletion() and button.can_process() and not button.is_pressed())


## The visible, enabled button whose own label reads `text` (e.g. the loot window's CLAIM ALL).
static func button_labeled(screen: Node, text: String) -> BaseButton:
	for label in screen.find_children("*", "Label", true, false):
		if label.text.strip_edges().to_upper() != text or not label.is_visible_in_tree():
			continue
		var node := label.get_parent()
		while node != null and node != screen:
			if node is BaseButton:
				return node if ready_button(node) else null
			node = node.get_parent()
	return null


static func continue_button(screen: Control) -> BaseButton:
	var button := screen.get_node_or_null("Bottombar/HBoxContainer/EncounterContinueBtn")
	if button == null:
		button = screen.find_child("EncounterContinueBtn", true, false)
	return button if ready_button(button) else null


## Ranked pick options ({i, panel, value, items}, best first) -> the option to take, or why not.
static func pick_decision(ranked: Array) -> Dictionary:
	if ranked.size() < 2:
		return {"reason": "no pick"}
	var best: Dictionary = ranked[0]
	var v0: float = float(best.get("effective_value", best["value"]))
	var v1: float = float(ranked[1].get("effective_value", ranked[1]["value"]))
	if v0 <= 0.5:
		return {"reason": "no option is an upgrade"}
	if v0 - v1 < maxf(PICK_MIN_LEAD, absf(v0) * PICK_MIN_LEAD_SHARE):
		return {"reason": "scores too close (%+.0f vs %+.0f)" % [v0, v1]}
	return {"option": best}


## Ranked pick options re-sorted with a bonus for items the pasted build wants:
## core +bias, merge +0.75 bias, other build items +0.5 bias. Adds build_bonus and effective_value.
static func apply_build_bias(ranked: Array, build: Dictionary, owned: Array, bias: float) -> Array:
	if not build.get("ok", false) or bias <= 0.0:
		return ranked
	var out: Array = []
	for option in ranked:
		var bonus := 0.0
		for it in option["items"]:
			match Build.match_item(build, it, owned).get("kind", ""):
				"core":
					bonus += bias
				"merge":
					bonus += bias * 0.75
				"build":
					bonus += bias * 0.5
		var o: Dictionary = option.duplicate()
		o["build_bonus"] = bonus
		o["effective_value"] = float(option["value"]) + bonus
		out.append(o)
	out.sort_custom(func(a, b): return a["effective_value"] > b["effective_value"] \
		or (a["effective_value"] == b["effective_value"] and a["i"] < b["i"]))
	return out


## Right-click the option's first piece, the game's own "put it in your bag" action.
## Returns false if no piece control could be found.
static func take_pick(option: Dictionary) -> bool:
	var panel: Control = option["panel"]
	if not is_instance_valid(panel) or not panel.is_visible_in_tree():
		return false
	var controls := S.item_controls(panel, option["items"])
	var piece = controls.get(option["items"][0]) if not option["items"].is_empty() else null
	if not piece is Control:
		return false
	var at := _piece_point(piece)
	var viewport := (piece as Control).get_viewport()
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	viewport.push_input(move, true)
	for down in [true, false]:
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_RIGHT
		click.pressed = down
		click.button_mask = MOUSE_BUTTON_MASK_RIGHT if down else 0
		click.position = at
		click.global_position = at
		viewport.push_input(click, true)
	return true


## Viewport position over a cell the piece really covers (its bounding box can have holes).
static func _piece_point(piece: Control) -> Vector2:
	var to_canvas := piece.get_global_transform_with_canvas()
	var center := to_canvas * (piece.size * 0.5)
	var placement = S.p(piece, "placement", S.p(piece, "_placement"))
	var item = S.p(placement, "item", S.p(piece, "item"))
	var grid := piece.get_parent() as Control
	var pitch = S.p(grid, "cell_px")
	var x = S.p(placement, "x")
	var y = S.p(placement, "y")
	if grid == null or not S.is_num(pitch) or not (S.is_num(x) and S.is_num(y)) or not S.is_item(item):
		return center
	var rot := int(S.p(placement, "rot", S.p(placement, "r", 0)))
	var cells = item.call("shape_cells", posmod(rot, 4)) if item.has_method("shape_cells") else null
	if not cells is Array or cells.is_empty() or not (cells[0] is Vector2i or cells[0] is Vector2):
		return center
	var cell := Vector2(int(x), int(y)) + Vector2(cells[0]) + Vector2(0.5, 0.5)
	return grid.get_global_transform_with_canvas() * (cell * float(pitch))
