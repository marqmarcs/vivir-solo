# ¿A quién le alcanza para vivir solo? (ENIGH 2024)

Aplicación web estática (revista de datos en español de México) y flujo reproducible en R sobre **renta mensual, carga sobre el ingreso corriente monetario y saldo después de pagar la renta** en hogares de una sola persona por entidad federativa en México, con microdatos de la **ENIGH 2024 Nueva Serie** del INEGI.

Funciona por \$0 en **GitHub Pages** con rutas relativas (`./data/...`), sin backend y manteniendo los microdatos y archivos de trabajo fuera del repositorio público.

## Estructura del repositorio

```text
vivir-solo/
├── index.html                      # Aplicación interactiva (mapa, comparador, calculadora y vista ajustada Q50)
├── metodologia.html                # Página independiente «Cómo hicimos las cuentas» (ejemplo + 6 preguntas)
├── css/styles.css                  # Diseño editorial (papel cálido, tinta negra, carmín y amarillo limón)
├── js/
│   ├── map.js                      # Mapa SVG de 32 entidades + enfoque entidades pequeñas + "Ver de dónde sale la cifra"
│   ├── comparator.js               # Comparador 2 estados + 496 contrastes por réplicas
│   ├── calculator.js               # "Haz tu cuenta" (incluye déficit en pesos y aviso de mediana nacional)
│   ├── adjusted.js                 # Vista aparte Q50 (25 entidades / 300 contrastes con soporte conjunto)
│   ├── metodologia.js              # Hidrata tablas verificadas en metodologia.html desde el JSON maestro
│   └── app.js                      # Carga con rutas relativas (./data/...)
├── data/                           # SOLO estimaciones agregadas y geometría SVG (sin microdatos)
│   ├── vivir_solo_enigh2024.json   # Estimaciones observadas, 496 contrastes y modelo Q50 (~127 KB)
│   ├── diagnostico_entidades.json  # Diagnóstico completo de las 32 entidades y flujo de exclusiones
│   └── mexico_estados_svg.json     # Paths SVG simplificados en proyección INEGI CCL (~37 KB)
├── R/
│   ├── 00_config.R                 # Rutas configurables (ENIGH_DIR, WORK_DIR, OUT_DIR), catálogos y umbrales
│   ├── 01_build_base.R             # Base hogar, flujo de exclusiones y reconciliación con noagro y agro
│   ├── 02_diagnostico_entidades.R  # Diseño muestral completo, 500 y 1,000 réplicas subbootstrap y contrastes
│   ├── 03_estimaciones_y_modelo.R  # Regresión cuantílica Q50/Q90, soporte conjunto y exportación JSON
│   ├── 04_build_map_svg.R          # Geometría vectorial de las 32 entidades -> SVG JSON
│   └── 05_verify_outputs.R         # Pruebas automatizadas de identidades contables, semáforo y esquema JSON
├── .gitignore                      # Excluye ENIGH/, data_work/, *.zip, *.csv y *.rds
└── README.md
```

## Resumen metodológico

- **Universo principal:** viviendas particulares rentadas (`tenencia = "1"`) ocupadas por un único hogar de una sola persona (`tot_integ = 1`, `tot_hog = 1`).
  - *Cuánto pagaban de renta:* `1,957` hogares entrevistados (`1,022,590` representados; 93.9% de los `2,084` unipersonales en vivienda rentada).
  - *Qué parte del ingreso se iba en renta* y *Cuánto les quedaba después de pagar la renta:* `1,953` hogares entrevistados con ingreso monetario positivo (`1,020,159` representados; `4` excluidos por ingreso monetario cero).
- **Ingreso corriente monetario mensual:** `(ing_cor - estim_alqu - remu_espec - transf_hog - trans_inst - auto_neg_eff - otros_neg_eff) / 3`, conciliando negocio por negocio `noagro` y `agro` contra `noagrop` y `agrope` sin restar dos veces y sin descontar `gastoshogar` `G3`.
- **Inferencia y comprobaciones:** diseño muestral completo (`est_dis`, `upm`, `factor` sobre `91,414` hogares) con `500` réplicas `subbootstrap` (Rao–Wu–Yue). En el análisis descriptivo se validó equivalencia puntual con `survey::svyquantile`, intervalos `beta`/Woodruff y estabilidad Monte Carlo a `1,000` réplicas. En la vista ajustada (`Q50` en el perfil `30–44 años × ≥100k hab.`) se verificó convergencia en `500/500` réplicas, soporte conjunto (`n_joint >= 5` y `UPM_joint >= 5`: **25 entidades** y **300/496 contrastes**), fallback `urbano/rural` y robustez con sexo y escolaridad (`Q90` condicional descartado).
- Consulta todos los detalles en [`metodologia.html`](./metodologia.html) («Cómo hicimos las cuentas»).

## Reproducir los cálculos en R

Requisitos en R: `data.table`, `survey`, `quantreg`, `splines`, `jsonlite`, `sf`, `geodata`.

1. Descarga de [INEGI — ENIGH 2024 Nueva Serie](https://www.inegi.org.mx/programas/enigh/nc/2024/) los ZIP oficiales en CSV: `concentradohogar`, `viviendas`, `poblacion`, `gastoshogar`, `noagro` y `agro`, y colócalos fuera del repositorio (define `ENIGH_DIR`).
2. Ejecuta los scripts en orden desde la raíz del repositorio:

```powershell
$env:ENIGH_DIR = "C:\ruta\a\tu\carpeta\ENIGH"
Rscript R/01_build_base.R
Rscript R/02_diagnostico_entidades.R
Rscript R/03_estimaciones_y_modelo.R
Rscript R/04_build_map_svg.R
Rscript R/05_verify_outputs.R
```

## Probar localmente y desplegar en GitHub Pages (\$0)

```powershell
python -m http.server 8080
```

Abre `http://localhost:8080/` y `http://localhost:8080/metodologia.html`. Todas las rutas son relativas (`./`), por lo que la app funciona sin cambios bajo un subpath como `https://<tu-usuario>.github.io/vivir-solo/`.

Para publicar en GitHub Pages:
1. Sube el repositorio público a GitHub (`git push -u origin main`).
2. En **Settings → Pages → Build and deployment**, elige **Deploy from a branch**, rama **`main`** y carpeta **`/ (root)`**.
