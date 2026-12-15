select
  order_id,
  created_at,
  created_at::date as order_date,
  pickup_warehouse_id,
  dropoff_cell_id,
  items,
  promised_at,
  extract(hour from created_at)::int * 60 + extract(minute from created_at)::int as minute_of_day
from raw.raw_orders
