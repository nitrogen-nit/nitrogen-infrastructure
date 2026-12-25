#!/usr/bin/env bash
# Sets each service client's secret in Keycloak to the value held in Kubernetes.
# Runs after every sync; setting the same value again changes nothing.
set -euo pipefail

kcadm() {
  /opt/keycloak/bin/kcadm.sh "$@" --config /tmp/kcadm.config
}

# kcadm reads the password from KC_CLI_PASSWORD.
kcadm config credentials --server "$KEYCLOAK_URL" --realm master --user "$KC_BOOTSTRAP_ADMIN_USERNAME"

for service in learner authoring delivery notification; do
  variable="${service^^}_CLIENT_SECRET"
  id=$(kcadm get clients -r nitrogen -q "clientId=${service}-service" --fields id --format csv --noquotes)
  if [[ -z "$id" ]]; then
    echo "Client ${service}-service is missing in realm nitrogen" >&2
    exit 1
  fi
  kcadm update "clients/$id" -r nitrogen -s "secret=${!variable:?}"
  echo "nitrogen: secret set for ${service}-service"
done
