#!/usr/bin/env bash
set -euo pipefail

namespace=nitrogen-dev
kubectl get namespace "$namespace" >/dev/null

postgres_storage=$(kubectl get pvc data-postgres-0 -n "$namespace" --ignore-not-found -o name)
rabbitmq_storage=$(kubectl get pvc data-rabbitmq-0 -n "$namespace" --ignore-not-found -o name)

ensure_secret() {
  local name="$1"
  local existing_storage="$2"
  local existing
  existing=$(kubectl get secret "$name" -n "$namespace" --ignore-not-found -o name)

  if [[ -n "$existing" ]]; then
    echo "Keeping existing secret $name"
    return
  fi

  if [[ -n "$existing_storage" ]]; then
    echo "Missing secret $name for existing storage $existing_storage. Restore the original credentials before continuing." >&2
    return 1
  fi

  kubectl create secret generic "$name" -n "$namespace" --from-env-file=/dev/stdin
}

admin_password=$(openssl rand -hex 32)
printf -v secret_data 'POSTGRES_USER=nitrogen_admin\nPOSTGRES_DB=nitrogen\nPOSTGRES_PASSWORD=%s\n' "$admin_password"
ensure_secret postgres-admin "$postgres_storage" <<< "$secret_data"

for service in learner authoring delivery notification; do
  owner_password=$(openssl rand -hex 32)
  app_password=$(openssl rand -hex 32)
  printf -v secret_data 'NITROGEN_%s_OWNER_PASSWORD=%s\nNITROGEN_%s_APP_PASSWORD=%s\n' \
    "${service^^}" "$owner_password" "${service^^}" "$app_password"
  ensure_secret "${service}-db-credentials" "$postgres_storage" <<< "$secret_data"
done

keycloak_password=$(openssl rand -hex 32)
printf -v secret_data 'NITROGEN_KEYCLOAK_OWNER_PASSWORD=%s\n' "$keycloak_password"
ensure_secret keycloak-db-credentials "$postgres_storage" <<< "$secret_data"

rabbitmq_password=$(openssl rand -hex 32)
printf -v secret_data 'RABBITMQ_DEFAULT_USER=nitrogen\nRABBITMQ_DEFAULT_PASS=%s\n' "$rabbitmq_password"
ensure_secret rabbitmq-credentials "$rabbitmq_storage" <<< "$secret_data"
