extends CanvasLayer
# Overlay panels. Highlights pass mouse input through to the game.

const I18n = preload("res://dbo/i18n.gd")

const CORNERS := [
	Control.PRESET_TOP_RIGHT, Control.PRESET_BOTTOM_RIGHT,
	Control.PRESET_BOTTOM_LEFT, Control.PRESET_TOP_LEFT,
]
const HELP_SECONDS := 6.0
const WIDTH := 430.0
const HOVER_WIDTH := 400.0
const ADV_TIP_WIDTH := 320.0


## Full-screen layer that draws highlight boxes around shop cards,
## plus a line from the overlay row you point at to its card.
class Marks extends Control:
	var marks: Array = []   # [{card: Control, color: Color, text: String}]
	var active := -1
	var anchor := Vector2.ZERO
	var link_on := false     # scaling-panel row hovered: box + line to the item on the board
	var link_rect := Rect2()
	var link_anchor := Vector2.ZERO
	var badge_rects := {}    # mark index -> Rect2 of its text badge (for hover checks)
	var multi: Array = []    # badge hovered: rects of the items it talks about
	var tag_links: Array = []  # hovered item looks for a type: [{anchor: Control, targets: [Control], color}]
	var multi_anchor := Vector2.ZERO
	var font_scale := 1.0

	func _draw() -> void:
		_draw_link()
		var font := get_theme_default_font()
		var fs := roundi(get_theme_default_font_size() * font_scale)
		for i in marks.size():
			var m = marks[i]
			if m.has("pos"):  # free-standing badge (e.g. forge odds), centred on pos
				var t: String = m["text"]
				var tsz := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
				var tp: Vector2 = m["pos"] - Vector2(tsz.x / 2.0 + 4.0, tsz.y + 4.0)
				if m.get("left", false):  # left-aligned at pos instead of centred
					tp = m["pos"] - Vector2(4.0, tsz.y + 4.0)
				elif m.get("right", false):  # right edge at pos (e.g. build badges on a card's top-right corner)
					tp = m["pos"] - Vector2(tsz.x + 4.0, tsz.y + 4.0)
				badge_rects[i] = Rect2(tp, tsz + Vector2(8, 4))
				var base := tp + Vector2(4, font.get_ascent(fs) + 2)
				if m.get("plain", false):
					# No box: just text with a dark outline so it reads on any background.
					draw_string_outline(font, base, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, 0.85))
				else:
					draw_rect(Rect2(tp, tsz + Vector2(8, 4)), Color(0.04, 0.04, 0.07, 0.9))
				draw_string(font, base, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, m["color"])
				continue
			var r := card_rect(m["card"])
			if r.size == Vector2.ZERO or (m.get("hover_only", false) and i != active):
				continue
			var col: Color = m["color"]
			if active >= 0 and i != active:
				col.a = 0.35
			if m.has("fill"):
				# Stand out between the game's own outlines: filled + thick.
				draw_rect(r, m["fill"])
				draw_rect(r, col, false, 4.0)
			else:
				draw_rect(r.grow(4), col, false, 3.0 if i == active else 2.0)
			var label: String = m["text"]
			var ts := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
			var bp := r.position + Vector2(-4, -ts.y - 10)
			if m.get("badge_at_bottom", false):
				bp = Vector2(r.get_center().x - ts.x / 2.0 - 4.0, r.end.y - ts.y / 2.0)
			draw_rect(Rect2(bp, ts + Vector2(8, 4)), Color(0.04, 0.04, 0.07, 0.9 * col.a))
			draw_string(font, bp + Vector2(4, font.get_ascent(fs) + 2), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
			if i == active:
				var target := Vector2(clampf(anchor.x, r.position.x, r.end.x), clampf(anchor.y, r.position.y, r.end.y))
				draw_line(anchor, target, col, 2.0, true)
				draw_circle(anchor, 4.0, col)
				draw_circle(target, 4.0, col)

	func _draw_link() -> void:
		for tl in tag_links:
			var a = tl["anchor"]
			if not (a is Control) or not is_instance_valid(a) or not a.is_visible_in_tree():
				continue
			var ap: Vector2 = (a.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, a.size)).get_center()
			var tc: Color = tl["color"]
			for t in tl["targets"]:
				var tr := card_rect(t)
				if tr.size == Vector2.ZERO:
					continue
				draw_rect(tr.grow(2), tc, false, 3.0)
				var tp := Vector2(clampf(ap.x, tr.position.x, tr.end.x), clampf(ap.y, tr.position.y, tr.end.y))
				draw_line(ap, tp, tc, 2.0, true)
				draw_circle(tp, 4.0, tc)
			draw_circle(ap, 4.0, tc)
		var col2 := Color("#e8c060")
		for r2 in multi:
			draw_rect(r2.grow(4), col2, false, 3.0)
			var tgt := Vector2(clampf(multi_anchor.x, r2.position.x, r2.end.x), clampf(multi_anchor.y, r2.position.y, r2.end.y))
			draw_line(multi_anchor, tgt, col2, 2.0, true)
			draw_circle(tgt, 4.0, col2)
		if not multi.is_empty():
			draw_circle(multi_anchor, 4.0, col2)
		if not link_on or link_rect.size == Vector2.ZERO:
			return
		var col := Color("#e8c060")
		draw_rect(link_rect.grow(4), col, false, 3.0)
		var target := Vector2(clampf(link_anchor.x, link_rect.position.x, link_rect.end.x),
			clampf(link_anchor.y, link_rect.position.y, link_rect.end.y))
		draw_line(link_anchor, target, col, 2.0, true)
		draw_circle(link_anchor, 4.0, col)
		draw_circle(target, 4.0, col)

	static func card_rect(c) -> Rect2:
		if typeof(c) == TYPE_RECT2:
			return c
		if c == null or not is_instance_valid(c) or not (c is Control) or not c.is_visible_in_tree():
			return Rect2()
		return c.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, c.size)


class InventoryGhost extends Control:
	const ADD := Color("#73eba3")
	const MOVE := Color("#72d8ff")
	const KEEP := Color("#c4d2da")
	const REMOVE := Color("#ff8b89")

	var grid: Control
	var geometry := {}
	var result := {}

	func _process(_delta: float) -> void:
		if visible and not result.is_empty():
			queue_redraw()

	func _draw() -> void:
		if result.is_empty() or not is_instance_valid(grid) or not grid.is_visible_in_tree():
			return
		var projection := get_global_transform_with_canvas().affine_inverse() * grid.get_global_transform_with_canvas()
		var pitch: Vector2 = geometry["cell"]
		var origin: Vector2 = geometry["origin"]
		var font := get_theme_default_font()
		for placement in result["placements"]:
			var color := KEEP
			match placement["change"]:
				"add": color = ADD
				"move": color = MOVE
			for cell in placement["cells"]:
				var rect := projection * Rect2(origin + Vector2(cell) * pitch, pitch)
				draw_rect(rect.grow(-1), Color(color, 0.13 if color == KEEP else 0.32))
				draw_rect(rect.grow(-1), Color(color, 0.7), false, 1.0)
			if placement.has("move_number"):
				var cell: Vector2i = placement["cells"][0]
				var rect := projection * Rect2(origin + Vector2(cell) * pitch, pitch)
				var text := "%d" % placement["move_number"]
				var size := clampi(roundi(rect.size.y * 0.55), 10, 20)
				var baseline := rect.position + Vector2(4, font.get_ascent(size) + 2)
				draw_string_outline(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color.BLACK)
				draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
		for placement in result["removed"]:
			for cell in placement["cells"]:
				var rect := (projection * Rect2(origin + Vector2(cell) * pitch, pitch)).grow(-3)
				var corner := rect.position + Vector2(0, rect.size.y)
				draw_line(corner, corner + Vector2(rect.size.x * 0.34, -rect.size.y * 0.34), REMOVE, 3.0, true)


var _sort_ghost: InventoryGhost
var _sort_panel: PanelContainer
var _sort_status: Label
var _sort_moves: RichTextLabel
var _sort_apply: Button
var apply_pressed := Callable()   # set by main.gd; runs the 1-click Apply


var corner := 0
var font_scale := 1.0        # settings: text size
var _base_fs := 0
var battle_enabled := true   # settings: battle panel on/off
var scaling_enabled := true  # settings: growing-items list on/off
var _panel: PanelContainer
var _help: RichTextLabel
var _body: RichTextLabel
var _rows: VBoxContainer
var _tail: RichTextLabel
var _hover_panel: PanelContainer
var _hover: RichTextLabel
var _adv_tip_panel: PanelContainer
var _adv_tip: RichTextLabel
var _adv_tip_anchor: Control
var _adv_tip_avoid := Rect2()
var _marks: Marks
var _battle_panel: PanelContainer
var _scale_panel: PanelContainer
var _scale_rows: VBoxContainer
var _scale_targets: Array = []
var _battle: RichTextLabel
var _help_left := HELP_SECONDS
# F1 stats list (beside the inventory)
var _stats_panel: PanelContainer
var _stats_title: RichTextLabel
var _stats_box: VBoxContainer
var _stats_targets: Array = []
var _stats_anchor := Rect2()
var _stats_hot := -1



func _init() -> void:
	layer = 120
	_panel = _make_panel()
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 6)
	_panel.add_child(box)
	_help = _label(WIDTH)
	_body = _label(WIDTH)
	_rows = VBoxContainer.new()
	_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rows.add_theme_constant_override("separation", 2)
	_tail = _label(WIDTH)
	for c in [_help, _body, _rows, _tail]:
		box.add_child(c)
	add_child(_panel)

	_hover_panel = _make_panel()
	_hover = _label(HOVER_WIDTH)
	_hover_panel.add_child(_hover)
	add_child(_hover_panel)

	_adv_tip_panel = _make_panel()
	_adv_tip = _label(ADV_TIP_WIDTH)
	_adv_tip_panel.add_child(_adv_tip)
	_adv_tip_panel.visible = false
	add_child(_adv_tip_panel)

	# Scaling items panel, sits under the main panel.
	_scale_panel = _make_panel()
	var sbox := VBoxContainer.new()
	sbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sbox.add_theme_constant_override("separation", 2)
	var title := _label(WIDTH)
	title.text = "[b]SCALING ITEMS[/b]"
	sbox.add_child(title)
	_scale_rows = VBoxContainer.new()
	_scale_rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sbox.add_child(_scale_rows)
	_scale_panel.add_child(sbox)
	_scale_panel.visible = false
	add_child(_scale_panel)

	# Small battle panel, top centre: sudden-death timer + win/lose estimate.
	_battle_panel = _make_panel()
	_battle = _label(380.0)
	_battle_panel.add_child(_battle)
	_battle_panel.visible = false
	add_child(_battle_panel)

	# F1: the full stat list.
	_stats_panel = _make_panel()
	var stv := VBoxContainer.new()
	stv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stv.add_theme_constant_override("separation", 2)
	_stats_title = _label(360.0)
	stv.add_child(_stats_title)
	_stats_box = VBoxContainer.new()
	_stats_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stats_box.add_theme_constant_override("separation", 0)
	stv.add_child(_stats_box)
	_stats_panel.add_child(stv)
	_stats_panel.visible = false
	add_child(_stats_panel)

	# Added last so highlight boxes and lines draw on top of the panels.
	_marks = Marks.new()
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_marks)

	_init_sort_preview()


func _init_sort_preview() -> void:
	_sort_ghost = InventoryGhost.new()
	_sort_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sort_ghost)

	_sort_panel = _make_panel()
	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sort_panel.add_child(content)

	var title := Label.new()
	title.text = "Inventory preview (F6 to clear)"
	content.add_child(title)

	_sort_status = Label.new()
	_sort_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_sort_status)
	_sort_moves = RichTextLabel.new()
	_sort_moves.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_sort_moves)
	_sort_apply = Button.new()
	_sort_apply.text = "Apply (Shift+F6)"
	_sort_apply.tooltip_text = "Move the pieces as shown, using the game's own inventory actions. Solo-PvE only."
	_sort_apply.focus_mode = Control.FOCUS_NONE
	_sort_apply.pressed.connect(_on_apply_pressed)
	content.add_child(_sort_apply)
	add_child(_sort_panel)
	clear_sort()


func show_sort(grid: Control, geometry: Dictionary, result: Dictionary, searching := false) -> void:
	_sort_panel.show()
	_sort_ghost.grid = grid
	_sort_ghost.geometry = geometry
	var ready := result.has("placements")
	_sort_ghost.result = result if ready else {}
	_sort_ghost.visible = ready
	var moves: PackedStringArray = result.get("moves", PackedStringArray())
	_sort_moves.visible = not moves.is_empty()
	_sort_apply.visible = ready and not moves.is_empty()
	if searching:
		_sort_status.text = "Searching inventory…"
	elif ready:
		_sort_status.text = "Estimated power %+.1f   ·   Items %+d" % [result["score_delta"], result["item_delta"]]
		if _sort_moves.visible:
			_sort_status.text += "\nGreen: add   ·   Blue: move   ·   Red: stow"
			_sort_moves.text = "\n".join(moves)
			_sort_moves.scroll_to_line(0)
		else:
			_sort_status.text += "\nNo improvement found within the search budget."
	else:
		_sort_status.text = result.get("error", "")
	_sort_panel.reset_size()
	_place_sort()


func _on_apply_pressed() -> void:
	if apply_pressed.is_valid():
		apply_pressed.call()


## Short message under the preview without dropping it (e.g. why Apply is blocked).
func sort_notice(text: String) -> void:
	if not _sort_panel.visible:
		return
	_sort_status.text = text
	_sort_panel.reset_size()
	_place_sort()


func clear_sort() -> void:
	_sort_panel.hide()
	_sort_ghost.hide()
	_sort_ghost.grid = null
	_sort_ghost.result = {}
	_sort_ghost.queue_redraw()


func _place_sort() -> void:
	if not _sort_panel.visible:
		return
	var screen := get_viewport().get_visible_rect().size
	var grid_rect := Marks.card_rect(_sort_ghost.grid)
	var width := clampf(screen.x - 16.0, 0.0, 350.0)
	var move_height := minf(minf(170.0, screen.y * 0.28), _sort_moves.text.get_slice_count("\n") * 45.0)
	if _sort_panel.custom_minimum_size.x != width or _sort_moves.custom_minimum_size.y != move_height:
		_sort_panel.custom_minimum_size.x = width
		_sort_moves.custom_minimum_size.y = move_height
		_sort_panel.reset_size()
	var panel_size := _sort_panel.size
	var target := Vector2(grid_rect.end.x + 8.0, grid_rect.position.y)
	if grid_rect.size == Vector2.ZERO:
		target = Vector2(screen.x - panel_size.x - 8.0, screen.y - panel_size.y - 8.0)
	elif target.x + panel_size.x > screen.x - 8.0:
		target.x = grid_rect.position.x - panel_size.x - 8.0
		if target.x < 8.0:
			target = Vector2(grid_rect.position.x, grid_rect.end.y + 8.0)
			if target.y + panel_size.y > screen.y - 8.0:
				target.y = grid_rect.position.y - panel_size.y - 8.0
	_sort_panel.position = target.clamp(Vector2(8, 8), (screen - panel_size - Vector2(8, 8)).max(Vector2(8, 8)))


func _ready() -> void:
	_marks.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	set_font_scale(font_scale)
	get_viewport().size_changed.connect(place)
	place()


func _make_panel() -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.04, 0.07, 0.85)
	sb.border_color = Color(0.85, 0.68, 0.3, 0.6)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(10)
	pc.add_theme_stylebox_override("panel", sb)
	return pc


func _label(width: float) -> RichTextLabel:
	var l := RichTextLabel.new()
	l.set_meta("dbo_w", width)
	l.bbcode_enabled = true
	l.fit_content = true
	l.scroll_active = false
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(width, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_fs(l)
	return l


## Text size setting: scales every overlay label (and its width) plus the board labels.
func set_font_scale(f: float) -> void:
	font_scale = clampf(f, 0.6, 2.0)
	for l in find_children("*", "RichTextLabel", true, false):
		if l.has_meta("dbo_w"):
			_apply_fs(l)
	_marks.font_scale = font_scale
	_marks.queue_redraw()
	for pnl in [_panel, _hover_panel, _adv_tip_panel, _scale_panel, _battle_panel, _stats_panel]:
		pnl.reset_size()
	if is_inside_tree():
		place.call_deferred()


func _apply_fs(l: RichTextLabel) -> void:
	if _base_fs <= 0:
		if not l.is_inside_tree():
			return
		_base_fs = l.get_theme_font_size("normal_font_size")
	var fs := roundi(_base_fs * font_scale)
	for k in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size", "mono_font_size"]:
		l.add_theme_font_size_override(k, fs)
	l.custom_minimum_size.x = float(l.get_meta("dbo_w", WIDTH)) * font_scale


func _put_text(l: RichTextLabel, text: String) -> bool:
	l.visible = text != ""
	if l.text == text:
		return false
	l.text = text
	return true


## help: header line. body: main section. rows: one string per shop row.
## tail: below the shop. hover: the side panel (empty = hidden).
func render(help: String, body: String, rows: Array, tail: String, hover: String) -> void:
	var changed := _put_text(_help, help if _help_left > 0.0 else "")
	changed = _put_text(_body, body) or changed
	changed = _put_text(_tail, tail) or changed
	while _rows.get_child_count() < rows.size():
		_rows.add_child(_label(WIDTH))
	for i in _rows.get_child_count():
		var l: RichTextLabel = _rows.get_child(i)
		changed = _put_text(l, rows[i] if i < rows.size() else "") or changed
	_rows.visible = not rows.is_empty()
	_hover_panel.visible = hover != ""
	changed = _put_text(_hover, hover) or changed
	if changed:
		_panel.reset_size()
		place.call_deferred()


## Rows of the scaling panel, and the board control each row points at.
func render_scaling(rows: Array, targets: Array) -> void:
	if not scaling_enabled:
		rows = []
		targets = []
	_scale_targets = targets
	var vis: bool = not rows.is_empty()
	var changed: bool = _scale_panel.visible != vis
	_scale_panel.visible = vis
	while _scale_rows.get_child_count() < rows.size():
		_scale_rows.add_child(_label(WIDTH))
	for i in _scale_rows.get_child_count():
		var l: RichTextLabel = _scale_rows.get_child(i)
		changed = _put_text(l, rows[i] if i < rows.size() else "") or changed
	if changed:
		_scale_panel.reset_size()
		place.call_deferred()


func render_battle(text: String) -> void:
	if not battle_enabled:
		text = ""
	_battle_panel.visible = text != ""
	if _battle.text != text:
		_battle.text = text
		_battle_panel.reset_size()
	if _battle_panel.visible and is_inside_tree():
		var vp := get_viewport().get_visible_rect().size
		var sz := _battle_panel.get_combined_minimum_size()
		_battle_panel.size = sz
		_battle_panel.position = Vector2((vp.x - sz.x) / 2.0, 12.0)


func render_adv_tooltip(text: String, anchor: Control, avoid_rect := Rect2()) -> void:
	if text == "" or anchor == null or not is_instance_valid(anchor):
		_adv_tip_panel.visible = false
		_adv_tip_anchor = null
		return
	_adv_tip_anchor = anchor
	_adv_tip_avoid = avoid_rect
	_adv_tip_panel.visible = true
	if _put_text(_adv_tip, text):
		_adv_tip_panel.reset_size()
	_place_adv_tip()


func _place_adv_tip() -> void:
	if not _adv_tip_panel.visible or not is_inside_tree():
		return
	if _adv_tip_anchor == null or not is_instance_valid(_adv_tip_anchor):
		_adv_tip_panel.visible = false
		return
	var ar := Marks.card_rect(_adv_tip_anchor)
	if ar.size == Vector2.ZERO:
		_adv_tip_panel.visible = false
		return
	var vp := get_viewport().get_visible_rect().size
	var sz := _adv_tip_panel.get_combined_minimum_size()
	_adv_tip_panel.size = sz
	var right_pos := Vector2(ar.end.x + 12.0, ar.position.y)
	var left_pos := Vector2(ar.position.x - sz.x - 12.0, ar.position.y)
	var right_rect := Rect2(right_pos, sz)
	var left_rect := Rect2(left_pos, sz)
	var has_avoid := _adv_tip_avoid.size != Vector2.ZERO
	var right_fits := right_rect.end.x <= vp.x - 8.0
	var left_fits := left_rect.position.x >= 8.0
	var right_clear := right_fits and (not has_avoid or not right_rect.intersects(_adv_tip_avoid))
	var left_clear := left_fits and (not has_avoid or not left_rect.intersects(_adv_tip_avoid))
	var pos := right_pos
	if right_clear:
		pos = right_pos
	elif left_clear:
		pos = left_pos
	elif right_fits:
		pos = right_pos
	elif left_fits:
		pos = left_pos
	var max_pos := (vp - sz - Vector2(8.0, 8.0)).max(Vector2(8.0, 8.0))
	_adv_tip_panel.position = pos.clamp(Vector2(8.0, 8.0), max_pos)


## Main panel only appears on shop/loot screens; the hover panel appears on its own.
func set_main_visible(v: bool) -> void:
	if _panel.visible != v:
		_panel.visible = v
		place.call_deferred()


func set_tag_links(links: Array) -> void:
	_marks.tag_links = links
	_marks.queue_redraw()


func set_marks(marks: Array) -> void:
	_marks.marks = marks
	_marks.badge_rects = {}
	if marks.is_empty():
		_marks.active = -1
	_marks.queue_redraw()


func flash_help() -> void:
	_help_left = HELP_SECONDS


func next_corner() -> void:
	corner = (corner + 1) % CORNERS.size()
	place()


var _last_real := 0.0


func _process(_delta: float) -> void:
	_place_sort()
	if _adv_tip_panel.visible:
		_place_adv_tip()
	# Real time, not game time: the game sets time_scale to 0 while paused.
	var now := Time.get_ticks_msec() / 1000.0
	var delta := clampf(now - _last_real, 0.0, 0.5) if _last_real > 0.0 else 0.0
	_last_real = now
	if not visible:
		return
	if _help_left > 0.0:
		_help_left -= delta
		if _help_left <= 0.0:
			_help.visible = false
			_panel.reset_size()
			place.call_deferred()
	var mp := get_viewport().get_mouse_position()
	_update_link(mp)
	_update_badge_hover(mp)
	if not _marks.tag_links.is_empty():
		_marks.queue_redraw()
	if _marks.marks.is_empty():
		return
	# Which shop row is the mouse over? (reading only, no input is consumed)
	var active := -1
	for i in _rows.get_child_count():
		var row: Control = _rows.get_child(i)
		var r := row.get_global_rect()
		if row.visible and r.has_point(mp):
			active = i
			var x := r.position.x - 6.0 if corner <= 1 else r.end.x + 6.0
			_marks.anchor = Vector2(x, r.get_center().y)
			break
	_marks.active = active if active < _marks.marks.size() else -1
	_marks.queue_redraw()


## Pointing at a badge that names items (e.g. the fusion suggestion) outlines those items.
func _update_badge_hover(mp: Vector2) -> void:
	var had := not _marks.multi.is_empty()
	_marks.multi = []
	for i in _marks.marks.size():
		var m = _marks.marks[i]
		if not m.has("targets") or not _marks.badge_rects.has(i):
			continue
		var br: Rect2 = _marks.badge_rects[i]
		if br.has_point(mp):
			for t in m["targets"]:
				if t is Control and is_instance_valid(t) and t.is_visible_in_tree():
					_marks.multi.append(t.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, t.size))
			_marks.multi_anchor = Vector2(br.get_center().x, br.end.y)
			break
	if _marks.multi.is_empty():
		_update_stats_hover(mp)
	if had or not _marks.multi.is_empty():
		_marks.queue_redraw()


## F1 list: pointing at a stat outlines (and links) the items that affect it.
func _update_stats_hover(mp: Vector2) -> void:
	var hot := -1
	if _stats_panel.visible:
		for i in _stats_box.get_child_count():
			var row: Control = _stats_box.get_child(i)
			if row.visible and row.get_global_rect().has_point(mp):
				hot = i
				var r := row.get_global_rect()
				_marks.multi_anchor = Vector2(r.end.x + 6.0, r.get_center().y)
				if i < _stats_targets.size():
					for t in _stats_targets[i]:
						if t is Control and is_instance_valid(t) and t.is_visible_in_tree():
							_marks.multi.append(t.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, t.size))
				break
	if hot != _stats_hot:
		if _stats_hot >= 0 and _stats_hot < _stats_box.get_child_count():
			(_stats_box.get_child(_stats_hot) as CanvasItem).modulate = Color.WHITE
		if hot >= 0:
			(_stats_box.get_child(hot) as CanvasItem).modulate = Color(1.0, 0.9, 0.6)
		_stats_hot = hot


## F1: rows = [[label, value, [item controls]], …] (empty = hidden). anchor = the
## game's inventory sidebar, the list goes right of it.
func render_stats(title: String, rows: Array, anchor: Rect2) -> void:
	_stats_panel.visible = not rows.is_empty()
	if rows.is_empty():
		_stats_targets = []
		return
	_stats_anchor = anchor
	var changed := _put_text(_stats_title, title)
	while _stats_box.get_child_count() < rows.size():
		var hb := HBoxContainer.new()
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(_label(220.0))
		hb.add_child(_label(140.0))
		_stats_box.add_child(hb)
	_stats_targets = []
	for i in _stats_box.get_child_count():
		var hb: Control = _stats_box.get_child(i)
		hb.visible = i < rows.size()
		if not hb.visible:
			continue
		var r: Array = rows[i]
		var linked: bool = not r[2].is_empty()
		var col := "#ffffff" if linked else "#9a9a9a"
		changed = _put_text(hb.get_child(0) as RichTextLabel, "[color=%s]%s[/color]" % [col, str(r[0]).replace("[", "[lb]")]) or changed
		changed = _put_text(hb.get_child(1) as RichTextLabel, "[right][color=%s]%s[/color][/right]" % [col, str(r[1]).replace("[", "[lb]")]) or changed
		_stats_targets.append(r[2])
	if changed:
		_stats_panel.reset_size()
	_place_side()


func _place_side() -> void:
	if not is_inside_tree():
		return
	var vp := get_viewport().get_visible_rect().size
	if _stats_panel.visible:
		var ss := _stats_panel.get_combined_minimum_size()
		_stats_panel.size = ss
		var x := _stats_anchor.end.x + 8.0 if _stats_anchor.size.x > 0.0 else 12.0
		var y := _stats_anchor.position.y if _stats_anchor.size.x > 0.0 else 80.0
		_stats_panel.position = Vector2(clampf(x, 0.0, maxf(0.0, vp.x - ss.x)), clampf(y, 0.0, maxf(0.0, vp.y - ss.y)))



func _update_link(mp: Vector2) -> void:
	var was := _marks.link_on
	_marks.link_on = false
	if _scale_panel.visible:
		for i in _scale_rows.get_child_count():
			var row: Control = _scale_rows.get_child(i)
			var r := row.get_global_rect()
			if row.visible and r.has_point(mp) and i < _scale_targets.size():
				var t = _scale_targets[i]
				if t is Control and is_instance_valid(t) and t.is_visible_in_tree():
					_marks.link_rect = t.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, t.size)
					_marks.link_anchor = Vector2(r.position.x - 6.0 if corner <= 1 else r.end.x + 6.0, r.get_center().y)
					_marks.link_on = true
				break
	if was or _marks.link_on:
		_marks.queue_redraw()


func place() -> void:
	var preset = CORNERS[corner]
	var right := corner <= 1
	var bottom := corner == 1 or corner == 2
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN if right else Control.GROW_DIRECTION_END
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN if bottom else Control.GROW_DIRECTION_END
	_panel.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, 12)
	# Hover panel sits beside the main panel (towards the screen centre),
	# aligned to its top (or bottom), so the main panel never jumps.
	var hs := _hover_panel.get_combined_minimum_size()
	_hover_panel.size = hs
	var vp := get_viewport().get_visible_rect().size if is_inside_tree() else Vector2.ZERO
	var x: float
	var y: float
	if _panel.visible:
		x = _panel.position.x - hs.x - 8.0 if right else _panel.position.x + _panel.size.x + 8.0
		y = _panel.position.y if not bottom else _panel.position.y + _panel.size.y - hs.y
	else:
		# Main panel hidden: hover panel takes the corner itself.
		x = vp.x - hs.x - 12.0 if right else 12.0
		y = 12.0 if not bottom else vp.y - hs.y - 12.0
	_hover_panel.position = Vector2(x, y)
	if _scale_panel.visible:
		var ss := _scale_panel.get_combined_minimum_size()
		_scale_panel.size = ss
		var sx := _panel.position.x + _panel.size.x - ss.x if right else _panel.position.x
		var sy := _panel.position.y + _panel.size.y + 8.0 if not bottom else _panel.position.y - ss.y - 8.0
		_scale_panel.position = Vector2(sx, sy)


## Settings: one flyout for the game's main menu and the in-game DBO button.
## This is the only part of the overlay that takes clicks.
class SettingsLayer extends CanvasLayer:
	# [key, label, indent] – "@corner" / "@size" are cycle buttons, "-" a separator.
	const GENERAL := [
		["shown", "Show overlay  (F8)"],
		["@corner", ""],
		["@size", ""],
		["@lang", ""],
		["compact", "Short text (scores only)"],
		["scores", "Item scores on hover (no advice)"],
		["score_badges", "Score on every item card"],
		["adv_tooltip", ""],
		["-", ""],
		["predict", "Battle prediction"],
		["auto_battle_start", "Auto-Battle-Start"],
		["auto_collect", "Auto-Collect drops (CLAIM ALL)"],
		["auto_pick", "Smart Auto-Pick (BEST option)"],
		["auto_continue", "Auto-Continue after loot"],
		["sudden", "Sudden death timer"],
		["scaling", "Scaling items list"],
		["wheel", "Wheel of fortune odds"],
		["gamble", "Gambler's forge odds"],
		["char_select", "Character select stat ranges"],
		["-", ""],
		["build_enabled", "Build highlighting"],
		["@build_controls", ""],
	]
	const RECS := [
		["recs", "All recommendations"],
		["-", ""],
		["rec_path", ""],
		["shop", "Shop best buys"],
		["afford_only", "only items I can afford", 1],
		["loot", "Loot"],
		["weakest", "Weakest item"],
		["hover", "Item comparison on hover"],
		["gems", "Gem placement"],
		["fusion", "Fusion forge"],
		["attune", "Affinity forge"],
		["mega", "Mega forge"],
		["altar", "Upgrade altar"],
		["dismantle", "Dismantling bench"],
		["sanctify", "Sanctifying altar"],
		["curse", "Cursed shrine"],
		["rune", "Runic pedestal"],
	]
	const DEBUG := [
		["debug_dump", "F9 state dumps (dbo_dump_f9_*.txt)"],
		["debug_file", "Debug file per run (dbo_debug.txt)"],
	]
	const CORNER_NAMES := ["Top right", "Bottom right", "Bottom left", "Top left"]
	const SIZES := [[0.85, "Small"], [1.0, "Normal"], [1.15, "Large"], [1.3, "Huge"]]
	const ANCHOR_NAME := "CrawlReportBugButton"

	var changed: Callable  # (key: String, value)
	var reset_stats_pressed: Callable
	var export_game_data_pressed: Callable
	var _btn: Button
	var _main_menu_btn: Button
	var _main_menu_open := false
	var _find_main_menu_at := 0.0
	var _auto_battle_label: Label
	var _auto_hint_label: Label
	var _export_status: Label
	var _export_status_until := 0
	var _blocker: Control
	var _fly: PanelContainer
	var _search: LineEdit
	var _no_search_results: Label
	var _tabs: HBoxContainer
	var _settings_scroll: ScrollContainer
	var _pages_box: VBoxContainer
	var _searching := false
	var _search_hidden: Array[Control] = []
	var _pages: Array = []
	var _tab_btns: Array = []
	var _tab_keys := ["tab_general", "tab_recs", "tab_advanced", "tab_debug"]
	var _checks := {}
	var _corner_btn: Button
	var _size_btn: Button
	var _lang_btn: Button
	var _adv_lang_btn: Button
	var _adv_tip_cb: CheckBox
	var _reset_stats_btn: Button
	var _adv_hdr_lbls: Array = []
	var _adv_scroll: ScrollContainer
	var _adv_rows: VBoxContainer
	var _adv_empty_lbl: Label
	var _build_status: Label
	var _clear_build_btn: Button
	var _vals := {}
	var _anchor = null      # the game's REPORT BUG button
	var _styled_from = null
	var _find_t := 99.0
	var _last_real := 0.0

	func _init() -> void:
		layer = 121
		_auto_battle_label = _hint_label()
		_auto_hint_label = _hint_label()

		_blocker = Control.new()
		_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
		_blocker.visible = false
		_blocker.gui_input.connect(_on_block_input)
		add_child(_blocker)

		_btn = Button.new()
		_btn.text = "DBO"
		_btn.focus_mode = Control.FOCUS_NONE
		_btn.visible = false
		_btn.pressed.connect(_toggle)
		add_child(_btn)

		_fly = PanelContainer.new()
		_fly.mouse_filter = Control.MOUSE_FILTER_STOP
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.04, 0.04, 0.07, 0.96)
		sb.border_color = Color(0.85, 0.68, 0.3, 0.8)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(6)
		sb.set_content_margin_all(12)
		_fly.add_theme_stylebox_override("panel", sb)
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 6)
		_fly.add_child(box)

		_search = LineEdit.new()
		_search.clear_button_enabled = true
		_search.text_changed.connect(_on_search_changed)
		box.add_child(_search)

		_tabs = HBoxContainer.new()
		_tabs.add_theme_constant_override("separation", 6)
		box.add_child(_tabs)
		for i in _tab_keys.size():
			var tb := Button.new()
			tb.text = I18n.t(_tab_keys[i])
			tb.toggle_mode = true
			tb.focus_mode = Control.FOCUS_NONE
			tb.pressed.connect(_show_tab.bind(i, true))
			_tabs.add_child(tb)
			_tab_btns.append(tb)
		box.add_child(HSeparator.new())
		_settings_scroll = ScrollContainer.new()
		_settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		box.add_child(_settings_scroll)
		_pages_box = VBoxContainer.new()
		_pages_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_settings_scroll.add_child(_pages_box)
		for list in [GENERAL, RECS]:
			var page := VBoxContainer.new()
			page.add_theme_constant_override("separation", 2)
			for it in list:
				_add_entry(page, it)
			_pages_box.add_child(page)
			_pages.append(page)
		var adv_page := _build_advanced_page()
		_pages_box.add_child(adv_page)
		_pages.append(adv_page)
		var dbg_page := VBoxContainer.new()
		dbg_page.add_theme_constant_override("separation", 2)
		for it in DEBUG:
			_add_entry(dbg_page, it)
		var export_btn := _cycle_button(_on_export_game_data_pressed)
		export_btn.text = "Export Game Data (Shift+F8)"
		dbg_page.add_child(export_btn)
		_pages_box.add_child(dbg_page)
		_pages.append(dbg_page)
		_no_search_results = Label.new()
		_no_search_results.hide()
		_pages_box.add_child(_no_search_results)
		box.add_child(HSeparator.new())
		var keys := Label.new()
		keys.text = "Alt: show alternatives\nShift: show full text\nCtrl: temporarily hide overlay\nF1: stats list\nF6: optimize inventory / clear preview\nShift+F6: apply preview (Solo-PvE)"
		keys.add_theme_color_override("font_color", Color("#8a8a8a"))
		box.add_child(keys)
		_fly.visible = false
		add_child(_fly)
		_export_status = _hint_label()
		_show_tab(0, false)

	func _add_entry(page: VBoxContainer, it: Array) -> void:
		var key: String = it[0]
		if key == "-":
			page.add_child(HSeparator.new())
		elif key == "@corner":
			_corner_btn = _cycle_button(_next_corner)
			page.add_child(_corner_btn)
		elif key == "@size":
			_size_btn = _cycle_button(_next_size)
			page.add_child(_size_btn)
		elif key == "@lang":
			_lang_btn = _cycle_button(_next_lang)
			page.add_child(_lang_btn)
		elif key == "@build_controls":
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 6)
			var paste := Button.new()
			paste.text = "Paste Build Code"
			paste.focus_mode = Control.FOCUS_NONE
			paste.pressed.connect(_paste_build)
			row.add_child(paste)
			_clear_build_btn = Button.new()
			_clear_build_btn.text = "Clear"
			_clear_build_btn.focus_mode = Control.FOCUS_NONE
			_clear_build_btn.pressed.connect(_set_val.bind("build_code", ""))
			row.add_child(_clear_build_btn)
			page.add_child(row)
			_build_status = Label.new()
			_build_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_build_status.custom_minimum_size.x = 320
			page.add_child(_build_status)
			set_build_status("No build loaded", Color("#8a8a8a"))
		else:
			var cb := CheckBox.new()
			cb.text = it[1]
			cb.focus_mode = Control.FOCUS_NONE
			cb.toggled.connect(_on_toggled.bind(key))
			if it.size() > 2:
				var m := MarginContainer.new()
				m.add_theme_constant_override("margin_left", 28 * int(it[2]))
				m.add_child(cb)
				page.add_child(m)
			else:
				page.add_child(cb)
			_checks[key] = cb

	func _build_advanced_page() -> VBoxContainer:
		var page := VBoxContainer.new()
		page.add_theme_constant_override("separation", 6)

		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 8)
		_adv_lang_btn = _cycle_button(_next_lang)
		top.add_child(_adv_lang_btn)
		_adv_tip_cb = CheckBox.new()
		_adv_tip_cb.focus_mode = Control.FOCUS_NONE
		_adv_tip_cb.toggled.connect(_on_toggled.bind("adv_tooltip"))
		top.add_child(_adv_tip_cb)
		_reset_stats_btn = Button.new()
		_reset_stats_btn.focus_mode = Control.FOCUS_NONE
		_reset_stats_btn.pressed.connect(_on_reset_stats_pressed)
		top.add_child(_reset_stats_btn)
		page.add_child(top)

		page.add_child(HSeparator.new())

		var hdr := HBoxContainer.new()
		hdr.add_theme_constant_override("separation", 6)
		var widths := [170.0, 72.0, 56.0, 180.0]
		_adv_hdr_lbls = []
		for w in widths:
			var l := Label.new()
			l.custom_minimum_size.x = w
			l.add_theme_color_override("font_color", Color("#e8c060"))
			hdr.add_child(l)
			_adv_hdr_lbls.append(l)
		page.add_child(hdr)

		_adv_empty_lbl = Label.new()
		_adv_empty_lbl.add_theme_color_override("font_color", Color("#8a8a8a"))
		page.add_child(_adv_empty_lbl)

		_adv_scroll = ScrollContainer.new()
		_adv_scroll.custom_minimum_size = Vector2(490.0, 260.0)
		_adv_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		_adv_scroll.visible = false
		_adv_rows = VBoxContainer.new()
		_adv_rows.add_theme_constant_override("separation", 3)
		_adv_scroll.add_child(_adv_rows)
		page.add_child(_adv_scroll)
		return page

	func render_advanced_table(rows: Array) -> void:
		if not is_advanced_open():
			return
		var empty := rows.is_empty()
		_adv_empty_lbl.visible = empty
		_adv_scroll.visible = not empty
		if empty:
			return
		var widths := [170.0, 72.0, 56.0, 180.0]
		while _adv_rows.get_child_count() < rows.size():
			var hb := HBoxContainer.new()
			hb.add_theme_constant_override("separation", 6)
			for w in widths:
				var l := Label.new()
				l.custom_minimum_size.x = w
				l.clip_text = true
				l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
				hb.add_child(l)
			_adv_rows.add_child(hb)
		for i in _adv_rows.get_child_count():
			var hb: Control = _adv_rows.get_child(i)
			hb.visible = i < rows.size()
			if not hb.visible:
				continue
			var r: Dictionary = rows[i]
			var l_name := hb.get_child(0) as Label
			var l_last := hb.get_child(1) as Label
			var l_total := hb.get_child(2) as Label
			var l_det := hb.get_child(3) as Label
			l_name.text = str(r.get("name", "?"))
			l_name.add_theme_color_override("font_color", Color(str(r.get("color", "#ffffff"))))
			l_last.text = str(r.get("last", "0"))
			l_total.text = str(r.get("total", "0"))
			l_det.text = str(r.get("detail", I18n.t("adv_none")))
			l_det.add_theme_color_override("font_color", Color("#b0b0b0"))

	func _cycle_button(cb: Callable) -> Button:
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(cb)
		return b

	func _ready() -> void:
		_blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _exit_tree() -> void:
		if is_instance_valid(_main_menu_btn):
			_main_menu_btn.queue_free()

	func _input(ev: InputEvent) -> void:
		if _main_menu_open and ev.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_set_open(false)

	## Show the current values (without firing change callbacks).
	func sync(settings: Dictionary) -> void:
		_vals = settings.duplicate()
		for k in _checks:
			_checks[k].set_pressed_no_signal(bool(settings.get(k, not k.begins_with("auto_"))))
		if _adv_tip_cb != null:
			_adv_tip_cb.set_pressed_no_signal(bool(settings.get("adv_tooltip", true)))
		_show_tab(int(settings.get("tab", 0)), false)
		_refresh_labels()

	func _refresh_labels() -> void:
		_search.placeholder_text = I18n.t("search_settings")
		_no_search_results.text = I18n.t("search_no_results")
		if is_instance_valid(_main_menu_btn):
			_main_menu_btn.text = I18n.t("main_menu_settings")
		var corner := int(_vals.get("corner", 0)) % CORNER_NAMES.size()
		_corner_btn.text = "Panel corner: %s" % CORNER_NAMES[corner]
		_size_btn.text = "Text size: %s" % _size_name(float(_vals.get("text_size", 1.0)))
		var lang_txt := I18n.t("lang_btn", [I18n.lang_display()])
		if _lang_btn != null:
			_lang_btn.text = lang_txt
		if _adv_lang_btn != null:
			_adv_lang_btn.text = lang_txt
		for i in mini(_tab_btns.size(), _tab_keys.size()):
			_tab_btns[i].text = I18n.t(_tab_keys[i])
		_checks["rec_path"].text = I18n.t("rec_path")
		var adv_txt := I18n.t("adv_tooltip")
		if _checks.has("adv_tooltip"):
			_checks["adv_tooltip"].text = adv_txt
		if _adv_tip_cb != null:
			_adv_tip_cb.text = adv_txt
		if _reset_stats_btn != null:
			_reset_stats_btn.text = I18n.t("reset_stats")
		var hdr_keys := ["col_item", "col_last", "col_total", "col_triggers"]
		for i in mini(_adv_hdr_lbls.size(), hdr_keys.size()):
			_adv_hdr_lbls[i].text = I18n.t(hdr_keys[i])
		if _adv_empty_lbl != null:
			_adv_empty_lbl.text = I18n.t("adv_empty")
		# Greyed out while their parent switch is off.
		var recs := bool(_vals.get("recs", true))
		for it in RECS:
			if _checks.has(it[0]) and it[0] != "recs":
				_checks[it[0]].disabled = not recs
		if _checks.has("afford_only"):
			_checks["afford_only"].disabled = not recs or not bool(_vals.get("shop", true))
		if _searching:
			_apply_search(_search.text)

	func _size_name(f: float) -> String:
		for sz in SIZES:
			if absf(sz[0] - f) < 0.01:
				return sz[1]
		return "%d%%" % roundi(f * 100.0)

	func _set_val(key: String, v) -> void:
		_vals[key] = v
		if key == "adv_tooltip":
			if _checks.has("adv_tooltip"):
				_checks["adv_tooltip"].set_pressed_no_signal(bool(v))
			if _adv_tip_cb != null:
				_adv_tip_cb.set_pressed_no_signal(bool(v))
		_refresh_labels()
		if changed.is_valid():
			changed.call(key, v)

	func _paste_build() -> void:
		_set_val("build_code", DisplayServer.clipboard_get().strip_edges())

	## Status line under the build buttons (main.gd decides text and colour).
	func set_build_status(text: String, col: Color, has_code := false) -> void:
		_build_status.text = text
		_build_status.add_theme_color_override("font_color", col)
		_clear_build_btn.disabled = not has_code

	func _on_toggled(on: bool, key: String) -> void:
		_set_val(key, on)

	func _next_corner() -> void:
		_set_val("corner", (int(_vals.get("corner", 0)) + 1) % CORNER_NAMES.size())

	func _next_size() -> void:
		var cur := float(_vals.get("text_size", 1.0))
		var idx := 0
		for i in SIZES.size():
			if absf(SIZES[i][0] - cur) < 0.01:
				idx = (i + 1) % SIZES.size()
		_set_val("text_size", SIZES[idx][0])

	func _next_lang() -> void:
		_set_val("lang", I18n.next_mode(str(_vals.get("lang", "auto"))))

	func _on_reset_stats_pressed() -> void:
		if reset_stats_pressed.is_valid():
			reset_stats_pressed.call()

	func _on_export_game_data_pressed() -> void:
		if export_game_data_pressed.is_valid():
			export_game_data_pressed.call()

	func show_export_status(text: String, col: Color) -> void:
		_export_status.text = text
		_export_status.add_theme_color_override("font_color", col)
		_export_status.reset_size()
		_export_status_until = Time.get_ticks_msec() + 4000
		_export_status.show()

	func _on_search_changed(query: String) -> void:
		_apply_search(query)
		_settings_scroll.scroll_vertical = 0

	func _apply_search(query: String) -> void:
		for control in _search_hidden:
			control.show()
		_search_hidden.clear()
		query = query.strip_edges()
		_searching = not query.is_empty()
		_tabs.visible = not _searching
		_no_search_results.hide()
		if not _searching:
			_show_tab(int(_vals.get("tab", 0)), false)
			return
		var found := false
		for page in _pages:
			var page_matches := false
			for row in page.get_children():
				if _filter_search_row(row, query):
					page_matches = true
			page.visible = page_matches
			found = found or page_matches
		_no_search_results.visible = not found
		if _fly.visible:
			_place()

	func _filter_search_row(control: Control, query: String) -> bool:
		var matches := false
		if control is Button:
			matches = control.text.findn(query) >= 0
		elif control is HBoxContainer or control is MarginContainer:
			for child in control.get_children():
				if _filter_search_row(child, query):
					matches = true
		if control.visible and not matches:
			control.hide()
			_search_hidden.append(control)
		return matches

	func _show_tab(i: int, save: bool) -> void:
		if _searching:
			return
		i = clampi(i, 0, _pages.size() - 1)
		if not _pages[i].visible:
			_settings_scroll.scroll_vertical = 0
		for j in _pages.size():
			_pages[j].visible = j == i
			_tab_btns[j].set_pressed_no_signal(j == i)
		if _fly.visible:
			_fly.reset_size()
			_place()
		if save and int(_vals.get("tab", 0)) != i:
			_set_val("tab", i)

	func is_open() -> bool:
		return _fly.is_visible_in_tree()

	func is_advanced_open() -> bool:
		return _fly.is_visible_in_tree() and not _searching and _pages[2].visible

	func render_auto_battle(button: BaseButton, seconds: float) -> void:
		_show_hint(_auto_battle_label, button, "Auto-start in %.1f s" % (ceilf(seconds * 10.0) / 10.0))

	## Countdown above the control the loot automation is about to click ("" or null hides it).
	func render_auto_hint(target: Control, text: String) -> void:
		_show_hint(_auto_hint_label, target, text)

	func _hint_label() -> Label:
		var label := Label.new()
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_color_override("font_color", Color("#e8c060"))
		label.add_theme_color_override("font_outline_color", Color("#16131a"))
		label.add_theme_constant_override("outline_size", 6)
		label.hide()
		add_child(label)
		return label

	func _show_hint(label: Label, target: Control, text: String) -> void:
		label.visible = target != null and is_instance_valid(target)
		if not label.visible:
			return
		label.text = text
		var rect := target.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, target.size)
		var label_size := label.get_combined_minimum_size()
		label.size = label_size
		label.position = Vector2(rect.get_center().x - label_size.x * 0.5, rect.position.y - label_size.y - 6.0)

	func _toggle() -> void:
		_set_open(not _fly.visible)

	func _set_open(v: bool, from_main_menu := false) -> void:
		var restore_focus := _main_menu_open and not v
		_main_menu_open = v and from_main_menu
		_fly.visible = v
		_blocker.visible = v
		if v:
			_fly.reset_size()
			_place()
			if from_main_menu:
				_search.grab_focus()
		elif restore_focus and is_instance_valid(_main_menu_btn) and _main_menu_btn.is_visible_in_tree():
			_main_menu_btn.grab_focus()

	func _on_block_input(ev: InputEvent) -> void:
		# Clicking anywhere outside the flyout closes it (and doesn't reach the game).
		if ev is InputEventMouseButton and ev.pressed:
			_set_open(false)

	func _attach_main_menu_button() -> void:
		var scene := get_tree().current_scene
		if scene == null:
			return
		for tabs in scene.find_children("Tabs", "TabContainer", true, false):
			var panel := tabs.get_parent() as VBoxContainer
			if panel == null or not panel.is_visible_in_tree():
				continue
			if panel.find_child("LanguageOption", true, false) == null or panel.find_child("CRTToggle", true, false) == null:
				continue
			var ancestor: Node = panel
			while ancestor != null and ancestor.name != &"PauseMenu":
				ancestor = ancestor.get_parent()
			if ancestor != null:
				continue
			_main_menu_btn = Button.new()
			_main_menu_btn.name = "DboSettingsButton"
			_main_menu_btn.text = I18n.t("main_menu_settings")
			_main_menu_btn.pressed.connect(_set_open.bind(true, true))
			panel.add_child(_main_menu_btn)
			return

	## Called by main every frame to follow the current settings entry point.
	func tick(paused: bool, in_run: bool) -> void:
		if _export_status.visible:
			_export_status.visible = Time.get_ticks_msec() < _export_status_until
			_export_status.position = Vector2((get_viewport().get_visible_rect().size.x - _export_status.size.x) * 0.5, 12.0)
		var now := Time.get_ticks_msec() / 1000.0
		_find_t += clampf(now - _last_real, 0.0, 0.5) if _last_real > 0.0 else 0.0
		_last_real = now
		if _anchor != null and not is_instance_valid(_anchor):
			_anchor = null
		if _anchor == null and _find_t > 1.0:
			_find_t = 0.0
			var tree := Engine.get_main_loop() as SceneTree
			if tree != null:
				_anchor = tree.root.find_child(ANCHOR_NAME, true, false)
		var anchor_ok: bool = _anchor is Control and _anchor.is_visible_in_tree()
		if not paused and not in_run and not anchor_ok and not is_instance_valid(_main_menu_btn) and now >= _find_main_menu_at:
			_find_main_menu_at = now + 1.0
			_attach_main_menu_button()
		var main_menu_visible := not paused and not in_run and not anchor_ok
		if is_instance_valid(_main_menu_btn):
			_main_menu_btn.visible = main_menu_visible
			main_menu_visible = _main_menu_btn.is_visible_in_tree()
		else:
			main_menu_visible = false
		if _main_menu_open:
			if main_menu_visible:
				_place()
			else:
				_set_open(false)
		var show_btn: bool = not paused and (anchor_ok or in_run)
		_btn.visible = show_btn
		if not show_btn:
			if _fly.visible and not _main_menu_open:
				_set_open(false)
			return
		if anchor_ok and _styled_from != _anchor:
			_copy_style(_anchor)
		_place()

	func _copy_style(src: Control) -> void:
		_styled_from = src
		for st in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
			if src.has_theme_stylebox(st):
				_btn.add_theme_stylebox_override(st, src.get_theme_stylebox(st))
		if src.has_theme_font("font"):
			var f := src.get_theme_font("font")
			var fs := src.get_theme_font_size("font_size")
			_btn.add_theme_font_override("font", f)
			_btn.add_theme_font_size_override("font_size", fs)
			var th := Theme.new()
			th.default_font = f
			th.default_font_size = maxi(int(fs * 0.8), 12)
			_fly.theme = th
		for c in ["font_color", "font_hover_color", "font_pressed_color"]:
			if src.has_theme_color(c):
				_btn.add_theme_color_override(c, src.get_theme_color(c))

	func _place() -> void:
		var vp := get_viewport().get_visible_rect().size if _btn.is_inside_tree() else Vector2(1920, 1080)
		if _fly.visible:
			var page_size := _pages_box.get_combined_minimum_size()
			var chrome_height := _fly.get_combined_minimum_size().y - _settings_scroll.get_combined_minimum_size().y
			var page_height := minf(page_size.y, maxf(0.0, vp.y - chrome_height - 16.0))
			var scroll_bar_width := _settings_scroll.get_v_scroll_bar().get_combined_minimum_size().x if page_height < page_size.y else 0.0
			_settings_scroll.custom_minimum_size = Vector2(page_size.x + scroll_bar_width, page_height)
		if _main_menu_open:
			_fly.size = _fly.get_combined_minimum_size()
			_fly.position = ((vp - _fly.size) * 0.5).max(Vector2(8.0, 8.0))
			return
		var bs := _btn.get_combined_minimum_size()
		if _anchor is Control and _anchor.is_visible_in_tree():
			var ar: Rect2 = _anchor.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, _anchor.size)
			bs.y = maxf(bs.y, ar.size.y)
			_btn.position = Vector2(ar.end.x + 12.0, ar.position.y)
		else:
			_btn.position = Vector2(12.0, vp.y - bs.y - 12.0)  # fallback: bottom-left
		_btn.size = bs
		if _fly.visible:
			var fs := _fly.get_combined_minimum_size()
			_fly.size = fs
			var fx := clampf(_btn.position.x, 8.0, maxf(8.0, vp.x - fs.x - 8.0))
			var fy := _btn.position.y + bs.y + 6.0
			if fy + fs.y > vp.y - 8.0:
				fy = _btn.position.y - fs.y - 6.0
			_fly.position = Vector2(fx, maxf(8.0, fy))
