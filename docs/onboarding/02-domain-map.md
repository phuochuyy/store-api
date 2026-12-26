# 02 · Domain map

> Updated as of commit: `b47d3cc` (facts that changed in the 2026-12-11 PRs are corrected)

Use this document to find where a feature lives, which domains it calls into, and where the boundaries would be if it were split into microservices.

## Domains

| Domain | Main models | Services | Notes |
|---|---|---|---|
| **Auth** | `User`, `JwtBlacklistToken`, `PasswordResetToken` | `auth/auth_service`, `auth/token_validation_service`, `auth/jwt/*` | See [01 · Authentication](01-architecture.md#authentication-jwt) |
| **Catalog** | `Product`, `ProductVariant`, `VariantOption`, `Brand`, `Category` | `products/product_service`, `brands/brand_service`, `search/*` | Deleting a brand or category **also deletes its products** (`dependent: :destroy`) |
| **Catalog extras** | `ProductReview`, `ProductWishlist`, `ProductComparison(+Item)` | Logic lives in the controllers | |
| **Inventory** | `StockMovement`, `StockAlert` | `stock_alerts/*` (9 services) | Stock changes on a **product** create a `StockMovement` and alerts. Stock changes on a **variant** don't |
| **Cart** | `Cart` (`active` / `abandoned` / `completed`), `CartItem` | `carts/cart_service` | One line per product and variant, checked against the variant's stock; a product with active variants can only be added as one of them. The checkout sets `completed` and `orders.cart_id`; a completed cart can no longer change |
| **Checkout** | `IdempotencyKey` | `checkout/quote_service`, `checkout/checkout_service` | `POST /checkout/preview` prices a cart and writes nothing. `POST /checkout` places the order in one transaction, from the same quote, and needs an `Idempotency-Key` header ([idempotency.rb](../../app/controllers/concerns/api/idempotency.rb)). A free-shipping code is stored as a discount equal to the shipping cost |
| **Order** | `Order`, `OrderItem` | `orders/order_{creation,confirmation,cancellation}_service`, `shipping_service`, `delivery_service` | The central domain |
| **Payment** | `Payment`, `Refund`, `PaymentMethod`, `PaymentWebhookEvent` | `payments/payment_processing_core_service` (+ facade, webhook, offline, refund, `payment_method_*`) | **Online gateways are simulated.** Webhooks are HMAC-signed and duplicate events are ignored (#70, [KI-011](../known-issues.md#ki-011)) |
| **Pricing** | `Discount`, `Coupon`, `Promotion` | `discounts/*`, `validators/promotion_validator` | `discounts/redeemable_code` finds a discount's own code or a single-use coupon. Usage limits are counted atomically (#58, [KI-010](../known-issues.md#ki-010)). Discount codes and promotions can change only while the order is `pending` and unpaid (#62) |
| **Fulfilment** | `ShippingZone`, `ShippingMethod`, `ShippingZoneMethod`, `TaxRate` | `shipping/shipping_cost_calculator_service`, `tax/tax_calculator_service` | Each item takes its most specific tax rate: category, then region, then country |
| **Returns** | `ReturnRequest`, `ReturnItem` | `returns/return_processing_service` | Completing a return refunds through the gateway; offline money is refunded by hand and recorded with `record_manual_refund` (#69, [KI-012](../known-issues.md#ki-012), [KI-033](../known-issues.md#ki-033)) |
| **Notification** | `Notification` (21 types) | No module of its own | Each domain calls `Notification.create!` itself |
| **Users** | `UserAddress` | `users/profile_*`, `users/address_*`, `address/address_validation_service` | |
| **Statistics** | No model | No service | Queries are written directly in [statistics_controller.rb](../../app/controllers/api/v1/statistics_controller.rb) |

**Real or simulated**
- **Payment gateways:** the online gateways (`stripe`, `paypal`, `wallet`) are simulated by `FakeGateway` ([gateways.rb](../../app/services/payments/gateways.rb) lists the adapters), so a payment completes at once. With the offline methods (`cash_on_delivery`, `bank_transfer`), the payment waits in `pending` until an admin confirms the money arrived with `POST /payments/:id/confirm` (#60, [KI-025](../known-issues.md#ki-025)).
- **Email:** only account verification (`EmailVerificationMailer`) and password reset (`PasswordResetMailer`) emails are really sent. Development uses letter_opener; production SMTP is not configured. Order events produce in-app notifications only.
- **Background jobs:**
  - `JwtCleanupJob` runs on cron at 02:00 every day, `IdempotencyKeyCleanupJob` at 03:00 ([schedule.yml](../../config/schedule.yml)).
  - `StockAlertNotificationJob` is enqueued when an alert is raised.

## State machines

### Order
An order has **two independent status columns** (since #53, [KI-007](../known-issues.md#ki-007)):
- `status` tracks fulfilment ([order.rb](../../app/models/order.rb)). It changes only through the confirm/ship/deliver/cancel services, and each step is guarded by `can_be_*?`.
- `payment_status` tracks payment ([order.rb](../../app/models/order.rb)). It changes only through Payment's callback.

Payment never moves an order forward or back, and fulfilment never requires payment first.

**`status`: fulfilment**

```mermaid
stateDiagram-v2
  [*] --> pending
  pending --> confirmed: OrderConfirmationService
  confirmed --> shipped: ShippingService
  shipped --> delivered: DeliveryService
  pending --> cancelled
  confirmed --> cancelled
  shipped --> cancelled
```

**`payment_status`: payment**

```mermaid
stateDiagram-v2
  [*] --> unpaid
  unpaid --> paid: Payment completed (online, or an admin confirms offline money)
  unpaid --> payment_failed: Payment failed
  payment_failed --> paid: a later payment succeeds
  paid --> partially_refunded: partial refund
  paid --> refunded: full refund
  partially_refunded --> refunded: the rest is refunded
```

- **Paying** (`can_be_paid?`): the order is not cancelled and is `unpaid` or `payment_failed`, at any fulfilment step. For example, pay first and ship later, or ship first and collect later.
- **Refunds** go through `POST /payments/:id/refund`, with an `Idempotency-Key` header, as often as the payment's amount allows. Each one is a row in `refunds` ([refund_service.rb](../../app/services/payments/refund_service.rb)); a cancelled order or a completed return refunds the same way. A delivered order that is refunded becomes `delivered / refunded`.
- **`PATCH /orders/:id`** cannot change any status. Sending `status` returns 422 ([KI-008](../known-issues.md#ki-008)).

### Payment
- Statuses: `pending`, `processing`, `completed`, `failed`, `cancelled`, `refunded`, `partially_refunded` ([payment.rb](../../app/models/payment.rb)).
- The `mark_as_*!` helpers **don't check that the transition is valid**.
- The `sync_order_payment_status` callback in [payment.rb](../../app/models/payment.rb) updates only the order's `payment_status`, never its `status`. When a payment completes, it also cancels the order's other pending offline payments. A cancelled payment was withdrawn rather than declined, so it leaves the order's `payment_status` alone.
- `PATCH /payments/:id` cannot change `status` or `transaction_id`. Refunds go through the `refund` action, and offline refunds through `record_manual_refund`.

### Return request
The guards live in the `approve!` / `reject!` / `cancel!` / `complete!` methods of [return_request.rb](../../app/models/return_request.rb).

```mermaid
stateDiagram-v2
  [*] --> pending
  pending --> approved
  pending --> rejected
  pending --> cancelled
  approved --> cancelled
  approved --> processing
  processing --> completed: restock and refund
```

## Coupling between domains

This is the most important information if you plan to split out microservices.

```mermaid
flowchart TD
  OC[Order creation] -->|same transaction, with_lock| INV[Product/Variant stock]
  INV -->|after_update callback| SA[StockAlert]
  SA -->|perform_later| NJ[StockAlertNotificationJob]
  CO[Checkout] -->|same transaction, locks the cart| OC
  CO --> SH[Shipping cost]
  CO --> TX[Tax]
  CO -->|takes one use| DIS
  PAY[Payment] -->|model callback| ORD[Order.payment_status]
  ORD -->|apply_discount| DIS[Discount]
  PRO[Promotion benefit] -->|free OrderItem, takes stock| ORD
  CAN[Cancellation] --> INV
  CAN -->|refund| PAY
  RET[Return processing] --> INV
  RET -->|refund| PAY
  CONF[Confirm/Ship/Deliver] -->|direct Notification.create!| NOTI[Notification]
  CAN --> NOTI
  SA --> NOTI
```

| Connection | Kind | Where | Difficulty of splitting |
|---|---|---|---|
| Order → Stock | Synchronous, **same database transaction** | `order_creation_service.rb` (the stock step), `Product#reduce_stock` | **High.** Needs a saga or stock reservation |
| Payment → Order | ActiveRecord callback | `Payment#sync_order_payment_status` | Medium. Turn it into a domain event |
| Every domain → Notification | Direct table writes | `order_confirmation_service.rb`, `shipping_service.rb`, `delivery_service.rb`, `order_cancellation_service.rb` | **Low.** Not on the main path; a one-way event is enough. The **first candidate to split out** |
| Product → Search index | Async through Active Job | `product.rb`, [reindexes_products_on_rename.rb](../../app/models/concerns/reindexes_products_on_rename.rb) | Low. Already async, with a SQL fallback |
| Order → Discount | Synchronous | `Order#apply_discount` | Medium |
| Stock → StockAlert | `after_update` callback | `product.rb` | Medium |

**When reading the order creation flow:**
- Customers order through `POST /checkout` ([checkout_service.rb](../../app/services/checkout/checkout_service.rb)). It calls `OrderCreationService` for the items and stock, then sets the discount, shipping and tax from the quote.
- `POST /orders` is for admins only: an order placed by hand for a customer (`order.user_id`), with the items in the request. It has **no** shipping cost, tax, address or discount.
- Carts and orders pick a variant by the same rule ([variant_selection_service.rb](../../app/services/products/variant_selection_service.rb)): a product with active variants must be bought as one of them.
- Neither creates a payment or sends a notification.
