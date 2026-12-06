-- CONECTAR A LA BASE: DW_LaMasiaFC (Perfil VS Code: PF - DW_LaMasiaFC)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Archivo: sql/01_bronze/01_ddl_bronze.sql
===============================================================================
Propósito (Requisito R2):
    Crea las 8 tablas en bruto del esquema 'bronze' en DW_LaMasiaFC:
      - 5 tablas provenientes del sistema transaccional OLTP_LaMasiaFC:
          1. bronze.oltp_clientes
          2. bronze.oltp_ubicaciones
          3. bronze.oltp_productos
          4. bronze.oltp_pedidos_cabecera
          5. bronze.oltp_pedidos_detalle
      - 3 tablas provenientes de archivos planos externos heterogéneos (CSV):
          6. bronze.csv_devoluciones_logistica   (separador ';')
          7. bronze.csv_metas_regionales         (separador ',')
          8. bronze.csv_calendario_feriados      (separador ',')

Criterios de diseño en Bronce:
    - Cero transformaciones: captura fiel del origen para trazabilidad total.
    - Sin PRIMARY KEY, FOREIGN KEY ni restricciones CHECK que bloqueen la ingesta.
    - En fuentes CSV las columnas se reciben como texto (NVARCHAR) para evitar
      rechazos silenciosos en BULK INSERT y delegar el tipado/rechazo a Plata.
===============================================================================
*/

USE DW_LaMasiaFC;
GO

/* ===========================================================================
   FUENTE 1: Tablas extraídas del sistema transaccional OLTP_LaMasiaFC
   =========================================================================== */

IF OBJECT_ID(N'bronze.oltp_clientes', N'U') IS NOT NULL
    DROP TABLE bronze.oltp_clientes;
GO
CREATE TABLE bronze.oltp_clientes (
    cliente_id              INT,
    codigo_cliente          NVARCHAR(50),
    segmento                NVARCHAR(80),
    fecha_alta              DATE,
    estado_registro         NVARCHAR(40)
);
GO

IF OBJECT_ID(N'bronze.oltp_ubicaciones', N'U') IS NOT NULL
    DROP TABLE bronze.oltp_ubicaciones;
GO
CREATE TABLE bronze.oltp_ubicaciones (
    ubicacion_id            INT,
    pais                    NVARCHAR(80),
    region                  NVARCHAR(80),
    estado                  NVARCHAR(100),
    ciudad                  NVARCHAR(120),
    codigo_postal           NVARCHAR(40)
);
GO

IF OBJECT_ID(N'bronze.oltp_productos', N'U') IS NOT NULL
    DROP TABLE bronze.oltp_productos;
GO
CREATE TABLE bronze.oltp_productos (
    producto_id             INT,
    codigo_sku              NVARCHAR(80),
    categoria               NVARCHAR(80),
    subcategoria            NVARCHAR(80),
    nombre_producto         NVARCHAR(350),
    precio_referencia       DECIMAL(12, 2)
);
GO

IF OBJECT_ID(N'bronze.oltp_pedidos_cabecera', N'U') IS NOT NULL
    DROP TABLE bronze.oltp_pedidos_cabecera;
GO
CREATE TABLE bronze.oltp_pedidos_cabecera (
    pedido_id_interno       INT,
    numero_pedido           NVARCHAR(60),
    fecha_pedido            DATE,
    fecha_envio             DATE,
    modo_envio              NVARCHAR(80),
    cliente_id              INT,
    ubicacion_id            INT
);
GO

IF OBJECT_ID(N'bronze.oltp_pedidos_detalle', N'U') IS NOT NULL
    DROP TABLE bronze.oltp_pedidos_detalle;
GO
CREATE TABLE bronze.oltp_pedidos_detalle (
    linea_id                INT,
    numero_pedido           NVARCHAR(60),
    producto_id             INT,
    codigo_sku              NVARCHAR(80),
    cantidad                INT,
    monto_venta             DECIMAL(12, 4),
    descuento               DECIMAL(8, 4),
    utilidad                DECIMAL(12, 4)
);
GO

/* ===========================================================================
   FUENTES 2, 3 y 4: Archivos planos externos (CSV) en data/raw/
   =========================================================================== */

IF OBJECT_ID(N'bronze.csv_devoluciones_logistica', N'U') IS NOT NULL
    DROP TABLE bronze.csv_devoluciones_logistica;
GO
CREATE TABLE bronze.csv_devoluciones_logistica (
    registro_logistico_id   NVARCHAR(50),
    numero_pedido           NVARCHAR(80),
    devuelto                NVARCHAR(50),
    codigo_causal           NVARCHAR(50),
    causal_devolucion       NVARCHAR(150),
    estado_inspeccion       NVARCHAR(100),
    fecha_recepcion         NVARCHAR(50)
);
GO

IF OBJECT_ID(N'bronze.csv_metas_regionales', N'U') IS NOT NULL
    DROP TABLE bronze.csv_metas_regionales;
GO
CREATE TABLE bronze.csv_metas_regionales (
    meta_id                 NVARCHAR(50),
    anio_mes                NVARCHAR(50),
    region                  NVARCHAR(80),
    codigo_gerente          NVARCHAR(50),
    gerencia_regional       NVARCHAR(120),
    meta_ventas             NVARCHAR(60),
    meta_margen_pct         NVARCHAR(60)
);
GO

IF OBJECT_ID(N'bronze.csv_calendario_feriados', N'U') IS NOT NULL
    DROP TABLE bronze.csv_calendario_feriados;
GO
CREATE TABLE bronze.csv_calendario_feriados (
    feriado_id              NVARCHAR(50),
    fecha                   NVARCHAR(50),
    nombre_evento           NVARCHAR(120),
    tipo_evento             NVARCHAR(80),
    lower_window            NVARCHAR(50),
    upper_window            NVARCHAR(50)
);
GO

PRINT '>> las 8 tablas de la Capa Bronce fueron creadas correctamente.';
GO
