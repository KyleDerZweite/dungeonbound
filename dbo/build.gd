extends RefCounted
# Build codes: "DB1:" + base64url(JSON) or "DB1-" + base64(gzip(JSON)).
# JSON: {v: 1, c: hero id, n?: name, i: [{id, p?: "core"|"flex", lv?: >= 2, at?: [x, y, rot]}]}
# The overlay uses a decoded build to highlight wanted items and to bias Smart Auto-Pick.

const S = preload("res://dbo/state.gd")

const PREFIX := "DB1:"
const GZIP_PREFIX := "DB1-"
const URL_MARK := "#build="
const B64URL_CHARS := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"


## A pasted code or share link -> {ok: true, v, c, n, i, by_id} or {ok: false, error}.
static func decode(raw: String) -> Dictionary:
	var code := raw.strip_edges()
	var mark := code.find(URL_MARK)
	if mark >= 0:
		code = code.substr(mark + URL_MARK.length()).strip_edges()
	if code == "":
		return _fail("empty code")
	var compressed := code.begins_with(GZIP_PREFIX)
	var bytes: PackedByteArray
	if compressed:
		var payload := code.substr(GZIP_PREFIX.length()).replace("+", "%2B").uri_decode()
		bytes = Marshalls.base64_to_raw(payload)
		if bytes.is_empty():
			return _fail("bad base64")
		bytes = bytes.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
		if bytes.is_empty():
			return _fail("bad gzip")
	else:
		if not code.begins_with(PREFIX):
			return _fail("expected a DB1: or DB1- build code")
		var body := code.substr(PREFIX.length())
		if body == "" or body.length() % 4 == 1:
			return _fail("bad base64")
		for ch in body:
			if not B64URL_CHARS.contains(ch):
				return _fail("bad base64")
		var b64 := body.replace("-", "+").replace("_", "/")
		while b64.length() % 4 != 0:
			b64 += "="
		bytes = Marshalls.base64_to_raw(b64)
		if bytes.is_empty():
			return _fail("bad base64")
	var data = JSON.parse_string(bytes.get_string_from_utf8())
	if typeof(data) != TYPE_DICTIONARY:
		return _fail("not a JSON object")
	var v = data.get("v")
	if not (typeof(v) in [TYPE_INT, TYPE_FLOAT]) or int(v) != 1:
		return _fail("unsupported version")
	var list_key := "l" if compressed else "i"
	if typeof(data.get(list_key)) != TYPE_ARRAY:
		return _fail("missing item list")

	var items: Array = []
	var by_id := {}
	for e in data[list_key]:
		if typeof(e) != TYPE_DICTIONARY:
			continue
		var id_parts := str(e.get("id", "")).split("#", true, 1)
		var id := id_parts[0].strip_edges()
		if id == "":
			continue
		var priority := "core" if compressed or str(e.get("p", "flex")) == "core" else "flex"
		var level := 1
		var at
		if compressed:
			if id_parts.size() == 2 and id_parts[1].begins_with("L"):
				var suffix := id_parts[1].substr(1)
				if suffix.is_valid_int():
					level = int(suffix)
			if typeof(e.get("x")) in [TYPE_INT, TYPE_FLOAT] and typeof(e.get("y")) in [TYPE_INT, TYPE_FLOAT] and typeof(e.get("r")) in [TYPE_INT, TYPE_FLOAT]:
				at = [e["x"], e["y"], e["r"]]
		else:
			if typeof(e.get("lv")) in [TYPE_INT, TYPE_FLOAT]:
				level = int(e["lv"])
			at = e.get("at")
		var entry := {"id": id, "p": priority, "lv": maxi(1, level)}
		if typeof(at) == TYPE_ARRAY and at.size() == 3:
			entry["at"] = [int(at[0]), int(at[1]), int(at[2])]
		items.append(entry)
		# Duplicate ids: keep the strongest wish (core over flex, then the higher level).
		var old = by_id.get(id)
		if old == null or _rank(entry) > _rank(old):
			by_id[id] = entry
	var build := {"ok": true, "v": 1, "c": str(data.get("h" if compressed else "c", "")),
		"n": "" if compressed else str(data.get("n", "")), "i": items, "by_id": by_id}
	if compressed and data.has("f"):
		build["f"] = data["f"]
	return build


## A build ({c, n, i}) -> its canonical "DB1:" code (same bytes as the planner's encoder).
static func encode(build: Dictionary) -> String:
	var obj := {"v": 1, "c": str(build.get("c", ""))}
	if str(build.get("n", "")) != "":
		obj["n"] = str(build["n"])
	var items: Array = []
	for e in build.get("i", []):
		var out := {"id": str(e.get("id", "")).split("#")[0], "p": "core" if str(e.get("p", "flex")) == "core" else "flex"}
		if int(e.get("lv", 1)) > 1:
			out["lv"] = int(e["lv"])
		var at = e.get("at")
		if typeof(at) == TYPE_ARRAY and at.size() == 3:
			out["at"] = [int(at[0]), int(at[1]), int(at[2])]
		items.append(out)
	obj["i"] = items
	var b64 := Marshalls.raw_to_base64(JSON.stringify(obj, "", false).to_utf8_buffer())
	return PREFIX + b64.replace("+", "-").replace("/", "_").rstrip("=")


## How `item` relates to the build: {} if it isn't in it, else
## {kind: "core"|"build"|"merge"|"owned", priority, target_lv, owned_lv, entry}.
static func match_item(build: Dictionary, item, owned_items: Array) -> Dictionary:
	if not build.get("ok", false) or item == null:
		return {}
	var id := S.base_id(item)
	var entry = build["by_id"].get(id)
	if entry == null:
		return {}
	var owned_lv := 0
	for o in owned_items:
		if o != null and S.base_id(o) == id:
			owned_lv = maxi(owned_lv, int(S.p(o, "level", 1)))
	var target_lv: int = entry["lv"]
	var kind := "build"
	if owned_lv > 0 and target_lv > owned_lv:
		kind = "merge"
	elif owned_lv > 0:
		kind = "owned"
	elif entry["p"] == "core":
		kind = "core"
	return {"kind": kind, "priority": entry["p"], "target_lv": target_lv, "owned_lv": owned_lv, "entry": entry}


## Badge text for a match, or "" when nothing needs to be shown.
static func badge(m: Dictionary) -> String:
	match m.get("kind", ""):
		"core":
			return "CORE"
		"build":
			return "BUILD"
		"merge":
			return "MERGE L%d" % m["target_lv"] if m["target_lv"] > 2 else "MERGE"
	return ""


## "Frost Café (mage) · 2 core, 1 flex", plus a warning when the hero differs.
static func summary(build: Dictionary, active_char_id := "") -> String:
	var core := 0
	var flex := 0
	for e in build.get("i", []):
		if e["p"] == "core":
			core += 1
		else:
			flex += 1
	var name := str(build.get("n", ""))
	var c := str(build.get("c", ""))
	var out := name if name != "" else "Build"
	if c != "":
		out += " (%s)" % c
	out += " · %d core, %d flex" % [core, flex]
	if c != "" and active_char_id != "" and c != active_char_id:
		out += " · char mismatch"
	return out


static func _rank(e: Dictionary) -> int:
	return (1000 if e["p"] == "core" else 0) + int(e["lv"])


static func _fail(msg: String) -> Dictionary:
	return {"ok": false, "error": msg}
