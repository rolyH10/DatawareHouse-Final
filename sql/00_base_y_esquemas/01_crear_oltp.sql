-- CONECTAR A LA BASE: OLTP_LaMasiaFC (Perfil VS Code: PF - OLTP_LaMasiaFC | Usa master al recrearla)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Archivo: sql/00_base_y_esquemas/01_crear_oltp.sql
===============================================================================
Propósito:
    1) Crea desde cero la base de datos operacional transaccional 'OLTP_LaMasiaFC'
       (modelo relacional normalizado en 3FN que representa el sistema comercial
       transaccional de la empresa).
    2) Define las 5 tablas operacionales:
         - dbo.clientes          (793 clientes anonimizados sin PII)
         - dbo.ubicaciones       (632 ubicaciones geográficas)
         - dbo.productos         (1,894 productos del catálogo comercial)
         - dbo.pedidos_cabecera  (5,011 cabeceras de pedido, 2015-2018)
         - dbo.pedidos_detalle   (10,005 líneas transaccionales de venta)
    3) Crea el procedimiento dbo.cargar_semilla_oltp para poblar las tablas desde
       data/raw/oltp_seed/ de forma reproducible en cualquier servidor.
===============================================================================
*/

USE master;
GO

IF EXISTS (SELECT 1 FROM sys.databases WHERE name = N'OLTP_LaMasiaFC')
BEGIN
    ALTER DATABASE OLTP_LaMasiaFC SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE OLTP_LaMasiaFC;
END;
GO

CREATE DATABASE OLTP_LaMasiaFC;
GO

USE OLTP_LaMasiaFC;
GO

/* 1. Tabla maestra de clientes (anonimizada: sin nombres personales, CI ni correos) */
CREATE TABLE dbo.clientes (
    cliente_id          INT             NOT NULL PRIMARY KEY,
    codigo_cliente      NVARCHAR(30)    NOT NULL UNIQUE,
    segmento            NVARCHAR(50)    NOT NULL,
    fecha_alta          DATE            NOT NULL,
    estado_registro     NVARCHAR(20)    NOT NULL
);
GO

/* 2. Tabla maestra de ubicaciones geográficas */
CREATE TABLE dbo.ubicaciones (
    ubicacion_id        INT             NOT NULL PRIMARY KEY,
    pais                NVARCHAR(50)    NOT NULL,
    region              NVARCHAR(50)    NOT NULL,
    estado              NVARCHAR(80)    NOT NULL,
    ciudad              NVARCHAR(100)   NOT NULL,
    codigo_postal       NVARCHAR(20)    NULL
);
GO

/* 3. Tabla maestra de productos */
CREATE TABLE dbo.productos (
    producto_id         INT             NOT NULL PRIMARY KEY,
    codigo_sku          NVARCHAR(50)    NOT NULL,
    categoria           NVARCHAR(60)    NOT NULL,
    subcategoria        NVARCHAR(60)    NOT NULL,
    nombre_producto     NVARCHAR(300)   NOT NULL,
    precio_referencia   DECIMAL(12, 2)  NOT NULL
);
GO

/* 4. Cabecera transaccional de pedidos
      Nota: El sistema legado carece de restricción CHECK(fecha_envio >= fecha_pedido),
      lo que permitió el ingreso histórico de registros con fechas invertidas que
      serán auditados y rechazados en la Capa Plata del Data Warehouse. */
CREATE TABLE dbo.pedidos_cabecera (
    pedido_id_interno   INT             NOT NULL PRIMARY KEY,
    numero_pedido       NVARCHAR(40)    NOT NULL UNIQUE,
    fecha_pedido        DATE            NOT NULL,
    fecha_envio         DATE            NOT NULL,
    modo_envio          NVARCHAR(50)    NOT NULL,
    cliente_id          INT             NOT NULL REFERENCES dbo.clientes(cliente_id),
    ubicacion_id        INT             NOT NULL REFERENCES dbo.ubicaciones(ubicacion_id)
);
GO

/* 5. Detalle transaccional de líneas de pedido */
CREATE TABLE dbo.pedidos_detalle (
    linea_id            INT             NOT NULL PRIMARY KEY,
    numero_pedido       NVARCHAR(40)    NOT NULL REFERENCES dbo.pedidos_cabecera(numero_pedido),
    producto_id         INT             NOT NULL REFERENCES dbo.productos(producto_id),
    codigo_sku          NVARCHAR(50)    NOT NULL,
    cantidad            INT             NOT NULL,
    monto_venta         DECIMAL(12, 4)  NOT NULL,
    descuento           DECIMAL(8, 4)   NOT NULL,
    utilidad            DECIMAL(12, 4)  NOT NULL
);
GO

/* 6. Procedimiento para poblar la base operacional desde data/raw/oltp_seed/ */
CREATE OR ALTER PROCEDURE dbo.cargar_semilla_oltp
    @ruta_raw NVARCHAR(500) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF (@ruta_raw IS NULL OR LTRIM(RTRIM(@ruta_raw)) = N'')
       AND OBJECT_ID(N'DW_LaMasiaFC.ctrl.etl_config', N'U') IS NOT NULL
    BEGIN
        EXEC sp_executesql
            N'SELECT @v = valor FROM DW_LaMasiaFC.ctrl.etl_config WHERE clave = N''RUTA_RAW'';',
            N'@v NVARCHAR(500) OUTPUT',
            @v = @ruta_raw OUTPUT;
    END;

    IF @ruta_raw IS NULL OR LTRIM(RTRIM(@ruta_raw)) = N''
    BEGIN
        THROW 50001, N'Debe indicar @ruta_raw (ruta a la carpeta data\raw\ del repositorio) o ejecutar sql\reconstruir_todo.ps1 (o definir DW_RUTA_RAW antes de sqlcmd).', 1;
    END;

    SET @ruta_raw = LTRIM(RTRIM(@ruta_raw));
    IF RIGHT(@ruta_raw, 1) <> N'\'
        SET @ruta_raw = @ruta_raw + N'\';

    DECLARE @ruta_seed NVARCHAR(600) = @ruta_raw + N'oltp_seed\';
    DECLARE @sql NVARCHAR(MAX);

    PRINT '====================================================';
    PRINT 'POBLANDO BASE OPERACIONAL OLTP_LaMasiaFC';
    PRINT '>> Carpeta semilla: ' + @ruta_seed;
    PRINT '====================================================';

    /* Limpieza en orden inverso de claves foráneas */
    DELETE FROM dbo.pedidos_detalle;
    DELETE FROM dbo.pedidos_cabecera;
    DELETE FROM dbo.productos;
    DELETE FROM dbo.ubicaciones;
    DELETE FROM dbo.clientes;

    SET @sql = N'BULK INSERT dbo.clientes FROM ''' + REPLACE(@ruta_seed + N'clientes.csv', N'''', N'''''') + N'''
                 WITH (FIRSTROW = 2, FIELDTERMINATOR = ''|'', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK, KEEPNULLS);';
    EXEC sp_executesql @sql;

    SET @sql = N'BULK INSERT dbo.ubicaciones FROM ''' + REPLACE(@ruta_seed + N'ubicaciones.csv', N'''', N'''''') + N'''
                 WITH (FIRSTROW = 2, FIELDTERMINATOR = ''|'', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK, KEEPNULLS);';
    EXEC sp_executesql @sql;

    SET @sql = N'BULK INSERT dbo.productos FROM ''' + REPLACE(@ruta_seed + N'productos.csv', N'''', N'''''') + N'''
                 WITH (FIRSTROW = 2, FIELDTERMINATOR = ''|'', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK, KEEPNULLS);';
    EXEC sp_executesql @sql;

    SET @sql = N'BULK INSERT dbo.pedidos_cabecera FROM ''' + REPLACE(@ruta_seed + N'pedidos_cabecera.csv', N'''', N'''''') + N'''
                 WITH (FIRSTROW = 2, FIELDTERMINATOR = ''|'', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK, KEEPNULLS);';
    EXEC sp_executesql @sql;

    SET @sql = N'BULK INSERT dbo.pedidos_detalle FROM ''' + REPLACE(@ruta_seed + N'pedidos_detalle.csv', N'''', N'''''') + N'''
                 WITH (FIRSTROW = 2, FIELDTERMINATOR = ''|'', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK, KEEPNULLS);';
    EXEC sp_executesql @sql;

    SELECT
        (SELECT COUNT(*) FROM dbo.clientes)         AS oltp_clientes,
        (SELECT COUNT(*) FROM dbo.ubicaciones)      AS oltp_ubicaciones,
        (SELECT COUNT(*) FROM dbo.productos)        AS oltp_productos,
        (SELECT COUNT(*) FROM dbo.pedidos_cabecera) AS oltp_pedidos_cabecera,
        (SELECT COUNT(*) FROM dbo.pedidos_detalle)  AS oltp_pedidos_detalle;

    PRINT '>> Base OLTP_LaMasiaFC poblada correctamente.';
END;
GO
