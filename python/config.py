"""Configuración central para '¿A quién le alcanza para vivir solo?'."""

import os
from pathlib import Path
import zipfile

import pandas as pd

ROOT_DIR = Path(
    os.environ.get("VIVIR_SOLO_ROOT", Path(__file__).resolve().parent.parent)
)
ENIGH_DIR = Path(
    os.environ.get(
        "ENIGH_DIR",
        r"C:\Users\marco.vargas\Documents\Codex\Proyecto Taller\ENIGH",
    )
)
WORK_DIR = ROOT_DIR / "data_work"
OUT_DIR = ROOT_DIR / "data"

WORK_DIR.mkdir(parents=True, exist_ok=True)
OUT_DIR.mkdir(parents=True, exist_ok=True)

N_REPLICATES = int(os.environ.get("N_REPLICATES", "500"))
REP_SEED = 202405

PUB_RULES = {
    "median": {
        "pub_n_min": 30,
        "pub_upm_min": 15,
        "pub_cv_max": 0.15,
        "caut_n_min": 25,
        "caut_upm_min": 15,
        "caut_cv_max": 0.30,
    },
    "p90": {
        "pub_n_min": 50,
        "pub_upm_min": 20,
        "pub_cv_max": 0.15,
        "caut_n_min": 40,
        "caut_upm_min": 18,
        "caut_cv_max": 0.30,
    },
    "p99": {
        "pub_tail_n_min": 15,
        "pub_tail_upm_min": 15,
        "pub_gt_min": 5,
        "pub_cv_max": 0.15,
        "caut_tail_n_min": 5,
        "caut_tail_upm_min": 5,
        "caut_gt_min": 3,
        "caut_cv_max": 0.30,
    },
}

ENTIDADES_CAT = [
    ("01", "Aguascalientes", "AGS"),
    ("02", "Baja California", "BC"),
    ("03", "Baja California Sur", "BCS"),
    ("04", "Campeche", "CAMP"),
    ("05", "Coahuila", "COAH"),
    ("06", "Colima", "COL"),
    ("07", "Chiapas", "CHIS"),
    ("08", "Chihuahua", "CHIH"),
    ("09", "Ciudad de México", "CDMX"),
    ("10", "Durango", "DGO"),
    ("11", "Guanajuato", "GTO"),
    ("12", "Guerrero", "GRO"),
    ("13", "Hidalgo", "HGO"),
    ("14", "Jalisco", "JAL"),
    ("15", "Estado de México", "MEX"),
    ("16", "Michoacán", "MICH"),
    ("17", "Morelos", "MOR"),
    ("18", "Nayarit", "NAY"),
    ("19", "Nuevo León", "NL"),
    ("20", "Oaxaca", "OAX"),
    ("21", "Puebla", "PUE"),
    ("22", "Querétaro", "QRO"),
    ("23", "Quintana Roo", "QROO"),
    ("24", "San Luis Potosí", "SLP"),
    ("25", "Sinaloa", "SIN"),
    ("26", "Sonora", "SON"),
    ("27", "Tabasco", "TAB"),
    ("28", "Tamaulipas", "TAMS"),
    ("29", "Tlaxcala", "TLAX"),
    ("30", "Veracruz", "VER"),
    ("31", "Yucatán", "YUC"),
    ("32", "Zacatecas", "ZAC"),
]


def read_enigh_zip(zip_name, csv_name, dtype=None, usecols=None):
    """Lee un CSV dentro de un archivo ZIP oficial de la ENIGH 2024."""
    zip_path = ENIGH_DIR / zip_name
    if not zip_path.exists():
        raise FileNotFoundError(f"No se encontró el ZIP oficial: {zip_path}")
    with zipfile.ZipFile(zip_path, "r") as zf:
        with zf.open(csv_name) as f:
            return pd.read_csv(
                f,
                dtype=dtype,
                usecols=usecols,
                low_memory=False,
            )
