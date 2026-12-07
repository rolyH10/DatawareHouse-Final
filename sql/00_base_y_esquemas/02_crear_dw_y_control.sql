-- CONECTAR A LA BASE: DW_LaMasiaFC (Perfil VS Code: PF - DW_LaMasiaFC | Usa master al recrearla)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Archivo: sql/00_base_y_esquemas/02_crear_dw_y_control.sql
===============================================================================
Propósito (Requisito R2):
    1) Crea desde cero la base de datos multidimensional 'DW_LaMasiaFC'.
    2) Crea los cuatro esquemas de arquitectura:
         - ctrl   : gobierno, bitácora ETL, cifras de control y rechazos.
         - bronze : ingesta cruda de las fuentes sin transformaciones.
         - silver : datos limpios, tipados, estandarizados y sin duplicados.
         - gold   : modelo estrella, vistas analíticas/ML y resultados de minería.
    3) Crea las tablas de auditoría en 'ctrl':
         - ctrl.etl_corrida      : cabecera por ejecución de procedimiento de carga.
         - ctrl.etl_paso_control : cifras de control por tabla (filas y sumas).
         - ctrl.silver_rechazos  : registro detallado de filas inválidas o duplicadas.
===============================================================================
*/

USE master;
GO

IF EXISTS (SELECT 1 FROM sys.databases WHERE name = N'DW_LaMasiaFC')
BEGIN
    ALTER DATABASE DW_LaMasiaFC SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE DW_LaMasiaFC;
END;
GO

CREATE DATABASE DW_LaMasiaFC;
GO

USE DW_LaMasiaFC;
GO

/* Creación de los 4 esquemas obligatorios */
CREATE SCHEMA ctrl;
GO
CREATE SCHEMA bronze;
GO
CREATE SCHEMA silver;
GO
CREATE SCHEMA gold;
GO

/* ---------------------------------------------------------------------------
   1. Cabecera de ejecuciones ETL (ctrl.etl_corrida)
   --------------------------------------------------------------------------- */
CREATE TABLE ctrl.etl_corrida (
    corrida_id          INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    capa                NVARCHAR(20)        NOT NULL,
    procedimiento       NVARCHAR(120)       NOT NULL,
    fecha_inicio        DATETIME2(3)        NOT NULL DEFAULT SYSDATETIME(),
    fecha_fin           DATETIME2(3)        NULL,
    duracion_ms         INT                 NULL,
    estado              NVARCHAR(20)        NOT NULL,
    filas_leidas        BIGINT              NOT NULL DEFAULT 0,
    filas_cargadas      BIGINT              NOT NULL DEFAULT 0,
    filas_rechazadas    BIGINT              NOT NULL DEFAULT 0,
    mensaje             NVARCHAR(1000)      NULL,
    usuario_ejecucion   NVARCHAR(128)       NOT NULL DEFAULT SUSER_SNAME()
);
GO

/* ---------------------------------------------------------------------------
   2. Detalle de cifras de control por tabla/paso (ctrl.etl_paso_control)
      Permite cuadrar filas y montos entre Origen -> Bronce -> Plata -> Oro.
   --------------------------------------------------------------------------- */
CREATE TABLE ctrl.etl_paso_control (
    paso_id                 INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    corrida_id              INT                 NOT NULL REFERENCES ctrl.etl_corrida(corrida_id),
    capa                    NVARCHAR(20)        NOT NULL,
    fuente_origen           NVARCHAR(200)       NOT NULL,
    tabla_destino           NVARCHAR(200)       NOT NULL,
    filas_leidas            BIGINT              NOT NULL,
    filas_duplicadas        BIGINT              NOT NULL DEFAULT 0,
    filas_rechazadas        BIGINT              NOT NULL DEFAULT 0,
    filas_cargadas          BIGINT              NOT NULL,
    suma_control_origen     DECIMAL(18, 4)      NULL,
    suma_control_destino    DECIMAL(18, 4)      NULL,
    diferencia_control      AS (ISNULL(suma_control_origen, 0) - ISNULL(suma_control_destino, 0)),
    duracion_ms             INT                 NOT NULL DEFAULT 0,
    estado                  NVARCHAR(20)        NOT NULL,
    fecha_registro          DATETIME2(3)        NOT NULL DEFAULT SYSDATETIME()
);
GO

/* ---------------------------------------------------------------------------
   3. Registro de rechazos y exclusiones de calidad (ctrl.silver_rechazos)
      Guarda cada fila inválida o duplicada detectada al pasar de Bronce a Plata.
   --------------------------------------------------------------------------- */
CREATE TABLE ctrl.silver_rechazos (
    rechazo_id              INT IDENTITY(1,1)   NOT NULL PRIMARY KEY,
    corrida_id              INT                 NOT NULL REFERENCES ctrl.etl_corrida(corrida_id),
    tabla_bronce            NVARCHAR(120)       NOT NULL,
    clave_origen            NVARCHAR(120)       NULL,
    codigo_regla            NVARCHAR(60)        NOT NULL,
    descripcion_regla       NVARCHAR(300)       NOT NULL,
    valores_originales      NVARCHAR(1000)      NULL,
    accion_tomada           NVARCHAR(100)       NOT NULL,
    fecha_rechazo           DATETIME2(3)        NOT NULL DEFAULT SYSDATETIME()
);
GO

/* ---------------------------------------------------------------------------
   4. Parámetros de entorno por instancia (ctrl.etl_config)
      Permite recordar RUTA_RAW sin quemar rutas personales en el código.
   --------------------------------------------------------------------------- */
CREATE TABLE ctrl.etl_config (
    clave                   NVARCHAR(80)        NOT NULL PRIMARY KEY,
    valor                   NVARCHAR(500)       NOT NULL,
    fecha_actualizacion     DATETIME2(3)        NOT NULL DEFAULT SYSDATETIME()
);
GO

PRINT '====================================================';
PRINT 'Base DW_LaMasiaFC y esquemas (ctrl, bronze, silver, gold) creados.';
PRINT '====================================================';
GO
