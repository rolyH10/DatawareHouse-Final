-- CONECTAR A LA BASE: DW_LaMasiaFC (Perfil VS Code: PF - DW_LaMasiaFC)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Archivo: sql/02_silver/03_verificacion_silver.sql
===============================================================================
Propósito:
    Verifica cifras de control Bronce -> Plata, resumen de rechazos por regla
    y cumplimiento de todas las reglas de calidad en Plata (0 violaciones).
===============================================================================
*/

USE DW_LaMasiaFC;
GO

DECLARE @ultima_corrida_silver INT = (SELECT MAX(corrida_id) FROM ctrl.etl_corrida WHERE capa = N'SILVER');

/* 1. Ecuación de cuadre por tabla: Leídas = Duplicadas + Rechazadas + Cargadas */
SELECT
    fuente_origen,
    tabla_destino,
    filas_leidas,
    filas_duplicadas,
    filas_rechazadas,
    filas_cargadas,
    (filas_leidas - filas_duplicadas - filas_rechazadas - filas_cargadas) AS descuadre_filas,
    suma_control_origen,
    suma_control_destino,
    diferencia_control
FROM ctrl.etl_paso_control
WHERE corrida_id = @ultima_corrida_silver
ORDER BY paso_id;

/* 2. Desglose de rechazos por regla en la última corrida */
SELECT
    tabla_bronce,
    codigo_regla,
    descripcion_regla,
    accion_tomada,
    COUNT(*) AS filas_afectadas
FROM ctrl.silver_rechazos
WHERE corrida_id = @ultima_corrida_silver
GROUP BY tabla_bronce, codigo_regla, descripcion_regla, accion_tomada
ORDER BY tabla_bronce, codigo_regla;

/* 3. Pruebas de calidad sobre Plata (todas deben devolver 0 errores) */
SELECT N'1. Clientes con espacios o segmento no estándar' AS prueba,
       COUNT(*) AS violaciones
FROM silver.oltp_clientes
WHERE segmento NOT IN (N'Consumer', N'Corporate', N'Home Office') OR codigo_cliente <> TRIM(codigo_cliente)
UNION ALL
SELECT N'2. Ubicaciones con código postal vacío o != 5 dígitos',
       COUNT(*)
FROM silver.oltp_ubicaciones
WHERE LEN(codigo_postal) <> 5 OR pais <> N'United States'
UNION ALL
SELECT N'3. Productos con SKU único repetido',
       COUNT(*)
FROM (SELECT codigo_sku_unico FROM silver.oltp_productos GROUP BY codigo_sku_unico HAVING COUNT(*) > 1) x
UNION ALL
SELECT N'4. Cabeceras con fecha_envio < fecha_pedido',
       COUNT(*)
FROM silver.oltp_pedidos_cabecera
WHERE fecha_envio < fecha_pedido
UNION ALL
SELECT N'5. Líneas de venta con cantidad<=0, monto<=0 o descuento fuera de [0,1]',
       COUNT(*)
FROM silver.oltp_pedidos_detalle
WHERE cantidad <= 0 OR monto_venta <= 0 OR descuento < 0 OR descuento > 1;
GO
