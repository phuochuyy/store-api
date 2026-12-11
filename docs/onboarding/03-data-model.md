# 03 · Data model

> Cập nhật theo commit: `15319f3` · Nguồn sự thật: [db/schema.rb](../../db/schema.rb)

Tài liệu này chỉ tóm tắt và giải thích lý do. Muốn biết chính xác các cột, đọc `schema.rb`.

## Con số
- **35 bảng**, trong đó 3 bảng là của Active Storage.
- **44 foreign key.** 2 FK dùng `on_delete: :cascade` (`product_comparison_items`), 1 FK dùng `:nullify` (`jwt_blacklist_tokens`).
- **141 index.**

## Nhóm bảng

| Nhóm | Bảng |
|---|---|
| Identity | `users`, `user_addresses`, `password_reset_tokens`, `jwt_blacklist_tokens` |
| Catalog | `brands`, `categories`, `products`, `product_variants`, `variant_options` |
| Engagement | `product_reviews`, `product_wishlists`, `product_comparisons`, `product_comparison_items` |
| Inventory | `stock_movements`, `stock_alerts` |
| Cart | `carts`, `cart_items` |
| Order | `orders`, `order_items` |
| Payment | `payments`, `payment_methods`, `payment_histories` (có bảng nhưng không có model, [KI-017](../known-issues.md#ki-017)) |
| Pricing | `discounts`, `coupons`, `promotions` |
| Fulfilment | `shipping_zones`, `shipping_methods`, `shipping_zone_methods`, `tax_rates` |
| Returns | `return_requests`, `return_items` |
| Khác | `notifications`, `active_storage_*` |

## Lõi giao dịch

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
  orders }o--o| discounts : applies
  orders }o--o| shipping_methods : ships_with
  orders }o--o| tax_rates : taxed_by
  orders ||--o{ return_requests : has
  return_requests ||--o{ return_items : contains
  discounts ||--o{ coupons : issues
```

## Ràng buộc đáng chú ý
- **Unique:**
  - `users.email`, `product_variants.sku`, `discounts.code`, `coupons.code`, `payments.transaction_id`
  - `(cart_id, product_id)` trên `cart_items`
  - `(user_id, product_id)` trên `product_reviews` và `product_wishlists`
- **Tiền:** dùng `decimal(10,2)`. Không dùng float.
- **Trạng thái:** lưu dạng `string` và dùng `enum` của Rails với giá trị là chuỗi, không dùng enum native của PG.

## Quy ước khi viết migration
1. Thêm FK và index cho mọi cột `*_id`.
2. Chuỗi có thể dài hơn 255 ký tự thì dùng `text`. Nếu cần index, lưu digest.
3. Sau khi migrate, chạy test trên PostgreSQL:
   ```bash
   bundle exec rspec
   ```
4. Commit `db/schema.rb` sinh ra từ PostgreSQL, vì CI chạy `db:schema:load` từ file này.
