-- Warehouse KPIs as of the simulation clock.
with o as (
  select * from {{ ref('fct_orders') }}
), cap as (
  select warehouse_id, sum(capacity) as nominal_capacity
  from {{ ref('stg_vehicles') }}
  group by 1
), kpis as (
  select pickup_warehouse_id as warehouse_id,
         count(*) as orders_today,
         count(*) filter (where created_at > current_sim_time - interval '60 minutes') as orders_last_60m,
         count(*) filter (where status_asof = 'delivered') as delivered_orders,
         avg(total_prep_min)::numeric(10,2) as prep_min_avg,
         avg(travel_min)::numeric(10,2) as route_min_avg,
         avg(cycle_min) filter (where status_asof = 'delivered')::numeric(10,2) as cycle_min_avg,
         avg(case when sla_met then 1 else 0 end) filter (where status_asof = 'delivered')::numeric(10,4) as sla_rate,
         coalesce(sum(items) filter (where status_asof <> 'delivered'), 0) as pending_items
  from (select o.*, s.current_sim_time from o cross join control.sim_time s) x
  group by 1
)
select w.warehouse_id,
       w.name as warehouse_name,
       coalesce(k.orders_today, 0) as orders_today,
       coalesce(k.orders_last_60m, 0) as orders_last_60m,
       coalesce(k.delivered_orders, 0) as delivered_orders,
       k.prep_min_avg,
       k.route_min_avg,
       k.cycle_min_avg,
       k.sla_rate,
       coalesce(k.pending_items, 0) as pending_items,
       c.nominal_capacity,
       (coalesce(k.pending_items, 0)::numeric / nullif(c.nominal_capacity, 0))::numeric(10,4) as utilization
from {{ ref('stg_warehouses') }} w
join cap c using (warehouse_id)
left join kpis k using (warehouse_id)
