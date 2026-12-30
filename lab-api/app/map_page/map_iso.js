"use strict";
// Draws the same data as the list, as blocks on four areas. map_page.js calls drawMap(data).
// Three steps: give every item a cell, turn cells into pixels, draw from back to front.

const UNIT = 40;       // pixels for one step along the ground
const CELL = 2.3;      // steps from one block to the next
const HEADROOM = 90;   // free pixels above an area, for tall blocks and their names
const NAME_LIFT = 30;  // how far a name floats above its block
const GAP = 1.6;       // steps between home and the outside services
const SVG = "http://www.w3.org/2000/svg";

// Columns are fixed and rows grow, so a new block never changes the width of an area.
const MAP_AREAS = {
  home: { title: "Home lab", note: "K3s on Raspberry Pi, and pi-gw", columns: 6 },
  outside: { title: "Outside services", note: "Reached over the internet", columns: 5 },
  core: { title: "Azure core", note: "Always on, from lab-core", columns: 3 },
  ephemeral: { title: "Azure ephemeral", note: "Destroyed every night, from lab-ephemeral", columns: 4 },
};
const HOME_ORDER = ["node", "device", "deployment", "cronjob"];

// Each shape is a list of boxes: [x, y, width, depth, bottom, height]. x and y count from the middle.
const SHAPES = {
  rack: [[0, 0, 1.2, 1.2, 0, 16], [0, 0, 1.2, 1.2, 18, 16], [0, 0, 1.2, 1.2, 36, 16]],
  box: [[0, 0, 1.2, 1.2, 0, 26]],
  tile: [[0, 0, 1.2, 1.2, 0, 12]],
  router: [[0, 0, 1.5, 1.0, 0, 12], [-0.5, -0.3, 0.1, 0.1, 12, 18], [0.5, -0.3, 0.1, 0.1, 12, 18]],
  stack: [[0, 0, 1.3, 1.3, 0, 7], [0, 0, 1.2, 1.2, 10, 7], [0, 0, 1.1, 1.1, 20, 7]],
  cubes: [[-0.35, -0.35, 0.55, 0.55, 0, 22], [0.35, -0.35, 0.55, 0.55, 0, 22], [-0.35, 0.35, 0.55, 0.55, 0, 22], [0.35, 0.35, 0.55, 0.55, 0, 22]],
  pair: [[-0.42, 0, 0.6, 1.3, 0, 12], [0.42, 0, 0.6, 1.3, 0, 12]],
};
const KIND_SHAPE = { node: "rack", cronjob: "tile" };

let mapData = null;
let selectedId = null;

function svgPart(name, attributes, text) {
  const part = document.createElementNS(SVG, name);
  for (const [key, value] of Object.entries(attributes)) part.setAttribute(key, value);
  if (text) part.textContent = text;
  return part;
}

// Item number index (0, 1, 2 ...) gets the next free cell: left to right, then the next row.
function cellOf(index, columns) {
  return { column: index % columns, row: Math.floor(index / columns) };
}

// The isometric trick: x runs down to the right, y down to the left, z straight up.
function toScreen(origin, x, y, z = 0) {
  return [origin.x + (x - y) * UNIT, origin.y + ((x + y) * UNIT) / 2 - z];
}

const pathOf = (points) => `M${points.map((p) => p.map((n) => n.toFixed(1)).join(" ")).join("L")}Z`;

// Three faces are enough: the other three point away from you.
function drawBox(parent, origin, x, y, width, depth, bottom, height) {
  const at = (px, py, z) => toScreen(origin, px, py, z);
  const [x2, y2, top] = [x + width, y + depth, bottom + height];
  parent.append(
    svgPart("path", { class: "face-left", d: pathOf([at(x, y2, bottom), at(x2, y2, bottom), at(x2, y2, top), at(x, y2, top)]) }),
    svgPart("path", { class: "face-right", d: pathOf([at(x2, y, bottom), at(x2, y2, bottom), at(x2, y2, top), at(x2, y, top)]) }),
    svgPart("path", { class: "face-top", d: pathOf([at(x, y, top), at(x2, y, top), at(x2, y2, top), at(x, y2, top)]) }),
  );
}

// Every area makes room for the blocks it has today, then gets a place on the page.
function layOut(items) {
  const slabs = {};
  for (const [name, area] of Object.entries(MAP_AREAS)) {
    const own = items.filter((i) => i.area === name);
    if (name === "home") own.sort((a, b) => HOME_ORDER.indexOf(a.kind) - HOME_ORDER.indexOf(b.kind));
    const rows = Math.max(1, Math.ceil(own.length / area.columns));
    slabs[name] = { ...area, name, items: own, w: area.columns * CELL + 0.4, d: rows * CELL + 0.4 };
  }
  const { home, outside, core, ephemeral } = slabs;
  const sizeOf = (slab) => (slab.w + slab.d) * UNIT; // width on screen. The height is half of it

  // Left: home, with the outside services lying in front of it.
  const deep = home.d + GAP + outside.d;
  home.origin = { x: deep * UNIT, y: HEADROOM };
  const [ox, oy] = toScreen(home.origin, 0, home.d + GAP);
  outside.origin = { x: ox, y: oy };
  const leftWidth = home.origin.x + Math.max(home.w, outside.w - home.d - GAP) * UNIT;

  // Right: Azure core above Azure ephemeral.
  core.origin = { x: leftWidth + 30 + core.d * UNIT, y: HEADROOM };
  const below = HEADROOM + sizeOf(core) / 2 + HEADROOM;
  ephemeral.origin = { x: leftWidth + 30 + ephemeral.d * UNIT, y: below };

  const places = {}; // item id -> the middle of its block, on the ground
  for (const slab of Object.values(slabs)) {
    slab.left = slab.origin.x - slab.d * UNIT;
    slab.foot = slab.origin.y + sizeOf(slab) / 2;
    slab.items.forEach((item, index) => {
      const cell = cellOf(index, slab.columns);
      const [x, y] = [0.2 + (cell.column + 0.5) * CELL, 0.2 + (cell.row + 0.5) * CELL];
      places[item.id] = { item, origin: slab.origin, x, y };
    });
  }
  return {
    slabs, places,
    width: leftWidth + 30 + Math.max(sizeOf(core), sizeOf(ephemeral)),
    height: Math.max(...Object.values(slabs).map((slab) => slab.foot)) + 24,
  };
}

function shapeOf(item) {
  return SHAPES[item.shape] || SHAPES[KIND_SHAPE[item.kind]] || SHAPES.box;
}

function heightOf(item) {
  return Math.max(...shapeOf(item).map((box) => box[4] + box[5]));
}

// The second line under a name. Healthy things stay quiet, everything else says why.
function shortNote(item) {
  if (item.state === "unknown") return "unknown";
  if (item.state !== "up") return item.detail;
  const r = item.readings;
  return r && r.state === "ok" && r.temp_c !== null ? `${Math.round(r.temp_c)} °C` : "";
}

const shorten = (name) => (name.length > 20 ? `${name.slice(0, 19)}…` : name);

function drawSlab(svg, slab) {
  const group = svgPart("g", { class: `slab ${slab.name}` });
  drawBox(group, slab.origin, 0, 0, slab.w, slab.d, -10, 10);
  // The corner to the lower left of an area is empty. For home it is not, so its title goes on top.
  const y = slab.name === "home" ? 30 : slab.foot - 14;
  const x = slab.name === "home" ? 0 : slab.left;
  group.append(
    svgPart("text", { class: "slab-title", x, y }, slab.title),
    svgPart("text", { class: "slab-note", x, y: y + 20 }, slab.note),
  );
  svg.append(group);
}

function drawBlock(svg, place) {
  const { item, origin, x, y } = place;
  const group = svgPart("g", {
    class: `block ${item.area} ${item.state}${item.id === selectedId ? " selected" : ""}`,
    "data-id": item.id, role: "button", tabindex: "0", "aria-pressed": item.id === selectedId, "aria-label": `${item.name}, ${item.detail}`,
  });
  group.append(svgPart("title", {}, `${item.name}: ${item.detail}`));
  group.append(svgPart("path", { class: "pad", d: pathOf([[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([dx, dy]) => toScreen(origin, x + dx, y + dy))) }));
  for (const [dx, dy, w, d, bottom, height] of shapeOf(item)) {
    drawBox(group, origin, x + dx - w / 2, y + dy - d / 2, w, d, bottom, height);
  }
  group.addEventListener("click", () => selectBlock(item.id));
  group.addEventListener("keydown", (event) => {
    if (event.key !== "Enter" && event.key !== " ") return;
    event.preventDefault();
    selectBlock(item.id);
  });
  svg.append(group);
}

// Names go on last, so no block can cover them.
function drawName(svg, place) {
  const { item, origin, x, y } = place;
  const note = shortNote(item);
  const [cx, cy] = toScreen(origin, x, y, heightOf(item) + NAME_LIFT);
  const group = svgPart("g", { class: `name-tag ${item.state}` });
  group.append(svgPart("text", { x: cx, y: note ? cy - 15 : cy }, shorten(item.name)));
  if (note) group.append(svgPart("text", { class: "note", x: cx, y: cy }, note));
  svg.append(group);
}

function selectBlock(id) {
  selectedId = id === selectedId ? null : id;
  drawMap(mapData);
}

function showSelected(data) {
  const item = data.items.find((i) => i.id === selectedId);
  const box = $("selected");
  const title = document.createElement("h2");
  const text = document.createElement("p");
  if (!item) {
    text.textContent = "Click a block to see more.";
    box.className = "nothing";
    box.replaceChildren(text);
    return;
  }
  const nameOf = (id) => (MAP_AREAS[id] ? MAP_AREAS[id].title : (data.items.find((i) => i.id === id) || { name: id }).name);
  const facts = [item.detail];
  if (item.namespace) facts.push(`namespace ${item.namespace}`);
  if (item.kind === "node") facts.push(nodeNote(item));
  if (item.kind === "cronjob") facts.push(`last success ${item.last_success_ago}`);
  for (const line of data.lines) {
    if (line.from === item.id) facts.push(`${line.label} → ${nameOf(line.to)}`);
    if (line.to === item.id) facts.push(`${line.label} ← ${nameOf(line.from)}`);
  }
  title.textContent = item.name;
  text.textContent = facts.join("  ·  ");
  box.className = item.state;
  box.replaceChildren(title, text);
}

function drawMap(data) {
  mapData = data;
  const focused = document.activeElement && document.activeElement.getAttribute("data-id");
  const map = layOut(data.items);
  const svg = svgPart("svg", { viewBox: `-10 0 ${map.width + 20} ${map.height}`, role: "group", "aria-label": "Lab map" });
  for (const slab of Object.values(map.slabs)) drawSlab(svg, slab);
  // Back to front: a block further down the screen is nearer to you.
  const places = Object.values(map.places).sort((a, b) => a.x + a.y - (b.x + b.y));
  for (const place of places) drawBlock(svg, place);
      drawLines(svg, data.lines, map);
  for (const place of places) drawName(svg, place);
  $("map-scroll").replaceChildren(svg);
  showSelected(data);
  if (focused) {
    const again = [...svg.querySelectorAll("[data-id]")].find((b) => b.getAttribute("data-id") === focused);
    if (again) again.focus({ preventScroll: true });
  }
}

// Map or list: the address decides, so both can be bookmarked. A narrow screen starts with the list.
function showView() {
  const wide = window.matchMedia("(min-width: 800px)").matches;
  const view = location.hash === "#list" || location.hash === "#map" ? location.hash.slice(1) : wide ? "map" : "list";
  for (const name of ["map", "list"]) {
    $(`${name}-view`).hidden = view !== name;
    $(`${name}-link`).setAttribute("aria-current", view === name ? "page" : "false");
  }
  document.body.classList.toggle("wide", view === "map");
}

window.addEventListener("hashchange", showView);
document.addEventListener("DOMContentLoaded", showView);