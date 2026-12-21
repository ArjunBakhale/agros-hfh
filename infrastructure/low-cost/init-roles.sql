\getenv migration_password MIGRATION_DB_PASSWORD
\getenv api_password API_DB_PASSWORD
\getenv worker_password WORKER_DB_PASSWORD
CREATE ROLE agros_migration LOGIN PASSWORD :'migration_password';
CREATE ROLE agros_api LOGIN PASSWORD :'api_password';
CREATE ROLE agros_worker LOGIN PASSWORD :'worker_password';
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT CREATE ON DATABASE agros TO agros_migration;
GRANT CREATE, USAGE ON SCHEMA public TO agros_migration;
