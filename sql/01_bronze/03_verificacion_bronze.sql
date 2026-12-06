-- CONECTAR A LA BASE: DW_LaMasiaFC (Perfil VS Code: PF - DW_LaMasiaFC)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Archivo: sql/01_bronze/03_verificacion_bronze.sql
===============================================================================
Propósito:
    Verifica la completitud, idempotencia y cifras de control de la Capa Bronce
    tras ejecutar dos cargas consecutivas de bronze.load_bronze.
===============================================================================
*/

USE DW_LaMasiaFC;
GO

/* 1. Historial de corridas registradas en ctrl.etl_corrida */
SELECT
    corrida_id,
    capa,
    procedimiento,
    duracion_ms,
    estado,
    filas_leidas,
    filas_cargadas,
    filas_rechazadas,
    mensaje
FROM ctrl.etl_corrida
WHERE capa = N'BRONZE'
ORDER BY corrida_id;
GO

/* 2. Cifras de control de la última corrida de Bronce */
DECLARE @ultima_corrida INT = (SELECT MAX(corrida_id) FROM ctrl.etl_corrida WHERE capa = N'BRONZE');

SELECT
    paso_id,
    corrida_id,
    fuente_origen,
    tabla_destino,
    filas_leidas,
    filas_cargadas,
    suma_control_origen,
    suma_control_destino,
    diferencia_control,
    duracion_ms,
    estado
FROM ctrl.etl_paso_control
WHERE corrida_id = @ultima_corrida
ORDER BY paso_id;
GO

/* 3. Verificación de ausencia de retornos de carro (\r) residuales en CSV */
SELECT
    SUM(CASE WHEN fecha_recepcion LIKE '%' + CHAR(13) THEN 1 ELSE 0 END) AS cr_en_devoluciones,
    (SELECT SUM(CASE WHEN meta_margen_pct LIKE '%' + CHAR(13) THEN 1 ELSE 0 END) FROM bronze.csv_metas_regionales) AS cr_en_metas,
    (SELECT SUM(CASE WHEN upper_window LIKE '%' + CHAR(13) THEN 1 ELSE 0 END) FROM bronze.csv_calendario_feriados) AS cr_en_feriados
FROM bronze.csv_devoluciones_logistica;
GO
