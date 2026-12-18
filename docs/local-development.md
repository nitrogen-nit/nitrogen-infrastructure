# Nitrogen — Local Development Environment

| Metadata | Value |
|---|---|
| Project | Nitrogen |
| Work Item | NIT-157 / PLT-19 |
| Module | Microservices Platform |
| Milestone | M0B |
| Environment | Local Development |
| Test Level | Smoke Test |
| Last Updated | 2026-12-19 |
| Implementation Status | Implemented and locally verified |

## 1. Overview

The Nitrogen local development environment provides a reproducible Docker Compose-based infrastructure for developing, testing, and operating four Spring Boot microservices.

### Objectives

- Provide a consistent development environment.
- Reduce manual infrastructure configuration.
- Maintain isolated databases for individual microservices.
- Support persistent data across container recreation.
- Provide centralized metrics, logs, and distributed tracing.
- Automate startup, shutdown, and smoke testing.
- Support both containerized and host-based application development.

## 2. Architecture

The local environment is organized into three independent Docker Compose projects.

```mermaid
flowchart TB
    Client["Developer / Frontend"] --> Nginx

    subgraph Extras["Local Infrastructure"]
        Nginx["Nginx"]
        Redis["Redis"]
        RustFS["RustFS - S3 Storage"]
        Mailpit["Mailpit"]
    end

    subgraph Backend["Backend Platform"]
        Learner["Learner :8081"]
        Authoring["Authoring :8082"]
        Delivery["Delivery :8083"]
        Notification["Notification :8084"]

        PostgreSQL["PostgreSQL"]
        RabbitMQ["RabbitMQ"]
        Keycloak["Keycloak"]

        Learner --> PostgreSQL
        Authoring --> PostgreSQL
        Delivery --> PostgreSQL
        Notification --> PostgreSQL

        Learner <--> RabbitMQ
        Authoring <--> RabbitMQ
        Delivery <--> RabbitMQ
        Notification <--> RabbitMQ

        Keycloak --> PostgreSQL
    end

    Nginx --> Learner
    Nginx --> Authoring
    Nginx --> Delivery
    Nginx --> Notification

    subgraph Observability["Observability Platform"]
        Prometheus["Prometheus"]
        Alloy["Grafana Alloy"]
        Collector["OpenTelemetry Collector"]
        Loki["Loki"]
        Tempo["Tempo"]
        Grafana["Grafana"]

        Alloy --> Loki
        Collector --> Tempo

        Grafana --> Prometheus
        Grafana --> Loki
        Grafana --> Tempo
    end

    Prometheus -.-> Learner
    Prometheus -.-> Authoring
    Prometheus -.-> Delivery
    Prometheus -.-> Notification

    Backend -. "OTLP Traces" .-> Collector
    Backend -. "Container Logs" .-> Alloy

    Backend -. "Future application integration" .-> Redis
    Backend -. "Future application integration" .-> RustFS
    Notification -. "Future SMTP integration" .-> Mailpit
```

The diagram represents the intended platform topology. Redis, RustFS, Mailpit, and Keycloak application-level integrations are not implied to be completed by infrastructure availability alone.

## 3. Technology Stack

| Component | Responsibility |
|---|---|
| Spring Boot | Microservice application framework |
| PostgreSQL | Relational database |
| Flyway | Database schema migration |
| RabbitMQ | Asynchronous messaging |
| Redis | Caching and temporary data storage |
| RustFS | S3-compatible object storage |
| Keycloak | Identity and access management |
| Nginx | Reverse proxy and ingress |
| Mailpit | Local SMTP testing |
| Prometheus | Metrics collection |
| Grafana | Observability visualization |
| Loki | Centralized logging |
| Tempo | Distributed trace storage |
| OpenTelemetry Collector | Telemetry collection and forwarding |
| Grafana Alloy | Docker log collection |
| Docker Compose | Local container orchestration |

## 4. Repository Structure

### nitrogen-backend

```text
nitrogen-backend/
├── compose.local.yml
├── .env.local
├── .env.local.example
├── libs/
│   ├── nitrogen-platform/
│   └── nitrogen-test-support/
└── scripts/
    ├── local-up.sh
    ├── local-down.sh
    └── local-smoke.sh
```

### nitrogen-infrastructure

```text
nitrogen-infrastructure/
├── compose.yml
├── local-development.yml
├── .env.local
├── .env.local.example
├── .env.observability
├── .env.observability.example
├── .gitignore
├── observability/
│   ├── prometheus/
│   ├── grafana/
│   ├── loki/
│   ├── tempo/
│   ├── alloy/
│   └── otel-collector/
├── scripts/
│   ├── local-up.sh
│   ├── local-down.sh
│   ├── local-smoke.sh
│   └── observability-smoke.sh
└── docs/
    ├── local-development.md
    └── observability.md
```

This structure lists the primary files relevant to local infrastructure and is not an exhaustive repository tree.

## 5. Docker Compose Projects

| Project | Configuration | Components |
|---|---|---|
| nitrogen-local | Backend compose.local.yml | PostgreSQL, RabbitMQ, Keycloak, four microservices |
| nitrogen-extras | Infrastructure local-development.yml | Redis, RustFS, Mailpit, Nginx |
| nitrogen-observability | Infrastructure compose.yml | Prometheus, Grafana, Loki, Tempo, Collector, Alloy |

The backend project owns the shared application network. Infrastructure services requiring backend connectivity join this network as an external network.

All orchestration commands must use consistent Compose project names to avoid duplicate containers and unintended volume creation.

## 6. Prerequisites

Required software:

- Docker Desktop or Docker Engine
- Docker Compose v2
- Git
- Bash
- curl
- jq
- A JDK compatible with the backend Maven configuration

Recommended development machine:

| Resource | Recommendation |
|---|---|
| CPU | 4 or more cores |
| RAM | 16 GB or more |
| Available storage | 30 GB or more |
| Architecture | ARM64 or AMD64 |

These resource recommendations are estimates rather than measured minimum requirements.

RustFS ARM64 image availability has been verified on Apple Silicon.

Verify installed tools:

```bash
docker version
docker compose version
git --version
curl --version
jq --version
```

## 7. Environment Configuration

### 7.1 Backend

From nitrogen-backend:

```bash
cp -n .env.local.example .env.local
```

Configure the required PostgreSQL, RabbitMQ, Keycloak, and application environment variables according to the backend template.

For local distributed tracing:

```dotenv
NITROGEN_TRACING_ENABLED=true
NITROGEN_TRACING_SAMPLING_PROBABILITY=1.0
NITROGEN_DOCKER_OTLP_ENDPOINT=http://host.docker.internal:4318/v1/traces
```

Full trace sampling is intended for local development only.

### 7.2 Local Infrastructure

From nitrogen-infrastructure:

```bash
cp -n .env.local.example .env.local
```

Example configuration:

```dotenv
NITROGEN_REDIS_PORT=6379

NITROGEN_S3_ACCESS_KEY=nitrogen-local
NITROGEN_S3_SECRET_KEY=replace-with-generated-secret

NITROGEN_MAILPIT_HTTP_PORT=8025
NITROGEN_MAILPIT_SMTP_PORT=1025

NITROGEN_NGINX_PORT=8088
```

Generate a local secret:

```bash
openssl rand -hex 24
```

Replace the placeholder secret with the generated value.

### 7.3 Observability

```bash
cp -n .env.observability.example .env.observability
```

Configure the required ports, image versions, retention periods, and Grafana credentials.

Enable trace smoke verification:

```dotenv
NITROGEN_TRACE_SMOKE_ENABLED=true
```

### 7.4 Secret Management

Environment files containing actual credentials must not be committed.

Example environment files must contain placeholders or explicitly documented development-only defaults.

Recommended Git ignore rules:

```gitignore
.env
.env.*
!.env.local.example
!.env.observability.example
```

Verify:

```bash
git check-ignore -q .env.local
git ls-files .env.local .env.observability
```

The second command must not list secret-containing environment files.

## 8. First-Time Setup

### 8.1 Repository Layout

The default orchestration scripts expect the repositories to be located under the same parent directory.

```text
workspace/
├── nitrogen-backend/
└── nitrogen-infrastructure/
```

For a different directory layout, configure the backend path:

```bash
export NITROGEN_BACKEND_DIR="/path/to/nitrogen-backend"
```

Do not hardcode developer-specific absolute paths into shared scripts.

### 8.2 Validate Compose Configuration

From nitrogen-backend:

```bash
docker compose \
  --env-file .env.local \
  -f compose.local.yml \
  config --quiet
```

From nitrogen-infrastructure:

```bash
docker compose \
  --env-file .env.local \
  -f local-development.yml \
  config --quiet
```

Validate observability configuration:

```bash
docker compose \
  --env-file .env.observability \
  -f compose.yml \
  --profile observability \
  config --quiet
```

### 8.3 Build Backend Images

The infrastructure startup script uses `--no-build` to avoid unnecessary Java image rebuilds.

For a new environment, build the backend images first:

```bash
cd "$NITROGEN_BACKEND_DIR"

docker compose \
  --env-file .env.local \
  -f compose.local.yml \
  build learner authoring delivery notification
```

Repeat the build when application source code or dependencies change.

## 9. Start the Local Environment

From nitrogen-infrastructure:

```bash
./scripts/local-up.sh
```

Enable Keycloak and observability explicitly:

```bash
NITROGEN_WITH_KEYCLOAK=true \
NITROGEN_WITH_OBSERVABILITY=true \
NITROGEN_RUN_OBS_SMOKE=true \
./scripts/local-up.sh
```

### Startup Sequence

```mermaid
flowchart TD
    A["Validate configuration"] --> B["Start Observability"]
    B --> C["Start PostgreSQL and RabbitMQ"]
    C --> D["Wait for backend dependencies"]
    D --> E["Start four microservices"]
    E --> F["Start Keycloak when enabled"]
    F --> G["Start Redis, RustFS, Mailpit and Nginx"]
    G --> H["Execute local smoke tests"]
    H --> I["Execute optional observability smoke"]
    I --> J["Environment ready"]
```

The startup process must not report full-stack readiness before the required service endpoints are available.

Keycloak readiness should be verified through its OIDC discovery endpoint.

### Startup Options

| Variable | Purpose |
|---|---|
| NITROGEN_BACKEND_DIR | Override backend repository location |
| NITROGEN_WITH_KEYCLOAK | Enable Keycloak |
| NITROGEN_WITH_OBSERVABILITY | Enable observability |
| NITROGEN_RUN_SMOKE | Execute local smoke tests |
| NITROGEN_RUN_OBS_SMOKE | Execute observability smoke tests |

## 10. Stop the Local Environment

```bash
./scripts/local-down.sh
```

Keep observability running:

```bash
NITROGEN_STOP_OBSERVABILITY=false \
./scripts/local-down.sh
```

Shutdown order:

```mermaid
flowchart TD
    A["local-down.sh"] --> B["Stop local infrastructure"]
    B --> C["Stop backend services and dependencies"]
    C --> D["Stop observability"]
    D --> E["Preserve named volumes"]
```

The shutdown script must not use `docker compose down -v`.

Named volumes are retained during normal shutdown.

## 11. Local Service Endpoints

| Service | Endpoint |
|---|---|
| Learner | http://localhost:8081 |
| Authoring | http://localhost:8082 |
| Delivery | http://localhost:8083 |
| Notification | http://localhost:8084 |
| Nginx | http://localhost:8088 |
| PostgreSQL | localhost:5432 |
| RabbitMQ AMQP | localhost:5672 |
| RabbitMQ Management | http://localhost:15672 |
| Redis | localhost:6379 |
| RustFS S3 API | http://localhost:9000 |
| RustFS Console | http://localhost:9001 |
| Keycloak | http://localhost:8180 |
| Mailpit SMTP | localhost:1025 |
| Mailpit Web UI | http://localhost:8025 |
| Grafana | http://localhost:3000 |
| Prometheus | http://localhost:9090 |
| Loki | http://localhost:3100 |
| Tempo | http://localhost:3200 |
| OTLP gRPC | localhost:4317 |
| OTLP HTTP | http://localhost:4318 |
| Collector Health | http://localhost:13133 |
| Grafana Alloy | http://localhost:12345 |

These are the expected local ports. Actual host mappings are controlled by the Compose configuration and environment files.

## 12. Running a Microservice on the Host

Developers may run an individual Spring Boot microservice directly from IntelliJ IDEA or Maven while keeping infrastructure dependencies in Docker.

```mermaid
flowchart LR
    subgraph Host["Developer Host"]
        IDE["IntelliJ IDEA"]
        App["Spring Boot Learner"]
        IDE --> App
    end

    subgraph Docker["Docker Infrastructure"]
        DB["PostgreSQL"]
        MQ["RabbitMQ"]
        OTEL["OpenTelemetry Collector"]
    end

    App -->|"localhost:5432"| DB
    App -->|"localhost:5672"| MQ
    App -->|"localhost:4318"| OTEL
```

### Procedure

1. Start the local environment.
2. Stop the containerized instance of the service being developed.
3. Configure the Spring Boot local profile.
4. Configure dependency endpoints using published host ports.
5. Start the application from the IDE or Maven.
6. Verify application readiness.

For example, stop the containerized Learner:

```bash
cd "$NITROGEN_BACKEND_DIR"

docker compose \
  --env-file .env.local \
  -f compose.local.yml \
  stop learner
```

Example Spring Boot environment settings:

```dotenv
SPRING_PROFILES_ACTIVE=local
SERVER_PORT=8081

SPRING_DATASOURCE_URL=jdbc:postgresql://localhost:5432/learner_db
SPRING_DATASOURCE_USERNAME=learner_app

SPRING_RABBITMQ_HOST=localhost
SPRING_RABBITMQ_PORT=5672
```

Supply the database password, migration credentials, RabbitMQ credentials, and any additional required properties from the backend configuration.

Use the actual service module path and Maven configuration defined by the repository.

Verify:

```bash
curl -fsS \
  http://localhost:8081/actuator/health/readiness
```

Expected response:

```json
{"status":"UP"}
```

Host-based development considerations:

- Docker service DNS names are not directly available to host applications.
- Host-based applications must use published infrastructure ports.
- Nginx routes configured for Docker service names may require adjustment.
- Alloy Docker log collection does not automatically collect host application logs.
- Docker-specific smoke checks may need to be skipped for host-based services.

## 13. Database Isolation

Each microservice owns its database.

| Microservice | Database | Runtime Role |
|---|---|---|
| Learner | learner_db | learner_app |
| Authoring | authoring_db | authoring_app |
| Delivery | delivery_db | delivery_app |
| Notification | notification_db | notification_app |
| Keycloak | keycloak_db | Configured Keycloak role |

Database schema migrations are managed by Flyway.

Application runtime roles and migration ownership roles should remain separated.

Microservices must not directly modify another service's database.

## 14. Smoke Testing

### 14.1 Local Infrastructure

```bash
./scripts/local-smoke.sh
```

Verification includes:

- Redis PING/PONG
- RustFS HTTP health
- Mailpit readiness
- Nginx health and reverse proxy routing
- Readiness of four Spring Boot microservices

### 14.2 Backend Verification

From nitrogen-backend:

```bash
./scripts/local-smoke.sh
```

This complements infrastructure smoke testing with backend-specific dependency and database verification.

### 14.3 Observability

From nitrogen-infrastructure:

```bash
./scripts/observability-smoke.sh
```

Expected summary:

```text
SERVICE              STATUS
-------------------- ------
learner              PASS
authoring            PASS
delivery             PASS
notification         PASS

[PASS] Metrics, logs and traces verified for all four services
[PASS] Nitrogen observability smoke test completed
```

### 14.4 Keycloak

Verify OIDC discovery:

```bash
curl -fsS \
  http://localhost:8180/realms/nitrogen/.well-known/openid-configuration \
  | jq -r '.issuer'
```

Expected:

```text
http://localhost:8180/realms/nitrogen
```

OIDC discovery confirms realm availability. It does not replace authentication, token issuance, authorization, or security integration tests.

## 15. Observability Architecture

```mermaid
flowchart LR
    Services["Spring Boot Microservices"]

    Services -->|"Actuator Metrics"| Prometheus
    Services -->|"Docker Logs"| Alloy
    Services -->|"OTLP Traces"| Collector

    Alloy --> Loki
    Collector --> Tempo

    Prometheus --> Grafana
    Loki --> Grafana
    Tempo --> Grafana
```

### Metrics

Prometheus scrapes all four microservices under the `nitrogen-microservices` job.

Example PromQL:

```promql
up{job="nitrogen-microservices"}
```

Expected healthy target count:

```promql
count(up{job="nitrogen-microservices"} == 1)
```

Expected value: `4`.

### Logs

Docker container logs are collected by Grafana Alloy and forwarded to Loki.

Example LogQL:

```logql
{job="docker",compose_project="nitrogen-local",service=~"learner|authoring|delivery|notification"}
```

### Distributed Tracing

Spring Boot exports traces through OpenTelemetry Collector to Tempo.

Example TraceQL:

```traceql
{ resource.service.name = "learner" }
```

### Log and Trace Correlation

HTTP requests include a Correlation ID. Application logs include Trace ID and Span ID when a tracing context is available.

Example:

```text
[cid:correlation-id] [trace:trace-id] [span:span-id]
```

Trace verification uses the actual Trace ID extracted from application logs.

```bash
curl -fsS \
  "http://localhost:3200/api/v2/traces/${TRACE_ID}" \
  | jq '{
      spans: (
        [
          (.trace.resourceSpans // .resourceSpans // [])[]
          | .scopeSpans[]?
          | .spans[]?
        ] | length
      )
    }'
```

A successful correlation test requires the same Trace ID to resolve to a trace containing at least one span.

Cross-service trace propagation is not covered by the current smoke test.

## 16. Data Persistence

Persistent services use Docker named volumes where configured.

Normal container recreation must not remove persistent data.

### Redis Persistence Test

Write test data while Redis is running:

```bash
docker compose \
  --env-file .env.local \
  -f local-development.yml \
  exec -T redis redis-cli SET nitrogen:persistence persisted
```

Stop and restart:

```bash
./scripts/local-down.sh
./scripts/local-up.sh
```

Read the stored value:

```bash
docker compose \
  --env-file .env.local \
  -f local-development.yml \
  exec -T redis redis-cli GET nitrogen:persistence
```

Expected:

```text
persisted
```

Remove the test key when verification is complete:

```bash
docker compose \
  --env-file .env.local \
  -f local-development.yml \
  exec -T redis redis-cli DEL nitrogen:persistence
```

### RustFS Persistence Test

1. Open the RustFS Console.
2. Create the `nitrogen-dev` bucket.
3. Upload a test object.
4. Stop and restart the environment.
5. Verify the bucket and object remain available.
6. Download the object to confirm accessibility.

### PostgreSQL Persistence Test

1. Identify or create a test record in a development database.
2. Stop and restart the environment.
3. Query the same record.
4. Verify the record remains unchanged.
5. Verify Flyway migration history remains consistent.

Flyway history alone is not sufficient evidence of application data persistence.

## 17. Negative Configuration Test

Required environment variables must produce clear configuration errors when missing.

Run from nitrogen-infrastructure:

```bash
(
  set -e

  tmp_env="$(mktemp)"
  tmp_output="$(mktemp)"

  trap 'rm -f "$tmp_env" "$tmp_output"' EXIT

  grep -v '^NITROGEN_S3_SECRET_KEY=' \
    .env.local > "$tmp_env"

  docker compose \
    --env-file .env.local \
    -f local-development.yml \
    config --quiet

  if env -u NITROGEN_S3_SECRET_KEY \
    docker compose \
      --env-file "$tmp_env" \
      -f local-development.yml \
      config --quiet > "$tmp_output" 2>&1; then

    echo "[FAIL] Missing S3 secret was accepted"
    exit 1

  elif grep -Eq \
    'required variable NITROGEN_S3_SECRET_KEY is missing' \
    "$tmp_output"; then

    echo "[PASS] Missing S3 secret correctly rejected"

  else

    echo "[FAIL] Compose failed for an unrelated reason"
    cat "$tmp_output"
    exit 1

  fi
)
```

This test does not modify the actual environment file or start containers.

Expected:

```text
[PASS] Missing S3 secret correctly rejected
```

## 18. Architecture Decisions

### ADR-LOCAL-001 — RustFS Replaces MinIO

**Status:** Implemented locally; acceptance of scope change required.

**Context:** The originally selected MinIO Community container image could not be retrieved from the configured public registry.

**Decision:** Use RustFS as the local S3-compatible object storage implementation.

**Benefits:**

- ARM64 and AMD64 image availability.
- S3-compatible API.
- Persistent object storage.
- Web-based management console.
- Docker Compose integration.

**Trade-offs:**

- RustFS is a different implementation from MinIO.
- S3 API compatibility must be validated against application requirements.
- MinIO-specific administration APIs and features are not assumed to be compatible.

Future application integration should prefer standard S3 APIs to reduce storage vendor coupling.

### ADR-LOCAL-002 — Independent Compose Projects

**Status:** Implemented locally; acceptance of scope change required.

**Decision:** Organize the local environment into backend, additional infrastructure, and observability Compose projects.

**Benefits:**

- Independent component lifecycle.
- Reuse of existing backend and observability configurations.
- Reduced configuration duplication.
- Easier troubleshooting.

**Trade-offs:**

- Startup and shutdown ordering must be coordinated.
- Shared Docker network availability must be managed.
- Compose project names must remain consistent.

The current implementation groups components into existing Compose files rather than providing one Compose file per infrastructure component.

### ADR-LOCAL-003 — Reuse Backend Images

**Status:** Implemented.

The infrastructure startup script uses `--no-build` to avoid rebuilding all Spring Boot services during every startup.

Backend images must be built explicitly for a new environment or when application source code changes.

## 19. Troubleshooting

| Problem | Possible Cause | Resolution |
|---|---|---|
| Missing backend .env.local | Incorrect repository path | Set NITROGEN_BACKEND_DIR |
| Missing local-development.yml | Incorrect working directory | Run from nitrogen-infrastructure |
| Missing S3 secret | Required variable not configured | Configure NITROGEN_S3_SECRET_KEY |
| MinIO image returns 401 | Registry access unavailable | Use the documented RustFS implementation |
| Redis service is not running | Stack has been stopped | Run local-up.sh before redis-cli |
| Keycloak empty HTTP response | Startup incomplete or runtime failure | Wait for OIDC discovery and inspect logs |
| Loki or Tempo returns 503 | Service initialization incomplete | Retry readiness and inspect logs |
| Prometheus target DOWN | Backend unavailable or incorrect scrape endpoint | Verify service health and scrape configuration |
| Trace ID is none | Missing tracing context or incorrect filter ordering | Verify tracing configuration and correlation filter |
| Backend image missing | Images have not been built | Build backend images explicitly |
| External network missing | Backend Compose project not started | Start backend dependencies first |
| Port already allocated | Conflicting local process or container | Inspect port mappings and existing listeners |

Useful commands:

```bash
docker ps -a
docker network ls
docker volume ls
docker stats --no-stream
```

Inspect local infrastructure logs:

```bash
docker compose \
  --env-file .env.local \
  -f local-development.yml \
  logs --tail=100
```

Do not remove persistent volumes as a general troubleshooting step.

## 20. Verification Report

### NIT-157 Smoke Test Results

| Verification | Result |
|---|---|
| PostgreSQL availability | PASS |
| RabbitMQ availability | PASS |
| Learner readiness | PASS |
| Authoring readiness | PASS |
| Delivery readiness | PASS |
| Notification readiness | PASS |
| Redis availability | PASS |
| RustFS availability | PASS |
| RustFS object upload and retrieval | PASS |
| Mailpit readiness | PASS |
| Nginx health and routing | PASS |
| Prometheus targets | PASS — 4/4 |
| Loki log collection | PASS — 4/4 |
| Tempo trace correlation | PASS — 4/4 |
| Keycloak OIDC discovery | PASS |
| Local startup script | PASS |
| Local shutdown script | PASS |
| Local smoke test | PASS |
| Persistence after shutdown and restart | PASS |
| Missing required S3 secret | PASS |

Results are based on developer-reported local verification.

### Test Environment

| Property | Value |
|---|---|
| Operating System | macOS |
| Architecture | Apple Silicon ARM64 |
| Container Runtime | Docker Desktop |
| Environment | Local Development |
| Verification Date | 2026-12-18 to 2026-12-19 |

### Revision

```text
Infrastructure revision: TO_BE_RECORDED
Backend revision:        TO_BE_RECORDED
```

Record the actual revisions after committing the verified changes.

## 21. Known Limitations and Remaining Scope

- Clean-machine bootstrap has not been independently verified.
- Host-based application development is documented but has not been separately verified.
- Keycloak OIDC discovery is verified; authentication and authorization flows require separate tests.
- Automatic Keycloak readiness must be confirmed after updating the startup script.
- Cross-service distributed trace propagation is outside the current smoke test.
- Redis caching, S3 application integration, and SMTP business workflows require separate implementation tasks.
- RustFS replacement and the grouped Compose structure require acceptance as deviations from the original ticket.
- Production deployment, high availability, backup automation, and disaster recovery are outside this local development scope.

## 22. Definition of Done

The local infrastructure implementation is considered complete when:

- All four microservices and required infrastructure can be started.
- Startup, shutdown, and smoke scripts operate successfully.
- Persistent data survives container recreation.
- Required configuration errors are clearly reported.
- Environment templates and development documentation are available.
- Verified revisions and smoke test evidence are recorded.
- Any deviations from the original requirements are explicitly accepted.

## 23. References

- Jira NIT-157: https://nitrogenv2.atlassian.net/browse/NIT-157
- Backend repository: https://github.com/nitrogen-nit/nitrogen-backend
- Infrastructure repository: https://github.com/nitrogen-nit/nitrogen-infrastructure
- Docker Compose: https://docs.docker.com/compose/
- Spring Boot: https://docs.spring.io/spring-boot/
- RustFS: https://docs.rustfs.com/
- Keycloak: https://www.keycloak.org/documentation
- OpenTelemetry: https://opentelemetry.io/docs/
- Grafana: https://grafana.com/docs/