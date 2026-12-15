-- Fails if a late order has no friction cause or an on-time order has one.
select order_id from {{ ref('fct_orders') }}
where (not sla_met and primary_friction is null) or (sla_met and primary_friction is not null)
