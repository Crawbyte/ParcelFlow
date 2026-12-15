# ParcelFlow — SQL-first last-mile simulator

[![ParcelFlow CI](https://github.com/Crawbyte/ParcelFlow/actions/workflows/ci.yml/badge.svg)](https://github.com/Crawbyte/ParcelFlow/actions/workflows/ci.yml)

**ES** · Simulación de última milla explicable y **SQL-first** con PostgreSQL + dbt, con un tablero web estático. Datos 100% sintéticos, sin NDA.

**EN** · Explainable, **SQL-first** last-mile simulation with PostgreSQL + dbt and a static web dashboard. 100% synthetic data, NDA-free.

---

## Qué es / What it is

3 bodegas (Norte, Centro, Sur), 24 vehículos, una grilla de 10 × 10 km y 7 días de pedidos sintéticos. Un reloj de simulación (`control.sim_time`) define "ahora": todos los modelos de `marts` son vistas que se calculan a esa hora, así que al mover el reloj cambian los pedidos visibles, su estado y los KPIs sin recalcular tablas.

- **KPIs por bodega:** pedidos, % a tiempo (promesa de 30 min), tiempo de preparación, ruta y ciclo, ítems pendientes y uso de capacidad.
- **Eventos operativos:** bodega caída, rutas cerradas y clima lento, con su efecto en preparación y ruta.
- **Pronóstico de 60 minutos:** 70% ritmo de las últimas 2 horas + 30% promedio de la misma hora en los días anteriores, con lo que realmente ocurrió al lado para medir el error.

## Inicio rápido / Quickstart

```bash
make up        # Postgres con datos + dbt build + tablero en http://localhost:8080
make clock HH=17 MM=00   # mover el reloj
make smoke     # pruebas de humo
make web       # regenerar docs/data.json para el tablero
make down      # apagar y borrar el volumen
```

Sin Make: `docker compose up` levanta Postgres, dbt y el tablero. Superset es opcional: `docker compose --profile superset up` (http://localhost:8088, admin/admin, solo para uso local).

Sin Docker: con un Postgres propio y `pip install -r requirements.txt`, corre `psql -f scripts/init/01_schema_and_seed.sql`, luego `dbt build --profiles-dir .` dentro de `dbt/` (variables `DBT_HOST`, `DBT_PORT`, `DBT_USER`, `DBT_PASSWORD`).

## Estructura / Layout

```
scripts/init/01_schema_and_seed.sql   esquema + datos sintéticos deterministas (setseed)
dbt/models/staging/                   limpieza de las tablas raw
dbt/models/marts/                     viajes, pedidos, KPIs, eventos y pronóstico "as of" el reloj
dbt/tests/                            pruebas propias (pronóstico de 60 min, rango de preparación)
scripts/smoke.sh                      pruebas de humo de punta a punta
scripts/export_web.sh                 recorre el día cada 30 min y escribe docs/data.json
docs/                                 tablero web estático (GitHub Pages)
```

## Tablero web / Web dashboard

`docs/index.html` lee `docs/data.json` y muestra el día simulado con un control de hora: KPIs por bodega, eventos activos y el gráfico de pedidos reales contra pronóstico. Para publicarlo en GitHub Pages: Settings → Pages → Deploy from a branch → `main` / `docs`.

## CI

Cada push a `main` y cada pull request siembra Postgres, corre `dbt build` (modelos + 39 pruebas), las pruebas de humo y la exportación del tablero, que queda como artefacto del run.
