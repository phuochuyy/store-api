# Contributing

## Workflow

1. Branch from `main`: `feat/…`, `fix/…`, `chore/…`, `ci/…` or `docs/…`.
2. Commit with [Conventional Commits](https://www.conventionalcommits.org/): `fix(stock): …`. Mark a breaking API change with `!`.
3. Update the docs and Swagger in the same PR.
4. Run `bin/ci`, then open the PR.

A bug fix comes with a spec that fails without it. If the bug cannot be fixed right away, add it to [known-issues.md](known-issues.md).

## Add an endpoint

1. **Migration**, if needed: see [change the schema](#change-the-schema).
2. **Model** with its validations, and a factory in `spec/factories/`.
3. **Policy.** If the records belong to customers, give it a `Scope`.
4. **Validator and service.** The service answers `{ success: true, ... }` or `{ success: false, error: }`.
5. **Serializer.**
6. **Controller** inheriting from `Api::V1::BaseController`, with `authorize!` in a `before_action`, and its route.
7. **Swagger** and **request specs**, as described below.

[architecture.md](architecture.md) explains what belongs in each layer.

Inside `Api::V1::Payments` or `Api::V1::Orders`, write `::Payments::RefundService` with the leading `::`. Without it Ruby looks for the service in the controller's own namespace.

## Update Swagger

The source is hand-written YAML; `swagger.json` is generated from it.

1. Describe the endpoint in `swagger/v1/paths/`, and its data in `swagger/v1/components/schemas.yaml`.
2. Reference both in `swagger/v1/swagger.yaml`.
3. Run `bin/rails swagger:merge`, and commit `swagger.json` too.

[api_documentation_spec.rb](../spec/requests/api/v1/api_documentation_spec.rb) fails when a route is not documented.

## Write specs

```bash
bundle exec rspec                                 # everything
bundle exec rspec spec/models/order_spec.rb:42    # one example
COVERAGE=true bundle exec rspec                   # with coverage, as CI runs it
ELASTICSEARCH_URL=http://localhost:9200 bundle exec rspec   # with the Elasticsearch specs
(cd services/notifications && bundle exec rspec)  # the notification service
```

**Every endpoint gets a contract spec** that checks its responses against the Swagger schemas. Cover at least:

- success
- 401 without a token
- 403 for the wrong role, or 404 for someone else's record. Check that nothing changed in the database
- 422 for invalid input

Start from [carts_spec.rb](../spec/requests/api/v1/carts_spec.rb), or from [returns_spec.rb](../spec/requests/api/v1/returns_spec.rb) when several roles are involved:

```ruby
require 'swagger_helper'

RSpec.describe 'Brands API', type: :request do
  extend ContractSchemas

  let(:Authorization) { auth_headers(create(:user, :admin))['Authorization'] }

  path '/api/v1/brands' do
    post 'Create a brand' do
      tags 'Brands'
      security [{ bearerAuth: [] }]
      consumes 'application/json'
      parameter name: :body, in: :body, schema: { type: :object }

      response '201', 'created' do
        let(:body) { { brand: { name: 'Nokia' } } }
        schema envelope({ brand: ref('Brand') })
        run_test!
      end
    end
  end
end
```

**New list endpoint:** add it to [list_queries_spec.rb](../spec/requests/list_queries_spec.rb). Bullet fails any spec with an N+1 query, but it only notices one when the list has several records.

**Code that counts or locks** (stock, usage limits, refunds) gets a concurrency spec with real threads, like [stock_concurrency_spec.rb](../spec/models/stock_concurrency_spec.rb).

**Coverage** has a minimum in [spec_helper.rb](../spec/spec_helper.rb). Raise it when coverage rises; never lower it. It applies to the whole suite, so a single file run with `COVERAGE=true` fails.

## Change the schema

- Add a foreign key and an index for every `*_id` column.
- Store money as `decimal(10,2)`, and statuses as strings with a Rails `enum`.
- For a secret such as a token, store a digest.
- Make the migration reversible, and commit `db/schema.rb`. CI loads the schema from it.

## Search text

Use [`Search::Like`](../packs/catalog/app/services/search/like.rb) rather than writing `ILIKE`. It escapes the wildcards in what the user typed.
