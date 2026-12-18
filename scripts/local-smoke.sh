
#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="${ENV_FILE:-${ROOT_DIR}/.env.local}"
COMPOSE_FILE="${ROOT_DIR}/local-development.yml"

DOCKER_BIN="${DOCKER_BIN:-docker}"
TIMEOUT_SECONDS="${NITROGEN_SMOKE_TIMEOUT:-90}"

# Optional: run full metrics/logs/traces verification
RUN_OBSERVABILITY="${NITROGEN_RUN_OBSERVABILITY_SMOKE:-false}"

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
  printf '\n========== %s ==========\n' "$*"
}

if [[ "${ENV_FILE}" != /* ]]; then
  ENV_FILE="${ROOT_DIR}/${ENV_FILE}"
fi

[[ -f "${ENV_FILE}" ]] || fail "Missing ${ENV_FILE}"
[[ -f "${COMPOSE_FILE}" ]] || fail "Missing local-development.yml"

for tool in curl jq; do
  command -v "${tool}" >/dev/null 2>&1 \
    || fail "Missing dependency: ${tool}"
done

command -v "${DOCKER_BIN}" >/dev/null 2>&1 \
  || fail "Docker CLI not found"

"${DOCKER_BIN}" info >/dev/null 2>&1 \
  || fail "Docker daemon unavailable"

compose() {
  "${DOCKER_BIN}" compose \
    --env-file "${ENV_FILE}" \
    -f "${COMPOSE_FILE}" \
    "$@"
}

# Read host port values from Compose environment.
# Do not source .env.local as shell code.
compose config --quiet \
  || fail "Invalid Docker Compose configuration"

get_port() {
  local key="$1"
  local fallback="$2"
  local value

  value="$(compose config --environment \
    | sed -n "s/^${key}=//p" | tail -n 1)"

  printf '%s\n' "${value:-${fallback}}"
}

REDIS_PORT="$(get_port NITROGEN_REDIS_PORT 6379)"
RUSTFS_PORT="$(get_port NITROGEN_S3_PORT 9000)"
MAILPIT_PORT="$(get_port NITROGEN_MAILPIT_HTTP_PORT 8025)"
NGINX_PORT="$(get_port NITROGEN_NGINX_PORT 8088)"

retry() {
  local label="$1"
  shift

  local deadline=$((SECONDS + TIMEOUT_SECONDS))

  log "Checking ${label}"

  until "$@" >/dev/null 2>&1; do
    if (( SECONDS >= deadline )); then
      fail "${label} failed after ${TIMEOUT_SECONDS}s"
    fi

    sleep 2
  done

  pass "${label}"
}

http_200() {
  local code
  code="$(curl -sS \
    --connect-timeout 5 \
    --max-time 10 \
    -o /dev/null \
    -w '%{http_code}' "$1")" || return 1

  [[ "${code}" == "200" ]]
}

health_up() {
  local body

  body="$(curl -fsS \
    --connect-timeout 5 \
    --max-time 10 "$1")" || return 1

  jq -e '.status == "UP"' <<< "${body}" >/dev/null
}

redis_ready() {
  local result

  result="$(compose exec -T redis redis-cli ping)" \
    || return 1

  [[ "${result}" == *PONG* ]]
}

section "Nitrogen Local Infrastructure Smoke Test"

# ============================================================
# Infrastructure services
# ============================================================

section "Infrastructure"

retry "Redis PING/PONG" \
  redis_ready

retry "RustFS HTTP health" \
  http_200 "http://localhost:${RUSTFS_PORT}/health"

retry "Mailpit readiness" \
  http_200 "http://localhost:${MAILPIT_PORT}/readyz"

retry "Nginx health" \
  http_200 "http://localhost:${NGINX_PORT}/health"

# ============================================================
# Spring Boot microservices
# ============================================================

section "Spring Boot Microservices"

for entry in \
  "learner:8081" \
  "authoring:8082" \
  "delivery:8083" \
  "notification:8084"; do

  service="${entry%%:*}"
  port="${entry##*:}"

  retry "${service} readiness" \
    health_up \
    "http://localhost:${port}/actuator/health/readiness"
done

# ============================================================
# Nginx routing
# ============================================================

section "Nginx Reverse Proxy"

retry "Nginx -> Learner routing" \
  health_up \
  "http://localhost:${NGINX_PORT}/api/learner/actuator/health/liveness"

# ============================================================
# Optional Observability verification
# ============================================================

if [[ "${RUN_OBSERVABILITY}" == "true" ]]; then
  section "Observability"

  "${ROOT_DIR}/scripts/observability-smoke.sh"

  pass "Observability smoke test"
else
  log "Observability smoke skipped"
  log "Set NITROGEN_RUN_OBSERVABILITY_SMOKE=true to enable"
fi

section "Summary"

pass "Redis"
pass "RustFS"
pass "Mailpit"
pass "Nginx"
pass "Four microservices"
pass "Nginx reverse proxy"

echo
pass "Nitrogen Local Infrastructure Smoke Test completed"
