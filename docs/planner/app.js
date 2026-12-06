// Dungeonbound Build Planner. Zero dependencies; the codec also runs under Node for tests.
"use strict";

const PREFIX = "DB1:";
const GZIP_PREFIX = "DB1-";
const GRID = 8;
const RARITY_COLOR = ["#d8d8d8", "#6fdc6f", "#5fa8ff", "#c07cff", "#ffa040", "#ff5f5f"];
const RARITY_NAME = ["Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic"];

// ---------- Codec (shared contract with dbo/build.gd) ----------

function bytesToB64url(bytes) {
  let bin = "";
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function canonical(build) {
  const obj = { v: 1, c: String(build.c || "") };
  if (build.n) obj.n = String(build.n);
  obj.i = (build.i || []).filter((e) => e && e.id).map((e) => {
    const out = { id: String(e.id).split("#")[0], p: e.p === "core" ? "core" : "flex" };
    const lv = Math.trunc(Number(e.lv) || 1);
    if (lv > 1) out.lv = lv;
    if (Array.isArray(e.at)) out.at = e.at.slice(0, 3).map((n) => Math.trunc(Number(n)));
    return out;
  });
  return obj;
}

function encodeBuild(build) {
  return PREFIX + bytesToB64url(new TextEncoder().encode(JSON.stringify(canonical(build))));
}

// Browser gzip imports return a promise. Plain codes and Node imports return directly.
function decodeBuild(raw) {
  let s = String(raw == null ? "" : raw).trim();
  const h = s.indexOf("#build=");
  if (h >= 0) s = s.slice(h + 7).trim();
  try { s = decodeURIComponent(s); } catch (_) { /* keep as is */ }
  if (s.startsWith(GZIP_PREFIX)) return decodeGzipBuild(s.slice(GZIP_PREFIX.length));
  if (!s.startsWith(PREFIX)) return { ok: false, error: "code must start with DB1: or DB1-" };
  let b64 = s.slice(PREFIX.length);
  if (!b64 || !/^[A-Za-z0-9_-]+$/.test(b64) || b64.length % 4 === 1) return { ok: false, error: "invalid base64url" };
  b64 = b64.replace(/-/g, "+").replace(/_/g, "/");
  while (b64.length % 4) b64 += "=";
  try {
    const bin = atob(b64);
    return decodeBuildBytes(Uint8Array.from(bin, (ch) => ch.charCodeAt(0)));
  } catch (_) {
    return { ok: false, error: "payload is not valid UTF-8 JSON" };
  }
}

function decodeGzipBuild(b64) {
  if (!/^[A-Za-z0-9+/]+={0,2}$/.test(b64)) return { ok: false, error: "invalid base64" };
  const gzipError = { ok: false, error: "payload is not valid gzip" };
  try {
    const bin = atob(b64);
    const bytes = Uint8Array.from(bin, (ch) => ch.charCodeAt(0));
    if (typeof module !== "undefined" && module.exports) {
      return decodeBuildBytes(require("node:zlib").gunzipSync(bytes), true);
    }
    if (typeof DecompressionStream === "undefined") return { ok: false, error: "gzip import is unavailable in this browser" };
    const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"));
    return new Response(stream).arrayBuffer().then((buffer) => decodeBuildBytes(buffer, true), () => gzipError);
  } catch (_) {
    return gzipError;
  }
}

function decodeBuildBytes(bytes, compressed = false) {
  let data;
  try {
    data = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(bytes));
  } catch (_) {
    return { ok: false, error: "payload is not valid UTF-8 JSON" };
  }
  if (!data || typeof data !== "object" || Array.isArray(data)) return { ok: false, error: "root must be an object" };
  if (data.v !== 1) return { ok: false, error: "unsupported version" };
  const entries = compressed ? data.l : data.i;
  if (!Array.isArray(entries)) return { ok: false, error: "missing item list" };
  const items = [];
  for (const e of entries) {
    if (!e || typeof e !== "object" || !e.id) continue;
    const id = String(e.id).split("#")[0];
    if (compressed && !id) continue;
    const level = compressed ? /#L([0-9]+)$/.exec(String(e.id))?.[1] : e.lv;
    const item = { id, p: compressed || e.p === "core" ? "core" : "flex", lv: Math.max(1, Math.trunc(Number(level) || 1)) };
    const at = compressed ? [e.x, e.y, e.r] : e.at;
    if (Array.isArray(at) && at.length === 3 && at.every(Number.isInteger) &&
        at[0] >= 0 && at[0] < GRID && at[1] >= 0 && at[1] < GRID && at[2] >= 0 && at[2] <= 3) item.at = at.slice();
    items.push(item);
  }
  const hero = compressed ? data.h : data.c;
  const build = { v: 1, c: typeof hero === "string" ? hero : "", n: !compressed && typeof data.n === "string" ? data.n : "", i: items };
  if (compressed && Object.hasOwn(data, "f")) build.f = data.f;
  return { ok: true, build };
}

// ---------- Polyomino math ----------

function rotateCells(cells, rot) {
  let pts = (cells && cells.length ? cells : [[0, 0]]).map(([x, y]) => [x, y]);
  for (let k = 0; k < ((rot % 4) + 4) % 4; k++) pts = pts.map(([x, y]) => [-y, x]);
  const mx = Math.min(...pts.map((p) => p[0]));
  const my = Math.min(...pts.map((p) => p[1]));
  return pts.map(([x, y]) => [x - mx, y - my]);
}

if (typeof module !== "undefined" && module.exports) {
  module.exports = { encodeBuild, decodeBuild, rotateCells, canonical };
}

// ---------- Browser app ----------

if (typeof document !== "undefined") (function app() {
  const CELL = 52;
  const $ = (id) => document.getElementById(id);
  const SVGNS = "http://www.w3.org/2000/svg";

  let catalog = { heroes: [], items: [] };
  let byId = new Map();
  const localSprites = new Map();
  const missingSprites = new Set();
  let state = { c: "", n: "", i: [] };
  let selected = -1;          // index into state.i
  let held = null;            // { id, rot, from } item being placed or moved
  let hover = null;           // [x, y] grid cell under the pointer
  let dragMoved = false;
  let buildLoad = 0;
  const filters = { q: "", slot: "", rarity: "", tags: new Set() };

  const svgEl = (tag, attrs) => {
    const el = document.createElementNS(SVGNS, tag);
    for (const k in attrs) el.setAttribute(k, attrs[k]);
    return el;
  };
  const itemOf = (id) => byId.get(id) || { id, name: id + " (unknown)", rarity: 0, cells: [[0, 0]], tags: [], stats: {}, slot_name: "?" };
  const cellsAt = (entry) => rotateCells(itemOf(entry.id).cells, entry.at[2]).map(([x, y]) => [x + entry.at[0], y + entry.at[1]]);

  function notice(msg) {
    const el = $("notice");
    el.textContent = msg || "";
    el.hidden = !msg;
  }

  function drawSprite(parent, item, attrs, fallback) {
    const declared = typeof item.sprite === "string" && item.sprite.match(/^sprites\/([^/\\]+\.png)$/);
    const filename = encodeURIComponent(declared ? declared[1] : item.id + ".png");
    const sources = [localSprites.get(item.id), "./sprites/" + filename];
    if (declared) sources.push("./dbo_sprites/" + filename);
    const urls = sources.filter((url) => url && !missingSprites.has(url));
    if (!urls.length) return;

    const image = svgEl("image", { class: "sprite", visibility: "hidden", ...attrs });
    let url = urls.shift();
    image.addEventListener("load", () => {
      image.setAttribute("visibility", "visible");
      if (fallback) fallback.setAttribute("visibility", "hidden");
    }, { once: true });
    image.addEventListener("error", () => {
      missingSprites.add(url);
      url = urls.shift();
      if (url) image.setAttribute("href", url);
      else image.remove();
    });
    image.setAttribute("href", url);
    parent.appendChild(image);
  }

  function bounds(cells) {
    return [Math.max(...cells.map(([x]) => x)) + 1, Math.max(...cells.map(([, y]) => y)) + 1];
  }

  // Draw an item's polyomino into a group at pixel offset (ox, oy).
  function drawShape(parent, item, rot, ox, oy, size, opts = {}) {
    const col = RARITY_COLOR[item.rarity] || RARITY_COLOR[0];
    const cells = rotateCells(item.cells, rot);
    const set = new Set(cells.map((c) => c.join(",")));
    const g = svgEl("g", {});
    for (const [x, y] of cells) {
      const px = ox + x * size, py = oy + y * size, pad = Math.max(1, size * 0.05);
      g.appendChild(svgEl("rect", {
        class: "tile", x: px + pad, y: py + pad, width: size - 2 * pad, height: size - 2 * pad, rx: size * 0.14,
        fill: opts.fill || col, "fill-opacity": opts.opacity ?? 0.28, stroke: opts.stroke || col, "stroke-width": Math.max(1, size * 0.04),
      }));
      // Inner bevel highlight, and links to neighbours so the piece reads as one block.
      g.appendChild(svgEl("rect", { x: px + size * 0.2, y: py + size * 0.2, width: size * 0.6, height: size * 0.6, rx: size * 0.08, fill: "none", stroke: opts.stroke || col, "stroke-opacity": 0.25 }));
      if (set.has(`${x + 1},${y}`)) g.appendChild(svgEl("rect", { x: px + size - pad * 2, y: py + size * 0.3, width: pad * 4, height: size * 0.4, fill: opts.stroke || col, "fill-opacity": 0.5 }));
      if (set.has(`${x},${y + 1}`)) g.appendChild(svgEl("rect", { x: px + size * 0.3, y: py + size - pad * 2, width: size * 0.4, height: pad * 4, fill: opts.stroke || col, "fill-opacity": 0.5 }));
    }
    parent.appendChild(g);
    return { g, cells };
  }

  function thumb(item) {
    const [w, h] = bounds(rotateCells(item.cells, 0));
    const size = Math.min(40 / Math.max(w, h), 14);
    const svg = svgEl("svg", { width: 44, height: 44, viewBox: "0 0 44 44", "aria-hidden": "true" });
    const { g } = drawShape(svg, item, 0, (44 - w * size) / 2, (44 - h * size) / 2, size);
    drawSprite(svg, item, { x: 2, y: 2, width: 40, height: 40 }, g);
    return svg;
  }

  // ---------- Placement ----------

  function occupied(ignore) {
    const occ = new Set();
    state.i.forEach((e, idx) => { if (idx !== ignore && e.at) cellsAt(e).forEach((c) => occ.add(c.join(","))); });
    return occ;
  }

  function canPlace(cells, x, y, ignore) {
    const occ = occupied(ignore);
    return cells.every(([cx, cy]) => {
      const gx = cx + x, gy = cy + y;
      return gx >= 0 && gx < GRID && gy >= 0 && gy < GRID && !occ.has(`${gx},${gy}`);
    });
  }

  function placeHeld(x, y) {
    if (!held) return false;
    const cells = rotateCells(itemOf(held.id).cells, held.rot);
    const ignore = held.from ?? -1;
    if (!canPlace(cells, x, y, ignore)) return false;
    if (held.from != null) {
      state.i[held.from].at = [x, y, held.rot];
      selected = held.from;
    } else {
      state.i.push({ id: held.id, p: "flex", lv: 1, at: [x, y, held.rot] });
      selected = state.i.length - 1;
    }
    held = null;
    commit();
    return true;
  }

  function rotateSelectedOrHeld() {
    if (held) { held.rot = (held.rot + 1) % 4; render(); return; }
    const e = state.i[selected];
    if (!e) return;
    if (!e.at) return;
    const rot = (e.at[2] + 1) % 4;
    const cells = rotateCells(itemOf(e.id).cells, rot);
    if (canPlace(cells, e.at[0], e.at[1], selected)) { e.at = [e.at[0], e.at[1], rot]; commit(); }
    else notice("Not enough room to rotate here. Move the item first.");
  }

  function removeAt(idx) {
    if (idx < 0 || idx >= state.i.length) return;
    state.i.splice(idx, 1);
    selected = -1;
    commit();
  }

  // ---------- Rendering ----------

  function renderGrid() {
    const svg = $("grid");
    svg.setAttribute("viewBox", `0 0 ${GRID * CELL} ${GRID * CELL}`);
    svg.textContent = "";
    for (let y = 0; y < GRID; y++) for (let x = 0; x < GRID; x++)
      svg.appendChild(svgEl("rect", { class: "bg", x: x * CELL + 1, y: y * CELL + 1, width: CELL - 2, height: CELL - 2, rx: 4 }));
    state.i.forEach((e, idx) => {
      if (!e.at || (held && held.from === idx)) return;
      const item = itemOf(e.id);
      const [x, y, rot] = e.at;
      const ox = x * CELL, oy = y * CELL;
      const { g, cells } = drawShape(svg, item, rot, ox, oy, CELL, { opacity: 0.35 });
      g.setAttribute("class", "placed" + (idx === selected ? " sel" : ""));
      g.dataset.idx = idx;
      const [w, h] = bounds(cells);
      const [width, height] = rot % 2 ? [h * CELL, w * CELL] : [w * CELL, h * CELL];
      const clipId = "sprite-clip-" + idx;
      const clip = svgEl("clipPath", { id: clipId });
      for (const [cx, cy] of cells) {
        clip.appendChild(svgEl("rect", { x: ox + cx * CELL, y: oy + cy * CELL, width: CELL, height: CELL }));
      }
      const artwork = svgEl("g", { "clip-path": `url(#${clipId})` });
      drawSprite(artwork, item, {
        x: 4 - width / 2, y: 4 - height / 2, width: width - 8, height: height - 8,
        transform: `translate(${ox + w * CELL / 2} ${oy + h * CELL / 2}) rotate(${rot * 90})`,
      });
      g.append(clip, artwork);
      const title = svgEl("title", {});
      title.textContent = `${item.name} · ${e.p.toUpperCase()}${e.lv > 1 ? " · L" + e.lv : ""}`;
      g.appendChild(title);
      const [bx, by] = cells[0];
      const badge = (e.p === "core" ? "CORE" : "FLEX") + (e.lv > 1 ? ` L${e.lv}` : "");
      const t = svgEl("text", {
        x: ox + bx * CELL + 6, y: oy + by * CELL + 15, "font-size": 10, "font-weight": 700,
        fill: e.p === "core" ? "#ffd84a" : "#4fe3c1", "pointer-events": "none",
      });
      t.textContent = badge;
      g.appendChild(t);
    });
    if (held && hover) {
      const cells = rotateCells(itemOf(held.id).cells, held.rot);
      const ok = canPlace(cells, hover[0], hover[1], held.from ?? -1);
      const col = ok ? "#6fdc6f" : "#ff5f5f";
      const { g } = drawShape(svg, itemOf(held.id), held.rot, hover[0] * CELL, hover[1] * CELL, CELL, { fill: col, stroke: col, opacity: 0.3 });
      g.setAttribute("pointer-events", "none");
    }
  }

  function renderUnplaced() {
    const box = $("unplaced");
    box.textContent = "";
    state.i.forEach((e, idx) => {
      if (e.at) return;
      const b = document.createElement("button");
      b.type = "button";
      b.className = "r" + (itemOf(e.id).rarity || 0);
      b.textContent = `${itemOf(e.id).name} (unplaced${e.p === "core" ? ", core" : ""})`;
      b.title = "Select to edit, or place it on the grid";
      b.onclick = () => { selected = idx; held = { id: e.id, rot: 0, from: idx }; render(); };
      box.appendChild(b);
    });
  }

  function fmtStats(stats) {
    return Object.entries(stats || {}).map(([k, v]) => `${k}: ${v}`).join(" · ") || "no stats";
  }

  function renderInspector() {
    const box = $("inspector");
    box.textContent = "";
    const e = state.i[selected];
    if (!e) { box.innerHTML = '<p class="dim">Select a placed item.</p>'; return; }
    const item = itemOf(e.id);
    const h = document.createElement("p");
    h.className = "name r" + (item.rarity || 0);
    h.innerHTML = "<strong></strong>";
    h.firstChild.textContent = item.name;
    box.appendChild(h);

    const row1 = document.createElement("div");
    row1.className = "row";
    row1.setAttribute("role", "group");
    row1.setAttribute("aria-label", "Priority");
    for (const p of ["core", "flex"]) {
      const b = document.createElement("button");
      b.type = "button";
      b.textContent = p;
      b.className = e.p === p ? "on " + p : "";
      b.setAttribute("aria-pressed", e.p === p);
      b.onclick = () => { e.p = p; commit(); };
      row1.appendChild(b);
    }
    box.appendChild(row1);

    const row2 = document.createElement("div");
    row2.className = "row";
    const lbl = document.createElement("label");
    lbl.textContent = "Target level ";
    const lv = document.createElement("input");
    lv.type = "number"; lv.min = 1; lv.max = 10; lv.value = e.lv || 1; lv.style.width = "70px";
    lv.onchange = () => { e.lv = Math.min(10, Math.max(1, Math.trunc(Number(lv.value) || 1))); commit(); };
    lbl.appendChild(lv);
    row2.appendChild(lbl);
    box.appendChild(row2);

    const row3 = document.createElement("div");
    row3.className = "row";
    const rot = document.createElement("button");
    rot.type = "button"; rot.textContent = "Rotate (R)"; rot.disabled = !e.at; rot.onclick = rotateSelectedOrHeld;
    const rm = document.createElement("button");
    rm.type = "button"; rm.className = "danger"; rm.textContent = "Remove"; rm.onclick = () => removeAt(selected);
    row3.append(rot, rm);
    box.appendChild(row3);

    const st = document.createElement("div");
    st.className = "stats";
    st.textContent = `${item.slot_name || "?"} · ${RARITY_NAME[item.rarity] || "?"} · ${fmtStats(item.stats)}` +
      (item.tags && item.tags.length ? ` · tags: ${item.tags.join(", ")}` : "");
    box.appendChild(st);
  }

  function renderSummary() {
    const core = state.i.filter((e) => e.p === "core").length;
    const cells = state.i.reduce((n, e) => n + (e.at ? (itemOf(e.id).cells || [[0, 0]]).length : 0), 0);
    $("summary").textContent = `${core} core · ${state.i.length - core} flex · ${cells}/64 cells`;
  }

  function matches(item) {
    const q = filters.q.toLowerCase();
    if (q && !(`${item.name} ${item.id} ${(item.tags || []).join(" ")}`.toLowerCase().includes(q))) return false;
    if (filters.slot && item.slot_name !== filters.slot) return false;
    if (filters.rarity !== "" && String(item.rarity) !== filters.rarity) return false;
    for (const t of filters.tags) if (!(item.tags || []).includes(t)) return false;
    return true;
  }

  function renderCatalog() {
    const list = $("itemList");
    list.textContent = "";
    const items = catalog.items.filter(matches);
    for (const item of items) {
      const li = document.createElement("li");
      li.className = "item" + (held && held.from == null && held.id === item.id ? " held" : "");
      li.tabIndex = 0;
      li.draggable = true;
      li.appendChild(thumb(item));
      const meta = document.createElement("div");
      meta.className = "meta";
      const name = document.createElement("div");
      name.className = "name r" + (item.rarity || 0);
      name.textContent = item.name;
      const sub = document.createElement("div");
      sub.className = "sub";
      sub.textContent = `${item.slot_name || "?"} · ${RARITY_NAME[item.rarity] || "?"} · ${fmtStats(item.stats)}`;
      meta.append(name, sub);
      li.appendChild(meta);
      const pick = () => { held = { id: item.id, rot: 0, from: null }; selected = -1; render(); };
      li.onclick = pick;
      li.onkeydown = (ev) => { if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); pick(); } };
      li.ondragstart = (ev) => { pick(); ev.dataTransfer.setData("text/plain", item.id); ev.dataTransfer.effectAllowed = "copy"; };
      list.appendChild(li);
    }
    if (!items.length) list.innerHTML = '<li class="dim">No items match.</li>';
  }

  function renderFilters() {
    const slots = [...new Set(catalog.items.map((i) => i.slot_name).filter(Boolean))].sort();
    const rarities = [...new Set(catalog.items.map((i) => i.rarity))].sort((a, b) => a - b);
    const tags = [...new Set(catalog.items.flatMap((i) => i.tags || []))].sort();
    $("slotFilter").innerHTML = '<option value="">All slots</option>';
    for (const s of slots) $("slotFilter").add(new Option(s, s));
    $("rarityFilter").innerHTML = '<option value="">All rarities</option>';
    for (const r of rarities) $("rarityFilter").add(new Option(RARITY_NAME[r] || `Rarity ${r}`, String(r)));
    const pills = $("tagPills");
    pills.textContent = "";
    for (const t of tags) {
      const b = document.createElement("button");
      b.type = "button";
      b.textContent = t;
      b.className = filters.tags.has(t) ? "on" : "";
      b.setAttribute("aria-pressed", filters.tags.has(t));
      b.onclick = () => { filters.tags.has(t) ? filters.tags.delete(t) : filters.tags.add(t); renderFilters(); renderCatalog(); };
      pills.appendChild(b);
    }
    $("slotFilter").value = filters.slot;
    $("rarityFilter").value = filters.rarity;
    const hero = $("hero");
    hero.innerHTML = '<option value="">Any hero</option>';
    for (const h of catalog.heroes || []) hero.add(new Option(h.name || h.id, h.id));
    if (state.c && ![...hero.options].some((o) => o.value === state.c)) hero.add(new Option(state.c, state.c));
    hero.value = state.c;
  }

  function render() {
    renderGrid();
    renderUnplaced();
    renderInspector();
    renderSummary();
    renderCatalog();
    $("buildName").value = state.n;
    $("hero").value = state.c;
  }

  // Persist to the URL hash and code box, then redraw.
  function commit() {
    buildLoad++;
    const code = encodeBuild(state);
    $("code").value = code;
    history.replaceState(null, "", "#build=" + code);
    render();
  }

  async function loadCode(raw) {
    const load = ++buildLoad;
    const res = await decodeBuild(raw);
    if (load !== buildLoad) return true;
    if (!res.ok) { setCodeStatus("Invalid code: " + res.error, false); return false; }
    state = res.build;
    selected = -1; held = null;
    const unknown = state.i.filter((e) => !byId.has(e.id)).length;
    setCodeStatus(`Loaded ${state.i.length} items` + (unknown ? `, ${unknown} not in catalog` : ""), true);
    renderFilters();
    commit();
    return true;
  }

  function setCodeStatus(msg, ok) {
    const el = $("codeStatus");
    el.textContent = msg;
    el.className = ok ? "ok" : "bad";
  }

  function setCatalog(data, source) {
    if (!data || !Array.isArray(data.items)) throw new Error("file has no items array");
    catalog = { heroes: Array.isArray(data.heroes) ? data.heroes : [], items: data.items.filter((i) => i && i.id) };
    catalog.items.sort((a, b) => (b.rarity - a.rarity) || String(a.name).localeCompare(String(b.name)));
    byId = new Map(catalog.items.map((i) => [i.id, i]));
    renderFilters();
    render();
    if (source) notice(`Loaded ${catalog.items.length} items from ${source}.`);
  }

  async function copy(text, label) {
    try { await navigator.clipboard.writeText(text); setCodeStatus(`${label} copied.`, true); }
    catch (_) { $("code").select(); setCodeStatus("Clipboard blocked; the code is selected, press Ctrl+C.", false); }
  }

  // ---------- Events ----------

  function cellFromEvent(ev) {
    const r = $("grid").getBoundingClientRect();
    const x = Math.floor(((ev.clientX - r.left) / r.width) * GRID);
    const y = Math.floor(((ev.clientY - r.top) / r.height) * GRID);
    return x >= 0 && x < GRID && y >= 0 && y < GRID ? [x, y] : null;
  }

  function placedIdxFromEvent(ev) {
    const g = ev.target.closest && ev.target.closest("g.placed");
    return g ? Number(g.dataset.idx) : -1;
  }

  const grid = $("grid");
  grid.addEventListener("pointermove", (ev) => {
    const c = cellFromEvent(ev);
    if (held && ev.buttons && held.from != null) dragMoved = true;
    if (String(c) !== String(hover)) { hover = c; if (held) renderGrid(); }
  });
  grid.addEventListener("pointerleave", () => { hover = null; if (held) renderGrid(); });
  grid.addEventListener("pointerdown", (ev) => {
    if (ev.button !== 0) return;
    const c = cellFromEvent(ev);
    if (held) return; // placement happens on pointerup
    const idx = placedIdxFromEvent(ev);
    if (idx >= 0) {
      selected = idx;
      const e = state.i[idx];
      held = { id: e.id, rot: e.at[2], from: idx };
      dragMoved = false;
      hover = c;
      grid.setPointerCapture(ev.pointerId);
      render();
    } else if (selected !== -1) { selected = -1; render(); }
  });
  grid.addEventListener("pointerup", (ev) => {
    if (ev.button !== 0 || !held) return;
    const c = cellFromEvent(ev);
    const moving = held.from != null && state.i[held.from] && state.i[held.from].at;
    if (moving && !dragMoved) { held = null; render(); return; } // plain click selects
    if (!c || !placeHeld(c[0], c[1])) {
      if (moving) { held = null; render(); }
      else renderGrid();
    }
    dragMoved = false;
  });
  grid.addEventListener("contextmenu", (ev) => {
    ev.preventDefault();
    if (held) { held = null; render(); return; }
    const idx = placedIdxFromEvent(ev);
    if (idx >= 0) removeAt(idx);
  });
  grid.addEventListener("dragover", (ev) => { if (held) { ev.preventDefault(); const c = cellFromEvent(ev); if (String(c) !== String(hover)) { hover = c; renderGrid(); } } });
  grid.addEventListener("drop", (ev) => { ev.preventDefault(); const c = cellFromEvent(ev); if (c) placeHeld(c[0], c[1]); });

  document.addEventListener("keydown", (ev) => {
    if (ev.target.matches("input, textarea, select")) return;
    if (ev.key === "r" || ev.key === "R") { ev.preventDefault(); rotateSelectedOrHeld(); }
    else if (ev.key === "Escape") { held = null; render(); }
    else if ((ev.key === "Delete" || ev.key === "Backspace") && selected >= 0 && !held) { ev.preventDefault(); removeAt(selected); }
  });

  $("search").addEventListener("input", (ev) => { filters.q = ev.target.value; renderCatalog(); });
  $("slotFilter").addEventListener("change", (ev) => { filters.slot = ev.target.value; renderCatalog(); });
  $("rarityFilter").addEventListener("change", (ev) => { filters.rarity = ev.target.value; renderCatalog(); });
  $("hero").addEventListener("change", (ev) => { state.c = ev.target.value; commit(); });
  $("buildName").addEventListener("change", (ev) => { state.n = ev.target.value.trim(); commit(); });
  $("copyCode").addEventListener("click", () => copy(encodeBuild(state), "Build code"));
  $("copyLink").addEventListener("click", () => copy(location.href.split("#")[0] + "#build=" + encodeBuild(state), "Share link"));
  $("loadCode").addEventListener("click", () => loadCode($("code").value));
  $("clearBtn").addEventListener("click", () => { if (state.i.length && !confirm("Clear the whole build?")) return; state = { c: state.c, n: "", i: [] }; selected = -1; held = null; commit(); });
  $("importBtn").addEventListener("click", () => $("importFile").click());
  $("importFile").addEventListener("change", (ev) => {
    const file = ev.target.files[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = () => {
      try { setCatalog(JSON.parse(reader.result), file.name); }
      catch (err) { notice("Could not import " + file.name + ": " + err.message); }
      ev.target.value = "";
    };
    reader.readAsText(file);
  });
  $("importSpritesBtn").addEventListener("click", () => $("importSpritesFile").click());
  $("importSpritesFile").addEventListener("change", (ev) => {
    let count = 0;
    for (const file of ev.target.files) {
      if (!/\.png$/i.test(file.name)) continue;
      const id = file.name.slice(0, -4);
      const previous = localSprites.get(id);
      if (previous) {
        URL.revokeObjectURL(previous);
        missingSprites.delete(previous);
      }
      localSprites.set(id, URL.createObjectURL(file));
      count++;
    }
    ev.target.value = "";
    if (!count) return;
    render();
    notice(`Imported ${count} sprite files.`);
  });
  window.addEventListener("hashchange", () => {
    if (location.hash.startsWith("#build=") && location.hash.slice(7) !== encodeBuild(state)) loadCode(location.hash);
    else buildLoad++;
  });

  // ---------- Boot ----------

  (async () => {
    for (const path of ["./dbo_items.json", "./items.json"]) {
      try {
        const res = await fetch(path);
        if (!res.ok) continue;
        setCatalog(await res.json());
        break;
      } catch (_) { /* Try the bundled catalog or allow a local import. */ }
    }
    if (!catalog.items.length) {
      notice("Click Import items.json to load a catalog.");
      renderFilters();
    }
    if (!(location.hash.startsWith("#build=") && await loadCode(location.hash))) commit();
  })();
})();
