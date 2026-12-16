# ==============================================================================
# 03_estimaciones_y_modelo.R — Regresion cuantilica agrupada (Q50 y evaluacion
# de Q90), diagnostico de soporte conjunto (30-44 en 100k+), criterio de
# publicacion para indicadores y contrastes, y exportacion a JSON maestro
# ==============================================================================

suppressPackageStartupMessages({
  library(data.table)
  library(quantreg)
  library(splines)
  library(jsonlite)
})

source("R/00_config.R")

cat("=== 03_estimaciones_y_modelo.R: Modelo cuantilico, soporte conjunto y JSON maestro ===\n")

rep_obj  <- readRDS(file.path(WORK_DIR, "universo_y_replicas_500.rds"))
diag_dt  <- fread(file.path(WORK_DIR, "diagnostico_32_entidades.csv"),
                  colClasses = list(character = "ent"))
pairs_dt <- readRDS(file.path(WORK_DIR, "contrastes_pareados.rds"))
diag_json <- read_json(file.path(OUT_DIR, "diagnostico_entidades.json"), simplifyVector = TRUE)

u_dt  <- copy(rep_obj$u_dt)
W_rep <- rep_obj$W_rep
R     <- ncol(W_rep)

idx_m <- which(u_dt$valid_main == TRUE)
dm    <- copy(u_dt[idx_m])
Wm    <- W_rep[idx_m, , drop = FALSE]

dm[, carga_pp := 100 * carga_renta]
dm[, carga_sens_pp := 100 * carga_sens]

dm[, edad_grupo := factor(edad_grupo, levels = c("30-44", "18-29", "45-59", "60+"))]
dm[, tam_loc_grp := factor(tam_loc_grp, levels = c("100k+", "2.5k-99.9k", "Rural (<2.5k)"))]
dm[, urbano_rural := factor(urbano_rural, levels = c("Urbano", "Rural"))]
dm[, sexo_f := factor(fifelse(sexo_pob == "1", "Hombre", "Mujer"), levels = c("Hombre", "Mujer"))]
dm[, educa_num := suppressWarnings(as.integer(educa_jefe))]
dm[, educa_grp := factor(fcase(
  educa_num <= 6L, "Basica o menos",
  educa_num %in% c(7L, 8L), "Media superior",
  educa_num >= 9L, "Superior o mas",
  default = "Basica o menos"
), levels = c("Media superior", "Basica o menos", "Superior o mas"))]

ent_levels <- c("15", setdiff(ENTIDADES_CAT$ent, "15"))
dm[, ent_f := factor(ent, levels = ent_levels)]

# ==============================================================================
# 1. AUDITORIA DE SOPORTE CONJUNTO (30-44 anos en localidades >=100,000 hab.)
# ==============================================================================
sup_dt <- dm[, .(
  n_total            = .N,
  n_upm_total        = uniqueN(upm),
  n_100k             = sum(tam_loc_grp == "100k+"),
  upm_100k           = uniqueN(upm[tam_loc_grp == "100k+"]),
  pct_100k           = round(100 * mean(tam_loc_grp == "100k+"), 1),
  n_med              = sum(tam_loc_grp == "2.5k-99.9k"),
  n_rural            = sum(tam_loc_grp == "Rural (<2.5k)"),
  n_urbano           = sum(urbano_rural == "Urbano"),
  upm_urbano         = uniqueN(upm[urbano_rural == "Urbano"]),
  n_18_29            = sum(edad_grupo == "18-29"),
  n_30_44            = sum(edad_grupo == "30-44"),
  upm_30_44          = uniqueN(upm[edad_grupo == "30-44"]),
  n_45_59            = sum(edad_grupo == "45-59"),
  n_60p              = sum(edad_grupo == "60+"),
  n_joint_100k_30_44   = sum(tam_loc_grp == "100k+" & edad_grupo == "30-44"),
  upm_joint_100k_30_44 = uniqueN(upm[tam_loc_grp == "100k+" & edad_grupo == "30-44"]),
  n_joint_urb_30_44    = sum(urbano_rural == "Urbano" & edad_grupo == "30-44"),
  upm_joint_urb_30_44  = uniqueN(upm[urbano_rural == "Urbano" & edad_grupo == "30-44"]),
  edad_med_pond      = round(weighted.mean(edad_persona, factor), 1)
), by = .(ent, nombre, abrev)]

sup_dt <- merge(
  sup_dt,
  diag_dt[ent != "00", .(ent, status_carga, carga_med_pct, carga_ci_lo_pct, carga_ci_hi_pct)],
  by = "ent",
  all.x = TRUE
)

# Criterio de soporte del perfil conjunto (30-44 en 100k+):
# - Perfil conjunto 100k+ & 30-44: n_total >= 25, n_upm_total >= 15, n_100k >= 10,
#   n_joint_100k_30_44 >= 5 y upm_joint_100k_30_44 >= 5
# - Fallback conjunto Urbano & 30-44: n_total >= 25, n_upm_total >= 15, n_urbano >= 15,
#   n_joint_urb_30_44 >= 5 y upm_joint_urb_30_44 >= 5
sup_dt[, soporte_joint_100k := (
  n_total >= 25L & n_upm_total >= 15L & n_100k >= 10L &
    n_joint_100k_30_44 >= 5L & upm_joint_100k_30_44 >= 5L
)]
sup_dt[, soporte_joint_urb := (
  n_total >= 25L & n_upm_total >= 15L & n_urbano >= 15L &
    n_joint_urb_30_44 >= 5L & upm_joint_urb_30_44 >= 5L
)]

# ==============================================================================
# 2. AJUSTE CUANTILICO CON 500 REPLICAS SUBBOOTSTRAP
# ==============================================================================
fit_rq_replicates <- function(formula_obj, data_dt, W_mat, tau_val, newdata_32, label = "") {
  cat(sprintf("Estimando rq(tau = %.2f) [%s] + %d replicas...\n", tau_val, label, ncol(W_mat)))
  mf <- model.frame(formula_obj, data = data_dt)
  X  <- model.matrix(formula_obj, data = mf)
  y  <- model.response(mf)
  w0 <- data_dt$factor
  X_new <- model.matrix(delete.response(terms(mf)), data = newdata_32)

  fit0 <- suppressWarnings(rq.wfit(X, y, tau = tau_val, weights = w0, method = "fn"))
  coef0 <- fit0$coefficients
  pred0 <- as.numeric(X_new %*% coef0)
  names(pred0) <- as.character(newdata_32$ent_f)

  n_states <- nrow(X_new)
  n_coef   <- length(coef0)
  pred_rep <- matrix(NA_real_, nrow = n_states, ncol = ncol(W_mat))
  coef_rep <- matrix(NA_real_, nrow = n_coef,   ncol = ncol(W_mat))
  rownames(pred_rep) <- as.character(newdata_32$ent_f)
  rownames(coef_rep) <- names(coef0)

  n_fail <- 0L
  for (r in seq_len(ncol(W_mat))) {
    wr <- W_mat[, r]
    keep <- wr > 0
    X_k <- X[keep, , drop = FALSE]
    if (qr(X_k)$rank < ncol(X_k)) {
      n_fail <- n_fail + 1L
      next
    }
    fit_r <- tryCatch(
      suppressWarnings(rq.wfit(X_k, y[keep], tau = tau_val, weights = wr[keep], method = "fn")),
      error = function(e) NULL
    )
    if (is.null(fit_r) || any(!is.finite(fit_r$coefficients))) {
      n_fail <- n_fail + 1L
    } else {
      coef_rep[, r] <- fit_r$coefficients
      pred_rep[, r] <- as.numeric(X_new %*% fit_r$coefficients)
    }
  }

  se_pred <- apply(pred_rep, 1, sd, na.rm = TRUE)
  ci_lo   <- apply(pred_rep, 1, quantile, probs = 0.025, na.rm = TRUE)
  ci_hi   <- apply(pred_rep, 1, quantile, probs = 0.975, na.rm = TRUE)

  coef_dt <- data.table(
    term  = names(coef0),
    est   = round(as.numeric(coef0), 3),
    se    = round(apply(coef_rep, 1, sd, na.rm = TRUE), 3),
    ci_lo = round(apply(coef_rep, 1, quantile, probs = 0.025, na.rm = TRUE), 3),
    ci_hi = round(apply(coef_rep, 1, quantile, probs = 0.975, na.rm = TRUE), 3)
  )

  pred_dt <- data.table(
    ent     = as.character(newdata_32$ent_f),
    pred_pp = round(pred0, 2),
    se_pp   = round(se_pred, 2),
    cv_pct  = round(100 * se_pred / pmax(abs(pred0), 1e-6), 1),
    ci_lo   = round(ci_lo, 2),
    ci_hi   = round(ci_hi, 2)
  )

  list(label = label, tau = tau_val, n_fail = n_fail, coef_dt = coef_dt,
       pred_dt = pred_dt, pred_rep = pred_rep, coef_rep = coef_rep)
}

new_main <- data.table(
  ent_f        = factor(ENTIDADES_CAT$ent, levels = ent_levels),
  edad_grupo   = factor("30-44", levels = levels(dm$edad_grupo)),
  edad_persona = 35,
  tam_loc_grp  = factor("100k+", levels = levels(dm$tam_loc_grp)),
  urbano_rural = factor("Urbano", levels = levels(dm$urbano_rural)),
  sexo_f       = factor("Hombre", levels = levels(dm$sexo_f)),
  educa_grp    = factor("Media superior", levels = levels(dm$educa_grp))
)

f_main_q50 <- carga_pp ~ ent_f + edad_grupo + tam_loc_grp
m_main_q50 <- fit_rq_replicates(f_main_q50, dm, Wm, 0.50, new_main, "Principal Q50 (edad + tam_loc)")
m_spline_q50 <- fit_rq_replicates(carga_pp ~ ent_f + ns(edad_persona, df = 3) + tam_loc_grp, dm, Wm, 0.50, new_main, "Spline edad Q50")
m_ur_q50 <- fit_rq_replicates(carga_pp ~ ent_f + edad_grupo + urbano_rural, dm, Wm, 0.50, new_main, "Fallback urbano/rural Q50")
m_rob_q50 <- fit_rq_replicates(carga_pp ~ ent_f + edad_grupo + tam_loc_grp + sexo_f + educa_grp, dm, Wm, 0.50, new_main, "Robustez + sexo + escolaridad Q50")

idx_s <- which(u_dt$valid_sens == TRUE)
ds <- copy(u_dt[idx_s]); Ws <- W_rep[idx_s, , drop = FALSE]
ds[, carga_sens_pp := 100 * carga_sens]
ds[, edad_grupo := factor(edad_grupo, levels = c("30-44", "18-29", "45-59", "60+"))]
ds[, tam_loc_grp := factor(tam_loc_grp, levels = c("100k+", "2.5k-99.9k", "Rural (<2.5k)"))]
ds[, ent_f := factor(ent, levels = ent_levels)]
m_sens_q50 <- fit_rq_replicates(carga_sens_pp ~ ent_f + edad_grupo + tam_loc_grp, ds, Ws, 0.50, new_main, "Sensibilidad ingreso Q50")

# Evaluacion Q90 (solo diagnostico; descartada de la interfaz si CV/IC son inestables)
m_main_q90 <- fit_rq_replicates(f_main_q50, dm, Wm, 0.90, new_main, "Evaluacion Q90")

# ==============================================================================
# 3. SEMAFORO DE PUBLICACION APLICADO AL INDICADOR AJUSTADO Q50 Y A CONTRASTES
# ==============================================================================
classify_adj_q50 <- function(n_tot, n_upm, n_100k, n_joint, upm_joint, cv_pct) {
  if (is.na(cv_pct) || n_tot < 25L || n_upm < 15L || n_100k < 10L ||
      n_joint < 5L || upm_joint < 5L || cv_pct > 30) {
    return("insuficiente")
  }
  if (n_tot >= 30L && n_upm >= 15L && n_joint >= 8L && upm_joint >= 7L && cv_pct < 15) {
    return("publicable")
  }
  "cautela"
}

comp_states <- merge(
  sup_dt,
  m_main_q50$pred_dt[, .(ent, q50_main = pred_pp, q50_main_se = se_pp, q50_main_cv = cv_pct, q50_main_lo = ci_lo, q50_main_hi = ci_hi)],
  by = "ent"
)
comp_states <- merge(comp_states, m_ur_q50$pred_dt[, .(ent, q50_ur = pred_pp, q50_ur_se = se_pp, q50_ur_cv = cv_pct, q50_ur_lo = ci_lo, q50_ur_hi = ci_hi)], by = "ent")
comp_states <- merge(comp_states, m_rob_q50$pred_dt[, .(ent, q50_rob = pred_pp)], by = "ent")
comp_states <- merge(comp_states, m_main_q90$pred_dt[, .(ent, q90_main = pred_pp, q90_main_cv = cv_pct)], by = "ent")

comp_states[, status_q50_adj := mapply(
  classify_adj_q50,
  n_total, n_upm_total, n_100k, n_joint_100k_30_44, upm_joint_100k_30_44, q50_main_cv
)]

# Estado del fallback urbano/rural (para estados sin soporte 100k+ pero con soporte urbano conjunto)
comp_states[, status_q50_ur := fifelse(
  !soporte_joint_urb | is.na(q50_ur_cv) | q50_ur_cv > 30, "insuficiente",
  fifelse(n_total >= 30L & n_joint_urb_30_44 >= 8L & q50_ur_cv < 15, "publicable", "cautela")
)]

cat("\n=== RESUMEN SEMAFORO INDICADOR AJUSTADO Q50 (perfil 30-44 en 100k+) ===\n")
print(table(comp_states$status_q50_adj))
cat("Entidades SIN soporte conjunto suficiente en 100k+ & 30-44:\n")
print(comp_states[status_q50_adj == "insuficiente", .(ent, abrev, nombre, n_total, n_upm_total, n_100k, n_joint = n_joint_100k_30_44, upm_joint = upm_joint_100k_30_44, q50_main_cv, status_q50_ur)])

# ==============================================================================
# 4. CONTRASTES PAREADOS (496 PARES: OBSERVADOS + AJUSTADOS CON SEMAFORO)
# ==============================================================================
pair_contrast_from_model <- function(mod_obj, entA, entB) {
  pA <- mod_obj$pred_dt[ent == entA, pred_pp]
  pB <- mod_obj$pred_dt[ent == entB, pred_pp]
  dr <- mod_obj$pred_rep[entA, ] - mod_obj$pred_rep[entB, ]
  lo <- unname(quantile(dr, 0.025, na.rm = TRUE))
  hi <- unname(quantile(dr, 0.975, na.rm = TRUE))
  list(
    estA = pA, estB = pB,
    diff = round(pA - pB, 2),
    se   = round(sd(dr, na.rm = TRUE), 2),
    lo   = round(lo, 2),
    hi   = round(hi, 2),
    sig  = (lo > 0 | hi < 0)
  )
}

status_map_adj <- setNames(comp_states$status_q50_adj, comp_states$ent)
status_map_ur  <- setNames(comp_states$status_q50_ur,  comp_states$ent)
status_map_sal <- setNames(diag_dt[ent != "00", status_saldo], diag_dt[ent != "00", ent])

contrastes_export <- list()
n_pairs_adj_pub <- 0L
n_pairs_adj_sig <- 0L

for (k in seq_len(nrow(pairs_dt))) {
  r <- pairs_dt[k]
  eA <- r$ent_a; eB <- r$ent_b
  key <- paste0(eA, "-", eB)

  c_adj <- pair_contrast_from_model(m_main_q50, eA, eB)
  c_ur  <- pair_contrast_from_model(m_ur_q50,   eA, eB)

  pub_obs_renta <- (r$status_renta_a != "insuficiente" & r$status_renta_b != "insuficiente")
  pub_obs_carga <- (r$status_carga_a != "insuficiente" & r$status_carga_b != "insuficiente")
  pub_obs_saldo <- (status_map_sal[[eA]] != "insuficiente" & status_map_sal[[eB]] != "insuficiente")
  pub_adj_q50   <- (status_map_adj[[eA]] != "insuficiente" & status_map_adj[[eB]] != "insuficiente")
  pub_ur_q50    <- (status_map_ur[[eA]]  != "insuficiente" & status_map_ur[[eB]]  != "insuficiente")

  if (pub_adj_q50) {
    n_pairs_adj_pub <- n_pairs_adj_pub + 1L
    if (isTRUE(c_adj$sig)) n_pairs_adj_sig <- n_pairs_adj_sig + 1L
  }

  # Compact array/object structure for lightweight JSON
  contrastes_export[[key]] <- list(
    r = if (pub_obs_renta) list(d = r$diff_renta, lo = r$ci_diff_renta_lo, hi = r$ci_diff_renta_hi, sig = r$sig_renta) else NULL,
    c = if (pub_obs_carga) list(d = r$diff_carga_pp, lo = r$ci_diff_carga_lo, hi = r$ci_diff_carga_hi, sig = r$sig_carga) else NULL,
    s = if (pub_obs_saldo) list(d = r$diff_saldo, lo = r$ci_diff_saldo_lo, hi = r$ci_diff_saldo_hi, sig = r$sig_saldo) else NULL,
    q = if (pub_adj_q50)   list(d = c_adj$diff, lo = c_adj$lo, hi = c_adj$hi, sig = c_adj$sig) else NULL,
    u = if (!pub_adj_q50 && pub_ur_q50) list(d = c_ur$diff, lo = c_ur$lo, hi = c_ur$hi, sig = c_ur$sig) else NULL
  )
}

cat(sprintf("Contrastes ajustados Q50 publicables (ambos con soporte conjunto 100k+ & 30-44): %d / 496 (significativos: %d)\n",
            n_pairs_adj_pub, n_pairs_adj_sig))

# ==============================================================================
# 5. EXPORTAR JSON MAESTRO DE PRODUCCION (SOLO CIFRAS AGREGADAS)
# ==============================================================================
ent_full <- merge(
  diag_dt[ent != "00"],
  comp_states[, .(
    ent, n_100k, upm_100k, pct_100k, n_med, n_rural, n_urbano, upm_urbano,
    n_30_44, upm_30_44, n_joint_100k_30_44, upm_joint_100k_30_44,
    n_joint_urb_30_44, upm_joint_urb_30_44, edad_med_pond,
    q50_main, q50_main_se, q50_main_cv, q50_main_lo, q50_main_hi, status_q50_adj,
    q50_ur, q50_ur_lo, q50_ur_hi, status_q50_ur, q50_rob
  )],
  by = "ent",
  sort = TRUE
)

# Suprimir valor principal cuando status == "insuficiente" en los campos de publicacion
# (se mantienen los conteos muestrales n, n_upm, n_joint, upm_joint para transparencia en la ficha)
entidades_list <- lapply(seq_len(nrow(ent_full)), function(i) {
  x <- ent_full[i]
  list(
    ent = x$ent,
    nombre = x$nombre,
    abrev = x$abrev,
    muestra = list(
      n_total_unip_rent = x$n_unip_rent_total,
      n_multihog_excl   = x$n_multihog_excl,
      n_renta           = x$n_renta,
      n_main            = x$n_main,
      n_ing_cero_excl   = x$n_ing_cero_excl,
      n_upm             = x$n_upm,
      n_est             = x$n_est,
      N_hat             = x$N_hat_main,
      cob_univ_pct      = x$cob_univ_pct,
      n_carga_gt_100    = x$n_carga_gt_100
    ),
    observado = list(
      renta = list(
        status = x$status_renta,
        med    = if (x$status_renta != "insuficiente") x$renta_med else NULL,
        ci_lo  = if (x$status_renta != "insuficiente") x$renta_ci_lo else NULL,
        ci_hi  = if (x$status_renta != "insuficiente") x$renta_ci_hi else NULL,
        cv_eff = x$renta_cv_eff
      ),
      carga = list(
        status = x$status_carga,
        med    = if (x$status_carga != "insuficiente") x$carga_med_pct else NULL,
        ci_lo  = if (x$status_carga != "insuficiente") x$carga_ci_lo_pct else NULL,
        ci_hi  = if (x$status_carga != "insuficiente") x$carga_ci_hi_pct else NULL,
        cv_eff = x$carga_cv_eff,
        sens_med = if (x$status_carga != "insuficiente") x$sens_carga_med_pct else NULL
      ),
      saldo = list(
        status = x$status_saldo,
        med    = if (x$status_saldo != "insuficiente") x$saldo_med else NULL,
        ci_lo  = if (x$status_saldo != "insuficiente") x$saldo_ci_lo else NULL,
        ci_hi  = if (x$status_saldo != "insuficiente") x$saldo_ci_hi else NULL,
        cv_eff = x$saldo_cv_eff
      ),
      p90_carga = list(
        status = x$status_p90,
        val    = if (x$status_p90 != "insuficiente") x$p90_carga_pct else NULL,
        ci_lo  = if (x$status_p90 != "insuficiente") x$p90_ci_lo_pct else NULL,
        ci_hi  = if (x$status_p90 != "insuficiente") x$p90_ci_hi_pct else NULL,
        cv_eff = x$p90_cv_eff
      ),
      renta_rango = list(
        p25 = list(
          status = x$status_renta_p25,
          val    = if (x$status_renta_p25 != "insuficiente") x$renta_p25 else NULL,
          ci_lo  = if (x$status_renta_p25 != "insuficiente") x$renta_p25_ci_lo else NULL,
          ci_hi  = if (x$status_renta_p25 != "insuficiente") x$renta_p25_ci_hi else NULL,
          cv_eff = x$renta_p25_cv_eff
        ),
        p50 = list(
          status = x$status_renta,
          val    = if (x$status_renta != "insuficiente") x$renta_med else NULL,
          ci_lo  = if (x$status_renta != "insuficiente") x$renta_ci_lo else NULL,
          ci_hi  = if (x$status_renta != "insuficiente") x$renta_ci_hi else NULL,
          cv_eff = x$renta_cv_eff
        ),
        p75 = list(
          status = x$status_renta_p75,
          val    = if (x$status_renta_p75 != "insuficiente") x$renta_p75 else NULL,
          ci_lo  = if (x$status_renta_p75 != "insuficiente") x$renta_p75_ci_lo else NULL,
          ci_hi  = if (x$status_renta_p75 != "insuficiente") x$renta_p75_ci_hi else NULL,
          cv_eff = x$renta_p75_cv_eff
        ),
        p99 = list(
          status = x$status_renta_p99,
          val    = if (x$status_renta_p99 != "insuficiente") x$renta_p99 else NULL,
          ci_lo  = if (x$status_renta_p99 != "insuficiente") x$renta_p99_ci_lo else NULL,
          ci_hi  = if (x$status_renta_p99 != "insuficiente") x$renta_p99_ci_hi else NULL,
          cv_rep = x$renta_p99_cv_rep,
          cv_eff = x$renta_p99_cv_eff,
          n_ge   = x$renta_p99_n_ge,
          upm_ge = x$renta_p99_upm_ge,
          n_gt   = x$renta_p99_n_gt,
          n_ties = x$renta_p99_n_ties,
          rep_min = x$renta_p99_rep_min,
          rep_max = x$renta_p99_rep_max
        ),
        rango_central_ok = (x$status_renta_p25 != "insuficiente" && x$status_renta_p75 != "insuficiente")
      )
    ),
    ajustado_q50 = list(
      status = x$status_q50_adj,
      pred   = if (x$status_q50_adj != "insuficiente") x$q50_main else NULL,
      ci_lo  = if (x$status_q50_adj != "insuficiente") x$q50_main_lo else NULL,
      ci_hi  = if (x$status_q50_adj != "insuficiente") x$q50_main_hi else NULL,
      cv_pct = x$q50_main_cv,
      soporte = list(
        n_100k     = x$n_100k,
        upm_100k   = x$upm_100k,
        pct_100k   = x$pct_100k,
        n_30_44    = x$n_30_44,
        upm_30_44  = x$upm_30_44,
        n_joint    = x$n_joint_100k_30_44,
        upm_joint  = x$upm_joint_100k_30_44,
        n_joint_urb   = x$n_joint_urb_30_44,
        upm_joint_urb = x$upm_joint_urb_30_44
      ),
      fallback_urb = list(
        status = x$status_q50_ur,
        pred   = if (x$status_q50_ur != "insuficiente") x$q50_ur else NULL,
        ci_lo  = if (x$status_q50_ur != "insuficiente") x$q50_ur_lo else NULL,
        ci_hi  = if (x$status_q50_ur != "insuficiente") x$q50_ur_hi else NULL
      )
    )
  )
})

nac_row <- diag_dt[ent == "00"]
nacional_obj <- list(
  n_renta = nac_row$n_renta,
  n_main  = nac_row$n_main,
  n_upm   = nac_row$n_upm,
  N_hat_renta = nac_row$N_hat_renta,
  N_hat   = nac_row$N_hat_main,
  renta   = list(med = nac_row$renta_med, ci_lo = nac_row$renta_ci_lo, ci_hi = nac_row$renta_ci_hi),
  renta_rango = list(
    p25 = list(status = nac_row$status_renta_p25, val = nac_row$renta_p25, ci_lo = nac_row$renta_p25_ci_lo, ci_hi = nac_row$renta_p25_ci_hi, cv_eff = nac_row$renta_p25_cv_eff),
    p50 = list(status = nac_row$status_renta,     val = nac_row$renta_med, ci_lo = nac_row$renta_ci_lo,     ci_hi = nac_row$renta_ci_hi,     cv_eff = nac_row$renta_cv_eff),
    p75 = list(status = nac_row$status_renta_p75, val = nac_row$renta_p75, ci_lo = nac_row$renta_p75_ci_lo, ci_hi = nac_row$renta_p75_ci_hi, cv_eff = nac_row$renta_p75_cv_eff),
    p99 = list(
      status  = nac_row$status_renta_p99,
      val     = if (nac_row$status_renta_p99 != "insuficiente") nac_row$renta_p99 else NULL,
      ci_lo   = if (nac_row$status_renta_p99 != "insuficiente") nac_row$renta_p99_ci_lo else NULL,
      ci_hi   = if (nac_row$status_renta_p99 != "insuficiente") nac_row$renta_p99_ci_hi else NULL,
      bw_lo   = nac_row$renta_p99_bw_lo,
      bw_hi   = nac_row$renta_p99_bw_hi,
      cv_rep  = nac_row$renta_p99_cv_rep,
      cv_eff  = nac_row$renta_p99_cv_eff,
      se_500  = nac_row$renta_p99_se,
      se_1000 = nac_row$renta_p99_se_1000,
      n_ge    = nac_row$renta_p99_n_ge,
      upm_ge  = nac_row$renta_p99_upm_ge,
      n_gt    = nac_row$renta_p99_n_gt,
      n_ties  = nac_row$renta_p99_n_ties,
      rep_min = nac_row$renta_p99_rep_min,
      rep_max = nac_row$renta_p99_rep_max,
      n_uniq_rep = nac_row$renta_p99_n_uniq_rep
    )
  ),
  carga  = list(med = nac_row$carga_med_pct, ci_lo = nac_row$carga_ci_lo_pct, ci_hi = nac_row$carga_ci_hi_pct, sens_med = nac_row$sens_carga_med_pct),
  saldo  = list(med = nac_row$saldo_med, ci_lo = nac_row$saldo_ci_lo, ci_hi = nac_row$saldo_ci_hi),
  p90_carga = list(val = nac_row$p90_carga_pct, ci_lo = nac_row$p90_ci_lo_pct, ci_hi = nac_row$p90_ci_hi_pct)
)

# Diagnostico P99 para metodologia.html (Nacional + top 10 estados por muestra)
p99_diag_top <- rbind(
  nac_row[, .(ent, nombre, abrev, n = n_renta, upm = n_upm, p99_status = status_renta_p99,
              n_ge = renta_p99_n_ge, upm_ge = renta_p99_upm_ge, n_gt = renta_p99_n_gt, n_ties = renta_p99_n_ties,
              rep_min = renta_p99_rep_min, rep_max = renta_p99_rep_max, cv_rep = renta_p99_cv_rep, cv_eff = renta_p99_cv_eff)],
  diag_dt[ent != "00"][order(-n_renta)][1:10, .(ent, nombre, abrev, n = n_renta, upm = n_upm, p99_status = status_renta_p99,
              n_ge = renta_p99_n_ge, upm_ge = renta_p99_upm_ge, n_gt = renta_p99_n_gt, n_ties = renta_p99_n_ties,
              rep_min = renta_p99_rep_min, rep_max = renta_p99_rep_max, cv_rep = renta_p99_cv_rep, cv_eff = renta_p99_cv_eff)]
)

# Pares destacados aprobados (pares elegidos despues de explorar los datos)
pares_destacados <- list(
  list(
    id = "qro-mex",
    ent_a = "22",
    ent_b = "15",
    titulo = "Querétaro vs. Estado de México",
    subtitulo = "Par elegido después de explorar los datos · Primero mira cuánto pagaban; ahora mira qué parte del ingreso se les iba",
    texto = paste0(
      "Par elegido después de explorar los datos: en 2024, quienes vivían solos y rentaban una vivienda completa pagaban casi el doble en Querétaro ",
      "($3,800 al mes, IC 95% [$2,500, $4,500]) que en el Estado de México ($2,000, [$1,700, $2,400]; diferencia de +$1,800, IC 95% [+$500, +$2,500]). ",
      "Sin embargo, al mirar qué parte del ingreso en dinero se iba en renta (23.1% vs. 20.5%; diferencia de +2.7 pp, IC 95% [−5.7, +8.8]), ",
      "con esta muestra, la diferencia es incierta. Al comparar perfiles de 30 a 44 años en localidades de 100 mil o más habitantes, ",
      "la brecha estimada se reduce a +0.7 pp (23.4% vs. 22.6%, IC 95% [−4.2, +6.8]): de nuevo, con esta muestra, la diferencia es incierta."
    )
  ),
  list(
    id = "cdmx-qro",
    ent_a = "09",
    ent_b = "22",
    titulo = "Ciudad de México vs. Querétaro",
    subtitulo = "Par elegido después de explorar los datos · Rentas altas cercanas en pesos, pero +10.0 pp más de carga en CDMX",
    texto = paste0(
      "Par elegido después de explorar los datos: aunque las medianas de renta en pesos son las dos más altas del país ($5,000 en CDMX, ",
      "IC 95% [$3,700, $6,000], vs. $3,800 en Querétaro, [$2,500, $4,500]), su brecha de +$1,200 incluye el cero (IC 95% [−$500, +$3,000]): ",
      "en pesos, con esta muestra, la diferencia es incierta. En cambio, qué parte del ingreso se iba en renta sí fue claramente mayor en CDMX: ",
      "33.1% frente a 23.1% (+10.0 pp, IC 95% [+2.2, +16.9]). En la comparación ajustada (30 a 44 años en localidades de 100 mil o más habitantes), ",
      "la diferencia puntual casi no cambia (+9.7 pp: 33.1% vs. 23.4%), pero el intervalo del modelo principal roza el cero (IC 95% [−0.1, +15.1]), ",
      "por lo que en esa especificación con esta muestra, la diferencia es incierta (mientras que en pruebas con edad continua, urbano/rural y controlando sexo y escolaridad se ubica entre +8.5 y +11.1 pp)."
    )
  )
)

# Guardar RDS completo de Etapa 3 y JSON maestro
saveRDS(
  list(
    soporte = sup_dt,
    comp_states = comp_states,
    modelos = list(main_q50 = m_main_q50, spline_q50 = m_spline_q50, ur_q50 = m_ur_q50,
                   rob_q50 = m_rob_q50, sens_q50 = m_sens_q50, main_q90 = m_main_q90),
    n_pairs_adj_pub = n_pairs_adj_pub,
    n_pairs_adj_sig = n_pairs_adj_sig
  ),
  file.path(WORK_DIR, "modelo_cuantilico.rds")
)
fwrite(comp_states, file.path(WORK_DIR, "diagnostico_soporte_y_modelo.csv"))

master_json <- list(
  meta = list(
    titulo = "¿A quién le alcanza para vivir solo?",
    fuente = "INEGI, ENIGH 2024 Nueva Serie (tablas concentradohogar, viviendas, poblacion, noagro y agro)",
    universo = "Hogares de una sola persona que rentan solos una vivienda completa (tot_integ = 1, tenencia = rentada, 1 hogar por vivienda)",
    universo_cobertura = "Retiene 93.9% de la muestra (1,957 de 2,084 hogares unipersonales en viviendas rentadas; 1,953 con ingreso monetario > 0) y 92.8% de los hogares ponderados (1,020,159).",
    ingreso_definicion = "Ingreso corriente monetario mensual = (ing_cor − estim_alqu − remu_espec − transf_hog − trans_inst − autoconsumo/especie efectivo en negocios) / 3.",
    inferencia = "Diseño muestral complejo ENIGH 2024 (est_dis, upm, factor) con 500 réplicas subbootstrap (Rao–Wu–Yue) sobre los 91,414 hogares, validadas contra intervalos beta/Woodruff y 1,000 réplicas.",
    perfil_ajustado = "Persona de 30 a 44 años en localidad de 100,000 habitantes o más (mediana condicional Q50; Q90 condicional descartado por CV mediano de 20% e intervalos inestables).",
    cobertura_semaforo = list(
      obs_renta = as.list(table(ent_full$status_renta)),
      obs_renta_p25 = as.list(table(ent_full$status_renta_p25)),
      obs_renta_p75 = as.list(table(ent_full$status_renta_p75)),
      obs_renta_p99 = as.list(table(ent_full$status_renta_p99)),
      obs_renta_rango_central = sum(ent_full$status_renta_p25 != "insuficiente" & ent_full$status_renta_p75 != "insuficiente"),
      obs_carga = as.list(table(ent_full$status_carga)),
      obs_saldo = as.list(table(ent_full$status_saldo)),
      obs_p90   = as.list(table(ent_full$status_p90)),
      adj_q50   = as.list(table(ent_full$status_q50_adj)),
      adj_q50_pairs_pub = n_pairs_adj_pub
    ),
    covariables_q50 = m_main_q50$coef_dt[!grepl("^ent_f", term)],
    covariables_robustez = m_rob_q50$coef_dt[!grepl("^ent_f", term)],
    estabilidad = diag_json$meta$estabilidad
  ),
  flujo_exclusiones = diag_json$flujo_exclusiones,
  reconciliacion = diag_json$reconciliacion$universo_principal,
  p99_diagnostico_top = p99_diag_top,
  nacional = nacional_obj,
  pares_destacados = pares_destacados,
  entidades = entidades_list,
  contrastes = contrastes_export
)

out_path <- file.path(OUT_DIR, "vivir_solo_enigh2024.json")
write_json(master_json, out_path, auto_unbox = TRUE, null = "null", digits = 2)
cat(sprintf("JSON maestro exportado: %s (%.1f KB)\n", out_path, file.info(out_path)$size / 1024))
cat("03_estimaciones_y_modelo.R completado sin errores.\n")
