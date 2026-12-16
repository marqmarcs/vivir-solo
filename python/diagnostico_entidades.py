"""Diagnóstico estatal ponderado (P25, P50, P75, P90, P99) y verificación."""

import json

import numpy as np
import pandas as pd

from config import ENTIDADES_CAT, N_REPLICATES, OUT_DIR, REP_SEED, WORK_DIR


def wtd_quantile_math(values, weights, probs):
    """Cuantil ponderado compatible con survey::svyquantile(qrule='math')."""
    mask = (~np.isnan(values)) & (~np.isnan(weights)) & (weights > 0)
    if not np.any(mask):
        return np.full(len(probs), np.nan)
    x = values[mask]
    w = weights[mask]
    order = np.argsort(x, kind="mergesort")
    x = x[order]
    w = w[order]
    cw = np.cumsum(w)
    cdf = cw / cw[-1]
    out = np.empty(len(probs), dtype=float)
    for i, p in enumerate(probs):
        idx = int(np.searchsorted(cdf, p - 1e-12, side="left"))
        if idx >= len(x):
            out[i] = x[-1]
        elif abs(cdf[idx] - p) < 1e-12 and idx < len(x) - 1:
            out[i] = 0.5 * (x[idx] + x[idx + 1])
        else:
            out[i] = x[idx]
    return out


def build_subbootstrap_weights(full_df, domain_mask, n_rep, seed):
    """Genera pesos de réplica subbootstrap (Rao-Wu-Yue) sobre diseño completo."""
    rng = np.random.default_rng(seed)
    psu_full = full_df[["est_dis", "upm"]].drop_duplicates().reset_index(
        drop=True
    )
    psu_full["psu_id"] = np.arange(len(psu_full))

    dom_df = full_df.loc[domain_mask, ["est_dis", "upm", "factor"]].copy()
    dom_df = dom_df.merge(psu_full, on=["est_dis", "upm"], how="left")
    n_dom = len(dom_df)
    mult_mat = np.ones((n_dom, n_rep), dtype=float)

    dom_rows = {}
    for pos_row, pid in enumerate(dom_df["psu_id"].to_numpy()):
        dom_rows.setdefault(int(pid), []).append(pos_row)

    for st in dom_df["est_dis"].unique():
        psus_st = psu_full.loc[psu_full["est_dis"] == st, "psu_id"].to_numpy()
        n_h = len(psus_st)
        if n_h <= 1:
            continue
        m_h = n_h - 1
        scale_h = n_h / m_h
        draws = rng.integers(0, n_h, size=(m_h, n_rep))
        for pos_idx, pid in enumerate(psus_st):
            rows = dom_rows.get(int(pid))
            if not rows:
                continue
            counts = np.sum(draws == pos_idx, axis=0) * scale_h
            mult_mat[rows, :] = counts

    return mult_mat * dom_df["factor"].to_numpy()[:, None]


def main():
    """Calcula estimaciones nacionales y valida contra el JSON maestro."""
    base = pd.read_pickle(WORK_DIR / "enigh2024_base_py.pkl")
    dom_mask = base["in_universe"].to_numpy()
    u_df = base.loc[dom_mask].reset_index(drop=True)
    w_rep = build_subbootstrap_weights(base, dom_mask, N_REPLICATES, REP_SEED)

    r_mask = u_df["renta_valida"].to_numpy()
    m_mask = u_df["valid_main"].to_numpy()

    r_q = wtd_quantile_math(
        u_df.loc[r_mask, "renta_mes"].to_numpy(),
        u_df.loc[r_mask, "factor"].to_numpy(),
        [0.25, 0.50, 0.75, 0.99],
    )
    c_q = wtd_quantile_math(
        u_df.loc[m_mask, "carga_renta"].to_numpy(),
        u_df.loc[m_mask, "factor"].to_numpy(),
        [0.50, 0.90],
    )
    s_med = wtd_quantile_math(
        u_df.loc[m_mask, "saldo_post_renta"].to_numpy(),
        u_df.loc[m_mask, "factor"].to_numpy(),
        [0.50],
    )[0]

    with open(OUT_DIR / "vivir_solo_enigh2024.json", encoding="utf-8") as f:
        master = json.load(f)

    nac = master["nacional"]
    assert abs(r_q[1] - nac["renta"]["med"]) < 1e-6
    assert abs(100 * c_q[0] - nac["carga"]["med"]) < 0.05
    assert abs(s_med - nac["saldo"]["med"]) < 1.0
    assert len(ENTIDADES_CAT) == 32
    assert w_rep.shape == (len(u_df), N_REPLICATES)

    print(
        f"[OK] Python PEP 8 reproduce Nacional: renta P25/P50/P75/P99="
        f"{r_q.tolist()}, carga={100 * c_q[0]:.2f}%, saldo={s_med:.0f}"
    )


if __name__ == "__main__":
    main()
