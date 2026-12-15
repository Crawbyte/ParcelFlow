-- One row per order as of the clock, with SLA result and where its minutes went.
with t as (
  select *, ceil(2.0 * dist_km)::int as base_travel_min
  from {{ ref('fct_vehicle_trips') }}
), parts as (
  select t.*,
         greatest(t.travel_min - t.route_penalty_min - t.base_travel_min, 0) as weather_extra_min,
         greatest(t.prep_min - 10, 0) as slow_prep_min,
         greatest(t.base_travel_min - 12, 0) as long_distance_min,
         greatest(extract(epoch from t.expected_delivery_at - t.promised_at)::int / 60, 0) as minutes_late
  from t
)
select
  order_id,
  pickup_warehouse_id,
  dropoff_cell_id,
  vehicle_id,
  items,
  created_at,
  promised_at,
  prep_min,
  total_prep_min,
  trip_start_at,
  travel_min,
  expected_delivery_at,
  status_asof,
  -- on time = delivered (or expected) no later than the 30-minute promise
  expected_delivery_at <= promised_at as sla_met,
  extract(epoch from expected_delivery_at - created_at)::int / 60 as cycle_min,
  minutes_late,
  depot_prep_penalty_min,
  route_penalty_min,
  weather_extra_min,
  slow_prep_min,
  long_distance_min,
  -- main source of friction for late orders: the component that added the most minutes
  case
    when expected_delivery_at <= promised_at then null
    when depot_prep_penalty_min >= greatest(route_penalty_min, weather_extra_min, slow_prep_min, long_distance_min)
         and depot_prep_penalty_min > 0 then 'depot_down'
    when route_penalty_min >= greatest(weather_extra_min, slow_prep_min, long_distance_min)
         and route_penalty_min > 0 then 'route_closed'
    when weather_extra_min >= greatest(slow_prep_min, long_distance_min)
         and weather_extra_min > 0 then 'weather_slowdown'
    when long_distance_min >= slow_prep_min and long_distance_min > 0 then 'long_distance'
    when slow_prep_min > 0 then 'slow_prep'
    else 'combined_load'
  end as primary_friction
from parts
