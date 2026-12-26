# Design: a stock service

**Status:** designed, not built. Orders and stock stay in one application until one of the [reasons to split](#when-to-build-it) is real. The first steps are worth taking anyway.

## Why it is hard

[Checkout](domains.md#placing-an-order) takes the stock and saves the order in one transaction. If anything fails, neither happened. Two databases cannot promise that: a request can be lost, or its answer, or either side can stop halfway.

What must stay true after a split:

1. The last unit is sold once.
2. A customer who is told "ordered" gets the order. No "sorry, it was gone" afterwards.
3. Stock taken for an order that does not exist comes back by itself.

## The idea

**Taking stock is a request that checkout waits for. Giving it back is an event.** A late answer to the first would sell what is not there. A late event only hides a unit for a moment.

| | Today | With the service |
|---|---|---|
| Checkout, a larger quantity, a gift | `reduce_stock` in the transaction | `PUT /reservations/:id`, before the order is saved |
| Cancellation, expiry, return, a smaller quantity | `add_stock` in the transaction | A [domain event](architecture.md#domain-events) with the lines to give back |
| An administrator counts or receives stock | Overwrites `stock_quantity` | A request for a difference, such as +5 |
| Product pages, search, cart, statistics | Read `stock_quantity` | Read a copy in the store, a moment old |

The service owns the quantities, the reservations, the movements and the stock alerts. It knows an item only by its product and variant id.

## Checkout

The store writes down that it wants stock before it asks for it, as it already does with [refunds](domains.md#refunds).

```mermaid
sequenceDiagram
  participant C as Customer
  participant S as Store
  participant K as Stock service
  C->>S: POST /checkout
  Note over S: Transaction 1: lock the cart, make the quote,<br/>save a reservation "asked" with a new id
  S->>K: PUT /reservations/:id (all lines)
  Note over K: One transaction: take all lines, or none
  K-->>S: 201 taken, or 422 with what is missing
  Note over S: Transaction 2: lock the cart, make the quote again,<br/>save the order, reservation "used"
  S-->>C: 201 ordered
```

No lock is held while the store waits for the service. That is why the second transaction makes the quote again: if the cart or a price changed meanwhile, the customer gets the new quote to agree to, and the stock goes back.

| What goes wrong | What happens |
|---|---|
| Not enough stock | 422, as today. The reservation becomes "refused" |
| No answer in 2 seconds | The store asks once more with the same id. Still nothing: 503, and the reservation becomes "given up" |
| The second transaction fails, or the discount is used up | The reservation becomes "given up" |
| The store stops between the two transactions | A job finds reservations "asked" for more than 5 minutes, and gives them up |

"Given up" publishes `reservation_given_up`, in the transaction that changes the status. The outbox delivers it, even if that takes a day.

Three details that are easy to get wrong:

- **A reservation never expires in the service.** It would seem simpler, but when Sidekiq is off for longer than the time limit, the service would sell units that belong to an order. Only the store knows whether there is an order.
- **The job and a slow checkout can meet.** Both lock the reservation and go on only if it is still "asked", so either there is an order or the stock goes back, never both.
- **"Given up" can arrive before the request it is about,** when that one was only slow. The service then saves the id as given up, and refuses it when it comes.

Payment is not part of this: it starts after the order exists, and an order nobody pays [expires](domains.md#payments) and is cancelled as today.

## Giving stock back

`order_cancelled`, `return_completed` and `order_item_reduced` carry the lines and quantities to give back. The service handles each event once, by its `uuid`, like the [notification service](architecture.md#the-notification-service). The order of the events does not matter, because each is an addition. More units for an existing order are a reservation of their own, with a new id.

## The copy in the store

After each change the service sends the quantity that is left, with a version that goes up by one for each item. The store saves it only if the version is higher than the one it has, so a late message cannot bring an old number back. Product pages, the `in_stock` filter, the search index and the cart use this copy. Only the reservation decides.

## What it costs

- **Nobody can order while the service is off.** Notifications can wait; this cannot. Two services that each work 99.9 % of the time work together 99.8 % of it. The [objective](operations.md#objectives) allows 0.1 % of errors, so that is twice too many.
- **Checkout gets slower** by one request and one more transaction.
- **The numbers on a page can be a moment old.** Someone sees "1 left" and is refused at checkout. This happens today too, less often.
- **Errors get harder to find.** A nightly check has to compare both sides: every reservation "used" belongs to an order that was not cancelled, and each quantity is the sum of its movements.

## When to build it

Any one of these:

- Something other than this store sells or moves the same stock: a second channel, a warehouse system, several warehouses.
- Load tests show that checkouts wait for the locks on popular products. First try the cheaper fix, a shorter transaction.
- Different teams own orders and stock, and wait for each other's releases.

## The way there

Each step works on its own, in the monolith, and it is fine to stop after any of them.

1. **One owner for quantities.** A table `stock_items` in the `inventory` package, with a row for each product or variant, and one class to take and give back stock. Today the quantities are in `catalog`, variants have no movements, and a return is recorded as `order_cancelled`. This also fixes KI-061 and KI-062 in the [known issues](known-issues.md).
2. **The copy.** `catalog` and `statistics` read `stock_quantity` as a copy that only `inventory` writes.
3. **Giving back through events,** still in the same application.
4. **Reservations:** the two transactions above, with a method call where the request will be. This is the step that changes how checkout fails, so it needs its own load test.
5. **The service.** Move `inventory` out as `notifications` was, with a contract, and replace the call by a request.

Steps 1 and 2 are worth doing without a split. Steps 3 to 5 only pay off with one.

Specs that have to exist before step 4: two checkouts for the last unit; the same request twice; "given up" before its request; a stop after each line of the diagram.

## What was considered instead

- **Order first, stock later:** save the order, publish an event, and cancel it if there is no stock. Orders then work while the service is off, but break the second rule above. Right for a shop that can order more from its supplier, wrong for one that sells what is on the shelf.
- **One transaction over two databases** (`PREPARE TRANSACTION`): keeps today's promise, but the locks stay while the two sides talk, and forever if the store stops in between.
- **Two services on one database:** no new failures, but no independence either. Neither side could change its tables alone.
