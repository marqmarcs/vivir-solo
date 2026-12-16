# ==============================================================================
# 02_diagnostico_entidades.R — Diagnostico para las 32 entidades + Nacional,
# inferencia compatible con el diseno (subbootstrap + validacion betaWald),
# semaforo de publicacion, sensibilidad de ingreso y contrastes pareados directos
# ==============================================================================

suppressPackageStartupMessages({
  library(data.table)
  library(survey)
  library(jsonlite)
})

source("R/00_config.R")

cat("=== 02_diagnostico_entidades.R: Diseno muestral ENIGH 2024 completo ===\n")

base <- readRDS(file.path(WORK_DIR, "enigh2024_base_full.rds"))
rec_meta <- read_json(file.path(WORK_DIR, "reconciliacion_y_exclusiones.json"), simplifyVector = TRUE)

# Cuantil ponderado exacto compatible con survey::svyquantile(..., qrule = "math")
# (primer valor cuya distribucion acumulada ponderada alcanza o supera p;
#  si coincide exactamente en el umbral, promedio con el siguiente valor distinto)
wtd_quantile_math <- function(x, w, probs = 0.5) {
  ok <- !is.na(x) & !is.na(w) & w > 0
  if (!any(ok)) return(rep(NA_real_, length(probs)))
  x <- x[ok]
  w <- w[ok]
  ord <- order(x)
  x <- x[ord]
  w <- w[ord]
  cw <- cumsum(w)
  tw <- cw[length(cw)]
  if (tw <= 0) return(rep(NA_real_, length(probs)))
  cdf <- cw / tw
  vapply(probs, function(p) {
    idx <- which(cdf >= p - 1e-12)[1L]
    if (is.na(idx)) return(x[length(x)])
    if (abs(cdf[idx] - p) < 1e-12 && idx < length(x)) {
      0.5 * (x[idx] + x[idx + 1L])
    } else {
      x[idx]
    }
  }, numeric(1))
}

# 1. Diseno muestral completo (91,414 hogares)
des_full <- svydesign(
  ids     = ~upm,
  strata  = ~est_dis,
  weights = ~factor,
  data    = base,
  nest    = TRUE
)

# 2. Generador exacto de pesos de replica subbootstrap (Rao-Wu-Yue, m_h = n_h - 1)
#    a nivel UPM sobre el marco COMPLETO de la ENIGH 2024 (todos los estratos y UPM).
#    Es matematicamente identico a survey::as.svrepdesign(..., type = "subbootstrap"),
#    ya que todos los hogares dentro de la misma (est_dis, upm) comparten exactamente
#    el mismo multiplicador de UPM: (n_h / (n_h - 1)) * k_{hj}^{(r)}.
build_subbootstrap_domain_weights <- function(full_dt, domain_idx, R, seed) {
  set.seed(seed)
  # Contar todas las UPM unicas por estrato en el diseno COMPLETO (91,414 hogares)
  psu_full <- unique(full_dt[, .(est_dis, upm)])
  psu_full[, psu_id := .I]
  setkey(psu_full, est_dis, upm)

  dom_dt <- full_dt[domain_idx, .(est_dis, upm, factor)]
  dom_psu_id <- psu_full[dom_dt, on = .(est_dis, upm), psu_id]

  # Solo necesitamos simular los estratos que contienen al menos una UPM del dominio,
  # pero usando el conteo REAL n_h de UPM en toda la ENIGH 2024 para cada estrato.
  strata_needed <- unique(dom_dt$est_dis)
  psu_sub <- psu_full[est_dis %in% strata_needed]
  n_dom <- length(domain_idx)
  mult_mat <- matrix(1.0, nrow = n_dom, ncol = R)

  # Indice rapido de filas del dominio por psu_id
  dom_rows_by_psu <- split(seq_len(n_dom), dom_psu_id)

  for (st in strata_needed) {
    psus_in_st <- psu_sub[est_dis == st, psu_id]
    n_h <- length(psus_in_st)
    if (n_h <= 1L) next
    m_h <- n_h - 1L
    scale_h <- n_h / m_h

    # Posiciones dentro de 1..n_h que realmente tienen hogares en el dominio
    active_pos <- which(as.character(psus_in_st) %in% names(dom_rows_by_psu))
    # Dibujar m_h UPM con reemplazo en cada una de las R replicas
    draws <- matrix(sample.int(n_h, size = m_h * R, replace = TRUE), nrow = m_h, ncol = R)
    for (pos in active_pos) {
      cnt <- colSums(draws == pos)
      w_mult <- cnt * scale_h
      rows_p <- dom_rows_by_psu[[as.character(psus_in_st[pos])]]
      if (length(rows_p) == 1L) {
        mult_mat[rows_p, ] <- w_mult
      } else {
        mult_mat[rows_p, ] <- rep(w_mult, each = length(rows_p))
      }
    }
  }

  # Peso final de analisis en cada replica: factor_i * multiplicador_UPM
  mult_mat * dom_dt$factor
}

idx_univ <- which(base$in_universe == TRUE)
u_dt     <- copy(base[idx_univ])
w_base   <- u_dt$factor

cat(sprintf("Generando %d replicas subbootstrap (diseno ENIGH completo a nivel UPM)...\n", N_REPLICATES))
W_rep <- build_subbootstrap_domain_weights(base, idx_univ, N_REPLICATES, REP_SEED)
stopifnot(nrow(W_rep) == nrow(u_dt), ncol(W_rep) == N_REPLICATES)

# Guardar para Etapa 3 (evita regenerar replicas y garantiza 100% coherencia entre etapas)
saveRDS(
  list(u_dt = u_dt, W_rep = W_rep, seed = REP_SEED, R = N_REPLICATES),
  file.path(WORK_DIR, "universo_y_replicas_500.rds")
)

# 3. Prueba de estabilidad de replicas: R=1,000 con semilla distinta
cat(sprintf("Generando %d replicas adicionales para prueba de estabilidad Monte Carlo...\n", N_REPLICATES_STAB))
W_rep_1000 <- build_subbootstrap_domain_weights(base, idx_univ, N_REPLICATES_STAB, REP_SEED + 1000L)

# Verificacion rapida de que el peso medio de las replicas converge al factor base
max_mean_w_rel <- max(abs(rowMeans(W_rep) - w_base) / w_base)
cat(sprintf("Chequeo pesos de replica (R=%d): max |E[w_rep] - w| / w = %.3f\n", N_REPLICATES, max_mean_w_rel))

# Subdiseno de dominio para validacion analitica betaWald / Woodruff
des_dom_renta <- subset(des_full, in_universe == TRUE & renta_valida == TRUE)
des_dom_main  <- subset(des_full, valid_main == TRUE)

# Verificar correspondencia exacta entre wtd_quantile_math y survey::svyquantile(qrule="math")
svy_nat_check <- svyquantile(~carga_renta, des_dom_main, quantiles = c(0.5, 0.9),
                             interval.type = "beta", qrule = "math")$carga_renta
fast_nat_check <- wtd_quantile_math(u_dt[valid_main == TRUE, carga_renta],
                                    u_dt[valid_main == TRUE, factor], c(0.5, 0.9))
cat(sprintf("Chequeo wtd_quantile_math vs svyquantile Nacional: diff Q50 = %.2e | diff Q90 = %.2e\n",
            abs(svy_nat_check[1, "quantile"] - fast_nat_check[1]),
            abs(svy_nat_check[2, "quantile"] - fast_nat_check[2])))

# 4. Funcion para estimar un cuantil (puntual + replicas + betaWald + estabilidad R=1000)
eval_domain_quantile <- function(rows_idx, x_vec, prob, des_dom_obj, var_formula, W_500, W_1000) {
  xv <- x_vec[rows_idx]
  wv <- w_base[rows_idx]
  est <- wtd_quantile_math(xv, wv, prob)

  # 500 replicas
  reps_500 <- vapply(seq_len(ncol(W_500)), function(r) {
    wtd_quantile_math(xv, W_500[rows_idx, r], prob)
  }, numeric(1))
  se_500 <- stats::sd(reps_500, na.rm = TRUE)
  ci_p_lo <- unname(stats::quantile(reps_500, 0.025, na.rm = TRUE))
  ci_p_hi <- unname(stats::quantile(reps_500, 0.975, na.rm = TRUE))
  ci_n_lo <- est - 1.96 * se_500
  ci_n_hi <- est + 1.96 * se_500

  # 1000 replicas (estabilidad Monte Carlo)
  reps_1000 <- vapply(seq_len(ncol(W_1000)), function(r) {
    wtd_quantile_math(xv, W_1000[rows_idx, r], prob)
  }, numeric(1))
  se_1000 <- stats::sd(reps_1000, na.rm = TRUE)

  # Validacion analitica betaWald / Woodruff
  bw <- tryCatch({
    q_res <- svyquantile(var_formula, des_dom_obj, quantiles = prob,
                         interval.type = "beta", qrule = "math")[[1]]
    list(
      est = unname(q_res[1, "quantile"]),
      lo  = unname(q_res[1, "ci.2.5"]),
      hi  = unname(q_res[1, "ci.97.5"]),
      se  = unname(q_res[1, "se"])
    )
  }, error = function(e) list(est = NA_real_, lo = NA_real_, hi = NA_real_, se = NA_real_))

  cv_rep <- if (!is.na(est) && abs(est) > 1e-9) se_500 / abs(est) else NA_real_
  se_bw_eff <- if (!is.na(bw$lo) && !is.na(bw$hi)) (bw$hi - bw$lo) / (2 * 1.96) else NA_real_
  cv_bw  <- if (!is.na(est) && abs(est) > 1e-9 && !is.na(se_bw_eff)) se_bw_eff / abs(est) else NA_real_

  # CV conservador: si hay empates en montos redondos (se_500 ~ 0), usa el mayor entre cv_rep y cv_bw
  cv_eff <- if (is.na(cv_rep)) cv_bw else if (is.na(cv_bw)) cv_rep else max(cv_rep, cv_bw)

  list(
    est = est,
    se_rep = se_500,
    se_rep_1000 = se_1000,
    cv_rep = cv_rep,
    cv_bw = cv_bw,
    cv_eff = cv_eff,
    ci_lo = ci_p_lo,
    ci_hi = ci_p_hi,
    ci_norm_lo = ci_n_lo,
    ci_norm_hi = ci_n_hi,
    bw_lo = bw$lo,
    bw_hi = bw$hi,
    reps = reps_500
  )
}

classify_pub <- function(n, n_upm, cv_eff, kind = c("median", "p90")) {
  kind <- match.arg(kind)
  r <- PUB_RULES[[kind]]
  if (is.na(cv_eff) || n < r$caut_n_min || n_upm < r$caut_upm_min || cv_eff > r$caut_cv_max) {
    return("insuficiente")
  }
  if (n >= r$pub_n_min && n_upm >= r$pub_upm_min && cv_eff < r$pub_cv_max) {
    return("publicable")
  }
  "cautela"
}

classify_p99 <- function(n_ge, upm_ge, n_gt, cv_eff) {
  r <- PUB_RULES$p99
  if (is.na(cv_eff) || n_ge < r$caut_tail_n_min || upm_ge < r$caut_tail_upm_min ||
      n_gt < r$caut_gt_min || cv_eff > r$caut_cv_max) {
    return("insuficiente")
  }
  if (n_ge >= r$pub_tail_n_min && upm_ge >= r$pub_tail_upm_min &&
      n_gt >= r$pub_gt_min && cv_eff < r$pub_cv_max) {
    return("publicable")
  }
  "cautela"
}

# 5. Loop sobre Nacional + 32 entidades
cat("Calculando estadisticas, IC95 (subbootstrap + betaWald) y semaforo para 32 entidades + Nacional...\n")

domains <- rbind(
  data.table(ent = "00", nombre = "Nacional", abrev = "NAC"),
  ENTIDADES_CAT
)

diag_list <- vector("list", nrow(domains))
reps_store <- list(
  renta = matrix(NA_real_, nrow = nrow(domains), ncol = N_REPLICATES),
  carga = matrix(NA_real_, nrow = nrow(domains), ncol = N_REPLICATES),
  saldo = matrix(NA_real_, nrow = nrow(domains), ncol = N_REPLICATES),
  p90   = matrix(NA_real_, nrow = nrow(domains), ncol = N_REPLICATES)
)
rownames(reps_store$renta) <- domains$ent
rownames(reps_store$carga) <- domains$ent
rownames(reps_store$saldo) <- domains$ent
rownames(reps_store$p90)   <- domains$ent

for (k in seq_len(nrow(domains))) {
  e_code <- domains$ent[k]
  e_nom  <- domains$nombre[k]
  e_abr  <- domains$abrev[k]

  if (e_code == "00") {
    idx_r <- which(u_dt$renta_valida == TRUE)
    idx_m <- which(u_dt$valid_main == TRUE)
    idx_s <- which(u_dt$valid_sens == TRUE)
    d_r   <- des_dom_renta
    d_m   <- des_dom_main
    sub_all_ent <- base[in_univ_amplio == TRUE]
    sub_pri_ent <- u_dt
  } else {
    idx_r <- which(u_dt$ent == e_code & u_dt$renta_valida == TRUE)
    idx_m <- which(u_dt$ent == e_code & u_dt$valid_main == TRUE)
    idx_s <- which(u_dt$ent == e_code & u_dt$valid_sens == TRUE)
    d_r   <- subset(des_dom_renta, ent == e_code)
    d_m   <- subset(des_dom_main,  ent == e_code)
    sub_all_ent <- base[in_univ_amplio == TRUE & ent == e_code]
    sub_pri_ent <- u_dt[ent == e_code]
  }

  n_r   <- length(idx_r)
  n_m   <- length(idx_m)
  upm_r <- uniqueN(u_dt$upm[idx_r])
  upm_m <- uniqueN(u_dt$upm[idx_m])
  est_m <- uniqueN(u_dt$est_dis[idx_m])
  N_r   <- sum(u_dt$factor[idx_r])
  N_m   <- sum(u_dt$factor[idx_m])

  q_renta <- eval_domain_quantile(idx_r, u_dt$renta_mes,        0.50, d_r, ~renta_mes,        W_rep, W_rep_1000)
  q_r_p25 <- eval_domain_quantile(idx_r, u_dt$renta_mes,        0.25, d_r, ~renta_mes,        W_rep, W_rep_1000)
  q_r_p75 <- eval_domain_quantile(idx_r, u_dt$renta_mes,        0.75, d_r, ~renta_mes,        W_rep, W_rep_1000)
  q_r_p99 <- eval_domain_quantile(idx_r, u_dt$renta_mes,        0.99, d_r, ~renta_mes,        W_rep, W_rep_1000)
  q_carga <- eval_domain_quantile(idx_m, u_dt$carga_renta,      0.50, d_m, ~carga_renta,      W_rep, W_rep_1000)
  q_saldo <- eval_domain_quantile(idx_m, u_dt$saldo_post_renta, 0.50, d_m, ~saldo_post_renta, W_rep, W_rep_1000)
  q_p90   <- eval_domain_quantile(idx_m, u_dt$carga_renta,      0.90, d_m, ~carga_renta,      W_rep, W_rep_1000)

  # Diagnostico de cola extrema para P99 de renta
  xv_r <- u_dt$renta_mes[idx_r]
  upmv_r <- u_dt$upm[idx_r]
  p99_val <- q_r_p99$est
  n_ge_p99   <- sum(xv_r >= p99_val)
  upm_ge_p99 <- uniqueN(upmv_r[xv_r >= p99_val])
  n_gt_p99   <- sum(xv_r > p99_val)
  n_ties_p99 <- sum(xv_r == p99_val)

  reps_store$renta[k, ] <- q_renta$reps
  reps_store$carga[k, ] <- q_carga$reps
  reps_store$saldo[k, ] <- q_saldo$reps
  reps_store$p90[k, ]   <- q_p90$reps

  # Sensibilidad con ingreso sin alquiler imputado
  sens_carga_med <- wtd_quantile_math(u_dt$carga_sens[idx_s], u_dt$factor[idx_s], 0.50)
  sens_saldo_med <- wtd_quantile_math(u_dt$saldo_sens[idx_s], u_dt$factor[idx_s], 0.50)

  # Semaforo independiente por indicador y percentil
  st_renta <- classify_pub(n_r, upm_r, q_renta$cv_eff, "median")
  st_r_p25 <- classify_pub(n_r, upm_r, q_r_p25$cv_eff, "median")
  st_r_p75 <- classify_pub(n_r, upm_r, q_r_p75$cv_eff, "median")
  st_r_p99 <- classify_p99(n_ge_p99, upm_ge_p99, n_gt_p99, q_r_p99$cv_eff)
  st_carga <- classify_pub(n_m, upm_m, q_carga$cv_eff, "median")
  st_saldo <- classify_pub(n_m, upm_m, q_saldo$cv_eff, "median")
  st_p90   <- classify_pub(n_m, upm_m, q_p90$cv_eff,   "p90")

  diag_list[[k]] <- data.table(
    ent = e_code,
    nombre = e_nom,
    abrev = e_abr,
    n_unip_rent_total = nrow(sub_all_ent),
    n_multihog_excl = nrow(sub_all_ent) - nrow(sub_pri_ent),
    n_renta = n_r,
    n_main = n_m,
    n_ing_cero_excl = n_r - n_m,
    n_upm = upm_m,
    n_est = est_m,
    N_hat_renta = N_r,
    N_hat_main = N_m,
    cob_univ_pct = round(100 * nrow(sub_pri_ent) / max(1L, nrow(sub_all_ent)), 1),
    n_carga_gt_100 = sum(u_dt$carga_renta[idx_m] > 1),

    renta_med = round(q_renta$est, 1),
    renta_se = round(q_renta$se_rep, 1),
    renta_se_1000 = round(q_renta$se_rep_1000, 1),
    renta_cv_rep = round(100 * q_renta$cv_rep, 1),
    renta_cv_eff = round(100 * q_renta$cv_eff, 1),
    renta_ci_lo = round(q_renta$ci_lo, 1),
    renta_ci_hi = round(q_renta$ci_hi, 1),
    renta_bw_lo = round(q_renta$bw_lo, 1),
    renta_bw_hi = round(q_renta$bw_hi, 1),
    status_renta = st_renta,

    renta_p25 = round(q_r_p25$est, 1),
    renta_p25_ci_lo = round(q_r_p25$ci_lo, 1),
    renta_p25_ci_hi = round(q_r_p25$ci_hi, 1),
    renta_p25_cv_eff = round(100 * q_r_p25$cv_eff, 1),
    status_renta_p25 = st_r_p25,

    renta_p75 = round(q_r_p75$est, 1),
    renta_p75_ci_lo = round(q_r_p75$ci_lo, 1),
    renta_p75_ci_hi = round(q_r_p75$ci_hi, 1),
    renta_p75_cv_eff = round(100 * q_r_p75$cv_eff, 1),
    status_renta_p75 = st_r_p75,

    renta_p99 = round(q_r_p99$est, 1),
    renta_p99_se = round(q_r_p99$se_rep, 1),
    renta_p99_se_1000 = round(q_r_p99$se_rep_1000, 1),
    renta_p99_cv_rep = round(100 * q_r_p99$cv_rep, 1),
    renta_p99_cv_eff = round(100 * q_r_p99$cv_eff, 1),
    renta_p99_ci_lo = round(q_r_p99$ci_lo, 1),
    renta_p99_ci_hi = round(q_r_p99$ci_hi, 1),
    renta_p99_bw_lo = round(q_r_p99$bw_lo, 1),
    renta_p99_bw_hi = round(q_r_p99$bw_hi, 1),
    renta_p99_rep_min = round(min(q_r_p99$reps, na.rm = TRUE), 1),
    renta_p99_rep_max = round(max(q_r_p99$reps, na.rm = TRUE), 1),
    renta_p99_n_uniq_rep = uniqueN(q_r_p99$reps),
    renta_p99_n_ge = n_ge_p99,
    renta_p99_upm_ge = upm_ge_p99,
    renta_p99_n_gt = n_gt_p99,
    renta_p99_n_ties = n_ties_p99,
    status_renta_p99 = st_r_p99,

    carga_med_pct = round(100 * q_carga$est, 2),
    carga_se_pp = round(100 * q_carga$se_rep, 2),
    carga_se_1000_pp = round(100 * q_carga$se_rep_1000, 2),
    carga_cv_rep = round(100 * q_carga$cv_rep, 1),
    carga_cv_eff = round(100 * q_carga$cv_eff, 1),
    carga_ci_lo_pct = round(100 * q_carga$ci_lo, 2),
    carga_ci_hi_pct = round(100 * q_carga$ci_hi, 2),
    carga_bw_lo_pct = round(100 * q_carga$bw_lo, 2),
    carga_bw_hi_pct = round(100 * q_carga$bw_hi, 2),
    status_carga = st_carga,

    saldo_med = round(q_saldo$est, 0),
    saldo_se = round(q_saldo$se_rep, 0),
    saldo_se_1000 = round(q_saldo$se_rep_1000, 0),
    saldo_cv_rep = round(100 * q_saldo$cv_rep, 1),
    saldo_cv_eff = round(100 * q_saldo$cv_eff, 1),
    saldo_ci_lo = round(q_saldo$ci_lo, 0),
    saldo_ci_hi = round(q_saldo$ci_hi, 0),
    saldo_bw_lo = round(q_saldo$bw_lo, 0),
    saldo_bw_hi = round(q_saldo$bw_hi, 0),
    status_saldo = st_saldo,

    p90_carga_pct = round(100 * q_p90$est, 2),
    p90_se_pp = round(100 * q_p90$se_rep, 2),
    p90_cv_rep = round(100 * q_p90$cv_rep, 1),
    p90_cv_eff = round(100 * q_p90$cv_eff, 1),
    p90_ci_lo_pct = round(100 * q_p90$ci_lo, 2),
    p90_ci_hi_pct = round(100 * q_p90$ci_hi, 2),
    p90_bw_lo_pct = round(100 * q_p90$bw_lo, 2),
    p90_bw_hi_pct = round(100 * q_p90$bw_hi, 2),
    status_p90 = st_p90,

    sens_carga_med_pct = round(100 * sens_carga_med, 2),
    diff_sens_carga_pp = round(100 * (q_carga$est - sens_carga_med), 2),
    sens_saldo_med = round(sens_saldo_med, 0)
  )
}

diag_dt <- rbindlist(diag_list)
diag_states <- diag_dt[ent != "00"]

# Resumen de estabilidad R=500 vs R=1000 y correlacion de sensibilidad
stab_summary <- list(
  carga_se_rel_diff_median_pct = round(100 * median(abs(diag_states$carga_se_pp - diag_states$carga_se_1000_pp) / pmax(diag_states$carga_se_1000_pp, 1e-6)), 2),
  saldo_se_rel_diff_median_pct = round(100 * median(abs(diag_states$saldo_se - diag_states$saldo_se_1000) / pmax(diag_states$saldo_se_1000, 1e-6)), 2),
  renta_se_rel_diff_median_pct = round(100 * median(abs(diag_states$renta_se - diag_states$renta_se_1000) / pmax(diag_states$renta_se_1000, 1e-6), na.rm = TRUE), 2),
  spearman_carga_main_vs_sens_32 = round(cor(diag_states$carga_med_pct, diag_states$sens_carga_med_pct, method = "spearman"), 4),
  spearman_carga_main_vs_sens_pub = round(cor(
    diag_states[status_carga != "insuficiente", carga_med_pct],
    diag_states[status_carga != "insuficiente", sens_carga_med_pct],
    method = "spearman"
  ), 4),
  spearman_renta_vs_carga_pub = round(cor(
    diag_states[status_renta != "insuficiente" & status_carga != "insuficiente", renta_med],
    diag_states[status_renta != "insuficiente" & status_carga != "insuficiente", carga_med_pct],
    method = "spearman"
  ), 4)
)

# 6. Matriz completa de contrastes pareados directos (496 pares x 3 indicadores)
cat("Calculando contrastes pareados directos sobre 500 replicas para los 496 pares de entidades...\n")

pairs_list <- vector("list", 32L * 31L / 2L)
p_idx <- 0L
for (i in 2:32) {
  for (j in (i + 1L):33) {
    p_idx <- p_idx + 1L
    eA <- domains$ent[i]; eB <- domains$ent[j]
    rowA <- diag_dt[i];   rowB <- diag_dt[j]

    # Renta A - B
    d_r_rep <- reps_store$renta[i, ] - reps_store$renta[j, ]
    d_r_est <- rowA$renta_med - rowB$renta_med
    d_r_se  <- sd(d_r_rep, na.rm = TRUE)
    d_r_lo  <- unname(quantile(d_r_rep, 0.025, na.rm = TRUE))
    d_r_hi  <- unname(quantile(d_r_rep, 0.975, na.rm = TRUE))

    # Carga A - B (en pp)
    d_c_rep <- 100 * (reps_store$carga[i, ] - reps_store$carga[j, ])
    d_c_est <- rowA$carga_med_pct - rowB$carga_med_pct
    d_c_se  <- sd(d_c_rep, na.rm = TRUE)
    d_c_lo  <- unname(quantile(d_c_rep, 0.025, na.rm = TRUE))
    d_c_hi  <- unname(quantile(d_c_rep, 0.975, na.rm = TRUE))

    # Saldo A - B
    d_s_rep <- reps_store$saldo[i, ] - reps_store$saldo[j, ]
    d_s_est <- rowA$saldo_med - rowB$saldo_med
    d_s_se  <- sd(d_s_rep, na.rm = TRUE)
    d_s_lo  <- unname(quantile(d_s_rep, 0.025, na.rm = TRUE))
    d_s_hi  <- unname(quantile(d_s_rep, 0.975, na.rm = TRUE))

    pairs_list[[p_idx]] <- data.table(
      ent_a = eA, nombre_a = rowA$nombre, status_renta_a = rowA$status_renta, status_carga_a = rowA$status_carga,
      ent_b = eB, nombre_b = rowB$nombre, status_renta_b = rowB$status_renta, status_carga_b = rowB$status_carga,
      renta_a = rowA$renta_med, renta_b = rowB$renta_med,
      diff_renta = round(d_r_est, 1), se_diff_renta = round(d_r_se, 1),
      ci_diff_renta_lo = round(d_r_lo, 1), ci_diff_renta_hi = round(d_r_hi, 1),
      sig_renta = (d_r_lo > 0 | d_r_hi < 0),

      carga_a = rowA$carga_med_pct, carga_b = rowB$carga_med_pct,
      diff_carga_pp = round(d_c_est, 2), se_diff_carga_pp = round(d_c_se, 2),
      ci_diff_carga_lo = round(d_c_lo, 2), ci_diff_carga_hi = round(d_c_hi, 2),
      sig_carga = (d_c_lo > 0 | d_c_hi < 0),

      saldo_a = rowA$saldo_med, saldo_b = rowB$saldo_med,
      diff_saldo = round(d_s_est, 0), se_diff_saldo = round(d_s_se, 0),
      ci_diff_saldo_lo = round(d_s_lo, 0), ci_diff_saldo_hi = round(d_s_hi, 0),
      sig_saldo = (d_s_lo > 0 | d_s_hi < 0)
    )
  }
}
pairs_dt <- rbindlist(pairs_list)

# 7. Identificar mejores pares editoriales (ambos al menos 'cautela', preferentemente ambos 'publicable')
pairs_ok <- pairs_dt[
  status_renta_a != "insuficiente" & status_renta_b != "insuficiente" &
  status_carga_a != "insuficiente" & status_carga_b != "insuficiente"
]

# Tipo 1: Inversion estricta significativa (uno paga significativamente mas en pesos, el otro tiene carga significativamente mayor)
rev_strict <- pairs_ok[sig_renta == TRUE & sig_carga == TRUE & (diff_renta * diff_carga_pp < 0)]

# Tipo 2: Uno paga significativamente MAS en pesos, pero su carga NO es mayor (o es menor)
more_pesos_not_higher_burden <- pairs_ok[
  sig_renta == TRUE & ((diff_renta > 0 & diff_carga_pp <= 0) | (diff_renta < 0 & diff_carga_pp >= 0))
][order(-abs(diff_renta), abs(diff_carga_pp))]

# Tipo 3: Pagan renta similar (diff_renta no sig y |diff_renta| <= 500) pero la carga difiere SIGNIFICATIVAMENTE
same_pesos_diff_burden <- pairs_ok[
  sig_renta == FALSE & abs(diff_renta) <= 500 & sig_carga == TRUE
][order(-abs(diff_carga_pp))]

# Tipo 4: Ambos con estatus 'publicable' en renta y carga, ordenados por divergencia entre pesos y carga
pairs_pub_both <- pairs_ok[
  status_renta_a == "publicable" & status_renta_b == "publicable" &
  status_carga_a == "publicable" & status_carga_b == "publicable"
]
rev_strict_pub <- pairs_pub_both[sig_renta == TRUE & sig_carga == TRUE & (diff_renta * diff_carga_pp < 0)]
same_pesos_diff_burden_pub <- pairs_pub_both[
  sig_renta == FALSE & abs(diff_renta) <= 500 & sig_carga == TRUE
][order(-abs(diff_carga_pp))]
more_pesos_less_burden_pub <- pairs_pub_both[
  sig_renta == TRUE & (diff_renta * diff_carga_pp < 0)
][order(-abs(diff_carga_pp), -abs(diff_renta))]

# Guardar salidas
fwrite(diag_dt, file.path(WORK_DIR, "diagnostico_32_entidades.csv"))
saveRDS(pairs_dt, file.path(WORK_DIR, "contrastes_pareados.rds"))
saveRDS(reps_store, file.path(WORK_DIR, "replicas_cuantiles_entidades.rds"))

write_json(
  list(
    meta = list(
      fuente = "INEGI, ENIGH 2024 Nueva Serie",
      universo = "Viviendas particulares rentadas ocupadas por un solo hogar de una persona (tot_integ == 1, tenencia == '1', tot_hog == 1)",
      n_replicas = N_REPLICATES,
      seed = REP_SEED,
      pub_rules = PUB_RULES,
      estabilidad = stab_summary
    ),
    reconciliacion = rec_meta$reconciliacion,
    flujo_exclusiones = rec_meta$flujo_exclusiones,
    cargas_mayores_100 = rec_meta$cargas_mayores_100,
    entidades = diag_dt
  ),
  file.path(OUT_DIR, "diagnostico_entidades.json"),
  pretty = TRUE,
  auto_unbox = TRUE
)

# Impresion limpia en consola para revision
cat("\n=== RESUMEN SEMAFORO POR INDICADOR (32 ENTIDADES) ===\n")
cat("Mediana renta: "); print(table(diag_states$status_renta))
cat("Mediana carga: "); print(table(diag_states$status_carga))
cat("Mediana saldo: "); print(table(diag_states$status_saldo))
cat("P90 carga:     "); print(table(diag_states$status_p90))

cat("\n=== ESTABILIDAD Y SENSIBILIDAD ===\n")
print(stab_summary)

cat("\n=== NACIONAL ===\n")
print(diag_dt[ent == "00", .(ent, nombre, n_main, n_upm, N_hat_main, renta_med, renta_ci_lo, renta_ci_hi,
                              carga_med_pct, carga_ci_lo_pct, carga_ci_hi_pct,
                              saldo_med, saldo_ci_lo, saldo_ci_hi,
                              p90_carga_pct, p90_ci_lo_pct, p90_ci_hi_pct, sens_carga_med_pct)])

cat("\n=== TABLA DE LAS 32 ENTIDADES (ordenada por carga_med_pct desc) ===\n")
print(diag_states[order(-carga_med_pct), .(
  ent, abrev, n = n_main, upm = n_upm, N_hat = N_hat_main,
  renta = renta_med, r_st = substr(status_renta, 1, 3),
  carga = carga_med_pct, c_ci = sprintf("[%.1f,%.1f]", carga_ci_lo_pct, carga_ci_hi_pct), c_st = substr(status_carga, 1, 3),
  saldo = saldo_med, s_st = substr(status_saldo, 1, 3),
  p90 = p90_carga_pct, p90_st = substr(status_p90, 1, 3),
  sens_c = sens_carga_med_pct
)], nrows = 35)

cat("\n=== PARES CANDIDATOS: INVERSION ESTRICTA SIGNIFICATIVA (ambos publicables/cautela) ===\n")
cat("Total pares inversion estricta (ok):", nrow(rev_strict), "| ambos publicables:", nrow(rev_strict_pub), "\n")
if (nrow(rev_strict) > 0) {
  print(rev_strict[order(-abs(diff_carga_pp))][1:min(15, .N), .(
    nombre_a, nombre_b, renta_a, renta_b, diff_renta, ci_diff_renta_lo, ci_diff_renta_hi,
    carga_a, carga_b, diff_carga_pp, ci_diff_carga_lo, ci_diff_carga_hi, status_renta_a, status_renta_b, status_carga_a, status_carga_b
  )])
}

cat("\n=== PARES CANDIDATOS: MISMA RENTA (~<=500) PERO CARGA SIGNIFICATIVAMENTE DISTINTA (ambos publicables) ===\n")
cat("Total pares (ambos publicables):", nrow(same_pesos_diff_burden_pub), "\n")
if (nrow(same_pesos_diff_burden_pub) > 0) {
  print(same_pesos_diff_burden_pub[1:min(15, .N), .(
    nombre_a, nombre_b, renta_a, renta_b, diff_renta, ci_diff_renta_lo, ci_diff_renta_hi,
    carga_a, carga_b, diff_carga_pp, ci_diff_carga_lo, ci_diff_carga_hi, saldo_a, saldo_b, diff_saldo
  )])
}

cat("\n=== PARES CANDIDATOS: MAS PESOS SIGNIFICATIVAMENTE CON CARGA MENOR (ambos publicables) ===\n")
cat("Total pares:", nrow(more_pesos_less_burden_pub), "\n")
if (nrow(more_pesos_less_burden_pub) > 0) {
  print(more_pesos_less_burden_pub[1:min(15, .N), .(
    nombre_a, nombre_b, renta_a, renta_b, diff_renta, ci_diff_renta_lo, ci_diff_renta_hi,
    carga_a, carga_b, diff_carga_pp, ci_diff_carga_lo, ci_diff_carga_hi, sig_carga, saldo_a, saldo_b
  )])
}

cat("02_diagnostico_entidades.R completado sin errores.\n")
