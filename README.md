# DatawareHouse-Final (`LaMasiaFC`) — Del Dato Operacional a la Decisión

**Universidad Autónoma «Gabriel René Moreno» (UAGRM)**  
**Facultad de Ingeniería en Ciencias de la Computación y Telecomunicaciones (FICCT)**  
**Asignatura:** INF432 · Sistemas para el Soporte a la Toma de Decisiones · Gestión II/2026  
**Docente:** Ing. Oscar Abuawad  
**Grupo:** `LaMasiaFC`

---

## 1. Integrantes del Equipo

| N.º | Integrante | Registro | Rol principal en el proyecto |
| :-: | :--- | :---: | :--- |
| 1 | **Banegas Bruno Diego Fernando** | `221043772` | Arquitectura de datos, BD operacional (`OLTP_LaMasiaFC`), capas Bronce y Plata, control y rechazos ETL |
| 2 | **Hernandez Lijeron Roly** | `218150326` | Modelo estrella en Capa Oro (`DW_LaMasiaFC`), SCD1/SCD2, consultas OLAP y pronóstico temporal (Prophet y ARIMA) |
| 3 | **Silvestre Huanca Grover** | `219051216` | Minería de datos (k-means y Árbol de Decisión), modelo estrella, medidas DAX e informes en Power BI |

---

## 2. Rubro, Escenario y Problema de Decisión

* **Rubro:** Comercio minorista y distribución multicanal (*Retail & E-Commerce*).
* **Escenario organizacional:** Distribuidora multicanal con operación en cuatro regiones (`West`, `East`, `Central`, `South`), tres líneas de producto (`Technology`, `Furniture`, `Office Supplies`), tres segmentos de clientes (`Consumer`, `Corporate`, `Home Office`) y cuatro niveles de envío (`Standard Class`, `Second Class`, `First Class`, `Same Day`).
* **Problema actual:** Los pedidos se registran en una base transaccional normalizada (`OLTP_LaMasiaFC`), mientras logística externa y planificación comercial operan en archivos planos separados (`CSV`). Sin integración histórica ni analítica, las compras se presupuestan con promedios simples sin estacionalidad, las promociones se envían por igual a toda la cartera y los descuentos discrecionales de hasta 80 % generan pérdidas o devoluciones en el `25.41 %` de las operaciones (`2,539` de `9,993`).

---

## 3. Matriz de Decisiones

| ID | Decisión recurrente | Decisor | Frecuencia | KPI principal (fórmula) | Pregunta analítica | Técnica y datos de Capa Oro |
| :-: | :--- | :--- | :---: | :--- | :--- | :--- |
| **D1** | Cuánto presupuesto e inventario de reposición asignar por mes | Gerente de Operaciones y Compras | Mensual | **Precisión:** `1 - (|Ventas Reales - Pronóstico| / Ventas Reales)` | ¿Cuánto se venderá en 2019 y qué techo al 95 % cubre los picos estacionales? | **Prophet** vs. **SARIMA (`m=12`)** vs. Regresión Lineal OLS sobre `gold.vw_ml_serie_ventas_mensuales` y `gold.vw_ml_feriados_prophet` |
| **D2** | Cómo distribuir presupuesto de fidelización y reactivación CRM | Jefe Comercial y CRM | Trimestral | **ARPU:** `Ventas Netas / Clientes Activos`; Utilidad media por clúster | ¿Qué perfiles naturales de clientes existen según recencia, frecuencia, ventas y utilidad? | **k-means** (`StandardScaler` + silueta/codo) sobre `gold.vw_ml_clientes_rfm` |
| **D3** | Qué política y tope de descuento autorizar antes de despachar cada pedido | Jefe de Ventas y Control Comercial | Semanal / Por pedido | **Tasa Deficitaria:** `Ops. con (Utilidad < 0 o Devuelta) / Total Ops.` | ¿Qué combinación de descuento, subcategoría, región y envío provoca pérdida o devolución? | **Árbol de Decisión** (`GridSearchCV` Gini) sobre `gold.vw_ml_operaciones_clasificacion` |

---

## 4. Fuentes de Datos Integradas (Sin PII, Citadas en APA 7)

1. **Fuente 1 — Base de Datos Transaccional (`OLTP_LaMasiaFC` en SQL Server 3FN):** Semilla operacional en `data/raw/oltp_seed/` (`clientes.csv`, `ubicaciones.csv`, `productos.csv`, `pedidos_cabecera.csv`, `pedidos_detalle.csv`, `18,335` filas totales) sin datos personales identificables (`CLI-00001..CLI-00793`). Derivada de *Sample - Superstore Sales Dataset* (Tableau Public, dominio público).
2. **Fuente 2 — Reporte Logístico de Devoluciones ([devoluciones_logistica.csv](data/raw/devoluciones_logistica.csv)):** `805` filas separadas por `;` con pedidos devueltos, causal, estado de inspección y fecha de recepción (`504` repeticiones de pedido y `5` registros inválidos auditados).
3. **Fuente 3 — Metas Regionales ([metas_regionales.csv](data/raw/metas_regionales.csv)):** `196` filas separadas por `,` con gerencias anónimas (`MGR-WEST`..`MGR-SOUTH`), metas mensuales de ventas y margen (`2` duplicados y `2` inválidos).
4. **Fuente 4 — Calendario Comercial ([calendario_feriados_eeuu.csv](data/raw/calendario_feriados_eeuu.csv)):** `54` filas separadas por `,` (`2015–2020`) para enriquecer `gold.dim_fecha` y alimentar los regresores de feriados en Prophet.

---

## 5. Estructura del Proyecto

```text
DatawareHouse-Final/
├── README.md                                        # Descripción, arquitectura y guía portable de reconstrucción
├── .gitignore                                       # Exclusión de entornos Python, temporales y artefactos locales
├── data/
│   ├── raw/                                         # CSV heterogéneos y semilla OLTP (< 2 MB, sin PII)
│   └── processed/                                   # Reservado para salidas intermedias (no usadas en producción)
├── sql/
│   ├── 00_base_y_esquemas/
│   │   ├── 01_crear_oltp.sql                        # Crea OLTP_LaMasiaFC y SP dbo.cargar_semilla_oltp
│   │   └── 02_crear_dw_y_control.sql                # Crea DW_LaMasiaFC, esquemas ctrl/bronze/silver/gold y ctrl.etl_config
│   ├── 01_bronze/
│   │   ├── 01_ddl_bronze.sql                        # Tablas crudas en NVARCHAR/origen
│   │   ├── 02_proc_load_bronze.sql                  # SP bronze.load_bronze (OLTP + BULK INSERT CSV desde ctrl.etl_config)
│   │   └── 03_verificacion_bronze.sql               # Conteos y sumas de control Bronce
│   ├── 02_silver/
│   │   ├── 01_ddl_silver.sql                        # Tablas tipadas y limpias
│   │   ├── 02_proc_load_silver.sql                  # SP silver.load_silver (limpieza, deduplicación y ctrl.silver_rechazos)
│   │   └── 03_verificacion_silver.sql               # Auditoría de calidad y rechazos Plata
│   ├── 03_gold/
│   │   ├── 01_ddl_gold.sql                          # Estrella (6 dims, 3 hechos, 4 tablas ml_* e índices)
│   │   ├── 02_proc_load_gold.sql                    # SP gold.load_gold (MERGE SCD1, hash SHA-256 SCD2 y hechos)
│   │   ├── 03_vistas_mineria_gold.sql               # Vistas gold.vw_ml_* para Python
│   │   └── 04_verificacion_gold.sql                 # Cuadre Plata -> Oro (= 0.00) y vistas ML
│   ├── 04_consultas/
│   │   └── 01_consultas_olap_y_ventana.sql          # 6 consultas analíticas C1–C6 (ROLLUP, CUBE, LAG, DENSE_RANK, RANK)
│   ├── ejecutar_todo.sql                            # Script maestro SQLCMD (reconstruye y ejecuta 2 corridas seguidas)
│   └── reconstruir_todo.ps1                         # Lanzador portable: detecta carpeta local e instancia SQL Server
├── mineria/
│   ├── requirements.txt                             # Dependencias Python exactas
│   ├── 01_prophet.ipynb                             # Descomposición aditiva vs. multiplicativa, Prophet con feriados y CV
│   ├── 02_arima_y_comparacion.ipynb                 # ACF, SARIMAX(1,0,1)x(1,0,0,12), Ljung-Box y comparación Prophet/SARIMA/OLS
│   ├── 03_kmeans_segmentacion.ipynb                 # Segmentación RFM+Utilidad (K=4, Silueta=0.3115) -> gold.ml_segmentos_clientes
│   └── 04_arbol_decision_clasificacion.ipynb        # Clasificación riesgo pre-despacho (88.76 % exactitud) -> gold.ml_clasificacion_operaciones
├── powerbi/
│   ├── DAX_y_Guia_PowerBI.md                        # Esquema de relaciones en Gold y medidas DAX
│   └── INF432_PF_LaMasiaFC_Informes_VistaPrevia.pdf # Vista previa de 5 páginas generada desde DW_LaMasiaFC.gold
└── docs/
    ├── figuras/                                     # Gráficas de arquitectura, modelo estrella, minería y Power BI
    ├── INF432_PF_LaMasiaFC_Bitacora_ETL.pdf         # Bitácora técnica ETL y doble corrida real (5 páginas)
    ├── INF432_PF_LaMasiaFC_Informe.docx             # Informe técnico (plantilla oficial, 21 págs. cuerpo + portada + anexos)
    ├── INF432_PF_LaMasiaFC_Informe.pdf              # Informe técnico exportado en PDF (23 páginas totales)
    ├── INF432_PF_LaMasiaFC_Diapositivas.pptx        # Presentación para defensa oral (18 láminas, >= 14 pt)
    └── INF432_PF_LaMasiaFC_Diapositivas.pdf         # Presentación exportada en PDF
```

---

## 6. Instrucciones para Reconstruir Todo en Cualquier Equipo

### Requisitos previos
* **Microsoft SQL Server** (Developer o Express Edition) con `sqlcmd` y **ODBC Driver 17/18 for SQL Server**.
* **Python 3.10+** (entorno virtual recomendado) y **Power BI Desktop**.
* El servicio de SQL Server debe tener permiso de lectura sobre la carpeta donde se clonó el repositorio (`data/raw/`).

### Paso 1: Reconstruir bases de datos y ejecutar doble corrida ETL (Bronce → Plata → Oro)
Desde la raíz del repositorio en PowerShell, el script `sql/reconstruir_todo.ps1` detecta automáticamente la ruta local donde clonaste el proyecto e instancia de SQL Server (sin rutas fijas):

```powershell
.\sql\reconstruir_todo.ps1
```

*(Opcionalmente, si usas otra instancia distinta a `localhost\ROLYDEV` / `localhost` / `localhost\SQLEXPRESS`, indícala con `-Server`):*

```powershell
.\sql\reconstruir_todo.ps1 -Server "TU_SERVIDOR\INSTANCIA"
```

Equivalente manual directo con `sqlcmd` desde la raíz del clon:

```powershell
$env:DW_RUTA_RAW = "$PWD\data\raw\"
sqlcmd -f 65001 -S "TU_SERVIDOR" -E -C -b -i "sql/ejecutar_todo.sql"
```

* La ruta se registra automáticamente en `DW_LaMasiaFC.ctrl.etl_config` (`clave = 'RUTA_RAW'`), por lo que posteriores ejecuciones individuales (`EXEC dbo.cargar_semilla_oltp;` o `EXEC bronze.load_bronze;`) funcionan sin pasar parámetros.
* `sql/ejecutar_todo.sql` corre dos ciclos completos consecutivos (`Corridas #1–3` y `Corridas #4–6`) demostrando idempotencia (`0` duplicados y `0.00` diferencia en `ctrl.etl_paso_control`).

### Paso 2: Ejecutar las consultas analíticas y los 4 Notebooks de Minería
1. Verificar Capa Oro y ejecutar consultas OLAP/ventana:
   ```powershell
   sqlcmd -f 65001 -S "TU_SERVIDOR" -E -C -b -i "sql/03_gold/04_verificacion_gold.sql"
   sqlcmd -f 65001 -S "TU_SERVIDOR" -E -C -b -i "sql/04_consultas/01_consultas_olap_y_ventana.sql"
   ```
2. Instalar dependencias y ejecutar los 4 notebooks (leyendo `gold.vw_ml_*` y escribiendo `gold.ml_*`):
   ```powershell
   pip install -r mineria/requirements.txt
   $env:DW_SERVER = "TU_SERVIDOR"
   jupyter nbconvert --to notebook --execute --inplace mineria/01_prophet.ipynb
   jupyter nbconvert --to notebook --execute --inplace mineria/02_arima_y_comparacion.ipynb
   jupyter nbconvert --to notebook --execute --inplace mineria/03_kmeans_segmentacion.ipynb
   jupyter nbconvert --to notebook --execute --inplace mineria/04_arbol_decision_clasificacion.ipynb
   ```
   *(Si `DW_SERVER` no se define, los notebooks usan `localhost\ROLYDEV` por defecto).*

### Paso 3: Generar / actualizar el archivo `.pbix` en Power BI Desktop
1. Abrir **Power BI Desktop** → **Obtener datos** → **SQL Server** apuntando a tu instancia y base **`DW_LaMasiaFC`** (modo **Importar**).
2. Cargar únicamente las tablas del esquema **`gold`** indicadas en [powerbi/DAX_y_Guia_PowerBI.md](powerbi/DAX_y_Guia_PowerBI.md), configurar el modelo estrella y crear la tabla de medidas `_Medidas`.
3. Construir las 5 páginas siguiendo la referencia visual de [powerbi/INF432_PF_LaMasiaFC_Informes_VistaPrevia.pdf](powerbi/INF432_PF_LaMasiaFC_Informes_VistaPrevia.pdf), guardar como `powerbi/INF432_PF_LaMasiaFC_Informes.pbix` y exportar `powerbi/INF432_PF_LaMasiaFC_Informes.pdf`.
