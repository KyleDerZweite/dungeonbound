extends RefCounted
# Item scoring, in "HP equivalents".
#   stats:   flat item stats x weights
#   effects: rough estimate = triggers per battle x value per trigger
# Adjacency, edge, scaling and per-tag bonuses are only listed ("not scored").

const S = preload("res://dbo/state.gd")

const WEIGHTS_PATH := "user://dbo_weights.json"

# [stat key, item field, label, is_percent]
const STATS := [
	["hp", "bonus_hp", "HP", false],
	["atk", "bonus_atk", "ATK", false],
	["armor", "bonus_armor", "Armor", false],
	["block", "bonus_block_chance", "Block", true],
	["block_regen", "bonus_block_regen", "Block regen", true],
	["speed", "bonus_speed", "Speed", false],
	["dodge", "bonus_dodge", "Dodge", true],
	["crit", "bonus_crit", "Crit", true],
	["crit_mult", "bonus_crit_mult", "Crit dmg", true],
	["multistrike", "bonus_multistrike", "Multistrike", true],
	["lifesteal", "lifesteal", "Lifesteal", true],
	["magic_resist", "bonus_magic_resist", "Magic res", true],
	["thorns", "bonus_thorns", "Thorns", false],
	["mana", "bonus_mana", "Mana", false],
	["luck", "bonus_luck", "Luck", false],
	["gold_find", "bonus_gold_find", "Gold find", true],
	["xp_find", "bonus_xp_find", "XP find", true],
]

# [item field, stat key it converts into, player field used as base]
const PCT_OF_BASE := [
	["bonus_hp_percent_of_base", "hp", "base_max_hp"],
	["bonus_atk_percent_of_base", "atk", "base_atk"],
	["bonus_armor_percent_of_base", "armor", "base_armor"],
	["bonus_atk_pct", "atk", "atk"],
]

# Value of one unit of each stat, in HP equivalents.
# Percent stats are per 1.0 (= 100%), so dodge 400 means +1% dodge ~ 4 HP.
# fx_* = value of ONE trigger of an effect, per point/stack of its amount.
const DEFAULT_WEIGHTS := {
	"hp": 1.0, "atk": 5.0, "armor": 3.0, "block": 250.0, "block_regen": 100.0,
	"speed": 12.0, "dodge": 400.0, "crit": 200.0, "crit_mult": 120.0,
	"multistrike": 300.0, "lifesteal": 300.0, "magic_resist": 250.0,
	"thorns": 2.0, "mana": 3.0, "luck": 2.0, "gold_find": 20.0, "xp_find": 20.0,
	# assumptions
	"fx_battle_seconds": 20.0, "fx_event_rate": 0.25, "fx_hit_rate": 0.8, "fx_default_sweep": 4.0,
	"fx_temp_factor": 0.5,  # a stat gained mid-battle is worth ~half the permanent stat
	"fx_perm_mult": 3.0,    # fallback if the run length is unknown
	"fx_run_floors": 8.0,   # floors in a run (dungeon); permanent gains are valued over what's left
	"fx_battles_per_floor": 3.0,
	# value of one trigger, per point of amount
	"fx_atk": 2.0, "fx_armor": 0.6, "fx_thorns": 1.0, "fx_heal": 0.5, "fx_smite": 0.35,
	"fx_mana": 1.0, "fx_gold": 0.2, "fx_generic": 1.0,
	# value per stack of a status
	"st_burn": 0.8, "st_bleed": 0.8, "st_poison": 1.0, "st_freeze": 6.0, "st_stun": 6.0,
	"st_terror": 5.0, "st_root": 4.0, "st_slow": 3.0, "st_weak": 3.0, "st_vulnerable": 3.0,
	"st_curse": 3.0, "st_blind": 4.0, "st_silence": 4.0, "st_hindered": 3.0, "st_unhealing": 2.0,
	"st_charge": 1.5, "st_resilient": 2.0, "st_regen": 0.8, "st_reflect": 1.0, "st_enrage": 2.0,
}

# Effect name -> [how to value it, scale amount by this player field ("" = none), permanent?]
# "fx_*" = per-point value, "stat:<key>" = like the stat weight (x temp factor), "status" = by status id.
const FX_TABLE := {
	"gain_atk": ["fx_atk", "", false], "gain_atk_climb": ["fx_atk", "", false],
	"gain_atk_perm": ["fx_atk", "", true], "gain_atk_pct": ["fx_atk", "atk", false],
	"gain_atk_perm_pct": ["fx_atk", "atk", true], "gain_atk_foe_pct": ["fx_atk", "atk", false],
	"gain_armor": ["fx_armor", "", false], "gain_armor_climb": ["fx_armor", "", false],
	"gain_armor_if_hurt": ["fx_armor", "", false], "gain_armor_perm": ["fx_armor", "", true],
	"gain_base_armor": ["fx_armor", "", true], "gain_armor_pct": ["fx_armor", "armor", false],
	"gain_armor_hp_pct": ["fx_armor", "max_hp", false],
	"gain_thorns": ["fx_thorns", "", false], "gain_thorns_perm": ["fx_thorns", "", true],
	"heal": ["fx_heal", "", false], "heal_max_pct": ["fx_heal", "max_hp", false],
	"heal_pct_of_hit": ["fx_heal", "atk", false],
	"smite": ["fx_smite", "", false],
	"gain_block_chance": ["stat:block", "", false], "gain_multistrike": ["stat:multistrike", "", false],
	"gain_dodge": ["stat:dodge", "", false], "gain_dodge_perm": ["stat:dodge", "", true],
	"gain_speed": ["stat:speed", "", false], "gain_speed_climb": ["stat:speed", "", false],
	"gain_max_hp": ["stat:hp", "", false], "gain_max_hp_climb": ["stat:hp", "", false],
	"gain_max_hp_perm": ["stat:hp", "", true],
	"gain_mana": ["fx_mana", "", false], "gain_max_mana_perm": ["fx_mana", "", true],
	"gain_gold": ["fx_gold", "", false], "bank_gold": ["fx_gold", "", false],
	"enemy_status": ["status", "", false], "self_status": ["status", "", false],
}


const PHASES := [
	{"type": "trigger_type", "chance": "trigger_chance", "secs": "trigger_seconds",
		"status": "trigger_status_id", "limit": "trigger_limit",
		"fx": [["trigger_effect", "trigger_amount"], ["trigger_effect_2", "trigger_amount_2"]]},
	{"type": "trigger2_type", "chance": "trigger2_chance", "secs": "trigger2_seconds",
		"status": "trigger2_status_id", "limit": "",
		"fx": [["trigger2_effect", "trigger2_amount"], ["trigger2_effect_2", "trigger2_amount_2"]]},
]

# Mechanics we don't value yet: [field, label]
const EXTRAS := [
	["edge_stat", "edge bonus"],
	["weapon_synergy_stat", "weapon synergy"],
	["chain_effect", "chain"], ["self_status_id", "self status"],
]

# Positional stat names -> [stat key, player field used when the amount is a percentage]
const POS_STATS := {
	"damage": ["atk", "atk"], "dmg": ["atk", "atk"], "atk": ["atk", "atk"], "attack": ["atk", "atk"],
	"hp": ["hp", "max_hp"], "max_hp": ["hp", "max_hp"], "armor": ["armor", "armor"],
	"speed": ["speed", ""], "crit": ["crit", ""], "dodge": ["dodge", ""], "block": ["block", ""],
	"lifesteal": ["lifesteal", ""], "multistrike": ["multistrike", ""], "multi_trigger": ["multistrike", ""],
	"thorns": ["thorns", ""], "magic_resist": ["magic_resist", ""],
}
const MAX_NEIGHBOURS := 4  # realistic cap on matching neighbours on the board


static func load_weights(char_id: String) -> Dictionary:
	var all := {}
	if FileAccess.file_exists(WEIGHTS_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(WEIGHTS_PATH))
		if typeof(parsed) == TYPE_DICTIONARY:
			all = parsed
	else:
		var f := FileAccess.open(WEIGHTS_PATH, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify({
				"_help": "Value of 1 unit of each stat in HP-equivalents. Percent stats are per 1.0 (=100%). fx_* = value of one trigger per point/stack. 'default' applies to everyone; add a block named after a character id (e.g. 'crusader') to override. Missing keys use built-in defaults. Toggle the overlay (F8) to reload.",
				"default": DEFAULT_WEIGHTS,
			}, "  "))
	# Add any new default keys to the file (keeps your edits), and drop retired ones.
	if not all.is_empty():
		var d = all.get("default", {})
		if typeof(d) == TYPE_DICTIONARY:
			var changed := false
			for k in DEFAULT_WEIGHTS:
				if not d.has(k):
					d[k] = DEFAULT_WEIGHTS[k]
					changed = true
			for k in d.keys():
				if not DEFAULT_WEIGHTS.has(k):
					d.erase(k)
					changed = true
			if changed:
				all["default"] = d
				var f := FileAccess.open(WEIGHTS_PATH, FileAccess.WRITE)
				if f:
					f.store_string(JSON.stringify(all, "  "))
	var w := DEFAULT_WEIGHTS.duplicate()
	for src in [all.get("default", {}), all.get(char_id, {})]:
		if typeof(src) == TYPE_DICTIONARY:
			for k in src:
				if w.has(k) and S.is_num(src[k]):
					w[k] = float(src[k])
	return w


static func label(key: String) -> Array:
	for s in STATS:
		if s[0] == key:
			return [s[2], s[3]]
	return [key, false]


static func fmt(key: String, v: float) -> String:
	if key == "effects":
		return "%+.0f effects (est.)" % v
	if key == "positional":
		return "%+.0f adjacency (best case)" % v
	var l := label(key)
	if l[1]:
		var pct := v * 100.0
		var f := "%+.1f%%" if absf(pct) < 10.0 and absf(pct - roundf(pct)) > 0.05 else "%+.0f%%"
		return (f % pct) + " " + l[0]
	var g := "%+.0f" if absf(v - roundf(v)) < 0.05 else "%+.1f"
	return (g % v) + " " + l[0]


static func grade(v: float) -> String:
	if v >= 60.0:
		return "S"
	if v >= 30.0:
		return "A"
	if v >= 15.0:
		return "B"
	if v >= 5.0:
		return "C"
	return "D"


# ------------------------------------------------------------------ stats

static func stat_vec(it, player) -> Dictionary:
	var v := {}
	for s in STATS:
		var x = S.p(it, s[1], 0)
		if S.is_num(x) and x != 0:
			v[s[0]] = v.get(s[0], 0.0) + float(x)
	for c in PCT_OF_BASE:
		var pct = S.p(it, c[0], 0)
		if S.is_num(pct) and pct != 0:
			var base = S.p(player, c[2], 0)
			if S.is_num(base) and base > 0:
				v[c[1]] = v.get(c[1], 0.0) + float(pct) * float(base)
	# Growth the item has gathered so far (permanent bonuses stored on the item).
	var pb = S.p(it, "perm_bonuses", {})
	if typeof(pb) == TYPE_DICTIONARY:
		for k in pb:
			var key := _stat_key(str(k))
			if key != "" and S.is_num(pb[k]):
				v[key] = v.get(key, 0.0) + float(pb[k])
	return v


## "bonus_atk" / "atk" / "damage" / "speed_flat" -> our stat key ("" if unknown).
static func _stat_key(name: String) -> String:
	var n := name.to_lower().trim_suffix("_flat")
	for st in STATS:
		if st[1] == n or st[0] == n:
			return st[0]
	if POS_STATS.has(n):
		return POS_STATS[n][0]
	return ""


static func value(vec: Dictionary, w: Dictionary) -> float:
	var total := 0.0
	for k in vec:
		total += vec[k] * w.get(k, 0.0)
	return total


# ------------------------------------------------------------------ effects

## ctx: {player, sweep_period (s, 0 = unknown)}
## Returns {value, lines: [String], rough: bool}
static func effects(it, ctx: Dictionary, w: Dictionary) -> Dictionary:
	var out := {"value": 0.0, "lines": [], "rough": false}
	var battle := float(w["fx_battle_seconds"])
	for ph in PHASES:
		var ttype := str(S.p(it, ph["type"], ""))
		if ttype == "":
			continue
		var n := _per_battle(it, ttype, ph, ctx, w, battle)
		if n["rough"]:
			out["rough"] = true
		for fx in ph["fx"]:
			var eff := str(S.p(it, fx[0], ""))
			if eff == "" or eff == "0":
				continue
			var v := _per_trigger(eff, S.name_of(S.p(it, ph["status"], "")), S.p(it, fx[1], 0), ctx, w)
			if v["rough"]:
				out["rough"] = true
			var total: float = v["value"] * n["count"]
			out["value"] += total
			out["lines"].append("%s – %s ≈ %+.0f" % [n["label"], v["desc"], total])

	# Statuses applied at battle start.
	var ss := S.name_of(S.p(it, "start_status", ""))
	if ss != "":
		var v := _per_trigger(ss, ss, S.p(it, "start_stacks", 1), ctx, w)
		out["value"] += v["value"]
		out["lines"].append("battle start – %s ≈ %+.0f" % [v["desc"], v["value"]])

	# Statuses granted on hit (up to three).
	for suf in ["", "_2", "_3"]:
		var st := S.name_of(S.p(it, "grants_status_on_hit" + suf, ""))
		if st == "":
			continue
		var chance = S.p(it, "grants_status_chance" + suf, 0)
		var c := float(chance) if S.is_num(chance) and chance > 0 else 1.0
		var hits := battle * float(w["fx_hit_rate"]) * c
		var v := _per_trigger(st, st, S.p(it, "grants_status_stacks" + suf, 1), ctx, w)
		var total: float = v["value"] * hits
		out["value"] += total
		out["rough"] = true
		out["lines"].append("on hit %.0f%% – %s ≈ %+.0f" % [c * 100.0, v["desc"], total])

	# Item Crit: chance for this item's own effects to count double.
	var ic = S.p(it, "item_crit_chance", 0)
	if S.is_num(ic) and ic > 0 and out["value"] > 0.0:
		var extra: float = out["value"] * float(ic)
		out["value"] += extra
		out["lines"].append("item crit %.0f%% – effects count double that often ≈ %+.0f" % [float(ic) * 100.0, extra])
	var mana = S.p(it, "mana_cost", 0)
	if S.is_num(mana) and mana > 0:
		out["lines"].append("costs %d mana per trigger (not factored in)" % int(mana))
		out["rough"] = true
	return out


static func _per_battle(it, ttype: String, ph: Dictionary, ctx: Dictionary, w: Dictionary, battle: float) -> Dictionary:
	var count := 1.0
	var lbl := ttype
	var rough := false
	match ttype:
		"timed":
			var secs = S.p(it, ph["secs"], 0)
			var s := float(secs) if S.is_num(secs) and secs > 0 else 5.0
			count = battle / s
			lbl = "every %.1fs" % s
		"sweep":
			var period := float(ctx.get("sweep_period", 0.0))
			if period <= 0.0:
				period = float(w["fx_default_sweep"])
				rough = true
			count = battle / period
			lbl = "each sweep (~%.1fs%s)" % [period, "?" if rough else ""]
		"battle_start":
			count = 1.0
			lbl = "battle start"
		_:
			count = battle * float(w["fx_event_rate"])
			lbl = "%s (guess ×%.0f)" % [ttype, count]
			rough = true
	var chance = S.p(it, ph["chance"], 0)
	if S.is_num(chance) and chance > 0 and chance < 1:
		count *= float(chance)
		lbl += " %.0f%%" % (chance * 100.0)
	if ph["limit"] != "":
		var lim = S.p(it, ph["limit"], 0)
		if S.is_num(lim) and lim > 0:
			count = minf(count, float(lim))
	return {"count": count, "label": lbl, "rough": rough}


static func _per_trigger(eff: String, status: String, amount, ctx: Dictionary, w: Dictionary) -> Dictionary:
	var a := float(amount) if S.is_num(amount) else 0.0
	var pl = ctx.get("player")
	var row: Array = FX_TABLE.get(eff, [])
	if eff == status:  # battle-start / on-hit statuses come in as a bare status name
		row = ["status", "", false]
	if row.is_empty():
		return {"value": maxf(a, 1.0) * float(w["fx_generic"]), "desc": "%s %s (unknown, guessed)" % [eff, _num(a)], "rough": true}
	if a == 0.0:
		a = 1.0
	var desc := eff + (" " + status if status != "" and status != eff else "") + " " + _num(a)
	# Scale by a player stat, e.g. gain_atk_pct 0.08 -> 8% of your ATK.
	if row[1] != "":
		var base = S.p(pl, row[1], 0)
		if S.is_num(base) and base > 0:
			a *= float(base)
			desc += " (=%s)" % _num(a)
	var v := 0.0
	var rough := false
	var how: String = row[0]
	if how == "status" and status.to_lower() == "regen":
		# Regen: heals each second per stack (+0.05% max HP per stack), then loses a stack,
		# so n stacks heal n + (n-1) + ... + 1 = n(n+1)/2 times the per-stack amount.
		var max_hp := float(S.p(pl, "max_hp", 0)) if S.is_num(S.p(pl, "max_hp", 0)) else 0.0
		var per_stack := 1.0 + 0.0005 * max_hp
		v = a * (a + 1.0) / 2.0 * per_stack * float(w.get("fx_heal", 0.5))
		desc += " (≈%d HP)" % roundi(a * (a + 1.0) / 2.0 * per_stack)
	elif how == "status":
		var key := "st_" + status.to_lower()
		v = a * float(w.get(key, w["fx_generic"]))
		rough = not w.has(key)
	elif how.begins_with("stat:"):
		v = a * float(w.get(how.substr(5), 0.0)) * float(w["fx_temp_factor"])
	else:
		v = a * float(w.get(how, w["fx_generic"]))
	if row[2]:
		# A permanent gain keeps paying off in every fight left in the run.
		v *= float(ctx.get("perm_mult", w["fx_perm_mult"]))
		desc += " permanent"
	return {"value": v, "desc": desc, "rough": rough}


## Seconds with up to two decimals: 6.25, 5.5, 7.
static func _secs(v: float) -> String:
	var t := "%.2f" % v
	return t.trim_suffix("0").trim_suffix("0").trim_suffix(".")


static func _num(v: float) -> String:
	return ("%.0f" if absf(v - roundf(v)) < 0.05 else "%.1f") % v


static func extras(it) -> Array:
	var out: Array = []
	for e in EXTRAS:
		var x := S.name_of(S.p(it, e[0], ""))
		if x != "" and x != "0":
			out.append("%s: %s" % [e[1], x])
	if S.p(it, "haste_adjacent", false):
		out.append("hastes adjacent")
	return out


# ------------------------------------------------------------------ positional (adjacency / per tag)

## Does `other` count for a tag like "weapon" or "fire"?
static func _has_tag(other, tag: String) -> bool:
	var t := tag.to_lower()
	if t == "weapon" or t == "weapons":
		return int(S.p(other, "slot", -1)) == 0
	var tags = S.p(other, "tags", [])
	if typeof(tags) == TYPE_ARRAY:
		for x in tags:
			if S.name_of(x).to_lower() == t:
				return true
	return false


## Value of `amount` of a positional stat (e.g. damage 0.05 = +5% of your ATK).
static func _pos_value(stat: String, amount: float, ctx: Dictionary, w: Dictionary) -> Array:
	var row: Array = POS_STATS.get(stat.to_lower(), [])
	if row.is_empty():
		return [0.0, false]
	var a := amount
	if row[1] != "" and absf(a) < 1.0:
		var base = S.p(ctx.get("player"), row[1], 0)
		a *= float(base) if S.is_num(base) else 0.0
	return [a * float(w.get(row[0], 0.0)), true]


## Best-case bonus from adjacency and per-tag rules, counting your equipped items.
## {value, lines}
static func positional(it, ctx: Dictionary, w: Dictionary) -> Dictionary:
	var out := {"value": 0.0, "lines": []}
	var others: Array = []
	for o in ctx.get("equipped_items", []):
		if o != it:
			others.append(o)
	# Adjacency: "+X per <tag> adjacent"
	var stat := str(S.p(it, "adjacent_stat", ""))
	var amt = S.p(it, "adjacent_amount", 0)
	var tag := S.name_of(S.p(it, "adjacent_tag", ""))
	if stat != "" and S.is_num(amt) and amt != 0:
		var n := 0
		for o in others:
			if tag == "" or _has_tag(o, tag):
				n += 1
		var cap := MAX_NEIGHBOURS if str(S.p(it, "adjacent_side", "")) == "" else 2
		n = mini(n, cap)
		if n < int(S.p(it, "adjacent_min", 1)):
			n = 0
		var pv := _pos_value(stat, float(amt) * n, ctx, w)
		if pv[1]:
			out["value"] += pv[0]
			out["lines"].append("adjacency: %s %s per %s next to it – you have %d → ≈ %+.0f (best case)" % [
				_num(float(amt) * (100.0 if absf(float(amt)) < 1.0 else 1.0)) + ("%" if absf(float(amt)) < 1.0 else ""),
				stat, tag if tag != "" else "item", n, pv[0]])
		else:
			out["lines"].append("adjacency: %s %s per %s (not scored)" % [_num(float(amt)), stat, tag])
	# Per tag: "+X per <tag> item you have"
	var pstat := str(S.p(it, "per_tag_stat", ""))
	var pamt = S.p(it, "per_tag_amount", 0)
	var ptag := S.name_of(S.p(it, "per_tag_tag", ""))
	if pstat != "" and ptag != "" and S.is_num(pamt) and pamt != 0:
		var n := 0
		for o in others:
			if _has_tag(o, ptag):
				n += 1
		var pv := _pos_value(pstat, float(pamt) * n, ctx, w)
		if pv[1]:
			out["value"] += pv[0]
			out["lines"].append("per %s item: %s %s × %d ≈ %+.0f" % [ptag, _num(float(pamt)), pstat, n, pv[0]])
		else:
			out["lines"].append("per %s item: %s %s × %d (not scored)" % [ptag, _num(float(pamt)), pstat, n])
	return out


# ------------------------------------------------------------------ fusion: what gets lost

## Short names of an item's effects, e.g. ["every 6.25s: self_status resilient", "on hit: poison"].
static func effect_names(it) -> Array:
	var out: Array = []
	for ph in PHASES:
		var ttype := str(S.p(it, ph["type"], ""))
		if ttype == "":
			continue
		var when := ttype.replace("_", " ")
		if ttype == "timed":
			var secs = S.p(it, ph["secs"], 0)
			if S.is_num(secs) and secs > 0:
				when = "every %ss" % _secs(float(secs))
		for fx in ph["fx"]:
			var eff := str(S.p(it, fx[0], ""))
			if eff == "" or eff == "0":
				continue
			var st := S.name_of(S.p(it, ph["status"], ""))
			out.append("%s: %s%s" % [when, eff.replace("_", " "), (" " + st.to_lower()) if st != "" else ""])
	var ss := S.name_of(S.p(it, "start_status", ""))
	if ss != "":
		out.append("battle start: " + ss.to_lower())
	for suf in ["", "_2", "_3"]:
		var gh := S.name_of(S.p(it, "grants_status_on_hit" + suf, ""))
		if gh != "":
			out.append("on hit: " + gh.to_lower())
	return out


## An item's effects keyed by what they do (not when): {"gain armor": {amount, secs, name}}
static func effect_map(it) -> Dictionary:
	var out := {}
	# A trigger slot without its own interval runs on the item's main timer.
	var main_secs = S.p(it, "trigger_seconds", 0)
	for ph in PHASES:
		var ttype := str(S.p(it, ph["type"], ""))
		if ttype == "":
			continue
		var secs = S.p(it, ph["secs"], 0)
		if not (S.is_num(secs) and secs > 0):
			secs = main_secs
		for fx in ph["fx"]:
			var eff := str(S.p(it, fx[0], ""))
			if eff == "" or eff == "0":
				continue
			var st := S.name_of(S.p(it, ph["status"], "")).to_lower()
			var key := eff.replace("_", " ") + ((" " + st) if st != "" else "")
			var amt = S.p(it, fx[1], 0)
			var e: Dictionary = out.get(key, {"amount": 0.0, "secs": 0.0})
			e["amount"] = float(e["amount"]) + (float(amt) if S.is_num(amt) else 0.0)
			if ttype == "timed" and S.is_num(secs) and secs > 0:
				e["secs"] = float(secs)
			out[key] = e
	var ss := S.name_of(S.p(it, "start_status", "")).to_lower()
	if ss != "":
		out["battle start " + ss] = {"amount": float(S.p(it, "start_stacks", 1)), "secs": 0.0}
	for suf in ["", "_2", "_3"]:
		var gh := S.name_of(S.p(it, "grants_status_on_hit" + suf, "")).to_lower()
		if gh != "":
			out["on hit " + gh] = {"amount": float(S.p(it, "grants_status_stacks" + suf, 1)), "secs": 0.0}
	return out


## What one fusion variant gives up: compared with the two parents (effects dropped or
## weakened, slower timers) and with the other variant (stats it has less of).
static func fusion_losses(parents: Array, result, other, player) -> Array:
	var out: Array = []
	# Effects: dropped, weaker or slower than what the parents had.
	var before := {}
	for par in parents:
		var m := effect_map(par)
		for k in m:
			var e: Dictionary = before.get(k, {"amount": 0.0, "secs": 0.0})
			e["amount"] = float(e["amount"]) + float(m[k]["amount"])
			if float(m[k]["secs"]) > 0.0 and (float(e["secs"]) <= 0.0 or float(m[k]["secs"]) < float(e["secs"])):
				e["secs"] = float(m[k]["secs"])
			before[k] = e
	var after := effect_map(result)
	for k in before:
		if not after.has(k):
			out.append("no " + k)
			continue
		var da: float = float(before[k]["amount"]) - float(after[k]["amount"])
		if da > 0.0001:
			out.append("-%s %s" % [_num(da), k])
		# (A changed timer isn't listed: fusing merges the timers, whichever variant you pick.)
	# Stats: what this variant has less of than the other variant.
	if other != null:
		var mine := stat_vec(result, player)
		var theirs := stat_vec(other, player)
		for k in theirs:
			var d: float = float(theirs[k]) - float(mine.get(k, 0.0))
			if d > 0.0001:
				out.append(fmt(k, -d))
		var gm: int = S.gem_slot_counts(result)[1]
		var go: int = S.gem_slot_counts(other)[1]
		if go > gm and gm >= 0:
			out.append("-%d gem slot%s" % [go - gm, "" if go - gm == 1 else "s"])
	return out


# ------------------------------------------------------------------ scaling / growth

## Player field a "<stat>_pct" scaling is a percentage of.
const PCT_BASE := {"hp": "max_hp", "atk": "atk", "armor": "armor", "speed": "speed", "thorns": "thorns_damage"}


## "+X <stat> per <source unit>" items, valued at what you have now. Sources read
## generically: gold_N, kills, luck, owned_tag (+scale_key), anything about equipped
## items/pieces (counts your equipped items), else a player field of that name.
## {value, line, units, known} ("line" empty if the item doesn't scale).
static func scaling(it, ctx: Dictionary, w: Dictionary) -> Dictionary:
	var out := {"value": 0.0, "line": "", "units": 0.0, "known": false}
	var stat := str(S.p(it, "scale_stat", ""))
	var src := str(S.p(it, "scale_source", ""))
	var amt = S.p(it, "scale_amount", 0)
	if stat == "" or src == "" or not S.is_num(amt) or amt == 0:
		return out
	var pl = ctx.get("player")
	var units := 0.0
	var known := true
	var per := ""
	var key_s := str(S.p(it, "scale_key", ""))
	var eq: Array = ctx.get("equipped_items", [])
	if src.begins_with("gold_"):
		var div := float(src.substr(5)) if src.substr(5).is_valid_float() else 100.0
		units = float(ctx.get("gold", 0)) / maxf(div, 1.0)
		per = "per %d gold" % int(div)
	elif src == "kills":
		units = float(ctx.get("kills", 0))
		per = "per kill"
	elif src == "owned_tag" and key_s != "":
		for e in eq:
			if S.item_tags(e).has(key_s) or S.item_tags(e).has(key_s.to_lower()):
				units += 1.0
		per = "per %s item" % key_s
	elif src.find("equip") >= 0 or src.find("item") >= 0 or src.find("piece") >= 0:
		units = float(eq.size())
		per = "per equipped item"
	elif S.is_num(S.p(pl, src, null)):
		units = float(S.p(pl, src, 0))
		per = "per " + src.replace("_", " ")
	else:
		known = false
		per = "per " + src.replace("_", " ")
	var cap = S.p(it, "scale_cap_units", 0)
	var cap_txt := ""
	if S.is_num(cap) and cap > 0:
		units = minf(units, float(cap))
		cap_txt = " (max %d)" % int(cap)
	var a := float(amt)
	var base_name := stat.trim_suffix("_flat").trim_suffix("_pct").trim_suffix("_percent")
	var key := _stat_key(base_name)
	var is_pct := stat.ends_with("_pct") or stat.ends_with("_percent")
	var amt_txt := _num(a) if absf(a) >= 1.0 else ("%.2f" % a).trim_suffix("0")
	if is_pct:
		amt_txt = ("%.1f" % (a * 100.0)).trim_suffix(".0") + "%"
	out["line"] = "%s %s %s%s" % [amt_txt, base_name.replace("_", " "), per, cap_txt]
	out["units"] = units
	out["known"] = known
	if key == "" or not known:
		return out
	var gain := a * units
	if is_pct:
		var base = S.p(pl, PCT_BASE.get(key, base_name), 0)
		gain = gain * float(base) if S.is_num(base) else 0.0
	out["value"] = gain * float(w.get(key, 0.0))
	out["gain"] = gain
	out["key"] = key
	return out


## Short descriptions of how an item keeps growing (permanent gains + scaling), or [].
static func growth_lines(it, ctx: Dictionary, w: Dictionary) -> Array:
	var out: Array = []
	for ph in PHASES:
		var ttype := str(S.p(it, ph["type"], ""))
		if ttype == "":
			continue
		for fx in ph["fx"]:
			var eff := str(S.p(it, fx[0], ""))
			var row: Array = FX_TABLE.get(eff, [])
			if row.is_empty() or not row[2]:
				continue
			var a = S.p(it, fx[1], 0)
			var what := eff.trim_prefix("gain_").trim_suffix("_perm").replace("_", " ")
			out.append("+%s %s %s" % [_num(float(a) if S.is_num(a) else 0.0), what, ttype.replace("_", " ")])
	var sc := scaling(it, ctx, w)
	if sc["line"] != "":
		out.append(sc["line"])
	return out


# ------------------------------------------------------------------ combined

static func _lower_list(v) -> Array:
	var out: Array = []
	if typeof(v) == TYPE_ARRAY:
		for t in v:
			out.append(S.name_of(t).to_lower())
	return out


## Your character's total affinity bonus for this item ("+X% stats"), else 0. Adds up:
##   type affinity      (tag_affinity, item has one of tag_affinity_tags)
##   class affinity     (class_affinity, weapon class matches – e.g. Ashigaru + spears,
##                       which also carries relics like Spear Drill)
##   dungeon affinity   (dungeon_affinity, item has one of dungeon_affinity_tags)
##   + the item's own bonus_affinity when any of the above applies.
static func affinity(it, player) -> float:
	if player == null:
		return 0.0
	var tags := S.item_tags(it)
	var total := 0.0
	var ta = S.p(player, "tag_affinity", 0.0)
	if S.is_num(ta) and ta > 0:
		for t in _lower_list(S.p(player, "tag_affinity_tags", [])):
			if tags.has(t):
				total += float(ta)
				break
	var ca = S.p(player, "class_affinity", 0.0)
	var cc := str(S.p(player, "class_affinity_class", "")).to_lower()
	if S.is_num(ca) and ca > 0 and cc != "" and str(S.p(it, "weapon_class", "")).to_lower() == cc:
		total += float(ca)
	var da = S.p(player, "dungeon_affinity", 0.0)
	if S.is_num(da) and da > 0:
		for t in _lower_list(S.p(player, "dungeon_affinity_tags", [])):
			if tags.has(t):
				total += float(da)
				break
	if total > 0.0:
		var ba = S.p(it, "bonus_affinity", 0.0)
		if S.is_num(ba):
			total += float(ba)
	return total


static func analyze(it, ctx: Dictionary, w: Dictionary) -> Dictionary:
	var vec := stat_vec(it, ctx.get("player"))
	# Affinity: "+15% stats" on items of your character's types.
	var aff := affinity(it, ctx.get("player"))
	if aff > 0.0:
		for k in vec:
			vec[k] = vec[k] * (1.0 + aff)
	var st := value(vec, w)
	var fx := effects(it, ctx, w)
	var pos := positional(it, ctx, w)
	var sc := scaling(it, ctx, w)
	return {
		"item": it, "vec": vec, "stat_score": st, "fx": fx, "pos": pos, "scale": sc, "affinity": aff,
		"score": st + float(fx["value"]) + float(pos["value"]) + float(sc["value"]), "extras": extras(it),
	}


## Stat-by-stat difference between two analyses (b may be null = nothing).
static func diff_parts(a: Dictionary, b, w: Dictionary) -> Array:
	var diff := {}
	for k in a["vec"]:
		diff[k] = a["vec"][k]
	if b != null:
		for k in b["vec"]:
			diff[k] = diff.get(k, 0.0) - b["vec"][k]
	var parts: Array = []
	for k in diff:
		if absf(diff[k]) > 0.00001:
			parts.append([k, diff[k], diff[k] * w.get(k, 0.0)])
	var fx_diff: float = a["fx"]["value"] - (b["fx"]["value"] if b != null else 0.0)
	if absf(fx_diff) >= 0.5:
		parts.append(["effects", fx_diff, fx_diff])
	var pa: float = a.get("pos", {}).get("value", 0.0)
	var pb: float = b.get("pos", {}).get("value", 0.0) if b != null else 0.0
	if absf(pa - pb) >= 0.5:
		parts.append(["positional", pa - pb, pa - pb])
	parts.sort_custom(func(x, y): return absf(x[2]) > absf(y[2]))
	return parts


## Compares an item against the weakest equipped item in the same slot.
static func compare(it, equipped: Array, ctx: Dictionary, w: Dictionary) -> Dictionary:
	var a := analyze(it, ctx, w)
	var slot = S.p(it, "slot", -1)
	var is_equipped := false
	var vs = null
	var same := 0
	for e in equipped:
		if e["item"] == it:
			is_equipped = true
			continue
		# Weapons only compete with weapons of the same style (martial vs arcane).
		if S.p(e["item"], "slot", -2) == slot and S.weapon_style(e["item"]) == S.weapon_style(it):
			same += 1
			if vs == null or e["score"] < vs["score"]:
				vs = e
	# Besides replacing, you can usually just add the item (board space permitting),
	# unless you already have one with the same name equipped.
	var can_add := not is_equipped
	for e in equipped:
		if e["item"] != it and S.base_id(e["item"]) == S.base_id(it):
			can_add = false
	var vs_score: float = vs["score"] if vs != null else 0.0
	return {
		"a": a, "vs": vs, "delta": a["score"] - vs_score,
		"parts": diff_parts(a, vs, w), "equipped": is_equipped,
		"can_add": can_add, "add": a["score"],
	}


## If you already own a copy, buying this one can merge into it (level +1).
## Returns {} when there's nothing to merge with.
static func merge_option(it, equipped: Array, ctx: Dictionary, w: Dictionary, root: Node) -> Dictionary:
	var base := S.base_id(it)
	var best := {}
	for e in equipped:
		if e["item"] == it or S.base_id(e["item"]) != base:
			continue
		var lvl := int(S.p(e["item"], "level", 1))
		var nxt = S.leveled(root, e["item"], lvl + 1)
		if nxt == null:
			continue
		var an := analyze(nxt, ctx, w)
		var d: float = an["score"] - e["score"]
		if best.is_empty() or d > best["delta"]:
			best = {"from": e, "to": an, "level": lvl + 1, "delta": d, "parts": diff_parts(an, e, w)}
	return best


## Value of adding `amount` to an item field (e.g. bonus_multistrike 0.1). Returns [vec, value].
## Cursed shrine: how often the fed item "triggers" in a fight – every strike for a
## weapon, otherwise its own trigger (every X s, each sweep, …). 0 if it never triggers.
static func trigger_count(it, ctx: Dictionary, w: Dictionary) -> float:
	var battle := float(w["fx_battle_seconds"])
	if int(S.p(it, "item_type", 0)) == 1:
		var sp = S.p(ctx.get("player"), "speed", 0)
		return battle * float(sp) / 59.0 if S.is_num(sp) and sp > 0 else battle / 2.0
	var ttype := str(S.p(it, "trigger_type", ""))
	if ttype == "":
		return 0.0
	return float(_per_battle(it, ttype, PHASES[0], ctx, w, battle)["count"])


## What a cursed-shrine bargain is worth on one item: {boon, bane, total, triggers, rough}.
## Both halves go on the item you feed it.
static func curse_value(offer: Dictionary, it, ctx: Dictionary, w: Dictionary) -> Dictionary:
	var boon = offer.get("boon", {})
	var bane = offer.get("bane", {})
	var n := trigger_count(it, ctx, w)
	var bv := 0.0
	var rough := false
	if typeof(boon) == TYPE_DICTIONARY:
		var st := str(boon.get("status", ""))
		var stat := str(boon.get("stat", ""))
		if st != "":
			var ch = boon.get("chance", 1.0)
			var stacks = boon.get("stacks", 1)
			var key := "st_" + st.to_lower()
			rough = not w.has(key)
			bv = n * (float(ch) if S.is_num(ch) else 1.0) * (float(stacks) if S.is_num(stacks) else 1.0) \
				* float(w.get(key, w["fx_generic"]))
		elif stat != "" and S.is_num(boon.get("amount")):
			bv = float(field_value(stat, float(boon["amount"]), ctx, w)[1])
		else:
			rough = true
	var cv := 0.0
	if typeof(bane) == TYPE_DICTIONARY:
		var stat2 := str(bane.get("stat", ""))
		if stat2 != "" and S.is_num(bane.get("amount")):
			cv = float(field_value(stat2, float(bane["amount"]), ctx, w)[1])
		else:
			rough = true
	return {"boon": bv, "bane": cv, "total": bv + cv, "triggers": n, "rough": rough}


## What removing an item's curse is worth (blessing a cursed item uncurses it).
## Reads the curse_*_cut fields (a share of your Max HP / Block / Speed) and the
## curse's own stat entries. {value, lines, unscored}.
const CURSE_CUTS := [["curse_hp_cut", "hp", "max_hp", "Max HP"], ["curse_armor_cut", "armor", "armor", "Block"],
	["curse_speed_cut", "speed", "speed", "Speed"]]

static func uncurse_value(it, ctx: Dictionary, w: Dictionary) -> Dictionary:
	var out := {"value": 0.0, "lines": [], "unscored": []}
	if it == null or not bool(S.p(it, "cursed", false)):
		return out
	var pl = ctx.get("player")
	var seen: Array = []
	for c in CURSE_CUTS:
		var cut = S.p(it, c[0], 0)
		if S.is_num(cut) and cut != 0:
			var base = S.p(pl, c[2], 0)
			var lost := absf(float(cut)) * (float(base) if S.is_num(base) else 0.0)
			out["value"] += lost * float(w.get(c[1], 0.0))
			out["lines"].append("-%d%% %s" % [roundi(absf(float(cut)) * 100.0), c[3]])
			seen.append(c[0])
	var banes = S.p(it, "curse_banes", [])
	if typeof(banes) == TYPE_ARRAY:
		for b in banes:
			if typeof(b) != TYPE_DICTIONARY:
				continue
			var stat := str(b.get("stat", ""))
			if stat == "" or seen.has(stat) or not S.is_num(b.get("amount")):
				continue
			var fv := field_value(stat, float(b["amount"]), ctx, w)
			if fv[0].is_empty():
				out["unscored"].append(str(b.get("text", stat)).replace("{n}", ""))
				continue
			out["value"] -= float(fv[1])  # the curse is negative, removing it gains
			var txt := str(b.get("text", stat))
			var n := absf(float(b["amount"])) * (100.0 if b.get("percent", false) else 1.0)
			out["lines"].append(txt.replace("{n}", _num(n)))
	for f in ["curse_frozen_start", "curse_neighbour_cut", "curse_self_vulnerable", "curse_foe_haste"]:
		var v = S.p(it, f, 0)
		if (S.is_num(v) and v != 0) or (typeof(v) == TYPE_BOOL and v):
			out["unscored"].append(f.trim_prefix("curse_").replace("_", " "))
	return out


static func field_value(field: String, amount: float, ctx: Dictionary, w: Dictionary) -> Array:
	var vec := {}
	for st in STATS:
		if st[1] == field:
			vec[st[0]] = amount
	for c in PCT_OF_BASE:
		if c[0] == field:
			var base = S.p(ctx.get("player"), c[2], 0)
			if S.is_num(base):
				vec[c[1]] = amount * float(base)
	return [vec, value(vec, w)]


## What a gem adds when socketed into `target`:
## "+10% of the piece's Block or +2 Block, whichever is more".
## The flat part is gem_amount; the percentage is read from the gem's own description.
## Returns {amount, value, pct}.
static func gem_gain(gem, target, ctx: Dictionary, w: Dictionary) -> Dictionary:
	var field := str(S.p(gem, "gem_field", ""))
	var flat = S.p(gem, "gem_amount", 0)
	var f := float(flat) if S.is_num(flat) else 0.0
	var pct := 0.0
	var desc = S.call0(gem, "english_description")
	if typeof(desc) == TYPE_STRING:
		var rx := RegEx.new()
		rx.compile("([0-9]+(?:\\.[0-9]+)?)%\\s*of the piece")
		var m := rx.search(desc)
		if m != null:
			pct = float(m.get_string(1)) / 100.0
	if field == "":
		# Timing gem ("Reduces the cooldown by 0.3s"): more triggers for timed items,
		# worth that share of the item's effects.
		var rx2 := RegEx.new()
		rx2.compile("(?i)cooldown by\\s*([0-9]+(?:\\.[0-9]+)?)\\s*s")
		var m2 = rx2.search(desc) if typeof(desc) == TYPE_STRING else null
		var gain := 0.0
		var d := 0.0
		if m2 != null:
			d = float(m2.get_string(1))
			var secs = S.p(target, "trigger_seconds", 0)
			if str(S.p(target, "trigger_type", "")) == "timed" and S.is_num(secs) and float(secs) > d + 0.05:
				var fxv: float = float(effects(target, ctx, w)["value"])
				gain = fxv * (float(secs) / (float(secs) - d) - 1.0)
		return {"amount": d, "value": gain, "pct": 0.0, "above_flat": gain > 0.5}
	var own = S.p(target, field, 0)
	var amount := f
	if pct > 0.0 and S.is_num(own):
		amount = maxf(pct * float(own), f)
	var fv := field_value(field, amount, ctx, w)
	return {"amount": amount, "value": fv[1], "pct": pct, "above_flat": amount > f + 0.0001}


## A gem's value: its stat x weight. Lists equipped items with a free gem slot.
static func gem_option(gem, equipped: Array, ctx: Dictionary, w: Dictionary) -> Dictionary:
	var field := str(S.p(gem, "gem_field", ""))
	var amount = S.p(gem, "gem_amount", 0)
	var vec := {}
	if S.is_num(amount):
		for st in STATS:
			if st[1] == field:
				vec[st[0]] = float(amount)
		for c in PCT_OF_BASE:
			if c[0] == field:
				var base = S.p(ctx.get("player"), c[2], 0)
				if S.is_num(base):
					vec[c[1]] = float(amount) * float(base)
	var v := value(vec, w)
	var targets: Array = []
	var unknown := false
	for e in equipped:
		var free := S.free_gem_slots(e["item"])
		if free > 0:
			targets.append([e["item"], free])
		elif free < 0:
			unknown = true
	# Percentage gems ("10% of the piece's Block") are worth more in some items: use the best spot.
	for tg in targets:
		var g := gem_gain(gem, tg[0], ctx, w)
		if g["value"] > v:
			v = g["value"]
			vec = field_value(field, g["amount"], ctx, w)[0]
	var a := {"item": gem, "vec": vec, "stat_score": v, "score": v, "extras": [],
		"fx": {"value": 0.0, "lines": [], "rough": false}}
	var parts: Array = []
	for k in vec:
		parts.append([k, vec[k], vec[k] * w.get(k, 0.0)])
	return {
		"a": a, "vs": null, "gem": true, "targets": targets, "slots_unknown": unknown,
		"known_field": not vec.is_empty() or field == "",
		"delta": v if not targets.is_empty() else 0.0, "parts": parts, "equipped": false,
	}
