#!/usr/bin/env bash
# Replays the simulated day every 30 minutes and writes docs/data.json for the static web dashboard.
# Uses the same connection settings as scripts/smoke.sh. Restores the clock when it finishes.
set -euo pipefail

export PGHOST="${PGHOST:-localhost}" PGPORT="${PGPORT:-5432}" PGUSER="${PGUSER:-parcelflow}" \
       PGPASSWORD="${PGPASSWORD:-parcelflow}" PGDATABASE="${PGDATABASE:-parcelflow}"
PSQL="${PSQL:-psql}"
OUT="${1:-docs/data.json}"
q() { $PSQL -v ON_ERROR_STOP=1 -tAc "$1"; }

original_clock=$(q 'select current_sim_time from control.sim_time')
trap 'q "update control.sim_time set current_sim_time = '"'"'$original_clock'"'"'" >/dev/null' EXIT

snapshot_sql=$(cat <<'SQL'
select json_build_object(
  'clock', to_char((select current_sim_time from control.sim_time), 'HH24:MI'),
  'warehouses', (select json_agg(json_build_object(
      'id', warehouse_id, 'name', warehouse_name, 'orders', orders_today, 'last60', orders_last_60m,
      'delivered', delivered_orders, 'prep', prep_min_avg, 'route', route_min_avg, 'cycle', cycle_min_avg,
      'sla', sla_rate, 'pending', pending_items, 'capacity', nominal_capacity, 'util', utilization)
      order by warehouse_id) from marts.agg_kpis_warehouse),
  'status', (select json_object_agg(status_asof, n) from
      (select status_asof, count(*) n from marts.fct_orders group by 1) s),
  'events', (select coalesce(json_agg(json_build_object(
      'type', event_type, 'severity', severity,
      'from', to_char(starts_at, 'HH24:MI'), 'to', to_char(ends_at, 'HH24:MI'),
      'warehouse', affected_warehouse_id) order by starts_at), '[]'::json)
      from marts.fct_events_active where is_active),
  'past', (select json_agg(per_wh order by warehouse_id) from (
      select w.warehouse_id, json_agg(coalesce(c.n, 0) order by m.ts) as per_wh
      from staging.stg_warehouses w
      cross join (select s.current_sim_time - make_interval(mins => k) as ts
                  from control.sim_time s, generate_series(59, 0, -1) k) m
      left join (select pickup_warehouse_id, date_trunc('minute', created_at) ts, count(*) n
                 from staging.stg_orders group by 1, 2) c
        on c.pickup_warehouse_id = w.warehouse_id and c.ts = m.ts
      group by 1) p),
  'service', (select json_build_object(
      'level', service_level, 'rate', service_rate, 'sla_today', sla_rate_today, 'sla_60', sla_rate_last_60m,
      'open', open_orders, 'at_risk', open_orders_at_risk, 'cycle', cycle_min_avg,
      'worst', worst_warehouse, 'worst_sla', worst_warehouse_sla,
      'top', top_friction_last_60m, 'top_min', top_friction_minutes_last_60m, 'events', active_events)
      from marts.agg_service_status),
  'friction', (select coalesce(json_agg(json_build_object(
      'wh', warehouse_name, 'cause', primary_friction, 'orders', late_orders, 'min', minutes_late)
      order by minutes_late desc), '[]'::json) from marts.agg_friction),
  'zones', (select json_agg(json_build_array(x, y, orders, late_orders, population) order by y desc, x)
      from marts.agg_zone_service),
  'hourly', (select coalesce(json_agg(json_build_array(to_char(hour, 'HH24'), orders, sla_rate) order by hour), '[]'::json)
      from marts.agg_service_hourly),
  'forecast', (select json_agg(per_wh order by warehouse_id) from (
      select warehouse_id, json_agg(forecast_orders_per_min order by ts) as per_wh
      from marts.fct_forecast_minute group by 1) f),
  'actual', (select json_agg(per_wh order by warehouse_id) from (
      select warehouse_id, json_agg(actual_orders order by ts) as per_wh
      from marts.fct_forecast_minute group by 1) a)
)
SQL
)

tmp=$(mktemp)
{
  printf '{"generated_for":"2025-01-01","step_min":30,"warehouse_cells":%s,"snapshots":[' \
    "$(q "select json_agg(json_build_array(name, lon, lat) order by warehouse_id) from staging.stg_warehouses")"
  first=1
  for h in $(seq 7 21); do
    for m in 00 30; do
      q "update control.sim_time set current_sim_time = '2025-01-01 $(printf %02d "$h"):$m'" >/dev/null
      [ $first -eq 1 ] || printf ','
      first=0
      q "$snapshot_sql" | tr -d '\n'
    done
  done
  printf ']}\n'
} > "$tmp"
mkdir -p "$(dirname "$OUT")"
mv "$tmp" "$OUT"
echo "Wrote $OUT ($(wc -c < "$OUT") bytes)"
