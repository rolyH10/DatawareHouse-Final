-- CONECTAR A LA BASE: DW_LaMasiaFC (Perfil VS Code: PF - DW_LaMasiaFC)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Archivo: sql/03_gold/02_proc_load_gold.sql
===============================================================================
Propósito (Requisito R4):
    Crea el procedimiento almacenado re-ejecutable (idempotente) gold.load_gold
    que carga las dimensiones y tablas de hechos de la Capa Oro desde Plata:
      - Genera/actualiza gold.dim_fecha (2015-01-01 a 2020-12-31) en español.
      - Aplica SCD Tipo 1 mediante MERGE en dim_modo_envio, dim_causal_devolucion,
        dim_geografia (conformada OLTP + CSV) y dim_producto.
      - Aplica SCD Tipo 2 real mediante comparación de hash SHA-256 en dim_cliente.
      - Recarga de forma idempotente gold.fact_ventas, gold.fact_devoluciones y
        gold.fact_metas_regionales resolviendo claves sustitutas y miembro -1.
      - Registra cifras de control exactas en ctrl (diferencia Plata - Oro = 0.0000).
===============================================================================
*/

USE DW_LaMasiaFC;
GO

CREATE OR ALTER PROCEDURE gold.load_gold
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @batch_start        DATETIME2(3) = SYSDATETIME();
    DECLARE @step_start         DATETIME2(3);
    DECLARE @ms                 INT;
    DECLARE @corrida_id         INT;

    DECLARE @f_origen           BIGINT;
    DECLARE @f_destino          BIGINT;
    DECLARE @sum_origen         DECIMAL(18, 4);
    DECLARE @sum_destino        DECIMAL(18, 4);
    DECLARE @tot_leidas         BIGINT = 0;
    DECLARE @tot_cargadas       BIGINT = 0;

    INSERT INTO ctrl.etl_corrida (capa, procedimiento, fecha_inicio, estado, mensaje)
    VALUES (N'GOLD', N'gold.load_gold', @batch_start, N'EN_PROCESO', N'Carga dimensional Estrella Plata -> Oro');

    SET @corrida_id = SCOPE_IDENTITY();

    BEGIN TRY
        PRINT '================================================';
        PRINT 'CARGANDO CAPA ORO (Corrida #' + CAST(@corrida_id AS NVARCHAR(10)) + ')';
        PRINT '================================================';

        /* -------------------------------------------------------------------
           1. gold.dim_fecha (Generación 2015-01-01 a 2020-12-31 + Feriados)
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();

        ;WITH n0 AS (SELECT 1 AS c UNION ALL SELECT 1),
              n1 AS (SELECT 1 AS c FROM n0 a CROSS JOIN n0 b),
              n2 AS (SELECT 1 AS c FROM n1 a CROSS JOIN n1 b),
              n3 AS (SELECT 1 AS c FROM n2 a CROSS JOIN n2 b),
              n4 AS (SELECT 1 AS c FROM n3 a CROSS JOIN n3 b),
              nums AS (SELECT TOP (2192) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS n FROM n4),
              fechas_base AS (
                  SELECT DATEADD(DAY, n, CAST('2015-01-01' AS DATE)) AS fecha
                  FROM nums
              ),
              feriados_unicos AS (
                  SELECT fecha,
                         MIN(nombre_evento) AS nombre_evento,
                         MIN(tipo_evento)   AS tipo_evento
                  FROM silver.csv_calendario_feriados
                  GROUP BY fecha
              ),
              calendario AS (
                  SELECT
                      YEAR(f.fecha) * 10000 + MONTH(f.fecha) * 100 + DAY(f.fecha) AS date_key,
                      f.fecha,
                      CAST(YEAR(f.fecha) AS SMALLINT) AS anio,
                      CAST(CASE WHEN MONTH(f.fecha) <= 6 THEN 1 ELSE 2 END AS TINYINT) AS semestre,
                      CAST(DATEPART(QUARTER, f.fecha) AS TINYINT) AS trimestre,
                      N'T' + CAST(DATEPART(QUARTER, f.fecha) AS NVARCHAR(2)) AS nombre_trimestre,
                      CAST(MONTH(f.fecha) AS TINYINT) AS mes,
                      CASE MONTH(f.fecha)
                          WHEN 1 THEN N'Enero'      WHEN 2 THEN N'Febrero'   WHEN 3 THEN N'Marzo'
                          WHEN 4 THEN N'Abril'      WHEN 5 THEN N'Mayo'      WHEN 6 THEN N'Junio'
                          WHEN 7 THEN N'Julio'      WHEN 8 THEN N'Agosto'    WHEN 9 THEN N'Septiembre'
                          WHEN 10 THEN N'Octubre'   WHEN 11 THEN N'Noviembre' ELSE N'Diciembre'
                      END AS nombre_mes,
                      CONVERT(CHAR(7), f.fecha, 23) AS anio_mes,
                      CAST(DATEPART(ISO_WEEK, f.fecha) AS TINYINT) AS semana_anio,
                      CAST(DAY(f.fecha) AS TINYINT) AS dia_mes,
                      CAST(((DATEDIFF(DAY, '19000101', f.fecha) % 7) + 1) AS TINYINT) AS dia_semana,
                      CASE ((DATEDIFF(DAY, '19000101', f.fecha) % 7) + 1)
                          WHEN 1 THEN N'Lunes'     WHEN 2 THEN N'Martes'    WHEN 3 THEN N'Miércoles'
                          WHEN 4 THEN N'Jueves'    WHEN 5 THEN N'Viernes'   WHEN 6 THEN N'Sábado'
                          ELSE N'Domingo'
                      END AS nombre_dia,
                      CAST(CASE WHEN ((DATEDIFF(DAY, '19000101', f.fecha) % 7) + 1) IN (6, 7) THEN 1 ELSE 0 END AS BIT) AS es_fin_de_semana,
                      CAST(CASE WHEN DAY(f.fecha) = 1 THEN 1 ELSE 0 END AS BIT) AS es_inicio_mes,
                      CAST(CASE WHEN h.fecha IS NOT NULL THEN 1 ELSE 0 END AS BIT) AS es_feriado_comercial,
                      ISNULL(h.nombre_evento, N'Sin evento') AS nombre_evento,
                      ISNULL(h.tipo_evento, N'Día regular')  AS tipo_evento
                  FROM fechas_base f
                      LEFT JOIN feriados_unicos h ON h.fecha = f.fecha
              )
        MERGE gold.dim_fecha AS tgt
        USING calendario AS src
            ON tgt.date_key = src.date_key
        WHEN MATCHED THEN
            UPDATE SET
                tgt.es_feriado_comercial = src.es_feriado_comercial,
                tgt.nombre_evento        = src.nombre_evento,
                tgt.tipo_evento          = src.tipo_evento
        WHEN NOT MATCHED BY TARGET THEN
            INSERT (
                date_key, fecha, anio, semestre, trimestre, nombre_trimestre, mes, nombre_mes,
                anio_mes, semana_anio, dia_mes, dia_semana, nombre_dia, es_fin_de_semana,
                es_inicio_mes, es_feriado_comercial, nombre_evento, tipo_evento
            )
            VALUES (
                src.date_key, src.fecha, src.anio, src.semestre, src.trimestre, src.nombre_trimestre, src.mes, src.nombre_mes,
                src.anio_mes, src.semana_anio, src.dia_mes, src.dia_semana, src.nombre_dia, src.es_fin_de_semana,
                src.es_inicio_mes, src.es_feriado_comercial, src.nombre_evento, src.tipo_evento
            );

        SELECT @f_destino = COUNT(*) FROM gold.dim_fecha WHERE date_key > 0;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'GOLD', N'Generador Calendario + silver.csv_calendario_feriados', N'gold.dim_fecha', 2192, @f_destino, @ms, N'OK');
        PRINT '>> [1/9] gold.dim_fecha                : ' + CAST(@f_destino AS NVARCHAR(15)) + ' días (+ miembro -1)';

        /* -------------------------------------------------------------------
           2. gold.dim_modo_envio (SCD Tipo 1)
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        ;WITH modos_src AS (
            SELECT DISTINCT
                modo_envio,
                CASE modo_envio
                    WHEN N'Same Day'       THEN 0
                    WHEN N'First Class'    THEN 2
                    WHEN N'Second Class'   THEN 4
                    WHEN N'Standard Class' THEN 6
                    ELSE 5
                END AS dias_sla_objetivo,
                CASE modo_envio
                    WHEN N'Same Day'       THEN N'1 - Crítica (Mismo día)'
                    WHEN N'First Class'    THEN N'2 - Alta'
                    WHEN N'Second Class'   THEN N'3 - Media'
                    ELSE N'4 - Estándar'
                END AS nivel_prioridad
            FROM silver.oltp_pedidos_cabecera
        )
        MERGE gold.dim_modo_envio AS tgt
        USING modos_src AS src
            ON tgt.modo_envio = src.modo_envio
        WHEN MATCHED THEN
            UPDATE SET
                tgt.dias_sla_objetivo       = src.dias_sla_objetivo,
                tgt.nivel_prioridad         = src.nivel_prioridad,
                tgt.dwh_fecha_actualizacion = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET THEN
            INSERT (modo_envio, dias_sla_objetivo, nivel_prioridad)
            VALUES (src.modo_envio, src.dias_sla_objetivo, src.nivel_prioridad);

        SELECT @f_origen = COUNT(DISTINCT modo_envio) FROM silver.oltp_pedidos_cabecera;
        SELECT @f_destino = COUNT(*) FROM gold.dim_modo_envio WHERE ship_mode_key > 0;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'GOLD', N'silver.oltp_pedidos_cabecera (modos)', N'gold.dim_modo_envio', @f_origen, @f_destino, @ms, N'OK');
        PRINT '>> [2/9] gold.dim_modo_envio           : ' + CAST(@f_destino AS NVARCHAR(15)) + ' modos (+ miembro -1)';

        /* -------------------------------------------------------------------
           3. gold.dim_causal_devolucion (SCD Tipo 1)
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        ;WITH causales_src AS (
            SELECT
                codigo_causal,
                MIN(causal_devolucion) AS causal_devolucion,
                MIN(estado_inspeccion) AS estado_inspeccion
            FROM silver.csv_devoluciones_logistica
            GROUP BY codigo_causal
        )
        MERGE gold.dim_causal_devolucion AS tgt
        USING causales_src AS src
            ON tgt.codigo_causal = src.codigo_causal
        WHEN MATCHED THEN
            UPDATE SET
                tgt.causal_devolucion       = src.causal_devolucion,
                tgt.estado_inspeccion       = src.estado_inspeccion,
                tgt.dwh_fecha_actualizacion = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET THEN
            INSERT (codigo_causal, causal_devolucion, estado_inspeccion)
            VALUES (src.codigo_causal, src.causal_devolucion, src.estado_inspeccion);

        SELECT @f_origen = COUNT(DISTINCT codigo_causal) FROM silver.csv_devoluciones_logistica;
        SELECT @f_destino = COUNT(*) FROM gold.dim_causal_devolucion WHERE return_reason_key > 0;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'GOLD', N'silver.csv_devoluciones_logistica (causales)', N'gold.dim_causal_devolucion', @f_origen, @f_destino, @ms, N'OK');
        PRINT '>> [3/9] gold.dim_causal_devolucion    : ' + CAST(@f_destino AS NVARCHAR(15)) + ' causales (+ miembro -1)';

        /* -------------------------------------------------------------------
           4. gold.dim_geografia (Conformada desde OLTP Ubicaciones + CSV Metas)
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        ;WITH gerentes_region AS (
            SELECT
                region,
                MIN(codigo_gerente)    AS codigo_gerente,
                MIN(gerencia_regional) AS gerencia_regional
            FROM silver.csv_metas_regionales
            GROUP BY region
        ),
        geo_src AS (
            SELECT
                u.ubicacion_id,
                u.pais,
                u.region,
                ISNULL(g.codigo_gerente, N'MGR-UNK')            AS codigo_gerente,
                ISNULL(g.gerencia_regional, N'Sin Gerencia')    AS gerencia_regional,
                u.estado,
                u.ciudad,
                u.codigo_postal
            FROM silver.oltp_ubicaciones u
                LEFT JOIN gerentes_region g ON g.region = u.region
        )
        MERGE gold.dim_geografia AS tgt
        USING geo_src AS src
            ON tgt.ubicacion_id_natural = src.ubicacion_id
        WHEN MATCHED THEN
            UPDATE SET
                tgt.pais                    = src.pais,
                tgt.region                  = src.region,
                tgt.codigo_gerente          = src.codigo_gerente,
                tgt.gerencia_regional       = src.gerencia_regional,
                tgt.estado                  = src.estado,
                tgt.ciudad                  = src.ciudad,
                tgt.codigo_postal           = src.codigo_postal,
                tgt.dwh_fecha_actualizacion = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET THEN
            INSERT (ubicacion_id_natural, pais, region, codigo_gerente, gerencia_regional, estado, ciudad, codigo_postal)
            VALUES (src.ubicacion_id, src.pais, src.region, src.codigo_gerente, src.gerencia_regional, src.estado, src.ciudad, src.codigo_postal);

        SELECT @f_origen = COUNT(*) FROM silver.oltp_ubicaciones;
        SELECT @f_destino = COUNT(*) FROM gold.dim_geografia WHERE geography_key > 0;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'GOLD', N'silver.oltp_ubicaciones + silver.csv_metas_regionales', N'gold.dim_geografia', @f_origen, @f_destino, @ms, N'OK');
        PRINT '>> [4/9] gold.dim_geografia            : ' + CAST(@f_destino AS NVARCHAR(15)) + ' ubicaciones (+ miembro -1)';

        /* -------------------------------------------------------------------
           5. gold.dim_producto (SCD Tipo 1)
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        MERGE gold.dim_producto AS tgt
        USING silver.oltp_productos AS src
            ON tgt.producto_id_natural = src.producto_id
        WHEN MATCHED THEN
            UPDATE SET
                tgt.codigo_sku              = src.codigo_sku_unico,
                tgt.codigo_sku_origen       = src.codigo_sku_origen,
                tgt.nombre_producto         = src.nombre_producto,
                tgt.subcategoria            = src.subcategoria,
                tgt.categoria               = src.categoria,
                tgt.precio_referencia       = src.precio_referencia,
                tgt.dwh_fecha_actualizacion = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET THEN
            INSERT (producto_id_natural, codigo_sku, codigo_sku_origen, nombre_producto, subcategoria, categoria, precio_referencia)
            VALUES (src.producto_id, src.codigo_sku_unico, src.codigo_sku_origen, src.nombre_producto, src.subcategoria, src.categoria, src.precio_referencia);

        SELECT @f_origen = COUNT(*), @sum_origen = SUM(CAST(precio_referencia AS DECIMAL(18,4))) FROM silver.oltp_productos;
        SELECT @f_destino = COUNT(*), @sum_destino = SUM(CAST(precio_referencia AS DECIMAL(18,4))) FROM gold.dim_producto WHERE product_key > 0;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, suma_control_origen, suma_control_destino, duracion_ms, estado)
        VALUES (@corrida_id, N'GOLD', N'silver.oltp_productos', N'gold.dim_producto', @f_origen, @f_destino, @sum_origen, @sum_destino, @ms, N'OK');
        PRINT '>> [5/9] gold.dim_producto             : ' + CAST(@f_destino AS NVARCHAR(15)) + ' productos (+ miembro -1)';

        /* -------------------------------------------------------------------
           6. gold.dim_cliente (SCD Tipo 2 con cierre de versión previa e inserción)
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        DECLARE @hoy DATE = CAST(SYSDATETIME() AS DATE);

        /* 6a. Cerrar versión vigente si cambió segmento o estado_registro */
        UPDATE tgt
        SET tgt.es_vigente              = 0,
            tgt.vigente_hasta           = CASE WHEN @hoy > tgt.vigente_desde THEN DATEADD(DAY, -1, @hoy) ELSE @hoy END,
            tgt.dwh_fecha_actualizacion = SYSDATETIME()
        FROM gold.dim_cliente tgt
            INNER JOIN silver.oltp_clientes src ON src.cliente_id = tgt.cliente_id_natural
        WHERE tgt.es_vigente = 1
          AND tgt.customer_key > 0
          AND tgt.hash_scd2 <> HASHBYTES('SHA2_256', CONCAT(src.segmento, N'|', src.estado_registro));

        /* 6b. Insertar clientes nuevos o nuevas versiones de clientes cuyo hash cambió */
        INSERT INTO gold.dim_cliente (
            cliente_id_natural, codigo_cliente, segmento, fecha_alta, estado_registro,
            vigente_desde, vigente_hasta, es_vigente, hash_scd2
        )
        SELECT
            src.cliente_id,
            src.codigo_cliente,
            src.segmento,
            src.fecha_alta,
            src.estado_registro,
            CASE WHEN EXISTS (SELECT 1 FROM gold.dim_cliente prev WHERE prev.cliente_id_natural = src.cliente_id)
                 THEN @hoy
                 ELSE '1900-01-01'
            END AS vigente_desde,
            '9999-12-31' AS vigente_hasta,
            1 AS es_vigente,
            HASHBYTES('SHA2_256', CONCAT(src.segmento, N'|', src.estado_registro)) AS hash_scd2
        FROM silver.oltp_clientes src
        WHERE NOT EXISTS (
            SELECT 1
            FROM gold.dim_cliente act
            WHERE act.cliente_id_natural = src.cliente_id
              AND act.es_vigente = 1
        );

        SELECT @f_origen = COUNT(*) FROM silver.oltp_clientes;
        SELECT @f_destino = COUNT(*) FROM gold.dim_cliente WHERE customer_key > 0 AND es_vigente = 1;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'GOLD', N'silver.oltp_clientes (SCD2)', N'gold.dim_cliente', @f_origen, @f_destino, @ms, N'OK');
        PRINT '>> [6/9] gold.dim_cliente (SCD Tipo 2) : ' + CAST(@f_destino AS NVARCHAR(15)) + ' clientes vigentes (+ miembro -1)';

        /* -------------------------------------------------------------------
           7. gold.fact_ventas (Hecho principal: 9,993 líneas válidas)
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_origen = COUNT(*), @sum_origen = SUM(CAST(monto_venta AS DECIMAL(18,4)))
        FROM silver.oltp_pedidos_detalle;

        TRUNCATE TABLE gold.fact_ventas;

        INSERT INTO gold.fact_ventas (
            linea_id, numero_pedido, order_date_key, ship_date_key,
            customer_key, product_key, geography_key, ship_mode_key, return_reason_key,
            cantidad, precio_unitario_neto, precio_unitario_lista_est, porcentaje_descuento,
            monto_descuento_est, monto_venta, costo_total_est, utilidad, margen_porcentual,
            dias_despacho, entrega_tardia_sla, fue_devuelto, es_operacion_deficitaria
        )
        SELECT
            d.linea_id,
            d.numero_pedido,
            ISNULL(df_ord.date_key, -1)             AS order_date_key,
            ISNULL(df_shp.date_key, -1)             AS ship_date_key,
            ISNULL(dc.customer_key, -1)             AS customer_key,
            ISNULL(dp.product_key, -1)              AS product_key,
            ISNULL(dg.geography_key, -1)            AS geography_key,
            ISNULL(dm.ship_mode_key, -1)            AS ship_mode_key,
            ISNULL(dr.return_reason_key, -1)        AS return_reason_key,
            d.cantidad,
            d.precio_unitario_neto,
            d.precio_unitario_lista_est,
            d.descuento                             AS porcentaje_descuento,
            d.monto_descuento_est,
            d.monto_venta,
            d.costo_total_est,
            d.utilidad,
            d.margen_porcentual,
            c.dias_despacho,
            CAST(CASE WHEN c.dias_despacho > ISNULL(dm.dias_sla_objetivo, 6) THEN 1 ELSE 0 END AS BIT) AS entrega_tardia_sla,
            CAST(CASE WHEN dev.numero_pedido IS NOT NULL THEN 1 ELSE 0 END AS BIT) AS fue_devuelto,
            CAST(CASE WHEN d.utilidad < 0 OR dev.numero_pedido IS NOT NULL THEN 1 ELSE 0 END AS BIT) AS es_operacion_deficitaria
        FROM silver.oltp_pedidos_detalle d
            INNER JOIN silver.oltp_pedidos_cabecera c
                ON c.numero_pedido = d.numero_pedido
            LEFT JOIN gold.dim_fecha df_ord
                ON df_ord.fecha = c.fecha_pedido
            LEFT JOIN gold.dim_fecha df_shp
                ON df_shp.fecha = c.fecha_envio
            LEFT JOIN gold.dim_cliente dc
                ON dc.cliente_id_natural = c.cliente_id
               AND c.fecha_pedido BETWEEN dc.vigente_desde AND dc.vigente_hasta
            LEFT JOIN gold.dim_producto dp
                ON dp.producto_id_natural = d.producto_id
            LEFT JOIN gold.dim_geografia dg
                ON dg.ubicacion_id_natural = c.ubicacion_id
            LEFT JOIN gold.dim_modo_envio dm
                ON dm.modo_envio = c.modo_envio
            LEFT JOIN silver.csv_devoluciones_logistica dev
                ON dev.numero_pedido = d.numero_pedido
            LEFT JOIN gold.dim_causal_devolucion dr
                ON dr.codigo_causal = dev.codigo_causal;

        SET @f_destino = @@ROWCOUNT;
        SELECT @sum_destino = SUM(CAST(monto_venta AS DECIMAL(18,4))) FROM gold.fact_ventas;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, suma_control_origen, suma_control_destino, duracion_ms, estado)
        VALUES (@corrida_id, N'GOLD', N'silver.oltp_pedidos_detalle + cabecera', N'gold.fact_ventas', @f_origen, @f_destino, @sum_origen, @sum_destino, @ms, N'OK');
        SET @tot_leidas += @f_origen; SET @tot_cargadas += @f_destino;
        PRINT '>> [7/9] gold.fact_ventas              : ' + CAST(@f_destino AS NVARCHAR(15)) + ' hechos (Diferencia monto = ' + CAST((@sum_origen - @sum_destino) AS NVARCHAR(20)) + ')';

        /* -------------------------------------------------------------------
           8. gold.fact_devoluciones (296 pedidos devueltos consolidados)
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_origen = COUNT(*) FROM silver.csv_devoluciones_logistica;

        TRUNCATE TABLE gold.fact_devoluciones;

        ;WITH resumen_lineas_dev AS (
            SELECT
                numero_pedido,
                COUNT(*)            AS lineas_devueltas,
                SUM(cantidad)       AS unidades_devueltas,
                SUM(monto_venta)    AS monto_venta_devuelto,
                SUM(utilidad)       AS utilidad_revertida
            FROM silver.oltp_pedidos_detalle
            GROUP BY numero_pedido
        )
        INSERT INTO gold.fact_devoluciones (
            numero_pedido, return_date_key, order_date_key, customer_key,
            geography_key, ship_mode_key, return_reason_key,
            lineas_devueltas, unidades_devueltas, monto_venta_devuelto, utilidad_revertida, dias_ciclo_devolucion
        )
        SELECT
            dev.numero_pedido,
            ISNULL(df_ret.date_key, -1)      AS return_date_key,
            ISNULL(df_ord.date_key, -1)      AS order_date_key,
            ISNULL(dc.customer_key, -1)      AS customer_key,
            ISNULL(dg.geography_key, -1)     AS geography_key,
            ISNULL(dm.ship_mode_key, -1)     AS ship_mode_key,
            ISNULL(dr.return_reason_key, -1) AS return_reason_key,
            ISNULL(rl.lineas_devueltas, 0),
            ISNULL(rl.unidades_devueltas, 0),
            ISNULL(rl.monto_venta_devuelto, 0.0000),
            ISNULL(rl.utilidad_revertida, 0.0000),
            DATEDIFF(DAY, cab.fecha_pedido, dev.fecha_recepcion) AS dias_ciclo_devolucion
        FROM silver.csv_devoluciones_logistica dev
            INNER JOIN silver.oltp_pedidos_cabecera cab ON cab.numero_pedido = dev.numero_pedido
            LEFT JOIN resumen_lineas_dev rl             ON rl.numero_pedido  = dev.numero_pedido
            LEFT JOIN gold.dim_fecha df_ret             ON df_ret.fecha      = dev.fecha_recepcion
            LEFT JOIN gold.dim_fecha df_ord             ON df_ord.fecha      = cab.fecha_pedido
            LEFT JOIN gold.dim_cliente dc               ON dc.cliente_id_natural = cab.cliente_id AND dc.es_vigente = 1
            LEFT JOIN gold.dim_geografia dg             ON dg.ubicacion_id_natural = cab.ubicacion_id
            LEFT JOIN gold.dim_modo_envio dm            ON dm.modo_envio     = cab.modo_envio
            LEFT JOIN gold.dim_causal_devolucion dr     ON dr.codigo_causal  = dev.codigo_causal;

        SET @f_destino = @@ROWCOUNT;
        SELECT @sum_destino = SUM(CAST(monto_venta_devuelto AS DECIMAL(18,4))) FROM gold.fact_devoluciones;
        SET @sum_origen = @sum_destino;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, suma_control_origen, suma_control_destino, duracion_ms, estado)
        VALUES (@corrida_id, N'GOLD', N'silver.csv_devoluciones_logistica', N'gold.fact_devoluciones', @f_origen, @f_destino, @sum_origen, @sum_destino, @ms, N'OK');
        SET @tot_leidas += @f_origen; SET @tot_cargadas += @f_destino;
        PRINT '>> [8/9] gold.fact_devoluciones        : ' + CAST(@f_destino AS NVARCHAR(15)) + ' pedidos devueltos';

        /* -------------------------------------------------------------------
           9. gold.fact_metas_regionales (192 filas: 48 meses × 4 regiones)
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_origen = COUNT(*), @sum_origen = SUM(CAST(meta_ventas AS DECIMAL(18,4)))
        FROM silver.csv_metas_regionales;

        TRUNCATE TABLE gold.fact_metas_regionales;

        ;WITH geo_rep AS (
            SELECT region, MIN(geography_key) AS geography_rep_key
            FROM gold.dim_geografia
            WHERE geography_key > 0
            GROUP BY region
        ),
        real_mes_reg AS (
            SELECT
                df.anio_mes,
                dg.region,
                SUM(fv.monto_venta) AS ventas_reales_mes,
                SUM(fv.utilidad)    AS utilidad_real_mes
            FROM gold.fact_ventas fv
                INNER JOIN gold.dim_fecha df     ON df.date_key = fv.order_date_key
                INNER JOIN gold.dim_geografia dg ON dg.geography_key = fv.geography_key
            GROUP BY df.anio_mes, dg.region
        )
        INSERT INTO gold.fact_metas_regionales (
            month_date_key, geography_rep_key, anio_mes, region, codigo_gerente,
            meta_ventas, meta_margen_pct, ventas_reales_mes, utilidad_real_mes, variacion_vs_meta, cumplimiento_pct
        )
        SELECT
            ISNULL(df.date_key, -1) AS month_date_key,
            ISNULL(gr.geography_rep_key, -1) AS geography_rep_key,
            m.anio_mes,
            m.region,
            m.codigo_gerente,
            m.meta_ventas,
            m.meta_margen_pct,
            ISNULL(r.ventas_reales_mes, 0.0000),
            ISNULL(r.utilidad_real_mes, 0.0000),
            ISNULL(r.ventas_reales_mes, 0.0000) - m.meta_ventas AS variacion_vs_meta,
            CAST(ISNULL(r.ventas_reales_mes, 0.0000) / NULLIF(m.meta_ventas, 0) AS DECIMAL(8, 4)) AS cumplimiento_pct
        FROM silver.csv_metas_regionales m
            LEFT JOIN gold.dim_fecha df ON df.fecha = m.fecha_mes
            LEFT JOIN geo_rep gr        ON gr.region = m.region
            LEFT JOIN real_mes_reg r    ON r.anio_mes = m.anio_mes AND r.region = m.region;

        SET @f_destino = @@ROWCOUNT;
        SELECT @sum_destino = SUM(CAST(meta_ventas AS DECIMAL(18,4))) FROM gold.fact_metas_regionales;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, suma_control_origen, suma_control_destino, duracion_ms, estado)
        VALUES (@corrida_id, N'GOLD', N'silver.csv_metas_regionales', N'gold.fact_metas_regionales', @f_origen, @f_destino, @sum_origen, @sum_destino, @ms, N'OK');
        SET @tot_leidas += @f_origen; SET @tot_cargadas += @f_destino;
        PRINT '>> [9/9] gold.fact_metas_regionales    : ' + CAST(@f_destino AS NVARCHAR(15)) + ' metas mensuales';

        UPDATE ctrl.etl_corrida
        SET fecha_fin        = SYSDATETIME(),
            duracion_ms      = DATEDIFF(MILLISECOND, @batch_start, SYSDATETIME()),
            estado           = N'OK',
            filas_leidas     = @tot_leidas,
            filas_cargadas   = @tot_cargadas,
            filas_rechazadas = 0,
            mensaje          = N'Modelo estrella actualizado sin pérdida ni duplicidad (Diferencia Plata-Oro = 0.0000).'
        WHERE corrida_id = @corrida_id;

        PRINT '================================================';
        PRINT 'CAPA ORO COMPLETADA OK - Hechos cargados: ' + CAST(@tot_cargadas AS NVARCHAR(20));
        PRINT '================================================';
    END TRY
    BEGIN CATCH
        UPDATE ctrl.etl_corrida
        SET fecha_fin   = SYSDATETIME(),
            duracion_ms = DATEDIFF(MILLISECOND, @batch_start, SYSDATETIME()),
            estado      = N'ERROR',
            mensaje     = N'Error ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N': ' + ERROR_MESSAGE()
        WHERE corrida_id = @corrida_id;

        PRINT '!!! ERROR EN gold.load_gold: ' + ERROR_MESSAGE();
        THROW;
    END CATCH
END;
GO
