.PHONY: doctor install dev test smoke lint build terraform-fmt terraform-validate plan-staging
doctor:
	bash scripts/bootstrap/check-prereqs.sh
install:
	python3 scripts/bootstrap/local-env.py
	pnpm install --frozen-lockfile
	cd services/agent && uv sync --frozen
dev:
	docker compose up -d --build --wait --wait-timeout 180
test:
	docker compose up -d --wait db
	bash scripts/test-node.sh
	cd services/agent && uv run --frozen pytest -q
smoke: dev
	set -a && . ./.env && set +a && cd services/agent && AGROS_INTEGRATION=1 uv run --frozen pytest -q -k real_api
lint:
	pnpm exec tsx services/api/src/openapi.ts | diff - docs/openapi.json
	pnpm lint
	pnpm typecheck
	cd services/agent && uv run --frozen ruff check . && uv run --frozen ruff format --check . && uv run --frozen mypy *.py
build:
	docker compose build
	docker build -t agros-agent:local services/agent
terraform-fmt:
	terraform fmt -check -recursive infrastructure
terraform-validate: terraform-fmt
	@set -e; for dir in infrastructure/terraform/bootstrap infrastructure/terraform/environments/*; do terraform -chdir=$$dir init -input=false -backend=false && terraform -chdir=$$dir validate; done
	terraform -chdir=infrastructure/terraform/environments/staging test
	terraform -chdir=infrastructure/terraform/environments/low-cost test
plan-staging:
	terraform -chdir=infrastructure/terraform/environments/staging plan -input=false

.PHONY: staging-preflight
staging-preflight:
	bash scripts/bootstrap/staging-preflight.sh
