extends RefCounted

const S = preload("res://dbo/state.gd")
const I18n = preload("res://dbo/i18n.gd")

const MAP_PATH := "GamePanelFrame/SubViewportContainer/SubViewport/MapProp"
const EXIT_OFFSETS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const ROOM_NAMES := {
	"shop": "shop", "merchant": "shop", "upgrade": "upgrade",
	"wheel": "wheel", "wheel_of_fortune": "wheel", "slots": "slots", "slot_machine": "slots",
	"heal": "heal", "healing": "heal", "rest": "heal", "shrine": "shrine",
	"forge": "forge", "gem_forge": "forge", "attunement": "forge",
	"fusion": "fusion", "fusion_forge": "fusion", "altar": "altar", "upgrade_altar": "altar",
	"elite": "elite", "rival": "rival", "pvp": "rival", "boss": "boss",
	"fight": "monster", "battle": "monster", "combat": "monster", "monster": "monster",
	"loot": "loot", "treasure": "loot", "chest": "loot", "event": "event",
	"?": "?", "unknown": "?", "hidden": "?", "mystery": "?",
}

var _fork: Control
var _reported := false


func advise(root: Node, snap: Dictionary, gold: int, prefight_ratio: float) -> Dictionary:
	var frame: Node
	for crawl in root.find_children("Crawl2", "Control", true, false):
		var panel := crawl.get_node_or_null("GamePanelFrame/ForkPanel") as Control
		if panel != null and panel.is_visible_in_tree() and not panel.is_queued_for_deletion():
			_watch_panel(panel)
			frame = crawl
			break
	if frame == null:
		_watch_panel(null)
		return {}

	var buttons := _path_buttons(_fork)
	var map_prop := frame.get_node_or_null(MAP_PATH)
	var roguelite := root.get_node_or_null("Roguelite")
	var round_data = S.p(roguelite, "round", {})
	var routes := _map_routes(map_prop, buttons)
	if routes.is_empty():
		_report(round_data, map_prop)
		return {"marks": [], "summary": I18n.t("path_unavailable")}

	var context := _scoring_context(root, snap, roguelite, gold, prefight_ratio)
	var results: Dictionary = {}
	var best := 0
	for lane in buttons:
		var kinds: Array = routes[lane]
		var result := _score(kinds, context)
		results[lane] = result
		if result["known"] > 0 and (best == 0 or result["score"] > results[best]["score"] or (
				result["score"] == results[best]["score"] and lane < best)):
			best = lane
	if best == 0:
		return {"marks": [], "summary": I18n.t("path_no_visible")}

	var marks: Array = []
	for lane in buttons:
		var result: Dictionary = results[lane]
		var risky: bool = result["risk"]
		var badge := "%+.0f" % result["score"] if result["known"] > 0 else "?"
		if risky:
			badge += " · " + I18n.t("path_risk")
		marks.append({"card": buttons[lane], "badge_at_bottom": true,
			"color": Color("#7cfc8a") if lane == best else (Color("#ff7070") if risky else Color("#d8e4f0")),
			"text": "★ BEST" if lane == best else badge})
	var winner: Dictionary = results[best]
	var summary := I18n.t("path_summary", [best, winner["score"]])
	var reasons: Array = winner["reasons"].keys()
	reasons.sort_custom(func(a, b): return winner["reasons"][a] > winner["reasons"][b])
	if winner["risk"]:
		reasons.insert(mini(1, reasons.size()), "path_risk")
	elif winner["unknown"]:
		reasons.insert(mini(1, reasons.size()), "path_hidden")
	if reasons.is_empty():
		reasons.append("path_few_risks")
	var explanation := PackedStringArray()
	for key in reasons.slice(0, 2):
		explanation.append(I18n.t(key))
	return {"marks": marks, "summary": "[b]%s[/b]\n%s" % [summary, " · ".join(explanation)]}


func _watch_panel(panel: Control) -> void:
	if is_instance_valid(_fork):
		if _fork == panel:
			return
		_fork.visibility_changed.disconnect(_reset_report)
	_fork = panel
	_reported = false
	if _fork != null:
		_fork.visibility_changed.connect(_reset_report)


func _reset_report() -> void:
	_reported = false


func _report(round_data, map_prop: Node) -> void:
	if _reported:
		return
	_reported = true
	var props := PackedStringArray()
	if map_prop != null:
		for info in map_prop.get_property_list():
			if info.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				props.append(String(info.name))
	var keys: Array = round_data.keys() if round_data is Dictionary else []
	print("[DBO] path: unresolved rooms | round=%s | MapProp=%s" % [keys, ", ".join(props) if map_prop != null else "missing"])


static func _path_buttons(panel: Control) -> Dictionary:
	var found := {}
	for button in panel.find_children("*", "TextureButton", true, false):
		if not button.is_visible_in_tree() or button.is_queued_for_deletion():
			continue
		for label in button.find_children("*", "Label", true, false):
			if not label.is_visible_in_tree():
				continue
			var text: String = label.text.strip_edges().to_upper()
			if text.begins_with("PATH ") or text.begins_with("PFAD "):
				var suffix := text.substr(5).strip_edges()
				if suffix.is_valid_int() and suffix.to_int() > 0:
					found[suffix.to_int()] = button
					break
	return found


static func _map_routes(map_prop: Node, buttons: Dictionary) -> Dictionary:
	var canvas = S.p(map_prop, "_canvas")
	var layout = S.p(canvas, "layout")
	var labels = S.p(canvas, "labels")
	var end_gold = S.p(canvas, "end_gold")
	var width = S.p(layout, "width")
	var height = S.p(layout, "height")
	var passages = S.p(layout, "open")
	if buttons.is_empty() or not labels is Dictionary or not end_gold is Dictionary:
		return {}
	if not width is int or not height is int or width <= 0 or height <= 0:
		return {}
	if not (passages is PackedByteArray or passages is PackedInt32Array or passages is PackedInt64Array or passages is Array):
		return {}
	if passages.size() != width * height:
		return {}

	var ends: Array = end_gold.keys()
	if ends.size() != buttons.size():
		return {}
	var bounds := Rect2i(0, 0, width, height)
	for end in ends:
		if not end is Vector2i or not bounds.has_point(end):
			return {}
	# The fork panel numbers its buttons from left to right on the map.
	ends.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x)
	var routes := {}
	for lane in buttons:
		if lane > ends.size():
			return {}
		routes[lane] = _lane_kinds(ends[lane - 1], bounds, passages, labels)
	return routes


static func _lane_kinds(end: Vector2i, bounds: Rect2i, passages, labels: Dictionary) -> Array:
	var kinds: Array = []
	var cell := end
	var previous := end
	var visited := {}
	while not visited.has(cell):
		visited[cell] = true
		var exits: int = passages[cell.y * bounds.size.x + cell.x]
		var next := cell
		# Walk from the goal until the route rejoins another lane at a junction.
		for direction in EXIT_OFFSETS.size():
			var neighbor: Vector2i = cell + EXIT_OFFSETS[direction]
			if (exits & (1 << direction)) == 0 or neighbor == previous or not bounds.has_point(neighbor):
				continue
			if next != cell:
				return kinds
			next = neighbor
		var kind := _visible_kind(labels.get(cell, ""))
		if not kind.is_empty():
			kinds.append(kind)
		previous = cell
		cell = next
	return kinds


static func _visible_kind(label) -> String:
	if label is String or label is StringName:
		var name := String(label).strip_edges().to_lower().replace(" ", "_").replace("-", "_")
		if name.begins_with("?"):
			return "?"
		return ROOM_NAMES.get(name, "")
	return ""


static func _scoring_context(root: Node, snap: Dictionary, roguelite: Node, gold: int, ratio: float) -> Dictionary:
	var player = snap["player"]
	var hp = S.p(player, "current_hp")
	var max_hp = S.p(player, "max_hp")
	var hp_ratio := clampf(float(hp) / float(max_hp), 0.0, 1.0) if S.is_num(hp) and S.is_num(max_hp) and max_hp > 0 else 1.0
	var hearts = S.p(roguelite, "hearts")
	var healing := 5.0 * maxf(0.7 - hp_ratio, 0.0)
	if S.is_num(hearts) and hearts <= 3:
		healing += 2.0
	var inv = S.inventory_of(root, snap["char_id"])
	var can_merge: bool = bool(S.call0(inv, "has_any_merge"))
	var free_slots := 0
	for item in snap["equipped"]:
		free_slots += maxi(0, S.free_gem_slots(item))
	var relics = S.p(roguelite, "relics", [])
	if not (relics is Array or relics is PackedStringArray or relics is Dictionary):
		relics = []
	return {"gold": clampf((gold - 100.0) / 300.0, 0.0, 1.0), "healing": healing,
		"merge": 2.0 if can_merge else 0.0, "gems": 1.5 if free_slots > 0 else 0.0,
		"combat": 2.5 if ratio >= 1.3 else (-3.0 if ratio > 0.0 and ratio <= 0.77 else 0.0), "relics": relics}


static func _score(kinds: Array, ctx: Dictionary) -> Dictionary:
	var result := {"score": 0.0, "known": 0, "unknown": false, "risk": false, "reasons": {}}
	for kind in kinds:
		var value := 0.0
		var reason := ""
		match kind:
			"?":
				result["unknown"] = true
				continue
			"heal", "shrine":
				value = 1.0 + ctx["healing"]
				if kind == "heal" and ctx["healing"] > 0.0 and ctx["relics"].has("heartstone"):
					value += 0.5
				reason = "path_recovery"
			"shop":
				value = 1.0 + 4.0 * ctx["gold"] + 0.5 * ctx["healing"]
				reason = "path_shop"
			"upgrade", "wheel", "slots":
				value = 0.5 + 2.0 * ctx["gold"]
				reason = "path_spending"
			"forge", "fusion", "altar":
				value = 1.0 + ctx["merge"] + ctx["gems"]
				reason = "path_forge"
			"elite", "rival", "boss":
				var gold_relic := "merchants_ledger" if kind == "rival" else "bounty_board"
				value = 1.0 + ctx["combat"] - ctx["healing"]
				if ctx["relics"].has(gold_relic):
					value += 1.0
				result["risk"] = result["risk"] or ctx["combat"] < 0.0 or value < 0.0
				reason = "path_fight"
			"monster":
				value = 0.5 + (1.0 if ctx["relics"].has("bounty_board") else 0.0)
				reason = "path_fight"
			"loot":
				value = 1.5
				reason = "path_loot"
		result["score"] += value
		result["known"] += 1
		if value > 0.0:
			var reasons: Dictionary = result["reasons"]
			reasons[reason] = reasons.get(reason, 0.0) + value
	return result
