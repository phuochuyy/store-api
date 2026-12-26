# 03 · Data model

> Updated as of commit: `15319f3` (counts re-checked on 2026-12-25) · Source of truth: [db/schema.rb](../../db/schema.rb)

This document only summarizes and explains the reasons. For the exact columns, read `schema.rb`.

## Numbers
- **38 tables**, 3 of them from Active Storage.
- **50 foreign keys.** 3 use `on_delete: :cascade` (`product_comparison_items` twice, `idempotency_keys`), 4 use `:nullify` (`jwt_blacklist_tokens`, `payment_webhook_events`, `orders.cart_id`, `refunds.requested_by_id`).
- **143 indexes.**

## Table groups

| Group | Tables |
|---|---|
| Identity | `users`, `user_addresses`, `password_reset_tokens`, `jwt_blacklist_tokens` |
| Catalog | `brands`, `categories`, `products`, `product_variants`, `variant_options` |
| Engagement | `product_reviews`, `product_review_votes`, `product_wishlists`, `product_comparisons`, `product_comparison_items` |
| Inventory | `stock_movements`, `stock_alerts` |
| Cart | `carts`, `cart_items` |
| Order | `orders`, `order_items`, `idempotency_keys` |
| Payment | `payments`, `refunds`, `payment_methods`, `payment_webhook_events` |
| Pricing | `discounts`, `coupons`, `promotions` |
| Fulfilment | `shipping_zones`, `shipping_methods`, `shipping_zone_methods`, `tax_rates` |
| Returns | `return_requests`, `return_items` |
| Other | `notifications`, `active_storage_*` |

## Transaction core

```mermaid
erDiagram
  users ||--o{ carts : has
  users ||--o{ orders : places
  users ||--o{ user_addresses : has
  brands ||--o{ products : has
  categories ||--o{ products : has
  products ||--o{ product_variants : has
  products ||--o{ stock_movements : logs
  products ||--o{ stock_alerts : triggers
  carts ||--o{ cart_items : contains
  cart_items }o--|| products : refers
  cart_items }o--o| product_variants : refers
  orders ||--o{ order_items : contains
  order_items }o--|| products : refers
  order_items }o--o| product_variants : refers
  orders ||--o{ payments : paid_by
  payments }o--|| payment_methods : via
  payments ||--o{ refunds : refunded_by
  carts |o--o| orders : becomes
  orders }o--o| discounts : applies
  orders }o--o| shipping_methods : ships_with
  orders }o--o| tax_rates : taxed_by
  orders ||--o{ return_requests : has
  return_requests ||--o{ return_items : contains
  discounts ||--o{ coupons : issues
  orders |o--o{ coupons : redeems
```

## Notable constraints
- **Unique:**
  - `users.email`, `product_variants.sku`, `discounts.code`, `coupons.code`, `payments.transaction_id`
  - `(cart_id, product_id, product_variant_id)` on `cart_items`, `NULLS NOT DISTINCT`: one line per variant, and a single line for a product without one (phase E1)
  - `orders.cart_id`, so a cart becomes one order only (phase E2)
  - `(user_id, key)` on `idempotency_keys`
  - `(payment_id, idempotency_key)` on `refunds`, so a repeated request refunds once (phase E3)
  - `(user_id, product_id)` on `product_reviews` and `product_wishlists`; `(product_review_id, user_id)` on `product_review_votes`
- **Money:** `decimal(10,2)`. Never float.
- **Statuses:** stored as `string`, with Rails `enum` using string values, not native PostgreSQL enums.

## Conventions for writing migrations
1. Add a foreign key and an index for every `*_id` column.
2. Strings that can exceed 255 characters use `text`. If they need an index, store a digest.
3. After migrating, run the tests on PostgreSQL:
   ```bash
   bundle exec rspec
   ```
4. Commit the `db/schema.rb` generated from PostgreSQL, since CI runs `db:schema:load` from it.
