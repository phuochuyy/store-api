# Operations

## Services

Rails, Sidekiq and the notification service run on the machine; what they depend on runs in Docker.

| Service | Start it with | Port |
|---|---|---|
| PostgreSQL 15 | `docker compose up -d` | 5433 |
| Read replica (optional) | `docker compose --profile replica up -d replica` | 5435 |
| Redis 7 | `docker compose up -d` | 6379 |
| [DynamoDB Local](#dynamodb) | `docker compose up -d` | 8001 |
| Elasticsearch 9 (optional) | `docker compose --profile search up -d elasticsearch` | 9200 |
| Prometheus, Loki, Alloy, Tempo, GlitchTip and Grafana (optional) | `docker compose --profile monitoring up -d prometheus loki alloy tempo glitchtip grafana` | 9090, 3100, 12345, 3200 and 4318, 8000, 3001 |
| Rails | `bin/dev` | 3000 |
| Sidekiq | `bundle exec sidekiq` | |
| [Notification service](#notification-service) (optional) | `cd services/notifications && bin/rails server` | 3400 |

If port 5433 is taken, map another one and set `DATABASE_PORT`. `make help` lists shortcuts for everyday tasks.

## Environment variables

Development needs none of them. `.env.example` and `application.yml.example` are out of date: don't copy their database settings.

| Variable | Default | Meaning |
|---|---|---|
| `DATABASE_HOST`, `DATABASE_PORT` | `127.0.0.1`, `5433` | |
| `DATABASE_NAME`, `DATABASE_USERNAME`, `DATABASE_PASSWORD` | `store_api_production`, `store_api`, none | Production only |
| `DATABASE_REPLICA_HOST`, `DATABASE_REPLICA_PORT` | none, `DATABASE_PORT` | The [read replica](#read-replica). Without a host everything uses the primary |
| `REDIS_URL` | `redis://localhost:6379/0` | Cache, Sidekiq |
| `AWS_ENDPOINT_URL_DYNAMODB` | `http://localhost:8001`, none in production | Where [DynamoDB](#dynamodb) is. Without it, production uses the real one |
| `AWS_REGION`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` | none | Production only. On a server in AWS, a role can replace the keys |
| `REVOKED_TOKENS_TABLE` | `store_api_<environment>_revoked_tokens` | |
| `UPLOADS_BUCKET` | none | Production only. The S3 bucket for [uploaded files](#aws). Without it they are in the folder `storage` |
| `JWT_SECRET_KEY` | `secret_key_base` | Signs the tokens |
| `REQUIRE_EMAIL_VERIFICATION` | `false` | `true` refuses sign-in until the email is verified |
| `SEARCH_BACKEND`, `ELASTICSEARCH_URL` | `sql`, none | `elasticsearch` turns on Elasticsearch |
| `STRIPE_SECRET_KEY` | none | Turns on real Stripe payments. Without it they are simulated, and refused in production |
| `PAYPAL_CLIENT_ID`, `PAYPAL_CLIENT_SECRET` | none | The same for PayPal |
| `PAYPAL_ENVIRONMENT` | `sandbox` | `live` moves real money |
| `PAYPAL_RETURN_URL` | none | The shop's page where PayPal sends the customer back, whether they approved or not |
| `STRIPE_WEBHOOK_SECRET`, `PAYPAL_WEBHOOK_ID` | none | Without it, the gateway's webhooks answer 503 |
| `SHOP_NAME`, `SHOP_ADDRESS`, `SHOP_TAX_ID` | `Store API`, none, none | The seller on invoices. A change only applies to new ones |
| `SMTP_ADDRESS` | none | The mail server, in production. Without it emails are dropped |
| `SMTP_PORT`, `SMTP_USERNAME`, `SMTP_PASSWORD` | `587`, none, none | The connection always uses STARTTLS |
| `SMTP_DOMAIN` | `HOST` | The name the app gives itself to the mail server |
| `MAIL_FROM` | `noreply@store-api.com` | Sender of every email |
| `NOTIFICATIONS_URL` | `http://localhost:3400` | Where the [notification service](#notification-service) is |
| `NOTIFICATIONS_TOKEN` | `development`, none in production | What the store shows to the service. Both need the same |
| `SENTRY_DSN` | none | Where to send [errors](#errors). Without it they are only in the log |
| `APP_VERSION` | `1.0.0` | The release named in errors and traces |
| `METRICS_TOKEN` | none | The token Prometheus sends for `/metrics`. In production the page does not exist without it |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | none | Where to send [traces](#traces). Without it nothing is recorded |
| `BLOCKED_IPS` | none | Comma-separated addresses to refuse |
| `SEED_DEMO_DATA` | none | `true` lets the demo seed run in production. **It deletes all existing data** and creates an admin with a known password |

## Two-factor sign-in

Admins sign in with their password and a code from an authenticator app, in development too. Customers only need their password. [How it works](architecture.md#authentication).

1. Send `POST /api/v1/auth/login` with email and password. The answer is 403 and has `two_factor_setup.secret`.
2. Add that secret to an authenticator app. Without one, this prints the current code:

   ```bash
   bundle exec ruby -rrotp -e 'puts ROTP::TOTP.new("THE_SECRET").now'
   ```

3. Send the request again with `otp_code`. Keep the `recovery_codes` in the answer: they are shown only once, and each replaces a code from the app one time.

| Problem | What to do |
|---|---|
| New phone | `POST /api/v1/auth/two_factor/reset` with a code, then sign in and set it up again |
| Phone lost | The same, with a recovery code to sign in and another one to reset |
| Phone and recovery codes lost | On the server: `bin/rails two_factor:reset EMAIL=admin@example.com` |
| `SECRET_KEY_BASE` changed, also by restoring a backup on a new server | Nobody can read the secrets any more, and admins get a 500 when they sign in. Run the same command for each of them |

## Stripe in test mode

You need a Stripe account and the [Stripe CLI](https://docs.stripe.com/stripe-cli).

1. Set `STRIPE_SECRET_KEY` to the test key (`sk_test_…`) in `config/application.yml`, which git ignores.
2. Forward the events, and set `STRIPE_WEBHOOK_SECRET` to the secret (`whsec_…`) it prints:

   ```bash
   stripe listen --forward-to localhost:3000/api/v1/payments/webhooks/stripe
   ```

3. Restart the server, place an order and call `POST /api/v1/payments` with a `stripe` payment method.
4. Pay without a browser, with the `transaction_id` from the answer. `pm_card_visa_chargeDeclined` is declined instead:

   ```bash
   stripe payment_intents confirm pi_… -d payment_method=pm_card_visa -d return_url=http://localhost:3000
   ```

The order's `payment_status` becomes `paid` once the event arrives. A deployed server needs a webhook endpoint in the Stripe dashboard for `payment_intent.succeeded`, `payment_intent.payment_failed`, `payment_intent.canceled`, `refund.updated`, `refund.failed` and `charge.dispute.created`.

## PayPal in the sandbox

You need a REST app and a personal (buyer) test account from the [PayPal developer dashboard](https://developer.paypal.com/dashboard/).

1. Set `PAYPAL_CLIENT_ID` and `PAYPAL_CLIENT_SECRET` in `config/application.yml`, and restart the server.
2. Place an order and call `POST /api/v1/payments` with a `paypal` payment method.
3. Open the `approval_url` from the answer and pay with the test account.
4. Send the same `POST /api/v1/payments` again, as the shop does when the customer comes back. The order's `payment_status` becomes `paid`.

Webhooks also cover customers who never come back. PayPal only sends them to a public HTTPS address, so locally they need a tunnel. Add a webhook to the REST app for `/api/v1/payments/webhooks/paypal`, and set `PAYPAL_WEBHOOK_ID` to its id. It needs these events: `CHECKOUT.ORDER.APPROVED`, `PAYMENT.CAPTURE.COMPLETED`, `PAYMENT.CAPTURE.DECLINED`, `PAYMENT.CAPTURE.DENIED`, `PAYMENT.REFUND.FAILED` and `CUSTOMER.DISPUTE.CREATED`. Events from PayPal's webhook simulator are refused, because they are not signed for this webhook.

## Production

[docker-compose.prod.yml](../docker-compose.prod.yml) runs the whole shop on one machine: the store, Sidekiq, the notification service, PostgreSQL, Redis and DynamoDB Local. It needs four secrets, in a file `.env` next to it, which git ignores:

```bash
for name in DATABASE_PASSWORD REDIS_PASSWORD SECRET_KEY_BASE NOTIFICATIONS_TOKEN; do
  echo "$name=$(openssl rand -hex 32)"
done >> .env
docker compose -f docker-compose.prod.yml up -d --build
```

- **Set `HOST` too,** the name of the shop, for the links in emails. The [other variables](#environment-variables) can go into the same file.
- **The databases are prepared** by `migrate` and `notifications_migrate`, which run first and then stop.
- **HTTPS:** add `--profile https` and set `RAILS_PORT=127.0.0.1:3000`. [Caddy](https://caddyserver.com/) then answers on ports 80 and 443 with a certificate that it gets itself, once `HOST` leads to the machine. With a proxy of your own instead, point it at port 3000. Rails believes that every request came over HTTPS.
- **More workers:** `docker compose -f docker-compose.prod.yml up -d --scale sidekiq=3`
- **Uploaded files** are in the volume `storage_prod_data`.

Before it is ready for real traffic:

- DynamoDB Local is [made for development](https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/DynamoDBLocal.UsageNotes.html). Set the `AWS_…` [variables](#environment-variables) to use the real one.
- Online payments are refused for a gateway without credentials.
- Emails are dropped until `SMTP_ADDRESS` is set.
- Everything is on one machine, and nothing backs up the databases. With [Ansible](#virtual-machine), it can make [backups](#backups).

### Images

The store and the notification service have an image each ([Dockerfile](../Dockerfile), [Dockerfile](../services/notifications/Dockerfile)). The web server, Sidekiq and the migrations run from the same one.

- **CI pushes them** from `main` to `ghcr.io/phuochuyy/store-api` and `ghcr.io/phuochuyy/store-api-notifications`, as `latest` and under the id of the commit. To run one of them instead of building: `TAG=<commit> docker compose -f docker-compose.prod.yml up -d --no-build`
- **They run as a user** who can only write to `log`, `storage` and `tmp`.
- **Settings and secrets come from the environment.** [.dockerignore](../.dockerignore) keeps the files that may hold secrets, such as `config/application.yml`, out of the image.
- **To check them,** `bin/smoke-test` starts everything with an empty database, signs a customer up and removes it all again. CI does this before it pushes. Locally, build first: `TAG=local docker compose -f docker-compose.prod.yml build && TAG=local bin/smoke-test`

### Kubernetes

[deploy/chart](../deploy/chart/) is a Helm chart for the store, Sidekiq and the notification service. PostgreSQL, Redis and DynamoDB are not in it: they have to be there already.

First make the Secret `store-api`. It can hold any [variable](#environment-variables) of the store, and needs these four:

```bash
kubectl -n store create secret generic store-api \
  --from-literal=DATABASE_PASSWORD=... --from-literal=REDIS_URL=redis://:password@host:6379/0 \
  --from-literal=SECRET_KEY_BASE=$(openssl rand -hex 64) --from-literal=NOTIFICATIONS_TOKEN=$(openssl rand -hex 32)
```

Then install the chart, and use the same command for every new version:

```bash
helm upgrade --install shop deploy/chart -n store -f my-values.yaml --set image.tag=<commit> --wait
```

[values.yaml](../deploy/chart/values.yaml) explains the settings. `host` and `database.host` have no default.

- **Migrations run first,** as Jobs. If one fails, the upgrade stops and the old version goes on: `kubectl -n store logs job/shop-migrate` says why. The old version also works with the new tables for a while, so remove a column only once no running version uses it.
- **The database user** has to be allowed to create databases, or `store_api_production` and `store_notifications_production` have to exist.
- **After a change to the Secret,** restart what uses it: `kubectl -n store rollout restart deployment`
- **Uploaded files** are on a volume that all web servers share. With more than one node, set `storage.accessMode` to `ReadWriteMany` and choose a storage class that offers it. Uninstalling the chart keeps the volume. With the files in [S3](#aws), set `storage.enabled` to `false` instead.
- **Requests from outside** come through a [Gateway](https://gateway-api.sigs.k8s.io/), which also has to provide HTTPS. Name it in `gateway.name`.
- **Only the store reaches the notification service,** if the network of the cluster enforces network policies.

To try it on this machine, with [kind](https://kind.sigs.k8s.io/), kubectl and Helm installed (Linux only):

```bash
TAG=local docker compose -f docker-compose.prod.yml build
bin/kind-cluster up      # again after a change: it upgrades
bin/kind-cluster check   # signs a customer up
bin/kind-cluster down
```

This adds the databases from [deploy/kind](../deploy/kind/), with passwords that everybody can read. The container `store-cloud-provider-kind`, which gives the Gateway its address, controls Docker on your machine while the cluster runs.

### Virtual machine

[deploy/ansible](../deploy/ansible/) runs the [Compose file](#production) on a server with Debian 13, with HTTPS. It needs Ansible on your machine, a server that you reach over SSH, and the name of the shop leading to it:

```bash
cd deploy/ansible
cp inventory.example.yml inventory.yml       # then write your server and settings into it
ansible-playbook machine.yml                 # once: Docker, security updates, no passwords over SSH
ansible-playbook shop.yml -e version=<commit> # every new version, and every change of the settings
```

- **Migrations run first,** while the old version still answers. If one fails, the playbook stops and the old version goes on.
- **During an update** requests wait for the new version, about ten seconds, instead of failing.
- **To go back,** give the id of the older version. That does not undo its migrations.
- **The images** come from GHCR. While they are private, sign in on the server once: `sudo docker login ghcr.io`, with a token that may only read packages.
- **The secrets** are made on the server and stay in `/opt/store-api/secrets`. Keep a copy: without this file the playbook makes new ones, which do not fit the databases. Those in your inventory belong in Ansible Vault: `ansible-vault encrypt inventory.yml`
- **On the server,** `docker compose ps` and `docker compose logs web` work in `/opt/store-api`, as root.
- **Only ports 22, 80 and 443** serve anything. Customers reach it over IPv4 only, so the name must have no AAAA record.
- **Nothing backs up the databases** until you set `backup_settings`: see [Backups](#backups).

[deploy/packer](../deploy/packer/) makes an image of a machine after `machine.yml`, a qcow2 file for KVM and the clouds that accept one. It takes four minutes, and needs Packer, Ansible, and QEMU with KVM:

```bash
cd deploy/packer && packer init . && packer build -only=qemu.machine .   # tmp/machine/store-api.qcow2
```

It contains no password, key or secret. cloud-init sets up the user and the keys on the first start. To see whether the image and the playbooks work, `TAG=local bin/machine-check` runs the shop on a virtual machine with it, restarts that, brings a lost shop back from a [backup](#backups), and removes it. [machine.yml](../.github/workflows/machine.yml) does the same in CI when any of this changes.

### Backups

On a server that [Ansible](#virtual-machine) set up, the databases of the store and of the notification service are copied to S3 every night at 3:00 UTC. Each copy is first restored into an empty database, and only saved if that works. This needs `backup_settings` in the inventory. The one that Terraform writes for a [server in AWS](#a-server-in-aws) has them; elsewhere, use the keys of a user with the policy in `backup_policy_arn`.

To bring one back, on your machine, with the AWS CLI and credentials that may read the bucket:

```bash
aws s3 ls s3://<bucket>/                                      # the names of the backups
cd deploy/ansible
ansible-playbook restore.yml -e backup=2026-12-27T03-00-00Z   # asks nothing, and replaces the databases
```

After losing the server, make a new one, run `machine.yml` and `shop.yml` on it, then this.

- **What happened since the backup is gone:** up to a day of orders. `backup_times: hourly` in the inventory loses less. Stripe and PayPal still know the payments since then, so compare them with the orders.
- **When a backup cannot be read,** the shop is not touched. Otherwise it is off for about 15 seconds, longer with much data.
- **Everybody is signed out,** and new ids start a million higher, so that no customer or payment gets the id of one that is gone.
- **The databases that were replaced** stay on the server as `store_api_production_replaced` and `store_notifications_production_replaced` until the next restore.
- **To notice when backups stop,** set `BACKUP_PING_URL` to a check of a service such as [healthchecks.io](https://healthchecks.io/). The backup calls it when it is done, and the service tells you when it hears nothing. On the server, `journalctl -u store-api-backup` says what went wrong.
- **Before a risky update,** make one by hand on the server: `sudo systemctl start store-api-backup`
- **The server can write backups, but not read or delete them.** They are kept for 30 days, and one that was written over for 30 more.
- **Not in a backup:** uploaded files, unless they are in [S3](#aws), which keeps deleted ones for 30 days; waiting jobs; and the secrets, of which a new server makes its own. So after restoring on a new server, run `two_factor:reset` [for each admin](#two-factor-sign-in).

### AWS

[deploy/terraform](../deploy/terraform/) makes what the shop keeps in AWS: the DynamoDB table of the revoked tokens, an S3 bucket for uploaded files, and a policy that allows the store to use these two and nothing else. It also makes a bucket for [backups](#backups). It can also make a [server](#a-server-in-aws).

It needs Terraform, the credentials of an account in the environment, and a private bucket for its state, with versioning:

```bash
export AWS_REGION=eu-central-1
cd deploy/terraform
terraform init -backend-config=bucket=<bucket for the state>
terraform apply
```

Attach the policy in `policy_arn` to the user or the role that the store runs as, and give the store the variables in `environment`. With `docker-compose.prod.yml`, also set `AWS_ENDPOINT_URL_DYNAMODB=https://dynamodb.<region>.amazonaws.com`, because it uses DynamoDB Local otherwise.

- **Files uploaded before** stay in the folder `storage`, and the store still reads them from there. Keep the volume.
- **The bucket is private.** The store answers with links that work for five minutes.
- **Deleted files** can be brought back for 30 days, also when somebody has the keys of the store. Someone who asks for their data to be erased has to wait as long.
- **To check it without an account,** `bin/aws-check` runs Terraform against [LocalStack](https://github.com/localstack/localstack), then the shop with what it made. It fails when the policy allows more or less than the shop uses. It takes two minutes and needs the images: `TAG=local docker compose -f docker-compose.prod.yml build && TAG=local bin/aws-check`
- **LocalStack stays at 4.14,** the last version that runs without an account. It accepts every request, whatever the policy says, and only pretends to start servers.

#### A server in AWS

This makes one machine for the whole shop, with a network and a fixed address. It costs money from the first `apply` on.

1. Make an image of the machine in your account: `cd deploy/packer && packer init . && packer build -only=amazon-ebs.machine .`
2. Describe the server in `deploy/terraform/terraform.tfvars`, which git ignores, then run `terraform apply` as above:

   ```hcl
   server = {
     host     = "shop.example.com"
     ssh_key  = "ssh-ed25519 AAAA..."
     ssh_from = ["198.51.100.7/32"] # your own address
   }
   ```

3. Let the name of the shop lead to the `address` that Terraform shows.
4. Run the shop on it with [Ansible](#virtual-machine), without `machine.yml`. In `deploy/terraform`, `terraform output -raw inventory > ../ansible/inventory.yml` writes an inventory to start from.

- **No key of AWS is on the server.** It has a role with the policy above and the one for backups. Every container on it can use that role, not only the store.
- **The databases are on the disk of the server,** so Terraform refuses to replace or remove it, and a newer image changes nothing. Update it in place; Debian's security updates install themselves.
- **To remove it for good,** take `prevent_destroy` and `disable_api_termination` out of [server/main.tf](../deploy/terraform/server/main.tf), apply, and then remove `server`. Its disk is deleted with it.

## Notification service

[What it does](architecture.md#the-notification-service) is in the architecture. The first time:

```bash
cd services/notifications
bundle install
bin/rails db:prepare
bin/rails server
```

It also sends the emails, so there is no other process to start. In development they open in the browser.

- **Its settings** are `NOTIFICATIONS_TOKEN`, `STORE_URL` (`http://localhost:3000`, for the links in emails), and the `DATABASE_…`, `SMTP_…` and `MAIL_FROM` variables of the store. In production its database is `store_notifications_production`.
- **Don't expose it.** It believes whoever has the token, for every user.
- **Its log** is `log/notifications.jsonl` in its own folder, with the same request ids as the store's. It has no metrics, traces or GlitchTip of its own; `/up` says whether it runs.
- **Emails** that fail are tried again for a day and a half. After that they are in its table `solid_queue_failed_executions`.
- **Notifications from before the service** are still in the store's database. Copy them once:

  ```bash
  columns="user_id, notification_type, title, message, read, metadata, read_at, sent_at, created_at, updated_at"
  psql "$STORE_DATABASE" -c "\copy (SELECT $columns FROM notifications ORDER BY id) TO STDOUT" |
    psql "$NOTIFICATIONS_DATABASE" -c "\copy notifications ($columns) FROM STDIN"
  ```

## DynamoDB

It holds the [revoked tokens](architecture.md#authentication). Without it, or without its table, everybody who is signed in gets a 503. Create the table once; doing it again changes nothing:

```bash
bin/rails revoked_tokens:create_table
```

- **`bin/setup` and `migrate` in production** do this themselves, and so do the specs.
- **Development never uses a real account,** also when the machine has credentials for one.
- **In production,** [Terraform](#aws) makes the table and says what the app may do with it. Without Terraform, the app also needs `dynamodb:CreateTable` and `dynamodb:UpdateTimeToLive`.
- **To look inside:** `AWS_ACCESS_KEY_ID=local AWS_SECRET_ACCESS_KEY=local aws dynamodb scan --region us-east-1 --endpoint-url http://localhost:8001 --table-name store_api_development_revoked_tokens`

## Read replica

[What reads from it](architecture.md#reading-from-the-replica) is in the architecture. To use it in development:

```bash
docker compose --profile replica up -d
DATABASE_REPLICA_HOST=127.0.0.1 DATABASE_REPLICA_PORT=5435 bin/rails server
```

The first start copies the primary, then follows it. In production, set `DATABASE_REPLICA_HOST=replica` and add `--profile replica`. Both servers then run on the same machine, which shows the setup but does not protect against losing it.

- The log says `[replica] Not usable, reading from the primary` when it is down or behind, and `[replica] Reading from the replica` once it is back.
- How far behind it is, in the primary: `SELECT state, replay_lag FROM pg_stat_replication;`
- A replica that was off for too long cannot catch up: its log says `requested WAL segment ... has already been removed`. Copy the primary again with `docker compose --profile replica up -d -V --force-recreate replica`. In production, remove the volume `postgres_replica_prod_data` instead.

## Health checks

- `/health/all` checks the database, Redis, DynamoDB and Sidekiq, and fails when one is down. Use it for readiness.
- `/api/v1/health` answers 200 even when the database is unreachable. It only shows that Rails is up.

## Logs, traces and errors

To see everything a request did, start the [monitoring services](#services) and open <http://localhost:3001/d/store-api-logs>. Enter the request id, which clients get in the `X-Request-ID` header. The page shows its trace and its log lines, including those of the jobs it started. *Errors of this request* opens its exceptions in GlitchTip.

### Logs

- **Each line is a JSON object** ([lib/logs](../lib/logs/)). Production writes them to STDOUT. Development writes them to `log/store_api.jsonl`, next to the usual `log/development.log`.
- **Alloy sends the file to Loki,** which keeps two weeks. `docker-compose.prod.yml` starts neither: in production, have your own collector read the output of the containers.
- **Never log personal data or tokens.** Email addresses are masked as a safety net; names, street addresses and phone numbers are not.
- **`request_id` is not a label in Loki,** because each value of a label is stored apart. Filter after the labels: `{app="store-api"} | request_id="…"`.

### Traces

A trace shows what a request spent its time on: queries, Redis, calls to other services and the jobs it started. Rails and Sidekiq both need the address of Tempo:

```bash
OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318 bin/dev
OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4318 bundle exec sidekiq
```

- **What is recorded** is in [lib/traces.rb](../lib/traces.rb). Health checks and `/metrics` are left out. Traces are kept for two weeks.
- **Recording costs about 1 to 2 ms per request.** To record a tenth of the requests, set `OTEL_TRACES_SAMPLER=parentbased_traceidratio` and `OTEL_TRACES_SAMPLER_ARG=0.1`. The other requests then have only their logs.
- **Personal data** is removed before a trace leaves the app ([privacy_filter.rb](../lib/traces/privacy_filter.rb)): email addresses, the values in SQL, and query parameters named in `filter_parameters`.
- **When Tempo is down,** requests go on as usual and their traces are lost. The log says `Unable to export`.

### Errors

GlitchTip groups the same errors together, with the code and the steps that led to each. Give Rails and Sidekiq this address, then open <http://localhost:8000> and sign in with `admin@example.com` / `admin`:

```bash
SENTRY_DSN=http://57043a9157043a9157043a9157043a91@localhost:8000/1
```

- **GlitchTip understands the Sentry client.** To use Sentry or another GlitchTip in production, change the DSN. `docker-compose.prod.yml` starts neither.
- **An exception that you rescue** to give the client an answer must go to [ErrorReport](../lib/error_report.rb), or only the log knows about it. A service that rescues any exception returns `ErrorReport.answer`, which reports it and tells the client only what the client can correct. Leave out what the customer did wrong, such as ordering more than there is.
- **Personal data** is masked by [SentryScrubber](../lib/sentry_scrubber.rb): everything named in `filter_parameters`, at any depth, and email addresses in messages. The person signed in is only known by id.
- **Errors are kept for two weeks.** Nothing tells anybody about a new one yet.

## Metrics

Start the [monitoring services](#services), then open the dashboard on <http://localhost:3001>. No sign-in is needed. Prometheus reads `/metrics` from Rails on port 3000, on Linux without further settings. Docker Desktop needs host networking turned on.

- **What is counted** is in [lib/metrics](../lib/metrics/): requests by action and status, time in the database, refused requests, orders and payments, jobs, waiting domain events, web threads and database connections.
- **Requests are counted in the memory of each web process.** With several Puma workers, each scrape would only see one of them. Orders and payments are counted in Redis, because many of them change in Sidekiq.
- **Alerts** are in [alerts.yml](../docker/prometheus/alerts.yml) and show on <http://localhost:9090/alerts>. Nothing sends them to anybody yet.
- **To change the dashboard,** edit it in Grafana, export its JSON and save it over its file in [dashboards](../docker/grafana/dashboards/).
- **Labels must have few values.** Never use an id, an email or a path as one: Prometheus stores each value apart.
- **In production,** set `METRICS_TOKEN` and give it to your own Prometheus. `docker-compose.prod.yml` does not start one.

## Objectives

Measured over two weeks, at the top of the [dashboard](#metrics):

| Objective | Target |
|---|---|
| Answered without a 5xx | 99.9 % of the requests |
| Answered within 300 ms | 95 % of the requests |

- **Alerts:** `ErrorBudgetBurns` when errors come fast enough to use up in a day what is allowed for two weeks, and `SlowRequests` when the last minutes miss the 300 ms.
- **Signing in** may take 500 ms in the load test: checking a password is slow on purpose, to make guessing expensive.
- **The time is counted inside Rails.** A request that waits for a free web thread takes longer for the customer than the dashboard says. The load test measures from the outside, and *Web threads* on the dashboard shows the queue.

### Load tests

[k6](https://k6.io) plays customers who browse, search and order ([shop.js](../load_tests/shop.js)). It needs PostgreSQL, Redis, DynamoDB Local and Docker on Linux, but no server of yours:

```bash
bin/load-test         # a minute of steady visits; fails when it misses an objective
bin/load-test smoke   # ten seconds, to see whether everything still answers
bin/load-test stress  # more and more visits, to find how many are too many
```

- **It starts its own** web server and Sidekiq, in production mode on port 3300. Their logs are in `tmp/load_test`. `RATE=10 bin/load-test` sets the visits per second.
- **Your data is not touched.** It uses the databases `store_api_load` and `store_api_load_data` and the DynamoDB table `store_api_load_revoked_tokens`, and empties Redis database 15 before each run. [data.rb](../load_tests/data.rb) creates the shop once, with 10,000 products and 100,000 orders.
- **Compare runs of the same machine only,** with nothing else busy on it. Run it before and after a change that could make the API slower.
- **To find out why something is slow,** set `OTEL_EXPORTER_OTLP_ENDPOINT` and look for its [traces](#traces).

## Rate limits

Defined in [rack_attack.rb](../config/initializers/rack_attack.rb), and off in tests, except in [rate_limits_spec.rb](../spec/requests/rate_limits_spec.rb). Beyond a limit the response is 429.

| Requests | Limit |
|---|---|
| All except payment webhooks, search suggestions, health checks and metrics, per IP | 60 per minute |
| Search suggestions, per IP | 180 per minute |
| Sign-in, per IP and per email | 5 per 20 seconds |
| Sign-up, per IP | 3 per hour |
| Password reset, per IP | 5 per hour |

## Search

Search uses SQL by default. With `SEARCH_BACKEND=elasticsearch` it tolerates typos and ranks by name, then brand, then category.

- Build the index, or rebuild it without downtime: `bin/rails searchkick:reindex CLASS=Product`
- The index follows product, brand and category changes through background jobs.
- The SQL search and the suggestions use the `pg_trgm` extension of PostgreSQL. The migration enables it, so the database user must own the database.
- When Elasticsearch fails or takes longer than 2 seconds, the search falls back to SQL and logs `[search] Elasticsearch unavailable`.

## Background jobs

Sidekiq runs them; [schedule.yml](../config/schedule.yml) holds the cron schedule.

| Job | When |
|---|---|
| `IdempotencyKeyCleanupJob` | 03:00 daily |
| `ExpireUnpaidOrdersJob` | Every 5 minutes |
| `RetryPendingRefundsJob` | Every 10 minutes |
| `AbandonedCartJob` | 10:00 daily |
| `RelayDomainEventsJob` | After each [domain event](architecture.md#domain-events), and every minute |
| `DomainEventCleanupJob` | 04:00 daily |

Account emails and search reindexing are jobs too. The notification service has [its own](../services/notifications/config/recurring.yml).

**When notifications are missing,** the alert `EventsWait` fires. Check Redis, Sidekiq and the [notification service](#notification-service), in this order. If all of them run, look for `DeliverDomainEventJob` in the [errors](#errors). Everything catches up on its own once the cause is gone: within a minute if the service was off, later if it answered with an error.

## CI

[ci.yml](../.github/workflows/ci.yml) runs on every PR and every push to `main`: the specs, RuboCop, the security checks, then new [images](#images), with `bin/smoke-test`, on [Kubernetes](#kubernetes) and with [LocalStack](#aws). `bin/ci` runs the same checks locally, except those of the images. From `main`, the images are then pushed.

**When `security` fails on every PR at once,** the cause is outside the PR: a gem got a new advisory, or a new Brakeman version came out (`bin/brakeman` insists on the latest). Update the gem in its own PR.
