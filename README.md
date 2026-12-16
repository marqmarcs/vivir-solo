# ¿A quién le alcanza para vivir solo? (ENIGH 2024)

Aplicación web interactiva en español de México para explorar **cuánto pagaban de renta** las personas que vivían solas en distintos estados del país, **qué parte de su ingreso en dinero se les iba en ese gasto** y **cuánto les quedaba después de pagar la renta** (antes de comida, transporte, servicios y otros gastos), usando datos de la **ENIGH 2024 Nueva Serie** del INEGI.

Diseñada para funcionar por **\$0 en GitHub Pages** como sitio estático (`HTML + CSS + JavaScript`) con rutas relativas (`./data/...`), manteniendo los microdatos y archivos intermedios fuera del repositorio público.

## Qué puedes hacer en la app

- **01 · Mapa de México:** abre con *«Qué parte del ingreso se iba en renta»* y permite alternar con una misma escala a *«Cuánto pagaban de renta»* y *«Cuánto les quedaba después de pagar la renta»*. Incluye enfoque ampliado para entidades pequeñas (CDMX, Morelos, Tlaxcala, Aguascalientes y Colima), etiquetas visibles de precisión, rango central (`P25–P75`), detalle de *«El 1% de las rentas más altas»* y el botón *«Ver de dónde sale la cifra»*.
- **02 · Compara dos estados:** abre con **Querétaro vs. Estado de México** (*«Primero mira cuánto pagaban. Ahora mira qué parte del ingreso se les iba»*) y **CDMX vs. Querétaro** como segundo ejemplo. Cuando el intervalo de una diferencia incluye cero, indica explícitamente: *«Con esta muestra, la diferencia es incierta»*.
- **03 · Haz tu cuenta:** ingresa *«Tu ingreso mensual en dinero»* y *«La renta que estás viendo»* (**Tu escenario**) para ver cuánto absorbería la renta, cuánto faltaría en pesos si hay déficit, y cómo se compara con las **Rentas reportadas en 2024** (y con el rango central del estado cuando tiene respaldo).
- **04 · ¿Y si comparamos perfiles parecidos? (sección aparte):** compara personas de 30 a 44 años en localidades de 100 mil habitantes o más (`Q50`) en las 25 entidades con soporte conjunto.
- **Cómo hicimos las cuentas (`metodologia.html`):** guía paso a paso con un ejemplo inicial (\$15,000 de ingreso y \$6,000 de renta) y seis preguntas claras sobre a quiénes contamos, qué entra como ingreso, cómo se calculan los estados, cómo comparamos dos estados, qué hace la vista ajustada y hasta dónde llegan los datos.

## Estructura lista para GitHub Pages (\$0)

```text
vivir-solo/
├── index.html                      # Aplicación interactiva principal
├── metodologia.html                # Página independiente «Cómo hicimos las cuentas»
├── css/styles.css                  # Diseño editorial (papel cálido, tinta, carmín y amarillo limón)
├── js/                             # Lógica de mapa, comparador, calculadora, vista ajustada y metodología
├── data/                           # ÚNICAMENTE resultados agregados y mapa SVG (sin microdatos)
│   ├── vivir_solo_enigh2024.json   # Estimaciones observadas, 496 contrastes y modelo Q50 (~143 KB)
│   ├── diagnostico_entidades.json  # Diagnóstico de las 32 entidades y flujo de exclusiones
│   └── mexico_estados_svg.json     # Geometría simplificada de las 32 entidades (~37 KB)
├── python/                         # Pipeline reproducible en Python (PEP 8)
│   ├── config.py                   # Rutas (ENIGH_DIR, WORK_DIR, OUT_DIR), catálogos y reglas
│   ├── build_base.py               # Base hogar, reconciliación noagro/agro y flujo de exclusiones
│   └── diagnostico_entidades.py    # Cuantiles ponderados (P25, P50, P75, P90, P99) y 500 réplicas
├── R/                              # Scripts de referencia en R (modelo cuantílico Q50 y mapa SVG)
├── .gitignore                      # Excluye ENIGH/, data_work/, *.zip, *.csv, *.rds y *.pkl
└── README.md
```

## Reproducir los cálculos en Python (PEP 8)

Los cálculos se ejecutan de forma local/offline en **Python 3** (siguiendo la guía de estilo [PEP 8](https://peps.python.org/pep-0008/)) para generar los resultados agregados que consume la web estática.

Requisitos en Python: `numpy`, `pandas`.

1. Coloca los ZIP oficiales de la ENIGH 2024 Nueva Serie del INEGI (`concentradohogar`, `viviendas`, `noagro` y `agro`) en una carpeta local fuera del repositorio y define `ENIGH_DIR`.
2. Ejecuta desde la raíz del repositorio:

```powershell
$env:ENIGH_DIR = "C:\ruta\a\tu\carpeta\ENIGH"
py python/build_base.py
py python/diagnostico_entidades.py
```

## Probar localmente y desplegar en GitHub Pages (\$0)

```powershell
py -m http.server 8080
```

Abre `http://localhost:8080/` y `http://localhost:8080/metodologia.html`. Todas las rutas usan `./`, por lo que funciona sin cambios en GitHub Pages (`https://<tu-usuario>.github.io/vivir-solo/`).

1. Sube el repositorio público a GitHub (`git push -u origin main`).
2. En **Settings → Pages → Build and deployment**, elige **Deploy from a branch**, rama **`main`** y carpeta **`/ (root)`**.
