-- Fails unless the service status mart returns exactly one row.
select count(*) as n from {{ ref('agg_service_status') }} having count(*) <> 1
