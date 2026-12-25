# 06 · Ecommerce domain tree: the standard versus this project

> Updated as of commit: `557b056` (with the changes split into the 2026-12-11 PRs)

This document lays out the features of a standard ecommerce system as one tree and marks how far the project has implemented each branch. Read it when you join the project and want to know **what is missing compared with a real shop**. Domain details (state machines, coupling) live in [02 · Domain map](02-domain-map.md). Specific bugs live in [known-issues.md](../known-issues.md).

**Legend**
- ✅ **Done:** has endpoints and works for real.
- 🟡 **Partial:** the code exists but is simulated, misses a step, or is not wired into the main flow.
- ❌ **Missing:** not found in the code.

## The main order flow

A standard shop follows this axis. The tree below expands each step.

```
Browse → Cart → Checkout → Payment → Order processing → Shipping → After-sales (returns, reviews)
```

In this project the axis **breaks between Cart and Checkout**: orders are not created from the cart. A client has to create an empty order, add each item, apply a discount and then pay, one endpoint per step (see branch 4).

## The tree

```
Ecommerce
│
├── 1. Identity and accounts
│   ├── 1.1 Sign up, log in ............................... ✅ JWT access + refresh tokens
│   ├── 1.2 Email verification ............................ ✅ EmailVerificationMailer
│   ├── 1.3 Forgotten password, change password ........... ✅ PasswordResetMailer; the code is only sent by email
│   ├── 1.4 Log out, revoke every session ................. ✅ blacklist + users.token_version
│   ├── 1.5 Role-based access ............................. 🟡 only admin / customer; one policy per resource
│   ├── 1.6 Social login (OAuth), 2FA ..................... ❌
│   ├── 1.7 Profile, avatar ............................... ✅ /users/profile
│   └── 1.8 Address book .................................. ✅ several addresses, a default address, validate, autocomplete
│
├── 2. Catalog
│   ├── 2.1 Products ...................................... ✅ CRUD, images, specifications
│   │   ├── Draft / published / discontinued status ....... ❌ a new product is visible at once
│   │   └── Slug, SEO (meta title, description) ........... ❌
│   ├── 2.2 Variants (size, colour, SKU) .................. ✅ ProductVariant, VariantOption
│   ├── 2.3 Categories .................................... 🟡 a flat list, no parent/child categories
│   ├── 2.4 Brands ........................................ ✅
│   ├── 2.5 Search, filters ............................... ✅ Elasticsearch, falls back to SQL when ES fails
│   │   └── Facets (counts per brand, price range...) ..... ❌
│   └── 2.6 Pricing
│       ├── Selling price ................................. ✅
│       ├── Customer-group prices, volume pricing ......... ❌
│       └── Multiple currencies ........................... ❌ payments default to USD
│
├── 3. Inventory
│   ├── 3.1 Stock levels .................................. ✅ on products and on variants
│   ├── 3.2 Stock movement history ........................ 🟡 StockMovement is recorded for products, not for variants
│   ├── 3.3 Reserving stock for an order .................. 🟡 stock is taken as soon as an item is added to an order, with no expiry
│   ├── 3.4 No overselling ................................ ✅ with_lock, with a concurrency spec
│   ├── 3.5 Low-stock alerts .............................. ✅ StockAlert + a job that notifies admins
│   ├── 3.6 Back-in-stock notifications for customers ..... ❌
│   └── 3.7 Several warehouses, transfers ................. ❌
│
├── 4. Cart and checkout
│   ├── 4.1 A user's cart ................................. ✅ one line per variant (E1)
│   ├── 4.2 Guest cart (by session) ....................... ✅ merged into the user's cart at login (/carts/merge)
│   ├── 4.3 Turning the cart into an order ................ ❌ Cart is not linked to Order; the `completed` status is never set
│   ├── 4.4 Abandoned-cart reminders ...................... ❌
│   └── 4.5 One checkout flow (cart → address → shipping → tax → discount → total)
│       ├── Quote for the whole cart ...................... ✅ /checkout/preview (E2)
│       ├── Choosing the shipping address ................. 🟡 not accepted by the create-order API
│       ├── Adding the shipping cost to the order ......... 🟡 OrderCreationService has the code, but the API never passes shipping_method_id / country_code
│       ├── Adding tax to the order ....................... 🟡 same reason; /tax/calculate is only a quote endpoint
│       └── Applying a discount code ...................... ✅ its own endpoint, /orders/:id/apply_discount
│
├── 5. Pricing and promotions
│   ├── 5.1 Discount codes (percentage or amount) ......... ✅ Discount (admin only); generated Coupons cannot be redeemed yet (KI-040)
│   ├── 5.2 Usage limits .................................. ✅ counted atomically; cancelling an order gives the use back
│   ├── 5.3 Conditional promotions (buy X get Y...) ....... ✅ gifts leave stock and cost 0
│   ├── 5.4 Applying the best promotion automatically ..... 🟡 /promotions/applicable suggests them; the customer calls apply
│   ├── 5.5 Gift cards, loyalty points .................... ❌ the `wallet` gateway is only a simulated payment
│   └── 5.6 Per-customer code limits ...................... ❌
│
├── 6. Orders
│   ├── 6.1 Creating an order, adding/changing items ...... ✅ items keep the unit_price at ordering time
│   ├── 6.2 Fulfilment status ............................. ✅ pending → confirmed → shipped → delivered, or cancelled
│   ├── 6.3 Separate payment status ....................... ✅ unpaid / paid / payment_failed / refunded / partially_refunded
│   ├── 6.4 Cancelling an order ........................... ✅ restocks, refunds, gives back the discount use
│   ├── 6.5 Public order tracking ......................... ✅ /track/:tracking_number
│   ├── 6.6 Invoices, tax invoices ........................ ❌
│   ├── 6.7 Order change history (audit log) .............. ❌ none yet; order_events is planned in phase E5
│   └── 6.8 Internal notes, editing after ordering ........ 🟡 admins can edit items; no notes
│
├── 7. Payments
│   ├── 7.1 Online gateways (Stripe, PayPal) .............. 🟡 simulated with SecureRandom, complete at once
│   ├── 7.2 Gateway webhooks .............................. ✅ HMAC-signed, duplicate events ignored
│   ├── 7.3 Cash on delivery, bank transfer ............... ✅ the payment waits for an admin to confirm the money arrived
│   ├── 7.4 Online refunds ................................ ✅ full; partial only with Stripe
│   ├── 7.5 Offline refunds ............................... ✅ an admin records a manual refund (record_manual_refund)
│   ├── 7.6 Fees per payment method ....................... ✅ /payments/methods/calculate_fees
│   ├── 7.7 Partial payments, instalments ................. ❌
│   └── 7.8 Fraud checks .................................. ❌
│
├── 8. Fulfilment
│   ├── 8.1 Shipping zones and methods .................... ✅ ShippingZone, ShippingMethod
│   ├── 8.2 Shipping cost by weight / zone ................ ✅ /shipping/calculate (not wired into orders, see 4.5)
│   ├── 8.3 Admin confirms, ships, delivers ............... ✅ /orders/:id/confirm, ship, deliver
│   ├── 8.4 Tracking numbers .............................. ✅
│   ├── 8.5 Carrier integration ........................... ❌
│   └── 8.6 Several shipments for one order ............... ❌
│
├── 9. Tax
│   ├── 9.1 Tax rates by country and category ............. ✅ TaxRate, and by region
│   └── 9.2 Tax added to the order ........................ 🟡 see 4.5
│
├── 10. After-sales
│   ├── 10.1 Returns .................................. ✅ the customer requests; an admin approves / rejects / completes
│   │   ├── Restock on completion ..................... ✅
│   │   ├── Refund on completion ...................... ✅ online through the gateway; offline recorded by an admin
│   │   └── Exchange for another product .............. ❌
│   ├── 10.2 Product reviews .......................... ✅ moderation, "verified purchase", helpful votes
│   ├── 10.3 Wishlist ................................. ✅
│   ├── 10.4 Product comparison ....................... ✅
│   └── 10.5 Customer support (tickets, chat) ......... ❌
│
├── 11. Notifications
│   ├── 11.1 In-app notifications ..................... ✅ Notification table, mark as read
│   ├── 11.2 Transactional email (order placed, shipped...) ❌ only account verification and password reset emails are sent
│   └── 11.3 SMS, push notifications .................. ❌
│
└── 12. Administration and reporting
    ├── 12.1 Revenue dashboard ........................ ✅ /statistics/dashboard, excludes cancelled orders
    ├── 12.2 Sales and inventory reports .............. ✅ /statistics/sales, /statistics/inventory
    ├── 12.3 Report export (CSV, Excel) ............... ❌
    ├── 12.4 Staff with several roles (warehouse, support...) ❌ admin only
    └── 12.5 Content management (banners, pages) ...... ❌
```

## The biggest gaps

Ordered by how much they block running a real shop.

| # | Gap | Branch | Why it matters |
|---|---|---|---|
| 1 | **Checkout does not start from the cart**, and the shipping cost, tax and address cannot reach an order through the API | 4.3, 4.5 | This is the flow that earns money. The total of an order created through the API has no shipping or tax |
| 2 | **Online payment gateways are simulated** | 7.1 | No real money can be taken yet. Needs a real sandbox integration (Stripe test mode, PayPal sandbox) |
| 3 | **No transactional email** | 11.2 | Customers get no order confirmation or shipping notice |
| 4 | No invoices, no audit log | 6.6, 6.7 | Needed for accounting and for settling disputes |
| 5 | No draft status for products, flat categories | 2.1, 2.3 | Admins cannot prepare products in advance; a large catalog is hard to organize |
| 6 | No time-limited stock reservation | 3.3 | An abandoned order keeps its stock until someone cancels it |

The other ❌ branches (OAuth, loyalty, warehouses, CMS...) are extensions, not needed for a minimal shop. The plan to close the gaps above is phase E in the [roadmap](../roadmap/roadmap.md).
