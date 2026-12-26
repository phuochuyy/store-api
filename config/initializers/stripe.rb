# frozen_string_literal: true

# Customers wait for these calls, so they give up sooner than the library's defaults (30 and 80 seconds).
Stripe.open_timeout = 5
Stripe.read_timeout = 15
Stripe.max_network_retries = 1
