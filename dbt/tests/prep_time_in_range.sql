-- Fails if the deterministic prep time falls outside 5..15 minutes.
select order_id, prep_min from {{ ref('fct_vehicle_trips') }} where prep_min not between 5 and 15
