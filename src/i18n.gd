extends RefCounted
# Lightweight EN / DE localization for the overlay.
# Mode "auto" follows the game's Settings.chosen_locale() / Settings.ui_locale
# (falling back to TranslationServer / OS locale).

const MODES := ["auto", "en", "de"]

static var _mode := "auto"
static var _lang := "en"

const STRINGS := {
	"en": {
		# Tabs
		"tab_general": "GENERAL",
		"tab_recs": "RECOMMENDATIONS",
		"tab_advanced": "ADVANCED",
		"tab_debug": "DEBUG",
		# Settings controls
		"main_menu_settings": "DBO Settings",
		"search_settings": "Search settings",
		"search_no_results": "No matching settings",
		"lang_btn": "Language: %s",
		"lang_auto": "Auto (%s)",
		"lang_en": "English",
		"lang_de": "Deutsch",
		"adv_tooltip": "Advanced tooltip on hover",
		"reset_stats": "Reset run stats",
		"rec_path": "Best path advisor",
		# Path advisor
		"path_summary": "Path %d recommended (%+.0f)",
		"path_unavailable": "Path comparison unavailable.",
		"path_no_visible": "No visible rooms to compare.",
		"path_risk": "Combat risk",
		"path_hidden": "Uncertain rooms",
		"path_few_risks": "Few visible risks",
		"path_recovery": "Recovery options",
		"path_shop": "Shop supplies",
		"path_spending": "Gold spending options",
		"path_forge": "Gear improvement",
		"path_fight": "Combat rewards",
		"path_loot": "Loot",
		# Advanced Tooltip
		"tip_last_fight": "Last fight:",
		"tip_run_total": "Run total:",
		"tip_cap": "cap %d",
		"tip_triggered_by": "Triggered by:",
		"tip_no_triggers": "No equipped triggers",
		"tip_triggers_unknown": "Trigger rule not verifiable",
		"tip_score": "Score:",
		"tip_per_cell": "Score/cell:",
		"tip_stats": "Stats",
		"tip_fx": "FX",
		"tip_pos": "Pos",
		"tip_scale": "Scale",
		"tip_more": "+%d more",
		# Trigger reasons
		"trig_every_s": "every %.1fs",
		"trig_sweep": "sweep",
		"trig_weapon": "weapon",
		"trig_on_hit": "on hit",
		"trig_on_crit": "on crit",
		"trig_on_hurt": "on hurt",
		"trig_on_dodge": "on dodge",
		"trig_on_block": "on block",
		"trig_on_attack": "on attack",
		"trig_battle_start": "battle start",
		"trig_react": "reactive",
		"trig_haste_adj": "hastes adjacent",
		"trig_repeat_adj": "repeats adjacent",
		"trig_crit_boost": "crit chance",
		"trig_tag_match": "tag: %s",
		# Advanced Tab table
		"col_item": "Item",
		"col_last": "Last Fight",
		"col_total": "Total",
		"col_triggers": "Triggered By / Cap",
		"adv_empty": "Start a run to see live trigger statistics.",
		"adv_none": "—",
	},
	"de": {
		# Tabs
		"tab_general": "ALLGEMEIN",
		"tab_recs": "EMPFEHLUNGEN",
		"tab_advanced": "ERWEITERT",
		"tab_debug": "DEBUG",
		# Settings controls
		"main_menu_settings": "DBO-Einstellungen",
		"search_settings": "Einstellungen suchen",
		"search_no_results": "Keine passenden Einstellungen",
		"lang_btn": "Sprache: %s",
		"lang_auto": "Auto (%s)",
		"lang_en": "English",
		"lang_de": "Deutsch",
		"adv_tooltip": "Erweiterter Tooltip bei Hover",
		"reset_stats": "Run-Statistik zurücksetzen",
		"rec_path": "Pfadempfehlung",
		# Path advisor
		"path_summary": "Pfad %d empfohlen (%+.0f)",
		"path_unavailable": "Pfadvergleich nicht verfügbar.",
		"path_no_visible": "Keine sichtbaren Räume zum Vergleichen.",
		"path_risk": "Kampfrisiko",
		"path_hidden": "Unbekannte Räume",
		"path_few_risks": "Wenig sichtbares Risiko",
		"path_recovery": "Gelegenheit zur Erholung",
		"path_shop": "Einkaufsmöglichkeiten",
		"path_spending": "Gold ausgeben",
		"path_forge": "Ausrüstung verbessern",
		"path_fight": "Kampfbelohnungen",
		"path_loot": "Beute",
		# Advanced Tooltip
		"tip_last_fight": "Letzter Kampf:",
		"tip_run_total": "Run gesamt:",
		"tip_cap": "Limit %d",
		"tip_triggered_by": "Ausgelöst durch:",
		"tip_no_triggers": "Keine ausgerüsteten Auslöser",
		"tip_triggers_unknown": "Auslöse-Regel nicht prüfbar",
		"tip_score": "Score:",
		"tip_per_cell": "Score/Feld:",
		"tip_stats": "Werte",
		"tip_fx": "Effekte",
		"tip_pos": "Pos",
		"tip_scale": "Skal.",
		"tip_more": "+%d weitere",
		# Trigger reasons
		"trig_every_s": "alle %.1fs",
		"trig_sweep": "Sweep",
		"trig_weapon": "Waffe",
		"trig_on_hit": "bei Treffer",
		"trig_on_crit": "bei Krit",
		"trig_on_hurt": "bei Schaden",
		"trig_on_dodge": "bei Ausweichen",
		"trig_on_block": "bei Block",
		"trig_on_attack": "bei Angriff",
		"trig_battle_start": "Kampfbeginn",
		"trig_react": "reaktiv",
		"trig_haste_adj": "beschleunigt Nachbarn",
		"trig_repeat_adj": "wiederholt Nachbarn",
		"trig_crit_boost": "Krit-Chance",
		"trig_tag_match": "Tag: %s",
		# Advanced Tab table
		"col_item": "Gegenstand",
		"col_last": "Letzter Kampf",
		"col_total": "Gesamt",
		"col_triggers": "Auslöser / Limit",
		"adv_empty": "Starte einen Run für Live-Trigger-Statistiken.",
		"adv_none": "—",
	},
}


static func set_mode(new_mode: String, root: Node = null) -> void:
	var m := new_mode.strip_edges().to_lower()
	if not (m in MODES):
		m = "auto"
	_mode = m
	if m == "auto":
		var code := _detect_locale(root)
		_lang = "de" if code.to_lower().begins_with("de") else "en"
	else:
		_lang = m


static func _detect_locale(root: Node) -> String:
	if root != null and is_instance_valid(root):
		var st := root.get_node_or_null("Settings")
		if st != null and is_instance_valid(st):
			if st.has_method("chosen_locale"):
				var c = st.call("chosen_locale", "en")
				if c != null and str(c) != "":
					return str(c)
			var ui_loc = st.get("ui_locale")
			if ui_loc != null and str(ui_loc) != "":
				return str(ui_loc)
	var ts := TranslationServer.get_locale()
	if ts != "":
		return ts
	return OS.get_locale()


static func mode() -> String:
	return _mode


static func lang() -> String:
	return _lang


static func next_mode(cur: String) -> String:
	var idx := MODES.find(cur.strip_edges().to_lower())
	return MODES[(idx + 1) % MODES.size()] if idx >= 0 else MODES[0]


static func lang_display() -> String:
	if _mode == "auto":
		return t("lang_auto", [_lang.to_upper()])
	if _mode == "de":
		return t("lang_de")
	return t("lang_en")


static func t(key: String, args: Array = []) -> String:
	var table: Dictionary = STRINGS.get(_lang, STRINGS["en"])
	var raw: String = str(table.get(key, STRINGS["en"].get(key, key)))
	return raw % args if not args.is_empty() else raw
