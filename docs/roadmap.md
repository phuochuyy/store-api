# Roadmap

The goal is a small but real shop: a customer picks a variant, checks out, pays, gets emails and an invoice, and can return items for a refund. After that, the project grows towards the stack of a larger system: observability, services, Kubernetes, infrastructure as code. Everything runs on a local machine at no cost.

| Phase | Status |
|---|---|
| 0 · Critical bug fixes | Done |
| 1 · One way to do each thing; Swagger checked by CI | Done |
| **E · Ecommerce features** | **In progress** |
| 2 · PostgreSQL and search | Done |
| 3 · Observability | Done |
| **4 · Towards services** | **In progress** |
| 5 · DynamoDB | Done |
| **6 · Containers and infrastructure as code** | **In progress** |

Phases 2, 3 and 6 are independent. Phase 4 needs phase 3, and phase 5 needs phase 4.

## Phase E · Ecommerce features

**Decided:** an international shop. Prices in USD, Stripe in test mode, the PayPal sandbox, shipping by zone.

| # | Work | Done when |
|---|---|---|
| E1 | Variants in the cart | Done |
| E2 | Checkout from the cart | Done |
| E3 | Real payments | Done, except for the runs below |
| E4 | [Order emails](domains.md#who-is-told-what) and cart reminders | Done, except for sending through a real SMTP server |
| E5 | [Order history](domains.md#order-history) and [invoices](domains.md#invoices) | Done |
| E6 | Catalog: [draft, active and archived products](domains.md#products-on-sale), [slugs and SEO fields](domains.md#slugs), a [category tree](domains.md#category-tree); nothing with products or orders can be deleted | Done |
| E7 | [Discount codes](domains.md#discounts) with a limit for each customer | Done |
| E8 | Two-factor sign-in for admins, who can refund money and read customers' data | An admin cannot sign in with the password alone |

### E3 · Real payments

1. **Refund ledger and gateway adapters.** Done.
2. **Stripe.** Done, except for a run against Stripe itself: a [test card](operations.md#stripe-in-test-mode) marks an order paid.
3. **PayPal.** Done, except for a run against the [sandbox](operations.md#paypal-in-the-sandbox).
4. **Expiry.** Done: an order nobody paid within 30 minutes is cancelled and restocked. The simulated `wallet` gateway is gone.

## Phase 2 · PostgreSQL and search

- Done: a [read replica](architecture.md#reading-from-the-replica) in Compose, which serves the catalog, the search and the statistics.
- Done: [facets and suggestions](domains.md#search-and-facets) in the product search.

## Phase 3 · Observability

- Done: [metrics](operations.md#metrics) in Prometheus and Grafana, with alerts.
- Done: [logs](operations.md#logs) in Loki, found by `request_id`, also those of background jobs.
- Done: [traces](operations.md#traces) with OpenTelemetry in Tempo, linked with the logs.
- Done: [errors](operations.md#errors) in GlitchTip, with the same `request_id`.
- Done: [objectives and load tests](operations.md#objectives) with k6.

*Done when* the logs, trace and error of a failed request can be found from its `request_id` alone.

## Phase 4 · Towards services

1. **Modules first.** Done: [packages](architecture.md#packages) along the domains, enforced by `packwerk` in CI.
2. **Domain events.** Done: an [outbox](architecture.md#domain-events), and a job that passes the events on.
3. **Notifications.** Done: the first [separate service](architecture.md#the-notification-service). The old table `notifications` can be dropped once its rows are copied. Search comes next.
4. **Orders and stock** stay together. Done: [the design](stock-service.md) for splitting them, with the reasons to wait.

*Done when* ordering works with the notification service off, and the service catches up once it is back. It does.

**Message broker:** start with the outbox and Sidekiq, which the project already has. Move to RabbitMQ when several consumers need the same events. Kafka is too much at this scale.

## Phase 5 · DynamoDB

The [revoked tokens](architecture.md#authentication) are in DynamoDB: they are read by key, and a TTL replaces the cleanup job. Orders and payments stay in PostgreSQL, because they need transactions across tables.

## Phase 6 · Containers and infrastructure as code

1. **Images.** Done: [one each](operations.md#images) for the store and the notification service, a Sidekiq worker, and a push to GHCR from `main`.
2. **Kubernetes.** Done: [a Helm chart](operations.md#kubernetes), which CI installs on kind.
3. **AWS.** Done: [Terraform](operations.md#aws) makes the DynamoDB table and a bucket for uploaded files. CI checks it with LocalStack.
4. **Virtual machine.** Done: [Ansible](operations.md#virtual-machine) runs the shop on a server with HTTPS, and Packer makes an image for it.
5. **Server in AWS.** Done: Terraform makes [a machine with its network](operations.md#a-server-in-aws) from the same image, as an AMI. Nobody has run it in a real account yet.
6. **Backups.** Done: [every night to S3](operations.md#backups), each tried before it is saved. CI brings a lost shop back from one.

## Not planned

Social login, 2FA for customers, staff roles, customer-group prices, several currencies, gift cards and loyalty points, several warehouses, back-in-stock notifications, instalments, fraud checks, carrier integration, split shipments, exchanges, support tickets, SMS and push, CSV export, content pages.
