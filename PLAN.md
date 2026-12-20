# PLAN

See [completed history](docs/PLAN_LOG.md), [project intent](INTENT.md), and [terminology](TERMINOLOGY.md).

## Argument boundaries and component traversal

- [x] Preserve child command flags; parse only leading glob options and reject misplaced direct-mode flags with a correction hint. (owner: glob, context: docs/plan_context/options-and-components.md, id: 01a256f2a3a07313bfc650831909791f, done: 2026-12-08T13:47:41.210233598-05:00)
- [x] Look up literal components after wildcards without listing their parents; enforce result parity and directory work bounds. (owner: glob, context: docs/plan_context/options-and-components.md, id: 01a256f2a3c47bf9aa11f8886fead205, done: 2026-12-08T13:47:41.282354906-05:00)

## Interactive guide

- [x] Generate an offline README from the Markdown example, check the WebAssembly matcher against native glob and verify desktop and touch focus behavior in 1d125e3. (owner: glob, impact: 5, exposure: 10, upfront: 5, carrying: 3, id: 01a293e3600071748690c78505be0fa3, done: 2026-12-20T09:38:02.241789562-05:00)


- [x] Move the shared index.html and README.html demo to optimized Elm, verify real browser editing and failures, and link the globlike C API. (owner: glob, impact: 5, exposure: 10, upfront: 5, carrying: 3, id: 01a294e81b077631ae12ccd057513a07, done: 2026-12-20T18:03:49.103548165-05:00)
