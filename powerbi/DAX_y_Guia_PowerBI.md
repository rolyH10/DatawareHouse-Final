# Guía de Conexión, Modelo Estrella y Medidas DAX — Power BI Desktop
**Proyecto Final INF432 · Grupo `LaMasiaFC`**  
**Base de datos exclusiva:** `DW_LaMasiaFC` · **Esquema único permitido:** `gold`

---

## 1. Conexión en Power BI Desktop (Modo Importar)
1. Abrir **Power BI Desktop** → **Obtener datos** → **SQL Server**.
2. **Servidor:** `localhost\ROLYDEV` *(o el nombre de su instancia local)*.
3. **Base de datos:** `DW_LaMasiaFC`.
4. **Modo de conectividad:** `Importar`.
5. En el navegador seleccionar **únicamente** las siguientes tablas del esquema **`gold`** *(nunca `bronze` ni `silver`)*:
   * **Hechos:** `gold.fact_ventas`, `gold.fact_devoluciones`, `gold.fact_metas_regionales`
   * **Dimensiones:** `gold.dim_fecha`, `gold.dim_cliente`, `gold.dim_producto`, `gold.dim_geografia`, `gold.dim_modo_envio`, `gold.dim_causal_devolucion`
   * **Resultados de Minería (Python -> Oro):** `gold.ml_pronostico_ventas`, `gold.ml_metricas_modelos`, `gold.ml_segmentos_clientes`, `gold.ml_clasificacion_operaciones`

---

## 2. Relaciones del Modelo Estrella
* `gold.dim_fecha[date_key]` (1) → (*) `gold.fact_ventas[order_date_key]` *(Activa)*
* `gold.dim_fecha[date_key]` (1) → (*) `gold.fact_ventas[ship_date_key]` *(Inactiva, para análisis con `USERELATIONSHIP`)*
* `gold.dim_cliente[customer_key]` (1) → (*) `gold.fact_ventas[customer_key]`
* `gold.dim_producto[product_key]` (1) → (*) `gold.fact_ventas[product_key]`
* `gold.dim_geografia[geography_key]` (1) → (*) `gold.fact_ventas[geography_key]`
* `gold.dim_modo_envio[ship_mode_key]` (1) → (*) `gold.fact_ventas[ship_mode_key]`
* `gold.dim_causal_devolucion[return_reason_key]` (1) → (*) `gold.fact_ventas[return_reason_key]`
* `gold.dim_fecha[date_key]` (1) → (*) `gold.fact_metas_regionales[month_date_key]`
* `gold.dim_fecha[date_key]` (1) → (*) `gold.ml_pronostico_ventas[date_key]`
* `gold.dim_cliente[customer_key]` (1) ↔ (1) `gold.ml_segmentos_clientes[customer_key]`
* `gold.fact_ventas[linea_id]` (1) ↔ (1) `gold.ml_clasificacion_operaciones[linea_id]`

---

## 3. Medidas DAX Propias (Copiar en una tabla dedicada `_Medidas`)

```dax
Ventas Netas = SUM('gold fact_ventas'[monto_venta])

Utilidad Neta = SUM('gold fact_ventas'[utilidad])

Margen % = DIVIDE([Utilidad Neta], [Ventas Netas], 0)

Total Pedidos = DISTINCTCOUNT('gold fact_ventas'[numero_pedido])

Unidades Vendidas = SUM('gold fact_ventas'[cantidad])

Ticket Promedio Pedido = DIVIDE([Ventas Netas], [Total Pedidos], 0)

Descuento Promedio % = AVERAGE('gold fact_ventas'[porcentaje_descuento])

Operaciones Deficitarias =
CALCULATE(
    COUNTROWS('gold fact_ventas'),
    'gold fact_ventas'[es_operacion_deficitaria] = TRUE()
)

Tasa Operaciones Deficitarias % =
DIVIDE([Operaciones Deficitarias], COUNTROWS('gold fact_ventas'), 0)

Tasa Devolucion % =
DIVIDE(
    CALCULATE(COUNTROWS('gold fact_ventas'), 'gold fact_ventas'[fue_devuelto] = TRUE()),
    COUNTROWS('gold fact_ventas'),
    0
)

Tasa Atraso SLA % =
DIVIDE(
    CALCULATE(COUNTROWS('gold fact_ventas'), 'gold fact_ventas'[entrega_tardia_sla] = TRUE()),
    COUNTROWS('gold fact_ventas'),
    0
)

Ventas Año Anterior (YoY) =
CALCULATE([Ventas Netas], SAMEPERIODLASTYEAR('gold dim_fecha'[fecha]))

Crecimiento YoY % =
DIVIDE([Ventas Netas] - [Ventas Año Anterior (YoY)], [Ventas Año Anterior (YoY)], 0)

Meta Regional = SUM('gold fact_metas_regionales'[meta_ventas])

Cumplimiento Meta % = DIVIDE([Ventas Netas], [Meta Regional], 0)

Pronostico Prophet =
CALCULATE(
    SUM('gold ml_pronostico_ventas'[venta_pronosticada]),
    'gold ml_pronostico_ventas'[modelo] = "Prophet"
)

Pronostico Techo IC95 =
CALCULATE(
    SUM('gold ml_pronostico_ventas'[limite_superior_95]),
    'gold ml_pronostico_ventas'[modelo] = "Prophet"
)

Pronostico Piso IC95 =
CALCULATE(
    SUM('gold ml_pronostico_ventas'[limite_inferior_95]),
    'gold ml_pronostico_ventas'[modelo] = "Prophet"
)

Pronostico ARIMA =
CALCULATE(
    SUM('gold ml_pronostico_ventas'[venta_pronosticada]),
    'gold ml_pronostico_ventas'[modelo] = "ARIMA"
)

Operaciones Riesgo Critico =
CALCULATE(
    COUNTROWS('gold ml_clasificacion_operaciones'),
    'gold ml_clasificacion_operaciones'[nivel_alerta] = "3 - Riesgo Crítico"
)
```

---

## 4. Distribución de las 5 Páginas (y Decisión que Apoya cada una)
1. **Página 1 — Resumen Gerencial** *(Apoya D1, D2 y D3)*: Tarjetas KPI (`Ventas Netas`, `Utilidad Neta`, `Margen %`, `Total Pedidos`, `Tasa Deficitarias %`), evolución mensual, barras por región y cumplimiento de metas.
2. **Página 2 — Tiempo y Producto** *(Apoya D1 y D3)*: Curvas estacionales YoY por mes, matriz de utilidad `Región × Categoría` (resaltando `Central - Furniture` en pérdida) y ranking de subcategorías con margen negativo.
3. **Página 3 — Clientes y Geografía** *(Apoya D2 y D3)*: Mapa/barras de ventas vs. meta por región y estado, volumen por segmento corporativo y tasa de devoluciones por causal.
4. **Página 4 — Pronóstico 2019 (D1)** *(Apoya Decisión D1)*: Gráfico de líneas con `Ventas Netas`, `Pronostico Prophet`, `Pronostico ARIMA` y banda `Pronostico Piso IC95`–`Pronostico Techo IC95` desde `gold.ml_pronostico_ventas`, más tabla comparativa `gold.ml_metricas_modelos`.
5. **Página 5 — Segmentos k-means y Riesgo Árbol (D2 y D3)** *(Apoya Decisiones D2 y D3)*: Dispersión `Ventas vs. Utilidad` coloreada por `nombre_segmento`, tabla de acciones CRM, barras de operaciones por `nivel_alerta` y utilidad por tramo de descuento.
