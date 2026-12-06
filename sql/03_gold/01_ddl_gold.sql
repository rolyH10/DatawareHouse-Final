-- CONECTAR A LA BASE: DW_LaMasiaFC (Perfil VS Code: PF - DW_LaMasiaFC)
/*
===============================================================================
INF432 · PROYECTO FINAL · SISTEMA DE SOPORTE A LA DECISIÓN
Grupo: LaMasiaFC
Archivo: sql/03_gold/01_ddl_gold.sql
===============================================================================
Propósito (Requisitos R4 y R6):
    Implementa el modelo físico multidimensional en estrella de la Capa Oro:
      - 6 Dimensiones con claves sustitutas y miembro desconocido (-1):
          1. gold.dim_fecha               (Generada: 2015-2020 + feriados)
          2. gold.dim_cliente             (SCD Tipo 2: vigencia e historial)
          3. gold.dim_producto            (SCD Tipo 1)
          4. gold.dim_geografia           (Conformada: OLTP + CSV Metas)
          5. gold.dim_modo_envio          (SCD Tipo 1 + SLA logístico)
          6. gold.dim_causal_devolucion   (SCD Tipo 1)
      - 3 Tablas de Hechos con grano declarado, claves foráneas e índices:
          1. gold.fact_ventas             (Grano: línea de pedido válida)
          2. gold.fact_devoluciones       (Grano: pedido devuelto consolidado)
          3. gold.fact_metas_regionales   (Grano: mes × región comercial)
      - 4 Tablas receptoras de resultados de Minería de Datos (Python -> Oro):
          1. gold.ml_pronostico_ventas
          2. gold.ml_metricas_modelos
          3. gold.ml_segmentos_clientes
          4. gold.ml_clasificacion_operaciones
===============================================================================
*/

USE DW_LaMasiaFC;
GO

/* Eliminación segura de tablas en orden inverso de claves foráneas
   (No se eliminan las vistas gold.vw_ml_* para no invalidar consultas al recrear tablas) */

IF OBJECT_ID(N'gold.ml_clasificacion_operaciones', N'U') IS NOT NULL DROP TABLE gold.ml_clasificacion_operaciones;
IF OBJECT_ID(N'gold.ml_segmentos_clientes', N'U') IS NOT NULL DROP TABLE gold.ml_segmentos_clientes;
IF OBJECT_ID(N'gold.ml_pronostico_ventas', N'U') IS NOT NULL DROP TABLE gold.ml_pronostico_ventas;
IF OBJECT_ID(N'gold.ml_metricas_modelos', N'U') IS NOT NULL DROP TABLE gold.ml_metricas_modelos;

IF OBJECT_ID(N'gold.fact_metas_regionales', N'U') IS NOT NULL DROP TABLE gold.fact_metas_regionales;
IF OBJECT_ID(N'gold.fact_devoluciones', N'U') IS NOT NULL DROP TABLE gold.fact_devoluciones;
IF OBJECT_ID(N'gold.fact_ventas', N'U') IS NOT NULL DROP TABLE gold.fact_ventas;

IF OBJECT_ID(N'gold.dim_causal_devolucion', N'U') IS NOT NULL DROP TABLE gold.dim_causal_devolucion;
IF OBJECT_ID(N'gold.dim_modo_envio', N'U') IS NOT NULL DROP TABLE gold.dim_modo_envio;
IF OBJECT_ID(N'gold.dim_geografia', N'U') IS NOT NULL DROP TABLE gold.dim_geografia;
IF OBJECT_ID(N'gold.dim_producto', N'U') IS NOT NULL DROP TABLE gold.dim_producto;
IF OBJECT_ID(N'gold.dim_cliente', N'U') IS NOT NULL DROP TABLE gold.dim_cliente;
IF OBJECT_ID(N'gold.dim_fecha', N'U') IS NOT NULL DROP TABLE gold.dim_fecha;
GO

/* ===========================================================================
   1. DIMENSIONES DEL MODELO ESTRELLA (con Miembro Desconocido = -1)
   =========================================================================== */

/* 1.1 Dimensión de Fechas Generada */
CREATE TABLE gold.dim_fecha (
    date_key                INT             NOT NULL CONSTRAINT PK_dim_fecha PRIMARY KEY,
    fecha                   DATE            NOT NULL CONSTRAINT UQ_dim_fecha_fecha UNIQUE,
    anio                    SMALLINT        NOT NULL,
    semestre                TINYINT         NOT NULL,
    trimestre               TINYINT         NOT NULL,
    nombre_trimestre        NVARCHAR(10)    NOT NULL,
    mes                     TINYINT         NOT NULL,
    nombre_mes              NVARCHAR(20)    NOT NULL,
    anio_mes                CHAR(7)         NOT NULL,
    semana_anio             TINYINT         NOT NULL,
    dia_mes                 TINYINT         NOT NULL,
    dia_semana              TINYINT         NOT NULL,
    nombre_dia              NVARCHAR(20)    NOT NULL,
    es_fin_de_semana        BIT             NOT NULL,
    es_inicio_mes           BIT             NOT NULL,
    es_feriado_comercial    BIT             NOT NULL DEFAULT 0,
    nombre_evento           NVARCHAR(100)   NOT NULL DEFAULT N'Sin evento',
    tipo_evento             NVARCHAR(60)    NOT NULL DEFAULT N'Día regular'
);
GO

INSERT INTO gold.dim_fecha (
    date_key, fecha, anio, semestre, trimestre, nombre_trimestre, mes, nombre_mes,
    anio_mes, semana_anio, dia_mes, dia_semana, nombre_dia, es_fin_de_semana,
    es_inicio_mes, es_feriado_comercial, nombre_evento, tipo_evento
)
VALUES (
    -1, '1900-01-01', 1900, 1, 1, N'N/A', 1, N'Desconocido',
    '1900-01', 1, 1, 1, N'Desconocido', 0,
    0, 0, N'Desconocido', N'Desconocido'
);
GO

/* 1.2 Dimensión Cliente (SCD Tipo 2 con control de vigencia por hash) */
CREATE TABLE gold.dim_cliente (
    customer_key            INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_dim_cliente PRIMARY KEY,
    cliente_id_natural      INT             NOT NULL,
    codigo_cliente          NVARCHAR(30)    NOT NULL,
    segmento                NVARCHAR(40)    NOT NULL,
    fecha_alta              DATE            NOT NULL,
    estado_registro         NVARCHAR(20)    NOT NULL,
    vigente_desde           DATE            NOT NULL,
    vigente_hasta           DATE            NOT NULL,
    es_vigente              BIT             NOT NULL,
    hash_scd2               VARBINARY(32)   NOT NULL,
    dwh_fecha_actualizacion DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

SET IDENTITY_INSERT gold.dim_cliente ON;
INSERT INTO gold.dim_cliente (
    customer_key, cliente_id_natural, codigo_cliente, segmento, fecha_alta,
    estado_registro, vigente_desde, vigente_hasta, es_vigente, hash_scd2
)
VALUES (
    -1, -1, N'DESCONOCIDO', N'Desconocido', '1900-01-01',
    N'N/A', '1900-01-01', '9999-12-31', 1, HASHBYTES('SHA2_256', N'DESCONOCIDO')
);
SET IDENTITY_INSERT gold.dim_cliente OFF;
GO

/* 1.3 Dimensión Producto (SCD Tipo 1) */
CREATE TABLE gold.dim_producto (
    product_key             INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_dim_producto PRIMARY KEY,
    producto_id_natural     INT             NOT NULL CONSTRAINT UQ_dim_producto_nat UNIQUE,
    codigo_sku              NVARCHAR(60)    NOT NULL,
    codigo_sku_origen       NVARCHAR(50)    NOT NULL,
    nombre_producto         NVARCHAR(300)   NOT NULL,
    subcategoria            NVARCHAR(60)    NOT NULL,
    categoria               NVARCHAR(60)    NOT NULL,
    precio_referencia       DECIMAL(12, 2)  NOT NULL,
    dwh_fecha_actualizacion DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

SET IDENTITY_INSERT gold.dim_producto ON;
INSERT INTO gold.dim_producto (
    product_key, producto_id_natural, codigo_sku, codigo_sku_origen,
    nombre_producto, subcategoria, categoria, precio_referencia
)
VALUES (-1, -1, N'DESCONOCIDO', N'DESCONOCIDO', N'Producto Desconocido', N'Desconocido', N'Desconocido', 0.00);
SET IDENTITY_INSERT gold.dim_producto OFF;
GO

/* 1.4 Dimensión Geografía (Dimensión Conformada: OLTP Ubicaciones + CSV Gerencias Regionales) */
CREATE TABLE gold.dim_geografia (
    geography_key           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_dim_geografia PRIMARY KEY,
    ubicacion_id_natural    INT             NOT NULL CONSTRAINT UQ_dim_geografia_nat UNIQUE,
    pais                    NVARCHAR(50)    NOT NULL,
    region                  NVARCHAR(30)    NOT NULL,
    codigo_gerente          NVARCHAR(30)    NOT NULL,
    gerencia_regional       NVARCHAR(100)   NOT NULL,
    estado                  NVARCHAR(80)    NOT NULL,
    ciudad                  NVARCHAR(100)   NOT NULL,
    codigo_postal           NVARCHAR(10)    NOT NULL,
    dwh_fecha_actualizacion DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

SET IDENTITY_INSERT gold.dim_geografia ON;
INSERT INTO gold.dim_geografia (
    geography_key, ubicacion_id_natural, pais, region, codigo_gerente,
    gerencia_regional, estado, ciudad, codigo_postal
)
VALUES (-1, -1, N'Desconocido', N'Desconocido', N'MGR-UNK', N'Sin Gerencia Asignada', N'Desconocido', N'Desconocido', N'00000');
SET IDENTITY_INSERT gold.dim_geografia OFF;
GO

/* 1.5 Dimensión Modo de Envío (SCD Tipo 1 con parámetros SLA de despacho) */
CREATE TABLE gold.dim_modo_envio (
    ship_mode_key           INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_dim_modo_envio PRIMARY KEY,
    modo_envio              NVARCHAR(40)    NOT NULL CONSTRAINT UQ_dim_modo_envio UNIQUE,
    dias_sla_objetivo       INT             NOT NULL,
    nivel_prioridad         NVARCHAR(30)    NOT NULL,
    dwh_fecha_actualizacion DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

SET IDENTITY_INSERT gold.dim_modo_envio ON;
INSERT INTO gold.dim_modo_envio (ship_mode_key, modo_envio, dias_sla_objetivo, nivel_prioridad)
VALUES (-1, N'Desconocido', 0, N'No Especificada');
SET IDENTITY_INSERT gold.dim_modo_envio OFF;
GO

/* 1.6 Dimensión Causal de Devolución (SCD Tipo 1) */
CREATE TABLE gold.dim_causal_devolucion (
    return_reason_key       INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_dim_causal_dev PRIMARY KEY,
    codigo_causal           NVARCHAR(30)    NOT NULL CONSTRAINT UQ_dim_causal_cod UNIQUE,
    causal_devolucion       NVARCHAR(120)   NOT NULL,
    estado_inspeccion       NVARCHAR(80)    NOT NULL,
    dwh_fecha_actualizacion DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

SET IDENTITY_INSERT gold.dim_causal_devolucion ON;
INSERT INTO gold.dim_causal_devolucion (return_reason_key, codigo_causal, causal_devolucion, estado_inspeccion)
VALUES (-1, N'SIN-DEV', N'Sin devolución registrada', N'No aplica');
SET IDENTITY_INSERT gold.dim_causal_devolucion OFF;
GO

/* ===========================================================================
   2. TABLAS DE HECHOS (con Grano Declarado y Claves Foráneas)
   =========================================================================== */

/* 2.1 Hecho Principal: Ventas Comerciales
       GRANO DECLARADO: Una fila por cada línea de producto vendida en un pedido válido (linea_id). */
CREATE TABLE gold.fact_ventas (
    venta_key                   BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_fact_ventas PRIMARY KEY,
    linea_id                    INT             NOT NULL CONSTRAINT UQ_fact_ventas_linea UNIQUE,
    numero_pedido               NVARCHAR(40)    NOT NULL,
    order_date_key              INT             NOT NULL CONSTRAINT FK_fv_order_date REFERENCES gold.dim_fecha(date_key),
    ship_date_key               INT             NOT NULL CONSTRAINT FK_fv_ship_date REFERENCES gold.dim_fecha(date_key),
    customer_key                INT             NOT NULL CONSTRAINT FK_fv_customer REFERENCES gold.dim_cliente(customer_key),
    product_key                 INT             NOT NULL CONSTRAINT FK_fv_product REFERENCES gold.dim_producto(product_key),
    geography_key               INT             NOT NULL CONSTRAINT FK_fv_geography REFERENCES gold.dim_geografia(geography_key),
    ship_mode_key               INT             NOT NULL CONSTRAINT FK_fv_ship_mode REFERENCES gold.dim_modo_envio(ship_mode_key),
    return_reason_key           INT             NOT NULL CONSTRAINT FK_fv_return_reason REFERENCES gold.dim_causal_devolucion(return_reason_key),
    cantidad                    INT             NOT NULL,
    precio_unitario_neto        DECIMAL(12, 4)  NOT NULL,
    precio_unitario_lista_est   DECIMAL(12, 4)  NOT NULL,
    porcentaje_descuento        DECIMAL(8, 4)   NOT NULL,
    monto_descuento_est         DECIMAL(12, 4)  NOT NULL,
    monto_venta                 DECIMAL(12, 4)  NOT NULL,
    costo_total_est             DECIMAL(12, 4)  NOT NULL,
    utilidad                    DECIMAL(12, 4)  NOT NULL,
    margen_porcentual           DECIMAL(8, 4)   NOT NULL,
    dias_despacho               INT             NOT NULL,
    entrega_tardia_sla          BIT             NOT NULL,
    fue_devuelto                BIT             NOT NULL,
    es_operacion_deficitaria    BIT             NOT NULL,
    dwh_fecha_carga             DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

/* 2.2 Hecho Logística Inversa: Devoluciones Consolidadas por Pedido
       GRANO DECLARADO: Una fila por cada pedido devuelto registrado en inspección logística. */
CREATE TABLE gold.fact_devoluciones (
    devolucion_key              INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_fact_devoluciones PRIMARY KEY,
    numero_pedido               NVARCHAR(40)    NOT NULL CONSTRAINT UQ_fact_dev_pedido UNIQUE,
    return_date_key             INT             NOT NULL CONSTRAINT FK_fd_return_date REFERENCES gold.dim_fecha(date_key),
    order_date_key              INT             NOT NULL CONSTRAINT FK_fd_order_date REFERENCES gold.dim_fecha(date_key),
    customer_key                INT             NOT NULL CONSTRAINT FK_fd_customer REFERENCES gold.dim_cliente(customer_key),
    geography_key               INT             NOT NULL CONSTRAINT FK_fd_geography REFERENCES gold.dim_geografia(geography_key),
    ship_mode_key               INT             NOT NULL CONSTRAINT FK_fd_ship_mode REFERENCES gold.dim_modo_envio(ship_mode_key),
    return_reason_key           INT             NOT NULL CONSTRAINT FK_fd_return_reason REFERENCES gold.dim_causal_devolucion(return_reason_key),
    lineas_devueltas            INT             NOT NULL,
    unidades_devueltas          INT             NOT NULL,
    monto_venta_devuelto        DECIMAL(12, 4)  NOT NULL,
    utilidad_revertida          DECIMAL(12, 4)  NOT NULL,
    dias_ciclo_devolucion       INT             NOT NULL,
    dwh_fecha_carga             DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

/* 2.3 Hecho Presupuestario: Metas Comerciales Mensuales por Región
       GRANO DECLARADO: Una fila por mes calendario y región comercial (month_date_key, region). */
CREATE TABLE gold.fact_metas_regionales (
    meta_key                    INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_fact_metas PRIMARY KEY,
    month_date_key              INT             NOT NULL CONSTRAINT FK_fm_month_date REFERENCES gold.dim_fecha(date_key),
    geography_rep_key           INT             NOT NULL CONSTRAINT FK_fm_geography REFERENCES gold.dim_geografia(geography_key),
    anio_mes                    CHAR(7)         NOT NULL,
    region                      NVARCHAR(30)    NOT NULL,
    codigo_gerente              NVARCHAR(30)    NOT NULL,
    meta_ventas                 DECIMAL(12, 2)  NOT NULL,
    meta_margen_pct             DECIMAL(8, 4)   NOT NULL,
    ventas_reales_mes           DECIMAL(12, 4)  NOT NULL,
    utilidad_real_mes           DECIMAL(12, 4)  NOT NULL,
    variacion_vs_meta           DECIMAL(12, 4)  NOT NULL,
    cumplimiento_pct            DECIMAL(8, 4)   NOT NULL,
    dwh_fecha_carga             DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT UQ_fact_metas_mes_reg UNIQUE (month_date_key, region)
);
GO

/* ===========================================================================
   3. TABLAS DE RESULTADOS DE MINERÍA DE DATOS EN CAPA ORO (Requisito R6)
   =========================================================================== */

/* 3.1 Pronósticos mensuales comparados: Prophet vs. ARIMA vs. OLS */
CREATE TABLE gold.ml_pronostico_ventas (
    pronostico_id               INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ml_pronostico PRIMARY KEY,
    date_key                    INT             NOT NULL CONSTRAINT FK_mlp_date REFERENCES gold.dim_fecha(date_key),
    fecha_mes                   DATE            NOT NULL,
    modelo                      NVARCHAR(50)    NOT NULL,
    tipo_periodo                NVARCHAR(25)    NOT NULL,   -- 'Entrenamiento', 'Prueba', 'Futuro'
    venta_real                  DECIMAL(14, 4)  NULL,
    venta_pronosticada          DECIMAL(14, 4)  NOT NULL,
    limite_inferior_95          DECIMAL(14, 4)  NULL,
    limite_superior_95          DECIMAL(14, 4)  NULL,
    error_absoluto              DECIMAL(14, 4)  NULL,
    ape_pct                     DECIMAL(10, 4)  NULL,
    es_modelo_ganador           BIT             NOT NULL DEFAULT 0,
    fecha_entrenamiento         DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

/* 3.2 Resumen de métricas de evaluación de los 4 algoritmos */
CREATE TABLE gold.ml_metricas_modelos (
    metrica_id                  INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_ml_metricas PRIMARY KEY,
    decision_id                 CHAR(2)         NOT NULL,   -- 'D1', 'D2', 'D3'
    algoritmo                   NVARCHAR(60)    NOT NULL,
    especificacion_modelo       NVARCHAR(200)   NOT NULL,
    metrica_principal_nombre    NVARCHAR(50)    NOT NULL,
    metrica_principal_valor     DECIMAL(14, 4)  NOT NULL,
    metrica_secundaria_nombre   NVARCHAR(50)    NULL,
    metrica_secundaria_valor    DECIMAL(14, 4)  NULL,
    metrica_terciaria_nombre    NVARCHAR(50)    NULL,
    metrica_terciaria_valor     DECIMAL(14, 4)  NULL,
    seleccionado_produccion     BIT             NOT NULL DEFAULT 0,
    observaciones               NVARCHAR(400)   NULL,
    fecha_evaluacion            DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

/* 3.3 Segmentación RFM de clientes con k-means */
CREATE TABLE gold.ml_segmentos_clientes (
    customer_key                INT             NOT NULL CONSTRAINT PK_ml_segmentos PRIMARY KEY
                                                CONSTRAINT FK_mls_customer REFERENCES gold.dim_cliente(customer_key),
    codigo_cliente              NVARCHAR(30)    NOT NULL,
    recencia_dias               INT             NOT NULL,
    frecuencia_pedidos          INT             NOT NULL,
    monto_total_ventas          DECIMAL(14, 4)  NOT NULL,
    utilidad_total              DECIMAL(14, 4)  NOT NULL,
    descuento_promedio          DECIMAL(8, 4)   NOT NULL,
    z_recencia                  DECIMAL(10, 4)  NOT NULL,
    z_frecuencia                DECIMAL(10, 4)  NOT NULL,
    z_monto                     DECIMAL(10, 4)  NOT NULL,
    z_utilidad                  DECIMAL(10, 4)  NOT NULL,
    cluster_id                  INT             NOT NULL,
    nombre_segmento             NVARCHAR(60)    NOT NULL,
    accion_recomendada          NVARCHAR(250)   NOT NULL,
    silueta_global              DECIMAL(8, 4)   NOT NULL,
    fecha_segmentacion          DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

/* 3.4 Clasificación de riesgo operativo de ventas con Árbol de Decisión */
CREATE TABLE gold.ml_clasificacion_operaciones (
    linea_id                    INT             NOT NULL CONSTRAINT PK_ml_clasificacion PRIMARY KEY,
    numero_pedido               NVARCHAR(40)    NOT NULL,
    order_date_key              INT             NOT NULL CONSTRAINT FK_mlc_date REFERENCES gold.dim_fecha(date_key),
    customer_key                INT             NOT NULL CONSTRAINT FK_mlc_customer REFERENCES gold.dim_cliente(customer_key),
    product_key                 INT             NOT NULL CONSTRAINT FK_mlc_product REFERENCES gold.dim_producto(product_key),
    geography_key               INT             NOT NULL CONSTRAINT FK_mlc_geography REFERENCES gold.dim_geografia(geography_key),
    particion_datos             NVARCHAR(20)    NOT NULL,   -- 'Entrenamiento' (70%) / 'Prueba' (30%)
    clase_real_riesgo           TINYINT         NOT NULL,   -- 1 = Pérdida o Devolución, 0 = Rentable y sin devolución
    clase_predicha_riesgo       TINYINT         NOT NULL,
    probabilidad_riesgo         DECIMAL(8, 4)   NOT NULL,
    nivel_alerta                NVARCHAR(30)    NOT NULL,
    politica_recomendada        NVARCHAR(200)   NOT NULL,
    fecha_clasificacion         DATETIME2(3)    NOT NULL DEFAULT SYSDATETIME()
);
GO

/* ===========================================================================
   4. ÍNDICES DE DISEÑO FÍSICO PARA CONSULTAS OLAP Y POWER BI (Sección 4.5)
   =========================================================================== */
CREATE NONCLUSTERED INDEX IX_dim_cliente_natural_vigente
    ON gold.dim_cliente (cliente_id_natural, es_vigente) INCLUDE (customer_key, codigo_cliente, segmento);

CREATE NONCLUSTERED INDEX IX_fact_ventas_order_date
    ON gold.fact_ventas (order_date_key) INCLUDE (monto_venta, utilidad, cantidad, customer_key, product_key);

CREATE NONCLUSTERED INDEX IX_fact_ventas_customer
    ON gold.fact_ventas (customer_key) INCLUDE (order_date_key, monto_venta, utilidad, numero_pedido);

CREATE NONCLUSTERED INDEX IX_fact_ventas_product
    ON gold.fact_ventas (product_key) INCLUDE (order_date_key, monto_venta, utilidad, cantidad);

CREATE NONCLUSTERED INDEX IX_fact_ventas_geography
    ON gold.fact_ventas (geography_key) INCLUDE (order_date_key, monto_venta, utilidad);

CREATE NONCLUSTERED INDEX IX_ml_pronostico_modelo_fecha
    ON gold.ml_pronostico_ventas (modelo, fecha_mes) INCLUDE (venta_real, venta_pronosticada, limite_inferior_95, limite_superior_95);
GO

PRINT '>> Modelo estrella de la Capa Oro (6 dims, 3 hechos, 4 tablas ML e índices) creado.';
GO
