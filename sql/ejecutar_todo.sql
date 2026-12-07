-- CONECTAR / EJECUTAR POR TERMINAL SQLCMD EN TU INSTANCIA SQL (reconstruye OLTP_LaMasiaFC y DW_LaMasiaFC)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Integrantes:
  - Banegas Bruno Diego Fernando  (Reg. 221043772)
  - Hernandez Lijeron Roly        (Reg. 218150326)
  - Silvestre Huanca Grover       (Reg. 219051216)
Docente: Ing. Oscar Abuawad
===============================================================================
Script Maestro ( modo SQLCMD ): sql/ejecutar_todo.sql
Propósito (Requisito R9):
    Reconstruye en una instancia limpia la base operacional OLTP_LaMasiaFC y
    el Data Warehouse completo DW_LaMasiaFC (ctrl, bronze, silver, gold),
    ejecutando DOS CARGAS COMPLETAS SEGUIDAS (Bronce -> Plata -> Oro) para
    demostrar re-ejecutabilidad (idempotencia) y cuadre de cifras de control.

Ejecución portable recomendada desde la raíz del repositorio:
  1) Automática (detecta carpeta e instancia local):
       .\sql\reconstruir_todo.ps1
  2) Directa con sqlcmd pasando la ruta de data\raw\ en la variable de entorno:
       $env:DW_RUTA_RAW = "$PWD\data\raw\"
       sqlcmd -f 65001 -S "localhost" -E -C -b -i "sql/ejecutar_todo.sql"
===============================================================================
*/

:r sql/00_base_y_esquemas/01_crear_oltp.sql
USE OLTP_LaMasiaFC;
GO
EXEC dbo.cargar_semilla_oltp @ruta_raw = N'$(DW_RUTA_RAW)';
GO

:r sql/00_base_y_esquemas/02_crear_dw_y_control.sql
:r sql/01_bronze/01_ddl_bronze.sql
:r sql/01_bronze/02_proc_load_bronze.sql
:r sql/02_silver/01_ddl_silver.sql
:r sql/02_silver/02_proc_load_silver.sql
:r sql/03_gold/01_ddl_gold.sql
:r sql/03_gold/02_proc_load_gold.sql
:r sql/03_gold/03_vistas_mineria_gold.sql

USE DW_LaMasiaFC;
GO

/* Registra la ruta raw del clon local para ejecuciones individuales posteriores */
MERGE ctrl.etl_config AS tgt
USING (SELECT N'RUTA_RAW' AS clave, N'$(DW_RUTA_RAW)' AS valor) AS src
    ON tgt.clave = src.clave
WHEN MATCHED THEN
    UPDATE SET valor = src.valor, fecha_actualizacion = SYSDATETIME()
WHEN NOT MATCHED THEN
    INSERT (clave, valor) VALUES (src.clave, src.valor);
GO

PRINT '';
PRINT '****************************************************************';
PRINT '  CORRIDA COMPLETA #1: BRONCE -> PLATA -> ORO';
PRINT '****************************************************************';
EXEC bronze.load_bronze;
EXEC silver.load_silver;
EXEC gold.load_gold;
GO

PRINT '';
PRINT '****************************************************************';
PRINT '  CORRIDA COMPLETA #2 (PRUEBA DE IDEMPOTENCIA): BRONCE -> PLATA -> ORO';
PRINT '****************************************************************';
EXEC bronze.load_bronze;
EXEC silver.load_silver;
EXEC gold.load_gold;
GO

/* Resumen consolidado de las dos corridas completas en ctrl.etl_corrida */
SELECT
    corrida_id,
    capa,
    procedimiento,
    duracion_ms,
    estado,
    filas_leidas,
    filas_cargadas,
    filas_rechazadas
FROM ctrl.etl_corrida
ORDER BY corrida_id;
GO
