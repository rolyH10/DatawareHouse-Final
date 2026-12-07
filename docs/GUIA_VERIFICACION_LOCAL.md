# Guía breve de verificación local

Esta guía contiene comprobaciones de solo lectura para la instancia local. Ejecútalas desde la raíz del repositorio. No reconstruyen el ETL ni vuelven a ejecutar los algoritmos.

## 1. Verificar la conexión a SQL Server

En PowerShell, usando autenticación de Windows y la instancia local `localhost\SB`:

```powershell
sqlcmd -S "localhost\SB" -d "DW_LaMasiaFC" -E -C -Q "SELECT @@SERVERNAME AS servidor, DB_NAME() AS base_datos;"
```

La consulta debe mostrar el servidor y `DW_LaMasiaFC`. Si tu instancia tiene otro nombre, reemplaza `localhost\SB`.

## 2. Comprobar las capas Bronze, Silver y Gold

Consulta conteos de tablas representativas de cada capa:

```sql
SELECT N'bronze.oltp_pedidos_detalle' AS tabla, COUNT_BIG(*) AS filas FROM bronze.oltp_pedidos_detalle
UNION ALL SELECT N'bronze.csv_devoluciones_logistica', COUNT_BIG(*) FROM bronze.csv_devoluciones_logistica
UNION ALL SELECT N'silver.oltp_pedidos_detalle', COUNT_BIG(*) FROM silver.oltp_pedidos_detalle
UNION ALL SELECT N'silver.csv_devoluciones_logistica', COUNT_BIG(*) FROM silver.csv_devoluciones_logistica
UNION ALL SELECT N'gold.fact_ventas', COUNT_BIG(*) FROM gold.fact_ventas
UNION ALL SELECT N'gold.fact_devoluciones', COUNT_BIG(*) FROM gold.fact_devoluciones
UNION ALL SELECT N'gold.fact_metas_regionales', COUNT_BIG(*) FROM gold.fact_metas_regionales;
```

Puedes ejecutar también los verificadores existentes, que consultan controles, calidad e integridad:

```powershell
sqlcmd -S "localhost\SB" -d "DW_LaMasiaFC" -E -C -i "sql\01_bronze\03_verificacion_bronze.sql"
sqlcmd -S "localhost\SB" -d "DW_LaMasiaFC" -E -C -i "sql\02_silver\03_verificacion_silver.sql"
sqlcmd -S "localhost\SB" -d "DW_LaMasiaFC" -E -C -i "sql\03_gold\04_verificacion_gold.sql"
```

Estos archivos son verificaciones; no ejecutes los scripts `02_proc_load_*.sql`, `sql\ejecutar_todo.sql` ni procedimientos `bronze.load_bronze`, `silver.load_silver` o `gold.load_gold` para esta comprobación.

## 3. Consultar los resultados de minería

Los cuatro conjuntos de resultados se guardan en estas tablas Gold. Las consultas permiten comprobar si tienen filas y revisar sus resultados:

```sql
SELECT algoritmo, decision_id, metrica_principal_nombre, metrica_principal_valor, seleccionado_produccion
FROM gold.ml_metricas_modelos
ORDER BY decision_id, algoritmo;

SELECT modelo, tipo_periodo, COUNT_BIG(*) AS registros
FROM gold.ml_pronostico_ventas
GROUP BY modelo, tipo_periodo
ORDER BY modelo, tipo_periodo;

SELECT nombre_segmento, COUNT_BIG(*) AS clientes
FROM gold.ml_segmentos_clientes
GROUP BY nombre_segmento
ORDER BY nombre_segmento;

SELECT particion_datos, nivel_alerta, COUNT_BIG(*) AS operaciones
FROM gold.ml_clasificacion_operaciones
GROUP BY particion_datos, nivel_alerta
ORDER BY particion_datos, nivel_alerta;
```

Las tablas corresponden a métricas comparativas, pronósticos (Prophet/ARIMA y referencia OLS), segmentos de clientes con k-means y clasificación de operaciones con árbol de decisión.

## 4. Verificar la conexión de Power BI

1. Abre [`INF432_PF_LaMasiaFC_Informes.pbix`](../powerbi/INF432_PF_LaMasiaFC_Informes.pbix) en Power BI Desktop.
2. Ve a **Archivo → Opciones y configuración → Configuración de origen de datos** y selecciona el origen de SQL Server. Confirma servidor `localhost\SB` y base `DW_LaMasiaFC`; si son distintos, cambia el origen.
3. Si debes configurarlo desde cero: **Inicio → Obtener datos → SQL Server**, indica esos valores y selecciona el modo **Importar**. Elige únicamente las tablas del esquema `gold`.
4. Pulsa **Actualizar**. La conexión queda comprobada si la actualización termina sin errores y los visuales cargan datos.

Para instrucciones de reconstrucción completa del proyecto, consulta la sección 6 del [README](../README.md). Esta guía se limita a verificar una instalación existente.
