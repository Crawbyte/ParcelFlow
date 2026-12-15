-- On-time rate by hour of the simulated day, up to the clock (by promised hour).
select
  date_trunc('hour', promised_at) as hour,
  count(*) as orders,
  count(*) filter (where not sla_met) as late_orders,
  avg(case when sla_met then 1 else 0 end)::numeric(10,4) as sla_rate,
  sum(minutes_late) as minutes_late
from {{ ref('fct_orders') }}
group by 1
