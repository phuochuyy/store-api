# Store API Documentation

The OpenAPI (Swagger) documentation is split into modules, so each part is easy to find and maintain.

## Folder structure

```
swagger/
├── v1/
│   ├── swagger.yaml              # Main file: general information and references
│   ├── components/
│   │   ├── schemas.yaml          # Data models
│   │   └── responses.yaml        # Shared responses
│   └── paths/
│       ├── auth.yaml             # Authentication
│       ├── health.yaml           # Health check
│       ├── products.yaml         # Products
│       ├── brands.yaml           # Brands
│       ├── categories.yaml       # Categories
│       ├── carts.yaml            # Shopping cart
│       ├── orders.yaml           # Orders
│       ├── discounts.yaml        # Discount codes
│       ├── promotions.yaml       # Promotions
│       ├── payment_methods.yaml  # Payment methods
│       ├── payments.yaml         # Payments
│       ├── notifications.yaml    # Notifications
│       ├── stock_alerts.yaml     # Stock alerts
│       └── statistics.yaml       # Statistics
└── README.md                     # This file
```

## Usage

1. **View the docs:** open `/api-docs` for Swagger UI.
2. **Edit an endpoint:** change the matching file in `paths/` or `components/`.
3. **Add an endpoint:** create a file in `paths/` and reference it in `swagger.yaml`.
4. **Add a schema:** add it to `components/schemas.yaml`.

## Main endpoints

### Authentication

- `POST /api/v1/auth/login`: log in
- `POST /api/v1/auth/register`: sign up
- `GET /api/v1/auth/me`: current user
- `POST /api/v1/auth/logout`: log out

### Products

- `GET /api/v1/products`: list products
- `POST /api/v1/products`: create a product
- `GET /api/v1/products/{id}`: product details
- `PUT /api/v1/products/{id}`: update a product
- `DELETE /api/v1/products/{id}`: delete a product

### Orders

- `GET /api/v1/orders`: list orders
- `POST /api/v1/orders`: create an order
- `POST /api/v1/orders/{id}/confirm`: confirm an order
- `POST /api/v1/orders/{id}/cancel`: cancel an order

### Payments

- `POST /api/v1/payments`: process a payment
- `POST /api/v1/payments/{id}/refund`: refund a payment
- `GET /api/v1/payment_methods`: list payment methods

### Statistics (admin only)

- `GET /api/v1/statistics/dashboard`: overview
- `GET /api/v1/statistics/inventory`: inventory
- `GET /api/v1/statistics/sales`: sales

## Notes

- Every endpoint needs authentication except login, register and the health check.
- Some endpoints need the admin role.
- Authentication uses JWT tokens.
- Every response has the same shape: `success`, `data`, `message`.
