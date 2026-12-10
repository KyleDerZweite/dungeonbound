extends Node
# Dungeonbound overlay - state dumper and game data exporter.
# Writes files next to the game exe. Changes no game state.
#   - Every time you press F9 -> dbo_dump_f9_<time>.txt: all autoloads, the open screen(s), and the scene tree
#   - F9 also lists the active inventory object's methods/signals and what the "TRANSFER ALL TO INVENTORY" button calls

const State = preload("res://dbo/state.gd")
const PathAdvisor = preload("res://dbo/path.gd")
const MAX_DEPTH := 3      # how deep to follow objects/arrays/dicts
const MAX_ITEMS := 5      # sample size for arrays/dicts
const MAX_LINE := 400     # truncate long lines
const MAX_TREE_NODES := 5000

var _out := PackedStringArray()
var _seen := {}
var _tree_count := 0
var _f9_was_down := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(_delta: float) -> void:
	var down := Input.is_physical_key_pressed(KEY_F9)
	if down and not _f9_was_down:
		_dump("f9")
	_f9_was_down = down


func _dump(tag: String) -> void:
	_out = PackedStringArray()
	_seen.clear()
	_tree_count = 0
	var ts := Time.get_datetime_string_from_system().replace(":", "-")
	var exe_dir := OS.get_executable_path().get_base_dir()

	_w("DBO dump '%s' at %s" % [tag, ts])
	_w("Current scene: %s" % _desc(get_tree().current_scene))
	_w("Mod folders: <exe>/mods=%s  user://mods=%s" % [
		DirAccess.dir_exists_absolute(exe_dir.path_join("mods")),
		DirAccess.dir_exists_absolute("user://mods")])

	# Every autoload (root child) except our own and the scene root.
	for n in get_tree().root.get_children():
		if String(n.name).begins_with("Dbo") or n == get_tree().current_scene or n.get_script() == null:
			continue
		_w("")
		_w("==================== %s ====================" % n.name)
		_dump_api(n)
		_w("-- values --")
		_dump_vars(n, 1, "  ", "round" if n.name == &"Roguelite" else "")

	# Whatever screen is open: visible nodes whose script looks like a screen/battle.
	if tag != "menu":
		var screens: Array = []
		_find_screens(get_tree().root, screens)
		for n in screens:
			_w("")
			_w("==================== SCREEN %s ====================" % _desc(n))
			_w("path: %s" % str(n.get_path()))
			_dump_api(n)
			_w("-- values --")
			_dump_vars(n, 1, "  ")

	if tag != "menu":
		_dump_map_props()
		_dump_inventory_api()
		_dump_transfer_all_button()

	if tag != "menu":
		_w("")
		_w("==================== SCENE TREE ====================")
		_dump_tree(get_tree().root, 0)

	var path := exe_dir.path_join("dbo_dump_%s_%s.txt" % [tag, ts])
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_out) + "\n")
		f.close()
	print("[DBO] wrote ", path)


# Stat fields exported for the build planner: [json key, item field, fallback field].
const EXPORT_STATS := [["hp", "bonus_hp", "hp"], ["atk", "bonus_atk", "atk"], ["armor", "bonus_armor", "armor"],
	["speed", "bonus_speed", "speed"], ["crit", "bonus_crit", "crit"], ["dodge", "bonus_dodge", "dodge"],
	["lifesteal", "lifesteal", ""]]
const SKIP_PREFIXES := ["F(", "L(", "C(", "fused_", "cursed_", "blessed_"]
const SPRITE_PROPERTIES := ["icon", "sprite", "texture", "icon_texture", "sprite_texture"]


## Export the base item catalog and its sprites for the build planner.
static func export_game_data(root: Window, exe_dir: String) -> String:
	var db_items = State.p(root.get_node_or_null("EquipmentDB"), "_items", {})
	if not db_items is Dictionary or db_items.is_empty():
		return "Game export failed: item database is unavailable"
	var sprite_dir := exe_dir.path_join("dbo_sprites")
	var dir_error := DirAccess.make_dir_recursive_absolute(sprite_dir)
	if dir_error != OK:
		return "Game export failed: could not create dbo_sprites (%s)" % error_string(dir_error)

	var heroes: Array = []
	var chars = State.p(root.get_node_or_null("CharacterDB"), "_characters", {})
	if typeof(chars) == TYPE_DICTIONARY:
		var ids: Array = chars.keys()
		ids.sort()
		for id in ids:
			heroes.append({"id": str(id), "name": str(State.p(chars[id], "display_name", id))})
	var items: Array = []
	var sprites := 0
	var ids: Array = db_items.keys()
	ids.sort()
	for key in ids:
		var it = db_items[key]
		var id := str(State.p(it, "id", key))
		if not _catalog_item(it, id):
			continue
		var gem := State.is_gem(it)
		var stats := {}
		for st in EXPORT_STATS:
			var v = State.p(it, st[1], null)
			if not (typeof(v) in [TYPE_INT, TYPE_FLOAT]) and st[2] != "":
				v = State.p(it, st[2], null)
			if typeof(v) in [TYPE_INT, TYPE_FLOAT] and v != 0:
				stats[st[0]] = v
		if gem:
			var field := str(State.p(it, "gem_field", ""))
			if field != "":
				stats["gem_field"] = field
				stats["gem_amount"] = State.p(it, "gem_amount", 0)
		var entry := {
			"id": id,
			"name": str(State.p(it, "display_name", id)),
			"slot": int(State.p(it, "slot", -1)),
			"slot_name": "Gem" if gem else State.slot_name(it),
			"item_type": int(State.p(it, "item_type", 0)),
			"rarity": int(State.p(it, "rarity", 0)),
			"cells": State.item_cells(root, it).map(func(c): return [c.x, c.y]),
			"tags": State.item_tags(it),
			"class_lock": str(State.p(it, "class_lock", "")),
			"required_level": int(State.p(it, "required_level", 0)),
			"stats": stats,
		}
		var filename := id + ".png"
		if filename.is_valid_filename() and _save_sprite(it, sprite_dir.path_join(filename)):
			entry["sprite"] = "sprites/" + filename
			sprites += 1
		items.append(entry)
	var out := {"schema": 1, "exported_at": Time.get_datetime_string_from_system(), "heroes": heroes, "items": items}
	var path := exe_dir.path_join("dbo_items.json")
	var temp_path := path + ".tmp"
	var f := FileAccess.open(temp_path, FileAccess.WRITE)
	if f == null:
		return "Game export failed: could not open dbo_items.json (%s)" % error_string(FileAccess.get_open_error())
	f.store_string(JSON.stringify(out, "\t", false))
	f.flush()
	var err := f.get_error()
	f.close()
	if err == OK:
		err = DirAccess.rename_absolute(temp_path, path)
	if err != OK:
		DirAccess.remove_absolute(temp_path)
		return "Game export failed: could not write dbo_items.json (%s)" % error_string(err)
	return "Exported %d items, %d sprites" % [items.size(), sprites]


static func _save_sprite(item, path: String) -> bool:
	for property in SPRITE_PROPERTIES:
		var tex = State.p(item, property)
		if not tex is Texture2D:
			continue
		var img: Image = tex.get_image()
		if img == null or img.is_empty():
			continue
		if img.is_compressed() and img.decompress() != OK:
			continue
		return img.save_png(path) == OK
	return false


## Only plain catalog entries: gear or gems, no fused/cursed/blessed/custom variants.
static func _catalog_item(it, id: String) -> bool:
	if it == null or id == "" or id.contains("#"):
		return false
	if not (State.is_gear(it) or State.is_gem(it)):
		return false
	for flag in ["custom", "cursed", "blessed", "retired"]:
		if bool(State.p(it, flag, false)):
			return false
	for pre in SKIP_PREFIXES:
		if id.begins_with(pre):
			return false
	return true


const SCREEN_WORDS := ["encounter", "loot", "pick", "shrine", "bench", "dismantl", "salvage",
	"gem", "socket", "forge", "anvil", "merge", "upgrade", "battle", "combat", "fight", "arena",
	"board", "sudden", "overtime", "timer", "rival", "enemy", "foe", "event", "reward", "altar"]
const MAX_SCREENS := 25


func _find_screens(n: Node, out: Array) -> void:
	if out.size() >= MAX_SCREENS:
		return
	if n is CanvasItem and not n.is_visible_in_tree():
		return
	var s = n.get_script()
	if s != null and s.resource_path.begins_with("res://game/") and not String(n.name).begins_with("Dbo"):
		var path: String = s.resource_path.get_file().to_lower()
		for w in SCREEN_WORDS:
			if path.contains(w) and not out.has(n):
				out.append(n)
				break
	for c in n.get_children():
		_find_screens(c, out)


# ---------- API: signals + methods ----------

func _dump_api(obj: Object) -> void:
	var s = obj.get_script()
	if s == null:
		return
	_w("script: %s" % s.resource_path)
	var base = s.get_base_script()
	if base:
		_w("extends script: %s" % base.resource_path)
	_w("-- signals --")
	for sig in s.get_script_signal_list():
		_w("  signal %s(%s)" % [sig.name, _args(sig.args)])
	_w("-- methods --")
	for m in s.get_script_method_list():
		if String(m.name).begins_with("@"):
			continue
		_w("  func %s(%s)" % [m.name, _args(m.args)])


# ---------- active inventory object + TRANSFER ALL button (F9 only) ----------

const TRANSFER_ALL_TEXT := "TRANSFER ALL TO INVENTORY"


func _dump_inventory_api() -> void:
	var root := get_tree().root
	var g := root.get_node_or_null("Global")
	var run = State.p(g, "current_run")
	var char_id := str(State.p(run, "character_id", State.p(g, "selected_character_id", "")))
	var inv = State.inventory_of(root, char_id)
	_w("")
	_w("==================== INVENTORY OBJECT (char_id=%s) ====================" % char_id)
	if typeof(inv) != TYPE_OBJECT or inv == null:
		_w("  inventory not found (got %s)" % type_string(typeof(inv)))
		return
	_w("  %s" % _desc(inv))
	# Filter out what every Object/RefCounted/Resource already has.
	var base := {}
	for m in ClassDB.class_get_method_list(inv.get_class()):
		base[m.name] = true
	var base_sigs := {}
	for sig in ClassDB.class_get_signal_list(inv.get_class()):
		base_sigs[sig.name] = true
	_w("-- signals --")
	for sig in inv.get_signal_list():
		if not base_sigs.has(sig.name):
			_w("  signal %s(%s)" % [sig.name, _args(sig.args)])
	_w("-- methods --")
	for m in inv.get_method_list():
		if base.has(m.name) or String(m.name).begins_with("@"):
			continue
		_w("  func %s(%s) -> %s" % [m.name, _args(m.args), type_string(m.get("return", {}).get("type", TYPE_NIL))])


func _dump_transfer_all_button() -> void:
	_w("")
	_w("==================== '%s' BUTTON ====================" % TRANSFER_ALL_TEXT)
	var found: Array = []
	_find_transfer_buttons(get_tree().root, found)
	if found.is_empty():
		_w("  not found (open the screen that shows it, then press F9)")
	for b in found:
		_w("  %s  path=%s  vis=%s dis=%s" % [_desc(b), b.get_path(), b.is_visible_in_tree(), b.disabled])
		var conns: Array = b.get_signal_connection_list("pressed")
		if conns.is_empty():
			_w("    pressed: no connections")
		for c in conns:
			var cb: Callable = c.callable
			var target = cb.get_object()
			var where := _desc(target) if target else "<none>"
			if target is Node:
				where += " path=%s" % target.get_path()
			if target and target.get_script():
				where += " script=%s" % target.get_script().resource_path
			_w("    pressed -> %s.%s  flags=%d  bound=%s" % [where, cb.get_method(), c.flags, cb.get_bound_arguments()])


func _find_transfer_buttons(n: Node, out: Array) -> void:
	if n is BaseButton:
		var txt := str(n.get("text")).to_upper().strip_edges()
		var under_header := String(n.get_parent().name) == "EquipmentHeaderRow" if n.get_parent() else false
		if txt == TRANSFER_ALL_TEXT or (under_header and txt.contains("TRANSFER ALL")):
			out.append(n)
	for c in n.get_children():
		_find_transfer_buttons(c, out)


func _args(args: Array) -> String:
	var parts := PackedStringArray()
	for a in args:
		parts.append("%s: %s" % [a.name, type_string(a.type)])
	return ", ".join(parts)


# ---------- values ----------

func _dump_map_props() -> void:
	for crawl in get_tree().root.find_children("Crawl2", "Control", true, false):
		var map_prop: Node = crawl.get_node_or_null(PathAdvisor.MAP_PATH)
		if map_prop == null:
			continue
		_w("")
		_w("==================== MapProp ====================")
		_w("path: %s" % map_prop.get_path())
		_dump_vars(map_prop, 1, "  ")


func _dump_vars(obj: Object, depth: int, indent: String, full_dict_property := "") -> void:
	for p in obj.get_property_list():
		if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var key := String(p.name)
		_val(indent + key, obj.get(p.name), depth, indent, key == full_dict_property)


func _val(label: String, v, depth: int, indent: String, full_dict := false) -> void:
	var t := typeof(v)
	if t == TYPE_OBJECT:
		if not is_instance_valid(v):
			_w("%s = <freed/null>" % label)
			return
		_w("%s = %s" % [label, _desc(v)])
		var id: int = v.get_instance_id()
		if _seen.has(id):
			_w("%s  (shown above)" % indent)
			return
		_seen[id] = true
		if depth < MAX_DEPTH:
			_dump_vars(v, depth + 1, indent + "  ")
	elif t == TYPE_ARRAY:
		_w("%s = Array[size %d]" % [label, v.size()])
		if depth < MAX_DEPTH:
			for i in mini(v.size(), MAX_ITEMS):
				_val("%s  [%d]" % [indent, i], v[i], depth + 1, indent + "  ")
	elif t == TYPE_DICTIONARY:
		_w("%s = Dictionary[size %d]" % [label, v.size()])
		if depth < MAX_DEPTH:
			var keys: Array = v.keys()
			for i in (keys.size() if full_dict else mini(keys.size(), MAX_ITEMS)):
				_val("%s  [%s]" % [indent, str(keys[i])], v[keys[i]], depth + 1, indent + "  ")
	else:
		_w("%s = %s  (%s)" % [label, str(v), type_string(t)])


func _desc(o) -> String:
	if o == null or not is_instance_valid(o):
		return "null"
	var s = o.get_script()
	var sp := ""
	if s:
		sp = s.resource_path if s.resource_path != "" else "<inline script>"
	var nm := ""
	if o is Node:
		nm = "'%s' " % o.name
	elif o is Resource and o.resource_path != "":
		nm = "(%s) " % o.resource_path
	return "%s<%s>%s" % [nm, o.get_class(), (" " + sp) if sp != "" else ""]


# ---------- scene tree (only on F9) ----------

func _dump_tree(n: Node, depth: int) -> void:
	if _tree_count >= MAX_TREE_NODES or depth > 14:
		return
	_tree_count += 1
	var extra := ""
	if n is Label or n is RichTextLabel or n is Button:
		var txt := str(n.text).replace("\n", " | ")
		if txt != "":
			extra = "  text=\"%s\"" % txt.left(80)
	if n is BaseButton:
		extra += "  vis=%s dis=%s" % [n.is_visible_in_tree(), n.disabled]
	elif n is Control and (n.get_script() != null or String(n.name).to_lower().ends_with("grid")):
		extra += "  vis=%s size=%s" % [n.is_visible_in_tree(), n.size]
	_w("  ".repeat(depth) + _desc(n) + extra)
	# Grid widgets: dump their script variables so the Auto-Sorter's property guesses can be checked.
	var s = n.get_script()
	if s != null and s.resource_path.get_file() == "item_grid_ui.gd":
		for p in n.get_property_list():
			if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				var v = n.get(p.name)
				var shown := _desc(v) if typeof(v) == TYPE_OBJECT else str(v)
				_w("  ".repeat(depth + 1) + "· %s = %s" % [p.name, shown.left(80)])
	for c in n.get_children():
		_dump_tree(c, depth + 1)


func _w(s: String) -> void:
	_out.append(s if s.length() <= MAX_LINE else s.left(MAX_LINE) + " …")
