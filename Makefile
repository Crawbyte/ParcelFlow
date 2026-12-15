.PHONY: help up down rebuild dbt seed clock smoke web serve clean

HH ?= 09
MM ?= 00
DC := docker compose
PSQL_DC := $(DC) exec -T postgres psql -U parcelflow -d parcelflow

help:
	@echo "ParcelFlow"
	@echo "  make up       Start Postgres (seeded), run dbt build and serve the dashboard on http://localhost:8080"
	@echo "  make down     Stop everything and delete the database volume"
	@echo "  make dbt      Re-run dbt build (models + tests)"
	@echo "  make seed     Re-create the synthetic data"
	@echo "  make clock    Move the simulation clock (HH=09 MM=00)"
	@echo "  make smoke    Run smoke tests"
	@echo "  make web      Regenerate docs/data.json for the web dashboard"
	@echo "  Superset (optional, heavy): docker compose --profile superset up"

up:
	$(DC) up -d postgres web
	$(DC) run --rm dbt
	@echo "Dashboard: http://localhost:8080"

down:
	$(DC) down -v

dbt:
	$(DC) run --rm dbt build --profiles-dir .

seed:
	$(PSQL_DC) -v ON_ERROR_STOP=1 -q -f - < scripts/init/01_schema_and_seed.sql

clock:
	$(PSQL_DC) -c "UPDATE control.sim_time SET current_sim_time = '2025-01-01 $(HH):$(MM):00';"

smoke:
	PSQL="$(PSQL_DC)" bash scripts/smoke.sh

web:
	PSQL="$(PSQL_DC)" bash scripts/export_web.sh docs/data.json

clean:
	rm -rf dbt/target dbt/logs
