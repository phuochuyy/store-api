# 05 · Testing

> Latest result (2026-12-11): 1042 examples, 0 failures, 5 pending (Elasticsearch), on PostgreSQL

Every file in `spec/` is tracked by git. Before #47, `.gitignore` silently hid new specs and factories ([KI-020](../known-issues.md#ki-020)). Now `bin/check-gitignore` runs in CI and in `bin/ci` to keep that from coming back.

## Tools
- RSpec, FactoryBot, shoulda-matchers, database_cleaner.
- rswag-specs for OpenAPI contract tests.
- SimpleCov for coverage, only when `COVERAGE=true` is set.
- Helpers in [spec/support/](../../spec/support/):
  - `auth_headers(user)` builds an `Authorization: Bearer …` header ([jwt_helper.rb](../../spec/support/jwt_helper.rb)).
  - `redis_helper.rb` supports tests that use Redis.
- Bullet, in every spec ([bullet.rb](../../spec/support/bullet.rb), [config/environments/test.rb](../../config/environments/test.rb)): an N+1 query or an eager load that is never used raises, so the spec fails and the message names the association to add or remove. Bullet only sees an N+1 when a list holds more than one record, so a new list endpoint also belongs in [list_queries_spec.rb](../../spec/requests/list_queries_spec.rb), which fills every table with a few related records.

## Common commands
```bash
bundle exec rspec                                   # everything, on PostgreSQL
bundle exec rspec spec/models/order_spec.rb:42      # one test by line
COVERAGE=true bundle exec rspec                     # the whole suite with coverage (as CI runs it); see coverage/index.html
ELASTICSEARCH_URL=http://localhost:9200 bundle exec rspec spec/services/products/elasticsearch_search_spec.rb
```

## Layout and coverage

| Folder | Files | Examples (approx.) | Contents |
|---|---|---|---|
| `spec/controllers/` | 6 | 224 | auth, orders, payments; the authentication and authorization concerns; the v1 controller inheritance check |
| `spec/models/` | 7 | 218 | order, payment, product, user, jwt_blacklist_token; concurrency specs for stock (stock_concurrency) and code usage (usage_limit_concurrency) |
| `spec/services/` | 9 | 156 | `auth/*`, `auth/jwt/*`, `discounts/promotion_service`, text search, Elasticsearch search |
| `spec/policies/` | 1 | 79 | every admin-only action and every policy scope |
| `spec/requests/` | 31 | 360 | rswag contract specs for products, brands, categories, carts, orders, order items, payments, payment methods, product variants, addresses, returns, promotions, discounts, notifications, stock alerts, shipping, tax and the user profile; the end-to-end order flow (order_lifecycle); token revocation with real tokens (auth_revocation); discount codes on orders (order_discounts); payments with every `gateway_type` (payment_gateways); promotion gifts; refunds; payment webhooks; statistics; owner-only records (owner_scoped_records); review authorization; N+1 detection on every list endpoint (list_queries); route coverage of the Swagger docs (api_documentation); health checks |
| `spec/lib/` | 1 | 4 | Sentry's sensitive-data scrubbing, with events going through the SDK's real pipeline |
| `spec/db/` | 1 | 1 | The seed doesn't run in production ([KI-035](../known-issues.md#ki-035)) |

- **Latest coverage:** 79.45% of lines and 56.74% of branches (2026-12-11), measured with the whole app eager loaded, as CI does.
  - Before 2026-11-26, local runs measured without eager loading, so they showed only 49.43%. Before phase 0, with that old measurement, it was 37.42% and 25.81%.
  - Now, when `COVERAGE=true` is set, the test environment eager loads the app ([test.rb](../../config/environments/test.rb)), so local and CI numbers match. The small remaining difference comes from the Elasticsearch specs, which only run on CI.
- **Minimum threshold:** 78% of lines and 55% of branches, configured in [spec_helper.rb](../../spec/spec_helper.rb). It is a ratchet: whenever coverage rises, raise the threshold with it, never lower it.
  - The threshold covers the whole app, so running a single spec file with `COVERAGE=true` fails. Only enable coverage for the full suite.

**Still thin:**
- **Contract specs:** auth, reviews, wishlists, comparisons, user addresses, statistics and payment webhooks have request specs but none that checks the response schema.
- **Models:** 30 of the 33 models have no model spec, including ReturnRequest, Discount, Coupon, Promotion, StockAlert; request specs cover them indirectly.
- **Services:** most Orders, Payments, Discounts, Returns, StockAlerts, Shipping and Tax services are covered only through request specs.

Most bugs in [known-issues.md](../known-issues.md) sit exactly in these untested areas.

## Writing contract-style request specs (recommended for every new endpoint)
Examples to follow:
- [carts_spec.rb](../../spec/requests/api/v1/carts_spec.rb): the basic pattern.
- [returns_spec.rb](../../spec/requests/api/v1/returns_spec.rb): checks **three roles** (owner, another customer, admin) and asserts the data is unchanged after a 403/404.
- [product_variants_spec.rb](../../spec/requests/api/v1/product_variants_spec.rb): responses whose `data` is an array or an object.

```ruby
require 'swagger_helper'

RSpec.describe 'Brands API', type: :request do
  extend ContractSchemas
  let(:admin) { create(:user, :admin) }
  let(:Authorization) { auth_headers(admin)['Authorization'] }

  path '/api/v1/brands' do
    post 'Create brand' do
      tags 'Brands'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      response '201', 'created' do
        let(:body) { { brand: { name: 'Nokia' } } }
        schema envelope({ brand: ref('Brand') })   # the schema must exist in swagger/v1/components/schemas.yaml
        run_test!
      end

      response '403', 'customer forbidden' do
        let(:Authorization) { auth_headers(create(:user))['Authorization'] }
        let(:body) { { brand: { name: 'Nokia' } } }
        schema ref('ErrorResponse')
        run_test!
      end
    end
  end
end
```

**Every endpoint needs at least these cases:**
- 2xx on success.
- 401 without a token.
- 403 for the wrong role, **and** 403 or 404 when accessing someone else's resource (IDOR, see [KI-004](../known-issues.md#ki-004)).
- 422 for invalid input.

## Concurrency specs
[stock_concurrency_spec.rb](../../spec/models/stock_concurrency_spec.rb) is the pattern for testing `with_lock` with several threads. [usage_limit_concurrency_spec.rb](../../spec/models/usage_limit_concurrency_spec.rb) uses the same approach for the discount and promotion usage counters ([KI-010](../known-issues.md#ki-010)). One more such spec is worth writing for cancelling an order twice.
