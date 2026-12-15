-- One row: overall service health as of the clock.
-- The level uses the worse of two rates: on-time share of orders delivered in the last 60 minutes,
-- and projected on-time share of orders still open (only with 10+ open orders, to avoid noise). normal >= 90%, at_risk 80-90%, critical < 80%.
with sim as (
  select current_sim_time from control.sim_time limit 1
), o as (
  select o.*, s.current_sim_time from {{ ref('fct_orders') }} o cross join sim s
), totals as (
  select
    max(current_sim_time) as current_sim_time,
    count(*) as orders_today,
    count(*) filter (where status_asof = 'delivered') as delivered_orders,
    count(*) filter (where status_asof <> 'delivered') as open_orders,
    avg(case when sla_met then 1 else 0 end) filter (where status_asof = 'delivered') as sla_rate_today,
    avg(case when sla_met then 1 else 0 end)
      filter (where status_asof = 'delivered' and expected_delivery_at > current_sim_time - interval '60 minutes') as sla_rate_last_60m,
    count(*) filter (where status_asof <> 'delivered' and not sla_met) as open_orders_at_risk,
    avg(cycle_min) filter (where status_asof = 'delivered') as cycle_min_avg,
    avg(case when sla_met then 1 else 0 end) filter (where status_asof <> 'delivered') as projected_sla_open
  from o
), scored as (
  select t.*,
         case
           when t.open_orders < 10 or t.projected_sla_open is null then coalesce(t.sla_rate_last_60m, t.sla_rate_today)
           when t.sla_rate_last_60m is null then t.projected_sla_open
           when t.projected_sla_open is null then t.sla_rate_last_60m
           else least(t.sla_rate_last_60m, t.projected_sla_open)
         end as service_rate
  from totals t
), worst as (
  -- lowest on-time share counting open orders by their expected delivery
  select w.name as warehouse_name, avg(case when o.sla_met then 1 else 0 end) as sla_rate
  from o
  join {{ ref('stg_warehouses') }} w on w.warehouse_id = o.pickup_warehouse_id
  group by w.warehouse_id, w.name
  order by 2, w.warehouse_id
  limit 1
), top_friction as (
  select primary_friction, count(*) as late_orders, sum(minutes_late) as minutes_late
  from o
  where primary_friction is not null
    and expected_delivery_at > current_sim_time - interval '60 minutes'
  group by 1
  order by 3 desc, 1
  limit 1
), active_events as (
  select count(*) as n from {{ ref('fct_events_active') }} where is_active
)
select
  t.current_sim_time,
  t.orders_today,
  t.delivered_orders,
  t.open_orders,
  t.open_orders_at_risk,
  t.sla_rate_today::numeric(10,4) as sla_rate_today,
  t.sla_rate_last_60m::numeric(10,4) as sla_rate_last_60m,
  t.projected_sla_open::numeric(10,4) as projected_sla_open,
  t.cycle_min_avg::numeric(10,2) as cycle_min_avg,
  t.service_rate::numeric(10,4) as service_rate,
  case
    when t.service_rate is null then 'no_data'
    when t.service_rate >= 0.90 then 'normal'
    when t.service_rate >= 0.80 then 'at_risk'
    else 'critical'
  end as service_level,
  w.warehouse_name as worst_warehouse,
  w.sla_rate::numeric(10,4) as worst_warehouse_sla,
  f.primary_friction as top_friction_last_60m,
  f.minutes_late as top_friction_minutes_last_60m,
  e.n as active_events
from scored t
left join worst w on true
left join top_friction f on true
cross join active_events e
