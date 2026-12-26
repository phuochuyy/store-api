# Roadmap

The goal is a small but real shop: a customer picks a variant, checks out, pays, gets emails and an invoice, and can return items for a refund. After that, the project grows towards the stack of a larger system: observability, services, Kubernetes, infrastructure as code. Everything runs on a local machine at no cost.

| Phase | Status |
|---|---|
| 0 · Critical bug fixes | Done |
| 1 · One way to do each thing; Swagger checked by CI | Done |
| **E · Ecommerce features** | **In progress** |
| 2 · PostgreSQL and search | |
| 3 · Observability | |
| 4 · Towards services | |
| 5 · DynamoDB | |
| 6 · Containers and infrastructure as code | |

Phases 2, 3 and 6 are independent. Phase 4 needs phase 3, and phase 5 needs phase 4.

## Phase E · Ecommerce features

**Decided:** an international shop. Prices in USD, Stripe in test mode, the PayPal sandbox, shipping by zone.

| # | Work | Done when |
|---|---|---|
| E1 | Variants in the cart | Done |
| E2 | Checkout from the cart | Done |
| **E3** | **Real payments** | See below |
| E4 | Order emails: placed, paid, shipped, delivered, cancelled, refunded, and for returns. One notifier sends both the email and the in-app notification. Reminders for abandoned carts. SMTP in production | Specs check the emails at every step, and a mail failure never fails an order |
| E5 | Order history: an `order_events` row in the same transaction as every order and payment change, plus notes by admins. Invoices as PDF, numbered from a database sequence; credit notes for refunds | A full order has every event in order, and invoice numbers never collide |
| E6 | Catalog: draft, active and archived products; slugs and SEO fields; a category tree up to 3 levels. A brand or category with products cannot be deleted | No public endpoint shows a draft |

E4, E5 and E6 come after E3, in any order.

### E3 · Real payments

1. **Refund ledger and gateway adapters.** Done.
2. **Stripe.** Done, except for a run against Stripe itself: a [test card](operations.md#stripe-in-test-mode) marks an order paid.
3. **PayPal.** Done, except for a run against the [sandbox](operations.md#paypal-in-the-sandbox).
4. **Expiry.** A job cancels orders whose online payment is still missing after 30 minutes, and restocks them. It asks the gateway first, because the money may have arrived without its webhook. The simulated `wallet` gateway goes away.

## Phase 2 · PostgreSQL and search

- A read replica in Compose, with Rails sending reads to it.
- Search facets (brand, category, price range) and autocomplete.

## Phase 3 · Observability

- Logs in Loki, metrics in Prometheus and Grafana, traces with OpenTelemetry, errors in GlitchTip (it accepts the Sentry SDK).
- Load tests with k6, and service level objectives such as p95 under 300 ms.

*Done when* the logs, trace and error of a failed request can be found from its `request_id` alone.

## Phase 4 · Towards services

1. **Modules first:** packages along the [domains](domains.md), enforced by `packwerk` in CI.
2. **Domain events** instead of callbacks and direct calls. Events are written to an outbox table in the same transaction as the data, and a job publishes them.
3. **Notifications** become the first separate service, because they are the least [coupled](domains.md#coupling). Search comes next.
4. **Orders and stock** stay together. Only the design for splitting them is written down.

*Done when* ordering works with the notification service off, and the service catches up once it is back.

**Message broker:** start with the outbox and Sidekiq, which the project already has. Move to RabbitMQ when several consumers need the same events. Kafka is too much at this scale.

## Phase 5 · DynamoDB

Move the revoked tokens to DynamoDB Local: they are read by key, and a TTL replaces the cleanup job. Orders and payments stay in PostgreSQL, because they need transactions across tables.

## Phase 6 · Containers and infrastructure as code

- A production image (multi-stage, not root), a Sidekiq worker, and images pushed to GHCR from `main`.
- A Helm chart on kind.
- Terraform against LocalStack, a Packer image, and an Ansible playbook for a virtual machine.

## Not planned

Social login and 2FA, staff roles, customer-group prices, several currencies, gift cards and loyalty points, per-customer code limits, several warehouses, back-in-stock notifications, instalments, fraud checks, carrier integration, split shipments, exchanges, support tickets, SMS and push, CSV export, content pages.
