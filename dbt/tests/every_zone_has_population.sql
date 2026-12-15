-- Every delivery zone needs residents, since orders are dropped off in proportion to population.
select cell_id, population
from {{ ref('stg_grid') }}
where population <= 0
