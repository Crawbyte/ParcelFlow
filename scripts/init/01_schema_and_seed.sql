-- ParcelFlow: schema + deterministic synthetic seed (SQL-first).
-- 7 days of order history (2024-12-26 .. 2025-01-01); the simulated day is 2025-01-01.
-- setseed() makes every run produce the same data, so KPIs, tests and the web demo are reproducible.

SELECT setseed(0.42);

CREATE SCHEMA IF NOT EXISTS raw;
CREATE SCHEMA IF NOT EXISTS control;

-- Simulation clock (default 09:00 on the simulated day)
CREATE TABLE IF NOT EXISTS control.sim_time (
  current_sim_time TIMESTAMP NOT NULL
);
TRUNCATE control.sim_time;
INSERT INTO control.sim_time VALUES ('2025-01-01 09:00:00');

-- Warehouses on a 10x10 km grid (lon = x, lat = y)
CREATE TABLE IF NOT EXISTS raw.raw_warehouses (
  warehouse_id INT PRIMARY KEY,
  name TEXT NOT NULL,
  lat NUMERIC NOT NULL,
  lon NUMERIC NOT NULL,
  status TEXT NOT NULL
);
TRUNCATE raw.raw_warehouses CASCADE;
INSERT INTO raw.raw_warehouses (warehouse_id, name, lat, lon, status) VALUES
  (1, 'Norte',  3, 0, 'active'),
  (2, 'Centro', 0, 0, 'active'),
  (3, 'Sur',   -3, 0, 'active');

CREATE TABLE IF NOT EXISTS raw.raw_grid (
  cell_id INT PRIMARY KEY,
  x INT NOT NULL,
  y INT NOT NULL,
  cell_status TEXT NOT NULL
);
TRUNCATE raw.raw_grid;
INSERT INTO raw.raw_grid (cell_id, x, y, cell_status)
SELECT row_number() OVER (ORDER BY x, y)::int, x, y, 'open'
FROM generate_series(-5, 4) AS x
CROSS JOIN generate_series(-5, 4) AS y;

-- Simulated residents per 1 km cell: a dense downtown near Centro, a residential area to the
-- north-west and another to the south-east, plus a small fixed texture. Orders are dropped off
-- in proportion to population, so demand follows where people live.
CREATE TABLE IF NOT EXISTS raw.raw_population (
  cell_id INT PRIMARY KEY,
  population INT NOT NULL
);
TRUNCATE raw.raw_population;
INSERT INTO raw.raw_population (cell_id, population)
SELECT cell_id,
       round(300
             + 4200 * exp(-((x + 0.5 - 0.5)^2 + (y + 0.5 - 0.5)^2) / 6)
             + 2600 * exp(-((x + 0.5 + 2.5)^2 + (y + 0.5 - 3)^2) / 3)
             + 2000 * exp(-((x + 0.5 - 3)^2 + (y + 0.5 + 3)^2) / 3)
             + 15 * (((x * 37 + y * 101) % 17 + 17) % 17))::int
FROM raw.raw_grid;

CREATE TABLE IF NOT EXISTS raw.raw_vehicles (
  vehicle_id INT PRIMARY KEY,
  warehouse_id INT NOT NULL,
  capacity INT NOT NULL,
  base_speed_kmh INT NOT NULL,
  status TEXT NOT NULL
);
TRUNCATE raw.raw_vehicles;
INSERT INTO raw.raw_vehicles (vehicle_id, warehouse_id, capacity, base_speed_kmh, status)
SELECT (w.warehouse_id - 1) * 8 + v, w.warehouse_id, 10, 30, 'active'
FROM raw.raw_warehouses w
CROSS JOIN generate_series(1, 8) AS v;

-- Orders: minute granularity, morning and afternoon peaks, ~20% thinning, drop-off by population.
-- Only creation facts live here; delivery status is computed "as of" the sim clock in dbt.
CREATE TABLE IF NOT EXISTS raw.raw_orders (
  order_id BIGSERIAL PRIMARY KEY,
  created_at TIMESTAMP NOT NULL,
  pickup_warehouse_id INT NOT NULL,
  dropoff_cell_id INT NOT NULL,
  items INT NOT NULL,
  promised_at TIMESTAMP NOT NULL
);
TRUNCATE raw.raw_orders RESTART IDENTITY;

WITH minutes AS (
  SELECT generate_series(TIMESTAMP '2024-12-26 00:00', TIMESTAMP '2025-01-01 23:59', INTERVAL '1 minute') AS created_at
), weighted AS (
  SELECT created_at,
         CASE
           WHEN EXTRACT(HOUR FROM created_at) BETWEEN 8 AND 9   THEN 5
           WHEN EXTRACT(HOUR FROM created_at) BETWEEN 16 AND 17 THEN 4
           WHEN EXTRACT(HOUR FROM created_at) BETWEEN 10 AND 15 THEN 2
           WHEN EXTRACT(HOUR FROM created_at) BETWEEN 7 AND 21  THEN 1
           ELSE 0
         END AS weight
  FROM minutes
), draws AS (
  SELECT w.created_at, k
  FROM weighted w
  CROSS JOIN LATERAL generate_series(1, w.weight) AS k
  WHERE random() < 0.2
), draws_r AS (
  SELECT created_at, k, random() AS r_wh, random() AS r_cell, random() AS r_items
  FROM draws
), pop AS (
  SELECT cell_id,
         (sum(population) OVER (ORDER BY cell_id) - population)::float8 / sum(population) OVER () AS lo,
         sum(population) OVER (ORDER BY cell_id)::float8 / sum(population) OVER () AS hi
  FROM raw.raw_population
)
INSERT INTO raw.raw_orders (created_at, pickup_warehouse_id, dropoff_cell_id, items, promised_at)
SELECT d.created_at,
       (1 + floor(d.r_wh * 3))::int,
       p.cell_id,
       (1 + floor(d.r_items * 5))::int,
       d.created_at + INTERVAL '30 minutes'
FROM draws_r d
JOIN pop p ON d.r_cell >= p.lo AND d.r_cell < p.hi
ORDER BY d.created_at, d.k;

CREATE INDEX IF NOT EXISTS raw_orders_created_at_idx ON raw.raw_orders (created_at);
CREATE INDEX IF NOT EXISTS raw_orders_wh_created_idx ON raw.raw_orders (pickup_warehouse_id, created_at);

-- Operational events on the simulated day. Types and severities match the dbt rules in fct_events_active.
CREATE TABLE IF NOT EXISTS raw.raw_events (
  event_id INT PRIMARY KEY,
  event_type TEXT NOT NULL,
  severity TEXT NOT NULL,
  starts_at TIMESTAMP NOT NULL,
  ends_at TIMESTAMP NOT NULL,
  affected_warehouse_id INT NULL,
  affected_cells INT[] NULL
);
TRUNCATE raw.raw_events;
INSERT INTO raw.raw_events VALUES
  (1, 'depot_down',       'high',   '2025-01-01 08:30', '2025-01-01 09:15', 3,    NULL),
  (2, 'route_closed',     'medium', '2025-01-01 10:00', '2025-01-01 11:30', NULL, ARRAY[1,2,3,11,12,13,21,22,23]),
  (3, 'weather_slowdown', 'medium', '2025-01-01 16:00', '2025-01-01 18:00', NULL, NULL);

ANALYZE;
