#!/usr/bin/env bash
# Uses the role and database contract from nitrogen-backend/scripts/postgres-init/
# 01-create-service-databases.sh. Runs as a retryable Kubernetes Job.
set -euo pipefail

SERVICES=(learner authoring delivery notification)

run_psql() {
  psql -v ON_ERROR_STOP=1 --no-psqlrc --username "${POSTGRES_USER}" "$@"
}

role_password() {
  local variable="NITROGEN_${1^^}_PASSWORD"
  printf '%s' "${!variable:?Missing password for PostgreSQL role}"
}

create_database() {
  run_psql --dbname "${POSTGRES_DB}" \
    -v db="$1" -v owner="$2" -v owner_password="$(role_password "$2")" <<'SQL'
SELECT format('CREATE ROLE %I LOGIN', :'owner')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'owner')
\gexec
ALTER ROLE :"owner" LOGIN PASSWORD :'owner_password';

SELECT format('CREATE DATABASE %I OWNER %I', :'db', :'owner')
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = :'db')
\gexec
ALTER DATABASE :"db" OWNER TO :"owner";
REVOKE ALL ON DATABASE :"db" FROM PUBLIC;
GRANT CONNECT, TEMPORARY ON DATABASE :"db" TO :"owner";
SQL
}

# Validate the credentials before creating any database or role.
for service in "${SERVICES[@]}"; do
  role_password "${service}_owner" >/dev/null
  role_password "${service}_app" >/dev/null
done
role_password keycloak_owner >/dev/null

for service in "${SERVICES[@]}"; do
  db="${service}_db"
  owner="${service}_owner"
  app="${service}_app"

  echo "nitrogen: configuring ${db} (${owner}, ${app})"
  create_database "${db}" "${owner}"

  run_psql --dbname "${POSTGRES_DB}" \
    -v db="${db}" -v app="${app}" -v app_password="$(role_password "${app}")" <<'SQL'
SELECT format('CREATE ROLE %I LOGIN', :'app')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'app')
\gexec
ALTER ROLE :"app" LOGIN PASSWORD :'app_password';
GRANT CONNECT ON DATABASE :"db" TO :"app";
SQL

  run_psql --dbname "${db}" -v owner="${owner}" -v app="${app}" <<'SQL'
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE :"owner"
  GRANT USAGE ON SCHEMAS TO :"app";
ALTER DEFAULT PRIVILEGES FOR ROLE :"owner"
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO :"app";
ALTER DEFAULT PRIVILEGES FOR ROLE :"owner"
  GRANT USAGE, SELECT ON SEQUENCES TO :"app";
SQL
done

echo "nitrogen: configuring keycloak_db (keycloak_owner)"
create_database keycloak_db keycloak_owner
