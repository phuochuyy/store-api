# Store API documentation

> Updated as of commit: `2ba3302` · Date: 2026-11-25

Internal documentation for understanding the project and where it is heading. How to install and run the project is in the [root README](../README.md).

## Reading order

| # | Document | Read it when |
|---|---|---|
| 1 | [onboarding/01-architecture.md](onboarding/01-architecture.md) | On day one: layers, request lifecycle, code conventions, checklist for adding a feature |
| 2 | [onboarding/02-domain-map.md](onboarding/02-domain-map.md) | Before changing business logic: domains, state machines, coupling |
| 2b | [onboarding/06-ecommerce-domain-tree.md](onboarding/06-ecommerce-domain-tree.md) | To see what the project has, and lacks, compared with a standard ecommerce shop |
| 3 | [onboarding/03-data-model.md](onboarding/03-data-model.md) | Before writing a migration: ER diagram, constraints, PostgreSQL |
| 4 | [onboarding/04-infra-and-ops.md](onboarding/04-infra-and-ops.md) | When running services, CI, logs, search, Swagger |
| 5 | [onboarding/05-testing.md](onboarding/05-testing.md) | Before writing tests: contract spec pattern, areas without tests |
| 6 | [known-issues.md](known-issues.md) | Before picking up work: verified bugs, `KI-xxx` IDs |
| 7 | [roadmap/target-stack-gap.md](roadmap/target-stack-gap.md) | Comparing the current state with the target stack |
| 8 | [roadmap/roadmap.md](roadmap/roadmap.md) | The phased plan, run entirely on a local machine |

## Quick summary
- **Project:** Rails 8.1 API-only, a single-database monolith (PostgreSQL). Uses Redis, Sidekiq, JWT, and Elasticsearch (optional).
- **Layers:** controller → validator → policy → service → serializer. Responses always use the `{ success, data, message }` envelope.
- **Current health:**
  - About 1,200 tests pass on PostgreSQL. Coverage is 82% of lines and 62% of branches (measured as CI measures it); the ratchet threshold is 80% and 58%.
  - **48 issues recorded, 47 fixed and 1 no longer applies.** None is open; see [known-issues.md](known-issues.md).
- **Direction:** fix bugs → unify the code → ecommerce features (phase E) → PostgreSQL data → observability → modular monolith → first microservice (Notification) → DynamoDB → K8s and IaC on a local machine.

## Conventions that keep the docs from going stale
1. **Each piece of knowledge lives in one place.**
   - Bugs are described only in `known-issues.md`. Other documents point to the `KI-xxx` ID.
   - Domain details live only in `02-domain-map.md`.
2. **Point to files, don't paste code.** Use relative links, with line numbers when needed. Line numbers drift over time; method names are more stable.
3. **Write down only what the code cannot tell you directly:** reasons, risks, coupling, bugs, decisions. For specific columns or methods, read `schema.rb` or the code.
4. **The `Updated as of commit` line at the top of each file:** update the hash when you change the content. To see how much the code has changed since then:
   ```bash
   git diff --stat <hash>..HEAD -- app config db
   ```
5. **Once a bug is fixed, update its `KI-xxx` row** to `fixed (#PR)`. Don't delete rows, so the history is kept.
6. Major architecture decisions (from phase 4 on) are recorded as ADRs in `docs/adr/NNNN-title.md`.
