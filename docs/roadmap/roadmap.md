# Roadmap (run entirely on a local machine)

> Updated as of commit: `2ba3302` · Gaps analysed in [target-stack-gap.md](target-stack-gap.md) · Bug list in [known-issues.md](../known-issues.md)

**Principles**
- Work through the phases in order. Each phase is many small PRs on their own branches, and every PR must pass `bin/ci`.
- After fixing a bug, update its `KI-xxx` status, and only ever raise the coverage threshold, never lower it.
- Phases 0 and 1 are the foundation. Don't build microservices or K8s while the monolith still has authorization bugs.

**Cloud cost of every phase: zero.**

```mermaid
flowchart LR
  P0[0 · Bug fixes] --> P1[1 · Unification]
  P1 --> PE[E · Ecommerce features]
  PE --> P2[2 · PostgreSQL]
  P1 --> P3[3 · Observability]
  P2 --> P4[4 · Microservices]
  P3 --> P4
  P4 --> P5[5 · DynamoDB]
  P1 --> P6[6 · Container & IaC]
  P6 --> P7[7 · Writing]
  P4 --> P7
```

---

## Phase 0 · Critical bug fixes
**Goal:** no authorization holes left, and the flow from ordering to delivery works end to end.

| # | Work | KI | Done when | Status |
|---|---|---|---|---|
| 0.1 | Remove the spec whitelist from `.gitignore` | [KI-020](../known-issues.md#ki-020) | `git check-ignore spec/models/x_spec.rb` prints nothing | ✅ #47 |
| 0.2 | Fix `authorize!`: stop the action, accept a class | [KI-003](../known-issues.md#ki-003) | Concern spec: the action doesn't run on a 403 | ✅ #48 |
| 0.3 | Variants and addresses inherit the right base controller | [KI-002](../known-issues.md#ki-002) | Request specs for 200/401/403. A spec checks every v1 controller inherits `Api::V1::BaseController` | ✅ #49 |
| 0.4 | Returns: only admins may approve/reject/complete | [KI-001](../known-issues.md#ki-001) | Request spec: a customer gets 403 and the database is unchanged | ✅ #50 |
| 0.x | (unplanned) Ruby 3.4.5 → 3.4.13 and Brakeman 8.1.1, to turn the `security` job green again | [KI-021](../known-issues.md#ki-021) | Brakeman reports 0 warnings, the Docker image builds | ✅ #46 |
| 0.5 | Ownership checks on payments#show and order items | [KI-004](../known-issues.md#ki-004), [KI-005](../known-issues.md#ki-005) | Accessing someone else's resource returns 404 | ✅ #52 |
| 0.6 | Split `payment_status` from the fulfilment status, or allow `paid → confirmed`; remove `status` from admin params in favour of dedicated actions | [KI-007](../known-issues.md#ki-007), [KI-008](../known-issues.md#ki-008) | Flow spec pending → paid → confirmed → shipped → delivered | ✅ #53 |
| 0.7 | The blacklist stores `token_digest` or `jti` | [KI-006](../known-issues.md#ki-006) | The logout spec passes on **MySQL** with real tokens | ✅ #55 |
| 0.8 | Fix Sentry's `before_send` | [KI-009](../known-issues.md#ki-009) | Unit test: the lambda filters `password` and `token` | ✅ #56 |
| 0.9 | Count discount uses atomically and stop at the limit | [KI-010](../known-issues.md#ki-010) | Concurrency spec: N threads in parallel, `used_count` ≤ the limit | ✅ #58 |
| 0.10 | `cash_on_delivery` / `bank_transfer` payments: create a `pending` payment and let an admin confirm the money arrived; drop `wallet` and the `square` branch, or finish them | [KI-025](../known-issues.md#ki-025) | COD flow spec: order → deliver → admin confirms → `paid`. Every `gateway_type` in the enum has a payment spec | ✅ #60 |
| 0.11 | Promotions: fix `apply` (missing `set_promotion`), check the order owner in `apply` and `applicable`; allow discount codes only while the order is `pending` and unpaid | [KI-030](../known-issues.md#ki-030), [KI-032](../known-issues.md#ki-032) | Request spec: owner 200, stranger 404, delivered order 422 | ✅ #62 |

**Skills shown:** finding and fixing security bugs, testing concurrency, designing state machines.

**Achieved (phase 0 finished on 2026-11-26):**
- **No Critical or High issue is open.** 17 issues fixed through 12 code PRs (#46–#62).
- **The purchase flow works end to end through the API:** order → payment → delivery, paid before or after delivery, with every payment method.
- **On MySQL:** logout and refresh-token rotation worked (the project has since moved to PostgreSQL only).
- **The usage counters** for discount codes and promotions are atomic, with concurrency specs.
- **Every fix** comes with a spec that fails on the old code.
- **Line coverage** rose from 37% to 49% (same measurement). Measured as CI does, with eager loading, it is 59.5%.

**Left before phase 1:**
- ~~Raise the coverage threshold~~: raised to 58% of lines and 32% of branches in #64, when local runs started measuring like CI. After the Medium fixes it went up again to 60% and 34%.
- ~~Fix the open Medium issues~~: KI-011, KI-012, KI-013, KI-024 and KI-031 were fixed in #66–#70. No Medium issue is open.

## Phase 1 · Unification and clean-up
**Goal:** one way to do each thing, and Swagger as a source of truth checked by CI.

- **Authorization:** only policies through `before_action`. Remove `ensure_admin!` and the scattered `admin_only!` calls. Use the idle `DiscountPolicy`, `PromotionPolicy` and `CategoryPolicy` ([KI-018](../known-issues.md#ki-018)). *Done: every controller authorizes through a policy (`authorize!`, `admin_actions`, `policy_scope`); `ensure_admin!` and `admin_only!` are gone.*
- **Pagination:** only `Common::Pagination`, capped at 100 records per page, the same meta shape on every list endpoint. *Done.*
- **Dead code:** remove what [KI-017](../known-issues.md#ki-017) lists, fix `make docs` ([KI-019](../known-issues.md#ki-019)). *Done: `Payments::PaymentProcessorService` and the `payment_histories` table are gone. `make docs` works.*
- **Contract tests:** rswag for every endpoint. A CI check comparing routes with Swagger paths and YAML with JSON ([KI-015](../known-issues.md#ki-015)). *Done: the route check (`api_documentation_spec.rb`), and contract specs that validate responses against the component schemas for every controller.*
- **Remove N+1 queries** in serializers (for example `products.count` in Brand). Use the `bullet` gem in tests. *Done: Bullet fails any spec that triggers an N+1 query or an unused eager load, and [list_queries_spec.rb](../../spec/requests/list_queries_spec.rb) calls every list endpoint with several related records.*
- **Done when:**
  - ~~Line coverage ≥ 70%, measured as CI does~~: 81% of lines and 59.2% of branches on 2026-12-12; the floor is now 80% and 58%. The old target was 60%, set while local runs measured without eager loading (49% at the time).
  - ~~No controller lacks request specs~~: every controller under `app/controllers/api/v1` has one.
  - ~~CI fails when Swagger drifts from the routes~~: `api_documentation_spec.rb`.
- **Found on the way:** writing the specs turned up [KI-037](../known-issues.md#ki-037) to [KI-044](../known-issues.md#ki-044); all are fixed except [KI-040](../known-issues.md#ki-040) (coupon codes), which belongs to the checkout of phase E2.

**Skills shown:** consistent API design, API documentation, safe refactoring under test.

## Phase E · Ecommerce features (minimal real shop)
**Goal:** a customer can pick a variant, check out from the cart, pay for real through Stripe or PayPal sandboxes, receive emails, get the goods, download an invoice, and return items for a refund. Admins see each order's full history. The gaps come from the [ecommerce domain tree](../onboarding/06-ecommerce-domain-tree.md).

**Decisions:** international market (USD, Stripe test mode, PayPal sandbox, zone-based shipping as today); minimal-shop scope; starts after phase 1 and before phase 2.

| # | Work | Done when |
|---|---|---|
| E1 | **Cart variants:** unique index on `(cart_id, product_id, product_variant_id)` with `nulls_not_distinct`; `Cart#add_product` and `CartService` take a variant and check its stock | Two sizes of one shirt fit in one cart; exceeding a variant's stock returns 422. *Done.* |
| E2 | **Checkout from the cart:** `POST /checkout/preview` (quote, no writes) and `POST /checkout` with a required `Idempotency-Key` header (moved here from phase 2). One transaction: current prices, items and stock through `OrderCreationService`, an address snapshot in `orders.shipping_address_snapshot` (jsonb), shipping and tax through the existing calculators, the discount code, `orders.currency`, cart marked `completed`. `POST /orders` and order items become admin-only | Total = subtotal − discount + shipping + tax; the same `Idempotency-Key` returns the same order; running out of stock mid-way rolls everything back. *In progress: the preview and the checkout are done; coupon codes ([KI-040](../known-issues.md#ki-040)) and making `POST /orders` admin-only remain.* |
| E3 | **Real payments:** `stripe` and `paypal-server-sdk` gems behind a gateway adapter (`Stripe`, `Paypal`, `Fake` for tests). Online payments become asynchronous: `processing` until the webhook completes them; webhooks verified with the gateways' own SDKs. A `refunds` table for repeated partial refunds. Drop the simulated `wallet` gateway. `ExpireUnpaidOrdersJob` cancels online orders still unpaid after 30 minutes | A Stripe CLI test card marks an order `paid`; two partial refunds work; an abandoned order cancels itself and restocks |
| E4 | **Transactional email:** one `Orders::Notifier` for in-app notifications and email; `OrderMailer` (placed, paid, shipped, delivered, cancelled, refunded) and `ReturnMailer`; SMTP through ENV in production; `AbandonedCartJob` | Specs check `ActionMailer::Base.deliveries` at every step; a mail failure never fails an order |
| E5 | **Invoices and order history:** `order_events` written in the same transaction as every order and payment change, plus admin notes; `GET /orders/:id/events`. `invoices` numbered from a PostgreSQL sequence, issued when the order is paid, PDF through `prawn`, credit notes for refunds. | A full order lifecycle has every event in order; invoice numbers never collide under concurrency |
| E6 | **Catalog:** product status `draft / active / archived` (customers and the search index see only `active`); slugs and SEO fields; category tree with `parent_id` (max depth 3); `dependent: :restrict_with_error` on brands and categories | No public endpoint exposes a draft product; deleting a category that still has products returns 422 |

**Order:** E1 → E2 → E3, then E4, E5 and E6 in any order. About 14–18 PRs, each with request specs and Swagger.

**Out of scope:** OAuth/2FA, loyalty and gift cards, several warehouses, CMS, staff roles, CSV export, carrier integration, split shipments, back-in-stock notifications, search facets (already in phase 2).

## Phase 2 · PostgreSQL data
- **Review every `string` column** holding tokens, URLs and codes. Normalize the collation of the `code` columns ([03-data-model](../onboarding/03-data-model.md#conventions-for-writing-migrations)).
- **Idempotency keys for `POST /payments` and order creation:** moved to phase E (E2).
- **Simulated read replica:** Rails multiple databases (`reading`/`writing`) on a PostgreSQL primary and a replica in Compose.
- **Elasticsearch:** facets (brand, category, price range), autocomplete, and a dashboard comparing ES and SQL latency.
- **Done when:** CI is green on PostgreSQL, and a "running with a replica" document exists.

## Phase 3 · Observability (the Datadog/Bugsnag equivalent)
- **Logs:** keep lograge, add `trace_id`, ship to Loki.
- **Metrics:** `yabeda-rails`, `yabeda-sidekiq`, `yabeda-puma` → Prometheus → Grafana. Measure latency per route, queue length, error rate.
- **Tracing:** `opentelemetry-instrumentation-all` → Jaeger or Tempo.
- **Error tracking:** self-hosted GlitchTip. No code change needed, since it is compatible with the Sentry SDK.
- **Load tests:** k6 for product search and order creation. Set SLOs, for example p95 < 300 ms.
- Everything lives in a separate `docker-compose.observability.yml`.
- **Done when:** from one failed request, its logs, trace and error can be found through `request_id` alone, and a "from logs to root cause" post is written.

## Phase 4 · Towards microservices
**Order matters:** split modules inside the monolith first, then split out services.

1. **Modular monolith:** use `packwerk` to split packages along the domains in [02-domain-map](../onboarding/02-domain-map.md). Enable dependency checks in CI.
2. **Domain events:**
   - Replace the `Payment → Order` callback and the direct `Notification.create!` calls with events, for example `OrderConfirmed`, `PaymentCompleted`.
   - Write events to an `outbox_events` table **in the same transaction** as the business data, then publish them with a relay job.
3. **Split out the Notification service** first, since it has the least coupling:
   - Write it as a small Rails API, or in another language such as Go or Node to show polyglot work.
   - The service has its own database and receives events through RabbitMQ.
4. **Search service:** read-only, synced from `ProductChanged` events.
5. **Order and Inventory:** only an ADR for a saga or a stock reservation approach, no implementation yet.
- **Done when:**
  - Ordering still succeeds with the Notification service turned off.
  - Turned back on, it processes the queued events.

**Skills shown:** refactoring towards microservices, architecture design, reasoned middleware choices ([target-stack-gap](target-stack-gap.md#middleware-choices-to-argue-for-in-an-interview)).

## Phase 5 · DynamoDB
- **Move the JWT blacklist to DynamoDB Local**, with `aws-sdk-dynamodb` pointed at a local endpoint.
  - The partition key is `jti`; a TTL attribute removes expired items.
  - `JwtCleanupJob` can go.
- Write an adapter behind an interface, to switch between the Redis/database backend and DynamoDB with an environment variable.
- **Done when:** both backends work, a benchmark compares them, and CI runs DynamoDB Local as a service container.

## Phase 6 · Containers and IaC
| Work | Tool | Done when |
|---|---|---|
| Production Dockerfile: multi-stage, non-root, jemalloc, bootsnap precompile | Docker | Image < 300 MB, runs with `RAILS_ENV=production` |
| Add a Sidekiq worker to the production Compose. The database connection was fixed in #66 ([KI-013](../known-issues.md#ki-013)) | Compose | `docker compose -f docker-compose.prod.yml up` brings both `web` and `worker` up healthy |
| CD: push the image to GHCR on merge to main | GitHub Actions | Images are tagged with the SHA |
| Helm chart with web, worker, a migration Job, HPA | kind + Helm | `helm install` on kind, rolling updates work |
| Terraform creating S3 (Active Storage), DynamoDB, SQS on LocalStack | Terraform + LocalStack | `terraform apply` is idempotent, with separate modules |
| Packer building the image from the same steps as the Dockerfile | Packer (docker builder) | The image behaves like the Docker build |
| Ansible provisioning a VM (Docker, users, firewall) and deploying Compose | Ansible + Multipass | A second playbook run changes nothing |

**Note:** once there is a cloud, only Terraform's provider and endpoints change. The code and charts stay the same.

## Phase 7 · Sharing outside
Each phase should end with a short post:
- Phase 0: *"5 authorization bugs I found reading a Rails API"*
- Phase 4: *"A transactional outbox in Rails, without Kafka"*

Reusable parts can become small OSS gems, for example the outbox relay or the Swagger-versus-routes drift check.
