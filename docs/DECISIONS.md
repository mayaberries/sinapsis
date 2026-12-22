# 🧭 Sinapsis: decisions

← [README](../README.md) · [Roadmap](https://github.com/mayaberries/board/blob/main/PROJECTS/SINAPSIS/ROADMAP.md) (board)

> Look here first when you need to know why Sinapsis is built the way it is: the principles every stage follows and the decisions already made. Decisions still open live in each stage file and in the roadmap, on the [board](https://github.com/mayaberries/board/blob/main/PROJECTS/SINAPSIS/ROADMAP.md); once made, they're recorded here.

## 📐 Principles

They apply to every stage of the roadmap.

- **Psychology first.** We design for psychologists and therapists; doctors, nutritionists and other practitioners come later, reusing whatever fits.
- **Mobile first, with a weak signal.** Every feature must work on low-end Android, with no installs or accounts for the patient or participant.
- **Simple for the patient.** Big buttons, clear icons and a less formal look than the practitioner's.
- **The practitioner sets the boundaries.** The platform upholds their rules; it doesn't impose them.
- **Out of regulated territory.** We don't generate prescriptions, we aren't the legal clinical record, we don't diagnose or trigger actions on risk, and we don't issue tax invoices.
- **Sensitive data from day one.** Mental health information is protected as such; nothing that ends up in unencrypted spreadsheets today should be repeated here.

## 🛠️ Technical decisions

Newest first. Each one says when it was made, what was decided, why, and what it implies.

### Settings and startup

*POC · 2026-11-08*

**Decision**

- **One `Settings`** (`app/shared/config.py`, pydantic-settings): typed, read from the environment then the repo root's `.env` (resolved from the file's location, not the working directory), cached by `get_settings()`, and read where a value is used, never copied into constants or defaults.
- **An `environment` setting** (`development | test | production`) replaces `testing`. Development runs with no `.env`, as today. In production, values whose defaults are unsafe (database URL, secrets, CORS origins) must be set, known template secrets and a `*` origin are rejected, and startup fails with one error listing every problem.
- **Secrets are `SecretStr`.** **CORS origins** stay a setting, never `*` with credentials.
- **The app starts with PostgreSQL or Redis down**, as `try_connect` already does. `GET /health/live` always answers 200; `GET /health/ready` is today's `/health` (200 or 503 naming each check), and `/health` stays as its alias.
- **Each external client declares a failure mode** next to its setting: fail-closed (the request gets `503 {"detail": "Service temporarily unavailable."}`) or fail-open (log and continue). The database and auth are fail-closed; rate limiting and caches are fail-open.
- **The database fails closed through `get_database`**, which reconnects once and otherwise raises `ServiceUnavailableError` (503). Connections dropping mid-request (asyncpg's `PostgresConnectionError` family, `OSError`) map to the same 503 in one handler.
- **Unreachable services are logged once per state change**, at `warning` going down and `info` coming back.
- The how-to is the project skill `add-setting`.

**Why**

- Configuration read at import (Vetted's `app/core/config.py`) gets frozen into function and model defaults, so tests and scripts can't change it.
- Defaults that make a fresh clone run are wrong for production. Refusing them there is what stops a deploy from quietly connecting to whatever local database answers.
- A process that is up but can't reach its database shouldn't be restarted, only taken out of rotation. One endpoint can't answer both questions.
- A query on a `databases.Database` that never connected raises a bare `AssertionError`, which can't be caught globally. Checking the connection in the dependency turns it into a 503 at the one place every query passes through.
- A Redis outage shouldn't stop people booking. A database outage can't be worked around.

**Implies**

- `testing` and `effective_database_url` move behind `environment`. The test harness sets `ENVIRONMENT=test`.
- `ServiceUnavailableError` joins `app/shared/errors.py`, with its handler in `app/shared/http/errors.py`.
- Kalens' rate limiter has no failure handling (`strategy.hit()` raises whatever Redis raises), so making it fail-open is a Kalens change, and only matters once this app mounts Kalens' routes.


### App structure: backend modules, data access and the PWA

*POC · 2026-10-12*

**Decision**

- **Backend structure: modules first, layers inside.**
  - Each domain (bounded context, not a table) is a package in `app/modules/`. Its layers are files, in one direction: routes → dependencies → service → repository → schemas.
  - Services hold the business rules and raise domain errors, which are mapped to HTTP status codes in one place. Repositories only run SQL.
  - Modules only use each other through their package's public API (`__init__.py`).
  - `app/shared/` holds only domain-agnostic code (config, database, HTTP, errors) and never imports a module.
  - import-linter enforces the three rules in `make lint`.
- **Data access:** `databases` with raw SQL and Alembic migrations with no ORM models, using the same FastAPI, Pydantic, `databases` and SQLAlchemy versions Kalens pins. The connection pool lives on `app.state._db`.
- **Kalens** is installed from its public repo over HTTPS, pinned to its tag.
- **Frontend:** Astro with the Node adapter (`output: "server"`). Pinia is installed on every Vue island through Vue's app entrypoint.
- **PWA:** a hand-written manifest and service worker that only cache fingerprinted static assets and icons, never HTML or the API.
- **TypeScript** is pinned to `~6.0`.

**Why**

- Vetted keeps its business rules in repositories, which raise HTTP errors. Moving them into services keeps the rules testable without HTTP, and keeps repositories replaceable.
- Vetted groups code by layer (`routes/`, `repositories/`, `models/`…), so working on one entity means opening a folder per layer, and every new entity adds a file to each. Grouping by module keeps one domain in one folder. The layers stay, and are enforced by a linter instead of by folders.
- Modules that only use each other's public API don't tangle as the product grows, and one can later be split out (into a library, as Kalens was) cheaply.
- Kalens builds its repositories from a `databases.Database` it reads off `app.state`, and pins its framework versions. The host has to use the same versions, or installing Kalens would change them.
- A server adapter is needed because the fixed link and the waiting room are dynamic. Vetted's frontend is a static site built once per clinic, so it isn't reused.
- `@vite-pwa/astro` doesn't support Astro 6 or later. A small service worker of our own is also easier to keep away from per-request pages and the API.
- vue-tsc, `astro check` and typescript-eslint don't support TypeScript 7 yet.

**Implies**

- Pages without islands still ship one inline script, the service worker registration. "No client JavaScript" means no island or framework bundles.
- A new domain is a new module. A module only grows sub-packages inside itself, when it needs them.
- A query spanning several modules' tables (a report) gets a read-only module of its own.
- Raise the TypeScript pin, and reconsider a PWA plugin, once the tooling catches up.

### Repo layout, tooling and the real-conditions profile

*POC · 2026-10-09*

**Decision**

- One repo, with the app in `backend/` and `frontend/` next to the docs.
- **Local environment:** Docker Compose for PostgreSQL and Redis; uv for the backend's Python and pnpm for the frontend.
- **Lint and type checks:** Ruff and mypy on the backend, ESLint and vue-tsc on the frontend.
- **CI:** GitHub Actions runs lint, type checks and the three test suites on every pull request to `main`, and a failure blocks the merge.
- **Real-conditions profile:** Playwright's Moto G4 device, 4× CPU throttling and a slow 3G-like connection (about 400 kbps down and up, 400 ms latency).

**Why**

- The docs and the app change together while the product takes shape, so keeping them in one repo keeps stories, decisions and code in step.
- uv and pnpm are fast and lock dependencies exactly, and Compose gives everyone the same PostgreSQL and Redis that Kalens needs.
- Ruff, mypy, ESLint and vue-tsc are the standard tools for this stack, and the code is already typed end to end through the OpenAPI client.
- A single, fixed profile makes "low-end Android with a limited connection" something every story can test the same way.

**Implies**

- Every story that affects patients or participants gets an end-to-end test on this profile, besides checking it on a real device before it closes.
- If the pilot shows a different typical device or connection, the profile changes here first.

### Frontend: a TypeScript web app with Astro and Vue

*POC · 2026-10-09*

**Decision**

- A single TypeScript web app for participants and practitioners, installable as a PWA. No native apps for now.
- **Astro** renders the light pages (fixed link, waiting room, practitioner lists and forms) on the server, with little or no JavaScript.
- The **session room** is a single `client:only="vue"` island, loaded only when someone enters. Video, material and controls are lazy-loaded components inside it, not separate islands, because they share a lot of state.
- **Vue 3** for the room island: Pinia for state inside it, `@nanostores/vue` for the little state shared with other islands.
- The video provider's plain JavaScript SDK, wrapped in Vue composables (`useRoom()`, `useParticipants()`…).
- **Tests:** `pytest` on the backend, Vitest with Vue Test Utils for components, and Playwright end to end with Android device emulation and network throttling.

**Why**

- Participants can't install anything and use low-end Android with weak connections, so their side has to be a light web page. Flutter Web and Compose Multiplatform for the web both need a heavy runtime before the first paint.
- The backend is Python (Kalens, Xolo), so there's no client code to share with it. That removes KMP's main advantage; typed clients are generated from FastAPI's OpenAPI schema instead.
- WebRTC providers have their most complete SDKs in JavaScript.
- Vue's fine-grained reactivity handles the room's frequent events (active speaker, audio levels, connection quality) without the extra re-renders React needs to avoid, which matters on low-end phones. The participant controls are custom anyway (story UIP), so React-only video component kits don't add much.

**Implies**

- No official Vue component kit for video: participant grids, reconnection states and device pickers are built in-house on the SDK.
- Native apps only if the pilot shows a concrete need (reliable iOS push, audio with the screen locked). Even then, wrap the web app with Capacitor before rewriting it natively.

### Backend: Python and FastAPI, with Kalens and Xolo

*POC · 2026-10-09*

**Decision**

- Python 3.13, FastAPI, PostgreSQL and Redis.
- Scheduling through [Kalens](https://github.com/mayaberries/kalens), pinned to a release tag (`v0.1.0-alpha.2` today).
- Authentication through [Xolo](https://github.com/mayaberries/xolo), still to be extracted from another project.

**Why**

- Kalens is a FastAPI library with PostgreSQL, Alembic and Redis, and it's the scheduling engine we already have.
- Pinning to a tag keeps every app that uses Kalens on the same code while it's being made generic.

**Implies**

- Kalens needs users and authentication from its host, so Xolo comes before it in the POC.
- How a workshop session (many participants at once) maps onto Kalens' single-subject appointments is still open; see the [POC](https://github.com/mayaberries/board/blob/main/PROJECTS/SINAPSIS/stages/01-poc.md) stage on the board.
