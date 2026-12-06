extends RefCounted

const S = preload("res://dbo/state.gd")
const I18n = preload("res://dbo/i18n.gd")

const MAP_PATH := "GamePanelFrame/SubViewportContainer/SubViewport/MapProp"
const ROUTE_FIELDS := [
	"lanes", "paths", "routes", "branches", "fork_options", "choices", "fork",
	"plan", "layout", "map", "map_data", "data", "rooms", "stops",
]
const ROOM_FIELDS := ["rooms", "stops", "tiles", "contents", "kinds", "slots"]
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
	var routes := _routes(map_prop, buttons)
	if routes.is_empty():
		routes = _routes(round_data, buttons)
	if routes.is_empty():
		_report(round_data, map_prop)
		return {"marks": [], "summary": I18n.t("path_unavailable")}

	var coop := root.get_node_or_null("Coop")
	var reveal: bool = bool(S.call0(roguelite, "reveals_unknown"))
	var coop_paths: bool = bool(S.call0(coop, "paths_on")) and _accepts_two_args(coop, "room_kind")
	var run = S.p(root.get_node_or_null("Global"), "current_run")
	var floor = S.p(round_data, "floor", S.p(run, "floor_number"))
	var enum_names := _room_enum_names([map_prop, frame, coop if coop_paths else null])
	var context := _scoring_context(root, snap, roguelite, gold, prefight_ratio)
	var results: Dictionary = {}
	var best := 0
	var unresolved := false
	for lane in buttons:
		var kinds: Array = []
		for room in routes[lane]:
			var kind := _room_kind(room, round_data, floor, coop if coop_paths else null, reveal, enum_names)
			unresolved = unresolved or kind.is_empty()
			kinds.append("?" if kind.is_empty() else kind)
		var result := _score(kinds, context)
		results[lane] = result
		if result["known"] > 0 and (best == 0 or result["score"] > results[best]["score"] or (
				result["score"] == results[best]["score"] and lane < best)):
			best = lane
	if unresolved:
		_report(round_data, map_prop)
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


static func _routes(source, buttons: Dictionary, depth := 0) -> Dictionary:
	if buttons.is_empty() or source == null or depth > 3:
		return {}
	var routes := {}
	for lane in buttons:
		var value = _lane_at(source, lane)
		var rooms := _rooms(value)
		if rooms.is_empty():
			break
		routes[lane] = rooms
	if routes.size() == buttons.size():
		return routes
	for field in ROUTE_FIELDS:
		var nested = _field(source, field)
		var candidate := _routes(nested, buttons, depth + 1)
		if not candidate.is_empty():
			return candidate
	return {}


static func _lane_at(source, lane: int):
	if source is Array:
		return source[lane - 1] if lane <= source.size() else null
	if source is Dictionary:
		var index := lane - 1 if source.has(0) or source.has("0") else lane
		var indexed = source.get(index, source.get(str(index)))
		if indexed != null:
			return indexed
	for key in ["path_%d", "lane_%d", "Path%d", "PATH %d"]:
		var named = _field(source, key % lane)
		if named != null:
			return named
	return null


static func _field(source, key: String):
	var value = S.p(source, key)
	return value if value != null else S.p(source, "_" + key)


static func _rooms(value) -> Array:
	if value is Array or value is PackedStringArray or value is PackedInt32Array or value is PackedInt64Array:
		return Array(value)
	for key in ROOM_FIELDS:
		var entries = _field(value, key)
		if entries is Array or entries is PackedStringArray or entries is PackedInt32Array or entries is PackedInt64Array:
			var rooms := Array(entries)
			if key == "slots":
				return rooms.map(func(entry): return {"slot": entry} if entry is int else entry)
			return rooms
		if entries is Dictionary:
			return _rooms_by_slot(entries)
	return []


static func _rooms_by_slot(entries: Dictionary) -> Array:
	var keys := entries.keys()
	for key in keys:
		if not str(key).is_valid_int():
			return []
	keys.sort_custom(func(a, b): return int(a) < int(b))
	var rooms: Array = []
	for key in keys:
		var room = entries[key]
		if room is Dictionary:
			var data: Dictionary = room.duplicate()
			data.merge({"slot": int(key)})
			rooms.append(data)
		else:
			rooms.append({"kind": room, "slot": int(key)})
	return rooms


static func _accepts_two_args(node: Node, method: String) -> bool:
	if node != null and node.has_method(method):
		for info in node.get_method_list():
			if info.name == method:
				var args: Array = info.args
				return args.size() >= 2 and args.size() - info.default_args.size() <= 2
	return false


static func _room_enum_names(nodes: Array) -> Dictionary:
	var names := {}
	for node in nodes:
		if node == null:
			continue
		var script = node.get_script()
		while script is GDScript:
			var constants: Dictionary = script.get_script_constant_map()
			for field in ["RoomKind", "TileKind", "EncounterKind"]:
				var kinds = constants.get(field)
				if kinds is Dictionary:
					for name in kinds:
						var id = kinds[name]
						var kind := _kind_name(name, {})
						if id is int and not kind.is_empty() and not names.has(id):
							names[id] = kind
			script = script.get_base_script()
	return names


static func _kind_name(value, enum_names: Dictionary) -> String:
	if value is int:
		return enum_names.get(value, "")
	if value is String or value is StringName:
		var name := String(value).strip_edges().to_lower().replace(" ", "_").replace("-", "_")
		if name.begins_with("?"):
			return "?"
		return ROOM_NAMES.get(name.trim_prefix("room_").trim_prefix("tile_"), "")
	return ""


static func _room_kind(room, round_data, floor, coop: Node, reveal: bool, enum_names: Dictionary) -> String:
	var shown := _kind_name(S.p(room, "display_kind", S.p(room, "label")), enum_names)
	var raw = S.p(room, "kind", S.p(room, "room_kind", S.p(room, "type", room)))
	var kind := _kind_name(raw, enum_names)
	var hidden: bool = shown == "?" or kind == "?" or bool(S.p(room, "hidden", S.p(room, "is_hidden"))) or (
		bool(S.p(room, "unknown", S.p(room, "is_unknown"))) or S.p(room, "revealed") is bool and not S.p(room, "revealed") or S.p(room, "visible") is bool and not S.p(room, "visible"))
	if hidden and not reveal:
		return "?"
	if reveal:
		var actual := _kind_name(S.p(room, "actual_kind", S.p(room, "revealed_kind")), enum_names)
		if not actual.is_empty() and actual != "?":
			return actual
	if not shown.is_empty() and shown != "?":
		return shown

	# Slot lookups can expose a hidden roll. An unlabelled slot needs explicit
	# visibility or the reveal relic before its kind can be consulted.
	var known := not kind.is_empty() and kind != "?"
	var slot = S.p(room, "slot", S.p(room, "room_slot"))
	if not slot is int or slot < 0:
		return "?" if hidden else kind
	if not reveal and not known and S.p(room, "revealed") != true and (
			S.p(room, "visible") != true and S.p(room, "hidden", S.p(room, "is_hidden")) != false):
		return "?"
	var room_floor = S.p(room, "floor", S.p(room, "floor_number", floor))
	if coop != null and room_floor is int and room_floor > 0:
		var coop_kind := _kind_name(coop.call("room_kind", room_floor, slot), enum_names)
		if not coop_kind.is_empty():
			return coop_kind
	if known:
		return kind
	var kinds = S.p(round_data, "kinds")
	if room_floor == floor and kinds is Dictionary:
		var saved_kind := _kind_name(kinds.get(slot, kinds.get(str(slot))), enum_names)
		if not saved_kind.is_empty():
			return saved_kind
	return "?" if hidden else ""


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
