# ==============================================================================
# 01_build_base.R — Construccion de base hogar, reconciliacion de ingreso
# monetario (incluyendo agro/noagro) y auditoria del universo ENIGH 2024
# ==============================================================================

suppressPackageStartupMessages({
  library(data.table)
  library(jsonlite)
})

source("R/00_config.R")

cat("=== 01_build_base.R: Lectura de microdatos ENIGH 2024 (IDs como texto) ===\n")

# 1. Lectura de tablas conservando identificadores y claves como texto
ch <- read_enigh_zip(
  "enigh2024_ns_concentradohogar_csv.zip",
  "concentradohogar.csv",
  colClasses = list(character = c(
    "folioviv", "foliohog", "ubica_geo", "tam_loc", "est_socio",
    "est_dis", "upm", "clase_hog", "sexo_jefe", "educa_jefe"
  ))
)

viv <- read_enigh_zip(
  "enigh2024_ns_viviendas_csv.zip",
  "viviendas.csv",
  colClasses = list(character = c(
    "folioviv", "ubica_geo", "tam_loc", "est_socio",
    "est_dis", "upm", "tenencia", "tipo_viv"
  )),
  select = c(
    "folioviv", "tenencia", "renta", "estim_pago", "tot_hog",
    "tot_resid", "tipo_viv", "num_cuarto", "cuart_dorm"
  )
)

pob <- read_enigh_zip(
  "enigh2024_ns_poblacion_csv.zip",
  "poblacion.csv",
  colClasses = list(character = c(
    "folioviv", "foliohog", "numren", "parentesco", "sexo", "entidad",
    "nivelaprob", "edo_conyug", "trabajo_mp"
  )),
  select = c(
    "folioviv", "foliohog", "numren", "parentesco", "sexo", "edad",
    "entidad", "nivelaprob", "edo_conyug", "trabajo_mp"
  )
)

noagro <- read_enigh_zip(
  "enigh2024_ns_noagro_csv.zip",
  "noagro.csv",
  colClasses = list(character = c("folioviv", "foliohog", "numren", "id_trabajo", "tipoact")),
  select = c("folioviv", "foliohog", "numren", "id_trabajo", "tipoact",
             "ventas_tri", "auto_tri", "otros_tri", "gasto_tri", "ero_tri", "ing_tri")
)

agro <- read_enigh_zip(
  "enigh2024_ns_agro_csv.zip",
  "agro.csv",
  colClasses = list(character = c("folioviv", "foliohog", "numren", "id_trabajo", "tipoact")),
  select = c("folioviv", "foliohog", "numren", "id_trabajo", "tipoact",
             "ventas_tri", "auto_tri", "otros_tri", "gasto_tri", "ero_tri", "ing_tri")
)

gh_g3 <- read_enigh_zip(
  "enigh2024_ns_gastoshogar_csv.zip",
  "gastoshogar.csv",
  colClasses = list(character = c("folioviv", "foliohog", "tipo_gasto")),
  select = c("folioviv", "foliohog", "tipo_gasto", "gas_nm_tri")
)[tipo_gasto == "G3", .(g3_gastoshogar_tri = sum(gas_nm_tri, na.rm = TRUE)), by = .(folioviv, foliohog)]

# 2. Verificacion de unicidad e integridad de llaves
stopifnot(
  uniqueN(ch[, .(folioviv, foliohog)]) == nrow(ch),
  uniqueN(viv$folioviv) == nrow(viv),
  all(ch$folioviv %in% viv$folioviv),
  all(nchar(ch$folioviv) == 10L),
  all(nchar(ch$ubica_geo) == 5L)
)

# 3. Reconciliacion negocio por negocio en NOAGRO y AGRO
# En ENIGH 2024 NS:
#   - noagro: ing_tri = max(0, ventas_tri + auto_tri + otros_tri - (gasto_tri - ero_tri))
#   - agro:   ing_tri = max(0, ventas_tri + auto_tri + otros_tri - gasto_tri)
# Por tanto, el monto no monetario efectivamente incorporado en ing_tri para cada negocio b es:
#   - auto_eff_b  = min(ing_tri_b, auto_tri_b)
#   - otros_eff_b = min(max(0, ing_tri_b - auto_tri_b), otros_tri_b)
#   - nmon_eff_b  = min(ing_tri_b, auto_tri_b + otros_tri_b) = auto_eff_b + otros_eff_b
# Esto garantiza: (a) 0 descuento cuando ing_tri == 0, y (b) nunca restar mas que ing_tri_b.

for (dt in list(noagro, agro)) {
  for (col in c("ventas_tri", "auto_tri", "otros_tri", "gasto_tri", "ero_tri", "ing_tri")) {
    dt[is.na(get(col)), (col) := 0]
  }
  dt[, auto_eff  := pmin(pmax(ing_tri, 0), auto_tri)]
  dt[, otros_eff := pmin(pmax(ing_tri - auto_eff, 0), otros_tri)]
  dt[, nmon_eff  := auto_eff + otros_eff]
  dt[, ing_mon_b := pmax(ing_tri - nmon_eff, 0)]
}

noagro[, calc_op := pmax(0, ventas_tri + auto_tri + otros_tri - (gasto_tri - ero_tri))]
agro[,   calc_op := pmax(0, ventas_tri + auto_tri + otros_tri - gasto_tri)]

noag_hh <- noagro[, .(
  n_neg_noag       = .N,
  noag_ing_tri     = sum(ing_tri),
  noag_auto_bruto  = sum(auto_tri),
  noag_otros_bruto = sum(otros_tri),
  noag_auto_eff    = sum(auto_eff),
  noag_otros_eff   = sum(otros_eff),
  noag_nmon_eff    = sum(nmon_eff),
  noag_mon_tri     = sum(ing_mon_b)
), by = .(folioviv, foliohog)]

ag_hh <- agro[, .(
  n_neg_agro       = .N,
  agro_ing_tri     = sum(ing_tri),
  agro_auto_bruto  = sum(auto_tri),
  agro_otros_bruto = sum(otros_tri),
  agro_auto_eff    = sum(auto_eff),
  agro_otros_eff   = sum(otros_eff),
  agro_nmon_eff    = sum(nmon_eff),
  agro_mon_tri     = sum(ing_mon_b)
), by = .(folioviv, foliohog)]

# 4. Resumen 1:1 de poblacion para hogares unipersonales
pob_hh <- pob[, .(
  n_pob      = .N,
  edad_pob   = first(edad),
  sexo_pob   = first(sexo),
  ent_pob    = first(entidad),
  nivel_pob  = first(nivelaprob),
  trab_mp    = first(trabajo_mp)
), by = .(folioviv, foliohog)]

# 5. Empalme maestro a nivel hogar (sobre los 91,414 hogares de la ENIGH 2024)
base <- merge(ch, viv, by = "folioviv", all.x = TRUE, sort = FALSE)
base <- merge(base, pob_hh, by = c("folioviv", "foliohog"), all.x = TRUE, sort = FALSE)
base <- merge(base, noag_hh, by = c("folioviv", "foliohog"), all.x = TRUE, sort = FALSE)
base <- merge(base, ag_hh,   by = c("folioviv", "foliohog"), all.x = TRUE, sort = FALSE)
base <- merge(base, gh_g3,   by = c("folioviv", "foliohog"), all.x = TRUE, sort = FALSE)

stopifnot(nrow(base) == nrow(ch))

zero_cols <- c(
  "n_neg_noag", "noag_ing_tri", "noag_auto_bruto", "noag_otros_bruto",
  "noag_auto_eff", "noag_otros_eff", "noag_nmon_eff", "noag_mon_tri",
  "n_neg_agro", "agro_ing_tri", "agro_auto_bruto", "agro_otros_bruto",
  "agro_auto_eff", "agro_otros_eff", "agro_nmon_eff", "agro_mon_tri",
  "g3_gastoshogar_tri"
)
for (col in zero_cols) {
  base[is.na(get(col)), (col) := 0]
}

# Variables derivadas de vivienda, ubicacion y hogar
base[, n_hog_ch := .N, by = folioviv]
base[, ent := substr(ubica_geo, 1, 2)]
base <- merge(base, ENTIDADES_CAT, by = "ent", all.x = TRUE, sort = FALSE)
base[, renta_num := suppressWarnings(as.numeric(renta))]
base[, estim_pago_num := suppressWarnings(as.numeric(estim_pago))]

# Verificacion de identidad de ing_cor en concentradohogar
base[, ing_cor_check := ingtrab + rentas + transfer + estim_alqu + otros_ing]
max_err_ingcor <- max(abs(base$ing_cor - base$ing_cor_check))
stopifnot(max_err_ingcor < 1e-6)

# Construccion de componentes no monetarios y del ingreso corriente monetario
base[, neg_auto_eff_tri  := noag_auto_eff + agro_auto_eff]
base[, neg_otros_eff_tri := noag_otros_eff + agro_otros_eff]
base[, neg_nmon_eff_tri  := noag_nmon_eff + agro_nmon_eff]

# Formula principal: ingreso corriente monetario trimestral y mensual
# Excluye:
#   - estim_alqu (G7, alquiler imputado)
#   - remu_espec (G4, remuneraciones en especie)
#   - transf_hog (G5, regalos en especie de otros hogares)
#   - trans_inst (G6, transferencias en especie de instituciones)
#   - neg_nmon_eff_tri (auto_tri + otros_tri efectivamente contenidos en noagro/agro ing_tri)
base[, no_mon_total_tri := estim_alqu + remu_espec + transf_hog + trans_inst + neg_nmon_eff_tri]
base[, ing_mon_trim := ing_cor - no_mon_total_tri]
base[, ing_mon_mes  := ing_mon_trim / 3]

# Variante intermedia para auditoria: descontando solo auto_tri (sin otros_tri)
base[, ing_mon_solo_auto_mes := (ing_cor - estim_alqu - remu_espec - transf_hog - trans_inst - neg_auto_eff_tri) / 3]

# Formula de sensibilidad obligatoria: ingreso corriente sin alquiler imputado
base[, ing_sin_alqu_mes := (ing_cor - estim_alqu) / 3]

# Verificacion exacta: ing_mon_trim + no_mon_total_tri == ing_cor
max_err_decomp <- max(abs((base$ing_mon_trim + base$no_mon_total_tri) - base$ing_cor))
stopifnot(max_err_decomp < 1e-6)

# 6. Definicion de banderas del universo y variables hogar por hogar
base[, is_unipersonal := (tot_integ == 1L)]
base[, is_rentada     := (tenencia == "1")]
base[, is_un_hogar    := (tot_hog == 1L & n_hog_ch == 1L)]
base[, in_univ_amplio := (is_unipersonal & is_rentada)]
base[, in_universe    := (is_unipersonal & is_rentada & is_un_hogar)]

base[, renta_valida   := (!is.na(renta_num) & renta_num > 0)]
base[, ing_mon_pos    := (!is.na(ing_mon_mes) & ing_mon_mes > 0)]
base[, ing_sens_pos   := (!is.na(ing_sin_alqu_mes) & ing_sin_alqu_mes > 0)]

base[, valid_main := (in_universe & renta_valida & ing_mon_pos)]
base[, valid_sens := (in_universe & renta_valida & ing_sens_pos)]

# Variables hogar por hogar (calculadas ANTES de cualquier agregacion)
base[, renta_mes := fifelse(in_universe & renta_valida, renta_num, NA_real_)]
base[, carga_renta := fifelse(valid_main, renta_num / ing_mon_mes, NA_real_)]
base[, saldo_post_renta := fifelse(valid_main, ing_mon_mes - renta_num, NA_real_)]

base[, carga_sens := fifelse(valid_sens, renta_num / ing_sin_alqu_mes, NA_real_)]
base[, saldo_sens := fifelse(valid_sens, ing_sin_alqu_mes - renta_num, NA_real_)]

# Variables sociodemograficas para Etapa 3
base[, edad_persona := fifelse(is_unipersonal, as.integer(edad_pob), as.integer(edad_jefe))]
base[, edad_grupo := fcase(
  edad_persona < 30L, "18-29",
  edad_persona < 45L, "30-44",
  edad_persona < 60L, "45-59",
  default = "60+"
)]
base[, tam_loc_grp := fcase(
  tam_loc == "1", "100k+",
  tam_loc %in% c("2", "3"), "2.5k-99.9k",
  tam_loc == "4", "Rural (<2.5k)",
  default = NA_character_
)]
base[, urbano_rural := fifelse(tam_loc == "4", "Rural", "Urbano")]

# 7. Auditoria exhaustiva de reconciliacion y flujo de exclusiones
u_amp  <- base[in_univ_amplio == TRUE]
u_pri  <- base[in_universe == TRUE]
u_val  <- base[valid_main == TRUE]

# Validacion 1:1 de poblacion en universo
stopifnot(
  all(u_amp$n_pob == 1L),
  all(u_amp$edad_jefe == u_amp$edad_pob),
  all(u_amp$tot_hog == u_amp$n_hog_ch)
)

reconciliacion <- list(
  enigh_completa = list(
    n_hogares = nrow(base),
    n_viviendas = uniqueN(base$folioviv),
    n_personas_poblacion = nrow(pob),
    max_err_ing_cor_componentes = max_err_ingcor,
    max_err_descomposicion_monetario = max_err_decomp,
    noagrop_vs_noagro_max_diff = max(abs(base$noagrop - base$noag_ing_tri)),
    noagrop_vs_noagro_n_gt_005 = sum(abs(base$noagrop - base$noag_ing_tri) > 0.05),
    agrope_vs_agro_max_diff = max(abs(base$agrope - base$agro_ing_tri)),
    agrope_vs_agro_n_gt_005 = sum(abs(base$agrope - base$agro_ing_tri) > 0.05)
  ),
  universo_principal = list(
    n = nrow(u_pri),
    N_hat = sum(u_pri$factor),
    noagrop_vs_noagro_max_diff = max(abs(u_pri$noagrop - u_pri$noag_ing_tri)),
    agrope_vs_agro_max_diff    = max(abs(u_pri$agrope - u_pri$agro_ing_tri)),
    n_con_negocio_pos          = sum(u_pri$negocio > 0),
    n_con_noagrop_pos          = sum(u_pri$noagrop > 0),
    n_con_agrope_pos           = sum(u_pri$agrope > 0),
    n_noag_auto_bruto_pos      = sum(u_pri$noag_auto_bruto > 0),
    n_noag_auto_eff_pos        = sum(u_pri$noag_auto_eff > 0),
    n_noag_auto_acotado        = sum(u_pri$noag_auto_bruto > u_pri$noag_auto_eff + 1e-6),
    n_noag_otros_eff_pos       = sum(u_pri$noag_otros_eff > 0),
    n_agro_auto_bruto_pos      = sum(u_pri$agro_auto_bruto > 0),
    n_agro_auto_eff_pos        = sum(u_pri$agro_auto_eff > 0),
    n_agro_auto_acotado        = sum(u_pri$agro_auto_bruto > u_pri$agro_auto_eff + 1e-6),
    n_agro_otros_eff_pos       = sum(u_pri$agro_otros_eff > 0),
    n_estim_alqu_pos           = sum(u_pri$estim_alqu > 0),
    n_remu_espec_pos           = sum(u_pri$remu_espec > 0),
    n_transf_hog_pos           = sum(u_pri$transf_hog > 0),
    n_trans_inst_pos           = sum(u_pri$trans_inst > 0),
    n_g3_gastoshogar_pos       = sum(u_pri$g3_gastoshogar_tri > 0),
    n_g3_con_negocio_cero      = sum(u_pri$g3_gastoshogar_tri > 0 & u_pri$negocio == 0),
    n_g3_mayor_que_negocio     = sum(u_pri$g3_gastoshogar_tri > u_pri$negocio + 1e-6),
    n_alquiler_ch_cero         = sum(u_pri$alquiler == 0),
    suma_ponderada_trim_MDP = list(
      ing_cor       = round(sum(u_pri$ing_cor * u_pri$factor) / 1e6, 2),
      ing_mon_trim  = round(sum(u_pri$ing_mon_trim * u_pri$factor) / 1e6, 2),
      estim_alqu    = round(sum(u_pri$estim_alqu * u_pri$factor) / 1e6, 2),
      remu_espec    = round(sum(u_pri$remu_espec * u_pri$factor) / 1e6, 2),
      transf_hog    = round(sum(u_pri$transf_hog * u_pri$factor) / 1e6, 2),
      trans_inst    = round(sum(u_pri$trans_inst * u_pri$factor) / 1e6, 2),
      neg_auto_eff  = round(sum(u_pri$neg_auto_eff_tri * u_pri$factor) / 1e6, 2),
      neg_otros_eff = round(sum(u_pri$neg_otros_eff_tri * u_pri$factor) / 1e6, 2)
    )
  )
)

flujo_exclusiones <- data.table(
  paso = 1:7,
  etapa = c(
    "ENIGH 2024 total (hogares)",
    "Hogares unipersonales (tot_integ == 1)",
    "Unipersonales en vivienda rentada (tenencia == '1')",
    "Vivienda rentada de 1 solo hogar (tot_hog == 1) [Universo principal]",
    "Con renta mensual reportada valida (renta > 0)",
    "Con ingreso corriente monetario > 0 [Denominador principal carga y saldo]",
    "Sensibilidad: con ingreso sin alquiler imputado > 0"
  ),
  n_muestra = c(
    nrow(base),
    sum(base$is_unipersonal),
    nrow(u_amp),
    nrow(u_pri),
    sum(u_pri$renta_valida),
    nrow(u_val),
    sum(u_pri$valid_sens)
  ),
  N_ponderado = c(
    sum(base$factor),
    sum(base[is_unipersonal == TRUE, factor]),
    sum(u_amp$factor),
    sum(u_pri$factor),
    sum(u_pri[renta_valida == TRUE, factor]),
    sum(u_val$factor),
    sum(u_pri[valid_sens == TRUE, factor])
  )
)
flujo_exclusiones[, pct_muestra_vs_unip_rent := round(100 * n_muestra / nrow(u_amp), 2)]
flujo_exclusiones[, pct_N_vs_unip_rent       := round(100 * N_ponderado / sum(u_amp$factor), 2)]

# Casos excluidos por ingreso monetario <= 0 dentro del universo principal
excl_ing_cero <- u_pri[ing_mon_pos == FALSE, .(
  folioviv, foliohog, ent, nombre, factor, renta_num,
  ing_cor_mes = round(ing_cor / 3, 2),
  ing_mon_mes = round(ing_mon_mes, 2),
  remu_espec_mes = round(remu_espec / 3, 2),
  transf_hog_mes = round(transf_hog / 3, 2),
  neg_auto_mes   = round(neg_auto_eff_tri / 3, 2),
  percep_tot_mes = round(percep_tot / 3, 2),
  gasto_mon_mes  = round(gasto_mon / 3, 2)
)]

# Auditoria de cargas > 100% en denominador principal
cargas_gt_100 <- u_val[carga_renta > 1, .(
  folioviv, ent, nombre, factor, renta_mes,
  ing_mon_mes = round(ing_mon_mes, 2),
  carga_pct = round(100 * carga_renta, 1),
  saldo_post_renta = round(saldo_post_renta, 2),
  percep_tot_mes = round(percep_tot / 3, 2),
  gasto_mon_mes = round(gasto_mon / 3, 2),
  edad_persona
)][order(-carga_pct)]

# Guardar insumos de trabajo
saveRDS(base, file.path(WORK_DIR, "enigh2024_base_full.rds"))
write_json(
  list(
    reconciliacion = reconciliacion,
    flujo_exclusiones = flujo_exclusiones,
    excluidos_ingreso_cero = excl_ing_cero,
    cargas_mayores_100 = list(
      n = nrow(cargas_gt_100),
      N_hat = sum(cargas_gt_100$factor),
      pct_n = round(100 * nrow(cargas_gt_100) / nrow(u_val), 2),
      pct_N = round(100 * sum(cargas_gt_100$factor) / sum(u_val$factor), 2),
      casos = cargas_gt_100
    )
  ),
  file.path(WORK_DIR, "reconciliacion_y_exclusiones.json"),
  pretty = TRUE,
  auto_unbox = TRUE
)

cat("\n--- FLUJO DE EXCLUSIONES ---\n")
print(flujo_exclusiones)
cat("\n--- CASOS EXCLUIDOS POR INGRESO MONETARIO <= 0 (n =", nrow(excl_ing_cero), ") ---\n")
print(excl_ing_cero)
cat("\n--- CARGAS > 100% EN DENOMINADOR PRINCIPAL (n =", nrow(cargas_gt_100),
    "| N_hat =", sum(cargas_gt_100$factor), ") ---\n")
print(cargas_gt_100)
cat("\n--- RECONCILIACION UNIVERSO PRINCIPAL ---\n")
print(reconciliacion$universo_principal$suma_ponderada_trim_MDP)
cat("01_build_base.R completado sin errores.\n")
