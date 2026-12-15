select
  order_id,
  pickup_warehouse_id,
  dropoff_cell_id,
  vehicle_id,
  items,
  created_at,
  promised_at,
  total_prep_min,
  trip_start_at,
  travel_min,
  expected_delivery_at,
  status_asof,
  -- on time = delivered (or expected) no later than the 30-minute promise
  expected_delivery_at <= promised_at as sla_met,
  extract(epoch from expected_delivery_at - created_at)::int / 60 as cycle_min
from {{ ref('fct_vehicle_trips') }}
