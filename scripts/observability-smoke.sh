
#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# Nitrogen Microservices - Observability Smoke Test
# ============================================================

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

ENV_FILE="${ENV_FILE:-${ROOT_DIR}/.env.observability}"
ENV_EXAMPLE_FILE="${ROOT_DIR}/.env.observability.example"

DOCKER_BIN="${DOCKER_BIN:-docker}"
DOCKER_DESKTOP_BIN="/Applications/Docker.app/Contents/Resources/bin"

BACKEND_PROJECT="${NITROGEN_BACKEND_PROJECT:-nitrogen-local}"
PROMETHEUS_JOB="${NITROGEN_PROMETHEUS_JOB:-nitrogen-microservices}"

SERVICES=(learner authoring delivery notification)

# ============================================================
# Logging
# ============================================================

info() {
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

# ============================================================
# Environment
# ============================================================

if [[ "${ENV_FILE}" != /* ]]; then
  ENV_FILE="${ROOT_DIR}/${ENV_FILE}"
fi

if [[ -d "${DOCKER_DESKTOP_BIN}" ]]; then
  export PATH="${DOCKER_DESKTOP_BIN}:${PATH}"
fi

load_env_file() {
  local env_file="${ENV_FILE}"

  if [[ ! -f "${env_file}" ]]; then
    env_file="${ENV_EXAMPLE_FILE}"
  fi

  [[ -f "${env_file}" ]] || fail "Environment file not found"

  while IFS= read -r line || [[ -n "${line}" ]]; do
    line="${line%$'\r'}"

    [[ -z "${line}" || "${line}" == \#* ]] && continue
    [[ "${line}" == *=* ]] || continue

    local key="${line%%=*}"
    local value="${line#*=}"

    if [[ "${key}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
      if [[ -z "${!key+x}" ]]; then
        export "${key}=${value}"
      fi
    fi
  done < "${env_file}"
}

ensure_dependencies() {
  command -v "${DOCKER_BIN}" >/dev/null 2>&1 \
    || fail "Docker CLI is required"

  command -v curl >/dev/null 2>&1 \
    || fail "curl is required"

  command -v jq >/dev/null 2>&1 \
    || fail "jq is required"

  if ! "${DOCKER_BIN}" info >/dev/null 2>&1; then
    if [[ -z "${DOCKER_CONTEXT:-}" && -z "${DOCKER_HOST:-}" ]] \
      && DOCKER_CONTEXT=desktop-linux \
        "${DOCKER_BIN}" info >/dev/null 2>&1; then

      export DOCKER_CONTEXT=desktop-linux
    else
      fail "Docker daemon is unavailable"
    fi
  fi

  pass "Required dependencies"
}

load_env_file

PROMETHEUS_URL="http://localhost:${NITROGEN_PROMETHEUS_PORT:-9090}"
GRAFANA_URL="http://localhost:${NITROGEN_GRAFANA_PORT:-3000}"
LOKI_URL="http://localhost:${NITROGEN_LOKI_PORT:-3100}"
TEMPO_URL="http://localhost:${NITROGEN_TEMPO_PORT:-3200}"
OTEL_HEALTH_URL="http://localhost:${NITROGEN_OTEL_HEALTH_PORT:-13133}"

TRACE_SMOKE_ENABLED="${NITROGEN_TRACE_SMOKE_ENABLED:-${NITROGEN_TRACING_ENABLED:-true}}"

RUN_ID="$(date +%s)-$$"

# ============================================================
# HTTP and retry helpers
# ============================================================

http_get() {
  curl -fsS \
    --connect-timeout 5 \
    --max-time 15 \
    "$@"
}

retry_until() {
  local label="$1"
  local timeout_seconds="$2"

  shift 2

  local deadline=$((SECONDS + timeout_seconds))

  until "$@"; do
    if (( SECONDS >= deadline )); then
      fail "${label} timed out after ${timeout_seconds}s"
    fi

    sleep 2
  done

  pass "${label}"
}

http_contains() {
  local body

  body="$(http_get "$1")" || return 1

  [[ "${body}" == *"$2"* ]]
}

http_health_up() {
  local body

  body="$(http_get "$1")" || return 1

  jq -e '.status == "UP"' <<< "${body}" >/dev/null
}

grafana_health_ok() {
  local body

  body="$(http_get "${GRAFANA_URL}/api/health")" || return 1

  jq -e '.database == "ok"' <<< "${body}" >/dev/null
}

# ============================================================
# Prometheus
# ============================================================

prometheus_scrapes_all_services() {
  local body

  body="$(http_get -G \
    --data-urlencode "query=up{job=\"${PROMETHEUS_JOB}\"}" \
    "${PROMETHEUS_URL}/api/v1/query")" || return 1

  jq -e '
    .status == "success"
    and
    (
      [
        .data.result[]
        | select(.value[1] == "1")
        | .metric.service
      ]
      | unique
      | sort
    ) == ["authoring", "delivery", "learner", "notification"]
  ' <<< "${body}" >/dev/null
}

# ============================================================
# Microservices
# ============================================================

service_url() {
  case "$1" in
    learner)
      echo "${NITROGEN_LEARNER_URL:-http://localhost:8081}"
      ;;
    authoring)
      echo "${NITROGEN_AUTHORING_URL:-http://localhost:8082}"
      ;;
    delivery)
      echo "${NITROGEN_DELIVERY_URL:-http://localhost:8083}"
      ;;
    notification)
      echo "${NITROGEN_NOTIFICATION_URL:-http://localhost:8084}"
      ;;
    *)
      return 1
      ;;
  esac
}

find_container() {
  "${DOCKER_BIN}" ps \
    --filter "label=com.docker.compose.project=${BACKEND_PROJECT}" \
    --filter "label=com.docker.compose.service=$1" \
    --format '{{.ID}}'
}

docker_log_contains_correlation() {
  local container_id="$1"
  local correlation_id="$2"
  local logs

  logs="$("${DOCKER_BIN}" logs \
    --since 10m "${container_id}" 2>&1)" || return 1

  [[ "${logs}" == *"${correlation_id}"* ]]
}

# ============================================================
# Loki
# ============================================================

query_loki() {
  local service="$1"
  local correlation_id="$2"

  local query
  local start_seconds
  local end_seconds

  query="{job=\"docker\",compose_project=\"${BACKEND_PROJECT}\",service=\"${service}\"} |= \"${correlation_id}\" |= \"HTTP request completed\""

  end_seconds="$(date +%s)"
  start_seconds=$((end_seconds - 600))

  http_get -G \
    --data-urlencode "query=${query}" \
    --data-urlencode "start=${start_seconds}000000000" \
    --data-urlencode "end=${end_seconds}000000000" \
    --data-urlencode "limit=100" \
    "${LOKI_URL}/loki/api/v1/query_range"
}

loki_contains_correlation() {
  local body

  body="$(query_loki "$1" "$2")" || return 1

  jq -e '
    .status == "success"
    and
    ([.data.result[]?.values[]?] | length > 0)
  ' <<< "${body}" >/dev/null
}

extract_trace_id() {
  local body

  body="$(query_loki "$1" "$2")" || return 1

  jq -er '
    [
      .data.result[]?.values[]?[1]
      | (
          try capture("\\[trace:(?<id>[a-fA-F0-9]{32})\\]").id
          catch empty
        ),
        (
          try (
            fromjson
            | .traceId
            | strings
            | select(test("^[a-fA-F0-9]{32}$"))
          )
          catch empty
        )
    ]
    | first // empty
  ' <<< "${body}"
}

TRACE_ID=""

loki_contains_trace_id() {
  TRACE_ID="$(extract_trace_id "$1" "$2")" || return 1

  [[ "${TRACE_ID}" =~ ^[a-fA-F0-9]{32}$ ]] \
    && [[ "${TRACE_ID}" != "00000000000000000000000000000000" ]]
}

# ============================================================
# Tempo
# ============================================================


tempo_contains_trace() {
  local trace_id="$1"
  local body

  body="$(http_get \
    "${TEMPO_URL}/api/v2/traces/${trace_id}")" || return 1

  jq -e '
    [
      (.trace.resourceSpans // .resourceSpans // [])[]
      | .scopeSpans[]?
      | .spans[]?
    ]
    | length > 0
  ' <<< "${body}" >/dev/null
}


# ============================================================
# Service smoke test
# ============================================================

check_service() {
  local service="$1"
  local url
  local container_id
  local correlation_id
  local headers

  url="$(service_url "${service}")"

  correlation_id="smoke-${service}-${RUN_ID}"

  section "Checking ${service}"

  retry_until "${service} liveness" 120 \
    http_health_up "${url}/actuator/health/liveness"

  retry_until "${service} readiness" 120 \
    http_health_up "${url}/actuator/health/readiness"

  retry_until "${service} Prometheus metrics" 120 \
    http_contains "${url}/actuator/prometheus" "jvm_"

  container_id="$(find_container "${service}")"

  [[ -n "${container_id}" ]] \
    || fail "Container not found: ${service}"

  [[ "${container_id}" != *$'\n'* ]] \
    || fail "Expected one container for ${service}"

  info "Container: ${container_id}"
  info "Correlation ID: ${correlation_id}"

  headers="$(http_get \
    -D - \
    -o /dev/null \
    -H "X-Correlation-ID: ${correlation_id}" \
    "${url}/actuator/health/liveness")"

  if ! printf '%s\n' "${headers}" \
    | tr -d '\r' \
    | grep -Fix "X-Correlation-ID: ${correlation_id}" >/dev/null; then

    fail "${service} correlation response header"
  fi

  pass "${service} correlation response header"

  retry_until "${service} Docker log correlation" 120 \
    docker_log_contains_correlation \
    "${container_id}" "${correlation_id}"

  retry_until "${service} Loki correlation" 120 \
    loki_contains_correlation \
    "${service}" "${correlation_id}"

  if [[ "${TRACE_SMOKE_ENABLED}" == "true" ]]; then

    TRACE_ID=""

    retry_until "${service} Loki Trace ID" 120 \
      loki_contains_trace_id \
      "${service}" "${correlation_id}"

    info "Trace ID: ${TRACE_ID}"

    retry_until "${service} Tempo trace correlation" 180 \
      tempo_contains_trace "${TRACE_ID}"

    pass "${service} Logs <-> Traces correlation"

  else
    info "${service} tracing smoke skipped"
  fi

  pass "${service} smoke test completed"
}

# ============================================================
# Main
# ============================================================

section "Nitrogen Observability Smoke Test"

ensure_dependencies

info "Backend project: ${BACKEND_PROJECT}"
info "Prometheus job: ${PROMETHEUS_JOB}"
info "Trace smoke enabled: ${TRACE_SMOKE_ENABLED}"

section "Observability Infrastructure"

retry_until "Prometheus ready" 120 \
  http_contains "${PROMETHEUS_URL}/-/ready" \
  "Prometheus Server is Ready"

retry_until "Grafana health" 120 \
  grafana_health_ok

retry_until "Loki ready" 120 \
  http_contains "${LOKI_URL}/ready" "ready"

retry_until "Tempo ready" 120 \
  http_contains "${TEMPO_URL}/ready" "ready"

retry_until "OpenTelemetry Collector ready" 120 \
  http_contains "${OTEL_HEALTH_URL}/" "Server available"

section "Prometheus Targets"

retry_until "Prometheus scrapes all four services" 120 \
  prometheus_scrapes_all_services

for service in "${SERVICES[@]}"; do
  check_service "${service}"
done

section "Smoke Test Summary"

printf '%-20s %s\n' "SERVICE" "STATUS"
printf '%-20s %s\n' "--------------------" "------"

for service in "${SERVICES[@]}"; do
  printf '%-20s %s\n' "${service}" "PASS"
done

echo

if [[ "${TRACE_SMOKE_ENABLED}" == "true" ]]; then
  pass "Metrics, logs and traces verified for all four services"
else
  pass "Metrics and logs verified; trace checks skipped"
fi

pass "Nitrogen observability smoke test completed"
