# Operations

## Services

Rails and Sidekiq run on the machine; what they depend on runs in Docker.

| Service | Start it with | Port |
|---|---|---|
| PostgreSQL 15 | `docker compose up -d` | 5433 |
| Redis 7 | `docker compose up -d` | 6379 |
| Elasticsearch 9 (optional) | `docker compose --profile search up -d elasticsearch` | 9200 |
| Rails | `bin/dev` | 3000 |
| Sidekiq | `bundle exec sidekiq` | |

If port 5433 is taken, map another one and set `DATABASE_PORT`. `make help` lists shortcuts for everyday tasks.

## Environment variables

Development needs none of them. `.env.example` and `application.yml.example` are out of date: don't copy their database settings.

| Variable | Default | Meaning |
|---|---|---|
| `DATABASE_HOST`, `DATABASE_PORT` | `127.0.0.1`, `5433` | |
| `DATABASE_NAME`, `DATABASE_USERNAME`, `DATABASE_PASSWORD` | `store_api_production`, `store_api`, none | Production only |
| `REDIS_URL` | `redis://localhost:6379/0` | Cache, Sidekiq, revoked tokens |
| `JWT_SECRET_KEY` | `secret_key_base` | Signs the tokens |
| `REQUIRE_EMAIL_VERIFICATION` | `false` | `true` refuses sign-in until the email is verified |
| `SEARCH_BACKEND`, `ELASTICSEARCH_URL` | `sql`, none | `elasticsearch` turns on Elasticsearch |
| `STRIPE_WEBHOOK_SECRET`, `PAYPAL_WEBHOOK_SECRET` | none | Without its secret, a gateway's webhooks answer 503 |
| `SENTRY_DSN`, `APP_VERSION` | none | Error tracking, in production and staging |
| `BLOCKED_IPS` | none | Comma-separated addresses to refuse |
| `SEED_DEMO_DATA` | none | `true` lets the demo seed run in production. **It deletes all existing data** and creates an admin with a known password |

## Production

```bash
docker compose -f docker-compose.prod.yml up -d
```

It starts PostgreSQL, Redis and the web server, and migrates the database on start. It is not ready for real traffic:

- The [Dockerfile](../Dockerfile) builds a development image that runs as root.
- There is no Sidekiq worker, so jobs and emails are queued and never run.
- No SMTP server is configured.

## Health checks

- `/health/all` checks the database, Redis and Sidekiq, and fails when one is down. Use it for readiness.
- `/api/v1/health` answers 200 even when the database is unreachable. It only shows that Rails is up.

## Logs and errors

- Logs are JSON, one line per request, with `request_id` and `user_id` ([lograge.rb](../config/initializers/lograge.rb)). Clients get the id in the `X-Request-ID` header.
- Sentry receives errors. [SentryScrubber](../lib/sentry_scrubber.rb) masks everything named in Rails' `filter_parameters`, at any depth.
- There are no metrics or traces yet.

## Rate limits

Defined in [rack_attack.rb](../config/initializers/rack_attack.rb), and off in tests. Beyond a limit the response is 429.

| Requests | Limit |
|---|---|
| All, per IP | 60 per minute |
| Sign-in, per IP and per email | 5 per 20 seconds |
| Sign-up, per IP | 3 per hour |
| Password reset, per IP | 5 per hour |

## Search

Search uses SQL by default. With `SEARCH_BACKEND=elasticsearch` it tolerates typos and ranks by name, then brand, then category.

- Build the index, or rebuild it without downtime: `bin/rails searchkick:reindex CLASS=Product`
- The index follows product, brand and category changes through background jobs.
- When Elasticsearch fails or takes longer than 2 seconds, the search falls back to SQL and logs `[search] Elasticsearch unavailable`.

## Background jobs

Sidekiq runs them; [schedule.yml](../config/schedule.yml) holds the cron schedule.

| Job | When |
|---|---|
| `JwtCleanupJob` | 02:00 daily |
| `IdempotencyKeyCleanupJob` | 03:00 daily |
| `StockAlertNotificationJob` | When a stock alert is raised |

Emails and search reindexing are jobs too.

## CI

[ci.yml](../.github/workflows/ci.yml) runs on every PR and every push to `main`: the specs, RuboCop, the security checks, then a build of the Docker image. `bin/ci` runs the same checks locally, except the image build.

**When `security` fails on every PR at once,** the cause is outside the PR: a gem got a new advisory, or a new Brakeman version came out (`bin/brakeman` insists on the latest). Update the gem in its own PR.
