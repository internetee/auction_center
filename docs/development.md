# Developing Auction Center

Start with the [local setup](../README.md#local-setup). Run the commands below from the
repository root.

[Configuration](#configuration) · [Processes](#running-the-processes-separately) ·
[Jobs](#background-jobs) · [Testing](#testing) · [Auditing](#database-auditing) ·
[Troubleshooting](#troubleshooting)

## Configuration

### PostgreSQL

The [database sample](../config/database.yml.sample) names the databases
`auction_center_development` and `auction_center_test`. It reads `APP_DBHOST`,
`APP_DBUSER` and `APP_DB_MAX_THREADS` for the host, role and connection pool size.
Check both sections and any exported `DATABASE_URL` before running database tasks.

The [test helper](../test/test_helper.rb) loads fixtures for all tables. During that step,
Rails temporarily disables foreign key triggers. On PostgreSQL 18 a database owner with
`CREATEDB` alone can run setup but may hit `PG::InsufficientPrivilege` when loading fixtures.

Use a separate, disposable PostgreSQL instance for tests, as in
[CI](../.github/workflows/ruby.yml). Use its local bootstrap superuser only in the `test`
section. Keep the development role unprivileged and never elevate a role on a shared server
to run tests.

For example, if the test instance listens on port 55440 and its bootstrap role is
`isolated_test`, replace the `test` section in your local `config/database.yml` with the
following. Set `AUCTION_TEST_DB_PASSWORD` in your shell before running setup or tests.

```yaml
test:
  <<: *default
  host: 127.0.0.1
  port: 55440
  database: auction_center_test
  username: isolated_test
  password: <%= ENV["AUCTION_TEST_DB_PASSWORD"].to_json %>
```

The [SQL schema](../db/structure.sql) uses `btree_gist`, `citext` and `pgcrypto`.
Make these extensions available on your PostgreSQL server. Rails uses SQL dumps to
preserve the audit schema and triggers. Check the connection and pending migrations with
`bin/rails db:migrate:status`.

### Application and service settings

Rails reads `config/customization.yml` at boot. In the [sample](../config/customization.yml.sample),
`development` inherits defaults that enable both registry and billing integrations.

1. Keep `<<: *default` under `development`. Copy the complete `registry_integration` and
   `billing_system_integration` sections from `default` into `development` at the same
   indentation as `<<`. This preserves the URL fields when overriding nested settings.
2. In both copies, set [`enabled`](../app/models/feature.rb) to the YAML boolean `false`.
   Leave the shared defaults and test configuration intact.
3. Restart running processes after editing the file.

Some paths can still make requests. Saving a participant without a reference number can
[request one from Billing](../app/models/user/reference_no.rb). Use local stubs or approved
test endpoints and synthetic data for those flows.

| Section or key | Purpose |
| --- | --- |
| `time_zone` | Application time zone. The auction API emits UTC timestamps. |
| `cable_redis_url` | Redis for development broadcasts. `REDIS_URL` takes precedence. |
| `registry_integration` | Auction imports and reporting results to the registry. |
| `billing_system_integration` | Reference numbers, invoices and payment requests to EIS Billing. |
| `tara`, `eeid` | [Identity providers](../config/initializers/omniauth.rb) and callbacks. |
| `payment_methods.every_pay`, `messente` | Payment and SMS configuration. |

Business rules such as currency, payment terms and auction duration are
[database settings](../app/models/setting.rb). Review their initial values in
[`db/seeds.rb`](../db/seeds.rb) and edit them under `/admin/settings` as an administrator.

## Local administrator

On a fresh, isolated development database, use the initial account in [the seed file](../db/seeds.rb).
Start the [worker](#background-jobs) to process confirmation email.

1. Sign in at `/sessions/sign_in`, open `/admin/users/new` and select the administrator role.
   Use test data and a unique password.
2. Sign out of the initial account. Open `/letter_opener`, follow the confirmation link
   and verify that the new administrator can sign in and open `/admin/users`.
3. Delete the initial account from the new administrator’s session.

## Running the processes separately

For a web server accessible only from your machine, use these commands in separate terminals
instead of `bin/dev`. Wait for the first asset builds before loading the page.

```sh
# Terminal 1
yarn build --watch
```

```sh
# Terminal 2
bin/rails dartsass:watch
```

```sh
# Terminal 3
bin/rails server -b 127.0.0.1 -p 3000
```

The [JavaScript build](../package.json) and [Sass build](../config/initializers/dartsass.rb)
write compiled assets under `app/assets/builds`.

## Background jobs

[Active Job](../config/application.rb) uses Delayed Job with a PostgreSQL-backed queue.
Start a worker in its own terminal when you need to process queued jobs.

```sh
bundle exec rails jobs:work
```

The worker consumes enqueued jobs. Recurring schedules are managed outside the application.
Administrators can enqueue [selected jobs](../app/models/job.rb) at `/admin/jobs`.
Check the configured services before doing so.

1. [AuctionCreationJob](../app/jobs/auction_creation_job.rb) imports auctions from the registry.
2. [ResultCreationJob](../app/jobs/result_creation_job.rb) processes ended auctions that lack a
   result, then enqueues [InvoiceCreationJob](../app/jobs/invoice_creation_job.rb) for results
   awaiting an invoice.
3. [ResultStatusUpdateJob](../app/jobs/result_status_update_job.rb) reports status changes.
   [DomainRegistrationCheckJob](../app/jobs/domain_registration_check_job.rb) checks registration
   after payment.

## Integration checks

The [health check registry](../config/initializers/okcomputer.rb) adds the following checks
under `/healthcheck/`. Use [the basic checks](../README.md#health-checks) when working
without external services.

| Path suffix | What the check measures |
| --- | --- |
| [`registry`](../app/models/application_health_check/registry.rb) | Registry API response. A disabled integration reports failure. |
| [`tara`](../app/models/application_health_check/tara.rb) | HTTP response from the `check_tara_url` setting. |
| [`eeid`](../app/models/application_health_check/eeid.rb) | OpenID discovery at the configured issuer. A blank issuer skips the request. |
| [`email`](../app/models/application_health_check/email.rb) | TCP connection to the configured SMTP host and port. |
| [`sms`](../app/models/application_health_check/sms.rb) | HTTP response from the `check_sms_url` setting. |

The [HTTP checks](../app/models/concerns/health_checker.rb) expect status 200.
A passing provider check alone cannot confirm a successful login or message delivery.

## Testing

Confirm the [test database settings](#postgresql) first. The test helper allows network
requests, so use test endpoints and credentials. Install `wkhtmltopdf` for invoice PDFs.

```sh
# Prepare the test database and run one file
RAILS_ENV=test bin/rails db:prepare
bundle exec rails test test/integration/api_auctions_list_test.rb

# Run the regular suite with SimpleCov output in coverage/
COVERAGE=true bundle exec rails test

# Run browser tests separately with Selenium and headless Chrome
bin/rails test:system
```

The suite normally uses parallel workers. If the environment blocks Unix sockets and
the worker fails to start with `UNIXServer` or `druby` errors, run
`PARALLEL_WORKERS=1 bundle exec rails test`. The coverage command above also runs in
a single process.

[System tests](../test/application_system_test_case.rb) use local Chrome by default.
Leave `CAPYBARA_SERVER_PORT` unset for that mode. With the variable set, the tests
expect a remote Selenium host configured by `SELENIUM_HOST`.

Run `bin/rubocop` for a local style check. CI also checks dependencies and Rails code.

```sh
bundle exec bundle-audit check --update
bundle exec brakeman --quiet --skip-libs --exit-on-warn -i config/brakeman.ignore
```

## Database auditing

PostgreSQL triggers record inserts, updates and deletes for audited tables. For example,
changes to `public.users` create rows in `audit.users` containing the object ID, action,
timestamp and old and new values. The [versions controller](../app/controllers/admin/versions_controller.rb)
reads the audit table by object ID, so administrators can inspect the history of a deleted
user at `/admin/users/<id>/versions`.

Use the existing user audit as a guide when adding a resource.

1. Review which fields will be copied into the audit history. The
   [migration helper](../lib/audit_migration.rb) stores row snapshots. Create the table
   and trigger in a reversible migration like [AuditUsersTable](../db/migrate/20180921084531_audit_users_table.rb).
2. Add a model inheriting from `Audit::Base` and set `self.table_name` to the corresponding
   audit table, as in [Audit::User](../app/models/audit/user.rb).
3. Add the `auditable` concern to the resource under the administrator constraint in
   [routes](../config/routes.rb). Review [read permissions](../app/models/ability.rb).
4. Confirm the trigger appears in `db/structure.sql` and test access with both an
   administrator and a participant. See the [versions tests](../test/integration/admin/versions_controller_test.rb).

## Troubleshooting

| Symptom | First check |
| --- | --- |
| Bundler cannot build `pg` or `mimemagic` | Check for PostgreSQL development headers, `pg_config` and the `shared-mime-info` database. |
| Setup fails while preparing PostgreSQL | Check both database credentials, role permissions, extensions and `psql`. After correcting them, retry `bin/rails db:prepare`. |
| Fixture loading reports a system trigger or foreign key error | Check the [test role](#postgresql). A role that can create a database may still be unable to disable its triggers. |
| `bin/dev` shuts down as soon as esbuild exits | Run it in an interactive terminal. Closing standard input stops the watcher and Foreman then stops the other processes. |
| Rails starts but scripts or styles are missing | Run `bin/yarn` and inspect both asset watchers. [Setup](../bin/setup) can continue after a Yarn failure. |
| Live updates are missing | Check `REDIS_URL` and `cable_redis_url`. The sample hostname `redis` needs to resolve from the Rails process. |
| The list is empty | Check `bin/rails runner 'puts Auction.active.count'`. [Active auctions](../app/models/concerns/auction/searchable.rb) must be within their start and end times. |
| No development email appears | Check the worker and `/letter_opener`. The SMTP check tests a different path. |
