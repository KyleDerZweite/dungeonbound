extends RefCounted
# Read-only access to Dungeonbound's game state.
# Everything is looked up by name and null-checked, so if a patch renames
# something, the overlay shows less instead of crashing the game.

# Confirmed from the item database (dbo_debug.txt): item_type 1 = weapons (slot 0),
# item_type 0 = other gear, item_type 2 = consumables.
const SLOT_NAMES := {
	0: "Weapon", 1: "Shield", 2: "Helmet", 3: "Chest", 4: "Pants",
	5: "Necklace", 6: "Earring", 7: "Ring", 8: "Trinket",
}


## Safe property read for Objects and Dictionaries.
static func p(o, key: String, default = null):
	if o == null:
		return default
	if typeof(o) == TYPE_DICTIONARY:
		return o.get(key, default)
	if typeof(o) != TYPE_OBJECT or not is_instance_valid(o):
		return default
	var v = o.get(key)
	return default if v == null else v


static func is_num(x) -> bool:
	return typeof(x) == TYPE_INT or typeof(x) == TYPE_FLOAT


## True for any equipment_item resource (gear, consumables, tomes, gems...).
static func is_item(it) -> bool:
	if typeof(it) != TYPE_OBJECT or not is_instance_valid(it):
		return false
	return it is Resource and p(it, "slot") != null and p(it, "display_name") != null


## True only for wearable gear: weapons (type 1) and other equipment (type 0).
static func is_gear(it) -> bool:
	if not is_item(it):
		return false
	var t := int(p(it, "item_type", -1))
	return t == 0 or t == 1


## Gem items: they carry a stat (gem_field) and an amount, and go into gem slots.
## A gem: has a gem type/stat, or (for non-gear only, to keep it cheap) its
## description has an "On Socket:" part (gems like Chronite that change timing).
static func is_gem(it) -> bool:
	if not is_item(it):
		return false
	if str(p(it, "gem_field", "")) != "" or str(p(it, "gem_type", "")) != "":
		return true
	if is_gear(it):
		return false
	var d = call0(it, "english_description")
	return typeof(d) == TYPE_STRING and d.to_lower().find("on socket") >= 0


## "emberwood_wand#L2" -> "emberwood_wand"
static func base_id(it) -> String:
	return str(p(it, "id", "")).split("#")[0]


## Calls a no-argument method only if the script really defines it without arguments.
static func call0(o, method: String):
	if typeof(o) != TYPE_OBJECT or not is_instance_valid(o) or not o.has_method(method):
		return null
	var sc = o.get_script()
	if sc != null:
		for m in sc.get_script_method_list():
			if m["name"] == method:
				if m["args"].size() - m["default_args"].size() > 0:
					return null
				break
	return o.call(method)


static func _count(v) -> int:
	if is_num(v):
		return int(v)
	if typeof(v) == TYPE_ARRAY or typeof(v) == TYPE_DICTIONARY:
		return v.size()
	return -1


## [filled, max] gem slots on an item ([-1, -1] = unknown).
static func gem_slot_counts(it) -> Array:
	var slots := _count(call0(it, "gem_slots"))
	if slots < 0:
		slots = _count(p(it, "forge_gem_slots", -1))
	var held := _count(call0(it, "gems_held"))
	if held < 0:
		held = _count(p(it, "gems", []))
	if slots < 0:
		return [-1, -1]
	return [clampi(held, 0, slots), slots]


## Free gem slots on an item (-1 = unknown).
static func free_gem_slots(it) -> int:
	var slots := _count(call0(it, "gem_slots"))
	if slots < 0:
		slots = _count(p(it, "forge_gem_slots", -1))
	var held := _count(call0(it, "gems_held"))
	if held < 0:
		held = _count(p(it, "gems", []))
	if slots < 0:
		return -1
	return maxi(slots - maxi(held, 0), 0)


## The game's own leveled version of an item (what a merge/upgrade would give).
static func leveled(root: Node, it, level: int):
	var db := root.get_node_or_null("EquipmentDB")
	if db == null or not db.has_method("get_leveled_item"):
		return null
	var r = db.call("get_leveled_item", base_id(it), level)
	return r if is_item(r) else null


## Readable name for a value that may be a String or a game Resource (e.g. a status).
static func name_of(v) -> String:
	if typeof(v) == TYPE_OBJECT:
		if not is_instance_valid(v):
			return ""
		for k in ["display_name", "name", "id"]:
			var x = p(v, k)
			if x != null and str(x) != "":
				return str(x)
		if v is Resource and v.resource_path != "":
			return v.resource_path.get_file().get_basename()
		return v.get_class()
	if v == null:
		return ""
	return str(v)


## True while the player has unclaimed loot (the "Pick one" / loot screen).
static func loot_open(root: Node, char_id := "") -> bool:
	var inv = inventory_of(root, char_id) if char_id != "" else p(root.get_node_or_null("Global"), "inventory")
	if inv != null and inv.has_method("has_drops"):
		return bool(inv.call("has_drops"))
	return false


## True while the pause menu is showing.
static func pause_menu_open(root: Node) -> bool:
	var pm = root.find_child("PauseMenu", true, false)
	return pm != null and pm is CanvasItem and pm.is_visible_in_tree()


## Weapons come in two styles: "martial" (swords, spears, ...) and "arcane" (wands, staffs).
## Only martial weapons count towards the weapon limit. "" for non-weapons.
static func weapon_style(it) -> String:
	if int(p(it, "slot", -1)) != 0:
		return ""
	var st := str(p(it, "weapon_style", "")).to_lower()
	return st if st != "" else "martial"


static func slot_name(it) -> String:
	var s = p(it, "slot", -1)
	return SLOT_NAMES.get(s, "slot %s" % str(s))


static func snapshot(root: Node) -> Dictionary:
	var snap := {
		"ok": false, "in_run": false, "char_id": "", "level": 0,
		"player": null, "equipped": [], "equip_source": "", "hovered": null,
		"shop": [], "run_seed": 0, "notes": [],
	}
	var g := root.get_node_or_null("Global")
	if g == null:
		snap["notes"].append("Global autoload not found")
		return snap
	snap["ok"] = true
	var run = p(g, "current_run")
	var player = p(run, "player")
	snap["char_id"] = str(p(run, "character_id", p(g, "selected_character_id", "")))
	snap["player"] = player
	snap["in_run"] = player != null
	snap["run_seed"] = int(p(run, "run_seed", 0))
	if g.has_method("get_level"):
		var lv = g.call("get_level", snap["char_id"])
		snap["level"] = int(lv) if is_num(lv) else 0
	snap["equipped"] = equipped_items(g, snap)
	snap["weapon_slots"] = -1
	if g.has_method("get_weapon_slot_count"):
		var ws = g.call("get_weapon_slot_count", snap["char_id"])
		snap["weapon_slots"] = int(ws) if is_num(ws) else -1
	snap["hovered"] = hovered_item(root)
	snap["shop"] = shop_items(root)
	return snap


static func equipped_items(g: Node, snap: Dictionary) -> Array:
	var out: Array = []
	if g.has_method("equipped_for_combat"):
		_collect(g.call("equipped_for_combat", snap["char_id"]), out)
		if not out.is_empty():
			snap["equip_source"] = "Global.equipped_for_combat()"
			return out
	var invs = p(g, "character_inventories", {})
	var inv = invs[snap["char_id"]] if typeof(invs) == TYPE_DICTIONARY and invs.has(snap["char_id"]) else p(g, "inventory")
	_collect(p(inv, "placements"), out)
	snap["equip_source"] = "Global.inventory.placements (fallback)"
	return out


static func _collect(r, out: Array) -> void:
	if typeof(r) == TYPE_DICTIONARY:
		r = r.values()
	if typeof(r) != TYPE_ARRAY:
		return
	for e in r:
		var it = e
		if typeof(e) == TYPE_DICTIONARY:
			it = e.get("item")
		if is_gear(it) and not out.has(it):
			out.append(it)


static func hovered_item(root: Node):
	var h = p(root.get_node_or_null("ItemCompare"), "_hovered")
	if h == null:
		return null
	var it = p(h, "item")
	if is_item(it):
		return it
	it = p(p(h, "placement"), "item")
	return it if is_item(it) else null


static func hovered_control(root: Node) -> Control:
	var h = p(root.get_node_or_null("ItemCompare"), "_hovered")
	if h is Control and is_instance_valid(h) and h.is_visible_in_tree():
		return h
	return null


static func item_compare_rect(root: Node) -> Rect2:
	var ic := root.get_node_or_null("ItemCompare")
	if ic == null or not bool(call0(ic, "is_open")):
		return Rect2()
	var pnl = call0(ic, "panel")
	if pnl == null:
		pnl = p(ic, "_panel")
	if pnl is Control and is_instance_valid(pnl) and pnl.is_visible_in_tree():
		return pnl.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, pnl.size)
	return Rect2()


## Unsold gear in the open shop: [{item, price, card}]. `card` is the shop's Control.
static func shop_items(root: Node) -> Array:
	var out: Array = []
	var shop = root.find_child("ShopEncounter", true, false)
	if shop == null or not (shop is CanvasItem) or not shop.is_visible_in_tree():
		return out
	if p(shop, "_closed", false):
		return out
	var cards = p(shop, "_cards", [])
	if typeof(cards) != TYPE_ARRAY:
		return out
	for c in cards:
		var it = p(c, "item")
		if (is_gear(it) or is_gem(it)) and not p(c, "sold", false):
			out.append({"item": it, "price": p(c, "price", 0), "card": c})
	return out


# ------------------------------------------------------------------ loot "Pick one"

## Finds every item shown inside a UI node (cards keep their item in a property).
static func items_in(n: Node, out: Array, depth := 0) -> void:
	if depth > 8:
		return
	for key in ["item", "placement", "piece", "_item", "_placement"]:
		var v = p(n, key)
		var it = v if is_item(v) else (p(v, "item") if typeof(v) == TYPE_DICTIONARY else null)
		if is_item(it) and not out.has(it):
			out.append(it)
	for c in n.get_children():
		if c is CanvasItem and not c.is_visible_in_tree():
			continue
		items_in(c, out, depth + 1)


## The loot "Pick one" choice: [{panel: Control, items: [item]}], or [] when not shown.
static func pick_options(root: Node) -> Array:
	var lbl = null
	for l in root.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and l.text.strip_edges().to_lower() == "pick one":
			lbl = l
			break
	if lbl == null:
		return []
	var row = null
	for c in lbl.get_parent().get_children():
		if c is HBoxContainer:
			row = c
			break
	if row == null:
		return []
	var out: Array = []
	for opt in row.get_children():
		if not (opt is Control) or not opt.is_visible_in_tree():
			continue
		var items: Array = []
		items_in(opt, items)
		if not items.is_empty():
			out.append({"panel": opt, "items": items})
	return out if out.size() >= 2 else []


# ------------------------------------------------------------------ battle

## The game's combat engine node (combat_resolver.gd).
static func find_resolver(n: Node, depth := 0):
	var sc = n.get_script()
	if sc != null and str(sc.resource_path).ends_with("combat_resolver.gd"):
		return n
	if depth > 6:
		return null
	for c in n.get_children():
		var r = find_resolver(c, depth + 1)
		if r != null:
			return r
	return null


## The visible crawl that owns this resolver.
static func battle_crawl(res: Node) -> Control:
	if not is_instance_valid(res) or not res.is_inside_tree() or res.is_queued_for_deletion():
		return null
	var node := res.get_parent()
	while node != null:
		if node.name == &"Crawl2" and node is Control and node.is_visible_in_tree() and not node.is_queued_for_deletion():
			return node
		node = node.get_parent()
	return null


static func battle_pending(res: Node) -> bool:
	var state = p(res, "state")
	var squad = p(res, "squad")
	if not state is int or state in [1, 2] or not squad is Array:
		return false
	for foe in squad:
		if int(p(foe, "current_hp", 0)) > 0:
			return true
	return false


## Return the actual Start Battle button only while it is safe to activate.
static func ready_start_battle_button(root: Window, res: Node, settings_open: bool) -> BaseButton:
	if settings_open or root.get_tree().paused or not battle_pending(res):
		return null
	var crawl := battle_crawl(res)
	if crawl == null:
		return null
	var button := crawl.get_node_or_null("Bottombar/HBoxContainer/StartBattleBtn") as BaseButton
	if button == null:
		button = crawl.find_child("StartBattleBtn", true, false) as BaseButton
	if button == null or not button.is_visible_in_tree() or button.disabled or (
			button.is_queued_for_deletion() or not button.can_process() or button.is_pressed()):
		return null
	if button.get_viewport().gui_is_dragging() or bool(p(root.get_node_or_null("Pad"), "_dragging", false)):
		return null
	if _battle_start_blocked(root, crawl):
		return null
	return button


static func _battle_start_blocked(root: Window, crawl: Control) -> bool:
	if pause_menu_open(root):
		return true
	for window in root.get_embedded_subwindows():
		if window.visible and window.exclusive:
			return true
	var modal := root.find_child("BattleModal", true, false)
	if modal is CanvasItem and modal.is_visible_in_tree():
		return true
	if call0(crawl.get_node_or_null("BattleSpeedControl"), "modal_open") == true:
		return true
	var global := root.get_node_or_null("Global")
	if p(global, "is_paused", false):
		return true
	var char_id := str(p(p(global, "current_run"), "character_id", ""))
	if loot_open(root, char_id):
		return true
	for name in ["ShopEncounter", "AltarEncounter", "LootEncounter"]:
		var panel := crawl.get_node_or_null("GamePanelFrame/" + name)
		if panel == null:
			panel = crawl.find_child(name, true, false)
		if panel is CanvasItem and panel.is_visible_in_tree() and p(panel, "_closed", false) != true:
			return true
	return false


## {fighting, clock, my_hp, my_max, foe_hp, foe_max, foes} from the combat engine.
static func battle_info(res) -> Dictionary:
	var info := {"fighting": false}
	if res == null or not is_instance_valid(res):
		return info
	var squad = p(res, "squad", [])
	if typeof(squad) != TYPE_ARRAY or squad.is_empty():
		return info
	if int(p(res, "state", 0)) != 1:
		# Not fighting yet, but enemies are lined up (the "START BATTLE" screen).
		if battle_pending(res):
			info["pending"] = true
			info["player"] = p(res, "player")
			info["squad"] = squad
		return info
	var pl = p(res, "player")
	var foe_hp := 0
	var foe_max := 0
	for f in squad:
		foe_hp += maxi(int(p(f, "current_hp", 0)), 0)
		foe_max += int(p(f, "max_hp", 0))
	info["fighting"] = true
	info["player"] = pl
	info["squad"] = squad
	info["clock"] = float(p(res, "_battle_clock", 0.0))
	info["seed"] = int(p(res, "battle_seed", 0))
	info["my_hp"] = maxi(int(p(pl, "current_hp", 0)), 0)
	info["my_max"] = int(p(pl, "max_hp", 0))
	info["foe_hp"] = foe_hp
	info["foe_max"] = foe_max
	info["foes"] = squad.size()
	return info


## Seconds into the battle when sudden death ("fatigue") starts, or -1 if unknown.
static func fatigue_start(res) -> float:
	if res == null or not res.has_method("fatigue_at"):
		return -1.0
	# First moment the fatigue value rises above its value at the start of the fight.
	var base = res.call("fatigue_at", 0.0)
	if not is_num(base):
		return -1.0
	for t in range(1, 601):
		var v = res.call("fatigue_at", float(t))
		if is_num(v) and v > base:
			return float(t)
	return -1.0


# ------------------------------------------------------------------ gambler's forge

## Odds of each forge outcome, measured by asking the forge which outcome each
## needle position lands on. {node, meter, sections: [[outcome, share, middle]]}
static func gamble_odds(root: Node) -> Dictionary:
	var ge = root.find_child("GambleEncounter", true, false)
	if ge == null or not (ge is CanvasItem) or not ge.is_visible_in_tree() or not ge.has_method("outcome_at"):
		return {}
	var n := 400
	var counts := {}
	var sums := {}
	var order: Array = []
	for i in n:
		var stop := (i + 0.5) / n
		var o := str(ge.call("outcome_at", stop))
		if not counts.has(o):
			counts[o] = 0
			sums[o] = 0.0
			order.append(o)
		counts[o] += 1
		sums[o] += stop
	var sections: Array = []
	for o in order:
		sections.append([o, float(counts[o]) / n, sums[o] / counts[o]])
	return {"node": ge, "meter": p(ge, "_meter"), "sections": sections}


# ------------------------------------------------------------------ sanctifying altar

## {node, box, field, amount, text} while the Sanctifying Altar is open, else {}.
## Cursed shrine: {node, box, offer {boon, bane, …}} or {} (not open / already used).
static func curse_info(root: Node) -> Dictionary:
	var ce = root.find_child("CurseEncounter", true, false)
	if ce == null or not (ce is CanvasItem) or not ce.is_visible_in_tree() or p(ce, "_used", false):
		return {}
	var offer = p(ce, "_offer", {})
	if typeof(offer) != TYPE_DICTIONARY or offer.is_empty():
		return {}
	return {"node": ce, "box": p(ce, "_box"), "offer": offer}


static func sanctify_info(root: Node) -> Dictionary:
	var se = root.find_child("SanctifyEncounter", true, false)
	if se == null or not (se is CanvasItem) or not se.is_visible_in_tree():
		return {}
	var field := str(p(se, "_offer", ""))
	var text := str(p(p(se, "_boon_line"), "text", ""))
	var amount := 0.0
	var rx := RegEx.new()
	rx.compile("([+-]?[0-9]+(?:\\.[0-9]+)?)\\s*(%?)")
	var m := rx.search(text)
	if m != null:
		amount = float(m.get_string(1))
		if m.get_string(2) == "%":
			amount /= 100.0
	return {"node": se, "box": p(se, "_box"), "field": field, "amount": amount, "text": text}


# ------------------------------------------------------------------ wheel of fortune

## First node (depth-limited) whose script file name ends with `suffix`.
static func find_script(n: Node, suffix: String, depth := 0):
	var sc = n.get_script()
	if sc != null and str(sc.resource_path).ends_with(suffix):
		return n
	if depth > 7:
		return null
	for c in n.get_children():
		if c is CanvasItem and not c.is_visible_in_tree():
			continue
		var r = find_script(c, suffix, depth + 1)
		if r != null:
			return r
	return null


## Real odds of the Wheel of Fortune: the game picks the result with _pick(rng)
## and then turns the wheel to it, so slice sizes don't tell you the odds.
## We call _pick with our own RNG (the game's own RNG is untouched) and count.
## {node, wheel, odds: [[name, share]]} or {}.
static func wheel_odds(root: Node, samples := 1000, we = null) -> Dictionary:
	if we == null:
		we = find_script(root, "wheel_encounter.gd")
	if we == null or not we.has_method("_pick"):
		return {}
	var icons = p(we, "_icons", [])
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	var counts := {}
	for i in samples:
		var r = we.call("_pick", rng)
		var key := ""
		if typeof(r) == TYPE_INT:
			key = _wheel_name(icons, r)
		elif typeof(r) == TYPE_DICTIONARY:
			key = str(r.get("id", r.get("name", r)))
		elif typeof(r) == TYPE_OBJECT:
			key = name_of(r)
		else:
			key = str(r)
		if key == "" or key == "<null>":
			return {}
		counts[key] = counts.get(key, 0) + 1
	var odds: Array = []
	for k in counts:
		odds.append([k, float(counts[k]) / samples])
	odds.sort_custom(func(a, b): return a[1] > b[1])
	return {"node": we, "wheel": p(we, "_wheel"), "odds": odds}


## Slot name from its icon file (wheel_gold.png -> "Gold"), else "Slot N".
static func _wheel_name(icons, i: int) -> String:
	if typeof(icons) == TYPE_ARRAY and i >= 0 and i < icons.size() and icons[i] is Resource:
		var f: String = icons[i].resource_path.get_file().get_basename()
		if f != "":
			return f.trim_prefix("wheel_").replace("_", " ").capitalize()
	return "Slot %d" % i


# ------------------------------------------------------------------ fusion forge

## {node, a, b (picked ids, "" if empty), parents, slots_panel, variant_row} or {}.
static func fuse_info(root: Node) -> Dictionary:
	var fe = root.find_child("FuseEncounter", true, false)
	if fe == null or not (fe is CanvasItem) or not fe.is_visible_in_tree() or p(fe, "_fused", false):
		return {}
	return {
		"node": fe, "a": str(p(fe, "_picked_a", "")), "b": str(p(fe, "_picked_b", "")),
		"parents": p(fe, "_last_parents", []), "slots_panel": p(fe, "_slots_panel"),
		"variant_row": p(fe, "_variant_row"),
	}


## The inventory of a character. Global.inventory can belong to the character selected
## in the menu rather than the one in the current run, so look it up by id first.
static func inventory_of(root: Node, char_id: String):
	var g := root.get_node_or_null("Global")
	var invs = p(g, "character_inventories", {})
	if typeof(invs) == TYPE_DICTIONARY and invs.has(char_id):
		return invs[char_id]
	return p(g, "inventory")


## Gear you own but haven't equipped (bag / tray).
static func bag_items(root: Node, equipped: Array, inv = null) -> Array:
	var out: Array = []
	if inv == null:
		inv = p(root.get_node_or_null("Global"), "inventory")
	var pl = p(inv, "placements", [])
	if typeof(pl) != TYPE_ARRAY:
		return out
	for e in pl:
		var it = p(e, "item")
		if is_gear(it) and not equipped.has(it) and not out.has(it):
			out.append(it)
	return out


# ------------------------------------------------------------------ board pieces

## Screen controls showing the given items (e.g. your equipped pieces on the board).
## Returns {item: Control}. Walks visible item grids only.
static func item_controls(root: Node, items: Array) -> Dictionary:
	var out := {}
	_item_controls(root, items, out, 0)
	return out


static func _item_controls(n: Node, items: Array, out: Dictionary, depth: int) -> void:
	if depth > 16 or out.size() >= items.size():
		return
	if n is CanvasItem and not n.is_visible_in_tree():
		return
	if n is Control:
		for key in ["item", "placement", "piece", "_item", "_placement"]:
			var v = p(n, key)
			var it = v if is_item(v) else (p(v, "item") if typeof(v) == TYPE_DICTIONARY else null)
			if is_item(it) and items.has(it) and not out.has(it):
				out[it] = n
				break
	for c in n.get_children():
		_item_controls(c, items, out, depth + 1)


## All gear in the item database you could currently get (required level <= yours).
static func gear_pool(root: Node, level: int) -> Array:
	var out: Array = []
	var items = p(root.get_node_or_null("EquipmentDB"), "_items", {})
	if typeof(items) != TYPE_DICTIONARY:
		return out
	for it in items.values():
		if is_gear(it) and int(p(it, "required_level", 0)) <= level:
			out.append(it)
	return out


# ------------------------------------------------------------------ character select

const CHAR_STATS := ["hp", "dmg", "block", "spd"]


## On the character select screen: the stat rows (HP/DMG/BLOCK/SPD) and the variance
## from the "Stats vary by up to N% each run" line. {pct, rows: [{name, value, base}]} or {}.
static func char_select(root: Node) -> Dictionary:
	var pct := -1.0
	var names: Array = []
	var rx := RegEx.new()
	rx.compile("vary by up to ([0-9]+(?:\\.[0-9]+)?)\\s*%")
	for l in root.find_children("*", "Label", true, false):
		if not l.is_visible_in_tree():
			continue
		var t: String = l.text.strip_edges()
		var m := rx.search(t.to_lower())
		if m != null:
			pct = float(m.get_string(1)) / 100.0
		elif t.to_lower() in CHAR_STATS:
			names.append(l)
	if pct <= 0.0 or names.is_empty():
		return {}
	var num := RegEx.new()
	num.compile("^[0-9]+$")
	var rows: Array = []
	for nl in names:
		var val = null
		for scope in [nl.get_parent(), nl.get_parent().get_parent()]:
			if scope == null:
				continue
			for c in scope.find_children("*", "Label", true, false):
				if c != nl and c.is_visible_in_tree() and num.search(c.text.strip_edges()) != null:
					val = c
					break
			if val != null:
				break
		if val != null:
			rows.append({"name": nl, "value": val, "base": int(val.text.strip_edges())})
	return {"pct": pct, "rows": rows}


# ------------------------------------------------------------------ affinity forge (attune)

## {node, box, types, from_row, to_row, staged} while the Affinity Forge is open, else {}.
static func attune_info(root: Node) -> Dictionary:
	var ae = root.find_child("AttuneEncounter", true, false)
	if ae == null or not (ae is CanvasItem) or not ae.is_visible_in_tree():
		return {}
	if p(ae, "_used", false) or p(ae, "_closed", false):
		return {}
	var staged = p(ae, "_staged", {})
	var has_staged: bool = typeof(staged) == TYPE_DICTIONARY and not staged.is_empty()
	return {
		"node": ae, "box": p(ae, "_box"), "types": p(ae, "_types", []),
		"from_row": p(ae, "_from_row"), "to_row": p(ae, "_to_row"), "staged": has_staged,
	}


## Tags of an item, lower-case strings.
static func item_tags(it) -> Array:
	var out: Array = []
	var tags = p(it, "tags", [])
	if typeof(tags) == TYPE_ARRAY:
		for t in tags:
			out.append(name_of(t).to_lower())
	return out


## Visible chips in a row, with the tag text they show: [[Control, "holy"], ...]
static func chips_in(row) -> Array:
	var out: Array = []
	if not (row is Control):
		return out
	for c in row.get_children():
		if not (c is Control) or not c.is_visible_in_tree():
			continue
		var txt := str(p(c, "text", ""))
		if txt == "":
			for l in c.find_children("*", "Label", true, false):
				txt = l.text
				break
		out.append([c, txt.strip_edges().to_lower()])
	return out


# ------------------------------------------------------------------ dismantling bench

## {node, box} while the Dismantling Bench is open, else {}.
static func dismantle_info(root: Node) -> Dictionary:
	var de = root.find_child("DismantleEncounter", true, false)
	if de == null or not (de is CanvasItem) or not de.is_visible_in_tree():
		return {}
	if p(de, "_used", false) or p(de, "_closed", false):
		return {}
	return {"node": de, "box": p(de, "_box"), "inv": p(de, "_holder_inv")}


# ------------------------------------------------------------------ upgrade altar

## {node, box} while the Upgrade Altar (+1 level) is open, else {}.
static func altar_info(root: Node) -> Dictionary:
	var ae = root.find_child("AltarEncounter", true, false)
	if ae == null or not (ae is CanvasItem) or not ae.is_visible_in_tree():
		return {}
	if p(ae, "_used", false) or p(ae, "_closed", false):
		return {}
	return {"node": ae, "box": p(ae, "_box")}


# ------------------------------------------------------------------ mega forge (shapes & fitting)

## {node, stage, w, h} while the Mega Forge is open, else {}.
static func mega_info(root: Node) -> Dictionary:
	var mf = find_script(root, "mega_forge_encounter.gd")
	if mf == null or not (mf is CanvasItem) or not mf.is_visible_in_tree():
		return {}
	if p(mf, "_forged", false) or p(mf, "_closed", false):
		return {}
	var w := 6
	var h := 5
	var grid = find_script(mf, "item_grid_ui.gd")
	var gc = p(grid, "grid_cells")
	if typeof(gc) == TYPE_VECTOR2I or typeof(gc) == TYPE_VECTOR2:
		w = int(gc.x)
		h = int(gc.y)
	return {"node": mf, "stage": p(mf, "_stage"), "w": w, "h": h}


static func _to_cells(raw) -> Array:
	var out: Array = []
	if typeof(raw) != TYPE_ARRAY or raw.is_empty():
		return out
	var first = raw[0]
	if typeof(first) == TYPE_VECTOR2I or typeof(first) == TYPE_VECTOR2:
		for c in raw:
			out.append(Vector2i(int(c.x), int(c.y)))
	elif typeof(first) == TYPE_ARRAY:
		for c in raw:
			if c.size() >= 2:
				out.append(Vector2i(int(c[0]), int(c[1])))
	elif is_num(first):
		for i in range(0, raw.size() - 1, 2):
			out.append(Vector2i(int(raw[i]), int(raw[i + 1])))
	return out


## The cells an item covers: custom_cells, else a "WxH" shape, else the game's own shape parser.
static func item_cells(root: Node, it) -> Array:
	# The item's own shape function (rotation 0) knows default shapes too.
	var out: Array = []
	if typeof(it) == TYPE_OBJECT and is_instance_valid(it) and it.has_method("shape_cells"):
		out = _to_cells(it.call("shape_cells", 0))
	if out.is_empty():
		out = _to_cells(p(it, "custom_cells", []))
	if out.is_empty():
		var sh := str(p(it, "shape", "")).to_lower()
		var rx := RegEx.new()
		rx.compile("^([0-9]+)x([0-9]+)$")
		var m := rx.search(sh)
		if m != null:
			for x in int(m.get_string(1)):
				for y in int(m.get_string(2)):
					out.append(Vector2i(x, y))
		elif sh != "":
			var db := root.get_node_or_null("EquipmentDB")
			if db != null and db.has_method("parse_shape_cells"):
				out = _to_cells(db.call("parse_shape_cells", p(it, "shape", "")))
	if out.is_empty():
		out = [Vector2i(0, 0)]
	return out


## Every distinct way (4 rotations, all positions) a shape fits in a w x h grid, as bitmasks.
static func placements(cells: Array, w: int, h: int) -> Array:
	var out: Array = []
	var seen := {}
	var cur: Array = cells
	for r in 4:
		var minx := 999
		var miny := 999
		for c in cur:
			minx = mini(minx, c.x)
			miny = mini(miny, c.y)
		var norm: Array = []
		var maxx := 0
		var maxy := 0
		for c in cur:
			var n := Vector2i(c.x - minx, c.y - miny)
			norm.append(n)
			maxx = maxi(maxx, n.x)
			maxy = maxi(maxy, n.y)
		for ox in range(0, w - maxx):
			for oy in range(0, h - maxy):
				var mask := 0
				for n in norm:
					mask |= 1 << ((oy + n.y) * w + ox + n.x)
				if not seen.has(mask):
					seen[mask] = true
					out.append(mask)
		var rot: Array = []
		for c in cur:
			rot.append(Vector2i(c.y, -c.x))
		cur = rot
	return out


## Can all these shapes go in a w x h grid at once (rotations allowed)?
static func can_pack(shapes: Array, w: int, h: int) -> bool:
	if w * h > 62:
		return true  # too big to check with a bitmask; assume yes
	var area := 0
	var opts: Array = []
	for sh in shapes:
		area += sh.size()
		var pl := placements(sh, w, h)
		if pl.is_empty():
			return false
		opts.append(pl)
	if area > w * h:
		return false
	opts.sort_custom(func(a, b): return a.size() < b.size())
	return _pack(opts, 0, 0)


static func _pack(opts: Array, i: int, used: int) -> bool:
	if i >= opts.size():
		return true
	for m in opts[i]:
		if (used & m) == 0 and _pack(opts, i + 1, used | m):
			return true
	return false


# ------------------------------------------------------------------ F1 stats / F2 damage

## The rows of the game's own Stats tab: [[label, value], …]. Empty until that tab
## has been opened once in this session.
static func game_stat_rows(root: Node) -> Array:
	var st = root.find_child("StatsTab", true, false)
	var out: Array = []
	if st == null:
		return out
	for row in st.get_children():
		if not (row is HBoxContainer):
			continue
		var labels: Array = []
		for c in row.get_children():
			if c is Label:
				labels.append(c.text)
		if labels.size() >= 2 and str(labels[0]) != "":
			out.append([str(labels[0]), str(labels[1])])
	return out


## Item fields worth checking: numbers that aren't 0, effect/status names, bonus dicts.
const _TOUCH_STRING_HINTS := ["trigger", "effect", "status", "stat", "field", "scale", "gem_", "per_tag", "adjacent"]

## Does this item do anything with one of these keys? (field names for numbers,
## values for effect / status names, keys of its gathered bonuses.)
static func item_touches(it, keys: Array) -> bool:
	if it == null or keys.is_empty():
		return false
	for pr in it.get_property_list():
		if not (int(pr["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var n: String = pr["name"]
		var v = it.get(n)
		match typeof(v):
			TYPE_INT, TYPE_FLOAT:
				if v != 0 and n != "level" and not n.ends_with("price"):
					for k in keys:
						if n.find(k) >= 0:
							return true
			TYPE_STRING, TYPE_STRING_NAME:
				var sv := str(v).to_lower()
				if sv == "":
					continue
				var hinted := false
				for h in _TOUCH_STRING_HINTS:
					if n.find(h) >= 0:
						hinted = true
						break
				if hinted:
					for k in keys:
						if sv.find(k) >= 0:
							return true
			TYPE_DICTIONARY:
				for kk in v:
					if is_num(v[kk]) and v[kk] != 0:
						for k in keys:
							if str(kk).to_lower().find(k) >= 0:
								return true
	return false


# ------------------------------------------------------------------ runic pedestal

## Runic pedestal: {node, grid, size, cell, text, cells: {Vector2i: item}} or {}.
## cells = which loadout cell each equipped item covers (from the inventory placements).
static func rune_info(root: Node, char_id: String) -> Dictionary:
	var se = root.find_child("SlotBlessEncounter", true, false)
	if se == null or not (se is CanvasItem) or not se.is_visible_in_tree() or p(se, "_used", false):
		return {}
	var grid = p(se, "_grid")
	if not (grid is Control):
		return {}
	var gsize = p(grid, "_size", Vector2i.ZERO)
	var cell = p(grid, "_cell", 0.0)
	if typeof(gsize) != TYPE_VECTOR2I or not is_num(cell) or float(cell) <= 0.0:
		return {}
	var line = p(se, "_rune_line")
	var text := str(line.text) if line is Label else ""
	var inv = inventory_of(root, char_id)
	var cells := {}
	var pls = p(inv, "placements", [])
	if typeof(pls) == TYPE_ARRAY:
		for pl in pls:
			if typeof(pl) != TYPE_DICTIONARY or int(pl.get("grid", -1)) != 0:
				continue
			var it = pl.get("item")
			if it == null or not it.has_method("shape_cells"):
				continue
			var base := Vector2i(int(pl.get("x", 0)), int(pl.get("y", 0)))
			for c in _to_cells(it.call("shape_cells", int(pl.get("rot", 0)))):
				cells[base + c] = it
	return {"node": se, "grid": grid, "size": gsize, "cell": float(cell), "text": text, "cells": cells}


# ------------------------------------------------------------------ tag links

## Item types an item "looks for": adjacency (adjacent_tag / adjacent_also_tag),
## per-tag bonuses (per_tag_tag), trigger rules ("tag:beast"), owned-tag scaling.
static func tag_wants(it) -> Array:
	var out: Array = []
	for f in ["adjacent_tag", "adjacent_also_tag", "per_tag_tag"]:
		var v := name_of(p(it, f, "")).to_lower()
		if v != "" and v != "<null>" and not out.has(v):
			out.append(v)
	var rule := str(p(it, "trigger_per_rule", ""))
	if rule.begins_with("tag:"):
		var t := rule.substr(4).to_lower()
		if t != "" and not out.has(t):
			out.append(t)
	if str(p(it, "scale_source", "")) == "owned_tag":
		var k := str(p(it, "scale_key", "")).to_lower()
		if k != "" and not out.has(k):
			out.append(k)
	return out


## The colour the game uses for a type: read from a visible chip showing that type
## (tooltip / tag row), else a stable made-up colour.
static func tag_color(root: Node, tag: String) -> Color:
	var found = _find_chip(root, tag.to_lower())
	if found is Control:
		var pnl = found
		while pnl != null and not (pnl is PanelContainer):
			pnl = pnl.get_parent()
		if pnl is PanelContainer:
			var sb = pnl.get_theme_stylebox("panel")
			if sb is StyleBoxFlat:
				var c: Color = sb.border_color
				if c.a < 0.1 or c.v < 0.15:
					c = sb.bg_color
				if c.a > 0.1:
					c.a = 1.0
					return c.lightened(0.15)
	return Color.from_hsv(float(abs(tag.hash()) % 360) / 360.0, 0.55, 1.0)


static func _find_chip(n: Node, tag: String):
	for child in n.get_children():
		var c = child  # untyped on purpose (Label / RichTextLabel members)
		if c is CanvasItem and not c.visible:
			continue
		if c is Label or c is RichTextLabel:
			var raw = c.get_parsed_text() if c is RichTextLabel else c.text
			var txt := str(raw).strip_edges().to_lower()
			var gp = c.get_parent().get_parent() if c.get_parent() != null else null
			if txt == tag and gp is PanelContainer:
				return c
		var r = _find_chip(c, tag)
		if r != null:
			return r
	return null
