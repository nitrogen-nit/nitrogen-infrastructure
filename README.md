# Nitrogen Infrastructure

**Infrastructure as Code, container orchestration, GitOps, and observability for the Nitrogen platform.**

[Backend Repository](https://github.com/nitrogen-nit/nitrogen-backend) · [Infrastructure Repository](https://github.com/nitrogen-nit/nitrogen-infrastructure) · [Local Development Guide](docs/local-development.md) · [Observability Guide](docs/observability.md)

---

## Overview

Nitrogen Infrastructure is the central repository for managing the deployment and operational infrastructure of the **Nitrogen microservices platform**.

It provides infrastructure configuration for local development, Kubernetes-based environments, GitOps delivery, and application observability.

The repository is designed to support the evolution of Nitrogen from a locally developed microservices application toward a cloud-native, production-oriented platform.

### Goals

- **Reproducible environments:** Consistent infrastructure across development environments.
- **Infrastructure separation:** Keep infrastructure configuration independent of application business logic.
- **Automated operations:** Standardize startup, shutdown, validation, and deployment workflows.
- **GitOps:** Manage Kubernetes desired state through version-controlled manifests.
- **Observability:** Centralize metrics, logs, and distributed traces.
- **Security:** Separate application configuration from secrets and sensitive credentials.
- **Maintainability:** Organize infrastructure into independent, documented components.

## Architecture

Nitrogen consists of four Spring Boot microservices supported by shared infrastructure services.

```mermaid
flowchart TB
    Client["Client / Frontend"]

    subgraph Ingress["Ingress Layer"]
        Proxy["Nginx / Kubernetes Ingress"]
    end

    subgraph Services["Nitrogen Microservices"]
        Learner["Learner Service"]
        Authoring["Authoring Service"]
        Delivery["Delivery Service"]
        Notification["Notification Service"]
    end

    subgraph Infrastructure["Platform Infrastructure"]
        PostgreSQL[("PostgreSQL")]
        RabbitMQ["RabbitMQ"]
        Redis["Redis"]
        Storage["RustFS / S3 Storage"]
        Keycloak["Keycloak"]
        Mailpit["Mailpit"]
    end

    subgraph Monitoring["Observability"]
        Prometheus["Prometheus"]
        Loki["Loki"]
        Tempo["Tempo"]
        Grafana["Grafana"]
        Collector["OpenTelemetry Collector"]
        Alloy["Grafana Alloy"]
    end

    Client --> Proxy
    Proxy --> Services

    Services --> PostgreSQL
    Services --> RabbitMQ
    Services -.-> Redis
    Services -.-> Storage
    Services -.-> Keycloak
    Notification -.-> Mailpit

    Prometheus -. "Metrics" .-> Services
    Services -. "Traces" .-> Collector
    Collector --> Tempo
    Services -. "Container logs" .-> Alloy
    Alloy --> Loki

    Grafana --> Prometheus
    Grafana --> Loki
    Grafana --> Tempo
```

Solid connections represent established infrastructure paths. Dashed application integration paths may require additional implementation and validation.

## Technology Stack

| Category | Technologies | Purpose |
|---|---|---|
| Application | Spring Boot | Backend microservices |
| Containerization | Docker, Docker Compose | Local application and infrastructure orchestration |
| Orchestration | Kubernetes, Kustomize | Container workloads and environment configuration |
| GitOps | Argo CD | Declarative Kubernetes deployment |
| Networking | Nginx, Kubernetes Ingress | Reverse proxy and application routing |
| Database | PostgreSQL, Flyway | Persistent relational data and schema migrations |
| Messaging | RabbitMQ | Asynchronous communication |
| Caching | Redis | Cache and temporary data infrastructure |
| Object Storage | RustFS | Local S3-compatible storage |
| Authentication | Keycloak | Identity and access management |
| Email Testing | Mailpit | Local SMTP testing |
| Metrics | Prometheus | Metrics collection |
| Visualization | Grafana | Metrics, logs, and trace exploration |
| Logging | Loki, Grafana Alloy | Centralized container logging |
| Tracing | OpenTelemetry Collector, Tempo | Distributed tracing |
| Automation | GitHub Actions | Deployment workflows |
| Certificate Management | cert-manager | Kubernetes TLS certificate automation |

## Repository Structure

```text
nitrogen-infrastructure/
│
├── .github/
│   └── workflows/
│       ├── deploy-development.yml
│       └── deploy-production.yml
│
├── kubernetes/
│   ├── argocd/                # Argo CD applications
│   ├── bootstrap/             # Environment bootstrap helpers
│   ├── environments/
│   │   └── dev/
│   │       ├── backend/       # Four backend workloads
│   │       └── infrastructure/
│   ├── infrastructure/
│   │   ├── cert-manager/
│   │   ├── postgres/
│   │   ├── rabbitmq/
│   │   └── storage/
│   └── lab/
│       └── whoami/           # Ingress / HTTPS experiments
│
├── nginx/
│   └── nginx.conf
│
├── observability/
│   ├── prometheus/
│   ├── grafana/
│   ├── loki/
│   ├── tempo/
│   ├── alloy/
│   └── otel-collector/
│
├── scripts/
│   ├── local-up.sh
│   ├── local-down.sh
│   ├── local-smoke.sh
│   └── observability-smoke.sh
│
├── docs/
│   ├── local-development.md
│   ├── observability.md
│   ├── environment-and-secrets.md
│   └── backend-artifact-contract.md
│
├── compose.yml
├── local-development.yml
├── .env.local.example
├── .env.observability.example
└── README.md
```

The structure highlights primary infrastructure resources. Some files belong to different implementation branches until they are merged into the target branch.

---

## Quick Start — Local Development

The local environment uses Docker Compose to run the Nitrogen microservices alongside their supporting infrastructure.

### Prerequisites

Install:

- Docker Desktop or Docker Engine with Docker Compose v2
- Git
- Bash
- curl
- jq

A development machine with approximately 16 GB of RAM is recommended for running the full stack.

### 1. Clone repositories

```bash
git clone https://github.com/nitrogen-nit/nitrogen-backend.git
git clone https://github.com/nitrogen-nit/nitrogen-infrastructure.git
```

Recommended directory layout:

```text
workspace/
├── nitrogen-backend/
└── nitrogen-infrastructure/
```

### 2. Configure environment variables

```bash
cd nitrogen-backend
cp .env.local.example .env.local

cd ../nitrogen-infrastructure
cp .env.local.example .env.local
cp .env.observability.example .env.observability
```

Update the generated environment files with the required configuration.

Do not commit real credentials or environment secrets.

### 3. Configure backend directory

If the repositories are not in the expected default layout:

```bash
export NITROGEN_BACKEND_DIR="/absolute/path/to/nitrogen-backend"
```

### 4. Build backend images

The infrastructure startup script expects backend images to be available.

```bash
cd "$NITROGEN_BACKEND_DIR"

docker compose \
  --env-file .env.local \
  -f compose.local.yml \
  build learner authoring delivery notification
```

### 5. Start the environment

From `nitrogen-infrastructure`:

```bash
./scripts/local-up.sh
```

To explicitly include Keycloak and observability:

```bash
NITROGEN_WITH_KEYCLOAK=true \
NITROGEN_WITH_OBSERVABILITY=true \
./scripts/local-up.sh
```

### 6. Verify the environment

```bash
./scripts/local-smoke.sh
./scripts/observability-smoke.sh
```

The local smoke test validates infrastructure readiness, all four backend services, and reverse proxy routing.

The observability smoke test validates metrics, logs, and traces for all four services.

### 7. Stop the environment

```bash
./scripts/local-down.sh
```

Normal shutdown preserves configured persistent Docker volumes.

For full environment setup, lifecycle behavior, troubleshooting, and persistence tests, see [Local Development Guide](docs/local-development.md).

## Local Service Endpoints

The following ports reflect the standard local development configuration.

| Service | Address |
|---|---|
| Learner API | http://localhost:8081 |
| Authoring API | http://localhost:8082 |
| Delivery API | http://localhost:8083 |
| Notification API | http://localhost:8084 |
| Nginx | http://localhost:8088 |
| PostgreSQL | localhost:5432 |
| RabbitMQ Management | http://localhost:15672 |
| Redis | localhost:6379 |
| RustFS S3 API | http://localhost:9000 |
| RustFS Console | http://localhost:9001 |
| Keycloak | http://localhost:8180 |
| Mailpit | http://localhost:8025 |
| Grafana | http://localhost:3000 |
| Prometheus | http://localhost:9090 |
| Loki | http://localhost:3100 |
| Tempo | http://localhost:3200 |
| OpenTelemetry HTTP | http://localhost:4318 |

Host port mappings may be overridden by environment configuration.

---

## Kubernetes & GitOps

The repository includes Kubernetes resources for deploying and managing Nitrogen infrastructure and backend workloads.

### Kubernetes Structure

- `kubernetes/environments/dev/backend/` — Learner, Authoring, Delivery, Notification, and ingress configuration.
- `kubernetes/environments/dev/infrastructure/` — Shared development infrastructure composition.
- `kubernetes/infrastructure/postgres/` — PostgreSQL deployment and bootstrap resources.
- `kubernetes/infrastructure/rabbitmq/` — RabbitMQ resources.
- `kubernetes/infrastructure/storage/` — Storage configuration.
- `kubernetes/infrastructure/cert-manager/` — Certificate management resources.
- `kubernetes/argocd/` — Argo CD application definitions.
- `kubernetes/lab/whoami/` — Kubernetes ingress and HTTPS experiments.

### GitOps Model

```mermaid
flowchart LR
    Developer["Developer"] --> Git["GitHub Repository"]
    Git --> Argo["Argo CD"]
    Argo --> Cluster["Kubernetes Cluster"]
    Cluster --> Workloads["Nitrogen Workloads"]
    Workloads --> Health["Readiness / Health"]
```

Argo CD uses Git-managed Kubernetes manifests to reconcile cluster resources with the declared desired state.

### Validate Kubernetes manifests

Before applying resources, inspect the rendered Kustomize output:

```bash
kubectl kustomize kubernetes/environments/dev/backend
kubectl kustomize kubernetes/environments/dev/infrastructure
```

These commands render resources locally; they do not deploy them.

Cluster bootstrap, secrets, storage classes, image pull credentials, and Argo CD configuration must be prepared for the target environment before deployment.

**Important:** Local Docker Compose validation does not guarantee that the Kubernetes deployment is functional. Kubernetes workloads require independent deployment and operational verification.

## Deployment Automation

The repository contains two GitHub Actions deployment workflows:

| Workflow | Purpose |
|---|---|
| `deploy-development.yml` | Development deployment using AWS credentials and Systems Manager |
| `deploy-production.yml` | Production deployment workflow |

The deployment workflows use immutable container image references and depend on configured GitHub Environments and deployment targets.

The GitHub Actions deployment workflows and Kubernetes GitOps manifests represent separate deployment mechanisms and should not be assumed to form one end-to-end pipeline without additional integration.

### Image and Deployment Contract

Backend container artifacts are published through GitHub Container Registry.

Deployments should reference immutable image digests rather than floating tags.

The deployment contract defines the expected execution sequence:

1. Pre-deployment validation
2. Database migration
3. Application deployment
4. Readiness verification
5. Smoke testing

See [Backend Artifact Contract](docs/backend-artifact-contract.md) and [Environment and Secrets](docs/environment-and-secrets.md).

---

## Observability

Nitrogen uses a unified observability stack to monitor microservice behavior.

```mermaid
flowchart LR
    App["Spring Boot Services"]

    App -->|"Metrics"| Prometheus["Prometheus"]
    App -->|"Logs"| Alloy["Grafana Alloy"]
    App -->|"Traces"| OTel["OpenTelemetry Collector"]

    Alloy --> Loki["Loki"]
    OTel --> Tempo["Tempo"]

    Prometheus --> Grafana["Grafana"]
    Loki --> Grafana
    Tempo --> Grafana
```

### Metrics

Prometheus collects Spring Boot Actuator metrics, including service availability and application metrics.

### Logs

Grafana Alloy collects configured Docker container logs and forwards them to Loki.

### Traces

Spring Boot services export tracing data to OpenTelemetry Collector, which forwards the data to Tempo.

### Correlation

Application logs can include Correlation ID, Trace ID, and Span ID to assist investigation across logs and traces.

### Verification

```bash
./scripts/observability-smoke.sh
```

The smoke test checks four Nitrogen services:

- `learner`
- `authoring`
- `delivery`
- `notification`

See [Observability Guide](docs/observability.md) for service configuration and verification details.

## Environment Management & Security

Infrastructure environments must separate non-sensitive configuration from credentials.

### General Principles

- Do not commit `.env.local` or real credentials.
- Keep `.env.*.example` files safe to publish.
- Use GitHub Environments for workflow-level settings.
- Store deployment credentials in the designated secret management system.
- Apply least-privilege access to deployment identities.
- Use immutable container image references.
- Review infrastructure changes before merging.
- Avoid exposing management interfaces publicly without access controls.

Additional guidance is available in [Environment and Secrets](docs/environment-and-secrets.md).

## Development Workflow

A recommended infrastructure contribution workflow is:

```text
Create feature branch
       |
       v
Update infrastructure configuration
       |
       v
Validate syntax and rendered configuration
       |
       v
Run relevant local smoke tests
       |
       v
Review changes and secrets
       |
       v
Commit and push
       |
       v
Pull Request and review
       |
       v
Merge into target branch
```

Useful validation commands:

```bash
# Validate local Compose configuration
docker compose \
  --env-file .env.local \
  -f local-development.yml \
  config --quiet

# Validate orchestration scripts
bash -n scripts/local-up.sh
bash -n scripts/local-down.sh
bash -n scripts/local-smoke.sh
bash -n scripts/observability-smoke.sh

# Check whitespace and patch consistency
git diff --check
git diff --cached --check

# Check Git status
git status --short
```

## Documentation

| Document | Description |
|---|---|
| [Local Development](docs/local-development.md) | Docker Compose, environment setup, service lifecycle, smoke tests, and persistence |
| [Observability](docs/observability.md) | Prometheus, Grafana, Loki, Tempo, OpenTelemetry, and verification |
| [Environment and Secrets](docs/environment-and-secrets.md) | Environment variables, deployment configuration, and secret management |
| [Backend Artifact Contract](docs/backend-artifact-contract.md) | Container image references and deployment script contract |

## Current Scope

The repository includes infrastructure for local microservices development and manifests/workflows supporting Kubernetes and remote deployment experiments.

Verified local capabilities include:

- Four Spring Boot microservices
- Supporting local infrastructure services
- Automated startup and shutdown
- Local infrastructure smoke testing
- Metrics, logs, and traces across four services
- Persistent data across normal restart
- Required S3 secret validation

Kubernetes availability, production readiness, application-level S3/Redis/SMTP integration, and end-to-end authentication flows must be assessed separately.

## Related Projects

- **[Nitrogen Backend](https://github.com/nitrogen-nit/nitrogen-backend)** — Spring Boot microservices, domain logic, and application APIs.
- **[Nitrogen Infrastructure](https://github.com/nitrogen-nit/nitrogen-infrastructure)** — Local infrastructure, GitOps manifests, deployment configuration, and observability.

---

**Nitrogen Infrastructure** — Building a reproducible, observable, and maintainable foundation for cloud-native microservices.
