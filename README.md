# DevOps Practice: Containerizing a Node.js API

![Node.js](https://img.shields.io/badge/Node.js-22_Alpine-339933?logo=nodedotjs&logoColor=white)
![Express](https://img.shields.io/badge/Express-5-000000?logo=express&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-15-4169E1?logo=postgresql&logoColor=white)
![Redis](https://img.shields.io/badge/Redis-Alpine-DC382D?logo=redis&logoColor=white)

A hands-on project that takes a small Express API from plain source code to a hardened, health-checked, multi-container stack. The application is intentionally minimal so that the focus stays on the infrastructure around it: image construction, container security, service orchestration, networking and persistence.

---

## Table of Contents

- [Highlights](#highlights)
- [Architecture](#architecture)
- [Project Structure](#project-structure)
- [Getting Started](#getting-started)
- [API Reference](#api-reference)
- [Configuration](#configuration)
- [Engineering Decisions](#engineering-decisions)
- [Operations Handbook](#operations-handbook)
- [Linux, SSH and Git Reference](#linux-ssh-and-git-reference)
- [Known Limitations](#known-limitations)
- [Roadmap](#roadmap)
- [Author](#author)

---

## Highlights

| Area | Implementation |
| --- | --- |
| Small base image | `node:22-alpine` |
| Reproducible installs | `npm ci --omit=dev` against the committed lockfile |
| Build caching | Dependency manifests copied before application source |
| Least privilege | Process runs as the unprivileged `node` user |
| Health checks | API, PostgreSQL and Redis each report their own health |
| Ordered startup | API waits for the database and cache to be healthy |
| Persistence | Named volume for PostgreSQL data |
| Resilience | `restart: unless-stopped` on every service |
| Resource limits | API capped at 512 MB of memory and 1 CPU |
| Secret hygiene | Credentials injected from an untracked `.env` file |

---

## Architecture

```mermaid
flowchart LR
    client([Client]) -->|localhost:3001| api

    subgraph net[Docker Compose default network]
        api["api<br/>Node.js + Express<br/>:3000"]
        db[("db<br/>PostgreSQL 15<br/>:5432")]
        redis[("redis<br/>Redis<br/>:6379")]
        api -.->|db:5432| db
        api -.->|redis:6379| redis
    end

    db --- vol[(postgres_data volume)]
```

Only the API is published to the host. PostgreSQL and Redis are reachable solely from inside the Compose network, where services resolve each other by name.

> **Scope note:** PostgreSQL and Redis are provisioned, health-checked and wired into the API's environment, but the application code does not yet open connections to them. The dotted lines show the configured path.

---

## Project Structure

```text
devops-practice/
├── server.js            # Express application: root and health endpoints
├── package.json         # Project metadata and dependencies
├── package-lock.json    # Locked dependency tree used by npm ci
├── Dockerfile           # Image definition for the API
├── compose.yaml         # API + PostgreSQL + Redis stack
├── .dockerignore        # Files excluded from the build context
├── .gitignore           # Files excluded from version control
├── git-practice.md      # Git practice scratch file
└── README.md
```

---

## Getting Started

### Prerequisites

- [Docker Engine](https://docs.docker.com/engine/install/) or Docker Desktop, with Compose v2
- Git

### Run the full stack

**1. Clone the repository**

```bash
git clone https://github.com/aryan-494/devops-practice.git
cd devops-practice
```

**2. Create a `.env` file in the project root**

```dotenv
POSTGRES_USER=appuser
POSTGRES_PASSWORD=change_me
POSTGRES_DB=appdb
```

**3. Build and start**

```bash
docker compose up --build -d
```

**4. Verify**

```bash
docker compose ps
curl http://localhost:3001/health
```

**5. Stop**

```bash
docker compose down        # keeps database data
docker compose down -v     # also deletes the postgres_data volume
```

### Run only the API container

```bash
docker build -t docker-node-demo .
docker run -d --name api -p 3001:3000 docker-node-demo
curl http://localhost:3001/
docker rm -f api
```

### Run without Docker

```bash
npm ci
npm start                  # serves on http://localhost:3000
```

---

## API Reference

| Method | Path | Description | Response |
| --- | --- | --- | --- |
| `GET` | `/` | Service greeting | `{"message":"Hello from Docker!","status":"running"}` |
| `GET` | `/health` | Liveness probe used by Docker | `{"status":"healthy"}` |

---

## Configuration

| Variable | Used by | Value in Compose | Purpose |
| --- | --- | --- | --- |
| `POSTGRES_USER` | `api`, `db` | from `.env` | Database user |
| `POSTGRES_PASSWORD` | `api`, `db` | from `.env` | Database password |
| `POSTGRES_DB` | `api`, `db` | from `.env` | Database name |
| `NODE_ENV` | `api` | `production` | Runtime mode |
| `DB_HOST` / `DB_PORT` | `api` | `db` / `5432` | Database address |
| `REDIS_HOST` / `REDIS_PORT` | `api` | `redis` / `6379` | Cache address |
| `PORT` | `api` | unset (defaults to `3000`) | HTTP listen port |

The `.env` file is excluded from both Git and the Docker build context.

---

## Engineering Decisions

### Layer caching

```dockerfile
COPY --chown=node:node package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force
COPY --chown=node:node . .
```

Docker reuses a cached layer while its inputs are unchanged. Copying the manifests first means a source code edit does not trigger a dependency reinstall.

### `npm ci` instead of `npm install`

`npm ci` installs exactly what the lockfile records and fails if the lockfile and `package.json` disagree. Every build therefore resolves the same dependency tree.

### Non-root execution

`USER node` limits what a compromised process can do inside the container.

### Health-gated startup

A running container is not necessarily a ready one. Compose holds back the API until `pg_isready` and `redis-cli ping` succeed:

```yaml
depends_on:
  db:
    condition: service_healthy
  redis:
    condition: service_healthy
```

This governs startup order only. The application still needs its own retry logic if a dependency fails later.

### Binding to `0.0.0.0`

A server bound to `127.0.0.1` inside a container cannot be reached through a published port. Listening on `0.0.0.0` accepts traffic from the container's network interface.

### Named volumes

Containers are disposable and data should not be. `postgres_data` survives container removal and image rebuilds.

---

## Operations Handbook

### Lifecycle

```bash
docker compose up -d                  # start in the background
docker compose ps                     # status and health
docker compose restart api            # restart one service
docker compose up -d --build api      # rebuild and redeploy the API
docker compose config                 # print the resolved configuration (includes secrets)
```

### Logs

```bash
docker compose logs -f api            # follow API logs
docker compose logs --tail=100 db     # last 100 database lines
docker compose logs api | grep -i error
```

### Debugging inside containers

```bash
docker compose exec api sh            # open a shell
docker compose exec api id            # confirm the non-root user
docker compose exec api ps            # processes in the container
docker compose exec api getent hosts db
docker compose exec redis redis-cli ping
docker compose exec db sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
```

### Inspection and cleanup

```bash
docker stats                          # live CPU and memory usage
docker images                         # local images and sizes
docker volume ls                      # volumes
docker network ls                     # networks
docker system df                      # disk usage
docker image prune                    # remove dangling images
```

### Troubleshooting

| Symptom | Likely cause | Check |
| --- | --- | --- |
| Port is already allocated | Another process holds `3001` | `ss -ltnp` or change the host port |
| `db` is unhealthy | Missing or incomplete `.env` | `docker compose logs db` |
| New password has no effect | Volume was initialized with the old one | `docker compose down -v` (**destroys data**) |
| Code change not visible | Image was not rebuilt | `docker compose up -d --build` |

---

## Linux, SSH and Git Reference

General commands collected while studying, for use alongside this project.

### Processes and logs

```bash
ps aux | grep node                    # find a process
top                                   # live resource usage
kill -15 <pid>                        # request graceful termination (SIGTERM)
kill -9 <pid>                         # force termination (SIGKILL)
tail -f app.log                       # follow a log file
grep -rn "ERROR" ./logs               # recursive search with line numbers
```

### Environment variables and permissions

```bash
export PORT=4000                      # set for this shell and its children
printenv PORT                         # read
chmod 600 .env                        # owner read/write only
chmod +x deploy.sh                    # make executable
chown user:group file                 # change ownership
```

### SSH

```bash
ssh-keygen -t ed25519 -C "you@example.com"
ssh-copy-id user@server
ssh user@server
```

### Git workflow

```bash
git switch -c feature/name            # branch from the current commit
git add -p                            # stage in reviewable pieces
git commit -m "Describe the change"
git push -u origin feature/name       # then open a pull request
```

| | Merge | Rebase |
| --- | --- | --- |
| History | Preserves branch topology | Produces a linear sequence |
| Commits | Existing commits unchanged | Commits are rewritten |
| Best for | Integrating shared branches | Tidying local work before review |

**Rule of thumb:** do not rebase commits that others have already built on.

---

## Known Limitations

- The API does not yet read from or write to PostgreSQL or Redis.
- The server has no `SIGTERM` handler. As PID 1 in its container, Node.js can ignore the stop signal until Docker force-kills it.
- The image build is single-stage.
- There are no automated tests or CI pipeline.
- The Redis image tag is not pinned to a version.
- A failing health check marks a container unhealthy but does not by itself restart it.

---

## Roadmap

- [ ] Connect the API to PostgreSQL and Redis, with a readiness endpoint
- [ ] Handle `SIGTERM` for graceful shutdown
- [ ] Convert to a multi-stage build
- [ ] Add a GitHub Actions workflow to build, test and publish the image
- [ ] Put Nginx in front of the API as a reverse proxy
- [ ] Add structured JSON logging
- [ ] Expose metrics and add monitoring with Prometheus and Grafana
- [ ] Deploy to a Linux server over SSH

---

## Author

**Aryan Mishra** · [@aryan-494](https://github.com/aryan-494)
