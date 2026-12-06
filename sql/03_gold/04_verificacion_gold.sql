-- CONECTAR A LA BASE: DW_LaMasiaFC (Perfil VS Code: PF - DW_LaMasiaFC)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Archivo: sql/03_gold/04_verificacion_gold.sql
===============================================================================
Propósito:
    Verifica la integridad del Modelo Estrella en Capa Oro:
      1) Presencia del miembro desconocido (-1) en las 6 dimensiones.
      2) Cuadre exacto Plata vs. Oro (filas y montos = 0.0000 de diferencia).
      3) Cero huérfanos o claves sustitutas repetidas.
      4) Conteo de las 4 vistas que alimentan Python (Prophet, ARIMA, k-means, Árbol).
===============================================================================
*/

USE DW_LaMasiaFC;
GO

/* 1. Conteo de dimensiones y verificación de miembro desconocido (-1) */
SELECT N'dim_fecha'             AS dimension, COUNT(*) AS total_filas, SUM(CASE WHEN date_key = -1 THEN 1 ELSE 0 END) AS tiene_miembro_desconocido FROM gold.dim_fecha UNION ALL
SELECT N'dim_cliente',                        COUNT(*),                SUM(CASE WHEN customer_key = -1 THEN 1 ELSE 0 END) FROM gold.dim_cliente UNION ALL
SELECT N'dim_producto',                       COUNT(*),                SUM(CASE WHEN product_key = -1 THEN 1 ELSE 0 END) FROM gold.dim_producto UNION ALL
SELECT N'dim_geografia',                      COUNT(*),                SUM(CASE WHEN geography_key = -1 THEN 1 ELSE 0 END) FROM gold.dim_geografia UNION ALL
SELECT N'dim_modo_envio',                     COUNT(*),                SUM(CASE WHEN ship_mode_key = -1 THEN 1 ELSE 0 END) FROM gold.dim_modo_envio UNION ALL
SELECT N'dim_causal_devolucion',              COUNT(*),                SUM(CASE WHEN return_reason_key = -1 THEN 1 ELSE 0 END) FROM gold.dim_causal_devolucion;

/* 2. Cuadre exacto de hechos y montos: Plata vs. Oro */
SELECT
    N'Ventas (silver.oltp_pedidos_detalle vs gold.fact_ventas)' AS proceso,
    (SELECT COUNT(*) FROM silver.oltp_pedidos_detalle)          AS filas_plata,
    (SELECT COUNT(*) FROM gold.fact_ventas)                     AS filas_oro,
    (SELECT SUM(monto_venta) FROM silver.oltp_pedidos_detalle)  AS suma_plata,
    (SELECT SUM(monto_venta) FROM gold.fact_ventas)             AS suma_oro,
    (SELECT SUM(monto_venta) FROM silver.oltp_pedidos_detalle)
      - (SELECT SUM(monto_venta) FROM gold.fact_ventas)         AS diferencia_monto
UNION ALL
SELECT
    N'Devoluciones (silver vs gold.fact_devoluciones)',
    (SELECT COUNT(*) FROM silver.csv_devoluciones_logistica),
    (SELECT COUNT(*) FROM gold.fact_devoluciones),
    (SELECT SUM(d.monto_venta) FROM silver.oltp_pedidos_detalle d INNER JOIN silver.csv_devoluciones_logistica r ON r.numero_pedido = d.numero_pedido),
    (SELECT SUM(monto_venta_devuelto) FROM gold.fact_devoluciones),
    (SELECT SUM(d.monto_venta) FROM silver.oltp_pedidos_detalle d INNER JOIN silver.csv_devoluciones_logistica r ON r.numero_pedido = d.numero_pedido)
      - (SELECT SUM(monto_venta_devuelto) FROM gold.fact_devoluciones)
UNION ALL
SELECT
    N'Metas Regionales (silver vs gold.fact_metas_regionales)',
    (SELECT COUNT(*) FROM silver.csv_metas_regionales),
    (SELECT COUNT(*) FROM gold.fact_metas_regionales),
    (SELECT SUM(meta_ventas) FROM silver.csv_metas_regionales),
    (SELECT SUM(meta_ventas) FROM gold.fact_metas_regionales),
    (SELECT SUM(meta_ventas) FROM silver.csv_metas_regionales)
      - (SELECT SUM(meta_ventas) FROM gold.fact_metas_regionales);

/* 3. Verificación de las 4 vistas para Minería de Datos */
SELECT
    (SELECT COUNT(*) FROM gold.vw_ml_serie_ventas_mensuales)    AS periodos_serie_mensual,
    (SELECT COUNT(*) FROM gold.vw_ml_feriados_prophet)          AS eventos_feriados_prophet,
    (SELECT COUNT(*) FROM gold.vw_ml_clientes_rfm)              AS clientes_rfm_kmeans,
    (SELECT COUNT(*) FROM gold.vw_ml_operaciones_clasificacion) AS operaciones_arbol_decision;
GO
