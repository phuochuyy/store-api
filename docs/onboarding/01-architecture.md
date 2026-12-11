# 01 · Architecture and code conventions

> Updated as of commit: `15319f3`

## Overview
- **Store API** is a JSON API (Rails 8.1, `api_only` mode) for a phone shop.
- Every endpoint lives under `/api/v1`, except three groups: `/api-docs` (API documentation), `/health` (OkComputer) and `/track/:tracking_number` (public order tracking).
- The architecture is a **single-database monolith**. Business logic lives in service objects, split by domain in `app/services/<domain>/`.

```mermaid
flowchart LR
  C[Client] -->|HTTP + Bearer JWT| RA[Rack::Attack<br/>rate limit]
  RA --> R[routes.rb]
  R --> CT[Controller<br/>app/controllers/api/v1]
  CT -->|before_action| AU[Api::Authentication<br/>JWT → current_user]
  CT -->|before_action| AZ[Policy<br/>authorize! / policy_scope]
  CT --> V[Validator<br/>app/validators]
  CT --> S[Service<br/>app/services/&lt;domain&gt;]
  S --> M[(Models / DB)]
  S --> SE[Serializer<br/>app/serializers]
  S -.->|perform_later| J[Sidekiq jobs]
  S -.-> ES[(Elasticsearch<br/>optional)]
  CT --> RS[render_success / render_error]
```

## Layers

| Layer | Responsibility | Do | Don't |
|---|---|---|---|
| **Controller** | Takes params, calls validators/services, renders | Strong params with `params.expect(...)` | Write queries or business logic |
| **Validator** ([app/validators/](../../app/validators/)) | Checks input before it reaches a service | Return `valid?` and `errors` | Write to the database |
| **Policy** ([app/policies/](../../app/policies/)) | Who may do what, based on `BasePolicy` (`admin?`, `authenticated?`) | Check ownership too | — |
| **Service** ([app/services/](../../app/services/)) | Business logic, transactions, coordinating several models | Return a Hash `{ success:, ... }` or `{ success: false, errors: [...] }` | Render responses |
| **Serializer** ([app/serializers/](../../app/serializers/)) | Turns a model into a JSON Hash (plain Ruby, `as_json`) | — | N+1 queries: preload what the serializer reads (`Product.with_listing_associations`, `Brand.with_products_count`); Bullet fails the spec otherwise |
| **Model** | Associations, validations, scopes, small callbacks | — | Call into other domains through callbacks (this happens today; see coupling in [02](02-domain-map.md)) |

Read the Brand flow first, as it is the simplest:
1. [brands_controller.rb](../../app/controllers/api/v1/brands_controller.rb)
2. [brand_validator.rb](../../app/validators/brand_validator.rb)
3. [brand_service.rb](../../app/services/brands/brand_service.rb)
4. [brand_serializer.rb](../../app/serializers/brand_serializer.rb)
5. [brand_policy.rb](../../app/policies/brand_policy.rb)

## Controller inheritance and concerns

```
ActionController::API
└── ApplicationController        include ErrorHandling; render_success / render_error
    └── Api::BaseController      include Api::Authentication (before_action authenticate_user!)
        │                        include Api::Authorization (authorize!, policy_scope)
        │                        include Common::Pagination, Common::Filtering
        └── Api::V1::BaseController
            └── the v1 controllers
```

- **A new controller must inherit from `Api::V1::BaseController`.** [controller_inheritance_spec.rb](../../spec/controllers/api/v1/controller_inheritance_spec.rb) fails otherwise, because inheriting from `ApplicationController` makes every request return 500 ([KI-002](../known-issues.md#ki-002)). Only `HealthController` is exempt, since the health check must answer without a token.
- **Public endpoints** use `skip_before_action :authenticate_user!`. Examples: `auth_controller`, `orders#track`.
- **[ErrorHandling](../../app/controllers/concerns/error_handling.rb):**
  - Rails matches `rescue_from` handlers **from the last declared to the first**, so the `StandardError` catch-all must be declared first.
  - `RecordNotFound` → 404, `RecordInvalid` → 422, `ParameterMissing` → 400.
- **[Api::Authorization](../../app/controllers/concerns/api/authorization.rb):** authorization goes through the policies in [app/policies](../../app/policies), and only through them ([KI-018](../known-issues.md#ki-018)).
  - `authorize!(action, resource)` in a `before_action`. When access is denied it **raises** `NotAuthorizedError`, and `rescue_from` returns 403, so the action stops at once ([KI-003](../known-issues.md#ki-003)). There is no need for `return if performed?`, so don't add it.
  - `resource` is a record, a class (for an action without a record yet, or one checked before the lookup: `authorize! :create, ProductVariant`), or a symbol for a policy without a model (`authorize! :sales, :statistics`).
  - Admin-only actions are declared in the policy with `admin_actions :confirm, :ship`. Denying one answers "Admin access required".
  - `policy_scope(Order)` gives the records the user may reach: everything for admins, the customer's own records otherwise. Load records that belong to a customer through it, so another customer's record answers 404 rather than 403 and its existence is not confirmed.
  - Records only their owner ever reaches, admins included (cart, wishlist item, comparison, address, notification), load through `current_user`'s association: `current_user.user_addresses.find_by(id:)`. Never load them by id alone ([KI-038](../known-issues.md#ki-038)).

## Response format (keep it)

```json
{ "success": true,  "data": { ... }, "message": "Brands retrieved successfully" }
{ "success": false, "message": "Validation failed", "errors": ["Name can't be blank"] }
```

- **Pagination:** use [`Common::Pagination`](../../app/controllers/concerns/common/pagination.rb) (`paginate` and `pagination_meta`), which caps `per_page` at 100. Every list endpoint and service uses it; services `extend Common::Pagination`.

## Authentication (JWT)
- **Config** ([config.rb](../../app/services/auth/jwt/config.rb)): HS256, signed with `JWT_SECRET_KEY`, falling back to `secret_key_base`.
- **Lifetimes:** access tokens 30 minutes, refresh tokens 7 days. The `type` claim is one of `access`, `refresh`, `password_reset`, `email_verification`.
- **Revoking tokens:** two storage layers.
  - The `jwt_blacklist_tokens` table is the source of truth. It stores the token's SHA-256 (`token_digest`), never the raw token (#55).
  - Redis ([cache_service.rb](../../app/services/auth/jwt/cache_service.rb)) caches revoked tokens by SHA-256. Logging out of every session increments `users.token_version` in PostgreSQL.
- **Flow:** `AuthController` → [`Auth::AuthService`](../../app/services/auth/auth_service.rb) → the `Jwt::*` services. `Api::Authentication` calls `TokenValidationService.authenticate` on each request.
- **Roles:** `users.role` has two values, `admin` and `customer`.

## Required conventions
1. **Use PostgreSQL** in development, test and production.
   - Text search goes through [`Search::Like`](../../app/services/search/like.rb); **don't write `ILIKE`**.
   - Columns holding long strings (tokens, URLs) use `text` or store a digest ([KI-006](../known-issues.md#ki-006)).
2. **Stock changes must go through `Product#reduce_stock` / `add_stock` or the matching variant methods.** They use `with_lock` ([product.rb:88](../../app/models/product.rb)) and record a `StockMovement`. A concurrency spec lives in `spec/models/stock_concurrency_spec.rb`.
3. **Code style:** RuboCop, single quotes, at most 120 characters per line. Run `bin/rubocop -a`.
4. **Git:**
   - Branch names: `feat/…`, `fix/…`, `ci/…`, `chore/…`, `docs/…`.
   - Commits follow Conventional Commits: `feat(search): …`, `fix(stock): …`.
   - Before opening a PR, run `bin/ci` to check the same things CI does.

## Adding a new resource (checklist)
1. Migration. Re-check convention 1 above.
2. Model with validations, plus a factory in `spec/factories/`.
3. Policy: add the owner dimension if the data belongs to individual users.
4. Validator and service: the service returns a Hash with `success`/`errors`.
5. Serializer.
6. Controller inheriting from `Api::V1::BaseController`, calling its policy in a `before_action`; then add it to `routes.rb`.
7. Request specs with rswag using `ContractSchemas`, with at least the 200, 401, 403 and 422 cases for each endpoint. Update `swagger/v1/paths/*.yaml` and `components/schemas.yaml`, then run `bin/rails swagger:merge`.
8. Run `bin/ci`.

## Folders you rarely need to touch
- `lib/tasks/`: the swagger tasks (`swagger:merge`, `swagger:validate`, `swagger:stats`).
- `config/initializers/`: configuration for Rack::Attack, Sentry, lograge, searchkick, sidekiq, okcomputer, CORS. See [04](04-infra-and-ops.md).
