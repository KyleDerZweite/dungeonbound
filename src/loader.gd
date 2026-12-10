extends Node
# Dungeonbound overlay loader. This is the autoload override.cfg points at; it
# starts the overlay (main.gd) and reloads it while the game runs:
#   - automatically when a watched overlay script changes on disk
#   - manually with F5
# If a new version fails to load, the old overlay keeps running and the error
# from Godot's log is shown in a small panel.

# Reload dependencies before the scripts that preload them.
const FILES := [
	"i18n.gd", "state.gd", "stats.gd", "build.gd", "score.gd", "auto.gd",
	"autosorter/snapshot.gd", "autosorter/solver.gd", "autosorter/apply.gd",
	"ui.gd", "path.gd", "probe.gd", "main.gd",
]
const CHECK_EVERY := 1.0

var _overlay: Node = null
var _mtimes := {}
var _t := 0.0
var _f5_was := false
var _err_layer: CanvasLayer = null
var _err_label: Label = null
var _err_left := 0.0
var _reload_error := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_mtimes = _read_mtimes()
	_reload(false)
	if not OS.get_environment("DBO_MCP_TOKEN").is_empty():
		var bridge = load("res://dbo_mcp_bridge.gd")
		if bridge is GDScript and bridge.can_instantiate():
			add_child(bridge.new())
		else:
			push_warning("DBO MCP: dbo_mcp_bridge.gd is unavailable. See the developer setup in README.md.")


func _dir() -> String:
	return OS.get_executable_path().get_base_dir().path_join("dbo")


func _read_mtimes() -> Dictionary:
	var out := {}
	for f in FILES:
		out[f] = FileAccess.get_modified_time(_dir().path_join(f))
	return out


func _process(delta: float) -> void:
	var f5: bool = Input.is_physical_key_pressed(KEY_F5)
	if f5 and not _f5_was:
		_mtimes = _read_mtimes()
		_reload(true)
	_f5_was = f5

	_t += delta if delta > 0.0 else 0.016
	if _t >= CHECK_EVERY:
		_t = 0.0
		var now := _read_mtimes()
		if now != _mtimes:
			_mtimes = now
			_reload(true)

	if _err_left > 0.0:
		_err_left -= 0.016 if delta <= 0.0 else delta
		if _err_left <= 0.0 and _err_layer != null:
			_err_layer.visible = false


var _reloading := false


func _reload(announce: bool) -> void:
	if _reloading:
		return
	_reloading = true
	var first := _overlay == null
	if not first:
		# Remove the running overlay first and let it be freed, so no instance is
		# left using the scripts while they're being replaced.
		if is_instance_valid(_overlay):
			_overlay.queue_free()
		_overlay = null
		await get_tree().process_frame
		await get_tree().process_frame
		# Reload the existing (cached) scripts in place: dependencies first, then main.
		for f in FILES:
			var sc = load("res://dbo/" + f)
			if sc == null or not (sc is GDScript):
				_fail("could not load " + f)
				return
			sc.source_code = FileAccess.get_file_as_string(_dir().path_join(f))
			var err: int = sc.reload()
			if err != OK:
				_fail(f + " has an error")
				return
	var main_sc = load("res://dbo/main.gd")
	if main_sc == null or not (main_sc is Script) or not main_sc.can_instantiate():
		_fail("main.gd could not be loaded")
		return
	var node = main_sc.new()
	if node == null or not (node is Node):
		_fail("overlay could not start")
		return
	_overlay = node
	add_child(node)
	_reload_error = ""
	_reloading = false
	if announce:
		_show("Overlay reloaded", Color("#7cfc8a"), 2.0)


func _fail(what: String) -> void:
	_reload_error = what
	_reloading = false
	_show("Overlay reload FAILED: %s – fix it and save again (or press F5).\n%s" % [what, _last_errors()], Color("#ff7070"), 30.0)


## The last few script errors from Godot's log, to show what went wrong.
func _last_errors() -> String:
	var f := FileAccess.open("user://logs/godot.log", FileAccess.READ)
	if f == null:
		return "(see godot.log)"
	var lines := f.get_as_text().split("\n")
	var out := PackedStringArray()
	for i in range(lines.size() - 1, -1, -1):
		var l: String = lines[i]
		if l.contains("SCRIPT ERROR") or l.contains("res://dbo/"):
			out.insert(0, l.strip_edges())
			if out.size() >= 6:
				break
	return "\n".join(out) if not out.is_empty() else "(see godot.log)"


func _show(text: String, col: Color, seconds: float) -> void:
	if _err_layer == null:
		_err_layer = CanvasLayer.new()
		_err_layer.layer = 125
		var pc := PanelContainer.new()
		pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.04, 0.04, 0.07, 0.9)
		sb.set_content_margin_all(8)
		pc.add_theme_stylebox_override("panel", sb)
		pc.position = Vector2(12, 12)
		_err_label = Label.new()
		_err_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pc.add_child(_err_label)
		_err_layer.add_child(pc)
		add_child(_err_layer)
	_err_label.text = text
	_err_label.add_theme_color_override("font_color", col)
	_err_layer.visible = true
	_err_left = seconds
