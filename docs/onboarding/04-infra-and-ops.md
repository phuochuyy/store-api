# 04 · Infrastructure and operations

> Updated as of commit: `b47d3cc`

## Local environment

| Component | Version | How to run | Port |
|---|---|---|---|
| Ruby | 3.4.13 ([.ruby-version](../../.ruby-version)), Bundler 2.7.1 | Installed on the machine with mise/rbenv (`mise install`). Before #46 it was 3.4.5, affected by [KI-021](../known-issues.md#ki-021) | — |
| PostgreSQL | 15 | `docker compose up -d` (service `db`) | 5433 |
| Redis | 7 | `docker compose up -d` (service `redis`) | 6379 |
| Elasticsearch | 9.5.5, optional | `docker compose --profile search up -d elasticsearch` | 9200 |

Rails runs **on the machine**; only the supporting services run in containers:
```bash
bin/rails db:prepare
bin/rails server
bundle exec sidekiq
```

## Important environment variables

| Variable | Default | Meaning |
|---|---|---|
| `DATABASE_HOST` / `DATABASE_PORT` | `127.0.0.1` / 5433 | |
| `REDIS_URL` | `redis://localhost:6379/0` | Cache, Sidekiq, JWT cache |
| `JWT_SECRET_KEY` | falls back to `secret_key_base` | JWT signing key |
| `SEARCH_BACKEND` | `sql` | Set to `elasticsearch` to enable searchkick callbacks and search with ES |
| `ELASTICSEARCH_URL` | — | |
| `COVERAGE` | — | Set to `true` to enable SimpleCov (CI enables it) |
| `SENTRY_DSN`, `APP_VERSION` | — | Only take effect in production and staging |
| `STRIPE_WEBHOOK_SECRET`, `PAYPAL_WEBHOOK_SECRET` | — | Webhook signing secrets; without one, that gateway's webhooks return 503 |

- **Figaro** is installed but barely used. There is no need to create `config/application.yml`.
- `.env.example` and `application.yml.example` have database values that **don't match** `database.yml`. Don't copy them as they are.

## CI (GitHub Actions)

[.github/workflows/ci.yml](../../.github/workflows/ci.yml) runs on every PR and every push to `main`.

| Job | What it does |
|---|---|
| `test` | Starts PostgreSQL 15, Redis 7 and ES 9.5.5. Steps: `db:schema:load` → `rspec` with `COVERAGE=true` → upload the coverage artifact |
| `lint` | `bin/rubocop -f github`, then `bin/check-gitignore` (fails if `.gitignore` hides new files in `spec/`) |
| `security` | `brakeman --exit-on-warn` and `bundler-audit check --update`. `bin/brakeman` has `--ensure-latest`, so **this job turns red as soon as a new Brakeman version ships**, until the version is bumped ([KI-021](../known-issues.md#ki-021)) |
| `docker` | Runs after the three jobs above. Builds the image (buildx, GHA cache), then smoke-tests it with `bin/rails --version`. Doesn't push the image |

- Dependabot updates gems and GitHub Actions daily.
- **Running what CI runs, locally:** `bin/ci` (uses `ActiveSupport::ContinuousIntegration`, configured in [config/ci.rb](../../config/ci.rb)).

## Containers
- **The [Dockerfile](../../Dockerfile)** is a **development** image:
  - A single stage on `ruby:3.4.13-slim`.
  - `RAILS_ENV=development`, runs as root.
  - Only the PostgreSQL client is installed. jemalloc is configured in the entrypoint but not installed.
- **[bin/docker-entrypoint](../../bin/docker-entrypoint)** supports PostgreSQL only: it waits for `psql` to be ready, then runs `db:prepare`.
- **[docker-compose.prod.yml](../../docker-compose.prod.yml)** has `db`, `redis` (with a password) and `web`.
  - No Sidekiq worker and no Elasticsearch.
  - Connects to the database, creates and migrates it, and its healthcheck uses `/health/all` (#66, [KI-013](../known-issues.md#ki-013)). The demo seed doesn't run in production ([KI-035](../known-issues.md#ki-035)).
- **Makefiles:**
  - The [Makefile](../../Makefile) is for everyday tasks. `make docs` regenerates `swagger.json` with `rake swagger:merge` ([KI-019](../known-issues.md#ki-019)).
  - [Makefile.docker](../../Makefile.docker) must be called as `make -f Makefile.docker …`.
- No Kubernetes, Helm, Kamal, Terraform, Ansible or Packer yet.

## Observability

| Area | Current state | File |
|---|---|---|
| Logs | Lograge writes JSON with `time`, `request_id`, `user_id`, `ip`, `user_agent`, skipping health check requests. Production logs to stdout, tagged with `request_id`. The `X-Request-ID` header is exposed through CORS | [lograge.rb](../../config/initializers/lograge.rb) |
| Error tracking | Sentry, `traces_sample_rate` 0.1 in production. By default the SDK doesn't send request bodies. [SentryScrubber](../../lib/sentry_scrubber.rb) masks sensitive data at any depth, following `filter_parameters` (#56, [KI-009](../known-issues.md#ki-009)) | [sentry.rb](../../config/initializers/sentry.rb) |
| Health checks | `/health` (OkComputer: database, redis, sidekiq, app, version) and `/api/v1/health` (hand-written) | [okcomputer.rb](../../config/initializers/okcomputer.rb) |
| Metrics / APM | **None yet** (no StatsD, Prometheus or Datadog) | — |
| Sidekiq UI | Not mounted | — |

## Rate limiting ([rack_attack.rb](../../config/initializers/rack_attack.rb))
- **Limits:**
  - 60 requests/minute per IP (applies to every request).
  - Login: 5 attempts per 20 seconds, per IP and per email.
  - Sign-up: 3 per hour. Password reset: 5 per hour.
  - `/api/` 100 requests/minute. This limit is **never reached**, because the 60/minute limit above blocks first.
- Counters are stored in Redis in production and in memory elsewhere. Rack::Attack is disabled in tests.
- A blocked request gets 429 with a JSON body and `X-RateLimit-*` headers.

## Product search
- **Default:** SQL `ILIKE` through [Search::Like](../../app/services/search/like.rb).
- **With `SEARCH_BACKEND=elasticsearch`:**
  - Uses searchkick ([product.rb](../../app/models/product.rb)). Boosts `name^5`, `brand_name^3`, `category_name^2`, `description`.
  - Tolerates typos.
  - The index is updated asynchronously through Active Job. Renaming a brand or category reindexes its products.
- **Timeouts** ([searchkick.rb](../../config/initializers/searchkick.rb)): 30 seconds for indexing, 2 seconds for searches, and no automatic retry, so a slow index creation is never sent twice ([KI-028](../known-issues.md#ki-028)).
- **When ES fails or takes longer than 2 seconds:** logs `[search] Elasticsearch unavailable`, then falls back to SQL search.
- **Reindexing without downtime:** `bin/rails searchkick:reindex CLASS=Product`.

## API documentation (Swagger)
- **The source is hand-written YAML:** [swagger/v1/swagger.yaml](../../swagger/v1/swagger.yaml), plus `paths/*.yaml` and `components/*.yaml`.
- **The served file:** `bin/rails swagger:merge` (or `make docs`) generates `swagger.json`. The `/api-docs` page ([api_docs_controller.rb](../../app/controllers/api_docs_controller.rb), swagger-ui 5.9.0 loaded from unpkg) displays it.
- **Contract tests:** [spec/swagger_helper.rb](../../spec/swagger_helper.rb) checks responses against `components/schemas.yaml`. `rswag:specs:swaggerize` is not used.
- **Route coverage:** [api_documentation_spec.rb](../../spec/requests/api/v1/api_documentation_spec.rb) fails when a route under `/api/v1` or `/track` is missing from `swagger.json` or documented with the wrong HTTP method ([KI-015](../known-issues.md#ki-015)).

## Background jobs (Sidekiq)
- Active Job uses the Sidekiq adapter in every environment.
- The cron schedule lives in [config/schedule.yml](../../config/schedule.yml), loaded by sidekiq-cron.
- Jobs: `JwtCleanupJob` (02:00 daily), `IdempotencyKeyCleanupJob` (03:00 daily), `StockAlertNotificationJob` (enqueued when an alert is raised), searchkick's reindex job, and Action Mailer's delivery jobs (`deliver_later`).
