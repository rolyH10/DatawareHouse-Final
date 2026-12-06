-- CONECTAR A LA BASE: DW_LaMasiaFC (Perfil VS Code: PF - DW_LaMasiaFC)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Archivo: sql/03_gold/03_vistas_mineria_gold.sql
===============================================================================
Propósito (Requisitos R5 y R6):
    Expone las vistas analíticas en la Capa Oro que alimentan exclusivamente
    a los 4 algoritmos de Minería de Datos en Python:
      1. gold.vw_ml_serie_ventas_mensuales      -> Prophet y ARIMA (48 meses)
      2. gold.vw_ml_feriados_prophet            -> Eventos/feriados para Prophet
      3. gold.vw_ml_clientes_rfm                -> k-means (793 clientes)
      4. gold.vw_ml_operaciones_clasificacion   -> Árbol de Decisión (9,993 ops)
===============================================================================
*/

USE DW_LaMasiaFC;
GO

/* 1. Serie temporal mensual continua (48 meses: 2015-01-01 a 2018-12-01) */
CREATE OR ALTER VIEW gold.vw_ml_serie_ventas_mensuales
AS
SELECT
    DATEFROMPARTS(df.anio, df.mes, 1)           AS ds,
    df.anio * 10000 + df.mes * 100 + 1          AS month_date_key,
    df.anio,
    df.mes,
    df.anio_mes,
    SUM(fv.monto_venta)                         AS y,
    COUNT(DISTINCT fv.numero_pedido)            AS total_pedidos,
    SUM(fv.cantidad)                            AS total_unidades,
    SUM(fv.utilidad)                            AS total_utilidad,
    AVG(fv.porcentaje_descuento)                AS descuento_promedio
FROM gold.fact_ventas fv
    INNER JOIN gold.dim_fecha df ON df.date_key = fv.order_date_key
GROUP BY df.anio, df.mes, df.anio_mes;
GO

/* 2. Calendario de feriados y eventos comerciales desde Capa Oro para Prophet
      Nota: como la serie es mensual (MS), agrupamos campañas colineales del mismo
      ciclo comercial (Black Friday / Cyber Monday en noviembre y Navidad en diciembre)
      para evitar colinealidad cuando Cyber Monday cae a inicios de diciembre. */
CREATE OR ALTER VIEW gold.vw_ml_feriados_prophet
AS
SELECT DISTINCT
    CASE
        WHEN nombre_evento = N'Cyber Monday' THEN DATEFROMPARTS(anio, 11, 1)
        ELSE DATEFROMPARTS(anio, mes, 1)
    END AS ds,
    CASE
        WHEN nombre_evento IN (N'Thanksgiving', N'Black Friday', N'Cyber Monday') THEN N'Temporada Black Friday'
        WHEN nombre_evento IN (N'Christmas Eve Rush', N'Christmas Day') THEN N'Temporada Navidena'
        ELSE nombre_evento
    END AS holiday,
    0 AS lower_window,
    0 AS upper_window
FROM gold.dim_fecha
WHERE es_feriado_comercial = 1
  AND date_key > 0;
GO

/* 3. Matriz RFM y rentabilidad por cliente para segmentación con k-means (D2) */
CREATE OR ALTER VIEW gold.vw_ml_clientes_rfm
AS
WITH max_fecha AS (
    SELECT MAX(df.fecha) AS fecha_corte
    FROM gold.fact_ventas fv
        INNER JOIN gold.dim_fecha df ON df.date_key = fv.order_date_key
)
SELECT
    dc.customer_key,
    dc.codigo_cliente,
    dc.segmento                                                     AS segmento_corporativo,
    DATEDIFF(DAY, MAX(df.fecha), (SELECT fecha_corte FROM max_fecha)) AS recencia_dias,
    COUNT(DISTINCT fv.numero_pedido)                                AS frecuencia_pedidos,
    SUM(fv.cantidad)                                                AS unidades_totales,
    SUM(fv.monto_venta)                                             AS monto_total_ventas,
    CAST(SUM(fv.monto_venta) / NULLIF(COUNT(DISTINCT fv.numero_pedido), 0) AS DECIMAL(12,4)) AS ticket_promedio_pedido,
    SUM(fv.utilidad)                                                AS utilidad_total,
    AVG(fv.porcentaje_descuento)                                    AS descuento_promedio,
    AVG(CAST(fv.fue_devuelto AS DECIMAL(8,4)))                      AS tasa_lineas_devueltas
FROM gold.fact_ventas fv
    INNER JOIN gold.dim_cliente dc ON dc.customer_key = fv.customer_key
    INNER JOIN gold.dim_fecha df   ON df.date_key     = fv.order_date_key
WHERE dc.customer_key > 0
GROUP BY dc.customer_key, dc.codigo_cliente, dc.segmento;
GO

/* 4. Dataset supervisado de operaciones para Árbol de Decisión (D3)
      Atributos conocidos ANTES de aprobar/despachar el pedido -> predice
      si la operación terminará en pérdida o devolución (y = 1 vs. y = 0). */
CREATE OR ALTER VIEW gold.vw_ml_operaciones_clasificacion
AS
SELECT
    fv.linea_id,
    fv.numero_pedido,
    fv.order_date_key,
    fv.customer_key,
    fv.product_key,
    fv.geography_key,
    fv.cantidad,
    fv.precio_unitario_lista_est,
    fv.porcentaje_descuento,
    dm.dias_sla_objetivo,
    df.mes                                          AS mes_pedido,
    df.trimestre                                    AS trimestre_pedido,
    CAST(df.es_fin_de_semana AS INT)                AS es_fin_de_semana,
    dp.categoria,
    dp.subcategoria,
    dp.precio_referencia,
    dc.segmento                                     AS segmento_cliente,
    dg.region,
    dm.modo_envio,
    CAST(fv.es_operacion_deficitaria AS INT)        AS y
FROM gold.fact_ventas fv
    INNER JOIN gold.dim_fecha df        ON df.date_key      = fv.order_date_key
    INNER JOIN gold.dim_producto dp     ON dp.product_key   = fv.product_key
    INNER JOIN gold.dim_cliente dc      ON dc.customer_key  = fv.customer_key
    INNER JOIN gold.dim_geografia dg    ON dg.geography_key = fv.geography_key
    INNER JOIN gold.dim_modo_envio dm   ON dm.ship_mode_key = fv.ship_mode_key;
GO

PRINT '>> Las 4 vistas de minería en Capa Oro fueron creadas correctamente.';
GO
