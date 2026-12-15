select
g.cell_id,
g.x,
g.y,
g.cell_status,
coalesce(p.population, 0) as population
from raw.raw_grid g
left join raw.raw_population p on p.cell_id = g.cell_id
