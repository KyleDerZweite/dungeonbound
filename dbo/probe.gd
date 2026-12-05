extends Node
# Dungeonbound overlay - read-only state dumper (started by main.gd when the
# "F9 state dumps" debug setting is on).
# Writes text dumps next to the game exe. Changes no game state.
#   - Every time you press F9 -> dbo_dump_f9_<time>.txt: all autoloads, the open screen(s), and the scene tree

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
		_dump_vars(n, 1, "  ")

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
		_w("")
		_w("==================== SCENE TREE ====================")
		_dump_tree(get_tree().root, 0)

	var path := exe_dir.path_join("dbo_dump_%s_%s.txt" % [tag, ts])
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_out) + "\n")
		f.close()
	print("[DBO] wrote ", path)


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


func _args(args: Array) -> String:
	var parts := PackedStringArray()
	for a in args:
		parts.append("%s: %s" % [a.name, type_string(a.type)])
	return ", ".join(parts)


# ---------- values ----------

func _dump_vars(obj: Object, depth: int, indent: String) -> void:
	for p in obj.get_property_list():
		if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		_val(indent + String(p.name), obj.get(p.name), depth, indent)


func _val(label: String, v, depth: int, indent: String) -> void:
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
			for i in mini(keys.size(), MAX_ITEMS):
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
