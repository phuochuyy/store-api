# Known issues

> Updated as of commit: `b47d3cc` · Date: 2026-11-25 (statuses updated on 2026-12-11)

Bugs and risks found while reading the code. **Each issue is described only here.** Other documents (roadmap, domain map) point to the `KI-xxx` ID instead of copying the content.

**Severity**
- **Critical**: an ordinary user can do an admin's job, or corrupt money or stock data.
- **High**: a data leak, a completely broken feature, or a failure on the target database.
- **Medium**: wrong business behaviour, or a hole that only shows up under extra conditions.
- **Low**: consistency, documentation, dead code.

**Verification**
- ✅ **reproduced**: reproduced with a request spec or a command, run on 2026-11-25.
- ✅ **code read**: the relevant lines were read, but not run.
- ⚠️ **not verified**

When a bug is fixed, change the *Status* column to `fixed (#PR)` and add a **Fixed** line to its details. Don't delete rows, so the history is kept.

**Current status:** 48 issues recorded, 47 fixed, 1 no longer applies, none open.

## Overview

| ID | Severity | Summary | Verification | Status |
|---|---|---|---|---|
| [KI-001](#ki-001) | Critical | A customer approves/rejects/completes their own return request | ✅ reproduced | fixed (#48, test #50) |
| [KI-002](#ki-002) | High | The whole variants and addresses API returns 500 | ✅ reproduced | fixed (#49) |
| [KI-003](#ki-003) | High | `authorize!` doesn't stop the action; passing a class always gives 403 | ✅ reproduced | fixed (#48) |
| [KI-004](#ki-004) | High | IDOR: anyone can see another user's payment | ✅ reproduced | fixed (#52) |
| [KI-005](#ki-005) | High | IDOR + crash in the order items controller | ✅ reproduced | fixed (#52) |
| [KI-006](#ki-006) | High | MySQL/Aurora: logout cannot revoke tokens (JWT > 255 characters) | ✅ reproduced (MySQL 8.4) | fixed (#55) |
| [KI-007](#ki-007) | High | A `paid` order cannot be confirmed/shipped (stuck status) | ✅ reproduced | fixed (#53) |
| [KI-008](#ki-008) | Medium | An admin `PATCH` sets any order/payment `status`, bypassing the state machine | ✅ code read | fixed (#53) |
| [KI-009](#ki-009) | Low | Sentry doesn't filter passwords/tokens (`before_send` overwritten) | ✅ reproduced | fixed (#56) |
| [KI-010](#ki-010) | Medium | Discount usage limits are never enforced | ✅ reproduced | fixed (#58) |
| [KI-011](#ki-011) | Medium | Payment webhooks: no route, fake signature check, a missing column | ✅ code read | fixed (#70) |
| [KI-012](#ki-012) | Medium | Completing a return / cancelling an order doesn't refund | ✅ code read | fixed (#69) |
| [KI-013](#ki-013) | Medium | `docker-compose.prod.yml` cannot connect to the database | ✅ code read | fixed (#66) |
| [KI-014](#ki-014) | Low | Dashboard revenue includes cancelled orders | ✅ reproduced | fixed |
| [KI-015](#ki-015) | Low | Swagger drift: yaml 88 paths, json 59 paths | ✅ reproduced | fixed |
| [KI-016](#ki-016) | Low | The JWT blacklist "fails open" when both Redis and the database fail | ✅ code read | fixed |
| [KI-017](#ki-017) | Low | Dead code and duplicated layers | ✅ code read | fixed |
| [KI-018](#ki-018) | Low | Authorization and pagination done in several different ways | ✅ code read | fixed |
| [KI-019](#ki-019) | Low | `make docs` calls a rake task that doesn't exist | ✅ reproduced | fixed |
| [KI-020](#ki-020) | Medium | `.gitignore` ignores every new spec, keeping only whitelisted files | ✅ reproduced | fixed (#47) |
| [KI-021](#ki-021) | High | Ruby 3.4.5 is affected by CVE-2026-132825 (possible RCE) | ✅ Brakeman 8.1.1 | fixed (#46) |
| [KI-022](#ki-022) | Medium | `POST /addresses/validate` reports every address as valid | ✅ reproduced | fixed (#49) |
| [KI-023](#ki-023) | Low | Reloading the schema on MySQL | ✅ reproduced | no longer applies |
| [KI-024](#ki-024) | Medium | Admin edits to order items don't update stock, even on delivered orders | ✅ code read | fixed (#67) |
| [KI-025](#ki-025) | High | Paying by `bank_transfer` / `cash_on_delivery` / `wallet` always fails | ✅ reproduced | fixed (#60) |
| [KI-026](#ki-026) | Low | `shipping_status` returns `not_shipped` for delivered orders | ✅ reproduced | fixed |
| [KI-027](#ki-027) | Medium | Confirming an order counts its reserved stock twice: an order that buys the last units cannot be confirmed | ✅ reproduced | fixed (#53) |
| [KI-028](#ki-028) | Low | CI: the Elasticsearch spec sometimes fails with "index already exists" | ✅ reproduced (CI) | fixed |
| [KI-029](#ki-029) | Low | "Log out every session" misses tokens issued in the same second as the logout | ✅ code read | fixed |
| [KI-030](#ki-030) | High | `POST /promotions/:id/apply` always returns 500; neither `apply` nor `applicable` checks the order owner | ✅ reproduced | fixed (#62) |
| [KI-031](#ki-031) | Medium | A gift promotion adds an order item without taking stock | ✅ code read | fixed (#68) |
| [KI-032](#ki-032) | Medium | Discount codes can be applied to delivered or cancelled orders | ✅ reproduced | fixed (#62) |
| [KI-033](#ki-033) | Low | Offline payments: no refund through the API, `pending` payments never cleaned up | ✅ code read | fixed |
| [KI-034](#ki-034) | Low | Cancelling an order doesn't give back the discount use | ✅ code read | fixed (#69) |
| [KI-035](#ki-035) | High | Running `db/seeds.rb` in production wipes all data and creates an admin with a known password | ✅ reproduced | fixed (#66) |
| [KI-036](#ki-036) | Low | `/health/all` always returns 500, because the Sidekiq check calls a method that doesn't exist | ✅ reproduced | fixed (#66) |
| [KI-037](#ki-037) | High | The whole payment methods API returns 500 | ✅ reproduced | fixed |
| [KI-038](#ki-038) | High | IDOR: anyone can read another user's addresses, wishlist items and comparisons | ✅ reproduced | fixed |
| [KI-039](#ki-039) | High | Any customer can list every discount code; the admin discount API is mostly broken | ✅ reproduced | fixed |
| [KI-040](#ki-040) | Medium | Generated coupon codes cannot be redeemed | ✅ reproduced | fixed |
| [KI-041](#ki-041) | Medium | Admin updates of products, brands, categories and promotions require every field | ✅ reproduced | fixed |
| [KI-042](#ki-042) | High | Updating the profile changes nothing; uploading or removing an avatar always fails | ✅ reproduced | fixed |
| [KI-043](#ki-043) | High | Reviews can never be approved and expose every reviewer's email | ✅ reproduced | fixed |
| [KI-044](#ki-044) | High | Email verification answers the password hash; a password change leaves other sessions signed in | ✅ reproduced | fixed |
| [KI-045](#ki-045) | Medium | Tax uses the wrong rate, or none, when a country has regional or category rates | ✅ reproduced | fixed |
| [KI-046](#ki-046) | Low | A free-shipping code with no use left still validates | ✅ reproduced | fixed |
| [KI-047](#ki-047) | High | After one partial refund the rest of a payment is never refunded | ✅ reproduced | fixed |
| [KI-048](#ki-048) | Medium | The same item can be returned several times | ✅ reproduced | fixed |

---

## Details

### KI-001
**A customer can act on their own return request** · Critical

- **Where:** [returns_controller.rb](../app/controllers/api/v1/returns_controller.rb), the `approve`/`reject`/`complete` actions (lines 52, 63, 77). All three call `authorize!` at the top of the action.
- **Why:** see [KI-003](#ki-003). `authorize!` renders 403, but the action keeps running and calls `approve!` / `process_return`.
- **Reproduce:** a customer sends `PATCH /api/v1/returns/:id/approve` for their own return request. The response is 500 (DoubleRenderError), **but in the database the `status` is already `approved`.** With `complete`, the system also restocks.
- **Fix direction:** use a `before_action` + policy (`ReturnRequestPolicy`), or `return unless authorize!(...)`. Write request specs for both roles.
- **Fixed:** #48 fixed the root cause in [KI-003](#ki-003). The policy already allowed only admins; it just had no effect before. #50 added contract specs: the requester calling approve/reject/complete gets 403, and the status and stock are unchanged ([returns_spec.rb](../spec/requests/api/v1/returns_spec.rb)).

### KI-002
**The whole variants and addresses API returns 500** · High

- **Where:** two controllers inherited from `ApplicationController` instead of `Api::V1::BaseController`, so they had no `authenticate_user!`, `current_user` or `authorize!`:
  - [variants_controller.rb:6](../app/controllers/api/v1/products/variants_controller.rb)
  - [addresses_controller.rb:5](../app/controllers/api/v1/addresses_controller.rb)
- **Reproduce:** `GET /api/v1/products/:id/variants`, `POST /api/v1/addresses/validate` and `GET /api/v1/addresses/autocomplete` all return 500 `undefined method 'authenticate_user!'`.
- **Fix direction:** change the parent class. [KI-003](#ki-003) then shows up immediately in variants. Add a spec checking that every controller in `Api::V1` (except `HealthController`) inherits from `Api::V1::BaseController`.
- **Fixed:** #49 changed the parent class of both controllers. [controller_inheritance_spec.rb](../spec/controllers/api/v1/controller_inheritance_spec.rb) keeps this from coming back and prints the offending controller's name. Once the endpoints worked, the contract specs also found that a variant's `price` came back as a number instead of the string in the schema (fixed), and [KI-022](#ki-022).

### KI-003
**`authorize!` doesn't stop the action; passing a class always gives 403** · High

- **Where (before #48):** `authorize!` in [authorization.rb](../app/controllers/concerns/api/authorization.rb). `render_error(...) && return` only returned from `authorize!`, not from the action that called it.
- **Related bug:** `authorize! :create, ProductVariant` ([variants_controller.rb:23](../app/controllers/api/v1/products/variants_controller.rb)) passes a class. [`TokenValidationService.authorize`](../app/services/auth/token_validation_service.rb) built the policy name from `resource.class.name`, giving `ClassPolicy` → NameError → `"Authorization policy not found"`. **Admins were blocked too** (reproduced).
- **Fix direction:** `authorize!` returns a boolean and is only called in a `before_action`, or it raises a dedicated exception (`NotAuthorizedError`) handled by [ErrorHandling](../app/controllers/concerns/error_handling.rb). Accept a class (`resource.is_a?(Class) ? resource : resource.class`).
- **Fixed:** #48 chose to raise.
  - `authorize!` and `admin_only!` raise `Api::Authorization::NotAuthorizedError`, and `rescue_from` returns 403, so the action stops wherever they are called.
  - `TokenValidationService.authorize` accepts a class.
  - Policies are looked up with `safe_constantize`. The old `rescue NameError` also swallowed `NoMethodError`s inside a policy and misreported them as "policy not found".
  - The sample actions in the old spec added `return if performed?` themselves, which hid the bug. The new spec doesn't.

### KI-004
**IDOR: anyone can see another user's payment** · High

- **Where:** [payments_controller.rb:7-9, 17](../app/controllers/api/v1/payments/payments_controller.rb). `show` was not under `admin_only!` and didn't check `payment.order.user_id` either.
- **Reproduce:** customer A calls `GET /api/v1/payments/:id` with customer B's payment and gets 200, with the order and payment method details.
- **Fixed:** #52. `set_payment` returns 404 unless the caller is an admin or owns the payment's order. 404 rather than 403, so as not to confirm the payment exists, as orders and returns do. `admin_only!` now runs before `set_payment`, so a customer calling update/destroy/refund gets 403 without the payment being looked up. Contract specs in [payments_spec.rb](../spec/requests/api/v1/payments_spec.rb).

### KI-005
**Order items controller: IDOR and a crash** · High

- **Where:** [orders/items_controller.rb](../app/controllers/api/v1/orders/items_controller.rb)
  - `set_order_item` / `set_order` (lines 54-62) didn't check ownership. A customer could read the items of someone else's order (✅ reproduced, 200). By the code, update/destroy had no check either.
  - `create`/`update` called `@order_item.phone`, an association that doesn't exist (left over from when the model was named "phone"), so they raised NoMethodError (✅ code read).
  - The controller used raw `render json:`, outside the `render_success`/`render_error` envelope.
- **Fix direction:** scope by `current_user.orders` (not needed for admins), switch to `product`, use the standard envelope.
- **Worse than recorded** (reproduced on the old code):
  - Another customer **could delete** an item of someone else's order (204).
  - Another customer **could change** `quantity` to 99: the update was saved before crashing on `phone`. The response was 500, but the order total had become 4950.
- **Fixed:** #52.
  - The order owner and admins may **read**. Anyone else gets 404.
  - Only admins may **change** items (like order update and cancel). `admin_only!` runs first, so customers get 403.
  - Update accepts only `quantity`, as Swagger describes. Allowing `product_id` changes would keep the old `unit_price`.
  - The `OrderItem` model computes its price and updates the order total itself.
  - Responses use the standard envelope. `DELETE` returns 200 instead of 204.
  - Contract specs in [order_items_spec.rb](../spec/requests/api/v1/order_items_spec.rb). The rest is in [KI-024](#ki-024).

### KI-006
**MySQL/Aurora: logout cannot revoke tokens** · High

- **Where (before #55):** `jwt_blacklist_tokens.token` was a `t.string` ([schema.rb:134](../db/schema.rb)). On PostgreSQL this type has no length limit, but on MySQL it becomes `VARCHAR(255)`. A real access token is **272** characters long, a refresh token **257** (measured with `Auth::AuthService.generate_tokens` with a `device_id` and `ip_address`).
- **Reproduce on MySQL 8.4:** `JwtBlacklistToken.create!(token: <access token>)` → `ActiveRecord::ValueTooLong: 1406 Data too long for column 'token'`.
- **Why the tests missed it:** [BlacklistService](../app/services/auth/jwt/blacklist_service.rb) (lines 33-35) swallowed the exception and returned `false`, so logout still reported success while the token stayed usable until it expired. The spec helper ([jwt_helper.rb](../spec/support/jwt_helper.rb)) built shorter tokens (189 characters), so CI on MySQL stayed green.
- **Fix direction:** store a `token_digest` (SHA-256, 64 characters) instead of the raw token. The Redis cache ([cache_service.rb](../app/services/auth/jwt/cache_service.rb)) already did this. Storing the `jti` is another option. Check `password_reset_tokens.token` and `users.email_verification_token` too.
- **Real consequences (found while fixing):**
  - The worst was that **refresh-token rotation had no effect**: an old refresh token could be reused until it expired.
  - An access token stayed usable after logout whenever the Redis logout marker didn't cover it: Redis down, or the token issued in the same second ([KI-029](#ki-029)).
- **Fixed:** #55.
  - The table stores only `token_digest` (SHA-256, 64 characters, unique index), never the raw token. A leaked table holds no usable token.
  - The migration hashes the unexpired tokens and deletes the expired rows. Ran `up` and `down` on PostgreSQL and MySQL.
  - [auth_revocation_spec.rb](../spec/requests/api/v1/auth_revocation_spec.rb) logs in through the API with a hash-like device id, so the tokens are longer than 255 characters. The spec checks refresh-token reuse and logout, with Redis up and with Redis down. On MySQL, the old code failed all 4 tests.
  - The two other token columns store 43-character random strings (`SecureRandom.urlsafe_base64(32)`), well within the limit.

### KI-007
**A paid order gets stuck** · High

- **Where (before #53):** when a payment became `completed`, the callback in [payment.rb:254](../app/models/payment.rb) moved the order to `paid`. But in [order.rb:81](../app/models/order.rb), `can_be_confirmed?` accepted only `pending`, and `can_be_shipped?` only `confirmed`.
- **Consequence:** a paid order could not be confirmed or shipped. The pay-first-then-ship flow didn't work.
- **Fix direction:** redesign the state machine. Split `payment_status` from `fulfillment_status`, or allow `paid → confirmed`. See [02-domain-map.md](onboarding/02-domain-map.md#order).
- **Fixed:** #53 split the columns.
  - `orders.payment_status` (unpaid, paid, payment_failed, refunded, partially_refunded) is a new column. `status` keeps only the 5 fulfilment states.
  - Payments update only `payment_status`, never `status`. A failed payment attempt doesn't downgrade an order that is already `paid`.
  - An order can be paid at any fulfilment step, until it is cancelled or fully paid. A refund doesn't erase fulfilment progress: a delivered order stays `delivered`.
  - The migration moved the payment states to the new column, then restored fulfilment progress from `confirmed_at` / `shipped_at` / `delivered_at` / `cancelled_at`. Ran `up` and `down` on PostgreSQL and MySQL.
  - An end-to-end flow spec through the API is in [order_lifecycle_spec.rb](../spec/requests/api/v1/order_lifecycle_spec.rb).
  - **Breaking change:** clients read the payment state from `payment_status`. See the new diagram in [02-domain-map.md](onboarding/02-domain-map.md#order).

### KI-008
**Admins update `status` freely** · Medium

- **Where (before #53):** [orders_controller.rb:197](../app/controllers/api/v1/orders/orders_controller.rb) (`order_params` permitted `status`), [payments_controller.rb:186](../app/controllers/api/v1/payments/payments_controller.rb) (`payment_update_params` permitted `status` and `transaction_id`).
- **Consequence:** every transition check was bypassed, stock wasn't returned, no notification was created. Setting a payment to `refunded` was enough to change the order too.
- **Fixed:** #53.
  - `PATCH /orders/:id` accepts only the customer's contact details. `PATCH /payments/:id` accepts only `gateway_response`, `failure_reason` and `metadata`.
  - Sending `status` (or `payment_status`, `transaction_id`) returns 422, with a message pointing to the right action (confirm/ship/deliver/cancel, refund). Before, these fields were silently ignored.
  - **Breaking change** for clients sending `status` through `PATCH`.

### KI-009
**Sentry doesn't filter sensitive data** · Medium

- **Where (before #56):** [config/initializers/sentry.rb](../config/initializers/sentry.rb). `config.before_send` was assigned on line 17 (filtering `password`, `token`), then **reassigned** on line 38. Only the second lambda took effect.
- **Consequence:** in production, passwords and tokens in request bodies could be sent to Sentry.
- **Reassessed while fixing (Medium → Low):** reading the sentry-ruby 7.2 source shows that with the default configuration (`send_default_pii = false`), the SDK doesn't send request bodies or query strings, and always masks top-level keys such as `auth`, `token`, `password`. So no data has leaked so far. The remaining risks:
  - The SDK's filter only looks at top-level keys and doesn't know the app's own terms. With body collection turned on for debugging, a nested `user.password` and `email` would be sent verbatim.
  - Data attached to `extra` and breadcrumbs is always sent, whatever the configuration.
  - The second `before_send` lambda read `hint[:scope]`, but the SDK never passes that key, so it had no effect either.
- **Fixed:** #56.
  - [sentry_scrubber.rb](../lib/sentry_scrubber.rb) masks values at any depth in the body, query, headers, cookies, `extra`, `contexts` and breadcrumbs. The terms are Rails' `filter_parameters` (the same list that keeps the logs clean), plus `authorization` and `cookie`.
  - [sentry_scrubber_spec.rb](../spec/lib/sentry_scrubber_spec.rb) sends events through the SDK's real pipeline with body collection enabled. With the old initializer, all 4 tests failed.

### KI-010
**Discount usage limits have no effect** · Medium

- [`Order#apply_discount`](../app/models/order.rb) (line 147) didn't call `increment_usage!`.
- [`Coupon#use!`](../app/models/coupon.rb) (line 35) did, but nothing called it.
- [`Discount#increment_usage!`](../app/models/discount.rb) (line 86) and [`Promotion#increment_usage!`](../app/models/promotion.rb) (line 78) used `update!(used_count: used_count + 1)`. Under concurrent requests the counter lost uses (lost update). `increment_counter` or `with_lock` should be used.
- A free-gift promotion created an order item ([promotion_benefit_service.rb:76](../app/services/discounts/promotion_benefit_service.rb)) without taking stock.
- **Fixed:** #58.
  - The [usage_limited.rb](../app/models/concerns/usage_limited.rb) concern is shared by `Discount` and `Promotion`. `claim_usage!` takes a use with **a single `UPDATE ... WHERE used_count < usage_limit`**, which is atomic. `release_usage!` gives it back.
  - `Order#apply_discount` takes the use under the order's row lock. Re-applying the same code costs nothing extra, changing codes gives back the old code's use, and when no uses are left it returns 422 "Discount usage limit reached". `remove_discount` gives the use back.
  - `PromotionService` takes a use before applying, in a savepoint, and rolls back if applying fails.
  - [usage_limit_concurrency_spec.rb](../spec/models/usage_limit_concurrency_spec.rb) runs 5 threads against a limit of 3. The old code let all 5 orders through, for both discounts and promotions.
  - The point about gift stock was split out as [KI-031](#ki-031).

### KI-011
**Payment webhooks are unusable** · Medium

- No route in [routes.rb](../config/routes.rb) pointed to the webhook.
- The signature check was simulated and always succeeded ([payment_webhook_service.rb:78-91](../app/services/payments/payment_webhook_service.rb)).
- It looked up `Payment.find_by(gateway_transaction_id:)` (line 183), but the `payments` table only has `transaction_id`.
- It set `status: 'chargeback'` (line 170), a value missing from the enum.
- No protection against duplicate events (no idempotency).
- Context: every gateway is simulated. [payment_processing_core_service.rb:129-174](../app/services/payments/payment_processing_core_service.rb) returns a `transaction_id` generated with `SecureRandom`.
- **Fixed:** #70.
  - The route `POST /api/v1/payments/webhooks/:gateway` (`stripe`, `paypal`) exists and needs no JWT.
  - Every event must carry `X-Webhook-Signature: sha256=<HMAC-SHA256 of the raw body>`, with a secret per gateway (`STRIPE_WEBHOOK_SECRET`, `PAYPAL_WEBHOOK_SECRET`), compared in constant time. A wrong signature returns 401. Without a configured secret every event is refused with 503 (fail closed). Real gateways need their signatures checked with their own SDKs.
  - The payment is looked up by `transaction_id`, read from the right place in each gateway's payload (Stripe `data.object.id`, PayPal `resource.id`).
  - The `payment_webhook_events` table, unique on (gateway, event_id), keeps an event from being applied twice, even when two deliveries arrive at once.
  - A failure event never moves a completed payment back to an error state. Disputes are only recorded in the payment's `metadata`, without inventing a new status.

### KI-012
**No refund flow** · Medium

- Completing a return restocked, but the refund was still a `TODO` ([return_processing_service.rb:147](../app/services/returns/return_processing_service.rb)).
- Cancelling an order ([order_cancellation_service.rb](../app/services/orders/order_cancellation_service.rb)) returned stock, but didn't refund the payment or give back the discount use.
- **Fixed:** #69, through [order_refund_service.rb](../app/services/payments/order_refund_service.rb).
  - Cancelling an order: `pending` payments are cancelled, and every completed online payment is refunded in full through the gateway.
  - Completing a return: `refund_amount` is refunded on the order's most recent completed payment, which becomes `partially_refunded` if it isn't the full amount.
  - Collected offline money (cash on delivery, bank transfer) has no gateway to refund through, so the response says a manual refund is needed ([KI-033](#ki-033)).
  - If the gateway refund fails, the response is 422 and the cancellation or return is rolled back.
  - The gateways are simulated, so refunding inside the database transaction is safe. With real gateways, this step should move out of the transaction (outbox), per [phase 4](roadmap/roadmap.md).

### KI-013
**`docker-compose.prod.yml` cannot connect to the database** · Medium

- The `web` service passed `DATABASE_PASSWORD`, but [database.yml:104](../config/database.yml) read `STORE_API_DATABASE_PASSWORD`.
- The `web` service didn't set `DATABASE_PORT`, so `database.yml` used its default **5433** (line 28). Postgres inside the Compose network listens on 5432.
- The `Dockerfile` is a development image (`RAILS_ENV=development`, runs as root) with no Sidekiq worker. See [04-infra-and-ops.md](onboarding/04-infra-and-ops.md).
- **Fixed:** #66.
  - `database.yml` reads `DATABASE_USERNAME`, `DATABASE_PASSWORD` and `DATABASE_NAME`. Compose sets `DATABASE_PORT=5432`.
  - `bin/docker-entrypoint` ran `db:prepare` only when the **last** two arguments were `./bin/rails server`, but Compose runs `./bin/rails server -b 0.0.0.0`. So the database never got its tables. The entrypoint now matches the first two arguments.
  - The healthcheck moved to `/health/all`, because `/api/v1/health` still returns 200 when the database connection is lost.
  - Ran `docker-compose.prod.yml` for real: the container is `healthy`, the database is created and migrated. The fix also uncovered [KI-035](#ki-035) and [KI-036](#ki-036).
  - The production Dockerfile (multi-stage, non-root) and the Sidekiq worker still belong to [phase 6](roadmap/roadmap.md).

### KI-014
**Revenue includes cancelled orders** · Low

**Fixed.** The dashboard and the sales report leave cancelled orders out of revenue. The order count still includes them.

### KI-015
**Swagger drifts from the real routes** · Low

- [swagger.yaml](../swagger/v1/swagger.yaml) had 88 paths, while [swagger.json](../swagger/v1/swagger.json) (generated by `rails swagger:merge`, and the file `/api-docs` serves) had only 59.
- The 29 missing paths covered: variants, shipping, tax, returns, addresses, reviews, wishlists, comparisons, users/profile, users/addresses.
- Swagger used `/api/v1/return_requests/...`, while the real route is `/api/v1/returns/...`.
- When this was recorded, only 3 request specs (carts, orders, payments) checked responses against the schema. #49 to #52 added variants, addresses, returns and order items.
- **The `get::` typo** in 17 operations across 12 `swagger/v1/paths/*.yaml` files: YAML reads it as the key `"get:"`, so those GET operations were missing from the docs. Find them with `grep -rn 'get::' swagger/v1/paths`.
- Check command: `ruby -ryaml -rjson -e 'y=YAML.load_file("swagger/v1/swagger.yaml");j=JSON.parse(File.read("swagger/v1/swagger.json"));p y["paths"].size, j["paths"].size'`
- **Fixed:** `swagger.yaml` and `swagger.json` both document 104 paths, the `get::` typos are gone, and returns are documented under `/api/v1/returns`. [api_documentation_spec.rb](../spec/requests/api/v1/api_documentation_spec.rb) fails when a route under `/api/v1` or `/track` is missing from `/api-docs/swagger.json` or documented with the wrong HTTP method. Response-schema contract specs for every endpoint remain a phase 1 goal.

### KI-016
**The JWT blacklist "fails open"** · Low

**Fixed.** When neither Redis nor PostgreSQL can answer, the token is refused. Redis caches only revoked tokens.

### KI-017
**Dead code and duplicated layers** · Low

- **Never called:**
  - `Orders::NotificationService`, and with it the 6 `Order*NotificationService` services and `BulkOrderNotificationService`, since only it called them.
  - `Users::AddressService`, `Categories::CategoryService`, `CartService.validate_cart_for_checkout`, `Coupon#use!`.
- **No model:** the `payment_histories` table had a serializer but no model, so the `track_*` methods in [payment.rb](../app/models/payment.rb) never ran.
- **Branch that never runs:** `when 'square'` in [payment_webhook_service.rb](../app/services/payments/payment_webhook_service.rb), since the `gateway_type` enum has no `square`. The branches in other services were removed in #60 ([KI-025](#ki-025)).
- **Pass-through layer:** `Payments::PaymentProcessorService` only forwards to the core service and the webhook service.
- **Actions without routes:** many actions in `notifications_controller` (`unread_count`, `recent`, `send_daily_summary`…) and `stock_alerts_controller` (`resolve`, `dismiss`, `bulk_operation`…).
- **Wrongly public methods:** some helpers were `public` that should be `private` (payments, payment methods, comparisons, reviews, statistics). `ShippingController#methods` overrode Ruby's `Object#methods`.
- **Partly fixed:** the unused services, `Coupon#use!`, the `track_*` methods and the payment history serializer, the `square` branch, the unrouted actions and the misplaced public helpers are gone; `ShippingController#methods` is now `#available_methods`. Still open at the time: `Payments::PaymentProcessorService` only forwarded calls, and the `payment_histories` table was still in the schema with no code using it.
- **Fixed:** `Payments::PaymentProcessorService` is gone; controllers call `PaymentProcessingCoreService`, `OfflinePaymentService` and `PaymentWebhookService` directly, and its two statistics methods, which nothing called, went with it. A migration drops `payment_histories`, which only the demo seeds wrote to; the seeds no longer do. Order and payment history comes back as `order_events` in roadmap phase E5.

### KI-018
**Authorization and pagination done in several ways** · Low

- **Four styles of authorization:**
  1. Policies through `before_action` (products, brands).
  2. `admin_only!` (orders, payments, discounts, promotions, stock alerts, statistics). Note that `DiscountPolicy` and `PromotionPolicy` existed but were unused.
  3. A hand-written `ensure_admin!` (categories).
  4. `authorize!` called in the middle of an action (returns, variants). This was the source of [KI-003](#ki-003). Since #48 it is safe, but it is still a separate style to fold into one.
- **Three pagination meta shapes:**
  1. `Common::Pagination#pagination_meta`, capped at 100 records per page, with `has_next_page`/`has_prev_page`.
  2. Hand-written in services (brands, products), with no cap.
  3. Built directly in controllers (orders, categories, payments).
- **Mixed 422 symbols:** `:unprocessable_content` and `:unprocessable_entity`.
- **Partly fixed:** categories, discounts, promotions, variants and returns authorize through their policies in a `before_action`; `ensure_admin!` is gone. Every list endpoint and service paginates through `Common::Pagination`. Only `:unprocessable_content` is used. Still open at the time: orders, order items, payments, payment methods, stock alerts, shipping, tax and statistics still called `admin_only!`.
- **Fixed:** every controller authorizes through a policy, and `admin_only!` is gone.
  - Admin-only actions are declared with `admin_actions` in the policy and checked with `authorize!` in a `before_action`, before the record is looked up. Denying one answers 403 "Admin access required", as `admin_only!` did; other denials answer "Access denied" or the policy's own `denial_message`.
  - Records that belong to a customer (orders, order items, payments, return requests) are loaded through `policy_scope`, so another customer's record still answers 404. The ownership checks written by hand in orders, order items, payments, promotions and returns are gone.
  - Statistics, shipping and tax have no model; their policies are looked up from a symbol, for example `authorize!(:sales, :statistics)`.
  - [policies_spec.rb](../spec/policies/policies_spec.rb) checks every admin-only action and every scope.

### KI-019
**`make docs` calls a task that doesn't exist** · Low

[Makefile:180](../Makefile) called `rails swagger:docs`, but only `swagger:merge`, `swagger:validate`, `swagger:generate`… exist. Also, the README said `make docker-dev-up`, but that target lives in `Makefile.docker`, not `Makefile`. It has to be run as `make -f Makefile.docker docker-dev-up`.

**Fixed.** `make docs` runs `rake swagger:merge`, and the README calls the Docker targets with `make -f Makefile.docker`.

### KI-020
**`.gitignore` ignores every new spec** · Medium

- **Where:** [.gitignore:225](../.gitignore) had `spec/**/*_spec.rb`, followed by a whitelist of about 20 specific files as `!spec/...` lines.
- **Consequence:** a new spec, such as `spec/models/discount_spec.rb` or `spec/requests/api/v1/brands_spec.rb`, **was ignored by git without any warning**. The tests ran locally but never reached CI.
- **Check:** `git check-ignore -v spec/models/discount_spec.rb`.
- **Workaround:** `git add -f <file>`. **Fix direction:** delete the `spec/**/*_spec.rb` line and its whole whitelist. This should be the first task of phase 0, since every later fix needs to commit specs.
- **Fixed:** #47 removed this block and the similar one for `spec/factories/**/*.rb`; new factories had been hidden the same way. [bin/check-gitignore](../bin/check-gitignore) runs in CI's `lint` job and in `bin/ci`. It fails, naming the line of the offending rule, if any rule hides a new file in `spec/`.

### KI-021
**Ruby 3.4.5 is affected by CVE-2026-132825** · High

- **Where:** [.ruby-version](../.ruby-version) and `FROM ruby:3.4.5-slim` in the [Dockerfile](../Dockerfile).
- **Bug:** a heap overflow when changing the case of a string, which can lead to remote code execution. Affects Ruby 3.4.0 to 3.4.12. Sources rate it differently: Critical or High (7.4).
- **How it was found:** Brakeman 8.1.1 added the `Ruby2Shell` check. `bin/brakeman` runs with `--ensure-latest`, so CI fails as soon as a new Brakeman version ships. Upgrading Brakeman alone then reports this vulnerability.
- **Fixed:** #46 upgraded to Ruby 3.4.13 (the patch released on 2026-11-18) and Brakeman 8.1.1.
- **Lesson:** because of `--ensure-latest`, every new Brakeman version turns every PR red until it is upgraded. When the `security` job turns red across the board, check this first.

### KI-022
**`POST /api/v1/addresses/validate` reports every address as valid** · Medium

- **Where:** `validate` in [address_validation_service.rb](../app/services/address/address_validation_service.rb). `basic_validation` always returned `success: true` and reported errors through `valid: false`, but `validate` stopped only when `success` was false.
- **Consequence:** an address without a city, with the country code `usa`, still got `valid: true` and was normalized. The bug was hidden because the endpoint returned 500 ([KI-002](#ki-002)).
- **Fixed:** #49 stops when `valid` is false. Contract specs in [addresses_spec.rb](../spec/requests/api/v1/addresses_spec.rb).

### KI-023
**No longer applies** since the project runs on PostgreSQL only.

**`db:schema:load` on MySQL fails when the database already has tables** · Low

- **Reproduce:** run `DB_ADAPTER=trilogy DATABASE_PORT=3307 RAILS_ENV=test bin/rails db:schema:load` twice. The second run reports `Cannot drop table 'active_storage_blobs' referenced by a foreign key constraint ... on table 'active_storage_variant_records'`.
- **Why:** MySQL doesn't honour `force: :cascade` when DROP TABLE has a foreign key pointing at the table.
- **Impact:** local machines only. CI always loads the schema into an empty database.
- **Workaround:** `bin/rails db:drop db:create db:schema:load`.

### KI-024
**Admin edits to order items don't update stock** · Medium

- **Where:** `create`/`update`/`destroy` in [orders/items_controller.rb](../app/controllers/api/v1/orders/items_controller.rb) (admin-only since #52).
- **Bugs:**
  - Adding, removing or changing the quantity of an item **didn't touch stock**. The order creation flow ([order_creation_service.rb](../app/services/orders/order_creation_service.rb)) does take stock, inside `with_lock`.
  - Even `shipped` or `delivered` orders could be edited.
- **Minor bug:** the nested route `/api/v1/orders/:order_id/items/:id` ignored `order_id`. Ownership was still checked against the item's real order, so it wasn't a hole.
- **Fix direction:** allow edits only while the order is `pending`, and go through `Product#reduce_stock` / `add_stock` like the create and cancel flows.
- **Fixed:** #67.
  - [order_item_service.rb](../app/services/orders/order_item_service.rb) adds, changes and removes items under the order's lock. Stock follows through `reduce_stock` / `add_stock`. When stock runs out it returns 422 and nothing changes.
  - Items can change only when `Order#amount_editable?` (renamed from `discount_editable?`): the order is `pending` and unpaid. Anything else returns 422.
  - The nested route now checks that the item belongs to the order in the URL, returning 404 otherwise.

### KI-025
**Paying by `bank_transfer`, `cash_on_delivery` or `wallet` always fails** · High

- **Where (before #60):** the `gateway_type` enum in [payment_method.rb:33](../app/models/payment_method.rb) has 5 types. But `process_with_gateway` ([payment_processing_core_service.rb:66](../app/services/payments/payment_processing_core_service.rb)) handled only `stripe`, `paypal` and `square`; the other types fell into `else`.
- **Reproduce:** call `POST /api/v1/payments` with a payment method of each type.
  - `stripe` and `paypal` return 201, payment `completed`.
  - The other three return 422 `Unsupported gateway type: ...`. The payment is saved as `failed`, and the order's `payment_status` becomes `payment_failed`.
  - Admins could still create payment methods of these types, so the bug only showed when a customer paid.
- **Minor bug:** `square` isn't in the enum, so every `when 'square'` branch was dead code. There were 6 such `case` statements across these files:
  - `process_with_gateway` and `process_refund_with_gateway` in the core service.
  - `test_payment_method_connectivity` and `validate_gateway_specific_config` in [payment_method_validation_service.rb](../app/services/payments/payment_method_validation_service.rb).
  - Two places in [payment_webhook_service.rb](../app/services/payments/payment_webhook_service.rb).
- **Fix direction:**
  - `cash_on_delivery` and `bank_transfer` don't go through a gateway. Create the payment as `pending`, then let an admin confirm the money arrived with a dedicated action that moves it to `completed`.
  - `wallet`: remove it from the enum, or simulate it like `stripe`.
  - Gather the gateway types into one registry instead of 6 `case` statements.
- **Fixed:** #60.
  - `cash_on_delivery` and `bank_transfer` (`PaymentMethod#offline?`) are recorded as `pending`, and the order stays `unpaid`. An admin confirms the money arrived with `POST /api/v1/payments/:id/confirm` ([offline_payment_service.rb](../app/services/payments/offline_payment_service.rb), run under the order's lock).
  - `wallet` is simulated like the other online gateways, since the seed includes a `wallet` method.
  - The `square` branches were removed from the core and validation services. The two in the webhook service remained, under [KI-011](#ki-011).
  - Plus a bug found while fixing: `POST /payments` returned the order's **first** payment with that method (`find_by`). When paying again after a failure, the response showed the failed payment. It now returns the payment just created.
  - [payment_gateways_spec.rb](../spec/requests/api/v1/payment_gateways_spec.rb) pays with every `gateway_type` through the API, with a test forcing the list to cover the whole enum. The end-to-end COD flow is in [order_lifecycle_spec.rb](../spec/requests/api/v1/order_lifecycle_spec.rb).
  - What was left is recorded in [KI-033](#ki-033).

### KI-026
**`shipping_status` returns `not_shipped` for delivered orders** · Low

- **Where:** `shipping_status` in [order.rb:104](../app/models/order.rb) started with `return 'not_shipped' unless shipped?`. `shipped?` is the enum predicate, true only when `status == 'shipped'`. So a `delivered` order returned on that line, before reaching the `delivered?` check.
- **Reproduce:** `Order.new(status: 'delivered').shipping_status` returned `"not_shipped"`. Only `shipped` gave `in_transit`; every other status gave `not_shipped`.
- **Impact:** the `shipping_status` field in order responses ([order_serializer_service.rb:24](../app/services/orders/order_serializer_service.rb)) and in `GET /track/:tracking_number` ([orders_controller.rb:108](../app/controllers/api/v1/orders/orders_controller.rb)) reported delivered orders as not shipped. The `status` field returned alongside was correct.
- **Fixed:** `delivered?` is checked before `shipped?`. Specs cover all 5 statuses and check the tracking response through the API before and after delivery.

### KI-027
**Confirming an order re-checks the stock that order already reserved** · Medium

- **Where (before #53):** `check_item_availability` in [order_confirmation_service.rb:72](../app/services/orders/order_confirmation_service.rb). It compared `product.stock_quantity` with `item.quantity`. But stock had already been taken when the order was created, inside `with_lock` ([order_creation_service.rb](../app/services/orders/order_creation_service.rb)), so the order's own share was counted twice.
- **Consequences:**
  - An order could be confirmed only if the remaining stock was ≥ the ordered quantity, so the original stock had to be ≥ twice the quantity.
  - An order for the last unit (stock 1 → 0) reported `Some items are no longer available` and **could never be confirmed**.
  - For items with a variant, it also checked the product's stock instead of the variant's.
- **Reproduce:** create an order for exactly the remaining stock, then have an admin call `POST /orders/:id/confirm`. Found while writing the order flow spec for roadmap task 0.6.
- **Fix direction:** at confirmation, only check that the products still exist, since the stock was reserved at creation.
- **Fixed:** #53. At confirmation the service only checks that the products still exist. Every flow in [order_lifecycle_spec.rb](../spec/requests/api/v1/order_lifecycle_spec.rb) buys exactly the last unit in stock.

### KI-028
**CI: the Elasticsearch spec sometimes fails with "index already exists"** · Low

- **Where:** [elasticsearch_search_spec.rb](../spec/services/products/elasticsearch_search_spec.rb) calls `Product.reindex` in a `before`. [searchkick.rb](../config/initializers/searchkick.rb) used to set `request_timeout: 2` and `retry_on_failure: 1`.
- **Why:** Elasticsearch on CI has only 512 MB of heap, so index creation sometimes took longer than 2 seconds. The client timed out and resent the same request, while the first one had actually succeeded, so ES answered `resource_already_exists_exception`.
- **Seen:** in the `test (mysql)` job of #54, a docs-only PR. Rerunning the job turned it green.
- **Fixed:** indexing has a 30-second timeout. Searches keep a 2-second timeout. The client's automatic retry is off, so an index creation is never sent twice.

### KI-029
**"Log out every session" misses tokens issued in the same second as the logout** · Low

- **Where:** `set_user_logout_timestamp` in [cache_service.rb](../app/services/auth/jwt/cache_service.rb) stored `Time.current.to_i`. [decode_service.rb](../app/services/auth/jwt/decode_service.rb) rejected a token only when `iat < logout_timestamp`. Both had one-second precision.
- **Consequence:** a token of another session issued in the same second as the logout stayed usable. The logging-out session's own token was already in the database blacklist since #55.
- **Why not just `<=`:** a user who logs out and logs straight back in within the same second would have the new token rejected.
- **Fixed.** Logout increments `users.token_version` in PostgreSQL. Tokens of earlier versions are rejected, even when Redis is down.

### KI-030
**`POST /promotions/:id/apply` always returns 500, and doesn't check the order owner** · High

- **Where (before #62):** [promotions_controller.rb](../app/controllers/api/v1/promotions_controller.rb). `before_action :set_promotion` (line 4) ran only for `show update destroy stats`, so `@promotion` was `nil` in `apply`.
- **Reproduce:** any user calling `POST /api/v1/promotions/:id/apply` with an `order_id` got 500 `undefined method 'id' for nil`. Applying promotions through the API didn't work.
- **Minor bugs:**
  - `apply` (line 89) and `applicable` (line 77) loaded the order with `Order.find(order_id)` without checking that the caller owns it.
  - Once the 500 was fixed, anyone could apply a promotion to someone else's order (IDOR).
- **Fix direction:** add `apply` to `set_promotion`. Load the order through `current_user.orders`, any order for admins. Write request specs for the owner, a stranger and an admin.
- **Fixed:** #62.
  - `set_promotion` runs for `apply` too.
  - The `set_order` callback loads the order through `current_user.orders`; admins can load any order. Someone else's order returns 404.
  - Contract specs in [promotions_spec.rb](../spec/requests/api/v1/promotions_spec.rb).

### KI-031
**Gift promotions don't take stock** · Medium

- **Where:** `add_free_items` in [promotion_benefit_service.rb](../app/services/discounts/promotion_benefit_service.rb) (line 76) created or increased an order item, but didn't call `Product#reduce_stock`. The order creation flow does take stock, inside `with_lock`.
- **Consequence:** gifts were shipped without anyone taking stock, so stock was oversold. On cancellation, [order_cancellation_service.rb](../app/services/orders/order_cancellation_service.rb) then **added** stock back for the gift items too.
- **Note:** split out of [KI-010](#ki-010). Since #62 `apply` works ([KI-030](#ki-030)), so this bug became reachable through the API.
- **Fix direction:** take stock for gifts with `reduce_stock`, and fail when out of stock.
- **Fixed:** #68.
  - Each gift is its own item line priced at 0, and takes stock through `reduce_stock`. Out of stock returns 422 "Not enough stock", and the promotion use is given back.
  - A related bug: with "buy 2 get 1", the gift was added to the paid item line. The line read 3 × 500 while the order total stayed 1,000, because `update_total_amount` read a cached item list. Any per-item calculation, such as a return refund, would have treated the gift as paid.

### KI-032
**Discount codes can be applied to delivered or cancelled orders** · Medium

- **Where (before #62):** `apply_discount` and `remove_discount` in [order.rb](../app/models/order.rb) didn't check `status` or `payment_status`.
- **Reproduce:** the order owner calls `POST /orders/:id/apply_discount` on a `delivered` / `paid` order, or a `cancelled` one. Both got 200, and `total_amount` dropped after payment.
- **Fix direction:** allow applying or removing codes only while the order is `pending` and unpaid.
- **Fixed:** #62.
  - `Order#discount_editable?` allows changing the discount code or promotion only while the order is `pending` and unpaid, or after a failed payment. Anything else returns 422. The condition is re-checked under the order's lock.
  - The point about cancellation not giving back the code's use was split out as [KI-034](#ki-034).

### KI-033
**Offline payments: no refund through the API, `pending` payments never cleaned up** · Low

- **Refunds:** `PaymentMethod#supports_refunds?` covered only `stripe`, `paypal` and `wallet`. A completed cash-on-delivery or bank-transfer payment got 422 "Payment cannot be refunded", so refunds happened by hand outside the system with no record.
- **Stale payments:** when an order was cancelled, or paid another way, its `pending` offline payment stayed as it was. The `confirm` endpoint refused it (422 "Order cannot be paid"), but nothing moved it to `cancelled`.
- **Fix direction:**
  - Add a manual refund action: an admin records that the money was returned, and the payment becomes `refunded`.
  - When an order is cancelled, or another payment completes, move the order's `pending` offline payments to `cancelled`.
- **Partly fixed (#69):** cancelling an order moves its `pending` offline payments to `cancelled`. Still open at the time: the manual refund action, and `pending` payments on orders paid another way.
- **Fixed:** admins record a full refund paid outside the app with `POST /payments/:id/record_manual_refund`, which marks the payment `refunded`. When a payment completes, the order's other pending offline payments are cancelled. A data migration cancelled the pending offline payments left on paid, refunded or cancelled orders.

### KI-034
**Cancelling an order doesn't give back the discount use** · Low

- **Where:** [order_cancellation_service.rb](../app/services/orders/order_cancellation_service.rb) restocked, but didn't call `Discount#release_usage!` for the code the order held.
- **Consequence:** codes lost uses to cancelled orders. This is safe, as it never exceeds the limit, but a code allowing 100 uses could run out early.
- **Note:** split out of [KI-032](#ki-032).
- **Fix direction:** on cancellation, call `release_usage!` in the same transaction as the restock.
- **Fixed:** #69. Cancelling an order calls `release_usage!` in the same transaction as the restock.

### KI-035
**Running `db/seeds.rb` in production wipes all data and creates an admin with a known password** · High

- **Where (before #66):** [db/seeds.rb](../db/seeds.rb) started with `User.destroy_all`, `Order.destroy_all`, `Payment.destroy_all`…, then created `admin@example.com` / `password`.
- **Reproduce:** a spec loads the seed with `Rails.env` set to production. Existing customers are deleted, and `admin@example.com` can log in with `password`.
- **Why it hadn't happened before:** `db:prepare` seeds when it creates a new database, but the production Compose never got that far ([KI-013](#ki-013)). The KI-013 fix would have triggered it.
- **Fixed:** #66. The seed refuses to run in production unless `SEED_DEMO_DATA=true` is set, and prints why ([seeds_spec.rb](../spec/db/seeds_spec.rb)).

### KI-036
**`/health/all` always returns 500** · Low

- **Where (before #66):** the Sidekiq check in [okcomputer.rb](../config/initializers/okcomputer.rb) called `Sidekiq::Stats#busy`. Sidekiq 8 has no such method; the right one is `workers_size`.
- **Consequence:** the readiness check always failed in every environment, so it couldn't be used as a container healthcheck.
- **Fixed:** #66, with [health_checks_spec.rb](../spec/requests/health_checks_spec.rb).

### KI-037
**The whole payment methods API returns 500** · High

- **Where:** [payments/methods_controller.rb](../app/controllers/api/v1/payments/methods_controller.rb). Inside `Api::V1::Payments`, the bare constant `Payments::PaymentMethodService` names `Api::V1::Payments::PaymentMethodService`, which doesn't exist. Every action that called a service answered 500 `uninitialized constant`.
- **Reproduce:** `GET /api/v1/payments/methods` as any signed-in user. No spec called the controller, so nothing caught it; the N+1 spec of phase 1 did.
- **Hidden behind it:**
  - The controller called service methods that don't exist (`get_active_payment_methods`, `deactivate_payment_method`).
  - `validate_config` never loaded its payment method, wasn't limited to admins, and its service read a `status` column that doesn't exist.
  - Fee calculation and validation read `fee_percentage` and `fee_fixed_amount` instead of the `processing_fee_percentage` and `processing_fee_fixed` columns. Statistics computed a chargeback rate from a status that doesn't exist, and the controller expected a `success` key the statistics never returned.
  - The Swagger `PaymentMethod` schema described `payment_type` and `enabled` instead of `gateway_type` and `is_active`.
- **Fixed:**
  - The controller calls `::Payments::` services. `Payments::PaymentMethodService` only forwarded calls and is gone, with the statistics and connectivity methods nothing called.
  - `DELETE` deactivates the method instead of deleting it, so past payments keep it; the list shows active methods only. `validate_config` is admin only and answers `is_valid` with the list of problems. Fees come from `PaymentMethod#calculate_processing_fee`.
  - [payment_methods_spec.rb](../spec/requests/api/v1/payment_methods_spec.rb) covers every action against the corrected Swagger schemas.

### KI-038
**IDOR: anyone can read another user's addresses, wishlist items and comparisons** · High

- **Where:** `set_address` in [users/addresses_controller.rb](../app/controllers/api/v1/users/addresses_controller.rb), `set_wishlist` in [wishlists_controller.rb](../app/controllers/api/v1/products/wishlists_controller.rb) and `set_comparison` in [comparisons_controller.rb](../app/controllers/api/v1/products/comparisons_controller.rb) loaded the record by id alone. `show` had no further check.
- **Reproduce:** customer A calls `GET /api/v1/users/addresses/:id` with customer B's address id and gets 200 with B's name, street and phone number. The same works for `GET /api/v1/products/wishlists/:id` and `GET /api/v1/products/comparisons/:id`. Updating, deleting or setting a default answered 403, which still confirmed the record existed.
- **Found with it:**
  - `POST /api/v1/products/comparisons` always answered 500: `ProductComparison#product_ids_array=` created items before the comparison was saved. The `products` association also owns `product_ids=`, so the legacy `product_ids` column (NOT NULL) was never written.
  - `PATCH /api/v1/users/addresses/:id` refused a partial update ("Missing required fields") and reset `address_type` to `shipping` when it wasn't sent.
- **Fixed:**
  - The three lookups go through `current_user`'s association, so another user's record answers 404 on every action, and the hand-written 403 checks are gone.
  - A comparison builds its items and writes the legacy column directly; replacing its products runs in a transaction. Products come back in comparison order.
  - An address update is partial: the model validates the result, and a missing `address_type` keeps the current one.
  - [owner_scoped_records_spec.rb](../spec/requests/api/v1/owner_scoped_records_spec.rb); on the old code the three IDOR examples fail.

### KI-039
**Any customer can list every discount code; the admin discount API is mostly broken** · High

- **Where:** [discounts_controller.rb](../app/controllers/api/v1/discounts_controller.rb), [discount_policy.rb](../app/policies/discount_policy.rb), [discount_validator.rb](../app/validators/discount_validator.rb), [discount_service.rb](../app/services/discounts/discount_service.rb).
- **Reproduce:**
  - Any signed-in customer calls `GET /api/v1/discounts` and gets every code, including inactive codes and codes meant for one campaign. `GET /api/v1/discounts/:id` works the same way.
  - `POST /api/v1/discounts` answered 422 ("Applies to is not included in the list") unless `applies_to` was sent, rejected a free-shipping discount with value 0, and answered 500 when `value` was missing.
  - `PATCH /api/v1/discounts/:id` required every field: renaming a discount answered 422 with eight errors.
  - `POST /api/v1/discounts/:id/generate_codes` always answered 422: the coupons were created without `discount_amount`.
  - `POST /api/v1/discounts/validate` called a valid free-shipping code invalid ("No discount applicable").
  - The Swagger docs described other field names (`discount_value`, `active`) and other parameters (`count`, `prefix`).
- **Fixed:**
  - Listing and reading discounts is admin only. Customers check a code they were given with `validate`.
  - The validator defaults `applies_to` to `all`, accepts 0 for free shipping, accepts a lower-case code, and on update checks the params merged over the current values.
  - `create`, `update` and `show` answer `{ discount: … }` through `DiscountSerializer`. `generate_codes` creates all codes or none and answers 201. Statistics answer `remaining_usage: null` instead of `"Unlimited"` when there is no limit.
  - Swagger rewritten from the code; [discounts_spec.rb](../spec/requests/api/v1/discounts_spec.rb) covers every action.

### KI-040
**Generated coupon codes cannot be redeemed** · Medium

- **Where:** `generate_codes` in [discounts_controller.rb](../app/controllers/api/v1/discounts_controller.rb) creates `Coupon` rows; nothing else reads them.
- **Reproduce:** generate a code for a discount, then send it to `POST /api/v1/discounts/validate` or `POST /api/v1/orders/:id/apply_discount`: both answer "Invalid discount code", because they only look up `Discount.code`.
- **Fixed:** [redeemable_code.rb](../app/services/discounts/redeemable_code.rb) finds both kinds of code, for `validate`, `apply_discount` and the checkout.
  - A coupon works for one order, and also counts as one use of its discount. Removing it, switching codes or cancelling the order gives both back.
  - A coupon issued to a user works for that user only.
  - Answers show the coupon's code, never the discount's own, which could be used many times.
  - [coupon_codes_spec.rb](../spec/requests/api/v1/coupon_codes_spec.rb), and a concurrency spec in [usage_limit_concurrency_spec.rb](../spec/models/usage_limit_concurrency_spec.rb).

### KI-041
**Admin updates of products, brands, categories and promotions require every field** · Medium

- **Where:** the `update` actions of [products_controller.rb](../app/controllers/api/v1/products/products_controller.rb), [brands_controller.rb](../app/controllers/api/v1/brands_controller.rb), [categories_controller.rb](../app/controllers/api/v1/categories_controller.rb) and [promotions_controller.rb](../app/controllers/api/v1/promotions_controller.rb) checked the params with the same validator as `create`.
- **Reproduce:** `PATCH /api/v1/products/:id` with `{ "product": { "price": 12 } }` answers 422 with eight errors ("Name can't be blank", "Brand can't be blank", …). The same happens for a brand, a category or a promotion.
- **Found with it:**
  - `POST /api/v1/products/:id/upload_image` without a file answered 200 "Image uploaded successfully" and attached nothing.
  - `GET /api/v1/notifications?start_date=yesterday&end_date=…` answered 500.
  - Product create and update answered `data.success` inside `data`; so did the stock alert list.
  - The Swagger docs of products, notifications, stock alerts, shipping and tax described fields the API doesn't return (for example `enabled` and `last_triggered_at` on stock alerts, `user_id` on notifications) and numbers as strings.
- **Fixed:**
  - [params_validator.rb](../app/validators/params_validator.rb): a validator built with `.for(record, params)` checks the params merged over the record's current values, so an update only sends what changes. All five params validators use it.
  - An upload without an image file answers 422. A date that isn't `YYYY-MM-DD` answers 422.
  - Swagger rewritten from the code for these endpoints. Contract specs: [products_spec.rb](../spec/requests/api/v1/products_spec.rb), [brands_spec.rb](../spec/requests/api/v1/brands_spec.rb), [categories_spec.rb](../spec/requests/api/v1/categories_spec.rb), [notifications_spec.rb](../spec/requests/api/v1/notifications_spec.rb), [stock_alerts_spec.rb](../spec/requests/api/v1/stock_alerts_spec.rb), [shipping_and_tax_spec.rb](../spec/requests/api/v1/shipping_and_tax_spec.rb).

### KI-042
**Updating the profile changes nothing; uploading or removing an avatar always fails** · High

- **Where:** [users/profile_controller.rb](../app/controllers/api/v1/users/profile_controller.rb), [profile_avatar_service.rb](../app/services/users/profile_avatar_service.rb), [user.rb](../app/models/user.rb).
- **Reproduce:**
  - `PATCH /api/v1/users/profile` with `{ "profile": { "first_name": "Bob" } }` answers 200 and the profile is unchanged: the controller read `profile_params[:profile]`, one level too deep, so the service always got no fields. An invalid phone number also answered 200.
  - `POST /api/v1/users/profile/avatar` answers 422 "undefined method 'attach' for nil" and `DELETE` answers 422 "undefined method 'purge' for nil": `User` had a never-written `avatar` string column and no Active Storage attachment.
- **Fixed:**
  - The update passes the permitted fields (now including `date_of_birth` and `name`) and changes only those; invalid values answer 422.
  - `User has_one_attached :avatar`; a migration drops the `users.avatar` column. Uploads accept JPEG, PNG, GIF and WebP up to 5 MB; removing a missing avatar answers 422.
  - Every profile action answers `{ profile: ... }`, as the Swagger docs said. `GET` used to answer the profile directly in `data`.
  - `ProfileService` and `ProfilePreferencesService`, which no route reached, are removed.
  - [profile_spec.rb](../spec/requests/api/v1/profile_spec.rb).

### KI-043
**Reviews can never be approved and expose every reviewer's email** · High

- **Where:** [reviews_controller.rb](../app/controllers/api/v1/products/reviews_controller.rb), [product_review.rb](../app/models/product_review.rb), [product_review_policy.rb](../app/policies/product_review_policy.rb).
- **Reproduce:**
  - Every new or edited review is `pending`, the lists only show `approved` reviews, and no endpoint changes the status: no review ever appears.
  - `GET /api/v1/products/reviews` answers each author's email to any signed-in user.
  - A reviewer sends `verified_purchase: true` and gets the badge without buying the product.
  - `POST /api/v1/products/reviews/:id/helpful` adds one each time it is called, by anyone, the author included; `DELETE` on the same path adds one too.
  - `GET /api/v1/products/reviews/:id` shows anyone's pending or rejected review.
- **Fixed:**
  - `PATCH /api/v1/products/reviews/:id/moderate` (admin) approves or rejects a review and notifies the author. Admins list the moderation queue with `?status=pending`.
  - Reviews show the author's id and name only.
  - `verified_purchase` is set when the author received the product in a delivered order, and is no longer accepted from the request.
  - New `product_review_votes` table: one helpful vote per user and review, not on one's own review nor on a review that isn't approved. `DELETE …/helpful` takes the vote back; `helpful_count` is its counter cache.
  - Reviews load through `ProductReviewPolicy::Scope`: another customer's review that isn't approved answers 404.
  - Swagger rewritten from the code; [reviews_spec.rb](../spec/requests/api/v1/reviews_spec.rb).

### KI-044
**Email verification answers the password hash; a password change leaves other sessions signed in** · High

- **Where:** `verify_email`, `password_change` and `resend_verification` in [auth_controller.rb](../app/controllers/api/v1/auth_controller.rb).
- **Reproduce:**
  - `GET /api/v1/auth/verify_email?token=…` rendered the whole `User` record: `password_digest` (the bcrypt hash), `token_version` and the rest of the row.
  - After `POST /api/v1/auth/password/change`, tokens issued before it kept working, so a stolen session survived the password change. Password reset already revoked them.
  - `POST /api/v1/auth/resend_verification` answered 404 "User not found" or 422 "already verified", which tells anyone whether an address has an account. Password reset already answered the same in every case.
- **Fixed:**
  - `verify_email` answers the user through `UserSerializer` (id, name, email, role, timestamps).
  - A password change raises `token_version`, which signs out every session, and answers a new token pair for the current device.
  - `resend_verification` answers the same 200 whatever the address, and only sends the email to an unverified account.
  - [auth_spec.rb](../spec/requests/api/v1/auth_spec.rb) covers every auth endpoint against the Swagger schemas.

### KI-045
**Tax uses the wrong rate, or none, when a country has regional or category rates** · Medium

- **Where:** [tax_calculator_service.rb](../app/services/tax/tax_calculator_service.rb).
- **Reproduce:**
  - With one country-wide US rate, a destination with a region (`region=TX`) answers "No tax rate found": only that region's own rates were read. Saved addresses usually have a state, so the checkout would hit this.
  - Without a region, any region's rate could be picked.
  - An item without a rate of its own was taxed at another category's rate.
- **Fixed:** each item takes the most specific rate that applies to it: its category, then the region, then the country-wide rate. An item no rate applies to is not taxed. [tax_calculator_service_spec.rb](../spec/services/tax/tax_calculator_service_spec.rb).

### KI-046
**A free-shipping code with no use left still validates** · Low

- **Where:** `validate_discount_code` in [discount_service.rb](../app/services/discounts/discount_service.rb).
- **Reproduce:** `POST /api/v1/discounts/validate` with a free-shipping code whose `used_count` equals its `usage_limit` answers that it is valid. Other types were refused only because their amount came out as zero.
- **Fixed:** every type answers "Discount usage limit reached". Covered by [checkout_spec.rb](../spec/requests/api/v1/checkout_spec.rb).

### KI-047
**After one partial refund the rest of a payment is never refunded** · High

- **Where:** `refund_payment` in `payment_processing_core_service.rb`, and [order_refund_service.rb](../app/services/payments/order_refund_service.rb). Both looked only at `completed` payments, and a partial refund makes the payment `partially_refunded`.
- **Reproduce:**
  - Refund a part of an order's payment, then cancel the order: it is cancelled and answers success, but the rest of the money stays with the shop.
  - Complete a second return of the same order: it is marked completed, and nothing is refunded.
  - A second `POST /payments/:id/refund` answers 422.
  - Refunds took no lock, so two sent together could both go through and give back more than was paid.
- **Fixed:** each refund is a row in `refunds`, and a payment can be refunded until its amount is used up ([refund_service.rb](../app/services/payments/refund_service.rb)). The amount is checked under the order's lock. `POST /payments/:id/refund` requires an `Idempotency-Key`, because a repeated request could now pay twice. [refunds_spec.rb](../spec/requests/api/v1/refunds_spec.rb), [refund_concurrency_spec.rb](../spec/models/refund_concurrency_spec.rb).
- **Existing data:** the migration copies earlier refunds. Orders cancelled, or returned a second time, before this fix may still be owed money. This lists the candidates; check each one:
  - `Payment.partially_refunded.joins(:order).where(orders: { status: 'cancelled' })`
  - `ReturnRequest.completed.where(return_type: 'refund').group(:order_id).having('COUNT(*) > 1').count`

### KI-048
**The same item can be returned several times** · Medium

- **Where:** `quantity_not_exceeding_order_item` in [return_item.rb](../app/models/return_item.rb) compared each return with the ordered quantity, ignoring the item's other returns.
- **Reproduce:** request a return for the full quantity of an item twice. Both are accepted, and completing both restocks the item twice. With KI-047 fixed, it would also refund it twice.
- **Fixed:** the quantity in the item's other returns counts, except rejected and cancelled ones. The order is locked while a return is created. [returns_spec.rb](../spec/requests/api/v1/returns_spec.rb).
