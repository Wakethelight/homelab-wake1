"use strict";
// The map. Every node is a platform with its own apps on it. Everything else is a small tile.
// Three steps: work out the platforms, turn cells into pixels, draw from back to front.

const UNIT = 26;                      // pixels for one step along the ground
const WIDTH = 1080;                   // of the whole drawing, for up to three nodes
const NODE = { w: 8.2, d: 5.6 };      // a platform keeps this size. Its blocks shrink instead
const TILE = { w: 3.2, d: 3.2 };
const MANY = 6;                       // above this, names only show on hover, on click, or in trouble
const SVG = "http://www.w3.org/2000/svg";

const TILES = {
  home: { title: "Home network" },
  sandbox: { title: "Sandbox" },
  core: { title: "Azure core" },
  ephemeral: { title: "Azure ephemeral" },
  outside: { title: "Outside services" },
  nowhere: { title: "Not on a node" },  // only there when an app has no pod, or its place is unknown
};

let mapData = null;
let selectedId = null;

function svgPart(name, attributes, text) {
  const part = document.createElementNS(SVG, name);
  for (const [key, value] of Object.entries(attributes)) part.setAttribute(key, value);
  if (text) part.textContent = text;
  return part;
}

// The isometric trick: x runs down to the right, y down to the left, z straight up.
function toScreen(origin, x, y, z = 0) {
  return [origin.x + (x - y) * UNIT, origin.y + ((x + y) * UNIT) / 2 - z];
}

const pathOf = (points) => `M${points.map((p) => p.map((n) => n.toFixed(1)).join(" ")).join("L")}Z`;

// Three faces are enough: the other three point away from you.
function drawBox(parent, origin, x, y, width, depth, bottom, height, extra = "") {
  const at = (px, py, z) => toScreen(origin, px, py, z);
  const [x2, y2, top] = [x + width, y + depth, bottom + height];
  parent.append(
    svgPart("path", { class: `face-left ${extra}`, d: pathOf([at(x, y2, bottom), at(x2, y2, bottom), at(x2, y2, top), at(x, y2, top)]) }),
    svgPart("path", { class: `face-right ${extra}`, d: pathOf([at(x2, y, bottom), at(x2, y2, bottom), at(x2, y2, top), at(x2, y, top)]) }),
    svgPart("path", { class: `face-top ${extra}`, d: pathOf([at(x, y, top), at(x2, y, top), at(x2, y2, top), at(x, y2, top)]) }),
  );
}

// How many columns and rows for this many blocks, on ground that is wide or square.
function gridFor(count, shape) {
  const columns = Math.max(shape === NODE ? 3 : 1, Math.ceil(Math.sqrt(count * (shape.w / shape.d))));
  return { columns, rows: Math.max(shape === NODE ? 2 : 1, Math.ceil(count / columns)) };
}

// The middle of every cell, back to front, and how big a block may be.
function cells(count, shape) {
  const { columns, rows } = gridFor(count, shape);
  const [w, d] = [(shape.w - 0.4) / columns, (shape.d - 0.4) / rows];
  const spots = Array.from({ length: count }, (_, i) => ({
    x: 0.2 + ((i % columns) + 0.5) * w, y: 0.2 + (Math.floor(i / columns) + 0.5) * d,
  }));
  return { spots, size: Math.min(1.25, Math.min(w, d) * 0.6) };
}

function tileNote(name, items) {
  const count = {};
  for (const i of items) count[i.state] = (count[i.state] || 0) + 1;
  if (name === "sandbox") return items[0].detail;
  return Object.entries(count).map(([state, n]) => `${n} ${WORDS[state] || state}`).join(", ");
}

function layOut(data) {
  const nodes = data.items.filter((i) => i.kind === "node");
  const apps = data.items.filter((i) => i.kind === "deployment");
  const byTile = {
    home: data.items.filter((i) => i.kind === "device"),
    sandbox: apps.filter((i) => i.namespace === "sandbox"),
    core: data.items.filter((i) => i.area === "core"),
    ephemeral: data.items.filter((i) => i.area === "ephemeral"),
    outside: data.items.filter((i) => i.area === "outside"),
    nowhere: apps.filter((i) => i.namespace !== "sandbox" && !i.runs?.nodes.some((n) => nodes.some((m) => m.name === n))),
  };

  const step = 360;
  const platforms = nodes.map((node, n) => ({
    id: node.id, title: node.name, node, shape: NODE, items: apps.filter((i) => i.runs?.nodes.includes(node.name)),
    origin: { x: 4 + n * step + NODE.d * UNIT, y: 64 }, left: 4 + n * step,
  }));
  const shown = Object.entries(byTile).filter(([, items]) => items.length > 0);
  const width = Math.max(WIDTH, nodes.length * step, shown.length * 200);
  const gap = width / Math.max(5, shown.length);
  const tiles = shown.map(([name, items], n) => ({
    id: `tile/${name}`, name, title: TILES[name].title, note: tileNote(name, items), shape: TILE, items,
    origin: { x: 4 + n * gap + TILE.d * UNIT, y: 322 }, left: 4 + n * gap,
  }));
  return { platforms, tiles, width };
}

// A thing you can click or reach with Tab.
function clickable(id, label, className) {
  const group = svgPart("g", {
    class: `${className}${id === selectedId ? " selected" : ""}`, "data-id": id,
    role: "button", tabindex: "0", "aria-pressed": id === selectedId, "aria-label": label,
  });
  group.append(svgPart("title", {}, label));
  group.addEventListener("click", () => select(id));
  group.addEventListener("keydown", (event) => {
    if (event.key !== "Enter" && event.key !== " ") return;
    event.preventDefault();
    select(id);
  });
  return group;
}

function drawGround(svg, slab, note, className) {
  const group = clickable(slab.id, `${slab.title}, ${note}`, `slab ${className}`);
  drawBox(group, slab.origin, 0, 0, slab.shape.w, slab.shape.d, -9, 9);
  const foot = slab.origin.y + ((slab.shape.w + slab.shape.d) * UNIT) / 2;
  const y = slab.node ? foot - 18 : foot + 30;
  group.append(
    svgPart("text", { class: "title", x: slab.left, y }, slab.title),
    svgPart("text", { class: "note", x: slab.left, y: y + 19 }, note),
  );
  svg.append(group);
}

const shorten = (name) => (name.length > 19 ? `${name.slice(0, 18)}…` : name);

// Blocks with a name you can click. Returns the names, to draw later on top of everything.
function drawApps(svg, platform, tops) {
  const { spots, size } = cells(platform.items.length, NODE);
  const many = platform.items.length > MANY;
  const blocks = platform.items.map((item, n) => ({ item, ...spots[n] })).sort((a, b) => a.x + a.y - (b.x + b.y));
  return blocks.map(({ item, x, y }) => {
    const group = clickable(item.id, `${item.name}, ${item.detail}`, `block home ${item.state}`);
    const base = item.runs.keeps_data ? 6 : 0;
    if (base) drawBox(group, platform.origin, x - size / 2, y - size / 2, size, size, 0, base, "keeps");
    drawBox(group, platform.origin, x - size / 2, y - size / 2, size, size, base, 20 - base);
    svg.append(group);

    const [cx, cy] = toScreen(platform.origin, x, y, 20);
    if (!tops[item.id]) tops[item.id] = [cx, cy];
    const quiet = many && item.state === "up" && item.id !== selectedId;
    const name = svgPart("text", { class: `name ${item.state}${quiet ? " quiet" : ""}${item.id === selectedId ? " selected" : ""}`, x: cx, y: cy - size * 13 - 9 }, shorten(item.name));
    group.addEventListener("mouseenter", () => name.classList.add("hover"));
    group.addEventListener("mouseleave", () => name.classList.remove("hover"));
    return name;
  });
}

function drawTileBlocks(svg, tile) {
  const { spots, size } = cells(tile.items.length, TILE);
  const height = tile.items.length === 1 ? 20 : 12;
  const area = tile.name === "sandbox" || tile.name === "nowhere" ? "home" : tile.name;
  tile.items.map((item, n) => ({ item, ...spots[n] })).sort((a, b) => a.x + a.y - (b.x + b.y)).forEach(({ item, x, y }) => {
    const group = svgPart("g", { class: `block ${area} ${item.state}` });
    drawBox(group, tile.origin, x - size / 2, y - size / 2, size, size, 0, height);
    svg.append(group);
  });
}

// Only the lines of the thing you clicked. Down through the gap between the rows, or over the top.
function drawLines(svg, data, tops) {
  if (!selectedId) return;
  const inTile = (id) => mapTiles.find((t) => t.name === id || t.items.some((i) => i.id === id))?.id;
  const endOf = (id) => (tops[id] ? id : inTile(id));
  for (const line of data.lines.filter((l) => l.state !== "missing")) {
    const [from, to] = [endOf(line.from), endOf(line.to)];
    if (!from || !to || from === to || (from !== selectedId && to !== selectedId)) continue;
    const [[x1, y1], [x2, y2]] = [tops[from], tops[to]];
    const turn = Math.sign(x2 - x1) * Math.min(14, Math.abs(x2 - x1) / 2);
    const lane = 284; // the empty space between the platforms and the tiles
    const high = Math.min(y1, y2) - 75;
    const path = y1 > lane || y2 > lane
      ? `M${x1} ${y1}V${lane + (y1 > lane ? 14 : -14)}Q${x1} ${lane} ${x1 + turn} ${lane}H${x2 - turn}Q${x2} ${lane} ${x2} ${lane + (y2 > lane ? 14 : -14)}V${y2}`
      : `M${x1} ${y1}C${x1} ${high} ${x2} ${high} ${x2} ${y2}`;
    svg.append(
      svgPart("path", { class: "line-halo", d: path }),
      svgPart("path", { class: `line ${line.state}`, d: path }),
      svgPart("circle", { class: "line-end", cx: x2, cy: y2, r: 5 }),
    );
  }
}

let mapTiles = [];

function drawMap(data) {
  mapData = data;
  const focused = document.activeElement?.getAttribute("data-id");
  const { platforms, tiles, width } = layOut(data);
  mapTiles = tiles;
  const svg = svgPart("svg", { viewBox: `0 0 ${width} 520`, role: "group", "aria-label": "Lab map" });
  const tops = {}; // id -> where its lines start
  const names = [];

  for (const p of platforms) {
    const r = p.node.readings;
    const bad = p.items.filter((i) => i.state === "down" || i.state === "warn").length;
    const parts = [p.node.state === "up" ? (r.temp_c === null ? "" : `${Math.round(r.temp_c)} °C`) : p.node.detail,
      `${p.items.length} apps`, bad ? `${bad} in trouble` : ""];
    drawGround(svg, p, parts.filter(Boolean).join(", "), `home ${p.node.state}`);
    names.push(...drawApps(svg, p, tops));
  }
  for (const t of tiles) {
    drawGround(svg, t, t.note, t.name === "sandbox" || t.name === "nowhere" ? "home" : t.name);
    drawTileBlocks(svg, t);
    tops[t.id] = toScreen(t.origin, TILE.w / 2, TILE.d / 2, 16);
  }
  drawLines(svg, data, tops);
  svg.append(...names);
  $("map-scroll").replaceChildren(svg);
  drawInfo(data, tiles, selectedId);

  const missing = data.lines.filter((l) => l.state === "missing").map((l) => `${l.from} → ${l.to}`);
  $("map-missing").textContent = missing.length ? `Not drawn, because one end was not found: ${missing.join(", ")}` : "";
  if (focused) [...svg.querySelectorAll("[data-id]")].find((b) => b.getAttribute("data-id") === focused)?.focus({ preventScroll: true });
}

function select(id) {
  selectedId = id === selectedId ? null : id;
  drawMap(mapData);
}