
#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

BACKEND_DIR="${NITROGEN_BACKEND_DIR:-${ROOT_DIR}/../nitrogen-backend}"

EXTRAS_ENV="${ROOT_DIR}/.env.local"
EXTRAS_COMPOSE="${ROOT_DIR}/local-development.yml"

BACKEND_ENV="${BACKEND_DIR}/.env.local"
BACKEND_COMPOSE="${BACKEND_DIR}/compose.local.yml"

OBS_ENV="${ROOT_DIR}/.env.observability"
OBS_COMPOSE="${ROOT_DIR}/compose.yml"

WITH_OBSERVABILITY="${NITROGEN_WITH_OBSERVABILITY:-true}"
WITH_KEYCLOAK="${NITROGEN_WITH_KEYCLOAK:-true}"
RUN_SMOKE="${NITROGEN_RUN_SMOKE:-true}"
RUN_OBS_SMOKE="${NITROGEN_RUN_OBS_SMOKE:-false}"

DOCKER_BIN="${DOCKER_BIN:-docker}"

log() {
  printf '[INFO] %s\n' "$*"
}

pass() {
  printf '[PASS] %s\n' "$*"
}

fail() {
  printf '[FAIL] %s\n' "$*" >&2
  exit 1
}

section() {
  printf '\n============================================================\n'
  printf '%s\n' "$*"
  printf '============================================================\n'
}

require_file() {
  [[ -f "$1" ]] || fail "Missing file: $1"
}

# ------------------------------------------------------------
# Docker Compose wrappers
# ------------------------------------------------------------

backend_compose() {
  "${DOCKER_BIN}" compose \
    --project-name nitrogen-local \
    --project-directory "${BACKEND_DIR}" \
    --env-file "${BACKEND_ENV}" \
    -f "${BACKEND_COMPOSE}" \
    "$@"
}

extras_compose() {
  "${DOCKER_BIN}" compose \
    --project-name nitrogen-extras \
    --project-directory "${ROOT_DIR}" \
    --env-file "${EXTRAS_ENV}" \
    -f "${EXTRAS_COMPOSE}" \
    "$@"
}

observability_compose() {
  "${DOCKER_BIN}" compose \
    --project-name nitrogen-observability \
    --project-directory "${ROOT_DIR}" \
    --env-file "${OBS_ENV}" \
    -f "${OBS_COMPOSE}" \
    --profile observability \
    "$@"
}

# ------------------------------------------------------------
# Validation
# ------------------------------------------------------------

section "Nitrogen Local Environment"

command -v "${DOCKER_BIN}" >/dev/null 2>&1 \
  || fail "Docker CLI not found"

"${DOCKER_BIN}" compose version >/dev/null \
  || fail "Docker Compose is unavailable"

"${DOCKER_BIN}" info >/dev/null 2>&1 \
  || fail "Docker daemon is unavailable"

require_file "${EXTRAS_ENV}"
require_file "${EXTRAS_COMPOSE}"
require_file "${BACKEND_ENV}"
require_file "${BACKEND_COMPOSE}"

if [[ "${WITH_OBSERVABILITY}" == "true" ]]; then
  require_file "${OBS_ENV}"
  require_file "${OBS_COMPOSE}"
fi

log "Backend directory: ${BACKEND_DIR}"
log "Observability enabled: ${WITH_OBSERVABILITY}"
log "Keycloak enabled: ${WITH_KEYCLOAK}"

backend_compose config --quiet
extras_compose config --quiet

if [[ "${WITH_OBSERVABILITY}" == "true" ]]; then
  observability_compose config --quiet
fi

pass "Docker Compose configuration validation"

# ------------------------------------------------------------
# 1. Observability
# ------------------------------------------------------------

if [[ "${WITH_OBSERVABILITY}" == "true" ]]; then
  section "Starting Observability"

  observability_compose up -d --no-build

  pass "Observability containers started"
fi

# ------------------------------------------------------------
# 2. PostgreSQL + RabbitMQ
# ------------------------------------------------------------

section "Starting PostgreSQL and RabbitMQ"

backend_compose up -d --no-build --wait \
  --wait-timeout 180 \
  postgres rabbitmq

pass "PostgreSQL and RabbitMQ ready"

# ------------------------------------------------------------
# 3. Spring Boot Microservices
# ------------------------------------------------------------

section "Starting Spring Boot Microservices"

backend_compose up -d --no-build --wait \
  --wait-timeout 360 \
  learner authoring delivery notification

pass "Four microservices ready"

# ------------------------------------------------------------
# 4. Optional Keycloak
# ------------------------------------------------------------

if [[ "${WITH_KEYCLOAK}" == "true" ]]; then
  section "Starting Keycloak"

  backend_compose up -d --no-build keycloak

  keycloak_ready() {
    local issuer

    issuer="$(curl -fsS \
      --connect-timeout 5 \
      --max-time 10 \
      http://localhost:8180/realms/nitrogen/.well-known/openid-configuration \
      2>/dev/null | jq -r '.issuer // empty')" || return 1

    [[ "${issuer}" == "http://localhost:8180/realms/nitrogen" ]]
  }

  deadline=$((SECONDS + 240))

  until keycloak_ready; do
    if (( SECONDS >= deadline )); then
      backend_compose logs --tail=100 keycloak >&2
      fail "Keycloak readiness timed out"
    fi
    sleep 3
  done

  pass "Keycloak OIDC discovery ready"
fi

# ------------------------------------------------------------
# 5. Local Infrastructure
# ------------------------------------------------------------

section "Starting Redis, RustFS, Mailpit and Nginx"

extras_compose up -d --no-build --wait \
  --wait-timeout 180

pass "Local infrastructure containers started"

# ------------------------------------------------------------
# 6. Smoke tests
# ------------------------------------------------------------

if [[ "${RUN_SMOKE}" == "true" ]]; then
  section "Running Local Smoke Test"

  "${ROOT_DIR}/scripts/local-smoke.sh"

  pass "Local infrastructure smoke test"
fi

if [[ "${RUN_OBS_SMOKE}" == "true" ]]; then
  [[ "${WITH_OBSERVABILITY}" == "true" ]] \
    || fail "Observability smoke requested but stack disabled"

  section "Running Observability Smoke Test"

  "${ROOT_DIR}/scripts/observability-smoke.sh"

  pass "Observability smoke test"
fi

section "Nitrogen Environment Ready"

pass "Nitrogen local environment started successfully"

printf '\nLocal URLs:\n'
printf '  Nginx:       http://localhost:8088\n'
printf '  RustFS:      http://localhost:9001\n'
printf '  Mailpit:     http://localhost:8025\n'
printf '  Grafana:     http://localhost:3000\n'
printf '  Keycloak:    http://localhost:8180 (if enabled)\n'
