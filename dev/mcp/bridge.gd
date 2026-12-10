extends Node

const PORT := 49731
const VERSION := 1
const MAX_REQUEST := 4096
const MAX_QUERY := 120
const NATIVE_NODES := ["OptionsView", "Tabs", "LanguageOption", "CRTToggle", "PauseMenu", "CrawlReportBugButton"]

var _server := TCPServer.new()
var _peer: StreamPeerTCP
var _request := PackedByteArray()
var _deadline := 0
var _token := ""


func _ready() -> void:
	set_process(false)
	_token = OS.get_environment("DBO_MCP_TOKEN")
	var port_text := OS.get_environment("DBO_MCP_PORT")
	var port := PORT if port_text.is_empty() else port_text.to_int()
	if _token.length() < 32 or _token.length() > 128:
		push_warning("DBO MCP: DBO_MCP_TOKEN must be 32 to 128 characters.")
		return
	if (not port_text.is_empty() and not port_text.is_valid_int()) or port < 1024 or port > 65535:
		push_warning("DBO MCP: DBO_MCP_PORT must be an integer from 1024 to 65535.")
		return
	var err := _server.listen(port, "127.0.0.1")
	if err != OK:
		push_warning("DBO MCP: could not listen on 127.0.0.1:%d (%s)." % [port, error_string(err)])
		return
	print("DBO MCP: listening on 127.0.0.1:%d." % port)
	set_process(true)


func _process(_delta: float) -> void:
	if _peer == null:
		if not _server.is_connection_available():
			return
		_peer = _server.take_connection()
		if _peer == null:
			return
		_deadline = Time.get_ticks_msec() + 1000
	_peer.poll()
	var pending := _peer.get_available_bytes()
	if _peer.get_status() != StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec() >= _deadline:
		_disconnect()
	elif _request.size() + pending > MAX_REQUEST:
		_disconnect()
	elif pending > 0:
		var chunk := _peer.get_partial_data(pending)
		if chunk[0] != OK:
			_disconnect()
			return
		_request.append_array(chunk[1])
		var newline := _request.find(10)
		if newline >= 0:
			var message := JSON.new()
			if message.parse(_request.slice(0, newline).get_string_from_utf8()) == OK:
				var body = message.data
				if body is Dictionary and body.get("token") == _token:
					var reply := {"version": VERSION, "result": _dispatch(body)}
					_peer.put_data((JSON.stringify(reply) + "\n").to_utf8_buffer())
			_disconnect()


func _disconnect() -> void:
	_peer.disconnect_from_host()
	_peer = null
	_request.clear()


func _dispatch(body: Dictionary) -> Dictionary:
	if body.get("version") != VERSION:
		return {"error": "Unsupported DBO bridge protocol."}
	var loader = get_parent()
	var overlay = loader._overlay
	var layer = overlay.settings_ui if is_instance_valid(overlay) else null
	match body.get("action"):
		"status":
			return {
				"connected": true,
				"loader_ready": is_instance_valid(layer) and not loader._reloading,
				"reason": loader._reload_error if not loader._reload_error.is_empty()
					else ("Overlay is starting or reloading." if layer == null or loader._reloading else ""),
			}
		"inspect_settings":
			return _inspect(layer)
	if layer == null or loader._reloading:
		return {"error": "Overlay settings are unavailable. Call status for the loader state."}
	match body.get("action"):
		"open_settings":
			var button
			match body.get("entry"):
				"main_menu": button = layer._main_menu_btn
				"in_game": button = layer._btn
				_: return {"error": "Expected a main_menu or in_game entry."}
			if not is_instance_valid(button) or not button.is_visible_in_tree() or button.disabled:
				return {"error": "The requested DBO entry is unavailable. Call inspect_settings for visibility."}
			if not layer.is_open():
				button.pressed.emit()
		"search_settings":
			var query = body.get("query")
			if not query is String or query.length() > MAX_QUERY:
				return {"error": "Expected a search query of at most 120 characters."}
			if not layer.is_open():
				return {"error": "Open the DBO Settings flyout first."}
			layer._search.text = query
			layer._search.text_changed.emit(query)
		"close_settings":
			if layer.is_open():
				var click := InputEventMouseButton.new()
				click.button_index = MOUSE_BUTTON_LEFT
				click.pressed = true
				layer._blocker.gui_input.emit(click)
		_:
			return {"error": "Unknown DBO bridge action."}
	return _inspect(layer)


func _inspect(layer) -> Dictionary:
	var native: Array[Dictionary] = []
	var scene := get_tree().current_scene
	if scene != null:
		for node_name in NATIVE_NODES:
			for node in scene.find_children(node_name, "Control", true, false):
				native.append(_control(node))
	var result := {"scene": str(scene.name) if scene != null else "", "native_controls": native}
	if not is_instance_valid(layer):
		return result
	var open: bool = layer.is_open()
	var rows: Array[Dictionary] = []
	for button in layer._pages_box.find_children("*", "Button", true, false):
		if button.is_visible_in_tree():
			rows.append(_control(button))
	var tabs: Array[String] = []
	var selected_tab := ""
	for button in layer._tab_btns:
		if button.is_visible_in_tree():
			tabs.append(button.text)
		if button.button_pressed:
			selected_tab = button.text
	result["main_menu_entry"] = _control(layer._main_menu_btn)
	result["in_game_entry"] = _control(layer._btn)
	result["flyout"] = {
		"open": open,
		"query": layer._search.text,
		"search_has_focus": layer._search.has_focus(),
		"selected_tab": selected_tab,
		"visible_tabs": tabs,
		"visible_controls": rows,
		"no_results_text": layer._no_search_results.text if layer._no_search_results.is_visible_in_tree() else "",
	}
	return result


func _control(node) -> Dictionary:
	if not is_instance_valid(node):
		return {}
	var details := {"path": str(node.get_path()), "type": node.get_class(), "visible": node.is_visible_in_tree()}
	if node is Button:
		details["text"] = node.text
		details["enabled"] = not node.disabled
		if node.toggle_mode:
			details["pressed"] = node.button_pressed
	return details
