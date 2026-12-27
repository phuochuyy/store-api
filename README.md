# Store API

An e-commerce REST API built with Ruby on Rails 8: products, cart, orders, payments, discounts and promotions.

## Features

- JWT authentication with token revocation, and role-based authorization (admin, customer)
- Two-factor sign-in for admins, with an authenticator app
- Products, brands and categories, with search on SQL or Elasticsearch
- Shopping cart, orders, payments and refunds
- Discount codes, promotions, stock alerts and notifications
- Admin statistics for sales and inventory
- OpenAPI documentation served with Swagger UI

## Tech stack

Ruby 3.4, Rails 8.1 (API only), PostgreSQL, DynamoDB, Redis, Sidekiq, Elasticsearch (optional), RSpec, Docker Compose.

## Getting started

Prerequisites: Ruby 3.4.13, Docker.

```bash
docker compose up -d          # PostgreSQL, Redis and DynamoDB Local
bundle install
bin/rails db:prepare          # creates, migrates and seeds the database
bin/rails revoked_tokens:create_table
bin/dev                       # http://localhost:3000
```

- Health check: http://localhost:3000/api/v1/health
- API docs: http://localhost:3000/api-docs
- Demo users: `admin@example.com` / `password` and `customer@example.com` / `password`. The admin also needs [a code](docs/operations.md#two-factor-sign-in)

## Running tests

```bash
RAILS_ENV=test bin/rails db:prepare
bundle exec rspec
bundle exec rubocop
```

## Project structure

```
packs/        the code, one package per domain: controllers, services, models...
app/          what all packages share
services/     apps of their own: notifications
config/       Rails configuration and routes
deploy/       Helm chart, Terraform, Ansible, Packer
db/           migrations, schema and seeds
spec/         RSpec tests
swagger/      OpenAPI documentation
docs/         guides, architecture, business rules, roadmap
```

## Documentation

- [Contributing](docs/CONTRIBUTING.md): add an endpoint, write specs, open a PR
- [Operations](docs/operations.md): configuration, production, search, health checks
- [Architecture](docs/architecture.md) and [business rules](docs/domains.md)
- [Roadmap](docs/roadmap.md)
