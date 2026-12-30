"use strict";
// Gets /api/v1/overview, draws the list, and hands the same data to the map and the Nodes page.
// Read-only: it only ever sends GET.
// Text goes in with textContent, never as HTML, so a name can't inject code.

const REFRESH_MS = 30000;
let lastGood = null; // when the page last got an answer

const $ = (id) => document.getElementById(id);

function row(name, note, state, detail) {
  const li = document.createElement("li");
  li.className = state;
  const left = document.createElement("span");
  left.className = "name";
  left.textContent = name;
  if (note) {
    const small = document.createElement("small");
    small.textContent = note;
    left.append(small);
  }
  const right = document.createElement("span");
  right.className = "detail";
  right.textContent = detail;
  li.append(left, right);
  return li;
}

function nodeNote(item) {
  const r = item.readings;
  if (r.temp_c === null || r.disk_pct === null) return "no readings";
  const text = `${Math.round(r.temp_c)} °C, disk ${Math.round(r.disk_pct)}% used`;
  return r.state === "ok" ? text : `${text} (old reading)`;
}

function itemRow(item) {
  if (item.kind === "node") return row(item.name, nodeNote(item), item.state, item.detail);
  if (item.kind === "cronjob") {
    return row(item.name, `${item.namespace}, last success ${item.last_success_ago}`, item.state, item.detail);
  }
  const where = item.runs ? `${item.namespace}, on ${item.runs.nodes.join(", ")}` : item.namespace;
  return row(item.name, where, item.state, item.detail);
}

const checkRow = (check) => row(check.name, "Kuma check", check.state, check.state);

const WORDS = { "not-connected": "not connected yet", listed: "not checked" };

function fill(id, things, toRow) {
  const count = {};
  for (const t of things) count[t.state] = (count[t.state] || 0) + 1;
  $(id).replaceChildren(...things.map(toRow));
  $(`${id}-count`).textContent = Object.entries(count).map(([state, n]) => `${n} ${WORDS[state] || state}`).join(", ");
}

function headline(data) {
  const n = data.problems.length;
  if (n > 0) return n === 1 ? "1 problem" : `${n} problems`;
  if (data.status === "unknown") return "No known problems, but a data source is silent";
  return "Everything is up";
}

function draw(data) {
  $("headline").textContent = headline(data);
  $("headline").className = data.status;

  const everything = [...data.items, ...data.monitors];
  const broken = data.problems.map((id) => everything.find((t) => t.id === id));
  $("problems").replaceChildren(...broken.map((t) => (t.kind ? itemRow(t) : checkRow(t))));
  $("problems-box").hidden = broken.length === 0;

  const kind = (k) => data.items.filter((i) => i.kind === k);
  fill("nodes", kind("node"), itemRow);
  fill("apps", kind("deployment"), itemRow);
  fill("jobs", kind("cronjob"), itemRow);
  fill("checks", data.monitors, checkRow);

  const area = (a) => data.items.filter((i) => i.area === a);
  fill("outside-cluster", kind("device"), itemRow);
  fill("core", area("core"), itemRow);
  fill("ephemeral", area("ephemeral"), itemRow);
  fill("outside", area("outside"), itemRow);

  const sources = Object.entries(data.sources).map(([name, s]) => ({ name, state: s.ok ? "up" : "unknown", ...s }));
  fill("sources", sources, (s) => row(s.name, "", s.state, s.ok ? "answering" : `silent, last seen ${s.last_seen}`));
  $("ops-link").hidden = !data.ops_url;
  if (data.ops_url) $("ops-link").href = data.ops_url;
  for (const other of [drawBar, drawMap, drawNodes]) {
    try { other(data); } catch (error) { console.error(error); } // a bug there must not break the list
  }
}

function showAge() {
  if (lastGood === null) return;
  const seconds = Math.round((Date.now() - lastGood) / 1000);
  const stale = seconds > (REFRESH_MS / 1000) * 2.5; // two refreshes missed
  document.body.classList.toggle("stale", stale);
  $("updated").textContent = stale
    ? `Lost contact with the lab. This is ${Math.round(seconds / 60)} min old.`
    : `Updated ${seconds} s ago`;
}

async function refresh() {
  try {
    const response = await fetch("/api/v1/overview", { cache: "no-store", signal: AbortSignal.timeout(20000) });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    draw(await response.json());
    lastGood = Date.now();
  } catch (error) {
    console.error(error);
    if (lastGood === null) $("headline").textContent = "Can't reach the lab";
  }
  showAge();
}

// The address decides the page, so each one can be bookmarked. A narrow screen starts with the list.
const VIEWS = ["map", "nodes", "list"];
function showView() {
  const wide = window.matchMedia("(min-width: 800px)").matches;
  const asked = location.hash.slice(1);
  const view = VIEWS.includes(asked) ? asked : wide ? "map" : "list";
  for (const name of VIEWS) {
    $(`${name}-view`).hidden = name !== view;
    $(`${name}-link`).setAttribute("aria-current", name === view ? "page" : "false");
  }
}

showView();
window.addEventListener("hashchange", showView);
refresh();
setInterval(refresh, REFRESH_MS);
setInterval(showAge, 1000);
// Browsers slow timers down in background tabs, so refresh at once when the page is opened again.
document.addEventListener("visibilitychange", () => { if (!document.hidden) refresh(); });