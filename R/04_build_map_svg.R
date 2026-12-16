# ==============================================================================
# 04_build_map_svg.R — Genera geometria SVG simplificada de las 32 entidades
# federativas de Mexico (proyeccion oficial CCL Mexico EPSG:6372) -> JSON
# ==============================================================================

suppressPackageStartupMessages({
  library(sf)
  library(geodata)
  library(data.table)
  library(jsonlite)
})

source("R/00_config.R")

cat("=== 04_build_map_svg.R: Generando mapa SVG de las 32 entidades de Mexico ===\n")

gadm_cache_dir <- file.path(WORK_DIR, "gadm_cache")
dir.create(gadm_cache_dir, recursive = TRUE, showWarnings = FALSE)

mex_vect <- geodata::gadm(country = "MEX", level = 1, path = gadm_cache_dir)
mex_sf   <- sf::st_as_sf(mex_vect)

# Normalizar nombres de GADM 4.1 -> clave INEGI "01".."32"
norm_txt <- function(s) {
  s <- iconv(s, to = "ASCII//TRANSLIT")
  gsub("[^a-z]", "", tolower(s))
}

gadm_map <- data.table(
  key_norm = c(
    "aguascalientes", "bajacalifornia", "bajacaliforniasur", "campeche",
    "coahuila", "colima", "chiapas", "chihuahua",
    "distritofederal", "durango", "guanajuato", "guerrero",
    "hidalgo", "jalisco", "mexico", "michoacan",
    "morelos", "nayarit", "nuevoleon", "oaxaca",
    "puebla", "queretaro", "quintanaroo", "sanluispotosi",
    "sinaloa", "sonora", "tabasco", "tamaulipas",
    "tlaxcala", "veracruz", "yucatan", "zacatecas"
  ),
  ent = sprintf("%02d", 1:32)
)

# Soportar tanto "Distrito Federal" como "Ciudad de Mexico" segun version de GADM
mex_sf$key_norm <- norm_txt(mex_sf$NAME_1)
mex_sf$key_norm[mex_sf$key_norm == "ciudaddemexico"] <- "distritofederal"
mex_sf$key_norm[grepl("^coahuila", mex_sf$key_norm)] <- "coahuila"
mex_sf$key_norm[grepl("^michoacan", mex_sf$key_norm)] <- "michoacan"
mex_sf$key_norm[grepl("^veracruz", mex_sf$key_norm)] <- "veracruz"

mex_sf$ent <- gadm_map$ent[match(mex_sf$key_norm, gadm_map$key_norm)]
if (any(is.na(mex_sf$ent)) || length(unique(mex_sf$ent)) != 32L) {
  print(data.frame(NAME_1 = mex_sf$NAME_1, key_norm = mex_sf$key_norm, ent = mex_sf$ent))
  stop("Fallo el empalme de las 32 entidades de GADM contra el catalogo INEGI.", call. = FALSE)
}

# Proyectar a INEGI CCL Mexico (EPSG:6372)
sf::sf_use_s2(FALSE)
mex_proj <- sf::st_transform(mex_sf[, c("ent", "NAME_1")], 6372)
mex_proj <- sf::st_make_valid(mex_proj)

# Filtrar islas minusculas (< 60 km^2) conservando siempre el poligono principal de cada estado
drop_tiny_islands <- function(geom, min_area_m2 = 6e7) {
  polys <- sf::st_cast(sf::st_sfc(geom, crs = 6372), "POLYGON", warn = FALSE)
  areas <- as.numeric(sf::st_area(polys))
  keep  <- which(areas >= min_area_m2)
  if (length(keep) == 0L) keep <- which.max(areas)
  if (length(keep) == 1L) polys[[keep]] else sf::st_combine(polys[keep])[[1]]
}

clean_geoms <- lapply(sf::st_geometry(mex_proj), drop_tiny_islands)
mex_clean <- sf::st_sf(
  ent = mex_proj$ent,
  geometry = sf::st_sfc(clean_geoms, crs = 6372)
)

# Simplificar conservando topologia (dTolerance = 4500 m; CDMX/Tlaxcala/Morelos con mayor detalle)
small_ents <- c("09", "17", "29", "01", "06")
simp_geoms <- vector("list", nrow(mex_clean))
for (i in seq_len(nrow(mex_clean))) {
  tol <- if (mex_clean$ent[i] %in% small_ents) 1200 else 4500
  g_i <- sf::st_simplify(sf::st_geometry(mex_clean)[i], dTolerance = tol, preserveTopology = TRUE)
  simp_geoms[[i]] <- g_i[[1]]
}
mex_simp <- sf::st_sf(
  ent = mex_clean$ent,
  geometry = sf::st_sfc(simp_geoms, crs = 6372)
)
mex_simp <- mex_simp[order(mex_simp$ent), ]

# Calcular transformacion afin a viewBox SVG 920 x 620 con margen limpio
bb <- sf::st_bbox(mex_simp)
vb_w <- 920
vb_h <- 620
pad  <- 24

span_x <- as.numeric(bb["xmax"] - bb["xmin"])
span_y <- as.numeric(bb["ymax"] - bb["ymin"])
scale_f <- min((vb_w - 2 * pad) / span_x, (vb_h - 2 * pad) / span_y)
off_x   <- (vb_w - span_x * scale_f) / 2
off_y   <- (vb_h - span_y * scale_f) / 2

proj_to_svg <- function(mat_xy) {
  x <- round(off_x + (mat_xy[, 1] - as.numeric(bb["xmin"])) * scale_f, 1)
  y <- round(vb_h - off_y - (mat_xy[, 2] - as.numeric(bb["ymin"])) * scale_f, 1)
  cbind(x, y)
}

geom_to_svg_path <- function(g) {
  polys <- sf::st_cast(sf::st_sfc(g, crs = 6372), "POLYGON", warn = FALSE)
  parts <- character(0)
  for (p in polys) {
    rings <- unclass(p)
    for (ring in rings) {
      if (nrow(ring) < 4L) next
      xy <- proj_to_svg(ring)
      # Eliminar puntos consecutivos duplicados tras redondeo
      dup <- c(FALSE, (xy[-1, 1] == xy[-nrow(xy), 1]) & (xy[-1, 2] == xy[-nrow(xy), 2]))
      xy <- xy[!dup, , drop = FALSE]
      if (nrow(xy) < 3L) next
      seg <- sprintf("M%.1f,%.1f%sZ",
                     xy[1, 1], xy[1, 2],
                     paste(sprintf("L%.1f,%.1f", xy[-1, 1], xy[-1, 2]), collapse = ""))
      parts <- c(parts, seg)
    }
  }
  paste(parts, collapse = " ")
}

states_svg <- lapply(seq_len(nrow(mex_simp)), function(i) {
  e <- mex_simp$ent[i]
  g <- sf::st_geometry(mex_simp)[[i]]
  pt <- sf::st_coordinates(sf::st_point_on_surface(sf::st_sfc(g, crs = 6372)))
  xy_c <- proj_to_svg(pt[, 1:2, drop = FALSE])
  cat_r <- ENTIDADES_CAT[ent == e]
  list(
    ent    = e,
    nombre = cat_r$nombre,
    abrev  = cat_r$abrev,
    small  = e %in% small_ents,
    cx     = xy_c[1, 1],
    cy     = xy_c[1, 2],
    d      = geom_to_svg_path(g)
  )
})

svg_out <- list(
  viewBox = sprintf("0 0 %d %d", vb_w, vb_h),
  width   = vb_w,
  height  = vb_h,
  proyeccion = "INEGI CCL Mexico (EPSG:6372)",
  fuente_geometria = "GADM 4.1 nivel 1 (simplificado en R con sf)",
  entidades_pequenas = small_ents,
  estados = states_svg
)

out_svg_path <- file.path(OUT_DIR, "mexico_estados_svg.json")
write_json(svg_out, out_svg_path, auto_unbox = TRUE)
cat(sprintf("Mapa SVG exportado: %s (%.1f KB | %d entidades)\n",
            out_svg_path, file.info(out_svg_path)$size / 1024, length(states_svg)))
