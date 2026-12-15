-- Fails if any warehouse does not have exactly 60 forecast minutes ahead of the clock.
select w.warehouse_id, count(f.ts) as minutes
from {{ ref('stg_warehouses') }} w
left join {{ ref('fct_forecast_minute') }} f using (warehouse_id)
group by 1
having count(f.ts) <> 60
