# AGENTS.md

This file is the working guide for coding agents in this repository. It is based on the current codebase, not just the earlier project summary, and should be kept aligned with the implementation as the project evolves.

## Project Snapshot

CashLenX Server is a Go backend that exposes:

- A Cobra-based CLI via `main.go -> cmd.Execute()`
- A Gorilla Mux REST API started by `open start`
- Multi-user finance features with JWT auth and admin/user route separation
- Dual persistence support through mapper implementations for MongoDB and MySQL
- Reporting/export flows for JSON backup, CSV/XLSX/PDF export, and dashboard/statistics endpoints
- Verification flows for password reset and email change

## Current Tech Stack

- Go `1.27.0` in `go.mod`, with the exact `1.27.1` patch toolchain pinned for
  CI and container builds
- Cobra for CLI
- Gorilla Mux for HTTP routing
- Gin is still a direct dependency, but current HTTP routing is Gorilla Mux; Gin only appears in legacy response helpers under `util/http_util.go`
- Zap-based logging utilities in `util/log_util.go`
- MongoDB driver and MySQL driver
- JWT via `github.com/golang-jwt/jwt/v5`
- `shopspring/decimal` for money values
- `excelize` and `gofpdf` for exports
- OpenAPI validation through `kin-openapi`
- Prometheus instrumentation through `prometheus/client_golang`

## Team Workflow Defaults

These are collaboration defaults provided by the project owner and should be treated as working norms unless a task says otherwise.

- Default development database is MongoDB
- Users may still choose MongoDB or MySQL when bootstrapping their environment
- This is an under-development project, so use practical baseline validation effort rather than assuming strict release-grade test gates
- Active development uses `develop`; `testing` and `main` are fast-forward
  promotion branches controlled by the coordinated release gate
- The canonical stable API is `/api/v1`; `/api/v0` is a frozen compatibility alias for previously shipped clients
- The current Server implementation version on `develop` is `1.1.10`; branch
  promotion, tags, publication, and deployment remain controlled by the
  coordinated Jira release gate.
- User-facing feature/function completion takes priority over enhancement work such as observability, performance, migration tooling, cloud hardening, and release automation
- Enhancement work should move earlier only when it directly unblocks user-facing functionality or safe delivery
- Unless the user explicitly says not to, make a commit after each completed request/change set

## Working Agreement

- Keep a running record of known mismatches, implementation drift, and TODO-grade architectural inconsistencies in this guide or nearby project docs when useful
- Treat those notes as collaboration context, not just criticism; they help future sessions confirm and fix issues deliberately
- Development conventions can be enriched incrementally as collaboration continues

## Collaboration Notes

- Treat this file as shared working memory for future agents
- Prefer adding concise, durable guidance over session-specific narration
- Good additions include architectural decisions, workflow conventions, verified repo realities, and durable TODO/drift notes
- Avoid adding noisy progress chatter that will age poorly
- When a repeated pitfall shows up more than once, add a short note here so later sessions do not rediscover it

## Style And Progress Notes

- Favor pragmatic progress over premature process
- Preserve backward compatibility where practical because some docs and helpers still reflect older project phases
- When docs and code disagree, trust the code first, then record the drift and fix it deliberately
- Keep cross-backend behavior in mind even though MongoDB is the default dev path
- If a task changes project conventions, update this file in the same change set when appropriate

## Safety Rules For This File

- Never place secrets, credentials, tokens, API keys, passwords, private URLs, private emails, or internal-only operational data in `AGENTS.md`
- Keep examples generic and sanitize any environment variable examples if they could be mistaken for real credentials
- `AGENTS.md` is intended to be safe to commit unless the user explicitly asks for local-only notes
- If sensitive operational notes are ever needed, store them outside git-tracked docs and do not copy them into this file

## Entry Points

- `main.go` calls `cmd.Execute()`
- `cmd/root.go` wires the CLI and initializes the MongoDB pool in `PersistentPreRun`
- `cmd/cli_auth/auth.go` owns CLI session persistence and refresh behavior
- `cmd/open_cmd/start.go` starts the HTTP server by calling `controller.StartServer(port)`
- `controller/server.go` registers versioned API routes under `/api/{version}`

## Entry Layer Conventions

The repository has two entry layers: Cobra commands under `cmd/` and Gorilla Mux HTTP handlers under `controller/`.

- Controllers translate HTTP requests into service calls and must keep auth/user context from middleware as the source of truth.
- CLI commands translate flags plus saved CLI session context into the same request shape and service calls used by controllers.
- Keep token/session handling centralized in `cmd/cli_auth`; non-open commands should use `RequireUser`, `RequireUserID`, or `RequireAdmin`.
- Keep command handlers thin. CLI-only logic should be limited to terminal output, local file paths, prompts, and session persistence.
- When an API request field or query parameter is added, mirror it in the matching CLI flags instead of creating separate CLI business behavior.
- When route or command shape changes, update `controller/server.go`, `docs/openapi.yaml`, `docs/api.md`, `docs/cli.md`, and this guide as needed.

## What Is Actually Implemented

The repository is farther along than some older docs imply. These features are present in code:

- User registration and login
- JWT access tokens plus persisted refresh tokens
- Admin bootstrap user initialization on server startup
- User profile query/update with nickname, gender, active status, user configuration profile query/create/update, password change, email change request/confirm, and account deletion
- Password reset request/confirm using verification codes
- Purpose-scoped email verification code send/verify flow for sign-up, password
  reset, and email change. Delivery uses an email-client-compatible CashLenX
  HTML template with escaped dynamic values and a selectable text code; it has
  no scripts, forms, tracking pixels, remote images, or external dependencies.
- Login can also refresh tokens by passing `refresh_token` to `POST /open/auth/login`
- Cash flow CRUD, date/range queries, summaries, pagination/filtering
- Category CRUD plus tree/children/name lookup
- Statistics summary, breakdown, trends, top expenses, dashboard, and chart endpoints
- Admin database backup/restore
- User-scoped export/import backup flows
- Backup/restore preflight validation and CLI phase/entity progress reporting
- Compensating rollback for destructive admin restore and versioned MySQL migrations; failed migration compensation retains dirty state and blocks startup
- SMTP email utility for verification-related email delivery
- Snowflake ID generator initialization for distributed IDs

## Repository Layout

Top-level directories currently in active use:

```text
cashlenx-server/
├── auth/                    # Auth provider abstraction and service wrapper
├── cache/                   # Cache helpers
├── cmd/                     # Cobra commands
├── config/                  # Runtime data files (for example default categories)
├── controller/              # HTTP handlers and route registration
├── docker/                  # API Compose and isolated database dependency projects
├── docs/                    # API, CLI, roadmap, OpenAPI spec
├── errors/                  # Custom error types
├── mapper/                  # DB-specific persistence layer
├── middleware/              # Auth, admin, CORS, logging, schema validation
├── migrations/              # MongoDB/MySQL migration scripts
├── model/                   # Entities, DTOs, response types, constants
├── scripts/                 # Start and docs helper scripts
├── service/                 # Business logic
├── test/                    # Sparse test/log area
├── util/                    # Config, logging, DB helpers, email, dates, IDs, HTTP helpers
└── validation/              # Validation helpers and tests
```

## CLI Structure

The CLI structure in code is:

- `open`
  - `start`
  - `health`
  - `version`
  - `auth`: `login`, `register`, `logout`, `reset-password`, `reset-password-confirm`
  - `verification`: `code`, `verify`
- `auth`
  - `tokens`
- `admin`
  - `database`
    - `backup`
    - `restore`
  - `user`: `create`, `list`, `get`, `update`, `delete`
- `user`
  - `profile`: `get`, `update`
  - `configuration`: `get`, `upsert`
  - `password`
  - `email`: `change`, `confirm`
  - `account`
  - `database`: `backup`, `restore`
- `cash`
  - `expense`, `income`, `list`, `query`, `range`, `summary`, `update`, `delete`
- `category`
  - `create`, `list`, `query`, `tree`, `update`, `delete`
- `statistic`
  - `summary`, `breakdown`, `trends`, `top`, `dashboard`, `chart`, `export`, `import`

Important: the server start command is currently `go run main.go open start -p 8080`, not `server start`.

## HTTP Routing

`controller/server.go` registers the configured canonical API version, defaulting to `/api/v1`. When the canonical version is `v1`, it also registers `/api/v0` as a frozen compatibility alias.

### Public routes

- `GET /api/{version}/open/health`
- `GET /api/{version}/open/version`
- `POST /api/{version}/open/auth/login`
- `POST /api/{version}/open/auth/register`
- `POST /api/{version}/open/auth/logout`
- `GET /api/{version}/auth/tokens`
- `POST /api/{version}/open/verification/code`
- `POST /api/{version}/open/verification/verify`
- `POST /api/{version}/open/auth/reset-password`
- `POST /api/{version}/open/auth/reset-password/confirm`

Note: `logout` lives under `/open/auth/logout` and is intentionally public/idempotent. It returns OK without credentials and only performs revocation when a valid `refresh_token` or bearer access token is provided.

### Admin routes

Mounted on a subrouter with `middleware.Admin`:

- `POST /api/{version}/admin/user`
- `GET /api/{version}/admin/user`
- `GET /api/{version}/admin/user/{id}`
- `PUT /api/{version}/admin/user/{id}`
- `DELETE /api/{version}/admin/user/{id}`
- `GET /api/{version}/admin/database/backup`
- `POST /api/{version}/admin/database/restore`

### Authenticated user routes

- Profile/account:
  - `GET /api/{version}/user/profile`
  - `PUT /api/{version}/user/profile`
  - `GET /api/{version}/user/configuration`
  - `POST /api/{version}/user/configuration`
  - `PUT /api/{version}/user/configuration`
  - `PUT /api/{version}/user/password`
  - `POST /api/{version}/user/email/change`
  - `POST /api/{version}/user/email/confirm`
  - `DELETE /api/{version}/user/account`
- User backup/restore:
  - `GET /api/{version}/user/database/backup`
  - `POST /api/{version}/user/database/restore`
- Cash:
  - `POST /api/{version}/cash/expense`
  - `POST /api/{version}/cash/income`
  - `GET /api/{version}/cash`
  - `GET /api/{version}/cash/range`
  - `GET /api/{version}/cash/date/{date}`
  - `DELETE /api/{version}/cash/date/{date}`
  - `GET /api/{version}/cash/{id}`
  - `PUT /api/{version}/cash/{id}`
  - `DELETE /api/{version}/cash/{id}`
  - Summary endpoints for total/daily/monthly/yearly
- Category:
  - `POST /api/{version}/category`
  - `GET /api/{version}/category`
  - `GET /api/{version}/category/name/{name}`
  - `GET /api/{version}/category/{parent_id}/children`
  - `GET /api/{version}/category/tree`
  - `GET /api/{version}/category/{id}`
  - `PUT /api/{version}/category/{id}`
  - `DELETE /api/{version}/category/{id}`
- Statistic:
  - export/import
  - summary/breakdown/trends/top
  - dashboard and chart endpoints

## Architecture Notes

### Layers

The core request path is still:

```text
HTTP -> Controller -> Service -> Mapper -> Database
```

But there are a few important supporting systems that deserve equal attention:

- `middleware/` enforces request-level auth/admin/schema behavior
- `auth/` owns token creation and auth middleware delegation
- `util/` contains runtime configuration, logging, ID generation, date/time helpers, HTTP response helpers, email, and DB connection helpers
- `config/default_categories.json` seeds built-in categories

### Mapper pattern

Each domain mapper exposes an interface and a package-level `INSTANCE` selected by DB type.

Mapper packages currently include:

- `cash_flow_mapper`
- `category_mapper`
- `user_mapper`
- `refresh_token_mapper`
- `operation_confirm_code_mapper`

Both MongoDB and MySQL implementations are expected for production-facing features. When adding persistence features, update both backends unless the change is explicitly database-specific and documented.

Beta deployments are MongoDB-first. MySQL 8 has passed the full disposable Flutter/API smoke flow and numbered-schema validation, so touched persistence code should preserve that runtime parity. Verification-code persistence is implemented for both mapper backends.

### Service packages

Current service packages:

- `cash_flow_service`
- `category_service`
- `db_service`
- `manage_service`
- `refresh_token_service`
- `statistic_service`
- `user_service`
- `verification_service`

Notable implementation split:

- `manage_service` is spread across `backup.go`, `restore.go`, `reset.go`, `indexes.go`, `stats.go`, `init.go`
- `user_service` is split by operation such as `create.go`, `update.go`, `delete.go`, `email_change.go`, `reset_password.go`, `init_admin.go`

## Security-Critical Conventions

### User data isolation

This is still the highest-risk area and must be preserved across layers.

1. Controllers must derive the authenticated user from request context.
2. Services must accept user context where data is user-scoped.
3. Mappers must enforce user filters for user-owned data.

Do not add direct mapper calls from controllers that skip user scoping.

### Soft delete

The codebase uses soft-delete semantics in core entity handling:

- set `is_delete = true`
- set delete metadata
- keep records for audit/history

When modifying queries, verify whether the helper already appends `is_delete = false`. Several DB helpers do this automatically.

### Admin checks

Admin routes use `middleware.Admin`, which expects `role` to be present in request context from the auth layer. If you touch auth middleware or token claims, verify this still works end-to-end.

Admin role lifecycle:

- Admin users are only bootstrapped by `user_service.InitAdminUser()` during server startup when no admin account exists
- Registration and admin/user creation paths must always create `user` role accounts, even if a request body includes `role: admin`
- User update paths must not promote or demote roles; preserve admin role changes for explicit future design work rather than accepting them through generic user management
- User deletion must reject admin accounts

## Auth and Verification

### Auth components

- `auth/auth.go` exposes the configured auth service singleton
- `auth/service/auth_service.go` wraps provider behavior
- `auth/provider/local_auth.go` implements JWT handling and middleware behavior

### Token-related persistence

- Refresh tokens are stored through `mapper/refresh_token_mapper`. New tokens
  persist only a prefixed SHA-256 digest; raw tokens are returned once to the
  caller. Lookup/revocation temporarily falls back to legacy plaintext rows so
  a successful rotation upgrades an existing session without a compatibility
  break. Mapper logs and session-inventory responses must never expose the raw
  token or its digest.
- Verification codes are stored through `mapper/operation_confirm_code_mapper`

### Verification flows

`service/verification_service/verification_service.go` supports:

- `signup`
- `email_change`
- `password_reset`

Verification delivery uses `text/html`; the pure renderer and reviewed local
fixture live beside the service. Automated tests replace SMTP delivery and must
never contact a real provider.

It revokes prior active codes per user/operation, stores expiry, and marks codes used after completion.

## Models and IDs

Key model files:

- `model/base_entity.go`
- `model/cash_flow_entity.go`
- `model/category_entity.go`
- `model/user_entity.go`
- `model/refresh_token.go`
- `model/operation_confirm_code.go`
- `model/response.go`
- `model/constants.go`
- `model/version.go`

Notes:

- Money logic uses decimals to avoid float precision problems
- The app initializes a Snowflake generator at server startup using `snowflake.worker_id`
- Some entities still also rely on Mongo-style ObjectID validation and conversion helpers, so be careful when changing ID behavior

## Configuration

Runtime config is primarily loaded in `util/config_util.go` from `.env` plus environment variables.

Important keys currently loaded there:

- `env`
- `logger.file`
- `logger.dir`
- `logger.pattern`
- `logger.rotation`
- `logger.max_size_mb`
- `logger.retention_days`
- `logger.console_format`
- `logger.level`
- `db.name`
- `db.type`
- `db.mongodb.url`
- `db.mysql.url`
- `api.schema.validation`
- `auth.jwt.secret`
- `auth.jwt.expiration_minutes`
- `auth.refresh_token.expiration_days`
- `auth.registration.enabled`
- `admin.username`
- `admin.password`
- `cors.origins`
- `server.port`
- `server.host`
- `timezone`
- `api.version`
- `snowflake.worker_id`
- `default_categories.path`
- `verification.code.expire_minutes`
- `verification.code.send_interval_seconds`
- `smtp.enabled`
- `smtp.host`
- `smtp.port`
- `smtp.username`
- `smtp.password`
- `smtp.from_address`
- `smtp.from_name`
- `smtp.max_retries`
- `smtp.retry_interval`
- `smtp.rate_limit.daily_per_ip`
- `smtp.rate_limit.daily_per_email`

Important nuance:

- Use `db.mongodb.url` and `db.mysql.url` for database connection strings; legacy `mongodb.uri` and `mysql.uri` keys are intentionally not registered.
- `.env` values may reuse variables defined earlier with `${NAME}`. Both Docker
  Compose and `godotenv` expand this form; do not use shell default expressions
  such as `${NAME:-default}` when the same file must work in both paths.
- `MONGO_DB_URI`, `MYSQL_DB_URI`, and their Docker-specific counterparts derive
  credentials, ports, and database names from earlier atomic keys. Keep direct
  local host ports and shared-network container routes distinct, but do not
  repeat atomic values as URI fallback constants in Compose or environment
  files. Docker routes use configured container names and internal ports.
- `.env.example` keeps every assignment active. Optional capabilities use
  explicit lowercase boolean switches; disabled capability values and
  unselected database values remain present but are ignored by startup
  validation. Dependency script selection, not `DB_TYPE` or an enable flag,
  determines which database container is managed.
- `TIMEZONE` is the only operator-facing timezone key. Compose maps it to the
  standard container `TZ` variable for the API, MongoDB, and MySQL projects.
  Use `UTC` or a region-based IANA name. Start scripts reject fixed offsets,
  abbreviations, and `Etc/GMT` forms; the Go start path also rejects names that
  are absent from its timezone database.
- Database dependency storage keeps the existing named volumes by default.
  Empty `MONGO_DATA_PATH`/`MYSQL_DATA_PATH` values select the configurable
  `*_DATA_VOLUME_NAME`; non-empty values must be absolute host bind paths.
  Changing a storage source never migrates or deletes existing data, and
  dependency stop must preserve both storage forms.
- `docker/dependencies/images.env` exclusively owns the MongoDB and MySQL
  readable tags, exact patch versions, and immutable digests. Dependency
  lifecycle scripts override owner-file image values with these tracked pins.
  MongoDB start must inspect `/data/db` from a read-only container mount before
  initialization, allow approved native filesystems, and fail closed on 9p,
  DrvFS, CIFS/SMB, NFS, FUSE, virtiofs, or an unknown type without changing
  data. Readiness requires the final PID 1 `mongod`, not the temporary init
  server.
- Dockerfile and Compose definitions live under `docker/` or the owning
  `docker/dependencies/<name>/` subtree. All application and dependency services
  use explicit project and container name keys and one shared absolute
  `DOCKER_NETWORK_NAME`; start creates the network idempotently, while stop
  removes it only when no containers remain connected.
- `scripts/lib/container_lifecycle.sh` is the repository-local portability
  boundary shared by the API, MongoDB, and MySQL entry points. It detects Docker
  Compose or nerdctl 2.2 from reported behavior (including a `docker` wrapper),
  validates Compose before mutation, derives image identity from configuration,
  suppresses start traces that may contain environment values, and owns common
  network/readiness diagnostics. Do not reintroduce
  `compose config --images`, `up --wait`, or a sibling-repository dependency.
- Every API/database lifecycle group exposes `status.sh`, `doctor.sh`, and
  `logs.sh`. Automation must use status for decisions, capture doctor output for
  incidents, keep logs bounded, and treat nonzero status/doctor as degraded.
  Stop must enforce the configured bound, report exit-code-137 termination as
  forced failure, and remain idempotent.
- The Server `docker/Dockerfile` intentionally avoids `apk add`. Go embeds IANA timezone
  data through `time/tzdata`, and the API Compose healthcheck uses the Alpine
  base image's BusyBox `wget`; preserve this package-repository-independent
  image build unless a new runtime requirement proves necessary.
- Base-image digest pins are owned by `docker/images.env`. The Go test image is
  separate from the minimal Alpine builder so local release validation can run
  the CGO-backed race detector without changing the deployable image. The root
  build context is allowlisted, and `scripts/build.sh` verifies required runtime
  assets, source version/revision metadata, and prohibited file absence.
- The same file owns the exact Go version. CI and the Docker builder must remain
  aligned to it, use a read-only module graph, and route image validation only
  through `scripts/build.sh`.
- SMTP keys are wired from `.env`, and configured delivery has been manually verified by the project owner. Automated registration and password-reset tests must replace email delivery rather than contact a real provider.
- `scripts/data-protection/backup.sh` owns encrypted MongoDB/MySQL database-level
  backups and daily/weekly/monthly retention. `restore-drill.sh` restores only
  into an unnetworked disposable container and verifies migration state. These
  operator keys are read directly from the selected environment file; they are
  not application runtime configuration and must not be registered in Go.

## Database Utilities

`util/database/` contains shared DB helpers.

- `mongodb_util.go` manages the MongoDB client pool and collection helpers
- `mysql_util.go` handles MySQL lifecycle
- `database_util.go` stores default DB names/table constants and shared state

Current connection behavior to be aware of:

- MongoDB pool is initialized eagerly from the Cobra root command when `db.type == mongodb`
- Server startup also indirectly relies on DB access for admin-user initialization
- Many legacy DB helper functions still use package-global connection state and may `log.Fatal` or `panic` on unexpected failures

Be cautious when refactoring DB helpers; some newer code and older compatibility code are both still in play.

## Middleware Stack

Current wrapping in `controller/server.go` is:

```go
handler := middleware.CORS(
    middleware.Logging(
        middleware.Metrics(
            middleware.RateLimit(
                middleware.Auth(
                    middleware.SchemaValidation(r),
                ),
            ),
        ),
    ),
)
```

Middleware files:

- `middleware/auth.go`
- `middleware/cors.go`
- `middleware/logging.go`
- `middleware/metrics.go`
- `middleware/operations_auth.go`
- `middleware/rate_limit.go`
- `middleware/schema_validation.go`

CORS must stay outermost so browser `OPTIONS` preflight requests are answered before auth or OpenAPI schema validation can reject them. This is required for Flutter web and other browser clients.

`middleware.Logging` adds or preserves `X-Request-ID`, stores it in request context, echoes it in the response header, and includes it in structured request logs. Access logs use only the escaped path and omit query strings. `util.ComposeErrorResponse` logs API errors centrally with request ID, status, method/path, caller location, and user ID when present; 4xx responses log at warn level and 5xx responses log at error level.

Auth middleware skips all `/api/{version}/open/*` routes. `/open/auth/logout` handles optional token validation in its controller so the `/open` prefix remains consistently public.

`GET /metrics` is an unversioned operational endpoint outside JWT and OpenAPI middleware. Registration is controlled by `METRICS_ENABLED`; production defaults it off and requires a strong `METRICS_BEARER_TOKEN` when enabled. The bearer guard uses constant-time comparison. It exposes bounded route-template counters/histograms plus Go process/runtime metrics. `/debug/pprof/*` is registered through the standard library only when `env == dev`; network or reverse-proxy restrictions remain defense in depth.

`middleware.RateLimit` is a configurable in-process token bucket keyed by direct TCP peer. Behind a reverse proxy it is an aggregate circuit breaker, so ingress owns any stricter public per-client policy. Keep rate limiting inside metrics and outside authentication/schema validation so rejected traffic is still bounded and observed.

OpenAPI schema validation loads `docs/openapi.yaml` at package init when enabled. Keep route paths in that spec aligned with `controller/server.go`; validation is bypassed automatically if the spec cannot be loaded or parsed.

In `dev` and `test`, loopback browser origins such as `http://localhost:55500` are allowed even when an older exact-port `CORS_ORIGINS` value exists. Production accepts exact HTTPS origins only and rejects requests carrying a disallowed origin with `403 Forbidden`.

Server startup runs `util.ValidateRuntimeConfiguration` before database initialization. Production rejects weak or placeholder authentication/bootstrap secrets, unsafe CORS origins, invalid rate limits, and an exposed metrics endpoint without a strong bearer token. Validation names keys only and must never include configured secret values. Disabled optional capabilities and the unselected database must not require irrelevant secrets.

There is no `middleware.AdminAuth()` helper in the current code; admin routing uses `middleware.Admin`.

## Validation

Validation lives in `validation/validators.go`.

Current validators include:

- date and date range
- gender
- amount
- ID
- category name
- description
- flow type
- required field
- password

When adding new input DTOs, extend validation here rather than scattering ad hoc checks through controllers.

## Docs, Scripts, and Automation

### Docs

- `docs/README.md`
- `docs/api.md`
- `docs/cli.md`
- `docs/milestones.md`
- `docs/openapi.yaml`
- `docs/roadmap.md`

The docs are useful, but code should win when they disagree.

### Scripts

Repo scripts include:

- `scripts/build.sh`, `scripts/start.sh`, `scripts/status.sh`,
  `scripts/doctor.sh`, `scripts/logs.sh`, and `scripts/stop.sh` for the API
  container lifecycle
- `scripts/dependencies/mongodb/build.sh`, `start.sh`, `status.sh`, `doctor.sh`,
  `logs.sh`, and `stop.sh` for the
  independent MongoDB project
- `scripts/dependencies/mysql/build.sh`, `start.sh`, `status.sh`, `doctor.sh`,
  `logs.sh`, and `stop.sh` for the
  independent MySQL project
- `scripts/data-protection/backup.sh` and `restore-drill.sh` for encrypted
  database-level protection and disposable recovery evidence
- `scripts/data-protection/scheduled-backup.sh` for serialized timezone-local
  daily/Sunday/month-start tiers; `install-schedule.sh install|uninstall` owns
  the root systemd service/timer without starting backups during installation
- `test/scripts/data-protection-schedule-smoke.sh` for isolated scheduler and
  scratch-only installer checks (no database, systemd, or network access)
- `test/scripts/api-smoke.sh`
- `test/scripts/budget-smoke.ps1`
- `test/scripts/data-protection-smoke.ps1`
- `test/scripts/mysql-migrations-smoke.ps1`
- `test/scripts/mongodb-migrations-smoke.ps1`

### CI

GitHub Actions workflow: `.github/workflows/ci.yml`
Codecov configuration: `codecov.yml`
DeepSource configuration: `.deepsource.toml`

Current CI behavior:

- builds the repo
- runs `go test -v -race -covermode=atomic -coverprofile=coverage.out ./...`
- uploads coverage to Codecov from GitHub Actions when provider credentials/network are available
- uses DeepSource for repository code analysis
- builds Docker image
- generates Swagger UI HTML docs from `docs/openapi.yaml`

Important: the main CI unit-test job does not run the live MongoDB-backed
`test/scripts/api-smoke.sh`; the separate smoke workflow runs it against
disposable infrastructure.

## Migrations and Data Setup

Migration assets include:

- Ordered MongoDB migration assets with native handlers, checksum verification,
  durable `schema_migrations` state, and fail-closed dirty/history handling
- MySQL schema creation and reconciliation scripts `002` through `012`
- `config/default_categories.json` for category seeding
- Docker dependency Compose and initialization assets under
  `docker/dependencies/mongodb/` and `docker/dependencies/mysql/`

When changing persistence shape, update:

1. Mapper code
2. Migration scripts
3. Docker init assets if needed
4. Backup/restore flows if exported shape changes

## Testing Reality

There are some package tests, but test coverage is uneven.

Observed test locations include:

- `auth/provider/local_auth_test.go`
- `cache/category_cache_test.go`
- `cmd/*/*_test.go` and `cmd/root_test.go`
- `controller/*/*_test.go` and `controller/server_test.go`
- `errors/errors_test.go`
- `mapper/category_mapper/interface_test.go`
- `middleware/cors_test.go`
- `middleware/logging_test.go`
- `validation/validators_test.go`
- `middleware/schema_validation_test.go`
- `util/config_util_test.go`
- `util/database/mysql_util_test.go`
- `util/date_util_test.go`
- `util/email/rate_limiter_test.go`
- `util/http_util_test.go`
- `service/cash_flow_service/*_test.go`
- `service/category_service/*_test.go`
- `service/manage_service/*_test.go`
- `service/refresh_token_service/refresh_token_test.go`
- `service/statistic_service/*_test.go`
- `service/user_service/*_test.go`
- `service/verification_service/*_test.go`

Before relying on a refactor, check whether the affected path is covered. In many areas, manual verification is still necessary.

Unit test guidance:

- Unit tests should be deterministic and should not create, delete, or mutate real files or database data
- Prefer in-memory fakes/stubs and package-local dependency seams for mapper, email, token, time, randomness, and other side effects
- If code structure blocks practical unit testing, refactor the source code to expose a small testable seam while preserving business logic, API contracts, persistence behavior, and error semantics
- Keep live database and filesystem verification in integration/smoke checks, not unit tests
- Service-layer code should use constructor-based dependency injection for mappers; package-level functions may remain for compatibility, but should delegate to default service instances
- Service unit tests should instantiate service structs with in-memory fake mapper implementations instead of overriding mapper globals
- Mapper integration tests should be isolated from normal unit tests, use explicit integration naming/build tags or scripts, and run only against disposable test databases
- Cash-flow mapper integration benchmarks are build-tagged in `mapper/cash_flow_mapper/mapper_benchmark_integration_test.go`; they require `CASHLENX_BENCHMARKS=1`, select the backend through `DB_TYPE`, and must run only against an initialized disposable database
- The `v0.9.0` service baseline and decision not to add a recent-query cache are recorded in `docs/performance.md`; revisit that decision only with production evidence or multi-instance coherence requirements
- The MySQL migration runner integration test is build-tagged in `migrations/runner_integration_test.go`; run it only with `MYSQL_TEST_DSN` targeting a disposable database
- API integration tests should exercise controller-to-database behavior separately from `go test ./...`, for example through the smoke script against Docker-backed services
- Numbered MySQL migrations are checked independently by
  `test/scripts/mysql-migrations-smoke.ps1`; the Flutter client currently has no
  maintained live API harness

## Development Commands

Use these as the code-accurate defaults:

```bash
# Prepare/start/stop the MongoDB dependency
scripts/dependencies/mongodb/build.sh
scripts/dependencies/mongodb/start.sh
scripts/dependencies/mongodb/stop.sh

# Prepare/start/stop the MySQL dependency
scripts/dependencies/mysql/build.sh
scripts/dependencies/mysql/start.sh
scripts/dependencies/mysql/stop.sh

# Build and start the backend independently
scripts/build.sh
scripts/start.sh
scripts/stop.sh

# Run API server locally
go run main.go open start -p 8080

# Check health locally
go run main.go open health

# Show version
go run main.go open version

# Admin backup
go run main.go admin database backup -o backup.json

# Admin restore
go run main.go admin database restore -i backup.json

# Build
go build -o cashlenx main.go

# Run all tests
go test ./...

# Run API smoke flow against a running local server
BASE_URL=http://localhost:8080/api/v1 test/scripts/api-smoke.sh

# Validate the numbered SQL sequence against disposable MySQL 8 (Windows)
powershell -ExecutionPolicy Bypass -File test/scripts/mysql-migrations-smoke.ps1
powershell -ExecutionPolicy Bypass -File test/scripts/mongodb-migrations-smoke.ps1

# Run focused budget parity against disposable MongoDB or MySQL (Windows)
powershell -ExecutionPolicy Bypass -File test/scripts/budget-smoke.ps1 -Database mongodb
powershell -ExecutionPolicy Bypass -File test/scripts/budget-smoke.ps1 -Database mysql

# Validate encrypted backup, corrupt-input rejection, retention, and disposable restore
powershell -ExecutionPolicy Bypass -File test/scripts/data-protection-smoke.ps1 -Database all
```

## Guidelines For Future Changes

When adding or changing a feature:

1. Identify whether it is CLI-only, API-only, or shared.
2. Update controller, service, and mapper layers consistently.
3. Preserve user isolation and soft-delete behavior.
4. Update both MongoDB and MySQL implementations.
5. Update OpenAPI/docs if the external contract changes.
6. Update backup/import/export flows if entity shape changes.
7. Add or extend tests in the nearest existing package.

## Project Drift / Known Issues TODO

Use this section as a lightweight backlog of mismatches between implementation, docs, tooling, and intended architecture. Keep it factual and safe to commit.

- [ ] Keep `README.md`, `docs/openapi.yaml`, `docs/roadmap.md`, `docs/milestones.md`, and `model/version.go` synchronized when the active milestone or API contract changes
- [x] Treat `/open/auth/logout` as a public idempotent compatibility path; it only revokes sessions when a valid token is supplied
- [x] Treat `/auth/tokens` as authenticated token-management API; keep OpenAPI/docs explicit about its auth expectation
- [x] Treat configured SMTP delivery as manually verified; keep registration and password-reset procedure tests deterministic and provider-free
- [x] Keep the stable email contract vendor-neutral through SMTP; provider-specific integrations remain deferred and real credentials remain deployment-owned
- [x] Replace statistic CLI import/export default-admin fallback with an explicit user/auth model before treating those commands as production-ready multi-user workflows
- [ ] Expand isolated integration coverage for mapper and database-backed service paths; normal CI already runs all Go package tests, while live database checks remain separate smoke workflows
- [ ] Continue entry-layer coverage work by adding explicit service seams/fakes for Cobra command handlers and controllers; guard-path tests exist, but many success/error branches still couple directly to package-level services or mapper globals
- [ ] Review legacy DB helper behavior that still uses package-global state plus `panic`/`log.Fatal`, and gradually normalize error handling
- [ ] Confirm whether MongoDB-only eager initialization in the Cobra root command is still the intended default lifecycle, or if DB initialization should be made more explicit and symmetric across backends
- [x] Add MongoDB applied-version tracking with immutable checksums, ordered
  history validation, existing-installation baselining, and dirty-state startup blocking
- [ ] Keep `docs/roadmap.md` synchronized with the actual working branch/version plan as collaboration decisions evolve
- [x] Reconcile MongoDB bootstrap, migration, and runtime indexes with user/type/parent/name category uniqueness and remove obsolete `flow_type` indexes
- [ ] Retire or rewrite `docker/dependencies/mongodb/init-mongo-demo.js`; it is a legacy single-user fixture that does not match current ownership, audit, category-type, or BSON date fields
- [x] Parameterize dynamic MySQL ID-list queries and use exact user-scoped category cache keys with targeted invalidation

## Testing Expectation Right Now

Given the current project stage:

- Prefer sensible baseline verification over heavyweight process
- Run targeted tests when they exist and are relevant
- If there are no meaningful tests for the touched area, rely on build-level or focused manual verification and report that clearly
- Do not invent strict release-process expectations that the project has not adopted yet

## If You Need To Orient Quickly

Start here for most work:

- CLI wiring: `cmd/root.go`
- Server routing: `controller/server.go`
- Auth behavior: `auth/provider/local_auth.go`
- CLI token/session behavior: `cmd/cli_auth/auth.go`
- User flows: `controller/user_controller/` and `service/user_service/`
- Cash flows: `controller/cash_flow_controller/` and `service/cash_flow_service/`
- Statistics/export: `controller/statistic_controller/` and `service/statistic_service/`
- Backup/restore: `controller/manage_controller/` and `service/manage_service/`
- Config/runtime helpers: `util/config_util.go`, `util/http_util.go`, `util/log_util.go`
