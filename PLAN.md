# PLAN

See [completed history](docs/PLAN_LOG.md), [project intent](INTENT.md), and [terminology](TERMINOLOGY.md).

## Argument boundaries and component traversal

- [x] Preserve child command flags; parse only leading glob options and reject misplaced direct-mode flags with a correction hint. (owner: glob, context: docs/plan_context/options-and-components.md, id: 01a256f2a3a07313bfc650831909791f, done: 2026-12-08T13:47:41.210233598-05:00)
- [x] Look up literal components after wildcards without listing their parents; enforce result parity and directory work bounds. (owner: glob, context: docs/plan_context/options-and-components.md, id: 01a256f2a3c47bf9aa11f8886fead205, done: 2026-12-08T13:47:41.282354906-05:00)
