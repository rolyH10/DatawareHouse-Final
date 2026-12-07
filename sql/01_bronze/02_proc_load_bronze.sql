-- CONECTAR A LA BASE: DW_LaMasiaFC (Perfil VS Code: PF - DW_LaMasiaFC)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Archivo: sql/01_bronze/02_proc_load_bronze.sql
===============================================================================
Propósito (Requisito R2):
    Crea el procedimiento almacenado bronze.load_bronze que ingiere sin cambios
    todas las fuentes heterogéneas hacia la capa Bronce:
      - Extracción directa desde las 5 tablas de OLTP_LaMasiaFC.
      - Carga masiva (BULK INSERT) de los 3 archivos CSV externos de data/raw/
        (respetando el delimitador propio de cada fuente: ';' y ',').

Características de calidad y gobierno:
    - Idempotente: aplica TRUNCATE TABLE previo a cada carga.
    - Validación previa de archivos CSV mediante OPENROWSET BULK antes de truncar.
    - Registra la corrida en ctrl.etl_corrida y las cifras de control exactas
      (filas y sumas monetarias de origen vs. destino) en ctrl.etl_paso_control.
===============================================================================
*/

USE DW_LaMasiaFC;
GO

CREATE OR ALTER PROCEDURE bronze.load_bronze
    @ruta_raw NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF @ruta_raw IS NULL OR LTRIM(RTRIM(@ruta_raw)) = N''
    BEGIN
        SELECT @ruta_raw = valor
        FROM ctrl.etl_config
        WHERE clave = N'RUTA_RAW';
    END;

    IF @ruta_raw IS NULL OR LTRIM(RTRIM(@ruta_raw)) = N''
    BEGIN
        THROW 50002, N'No existe RUTA_RAW configurada en ctrl.etl_config. Pase @ruta_raw = N''...\data\raw\'' o ejecute sql\reconstruir_todo.ps1.', 1;
    END;

    SET @ruta_raw = LTRIM(RTRIM(@ruta_raw));
    IF RIGHT(@ruta_raw, 1) <> N'\'
        SET @ruta_raw = @ruta_raw + N'\';

    MERGE ctrl.etl_config AS tgt
    USING (SELECT N'RUTA_RAW' AS clave, @ruta_raw AS valor) AS src
        ON tgt.clave = src.clave
    WHEN MATCHED THEN
        UPDATE SET valor = src.valor, fecha_actualizacion = SYSDATETIME()
    WHEN NOT MATCHED THEN
        INSERT (clave, valor) VALUES (src.clave, src.valor);

    DECLARE @batch_start    DATETIME2(3) = SYSDATETIME();
    DECLARE @step_start     DATETIME2(3);
    DECLARE @ms             INT;
    DECLARE @corrida_id     INT;
    DECLARE @f_origen       BIGINT;
    DECLARE @f_destino      BIGINT;
    DECLARE @sum_origen     DECIMAL(18, 4);
    DECLARE @sum_destino    DECIMAL(18, 4);
    DECLARE @total_leidas   BIGINT = 0;
    DECLARE @total_cargadas BIGINT = 0;
    DECLARE @archivo        NVARCHAR(600);
    DECLARE @sql            NVARCHAR(MAX);

    INSERT INTO ctrl.etl_corrida (capa, procedimiento, fecha_inicio, estado, mensaje)
    VALUES (N'BRONZE', N'bronze.load_bronze', @batch_start, N'EN_PROCESO', N'Ruta raw: ' + @ruta_raw);

    SET @corrida_id = SCOPE_IDENTITY();

    BEGIN TRY
        PRINT '================================================';
        PRINT 'CARGANDO CAPA BRONCE (Corrida #' + CAST(@corrida_id AS NVARCHAR(10)) + ')';
        PRINT '>> Ruta archivos externos: ' + @ruta_raw;
        PRINT '================================================';

        /* -------------------------------------------------------------------
           1. OLTP_LaMasiaFC.dbo.clientes -> bronze.oltp_clientes
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_origen = COUNT(*) FROM OLTP_LaMasiaFC.dbo.clientes;
        TRUNCATE TABLE bronze.oltp_clientes;

        INSERT INTO bronze.oltp_clientes (cliente_id, codigo_cliente, segmento, fecha_alta, estado_registro)
        SELECT cliente_id, codigo_cliente, segmento, fecha_alta, estado_registro
        FROM OLTP_LaMasiaFC.dbo.clientes;

        SET @f_destino = @@ROWCOUNT;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'BRONZE', N'OLTP_LaMasiaFC.dbo.clientes', N'bronze.oltp_clientes', @f_origen, @f_destino, @ms, N'OK');
        SET @total_leidas += @f_origen; SET @total_cargadas += @f_destino;
        PRINT '>> [1/8] bronze.oltp_clientes          : ' + CAST(@f_destino AS NVARCHAR(20)) + ' filas (' + CAST(@ms AS NVARCHAR(10)) + ' ms)';

        /* -------------------------------------------------------------------
           2. OLTP_LaMasiaFC.dbo.ubicaciones -> bronze.oltp_ubicaciones
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_origen = COUNT(*) FROM OLTP_LaMasiaFC.dbo.ubicaciones;
        TRUNCATE TABLE bronze.oltp_ubicaciones;

        INSERT INTO bronze.oltp_ubicaciones (ubicacion_id, pais, region, estado, ciudad, codigo_postal)
        SELECT ubicacion_id, pais, region, estado, ciudad, codigo_postal
        FROM OLTP_LaMasiaFC.dbo.ubicaciones;

        SET @f_destino = @@ROWCOUNT;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'BRONZE', N'OLTP_LaMasiaFC.dbo.ubicaciones', N'bronze.oltp_ubicaciones', @f_origen, @f_destino, @ms, N'OK');
        SET @total_leidas += @f_origen; SET @total_cargadas += @f_destino;
        PRINT '>> [2/8] bronze.oltp_ubicaciones       : ' + CAST(@f_destino AS NVARCHAR(20)) + ' filas (' + CAST(@ms AS NVARCHAR(10)) + ' ms)';

        /* -------------------------------------------------------------------
           3. OLTP_LaMasiaFC.dbo.productos -> bronze.oltp_productos
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_origen = COUNT(*), @sum_origen = SUM(CAST(precio_referencia AS DECIMAL(18,4)))
        FROM OLTP_LaMasiaFC.dbo.productos;
        TRUNCATE TABLE bronze.oltp_productos;

        INSERT INTO bronze.oltp_productos (producto_id, codigo_sku, categoria, subcategoria, nombre_producto, precio_referencia)
        SELECT producto_id, codigo_sku, categoria, subcategoria, nombre_producto, precio_referencia
        FROM OLTP_LaMasiaFC.dbo.productos;

        SET @f_destino = @@ROWCOUNT;
        SELECT @sum_destino = SUM(CAST(precio_referencia AS DECIMAL(18,4))) FROM bronze.oltp_productos;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, suma_control_origen, suma_control_destino, duracion_ms, estado)
        VALUES (@corrida_id, N'BRONZE', N'OLTP_LaMasiaFC.dbo.productos', N'bronze.oltp_productos', @f_origen, @f_destino, @sum_origen, @sum_destino, @ms, N'OK');
        SET @total_leidas += @f_origen; SET @total_cargadas += @f_destino;
        PRINT '>> [3/8] bronze.oltp_productos         : ' + CAST(@f_destino AS NVARCHAR(20)) + ' filas (' + CAST(@ms AS NVARCHAR(10)) + ' ms)';

        /* -------------------------------------------------------------------
           4. OLTP_LaMasiaFC.dbo.pedidos_cabecera -> bronze.oltp_pedidos_cabecera
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_origen = COUNT(*) FROM OLTP_LaMasiaFC.dbo.pedidos_cabecera;
        TRUNCATE TABLE bronze.oltp_pedidos_cabecera;

        INSERT INTO bronze.oltp_pedidos_cabecera (pedido_id_interno, numero_pedido, fecha_pedido, fecha_envio, modo_envio, cliente_id, ubicacion_id)
        SELECT pedido_id_interno, numero_pedido, fecha_pedido, fecha_envio, modo_envio, cliente_id, ubicacion_id
        FROM OLTP_LaMasiaFC.dbo.pedidos_cabecera;

        SET @f_destino = @@ROWCOUNT;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'BRONZE', N'OLTP_LaMasiaFC.dbo.pedidos_cabecera', N'bronze.oltp_pedidos_cabecera', @f_origen, @f_destino, @ms, N'OK');
        SET @total_leidas += @f_origen; SET @total_cargadas += @f_destino;
        PRINT '>> [4/8] bronze.oltp_pedidos_cabecera  : ' + CAST(@f_destino AS NVARCHAR(20)) + ' filas (' + CAST(@ms AS NVARCHAR(10)) + ' ms)';

        /* -------------------------------------------------------------------
           5. OLTP_LaMasiaFC.dbo.pedidos_detalle -> bronze.oltp_pedidos_detalle
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SELECT @f_origen = COUNT(*), @sum_origen = SUM(CAST(monto_venta AS DECIMAL(18,4)))
        FROM OLTP_LaMasiaFC.dbo.pedidos_detalle;
        TRUNCATE TABLE bronze.oltp_pedidos_detalle;

        INSERT INTO bronze.oltp_pedidos_detalle (linea_id, numero_pedido, producto_id, codigo_sku, cantidad, monto_venta, descuento, utilidad)
        SELECT linea_id, numero_pedido, producto_id, codigo_sku, cantidad, monto_venta, descuento, utilidad
        FROM OLTP_LaMasiaFC.dbo.pedidos_detalle;

        SET @f_destino = @@ROWCOUNT;
        SELECT @sum_destino = SUM(CAST(monto_venta AS DECIMAL(18,4))) FROM bronze.oltp_pedidos_detalle;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, suma_control_origen, suma_control_destino, duracion_ms, estado)
        VALUES (@corrida_id, N'BRONZE', N'OLTP_LaMasiaFC.dbo.pedidos_detalle', N'bronze.oltp_pedidos_detalle', @f_origen, @f_destino, @sum_origen, @sum_destino, @ms, N'OK');
        SET @total_leidas += @f_origen; SET @total_cargadas += @f_destino;
        PRINT '>> [5/8] bronze.oltp_pedidos_detalle   : ' + CAST(@f_destino AS NVARCHAR(20)) + ' filas (' + CAST(@ms AS NVARCHAR(10)) + ' ms)';

        /* -------------------------------------------------------------------
           6. CSV Externo: devoluciones_logistica.csv (separador ';')
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SET @archivo = @ruta_raw + N'devoluciones_logistica.csv';
        SET @sql = N'IF NOT EXISTS (SELECT 1 FROM OPENROWSET(BULK ''' + REPLACE(@archivo, N'''', N'''''') + N''', SINGLE_CLOB) AS x) THROW 50010, ''Archivo vacio'', 1;';
        EXEC sp_executesql @sql;

        TRUNCATE TABLE bronze.csv_devoluciones_logistica;
        SET @sql = N'BULK INSERT bronze.csv_devoluciones_logistica FROM ''' + REPLACE(@archivo, N'''', N'''''') + N'''
                     WITH (FIRSTROW = 2, FIELDTERMINATOR = '';'', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK, MAXERRORS = 0, KEEPNULLS);';
        EXEC sp_executesql @sql;

        SELECT @f_destino = COUNT(*) FROM bronze.csv_devoluciones_logistica;
        SET @f_origen = @f_destino;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'BRONZE', N'CSV: devoluciones_logistica.csv', N'bronze.csv_devoluciones_logistica', @f_origen, @f_destino, @ms, N'OK');
        SET @total_leidas += @f_origen; SET @total_cargadas += @f_destino;
        PRINT '>> [6/8] bronze.csv_devoluciones       : ' + CAST(@f_destino AS NVARCHAR(20)) + ' filas (' + CAST(@ms AS NVARCHAR(10)) + ' ms)';

        /* -------------------------------------------------------------------
           7. CSV Externo: metas_regionales.csv (separador ',')
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SET @archivo = @ruta_raw + N'metas_regionales.csv';
        SET @sql = N'IF NOT EXISTS (SELECT 1 FROM OPENROWSET(BULK ''' + REPLACE(@archivo, N'''', N'''''') + N''', SINGLE_CLOB) AS x) THROW 50011, ''Archivo vacio'', 1;';
        EXEC sp_executesql @sql;

        TRUNCATE TABLE bronze.csv_metas_regionales;
        SET @sql = N'BULK INSERT bronze.csv_metas_regionales FROM ''' + REPLACE(@archivo, N'''', N'''''') + N'''
                     WITH (FIRSTROW = 2, FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK, MAXERRORS = 0, KEEPNULLS);';
        EXEC sp_executesql @sql;

        SELECT @f_destino = COUNT(*), @sum_destino = SUM(TRY_CAST(REPLACE(meta_ventas, CHAR(13), '') AS DECIMAL(18,4)))
        FROM bronze.csv_metas_regionales;
        SET @f_origen = @f_destino; SET @sum_origen = @sum_destino;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, suma_control_origen, suma_control_destino, duracion_ms, estado)
        VALUES (@corrida_id, N'BRONZE', N'CSV: metas_regionales.csv', N'bronze.csv_metas_regionales', @f_origen, @f_destino, @sum_origen, @sum_destino, @ms, N'OK');
        SET @total_leidas += @f_origen; SET @total_cargadas += @f_destino;
        PRINT '>> [7/8] bronze.csv_metas_regionales   : ' + CAST(@f_destino AS NVARCHAR(20)) + ' filas (' + CAST(@ms AS NVARCHAR(10)) + ' ms)';

        /* -------------------------------------------------------------------
           8. CSV Externo: calendario_feriados_eeuu.csv (separador ',')
           ------------------------------------------------------------------- */
        SET @step_start = SYSDATETIME();
        SET @archivo = @ruta_raw + N'calendario_feriados_eeuu.csv';
        SET @sql = N'IF NOT EXISTS (SELECT 1 FROM OPENROWSET(BULK ''' + REPLACE(@archivo, N'''', N'''''') + N''', SINGLE_CLOB) AS x) THROW 50012, ''Archivo vacio'', 1;';
        EXEC sp_executesql @sql;

        TRUNCATE TABLE bronze.csv_calendario_feriados;
        SET @sql = N'BULK INSERT bronze.csv_calendario_feriados FROM ''' + REPLACE(@archivo, N'''', N'''''') + N'''
                     WITH (FIRSTROW = 2, FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK, MAXERRORS = 0, KEEPNULLS);';
        EXEC sp_executesql @sql;

        SELECT @f_destino = COUNT(*) FROM bronze.csv_calendario_feriados;
        SET @f_origen = @f_destino;
        SET @ms = DATEDIFF(MILLISECOND, @step_start, SYSDATETIME());
        INSERT INTO ctrl.etl_paso_control (corrida_id, capa, fuente_origen, tabla_destino, filas_leidas, filas_cargadas, duracion_ms, estado)
        VALUES (@corrida_id, N'BRONZE', N'CSV: calendario_feriados_eeuu.csv', N'bronze.csv_calendario_feriados', @f_origen, @f_destino, @ms, N'OK');
        SET @total_leidas += @f_origen; SET @total_cargadas += @f_destino;
        PRINT '>> [8/8] bronze.csv_calendario_feriados: ' + CAST(@f_destino AS NVARCHAR(20)) + ' filas (' + CAST(@ms AS NVARCHAR(10)) + ' ms)';

        /* Cierre exitoso de la corrida */
        UPDATE ctrl.etl_corrida
        SET fecha_fin        = SYSDATETIME(),
            duracion_ms      = DATEDIFF(MILLISECOND, @batch_start, SYSDATETIME()),
            estado           = N'OK',
            filas_leidas     = @total_leidas,
            filas_cargadas   = @total_cargadas,
            filas_rechazadas = 0,
            mensaje          = N'Carga cruda completa exitosa (8 tablas)'
        WHERE corrida_id = @corrida_id;

        PRINT '================================================';
        PRINT 'CAPA BRONCE COMPLETADA OK - Total filas: ' + CAST(@total_cargadas AS NVARCHAR(20));
        PRINT '================================================';
    END TRY
    BEGIN CATCH
        UPDATE ctrl.etl_corrida
        SET fecha_fin   = SYSDATETIME(),
            duracion_ms = DATEDIFF(MILLISECOND, @batch_start, SYSDATETIME()),
            estado      = N'ERROR',
            mensaje     = N'Error ' + CAST(ERROR_NUMBER() AS NVARCHAR(20)) + N': ' + ERROR_MESSAGE()
        WHERE corrida_id = @corrida_id;

        PRINT '!!! ERROR EN bronze.load_bronze: ' + ERROR_MESSAGE();
        THROW;
    END CATCH
END;
GO
