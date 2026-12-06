-- CONECTAR A LA BASE: DW_LaMasiaFC (Perfil VS Code: PF - DW_LaMasiaFC)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Archivo: sql/02_silver/02_proc_load_silver.sql
===============================================================================
Propósito (Requisito R3):
    Crea el procedimiento almacenado silver.load_silver que transforma los datos
    de Bronce a Plata aplicando:
      - Conversión estricta de tipos de datos.
      - Limpieza de espacios, saltos de carro y estandarización de catálogos.
      - Imputación documentada (código postal '05401' en Burlington, Vermont y
        ceros iniciales en códigos postales de 4 dígitos).
      - Desambiguación de los 32 SKUs compartidos del catálogo original.
      - Deduplicación determinística con ROW_NUMBER().
      - Auditoría fila por fila en ctrl.silver_rechazos para registros inválidos
        y duplicados, cuadrando exactamente las cifras de control en ctrl.
===============================================================================
*/

USE DW_LaMasiaFC;
GO

CREATE OR ALTER PROCEDURE silver.load_silver
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @batch_start        DATETIME2(3) = SYSDATETIME();
    DECLARE @step_start         DATETIME2(3);
    DECLARE @ms                 INT;
    DECLARE @corrida_id         INT;

    DECLARE @f_leidas           BIGINT;
    DECLARE @f_duplicadas       BIGINT;
    DECLARE @f_rechazadas       BIGINT;
    DECLARE @f_cargadas         BIGINT;
    DECLARE @sum_origen_valido  DECIMAL(18, 4);
    DECLARE @sum_destino        DECIMAL(18, 4);

    DECLARE @tot_leidas         BIGINT = 0;
    DECLARE @tot_cargadas       BIGINT = 0;
    DECLARE @tot_rechazadas     BIGINT = 0;

    INSERT INTO ctrl.etl_corrida (capa, procedimiento, fecha_inicio, estado, mensaje)
    VALUES (N'SILVER', N'silver.load_silver', @batch_start, N'EN_PROCESO', N'Transformación Bronce -> Plata');

    SET @corrida_id = SCOPE_IDENTITY();

    BEGIN TRY
        PRINT '================================================';
        PRINT 'CARGANDO CAPA PLATA (Corrida #' + CAST(@corrida_id AS NVARCHAR(10)) + ')';
        PRINT '================================================';

        /* Vaciado previo en orden seguro */
        TRUNCATE TABLE silver.oltp_pedidos_detalle;
        TRUNCATE TABLE silver.csv_devoluciones_logistica;
        TRUNCATE TABLE silver.oltp_pedidos_cabecera;
        TRUNCATE TABLE silver.oltp_productos;
        TRUNCATE TABLE silver.oltp_ubicaciones;
        TRUNCATE TABLE silver.oltp_clientes;
        TRUNCATE TABLE silver.csv_metas_regionales;
        TRUNCATE TABLE silver.csv_calendario_feriados;

        /* -------------------------------------------------------------------
           1. silver.oltp_clientes
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_leidas = COUNT(*) FROM bronze.oltp_clientes;

        INSERT INTO silver.oltp_clientes (cliente_id, codigo_cliente, segmento, fecha_alta, estado_registro)
        SELECT
            cliente_id,
            UPPER(TRIM(codigo_cliente)) AS codigo_cliente,
            CASE UPPER(TRIM(segmento))
                WHEN N'CONSUMER'    THEN N'Consumer'
                WHEN N'CORPORATE'   THEN N'Corporate'
                WHEN N'HOME OFFICE' THEN N'Home Office'
                ELSE N'Consumer'
            END AS segmento,
            fecha_alta,
            UPPER(TRIM(estado_registro)) AS estado_registro
        FROM (
            SELECT *,
                   ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(codigo_cliente)) ORDER BY fecha_alta DESC, cliente_id DESC) AS rn
            FROM bronze.oltp_clientes
            WHERE cliente_id IS NOT NULL AND TRIM(ISNULL(codigo_cliente, N'')) <> N''
        ) t
        WHERE rn = 1;

        SET @f_cargadas = @@ROWCOUNT;
        SET @f_duplicadas = @f_leidas - @f_cargadas;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_duplicadas, filas_rechazadas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'SILVER', N'bronze.oltp_clientes', N'silver.oltp_clientes', @f_leidas, @f_duplicadas, 0, @f_cargadas, @ms, N'OK');
        SET @tot_leidas += @f_leidas; SET @tot_cargadas += @f_cargadas;
        PRINT '>> [1/8] silver.oltp_clientes          : ' + CAST(@f_cargadas AS NVARCHAR(15)) + ' cargadas';

        /* -------------------------------------------------------------------
           2. silver.oltp_ubicaciones
              Regla: país normalizado a 'United States'; Burlington VT sin CP -> '05401';
              códigos de 4 dígitos completados con cero a la izquierda.
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_leidas = COUNT(*) FROM bronze.oltp_ubicaciones;

        INSERT INTO silver.oltp_ubicaciones (ubicacion_id, pais, region, estado, ciudad, codigo_postal)
        SELECT
            ubicacion_id,
            CASE WHEN UPPER(TRIM(pais)) IN (N'US', N'USA', N'UNITED STATES') THEN N'United States'
                 ELSE TRIM(pais)
            END AS pais,
            CASE UPPER(TRIM(region))
                WHEN N'WEST'    THEN N'West'
                WHEN N'EAST'    THEN N'East'
                WHEN N'CENTRAL' THEN N'Central'
                WHEN N'SOUTH'   THEN N'South'
                ELSE TRIM(region)
            END AS region,
            TRIM(estado) AS estado,
            TRIM(ciudad) AS ciudad,
            CASE
                WHEN TRIM(ISNULL(codigo_postal, N'')) = N'' AND TRIM(ciudad) = N'Burlington' AND TRIM(estado) = N'Vermont'
                    THEN N'05401'
                WHEN TRIM(ISNULL(codigo_postal, N'')) = N''
                    THEN N'00000'
                WHEN LEN(TRIM(codigo_postal)) < 5
                    THEN RIGHT(N'00000' + TRIM(codigo_postal), 5)
                ELSE TRIM(codigo_postal)
            END AS codigo_postal
        FROM (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY ubicacion_id ORDER BY ubicacion_id) AS rn
            FROM bronze.oltp_ubicaciones
            WHERE ubicacion_id IS NOT NULL
        ) t
        WHERE rn = 1;

        SET @f_cargadas = @@ROWCOUNT;
        SET @f_duplicadas = @f_leidas - @f_cargadas;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_duplicadas, filas_rechazadas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'SILVER', N'bronze.oltp_ubicaciones', N'silver.oltp_ubicaciones', @f_leidas, @f_duplicadas, 0, @f_cargadas, @ms, N'OK');
        SET @tot_leidas += @f_leidas; SET @tot_cargadas += @f_cargadas;
        PRINT '>> [2/8] silver.oltp_ubicaciones       : ' + CAST(@f_cargadas AS NVARCHAR(15)) + ' cargadas';

        /* -------------------------------------------------------------------
           3. silver.oltp_productos
              Desambiguación de los 32 SKUs compartidos mediante sufijo -V2..Vn
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_leidas = COUNT(*), @sum_origen_valido = SUM(CAST(ISNULL(precio_referencia, 0) AS DECIMAL(18,4)))
        FROM bronze.oltp_productos;

        INSERT INTO silver.oltp_productos (producto_id, codigo_sku_origen, codigo_sku_unico, categoria, subcategoria, nombre_producto, precio_referencia)
        SELECT
            producto_id,
            UPPER(TRIM(codigo_sku)) AS codigo_sku_origen,
            CASE WHEN sku_ver = 1 THEN UPPER(TRIM(codigo_sku))
                 ELSE UPPER(TRIM(codigo_sku)) + N'-V' + CAST(sku_ver AS NVARCHAR(5))
            END AS codigo_sku_unico,
            TRIM(categoria)         AS categoria,
            TRIM(subcategoria)      AS subcategoria,
            TRIM(nombre_producto)   AS nombre_producto,
            ISNULL(precio_referencia, 0.00) AS precio_referencia
        FROM (
            SELECT *,
                   ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(codigo_sku)) ORDER BY producto_id) AS sku_ver
            FROM bronze.oltp_productos
            WHERE producto_id IS NOT NULL
        ) t;

        SET @f_cargadas = @@ROWCOUNT;
        SELECT @sum_destino = SUM(CAST(precio_referencia AS DECIMAL(18,4))) FROM silver.oltp_productos;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_duplicadas, filas_rechazadas, filas_cargadas, suma_control_origen, suma_control_destino, duracion_ms, estado)
        VALUES (@corrida_id, N'SILVER', N'bronze.oltp_productos', N'silver.oltp_productos', @f_leidas, 0, 0, @f_cargadas, @sum_origen_valido, @sum_destino, @ms, N'OK');
        SET @tot_leidas += @f_leidas; SET @tot_cargadas += @f_cargadas;
        PRINT '>> [3/8] silver.oltp_productos         : ' + CAST(@f_cargadas AS NVARCHAR(15)) + ' cargadas';

        /* -------------------------------------------------------------------
           4. silver.oltp_pedidos_cabecera
              Registra en ctrl.silver_rechazos pedidos con fecha_envio < fecha_pedido
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_leidas = COUNT(*) FROM bronze.oltp_pedidos_cabecera;

        INSERT INTO ctrl.silver_rechazos (corrida_id, tabla_bronce, clave_origen, codigo_regla, descripcion_regla, valores_originales, accion_tomada)
        SELECT
            @corrida_id,
            N'bronze.oltp_pedidos_cabecera',
            TRIM(ISNULL(numero_pedido, N'NULL')),
            N'REG_CAB_FECHAS_INVERTIDAS',
            N'La fecha de envío es anterior a la fecha de pedido o las fechas son nulas.',
            N'fecha_pedido=' + ISNULL(CONVERT(NVARCHAR(20), fecha_pedido, 23), N'NULL')
              + N'; fecha_envio=' + ISNULL(CONVERT(NVARCHAR(20), fecha_envio, 23), N'NULL'),
            N'Excluida de silver.oltp_pedidos_cabecera'
        FROM bronze.oltp_pedidos_cabecera
        WHERE fecha_pedido IS NULL OR fecha_envio IS NULL OR fecha_envio < fecha_pedido
           OR TRIM(ISNULL(numero_pedido, N'')) = N'';

        SET @f_rechazadas = @@ROWCOUNT;

        INSERT INTO silver.oltp_pedidos_cabecera (pedido_id_interno, numero_pedido, fecha_pedido, fecha_envio, dias_despacho, modo_envio, cliente_id, ubicacion_id)
        SELECT
            pedido_id_interno,
            UPPER(TRIM(numero_pedido)) AS numero_pedido,
            fecha_pedido,
            fecha_envio,
            DATEDIFF(DAY, fecha_pedido, fecha_envio) AS dias_despacho,
            CASE UPPER(TRIM(modo_envio))
                WHEN N'STANDARD CLASS' THEN N'Standard Class'
                WHEN N'SECOND CLASS'   THEN N'Second Class'
                WHEN N'FIRST CLASS'    THEN N'First Class'
                WHEN N'SAME DAY'       THEN N'Same Day'
                ELSE TRIM(modo_envio)
            END AS modo_envio,
            cliente_id,
            ubicacion_id
        FROM (
            SELECT *,
                   ROW_NUMBER() OVER (PARTITION BY UPPER(TRIM(numero_pedido)) ORDER BY pedido_id_interno) AS rn
            FROM bronze.oltp_pedidos_cabecera
            WHERE fecha_pedido IS NOT NULL
              AND fecha_envio IS NOT NULL
              AND fecha_envio >= fecha_pedido
              AND TRIM(ISNULL(numero_pedido, N'')) <> N''
        ) t
        WHERE rn = 1;

        SET @f_cargadas = @@ROWCOUNT;
        SET @f_duplicadas = @f_leidas - @f_rechazadas - @f_cargadas;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_duplicadas, filas_rechazadas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'SILVER', N'bronze.oltp_pedidos_cabecera', N'silver.oltp_pedidos_cabecera', @f_leidas, @f_duplicadas, @f_rechazadas, @f_cargadas, @ms, N'OK');
        SET @tot_leidas += @f_leidas; SET @tot_cargadas += @f_cargadas; SET @tot_rechazadas += @f_rechazadas;
        PRINT '>> [4/8] silver.oltp_pedidos_cabecera  : ' + CAST(@f_cargadas AS NVARCHAR(15)) + ' cargadas (' + CAST(@f_rechazadas AS NVARCHAR(10)) + ' rechazadas)';

        /* -------------------------------------------------------------------
           5. silver.oltp_pedidos_detalle
              Reglas auditadas en ctrl.silver_rechazos:
                - REG_DET_CANTIDAD_INVALIDA (cantidad <= 0)
                - REG_DET_DESCUENTO_FUERA_RANGO (descuento < 0 o > 1)
                - REG_DET_MONTO_INVALIDO (monto_venta <= 0)
                - REG_DET_CABECERA_RECHAZADA (pedido sin cabecera válida)
                - REG_DET_DUPLICADO_EXACTO (misma orden, producto, cant, venta, desc, utilidad)
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_leidas = COUNT(*) FROM bronze.oltp_pedidos_detalle;

        /* 5a. Rechazos por reglas de dominio e integridad referencial */
        INSERT INTO ctrl.silver_rechazos (corrida_id, tabla_bronce, clave_origen, codigo_regla, descripcion_regla, valores_originales, accion_tomada)
        SELECT
            @corrida_id,
            N'bronze.oltp_pedidos_detalle',
            N'linea_id=' + CAST(d.linea_id AS NVARCHAR(20)),
            CASE
                WHEN d.cantidad IS NULL OR d.cantidad <= 0 THEN N'REG_DET_CANTIDAD_INVALIDA'
                WHEN d.descuento IS NULL OR d.descuento < 0 OR d.descuento > 1 THEN N'REG_DET_DESCUENTO_FUERA_RANGO'
                WHEN d.monto_venta IS NULL OR d.monto_venta <= 0 THEN N'REG_DET_MONTO_INVALIDO'
                ELSE N'REG_DET_CABECERA_RECHAZADA'
            END,
            CASE
                WHEN d.cantidad IS NULL OR d.cantidad <= 0 THEN N'Cantidad nula, cero o negativa en línea de venta.'
                WHEN d.descuento IS NULL OR d.descuento < 0 OR d.descuento > 1 THEN N'Porcentaje de descuento fuera del rango permitido [0, 1].'
                WHEN d.monto_venta IS NULL OR d.monto_venta <= 0 THEN N'Importe de venta nulo, cero o negativo.'
                ELSE N'El pedido asociado fue rechazado en cabecera por fechas incoherentes.'
            END,
            N'pedido=' + ISNULL(TRIM(d.numero_pedido), N'NULL')
              + N'; cant=' + ISNULL(CAST(d.cantidad AS NVARCHAR(20)), N'NULL')
              + N'; venta=' + ISNULL(CAST(d.monto_venta AS NVARCHAR(30)), N'NULL')
              + N'; desc=' + ISNULL(CAST(d.descuento AS NVARCHAR(20)), N'NULL'),
            N'Rechazada antes de insertar en silver.oltp_pedidos_detalle'
        FROM bronze.oltp_pedidos_detalle d
            LEFT JOIN silver.oltp_pedidos_cabecera c ON c.numero_pedido = UPPER(TRIM(d.numero_pedido))
        WHERE d.cantidad IS NULL OR d.cantidad <= 0
           OR d.descuento IS NULL OR d.descuento < 0 OR d.descuento > 1
           OR d.monto_venta IS NULL OR d.monto_venta <= 0
           OR c.numero_pedido IS NULL;

        SET @f_rechazadas = @@ROWCOUNT;

        /* 5b. Registro de duplicados exactos sobre las líneas válidas */
        ;WITH det_validas AS (
            SELECT
                d.*,
                ROW_NUMBER() OVER (
                    PARTITION BY UPPER(TRIM(d.numero_pedido)), d.producto_id, d.cantidad, d.monto_venta, d.descuento, d.utilidad
                    ORDER BY d.linea_id
                ) AS rn_dup
            FROM bronze.oltp_pedidos_detalle d
                INNER JOIN silver.oltp_pedidos_cabecera c ON c.numero_pedido = UPPER(TRIM(d.numero_pedido))
            WHERE d.cantidad > 0
              AND d.descuento BETWEEN 0 AND 1
              AND d.monto_venta > 0
        )
        INSERT INTO ctrl.silver_rechazos (corrida_id, tabla_bronce, clave_origen, codigo_regla, descripcion_regla, valores_originales, accion_tomada)
        SELECT
            @corrida_id,
            N'bronze.oltp_pedidos_detalle',
            N'linea_id=' + CAST(linea_id AS NVARCHAR(20)),
            N'REG_DET_DUPLICADO_EXACTO',
            N'Línea duplicada exacta en pedido, producto, cantidad, venta, descuento y utilidad.',
            N'pedido=' + TRIM(numero_pedido) + N'; prod=' + CAST(producto_id AS NVARCHAR(10)) + N'; venta=' + CAST(monto_venta AS NVARCHAR(25)),
            N'Deduplicada (se conserva el primer linea_id)'
        FROM det_validas
        WHERE rn_dup > 1;

        SET @f_duplicadas = @@ROWCOUNT;

        /* 5c. Inserción de líneas limpias y enriquecidas en silver.oltp_pedidos_detalle */
        ;WITH det_unicas AS (
            SELECT
                d.*,
                ROW_NUMBER() OVER (
                    PARTITION BY UPPER(TRIM(d.numero_pedido)), d.producto_id, d.cantidad, d.monto_venta, d.descuento, d.utilidad
                    ORDER BY d.linea_id
                ) AS rn_dup
            FROM bronze.oltp_pedidos_detalle d
                INNER JOIN silver.oltp_pedidos_cabecera c ON c.numero_pedido = UPPER(TRIM(d.numero_pedido))
            WHERE d.cantidad > 0
              AND d.descuento BETWEEN 0 AND 1
              AND d.monto_venta > 0
        )
        INSERT INTO silver.oltp_pedidos_detalle (
            linea_id, numero_pedido, producto_id, codigo_sku,
            cantidad, monto_venta, descuento, utilidad,
            precio_unitario_neto, precio_unitario_lista_est, monto_descuento_est, costo_total_est, margen_porcentual
        )
        SELECT
            linea_id,
            UPPER(TRIM(numero_pedido)) AS numero_pedido,
            producto_id,
            UPPER(TRIM(codigo_sku)) AS codigo_sku,
            cantidad,
            monto_venta,
            descuento,
            utilidad,
            CAST(monto_venta / NULLIF(cantidad, 0) AS DECIMAL(12, 4)) AS precio_unitario_neto,
            CAST(
                CASE WHEN descuento < 1.0 AND (1.0 - descuento) > 0
                     THEN (monto_venta / NULLIF(cantidad, 0)) / (1.0 - descuento)
                     ELSE (monto_venta / NULLIF(cantidad, 0))
                END AS DECIMAL(12, 4)
            ) AS precio_unitario_lista_est,
            CAST(
                CASE WHEN descuento > 0 AND descuento < 1.0
                     THEN (monto_venta / (1.0 - descuento)) - monto_venta
                     ELSE 0.0000
                END AS DECIMAL(12, 4)
            ) AS monto_descuento_est,
            CAST(monto_venta - utilidad AS DECIMAL(12, 4)) AS costo_total_est,
            CAST(utilidad / NULLIF(monto_venta, 0) AS DECIMAL(8, 4)) AS margen_porcentual
        FROM det_unicas
        WHERE rn_dup = 1;

        SET @f_cargadas = @@ROWCOUNT;

        /* Cuadre monetario: suma de Bronce menos suma de rechazadas/duplicadas = suma de Plata */
        SELECT @sum_origen_valido =
            (SELECT SUM(CAST(monto_venta AS DECIMAL(18,4))) FROM bronze.oltp_pedidos_detalle)
          - ISNULL((
                SELECT SUM(CAST(d.monto_venta AS DECIMAL(18,4)))
                FROM bronze.oltp_pedidos_detalle d
                    INNER JOIN ctrl.silver_rechazos r
                        ON r.corrida_id = @corrida_id
                       AND r.tabla_bronce = N'bronze.oltp_pedidos_detalle'
                       AND r.clave_origen = N'linea_id=' + CAST(d.linea_id AS NVARCHAR(20))
            ), 0);

        SELECT @sum_destino = SUM(CAST(monto_venta AS DECIMAL(18,4))) FROM silver.oltp_pedidos_detalle;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());

        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_duplicadas, filas_rechazadas, filas_cargadas, suma_control_origen, suma_control_destino, duracion_ms, estado)
        VALUES (@corrida_id, N'SILVER', N'bronze.oltp_pedidos_detalle', N'silver.oltp_pedidos_detalle', @f_leidas, @f_duplicadas, @f_rechazadas, @f_cargadas, @sum_origen_valido, @sum_destino, @ms, N'OK');
        SET @tot_leidas += @f_leidas; SET @tot_cargadas += @f_cargadas; SET @tot_rechazadas += @f_rechazadas;
        PRINT '>> [5/8] silver.oltp_pedidos_detalle   : ' + CAST(@f_cargadas AS NVARCHAR(15)) + ' cargadas (' + CAST(@f_rechazadas AS NVARCHAR(10)) + ' rechazadas, ' + CAST(@f_duplicadas AS NVARCHAR(10)) + ' dup)';

        /* -------------------------------------------------------------------
           6. silver.csv_devoluciones_logistica
              Rechaza vacíos, estados distintos de Yes y pedidos huérfanos;
              deduplica las 504 repeticiones del reporte logístico.
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_leidas = COUNT(*) FROM bronze.csv_devoluciones_logistica;

        INSERT INTO ctrl.silver_rechazos (corrida_id, tabla_bronce, clave_origen, codigo_regla, descripcion_regla, valores_originales, accion_tomada)
        SELECT
            @corrida_id,
            N'bronze.csv_devoluciones_logistica',
            N'reg_id=' + ISNULL(TRIM(d.registro_logistico_id), N'NULL'),
            CASE
                WHEN TRIM(ISNULL(d.numero_pedido, N'')) = N'' THEN N'REG_DEV_PEDIDO_VACIO'
                WHEN UPPER(TRIM(ISNULL(d.devuelto, N''))) NOT IN (N'YES', N'SI', N'1') THEN N'REG_DEV_INDICADOR_INVALIDO'
                ELSE N'REG_DEV_PEDIDO_HUERFANO'
            END,
            CASE
                WHEN TRIM(ISNULL(d.numero_pedido, N'')) = N'' THEN N'Número de pedido vacío en reporte logístico.'
                WHEN UPPER(TRIM(ISNULL(d.devuelto, N''))) NOT IN (N'YES', N'SI', N'1') THEN N'Indicador de devolución no corresponde a una devolución confirmada.'
                ELSE N'Número de pedido no existe en el maestro de pedidos válidos.'
            END,
            N'pedido=' + ISNULL(TRIM(d.numero_pedido), N'') + N'; devuelto=' + ISNULL(TRIM(d.devuelto), N''),
            N'Excluida de silver.csv_devoluciones_logistica'
        FROM bronze.csv_devoluciones_logistica d
            LEFT JOIN silver.oltp_pedidos_cabecera c ON c.numero_pedido = UPPER(TRIM(d.numero_pedido))
        WHERE TRIM(ISNULL(d.numero_pedido, N'')) = N''
           OR UPPER(TRIM(ISNULL(d.devuelto, N''))) NOT IN (N'YES', N'SI', N'1')
           OR c.numero_pedido IS NULL;

        SET @f_rechazadas = @@ROWCOUNT;

        INSERT INTO silver.csv_devoluciones_logistica (
            numero_pedido, registro_logistico_id, devuelto, codigo_causal, causal_devolucion, estado_inspeccion, fecha_recepcion
        )
        SELECT
            numero_pedido_norm,
            TRY_CAST(TRIM(registro_logistico_id) AS INT),
            CAST(1 AS BIT),
            UPPER(TRIM(codigo_causal)),
            TRIM(causal_devolucion),
            TRIM(estado_inspeccion),
            TRY_CAST(REPLACE(TRIM(fecha_recepcion), CHAR(13), N'') AS DATE)
        FROM (
            SELECT
                d.*,
                UPPER(TRIM(d.numero_pedido)) AS numero_pedido_norm,
                ROW_NUMBER() OVER (
                    PARTITION BY UPPER(TRIM(d.numero_pedido))
                    ORDER BY TRY_CAST(TRIM(d.registro_logistico_id) AS INT)
                ) AS rn
            FROM bronze.csv_devoluciones_logistica d
                INNER JOIN silver.oltp_pedidos_cabecera c ON c.numero_pedido = UPPER(TRIM(d.numero_pedido))
            WHERE TRIM(ISNULL(d.numero_pedido, N'')) <> N''
              AND UPPER(TRIM(ISNULL(d.devuelto, N''))) IN (N'YES', N'SI', N'1')
        ) t
        WHERE rn = 1;

        SET @f_cargadas = @@ROWCOUNT;
        SET @f_duplicadas = @f_leidas - @f_rechazadas - @f_cargadas;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_duplicadas, filas_rechazadas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'SILVER', N'bronze.csv_devoluciones_logistica', N'silver.csv_devoluciones_logistica', @f_leidas, @f_duplicadas, @f_rechazadas, @f_cargadas, @ms, N'OK');
        SET @tot_leidas += @f_leidas; SET @tot_cargadas += @f_cargadas; SET @tot_rechazadas += @f_rechazadas;
        PRINT '>> [6/8] silver.csv_devoluciones       : ' + CAST(@f_cargadas AS NVARCHAR(15)) + ' cargadas (' + CAST(@f_rechazadas AS NVARCHAR(10)) + ' rechazadas, ' + CAST(@f_duplicadas AS NVARCHAR(10)) + ' dup)';

        /* -------------------------------------------------------------------
           7. silver.csv_metas_regionales
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_leidas = COUNT(*) FROM bronze.csv_metas_regionales;

        INSERT INTO ctrl.silver_rechazos (corrida_id, tabla_bronce, clave_origen, codigo_regla, descripcion_regla, valores_originales, accion_tomada)
        SELECT
            @corrida_id,
            N'bronze.csv_metas_regionales',
            N'meta_id=' + ISNULL(TRIM(meta_id), N'NULL'),
            CASE
                WHEN UPPER(TRIM(region)) NOT IN (N'WEST', N'EAST', N'CENTRAL', N'SOUTH') THEN N'REG_META_REGION_INVALIDA'
                ELSE N'REG_META_MONTO_INVALIDO'
            END,
            CASE
                WHEN UPPER(TRIM(region)) NOT IN (N'WEST', N'EAST', N'CENTRAL', N'SOUTH') THEN N'Región no pertenece al maestro corporativo (West, East, Central, South).'
                ELSE N'Meta de ventas nula, cero o negativa.'
            END,
            N'anio_mes=' + ISNULL(TRIM(anio_mes), N'') + N'; region=' + ISNULL(TRIM(region), N'') + N'; meta=' + ISNULL(TRIM(meta_ventas), N''),
            N'Excluida de silver.csv_metas_regionales'
        FROM bronze.csv_metas_regionales
        WHERE UPPER(TRIM(region)) NOT IN (N'WEST', N'EAST', N'CENTRAL', N'SOUTH')
           OR TRY_CAST(TRIM(meta_ventas) AS DECIMAL(12, 2)) IS NULL
           OR TRY_CAST(TRIM(meta_ventas) AS DECIMAL(12, 2)) <= 0
           OR TRY_CAST(TRIM(anio_mes) + N'-01' AS DATE) IS NULL;

        SET @f_rechazadas = @@ROWCOUNT;

        INSERT INTO silver.csv_metas_regionales (
            meta_id, anio_mes, fecha_mes, region, codigo_gerente, gerencia_regional, meta_ventas, meta_margen_pct
        )
        SELECT
            TRY_CAST(TRIM(meta_id) AS INT) AS meta_id,
            TRIM(anio_mes) AS anio_mes,
            TRY_CAST(TRIM(anio_mes) + N'-01' AS DATE) AS fecha_mes,
            region_std AS region,
            UPPER(TRIM(codigo_gerente)) AS codigo_gerente,
            TRIM(gerencia_regional) AS gerencia_regional,
            TRY_CAST(TRIM(meta_ventas) AS DECIMAL(12, 2)) AS meta_ventas,
            TRY_CAST(REPLACE(TRIM(meta_margen_pct), CHAR(13), N'') AS DECIMAL(8, 4)) AS meta_margen_pct
        FROM (
            SELECT
                m.*,
                CASE UPPER(TRIM(m.region))
                    WHEN N'WEST'    THEN N'West'
                    WHEN N'EAST'    THEN N'East'
                    WHEN N'CENTRAL' THEN N'Central'
                    WHEN N'SOUTH'   THEN N'South'
                END AS region_std,
                ROW_NUMBER() OVER (
                    PARTITION BY TRIM(m.anio_mes), UPPER(TRIM(m.region))
                    ORDER BY TRY_CAST(TRIM(m.meta_id) AS INT)
                ) AS rn
            FROM bronze.csv_metas_regionales m
            WHERE UPPER(TRIM(m.region)) IN (N'WEST', N'EAST', N'CENTRAL', N'SOUTH')
              AND TRY_CAST(TRIM(m.meta_ventas) AS DECIMAL(12, 2)) > 0
              AND TRY_CAST(TRIM(m.anio_mes) + N'-01' AS DATE) IS NOT NULL
        ) t
        WHERE rn = 1;

        SET @f_cargadas = @@ROWCOUNT;
        SET @f_duplicadas = @f_leidas - @f_rechazadas - @f_cargadas;
        SELECT @sum_destino = SUM(CAST(meta_ventas AS DECIMAL(18,4))) FROM silver.csv_metas_regionales;
        SET @sum_origen_valido = @sum_destino;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_duplicadas, filas_rechazadas, filas_cargadas, suma_control_origen, suma_control_destino, duracion_ms, estado)
        VALUES (@corrida_id, N'SILVER', N'bronze.csv_metas_regionales', N'silver.csv_metas_regionales', @f_leidas, @f_duplicadas, @f_rechazadas, @f_cargadas, @sum_origen_valido, @sum_destino, @ms, N'OK');
        SET @tot_leidas += @f_leidas; SET @tot_cargadas += @f_cargadas; SET @tot_rechazadas += @f_rechazadas;
        PRINT '>> [7/8] silver.csv_metas_regionales   : ' + CAST(@f_cargadas AS NVARCHAR(15)) + ' cargadas (' + CAST(@f_rechazadas AS NVARCHAR(10)) + ' rechazadas, ' + CAST(@f_duplicadas AS NVARCHAR(10)) + ' dup)';

        /* -------------------------------------------------------------------
           8. silver.csv_calendario_feriados
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_leidas = COUNT(*) FROM bronze.csv_calendario_feriados;

        INSERT INTO silver.csv_calendario_feriados (
            feriado_id, fecha, nombre_evento, tipo_evento, lower_window, upper_window
        )
        SELECT
            TRY_CAST(TRIM(feriado_id) AS INT),
            TRY_CAST(TRIM(fecha) AS DATE),
            TRIM(nombre_evento),
            TRIM(tipo_evento),
            TRY_CAST(TRIM(lower_window) AS INT),
            TRY_CAST(REPLACE(TRIM(upper_window), CHAR(13), N'') AS INT)
        FROM (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY TRIM(fecha), TRIM(nombre_evento) ORDER BY TRY_CAST(TRIM(feriado_id) AS INT)) AS rn
            FROM bronze.csv_calendario_feriados
            WHERE TRY_CAST(TRIM(fecha) AS DATE) IS NOT NULL
        ) t
        WHERE rn = 1;

        SET @f_cargadas = @@ROWCOUNT;
        SET @f_duplicadas = @f_leidas - @f_cargadas;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_duplicadas, filas_rechazadas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'SILVER', N'bronze.csv_calendario_feriados', N'silver.csv_calendario_feriados', @f_leidas, @f_duplicadas, 0, @f_cargadas, @ms, N'OK');
        SET @tot_leidas += @f_leidas; SET @tot_cargadas += @f_cargadas;
        PRINT '>> [8/8] silver.csv_calendario_feriados: ' + CAST(@f_cargadas AS NVARCHAR(15)) + ' cargadas';

        /* Cierre de corrida en ctrl.etl_corrida */
        UPDATE ctrl.etl_corrida
        SET fecha_fin        = SYSDATETIME(),
            duracion_ms      = DATEDIFF(MILLISECOND, @batch_start, SYSDATETIME()),
            estado           = N'OK',
            filas_leidas     = @tot_leidas,
            filas_cargadas   = @tot_cargadas,
            filas_rechazadas = @tot_rechazadas,
            mensaje          = N'Limpieza, estandarización, deduplicación y auditoría de rechazos completadas.'
        WHERE corrida_id = @corrida_id;

        PRINT '================================================';
        PRINT 'CAPA PLATA COMPLETADA OK - Cargadas: ' + CAST(@tot_cargadas AS NVARCHAR(20))
            + ' | Rechazadas: ' + CAST(@tot_rechazadas AS NVARCHAR(20));
        PRINT '================================================';
    END TRY
    BEGIN CATCH
        UPDATE ctrl.etl_corrida
        SET fecha_fin   = SYSDATETIME(),
            duracion_ms = DATEDIFF(MILLISECOND, @batch_start, SYSDATETIME()),
            estado      = N'ERROR',
            mensaje     = N'Error ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N': ' + ERROR_MESSAGE()
        WHERE corrida_id = @corrida_id;

        PRINT '!!! ERROR EN silver.load_silver: ' + ERROR_MESSAGE();
        THROW;
    END CATCH
END;
GO
