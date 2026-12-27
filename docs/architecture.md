# Architecture

Store API is a JSON API (Rails 8.1, API only) for a phone shop. It is a monolith with one PostgreSQL database, and a small [notification service](#the-notification-service) next to it. The code of the monolith is split into [packages](#packages), one for each domain.

```mermaid
flowchart LR
  C[Client] -->|HTTP + Bearer JWT| RA[Rack::Attack<br/>rate limit]
  RA --> CT[Controller]
  CT -->|before_action| AU[Authentication<br/>JWT → current_user]
  AU --> D[(DynamoDB<br/>revoked tokens)]
  CT -->|before_action| AZ[Policy<br/>authorize! / policy_scope]
  CT --> V[Validator]
  CT --> S[Service]
  S --> M[(Models / PostgreSQL)]
  M -.-> R[(Read replica<br/>optional)]
  CT --> SE[Serializer]
  S -.->|perform_later,<br/>events| J[Sidekiq jobs]
  J -.->|HTTP| N[Notification service]
  S -.-> ES[(Elasticsearch<br/>optional)]
```

Every endpoint lives under `/api/v1`, except `/api-docs`, `/health` and the public order tracking at `/track/:tracking_number`.

## Packages

Each [domain](domains.md) is a package in [packs/](../packs/), with an `app/` of its own. The `app/` at the root holds what all of them use, such as the base classes. Class names do not mention the package: `packs/ordering/app/models/order.rb` is `Order`.

An arrow means "may use". The drawing leaves out the shortcuts, such as from `returns` to `ordering`, and that all may use the root:

```mermaid
flowchart TD
  returns --> payments --> invoices --> ordering
  statistics --> ordering
  ordering --> pricing & shipping & tax
  pricing & tax --> catalog
  inventory --> catalog
  catalog & notifications --> accounts
```

- **[Packwerk](https://github.com/Shopify/packwerk) enforces it,** in CI and with `bin/check-packages`. The `package.yml` of a package lists what it may use, without circles.
- **`package_todo.yml` lists the exceptions** from before the packages, mostly associations such as `User.has_many :orders`. Don't add to them. After removing one, run `bin/check-packages` and commit the shorter list; CI fails until you do.
- **When a check fails,** first ask whether the code is in the right package. If it is, let the package that may see the other one make the call, instead of adding a dependency.
- **It only sees constants and associations.** `order.payments` on an object passed from elsewhere goes unnoticed.

## Domain events

A package that wants to know what happened in another one listens for an event, so the other does not have to know it. The table `domain_events` is an outbox:

```mermaid
flowchart LR
  S[Service] -->|same transaction| DB[(Order and<br/>domain_events)]
  DB --> R[RelayDomainEventsJob<br/>after the commit, and every minute]
  R --> D[DeliverDomainEventJob<br/>one for each listener]
  D -->|HTTP| L[Notification service]
```

- **To publish,** call `DomainEvent.publish(name, payload)` in the transaction of the change, or `Orders::Events.publish` for anything about an order. The event exists exactly when the change does, also when Redis is down.
- **To listen,** add a class with a `handle(event)` method to [domain_events.rb](../config/initializers/domain_events.rb). So far there is one, [Notifications::Service](../packs/notifications/app/services/notifications/service.rb).
- **Put all that a listener needs in the payload.** It describes the moment of the event, and the listener may run later, or in another service.
- **A listener that fails is tried again** for about three weeks, without holding up the others. One that raises `DomainEvent::TryLater`, because something is off, is tried again every minute. What it writes to the database is saved once, because it shares a transaction with `domain_event_deliveries`. What it does elsewhere can happen twice.
- **The order is not guaranteed.** An event can arrive before an older one.
- **Events are deleted after 30 days,** because they hold names and addresses.

## The notification service

[services/notifications](../services/notifications/) is a Rails app of its own. It decides [who is told what](domains.md#who-is-told-what), keeps the in-app notifications and sends the emails about orders. The store works without it: events wait, and `/notifications` answers 503.

```mermaid
flowchart LR
  C[Client] --> A["/api/v1/notifications"]
  subgraph Store
    A
    J[DeliverDomainEventJob]
  end
  subgraph Notification service
    U["/users/:id/notifications"]
    E["POST /events"]
    DB[(Its own<br/>PostgreSQL database)]
    Q[Solid Queue]
  end
  J --> E --> DB --> Q --> M[Mail server]
  A --> U --> DB
```

- **It shares nothing but HTTP** with the store: no code, no tables. It knows users only by their id, so the store adds their name and email to the answers.
- **Only the store calls it,** with the token in `NOTIFICATIONS_TOKEN`. The store has already checked who the user is.
- **An event that arrives twice is told once.** The event, the notifications and the queued emails are saved in one transaction, because the queue is in the same database. That is why it uses Solid Queue and not Sidekiq.
- **[The contract](../services/notifications/contract/)** has an example of every event and answer. The specs of both sides compare with it, so a change on one side fails until the example and the other side follow.
- **To add an event:** first the example, a method in the [Announcer](../services/notifications/app/services/announcer.rb) and its words, then publish it in the store. Deploy in that order too.
- **Emails about accounts,** such as a password reset, stay in the store: signing in must not depend on another service.

## Layers

| Layer | Does | Doesn't |
|---|---|---|
| **Controller** | Reads params with `params.expect`, authorizes, calls a service, renders | Hold business logic |
| **Validator** | Checks input: `valid?` and `errors` | Write to the database |
| **Policy** | Says who may do what, and which records a user may reach | |
| **Service** | Runs business logic and transactions; answers `{ success: true, ... }` or `{ success: false, error: }` | Render |
| **Serializer** | Turns a record into a hash | Query: preload what it reads |
| **Model** | Associations, validations, scopes, and rules about its own data | Reach into other domains. Some callbacks still do; see [coupling](domains.md#coupling) |

The brand endpoints are the simplest example of all of them: [controller](../packs/catalog/app/controllers/api/v1/brands_controller.rb), [validator](../packs/catalog/app/validators/brand_validator.rb), [policy](../packs/catalog/app/policies/brand_policy.rb), [service](../packs/catalog/app/services/brands/brand_service.rb), [serializer](../packs/catalog/app/serializers/brand_serializer.rb).

## Responses

```json
{ "success": true,  "data": { }, "message": "Brands retrieved successfully" }
{ "success": false, "message": "Validation failed", "errors": ["Name can't be blank"] }
```

- `render_success` and `render_error` build them.
- Lists go through [`Common::Pagination`](../app/controllers/concerns/common/pagination.rb), which caps `per_page` at 100.
- [ErrorHandling](../app/controllers/concerns/error_handling.rb) turns exceptions into 400, 404, 422 and 500. Rails tries `rescue_from` handlers from the last declared to the first, so the `StandardError` handler must stay first.

## Authorization

Every v1 controller inherits from `Api::V1::BaseController`, which requires a signed-in user. Only the health check is exempt.

`allow_guests only: %i[index show]` opens actions to people who are not signed in, such as the catalog. `current_user` is then nil, also when the token has expired, so write `current_user&.admin?`. [guest_catalog_spec.rb](../spec/requests/api/v1/guest_catalog_spec.rb) lists every action that is open: add yours there.

- **Actions:** `authorize!(action, resource)` in a `before_action` raises when access is denied, so the action never runs, and the response is 403. The resource is a record, a class, or a symbol for a policy without a model (`authorize!(:sales, :statistics)`). Policies declare admin-only actions with `admin_actions :confirm, :ship`.
- **Records:** load customer-owned records through `policy_scope(Order)`. Admins reach every record, customers only their own.
- **Private records:** carts, wishlists, comparisons, addresses and notifications belong to their owner alone, admins included. Load them through `current_user`'s association.
- **Another user's record answers 404, not 403,** so the response does not confirm that it exists.

## Reading from the replica

With `DATABASE_REPLICA_HOST` set, the catalog, the search and the statistics read from a copy of the database ([read_replica.rb](../app/services/database/read_replica.rb)). An action opts in with `reads_from_replica`.

- **The copy is a moment behind,** so carts, orders, payments and tokens are always read from the primary, and admins get the catalog from there, to see what they just saved.
- **When it is down, or more than 5 seconds behind,** reads go to the primary. This is checked every 5 seconds. Requests that are using the replica when it goes down fail.
- **An action that reads from the replica cannot write,** also when there is no replica: it raises `ActiveRecord::ReadOnlyError`, so the specs catch it.

## Authentication

- **Tokens:** JWT, HS256. Access tokens last 30 minutes, refresh tokens 7 days ([config.rb](../packs/accounts/app/services/auth/jwt/config.rb)).
- **Signing out** ends every session of the user: it raises `users.token_version`, which older tokens no longer match. A password change or reset does the same.
- **A refresh token works once.** Exchanging it revokes it, together with the access token sent along.
- **Revoked tokens** are in DynamoDB ([revoked_tokens.rb](../packs/accounts/app/services/auth/jwt/revoked_tokens.rb)), which only ever has to find one by its id. It deletes them once they have expired. Everything about orders and payments stays in PostgreSQL, because it changes several tables at once.
- **When DynamoDB does not answer,** nobody knows whether a token was revoked, so it is not accepted. The answer is 503, not 401, so that clients keep their tokens and try again. Guests notice nothing, and whoever is signed in sees the products as a guest.
- **Roles:** `admin` and `customer`.
- **Admins need a second factor** ([two_factor_service.rb](../packs/accounts/app/services/auth/two_factor_service.rb)): a code from an authenticator app (TOTP), or a recovery code. `POST /auth/login` without one answers 403 with `two_factor_required`, and the client sends the same again with `otp_code`.
  - **The first sign-in sets it up:** the 403 also has the secret for the app, and the first right code turns it on. Until then, whoever has the password can do this, so new admins should sign in soon.
  - **No token of an admin works without it,** however they got it: from before, or from being a customer who became an admin.
  - **A code works once,** and five wrong ones lock the second step for 15 minutes. Only tries with the right password count, so nobody else can lock an admin out.
  - **In the database** the secret is encrypted with a key from `secret_key_base`, and the recovery codes are digests.

## Idempotency

A client that times out sends its request again. Where that would charge or refund twice, the endpoint requires an `Idempotency-Key` header:

- `POST /checkout` stores the key, the order and the response in one transaction ([idempotency.rb](../app/controllers/concerns/api/idempotency.rb)). The same request with the same key gets the first response again for 24 hours. Errors are not stored, so the key can be reused after one.
- `POST /payments/:id/refund` keeps the key on the refund itself ([refund_service.rb](../packs/payments/app/services/payments/refund_service.rb)), because a refund the gateway did not answer must survive the request.
