-- Every event with its effect rules and whether it is active at the simulation clock.
with sim as (
  select current_sim_time from control.sim_time limit 1
)
select
  e.event_id,
  e.event_type,
  e.severity,
  e.starts_at,
  e.ends_at,
  e.affected_warehouse_id,
  e.affected_cells,
  s.current_sim_time,
  (s.current_sim_time >= e.starts_at and s.current_sim_time < e.ends_at) as is_active,
  (e.starts_at <= s.current_sim_time) as is_known,
  case when e.event_type = 'weather_slowdown' then
    case e.severity when 'low' then 1.10 when 'medium' then 1.25 when 'high' then 1.40 end
  else 1.00 end::numeric as weather_multiplier,
  case when e.event_type = 'route_closed' then
    case e.severity when 'low' then 10 when 'medium' then 20 when 'high' then 30 end
  else 0 end as route_penalty_min,
  case when e.event_type = 'depot_down' then
    case e.severity when 'low' then 10 when 'medium' then 20 when 'high' then 40 end
  else 0 end as depot_prep_penalty_min
from {{ ref('stg_events') }} e
cross join sim s
