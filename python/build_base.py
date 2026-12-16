"""Construcción de base hogar, reconciliación de ingreso y exclusiones."""

import json

import numpy as np
import pandas as pd

from config import ENTIDADES_CAT, WORK_DIR, read_enigh_zip


def _reconcile_business(df):
    """Calcula el descuento no monetario efectivo por negocio sin duplicar."""
    cols = ["ventas_tri", "auto_tri", "otros_tri", "gasto_tri", "ero_tri",
            "ing_tri"]
    for col in cols:
        df[col] = pd.to_numeric(df[col], errors="coerce").fillna(0.0)
    ing_pos = np.maximum(df["ing_tri"].to_numpy(), 0.0)
    auto_eff = np.minimum(ing_pos, df["auto_tri"].to_numpy())
    rem = np.maximum(ing_pos - auto_eff, 0.0)
    otros_eff = np.minimum(rem, df["otros_tri"].to_numpy())
    df["auto_eff"] = auto_eff
    df["otros_eff"] = otros_eff
    df["nmon_eff"] = auto_eff + otros_eff
    return df.groupby(["folioviv", "foliohog"], as_index=False).agg(
        ing_tri=("ing_tri", "sum"),
        auto_eff=("auto_eff", "sum"),
        otros_eff=("otros_eff", "sum"),
        nmon_eff=("nmon_eff", "sum"),
    )


def main():
    """Ejecuta la construcción de la base y audita las exclusiones."""
    print("=== build_base.py: Lectura de microdatos ENIGH 2024 ===")
    ch_dtypes = {
        "folioviv": str, "foliohog": str, "ubica_geo": str, "tam_loc": str,
        "est_socio": str, "est_dis": str, "upm": str, "clase_hog": str,
        "sexo_jefe": str, "educa_jefe": str,
    }
    ch = read_enigh_zip(
        "enigh2024_ns_concentradohogar_csv.zip",
        "concentradohogar.csv",
        dtype=ch_dtypes,
    )

    viv = read_enigh_zip(
        "enigh2024_ns_viviendas_csv.zip",
        "viviendas.csv",
        dtype={"folioviv": str, "tenencia": str},
        usecols=["folioviv", "tenencia", "renta", "tot_hog"],
    )

    noagro = read_enigh_zip(
        "enigh2024_ns_noagro_csv.zip",
        "noagro.csv",
        dtype={"folioviv": str, "foliohog": str},
        usecols=["folioviv", "foliohog", "ventas_tri", "auto_tri",
                 "otros_tri", "gasto_tri", "ero_tri", "ing_tri"],
    )
    agro = read_enigh_zip(
        "enigh2024_ns_agro_csv.zip",
        "agro.csv",
        dtype={"folioviv": str, "foliohog": str},
        usecols=["folioviv", "foliohog", "ventas_tri", "auto_tri",
                 "otros_tri", "gasto_tri", "ero_tri", "ing_tri"],
    )

    noag_hh = _reconcile_business(noagro).rename(columns={
        "ing_tri": "noag_ing_tri",
        "auto_eff": "noag_auto_eff",
        "otros_eff": "noag_otros_eff",
        "nmon_eff": "noag_nmon_eff",
    })
    ag_hh = _reconcile_business(agro).rename(columns={
        "ing_tri": "agro_ing_tri",
        "auto_eff": "agro_auto_eff",
        "otros_eff": "agro_otros_eff",
        "nmon_eff": "agro_nmon_eff",
    })

    base = ch.merge(viv, on="folioviv", how="left")
    base = base.merge(noag_hh, on=["folioviv", "foliohog"], how="left")
    base = base.merge(ag_hh, on=["folioviv", "foliohog"], how="left")

    fill_zero = [
        "noag_ing_tri", "noag_auto_eff", "noag_otros_eff", "noag_nmon_eff",
        "agro_ing_tri", "agro_auto_eff", "agro_otros_eff", "agro_nmon_eff",
    ]
    for col in fill_zero:
        base[col] = base[col].fillna(0.0)

    base["n_hog_ch"] = base.groupby("folioviv")["foliohog"].transform("count")
    base["ent"] = base["ubica_geo"].str.slice(0, 2)
    cat_df = pd.DataFrame(ENTIDADES_CAT, columns=["ent", "nombre", "abrev"])
    base = base.merge(cat_df, on="ent", how="left")
    base["renta_num"] = pd.to_numeric(base["renta"], errors="coerce")

    base["neg_nmon_eff_tri"] = base["noag_nmon_eff"] + base["agro_nmon_eff"]
    base["no_mon_total_tri"] = (
        base["estim_alqu"] + base["remu_espec"] + base["transf_hog"]
        + base["trans_inst"] + base["neg_nmon_eff_tri"]
    )
    base["ing_mon_trim"] = base["ing_cor"] - base["no_mon_total_tri"]
    base["ing_mon_mes"] = base["ing_mon_trim"] / 3.0
    base["ing_sin_alqu_mes"] = (base["ing_cor"] - base["estim_alqu"]) / 3.0

    err_decomp = np.max(
        np.abs((base["ing_mon_trim"] + base["no_mon_total_tri"])
               - base["ing_cor"])
    )
    assert err_decomp < 1e-6, f"Error de descomposición: {err_decomp}"

    base["is_unipersonal"] = base["tot_integ"] == 1
    base["is_rentada"] = base["tenencia"] == "1"
    base["is_un_hogar"] = (base["tot_hog"] == 1) & (base["n_hog_ch"] == 1)
    base["in_univ_amplio"] = base["is_unipersonal"] & base["is_rentada"]
    base["in_universe"] = base["in_univ_amplio"] & base["is_un_hogar"]
    base["renta_valida"] = base["renta_num"].notna() & (base["renta_num"] > 0)
    base["ing_mon_pos"] = (
        base["ing_mon_mes"].notna() & (base["ing_mon_mes"] > 0)
    )
    base["valid_main"] = (
        base["in_universe"] & base["renta_valida"] & base["ing_mon_pos"]
    )

    base["renta_mes"] = np.where(
        base["in_universe"] & base["renta_valida"], base["renta_num"], np.nan
    )
    base["carga_renta"] = np.where(
        base["valid_main"], base["renta_num"] / base["ing_mon_mes"], np.nan
    )
    base["saldo_post_renta"] = np.where(
        base["valid_main"], base["ing_mon_mes"] - base["renta_num"], np.nan
    )

    out_pkl = WORK_DIR / "enigh2024_base_py.pkl"
    base.to_pickle(out_pkl)

    u_amp = base[base["in_univ_amplio"]]
    u_pri = base[base["in_universe"]]
    u_val = base[base["valid_main"]]

    summary = {
        "n_total": int(len(base)),
        "n_unipersonal": int(base["is_unipersonal"].sum()),
        "n_univ_amplio": int(len(u_amp)),
        "N_univ_amplio": int(u_amp["factor"].sum()),
        "n_universo_principal": int(len(u_pri)),
        "N_universo_principal": int(u_pri["factor"].sum()),
        "n_valid_main": int(len(u_val)),
        "N_valid_main": int(u_val["factor"].sum()),
        "n_carga_gt_100": int((u_val["carga_renta"] > 1.0).sum()),
    }
    with open(WORK_DIR / "py_resumen_base.json", "w", encoding="utf-8") as f:
        json.dump(summary, f, indent=2, ensure_ascii=False)

    print("Resumen Python:", summary)


if __name__ == "__main__":
    main()
