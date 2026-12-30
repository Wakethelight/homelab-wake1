"use strict";
// The info box: everything about the one thing you clicked.
// An id is an item id from the API, or "tile/<name>" for one of the small platforms.

function element(tag, text, className) {
  const el = document.createElement(tag);
  if (text) el.textContent = text;
  if (className) el.className = className;
  return el;
}

// Rows of "name ... value".
function rows(pairs) {
  const list = element("ul", "", "rows");
  for (const [left, right, state] of pairs) {
    const li = element("li");
    li.append(element("span", left), element("span", right, state));
    list.append(li);
  }
  return list;
}

function linkButton(text, href) {
  const a = element("a", text, "button");
  a.href = href;
  return a;
}

// "alerts → Discord" for every line of map.yaml that touches one of these ids.
function connections(data, ids) {
  const nameOf = (id) => TILES[id]?.title || data.items.find((i) => i.id === id)?.name || id;
  return data.lines.filter((l) => l.state !== "missing" && ids.includes(l.from) !== ids.includes(l.to))
    .map((l) => (ids.includes(l.from) ? [l.label, `→ ${nameOf(l.to)}`] : [l.label, `← ${nameOf(l.from)}`]));
}

const percent = (n) => (n === null || n === undefined ? "no reading" : `${Math.round(n)}%`);

function nodeInfo(node, data) {
  const r = node.readings;
  const here = data.items.filter((i) => i.runs?.nodes.includes(node.name));
  return [
    rows([["Temperature", r.temp_c === null ? "no reading" : `${Math.round(r.temp_c)} °C`],
      ["CPU", percent(r.cpu_pct)], ["Memory", percent(r.mem_pct)], ["Disk", percent(r.disk_pct)]]),
    element("h3", "Apps on this node"),
    rows(here.map((i) => [i.name, i.state === "up" ? (i.runs.keeps_data ? "stays here" : "can move") : i.detail, i.state])),
    linkButton("Open the Nodes page", "#nodes"),
  ];
}

function whenItStops(runs) {
  if (runs.keeps_data) return `It waits for ${runs.nodes.join(", ")}, because its data is stored there.`;
  return runs.nodes.length > 1 ? "The copy on the other node keeps running." : "It starts again on another node.";
}

function appInfo(app, data) {
  const parts = [];
  const facts = [["Namespace", app.namespace]];
  if (app.runs) {
    const nodes = app.runs.nodes.join(", ");
    facts.unshift(["Runs on", nodes]);
    facts.push(["Pods", app.runs.pods], ["Memory", `${app.runs.memory_mb} MB`], ["Restarts", app.runs.restarts]);
    parts.push(rows(facts), element("h3", "If this node stops"), element("p", whenItStops(app.runs)));
  } else {
    parts.push(rows(facts));
  }
  const lines = connections(data, [app.id]);
  if (lines.length) parts.push(element("h3", "Connections"), rows(lines));
  if (app.ops && data.ops_url) parts.push(linkButton("Restart it in Ops", `${data.ops_url}/#${app.ops}`));
  return parts;
}

function tileInfo(name, items, data) {
  const parts = [rows(items.map((i) => [i.name, i.detail, i.state]))];
  if (name === "sandbox") parts.push(element("p", "Counts and nodes stay hidden here. They would give a drill answer away."));
  const lines = connections(data, [name, ...items.map((i) => i.id)]);
  if (lines.length) parts.push(element("h3", "Connections"), rows(lines));
  const inOps = items.find((i) => i.ops);
  if (inOps && data.ops_url) parts.push(linkButton("Restart it in Ops", `${data.ops_url}/#${inOps.ops}`));
  return parts;
}

function drawInfo(data, tiles, selected) {
  const box = $("info");
  const item = data.items.find((i) => i.id === selected);
  const tile = tiles.find((t) => t.id === selected);
  if (item) {
    const parts = item.kind === "node" ? nodeInfo(item, data) : appInfo(item, data);
    box.replaceChildren(element("h2", item.name), element("p", `${item.state}, ${item.detail}`, `state ${item.state}`), ...parts);
  } else if (tile) {
    box.replaceChildren(element("h2", tile.title), element("p", tile.note, "state"), ...tileInfo(tile.name, tile.items, data));
  } else {
    const everything = [...data.items, ...data.monitors];
    const broken = data.problems.map((id) => everything.find((t) => t.id === id));
    box.replaceChildren(element("h2", broken.length ? "Problems" : data.status === "up" ? "All good" : "No known problems"),
      rows(broken.map((t) => [t.name, t.detail || t.state, t.state])),
      element("p", "Click an app, a node or an area to see more."));
  }
}