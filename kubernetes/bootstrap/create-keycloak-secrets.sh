#!/usr/bin/env bash
# Creates the secrets Keycloak dev needs. Run once on the VPS before applying
# argocd/nitrogen-dev-auth.yaml. Safe to rerun: existing secrets are kept.
set -euo pipefail

namespace=nitrogen-dev
kubectl get namespace "$namespace" >/dev/null
# Created by create-dev-secrets.sh together with the PostgreSQL role.
kubectl get secret keycloak-db-credentials -n "$namespace" >/dev/null

ensure_secret() {
  local name="$1"
  local existing
  existing=$(kubectl get secret "$name" -n "$namespace" --ignore-not-found -o name)
  if [[ -n "$existing" ]]; then
    echo "Keeping existing secret $name"
    return
  fi
  kubectl create secret generic "$name" -n "$namespace" --from-env-file=/dev/stdin
}

# Keycloak reads this only on its first start, when it creates the admin account.
admin_password=$(openssl rand -hex 32)
printf -v secret_data 'KC_BOOTSTRAP_ADMIN_USERNAME=nitrogen_admin\nKC_BOOTSTRAP_ADMIN_PASSWORD=%s\n' "$admin_password"
ensure_secret keycloak-admin <<< "$secret_data"

# One credential per service. The keycloak-client-secrets Job copies them into Keycloak.
for service in learner authoring delivery notification; do
  client_secret=$(openssl rand -hex 32)
  printf -v secret_data 'CLIENT_SECRET=%s\n' "$client_secret"
  ensure_secret "${service}-keycloak-client" <<< "$secret_data"
done
