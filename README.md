# INF432_PF_LaMasiaFC — Del Dato Operacional a la Decisión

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
| 2 | **Hernandez Lijeron Roly** | `218150326` | Modelo estrella en Capa Oro (`DW_LaMasiaFC`), SCD, consultas OLAP y pronóstico temporal (Prophet y ARIMA) |
| 3 | **Silvestre Huanca Grover** | `219051216` | Minería de datos supervisada/no supervisada (k-means y Árbol de Decisión), modelo e informes en Power BI |

---

## 2. Rubro, Escenario y Problema de Decisión

* **Rubro:** Comercio minorista y distribución multicanal (*Retail & E-Commerce*).
* **Escenario organizacional:** Cadena distribuidora multirregional de tecnología, mobiliario e insumos corporativos con ventas en cuatro regiones geográficas y múltiples modalidades de despacho.
* **Problema actual:** La organización opera con un sistema transaccional aislado (`OLTP_LaMasiaFC`) y hojas sueltas de logística/devoluciones y calendario comercial (`CSV`). Como resultado, planifica compras sin considerar estacionalidad ni feriados, aplica descuentos comerciales a ciegas generando pedidos con margen negativo o devolución, y trata a todos sus clientes sin segmentación de valor.

---

## 3. Matriz de Decisiones Resumida

| ID | Decisión recurrente | Decisor | Frecuencia | KPI principal (fórmula) | Pregunta analítica | Técnica y datos de Capa Oro |
| :-: | :--- | :--- | :---: | :--- | :--- | :--- |
| **D1** | Cuánto presupuesto e inventario de reposición asignar por mes | Gerente de Operaciones y Compras | Mensual | **Precisión de abastecimiento:** `1 - (|Ventas Reales - Pronóstico| / Ventas Reales)` | ¿Cuánto se venderá en los próximos 12 meses y cuál es el rango al 95 % para cubrir picos estacionales? | **Prophet** vs. **SARIMA (`m=12`)** vs. Regresión Lineal OLS sobre `gold.vw_serie_ventas_mensuales` |
| **D2** | Cómo asignar presupuesto de fidelización y campañas por perfil de cliente | Jefe Comercial y CRM | Trimestral | **Ingreso medio por cliente activo (ARPU):** `Ventas Netas / Clientes Activos` | ¿Qué segmentos naturales de clientes existen según recencia, frecuencia, gasto y margen aportado? | **k-means** (optimizado con silueta) sobre `gold.vw_clientes_rfm` |
| **D3** | Qué política y tope de descuento autorizar antes de confirmar un pedido | Jefe de Ventas y Control Comercial | Semanal / Por pedido | **Tasa de pedidos deficitarios o devueltos:** `Pedidos con pérdida o devolución / Total pedidos` | ¿Qué combinación de descuento, categoría, costo de envío y región provoca pérdida o devolución? | **Árbol de Decisión** (`GridSearchCV`: Gini/Entropía) sobre `gold.vw_operaciones_clasificacion` |

---

## 4. Fuentes de Datos Integradas (Sin PII, Citadas en APA 7)

1. **Fuente 1 — Base de Datos Transaccional (`OLTP_LaMasiaFC` en SQL Server):** Sistema operacional normalizado en 3FN con clientes (anonimizados mediante claves `CUST-#####`), categorías, productos, ubicaciones geográficas, cabeceras y líneas de pedido (~10,000 transacciones en 48 meses continuos). Basado en el conjunto público *Sample Superstore* (Tableau Public).
2. **Fuente 2 — Reporte Logístico de Devoluciones (`data/raw/devoluciones_logistica.csv`):** Archivo plano emitido por el operador logístico externo con pedidos devueltos, causal y estado de inspección.
3. **Fuente 3 — Metas Regionales y Calendario de Feriados Comerciales (`data/raw/metas_y_feriados.csv`):** Archivo plano de planificación comercial con gerencias regionales, cuotas mensuales y fechas de eventos/feriados comerciales (*Black Friday*, *Cyber Monday*, *Back-to-School*, *Navidad*) utilizados en el modelado con Prophet.

---

## 5. Estructura del Repositorio

```text
INF432_PF_LaMasiaFC/
├── README.md                                   # Descripción general y guía de reproducción
├── .gitignore                                  # Exclusión de entornos, cachés y credenciales
├── data/
│   ├── raw/                                    # Fuentes originales (CSV y semilla operacional < 50 MB)
│   └── processed/                              # Archivos intermedios verificables (si corresponde)
├── sql/
│   ├── 00_base_y_esquemas/                     # Creación de OLTP_LaMasiaFC, DW_LaMasiaFC y esquemas (bronze, silver, gold, ctrl)
│   ├── 01_bronze/                              # Tablas crudas y SP bronze.load_bronze
│   ├── 02_silver/                              # Tablas limpias, registro de rechazos y SP silver.load_silver
│   ├── 03_gold/                                # Modelo estrella, dim_fecha, SCD, FKs, índices, SP gold.load_gold y vistas ML
│   ├── 04_consultas/                           # >= 5 consultas analíticas con ROLLUP/CUBE y funciones de ventana
│   └── ejecutar_todo.sql                       # Script maestro idempotente: reconstruye y carga Bronce -> Plata -> Oro
├── mineria/
│   ├── requirements.txt                        # Dependencias de Python
│   ├── 01_prophet.ipynb                        # Descomposición, Prophet con feriados, CV temporal y escritura en gold
│   ├── 02_arima_y_comparacion.ipynb            # SARIMA (auto_arima), ACF, Ljung-Box, comparación con Prophet/OLS y escritura en gold
│   ├── 03_kmeans_segmentacion.ipynb            # Segmentación RFM de clientes con StandardScaler + silueta y escritura en gold
│   └── 04_arbol_decision_clasificacion.ipynb   # Clasificación de operaciones deficitarias con GridSearchCV y escritura en gold
├── powerbi/
│   ├── INF432_PF_LaMasiaFC_Informes.pbix       # Tablero de 5+ páginas conectado únicamente a la capa Oro
│   └── INF432_PF_LaMasiaFC_Informes.pdf        # Exportación PDF de todas las páginas del informe
└── docs/
    ├── INF432_PF_LaMasiaFC_Informe.docx        # Informe técnico (plantilla oficial, 20-30 págs.)
    ├── INF432_PF_LaMasiaFC_Informe.pdf         # Informe técnico en PDF
    ├── INF432_PF_LaMasiaFC_Bitacora_ETL.pdf    # Bitácora detallada del proceso ETL y doble corrida de control
    ├── INF432_PF_LaMasiaFC_Diapositivas.pptx   # Presentación para defensa oral (14-18 láminas, >= 14 pt)
    └── INF432_PF_LaMasiaFC_Diapositivas.pdf    # Presentación exportada en PDF
```

---

## 6. Instrucciones para Reconstruir Todo desde Cero

### Requisitos previos
* **Microsoft SQL Server** (Developer o Express Edition) y `sqlcmd` o SSMS / VS Code MSSQL.
* **Python 3.10+** y **Power BI Desktop**.

### Paso 1: Construir las bases y ejecutar el ETL completo (Bronce → Plata → Oro)
Desde terminal con `sqlcmd` (ajustando el nombre de instancia, por ejemplo `localhost\ROLYDEV` o `localhost`):
```powershell
sqlcmd -S "localhost\ROLYDEV" -E -C -i "sql/ejecutar_todo.sql"
```
> El script `ejecutar_todo.sql` es **100 % idempotente**: puede ejecutarse dos o más veces seguidas sin duplicar registros y registrando cada corrida en `ctrl.etl_batch_log` y `ctrl.etl_step_log`.

### Paso 2: Ejecutar los 4 Notebooks de Minería de Datos
```powershell
pip install -r mineria/requirements.txt
jupyter nbconvert --to notebook --execute --inplace mineria/01_prophet.ipynb
jupyter nbconvert --to notebook --execute --inplace mineria/02_arima_y_comparacion.ipynb
jupyter nbconvert --to notebook --execute --inplace mineria/03_kmeans_segmentacion.ipynb
jupyter nbconvert --to notebook --execute --inplace mineria/04_arbol_decision_clasificacion.ipynb
```
> Todos los notebooks leen exclusivamente desde las vistas de `DW_LaMasiaFC.gold` y escriben sus resultados (`gold.ml_pronostico_mensual`, `gold.ml_segmentos_clientes`, `gold.ml_riesgo_operaciones`) de vuelta en la capa Oro.

### Paso 3: Actualizar Informes en Power BI
1. Abrir `powerbi/INF432_PF_LaMasiaFC_Informes.pbix` en Power BI Desktop.
2. Verificar el parámetro `ServidorSQL` apuntando a su instancia local (`DW_LaMasiaFC`, esquema `gold`) y pulsar **Actualizar**.
