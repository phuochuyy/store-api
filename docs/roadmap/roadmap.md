# Roadmap (chạy hoàn toàn ở local)

> Cập nhật theo commit: `2ba3302` · Khoảng trống được phân tích ở [target-stack-gap.md](target-stack-gap.md) · Danh sách lỗi ở [known-issues.md](../known-issues.md)

**Nguyên tắc**
- Làm theo thứ tự giai đoạn. Mỗi giai đoạn gồm nhiều PR nhỏ trên nhánh riêng, PR nào cũng phải pass `bin/ci`.
- Sửa lỗi xong thì cập nhật trạng thái `KI-xxx`, và chỉ nâng ngưỡng coverage, không hạ.
- Giai đoạn 0 và 1 là nền móng. Không nên làm microservice hay K8s khi monolith còn lỗi phân quyền.

**Chi phí cloud của mọi giai đoạn: 0đ.**

```mermaid
flowchart LR
  P0[0 · Sửa lỗi] --> P1[1 · Đồng nhất]
  P1 --> PE[E · Ecommerce features]
  PE --> P2[2 · PostgreSQL]
  P1 --> P3[3 · Observability]
  P2 --> P4[4 · Microservices]
  P3 --> P4
  P4 --> P5[5 · DynamoDB]
  P1 --> P6[6 · Container & IaC]
  P6 --> P7[7 · Viết bài]
  P4 --> P7
```

---

## Giai đoạn 0 · Sửa lỗi nghiêm trọng
**Mục tiêu:** không còn lỗ hổng phân quyền nào, luồng đặt hàng đến giao hàng chạy được đầu cuối.

| # | Việc | KI | Tiêu chí xong | Trạng thái |
|---|---|---|---|---|
| 0.1 | Bỏ whitelist spec trong `.gitignore` | [KI-020](../known-issues.md#ki-020) | `git check-ignore spec/models/x_spec.rb` không còn kết quả | ✅ #47 |
| 0.2 | Sửa `authorize!`: dừng action, hỗ trợ truyền class | [KI-003](../known-issues.md#ki-003) | Spec ở concern: action không chạy khi bị 403 | ✅ #48 |
| 0.3 | Variants và addresses kế thừa đúng base controller | [KI-002](../known-issues.md#ki-002) | Request spec 200/401/403. Spec kiểm tra mọi controller v1 kế thừa `Api::V1::BaseController` | ✅ #49 |
| 0.4 | Returns: chỉ admin được approve/reject/complete | [KI-001](../known-issues.md#ki-001) | Request spec: customer nhận 403 và DB không đổi | ✅ #50 |
| 0.x | (phát sinh) Ruby 3.4.5 → 3.4.13 và Brakeman 8.1.1, để job `security` xanh lại | [KI-021](../known-issues.md#ki-021) | Brakeman 0 cảnh báo, image Docker build được | ✅ #46 |
| 0.5 | Kiểm tra chủ sở hữu ở payments#show và order items | [KI-004](../known-issues.md#ki-004), [KI-005](../known-issues.md#ki-005) | Truy cập tài nguyên của người khác trả 404 | ✅ #52 |
| 0.6 | Tách `payment_status` khỏi `fulfillment_status` hoặc cho phép `paid → confirmed`; bỏ `status` khỏi params của admin, thay bằng action riêng | [KI-007](../known-issues.md#ki-007), [KI-008](../known-issues.md#ki-008) | Spec luồng pending → paid → confirmed → shipped → delivered | ✅ #53 |
| 0.7 | Blacklist lưu `token_digest` hoặc `jti` | [KI-006](../known-issues.md#ki-006) | Spec logout pass trên **MySQL** với token thật | ✅ #55 |
| 0.8 | Sửa `before_send` của Sentry | [KI-009](../known-issues.md#ki-009) | Unit test lambda lọc `password` và `token` | ✅ #56 |
| 0.9 | Đếm lượt dùng discount một cách atomic, chặn khi vượt giới hạn | [KI-010](../known-issues.md#ki-010) | Spec đồng thời: N thread chạy song song, `used_count` ≤ giới hạn | ✅ #58 |
| 0.10 | Thanh toán `cash_on_delivery` / `bank_transfer`: tạo payment `pending`, admin xác nhận đã nhận tiền; bỏ `wallet` và nhánh `square`, hoặc làm cho đủ | [KI-025](../known-issues.md#ki-025) | Spec luồng COD: đặt hàng → giao → admin xác nhận → `paid`. Mọi `gateway_type` trong enum đều có spec thanh toán | ✅ #60 |
| 0.11 | Promotions: sửa `apply` (thiếu `set_promotion`), kiểm tra chủ đơn ở `apply` và `applicable`; chỉ cho áp mã giảm giá khi đơn còn `pending` và chưa trả tiền | [KI-030](../known-issues.md#ki-030), [KI-032](../known-issues.md#ki-032) | Request spec: chủ đơn 200, người lạ 404, đơn đã giao 422 | ✅ #62 |

**Kỹ năng thể hiện:** phát hiện và sửa lỗi bảo mật, viết test cho tình huống đồng thời, thiết kế state machine.

**Đã làm được (giai đoạn 0 xong ngày 26/11/2026):**
- **Không còn lỗi Critical hay High nào đang mở.** Đã sửa 17 lỗi, qua 12 PR sửa code (#46–#62).
- **Luồng mua hàng chạy được đầu cuối qua API:** đặt hàng → thanh toán → giao hàng, cả trả trước lẫn trả sau, với mọi phương thức thanh toán.
- **Trên MySQL:** logout và xoay vòng refresh token đã hoạt động.
- **Bộ đếm lượt dùng** của mã giảm giá và promotion nguyên tử, có spec chạy đồng thời.
- **Mỗi bản sửa** đều đi kèm spec fail trên code cũ.
- **Coverage dòng** tăng từ 37% lên 49% (cùng một cách đo). Khi đo giống CI, tức có eager load, con số là 59,5%.

**Còn lại trước giai đoạn 1:**
- ~~Nâng ngưỡng coverage~~: đã nâng lên 58% số dòng và 32% số nhánh ở #64, khi local bắt đầu đo giống CI. Sau đợt sửa lỗi Medium, ngưỡng được nâng tiếp lên 60% và 34%.
- ~~Sửa các lỗi Medium còn mở~~: KI-011, KI-012, KI-013, KI-024 và KI-031 đã sửa ở #66–#70. Giờ không còn lỗi Medium nào đang mở.

## Giai đoạn 1 · Đồng nhất và làm sạch
**Mục tiêu:** chỉ còn một cách làm cho mỗi việc, và Swagger là nguồn sự thật được CI kiểm tra.

- **Phân quyền:** chỉ dùng Policy qua `before_action`. Bỏ `ensure_admin!` và các lần gọi `admin_only!` rải rác. Dùng tới `DiscountPolicy`, `PromotionPolicy` và `CategoryPolicy` đang bị bỏ không ([KI-018](../known-issues.md#ki-018)).
- **Pagination:** chỉ dùng `Common::Pagination`, giới hạn 100 bản ghi mỗi trang, mọi endpoint list trả cùng một dạng meta.
- **Code chết:** xóa theo danh sách ở [KI-017](../known-issues.md#ki-017), sửa `make docs` ([KI-019](../known-issues.md#ki-019)).
- **Contract test:** viết rswag cho mọi endpoint. Thêm job CI so sánh route với path trong Swagger và so sánh YAML với JSON ([KI-015](../known-issues.md#ki-015)).
- **Bỏ N+1** trong serializer (ví dụ `products.count` ở Brand). Dùng gem `bullet` khi chạy test.
- **Tiêu chí xong:**
  - Coverage dòng ≥ 70%, đo giống CI. Mục tiêu cũ là 60%, đặt khi local còn đo mà không eager load (lúc đó là 49%).
  - Không còn controller nào thiếu request spec.
  - CI fail khi Swagger lệch với route.

**Kỹ năng thể hiện:** thiết kế API nhất quán, tài liệu hóa API, refactor an toàn có test bảo vệ.

## Phase E · Ecommerce features (minimal real shop)
**Goal:** a customer can pick a variant, check out from the cart, pay for real through Stripe or PayPal sandboxes, receive emails, get the goods, download an invoice, and return items for a refund. Admins see each order's full history. The gaps come from the [ecommerce domain tree](../onboarding/06-ecommerce-domain-tree.md).

**Decisions:** international market (USD, Stripe test mode, PayPal sandbox, zone-based shipping as today); minimal-shop scope; starts after phase 1 and before phase 2.

| # | Work | Done when |
|---|---|---|
| E1 | **Cart variants:** unique index on `(cart_id, product_id, product_variant_id)` with `nulls_not_distinct`; `Cart#add_product` and `CartService` take a variant and check its stock | Two sizes of one shirt fit in one cart; exceeding a variant's stock returns 422 |
| E2 | **Checkout from the cart:** `POST /checkout/preview` (quote, no writes) and `POST /checkout` with a required `Idempotency-Key` header (moved here from phase 2). One transaction: current prices, items and stock through `OrderCreationService`, an address snapshot in `orders.shipping_address_snapshot` (jsonb), shipping and tax through the existing calculators, the discount code, `orders.currency`, cart marked `completed`. `POST /orders` and order items become admin-only | Total = subtotal − discount + shipping + tax; the same `Idempotency-Key` returns the same order; running out of stock mid-way rolls everything back |
| E3 | **Real payments:** `stripe` and `paypal-server-sdk` gems behind a gateway adapter (`Stripe`, `Paypal`, `Fake` for tests). Online payments become asynchronous: `processing` until the webhook completes them; webhooks verified with the gateways' own SDKs. A `refunds` table for repeated partial refunds. Drop the simulated `wallet` gateway. `ExpireUnpaidOrdersJob` cancels online orders still unpaid after 30 minutes | A Stripe CLI test card marks an order `paid`; two partial refunds work; an abandoned order cancels itself and restocks |
| E4 | **Transactional email:** one `Orders::Notifier` for in-app notifications and email; `OrderMailer` (placed, paid, shipped, delivered, cancelled, refunded) and `ReturnMailer`; SMTP through ENV in production; `AbandonedCartJob` | Specs check `ActionMailer::Base.deliveries` at every step; a mail failure never fails an order |
| E5 | **Invoices and order history:** `order_events` written in the same transaction as every order and payment change, plus admin notes; `GET /orders/:id/events`. `invoices` numbered from a PostgreSQL sequence, issued when the order is paid, PDF through `prawn`, credit notes for refunds. Drop the unused `payment_histories` table | A full order lifecycle has every event in order; invoice numbers never collide under concurrency |
| E6 | **Catalog:** product status `draft / active / archived` (customers and the search index see only `active`); slugs and SEO fields; category tree with `parent_id` (max depth 3); `dependent: :restrict_with_error` on brands and categories | No public endpoint exposes a draft product; deleting a category that still has products returns 422 |

**Order:** E1 → E2 → E3, then E4, E5 and E6 in any order. About 14–18 PRs, each with request specs and Swagger.

**Out of scope:** OAuth/2FA, loyalty and gift cards, several warehouses, CMS, staff roles, CSV export, carrier integration, split shipments, back-in-stock notifications, search facets (already in phase 2).

## Giai đoạn 2 · Dữ liệu PostgreSQL
- **Rà toàn bộ cột `string`** chứa token, URL và mã code. Chuẩn hóa collation cho các cột `code` ([03-data-model](../onboarding/03-data-model.md#quy-ước-khi-viết-migration)).
- **Idempotency key cho `POST /payments` và tạo đơn:** moved to phase E (E2).
- **Read replica giả lập:** Rails multiple databases (`reading`/`writing`) chạy trên một PostgreSQL primary và một replica trong compose.
- **Elasticsearch:** thêm facet (brand, category, khoảng giá), autocomplete, và dashboard so sánh độ trễ giữa ES và SQL.
- **Tiêu chí xong:** CI xanh trên PostgreSQL. Có tài liệu "chạy với replica".

## Giai đoạn 3 · Observability (tương đương Datadog/Bugsnag)
- **Log:** giữ lograge, thêm `trace_id`, đẩy về Loki.
- **Metrics:** `yabeda-rails`, `yabeda-sidekiq`, `yabeda-puma` → Prometheus → Grafana. Đo latency theo route, độ dài hàng đợi, tỉ lệ lỗi.
- **Tracing:** `opentelemetry-instrumentation-all` → Jaeger hoặc Tempo.
- **Error tracking:** GlitchTip tự host. Không cần đổi code vì tương thích Sentry SDK.
- **Load test:** k6 cho tìm kiếm sản phẩm và tạo đơn. Đặt SLO, ví dụ p95 < 300 ms.
- Tất cả nằm trong `docker-compose.observability.yml` riêng.
- **Tiêu chí xong:** từ một request lỗi tìm được log, trace và error tương ứng chỉ qua `request_id`. Có bài viết "từ log đến nguyên nhân".

## Giai đoạn 4 · Hướng microservices
**Phải theo đúng thứ tự:** tách module trong monolith trước, sau đó mới tách thành service.

1. **Modular monolith:** dùng `packwerk` để chia package theo domain trong [02-domain-map](../onboarding/02-domain-map.md). Bật kiểm tra dependency trong CI.
2. **Domain event:**
   - Thay callback `Payment → Order` và các lệnh `Notification.create!` gọi trực tiếp bằng event, ví dụ `OrderConfirmed`, `PaymentCompleted`.
   - Ghi event vào bảng `outbox_events` **trong cùng transaction** với dữ liệu nghiệp vụ, rồi dùng relay job để publish.
3. **Tách Notification service** làm service đầu tiên, vì đây là phần ít coupling nhất:
   - Viết bằng Rails API nhỏ, hoặc bằng một ngôn ngữ khác như Go hay Node để thể hiện khả năng làm việc đa ngôn ngữ.
   - Service có DB riêng và nhận event qua RabbitMQ.
4. **Search service:** chỉ đọc, đồng bộ dữ liệu từ event `ProductChanged`.
5. **Order và Inventory:** chỉ viết ADR cho phương án saga hoặc giữ hàng (reservation), chưa triển khai.
- **Tiêu chí xong:**
  - Tắt Notification service thì việc đặt hàng vẫn thành công.
  - Bật lại thì các event còn tồn được xử lý tiếp.

**Kỹ năng thể hiện:** refactor sang microservices, thiết kế kiến trúc, lựa chọn middleware có lập luận ([target-stack-gap](target-stack-gap.md#gợi-ý-chọn-middleware-để-lập-luận-khi-phỏng-vấn)).

## Giai đoạn 5 · DynamoDB
- **Chuyển JWT blacklist sang DynamoDB Local**, dùng `aws-sdk-dynamodb` và trỏ endpoint về local.
  - Partition key là `jti`, dùng TTL attribute để tự xóa bản ghi hết hạn.
  - Bỏ được `JwtCleanupJob`.
- Viết adapter theo interface, để chuyển qua lại giữa backend Redis/DB và DynamoDB bằng biến môi trường.
- **Tiêu chí xong:** chạy được cả hai backend, có benchmark so sánh, CI chạy DynamoDB Local như một service container.

## Giai đoạn 6 · Container và IaC
| Việc | Công cụ | Tiêu chí xong |
|---|---|---|
| Dockerfile production: multi-stage, non-root, có jemalloc, bootsnap precompile | Docker | Image < 300 MB, chạy với `RAILS_ENV=production` |
| Thêm worker Sidekiq vào prod compose. Phần kết nối DB đã sửa ở #66 ([KI-013](../known-issues.md#ki-013)) | Compose | `docker compose -f docker-compose.prod.yml up` thì cả `web` lẫn `worker` đều healthy |
| CD: push image lên GHCR khi merge vào main | GitHub Actions | Image được gắn tag theo SHA |
| Helm chart gồm web, worker, migration Job, HPA | kind + Helm | `helm install` trên kind, chạy được rolling update |
| Terraform tạo S3 (Active Storage), DynamoDB, SQS trên LocalStack | Terraform + LocalStack | `terraform apply` idempotent, có module tách riêng |
| Packer build image từ cùng các bước với Dockerfile | Packer (builder docker) | Image chạy giống bản build bằng Docker |
| Ansible provision VM (Docker, user, firewall) và deploy compose | Ansible + Multipass | Chạy playbook lần thứ hai không còn thay đổi nào |

**Ghi chú:** khi đã có cloud, chỉ cần đổi provider và endpoint của Terraform. Code và chart giữ nguyên.

## Giai đoạn 7 · Chia sẻ ra bên ngoài
Mỗi giai đoạn nên kết thúc bằng một bài viết ngắn:
- Giai đoạn 0: *"5 lỗi phân quyền tôi tìm thấy khi đọc một Rails API"*
- Giai đoạn 4: *"Transactional outbox trong Rails, không cần Kafka"*

Có thể tách các phần dùng lại được thành gem OSS nhỏ, ví dụ outbox relay hoặc bộ kiểm tra Swagger lệch với route.
