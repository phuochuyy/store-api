# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_27_000001) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_trgm"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "brands", force: :cascade do |t|
    t.string "name"
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "slug", null: false
    t.string "meta_title"
    t.string "meta_description"
    t.index ["name"], name: "index_brands_on_name_unique", unique: true
    t.index ["slug"], name: "index_brands_on_slug", unique: true
  end

  create_table "cart_items", force: :cascade do |t|
    t.bigint "cart_id", null: false
    t.bigint "product_id", null: false
    t.integer "quantity", default: 1, null: false
    t.decimal "unit_price", precision: 10, scale: 2, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "product_variant_id"
    t.index ["cart_id", "product_id", "product_variant_id"], name: "index_cart_items_on_cart_product_variant", unique: true, nulls_not_distinct: true
    t.index ["cart_id"], name: "index_cart_items_on_cart_id"
    t.index ["product_id"], name: "index_cart_items_on_product_id"
    t.index ["product_variant_id"], name: "index_cart_items_on_product_variant_id"
  end

  create_table "carts", force: :cascade do |t|
    t.bigint "user_id"
    t.string "session_id", null: false
    t.string "status", default: "active"
    t.decimal "total_amount", precision: 10, scale: 2, default: "0.0"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "reminded_at"
    t.index ["created_at"], name: "index_carts_on_created_at"
    t.index ["session_id"], name: "index_carts_on_session_id"
    t.index ["status", "created_at"], name: "index_carts_on_status_and_created_at"
    t.index ["status"], name: "index_carts_on_status"
    t.index ["user_id", "status"], name: "index_carts_on_user_id_and_status"
    t.index ["user_id"], name: "index_carts_on_user_id"
  end

  create_table "categories", force: :cascade do |t|
    t.string "name"
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "slug", null: false
    t.string "meta_title"
    t.string "meta_description"
    t.bigint "parent_id"
    t.index ["name"], name: "index_categories_on_name_unique", unique: true
    t.index ["parent_id"], name: "index_categories_on_parent_id"
    t.index ["slug"], name: "index_categories_on_slug", unique: true
  end

  create_table "coupons", force: :cascade do |t|
    t.string "code", null: false
    t.bigint "discount_id", null: false
    t.bigint "user_id"
    t.bigint "order_id"
    t.datetime "used_at"
    t.decimal "discount_amount", precision: 10, scale: 2
    t.string "status", default: "active"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_coupons_on_code", unique: true
    t.index ["discount_id", "user_id"], name: "index_coupons_on_discount_id_and_user_id"
    t.index ["discount_id"], name: "index_coupons_on_discount_id"
    t.index ["order_id"], name: "index_coupons_on_order_id"
    t.index ["status"], name: "index_coupons_on_status"
    t.index ["used_at"], name: "index_coupons_on_used_at"
    t.index ["user_id"], name: "index_coupons_on_user_id"
  end

  create_table "credit_notes", force: :cascade do |t|
    t.bigint "invoice_id", null: false
    t.bigint "refund_id", null: false
    t.decimal "amount", precision: 10, scale: 2, null: false
    t.decimal "tax_amount", precision: 10, scale: 2, null: false
    t.datetime "voided_at"
    t.datetime "created_at", null: false
    t.index ["invoice_id"], name: "index_credit_notes_on_invoice_id"
    t.index ["refund_id"], name: "index_credit_notes_on_refund_id", unique: true
  end

  create_table "discounts", force: :cascade do |t|
    t.string "name", null: false
    t.text "description"
    t.string "discount_type", null: false
    t.decimal "value", precision: 10, scale: 2, null: false
    t.decimal "minimum_amount", precision: 10, scale: 2, default: "0.0"
    t.decimal "maximum_discount", precision: 10, scale: 2
    t.integer "usage_limit"
    t.integer "used_count", default: 0
    t.datetime "start_date"
    t.datetime "end_date"
    t.boolean "is_active", default: true
    t.string "code", null: false
    t.json "conditions"
    t.string "applies_to", default: "all"
    t.text "applies_to_ids"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_discounts_on_code", unique: true
    t.index ["discount_type"], name: "index_discounts_on_discount_type"
    t.index ["is_active"], name: "index_discounts_on_is_active"
    t.index ["start_date", "end_date"], name: "index_discounts_on_start_date_and_end_date"
  end

  create_table "domain_event_deliveries", force: :cascade do |t|
    t.bigint "domain_event_id", null: false
    t.string "subscriber", null: false
    t.datetime "created_at", null: false
    t.index ["domain_event_id", "subscriber"], name: "index_domain_event_deliveries_once", unique: true
  end

  create_table "domain_events", force: :cascade do |t|
    t.string "name", null: false
    t.jsonb "payload", null: false
    t.string "request_id"
    t.datetime "created_at", null: false
    t.datetime "published_at"
    t.uuid "uuid", default: -> { "gen_random_uuid()" }, null: false
    t.index ["id"], name: "index_domain_events_waiting", where: "(published_at IS NULL)"
    t.index ["published_at"], name: "index_domain_events_on_published_at"
  end

  create_table "idempotency_keys", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "key", null: false
    t.string "request_digest", limit: 64, null: false
    t.integer "response_status"
    t.text "response_body"
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_idempotency_keys_on_expires_at"
    t.index ["user_id", "key"], name: "index_idempotency_keys_on_user_id_and_key", unique: true
  end

  create_table "invoices", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "payment_id", null: false
    t.decimal "total_amount", precision: 10, scale: 2, null: false
    t.decimal "tax_amount", precision: 10, scale: 2, null: false
    t.string "currency", limit: 3, null: false
    t.jsonb "content", null: false
    t.datetime "created_at", null: false
    t.index ["order_id"], name: "index_invoices_on_order_id", unique: true
    t.index ["payment_id"], name: "index_invoices_on_payment_id", unique: true
  end

  create_table "jwt_blacklist_tokens", force: :cascade do |t|
    t.datetime "expires_at", null: false
    t.bigint "user_id"
    t.string "token_type", default: "access"
    t.text "reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "token_digest", limit: 64, null: false
    t.index ["expires_at"], name: "index_jwt_blacklist_tokens_on_expires_at"
    t.index ["token_digest"], name: "index_jwt_blacklist_tokens_on_token_digest", unique: true
    t.index ["token_type"], name: "index_jwt_blacklist_tokens_on_token_type"
    t.index ["user_id"], name: "index_jwt_blacklist_tokens_on_user_id"
  end

  create_table "notifications", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "notification_type", null: false
    t.string "title", null: false
    t.text "message", null: false
    t.boolean "read", default: false, null: false
    t.json "metadata"
    t.datetime "read_at"
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["notification_type"], name: "index_notifications_on_notification_type"
    t.index ["read"], name: "index_notifications_on_read"
    t.index ["user_id", "notification_type"], name: "index_notifications_on_user_id_and_notification_type"
    t.index ["user_id", "read"], name: "index_notifications_on_user_id_and_read"
    t.index ["user_id"], name: "index_notifications_on_user_id"
  end

  create_table "order_events", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "actor_id"
    t.string "event", null: false
    t.string "from_state"
    t.string "to_state"
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.index ["actor_id"], name: "index_order_events_on_actor_id"
    t.index ["order_id"], name: "index_order_events_on_order_id"
  end

  create_table "order_items", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "product_id", null: false
    t.integer "quantity"
    t.decimal "unit_price", precision: 10, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "product_variant_id"
    t.index ["order_id"], name: "index_order_items_on_order_id"
    t.index ["product_id"], name: "index_order_items_on_product_id"
    t.index ["product_variant_id"], name: "index_order_items_on_product_variant_id"
  end

  create_table "orders", force: :cascade do |t|
    t.string "customer_name"
    t.string "customer_email"
    t.string "customer_phone"
    t.decimal "total_amount", precision: 10, scale: 2
    t.string "status"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.datetime "confirmed_at"
    t.datetime "cancelled_at"
    t.text "cancellation_reason"
    t.string "tracking_number"
    t.string "carrier"
    t.datetime "shipped_at"
    t.datetime "delivered_at"
    t.text "delivery_notes"
    t.string "delivery_signature"
    t.decimal "discount_amount", precision: 10, scale: 2, default: "0.0"
    t.string "discount_code"
    t.bigint "discount_id"
    t.bigint "shipping_method_id"
    t.decimal "shipping_cost", precision: 10, scale: 2, default: "0.0"
    t.text "shipping_address"
    t.decimal "shipping_weight", precision: 10, scale: 2
    t.bigint "tax_rate_id"
    t.decimal "tax_amount", precision: 10, scale: 2, default: "0.0"
    t.decimal "tax_rate_value", precision: 5, scale: 2
    t.string "payment_status", default: "unpaid", null: false
    t.string "currency", limit: 3, default: "USD", null: false
    t.jsonb "shipping_address_snapshot"
    t.bigint "cart_id"
    t.index ["cart_id"], name: "index_orders_on_cart_id", unique: true
    t.index ["created_at"], name: "index_orders_on_created_at"
    t.index ["discount_code"], name: "index_orders_on_discount_code"
    t.index ["discount_id"], name: "index_orders_on_discount_id"
    t.index ["payment_status"], name: "index_orders_on_payment_status"
    t.index ["shipping_method_id"], name: "index_orders_on_shipping_method_id"
    t.index ["status", "created_at"], name: "index_orders_on_status_and_created_at"
    t.index ["status"], name: "index_orders_on_status"
    t.index ["tax_rate_id"], name: "index_orders_on_tax_rate_id"
    t.index ["user_id"], name: "index_orders_on_user_id"
  end

  create_table "password_reset_tokens", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token", null: false
    t.datetime "expires_at", null: false
    t.boolean "used", default: false
    t.string "ip_address"
    t.string "user_agent"
    t.json "metadata"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_password_reset_tokens_on_expires_at"
    t.index ["token"], name: "index_password_reset_tokens_on_token", unique: true
    t.index ["user_id", "used"], name: "index_password_reset_tokens_on_user_id_and_used"
    t.index ["user_id"], name: "index_password_reset_tokens_on_user_id"
  end

  create_table "payment_methods", force: :cascade do |t|
    t.string "name", null: false
    t.text "description"
    t.boolean "is_active", default: true, null: false
    t.string "gateway_type"
    t.json "gateway_config"
    t.decimal "processing_fee_percentage", precision: 5, scale: 2, default: "0.0"
    t.decimal "processing_fee_fixed", precision: 10, scale: 2, default: "0.0"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["gateway_type"], name: "index_payment_methods_on_gateway_type"
    t.index ["is_active"], name: "index_payment_methods_on_is_active"
    t.index ["name"], name: "index_payment_methods_on_name", unique: true
  end

  create_table "payment_webhook_events", force: :cascade do |t|
    t.string "gateway", limit: 20, null: false
    t.string "event_id", null: false
    t.string "event_type"
    t.bigint "payment_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["gateway", "event_id"], name: "index_payment_webhook_events_on_gateway_and_event_id", unique: true
    t.index ["payment_id"], name: "index_payment_webhook_events_on_payment_id"
  end

  create_table "payments", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "payment_method_id", null: false
    t.decimal "amount", precision: 10, scale: 2, null: false
    t.string "status", default: "pending", null: false
    t.string "transaction_id"
    t.text "gateway_response"
    t.datetime "processed_at"
    t.string "failure_reason"
    t.json "metadata"
    t.string "currency", default: "USD", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "capture_id"
    t.index ["capture_id"], name: "index_payments_on_capture_id", unique: true
    t.index ["created_at"], name: "index_payments_on_created_at"
    t.index ["order_id", "status"], name: "index_payments_on_order_id_and_status"
    t.index ["order_id"], name: "index_payments_on_order_id"
    t.index ["payment_method_id"], name: "index_payments_on_payment_method_id"
    t.index ["processed_at"], name: "index_payments_on_processed_at"
    t.index ["status"], name: "index_payments_on_status"
    t.index ["transaction_id"], name: "index_payments_on_transaction_id", unique: true
  end

  create_table "product_comparison_items", force: :cascade do |t|
    t.bigint "product_comparison_id", null: false
    t.bigint "product_id", null: false
    t.integer "position", default: 0
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["position"], name: "index_product_comparison_items_on_position"
    t.index ["product_comparison_id", "product_id"], name: "index_pci_on_comparison_and_product", unique: true
    t.index ["product_comparison_id"], name: "index_product_comparison_items_on_product_comparison_id"
    t.index ["product_id"], name: "index_product_comparison_items_on_product_id"
  end

  create_table "product_comparisons", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.text "product_ids", null: false
    t.string "name", limit: 255
    t.json "comparison_data"
    t.boolean "is_public", default: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["is_public"], name: "index_product_comparisons_on_is_public"
    t.index ["user_id", "created_at"], name: "index_product_comparisons_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_product_comparisons_on_user_id"
  end

  create_table "product_review_votes", force: :cascade do |t|
    t.bigint "product_review_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["product_review_id", "user_id"], name: "index_product_review_votes_on_product_review_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_product_review_votes_on_user_id"
  end

  create_table "product_reviews", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "product_id", null: false
    t.integer "rating", null: false
    t.string "title", limit: 255
    t.text "content"
    t.integer "helpful_count", default: 0
    t.boolean "verified_purchase", default: false
    t.string "status", default: "pending"
    t.json "metadata"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_product_reviews_on_created_at"
    t.index ["product_id", "rating"], name: "index_product_reviews_on_product_id_and_rating"
    t.index ["product_id", "status"], name: "index_product_reviews_on_product_id_and_status"
    t.index ["product_id"], name: "index_product_reviews_on_product_id"
    t.index ["user_id", "product_id"], name: "index_product_reviews_on_user_id_and_product_id", unique: true
    t.index ["user_id"], name: "index_product_reviews_on_user_id"
  end

  create_table "product_variants", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.string "name", null: false
    t.string "sku", null: false
    t.decimal "price", precision: 10, scale: 2, null: false
    t.integer "stock_quantity", default: 0, null: false
    t.boolean "is_active", default: true, null: false
    t.integer "position", default: 0
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["is_active"], name: "index_product_variants_on_is_active"
    t.index ["product_id", "position"], name: "index_product_variants_on_product_id_and_position"
    t.index ["product_id"], name: "index_product_variants_on_product_id"
    t.index ["sku"], name: "index_product_variants_on_sku", unique: true
  end

  create_table "product_wishlists", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "product_id", null: false
    t.text "notes"
    t.integer "priority", default: 0
    t.json "metadata"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["priority"], name: "index_product_wishlists_on_priority"
    t.index ["product_id"], name: "index_product_wishlists_on_product_id"
    t.index ["user_id", "created_at"], name: "index_product_wishlists_on_user_id_and_created_at"
    t.index ["user_id", "product_id"], name: "index_product_wishlists_on_user_id_and_product_id", unique: true
    t.index ["user_id"], name: "index_product_wishlists_on_user_id"
  end

  create_table "products", force: :cascade do |t|
    t.string "name"
    t.text "description"
    t.decimal "price", precision: 10, scale: 2
    t.bigint "brand_id", null: false
    t.bigint "category_id", null: false
    t.integer "stock_quantity"
    t.string "image_url"
    t.text "specifications"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "weight", precision: 10, scale: 2, default: "0.5"
    t.string "status", default: "active", null: false
    t.string "slug", null: false
    t.string "meta_title"
    t.string "meta_description"
    t.index ["brand_id"], name: "index_products_on_brand_id"
    t.index ["category_id"], name: "index_products_on_category_id"
    t.index ["description"], name: "index_products_on_description_trigram", opclass: :gin_trgm_ops, using: :gin
    t.index ["name"], name: "index_products_on_name_trigram", opclass: :gin_trgm_ops, using: :gin
    t.index ["price", "stock_quantity"], name: "index_products_on_price_and_stock_quantity"
    t.index ["price"], name: "index_products_on_price"
    t.index ["slug"], name: "index_products_on_slug", unique: true
    t.index ["status"], name: "index_products_on_status"
    t.index ["stock_quantity"], name: "index_products_on_stock_quantity"
  end

  create_table "promotions", force: :cascade do |t|
    t.string "name", null: false
    t.text "description"
    t.string "promotion_type", null: false
    t.json "conditions"
    t.json "benefits"
    t.datetime "start_date"
    t.datetime "end_date"
    t.boolean "is_active", default: true
    t.integer "usage_limit"
    t.integer "used_count", default: 0
    t.string "priority", default: "normal"
    t.boolean "stackable", default: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["is_active"], name: "index_promotions_on_is_active"
    t.index ["priority"], name: "index_promotions_on_priority"
    t.index ["promotion_type"], name: "index_promotions_on_promotion_type"
    t.index ["start_date", "end_date"], name: "index_promotions_on_start_date_and_end_date"
  end

  create_table "refunds", force: :cascade do |t|
    t.bigint "payment_id", null: false
    t.bigint "requested_by_id"
    t.decimal "amount", precision: 10, scale: 2, null: false
    t.string "status", default: "pending", null: false
    t.string "reason"
    t.string "idempotency_key", null: false
    t.string "gateway_refund_id"
    t.string "failure_reason"
    t.datetime "processed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["payment_id", "idempotency_key"], name: "index_refunds_on_payment_id_and_idempotency_key", unique: true
    t.index ["requested_by_id"], name: "index_refunds_on_requested_by_id"
    t.check_constraint "amount > 0::numeric", name: "refunds_amount_positive"
  end

  create_table "return_items", force: :cascade do |t|
    t.bigint "return_request_id", null: false
    t.bigint "order_item_id", null: false
    t.integer "quantity", null: false
    t.text "reason"
    t.string "condition", default: "unopened"
    t.decimal "refund_amount", precision: 10, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_item_id"], name: "index_return_items_on_order_item_id"
    t.index ["return_request_id"], name: "index_return_items_on_return_request_id"
  end

  create_table "return_requests", force: :cascade do |t|
    t.bigint "order_id", null: false
    t.bigint "user_id", null: false
    t.string "status", default: "pending", null: false
    t.text "reason"
    t.datetime "requested_at"
    t.datetime "processed_at"
    t.decimal "refund_amount", precision: 10, scale: 2, default: "0.0"
    t.string "return_type", default: "refund"
    t.text "admin_notes"
    t.datetime "approved_at"
    t.datetime "rejected_at"
    t.text "rejection_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id", "status"], name: "index_return_requests_on_order_id_and_status"
    t.index ["order_id"], name: "index_return_requests_on_order_id"
    t.index ["status"], name: "index_return_requests_on_status"
    t.index ["user_id"], name: "index_return_requests_on_user_id"
  end

  create_table "shipping_methods", force: :cascade do |t|
    t.string "name", null: false
    t.text "description"
    t.decimal "base_cost", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "handling_fee", precision: 10, scale: 2, default: "0.0", null: false
    t.boolean "is_active", default: true, null: false
    t.integer "estimated_days", default: 3, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["is_active"], name: "index_shipping_methods_on_is_active"
    t.index ["name"], name: "index_shipping_methods_on_name", unique: true
  end

  create_table "shipping_zone_methods", force: :cascade do |t|
    t.bigint "shipping_zone_id", null: false
    t.bigint "shipping_method_id", null: false
    t.decimal "cost_multiplier", precision: 5, scale: 2, default: "1.0", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["shipping_method_id"], name: "index_shipping_zone_methods_on_shipping_method_id"
    t.index ["shipping_zone_id", "shipping_method_id"], name: "index_shipping_zone_methods_unique", unique: true
    t.index ["shipping_zone_id"], name: "index_shipping_zone_methods_on_shipping_zone_id"
  end

  create_table "shipping_zones", force: :cascade do |t|
    t.string "name", null: false
    t.string "country_code", null: false
    t.string "region"
    t.decimal "base_cost", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "cost_per_kg", precision: 10, scale: 2, default: "0.0", null: false
    t.decimal "free_shipping_threshold", precision: 10, scale: 2
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["country_code", "region"], name: "index_shipping_zones_on_country_code_and_region"
    t.index ["country_code"], name: "index_shipping_zones_on_country_code"
  end

  create_table "stock_alerts", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.string "alert_type", null: false
    t.integer "threshold", null: false
    t.integer "current_stock", null: false
    t.string "status", default: "active", null: false
    t.datetime "triggered_at", null: false
    t.datetime "resolved_at"
    t.boolean "notification_sent", default: false, null: false
    t.text "message"
    t.json "metadata"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["alert_type"], name: "index_stock_alerts_on_alert_type"
    t.index ["notification_sent"], name: "index_stock_alerts_on_notification_sent"
    t.index ["product_id", "alert_type", "status"], name: "index_stock_alerts_on_product_id_and_alert_type_and_status"
    t.index ["product_id"], name: "index_stock_alerts_on_product_id"
    t.index ["status", "notification_sent"], name: "index_stock_alerts_on_status_and_notification_sent"
    t.index ["status"], name: "index_stock_alerts_on_status"
    t.index ["triggered_at"], name: "index_stock_alerts_on_triggered_at"
  end

  create_table "stock_movements", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.string "movement_type", null: false
    t.integer "quantity", null: false
    t.integer "previous_quantity", null: false
    t.integer "new_quantity", null: false
    t.string "reason"
    t.string "reference_type"
    t.integer "reference_id"
    t.json "metadata"
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_stock_movements_on_created_at"
    t.index ["movement_type", "created_at"], name: "index_stock_movements_on_movement_type_and_created_at"
    t.index ["movement_type"], name: "index_stock_movements_on_movement_type"
    t.index ["product_id", "created_at"], name: "index_stock_movements_on_product_id_and_created_at"
    t.index ["product_id"], name: "index_stock_movements_on_product_id"
    t.index ["reference_type", "reference_id"], name: "index_stock_movements_on_reference_type_and_reference_id"
    t.index ["user_id"], name: "index_stock_movements_on_user_id"
  end

  create_table "tax_rates", force: :cascade do |t|
    t.string "name", null: false
    t.string "country_code", null: false
    t.string "region"
    t.bigint "category_id"
    t.decimal "tax_rate", precision: 5, scale: 2, null: false
    t.string "tax_type", default: "VAT", null: false
    t.boolean "is_active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["category_id"], name: "index_tax_rates_on_category_id"
    t.index ["country_code", "region"], name: "index_tax_rates_on_country_code_and_region"
    t.index ["country_code"], name: "index_tax_rates_on_country_code"
    t.index ["is_active"], name: "index_tax_rates_on_is_active"
  end

  create_table "user_addresses", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "address_type", default: "shipping"
    t.string "full_name", null: false
    t.string "phone"
    t.string "address_line1", null: false
    t.string "address_line2"
    t.string "city", null: false
    t.string "state"
    t.string "postal_code", null: false
    t.string "country", default: "VN", null: false
    t.boolean "is_default", default: false
    t.json "metadata"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_user_addresses_on_created_at"
    t.index ["user_id", "address_type"], name: "index_user_addresses_on_user_id_and_address_type"
    t.index ["user_id", "is_default"], name: "index_user_addresses_on_user_id_and_is_default"
    t.index ["user_id"], name: "index_user_addresses_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "name"
    t.string "email"
    t.string "password_digest"
    t.string "role"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "email_verified_at"
    t.string "email_verification_token"
    t.string "first_name"
    t.string "last_name"
    t.string "phone"
    t.date "date_of_birth"
    t.string "gender"
    t.text "bio"
    t.json "preferences"
    t.bigint "token_version", default: 0, null: false
    t.index ["date_of_birth"], name: "index_users_on_date_of_birth"
    t.index ["email"], name: "index_users_on_email_unique", unique: true
    t.index ["email_verification_token"], name: "index_users_on_email_verification_token", unique: true
    t.index ["phone"], name: "index_users_on_phone"
  end

  create_table "variant_options", force: :cascade do |t|
    t.bigint "product_variant_id", null: false
    t.string "option_type", null: false
    t.string "option_value", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["product_variant_id", "option_type"], name: "index_variant_options_on_product_variant_id_and_option_type"
    t.index ["product_variant_id"], name: "index_variant_options_on_product_variant_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "cart_items", "carts"
  add_foreign_key "cart_items", "product_variants"
  add_foreign_key "cart_items", "products"
  add_foreign_key "carts", "users"
  add_foreign_key "categories", "categories", column: "parent_id"
  add_foreign_key "coupons", "discounts"
  add_foreign_key "coupons", "orders"
  add_foreign_key "coupons", "users"
  add_foreign_key "credit_notes", "invoices"
  add_foreign_key "credit_notes", "refunds"
  add_foreign_key "domain_event_deliveries", "domain_events", on_delete: :cascade
  add_foreign_key "idempotency_keys", "users", on_delete: :cascade
  add_foreign_key "invoices", "orders"
  add_foreign_key "invoices", "payments"
  add_foreign_key "jwt_blacklist_tokens", "users", on_delete: :nullify
  add_foreign_key "order_events", "orders"
  add_foreign_key "order_events", "users", column: "actor_id", on_delete: :nullify
  add_foreign_key "order_items", "orders"
  add_foreign_key "order_items", "product_variants"
  add_foreign_key "order_items", "products"
  add_foreign_key "orders", "carts", on_delete: :nullify
  add_foreign_key "orders", "discounts"
  add_foreign_key "orders", "shipping_methods"
  add_foreign_key "orders", "tax_rates"
  add_foreign_key "orders", "users"
  add_foreign_key "password_reset_tokens", "users"
  add_foreign_key "payment_webhook_events", "payments", on_delete: :nullify
  add_foreign_key "payments", "orders"
  add_foreign_key "payments", "payment_methods"
  add_foreign_key "product_comparison_items", "product_comparisons", on_delete: :cascade
  add_foreign_key "product_comparison_items", "products", on_delete: :cascade
  add_foreign_key "product_comparisons", "users"
  add_foreign_key "product_review_votes", "product_reviews"
  add_foreign_key "product_review_votes", "users"
  add_foreign_key "product_reviews", "products"
  add_foreign_key "product_reviews", "users"
  add_foreign_key "product_variants", "products"
  add_foreign_key "product_wishlists", "products"
  add_foreign_key "product_wishlists", "users"
  add_foreign_key "products", "brands"
  add_foreign_key "products", "categories"
  add_foreign_key "refunds", "payments"
  add_foreign_key "refunds", "users", column: "requested_by_id", on_delete: :nullify
  add_foreign_key "return_items", "order_items"
  add_foreign_key "return_items", "return_requests"
  add_foreign_key "return_requests", "orders"
  add_foreign_key "return_requests", "users"
  add_foreign_key "shipping_zone_methods", "shipping_methods"
  add_foreign_key "shipping_zone_methods", "shipping_zones"
  add_foreign_key "stock_alerts", "products"
  add_foreign_key "stock_movements", "products"
  add_foreign_key "stock_movements", "users"
  add_foreign_key "tax_rates", "categories"
  add_foreign_key "user_addresses", "users"
  add_foreign_key "variant_options", "product_variants"
end
