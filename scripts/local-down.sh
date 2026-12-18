
#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKEND_DIR="${NITROGEN_BACKEND_DIR:-${ROOT_DIR}/../nitrogen-backend}"

DOCKER_BIN="${DOCKER_BIN:-docker}"

STOP_OBSERVABILITY="${NITROGEN_STOP_OBSERVABILITY:-true}"

log() {
  printf '[INFO] %s\n' "$*"
}

pass() {
  printf '[PASS] %s\n' "$*"
}

backend_compose() {
  "${DOCKER_BIN}" compose \
    --project-name nitrogen-local \
    --project-directory "${BACKEND_DIR}" \
    --env-file "${BACKEND_DIR}/.env.local" \
    -f "${BACKEND_DIR}/compose.local.yml" \
    "$@"
}

extras_compose() {
  "${DOCKER_BIN}" compose \
    --project-name nitrogen-extras \
    --project-directory "${ROOT_DIR}" \
    --env-file "${ROOT_DIR}/.env.local" \
    -f "${ROOT_DIR}/local-development.yml" \
    "$@"
}

observability_compose() {
  "${DOCKER_BIN}" compose \
    --project-name nitrogen-observability \
    --project-directory "${ROOT_DIR}" \
    --env-file "${ROOT_DIR}/.env.observability" \
    -f "${ROOT_DIR}/compose.yml" \
    --profile observability \
    "$@"
}

command -v "${DOCKER_BIN}" >/dev/null 2>&1 || {
  echo "Docker CLI not found" >&2
  exit 1
}

log "Stopping local infrastructure..."
extras_compose down
pass "Redis, RustFS, Mailpit and Nginx stopped"

log "Stopping Spring Boot and backend dependencies..."
backend_compose down
pass "Backend containers stopped"

if [[ "${STOP_OBSERVABILITY}" == "true" ]]; then
  log "Stopping Observability..."
  observability_compose down
  pass "Observability containers stopped"
else
  log "Observability left running"
fi

echo
pass "Nitrogen local environment stopped"
pass "Named volumes preserved"
