extends RefCounted
# Live per-item trigger statistics and "what triggers this?" analysis.
# Counts come from EventBus.equip_piece_triggered(placement) filtered to the
# player's equipped items so rival/co-op triggers never pollute the numbers.

const S = preload("res://dbo/state.gd")
const I18n = preload("res://dbo/i18n.gd")

var last_fight := {}   # item instance_id -> int (active / most recent fight)
var run_total := {}    # item instance_id -> int (cumulative across the run)
var fights := 0
var _run_seed := 0
var _cap_cache := {}   # item instance_id -> int
var _cap_rx: RegEx = null


func on_battle_started() -> void:
	last_fight.clear()
	fights += 1


func sync_run(in_run: bool, run_seed: int) -> void:
	if not in_run:
		if _run_seed != 0 or not last_fight.is_empty() or not run_total.is_empty():
			reset_run()
		_run_seed = 0
		return
	if run_seed != 0 and run_seed != _run_seed:
		reset_run()
		_run_seed = run_seed


func reset_run() -> void:
	last_fight.clear()
	run_total.clear()
	_cap_cache.clear()
	fights = 0


func on_piece_triggered(placement: Dictionary, equipped_items: Array) -> bool:
	var it = placement.get("item")
	if not S.is_item(it) or equipped_items.is_empty():
		return false
	if not equipped_items.has(it):
		return false
	var iid: int = it.get_instance_id()
	last_fight[iid] = int(last_fight.get(iid, 0)) + 1
	run_total[iid] = int(run_total.get(iid, 0)) + 1
	return true


func counts_for(it) -> Dictionary:
	if not S.is_item(it):
		return {"last": 0, "total": 0}
	var iid: int = it.get_instance_id()
	return {
		"last": int(last_fight.get(iid, 0)),
		"total": int(run_total.get(iid, 0)),
	}


## Per-battle trigger cap for an item (0 = uncapped / unknown).
func trigger_cap(it, placement: Dictionary, resolver) -> int:
	if not S.is_item(it):
		return 0
	if str(S.p(it, "react_to", "")) != "" and resolver != null and is_instance_valid(resolver) \
			and resolver.has_method("_react_budget") and not placement.is_empty():
		var budget = resolver.call("_react_budget", placement)
		if S.is_num(budget):
			return maxi(0, int(budget))
	var lim := int(S.p(it, "trigger_limit", 0))
	if lim > 0:
		return lim
	var pcap := int(S.p(it, "trigger_per_cap", 0))
	if pcap > 0:
		return pcap
	# Fallback for unplaced / shop items (e.g. King of Coins): parse "up to N times".
	var iid: int = it.get_instance_id()
	if _cap_cache.has(iid):
		return int(_cap_cache[iid])
	var cap := 0
	var desc = S.call0(it, "english_description")
	if typeof(desc) == TYPE_STRING and desc != "":
		if _cap_rx == null:
			_cap_rx = RegEx.new()
			_cap_rx.compile("(?i)up to\\s+(\\d+)\\s+times")
		var m := _cap_rx.search(desc)
		if m != null:
			cap = int(m.get_string(1))
	_cap_cache[iid] = cap
	return cap


## "What actually triggers this?" -> {has_triggers, sources: [{item, name, reason}], cap, self_label, unresolved}.
func analyze_triggers(it, root: Node, equipped_items: Array, resolver = null, char_id := "") -> Dictionary:
	var out := {"has_triggers": false, "sources": [], "cap": 0, "self_label": "", "unresolved": false}
	if not S.is_item(it):
		return out
	var inv = S.inventory_of(root, char_id)
	var eq_placements: Array = []
	if inv != null and is_instance_valid(inv) and inv.has_method("equipped_placements"):
		var raw = inv.call("equipped_placements")
		if typeof(raw) == TYPE_ARRAY:
			eq_placements = raw
	var my_pl := {}
	for pl in eq_placements:
		if typeof(pl) == TYPE_DICTIONARY and pl.get("item") == it:
			my_pl = pl
			break

	var react_to := str(S.p(it, "react_to", "")).strip_edges()
	var tt := str(S.p(it, "trigger_type", "")).strip_edges().to_lower()
	var tt2 := str(S.p(it, "trigger2_type", "")).strip_edges().to_lower()
	var cap := trigger_cap(it, my_pl, resolver)
	var self_label := _trigger_label(it)
	var has_triggers: bool = react_to != "" or tt != "" or tt2 != "" \
		or int(S.p(it, "item_type", -1)) == 1 or S.p(it, "grants_status_on_hit") != null

	var sources: Array = []
	var seen := {}

	# Branch 1: Reactive items (react_to != "")
	var unresolved := false
	if react_to != "":
		var use_engine: bool = resolver != null and is_instance_valid(resolver) \
			and resolver.has_method("reacts_to") and not my_pl.is_empty() and not eq_placements.is_empty()
		if not use_engine and not _react_rule_known(react_to):
			unresolved = true
		elif use_engine:
			for other_pl in eq_placements:
				if typeof(other_pl) != TYPE_DICTIONARY:
					continue
				var other = other_pl.get("item")
				if not S.is_item(other) or other == it or seen.has(other):
					continue
				var reason := _can_trigger(other)
				if reason == "":
					continue
				if not bool(resolver.call("reacts_to", my_pl, other_pl, eq_placements, react_to)):
					continue
				seen[other] = true
				sources.append({"item": other, "name": str(S.p(other, "display_name", "?")), "reason": reason})
		else:
			for other in equipped_items:
				if not S.is_item(other) or other == it or seen.has(other):
					continue
				var reason := _can_trigger(other)
				if reason == "":
					continue
				if not _react_matches_fallback(react_to, other):
					continue
				seen[other] = true
				sources.append({"item": other, "name": str(S.p(other, "display_name", "?")), "reason": reason})

	# Branch 2: Standard trigger (timed / sweep / on_hit / on_crit / on_attack ...)
	elif tt != "" or tt2 != "":
		var types := [tt, tt2]
		if "on_hit" in types or "on_crit" in types or "on_attack" in types:
			var want_crit: bool = "on_crit" in types
			for other in equipped_items:
				if not S.is_item(other) or other == it or seen.has(other):
					continue
				if int(S.p(other, "item_type", -1)) == 1:
					seen[other] = true
					sources.append({"item": other, "name": str(S.p(other, "display_name", "?")), "reason": I18n.t("trig_weapon")})
				elif want_crit and (float(S.p(other, "bonus_crit_chance", 0.0)) > 0.0 or float(S.p(other, "crit_chance", 0.0)) > 0.0):
					seen[other] = true
					sources.append({"item": other, "name": str(S.p(other, "display_name", "?")), "reason": I18n.t("trig_crit_boost")})
		if "timed" in types or "sweep" in types or "interval" in types:
			var candidates: Array = equipped_items
			if not my_pl.is_empty() and inv != null and is_instance_valid(inv) and inv.has_method("board_neighbours"):
				var nbs = inv.call("board_neighbours", eq_placements, my_pl, "")
				if typeof(nbs) == TYPE_ARRAY:
					candidates = []
					for nb in nbs:
						var o = nb.get("item") if typeof(nb) == TYPE_DICTIONARY else nb
						if S.is_item(o):
							candidates.append(o)
			for other in candidates:
				if not S.is_item(other) or other == it or seen.has(other):
					continue
				if bool(S.p(other, "haste_adjacent", false)):
					seen[other] = true
					sources.append({"item": other, "name": str(S.p(other, "display_name", "?")), "reason": I18n.t("trig_haste_adj")})
				elif int(S.p(other, "grants_repeat_adjacent", 0)) > 0:
					seen[other] = true
					sources.append({"item": other, "name": str(S.p(other, "display_name", "?")), "reason": I18n.t("trig_repeat_adj")})

	out["has_triggers"] = has_triggers
	out["sources"] = sources
	out["cap"] = cap
	out["self_label"] = self_label
	out["unresolved"] = unresolved
	return out


func _can_trigger(other) -> String:
	var tt := str(S.p(other, "trigger_type", "")).strip_edges().to_lower()
	if tt != "":
		return _label_for_type(tt, float(S.p(other, "trigger_seconds", 0.0)))
	var tt2 := str(S.p(other, "trigger2_type", "")).strip_edges().to_lower()
	if tt2 != "":
		return _label_for_type(tt2, float(S.p(other, "trigger2_seconds", 0.0)))
	if str(S.p(other, "react_to", "")).strip_edges() != "":
		return I18n.t("trig_react")
	if int(S.p(other, "item_type", -1)) == 1:
		return I18n.t("trig_weapon")
	if S.p(other, "grants_status_on_hit") != null:
		return I18n.t("trig_on_hit")
	return ""


func _trigger_label(it) -> String:
	var parts: Array = []
	var tt := str(S.p(it, "trigger_type", "")).strip_edges().to_lower()
	if tt != "":
		var l1 := _label_for_type(tt, float(S.p(it, "trigger_seconds", 0.0)))
		if l1 != "" and not parts.has(l1):
			parts.append(l1)
	var tt2 := str(S.p(it, "trigger2_type", "")).strip_edges().to_lower()
	if tt2 != "":
		var l2 := _label_for_type(tt2, float(S.p(it, "trigger2_seconds", 0.0)))
		if l2 != "" and not parts.has(l2):
			parts.append(l2)
	if str(S.p(it, "react_to", "")).strip_edges() != "":
		var lr := I18n.t("trig_react")
		if lr != "" and not parts.has(lr):
			parts.append(lr)
	return " + ".join(PackedStringArray(parts))


func _label_for_type(tt: String, secs: float) -> String:
	match tt:
		"timed", "interval":
			return I18n.t("trig_every_s", [secs]) if secs > 0.0 else tt
		"sweep":
			return I18n.t("trig_sweep")
		"on_hit":
			return I18n.t("trig_on_hit")
		"on_crit":
			return I18n.t("trig_on_crit")
		"on_hurt":
			return I18n.t("trig_on_hurt")
		"on_dodge":
			return I18n.t("trig_on_dodge")
		"on_block":
			return I18n.t("trig_on_block")
		"on_attack":
			return I18n.t("trig_on_attack")
		"battle_start":
			return I18n.t("trig_battle_start")
	return tt.replace("_", " ")


func _react_rule_known(react_to: String) -> bool:
	var rule := react_to.strip_edges().to_lower()
	return rule in ["any", "other", "any_item", "item", "weapon"] or rule.begins_with("tag:")


func _react_matches_fallback(react_to: String, other) -> bool:
	var rule := react_to.strip_edges().to_lower()
	if rule in ["any", "other", "any_item", "item"]:
		return true
	if rule.begins_with("tag:"):
		var tag := rule.substr(4).strip_edges()
		return tag != "" and S.item_tags(other).has(tag)
	if rule == "weapon":
		return int(S.p(other, "item_type", -1)) == 1
	return false
