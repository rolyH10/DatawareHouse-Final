# Guía de Construcción, Modelo Estrella y Medidas DAX — Power BI Desktop
**Proyecto Final INF432 · Grupo `LaMasiaFC`**  
**Base de datos exclusiva:** `DW_LaMasiaFC` · **Esquema único permitido:** `gold`  
**Archivo destino a guardar:** `powerbi/INF432_PF_LaMasiaFC_Informes.pbix` *(y exportar como `powerbi/INF432_PF_LaMasiaFC_Informes.pdf`)*

---

## 1. Conexión en Power BI Desktop (Modo Importar + Parámetro Portable)

1. Abrir **Power BI Desktop** → **Inicio** → **Transformar datos** (abre Power Query).
2. Crear el parámetro **`ServidorSQL`** (*Administrar parámetros → Parámetro nuevo*):
   * **Nombre:** `ServidorSQL` · **Tipo:** `Texto` · **Valor actual:** `localhost\ROLYDEV` *(en otro equipo se cambia aquí mismo y se pulsa Actualizar)*.
3. **Nuevo origen** → **SQL Server**:
   * **Servidor:** seleccionar el parámetro `ServidorSQL` *(o escribir `localhost\ROLYDEV`)*.
   * **Base de datos:** `DW_LaMasiaFC` · **Modo de conectividad:** `Importar`.
4. Seleccionar **únicamente las 13 tablas del esquema `gold`** *(nunca `bronze`, `silver` ni CSV)*:
   * **Hechos (3):** `gold fact_ventas`, `gold fact_devoluciones`, `gold fact_metas_regionales`
   * **Dimensiones (6):** `gold dim_fecha`, `gold dim_cliente`, `gold dim_producto`, `gold dim_geografia`, `gold dim_modo_envio`, `gold dim_causal_devolucion`
   * **Resultados ML (4):** `gold ml_pronostico_ventas`, `gold ml_metricas_modelos`, `gold ml_segmentos_clientes`, `gold ml_clasificacion_operaciones`
5. *(Recomendado en Power Query sobre `gold dim_fecha`)*:
   * Filtrar `[date_key] <> -1` en `gold dim_fecha` únicamente si deseas usar funciones de inteligencia de tiempo estrictas sin el salto a `1900-01-01` *(en nuestro modelo `fact_ventas` tiene `0` filas huérfanas con `-1`; si prefieres conservar `-1`, las fórmulas DAX de la Sección 3 ya están protegidas para no fallar)*.
6. Pulsar **Cerrar y aplicar**.
7. En **Vista de datos** → tabla `gold dim_fecha`: seleccionar la columna **`nombre_mes`** → **Ordenar por columna** → **`mes`** *(para que los meses salgan Enero..Diciembre y no en orden alfabético)*.

---

## 2. Relaciones del Modelo Estrella (Vista de Modelo · Dirección Única)

Configurar todas las relaciones con cardinalidad **`1 a muchos (1:*)`** y dirección de filtro cruzado **`Única`**:

* `gold dim_fecha[date_key]` `(1)` → `(*)` `gold fact_ventas[order_date_key]` *(**Activa**)*
* `gold dim_fecha[date_key]` `(1)` → `(*)` `gold fact_ventas[ship_date_key]` *(**Inactiva**)*
* `gold dim_cliente[customer_key]` `(1)` → `(*)` `gold fact_ventas[customer_key]`
* `gold dim_producto[product_key]` `(1)` → `(*)` `gold fact_ventas[product_key]`
* `gold dim_geografia[geography_key]` `(1)` → `(*)` `gold fact_ventas[geography_key]`
* `gold dim_modo_envio[ship_mode_key]` `(1)` → `(*)` `gold fact_ventas[ship_mode_key]`
* `gold dim_causal_devolucion[return_reason_key]` `(1)` → `(*)` `gold fact_ventas[return_reason_key]`
* `gold dim_fecha[date_key]` `(1)` → `(*)` `gold fact_metas_regionales[month_date_key]`
* `gold dim_geografia[geography_key]` `(1)` → `(*)` `gold fact_metas_regionales[geography_rep_key]`
* `gold dim_fecha[date_key]` `(1)` → `(*)` `gold fact_devoluciones[return_date_key]` *(Activa)*
* `gold dim_causal_devolucion[return_reason_key]` `(1)` → `(*)` `gold fact_devoluciones[return_reason_key]`
* `gold dim_fecha[date_key]` `(1)` → `(*)` `gold ml_pronostico_ventas[date_key]`
* `gold dim_cliente[customer_key]` `(1)` ↔ `(1)` `gold ml_segmentos_clientes[customer_key]`
* `gold fact_ventas[linea_id]` `(1)` ↔ `(1)` `gold ml_clasificacion_operaciones[linea_id]` *(no enlazar `ml_clasificacion_operaciones` con otras dimensiones para evitar rutas ambiguas)*
* `gold ml_metricas_modelos` queda como tabla independiente comparativa para la Página 4.

---

## 3. Columnas Calculadas y Medidas DAX Propias

### 3.1 Columna calculada en `gold fact_ventas` (para Página 5 · Tramos de Descuento)
En **Vista de datos** → `gold fact_ventas` → **Nueva columna**:

```dax
Tramo Descuento =
SWITCH(
    TRUE(),
    'gold fact_ventas'[porcentaje_descuento] = 0, "1. Sin descuento (0%)",
    'gold fact_ventas'[porcentaje_descuento] <= 0.20, "2. Bajo (1%-20%)",
    'gold fact_ventas'[porcentaje_descuento] <= 0.40, "3. Medio (21%-40%)",
    "4. Alto (>40%)"
)
```

### 3.2 Tabla dedicada `_Medidas` (*Inicio → Especificar datos → Nombre: `_Medidas` → Cargar*)
Crear cada medida con **Nueva medida** dentro de `_Medidas`:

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
VAR AnioActual = MAX('gold dim_fecha'[anio])
RETURN
IF(
    HASONEVALUE('gold dim_fecha'[mes]),
    CALCULATE(
        [Ventas Netas],
        REMOVEFILTERS('gold dim_fecha'),
        'gold dim_fecha'[anio] = AnioActual - 1,
        'gold dim_fecha'[mes] = MAX('gold dim_fecha'[mes])
    ),
    CALCULATE(
        [Ventas Netas],
        REMOVEFILTERS('gold dim_fecha'),
        'gold dim_fecha'[anio] = AnioActual - 1
    )
)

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

## 4. Armado Exacto de las 5 Páginas (según `INF432_PF_LaMasiaFC_Informes_VistaPrevia.pdf`)

> **Regla visual del enunciado (R7):** Incluir en el encabezado de cada página un cuadro de texto con el título y **qué decisión apoya (D1, D2 o D3)**. Agregar segmentadores de `gold dim_fecha[anio]` y `gold dim_geografia[region]`.

### Página 1 — `1. Resumen Gerencial` *(Apoya D1, D2 y D3)*
* **4 Tarjetas KPI:** `[Ventas Netas]` (`$2,296,919`), `[Utilidad Neta]` (`$286,409`), `[Total Pedidos]` (`5,009`) y `[Tasa Operaciones Deficitarias %]` (`25.4 %`).
* **Gráfico de líneas:** Eje X = `'gold dim_fecha'[anio_mes]` | Eje Y = `[Ventas Netas]`.
* **Gráfico de barras apiladas/agrupadas (horizontal):** Eje Y = `'gold dim_geografia'[region]` | Eje X = `[Ventas Netas]`, `[Utilidad Neta]`.
* **Gráfico de columnas agrupadas:** Eje X = `'gold dim_producto'[categoria]` | Eje Y = `[Ventas Netas]`, `[Utilidad Neta]`.
* **Gráfico de columnas con línea constante 100 %:** Eje X = `'gold dim_geografia'[region]` | Eje Y = `[Cumplimiento Meta %]`.

### Página 2 — `2. Tiempo y Producto` *(Apoya D1 y D3)*
* **Gráfico de líneas estacional:** Eje X = `'gold dim_fecha'[nombre_mes]` (ordenado por `mes`) | Leyenda = `'gold dim_fecha'[anio]` | Eje Y = `[Ventas Netas]`.
* **Gráfico de barras (ranking negativo):** Eje Y = `'gold dim_producto'[subcategoria]` | Eje X = `[Utilidad Neta]` (resaltando `Tables` y `Bookcases` en rojo con formato condicional `< 0`).
* **Matriz o columnas agrupadas Región × Categoría:** Eje X = `'gold dim_geografia'[region]` | Leyenda = `'gold dim_producto'[categoria]` | Eje Y = `[Utilidad Neta]` (evidencia `Central - Furniture = -$2,871`).

### Página 3 — `3. Clientes y Geografía` *(Apoya D2 y D3)*
* **Gráfico de columnas agrupadas:** Eje X = `'gold dim_geografia'[region]` | Eje Y = `[Meta Regional]`, `[Ventas Netas]`.
* **Gráfico de barras:** Eje Y = `'gold ml_segmentos_clientes'[nombre_segmento]` | Eje X = `[Utilidad Neta]` (o `SUM(utilidad_total)`).
* **Gráfico de columnas o mapa por estado:** Eje X = `'gold ml_segmentos_clientes'[nombre_segmento]` | Eje Y = Recuento distinto de `'gold ml_segmentos_clientes'[codigo_cliente]` (`793` clientes).

### Página 4 — `4. Pronóstico 2019 (D1)` *(Apoya Decisión D1)*
* **Tarjetas / Tabla comparativa (`gold ml_metricas_modelos`):** columnas `algoritmo`, `especificacion_modelo`, `metrica_principal_nombre`, `metrica_principal_valor`, `seleccionado_produccion`.
* **Gráfico de líneas temporal:** Eje X = `'gold dim_fecha'[fecha]` *(continuo 2015–2019)* | Eje Y = `[Ventas Netas]`, `[Pronostico Prophet]`, `[Pronostico ARIMA]`, `[Pronostico Piso IC95]`, `[Pronostico Techo IC95]`.

### Página 5 — `5. Segmentos y Riesgo (D2 y D3)` *(Apoya Decisiones D2 y D3)*
* **Barras 1 (Operaciones por alerta):** Eje Y = `'gold ml_clasificacion_operaciones'[nivel_alerta]` | Eje X = Recuento de `'gold ml_clasificacion_operaciones'[linea_id]`.
* **Barras 2 (Impacto financiero por alerta):** Eje Y = `'gold ml_clasificacion_operaciones'[nivel_alerta]` | Eje X = `[Utilidad Neta]`.
* **Columnas por tramo de descuento:** Eje X = `'gold fact_ventas'[Tramo Descuento]` | Eje Y = `[Utilidad Neta]`.
* **Gráfico de dispersión (k-means):** Detalles = `'gold ml_segmentos_clientes'[nombre_segmento]` | Eje X = Promedio de `monto_total_ventas` | Eje Y = Promedio de `utilidad_total` | Tamaño = Recuento de `codigo_cliente`.

---

## 5. Guardado y Exportación Final
1. **Archivo → Guardar como** → `C:\Users\Usuario\Desktop\2-2026\soporteGIT\DatawareHouse-Final\powerbi\INF432_PF_LaMasiaFC_Informes.pbix`.
2. **Archivo → Exportar → Exportar a PDF** → guardar como `C:\Users\Usuario\Desktop\2-2026\soporteGIT\DatawareHouse-Final\powerbi\INF432_PF_LaMasiaFC_Informes.pdf`.
3. *(Opcional una vez exportado el PDF real)*: eliminar `INF432_PF_LaMasiaFC_Informes_VistaPrevia.pdf` para dejar solo `.pbix` y `.pdf` como pide el enunciado.
