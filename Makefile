.PHONY: venv test lint fmt build up down logs render render-check scan tf-plan

venv:
	python3.12 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt

test:
	.venv/bin/pytest -q

lint:
	.venv/bin/ruff check . && .venv/bin/ruff format --check . && shellcheck -x ops/*.sh scripts/*.sh

fmt:
	.venv/bin/ruff format . && .venv/bin/ruff check --fix .

render:          ## write variant.env into k8s/, terraform and CI files
	scripts/render-variant.sh

render-check:
	scripts/render-variant.sh --check

scan:            ## the same gates as CI, locally
	gitleaks git --redact .
	trivy config --severity HIGH,CRITICAL --ignorefile .trivyignore.yaml --exit-code 1 .
	docker build -t campus-app:scan . && trivy image --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 campus-app:scan

tf-plan:
	terraform -chdir=infra/terraform plan

build:
	docker build -t campus-app:dev .

up:
	docker compose up --build -d

down:
	docker compose down

logs:
	docker compose logs -f app
