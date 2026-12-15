-- One row per order of the simulated day created up to the clock, with its vehicle, timings and status "as of" the clock.
with sim as (
  select current_sim_time from control.sim_time limit 1
),
orders_today as (
  select o.*
  from {{ ref('stg_orders') }} o
  cross join sim s
  where o.created_at >= date_trunc('day', s.current_sim_time)
    and o.created_at <= s.current_sim_time
),
ranked as (
  select o.*,
         row_number() over (partition by o.pickup_warehouse_id order by o.created_at, o.order_id) as seq_in_wh
  from orders_today o
),
enriched as (
  select r.order_id, r.created_at, r.promised_at, r.pickup_warehouse_id, r.dropoff_cell_id, r.items,
         -- round-robin over the 8 vehicles of the pickup warehouse
         (r.pickup_warehouse_id - 1) * 8 + ((r.seq_in_wh - 1) % 8) + 1 as vehicle_id,
         -- Manhattan distance on the grid (1 unit ~ 1 km)
         (abs(g.x - w.lon) + abs(g.y - w.lat))::numeric as dist_km,
         -- deterministic 5..15 min prep time from the order id (28 bits keeps it positive)
         5 + (('x' || substr(md5(r.order_id::text), 1, 7))::bit(28)::int % 11) as prep_min
  from ranked r
  join {{ ref('stg_warehouses') }} w on w.warehouse_id = r.pickup_warehouse_id
  join {{ ref('stg_grid') }} g on g.cell_id = r.dropoff_cell_id
),
known_events as (
  select * from {{ ref('fct_events_active') }} where is_known
),
with_depot as (
  -- a depot outage adds prep time to orders created while it lasts
  select e.*,
         coalesce((select max(k.depot_prep_penalty_min) from known_events k
                   where k.event_type = 'depot_down'
                     and k.affected_warehouse_id = e.pickup_warehouse_id
                     and e.created_at >= k.starts_at and e.created_at < k.ends_at), 0) as depot_prep_penalty_min
  from enriched e
),
with_start as (
  select d.*,
         d.prep_min + d.depot_prep_penalty_min as total_prep_min,
         d.created_at + make_interval(mins => d.prep_min + d.depot_prep_penalty_min) as trip_start_at
  from with_depot d
),
with_route as (
  -- weather and closed routes affect trips that start while the event lasts
  select t.*,
         coalesce((select max(k.weather_multiplier) from known_events k
                   where k.event_type = 'weather_slowdown'
                     and (k.affected_warehouse_id is null or k.affected_warehouse_id = t.pickup_warehouse_id)
                     and t.trip_start_at >= k.starts_at and t.trip_start_at < k.ends_at), 1.0) as weather_mult,
         coalesce((select max(k.route_penalty_min) from known_events k
                   where k.event_type = 'route_closed'
                     and t.dropoff_cell_id = any(k.affected_cells)
                     and t.trip_start_at >= k.starts_at and t.trip_start_at < k.ends_at), 0) as route_penalty_min
  from with_start t
),
timeline as (
  select r.*,
         -- 30 km/h = 0.5 km/min, so minutes = 2 x km
         (ceil(2.0 * r.dist_km * r.weather_mult) + r.route_penalty_min)::int as travel_min
  from with_route r
)
select t.order_id, t.created_at, t.promised_at, t.pickup_warehouse_id, t.dropoff_cell_id, t.items,
       t.vehicle_id, t.dist_km, t.prep_min, t.depot_prep_penalty_min, t.total_prep_min, t.trip_start_at,
       t.weather_mult, t.route_penalty_min, t.travel_min,
       t.trip_start_at + make_interval(mins => t.travel_min) as expected_delivery_at,
       s.current_sim_time,
       case
         when t.trip_start_at > s.current_sim_time then 'preparing'
         when t.trip_start_at + make_interval(mins => t.travel_min) > s.current_sim_time then 'in_progress'
         else 'delivered'
       end as status_asof
from timeline t
cross join sim s
