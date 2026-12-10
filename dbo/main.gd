extends Node
# Dungeonbound overlay (v2). Auto-Battle-Start activates the game's Start Battle button when enabled.
#   F6        optimize inventory / clear preview
#   Shift+F6  apply the shown preview (Solo-PvE only)
#   F8        show / hide (also reloads user://dbo_weights.json)
#   Shift+F8  export the item catalog and sprites

const S = preload("res://dbo/state.gd")
const I18n = preload("res://dbo/i18n.gd")
const Stats = preload("res://dbo/stats.gd")
const Score = preload("res://dbo/score.gd")
const Ui = preload("res://dbo/ui.gd")
const InventorySnapshot = preload("res://dbo/autosorter/snapshot.gd")
const InventorySolver = preload("res://dbo/autosorter/solver.gd")
const InventoryApply = preload("res://dbo/autosorter/apply.gd")
const Auto = preload("res://dbo/auto.gd")
const Build = preload("res://dbo/build.gd")
const PathAdvisor = preload("res://dbo/path.gd")
const Probe = preload("res://dbo/probe.gd")

const SHOW_STATS := false  # parked for now; flip to true to bring the stats block back

const RARITY_COLOR := ["#d8d8d8", "#6fdc6f", "#5fa8ff", "#c07cff", "#ffa040", "#ff5f5f"]
const RANK_COLOR := [Color("#ffd84a"), Color("#d8e4f0"), Color("#e09a5a")]
const BUILD_COLOR := {"core": Color("#ffd84a"), "build": Color("#4fe3c1"), "merge": Color("#ffa040")}
const BUILD_RANK := {"core": 3, "merge": 2, "build": 1}
const GRADE_COLOR := {"S": "#ffa040", "A": "#c07cff", "B": "#5fa8ff", "C": "#6fdc6f", "D": "#8a8a8a"}
const GOOD := "#7cfc8a"
const BAD := "#ff7070"
const DIM := "#8a8a8a"
const GOLD := "#e8c060"
const FX := "#c9a0dc"
const POLL := 0.15        # hover check interval (s)
const FULL_REFRESH := 1.0 # full refresh interval (s)
const AUTO_BATTLE_DELAY := 2.0
const AUTO_BATTLE_STARTED := &"dbo_auto_battle_started"
const AUTO_DELAY := 0.8   # seconds a loot-screen action must stay valid before the overlay clicks

var ui
var settings_ui
var shown := true
const SETTINGS_PATH := "user://dbo_settings.json"
const SETTINGS_DEFAULTS := {
	# General (new players: overlay on with predictions and odds only)
	"shown": true, "corner": 0, "predict": true, "sudden": true, "scaling": false, "wheel": true, "gamble": true,
	"char_select": false, "text_size": 1.0, "compact": false, "tab": 0,
	"lang": "auto", "adv_tooltip": true,
	"scores": false, "score_badges": false, "auto_battle_start": false,
	"auto_collect": false, "auto_pick": false, "auto_continue": false,
	# Build code pasted from the online planner (docs/planner); bias = Auto-Pick bonus for core items.
	"build_code": "", "build_enabled": true, "build_bias": 25.0,
	# Recommendations ("recs" switches them all off, keeping each one's own setting).
	# Individual recommendations are opt-in except for the path advisor.
	"recs": true, "shop": false, "afford_only": true, "loot": false, "weakest": false, "hover": false,
	"rec_path": true,
	"gems": false, "fusion": false, "attune": false, "mega": false, "altar": false, "dismantle": false,
	"sanctify": false, "curse": false, "rune": false,
	# Debug
	"debug_dump": false, "debug_file": false,
}
const SCREEN_KEYS := ["gamble", "attune", "mega", "altar", "dismantle", "sanctify", "curse"]
var settings := {}
var weights := {}
var _char := ""
var _build := {}        # decoded build_code (Build.decode), {} when none
var _build_raw := ""
var _dirty := true
var _poll_t := 0.0
var _full_t := 0.0
var _last_hover := 0
var _drops: Array = []
var _f8_was := false
var _f6_was := false
var _sort_active := false
var _sort_pending := false
var _sort_thread: Thread
var _sort_solver: RefCounted
var _sort_grid: Control
var _sort_geometry := {}
var _sort_signature: Array = []
var _sort_data := {}        # InventorySnapshot.source() the preview was computed from
var _sort_snapshot := {}    # InventorySnapshot.capture() for that preview
var _sort_result := {}      # solver result currently shown
var _sort_poll := 0.0
var _debug_seed := -1
var _pm: Node = null  # cached PauseMenu node
var _resolver = null       # combat engine node (cached)
var _resolver_t := 0.0
var _auto_battle_button: BaseButton
var _auto_battle_left := 0.0
var _battle_seed := -1
var _auto_poll := 0.0
var _auto_key := ""         # the action currently counting down
var _auto_left := 0.0
var _auto_done := {}        # one-shot latches: "collect", "pick", "continue" -> target instance id
var _auto_pick_cache := {}  # {sig, decision}: pick ranking for the pick shown right now
var _auto_note := ""        # last pause reason, printed once
var _fatigue_at := -1.0
var _fatigue_learned := -1.0  # when sudden death started last time, if the engine can't tell us
var _prefight := 0.0       # my power / foes power, computed when a fight starts
var _prefight_player
var _pending_key := 0      # 0 = no pending estimate yet
var _pending_t := 0.0
const SMOOTH := 0.08       # how quickly the live estimate follows new damage (per update, ~6/s)
const HOLD := 1.5          # seconds a new verdict must hold before it's shown
var _foe_rate_s := -1.0
var _my_rate_s := -1.0
var _verdict_shown := -99
var _verdict_pending := -99
var _verdict_since := 0.0
var _last_outcome := ""
var _clk_last := 0.0       # battle clock vs real time, to show real seconds
var _clk_last_real := 0.0
var _clk_rate := 0.0
var _mega_key := ""
var _alt := false          # Alt held: show unaffordable shop items too
var _shift := false        # Shift held: full text even in short-text mode
var _stats_open := false   # F1: full stat list
var _f1_was := false
var _modal = null          # the game's BattleModal (damage window), overlay hides under it
var _probe = null          # F9 dumper node (debug setting)
var _mega_cache := {}
var _samples: Array = []   # [clock, my_hp, foe_hp] during the current battle
var _wheel_cache := {}     # wheel odds, recomputed when the wheel opens / after a spin
var _wheel_node = null
var _wheel_key := ""
var _pool_key := ""        # staying-power cache key (char/level/weights)
var _pool := {}            # slot -> sorted scores of every gettable item in that slot
var _on_char_select := false
var _in_run := false
var _wheel_t := -100.0
var _last_real := 0.0
# sweep timing, measured from EventBus.equip_sweep_moved in game time
var _game_t := 0.0
var _sweep_last_f := -1.0
var _sweep_last_t := 0.0
var _trigger_stats := Stats.new()
var _path_advisor := PathAdvisor.new()
var _equipped_cache: Array = []
var _lang_mode := ""
var _settings_was_open := false
var _sweep_rate := 0.0  # fraction per second (EMA)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	await get_tree().process_frame
	_load_settings()
	_lang_mode = str(settings.get("lang", "auto"))
	I18n.set_mode(_lang_mode, get_tree().root)
	ui = Ui.new()
	add_child(ui)
	ui.apply_pressed = apply_sort
	settings_ui = Ui.SettingsLayer.new()
	add_child(settings_ui)
	settings_ui.changed = _on_setting
	settings_ui.reset_stats_pressed = _on_reset_stats
	settings_ui.export_game_data_pressed = _export_game_data
	settings_ui.sync(settings)
	_apply_settings()
	if shown:
		ui.flash_help()
	_connect_bus()


# ------------------------------------------------------------------ settings

func _load_settings() -> void:
	settings = SETTINGS_DEFAULTS.duplicate()
	if FileAccess.file_exists(SETTINGS_PATH):
		var d = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
		if typeof(d) == TYPE_DICTIONARY:
			for k in d:
				if not settings.has(k):
					continue
				if typeof(d[k]) in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT] or (typeof(d[k]) == TYPE_STRING and typeof(settings[k]) == TYPE_STRING):
					settings[k] = d[k]
			# Older file: one "battle" switch covered prediction + sudden death.
			if d.has("battle"):
				for k in ["predict", "sudden"]:
					if not d.has(k):
						settings[k] = bool(d["battle"])
			# Older file: one "screens" switch covered all forges/altars.
			if d.has("screens"):
				for k in SCREEN_KEYS:
					if not d.has(k):
						settings[k] = bool(d["screens"])


func _save_settings() -> void:
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(settings, "\t"))


func _on_setting(key: String, value) -> void:
	if key == "build_code" and str(value) != "":
		var res := Build.decode(str(value))
		if not res["ok"]:
			# Keep the last good code; only report the bad one.
			settings_ui.set_build_status("Invalid code: " + res["error"], Color(BAD), str(settings["build_code"]) != "")
			return
	if key in ["build_code", "build_enabled", "build_bias"]:
		_auto_pick_cache = {}
	settings[key] = value
	_save_settings()
	_apply_settings()
	_dirty = true


func _apply_settings() -> void:
	var new_lang := str(settings.get("lang", "auto"))
	if new_lang != _lang_mode:
		_lang_mode = new_lang
		I18n.set_mode(_lang_mode, get_tree().root)
		settings_ui.sync(settings)
	shown = bool(settings["shown"])
	ui.visible = shown
	ui.corner = int(settings["corner"]) % Ui.CORNERS.size()
	ui.scaling_enabled = bool(settings["scaling"])
	ui.set_font_scale(float(settings["text_size"]))
	ui.place()
	if str(settings["build_code"]) != _build_raw:
		_build_raw = str(settings["build_code"])
		_build = Build.decode(_build_raw) if _build_raw != "" else {}
		_auto_pick_cache = {}
	_build_status()
	# F9 dumper: only while its debug setting is on.
	if bool(settings["debug_dump"]) and (_probe == null or not is_instance_valid(_probe)):
		_probe = Probe.new()
		_probe.name = "DboProbe2"
		add_child(_probe)
	elif not bool(settings["debug_dump"]) and _probe != null and is_instance_valid(_probe):
		_probe.queue_free()
		_probe = null


func _build_status() -> void:
	if _build.is_empty():
		settings_ui.set_build_status("No build loaded", Color(DIM), false)
	elif _build["ok"]:
		var mismatch := str(_build["c"]) != "" and _char != "" and str(_build["c"]) != _char
		settings_ui.set_build_status(Build.summary(_build, _char), Color(GOLD) if mismatch else Color(GOOD), true)
	else:
		settings_ui.set_build_status("Invalid code: " + _build["error"], Color(BAD), true)


func _build_on() -> bool:
	return _on("build_enabled") and _build.get("ok", false)


func _on(key: String) -> bool:
	return bool(settings.get(key, true))


## A recommendation is shown only if it and the "all recommendations" switch are on.
func _rec(key: String) -> bool:
	return _on("recs") and _on(key)


func _compact() -> bool:
	return _on("compact") and not _shift


func _connect_bus() -> void:
	var bus := get_node_or_null("/root/EventBus")
	if bus == null:
		return
	var watch := ["player_stat_changed", "item_consumed", "item_passed",
		"squad_cleared", "dungeon_cleared", "character_leveled_up"]
	for s in bus.get_signal_list():
		var n: String = s["name"]
		var argc: int = s["args"].size()
		if n == "equipment_changed":
			bus.connect(n, _on_equipment_changed.unbind(argc) if argc > 0 else _on_equipment_changed)
		elif n in watch:
			# unbind(0) is an error in Godot, so only unbind when the signal has arguments.
			bus.connect(n, _mark_dirty.unbind(argc) if argc > 0 else _mark_dirty)
		elif n == "loot_dropped" and argc == 1:
			bus.connect(n, _on_loot)
		elif n == "battle_started" and argc == 0:
			bus.connect(n, _on_battle)
		elif n == "equip_sweep_moved" and argc == 1:
			bus.connect(n, _on_sweep)
		elif n == "equip_piece_triggered" and argc == 1:
			bus.connect(n, _on_piece_triggered)
		elif n == "locale_changed" and argc == 1:
			bus.connect(n, _on_locale_changed)


func _mark_dirty() -> void:
	_dirty = true


func _on_equipment_changed() -> void:
	_equipped_cache.clear()
	_mark_dirty()
	_reset_auto_battle()


func _on_loot(item) -> void:
	if (S.is_gear(item) or S.is_gem(item)) and not _drops.has(item):
		_drops.push_front(item)
		_drops.resize(mini(_drops.size(), 8))
	_dirty = true


func _on_battle() -> void:
	_trigger_stats.on_battle_started()
	_reset_auto_battle()
	_drops.clear()
	_sweep_last_f = -1.0
	_dirty = true


func _on_piece_triggered(placement) -> void:
	if typeof(placement) != TYPE_DICTIONARY:
		return
	if _equipped_cache.is_empty():
		var snap := S.snapshot(get_tree().root)
		_equipped_cache = snap["equipped"]
	if _trigger_stats.on_piece_triggered(placement, _equipped_cache):
		_dirty = true


func _on_locale_changed(_code) -> void:
	if str(settings.get("lang", "auto")) == "auto":
		I18n.set_mode("auto", get_tree().root)
		settings_ui.sync(settings)
		_dirty = true


func _on_reset_stats() -> void:
	_trigger_stats.reset_run()
	_dirty = true


func _on_sweep(fraction: float) -> void:
	if _sweep_last_f >= 0.0 and fraction > _sweep_last_f:
		var dt := _game_t - _sweep_last_t
		if dt > 0.0 and dt < 1.0:
			var rate := (fraction - _sweep_last_f) / dt
			_sweep_rate = rate if _sweep_rate <= 0.0 else lerpf(_sweep_rate, rate, 0.05)
	_sweep_last_f = fraction
	_sweep_last_t = _game_t


func sweep_period() -> float:
	return 1.0 / _sweep_rate if _sweep_rate > 0.01 else 0.0


func _process(delta: float) -> void:
	_game_t += delta  # game time (scaled), used for sweep timing
	# Real time for our own timers: the game sets time_scale to 0 while paused.
	var now := Time.get_ticks_msec() / 1000.0
	var real := clampf(now - _last_real, 0.0, 0.5) if _last_real > 0.0 else 0.0
	_last_real = now
	if ui == null:
		return
	var f8 := Input.is_physical_key_pressed(KEY_F8)
	if f8 and not _f8_was:
		if Input.is_physical_key_pressed(KEY_SHIFT):
			_export_game_data()
		else:
			_on_setting("shown", not shown)
			if shown:
				ui.flash_help()
			_char = ""  # forces a weights reload
			settings_ui.sync(settings)
	_f8_was = f8
	var alt := Input.is_physical_key_pressed(KEY_ALT)
	if alt != _alt:
		_alt = alt
		_dirty = true
	var f1 := Input.is_physical_key_pressed(KEY_F1)
	if f1 and not _f1_was:
		_stats_open = not _stats_open
		_dirty = true
	_f1_was = f1
	var shift := Input.is_physical_key_pressed(KEY_SHIFT)
	if shift != _shift:
		_shift = shift
		_dirty = true
	if _pm == null or not is_instance_valid(_pm):
		_pm = get_tree().root.find_child("PauseMenu", true, false)
	# Only the pause menu hides the overlay. (The game's "paused" flag/signal is also
	# used for other things, e.g. the battle pause button, and could leave it hidden.)
	var paused: bool = _pm != null and _pm is CanvasItem and _pm.is_visible_in_tree()
	# The game's damage window (and other battle modals) also cover the overlay.
	if _modal == null or not is_instance_valid(_modal):
		_modal = get_tree().root.find_child("BattleModal", true, false) if Engine.get_process_frames() % 30 == 0 else null
	if _modal is CanvasItem and _modal.is_visible_in_tree():
		paused = true
	var current_run = S.p(get_tree().root.get_node_or_null("Global"), "current_run")
	settings_ui.tick(paused, S.p(current_run, "player") != null)
	var s_open: bool = settings_ui.is_open()
	if s_open != _settings_was_open:
		_settings_was_open = s_open
		if s_open:
			_dirty = true
	# Ctrl held: hide the overlay for a moment (e.g. when it covers a game tooltip).
	var ctrl := Input.is_physical_key_pressed(KEY_CTRL)
	var want := shown and not paused and not ctrl
	if ui.visible != want:
		ui.visible = want
	_tick_sort(real, want)
	_update_battle_resolver()
	_tick_auto_battle(real)
	_tick_automation(real)
	if not shown or paused:
		if settings_ui.is_advanced_open():
			_poll_t += real
			if _dirty or _poll_t >= FULL_REFRESH:
				_dirty = false
				_poll_t = 0.0
				_refresh_advanced_tab()
		return

	_poll_t += real
	_full_t += real
	if _poll_t < POLL:
		return
	_poll_t = 0.0
	var h = S.hovered_item(get_tree().root)
	var hid: int = h.get_instance_id() if h != null else 0
	if hid != _last_hover:
		_last_hover = hid
		_dirty = true
	_battle_tick()
	if _full_t >= FULL_REFRESH or _on_char_select:  # char select: follow the stat count-up live
		_full_t = 0.0
		_dirty = true
	if _dirty:
		_dirty = false
		_refresh()


func _exit_tree() -> void:
	# The loader may replace scripts as soon as this overlay leaves the tree.
	if _sort_thread != null:
		_sort_thread.wait_to_finish()


func _tick_sort(real: float, visible: bool) -> void:
	var pressed := Input.is_physical_key_pressed(KEY_F6)
	var toggle := pressed and not _f6_was and visible
	_f6_was = pressed
	if toggle and Input.is_physical_key_pressed(KEY_SHIFT):
		apply_sort()
	elif toggle:
		if _sort_active:
			_clear_sort()
		else:
			_start_sort()

	if _sort_thread != null and not _sort_thread.is_alive():
		var result: Dictionary = _sort_thread.wait_to_finish()
		_sort_thread = null
		_sort_solver = null
		if _sort_pending:
			_sort_pending = false
			if _sort_is_current():
				_sort_result = result
				ui.show_sort(_sort_grid, _sort_geometry, result)
			else:
				_sort_changed()

	if not _sort_active or _sort_signature.is_empty():
		return
	_sort_poll += real
	if _sort_poll >= POLL:
		_sort_poll = 0.0
		if not _sort_is_current():
			_sort_changed()


func _sort_is_current() -> bool:
	if not is_instance_valid(_sort_grid) or not _sort_grid.is_visible_in_tree():
		return false
	var live := InventorySnapshot.source(get_tree().root)
	if live.is_empty():
		return false
	return InventorySnapshot.placement_signature(live) == _sort_signature and (
		InventorySnapshot.grid_geometry(_sort_grid, live["inventory"], live["char_id"]) == _sort_geometry)


func _clear_sort() -> void:
	_sort_active = false
	_sort_pending = false
	_sort_signature.clear()
	_sort_data = {}
	_sort_snapshot = {}
	_sort_result = {}
	_sort_geometry = {}
	_sort_grid = null
	ui.clear_sort()


func _sort_changed() -> void:
	_clear_sort()
	_sort_active = true
	ui.show_sort(null, {}, {"error": "Inventory changed. Press F6 to clear, then optimize again."})


func _start_sort() -> void:
	_clear_sort()
	_sort_active = true
	if _sort_thread != null:
		ui.show_sort(null, {}, {"error": "The previous search is finishing. Try again shortly."})
		return
	var root := get_tree().root
	var data := InventorySnapshot.source(root)
	if data.is_empty():
		ui.show_sort(null, {}, {"error": "Open the combat inventory during a run."})
		return
	_sort_grid = InventorySnapshot.find_grid(root, data["inventory"])
	if _sort_grid == null:
		ui.show_sort(null, {}, {"error": "The combat inventory grid could not be located."})
		return
	_sort_geometry = InventorySnapshot.grid_geometry(_sort_grid, data["inventory"], data["char_id"])
	print("[DBO] grid_geometry: size=", _sort_geometry.get("size"), " cell=", _sort_geometry.get("cell"),
		" locked_rows=", _sort_geometry.get("locked_rows"), " usable=", _sort_geometry.get("valid_cells", {}).size())
	if _sort_geometry.is_empty():
		print("[DBO] grid_geometry failed for ", _sort_grid.get_path(), ". Candidates:\n",
			InventorySnapshot.describe_grids(root, data["inventory"]))
		ui.show_sort(_sort_grid, {}, {"error": "The inventory grid geometry could not be read."})
		return

	var global := root.get_node("Global")
	var ctx := {"player": data["player"], "equipped_items": S.equipped_items(global, data),
		"sweep_period": sweep_period(),
		"perm_mult": _perm_mult(root), "gold": _gold(root), "kills": _kills(root)}
	var sort_weights := weights if _char == data["char_id"] and not weights.is_empty() else Score.load_weights(data["char_id"])
	var snapshot := InventorySnapshot.capture(data, _sort_geometry, ctx, sort_weights)
	if snapshot.has("error"):
		ui.show_sort(_sort_grid, _sort_geometry, snapshot)
		return

	_sort_signature = InventorySnapshot.placement_signature(data)
	_sort_data = data
	_sort_snapshot = snapshot
	_sort_thread = Thread.new()
	_sort_solver = InventorySolver.new()
	var job: Callable = _sort_solver.solve.bind(InventorySnapshot.solver_input(snapshot))
	if _sort_thread.start(job) != OK:
		_sort_thread = null
		_sort_solver = null
		ui.show_sort(_sort_grid, _sort_geometry, {"error": "Could not start the inventory search."})
		return
	_sort_pending = true
	ui.show_sort(_sort_grid, _sort_geometry, {}, true)


## Apply the shown preview through the game's own inventory methods (F6 panel button or Shift+F6).
func apply_sort() -> void:
	if _sort_result.get("moves", PackedStringArray()).is_empty() or not _sort_is_current():
		ui.sort_notice("Nothing to apply. Press F6 for a fresh preview.")
		return
	var root := get_tree().root
	var reason := InventoryApply.blocked_reason(root, _sort_data["inventory"])
	if not reason.is_empty():
		ui.sort_notice(reason)
		return
	var outcome := InventoryApply.apply(root, _sort_data, _sort_snapshot, _sort_result)
	if outcome.has("ok"):
		_clear_sort()
		_dirty = true
		return
	_clear_sort()
	_sort_active = true
	var tail := " Previous layout restored." if outcome["restored"] else " Restore failed, check the board."
	ui.show_sort(null, {}, {"error": "Apply aborted: " + outcome["error"] + tail})


func _refresh() -> void:
	var root := get_tree().root
	var snap := S.snapshot(root)
	if snap["char_id"] != _char:
		_char = snap["char_id"]
		weights = Score.load_weights(_char)
		_build_status()  # the "char mismatch" hint depends on the hero
	_in_run = bool(snap["in_run"])
	_trigger_stats.sync_run(_in_run, int(snap["run_seed"]))
	_equipped_cache = snap["equipped"]
	if snap["in_run"] and snap["run_seed"] != _debug_seed and _on("debug_file"):
		_debug_seed = snap["run_seed"]
		_write_debug(root, snap)

	var cs_marks: Array = _char_select_marks(root) if _on("char_select") else []
	_on_char_select = not cs_marks.is_empty()
	if _on_char_select:
		ui.render("", "", [], "", "")
		ui.render_adv_tooltip("", null)
		ui.render_stats("", [], Rect2())
		ui.set_main_visible(false)
		ui.set_marks(cs_marks)
		return

	var help := "[b][color=%s]DUNGEONBOUND OVERLAY[/color][/b]  [color=%s]F8 hide · Shift+F8 export[/color]" % [GOLD, DIM]
	if not snap["ok"]:
		ui.render(help, "[color=%s]Game data not found: %s[/color]" % [BAD, ", ".join(PackedStringArray(snap["notes"]))], [], "", "")
		ui.render_adv_tooltip("", null)
		ui.set_marks([])
		return
	if not snap["in_run"]:
		ui.render(help, "[color=%s]Start a run to see recommendations.[/color]" % DIM, [], "", "")
		ui.render_adv_tooltip("", null)
		ui.render_stats("", [], Rect2())
		ui.set_marks([])
		ui.set_main_visible(false)
		if settings_ui.is_open():
			settings_ui.render_advanced_table([])
		return

	var ctx := _score_ctx(root, snap)
	var equipped := _equipped_scores(snap, ctx)
	var total := 0.0
	for e in equipped:
		total += e["score"]
	_ensure_pool(root, snap, ctx)
	for e in equipped:
		e["keep"] = staying(e)

	var body: Array = []
	var path_advice := {}
	if _rec("rec_path"):
		var ratio := _prefight if _prefight_player == snap["player"] else 0.0
		path_advice = _path_advisor.advise(root, snap, _gold(root), ratio)
		if not path_advice.is_empty():
			body.append(path_advice["summary"])
	if SHOW_STATS:
		_stats(body, snap, snap["player"])
	if _rec("weakest"):
		_weakest(body, equipped, snap)

	# Shop: rank everything, show top 3 as rows and highlight the ones worth buying.
	var shop_rows: Array = []
	var marks: Array = []
	# Only what you can afford, unless Alt is held.
	var shop_items: Array = snap["shop"] if _rec("shop") else []
	if _on("afford_only") and not _alt:
		var gold := _gold(root)
		shop_items = shop_items.filter(func(e): return not S.is_num(e.get("price")) or int(e["price"]) <= gold)
	var ranked := _rank(shop_items, equipped, ctx)
	if not ranked.is_empty():
		body.append("")
		body.append("[b]SHOP – best buys[/b]")
		for i in mini(3, ranked.size()):
			var c: Dictionary = ranked[i]
			shop_rows.append(_row(c, i))
			var add_v: float = float(c.get("add", 0.0)) if c.get("can_add", false) else 0.0
			if c.get("card") == null:
				marks.append({"card": null, "color": RANK_COLOR[i], "text": ""})  # keeps row/mark indexes aligned
			elif c["delta"] > 0.5:
				marks.append({"card": c["card"], "color": RANK_COLOR[i], "text": "#%d  %+.0f" % [i + 1, c["delta"]]})
			elif add_v > 0.5:
				marks.append({"card": c["card"], "color": RANK_COLOR[i], "text": "#%d  add +%.0f" % [i + 1, add_v]})
			else:
				# Not worth buying: no outline, but pointing at its row still links to the card.
				marks.append({"card": c["card"], "color": RANK_COLOR[i], "text": "#%d  %+.0f" % [i + 1, c["delta"]], "hover_only": true})
	# Loot "Pick one": value each option, highlight the best.
	var loot := S.loot_open(root, snap["char_id"])
	var picks: Array = S.pick_options(root) if loot and _rec("loot") else []
	if not picks.is_empty():
		_pick_section(body, marks, picks, equipped, ctx)

	# Gambler's forge: show each section's share above the bar.
	var odds: Dictionary = S.gamble_odds(root) if _on("gamble") else {}
	if not odds.is_empty() and odds["meter"] is Control and odds["meter"].is_visible_in_tree():
		var mr: Rect2 = odds["meter"].get_global_transform_with_canvas() * Rect2(Vector2.ZERO, odds["meter"].size)
		for sec in odds["sections"]:
			# Centred inside each section of the bar, plain text with an outline.
			marks.append({"pos": Vector2(mr.position.x + sec[2] * mr.size.x, mr.get_center().y + 11.0),
				"text": "%.0f%%" % (sec[1] * 100.0), "color": Color("#ffffff"), "card": null, "plain": true})

	# Wheel of fortune: real odds next to the wheel. Test-spinning is costly, so only
	# when the wheel opens and after each spin – never on a timer.
	if not _on("wheel"):
		_wheel_node = null
	elif _game_t - _wheel_t > 1.0:
		_wheel_t = _game_t
		_wheel_node = S.find_script(root, "wheel_encounter.gd")
	if _wheel_node != null and not is_instance_valid(_wheel_node):
		_wheel_node = null
	if _wheel_node == null:
		_wheel_cache = {}
		_wheel_key = ""
	elif _wheel_node is CanvasItem and _wheel_node.is_visible_in_tree() and not S.p(_wheel_node, "_spinning", false):
		var key := "%d/%s/%s" % [_wheel_node.get_instance_id(), str(S.p(_wheel_node, "_won", -1)), str(S.p(_wheel_node, "_paid", 0))]
		if key != _wheel_key:
			_wheel_key = key
			var keep_rect = _wheel_cache.get("rect") if _wheel_cache.get("node") == _wheel_node else null
			_wheel_cache = S.wheel_odds(root, 1000, _wheel_node)
			if keep_rect != null and not _wheel_cache.is_empty():
				_wheel_cache["rect"] = keep_rect
	if not _wheel_cache.is_empty() and _wheel_cache["wheel"] is Control and _wheel_cache["wheel"].is_visible_in_tree():
		# The wheel wobbles like a card on hover: take its spot once per wheel and keep it.
		if not _wheel_cache.has("rect"):
			_wheel_cache["rect"] = _wheel_cache["wheel"].get_global_transform_with_canvas() * Rect2(Vector2.ZERO, _wheel_cache["wheel"].size)
		var wr: Rect2 = _wheel_cache["rect"]
		var x := wr.end.x + 30.0
		var y := wr.position.y + 24.0
		marks.append({"pos": Vector2(x, y), "text": "Wheel odds", "color": Color(GOLD), "card": null, "plain": true, "left": true})
		for o in _wheel_cache["odds"]:
			y += 26.0
			marks.append({"pos": Vector2(x, y), "text": str(o[0]),
				"color": Color("#d8d8d8"), "card": null, "plain": true, "left": true})
			marks.append({"pos": Vector2(x + 175.0, y), "text": "%.1f%%" % (o[1] * 100.0),
				"color": Color("#ffffff"), "card": null, "plain": true, "left": true})

	# Fusion forge: which two items to put in, then which variant to take.
	var fuse: Dictionary = S.fuse_info(root) if _rec("fusion") else {}
	if not fuse.is_empty():
		_fuse_marks(fuse, marks, equipped, ctx)

	# Affinity forge: which item to give a level + type, and which type to swap.
	var att: Dictionary = S.attune_info(root) if _rec("attune") else {}
	if not att.is_empty():
		_attune_marks(att, marks, equipped, ctx)

	# Mega forge: which items fit together on the anvil, and what to put in.
	var mega: Dictionary = S.mega_info(root) if _rec("mega") else {}
	if not mega.is_empty():
		_mega_marks(mega, marks, equipped, ctx)

	# Upgrade altar: which item gains most from +1 level.
	var alt: Dictionary = S.altar_info(root) if _rec("altar") else {}
	if not alt.is_empty():
		_altar_marks(alt, marks, equipped, ctx)

	# Dismantling bench: which item to grind for permanent stats.
	var dis: Dictionary = S.dismantle_info(root) if _rec("dismantle") else {}
	if not dis.is_empty():
		_dismantle_marks(dis, marks, equipped, ctx)

	# Runic pedestal: where to drop the 2x2 rune so the best item gets it.
	var rune: Dictionary = S.rune_info(root, _char) if _rec("rune") else {}
	if not rune.is_empty():
		_rune_marks(rune, marks, ctx)

	# Cursed shrine: what the bargain is worth on each item, and where to put it.
	var curse: Dictionary = S.curse_info(root) if _rec("curse") else {}
	if not curse.is_empty():
		_curse_marks(curse, marks, equipped, ctx)

	# Sanctifying altar: what the blessing is worth, and which item to offer.
	var sanct: Dictionary = S.sanctify_info(root) if _rec("sanctify") else {}
	if not sanct.is_empty() and sanct["box"] is Control and sanct["box"].is_visible_in_tree():
		var fv := Score.field_value(sanct["field"], sanct["amount"], ctx, weights)
		var keeper = null
		for e in equipped:
			if keeper == null or e.get("keep", 0.0) > keeper.get("keep", 0.0):
				keeper = e
		var bless_v: float = fv[1] if not fv[0].is_empty() else 0.0
		var txt := "Blessing ≈ +%.0f" % fv[1] if not fv[0].is_empty() else "Blessing: %s (not scored)" % sanct["field"]
		if keeper != null:
			txt += "  ·  offer the one you'll keep longest: %s%s" % [str(S.p(keeper["item"], "display_name", "?")), _keep_text(keeper)]
		# Blessing a cursed item lifts its curse instead: suggest that when it's worth more.
		var worst = null
		var worst_u := {}
		for e in equipped:
			var u := Score.uncurse_value(e["item"], ctx, weights)
			if not u["lines"].is_empty() or not u["unscored"].is_empty():
				if worst == null or u["value"] > worst_u["value"]:
					worst = e
					worst_u = u
		var targets: Array = []
		if keeper != null:
			var kc := S.item_controls(root, [keeper["item"]])
			if kc.has(keeper["item"]):
				targets = [kc[keeper["item"]]]
		var sub := ""
		if worst != null:
			var what := ", ".join(PackedStringArray(worst_u["lines"] + worst_u["unscored"]))
			var nm := str(S.p(worst["item"], "display_name", "?"))
			if worst_u["value"] >= bless_v or worst_u["lines"].is_empty():
				sub = txt
				txt = "Uncurse first: offer %s ≈ +%.0f  (removes %s)" % [nm, worst_u["value"], what]
				var wc := S.item_controls(root, [worst["item"]])
				targets = [wc[worst["item"]]] if wc.has(worst["item"]) else []
				sub = "instead of: " + sub
			else:
				sub = "or uncurse %s ≈ +%.0f (removes %s)" % [nm, worst_u["value"], what]
		var br: Rect2 = sanct["box"].get_global_transform_with_canvas() * Rect2(Vector2.ZERO, sanct["box"].size)
		marks.append({"pos": Vector2(br.get_center().x, br.position.y - (40.0 if sub != "" else 6.0)), "text": txt,
			"color": Color(GOLD), "card": null, "plain": true, "targets": targets})
		if sub != "" and not _compact():
			marks.append({"pos": Vector2(br.get_center().x, br.position.y - 8.0), "text": sub,
				"color": Color("#b0b0b0"), "card": null, "plain": true})

	# Hide the outlines while a game tooltip is open (they'd draw over it).
	var hover_marks: Array = []
	if S.is_gem(snap["hovered"]) and _rec("gems"):
		_gem_board_marks(hover_marks, equipped, snap["hovered"], ctx)
	# Build badges come after the shop rank marks: marks[0..shop_rows.size()-1] stay linked to the rows.
	if _build_on():
		marks.append_array(_build_badges(root, snap, loot, picks, snap["equipped"] + inv_items(root, equipped)))
	if _on("score_badges"):
		var badges := _score_badges(root, snap, equipped, ctx, inv_items(root, equipped))
		marks.append_array(badges)
		hover_marks.append_array(badges)
	var visible_marks := hover_marks if snap["hovered"] != null else marks
	if not path_advice.is_empty():
		visible_marks.append_array(path_advice["marks"])
	ui.set_marks(visible_marks)
	ui.set_tag_links(_tag_links(root, snap["hovered"], equipped) if _rec("hover") else [])

	var tail: Array = []
	var drops := _rank(_drops.map(func(it): return {"item": it}), equipped, ctx) if loot and _rec("loot") else []
	if not drops.is_empty():
		tail.append("[b]RECENT DROPS[/b]")
		for i in mini(4, drops.size()):
			tail.append(_row(drops[i], -1))

	var screen_open: bool = not snap["shop"].is_empty() or loot or not path_advice.is_empty()
	var has_recs: bool = not body.is_empty() or not ranked.is_empty() or not picks.is_empty() or not drops.is_empty()
	ui.set_main_visible(screen_open and has_recs)
	if not _compact() and (not ranked.is_empty() or not drops.is_empty()):
		var sp := sweep_period()
		tail.append("[color=%s]sweep %s[/color]" % [DIM, ("%.1fs (measured)" % sp) if sp > 0.0 else "not measured yet"])

	ui.render(help, "\n".join(PackedStringArray(body)), shop_rows, "\n".join(PackedStringArray(tail)),
		_hover_text(snap, equipped, ctx, total) if _rec("hover") else (_score_text(snap, equipped, ctx) if _on("scores") else ""))
	if _on("adv_tooltip") and snap["hovered"] != null and S.is_gear(snap["hovered"]):
		ui.render_adv_tooltip(_adv_tooltip_text(root, snap, equipped, ctx), S.hovered_control(root), S.item_compare_rect(root))
	else:
		ui.render_adv_tooltip("", null)
	if settings_ui.is_advanced_open():
		settings_ui.render_advanced_table(_advanced_table_rows(root, snap, equipped))
	_scaling_panel(root, snap, loot, picks, equipped, ctx)
	_stats_list(root, snap)


## Each "Pick one" option valued by its items' upgrades (Score.compare), best first.
func _pick_ranking(picks: Array, equipped: Array, ctx: Dictionary) -> Array:
	var opts: Array = []
	for i in picks.size():
		var ranked := _rank(picks[i]["items"].map(func(it): return {"item": it}), equipped, ctx)
		var total := 0.0
		for c in ranked:
			total += maxf(c["delta"], 0.0)
		opts.append({"i": i, "panel": picks[i]["panel"], "items": picks[i]["items"], "value": total, "rows": ranked})
	var by_value := opts.duplicate()
	by_value.sort_custom(func(a, b): return a["value"] > b["value"] or (a["value"] == b["value"] and a["i"] < b["i"]))
	return by_value


func _score_ctx(root: Node, snap: Dictionary) -> Dictionary:
	return {"player": snap["player"], "sweep_period": sweep_period(), "weapon_slots": snap["weapon_slots"],
		"equipped_items": snap["equipped"], "perm_mult": _perm_mult(root), "gold": _gold(root), "kills": _kills(root)}


func _equipped_scores(snap: Dictionary, ctx: Dictionary) -> Array:
	var equipped: Array = []
	for it in snap["equipped"]:
		equipped.append(Score.analyze(it, ctx, weights))
	return equipped


func _pick_section(body: Array, marks: Array, picks: Array, equipped: Array, ctx: Dictionary) -> void:
	var by_value := _pick_ranking(picks, equipped, ctx)
	var best: Dictionary = by_value[0]
	var opts := by_value.duplicate()
	opts.sort_custom(func(a, b): return a["i"] < b["i"])
	var names := ["Left", "Right"] if opts.size() == 2 else []
	body.append("")
	body.append("[b]PICK ONE[/b]")
	for o in opts:
		var side: String = names[o["i"]] if o["i"] < names.size() else "Option %d" % (o["i"] + 1)
		var is_best: bool = o["i"] == best["i"] and o["value"] > 0.5
		var first: Dictionary = o["rows"][0]
		var line := "%s [b]%s[/b]: %s %s" % [
			"▶" if is_best else "  ", side, _name(first["a"]["item"]),
			("[color=%s]+%.0f[/color]" % [GOOD, o["value"]]) if o["value"] > 0.5 else "[color=%s]no upgrade[/color]" % DIM]
		if o["rows"].size() > 1:
			line += " [color=%s](+%d more)[/color]" % [DIM, o["rows"].size() - 1]
		body.append(line)
		marks.append({"card": o["panel"], "color": RANK_COLOR[0] if is_best else Color(0.6, 0.6, 0.6),
			"text": ("BEST  +%.0f" % o["value"]) if is_best else ("%+.0f" % o["value"])})
	if best["value"] <= 0.5:
		body.append("[color=%s]Neither option improves your gear – consider SKIP for gold.[/color]" % DIM)


func _fuse_marks(fuse: Dictionary, marks: Array, equipped: Array, ctx: Dictionary) -> void:
	var node = fuse["node"]
	var parents: Array = fuse["parents"] if typeof(fuse["parents"]) == TYPE_ARRAY else []
	# Both slots filled: score the two real variants the game would make.
	if fuse["a"] != "" and fuse["b"] != "" and node.has_method("variant_preview") and parents.size() == 2:
		var lost := 0.0  # value of the equipped parents that disappear
		for e in equipped:
			if parents.has(e["item"]):
				lost += e["score"]
		var row = fuse["variant_row"]
		var chips: Array = []
		if row is Control:
			for c in row.get_children():
				if c is Control and c.is_visible_in_tree():
					chips.append(c)
		var res: Array = []
		var variants: Array = []
		for flipped in [false, true]:
			var v = node.call("variant_preview", flipped)
			if S.is_item(v):
				res.append(Score.analyze(v, ctx, weights)["score"] - lost)
				variants.append(v)
		var losses: Array = []
		if variants.size() == 2:
			losses.append(Score.fusion_losses(parents, variants[0], variants[1], ctx.get("player")))
			losses.append(Score.fusion_losses(parents, variants[1], variants[0], ctx.get("player")))
		# To the right of the variant buttons: what each variant gives up.
		if losses.size() == 2 and row is Control:
			var rr: Rect2 = row.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, row.size)
			var x := rr.end.x + 24.0
			var y := rr.position.y + 4.0
			for i in 2:
				var head := "Variant %d loses:" % (i + 1)
				var lines: Array = losses[i] if not losses[i].is_empty() else ["nothing"]
				marks.append({"pos": Vector2(x, y), "text": head, "color": Color(GOLD), "card": null, "plain": true, "left": true})
				y += 24.0
				for l in lines.slice(0, 6):
					marks.append({"pos": Vector2(x + 10.0, y), "text": "· " + str(l), "color": Color("#ff9a9a") if l != "nothing" else Color("#7cfc8a"),
						"card": null, "plain": true, "left": true})
					y += 22.0
				y += 10.0
		if res.size() == 2 and chips.size() >= 2:
			var best := 0 if res[0] >= res[1] else 1
			for i in 2:
				marks.append({"card": chips[i], "color": RANK_COLOR[0] if i == best else Color(0.6, 0.6, 0.6),
					"text": ("BEST  %+.0f" % res[i]) if i == best else ("%+.0f" % res[i])})
		return
	# Slots not filled yet: suggest a pair (estimate: result ~ both items combined).
	var panel = fuse["slots_panel"]
	if not (panel is Control) or not panel.is_visible_in_tree():
		return
	var bag: Array = []
	# The forge knows whose inventory it uses; otherwise use the run character's.
	var inv = S.p(fuse["node"], "_holder_inv")
	if inv == null:
		inv = S.inventory_of(get_tree().root, _char)
	# Copies you keep to merge (same item equipped, or twice in the bag) aren't fusion fodder.
	var raw: Array = S.bag_items(get_tree().root, equipped.map(func(e): return e["item"]), inv)
	var eq_ids: Array = equipped.map(func(e): return _merge_id(e["item"]))
	var bag_ids: Array = raw.map(func(it): return _merge_id(it))
	var kept: Array = []
	for i in raw.size():
		var id: String = bag_ids[i]
		if id != "" and (eq_ids.has(id) or bag_ids.count(id) > 1):
			var nm := str(S.p(raw[i], "display_name", "?"))
			if not kept.has(nm):
				kept.append(nm)
			continue
		bag.append(Score.analyze(raw[i], ctx, weights))
	bag.sort_custom(func(a, b): return a["score"] > b["score"])
	var weakest = null
	for e in equipped:
		if weakest == null or e["score"] < weakest["score"]:
			weakest = e
	# Every sensible suggestion, best first. Normally the best is shown; holding Alt shows
	# the runner-up instead.
	var opts: Array = []  # {value, text, named}
	var top := mini(bag.size(), 4)
	for i in top:
		for j in range(i + 1, top):
			if weakest == null:
				continue
			opts.append({"value": bag[i]["score"] + bag[j]["score"] - weakest["score"],
				"named": [bag[i]["item"], bag[j]["item"]],
				"text": "Try: %s + %s, then swap out %s  (≈ %+.0f)" % [
					S.p(bag[i]["item"], "display_name", "?"), S.p(bag[j]["item"], "display_name", "?"),
					S.p(weakest["item"], "display_name", "?"), bag[i]["score"] + bag[j]["score"] - weakest["score"]]})
	for i in top:
		var host = null  # equipped item to fuse the bag item into: same slot if possible
		for e in equipped:
			if S.p(e["item"], "slot", -1) == S.p(bag[i]["item"], "slot", -2):
				host = e
				break
		if host == null:
			host = weakest
		if host != null:
			opts.append({"value": bag[i]["score"], "named": [bag[i]["item"], host["item"]],
				"text": "Try: %s + your %s  (≈ %+.0f)" % [S.p(bag[i]["item"], "display_name", "?"),
					S.p(host["item"], "display_name", "?"), bag[i]["score"]]})
	opts.sort_custom(func(x, y): return x["value"] > y["value"])
	# Fusing two equipped items mostly frees space: offer the weakest pairs, so if
	# something is lost in the fusion, little is at stake. Always after the bag options.
	var weak := equipped.duplicate()
	weak.sort_custom(func(x, y): return x["score"] < y["score"])
	var wpairs := [[0, 1], [0, 2], [1, 2]]
	for pr in wpairs:
		if weak.size() > pr[1]:
			var x = weak[pr[0]]
			var y = weak[pr[1]]
			opts.append({"value": -(x["score"] + y["score"]), "named": [x["item"], y["item"]],
				"text": "To free space: fuse %s + %s  (weak pair, ≈ %.0f at stake)" % [
					S.p(x["item"], "display_name", "?"), S.p(y["item"], "display_name", "?"), x["score"] + y["score"]]})
	var pick := 1 if _alt else 0
	var txt := ""
	var named: Array = []  # the items the suggestion names (outlined when you point at it)
	if pick < opts.size():
		txt = ("Alternative – " if _alt else "") + str(opts[pick]["text"])
		named = opts[pick]["named"]
	elif _alt:
		txt = "No other suggestion"
	if txt != "":
		var r: Rect2 = panel.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, panel.size)
		var ctrls := S.item_controls(get_tree().root, named) if not named.is_empty() else {}
		var targets: Array = []
		for it in named:
			if ctrls.has(it):
				targets.append(ctrls[it])
		marks.append({"pos": Vector2(r.get_center().x, r.position.y - 40.0), "text": txt, "color": Color(GOLD), "card": null,
			"plain": true, "targets": targets})
		var sub := "" if _compact() else "estimate – exact numbers appear once both slots are filled"
		if not kept.is_empty():
			sub += ("  ·  " if sub != "" else "") + "kept for merging: " + ", ".join(PackedStringArray(kept))
		if sub != "":
			marks.append({"pos": Vector2(r.get_center().x, r.position.y - 8.0), "text": sub,
				"color": Color("#b0b0b0"), "card": null, "plain": true})


## Which items merge together: same base item (falls back to the name).
func _merge_id(it) -> String:
	return str(S.base_id(it))


## How much a tag matters to you: your affinity types count most, then tags that
## other equipped items' bonuses ask for (per-tag / adjacency).
func _tag_worth(tag: String, equipped: Array, aff: Array) -> float:
	var v := 0.0
	if aff.has(tag):
		v += 10.0
	for e in equipped:
		for f in ["per_tag_tag", "adjacent_tag", "adjacent_also_tag"]:
			if S.name_of(S.p(e["item"], f, "")).to_lower() == tag:
				v += 1.0
	return v


func _attune_marks(att: Dictionary, marks: Array, equipped: Array, ctx: Dictionary) -> void:
	var pl = ctx.get("player")
	var aff: Array = []
	var at = S.p(pl, "tag_affinity_tags", [])
	if typeof(at) == TYPE_ARRAY:
		for t in at:
			aff.append(S.name_of(t).to_lower())
	var types: Array = []
	if typeof(att["types"]) == TYPE_ARRAY:
		for t in att["types"]:
			types.append(S.name_of(t).to_lower())
	if aff.is_empty():
		aff = types
	var aff_pct := float(S.p(pl, "tag_affinity", 0.15))
	if aff_pct <= 0.0 or aff_pct > 2.0:
		aff_pct = 0.15

	# Item placed: recommend which type to swap out and which to take.
	if att["staged"]:
		var froms := S.chips_in(att["from_row"])
		var tos := S.chips_in(att["to_row"])
		var worst = null
		for c in froms:
			var wv := _tag_worth(c[1], equipped, aff)
			if worst == null or wv < worst[1]:
				worst = [c[0], wv]
		var best = null
		for c in tos:
			var bv := _tag_worth(c[1], equipped, aff)
			if best == null or bv > best[1]:
				best = [c[0], bv]
		if worst != null and froms.size() > 1:
			marks.append({"card": worst[0], "color": Color(GOLD), "text": "swap out"})
		if best != null and tos.size() > 1:
			marks.append({"card": best[0], "color": Color(GOLD), "text": "take"})
		return

	# Nothing placed yet: rate each equipped item (level +1, plus affinity if it gains your type).
	var root := get_tree().root
	var ctrls := S.item_controls(root, equipped.map(func(e): return e["item"]))
	var best_e = null
	var gains := {}
	for e in equipped:
		var it = e["item"]
		var nxt = S.leveled(root, it, int(S.p(it, "level", 1)) + 1)
		var after: float = Score.analyze(nxt, ctx, weights)["score"] if nxt != null else e["score"]
		var lvl_gain: float = after - e["score"]
		var has_type := false
		for t in S.item_tags(it):
			if aff.has(t):
				has_type = true
		var type_gain: float = 0.0 if has_type else maxf(after, 0.0) * aff_pct
		var g := lvl_gain + type_gain
		gains[it] = [g, lvl_gain, type_gain]
		if best_e == null or g > gains[best_e["item"]][0]:
			best_e = e
	for e in equipped:
		var c = ctrls.get(e["item"])
		if c == null:
			continue
		var r: Rect2 = c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)
		var g: Array = gains[e["item"]]
		marks.append({"pos": r.get_center() + Vector2(0, 10), "text": "%+.0f" % g[0],
			"color": Color(GOLD) if e == best_e else Color("#ffffff"), "card": null, "plain": true})
	if best_e != null and att["box"] is Control:
		var br: Rect2 = att["box"].get_global_transform_with_canvas() * Rect2(Vector2.ZERO, att["box"].size)
		var g: Array = gains[best_e["item"]]
		marks.append({"pos": Vector2(br.get_center().x, br.position.y - 6.0),
			"text": "Best: %s  (%+.0f: level %+.0f, type %+.0f)" % [S.p(best_e["item"], "display_name", "?"), g[0], g[1], g[2]],
			"color": Color(GOLD), "card": null, "plain": true,
			"targets": [ctrls[best_e["item"]]] if ctrls.has(best_e["item"]) else []})


## Mega forge: 2–4 items join into the biggest one, keeping all stats and effects.
## Host = your biggest item. Then add bag items first (their whole value is gained),
## then equipped items (merging them frees board space), as long as everything fits.
func _mega_marks(mega: Dictionary, marks: Array, equipped: Array, ctx: Dictionary) -> void:
	var root := get_tree().root
	var w: int = mega["w"]
	var h: int = mega["h"]
	if _mega_key != str(mega["node"].get_instance_id()) + str(equipped.size()):
		_mega_key = str(mega["node"].get_instance_id()) + str(equipped.size())
		_mega_cache = _mega_plan(root, w, h, equipped, ctx, mega["stage"])
	var plan: Dictionary = _mega_cache
	if plan.is_empty():
		return
	var all_items: Array = plan["fits"].keys()
	var ctrls := S.item_controls(root, all_items)
	for it in all_items:
		var c = ctrls.get(it)
		if c == null:
			continue
		var r: Rect2 = c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)
		var txt := ""
		var col := Color("#ffffff")
		if it == plan["host"]:
			txt = "HOST"
			col = Color(GOLD)
		elif plan["chosen"].has(it):
			txt = "IN"
			col = Color(GOLD)
		elif plan["fits"][it]:
			txt = "fits"
			col = Color("#7cfc8a")
		else:
			txt = "won't fit"
			col = Color("#8a8a8a")
		marks.append({"pos": r.get_center() + Vector2(0, 10), "text": txt, "color": col, "card": null, "plain": true})
	var st = mega["stage"]
	if st is Control:
		var sr: Rect2 = st.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, st.size)
		var names := PackedStringArray()
		for it in [plan["host"]] + plan["chosen"]:
			names.append(str(S.p(it, "display_name", "?")))
		var targets: Array = []
		for it in [plan["host"]] + plan["chosen"]:
			if ctrls.has(it):
				targets.append(ctrls[it])
		var txt2 := "Best: " + " + ".join(names)
		var extra := PackedStringArray()
		if plan["gain"] > 0.5:
			extra.append("+%.0f from bag items" % plan["gain"])
		if plan["freed"] > 0:
			extra.append("frees %d cells" % plan["freed"])
		if not extra.is_empty():
			txt2 += "  (" + ", ".join(extra) + ")"
		marks.append({"pos": Vector2(sr.get_center().x, sr.position.y - 8.0), "text": txt2, "color": Color(GOLD),
			"card": null, "plain": true, "targets": targets})


func _mega_plan(root: Node, w: int, h: int, equipped: Array, ctx: Dictionary, stage = null) -> Dictionary:
	var eq_items: Array = equipped.map(func(e): return e["item"])
	# Items already sitting on the anvil came from your board: treat them as equipped.
	var on_anvil: Array = []
	if stage is Node:
		S.items_in(stage, on_anvil)
	for it in on_anvil:
		if S.is_gear(it) and not eq_items.has(it):
			eq_items.append(it)
	var bag: Array = []
	for it in S.bag_items(root, eq_items, S.inventory_of(root, _char)):
		if not on_anvil.has(it):
			bag.append(it)
	var shapes := {}
	for it in eq_items + bag:
		shapes[it] = S.item_cells(root, it)
	if shapes.is_empty():
		return {}
	# Host: the biggest item that fits on the anvil at all (the result takes its shape).
	var host = null
	for it in eq_items + bag:
		if S.can_pack([shapes[it]], w, h) and (host == null or shapes[it].size() > shapes[host].size()):
			host = it
	if host == null:
		return {}
	var fits := {}
	for it in shapes:
		fits[it] = it == host or S.can_pack([shapes[host], shapes[it]], w, h)
	# Fill: equipped items first, biggest first (frees the most board space; their stats
	# and effects are kept), then bag items by value (their whole value is gained).
	var eq_sorted: Array = eq_items.duplicate()
	eq_sorted.sort_custom(func(a, b): return shapes[a].size() > shapes[b].size())
	var bag_sorted: Array = bag.duplicate()
	bag_sorted.sort_custom(func(a, b): return Score.analyze(a, ctx, weights)["score"] > Score.analyze(b, ctx, weights)["score"])
	var chosen: Array = []
	var gain := 0.0
	var freed := 0
	for it in eq_sorted + bag_sorted:
		if chosen.size() >= 3 or it == host or not fits[it]:
			continue
		var test: Array = [shapes[host]]
		for c in chosen:
			test.append(shapes[c])
		test.append(shapes[it])
		if S.can_pack(test, w, h):
			chosen.append(it)
			if bag.has(it):
				gain += float(Score.analyze(it, ctx, weights)["score"])
			else:
				freed += shapes[it].size()
	return {"host": host, "chosen": chosen, "fits": fits, "gain": gain, "freed": freed}


## Upgrade altar: +1 level, previewed with the game's own leveled item data.
func _altar_marks(alt: Dictionary, marks: Array, equipped: Array, ctx: Dictionary) -> void:
	var root := get_tree().root
	var ctrls := S.item_controls(root, equipped.map(func(e): return e["item"]))
	var best = null
	var info := {}
	for e in equipped:
		var it = e["item"]
		var lvl := int(S.p(it, "level", 1))
		var nxt = S.leveled(root, it, lvl + 1)
		if nxt == null:
			continue
		var an := Score.analyze(nxt, ctx, weights)
		var gain: float = an["score"] - e["score"]
		info[it] = {"gain": gain, "lvl": lvl, "parts": Score.diff_parts(an, e, weights)}
		if best == null or gain > info[best["item"]]["gain"]:
			best = e
	for e in equipped:
		var c = ctrls.get(e["item"])
		if c == null or not info.has(e["item"]):
			continue
		var r: Rect2 = c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)
		marks.append({"pos": r.get_center() + Vector2(0, 10), "text": "%+.0f" % info[e["item"]]["gain"],
			"color": Color(GOLD) if e == best else Color("#ffffff"), "card": null, "plain": true})
	if best != null and alt["box"] is Control:
		var bi: Dictionary = info[best["item"]]
		var br: Rect2 = alt["box"].get_global_transform_with_canvas() * Rect2(Vector2.ZERO, alt["box"].size)
		var reasons := PackedStringArray()
		for part in bi["parts"].slice(0, 4):
			reasons.append(Score.fmt(part[0], part[1]))
		var targets: Array = [ctrls.get(best["item"])] if ctrls.has(best["item"]) else []
		marks.append({"pos": Vector2(br.get_center().x, br.position.y - 40.0),
			"text": "Best: %s  L%d → L%d  (%+.0f)" % [S.p(best["item"], "display_name", "?"), bi["lvl"], bi["lvl"] + 1, bi["gain"]],
			"color": Color(GOLD), "card": null, "plain": true, "targets": targets})
		if not reasons.is_empty() and not _compact():
			marks.append({"pos": Vector2(br.get_center().x, br.position.y - 8.0), "text": ", ".join(reasons),
				"color": Color("#b0b0b0"), "card": null, "plain": true})


## Cursed shrine: the boon and the curse both land on the item you feed it. The boon
## fires each time that item triggers (every strike for weapons), so frequent triggers win.
func _curse_marks(curse: Dictionary, marks: Array, equipped: Array, ctx: Dictionary) -> void:
	var root := get_tree().root
	var ctrls := S.item_controls(root, equipped.map(func(e): return e["item"]))
	var best = null
	var info := {}
	for e in equipped:
		var cv := Score.curse_value(curse["offer"], e["item"], ctx, weights)
		info[e["item"]] = cv
		if best == null or cv["total"] > info[best["item"]]["total"]:
			best = e
	for e in equipped:
		var c = ctrls.get(e["item"])
		if c == null:
			continue
		var r: Rect2 = c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)
		var v: float = info[e["item"]]["total"]
		var col := Color(GOLD) if e == best and v > 0.5 else (Color("#ffffff") if v > 0.5 else Color("#ff9a9a"))
		marks.append({"pos": r.get_center() + Vector2(0, 10), "text": "%+.0f" % v, "color": col, "card": null, "plain": true})
	if best == null or not (curse["box"] is Control):
		return
	var bi: Dictionary = info[best["item"]]
	var br: Rect2 = curse["box"].get_global_transform_with_canvas() * Rect2(Vector2.ZERO, curse["box"].size)
	var txt := ""
	var targets: Array = []
	if bi["total"] > 0.5:
		txt = "Bargain ≈ %+.0f on %s" % [bi["total"], S.p(best["item"], "display_name", "?")]
		if ctrls.has(best["item"]):
			targets = [ctrls[best["item"]]]
	else:
		txt = "Not worth it  (best ≈ %+.0f)" % bi["total"]
	marks.append({"pos": Vector2(br.get_center().x, br.position.y - 40.0), "text": txt,
		"color": Color(GOLD) if bi["total"] > 0.5 else Color(BAD), "card": null, "plain": true, "targets": targets})
	if _compact():
		return
	var sub := "boon %+.0f (≈%.0f triggers/fight) · curse %+.0f%s" % [bi["boon"], bi["triggers"], bi["bane"],
		"  · partly guessed" if bi["rough"] else ""]
	marks.append({"pos": Vector2(br.get_center().x, br.position.y - 8.0), "text": sub,
		"color": Color("#b0b0b0"), "card": null, "plain": true})


## Runic pedestal: the 2x2 rune goes to the item covering most of it. Its power fires
## when that item triggers ("inflicts +2 Stun when it triggers") and it levels the item
## up, so: frequent triggers + a good level-up win.
func _rune_marks(rune: Dictionary, marks: Array, ctx: Dictionary) -> void:
	var root := get_tree().root
	var text: String = rune["text"]
	var rx := RegEx.new()
	rx.compile("(?i)inflicts\\s*\\+?([0-9]+)\\s+([a-z]+)")
	var m := rx.search(text)
	var levels := text.to_lower().find("level") >= 0
	var vals := {}   # item -> {value, trig, lvl}
	for c in rune["cells"]:
		var it = rune["cells"][c]
		if vals.has(it):
			continue
		var trig := Score.trigger_count(it, ctx, weights)
		var rv := 0.0
		if m != null:
			var key := "st_" + m.get_string(2).to_lower()
			rv = trig * float(m.get_string(1)) * float(weights.get(key, weights["fx_generic"]))
		else:
			rv = trig * float(weights["fx_generic"])
		var lv := 0.0
		if levels:
			var nxt = S.leveled(root, it, int(S.p(it, "level", 1)) + 1)
			if nxt != null:
				lv = Score.analyze(nxt, ctx, weights)["score"] - Score.analyze(it, ctx, weights)["score"]
		vals[it] = {"value": rv + lv, "trig": trig, "lvl": lv}
	var gs: Vector2i = rune["size"]
	var max_row := 0
	for c in rune["cells"]:
		max_row = maxi(max_row, c.y)
	var best_v := -INF
	var best_o := Vector2i(-1, -1)
	var best_it = null
	for oy in range(0, mini(gs.y - 1, max_row + 1)):
		for ox in range(0, gs.x - 1):
			var counts := {}
			for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
				var it = rune["cells"].get(Vector2i(ox, oy) + d)
				if it != null:
					counts[it] = counts.get(it, 0) + 1
			var win = null
			var top := 0
			var tie := false
			for it in counts:
				if counts[it] > top:
					top = counts[it]
					win = it
					tie = false
				elif counts[it] == top:
					tie = true
			if win == null or tie:
				continue  # empty or a tie: unclear who gets it
			var v: float = vals[win]["value"] + 0.01 * top  # prefer covering the item fully
			if v > best_v:
				best_v = v
				best_o = Vector2i(ox, oy)
				best_it = win
	if best_it == null:
		return
	var g: Control = rune["grid"]
	var cell: float = rune["cell"]
	var r: Rect2 = g.get_global_transform_with_canvas() * Rect2(Vector2(best_o) * cell, Vector2(2, 2) * cell)
	marks.append({"card": r, "color": Color("#4fe3ff"), "fill": Color(0.31, 0.89, 1.0, 0.35), "text": "RUNE HERE"})
	var bv: Dictionary = vals[best_it]
	var gr: Rect2 = g.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, g.size)
	var txt := "Rune → %s ≈ %+.0f" % [S.p(best_it, "display_name", "?"), bv["value"]]
	var sub := "≈%.0f triggers/fight" % bv["trig"]
	if levels:
		sub += " · level up %+.0f" % bv["lvl"]
	if m == null:
		sub += " · rune effect not scored, ranked by triggers"
	var rc := S.item_controls(root, [best_it])
	marks.append({"pos": Vector2(gr.get_center().x, gr.end.y + 34.0), "text": txt, "color": Color(GOLD), "card": null, "plain": true,
		"targets": [rc[best_it]] if rc.has(best_it) else []})
	if not _compact():
		marks.append({"pos": Vector2(gr.get_center().x, gr.end.y + 64.0), "text": sub, "color": Color("#b0b0b0"), "card": null, "plain": true})


const DISMANTLE_RATE := 0.6  # the bench keeps ~60% of an item's "When Equipped" stats (32 Dmg -> 19)


## Dismantling bench: you keep ~60% of the item's plain stats for good, and lose
## its effects. Bag items cost you nothing; equipped ones cost what they give now.
func _dismantle_marks(dis: Dictionary, marks: Array, equipped: Array, ctx: Dictionary) -> void:
	var root := get_tree().root
	var inv = dis["inv"] if dis["inv"] != null else S.inventory_of(root, _char)
	var cands: Array = []
	for e in equipped:
		var keep: float = e["stat_score"] * DISMANTLE_RATE
		cands.append({"item": e["item"], "gain": keep - e["score"], "keep": keep, "equipped": true})
	for it in S.bag_items(root, equipped.map(func(e): return e["item"]), inv):
		var a := Score.analyze(it, ctx, weights)
		var keep: float = a["stat_score"] * DISMANTLE_RATE
		cands.append({"item": it, "gain": keep, "keep": keep, "equipped": false})
	if cands.is_empty():
		return
	var best: Dictionary = cands[0]
	for c in cands:
		if c["gain"] > best["gain"]:
			best = c
	var ctrls := S.item_controls(root, cands.map(func(c): return c["item"]))
	for c in cands:
		var ctl = ctrls.get(c["item"])
		if ctl == null:
			continue
		var r: Rect2 = ctl.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, ctl.size)
		var col := Color(GOLD) if c == best else (Color("#ffffff") if c["gain"] > 0.5 else Color("#8a8a8a"))
		marks.append({"pos": r.get_center() + Vector2(0, 10), "text": "%+.0f" % c["gain"], "color": col, "card": null, "plain": true})
	if dis["box"] is Control:
		var br: Rect2 = dis["box"].get_global_transform_with_canvas() * Rect2(Vector2.ZERO, dis["box"].size)
		var txt: String
		if best["gain"] > 0.5:
			txt = "Best: %s  (keeps ≈ +%.0f in stats%s)" % [S.p(best["item"], "display_name", "?"), best["keep"],
				"" if not best["equipped"] else ", but you lose the item"]
		else:
			txt = "Nothing worth grinding – every item is worth more kept"
		marks.append({"pos": Vector2(br.get_center().x, br.position.y - 6.0), "text": txt, "color": Color(GOLD), "card": null,
			"plain": true, "targets": [ctrls[best["item"]]] if best["gain"] > 0.5 and ctrls.has(best["item"]) else []})


func _update_battle_resolver() -> void:
	if _game_t - _resolver_t <= 2.0:
		return
	var root := get_tree().root
	if _on("auto_battle_start"):
		if is_instance_valid(_resolver) and S.battle_crawl(_resolver) != null:
			return
		_resolver_t = _game_t
		_resolver = null
		for crawl in root.find_children("Crawl2", "Control", true, false):
			if crawl.is_visible_in_tree() and not crawl.is_queued_for_deletion():
				_resolver = S.find_resolver(crawl)
				if _resolver != null:
					break
	elif not is_instance_valid(_resolver):
		_resolver_t = _game_t
		_resolver = S.find_resolver(root)


func _reset_auto_battle() -> void:
	_auto_battle_button = null
	_auto_battle_left = 0.0
	if settings_ui != null:
		settings_ui.render_auto_battle(null, 0.0)


func _tick_auto_battle(real: float) -> void:
	var loader := get_parent()
	# The loader survives F5. Keep the one-shot latch for the current prep phase there.
	var started_for := int(loader.get_meta(AUTO_BATTLE_STARTED, 0))
	var enabled := _on("auto_battle_start")
	if (not enabled and started_for == 0) or not is_instance_valid(_resolver):
		_reset_auto_battle()
		return
	var pending := S.battle_pending(_resolver)
	var phase: int = _resolver.get_instance_id() if pending else 0
	if started_for != 0 and started_for != phase:
		loader.remove_meta(AUTO_BATTLE_STARTED)
	if not enabled or not pending or started_for == phase:
		_reset_auto_battle()
		return

	var root := get_tree().root
	var button := S.ready_start_battle_button(root, _resolver, settings_ui.is_open())
	if button == null:
		_reset_auto_battle()
		return
	if button != _auto_battle_button:
		_auto_battle_button = button
		_auto_battle_left = AUTO_BATTLE_DELAY
	else:
		_auto_battle_left -= real
	if _auto_battle_left > 0.0:
		settings_ui.render_auto_battle(button, _auto_battle_left)
		return

	_reset_auto_battle()
	if _on("auto_battle_start") and S.ready_start_battle_button(root, _resolver, settings_ui.is_open()) == button:
		loader.set_meta(AUTO_BATTLE_STARTED, phase)
		button.pressed.emit()


# ------------------------------------------------------------------ loot automation

## Auto-Pick, then Auto-Collect, then Auto-Continue: at most one click per screen state,
## each after AUTO_DELAY of the same target staying valid. A latch keeps a click from
## repeating; it clears once its target goes away, so a stuck screen pauses instead of looping.
func _tick_automation(real: float) -> void:
	if not (_on("auto_collect") or _on("auto_pick") or _on("auto_continue")):
		_auto_arm({}, 0.0)
		return
	_auto_poll += real
	if _auto_poll < POLL:
		return
	var step := _auto_poll
	_auto_poll = 0.0
	var root := get_tree().root
	var screen := Auto.crawl(root)
	if screen == null or settings_ui.is_open() or Auto.blocked(root):
		_auto_arm({}, step)
		return
	var global := root.get_node_or_null("Global")
	var drops := S.loot_open(root, str(S.p(S.p(global, "current_run"), "character_id", "")))
	var picks := S.pick_options(root)
	var cont := Auto.continue_button(screen)
	if picks.is_empty():
		_auto_done.erase("pick")
		_auto_pick_cache = {}
	if not drops:
		_auto_done.erase("collect")
	if cont == null:
		_auto_done.erase("continue")

	var action := {}
	if not picks.is_empty():
		if _on("auto_pick"):
			action = _auto_pick_action(root, picks)
	elif drops:
		var claim := Auto.button_labeled(screen, "CLAIM ALL") if _on("auto_collect") else null
		if _auto_done.has("collect"):
			_auto_pause("Auto-Collect paused: drops are left after CLAIM ALL (bag full?).")
		elif claim != null:
			action = {"key": "collect", "target": claim, "label": "Auto-Collect", "run": claim.pressed.emit}
	elif _on("auto_continue") and cont != null and not _auto_done.has("continue") and not Auto.encounter_open(screen):
		action = {"key": "continue", "target": cont, "label": "Auto-Continue", "run": cont.pressed.emit}
	_auto_arm(action, step)


func _auto_pick_action(root: Node, picks: Array) -> Dictionary:
	if _auto_done.has("pick"):
		_auto_pause("Auto-Pick paused: the pick is still open after taking the best option.")
		return {}
	if Auto.draft_run(root):
		_auto_pause("Auto-Pick paused: draft run, pick yourself.")
		return {}
	var sig: Array = picks.map(func(o): return [o["panel"].get_instance_id(), o["items"].map(func(it): return it.get_instance_id())])
	if _auto_pick_cache.get("sig") != sig:
		var snap := S.snapshot(root)
		if not snap["ok"] or not snap["in_run"]:
			return {}
		var ctx := _score_ctx(root, snap)
		var equipped := _equipped_scores(snap, ctx)
		var ranked := _pick_ranking(picks, equipped, ctx)
		if _build_on():
			ranked = Auto.apply_build_bias(ranked, _build, snap["equipped"] + inv_items(root, equipped),
				float(settings.get("build_bias", 25.0)))
		var decision := Auto.pick_decision(ranked)
		_auto_pick_cache = {"sig": sig, "decision": decision}
	var decision: Dictionary = _auto_pick_cache["decision"]
	if not decision.has("option"):
		_auto_pause("Auto-Pick paused: %s." % decision["reason"])
		return {}
	var option: Dictionary = decision["option"]
	return {"key": "pick", "target": option["panel"], "label": "Auto-Pick",
		"run": _auto_take_pick.bind(option)}


func _auto_take_pick(option: Dictionary) -> void:
	if not Auto.take_pick(option):
		_auto_pause("Auto-Pick paused: could not find the piece to click.")


## Count down while the same action stays valid, then run it once and latch it.
func _auto_arm(action: Dictionary, step: float) -> void:
	if action.is_empty():
		_auto_key = ""
		settings_ui.render_auto_hint(null, "")
		return
	var target: Control = action["target"]
	var key := "%s:%d" % [action["key"], target.get_instance_id()]
	if key != _auto_key:
		_auto_key = key
		_auto_left = AUTO_DELAY
		_auto_note = ""
	else:
		_auto_left -= step
	if _auto_left > 0.0:
		settings_ui.render_auto_hint(target, "%s in %.1f s" % [action["label"], ceilf(_auto_left * 10.0) / 10.0])
		return
	_auto_key = ""
	settings_ui.render_auto_hint(null, "")
	_auto_done[action["key"]] = target.get_instance_id()
	print("[DBO] ", action["label"], ": ", target.get_path())
	action["run"].call()


func _auto_pause(reason: String) -> void:
	if reason != _auto_note:
		_auto_note = reason
		print("[DBO] ", reason)


## Sudden-death countdown + win/lose estimate from the live HP trend.
func _battle_tick() -> void:
	var b := S.battle_info(_resolver)
	if b.get("pending", false):
		# Before START BATTLE: show the pre-fight estimate for the enemies waiting.
		# Recalculated about once a second, so swapping gear before the fight shows up.
		if _game_t - _pending_t > 1.0 or _pending_key == 0:
			_pending_t = _game_t
			_pending_key = 1
			_prefight = _prefight_ratio(b)
			_prefight_player = b["player"]
		ui.render_battle(_prefight_text().replace("pre-fight: ", "") if _on("predict") else "")
		return
	if not b["fighting"]:
		_samples.clear()
		_pending_key = 0
		ui.render_battle("")
		return
	if b["seed"] != _battle_seed:
		_battle_seed = b["seed"]
		_samples.clear()
		_fatigue_at = S.fatigue_start(_resolver)
		_prefight = _prefight_ratio(b)
		_prefight_player = b["player"]
		_foe_rate_s = -1.0
		_my_rate_s = -1.0
		_verdict_shown = -99
		_verdict_pending = -99
		_last_outcome = ""
	var clock: float = b["clock"]
	# How fast the battle clock runs vs real time (battle speed 1x/2x/3x, pauses).
	var real_now := Time.get_ticks_msec() / 1000.0
	if _clk_last_real > 0.0 and clock > _clk_last:
		var dr := real_now - _clk_last_real
		if dr > 0.05 and dr < 2.0:
			var r := (clock - _clk_last) / dr
			_clk_rate = r if _clk_rate <= 0.0 else lerpf(_clk_rate, r, 0.2)
	_clk_last = clock
	_clk_last_real = real_now
	var speed := _clk_rate if _clk_rate > 0.1 else 1.0
	# A new foe stepping in raises foe HP: restart the trend.
	if not _samples.is_empty() and (b["foe_hp"] > _samples[-1][2] or clock < _samples[-1][0]):
		_samples.clear()
	if _samples.is_empty() or clock - _samples[-1][0] >= 0.25:
		_samples.append([clock, b["my_hp"], b["foe_hp"]])
	while _samples.size() > 2 and clock - _samples[0][0] > 6.0:
		_samples.pop_front()

	var sd := ""
	var outcome := ""
	# Sudden death: count down until it starts. (fatigue_on() is true for the whole fight,
	# so use _fatigue_announced, which flips when sudden death actually begins.)
	var active: bool = bool(S.p(_resolver, "_fatigue_announced", false))
	var start := _fatigue_at if _fatigue_at >= 0.0 else _fatigue_learned
	if active:
		if _fatigue_at < 0.0 and _fatigue_learned < 0.0:
			_fatigue_learned = clock  # remember when it began, as an estimate for next fights
		sd = "[color=%s][b]SUDDEN DEATH[/b][/color]" % BAD
	elif start >= 0.0:
		var left := start - clock
		var col := BAD if left < 5.0 else (GOLD if left < 15.0 else DIM)
		sd = "[color=%s]Sudden death in [b]%s%ds[/b][/color]" % [
			col, "~" if _fatigue_at < 0.0 else "", ceili(maxf(left, 0.0) / speed)]
	# Win / lose estimate
	var first: Array = _samples[0]
	var dt: float = clock - first[0]
	if dt >= 2.0:
		var foe_rate: float = (first[2] - b["foe_hp"]) / dt   # damage we deal per second
		var my_rate: float = (first[1] - b["my_hp"]) / dt     # net damage we take per second
		# Smooth the damage rates so one big hit doesn't swing the estimate.
		_foe_rate_s = foe_rate if _foe_rate_s < 0.0 else lerpf(_foe_rate_s, foe_rate, SMOOTH)
		_my_rate_s = my_rate if _my_rate_s < 0.0 else lerpf(_my_rate_s, my_rate, SMOOTH)
		var t_kill: float = float(b["foe_hp"]) / _foe_rate_s if _foe_rate_s > 0.01 else INF
		var t_die: float = float(b["my_hp"]) / _my_rate_s if _my_rate_s > 0.01 else INF
		var now_v := 0  # 1 win, -1 lose, 0 close, 2 stalemate
		if t_kill == INF and t_die == INF:
			now_v = 2
		elif t_kill < t_die * 0.8:
			now_v = 1
		elif t_die < t_kill * 0.8:
			now_v = -1
		# Only switch the shown verdict once the new one has held for a moment.
		if _verdict_shown == -99:
			_verdict_shown = now_v
			_verdict_pending = now_v
		elif now_v != _verdict_shown:
			if now_v != _verdict_pending:
				_verdict_pending = now_v
				_verdict_since = clock
			elif clock - _verdict_since >= HOLD:
				_verdict_shown = now_v
		else:
			_verdict_pending = now_v
		var verdict: String
		match _verdict_shown:
			1:
				verdict = "[color=%s]likely [b]WIN[/b][/color] [color=%s](~%ds)[/color]" % [GOOD, DIM, ceili(minf(t_kill / speed, 999.0))]
			-1:
				verdict = "[color=%s]likely [b]LOSE[/b][/color] [color=%s](~%ds)[/color]" % [BAD, DIM, ceili(minf(t_die / speed, 999.0))]
			2:
				verdict = "[color=%s]stalemate so far[/color]" % DIM
			_:
				verdict = "[color=%s]too close to call[/color]" % GOLD
		outcome = verdict
		_last_outcome = verdict
	elif _last_outcome != "":
		# Trend restarted mid-fight (e.g. the next foe stepped in): keep the last live verdict.
		outcome = _last_outcome
	else:
		outcome = _prefight_text()  # first seconds: pre-fight guess until the live estimate is ready
	# Outcome first, sudden-death timer on the next line.
	var lines := PackedStringArray()
	if _on("predict") and outcome != "":
		lines.append(outcome)
	if _on("sudden") and sd != "":
		lines.append(sd)
	ui.render_battle("\n".join(lines))


const HIT_SPEED := 59.0  # attack interval ≈ 59 / speed seconds (speed 16 -> 3.7s in the game's stat panel)


func _f(c, key: String, default := 0.0) -> float:
	var v = S.p(c, key, default)
	return float(v) if S.is_num(v) else default


## One side's numbers for the estimate. Not a simulation: average damage per second
## it deals (before the other side's defences) and what it brings to survive.
## {hp, dps, hits, heal_frac, flat_heal, thorns, dodge, block, mres, taken_mult, magic}
func _side(c, items: Array) -> Dictionary:
	var hits := maxf(_f(c, "speed", 1.0), 0.1) / HIT_SPEED     # attacks per second
	var crit := clampf(_f(c, "crit_chance"), 0.0, 1.0)
	var per_hit := _f(c, "atk")
	per_hit *= 1.0 + crit * (_f(c, "crit_multiplier", 1.5) - 1.0)
	per_hit *= 1.0 + clampf(_f(c, "double_dmg_chance"), 0.0, 1.0)
	per_hit *= maxf(_f(c, "damage_dealt_mult", 1.0), 0.0)
	var extra := clampf(_f(c, "multistrike_chance"), 0.0, 1.0) + 2.0 * clampf(_f(c, "triple_strike_chance"), 0.0, 1.0) \
		+ 3.0 * clampf(_f(c, "quad_strike_chance"), 0.0, 1.0) + 0.5 * clampf(_f(c, "chain_hit_chance"), 0.0, 1.0)
	hits *= 1.0 + extra
	var dps := per_hit * hits
	# Item effects (timers, sweeps, statuses): their estimated value, spread over the fight,
	# split half offence, half defence.
	var ctx := {"player": c, "sweep_period": sweep_period(), "equipped_items": items}
	var fx := 0.0
	for it in items:
		fx += float(Score.effects(it, ctx, weights)["value"])
	var battle := float(weights.get("fx_battle_seconds", 20.0))
	dps += 0.5 * fx / battle
	return {
		"hp": _f(c, "max_hp") + _f(c, "armor") * (1.0 + _f(c, "block_regen")) + 0.5 * fx,
		"dps": dps, "hits": hits,
		"heal_frac": clampf(_f(c, "lifesteal"), 0.0, 1.0),
		"flat_heal": _f(c, "lifesteal_flat") * hits
			+ _f(c, "regen_on_hurt_chance") * 3.0 + _f(c, "heal_on_hurt_chance") * _f(c, "heal_on_hurt_fraction") * 10.0,
		"thorns": _f(c, "thorns_damage"),
		"dodge": clampf(_f(c, "dodge_chance"), 0.0, 0.8),
		"block": clampf(_f(c, "block_chance"), 0.0, 0.9),
		"mres": clampf(_f(c, "magic_resist"), 0.0, 0.9),
		"taken_mult": 1.0 + _f(c, "damage_taken_mult"),
		"pierce": clampf(_f(c, "block_pierce"), 0.0, 1.0),
		"magic": str(S.p(c, "dmg_type", "")).to_lower() == "magic",
	}


## Damage per second `a` really does to `d`, after d's defences, plus d's thorns hurting a.
func _effective(a: Dictionary, d: Dictionary) -> Array:
	var dps: float = a["dps"] * (1.0 - d["dodge"]) * d["taken_mult"]
	# Block is a pool that every hit (magic too) drains before HP – it's counted as extra HP
	# in _side(), not as a reduction here. Magic resist still cuts magic damage.
	if a["magic"]:
		dps *= 1.0 - d["mres"]
	var thorns: float = d["thorns"] * a["hits"] * (1.0 - d["dodge"])
	return [maxf(dps, 0.0), thorns]


## Compare both sides: ratio = time you survive / time you need to kill them.
func _prefight_ratio(b: Dictionary) -> float:
	var me := _side(b["player"], S.snapshot(get_tree().root)["equipped"])
	var foes: Array = []
	for f in b["squad"]:
		var items: Array = []
		var ri = S.p(f, "rival_items", [])
		if typeof(ri) == TYPE_ARRAY:
			for x in ri:
				var it = x if S.is_item(x) else S.p(x, "item")
				if S.is_gear(it):
					items.append(it)
		foes.append(_side(f, items))
	if foes.is_empty() or me["dps"] <= 0.0:
		return 0.0
	# Foes are fought one after another: add up their time-to-kill and the damage they do meanwhile.
	var t_kill := 0.0
	var dmg_taken := 0.0
	for foe in foes:
		var mine := _effective(me, foe)     # [my dps on them, their thorns on me]
		var theirs := _effective(foe, me)   # [their dps on me, my thorns on them]
		var my_out: float = mine[0] + theirs[1]
		var foe_heal: float = foe["heal_frac"] * theirs[0] + foe["flat_heal"]
		var net_out := my_out - foe_heal
		if net_out <= 0.01:
			return 0.1  # we can't out-damage their healing
		var t: float = foe["hp"] / net_out
		var my_heal: float = me["heal_frac"] * mine[0] + me["flat_heal"]
		dmg_taken += maxf(theirs[0] + mine[1] - my_heal, 0.0) * t
		t_kill += t
	if dmg_taken <= 0.01:
		return 10.0
	var t_die: float = me["hp"] / (dmg_taken / t_kill)
	return t_die / t_kill


## The ratio = how long you'd survive / how long you need to kill them.
##   >= 3.0   near-certain win      (you outlast them 3x over)
##   >= 1.3   favoured              (probably a win, a loss is possible)
##   >  0.77  even                  (could go either way)
##   >  0.33  underdog              (probably a loss, a win is possible)
##   else     near-certain loss
func _prefight_text() -> String:
	if _prefight <= 0.0:
		return "[color=%s]estimating…[/color]" % DIM
	var v := "[color=%s](%.1f×)[/color]" % [DIM, _prefight]
	if _prefight >= 3.0:
		return "[color=%s]pre-fight: [b]near-certain win[/b][/color] %s" % [GOOD, v]
	if _prefight >= 1.3:
		return "[color=%s]pre-fight: favoured[/color] %s" % [GOOD, v]
	if _prefight > 0.77:
		return "[color=%s]pre-fight: even[/color] %s" % [GOLD, v]
	if _prefight > 0.33:
		return "[color=%s]pre-fight: underdog[/color] %s" % [BAD, v]
	return "[color=%s]pre-fight: [b]near-certain loss[/b][/color] %s" % [BAD, v]


func _rank(entries: Array, equipped: Array, ctx: Dictionary) -> Array:
	var rows: Array = []
	var root := get_tree().root
	for e in entries:
		var it = e["item"]
		var c: Dictionary
		if S.is_gem(it):
			c = Score.gem_option(it, equipped, ctx, weights)
		else:
			c = Score.compare(it, equipped, ctx, weights)
			# Merging into a copy you own can beat replacing something.
			var m := Score.merge_option(it, equipped, ctx, weights, root)
			if not m.is_empty() and m["delta"] > c["delta"]:
				c["merge"] = m
				c["delta"] = m["delta"]
				c["parts"] = m["parts"]
		c["price"] = e.get("price")
		c["card"] = e.get("card")
		rows.append(c)
	rows.sort_custom(func(a, b): return a["delta"] > b["delta"])
	return rows


# ---------------------------------------------------------------- text

func _row(c: Dictionary, rank: int) -> String:
	var tag := ""
	if rank >= 0:
		tag = "[color=#%s]#%d[/color] " % [RANK_COLOR[rank].to_html(false), rank + 1]
	var price := "" if c["price"] == null else " [color=%s](%sg)[/color]" % [GOLD, str(c["price"])]
	var arrow := "[color=%s]▲ %+.0f[/color]" % [GOOD, c["delta"]] if c["delta"] > 0.5 else (
		"[color=%s]▼ %+.0f[/color]" % [BAD, c["delta"]] if c["delta"] < -0.5 else "[color=%s]≈ 0[/color]" % DIM)
	var reasons := PackedStringArray()
	for part in c["parts"].slice(0, 3):
		reasons.append(Score.fmt(part[0], part[1]))
	var how: String
	if c.has("merge"):
		how = "merge → your %s L%d" % [_esc(str(S.p(c["merge"]["from"]["item"], "display_name", "?"))), c["merge"]["level"]]
	elif c.get("gem", false):
		how = "gem, %s" % ("no free slot" if c["targets"].is_empty() else "%d item(s) with a free slot" % c["targets"].size())
	elif c["vs"] == null:
		how = "vs empty slot"
	else:
		how = "vs " + _esc(str(S.p(c["vs"]["item"], "display_name", "?")))
	var add := ""
	if c.get("can_add", false) and c["vs"] != null and not c.has("merge"):
		add = " [color=%s]· add +%.0f[/color]" % [GOOD, c["add"]]
	if _compact():
		return "%s%s %s%s%s" % [tag, arrow, _name(c["a"]["item"]), price, add]
	return "%s%s %s%s [color=%s]%s: %s[/color]%s" % [tag, arrow, _name(c["a"]["item"]), price, DIM, how, ", ".join(reasons), add]


func _weakest(t: Array, equipped: Array, snap: Dictionary) -> void:
	if equipped.is_empty():
		t.append("[b]WEAKEST ITEM[/b]  [color=%s]no gear found (%s)[/color]" % [DIM, snap["equip_source"]])
		return
	var sorted := equipped.duplicate()
	sorted.sort_custom(func(a, b): return a["score"] < b["score"])
	t.append("[b]WEAKEST ITEM[/b]  [color=%s](of %d equipped%s)[/color]" % [DIM, sorted.size(), _weapons_text(equipped, snap)])
	for i in mini(3, sorted.size()):
		var e = sorted[i]
		var line := "%s %s  [color=%s]score %.0f%s[/color] %s" % [
			"▼" if i == 0 else " ", _name(e["item"]), DIM, e["score"], _keep_text(e), "" if _compact() else _split(e)]
		t.append(line if i == 0 else "[color=%s]%s[/color]" % [DIM, line])


## CORE / BUILD / MERGE badges in the top-right corner of shop cards, pick options and drops
## that the pasted build wants. Inside the card, clear of rank badges (above) and score badges (bottom-left).
func _build_badges(root: Node, snap: Dictionary, loot: bool, picks: Array, owned: Array) -> Array:
	var out: Array = []
	var put := func(c, m: Dictionary) -> void:
		var txt := Build.badge(m)
		if txt == "" or c == null or not (c is Control) or not is_instance_valid(c) or not c.is_visible_in_tree():
			return
		var r: Rect2 = c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)
		out.append({"pos": Vector2(r.end.x - 8.0, r.position.y + 6.0 + 22.0 * float(settings["text_size"])),
			"text": txt, "color": BUILD_COLOR[m["kind"]], "card": null, "right": true})
	for e in snap["shop"]:
		put.call(e.get("card"), Build.match_item(_build, e.get("item"), owned))
	if loot:
		if picks.is_empty():
			picks = S.pick_options(root)
		for o in picks:
			var best := {}
			for it in o["items"]:
				var m := Build.match_item(_build, it, owned)
				if BUILD_RANK.get(m.get("kind", ""), 0) > BUILD_RANK.get(best.get("kind", ""), 0):
					best = m
			put.call(o["panel"], best)
		if not _drops.is_empty():
			var ctrls := S.item_controls(root, _drops)
			for it in _drops:
				if ctrls.has(it):
					put.call(ctrls[it], Build.match_item(_build, it, owned))
	return out


## "(stats 10 · effects B 22)"
# ------------------------------------------------------------------ plain scores

## Gear in your bag (for score badges).
func inv_items(root: Node, equipped: Array) -> Array:
	return S.bag_items(root, equipped.map(func(e): return e["item"]), S.inventory_of(root, _char))


## "Item scores" setting: the hovered item's own score, no comparison or advice.
func _score_text(snap: Dictionary, equipped: Array, ctx: Dictionary) -> String:
	var it = snap["hovered"]
	if it == null:
		return ""
	var a: Dictionary
	if S.is_gem(it):
		a = Score.gem_option(it, equipped, ctx, weights)
	elif S.is_gear(it):
		a = Score.analyze(it, ctx, weights)
	else:
		return ""
	var t := "[b]%s[/b]  ·  score %.0f %s" % [_name(it), a["score"], _split(a)]
	return t


func _adv_tooltip_text(root: Node, snap: Dictionary, equipped: Array, ctx: Dictionary) -> String:
	var it = snap["hovered"]
	if it == null or not S.is_gear(it):
		return ""
	var lines: Array = []
	var header := "[b]%s[/b]" % _name(it)
	if _build_on():
		var owned: Array = snap["equipped"] + inv_items(root, equipped)
		var bm := Build.match_item(_build, it, owned)
		var badge := Build.badge(bm)
		if badge != "":
			var bcol: String = BUILD_COLOR.get(bm.get("kind", ""), Color(GOLD)).to_html(false)
			header += "  [b][color=#%s][lb]%s][/color][/b]" % [bcol, _esc(badge)]
	lines.append(header)

	var counts := _trigger_stats.counts_for(it)
	var info := _trigger_stats.analyze_triggers(it, root, snap["equipped"], _resolver, _char)
	var cap: int = int(info["cap"])
	if info["has_triggers"] or int(counts["total"]) > 0:
		var last_str := "%d / %d" % [counts["last"], cap] if cap > 0 else "%d" % counts["last"]
		var stat_line := "[color=%s]%s[/color] [b]%s[/b]  ·  [color=%s]%s[/color] [b]%d[/b]" % [
			DIM, I18n.t("tip_last_fight"), last_str, DIM, I18n.t("tip_run_total"), counts["total"]]
		if str(info["self_label"]) != "":
			stat_line += "  [color=%s](%s)[/color]" % [DIM, _esc(str(info["self_label"]))]
		lines.append(stat_line)
	elif cap > 0:
		lines.append("[color=%s]%s[/color]" % [DIM, I18n.t("tip_cap", [cap])])

	var sources: Array = info["sources"]
	if not sources.is_empty():
		lines.append("[color=%s]%s[/color]" % [GOLD, I18n.t("tip_triggered_by")])
		for src in sources.slice(0, 6):
			lines.append("  • %s [color=%s](%s)[/color]" % [_esc(str(src["name"])), DIM, _esc(str(src["reason"]))])
		if sources.size() > 6:
			lines.append("  [color=%s]%s[/color]" % [DIM, I18n.t("tip_more", [sources.size() - 6])])
	elif bool(info.get("unresolved", false)):
		lines.append("[color=%s]%s[/color]" % [DIM, I18n.t("tip_triggers_unknown")])
	elif str(S.p(it, "react_to", "")).strip_edges() != "":
		lines.append("[color=%s]%s[/color]" % [DIM, I18n.t("tip_no_triggers")])

	var an := Score.analyze(it, ctx, weights)
	var cells := maxi(1, S.item_cells(root, it).size())
	var per_cell: float = float(an["score"]) / float(cells)
	var score_line := "[color=%s]%s[/color] [b]%.0f[/b]  ·  [color=%s]%s[/color] [b]%.1f[/b]" % [
		DIM, I18n.t("tip_score"), an["score"], DIM, I18n.t("tip_per_cell"), per_cell]
	var parts: Array = []
	var sv: float = float(an.get("stat_score", 0.0))
	if absf(sv) >= 0.05:
		parts.append("%s %s" % [I18n.t("tip_stats"), ("%.0f" % sv) if absf(sv) >= 0.5 else ("%.1f" % sv)])
	var fxv: float = float(an["fx"]["value"])
	if absf(fxv) >= 0.05:
		parts.append("%s %s %s%s" % [I18n.t("tip_fx"), _grade(fxv), ("%.0f" % fxv) if absf(fxv) >= 0.5 else ("%.1f" % fxv), "~" if an["fx"]["rough"] else ""])
	var pv: float = float(an.get("pos", {}).get("value", 0.0))
	if absf(pv) >= 0.05:
		parts.append("%s %s" % [I18n.t("tip_pos"), ("%.0f" % pv) if absf(pv) >= 0.5 else ("%.1f" % pv)])
	var scv: float = float(an.get("scale", {}).get("value", 0.0))
	if absf(scv) >= 0.05:
		parts.append("%s %s" % [I18n.t("tip_scale"), ("%.0f" % scv) if absf(scv) >= 0.5 else ("%.1f" % scv)])
	if not parts.is_empty():
		score_line += "\n[color=%s](%s)[/color]" % [DIM, " · ".join(PackedStringArray(parts))]
	lines.append(score_line)
	return "\n".join(PackedStringArray(lines))


func _refresh_advanced_tab() -> void:
	var root := get_tree().root
	var snap := S.snapshot(root)
	_in_run = bool(snap["in_run"])
	_equipped_cache = snap["equipped"]
	_trigger_stats.sync_run(_in_run, int(snap["run_seed"]))
	if not _in_run:
		settings_ui.render_advanced_table([])
		return
	var ctx := _score_ctx(root, snap)
	var equipped: Array = []
	for it in snap["equipped"]:
		var a := Score.analyze(it, ctx, weights)
		equipped.append({"item": it, "score": a["score"]})
	settings_ui.render_advanced_table(_advanced_table_rows(root, snap, equipped))


func _advanced_table_rows(root: Node, snap: Dictionary, equipped: Array) -> Array:
	var entries: Array = []
	for e in equipped:
		var it = e["item"]
		var counts := _trigger_stats.counts_for(it)
		var info := _trigger_stats.analyze_triggers(it, root, snap["equipped"], _resolver, _char)
		entries.append({
			"item": it,
			"last": int(counts["last"]),
			"total": int(counts["total"]),
			"cap": int(info["cap"]),
			"score": float(e["score"]),
			"info": info,
		})
	entries.sort_custom(func(a, b):
		if a["last"] != b["last"]:
			return a["last"] > b["last"]
		if a["total"] != b["total"]:
			return a["total"] > b["total"]
		return a["score"] > b["score"]
	)
	var out: Array = []
	for row in entries:
		var it = row["item"]
		var r := int(S.p(it, "rarity", 0))
		var col: String = RARITY_COLOR[clampi(r, 0, RARITY_COLOR.size() - 1)]
		var cap: int = row["cap"]
		var last_s := "%d / %d" % [row["last"], cap] if cap > 0 else "%d" % row["last"]
		var sources: Array = row["info"]["sources"]
		var detail := ""
		if not sources.is_empty():
			var names := PackedStringArray()
			for src in sources.slice(0, 3):
				names.append(str(src["name"]))
			detail = ", ".join(names)
			if sources.size() > 3:
				detail += " (%s)" % I18n.t("tip_more", [sources.size() - 3])
		elif str(row["info"]["self_label"]) != "":
			detail = str(row["info"]["self_label"])
		elif cap > 0:
			detail = I18n.t("tip_cap", [cap])
		else:
			detail = I18n.t("adv_none")
		out.append({
			"name": str(S.p(it, "display_name", "?")),
			"color": col,
			"last": last_s,
			"total": "%d" % row["total"],
			"detail": detail,
		})
	return out


## "Score badges" setting: a small score in the corner of every item card on screen
## (shop, loot, your grid and bag).
func _score_badges(root: Node, snap: Dictionary, equipped: Array, ctx: Dictionary, bag: Array) -> Array:
	var out: Array = []
	var seen := {}
	var put := func(it, c, a) -> void:
		if c == null or not (c is Control) or not is_instance_valid(c) or not c.is_visible_in_tree() or seen.has(c):
			return
		seen[c] = true
		var r: Rect2 = c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)
		out.append({"pos": Vector2(r.position.x + 8.0, r.end.y - 6.0), "text": "%.0f" % a["score"],
			"color": Color("#e8c060"), "card": null, "plain": true, "left": true})
	var eq_ctrls := S.item_controls(root, equipped.map(func(e): return e["item"]))
	for e in equipped:
		put.call(e["item"], eq_ctrls.get(e["item"]), e)
	var others: Array = bag.duplicate()
	for d in _drops:
		if not others.has(d):
			others.append(d)
	var o_ctrls := S.item_controls(root, others) if not others.is_empty() else {}
	for it in others:
		if o_ctrls.has(it) and (S.is_gear(it) or S.is_gem(it)):
			var a: Dictionary = Score.gem_option(it, equipped, ctx, weights) if S.is_gem(it) else Score.analyze(it, ctx, weights)
			put.call(it, o_ctrls[it], a)
	for e in snap["shop"]:
		var it = e.get("item")
		var a: Dictionary = Score.gem_option(it, equipped, ctx, weights) if S.is_gem(it) else Score.analyze(it, ctx, weights)
		put.call(it, e.get("card"), a)
	return out


func _split(e: Dictionary) -> String:
	var fxv: float = e["fx"]["value"]
	if fxv < 0.5:
		return ""
	return "[color=%s](stats %.0f · effects %s %.0f%s)[/color]" % [DIM, e["stat_score"], _grade(fxv), fxv, "~" if e["fx"]["rough"] else ""]


func _grade(v: float) -> String:
	var g := Score.grade(v)
	return "[b][color=%s]%s[/color][/b]" % [GRADE_COLOR[g], g]


func _hover_text(snap: Dictionary, equipped: Array, ctx: Dictionary, total: float) -> String:
	var it = snap["hovered"]
	if it == null:
		return ""
	var t: Array = []
	t.append("[b]HOVERED[/b]  %s" % _name(it))
	if S.is_gem(it):
		_gem_text(t, Score.gem_option(it, equipped, ctx, weights))
		return "\n".join(PackedStringArray(t))
	if not S.is_gear(it):
		t.append("[color=%s]Not gear (consumable or tome) – not compared.[/color]" % DIM)
		return "\n".join(PackedStringArray(t))
	var c := Score.compare(it, equipped, ctx, weights)
	var m := Score.merge_option(it, equipped, ctx, weights, get_tree().root)
	var a: Dictionary = c["a"]
	if c["equipped"]:
		var rank := 1
		for e in equipped:
			if e["score"] < a["score"]:
				rank += 1
		t.append("Equipped · score %.0f · rank %d of %d (1 = weakest)" % [a["score"], rank, equipped.size()])
	else:
		t.append(_verdict(c, total))
		if c["vs"] != null and c.get("can_add", false):
			t.append("   [color=%s]or add it as an extra item: [b]+%.0f[/b] (if you have room)[/color]" % [GOOD, c["add"]])
		elif c["vs"] != null:
			t.append("   [color=%s]same name already equipped – replace or merge only[/color]" % DIM)
		if not c["parts"].is_empty() and not _compact():
			var reasons := PackedStringArray()
			for part in c["parts"].slice(0, 6):
				reasons.append("[color=%s]%s[/color]" % [GOOD if part[2] >= 0 else BAD, Score.fmt(part[0], part[1])])
			t.append("   " + ", ".join(reasons))
	if _compact():
		if not m.is_empty() and not c["equipped"]:
			t.append("[color=%s]⇧ merge[/color] → L%d: [color=%s]%+.0f[/color]" % [GOLD, m["level"], GOOD if m["delta"] >= 0 else BAD, m["delta"]])
		return "\n".join(PackedStringArray(t))
	if not m.is_empty() and not c["equipped"]:
		var reasons := PackedStringArray()
		for part in m["parts"].slice(0, 4):
			reasons.append("[color=%s]%s[/color]" % [GOOD if part[2] >= 0 else BAD, Score.fmt(part[0], part[1])])
		t.append("[color=%s]⇧ merge[/color] into your %s → L%d: [color=%s]%+.0f[/color]  %s" % [
			GOLD, _name(m["from"]["item"]), m["level"], GOOD if m["delta"] >= 0 else BAD, m["delta"], ", ".join(reasons)])
		t.append("   [color=%s](assumes buying a copy merges it one level up)[/color]" % DIM)
	if int(S.p(it, "slot", -1)) == 0 and not c["equipped"]:
		var lines := PackedStringArray()
		for e in equipped:
			if S.weapon_style(e["item"]) == S.weapon_style(it):
				var d: float = a["score"] - e["score"]
				lines.append("vs %s [color=%s]%+.0f[/color]" % [_esc(str(S.p(e["item"], "display_name", "?"))), GOOD if d >= 0 else BAD, d])
		if not lines.is_empty():
			var label := "Weapons" if S.weapon_style(it) == "martial" else "Wands/staffs"
			t.append("   [color=%s]%s:[/color] %s" % [DIM, label, " · ".join(lines)])
	_requirements(t, it, snap)
	if a.get("affinity", 0.0) > 0.0:
		t.append("   [color=%s]affinity: +%.0f%% stats (counted)[/color]" % [GOOD, a["affinity"] * 100.0])

	var fx: Dictionary = a["fx"]
	if not fx["lines"].is_empty():
		t.append("[b]Effects[/b] %s [color=%s]≈ %+.0f%s[/color]" % [_grade(fx["value"]), FX, fx["value"], "  (rough)" if fx["rough"] else ""])
		for l in fx["lines"]:
			t.append("   [color=%s]%s[/color]" % [FX, _esc(l)])
	for l in a.get("pos", {}).get("lines", []):
		t.append("   [color=%s]%s[/color]" % [GOLD, _esc(l)])
	var sc: Dictionary = a.get("scale", {})
	if str(sc.get("line", "")) != "":
		var now := ""
		if not sc.get("known", false):
			now = "can't read that count – not scored"
		elif sc.has("gain"):
			now = "now %s → +%s %s ≈ %+.0f" % [_n(sc["units"]), _n(sc["gain"]), str(sc["key"]), sc["value"]]
		else:
			now = "now %s (stat not scored)" % _n(sc["units"])
		t.append("   [color=%s]scales: %s · %s[/color]" % [GOLD, _esc(str(sc["line"])), now])
	if not a["extras"].is_empty():
		t.append("   [color=%s]not scored: %s[/color]" % [DIM, _esc("; ".join(PackedStringArray(a["extras"])))])
	return "\n".join(PackedStringArray(t))


## Staying power: share of gettable items in the same slot that this item beats.
func _ensure_pool(root: Node, snap: Dictionary, ctx: Dictionary) -> void:
	var key := "%s/%d/%d" % [snap["char_id"], snap["level"], weights.hash()]
	if key == _pool_key:
		return
	_pool_key = key
	_pool = {}
	for it in S.gear_pool(root, snap["level"]):
		var sl = S.p(it, "slot", -1)
		if not _pool.has(sl):
			_pool[sl] = []
		_pool[sl].append(Score.analyze(it, ctx, weights)["score"])
	for sl in _pool:
		_pool[sl].sort()


func staying(e: Dictionary) -> float:
	var scores: Array = _pool.get(S.p(e["item"], "slot", -1), [])
	if scores.is_empty():
		return -1.0
	return float(scores.bsearch(e["score"], true)) / scores.size()


func _keep_text(e: Dictionary) -> String:
	var k: float = e.get("keep", -1.0)
	return "" if k < 0.0 else " · keep %d%%" % roundi(k * 100.0)


## While a gem is hovered: in the centre of each equipped item, show
##   filled/max gem slots
##   what this gem would add there · keep %
## Gold = best target: free slot, biggest gain (keep % breaks ties).
func _gem_board_marks(out: Array, equipped: Array, gem, ctx: Dictionary) -> void:
	var items: Array = equipped.map(func(e): return e["item"])
	var ctrls := S.item_controls(get_tree().root, items)
	var gains := {}
	var best = null
	for e in equipped:
		var g := Score.gem_gain(gem, e["item"], ctx, weights)
		gains[e["item"]] = g
		if S.free_gem_slots(e["item"]) <= 0:
			continue
		if best == null or g["value"] > gains[best["item"]]["value"] + 0.01 \
				or (absf(g["value"] - gains[best["item"]]["value"]) <= 0.01 and e.get("keep", 0.0) > best.get("keep", 0.0)):
			best = e
	for e in equipped:
		var counts := S.gem_slot_counts(e["item"])
		var c = ctrls.get(e["item"])
		if counts[1] <= 0 or c == null:
			continue
		if counts[0] >= counts[1]:
			continue  # no free slot: show nothing
		var r: Rect2 = c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)
		var col := Color(GOLD) if e == best else Color("#ffffff")
		var mid := r.get_center()
		out.append({"pos": mid, "text": "%d/%d" % [counts[0], counts[1]], "color": col, "card": null, "plain": true})
		# The gain only when it beats the gem's flat fallback (else it's the same everywhere).
		var parts: Array = []
		var g: Dictionary = gains[e["item"]]
		if g.get("above_flat", false):
			parts.append("%+.0f" % g["value"])
		var k: float = e.get("keep", -1.0)
		if k >= 0.0:
			parts.append("%d%%" % roundi(k * 100.0))
		if not parts.is_empty():
			out.append({"pos": mid + Vector2(0, 26.0), "text": " · ".join(PackedStringArray(parts)), "color": col, "card": null, "plain": true})


## Character select: show the possible range of each starting stat (±variance).
func _char_select_marks(root: Node) -> Array:
	var out: Array = []
	var cs := S.char_select(root)
	if cs.is_empty():
		return out
	var v: float = cs["pct"]
	for r in cs["rows"]:
		var nl: Control = r["name"]
		var vl: Control = r["value"]
		var nr: Rect2 = nl.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, nl.size)
		var vr: Rect2 = vl.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, vl.size)
		var base: int = r["base"]
		if base <= 0:
			continue
		var txt := "%d – %d" % [roundi(base * (1.0 - v)), roundi(base * (1.0 + v))]
		out.append({"pos": Vector2((nr.end.x + vr.position.x) / 2.0, vr.get_center().y + 10.0),
			"text": txt, "color": Color("#ffffff"), "card": null, "plain": true})
	return out


## Value multiplier for a permanent gain: it pays off in every fight left in the run.
## Gained in fight k of B remaining, it helps B-k+1 fights -> average (B+1)/2 per gain.
func _perm_mult(root: Node) -> float:
	var run = S.p(root.get_node_or_null("Global"), "current_run")
	var fl := int(S.p(run, "floor_number", 0))
	if fl <= 0:
		return float(weights.get("fx_perm_mult", 3.0))
	var floors_left := maxf(float(weights.get("fx_run_floors", 8.0)) - fl + 1.0, 1.0)
	var battles := floors_left * float(weights.get("fx_battles_per_floor", 3.0))
	return (battles + 1.0) / 2.0


func _gold(root: Node) -> int:
	var g := root.get_node_or_null("Global")
	var cc = S.p(g, "character_currency", {})
	if typeof(cc) == TYPE_DICTIONARY and cc.has(_char) and S.is_num(cc[_char]):
		return int(cc[_char])
	for k in ["currency", "gold"]:
		var v = S.p(g, k)
		if S.is_num(v):
			return int(v)
	return int(S.p(S.p(g, "current_run"), "gold", 0))


func _kills(root: Node) -> int:
	return int(S.p(S.p(root.get_node_or_null("Global"), "current_run"), "kills", 0))


# ------------------------------------------------------------------ F1 stat list

## Which item fields / effect names feed each row of the game's Stats tab.
const STAT_KEYS := {
	"max hp": ["bonus_hp", "max_hp", "hp_percent", "hp_pct"],
	"dmg": ["atk"], "damage": ["atk"],
	"block": ["armor"], "block chance": ["block_chance"], "block regen": ["block_regen"],
	"thorns": ["thorns"], "dodge": ["dodge"],
	"crit": ["crit_chance", "bonus_crit"], "crit damage": ["crit_mult"],
	"multi trigger": ["multistrike", "multi_trigger", "double", "triple", "quad"],
	"speed": ["speed", "haste"], "magic resist": ["magic_resist"], "magic res": ["magic_resist"],
	"lifesteal": ["lifesteal"], "luck": ["luck"], "mana": ["mana"],
	"regen when hit": ["regen_on_hurt", "heal_on_hurt"],
	"gold per win": ["gold"], "gold find": ["gold"], "xp find": ["xp"],
	"level": [], "damage type": [],
}


func _stats_list(root: Node, snap: Dictionary) -> void:
	if not _stats_open:
		ui.render_stats("", [], Rect2())
		return
	var game_rows := S.game_stat_rows(root)
	var pl = snap["player"]
	if game_rows.is_empty():
		# The game fills its Stats tab only once it has been opened: our own short list until then.
		game_rows = [
			["Max HP", _n(S.p(pl, "max_hp", 0))], ["Dmg", _n(S.p(pl, "atk", 0))],
			["Block", _n(S.p(pl, "armor", 0))], ["Thorns", _n(S.p(pl, "thorns_damage", 0))],
			["Dodge", _pct(S.p(pl, "dodge_chance", 0))], ["Crit", _pct(S.p(pl, "crit_chance", 0))],
			["Crit Damage", "x%s" % _n(S.p(pl, "crit_multiplier", 0))], ["Speed", _n(S.p(pl, "speed", 0))],
			["Magic Resist", _pct(S.p(pl, "magic_resist", 0))], ["Lifesteal", _pct(S.p(pl, "lifesteal", 0))],
		]
	var items: Array = snap["equipped"]
	var ctrls := S.item_controls(root, items)
	var rows: Array = []
	for gr in game_rows:
		var label: String = gr[0]
		var keys := _stat_keys(label)
		var tags := _stat_tags(label)
		var targets: Array = []
		for it in items:
			if not ctrls.has(it):
				continue
			var hit := S.item_touches(it, keys)
			if not hit and not tags.is_empty():
				for t in S.item_tags(it):
					if tags.has(str(t).to_lower()):
						hit = true
						break
			if hit:
				targets.append(ctrls[it])
		rows.append([label, gr[1], targets])
	var sidebar = root.find_child("Sidebar", true, false)
	var anchor := Rect2()
	if sidebar is Control and sidebar.is_visible_in_tree():
		anchor = sidebar.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, sidebar.size)
	ui.render_stats("[b]STATS[/b]  [color=%s]point at a stat to see its items · F1 closes[/color]" % DIM, rows, anchor)


func _stat_keys(label: String) -> Array:
	var l := label.to_lower().strip_edges()
	if STAT_KEYS.has(l):
		return STAT_KEYS[l]
	if l.ends_with("affinity") or l.ends_with(" set"):
		return []
	# Unknown row (e.g. "Burn Dmg"): match fields named after it ("burn_dmg", "burn").
	var words := l.replace("%", "").split(" ", false)
	var out: Array = [l.replace(" ", "_")]
	if words.size() > 0 and words[0].length() >= 4:
		out.append(words[0])
	return out


## Affinity / set rows: the item types they name ("Neutral / Beast Affinity" -> beast).
func _stat_tags(label: String) -> Array:
	var l := label.to_lower()
	if not (l.ends_with("affinity") or l.ends_with(" set")):
		return []
	var out: Array = []
	for w in l.trim_suffix("affinity").trim_suffix(" set").replace("/", " ").split(" ", false):
		if w != "neutral":
			out.append(w)
	return out


## Hovered item that looks for a type ("+10 Dmg per arcane item adjacent"): lines from
## it to your equipped items of that type, in the type's colour.
func _tag_links(root: Node, it, equipped: Array) -> Array:
	if it == null:
		return []
	var wants := S.tag_wants(it)
	if wants.is_empty():
		return []
	var anchor = S.p(root.get_node_or_null("ItemCompare"), "_hovered")
	if not (anchor is Control):
		return []
	var items: Array = equipped.map(func(e): return e["item"]).filter(func(x): return x != it)
	var ctrls := S.item_controls(root, items)
	var out: Array = []
	for tag in wants:
		var targets: Array = []
		for x in items:
			if ctrls.has(x) and S.item_tags(x).has(tag):
				targets.append(ctrls[x])
		if not targets.is_empty():
			out.append({"anchor": anchor, "targets": targets, "color": S.tag_color(root, tag)})
	return out


## Panel under the main window: items on offer that keep growing (permanent gains / scaling):
## shop items, loot "Pick one" options and fresh drops on the loot screen.
## Never your own items (inventory / equipped) or the enemy's.
func _scaling_panel(root: Node, snap: Dictionary, loot: bool, picks: Array, equipped: Array, ctx: Dictionary) -> void:
	var rows: Array = []
	var targets: Array = []
	var gold := _gold(root)
	var seen: Array = []
	var add := func(it, tag: String, target) -> void:
		if it == null or seen.has(it):
			return
		var lines := Score.growth_lines(it, ctx, weights)
		if lines.is_empty():
			return
		seen.append(it)
		rows.append("%s %s  [color=%s]%s[/color]" % [_name(it), tag, GOLD, _esc(" · ".join(PackedStringArray(lines)))])
		targets.append(target)
	for e in snap["shop"]:
		var price = e.get("price")
		var tag := ""
		if S.is_num(price):
			tag = "[color=%s](%dg)[/color]" % [GOLD if int(price) <= gold else DIM, int(price)]
		add.call(e.get("item"), tag, e.get("card"))
	for o in picks:
		for it in o["items"]:
			add.call(it, "[color=%s](pick)[/color]" % DIM, o["panel"])
	if loot and not _drops.is_empty():
		var own: Array = []
		for e in equipped:
			own.append(e["item"])
		own.append_array(S.bag_items(root, [], S.inventory_of(root, snap["char_id"])))
		var fresh: Array = _drops.filter(func(it): return not own.has(it))
		var ctrls := S.item_controls(root, fresh) if not fresh.is_empty() else {}
		for it in fresh:
			if ctrls.has(it):  # only drops actually shown on the loot screen
				add.call(it, "[color=%s](loot)[/color]" % DIM, ctrls[it])
	if not rows.is_empty():
		rows.push_front("[b]ON OFFER – keeps growing[/b]")
		targets.push_front(null)
	ui.render_scaling(rows, targets)


## Weapon count: removed – the game doesn't limit how many weapons you equip.
func _weapons_text(_equipped: Array, _snap: Dictionary) -> String:
	return ""


func _gem_text(t: Array, g: Dictionary) -> void:
	var gem = g["a"]["item"]
	var what := "%s +%s" % [str(S.p(gem, "gem_field", "?")).replace("bonus_", ""), str(S.p(gem, "gem_amount", "?"))]
	if not g["known_field"]:
		t.append("[color=%s]Gem (%s) – this stat isn't scored yet.[/color]" % [DIM, _esc(what)])
	else:
		var reasons := PackedStringArray()
		for part in g["parts"]:
			reasons.append(Score.fmt(part[0], part[1]))
		t.append("Gem: [color=%s]%s[/color] · value [b]%.0f[/b]" % [GOOD, ", ".join(reasons), g["a"]["score"]])
	if g["targets"].is_empty():
		if g["slots_unknown"]:
			t.append("[color=%s]Couldn't read gem slots on your gear.[/color]" % DIM)
		else:
			t.append("[color=%s]No free gem slots on your equipped gear.[/color]" % BAD)
		return
	t.append("[color=%s]On your board: slots used/max, and what it adds to each item · keep %%. Gold = best spot.[/color]" % DIM)


func _verdict(c: Dictionary, total: float) -> String:
	var pct := "" if total <= 0.0 else " (%+.0f%% gear value)" % (100.0 * c["delta"] / total)
	if c["vs"] == null:
		return "[color=%s]▲ fills an empty %s slot · +%.0f%s[/color]" % [GOOD, S.slot_name(c["a"]["item"]), c["delta"], pct]
	var other := _name(c["vs"]["item"])
	if c["delta"] > 0.5:
		return "[color=%s]▲ better than[/color] %s [color=%s]+%.0f%s[/color]" % [GOOD, other, GOOD, c["delta"], pct]
	if c["delta"] < -0.5:
		return "[color=%s]▼ worse than[/color] %s [color=%s]%.0f%s[/color]" % [BAD, other, BAD, c["delta"], pct]
	return "≈ about equal to %s" % other


func _requirements(t: Array, it, snap: Dictionary) -> void:
	var req = S.p(it, "required_level", 0)
	if S.is_num(req) and req > snap["level"]:
		t.append("   [color=%s]needs level %d (you are %d)[/color]" % [BAD, int(req), snap["level"]])
	var lock := str(S.p(it, "class_lock", ""))
	if lock != "" and lock != snap["char_id"]:
		t.append("   [color=%s]%s item[/color]" % [DIM, _esc(lock.capitalize())])


# Parked stats block (SHOW_STATS).
func _stats(t: Array, snap: Dictionary, pl) -> void:
	t.append("[b]STATS[/b]  [color=%s]%s · level %d[/color]" % [DIM, _esc(snap["char_id"].capitalize()), snap["level"]])
	t.append("HP %d/%d · Armor %d · Block %s · Dodge %s · ATK %d · Speed %s · Crit %s" % [
		S.p(pl, "current_hp", 0), S.p(pl, "max_hp", 0), S.p(pl, "armor", 0),
		_pct(S.p(pl, "block_chance", 0)), _pct(S.p(pl, "dodge_chance", 0)), S.p(pl, "atk", 0),
		_n(S.p(pl, "speed", 0)), _pct(S.p(pl, "crit_chance", 0))])
	t.append("")


# ---------------------------------------------------------------- helpers

func _name(it) -> String:
	var r := int(S.p(it, "rarity", 0))
	var col: String = RARITY_COLOR[clampi(r, 0, RARITY_COLOR.size() - 1)]
	var lvl := int(S.p(it, "level", 1))
	var lv := " L%d" % lvl if lvl > 1 else ""
	return "[color=%s]%s[/color][color=%s]%s · %s[/color]" % [col, _esc(str(S.p(it, "display_name", "?"))), DIM, lv,
		"Gem" if S.is_gem(it) else S.slot_name(it)]


func _pct(v) -> String:
	var f := float(v) * 100.0
	return ("%.0f%%" if absf(f - roundf(f)) < 0.05 else "%.1f%%") % f


func _n(v) -> String:
	var f := float(v)
	return ("%.0f" if absf(f - roundf(f)) < 0.05 else "%.1f") % f


func _esc(s: String) -> String:
	return s.replace("[", "[lb]")


# ---------------------------------------------------------------- debug

func _export_game_data() -> void:
	var status := Probe.export_game_data(get_tree().root, OS.get_executable_path().get_base_dir())
	print("[DBO] ", status)
	settings_ui.show_export_status(status, Color(GOOD if status.begins_with("Exported") else BAD))


## Writes dbo_debug.txt next to the exe once per run, to check our assumptions.
func _write_debug(root: Node, snap: Dictionary) -> void:
	var lines := PackedStringArray()
	lines.append("DBO debug at %s, char=%s, run_seed=%d" % [Time.get_datetime_string_from_system(), snap["char_id"], snap["run_seed"]])
	var db_items = S.p(root.get_node_or_null("EquipmentDB"), "_items", {})
	var hists := {"trigger_type": {}, "trigger_effect": {}, "trigger_status_id": {}, "trigger2_effect": {},
		"start_status": {}, "grants_status_on_hit": {}}
	var secs := {}
	if typeof(db_items) == TYPE_DICTIONARY:
		for it in db_items.values():
			if not S.is_gear(it):
				continue
			for f in hists:
				var v := str(S.p(it, f, ""))
				if v != "":
					hists[f][v] = hists[f].get(v, 0) + 1
			var tt := str(S.p(it, "trigger_type", ""))
			if tt != "" and secs.size() < 40:
				var key := "%s/%s" % [tt, str(S.p(it, "trigger_effect", ""))]
				if not secs.has(key):
					secs[key] = "%s: amount=%s (%s) secs=%s chance=%s status=%s" % [
						S.p(it, "display_name"), str(S.p(it, "trigger_amount")), type_string(typeof(S.p(it, "trigger_amount"))),
						str(S.p(it, "trigger_seconds")), str(S.p(it, "trigger_chance")), str(S.p(it, "trigger_status_id"))]
	for f in hists:
		lines.append("%s: %s" % [f, str(hists[f])])
	lines.append("")
	lines.append("trigger samples (type/effect):")
	for k in secs:
		lines.append("  %s -> %s" % [k, secs[k]])
	lines.append("")
	lines.append("equipped (%s):" % snap["equip_source"])
	for it in snap["equipped"]:
		lines.append("  %s id=%s slot=%s type=%s level=%s" % [S.p(it, "display_name"), S.p(it, "id"), S.p(it, "slot"), S.p(it, "item_type"), S.p(it, "level")])
	lines.append("Engine.time_scale=%s, measured sweep=%s" % [str(Engine.time_scale), str(sweep_period())])
	var file := FileAccess.open(OS.get_executable_path().get_base_dir().path_join("dbo_debug.txt"), FileAccess.WRITE)
	if file:
		file.store_string("\n".join(lines) + "\n")
