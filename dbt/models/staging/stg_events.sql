select
  event_id,
  event_type,
  severity,
  starts_at,
  ends_at,
  affected_warehouse_id,
  affected_cells
from raw.raw_events
