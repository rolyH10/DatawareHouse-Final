-- CONECTAR A LA BASE: DW_LaMasiaFC (Perfil VS Code: PF - DW_LaMasiaFC)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Archivo: sql/04_consultas/01_consultas_olap_y_ventana.sql
===============================================================================
Propósito (Requisito R5 y Rúbrica Criterio 4):
    Contiene 6 consultas analíticas sobre la Capa Oro que responden preguntas
    directas de la Matriz de Decisiones (D1, D2 y D3), empleando operaciones
    OLAP (ROLLUP y CUBE con GROUPING) y funciones de ventana (LAG, AVG OVER,
    DENSE_RANK y SUM OVER acumulado para Pareto).
===============================================================================
*/

USE DW_LaMasiaFC;
GO

/* ===========================================================================
   CONSULTA C1 — Operación OLAP ROLLUP (Apoya Decisión D1: Abastecimiento)
   Pregunta: ¿Cómo se distribuyen las ventas, unidades y utilidad con subtotales
             jerárquicos por Región -> Categoría -> Total General?
   =========================================================================== */
SELECT
    CASE WHEN GROUPING(dg.region) = 1 THEN N'TOTAL GENERAL' ELSE dg.region END          AS region,
    CASE WHEN GROUPING(dg.region) = 1 THEN N'Todas las categorías'
         WHEN GROUPING(dp.categoria) = 1 THEN N'Subtotal ' + dg.region
         ELSE dp.categoria
    END                                                                                 AS categoria,
    COUNT(DISTINCT fv.numero_pedido)                                                    AS pedidos,
    SUM(fv.cantidad)                                                                    AS unidades_vendidas,
    CAST(SUM(fv.monto_venta) AS DECIMAL(14, 2))                                         AS ventas_totales,
    CAST(SUM(fv.utilidad) AS DECIMAL(14, 2))                                            AS utilidad_total,
    CAST(SUM(fv.utilidad) * 100.0 / NULLIF(SUM(fv.monto_venta), 0) AS DECIMAL(6, 2))    AS margen_pct
FROM gold.fact_ventas fv
    INNER JOIN gold.dim_geografia dg ON dg.geography_key = fv.geography_key
    INNER JOIN gold.dim_producto dp  ON dp.product_key   = fv.product_key
GROUP BY ROLLUP (dg.region, dp.categoria)
ORDER BY GROUPING(dg.region), dg.region, GROUPING(dp.categoria), ventas_totales DESC;
GO

/* ===========================================================================
   CONSULTA C2 — Funciones de Ventana LAG y Media Móvil (Apoya Decisión D1)
   Pregunta: ¿Cuál es la variación mensual (MoM %), la variación interanual
             (YoY %) y el promedio móvil trimestral de las ventas mensuales?
   =========================================================================== */
WITH serie_mensual AS (
    SELECT
        df.anio,
        df.mes,
        df.anio_mes,
        CAST(SUM(fv.monto_venta) AS DECIMAL(14, 2)) AS ventas_mes
    FROM gold.fact_ventas fv
        INNER JOIN gold.dim_fecha df ON df.date_key = fv.order_date_key
    GROUP BY df.anio, df.mes, df.anio_mes
)
SELECT
    anio_mes,
    ventas_mes,
    LAG(ventas_mes, 1)  OVER (ORDER BY anio, mes) AS ventas_mes_anterior,
    CAST(
        (ventas_mes - LAG(ventas_mes, 1) OVER (ORDER BY anio, mes)) * 100.0
        / NULLIF(LAG(ventas_mes, 1) OVER (ORDER BY anio, mes), 0)
        AS DECIMAL(8, 2)
    ) AS variacion_mom_pct,
    LAG(ventas_mes, 12) OVER (ORDER BY anio, mes) AS ventas_mismo_mes_anio_ant,
    CAST(
        (ventas_mes - LAG(ventas_mes, 12) OVER (ORDER BY anio, mes)) * 100.0
        / NULLIF(LAG(ventas_mes, 12) OVER (ORDER BY anio, mes), 0)
        AS DECIMAL(8, 2)
    ) AS variacion_yoy_pct,
    CAST(
        AVG(ventas_mes) OVER (ORDER BY anio, mes ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)
        AS DECIMAL(14, 2)
    ) AS media_movil_3m
FROM serie_mensual
ORDER BY anio, mes;
GO

/* ===========================================================================
   CONSULTA C3 — Operación OLAP CUBE multidimensional (Apoya Decisiones D2 y D3)
   Pregunta: ¿Cómo cruzan el Segmento de Cliente y el Modo de Envío en ventas,
             tasa de atraso SLA y devoluciones en todas sus combinaciones?
   =========================================================================== */
SELECT
    CASE WHEN GROUPING(dc.segmento) = 1 THEN N'[Todos los Segmentos]' ELSE dc.segmento END   AS segmento_cliente,
    CASE WHEN GROUPING(dm.modo_envio) = 1 THEN N'[Todos los Envíos]'  ELSE dm.modo_envio END AS modo_envio,
    COUNT(*)                                                                                 AS lineas_operacion,
    CAST(SUM(fv.monto_venta) AS DECIMAL(14, 2))                                              AS ventas_totales,
    CAST(AVG(CAST(fv.entrega_tardia_sla AS DECIMAL(8,4))) * 100.0 AS DECIMAL(6, 2))          AS pct_atraso_sla,
    CAST(AVG(CAST(fv.fue_devuelto AS DECIMAL(8,4))) * 100.0 AS DECIMAL(6, 2))                AS pct_devolucion
FROM gold.fact_ventas fv
    INNER JOIN gold.dim_cliente dc    ON dc.customer_key  = fv.customer_key
    INNER JOIN gold.dim_modo_envio dm ON dm.ship_mode_key = fv.ship_mode_key
GROUP BY CUBE (dc.segmento, dm.modo_envio)
ORDER BY GROUPING(dc.segmento), dc.segmento, GROUPING(dm.modo_envio), ventas_totales DESC;
GO

/* ===========================================================================
   CONSULTA C4 — Funciones de Ventana DENSE_RANK y Pareto Acumulado (Apoya D2)
   Pregunta: ¿Quiénes son los Top 15 clientes de mayor facturación dentro de su
             segmento y qué porcentaje acumulado representan (curva de Pareto)?
   =========================================================================== */
WITH ventas_cliente AS (
    SELECT
        dc.codigo_cliente,
        dc.segmento,
        COUNT(DISTINCT fv.numero_pedido)            AS pedidos,
        CAST(SUM(fv.monto_venta) AS DECIMAL(14, 2)) AS ventas_cliente,
        CAST(SUM(fv.utilidad) AS DECIMAL(14, 2))    AS utilidad_cliente
    FROM gold.fact_ventas fv
        INNER JOIN gold.dim_cliente dc ON dc.customer_key = fv.customer_key
    GROUP BY dc.codigo_cliente, dc.segmento
),
ranking_pareto AS (
    SELECT
        codigo_cliente,
        segmento,
        pedidos,
        ventas_cliente,
        utilidad_cliente,
        DENSE_RANK() OVER (PARTITION BY segmento ORDER BY ventas_cliente DESC) AS ranking_en_segmento,
        DENSE_RANK() OVER (ORDER BY ventas_cliente DESC)                       AS ranking_global,
        CAST(
            SUM(ventas_cliente) OVER (ORDER BY ventas_cliente DESC ROWS UNBOUNDED PRECEDING) * 100.0
            / SUM(ventas_cliente) OVER ()
            AS DECIMAL(6, 2)
        ) AS pct_acumulado_pareto
    FROM ventas_cliente
)
SELECT TOP 15 *
FROM ranking_pareto
ORDER BY ranking_global;
GO

/* ===========================================================================
   CONSULTA C5 — Análisis de Umbral de Descuento y Erosión de Margen (Apoya D3)
   Pregunta: ¿A partir de qué tramo de descuento las subcategorías entran en
             pérdida neta y concentran las operaciones deficitarias?
   =========================================================================== */
WITH tramos_descuento AS (
    SELECT
        dp.categoria,
        dp.subcategoria,
        CASE
            WHEN fv.porcentaje_descuento = 0              THEN N'1. Sin descuento (0%)'
            WHEN fv.porcentaje_descuento <= 0.20          THEN N'2. Bajo (1% - 20%)'
            WHEN fv.porcentaje_descuento <= 0.40          THEN N'3. Medio (21% - 40%)'
            ELSE                                               N'4. Alto (> 40%)'
        END AS banda_descuento,
        fv.monto_venta,
        fv.utilidad,
        CAST(fv.es_operacion_deficitaria AS INT) AS es_deficitaria
    FROM gold.fact_ventas fv
        INNER JOIN gold.dim_producto dp ON dp.product_key = fv.product_key
)
SELECT
    banda_descuento,
    COUNT(*)                                                                        AS operaciones,
    CAST(SUM(monto_venta) AS DECIMAL(14, 2))                                        AS ventas_totales,
    CAST(SUM(utilidad) AS DECIMAL(14, 2))                                           AS utilidad_neta,
    CAST(SUM(utilidad) * 100.0 / NULLIF(SUM(monto_venta), 0) AS DECIMAL(6, 2))      AS margen_neto_pct,
    SUM(es_deficitaria)                                                             AS operaciones_deficitarias,
    CAST(AVG(CAST(es_deficitaria AS DECIMAL(8,4))) * 100.0 AS DECIMAL(6, 2))        AS tasa_deficitaria_pct,
    CAST(
        SUM(es_deficitaria) * 100.0 / NULLIF(SUM(SUM(es_deficitaria)) OVER (), 0)
        AS DECIMAL(6, 2)
    ) AS participacion_en_total_deficitarias_pct
FROM tramos_descuento
GROUP BY banda_descuento
ORDER BY banda_descuento;
GO

/* ===========================================================================
   CONSULTA C6 — Cumplimiento Presupuestario Regional con Ranking Anual (Apoya D1/D2)
   Pregunta: ¿Qué gerencias regionales superan o incumplen sus metas anuales y
             cuál es su posición relativa cada año?
   =========================================================================== */
SELECT
    df.anio,
    fm.region,
    fm.codigo_gerente,
    CAST(SUM(fm.meta_ventas) AS DECIMAL(14, 2))         AS meta_anual,
    CAST(SUM(fm.ventas_reales_mes) AS DECIMAL(14, 2))   AS ventas_reales_anual,
    CAST(SUM(fm.variacion_vs_meta) AS DECIMAL(14, 2))   AS brecha_anual,
    CAST(SUM(fm.ventas_reales_mes) * 100.0 / NULLIF(SUM(fm.meta_ventas), 0) AS DECIMAL(6, 2)) AS cumplimiento_pct,
    RANK() OVER (
        PARTITION BY df.anio
        ORDER BY SUM(fm.ventas_reales_mes) / NULLIF(SUM(fm.meta_ventas), 0) DESC
    ) AS ranking_cumplimiento_anual
FROM gold.fact_metas_regionales fm
    INNER JOIN gold.dim_fecha df ON df.date_key = fm.month_date_key
GROUP BY df.anio, fm.region, fm.codigo_gerente
ORDER BY df.anio, ranking_cumplimiento_anual;
GO
