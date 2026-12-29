# Live map

One page that shows the whole lab, from the first idea to what runs today. Start here.

## Files

| File | What it is |
|---|---|
| [design.md](design.md) | The plan for the whole map: areas, block states, colors, permissions |
| [build-1-overview-api.md](build-1-overview-api.md) | Step-by-step guide for part 1 |
| [build-2-phone-page.md](build-2-phone-page.md) | Step-by-step guide for part 2 |

Kept elsewhere on purpose: code in `lab-api/`, manifests in `k8s/map/`, decisions in `docs/adr/`, and the task list in [OVERFLOW.md](../../OVERFLOW.md) (J8 to J12).

## Progress

| Part | Item | Status | Guide |
|---|---|---|---|
| 1. Overview API | J8 | Live since 2026-12-27 | [build-1-overview-api.md](build-1-overview-api.md) |
| 2. List page | J9 | Planned | [build-2-phone-page.md](build-2-phone-page.md) |
| 3. Isometric map | J10 | Not started | |
| 4. Azure discovery | J11 | Waits on I4 | |
| 5. Alert replay | J12 | Waits on Week 8 | |

## History

One line for each decision, release or improvement. Newest last.

| Date | What changed | Why |
|---|---|---|
| 2026-12-23 | Idea and design note written, Midnight colors picked | Saw an isometric dashboard in a homelab group |
| 2026-12-27 | Part 1 guide written. The API asks the sandbox app directly, hides replica counts there, and does not read pods | Three faults leave every pod Ready, and counts or pod reasons would give answers away |
| 2026-12-27 | Sources checked: Prometheus has a temperature for all three nodes, and the three Kuma pages are published | Step 1 of part 1 |
| 2026-12-27 | Part 1 live (lab-api 0.1.6, PR #54) | With Prometheus stopped it still answered and marked the readings unknown. A cordoned node showed as maintenance, and a sandbox fault showed only a symptom |
| 2026-12-27 | Part 2 planned: plain HTML, CSS and JavaScript files | No build step, and the map in part 3 can reuse them |

## Ideas for later

- Show a maintenance window on the map, with who started it and when it ends (OVERFLOW J13).
- Show node update progress during a rolling update (OVERFLOW B18).
