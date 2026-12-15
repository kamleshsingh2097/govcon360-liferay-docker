# GovCon360 – Liferay DXP Docker Setup

Dockerized deployment of **Liferay DXP (2026.Q1)** for the GovCon360 project. It packages a Liferay Tomcat bundle into a container running on **Eclipse Temurin JDK 21**, connects to an **external shared PostgreSQL 16** database, and runs with a single `docker compose up`.

> This repository contains only the Docker configuration. The Liferay bundle itself (multi-GB), license/activation keys, and real credentials are intentionally **not** committed.

---

## Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Repository Structure](#repository-structure)
- [Prerequisites](#prerequisites)
- [Getting Started](#getting-started)
- [Configuration](#configuration)
- [Docker Details](#docker-details)
- [Common Commands](#common-commands)
- [Reverse Proxy / Subpath Setup](#reverse-proxy--subpath-setup)
- [Security Notes](#security-notes)
- [Troubleshooting](#troubleshooting)

---

## Overview

| Item | Value |
|------|-------|
| Platform | Liferay DXP 2026.Q1 (Tomcat bundle) |
| Base image | `eclipse-temurin:21-jdk` |
| Database | PostgreSQL 16 (external, not part of this compose file) |
| JDBC driver | `postgresql-42.7.3.jar` (bundled in `drivers/`) |
| Connection pool | HikariCP |
| Exposed port | `8080` |
| JVM heap | `-Xms2g -Xmx4g` |
| Timezone | `Asia/Kolkata` |

## Architecture

```
   Browser / Team on LAN
            │  :8080
            ▼
┌───────────────────────────┐
│  Docker container         │
│  liferay-dxp-2026q1       │
│  Liferay DXP on Tomcat    │
│  (Temurin JDK 21)         │
└─────────────┬─────────────┘
              │ JDBC (HikariCP)
              ▼
┌───────────────────────────┐
│  PostgreSQL 16            │
│  host: 192.168.1.7:5432   │
│  db: appdb / schema:      │
│  liferay                  │
└───────────────────────────┘
```

Liferay's state is persisted in three named Docker volumes (`liferay_data`, `liferay_logs`, `tomcat_logs`), so the container can be rebuilt without losing documents or logs.

## Repository Structure

```
.
├── Dockerfile                       # Builds the Liferay image from the extracted bundle
├── docker-compose.yml               # Service, ports, volumes, healthcheck, JVM options
├── portal-ext.properties.example    # Template for Liferay portal configuration
├── drivers/
│   └── postgresql-42.7.3.jar        # PostgreSQL JDBC driver copied into Tomcat's lib/
├── .dockerignore
└── .gitignore
```

Files you must create locally (git-ignored):

```
├── extracted/liferay-dxp/           # Your unpacked Liferay DXP Tomcat bundle
└── portal-ext.properties            # Your real config, copied from the .example file
```

## Prerequisites

- [Docker](https://docs.docker.com/get-docker/) and Docker Compose v2
- At least **6 GB of free RAM** for the container (heap is set to 4 GB max, plus overhead)
- A Liferay DXP 2026.Q1 Tomcat bundle (downloaded from Liferay Help Center)
- A valid DXP **activation key** (`.xml` file) if you are running DXP and not Portal CE
- Network access to a PostgreSQL 16 instance with a database and user prepared for Liferay

## Getting Started

### 1. Clone the repository

```bash
git clone <repo-url>
cd govcon360-liferay-docker
```

### 2. Add the Liferay bundle

Extract your Liferay DXP Tomcat bundle so that the contents land in `extracted/liferay-dxp/`. That folder should directly contain `tomcat/`, `osgi/`, `data/`, etc.

```bash
mkdir -p extracted
# Example – adjust file names to match your download
tar -xzf liferay-dxp-tomcat-2026.q1.x.tar.gz -C extracted
mv extracted/liferay-dxp-* extracted/liferay-dxp   # only if the folder name differs
```

Expected layout:

```
extracted/liferay-dxp/
├── tomcat/
├── osgi/
├── data/
├── deploy/
└── ...
```

### 3. Prepare the database

On your PostgreSQL 16 server, create the database, a dedicated user, and the schema Liferay will use (names below match the example config):

```sql
CREATE USER liferay_user WITH PASSWORD 'your-strong-password';
CREATE DATABASE appdb;
\c appdb
CREATE SCHEMA liferay AUTHORIZATION liferay_user;
GRANT ALL PRIVILEGES ON DATABASE appdb TO liferay_user;
```

### 4. Configure Liferay

```bash
cp portal-ext.properties.example portal-ext.properties
```

Edit `portal-ext.properties` and set the DB host, credentials, and host/redirect values for your environment. See [Configuration](#configuration).

### 5. Build and start

```bash
docker compose up -d --build
```

The first startup takes several minutes while Liferay creates its schema and deploys modules. Follow progress with:

```bash
docker compose logs -f liferay-dxp
```

### 6. Open the portal

Once the logs show the server has started (and the healthcheck is `healthy`), visit:

```
http://localhost:8080
```

or `http://<host-ip>:8080` from another machine on the LAN.

## Configuration

All Liferay-specific settings live in `portal-ext.properties` (copied into the image at `/opt/liferay/portal-ext.properties`).

| Property | Purpose |
|----------|---------|
| `jdbc.default.driverClassName` | PostgreSQL driver class (`org.postgresql.Driver`) |
| `jdbc.default.url` | JDBC URL, including host, port, database and `currentSchema=liferay` |
| `jdbc.default.username` / `password` | Database credentials |
| `jdbc.default.hikari.maxLifetime` | Max connection lifetime (600000 ms) – keeps connections fresher than DB/network idle timeouts |
| `jdbc.default.hikari.keepaliveTime` | Keepalive ping interval (120000 ms) – prevents idle connections being dropped |
| `setup.wizard.enabled=false` | Skips the first-run setup wizard; DB is configured here instead |
| `company.security.strangers=true` | Allows people to create their own accounts (teammate self-registration) |
| `company.security.strangers.verify=false` | Doesn't require email verification for new accounts |
| `web.server.host` / `web.server.http.port` | Host and port Liferay uses when generating URLs |
| `redirect.url.domains.allowed` | Domains allowed for post-login/redirect URLs |
| `portal.proxy.path` | *(optional)* Set to `/portal` only if a reverse proxy serves Liferay under that subpath |

> **Important:** `portal-ext.properties` is git-ignored because it contains the database password. Never commit it.

### Environment variables (docker-compose.yml)

| Variable | Default | Description |
|----------|---------|-------------|
| `JAVA_OPTS` | `-Xms2g -Xmx4g -Duser.timezone=Asia/Kolkata` | JVM heap and timezone. Adjust to match available RAM and your timezone. |

## Docker Details

### Dockerfile

1. Starts from `eclipse-temurin:21-jdk`.
2. Sets `LIFERAY_HOME=/opt/liferay` and `CATALINA_HOME=/opt/liferay/tomcat`.
3. Copies the extracted bundle from `extracted/liferay-dxp/` into `/opt/liferay/`.
4. Copies the PostgreSQL JDBC driver into `tomcat/lib/`.
5. Copies `portal-ext.properties` into `LIFERAY_HOME`.
6. Creates data/log directories and marks Tomcat scripts executable.
7. Runs `catalina.sh run` in the foreground on port `8080`.

### Volumes

| Volume | Mount point | Contents |
|--------|-------------|----------|
| `liferay_data` | `/opt/liferay/data` | Document library, search/index data, etc. |
| `liferay_logs` | `/opt/liferay/logs` | Liferay application logs |
| `tomcat_logs` | `/opt/liferay/tomcat/logs` | Tomcat logs |

### Healthcheck

The container is probed with `curl -sf http://localhost:8080` every 30 s (10 s timeout, 10 retries) after a 120 s start period, to allow for Liferay's slow first boot.

### Restart policy

`unless-stopped` – the container restarts automatically after crashes or host reboots, unless you stop it manually.

## Common Commands

```bash
# Build and start in the background
docker compose up -d --build

# View live logs
docker compose logs -f liferay-dxp

# Check container health
docker compose ps

# Stop (data volumes are kept)
docker compose down

# Restart after changing portal-ext.properties (config is baked in, so rebuild)
docker compose up -d --build

# Open a shell inside the container
docker exec -it liferay-dxp-2026q1 bash

# Stop and DELETE all persisted data (destructive)
docker compose down -v
```

> Note: `portal-ext.properties` is copied into the image at build time, so config changes require a rebuild (`--build`), not just a restart.

## Reverse Proxy / Subpath Setup

If Liferay sits behind an nginx (or similar) reverse proxy and is served under a subpath such as `/portal`:

1. Uncomment `portal.proxy.path=/portal` in `portal-ext.properties`.
2. Make sure the proxy forwards to `http://<host>:8080` and passes the usual `Host` / `X-Forwarded-*` headers.
3. Add the public hostname to `redirect.url.domains.allowed`.
4. Rebuild and restart the container.

## Security Notes

- **Never commit** `portal-ext.properties`, `.env`, activation keys (`*.xml`, `*.li`), or the Liferay bundle – all are covered by `.gitignore`.
- The example uses a placeholder password (`<CHANGE_ME_LIFERAY_PASSWORD>`); use a strong, unique one.
- `company.security.strangers=true` with `strangers.verify=false` lets anyone who can reach the portal create an account with no email verification. This is fine for a trusted LAN/dev setup, but **tighten it before exposing the portal publicly**.
- Restrict PostgreSQL access (e.g. `pg_hba.conf`) to the Docker host only.
- `.dockerignore` excludes `*.xml`/`*.li` files so license keys aren't baked into build context. Supply your activation key at runtime (see below).

### Providing the DXP activation key

Because license files are excluded from the image, place your activation key in Liferay's `deploy/` folder at runtime, e.g. by adding a bind mount to `docker-compose.yml`:

```yaml
    volumes:
      - ./license:/opt/liferay/deploy   # folder containing your activation-key .xml
```

## Troubleshooting

| Problem | Likely cause / fix |
|---------|--------------------|
| Build fails: `extracted/liferay-dxp/: not found` | The bundle isn't extracted to `extracted/liferay-dxp/`. See [step 2](#2-add-the-liferay-bundle). |
| Build fails: `portal-ext.properties: not found` | Copy the example file: `cp portal-ext.properties.example portal-ext.properties`. |
| Container keeps restarting / OOM-killed | Not enough RAM. Lower `-Xmx` in `JAVA_OPTS` or give Docker more memory. |
| Can't connect to database | Check host/port/credentials in `portal-ext.properties`, that PostgreSQL allows connections from the Docker host, and that the `liferay` schema exists. |
| Healthcheck stays `starting` for a long time | Normal on first boot (schema creation, module deployment). Watch `docker compose logs -f`. |
| Redirect/login loops or wrong URLs | Check `web.server.host`, `web.server.http.port`, `redirect.url.domains.allowed` and `portal.proxy.path`. |
| DXP shows trial/unlicensed notice | Activation key is missing – see [Providing the DXP activation key](#providing-the-dxp-activation-key). |
| Wrong timestamps | Change `-Duser.timezone` in `JAVA_OPTS`. |

---

## License

Liferay DXP is commercial software and is subject to Liferay's own license terms. This repository only contains Docker configuration for the GovCon360 project.
