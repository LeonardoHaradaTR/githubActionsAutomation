# DBT Lab: Developer Onboarding Guide

A hands-on lab for learning dbt on PostgreSQL 16. It runs with Docker Compose on an Ubuntu 24.04 VM. The sample domain is basic user management. Follow this guide top to bottom and run the verification queries to see what each stage does.

## 1. Overview

```
 raw (source, loaded by SQL init script)        dbt project "user_mgmt"                         
 ┌──────────────────┐                  ┌───────────────────────┐   ┌────────────────────────────────┐
 │ raw.users        │ ───────────────► │ analytics_staging     │──►│ analytics_marts                │
 │ raw.user_events  │ ──────┐          │  stg_users (view)     │   │  dim_users_incremental (incr.) │
 └──────────────────┘       │          └───────────────────────┘   │  fct_user_events_microbatch    │
                            └─────────────────────────────────────►│                   (microbatch) │
                                                                   └────────────────────────────────┘
```

What the lab demonstrates:

| # | Concept | Where |
|---|---|---|
| 1 | Source declaration + simple transformation (user name to UPPER CASE) | `stg_users` |
| 2 | Classic incremental model (`is_incremental()`, `unique_key`) | `dim_users_incremental` |
| 3 | Microbatch incremental model (one query per day, `event_time`) | `fct_user_events_microbatch` |
| 4 | Data tests (generic + singular) | `schema.yml`, `tests/` |

Stack: `postgres:16` container (`dbt_postgres`) and a dbt container (`dbt_runner`: Python 3.12, dbt-core 1.12.x, dbt-postgres 1.11.x). dbt reaches Postgres at host `postgres` on the compose network.

## 2. Environment and access

- **VM** (Ubuntu 24.04, 2 vCPU, 7.7 GB RAM, `<VM_USER>` has passwordless sudo). From PowerShell, key-based auth only:
  ```powershell
  ssh -i C:\Claude\dbt-lab\authentication\datawarehousedbt_key.pem <VM_USER>@<VM_IP>
  ```
- Lab folder on the VM: `~/dbt-lab`. It mirrors the local folder `C:\Claude\dbt-lab`. The VM copy is what runs, so copy edits over before testing.
- Docker Engine and the Compose plugin come from Docker's official apt repo. `<VM_USER>` is in the `docker` group; if a session predates that, use `sudo docker`.
- Credentials are in `.env` (git-ignored; template in `.env.example`). Never print or commit it.
- The SSH private key is `authentication\datawarehousedbt_key.pem` (the whole `authentication/` folder and `*.pem` are git-ignored). Never commit it or copy it to the VM.

### Connect to Postgres from your machine (SSH tunnel)

Port 5432 is published on the VM but is not reachable from outside unless the Azure NSG allows it. The tunnel needs only SSH (port 22). Leave the window open while connected.

```powershell
ssh -i C:\Claude\dbt-lab\authentication\datawarehousedbt_key.pem -N -L 5432:127.0.0.1:5432 -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 <VM_USER>@<VM_IP>
```

Then use host `localhost`, port `5432`, database `dbt_lab`, and the user and password from `.env`. If local 5432 is taken, change the first number (for example `-L 5433:...`). Check with `Test-NetConnection localhost -Port 5432`.

Direct access (without a tunnel) needs an inbound TCP 5432 rule in the NSG, restricted to known IPs. The DB is password-only.

## 3. Repository layout

```
docker-compose.yml        postgres:16 + dbt runner
.env / .env.example       credentials
postgres-init/
  01_raw_data.sql         runs ONCE on an empty volume: creates raw.users, raw.user_events + seed data
  99_demo_new_data.sql.example   NOT auto-run; adds/changes rows to demo incremental behaviour
dbt/Dockerfile            python:3.12-slim + dbt-core>=1.9 + dbt-postgres>=1.9
dbt/dbt_project/          mounted into dbt_runner at /usr/app/dbt_project
  dbt_project.yml         materializations and schemas per folder
  profiles.yml            connection; credentials come from env vars set by compose
  models/staging/         sources.yml, stg_users.sql
  models/marts/           dim_users_incremental.sql, fct_user_events_microbatch.sql, schema.yml
  tests/                  assert_user_names_uppercase.sql
```

## 4. Source tables (stage 0: `raw` schema)

Created by `postgres-init/01_raw_data.sql`. dbt only reads them (declared in `models/staging/sources.yml`).

**`raw.users`**: 5 seed rows

| Column | Type | Notes |
|---|---|---|
| `id` | serial PK | |
| `user_name` | varchar(100) | stored lower case, e.g. `alice smith` |
| `email` | varchar(255) unique | |
| `created_at` | timestamp | |
| `updated_at` | timestamp | drives the incremental filter |

**`raw.user_events`**: 27 seed rows (3 per day, 2026-11-20 to 2026-11-28, at 08:00, 12:00 and 16:00)

| Column | Type | Notes |
|---|---|---|
| `event_id` | serial PK | |
| `user_id` | int FK to `raw.users.id` | |
| `event_type` | varchar(50) | `login`, `view_profile` or `logout` |
| `event_time` | timestamp | microbatch time axis; declared as the source's `event_time` |

## 5. dbt stages and what each transformation does

dbt builds schemas as `<target schema>_<custom schema>`. The target schema is `analytics` (from `profiles.yml`), so the models land in `analytics_staging` and `analytics_marts`.

### Stage 1: staging, `analytics_staging.stg_users` (view)

File: `models/staging/stg_users.sql`. It selects from `raw.users` and applies the one simple transformation:

| Source column | Output column | Transformation |
|---|---|---|
| `id` | `user_id` | renamed |
| `user_name` | `user_name` | **`upper(user_name)`** (`alice smith` becomes `ALICE SMITH`) |
| `email`, `created_at`, `updated_at` | same | passed through |

It is a view, so it holds no data and always reflects `raw.users`.

### Stage 2: incremental mart, `analytics_marts.dim_users_incremental` (table)

File: `models/marts/dim_users_incremental.sql`. Config: `materialized='incremental'`, `unique_key='user_id'`, `incremental_strategy='delete+insert'`.

- **First run (or `--full-refresh`)**: creates the table from all rows of `stg_users`.
- **Later runs**: `is_incremental()` is true, so dbt adds `where updated_at > (select max(updated_at) from {{ this }})`. Only new or changed users are selected. dbt deletes any existing rows with the same `user_id`, then inserts the selected rows. A renamed user is updated and a new user is added.
- Known limits: rows deleted in `raw.users` are not removed from the mart, and a change that does not bump `updated_at` is missed.

Columns: `user_id`, `user_name` (UPPER), `email`, `created_at`, `updated_at`.

### Stage 3: microbatch mart, `analytics_marts.fct_user_events_microbatch` (table)

File: `models/marts/fct_user_events_microbatch.sql`. Config: `incremental_strategy='microbatch'`, `event_time='event_time'`, `batch_size='day'`, `begin='2026-11-20'`, `lookback=1`, `unique_key='event_id'`.

- dbt splits the run into one query **per day**. For each batch it filters `raw.user_events` on `event_time` (this works because the source declares `event_time`) and replaces that day's rows.
- **First run**: batches from `begin` (2026-11-20) through the current day. For example, a run on 2026-11-29 makes 10 batches.
- **Later runs**: only the last `lookback + 1` batches (the previous day and the current day) are reprocessed, so late-arriving events from yesterday are picked up. Older days are not touched.
- There is no `is_incremental()` in the model; dbt injects the time window.
- dbt-postgres requires `unique_key` for microbatch (batches are delete+insert).
- To reprocess specific days: `dbt run --select fct_user_events_microbatch --event-time-start 2026-11-20 --event-time-end 2026-11-23`. The end date is exclusive (that example runs the batches for 2026-11-20, 21 and 22). To rebuild everything, add `--full-refresh`.

Columns: `event_id`, `user_id`, `event_type`, `event_time`.

### Stage 4: tests

| Test | Defined in | Checks |
|---|---|---|
| `unique`, `not_null` on `raw.users.id` | `sources.yml` | source key is clean |
| `unique`, `not_null` on `dim_users_incremental.user_id` | `marts/schema.yml` | one row per user |
| `not_null` on `dim_users_incremental.user_name` | `marts/schema.yml` | |
| `not_null` on `fct_user_events_microbatch.event_id` | `marts/schema.yml` | |
| `assert_user_names_uppercase` (singular) | `tests/` | returns any name that is not already upper case; the test fails if any row comes back |

## 6. Walkthrough: run it and verify

Run on the VM in `~/dbt-lab` (or in `docker exec` from anywhere). Use `psql` through the container, or through the tunnel from your own client.

```bash
cd ~/dbt-lab
docker compose up -d --build          # start containers (first start seeds the raw tables)
docker exec dbt_runner dbt debug      # expect: "All checks passed!"
```

**Step 1: check the source data (lower case names)**
```bash
docker exec dbt_postgres psql -U dbt_admin -d dbt_lab -c "select id, user_name, updated_at from raw.users order by id"
```

**Step 2: build everything**
```bash
docker exec dbt_runner dbt build      # runs models and tests; expect PASS=10 ERROR=0
```

**Step 3: verify the upper-case transformation**
```bash
docker exec dbt_postgres psql -U dbt_admin -d dbt_lab -c "select user_id, user_name from analytics_marts.dim_users_incremental order by 1"
# expect ALICE SMITH, BOB JOHNSON, CAROL WILLIAMS, DAVE BROWN, EVE DAVIS
```

**Step 4: verify the microbatch table (3 events per day on a clean volume)**
```bash
docker exec dbt_postgres psql -U dbt_admin -d dbt_lab -c "select event_time::date as day, count(*) from analytics_marts.fct_user_events_microbatch group by 1 order by 1"
```
In the `dbt build` output you should see one `Batch n of N ... OK` line per day.

**Step 5: add new data and watch the incremental behaviour**
```bash
docker exec -i dbt_postgres psql -U dbt_admin -d dbt_lab < postgres-init/99_demo_new_data.sql.example
docker exec dbt_runner dbt build
```
Expected:
- `dim_users_incremental` logs `INSERT 0 2`. Only the new user (frank miller) and the renamed user (alice) were processed.
- The microbatch model logs 2 batches (yesterday and today), not all days.
- The data now shows `ALICE M. SMITH` and `FRANK MILLER`, and the events table has 2 more rows than before.

```bash
docker exec dbt_postgres psql -U dbt_admin -d dbt_lab -c "select user_id, user_name from analytics_marts.dim_users_incremental order by 1"
```

**Step 6: inspect what dbt compiled and ran**
```bash
docker exec dbt_runner dbt compile --select dim_users_incremental
docker exec dbt_runner sh -c "cat target/compiled/user_mgmt/models/marts/dim_users_incremental.sql"
docker exec dbt_runner sh -c "ls target/run/user_mgmt/models/marts/"      # the exact DDL/DML that was executed (the microbatch model has a folder with one file per batch)
docker exec dbt_runner sh -c "tail -50 logs/dbt.log"
```

**Reset to a clean state** (wipes the database and re-seeds):
```bash
docker compose down -v && docker compose up -d --build
```

## 7. Common commands

```bash
docker compose ps                                   # container status
docker exec -it dbt_runner dbt run                  # models only
docker exec -it dbt_runner dbt test                 # tests only
docker exec -it dbt_runner dbt build                # run + test in DAG order
docker exec -it dbt_runner dbt run --select stg_users+      # a model and everything downstream
docker exec -it dbt_runner dbt run --select dim_users_incremental --full-refresh
docker exec -it dbt_runner dbt ls                   # list project resources
docker exec -it dbt_postgres psql -U dbt_admin -d dbt_lab   # SQL shell
docker compose down                                 # stop (keeps data)
```

## 8. Conventions and gotchas

- Credentials are read from env vars (`DBT_HOST`, `DBT_USER`, ...) set by compose. Never hard-code secrets in `profiles.yml`.
- Seed SQL in `postgres-init/` runs only on an empty volume. To re-seed, use the reset command above.
- When copying the folder to the VM, exclude `authentication/` (for example `tar czf - --exclude=authentication .`). The VM needs `.env`, but not the key.
- Edit files locally and copy them to `~/dbt-lab` on the VM. The `dbt/dbt_project` folder is bind-mounted, so no rebuild is needed for model changes. Dockerfile changes need `docker compose up -d --build`.
- Microbatch needs `event_time` on the model and on every upstream source or model you want filtered.
- Write files as UTF-8 without BOM, with LF line endings for anything copied to the VM.

## 9. Working rules for Claude

- Only change the VM or containers when asked. Read-only checks (`docker ps`, `dbt debug`, `select` queries) are fine.
- Never print or commit `.env` or the SSH key.
- Use explicit dates (YYYY-MM-DD), not relative words like "today".
