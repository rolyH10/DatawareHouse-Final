-- CONECTAR A LA BASE: DW_LaMasiaFC (Perfil VS Code: PF - DW_LaMasiaFC)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Archivo: sql/02_silver/01_ddl_silver.sql
===============================================================================
Propósito (Requisito R3):
    Crea las 8 tablas limpias, tipadas y estandarizadas del esquema 'silver'
    (una tabla en Plata por cada tabla de Bronce):
      1. silver.oltp_clientes
      2. silver.oltp_ubicaciones
      3. silver.oltp_productos
      4. silver.oltp_pedidos_cabecera
      5. silver.oltp_pedidos_detalle
      6. silver.csv_devoluciones_logistica
      7. silver.csv_metas_regionales
      8. silver.csv_calendario_feriados

Criterios de diseño en Plata:
    - Tipos de datos fuertes (INT, DATE, DECIMAL(12,4), BIT).
    - Claves primarias garantizadas tras deduplicación documentada.
    - Columnas derivadas de negocio a nivel de fila y metadato dwh_fecha_carga.
===============================================================================
*/

USE DW_LaMasiaFC;
GO

IF OBJECT_ID(N'silver.oltp_pedidos_detalle', N'U') IS NOT NULL DROP TABLE silver.oltp_pedidos_detalle;
IF OBJECT_ID(N'silver.csv_devoluciones_logistica', N'U') IS NOT NULL DROP TABLE silver.csv_devoluciones_logistica;
IF OBJECT_ID(N'silver.oltp_pedidos_cabecera', N'U') IS NOT NULL DROP TABLE silver.oltp_pedidos_cabecera;
IF OBJECT_ID(N'silver.oltp_productos', N'U') IS NOT NULL DROP TABLE silver.oltp_productos;
IF OBJECT_ID(N'silver.oltp_ubicaciones', N'U') IS NOT NULL DROP TABLE silver.oltp_ubicaciones;
IF OBJECT_ID(N'silver.oltp_clientes', N'U') IS NOT NULL DROP TABLE silver.oltp_clientes;
IF OBJECT_ID(N'silver.csv_metas_regionales', N'U') IS NOT NULL DROP TABLE silver.csv_metas_regionales;
IF OBJECT_ID(N'silver.csv_calendario_feriados', N'U') IS NOT NULL DROP TABLE silver.csv_calendario_feriados;
GO

/* 1. Clientes estandarizados */
CREATE TABLE silver.oltp_clientes (
    cliente_id              INT             NOT NULL PRIMARY KEY,
    codigo_cliente          NVARCHAR(30)    NOT NULL UNIQUE,
    segmento                NVARCHAR(40)    NOT NULL,
    fecha_alta              DATE            NOT NULL,
    estado_registro         NVARCHAR(20)    NOT NULL,
    dwh_fecha_carga         DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

/* 2. Ubicaciones limpias y códigos postales normalizados a 5 dígitos */
CREATE TABLE silver.oltp_ubicaciones (
    ubicacion_id            INT             NOT NULL PRIMARY KEY,
    pais                    NVARCHAR(50)    NOT NULL,
    region                  NVARCHAR(30)    NOT NULL,
    estado                  NVARCHAR(80)    NOT NULL,
    ciudad                  NVARCHAR(100)   NOT NULL,
    codigo_postal           NVARCHAR(10)    NOT NULL,
    dwh_fecha_carga         DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

/* 3. Productos con código SKU desambiguado y precios validados */
CREATE TABLE silver.oltp_productos (
    producto_id             INT             NOT NULL PRIMARY KEY,
    codigo_sku_origen       NVARCHAR(50)    NOT NULL,
    codigo_sku_unico        NVARCHAR(60)    NOT NULL UNIQUE,
    categoria               NVARCHAR(60)    NOT NULL,
    subcategoria            NVARCHAR(60)    NOT NULL,
    nombre_producto         NVARCHAR(300)   NOT NULL,
    precio_referencia       DECIMAL(12, 2)  NOT NULL,
    dwh_fecha_carga         DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

/* 4. Cabeceras de pedido válidas (fechas coherentes y modo de envío normalizado) */
CREATE TABLE silver.oltp_pedidos_cabecera (
    pedido_id_interno       INT             NOT NULL PRIMARY KEY,
    numero_pedido           NVARCHAR(40)    NOT NULL UNIQUE,
    fecha_pedido            DATE            NOT NULL,
    fecha_envio             DATE            NOT NULL,
    dias_despacho           INT             NOT NULL,
    modo_envio              NVARCHAR(40)    NOT NULL,
    cliente_id              INT             NOT NULL,
    ubicacion_id            INT             NOT NULL,
    dwh_fecha_carga         DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

/* 5. Líneas de venta limpias, sin duplicados exactos ni importes/cantidades inválidas */
CREATE TABLE silver.oltp_pedidos_detalle (
    linea_id                    INT             NOT NULL PRIMARY KEY,
    numero_pedido               NVARCHAR(40)    NOT NULL,
    producto_id                 INT             NOT NULL,
    codigo_sku                  NVARCHAR(50)    NOT NULL,
    cantidad                    INT             NOT NULL,
    monto_venta                 DECIMAL(12, 4)  NOT NULL,
    descuento                   DECIMAL(8, 4)   NOT NULL,
    utilidad                    DECIMAL(12, 4)  NOT NULL,
    precio_unitario_neto        DECIMAL(12, 4)  NOT NULL,
    precio_unitario_lista_est   DECIMAL(12, 4)  NOT NULL,
    monto_descuento_est         DECIMAL(12, 4)  NOT NULL,
    costo_total_est             DECIMAL(12, 4)  NOT NULL,
    margen_porcentual           DECIMAL(8, 4)   NOT NULL,
    dwh_fecha_carga             DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

/* 6. Devoluciones logísticas deduplicadas (una fila por pedido devuelto válido) */
CREATE TABLE silver.csv_devoluciones_logistica (
    numero_pedido           NVARCHAR(40)    NOT NULL PRIMARY KEY,
    registro_logistico_id   INT             NOT NULL,
    devuelto                BIT             NOT NULL,
    codigo_causal           NVARCHAR(30)    NOT NULL,
    causal_devolucion       NVARCHAR(120)   NOT NULL,
    estado_inspeccion       NVARCHAR(80)    NOT NULL,
    fecha_recepcion         DATE            NOT NULL,
    dwh_fecha_carga         DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

/* 7. Metas comerciales mensuales por región tipadas y sin duplicados */
CREATE TABLE silver.csv_metas_regionales (
    meta_id                 INT             NOT NULL PRIMARY KEY,
    anio_mes                NVARCHAR(7)     NOT NULL,
    fecha_mes               DATE            NOT NULL,
    region                  NVARCHAR(30)    NOT NULL,
    codigo_gerente          NVARCHAR(30)    NOT NULL,
    gerencia_regional       NVARCHAR(100)   NOT NULL,
    meta_ventas             DECIMAL(12, 2)  NOT NULL,
    meta_margen_pct         DECIMAL(8, 4)   NOT NULL,
    dwh_fecha_carga         DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT UQ_silver_metas_mes_region UNIQUE (anio_mes, region)
);
GO

/* 8. Calendario de feriados y eventos comerciales tipado */
CREATE TABLE silver.csv_calendario_feriados (
    feriado_id              INT             NOT NULL PRIMARY KEY,
    fecha                   DATE            NOT NULL,
    nombre_evento           NVARCHAR(100)   NOT NULL,
    tipo_evento             NVARCHAR(60)    NOT NULL,
    lower_window            INT             NOT NULL,
    upper_window            INT             NOT NULL,
    dwh_fecha_carga         DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

PRINT '>> Las 8 tablas de la Capa Plata (silver) fueron creadas correctamente.';
GO
