# ==============================================================================
# 00_config.R — Configuracion central para "¿A quien le alcanza para vivir solo?"
# Fuente: INEGI, ENIGH 2024 (Nueva Serie)
# ==============================================================================

get_env_or <- function(var, default) {
  val <- Sys.getenv(var, unset = "")
  if (nzchar(val)) val else default
}

ROOT_DIR  <- normalizePath(get_env_or("VIVIR_SOLO_ROOT", getwd()), winslash = "/", mustWork = FALSE)
ENIGH_DIR <- normalizePath(
  get_env_or("ENIGH_DIR", "C:/Users/marco.vargas/Documents/Codex/Proyecto Taller/ENIGH"),
  winslash = "/",
  mustWork = FALSE
)
WORK_DIR  <- file.path(ROOT_DIR, "data_work")
OUT_DIR   <- file.path(ROOT_DIR, "data")

dir.create(WORK_DIR, recursive = TRUE, showWarnings = FALSE)
dir.create(OUT_DIR,  recursive = TRUE, showWarnings = FALSE)

# Parametros de diseño muestral y replicas
N_REPLICATES      <- as.integer(get_env_or("N_REPLICATES", "500"))
N_REPLICATES_STAB <- 1000L
REP_SEED          <- 202405L
options(survey.lonely.psu = "adjust")

# Umbrales del semaforo de publicacion (3 niveles, adaptado a cuantiles)
PUB_RULES <- list(
  median = list(
    pub_n_min    = 30L,
    pub_upm_min  = 15L,
    pub_cv_max   = 0.15,
    caut_n_min   = 25L,
    caut_upm_min = 15L,
    caut_cv_max  = 0.30
  ),
  p90 = list(
    pub_n_min    = 50L,
    pub_upm_min  = 20L,
    pub_cv_max   = 0.15,
    caut_n_min   = 40L,
    caut_upm_min = 18L,
    caut_cv_max  = 0.30
  ),
  p99 = list(
    pub_tail_n_min    = 15L,
    pub_tail_upm_min  = 15L,
    pub_gt_min        = 5L,
    pub_cv_max        = 0.15,
    caut_tail_n_min   = 5L,
    caut_tail_upm_min = 5L,
    caut_gt_min       = 3L,
    caut_cv_max       = 0.30
  )
)

# Catalogo oficial de las 32 entidades federativas (INEGI)
ENTIDADES_CAT <- data.table::data.table(
  ent = sprintf("%02d", 1:32),
  nombre = c(
    "Aguascalientes", "Baja California", "Baja California Sur", "Campeche",
    "Coahuila", "Colima", "Chiapas", "Chihuahua",
    "Ciudad de México", "Durango", "Guanajuato", "Guerrero",
    "Hidalgo", "Jalisco", "Estado de México", "Michoacán",
    "Morelos", "Nayarit", "Nuevo León", "Oaxaca",
    "Puebla", "Querétaro", "Quintana Roo", "San Luis Potosí",
    "Sinaloa", "Sonora", "Tabasco", "Tamaulipas",
    "Tlaxcala", "Veracruz", "Yucatán", "Zacatecas"
  ),
  abrev = c(
    "AGS", "BC", "BCS", "CAMP",
    "COAH", "COL", "CHIS", "CHIH",
    "CDMX", "DGO", "GTO", "GRO",
    "HGO", "JAL", "MEX", "MICH",
    "MOR", "NAY", "NL", "OAX",
    "PUE", "QRO", "QROO", "SLP",
    "SIN", "SON", "TAB", "TAMS",
    "TLAX", "VER", "YUC", "ZAC"
  )
)

# Helper para leer CSV directamente desde ZIP oficial del INEGI en un directorio temporal
read_enigh_zip <- function(zip_name, csv_name, colClasses = NULL, select = NULL) {
  zip_path <- file.path(ENIGH_DIR, zip_name)
  if (!file.exists(zip_path)) {
    stop(sprintf("No se encontro el archivo ZIP oficial: %s", zip_path), call. = FALSE)
  }
  td <- tempfile("enigh_")
  dir.create(td, recursive = TRUE)
  on.exit(unlink(td, recursive = TRUE), add = TRUE)
  utils::unzip(zip_path, files = csv_name, exdir = td)
  csv_path <- file.path(td, csv_name)
  if (!file.exists(csv_path)) {
    stop(sprintf("No se encontro %s dentro de %s", csv_name, zip_path), call. = FALSE)
  }
  data.table::fread(csv_path, colClasses = colClasses, select = select, showProgress = FALSE)
}
