# GovCon360 – Liferay DXP Docker Setup

Dockerized deployment of **Liferay DXP (2026.Q1)** for the GovCon360 project. It builds the custom **auth-bridge OSGi modules**, layers them onto the official Liferay DXP image, connects to the **shared PostgreSQL 16** container (`postgres-shared`) and runs behind the **nginx edge** under the `/liferay` path, as part of the integrated Keycloak + React + Spring Boot platform.

This repository is the standalone version of the `job-liferay` module of the [`jenkins-job-pipeline`](https://github.com/Smr2dhi/jenkins-job-pipeline) repository. The Dockerfile, compose file and `portal-ext.properties` are kept identical, so the same files work both by hand and when deployed by the Jenkins **Job Liferay** stage.

> This repository contains only the Docker configuration. The Liferay Gradle workspace (with the auth-bridge modules), the DXP activation key and real credentials are intentionally **not** committed here.

---

> **Integrated pipeline:** the full GovCon360 platform (Jenkins pipeline with Postgres, Keycloak, Spring Boot, React, Liferay, API gateway and nginx) lives in [https://github.com/Smr2dhi/jenkins-job-pipeline](https://github.com/Smr2dhi/jenkins-job-pipeline). This repo is the standalone Liferay module that feeds the `job-liferay` part of that pipeline.

## Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Repository Structure](#repository-structure)
- [Prerequisites](#prerequisites)
- [Getting Started](#getting-started)
- [Configuration](#configuration)
- [Integration with Keycloak, React and nginx](#integration-with-keycloak-react-and-nginx)
- [Docker Details](#docker-details)
- [Jenkins pipeline deployment](#jenkins-pipeline-deployment)
- [Related repositories](#related-repositories)
- [Common Commands](#common-commands)
- [Security Notes](#security-notes)
- [Troubleshooting](#troubleshooting)

---

## Overview

| Item | Value |
|------|-------|
| Platform | Liferay DXP 2026.Q1 LTS (`liferay/dxp:2026.q1.0-lts`) |
| Build | Multi-stage: Gradle builds the auth-bridge modules on `eclipse-temurin:21-jdk` |
| Custom modules | `liferay-auth-bridge-api`, `liferay-auth-bridge-impl` |
| Database | Shared PostgreSQL 16 (`postgres-shared`, db `appdb`, schema `liferay`) |
| Docker network | `app-net` (external) |
| Container name | `app-liferay` |
| Host port | `8083` → container `8080` (configurable) |
| Public path | `https://<domain>/liferay/` through `nginx-edge` |
| Memory limit | `6g` (configurable) |

## Architecture

```
   Browser
      │ https :443
      ▼
┌──────────────────────────────────────────┐
│ nginx-edge                               │
│  /            → app-react-1:5173 (React) │
│  /api/        → api-gateway:8090         │
│  /keycloak/   → app-keycloak:8080        │
│  /liferay/    → app-liferay:8080         │
│  /liferay/callback → React (OAuth2 PKCE) │
│  /o/auth-bridge/ → 403 (not public)      │
└──────────────┬───────────────────────────┘
               ▼
      ┌──────────────────┐  user-storage SPI   ┌──────────────┐
      │ app-liferay      │◄────────────────────│ app-keycloak │
      │ DXP + auth-bridge│                     └──────┬───────┘
      └────────┬─────────┘                            │
               │ JDBC (currentSchema=liferay)         │ JDBC (keycloak)
               ▼                                      ▼
            ┌───────────────────────────────────────────┐
            │ postgres-shared (PG16, db appdb)          │
            └───────────────────────────────────────────┘
```

Liferay's state is persisted in the named Docker volume `liferay_data`, so the container can be rebuilt without losing documents or index data.

## Repository Structure

```
.
├── Dockerfile                # Multi-stage build: auth-bridge modules → liferay/dxp image
├── docker-compose.yml        # Service, network, ports, volumes, JDBC env vars
├── portal-ext.properties     # Proxy / virtual-host / registration settings (no secrets)
├── .env.example              # Template for environment variables
├── .dockerignore
└── .gitignore
```

Files you create locally (git-ignored):

```
└── .env                      # Real DB password, ports, license directory
```

## Prerequisites

- [Docker](https://docs.docker.com/get-docker/) and Docker Compose v2
- At least **6 GB of free RAM** for the container (`mem_limit` default is 6g)
- The shared network and database from `govcon360-postgres-stack`:
  ```bash
  docker network create app-net      # once; Jenkins also creates it if missing
  ```
  with `postgres-shared` running and the `liferay_user` role / `liferay` schema created by its init script
- The **Liferay Gradle workspace** containing `modules/liferay-auth-bridge-api` and `modules/liferay-auth-bridge-impl`, with the Gradle wrapper
- A cached Gradle 8.9 distribution zip (`gradle-8.9-bin.zip`), used so the image builds without downloading Gradle
- A valid DXP **activation key** (`.li`) in a license directory on the host

## Getting Started

### 1. Clone this repository

```bash
git clone <repo-url>
cd govcon360-liferay-docker
```

### 2. Configure the environment

```bash
cp .env.example .env
```

Edit `.env` and set `LIFERAY_DB_PASSWORD` to the same value as `LIFERAY_DB_PASSWORD` in the Postgres stack's `.env`.

### 3. Prepare the license directory

Put the activation key in the folder named by `LIFERAY_LICENSE_DIR` (default `/home/sw/secrets/liferay`). The compose file expects:

```
/home/sw/secrets/liferay/LiferayActivationKey_DXPDevelopment_developer.li
```

The directory is mounted read-only at `/mnt/liferay/deploy`, and the key is also mounted at `/opt/liferay/data/license/`.

### 4. Build the image

The **build context is the Liferay Gradle workspace**, not this repo. Make the Gradle zip available inside it first:

```bash
mkdir -p /path/to/liferay-workspace/.gradle-dist
cp gradle-8.9-bin.zip /path/to/liferay-workspace/.gradle-dist/

docker build \
  -f Dockerfile \
  -t app-liferay:latest \
  /path/to/liferay-workspace
```

The build:

1. Compiles `liferay-auth-bridge-api` and `liferay-auth-bridge-impl` with Gradle.
2. Starts from `liferay/dxp:2026.q1.0-lts`.
3. Copies both jars into `/opt/liferay/osgi/modules/` so Liferay deploys them on start.

### 5. Start Liferay

```bash
docker compose up -d
docker compose logs -f app-liferay
```

First startup takes several minutes while Liferay creates its schema and deploys modules.

### 6. Open the portal

- Through the edge proxy: `https://app.react.local.com/liferay/`
- Directly on the host (debugging): `http://localhost:8083`

## Configuration

### `portal-ext.properties`

Mounted read-only at `/opt/liferay/portal-ext.properties`. It contains no secrets, so it is committed.

| Property | Purpose |
|----------|---------|
| `jdbc.default.driverClassName` | PostgreSQL driver class (`org.postgresql.Driver`) |
| `company.security.strangers=true` | Allows people to create their own accounts (self-registration) |
| `company.security.strangers.verify=false` | No email verification for new accounts |
| `virtual.hosts.valid.hosts` | Host names Liferay accepts: localhost, `app-liferay`, `liferay.react.local.com`, `app.react.local.com` |
| `web.server.forwarded.host/port/protocol.*` | Trust `X-Forwarded-Host`, `X-Forwarded-Port` and `X-Forwarded-Proto` set by nginx, so Liferay builds correct https URLs |
| `portal.proxy.path=/liferay` | Liferay is served under `/liferay` behind nginx |

### Environment variables (`.env`)

| Variable | Default | Description |
|----------|---------|-------------|
| `LIFERAY_IMAGE` | `app-liferay:latest` | Image to run (Jenkins sets a build-number tag) |
| `LIFERAY_HOST_PORT` | `8083` | Host port mapped to Liferay's 8080 |
| `LIFERAY_MEM_LIMIT` | `6g` | Container memory limit |
| `LIFERAY_LICENSE_DIR` | `/home/sw/secrets/liferay` | Host folder holding the activation key |
| `LIFERAY_DB_USER` | `liferay_user` | Database role (created by the Postgres stack) |
| `LIFERAY_DB_PASSWORD` | – | Password for that role |

### Database settings (docker-compose.yml)

The JDBC connection is supplied through Liferay's `LIFERAY_<PROPERTY>` environment-variable convention (`PERIOD` = `.`, `UPPERCASE_X` = capital `X`):

| Environment variable | Resulting property |
|----------------------|--------------------|
| `LIFERAY_JDBC_PERIOD_DEFAULT_PERIOD_DRIVER_UPPERCASE_CLASS_UPPERCASE_NAME` | `jdbc.default.driverClassName` |
| `LIFERAY_JDBC_PERIOD_DEFAULT_PERIOD_URL` | `jdbc.default.url` → `jdbc:postgresql://postgres-shared:5432/appdb?currentSchema=liferay&...` |
| `LIFERAY_JDBC_PERIOD_DEFAULT_PERIOD_USERNAME` / `_PASSWORD` | `jdbc.default.username` / `password` from `.env` |
| `LIFERAY_SETUP_PERIOD_WIZARD_PERIOD_ENABLED` | `setup.wizard.enabled=false` |

## Integration with Keycloak, React and nginx

- **Keycloak:** Keycloak runs a `liferay-user-storage` provider (a custom user-storage SPI) so users that exist in Liferay can sign in through Keycloak. It reaches Liferay on `app-net` through the auth-bridge modules built into this image.
- **React:** the React app (`app-react-1`) uses Liferay for OAuth2 with PKCE. The canonical base URL is `https://app.react.local.com` and the redirect URI is `https://app.react.local.com/liferay/callback`, which nginx routes back to React.
- **nginx:** `nginx-edge` serves Liferay under `/liferay/` (and `/o/`, `/web/`, `/c/`, `/group/`, `/image/` for Liferay's own paths). It strips the `/liferay` prefix when forwarding and sets `X-Forwarded-*` headers, which `portal-ext.properties` is configured to trust. `/o/auth-bridge/` is blocked (HTTP 403) at the edge so the bridge API is only reachable inside `app-net`.
- **PostgreSQL:** Liferay uses `postgres-shared` with the `liferay` schema, shared with Keycloak and Spring Boot but isolated by role.
- **`extra_hosts`:** `app.react.local.com` and `liferay.react.local.com` are mapped to the Docker bridge gateway (`172.22.0.1`) so the container can reach the public hostnames through nginx. Adjust the IP if your `app-net` gateway differs (`docker network inspect app-net`).

## Docker Details

### Dockerfile

1. **Builder stage** (`eclipse-temurin:21-jdk`): copies the workspace, installs the cached Gradle 8.9 distribution, then builds the two auth-bridge jars with `./gradlew ... --no-daemon`.
2. **Runtime stage** (`liferay/dxp:2026.q1.0-lts`): copies the built jars into `/opt/liferay/osgi/modules/`.

The official image already includes Tomcat and the PostgreSQL driver, so no manual bundle extraction or driver copy is needed.

### Volumes

| Volume / mount | Container path | Contents |
|----------------|----------------|----------|
| `liferay_data` | `/opt/liferay/data` | Document library, search/index data |
| `${LIFERAY_LICENSE_DIR}` (read-only) | `/mnt/liferay/deploy` | License / deployable files |
| activation key (read-only) | `/opt/liferay/data/license/...li` | DXP activation key |
| `./portal-ext.properties` (read-only) | `/opt/liferay/portal-ext.properties` | Portal config |

### Restart policy

`unless-stopped` – the container restarts automatically after crashes or host reboots, unless you stop it manually.

## Jenkins pipeline deployment

In `jenkins-job-pipeline`, the **Job Liferay** stage (run with `TARGET_JOB = ALL` or `job-liferay`) automates everything above:

1. Syncs the Liferay workspace repo (`main`) when `SYNC_REPOS` is enabled.
2. Loads `LIFERAY_DB_*` from `job-infra/.env` and `job-liferay/.env`; fails if `LIFERAY_DB_PASSWORD` is missing.
3. Records the currently running image, and ensures `app-net` exists.
4. Copies the cached Gradle zip into the workspace and builds `app-liferay:<BUILD_NUMBER>` (also tagged `latest`).
5. Runs `docker compose up -d`, then polls `http://localhost:8080/` inside the container for up to 15 minutes (180 × 5 s) until it returns 200/301/302/303.
6. If the health check fails, rolls back to the previous image.
7. Keeps the latest three numbered image tags and removes older ones.

Full pipeline source: [https://github.com/Smr2dhi/jenkins-job-pipeline](https://github.com/Smr2dhi/jenkins-job-pipeline) (`Jenkinsfile`, stage **Job Liferay**, and the `job-liferay/` folder).

## Common Commands

```bash
# Start (image already built)
docker compose up -d

# View live logs
docker compose logs -f app-liferay

# Check container state
docker compose ps

# Stop (data volume is kept)
docker compose down

# Rebuild image after changing auth-bridge modules, then recreate the container
docker build -f Dockerfile -t app-liferay:latest /path/to/liferay-workspace
docker compose up -d --force-recreate

# Open a shell inside the container
docker exec -it app-liferay bash

# Stop and DELETE all persisted Liferay data (destructive)
docker compose down -v
```

> `portal-ext.properties` is bind-mounted, so editing it only needs `docker compose restart app-liferay`, not a rebuild.

## Security Notes

- **Never commit** `.env`, activation keys (`*.li`, `*.xml`) or the Liferay workspace secrets – all are covered by `.gitignore`. `portal-ext.properties` is safe to commit because the database password is injected from `.env`.
- Use a strong, unique `LIFERAY_DB_PASSWORD`, identical to the one in the Postgres stack.
- `company.security.strangers=true` with `strangers.verify=false` lets anyone who can reach the portal create an account with no email verification. This is fine for a trusted LAN/dev setup, but **tighten it before exposing the portal publicly**.
- `/o/auth-bridge/` is blocked at nginx; keep it that way so only Keycloak (inside `app-net`) can call the bridge.
- The license directory is mounted read-only.

## Troubleshooting

| Problem | Likely cause / fix |
|---------|--------------------|
| `network app-net declared as external, but could not be found` | `docker network create app-net` |
| Build fails: `gradle-8.9-bin.zip: No such file` | Copy the Gradle zip to `<workspace>/.gradle-dist/` before building (Jenkins does this for you). |
| Build fails: `./gradlew: not found` or module task not found | The build context isn't the Liferay workspace, or the module names differ. |
| `LIFERAY_DB_PASSWORD` empty / `password authentication failed` | `.env` password doesn't match the Postgres stack's `.env` (it is fixed at first DB initialisation; change it with `ALTER ROLE` if needed). |
| Can't resolve `postgres-shared` | Postgres isn't running or isn't on `app-net`. |
| Container restarting / OOM-killed | Not enough RAM. Lower `LIFERAY_MEM_LIMIT` or give Docker more memory. |
| Redirect/login loops or wrong URLs behind nginx | Check `portal.proxy.path`, the `web.server.forwarded.*` settings, `virtual.hosts.valid.hosts`, and nginx's `X-Forwarded-*` headers. |
| Keycloak can't find Liferay users | Check that the auth-bridge jars are in `/opt/liferay/osgi/modules/` and active, and that `/o/auth-bridge/` is reachable from `app-keycloak` on `app-net` (it is blocked only at the public edge). |
| DXP shows trial/unlicensed notice | Activation key missing or wrongly named in `LIFERAY_LICENSE_DIR`. |
| Health check slow on first boot | Normal; schema creation and module deployment can take several minutes. |

## Related repositories

| Repository | Purpose |
|------------|---------|
| [jenkins-job-pipeline](https://github.com/Smr2dhi/jenkins-job-pipeline) | Integrated pipeline that deploys the whole platform (`job-liferay`, `job-infra`, `job-nginx`, `job-react-app-1`, `job-springboot`, `job-api-gateway`) |
| `govcon360-postgres-stack` | Standalone shared PostgreSQL 16 module that provides the `liferay` schema and `liferay_user` role |

---

## License

Liferay DXP is commercial software and is subject to Liferay's own license terms. This repository only contains Docker configuration for the GovCon360 project.
