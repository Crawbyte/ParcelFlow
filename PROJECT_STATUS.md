# Estado del proyecto

Actualizado: 15 de diciembre de 2026.

## Funciona
- Seed SQL determinista (7 días de historia, `setseed`) y reproducible entre corridas.
- `dbt build`: 15 modelos y 40 pruebas en verde contra Postgres 16.
- Pruebas de humo: conexión, datos, columnas de KPI y que el pronóstico y los pedidos se muevan con el reloj.
- Tablero web estático en `docs/` generado desde los marts, con estado general del servicio (semáforo y franja del día) y puntos críticos de fricción por causa, bodega, zona y hora, y mapa de calor de población simulada.
- CI sin Docker: Postgres como servicio de GitHub Actions, dbt con pip.

## Corregido en esta versión
- El pronóstico llegaba tarde a cada hora punta (error de 40,7% de los pedidos en el día); ahora sigue el perfil por hora ajustado por el ritmo reciente (12,5%).
- `stg_events` leía columnas que no existían en `raw.raw_events`; dbt fallaba y 5 de 11 modelos no se creaban.
- Los esquemas quedaban como `marts_marts` y `marts_staging`; ahora son `marts` y `staging`.
- `fct_vehicle_trips` duplicaba cada pedido por cada evento (join sin condición) y podía dar tiempos de preparación negativos.
- Los KPIs incluían pedidos futuros respecto del reloj; ahora solo cuentan pedidos creados hasta "ahora".
- El pronóstico usaba una base fija de 1 pedido por minuto y el mismo día como historia; ahora usa días anteriores.
- `% a tiempo` usaba 45 minutos fijos; ahora compara contra la promesa de 30 minutos del pedido.
- dbt arrancaba antes de que Postgres terminara de sembrar; ahora espera un healthcheck por TCP.
- El CI llamaba `dbt dbt run` y buscaba una columna que no existía en la prueba de humo.
- Se quitaron los CSV vacíos y `make seed`, que vaciaba las tablas al cargarlos.

## Pendiente
- Superset: el export del dashboard está vacío, así que abre sin gráficos. El tablero web lo reemplaza para la demo.
- La asignación de vehículos es round-robin y no respeta capacidad ni disponibilidad.
- `docker compose` no se probó en esta revisión (sí la configuración); el flujo sin Docker sí.
