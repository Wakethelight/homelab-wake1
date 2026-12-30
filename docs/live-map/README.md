# Live map

One page that shows the whole lab, from the first idea to what runs today. Start here.

## Files

| File | What it is |
|---|---|
| [design.md](design.md) | The plan for the whole map: areas, block states, colors, permissions |
| [build-1-overview-api.md](build-1-overview-api.md) | Step-by-step guide for part 1 |
| [build-2-phone-page.md](build-2-phone-page.md) | Step-by-step guide for part 2 |
| [build-3-isometric-map.md](build-3-isometric-map.md) | Step-by-step guide for part 3 |
| [build-4-map-v2.md](build-4-map-v2.md) | Step-by-step guide for version 2 |
| [build-5-pages.md](build-5-pages.md) | Step-by-step guide for the Jobs, Connections and Azure pages |

Kept elsewhere on purpose: code in `lab-api/`, manifests in `k8s/map/`, decisions in `docs/adr/`, and the task list in [OVERFLOW.md](../../OVERFLOW.md) (J8 to J15). What the map can't find by itself (planned items, outside services, lines) is in `k8s/map/map.yaml`.

## Progress

| Part | Item | Status | Guide |
|---|---|---|---|
| 1. Overview API | J8 | Live since 2026-12-27 | [build-1-overview-api.md](build-1-overview-api.md) |
| 2. List page | J9 | Live since 2026-12-29 | [build-2-phone-page.md](build-2-phone-page.md) |
| 3. Isometric map | J10 | Live since 2026-12-29 | [build-3-isometric-map.md](build-3-isometric-map.md) |
| Version 2 | J14 | Live since 2026-12-30 | [build-4-map-v2.md](build-4-map-v2.md) |
| Jobs, Connections and Azure pages | J15 | Guide ready, next to build | [build-5-pages.md](build-5-pages.md) |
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
| 2026-12-29 | Planned for a computer screen first, two or three columns | I am usually at my main PC |
| 2026-12-29 | 0.1.7 shipped with broken CSS and JS links. Fixed in 0.1.8 with simpler file names (`map_page.*`) and a test that checks the links | The guide hid the file names in comments, and no test looked at the links |
| 2026-12-29 | Part 2 live (lab-api 0.1.8, PR #58) | A drained node showed up, and with the API stopped the page said it lost contact |
| 2026-12-29 | Part 3 live (lab-api 0.1.10, PR #62). Map and list are two views of one page | One request feeds both, so they can't disagree |
| 2026-12-29 | `map.yaml` is a ConfigMap in `k8s/map/`, not part of the image | A new line or planned item needs no release |
| 2026-12-29 | New state "not connected yet" for built Azure items | Nothing asks Azure until part 4, so the map must not say up or off |
| 2026-12-30 | Version 2 live (lab-api 0.1.11, PR #63). Every app sits on the node it runs on, with an info box, a status bar, a Nodes page and a link to Ops | The first map was busy, and did not show which app runs where |
| 2026-12-30 | Pod places come from Prometheus (kube-state-metrics), not from the Kubernetes API | `map-reader` needs no new rights, and the queries leave the sandbox out |
| 2026-12-30 | Forged steel replaces Midnight, with Cold iron as a second scheme | Tired of the purple |

## Ideas for later

- Show a maintenance window on the map, with who started it and when it ends (OVERFLOW J13).
- Show node update progress during a rolling update (OVERFLOW B18).
