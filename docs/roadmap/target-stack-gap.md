# The current state compared with the target stack

> Updated as of commit: `2ba3302`

The **target stack** is the technology set of the Rails backend role this project is aiming at:
- **Infrastructure:** AWS/GCP, PostgreSQL, Elasticsearch, DynamoDB
- **CI/CD:** CircleCI, CodeBuild, GitHub Actions
- **IaC and configuration:** Terraform, Packer, Ansible
- **Monitoring:** Datadog, Bugsnag
- **Other:** Swagger, Docker/Kubernetes, and experience refactoring a monolith into microservices

**Current constraint:** no cloud yet. Everything must run on a local machine at zero cost and leave evidence: code, green CI, documentation.

## Comparison

| Target area | Current state | Gap | Local substitute |
|---|---|---|---|
| **Rails design and delivery** | Rails 8.1, clearly separated layers | Phase 0 is done (#46–#62): authorization bugs, IDOR, the order state machine, logout on MySQL, payment gateways and promotions. No Critical or High issue is open | — |
| **API design and docs (Swagger)** | Hand-written OpenAPI; YAML and JSON in sync; a spec checks every route is documented | Most endpoints have no response-schema contract test yet ([KI-015](../known-issues.md#ki-015)) | rswag, CI drift checks |
| **PostgreSQL** | Development, test and production use PostgreSQL | No read replica yet | PostgreSQL 15 in Compose |
| **Elasticsearch** | searchkick, with a SQL fallback, reindexing through an alias | Only for Product. No Vietnamese analyzer and no facets | ES 9.5 in Compose |
| **DynamoDB** | None | Everything | DynamoDB Local or LocalStack |
| **Microservices** | A single-database monolith, coupled through callbacks and transactions | No module boundaries, no domain events | packwerk, outbox, a message broker in Compose |
| **Docker** | Development Dockerfile, Compose for development and production | No production image (multi-stage, non-root) and no Sidekiq worker. The production Compose works since #66 ([KI-013](../known-issues.md#ki-013)) | Docker |
| **Kubernetes** | None | Everything | kind or minikube, Helm |
| **CI/CD** | GitHub Actions: PostgreSQL tests, lint, security, image build | No CD step, no image push | GitHub Actions and GHCR (free for public repositories). CircleCI has a free plan for comparison |
| **Terraform** | None | Everything | Terraform with the AWS provider pointed at LocalStack |
| **Packer** | None | Everything | Packer with the `docker` builder |
| **Ansible** | None | Everything | Ansible provisioning Multipass or Vagrant VMs |
| **Datadog (APM, metrics, logs)** | JSON logs (lograge) with request_id | No metrics or tracing | OpenTelemetry → Jaeger/Tempo, Prometheus + Grafana (yabeda). Datadog has a trial for a demo |
| **Bugsnag (error tracking)** | Sentry SDK, scrubbing PII at any depth (#56, [KI-009](../known-issues.md#ki-009)) | No environment to try it in | Self-hosted GlitchTip, compatible with the Sentry SDK |
| **Finding problems from logs** | request_id and user_id in logs | No central log store | Loki + Grafana |
| **Measuring to improve quality** | Coverage 61.4% of lines; ratchet at 60% of lines and 34% of branches | No SLOs, no latency measurement | k6 load tests + a dashboard |
| **OSS and public writing** | — | — | Blog posts written from the roadmap phases |

## Middleware choices (to argue for in an interview)
- **Message broker for domain events:**
  - Start with a **transactional outbox + Sidekiq**, since the project already has Redis and Sidekiq.
  - Move to **RabbitMQ** or **Redis Streams** when several consumers or event replay are needed.
  - Consider Kafka only for high throughput. At this scale Kafka is overkill.
- **What DynamoDB is for:** data accessed by key, with a TTL, needing no JOINs.
  - The best candidate is the **JWT blacklist**: TTL removes expired rows, so `JwtCleanupJob` can go. The table already stores `token_digest` (#55), which gives a partition key.
  - The second candidate is the **notification feed**: looked up by `user_id` and `created_at`.
  - **Don't** move Order or Payment to DynamoDB: those domains need relational transactions.
