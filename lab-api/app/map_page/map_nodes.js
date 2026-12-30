"use strict";
// The Nodes page: one card per node, with its last 24 hours and the apps on it.

const WARN_C = 75; // TEMP_WARN_C in overview_core.py
const CHART = { low: 30, high: 85, width: 300, height: 80 }; // degrees at the bottom and top, and pixels

function temperatureChart(points) {
  const y = (celsius) => CHART.height - ((celsius - CHART.low) / (CHART.high - CHART.low)) * CHART.height;
  const x = (n) => (n * CHART.width) / Math.max(1, points.length - 1);
  const svg = svgPart("svg", {
    class: "chart", viewBox: `0 0 ${CHART.width} ${CHART.height}`, preserveAspectRatio: "none", role: "img",
    "aria-label": `Temperature, last 24 hours: ${Math.min(...points)} to ${Math.max(...points)} degrees`,
  });
  svg.append(
    svgPart("path", { class: "limit", d: `M0 ${y(WARN_C)}H${CHART.width}` }),
    svgPart("path", { class: "curve", d: `M${points.map((c, n) => `${x(n).toFixed(1)} ${y(c).toFixed(1)}`).join("L")}` }),
  );
  return svg;
}

function meter(label, value) {
  const box = element("div", "", "meter");
  const bar = document.createElement("progress");
  bar.max = 100;
  bar.value = value ?? 0;
  bar.setAttribute("aria-label", label);
  const head = element("p");
  head.append(element("span", label), element("span", percent(value)));
  box.append(head, bar);
  return box;
}

function appTable(apps) {
  const table = element("table");
  const head = table.createTHead().insertRow();
  for (const text of ["App", "Memory", "Restarts", "If the node stops"]) head.append(element("th", text));
  const body = table.createTBody();
  for (const app of apps) {
    const line = body.insertRow();
    line.className = app.state;
    const end = app.runs.keeps_data ? "waits here" : "moves";
    for (const text of [app.name, `${app.runs.memory_mb} MB`, String(app.runs.restarts), app.state === "up" ? end : app.detail]) {
      line.insertCell().textContent = text;
    }
  }
  return table;
}

function nodeCard(node, data) {
  const r = node.readings;
  const card = element("section", "", `card ${node.state}`);
  const old = r.state === "ok" ? "" : " (old reading)";
  card.append(
    element("h2", node.name), element("p", `${node.state}, ${node.detail}`, `state ${node.state}`),
    element("p", r.temp_c === null ? "No reading" : `${Math.round(r.temp_c)} °C${old}`, "big"),
  );
  if (r.temp_24h.length > 1) card.append(temperatureChart(r.temp_24h), element("p", `Last 24 hours. Warns at ${WARN_C} °C`, "hint"));
  card.append(meter("CPU", r.cpu_pct), meter("Memory", r.mem_pct), meter("Disk", r.disk_pct));
  card.append(appTable(data.items.filter((i) => i.runs?.nodes.includes(node.name))));
  return card;
}

function drawNodes(data) {
  $("nodes-view").replaceChildren(...data.items.filter((i) => i.kind === "node").map((n) => nodeCard(n, data)));
}