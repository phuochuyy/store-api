# Domains and business rules

## Where things live

Each domain is a [package](architecture.md#packages) in [packs/](../packs/).

| Package | Models | Services | Good to know |
|---|---|---|---|
| **accounts** | `User`, `UserAddress`, `PasswordResetToken`, `TwoFactor` | `auth/`, `users/`, `address/` | See [authentication](architecture.md#authentication) |
| **catalog** | `Product`, `ProductVariant`, `VariantOption`, `Brand`, `Category` | `products/`, `brands/`, `search/` | A brand or category with products cannot be deleted, nor a product or variant that was ordered. Archive the product or deactivate the variant instead. See [products on sale](#products-on-sale) |
| **catalog**, what customers add | `ProductReview`, `ProductReviewVote`, `ProductWishlist`, `ProductComparison` | In the controllers | A review is hidden until an admin approves it. `verified_purchase` is set from delivered orders, never from the request |
| **inventory** | `StockMovement`, `StockAlert` | `stock_alerts/` | Movements and alerts exist for products, not for variants |
| **ordering**, until the order | `Cart`, `CartItem` | `carts/`, `checkout/` | |
| **ordering** | `Order`, `OrderItem`, `OrderEvent` | `orders/` | See [history](#order-history) |
| **payments** | `Payment`, `Refund`, `PaymentMethod`, `PaymentWebhookEvent` | `payments/` | Simulated without credentials |
| **invoices** | `Invoice`, `CreditNote` | `invoices/` | See [invoices](#invoices) |
| **pricing** | `Discount`, `Coupon`, `Promotion` | `discounts/` | |
| **shipping**, **tax** | `ShippingZone`, `ShippingMethod`, `ShippingZoneMethod`, `TaxRate` | `shipping/`, `tax/` | An item takes its most specific tax rate: category, then those [above it](#category-tree), then region, then country |
| **returns** | `ReturnRequest`, `ReturnItem` | `returns/` | |
| **notifications** | None: they are in the [notification service](architecture.md#the-notification-service) | [service.rb](../packs/notifications/app/services/notifications/service.rb) sends it the events | See [who is told what](#who-is-told-what) |
| **statistics** | None | None | Queries are in the [controller](../packs/statistics/app/controllers/api/v1/statistics_controller.rb). Revenue leaves out cancelled orders |

## Data model

The tables around an order. [schema.rb](../db/schema.rb) has the rest.

```mermaid
erDiagram
  users ||--o{ carts : has
  users |o--o{ orders : places
  carts ||--o{ cart_items : contains
  carts |o--o| orders : becomes
  products ||--o{ product_variants : has
  products ||--o{ cart_items : "in"
  products ||--o{ order_items : "in"
  product_variants |o--o{ cart_items : "in"
  product_variants |o--o{ order_items : "in"
  orders ||--o{ order_items : contains
  orders ||--o{ order_events : "recorded in"
  orders ||--o{ payments : "paid by"
  payment_methods ||--o{ payments : via
  payments ||--o{ refunds : "refunded by"
  orders ||--o| invoices : "billed by"
  payments ||--o| invoices : settles
  invoices ||--o{ credit_notes : "corrected by"
  refunds ||--o| credit_notes : "documented by"
  discounts |o--o{ orders : "applied to"
  discounts ||--o{ coupons : issues
  orders |o--o{ coupons : redeems
  orders ||--o{ return_requests : has
  return_requests ||--o{ return_items : contains
```

These rules are enforced by a database index, so they hold under concurrent requests:

- A cart becomes one order at most (`orders.cart_id`).
- A cart has one line per product and variant. The index uses `NULLS NOT DISTINCT`, so a product without variants has one line too.
- An idempotency key is used once per user, and once per payment for refunds.
- An order has one invoice at most, and a refund one credit note.
- A gateway event is applied once (`payment_webhook_events`).
- A customer reviews a product once, and votes once per review.

## Products on sale

A product is `draft`, `active` or `archived`. Customers find and buy active ones only; admins find them all, with the `status` filter.

- [product_policy.rb](../packs/catalog/app/policies/product_policy.rb) decides who finds what. Load products for a customer through `policy_scope(Product)` or `Product.active`, never `Product.find`.
- `VariantSelectionService` refuses anything else in a cart or an order, orders taken by hand included.
- A product that leaves the shop stays in the carts it is in, and stops their checkout until it is removed. Wishlists, comparisons and reviews hide it until it is back.
- `products_count` of a brand or category counts active products, so one that shows 0 can still have products and refuse to be deleted.
- The Elasticsearch index holds active products only. Admins search with SQL.

## Slugs

Products, brands and categories open by id or by slug: `/products/iphone-15-pro` ([sluggable.rb](../packs/catalog/app/models/concerns/sluggable.rb)).

- Find one from a URL with `lookup`, on the scope the user may see: `policy_scope(Product).lookup(params[:id])`.
- A slug comes from the name on create and stays when the name changes, so links keep working. An admin can set another one. The old one then answers 404: nothing redirects.
- A slug has at least one letter, so it is never taken for an id. A new route directly under `/products` needs its word in `Product.reserved_slugs`; a spec checks this. The same goes for `/categories`.
- `meta_title` and `meta_description` are null until an admin sets them. The shop then shows the name and the description.

## Category tree

Categories form a tree of up to 3 levels ([category.rb](../packs/catalog/app/models/category.rb)). What is said of a category holds for those below it:

- Its product list, its `products_count` and the `category_id` filter include their products.
- A discount or a promotion on it applies to them.
- Its tax rate applies to them, unless a nearer category has its own.

To follow this in new code, use `Product.in_category(ids)`, not `where(category_id: ids)`. `Category.path_ids(id)` gives a category and those above it.

A category with others below it cannot be deleted. `GET /categories/tree` returns the whole tree, for a menu.

## Search and facets

`GET /products/search?facets=true` also returns the brands, categories and prices of what was found, with counts, for the filters of a shop page ([facets.rb](../packs/catalog/app/services/products/facets.rb)).

- A facet leaves its own filter out: with a brand chosen, the other brands are still there to choose. A count is what that filter then finds.
- SQL and Elasticsearch must give the same facets. `facets_spec.rb` runs the same examples on both, so a new filter needs its facet, its SQL and its aggregation.
- `brand_id` and `category_id` take several ids, separated by commas.

`GET /products/suggestions?search=ip` completes what someone is typing ([suggestions.rb](../packs/catalog/app/services/search/suggestions.rb)): products, brands and categories with a word that starts with it, or close names when there are none. It only suggests what has active products. The answer is the same for everybody and is cached for a minute, so never add anything about the user to it.

## Stock

- Stock is taken when an item is added to an order, not at confirmation, and given back when the order is cancelled. An order nobody pays [expires](#payments).
- Change it only through `reduce_stock` and `add_stock`, on the product or the variant. They lock the row, so concurrent orders cannot oversell.
- Administrators send `stock_change`, such as 5 or -2. A new `stock_quantity` needs `stock_quantity_was`, the number they saw, and is refused when something was sold since ([update_service.rb](../packs/catalog/app/services/products/update_service.rb)).
- A product with active variants must be bought as one of them, in a cart and in an order ([variant_selection_service.rb](../packs/catalog/app/services/products/variant_selection_service.rb)).
- Promotion gifts take stock too. A gift is its own order line, priced at 0.

## Placing an order

1. `POST /checkout/preview` prices the cart and writes nothing ([quote_service.rb](../packs/ordering/app/services/checkout/quote_service.rb)).
2. `POST /checkout` places the order from the same quote, in one transaction ([checkout_service.rb](../packs/ordering/app/services/checkout/checkout_service.rb)). It locks the cart, then the products and variants by id, so two checkouts cannot deadlock. The address is copied onto the order. A cart that was ordered can no longer change.

Total = subtotal − discount + shipping + tax. Tax is computed on the price before the discount.

`POST /orders` is for admins, to enter an order by hand for a customer (`order.user_id`). Such an order has no shipping cost, tax, address or discount.

Placing an order creates no payment.

## Discounts

- A code is a discount's own code, or a single-use coupon of one ([redeemable_code.rb](../packs/pricing/app/services/discounts/redeemable_code.rb)). Answers show the code the customer typed, never the discount's own code behind a coupon.
- Usage limits are taken with one conditional `UPDATE`, so concurrent orders cannot exceed them. Removing the code or cancelling the order gives the use back.
- `usage_limit` counts all uses, `usage_limit_per_customer` those of one customer: their orders with the discount that are not cancelled, whether they used its own code or a coupon. Null means no limit.
- Free shipping is stored as a discount equal to the shipping cost. Removing the code then restores the cost.
- Codes, promotions and items can change only while the order is pending and unpaid, with no online payment under way (`Order#amount_editable?`).

## Order status

Fulfilment and payment are two separate columns: an order can be paid before it ships or after it arrives. Neither moves the other, and clients cannot set them directly.

**`status`** changes through the confirm, ship, deliver and cancel actions.

```mermaid
stateDiagram-v2
  [*] --> pending
  pending --> confirmed
  confirmed --> shipped
  shipped --> delivered
  pending --> cancelled
  confirmed --> cancelled
  shipped --> cancelled
```

**`payment_status`** follows the order's payments, through a callback in [payment.rb](../packs/payments/app/models/payment.rb).

```mermaid
stateDiagram-v2
  [*] --> unpaid
  unpaid --> paid
  unpaid --> payment_failed
  payment_failed --> paid
  paid --> partially_refunded
  paid --> refunded
  partially_refunded --> refunded
  refunded --> paid: the refund failed after all
```

## Order history

`order_events` has one row for every change of status of an order, its payments, refunds and returns, and for the notes of admins.

- [records_order_history.rb](../packs/ordering/app/models/concerns/records_order_history.rb) writes it from the models, in the transaction of the change. A new status needs an entry in the model's `ORDER_EVENTS`.
- The actor is the signed-in user (`Current.user`). Without one, a webhook or a job did it.
- Customers do not see notes, failed refunds or the actor.
- Rows cannot be changed. Orders placed before the table existed have no earlier history.

## Payments

- **Online** (`stripe`, `paypal`): [gateways.rb](../packs/payments/app/services/payments/gateways.rb) picks an adapter. A gateway is real once its [credentials](operations.md) are set. Otherwise `FakeGateway` accepts everything at once without moving money. It is refused in production.
- **Stripe:** `POST /payments` creates a PaymentIntent and answers its `client_secret`. The browser pays with it, so card numbers never reach this app. The payment stays `processing` until a webhook reports the outcome. After a decline the customer can try another card on the same payment.
- **PayPal:** `POST /payments` answers an `approval_url`, where the customer approves the payment. No money moves until the app captures it: when the shop asks again after the customer comes back, or when the webhook arrives. A payment PayPal declines is closed, and the customer starts a new one.
- **One online payment at a time:** asking again answers the same payment, and choosing another method cancels it at the gateway first. The order's amount is locked meanwhile.
- **Money that comes too late** (the order was cancelled or paid another way) is refunded by itself.
- **Unpaid orders expire:** `ExpireUnpaidOrdersJob` cancels a pending order 30 minutes after it was placed, or after its last payment was started. It asks the gateway first, and keeps the order when the money arrived or is on its way. Orders to be paid offline, taken by an admin, or that cost nothing do not expire (`Order.unpaid_since`).
- **Offline** (`cash_on_delivery`, `bank_transfer`): the payment stays `pending` until an admin confirms the money arrived.
- **Webhooks** must be signed. An event is applied at most once, and a failure never undoes a completed payment. Without a configured secret every event is refused.

## Refunds

- An online payment can be refunded in parts, until its amount is used up. Each refund is a row in `refunds`.
- Until the gateway gives a final answer the refund stays `pending` and its amount is held. `RetryPendingRefundsJob` asks again every 10 minutes.
- A refund can still fail after it went through, when the bank returns the money. The payment and the order go back, and the amount can be refunded again.
- Refunds made in the Stripe or PayPal dashboard are not recorded here.
- Cancelling an order refunds what is left of its online payments. Completing a return refunds the returned items on the order's latest payment.
- A cancellation or return records its refunds in its own transaction and calls the gateway after the commit, because a rollback cannot take money back. If the gateway declines, the order stays cancelled and an admin sends the refund again.
- Offline money is returned by hand, then recorded with `record_manual_refund`.

## Invoices

- An invoice is issued in the transaction that marks the order paid. It keeps a copy of everything it shows, so later changes to the order, its products or the shop do not alter it.
- Each refund of the invoice's payment gets a credit note, with its share of the tax. When the refund fails after all, the credit note becomes void. The refund of a payment the order did not need has none.
- PDFs are drawn on request ([pdf.rb](../packs/invoices/app/services/invoices/pdf.rb)). The font covers Latin (Vietnamese included), Greek and Cyrillic, but not Chinese, Japanese, Korean or Thai.
- Numbers (`INV-000001`, `CN-000001`) come from the ids. They always rise, but can skip some after a rollback. Some countries do not allow gaps: check before invoicing there.
- An order with an invoice cannot be deleted. Orders paid before invoices existed have none.

## Returns

A customer can return delivered items for 30 days. The refund depends on the condition of the item ([return_item.rb](../packs/returns/app/models/return_item.rb)). Quantities in the order's other open or completed returns count, so an item cannot be returned twice.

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

## Who is told what

| Event | Customer | Administrators |
|---|---|---|
| Order placed, order paid, money refunded | Email and in-app | |
| Order confirmed | In-app | In-app |
| Order shipped, delivered or cancelled | Email and in-app | In-app, except who did it. Not when the order expired |
| Refund failed | | In-app |
| Return approved, rejected or completed | Email and in-app | |
| Cart left for a day | In-app, and email if they turned it on | |
| Review approved or rejected | In-app | |
| Stock critical or gone | | In-app |

- The [Announcer](../services/notifications/app/services/announcer.rb) of the notification service decides this; the words are in its [en.yml](../services/notifications/config/locales/en.yml).
- It hears of everything through [domain events](architecture.md#domain-events), so people are told a moment after the change, and only while Sidekiq and the service run. What they missed is sent once both are back.
- Emails go to the order's address (`customer_email`), so an order without an account gets them too.
- A cart gets one reminder ([reminder_service.rb](../packs/ordering/app/services/carts/reminder_service.rb)). It is not about an order, so the email needs `email_notifications_enabled`, off by default, in the profile. It is dropped when the event arrives more than 6 hours late, as they may have ordered since.

## Coupling

What ties the domains together today, and would have to change to split the monolith. The `package_todo.yml` files list every place where a package uses one that it should not know.

| Connection | How | To split it |
|---|---|---|
| Order → stock | Same transaction, row locks | Hard: see [the design](stock-service.md) |
| Checkout → cart, shipping, tax, discount | Same transaction | Hard, for the same reason, and nothing would be gained |
| Payment → order | Model callback | Medium: a domain event |
| Cancellation and returns → payment | Direct call | Medium: a domain event |
| Stock → alerts | Model callback | Medium |
| Everything → notifications | [Domain events](architecture.md#domain-events) | Done: a [service](architecture.md#the-notification-service) |
| Product → search index | Background job | Easy: already asynchronous |
