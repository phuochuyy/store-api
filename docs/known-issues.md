# Known issues

A log of bugs found while working on the project. The code, specs and commits refer to them as `KI-xxx`.

**Severity**

- **Critical:** a customer can act as an admin, or corrupt money or stock.
- **High:** a data leak, money lost, or a feature that does not work at all.
- **Medium:** wrong behaviour, or a hole that needs special conditions.
- **Low:** consistency, documentation, dead code.

## Open

- **KI-056, Low.** `POST /api/v1/auth/register` also accepts the fields inside a `user` object, but always answers 400 to it: `params.expect(user: [permitted_params])` in `AuthController#user_params` asks for a list of users. The documented form, without `user`, works.

To add one, take the next number and describe here where the bug is, how to reproduce it and what it causes. Once it is fixed, move it to the table below. Keep the row: its number is used elsewhere.

## After deploying the KI-047 fix

Before the fix, an order that was cancelled or returned a second time after a partial refund kept money it owed the customer. These list the orders to check by hand:

```ruby
Payment.partially_refunded.joins(:order).where(orders: { status: 'cancelled' })
ReturnRequest.completed.where(return_type: 'refund').group(:order_id).having('COUNT(*) > 1').count
```

## Fixed

The cause and the fix are described in the pull request, or in the history of this file: `git log -p -S'### KI-012' -- docs/known-issues.md`.

| ID | Severity | Problem | Fixed in |
|---|---|---|---|
| KI-001 | Critical | A customer approves/rejects/completes their own return request | #48 |
| KI-002 | High | The whole variants and addresses API returns 500 | #49 |
| KI-003 | High | `authorize!` doesn't stop the action; passing a class always gives 403 | #48 |
| KI-004 | High | IDOR: anyone can see another user's payment | #52 |
| KI-005 | High | IDOR + crash in the order items controller | #52 |
| KI-006 | High | MySQL/Aurora: logout cannot revoke tokens (JWT > 255 characters) | #55 |
| KI-007 | High | A `paid` order cannot be confirmed/shipped (stuck status) | #53 |
| KI-008 | Medium | An admin `PATCH` sets any order/payment `status`, bypassing the state machine | #53 |
| KI-009 | Low | Sentry doesn't filter passwords/tokens (`before_send` overwritten) | #56 |
| KI-010 | Medium | Discount usage limits are never enforced | #58 |
| KI-011 | Medium | Payment webhooks: no route, fake signature check, a missing column | #70 |
| KI-012 | Medium | Completing a return / cancelling an order doesn't refund | #69 |
| KI-013 | Medium | `docker-compose.prod.yml` cannot connect to the database | #66 |
| KI-014 | Low | Dashboard revenue includes cancelled orders | #82 |
| KI-015 | Low | Swagger drift: yaml 88 paths, json 59 paths | #85 |
| KI-016 | Low | The JWT blacklist "fails open" when both Redis and the database fail | #83 |
| KI-017 | Low | Dead code and duplicated layers | #84, #90 |
| KI-018 | Low | Authorization and pagination done in several different ways | #84, #89 |
| KI-019 | Low | `make docs` calls a rake task that doesn't exist | #85 |
| KI-020 | Medium | `.gitignore` ignores every new spec, keeping only whitelisted files | #47 |
| KI-021 | High | Ruby 3.4.5 is affected by CVE-2026-132825 (possible RCE) | #46 |
| KI-022 | Medium | `POST /addresses/validate` reports every address as valid | #49 |
| KI-023 | Low | Reloading the schema on MySQL | Obsolete: PostgreSQL only |
| KI-024 | Medium | Admin edits to order items don't update stock, even on delivered orders | #67 |
| KI-025 | High | Paying by `bank_transfer` / `cash_on_delivery` / `wallet` always fails | #60 |
| KI-026 | Low | `shipping_status` returns `not_shipped` for delivered orders | #82 |
| KI-027 | Medium | Confirming an order counts its reserved stock twice: an order that buys the last units cannot be confirmed | #53 |
| KI-028 | Low | CI: the Elasticsearch spec sometimes fails with "index already exists" | #82 |
| KI-029 | Low | "Log out every session" misses tokens issued in the same second as the logout | #83 |
| KI-030 | High | `POST /promotions/:id/apply` always returns 500; neither `apply` nor `applicable` checks the order owner | #62 |
| KI-031 | Medium | A gift promotion adds an order item without taking stock | #68 |
| KI-032 | Medium | Discount codes can be applied to delivered or cancelled orders | #62 |
| KI-033 | Low | Offline payments: no refund through the API, `pending` payments never cleaned up | #69, #86 |
| KI-034 | Low | Cancelling an order doesn't give back the discount use | #69 |
| KI-035 | High | Running `db/seeds.rb` in production wipes all data and creates an admin with a known password | #66 |
| KI-036 | Low | `/health/all` always returns 500, because the Sidekiq check calls a method that doesn't exist | #66 |
| KI-037 | High | The whole payment methods API returns 500 | #91 |
| KI-038 | High | IDOR: anyone can read another user's addresses, wishlist items and comparisons | #92 |
| KI-039 | High | Any customer can list every discount code; the admin discount API is mostly broken | #94 |
| KI-040 | Medium | Generated coupon codes cannot be redeemed | #113 |
| KI-041 | Medium | Admin updates of products, brands, categories and promotions require every field | #95 |
| KI-042 | High | Updating the profile changes nothing; uploading or removing an avatar always fails | #96 |
| KI-043 | High | Reviews can never be approved and expose every reviewer's email | #102 |
| KI-044 | High | Email verification answers the password hash; a password change leaves other sessions signed in | #104 |
| KI-045 | Medium | Tax uses the wrong rate, or none, when a country has regional or category rates | #110 |
| KI-046 | Low | A free-shipping code with no use left still validates | #110 |
| KI-047 | High | After one partial refund the rest of a payment is never refunded | #116 |
| KI-048 | Medium | The same item can be returned several times | #116 |
| KI-049 | Medium | Cancelling an order or completing a return several times at once restocks the items each time | #118 |
| KI-050 | Medium | Confirming, shipping or delivering an order, or withdrawing a return, undoes a change made at the same moment, such as a cancellation | #121 |
| KI-051 | High | Deleting a brand or category deletes its products, and their lines in orders customers have placed | #125 |
| KI-052 | Medium | After deleting a variant that was ordered, cancelling the order restocks the product instead | #125 |
| KI-053 | Low | About one run of the demo seed in twelve stops halfway, on a stock adjustment of 0 | #132 |
| KI-054 | Low | The log line of a request has no `request_id` field, although the documentation says so | #133 |
| KI-055 | Medium | The log holds the email address of everybody who signs up or in, and of failed attempts | #133 |
| KI-057 | High | Error tracking never hears of a 500, nor of an exception a service turns into an answer | #135 |
| KI-058 | Medium | A service that rescues an unexpected exception shows its message to the client, such as SQL or the address of the database | #136 |
| KI-059 | Medium | The product search reads every product, seven times with facets: a quarter of a second for 10,000 products | #137 |
| KI-060 | Medium | Guests see products, but get 401 for their variants and reviews, and for brands and categories | #138 |
| KI-061 | Medium | An administrator who changes a stock overwrites what was sold since they opened the page | #143 |
| KI-062 | Low | A return is completed even when its items could not be put back in stock | #143 |
| KI-063 | Medium | A refresh token that was used works again when a `=` is added to it | #144 |
| KI-064 | Medium | Several requests at once with the same refresh token all get new tokens | #144 |
| KI-065 | Low | Exchanging a refresh token succeeds even when it could not be revoked, so it works again | #144 |
| KI-066 | Medium | An image built on a developer's machine contains the secrets in `config/application.yml` and the uploaded files | #145 |
| KI-067 | Low | A request that is not valid JSON, or that contains a null character, gets a 500 instead of a 400. So does an unreadable form at sign-in | #146 |
| KI-068 | Medium | Passwords can be guessed without limit: the limit per email ignores JSON, `/auth/login.json` escapes the one per address too. Password resets have no limit at all | #146 |
| KI-069 | High | Anybody can store files of any size in the shop without signing in, through `/rails/active_storage/direct_uploads` | #148 |
