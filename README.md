# Auction Center

[![Maintainability](https://qlty.sh/gh/internetee/projects/auction_center/maintainability.svg)](https://qlty.sh/gh/internetee/projects/auction_center)
[![Code Coverage](https://qlty.sh/gh/internetee/projects/auction_center/coverage.svg)](https://qlty.sh/gh/internetee/projects/auction_center)

Auction Center is the Estonian Internet Foundation’s Rails application for domain name auctions.
It supports blind and English (open ascending) auctions. Participants can follow domains,
submit offers and pay invoices. Administrators can manage auctions and inspect their history.

[Local setup](#local-setup) · [Auction API](#auction-api) · [Health checks](#health-checks) ·
[Tests](docs/development.md#testing) · [Troubleshooting](docs/development.md#troubleshooting)

## Local setup

These steps use a fresh checkout and separate local development and test databases.
You can check the auction list without signing in or starting a job worker.

### 1. Install the prerequisites

| Tool | What to use |
| --- | --- |
| Ruby and Bundler | Match [`.ruby-version`](.ruby-version) and `BUNDLED WITH` in [Gemfile.lock](Gemfile.lock). |
| Node.js and Yarn | Use the LTS release selected by [`.nvmrc`](.nvmrc) and Yarn Classic ([v1 lockfile](yarn.lock)). |
| PostgreSQL | Run a local server with `psql` and `pg_dump` on your path. [CI](.github/workflows/ruby.yml) uses version 18. |
| Redis | Start a local instance for [Action Cable](config/cable.yml) live updates. |

Install Git, a compiler toolchain and the `shared-mime-info` database for `mimemagic`.
For invoice PDFs, install `wkhtmltopdf`. See [Troubleshooting](docs/development.md#troubleshooting)
if a native dependency fails to install.

### 2. Configure the application

```sh
git clone https://github.com/internetee/auction_center.git
cd auction_center
cp -n config/database.yml.sample config/database.yml
cp -n config/customization.yml.sample config/customization.yml
```

Edit both copies **before running setup**. Git ignores them. Keep credentials and personal
data out of the sample files.

1. In `config/database.yml`, set the connection details for both `development` and `test`.
   The development role needs permission to create its database and load the
   [SQL schema](db/structure.sql). Point `test` at a separate, disposable PostgreSQL
   instance with [permissions to load fixtures](docs/development.md#postgresql).
2. In the `development` section of `config/customization.yml`, set `cable_redis_url` to
   your local instance, for example `redis://127.0.0.1:6379/4`. For local browsing,
   [disable the registry and billing integrations](docs/development.md#application-and-service-settings)
   in that section.

### 3. Prepare the database and start Rails

Start in a development shell with `DATABASE_URL` unset so Rails uses your local settings.

```sh
bin/setup
```

[`bin/setup`](bin/setup) installs dependencies, copies any missing configuration files and runs
`bin/rails db:prepare`. A fresh database gets the schema and [seed data](db/seeds.rb) in this
step. The script also clears local logs and temporary files.

[`bin/dev`](bin/dev) starts Rails, esbuild and Dart Sass using [Procfile.dev](Procfile.dev).
Keep this command running in the foreground so the JavaScript watcher can read from the
terminal. The web process listens on **all network interfaces**. On a shared network,
[bind Rails to loopback](docs/development.md#running-the-processes-separately) instead.

```sh
bin/dev
```

Open <http://localhost:3000/>. From another terminal, check the database and auction list.

```sh
curl -fsS -H 'Accept: application/json' http://localhost:3000/healthcheck/database
curl -fsS -H 'Accept: application/json' http://localhost:3000/auctions
```

Look for `database.success` set to `true` in the first response. An empty array (`[]`) is
expected when there are no active auctions.

### 4. Run the tests

In a second terminal, run the [API test](test/integration/api_auctions_list_test.rb)
against fixtures or run the regular suite. Use test endpoints and a disposable database.

```sh
bundle exec rails test test/integration/api_auctions_list_test.rb
bundle exec rails test
```

See [Testing](docs/development.md#testing) for single-process runs, coverage and browser tests.

## Auction API

`GET /auctions` with `Accept: application/json` returns the active auctions as an array.
The [JSON view](app/views/auctions/index.json.jbuilder) uses the auction UUID as `id`
and reports both timestamps in UTC. This sample response contains one English auction.

```json
[
  {
    "domain_name": "example.test",
    "starts_at": "2026-03-01T10:00:00.000Z",
    "ends_at": "2026-03-02T10:00:00.000Z",
    "auction_type": "english",
    "id": "1b3ee442-e8fe-4922-9492-8fcb9dccc69c"
  }
]
```

The [auction model](app/models/auction.rb) defines `blind` and `english` platforms.
`auction_type` can be `null` when the platform is unset. Filter the list by part of a
domain name with `GET /auctions?domain_name=example`.

## Health checks

Use `/healthcheck/default` for the application and `/healthcheck/database` for PostgreSQL.
Send `Accept: application/json` for a result keyed by check name, with `success`, `message`
and `time`. See the [integration tests](test/integration/health_check_test.rb).

[`/status`](app/models/application_health_check/internal_check.rb) runs the full set of checks
and displays an HTML summary. This can contact external services. See
[what each check measures](docs/development.md#integration-checks) before using it locally.

## Administration and background jobs

- [Create a named local administrator](docs/development.md#local-administrator) and remove
  the initial account supplied by the seeds.
- Administrators can edit business settings such as the auction currency at
  `/admin/settings` and inspect [change history](docs/development.md#database-auditing).
- For queued work such as mail delivery, run `bundle exec rails jobs:work` in another
  terminal. See [Background jobs](docs/development.md#background-jobs) for auction imports,
  results and invoices.

## Contributing

Include the tests you ran in your pull request. If you change setup, configuration or the
auction response, update the relevant instructions or examples alongside the change.

## License

[MIT/X11](LICENSE) © Estonian Internet Foundation.
