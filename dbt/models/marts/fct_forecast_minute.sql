-- Next-60-minute order forecast per warehouse, as of the simulation clock.
-- forecast = same-hour rate of previous days (seasonal profile) x level factor.
-- level factor = orders seen in the last 120 min / orders the profile expected in those 120 min,
-- shrunk toward 1 with a prior of 20 orders and clamped to [0.5, 2] so a quiet or busy hour
-- scales the profile without dragging the peaks (the old 70/30 blend lagged every rush hour).
-- actual_orders is kept beside it only to show forecast error; it is never used to forecast.
with sim as (
  select current_sim_time, date_trunc('day', current_sim_time) as sim_day from control.sim_time limit 1
),
params as (
  select 20::numeric as prior_orders, 0.5::numeric as min_level, 2::numeric as max_level
),
minutes_ahead as (
  select s.current_sim_time + make_interval(mins => m) as ts
  from sim s cross join generate_series(1, 60) as m
),
recent as (
  select o.pickup_warehouse_id as warehouse_id, count(*)::numeric as recent_orders
  from {{ ref('stg_orders') }} o, sim s
  where o.created_at >= s.current_sim_time - interval '120 minutes'
    and o.created_at < s.current_sim_time
  group by 1
),
history_days as (
  select greatest(count(distinct o.order_date), 1) as n_days
  from {{ ref('stg_orders') }} o, sim s
  where o.created_at < s.sim_day
),
profile as (
  select o.pickup_warehouse_id as warehouse_id,
         extract(hour from o.created_at)::int as hour_of_day,
         count(*)::numeric / (60 * max(h.n_days)) as profile_rate_per_min
  from {{ ref('stg_orders') }} o, sim s, history_days h
  where o.created_at < s.sim_day
  group by 1, 2
),
minutes_back as (
  select s.current_sim_time - make_interval(mins => m) as ts
  from sim s cross join generate_series(1, 120) as m
),
expected_recent as (
  select w.warehouse_id, coalesce(sum(pr.profile_rate_per_min), 0) as expected_orders
  from minutes_back mb
  cross join {{ ref('stg_warehouses') }} w
  left join profile pr on pr.warehouse_id = w.warehouse_id and pr.hour_of_day = extract(hour from mb.ts)::int
  group by 1
),
level as (
  select w.warehouse_id,
         least(greatest((coalesce(r.recent_orders, 0) + p.prior_orders) / (e.expected_orders + p.prior_orders),
                        p.min_level), p.max_level) as level_factor
  from {{ ref('stg_warehouses') }} w
  cross join params p
  left join recent r on r.warehouse_id = w.warehouse_id
  left join expected_recent e on e.warehouse_id = w.warehouse_id
),
actual as (
  select pickup_warehouse_id as warehouse_id, date_trunc('minute', created_at) as ts, count(*) as actual_orders
  from {{ ref('stg_orders') }}
  group by 1, 2
),
grid as (
  select m.ts, w.warehouse_id
  from minutes_ahead m cross join {{ ref('stg_warehouses') }} w
),
scored as (
  select g.ts,
         g.warehouse_id,
         (coalesce(pr.profile_rate_per_min, 0) * l.level_factor)::numeric(10,4) as forecast_orders_per_min,
         coalesce(a.actual_orders, 0) as actual_orders
  from grid g
  join level l on l.warehouse_id = g.warehouse_id
  left join profile pr on pr.warehouse_id = g.warehouse_id and pr.hour_of_day = extract(hour from g.ts)::int
  left join actual a on a.warehouse_id = g.warehouse_id and a.ts = g.ts
)
select ts,
       warehouse_id,
       forecast_orders_per_min,
       sum(forecast_orders_per_min) over (partition by warehouse_id order by ts)::numeric(10,2) as cum_forecast,
       actual_orders,
       sum(actual_orders) over (partition by warehouse_id order by ts) as cum_actual
from scored
