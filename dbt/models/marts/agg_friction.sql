-- Late orders of the day as of the clock, by warehouse and main friction cause.
select
  o.pickup_warehouse_id as warehouse_id,
  w.name as warehouse_name,
  o.primary_friction,
  count(*) as late_orders,
  sum(o.minutes_late) as minutes_late,
  avg(o.minutes_late)::numeric(10,2) as avg_minutes_late
from {{ ref('fct_orders') }} o
join {{ ref('stg_warehouses') }} w on w.warehouse_id = o.pickup_warehouse_id
where o.primary_friction is not null
group by 1, 2, 3
