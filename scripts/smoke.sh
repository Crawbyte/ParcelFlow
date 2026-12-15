#!/usr/bin/env bash
# Smoke tests against a running, seeded and built database.
# Connection comes from the standard PG* variables (defaults: localhost:5432, parcelflow/parcelflow),
# or set PSQL to another client command, e.g. PSQL="docker compose exec -T postgres psql -U parcelflow -d parcelflow".
set -euo pipefail

export PGHOST="${PGHOST:-localhost}" PGPORT="${PGPORT:-5432}" PGUSER="${PGUSER:-parcelflow}" \
       PGPASSWORD="${PGPASSWORD:-parcelflow}" PGDATABASE="${PGDATABASE:-parcelflow}"
PSQL="${PSQL:-psql}"
q() { $PSQL -v ON_ERROR_STOP=1 -tAc "$1"; }
fail() { echo "FAIL: $1"; exit 1; }

echo "ParcelFlow smoke tests"

[ "$(q 'select 1')" = "1" ] || fail "cannot connect to Postgres"
echo "ok   connection"

orders=$(q 'select count(*) from raw.raw_orders')
[ "$orders" -gt 0 ] || fail "raw.raw_orders is empty"
echo "ok   raw.raw_orders has $orders rows"

cols=$(q "select count(*) from information_schema.columns
          where table_schema = 'marts' and table_name = 'agg_kpis_warehouse'
            and column_name in ('sla_rate', 'utilization')")
[ "$cols" -eq 2 ] || fail "marts.agg_kpis_warehouse is missing sla_rate or utilization"
echo "ok   marts.agg_kpis_warehouse has its KPI columns"

before_clock=$(q 'select current_sim_time from control.sim_time')
first_before=$(q 'select min(ts) from marts.fct_forecast_minute')
orders_before=$(q 'select count(*) from marts.fct_orders')
trap 'q "update control.sim_time set current_sim_time = '"'"'$before_clock'"'"'" >/dev/null' EXIT

q "update control.sim_time set current_sim_time = current_sim_time + interval '30 minutes'" >/dev/null
first_after=$(q 'select min(ts) from marts.fct_forecast_minute')
orders_after=$(q 'select count(*) from marts.fct_orders')

[ "$(q "select timestamp '$first_after' - timestamp '$first_before' = interval '30 minutes'")" = "t" ] \
  || fail "forecast did not move with the clock ($first_before -> $first_after)"
echo "ok   forecast window moved with the clock ($first_before -> $first_after)"
[ "$orders_after" -ge "$orders_before" ] || fail "fewer orders after moving the clock forward"
echo "ok   orders as of the clock: $orders_before -> $orders_after"

echo "All smoke tests passed"
