"use strict";
// The bar at the top, the clock and the color switch.

const DESTROY_UTC = [4, 23]; // the cron line in .github/workflows/lab-nightly-cleanup.yml
const EASTERN = { timeZone: "America/New_York" }; // follows daylight saving by itself
const THEMES = ["steel", "cold"];

const easternTime = (date) => date.toLocaleTimeString("en-US", { ...EASTERN, hour: "numeric", minute: "2-digit" });

function setBar(id, text, state) {
  $(`bar-${id}`).textContent = text;
  $(`bar-${id}`).className = state;
}

// "13 up", or the worst thing first: "1 down". Things that are off on purpose don't count.
function summary(items) {
  const count = (state) => items.filter((i) => i.state === state).length;
  for (const state of ["down", "warn", "unknown"]) {
    if (count(state) > 0) return [`${count(state)} ${state === "warn" ? "warning" : state}`, state];
  }
  return items.length ? [`${count("up")} up`, "up"] : ["none", "unknown"];
}

function drawBar(data) {
  const kind = (k) => data.items.filter((i) => i.kind === k);
  const nodes = kind("node");
  const ready = nodes.filter((n) => n.state !== "unknown" && !n.detail.includes("not ready")).length;
  setBar("nodes", `${ready} of ${nodes.length} ready`, ready < nodes.length ? "down" : summary(nodes)[1]);
  setBar("apps", ...summary(kind("deployment")));
  setBar("jobs", ...summary(kind("cronjob")));
  setBar("checks", ...summary(data.monitors));
}

function drawClock() {
  const now = new Date();
  $("bar-day").textContent = now.toLocaleDateString("en-US", { ...EASTERN, weekday: "short", month: "short", day: "numeric" });
  $("bar-clock").textContent = `${easternTime(now)} ET`;
  const destroy = new Date();
  destroy.setUTCHours(...DESTROY_UTC, 0, 0);
  if (destroy < now) destroy.setUTCDate(destroy.getUTCDate() + 1);
  $("bar-destroy").textContent = easternTime(destroy);
}

// The browser remembers the color scheme. Without storage the page still works, it just forgets.
function savedTheme() {
  try { return localStorage.getItem("theme"); } catch { return null; }
}

function setTheme(name) {
  document.documentElement.dataset.theme = name;
  $("theme").title = `Colors: ${name === "cold" ? "Cold iron" : "Forged steel"}`;
  try { localStorage.setItem("theme", name); } catch { /* private window */ }
}

document.addEventListener("DOMContentLoaded", () => {
  setTheme(THEMES.includes(savedTheme()) ? savedTheme() : THEMES[0]);
  $("theme").addEventListener("click", () => {
    const next = (THEMES.indexOf(document.documentElement.dataset.theme) + 1) % THEMES.length;
    setTheme(THEMES[next]);
  });
  drawClock();
  setInterval(drawClock, 1000);
});