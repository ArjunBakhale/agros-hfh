# /// script
# requires-python = ">=3.12"
# dependencies = ["boto3==1.42.0", "psycopg[binary]==3.2.12"]
# ///
"""Run explicitly from an authorized private-network operator host. Reuses existing passwords."""
import json
import os
import secrets
from pathlib import Path
from urllib.parse import quote, urlparse
import boto3
import psycopg
from psycopg import sql

env = os.environ["ENVIRONMENT"]
if env not in {"staging", "production"}:
    raise SystemExit("Select staging or production")
region=os.environ.get("AWS_REGION","us-east-1")
name=f"agros-{env}"
aws=boto3.Session(region_name=region)
store=aws.client("secretsmanager")
db=aws.client("rds").describe_db_instances(DBInstanceIdentifier=name)["DBInstances"][0]
host=db["Endpoint"]["Address"]
admin=json.loads(store.get_secret_value(SecretId=db["MasterUserSecret"]["SecretArn"])["SecretString"])
def initialize(suffix, factory):
    identifier=f"{name}/{suffix}"
    try:
        return store.get_secret_value(SecretId=identifier)["SecretString"]
    except store.exceptions.ResourceNotFoundException:
        value=factory()
        store.put_secret_value(SecretId=identifier,SecretString=value)
        return value

with psycopg.connect(host=host,dbname="agros",user=admin["username"],password=admin["password"],sslmode="verify-full",sslrootcert=str(Path(__file__).resolve().parents[2]/"packages/database/certs/rds-global.pem")) as conn:
    conn.execute("SELECT pg_advisory_xact_lock(371928)")
    for app in ("api","worker","migration"):
        role="agros_"+app
        uri=initialize(app+"-db",lambda:f"postgresql://{role}:{quote(secrets.token_urlsafe(40))}@{host}:5432/agros")
        url=urlparse(uri)
        if url.hostname!=host or url.username!=role:
            raise SystemExit("Existing database secret belongs to another identity")
        if not conn.execute("SELECT 1 FROM pg_roles WHERE rolname=%s",(role,)).fetchone():
            conn.execute(sql.SQL("CREATE ROLE {} LOGIN PASSWORD {}").format(sql.Identifier(role),sql.Literal(url.password)))
    conn.execute("REVOKE CREATE ON SCHEMA public FROM PUBLIC")
    conn.execute("GRANT CREATE ON DATABASE agros TO agros_migration")
    conn.execute("GRANT CREATE, USAGE ON SCHEMA public TO agros_migration")
    for suffix in ("api-token","web-token"):
        initialize(suffix,lambda:secrets.token_urlsafe(48))
print("Application principals and secret versions initialized.")
