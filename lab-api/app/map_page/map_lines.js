"use strict";
// The connection lines of the map. They come from map.yaml: { from, to, label, state }.

// Where a line starts or ends: just above a block, or the middle of a whole area.
function endPoint(id, map) {
  const slab = map.slabs[id];
  if (slab) return toScreen(slab.origin, slab.w / 2, slab.d / 2);
  const place = map.places[id];
  return toScreen(place.origin, place.x, place.y, heightOf(place.item) / 2);
}

// The label goes on the first spot along the curve that is not on top of a name or another label.
function labelSpot(curve, text, taken) {
  const half = text.length * 3.6;
  const spots = [0.5, 0.4, 0.6, 0.3, 0.7, 0.22, 0.78, 0.15, 0.85].map((t) => curve(t));
  const isFree = ([x, y]) => taken.every((n) => Math.abs(n.x - x) > n.half + half || Math.abs(n.y - y) > 20);
  const [x, y] = spots.find(isFree) || spots[0];
  taken.push({ x, y, half });
  return { x, y: y + 4 };
}

function drawLine(svg, line, map, taken) {
  const [x1, y1] = endPoint(line.from, map);
  const [x2, y2] = endPoint(line.to, map);
  const length = Math.hypot(x2 - x1, y2 - y1);
  // A curve with one control point: halfway, lifted a little. Longer lines get a higher arc.
  const [cx, cy] = [(x1 + x2) / 2, (y1 + y2) / 2 - Math.min(120, length * 0.25)];
  // Stop short of the target, so the arrowhead is not hidden inside the block.
  const back = Math.hypot(x2 - cx, y2 - cy);
  const gap = Math.min(30, back / 2);
  const [ex, ey] = [x2 - ((x2 - cx) / back) * gap, y2 - ((y2 - cy) / back) * gap];

  const on = line.from === selectedId || line.to === selectedId;
  const group = svgPart("g", { class: `line ${line.state}${on ? " on" : ""}` });
  const path = `M${x1} ${y1}Q${cx} ${cy} ${ex} ${ey}`;
  const curve = (t) => [(1 - t) ** 2 * x1 + 2 * t * (1 - t) * cx + t ** 2 * ex, (1 - t) ** 2 * y1 + 2 * t * (1 - t) * cy + t ** 2 * ey];
  group.append(
    svgPart("path", { class: "line-halo", d: path }),
    svgPart("path", { class: "line-path", d: path, "marker-end": "url(#arrow)" }),
    svgPart("text", labelSpot(curve, line.label, taken), line.label),
  );
  svg.append(group);
}

function drawLines(svg, lines, map) {
  const marker = svgPart("marker", { id: "arrow", viewBox: "0 0 10 10", refX: 8, refY: 5, markerWidth: 6, markerHeight: 6, orient: "auto" });
  marker.append(svgPart("path", { d: "M0 0L10 5L0 10Z", class: "arrow-head" }));
  svg.append(marker);
  const found = lines.filter((line) => line.state !== "missing");
  const taken = Object.values(map.places).map(({ item, origin, x, y }) => {
    const [cx, cy] = toScreen(origin, x, y, heightOf(item) + NAME_LIFT + 8);
    return { x: cx, y: cy, half: Math.max(shorten(item.name).length, shortNote(item).length) * 3.8 };
  });
  for (const line of found) drawLine(svg, line, map, taken);
  const missing = lines.filter((line) => line.state === "missing").map((line) => `${line.from} → ${line.to}`);
  $("map-missing").textContent = missing.length ? `Not drawn, because one end was not found: ${missing.join(", ")}` : "";
}