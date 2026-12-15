-- Population, demand and on-time rate by drop-off zone (grid cell) for the day as of the clock.
select
  g.cell_id,
  g.x,
  g.y,
  g.population,
  count(o.order_id) as orders,
  (count(o.order_id) * 1000.0 / nullif(g.population, 0))::numeric(10,2) as orders_per_1k,
  count(o.order_id) filter (where not o.sla_met) as late_orders,
  (avg(case when o.sla_met then 0 else 1 end))::numeric(10,4) as late_rate,
  coalesce(sum(o.minutes_late), 0) as minutes_late
from {{ ref('stg_grid') }} g
left join {{ ref('fct_orders') }} o on o.dropoff_cell_id = g.cell_id
group by 1, 2, 3, 4
