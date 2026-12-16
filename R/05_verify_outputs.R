# ==============================================================================
# 05_verify_outputs.R — Pruebas automatizadas de integridad contable,
# reglas de publicacion (observado y ajustado Q50), mapa SVG y esquema JSON
# ==============================================================================

suppressPackageStartupMessages({
  library(data.table)
  library(jsonlite)
})

source("R/00_config.R")

cat("=== 05_verify_outputs.R: Verificacion automatizada de salidas ===\n")

assert_true <- function(cond, msg) {
  if (!isTRUE(cond)) stop(paste0("FALLO DE VERIFICACION: ", msg), call. = FALSE)
  cat(sprintf("  [OK] %s\n", msg))
}

master <- read_json(file.path(OUT_DIR, "vivir_solo_enigh2024.json"), simplifyVector = FALSE)
svg_js <- read_json(file.path(OUT_DIR, "mexico_estados_svg.json"), simplifyVector = FALSE)
base   <- readRDS(file.path(WORK_DIR, "enigh2024_base_full.rds"))

# 1. Integridad relacional y contable en base
assert_true(nrow(base) == 91414L, "ENIGH 2024 completa tiene 91,414 hogares")
assert_true(uniqueN(base[, .(folioviv, foliohog)]) == nrow(base), "0 duplicados por (folioviv, foliohog)")
assert_true(all(nchar(base$folioviv) == 10L) && all(nchar(base$ent) == 2L), "Claves folioviv (10) y ent (2) conservadas como texto con ceros a la izquierda")
assert_true(max(abs((base$ing_mon_trim + base$no_mon_total_tri) - base$ing_cor)) < 1e-6, "Identidad exacta: ing_mon_trim + no_mon_total == ing_cor (<1e-6)")
u_pri <- base[in_universe == TRUE]
assert_true(nrow(u_pri) == 1957L && sum(u_pri$valid_main) == 1953L, "Universo principal = 1,957 hogares; denominador monetario valido = 1,953")
assert_true(max(abs(u_pri$noagrop - u_pri$noag_ing_tri)) < 1e-6 && max(abs(u_pri$agrope - u_pri$agro_ing_tri)) < 1e-6,
            "Reconciliacion exacta noagro/agro vs concentradohogar en universo principal (<1e-6)")

# 2. Completitud de las 32 entidades en JSON y SVG
ents_json <- vapply(master$entidades, `[[`, character(1), "ent")
ents_svg  <- vapply(svg_js$estados,   `[[`, character(1), "ent")
expected_ents <- sprintf("%02d", 1:32)
assert_true(identical(sort(ents_json), expected_ents), "JSON maestro contiene exactamente las 32 entidades (01..32)")
assert_true(identical(sort(ents_svg),  expected_ents), "Mapa SVG contiene exactamente las 32 entidades (01..32)")
assert_true(all(vapply(svg_js$estados, function(x) nzchar(x$d) && grepl("^M", x$d), logical(1))),
            "Todas las 32 entidades tienen paths SVG validos")

# 3. Cumplimiento estricto del semaforo de publicacion (cero fugas de cifras insuficientes)
n_adj_ok <- 0L
n_p90_ok <- 0L
for (e in master$entidades) {
  for (ind in c("renta", "carga", "saldo")) {
    obj <- e$observado[[ind]]
    if (obj$status == "insuficiente") {
      assert_true(is.null(obj$med) && is.null(obj$ci_lo) && is.null(obj$ci_hi),
                  sprintf("Entidad %s: %s insuficiente suprimido correctamente", e$ent, ind))
    } else {
      assert_true(!is.null(obj$med) && is.finite(obj$med),
                  sprintf("Entidad %s: %s publicado tiene cifra finita", e$ent, ind))
    }
  }
  p90 <- e$observado$p90_carga
  if (p90$status == "insuficiente") {
    if (!is.null(p90$val)) stop(sprintf("Fuga en P90 insuficiente para %s", e$ent))
  } else {
    n_p90_ok <- n_p90_ok + 1L
  }

  rr <- e$observado$renta_rango
  for (pk in c("p25", "p50", "p75", "p99")) {
    po <- rr[[pk]]
    if (po$status == "insuficiente" && !is.null(po$val)) {
      stop(sprintf("Fuga en renta %s insuficiente para %s", pk, e$ent))
    }
  }
  if (rr$p25$status != "insuficiente" && rr$p75$status != "insuficiente") {
    if (rr$p25$val > rr$p75$val) stop(sprintf("Orden invertido P25 > P75 en %s", e$ent))
  }

  adj <- e$ajustado_q50
  if (adj$status == "insuficiente") {
    if (!is.null(adj$pred)) stop(sprintf("Fuga en Q50 ajustado insuficiente para %s", e$ent))
  } else {
    n_adj_ok <- n_adj_ok + 1L
    if (adj$soporte$n_joint < 5L || adj$soporte$upm_joint < 5L || adj$cv_pct > 30) {
      stop(sprintf("Regla de soporte conjunto violada en %s", e$ent))
    }
  }
}
assert_true(n_p90_ok == 14L, sprintf("Exactamente 14 entidades sostienen P90 observado (actual: %d)", n_p90_ok))
assert_true(n_adj_ok == 25L, sprintf("Exactamente 25 entidades sostienen Q50 ajustado con soporte conjunto 30-44 x 100k+ (actual: %d)", n_adj_ok))

# 4. Contrastes pareados: 496 pares y filtro de publicacion aplicado a cada contraste
assert_true(length(master$contrastes) == 496L, "Matriz de contrastes contiene los 496 pares unicos de entidades")
status_adj <- setNames(vapply(master$entidades, function(e) e$ajustado_q50$status, character(1)), ents_json)
n_q_pub <- 0L
for (k in names(master$contrastes)) {
  parts <- strsplit(k, "-")[[1]]
  eA <- parts[1]; eB <- parts[2]
  c_obj <- master$contrastes[[k]]
  both_adj_ok <- (status_adj[[eA]] != "insuficiente" && status_adj[[eB]] != "insuficiente")
  if (both_adj_ok) {
    if (is.null(c_obj$q)) stop(sprintf("Falta contraste ajustado Q50 en par publicable %s", k))
    n_q_pub <- n_q_pub + 1L
  } else {
    if (!is.null(c_obj$q)) stop(sprintf("Fuga de contraste ajustado Q50 en par sin soporte conjunto %s", k))
  }
}
assert_true(n_q_pub == 300L, sprintf("Exactamente 300 pares (25*24/2) publican contraste ajustado Q50 (actual: %d)", n_q_pub))

# 5. Pares destacados y pesos de archivos para GitHub Pages
assert_true(length(master$pares_destacados) == 2L &&
              master$pares_destacados[[1]]$id == "qro-mex" &&
              master$pares_destacados[[2]]$id == "cdmx-qro",
            "Pares destacados configurados: Querétaro vs. Estado de México y CDMX vs. Querétaro")

sz_master <- file.info(file.path(OUT_DIR, "vivir_solo_enigh2024.json"))$size / 1024
sz_svg    <- file.info(file.path(OUT_DIR, "mexico_estados_svg.json"))$size / 1024
assert_true(sz_master < 400 && sz_svg < 150,
            sprintf("Tamanos ligeros para GitHub Pages: maestro=%.1f KB, mapa_svg=%.1f KB", sz_master, sz_svg))

cat("=== TODAS LAS VERIFICACIONES PASARON CON EXITO ===\n")
