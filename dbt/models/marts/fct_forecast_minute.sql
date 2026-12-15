-- Next-60-minute order forecast per warehouse, as of the simulation clock.
-- forecast = alpha * recent rate (last 120 min) + (1 - alpha) * same-hour rate of previous days.
-- actual_orders is kept beside it only to show forecast error; it is never used to forecast.
with sim as (
  select current_sim_time, date_trunc('day', current_sim_time) as sim_day from control.sim_time limit 1
),
params as (
  select 0.7::numeric as alpha
),
minutes_ahead as (
  select s.current_sim_time + make_interval(mins => m) as ts
  from sim s cross join generate_series(1, 60) as m
),
recent as (
  select o.pickup_warehouse_id as warehouse_id, count(*)::numeric / 120 as recent_rate_per_min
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
         (p.alpha * coalesce(r.recent_rate_per_min, 0)
          + (1 - p.alpha) * coalesce(pr.profile_rate_per_min, 0))::numeric(10,4) as forecast_orders_per_min,
         coalesce(a.actual_orders, 0) as actual_orders
  from grid g
  cross join params p
  left join recent r on r.warehouse_id = g.warehouse_id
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
