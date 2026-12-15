-- Vehicle KPIs as of the simulation clock (vehicles with no orders yet show zeros).
with vt as (
  select * from {{ ref('fct_vehicle_trips') }}
)
select v.vehicle_id,
       v.warehouse_id,
       count(vt.order_id) as orders_today,
       avg(vt.travel_min)::numeric(10,2) as avg_route_min,
       avg(vt.total_prep_min)::numeric(10,2) as avg_prep_min,
       bool_or(vt.status_asof = 'in_progress') is true as is_en_route
from {{ ref('stg_vehicles') }} v
left join vt on vt.vehicle_id = v.vehicle_id
group by 1, 2
