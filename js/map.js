/* ==========================================================================
   js/map.js — Mapa SVG interactivo de las 32 entidades + recuadro pequeño
   + selector por teclado + ficha accesible ("Ver de dónde sale la cifra")
   ========================================================================== */

window.VivirSoloMap = (function () {
  const SVG_NS = "http://www.w3.org/2000/svg";

  const METRIC_META = {
    carga: {
      key: "carga",
      label: "Qué parte del ingreso se iba en renta",
      unit: "% del ingreso mensual en dinero",
      min: 13,
      max: 34,
      palette: ["#FBE6D4", "#F4B393", "#E67262", "#C93442", "#7F0E22"],
      fmt: (v) => `${v.toFixed(1)}%`,
      fmtShort: (v) => `${v.toFixed(1)}%`
    },
    renta: {
      key: "renta",
      label: "Cuánto pagaban de renta",
      unit: "pesos al mes",
      min: 1500,
      max: 5000,
      palette: ["#FBF0D9", "#F2C57C", "#E48349", "#C53A36", "#7A1120"],
      fmt: (v) => `$${Math.round(v).toLocaleString("es-MX")}`,
      fmtShort: (v) => `$${Math.round(v).toLocaleString("es-MX")}`
    },
    saldo: {
      key: "saldo",
      label: "Cuánto les quedaba después de pagar la renta",
      unit: "pesos al mes (antes de otros gastos)",
      min: 6000,
      max: 12000,
      palette: ["#EFE7D6", "#BDD9CE", "#73B4A8", "#2E827B", "#124B47"],
      fmt: (v) => `$${Math.round(v).toLocaleString("es-MX")}`,
      fmtShort: (v) => `$${(v / 1000).toFixed(1)}k`
    }
  };

  let state = {
    data: null,
    svgData: null,
    byEnt: {},
    metric: "carga",
    selectedEnt: "09",
    onSendToComparator: null
  };

  function hexToRgb(hex) {
    const h = hex.replace("#", "");
    return [
      parseInt(h.slice(0, 2), 16),
      parseInt(h.slice(2, 4), 16),
      parseInt(h.slice(4, 6), 16)
    ];
  }

  function interpPalette(val, meta) {
    const t = Math.max(0, Math.min(1, (val - meta.min) / (meta.max - meta.min)));
    const stops = meta.palette;
    const scaled = t * (stops.length - 1);
    const i = Math.min(stops.length - 2, Math.floor(scaled));
    const f = scaled - i;
    const c1 = hexToRgb(stops[i]);
    const c2 = hexToRgb(stops[i + 1]);
    const r = Math.round(c1[0] + (c2[0] - c1[0]) * f);
    const g = Math.round(c1[1] + (c2[1] - c1[1]) * f);
    const b = Math.round(c1[2] + (c2[2] - c1[2]) * f);
    return `rgb(${r}, ${g}, ${b})`;
  }

  function statusText(st) {
    if (st === "publicable") return "Precisión alta";
    if (st === "cautela") return "Con cautela";
    return "Sin respaldo";
  }

  function statusBadgeHtml(st) {
    if (st === "publicable") return '<span class="badge badge-pub">Publicable · Precisión alta</span>';
    if (st === "cautela") return '<span class="badge badge-cau">Con cautela · Trama diagonal</span>';
    return '<span class="badge badge-ins">Respaldo insuficiente · Achurado</span>';
  }

  function getMetricObj(entObj, metricKey) {
    return entObj.observado[metricKey];
  }

  function buildSvg() {
    const svg = document.getElementById("mexico-map-svg");
    const svgData = state.svgData;
    svg.setAttribute("viewBox", svgData.viewBox);
    svg.innerHTML = "";

    const defs = document.createElementNS(SVG_NS, "defs");
    defs.innerHTML = `
      <pattern id="pat-insuficiente" width="8" height="8" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">
        <rect width="8" height="8" fill="#DFDAD0"></rect>
        <line x1="0" y1="0" x2="0" y2="8" stroke="#7F796E" stroke-width="3"></line>
      </pattern>
      <pattern id="pat-cautela" width="7" height="7" patternUnits="userSpaceOnUse" patternTransform="rotate(-45)">
        <line x1="0" y1="0" x2="0" y2="7" stroke="rgba(20,20,20,0.34)" stroke-width="2"></line>
      </pattern>
    `;
    svg.appendChild(defs);

    const gBase = document.createElementNS(SVG_NS, "g");
    gBase.setAttribute("id", "map-states-layer");
    const gOverlay = document.createElementNS(SVG_NS, "g");
    gOverlay.setAttribute("id", "map-caution-layer");
    gOverlay.setAttribute("pointer-events", "none");
    const gHalo = document.createElementNS(SVG_NS, "g");
    gHalo.setAttribute("id", "map-halo-layer");
    gHalo.setAttribute("pointer-events", "none");

    const tooltip = document.getElementById("map-tooltip");

    svgData.estados.forEach((stGeom) => {
      const path = document.createElementNS(SVG_NS, "path");
      path.setAttribute("d", stGeom.d);
      path.setAttribute("data-ent", stGeom.ent);
      path.setAttribute("class", "state-shape");
      path.setAttribute("tabindex", "0");
      path.setAttribute("role", "button");

      path.addEventListener("click", () => selectState(stGeom.ent));
      path.addEventListener("keydown", (ev) => {
        if (ev.key === "Enter" || ev.key === " ") {
          ev.preventDefault();
          selectState(stGeom.ent);
        }
      });

      path.addEventListener("mousemove", (ev) => {
        const entObj = state.byEnt[stGeom.ent];
        const mMeta = METRIC_META[state.metric];
        const mObj = getMetricObj(entObj, state.metric);
        const valText =
          mObj.status === "insuficiente"
            ? "Respaldo insuficiente"
            : `${mMeta.fmt(mObj.med)} (${statusText(mObj.status)})`;
        tooltip.innerHTML = `<strong>${entObj.nombre}</strong> (2024)<br>${mMeta.label}: <strong>${valText}</strong>`;
        const wrap = svg.parentElement.getBoundingClientRect();
        tooltip.hidden = false;
        const left = Math.min(wrap.width - 220, Math.max(8, ev.clientX - wrap.left + 14));
        const top = Math.max(8, ev.clientY - wrap.top - 52);
        tooltip.style.left = `${left}px`;
        tooltip.style.top = `${top}px`;
      });

      path.addEventListener("mouseleave", () => {
        tooltip.hidden = true;
      });

      gBase.appendChild(path);

      const ov = document.createElementNS(SVG_NS, "path");
      ov.setAttribute("d", stGeom.d);
      ov.setAttribute("data-overlay-ent", stGeom.ent);
      ov.setAttribute("fill", "url(#pat-cautela)");
      ov.setAttribute("opacity", "0");
      gOverlay.appendChild(ov);
    });

    svg.appendChild(gBase);
    svg.appendChild(gOverlay);
    svg.appendChild(gHalo);
  }

  function renderLegend() {
    const meta = METRIC_META[state.metric];
    const grad = `linear-gradient(90deg, ${meta.palette.join(", ")})`;
    const el = document.getElementById("map-legend");
    el.innerHTML = `
      <div class="legend-ramp-group">
        <span>${meta.fmtShort(meta.min)}</span>
        <span class="legend-ramp" style="background: ${grad};" aria-hidden="true"></span>
        <span>${meta.fmtShort(meta.max)}</span>
        <span>(${meta.unit})</span>
      </div>
      <div class="legend-flags" aria-label="Etiquetas visibles de precisión">
        <span class="legend-swatch-item"><span class="swatch-box swatch-pub" style="background:${meta.palette[2]};"></span> <strong>Sólido:</strong> Publicable</span>
        <span class="legend-swatch-item"><span class="swatch-box swatch-cau"></span> <strong>Trama diagonal:</strong> Con cautela</span>
        <span class="legend-swatch-item"><span class="swatch-box swatch-ins"></span> <strong>Achurado gris:</strong> Sin respaldo</span>
        <span class="legend-swatch-item"><span class="swatch-box swatch-sel"></span> <strong>Borde limón:</strong> Selección</span>
      </div>
    `;
  }

  function updateMapColors() {
    const meta = METRIC_META[state.metric];
    const svg = document.getElementById("mexico-map-svg");
    const haloLayer = document.getElementById("map-halo-layer");
    haloLayer.innerHTML = "";

    state.svgData.estados.forEach((stGeom) => {
      const entObj = state.byEnt[stGeom.ent];
      const mObj = getMetricObj(entObj, state.metric);
      const path = svg.querySelector(`path[data-ent="${stGeom.ent}"]`);
      const ov = svg.querySelector(`path[data-overlay-ent="${stGeom.ent}"]`);
      const isSel = stGeom.ent === state.selectedEnt;

      if (mObj.status === "insuficiente") {
        path.setAttribute("fill", "url(#pat-insuficiente)");
        ov.setAttribute("opacity", "0");
      } else {
        path.setAttribute("fill", interpPalette(mObj.med, meta));
        ov.setAttribute("opacity", mObj.status === "cautela" ? "1" : "0");
      }

      path.classList.toggle("is-selected", isSel);
      path.setAttribute("aria-pressed", String(isSel));
      const valDesc =
        mObj.status === "insuficiente"
          ? "respaldo insuficiente"
          : `${meta.fmt(mObj.med)}, ${statusText(mObj.status)}`;
      path.setAttribute("aria-label", `${entObj.nombre} (2024): ${meta.label}, ${valDesc}`);

      if (isSel) {
        const halo = document.createElementNS(SVG_NS, "path");
        halo.setAttribute("d", stGeom.d);
        halo.setAttribute("class", "state-shape-halo");
        haloLayer.appendChild(halo);
      }
    });
  }

  function renderSmallStatesInset() {
    const meta = METRIC_META[state.metric];
    const grid = document.getElementById("small-states-grid");
    grid.innerHTML = "";

    state.svgData.entidades_pequenas.forEach((entCode) => {
      const entObj = state.byEnt[entCode];
      const mObj = getMetricObj(entObj, state.metric);
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "small-state-pill" + (entCode === state.selectedEnt ? " is-selected" : "");
      btn.setAttribute("data-small-ent", entCode);
      btn.setAttribute("aria-pressed", String(entCode === state.selectedEnt));

      if (mObj.status === "insuficiente") {
        btn.style.background =
          "repeating-linear-gradient(-45deg, #DFDAD0, #DFDAD0 5px, #B9B2A7 5px, #B9B2A7 8px)";
        btn.style.color = "#141414";
      } else {
        const bg = interpPalette(mObj.med, meta);
        btn.style.background =
          mObj.status === "cautela"
            ? `repeating-linear-gradient(-45deg, transparent, transparent 5px, rgba(20,20,20,0.16) 5px, rgba(20,20,20,0.16) 7px), ${bg}`
            : bg;
        const t = (mObj.med - meta.min) / (meta.max - meta.min);
        btn.style.color = t > 0.62 ? "#FFFFFF" : "#141414";
      }

      const valTxt = mObj.status === "insuficiente" ? "Sin respaldo" : meta.fmtShort(mObj.med);
      const precTag = mObj.status === "publicable" ? "Publicable" : mObj.status === "cautela" ? "Cautela" : "Sin resp.";

      btn.innerHTML = `
        <span class="pill-abbr">${entObj.abrev}</span>
        <span class="pill-val">${valTxt}</span>
        <span class="pill-prec">${precTag}</span>
      `;
      btn.setAttribute("title", `${entObj.nombre} — ${valTxt} (${statusText(mObj.status)})`);
      btn.addEventListener("click", () => selectState(entCode));
      grid.appendChild(btn);
    });
  }

  function renderStateCard() {
    const entObj = state.byEnt[state.selectedEnt];
    const obs = entObj.observado;
    const m = entObj.muestra;
    const card = document.getElementById("state-card");

    const activeMeta = METRIC_META[state.metric];
    const activeObj = obs[state.metric];
    const heroResult =
      activeObj.status === "insuficiente"
        ? "Respaldo insuficiente"
        : activeMeta.fmt(activeObj.med);

    function secondaryKpi(key, title, fmtFn, note) {
      const o = obs[key];
      const hl = state.metric === key ? " is-highlighted" : "";
      const val = o.status === "insuficiente" ? "Respaldo insuficiente" : fmtFn(o.med);
      return `
        <div class="kpi-box${hl}">
          <div class="kpi-top">
            <span class="kpi-title">${title}</span>
            ${statusBadgeHtml(o.status)}
          </div>
          <div class="kpi-num">${val}</div>
          ${note ? `<div class="kpi-subnote">${note}</div>` : ""}
        </div>
      `;
    }

    const p90 = obs.p90_carga;
    const p90Html =
      p90.status === "insuficiente"
        ? `<div class="p90-box">
             <strong>Percentil 90 de carga (dato adicional):</strong> <span class="badge badge-ins">Respaldo insuficiente</span>
             <p class="kpi-subnote" style="margin:0.35rem 0 0;">Con esta muestra estatal, el percentil 90 no alcanza el respaldo mínimo para publicarse.</p>
           </div>`
        : `<div class="p90-box">
             <div class="kpi-top">
               <strong>Percentil 90 de carga (dato adicional · 2024)</strong>
               ${statusBadgeHtml(p90.status)}
             </div>
             <div class="p90-val">${p90.val.toFixed(1)}% del ingreso mensual en dinero</div>
             <p class="kpi-subnote" style="margin:0.25rem 0 0;">
               Es el punto a partir del cual se ubica aproximadamente el 10% con mayor carga de renta en ese grupo.
             </p>
           </div>`;

    const fmtCI = (o, fn) =>
      o.status === "insuficiente"
        ? `Cifra reservada (CV = ${o.cv_eff}%)`
        : `${fn(o.med)} · IC 95%: [${fn(o.ci_lo)}, ${fn(o.ci_hi)}] · CV ${o.cv_eff}%`;

    const p90CiLine =
      p90.status === "insuficiente"
        ? `P90 de carga: reservado (n = ${m.n_main}, UPM = ${m.n_upm}, CV = ${p90.cv_eff}%).`
        : `P90 de carga: ${p90.val.toFixed(1)}% · IC 95%: [${p90.ci_lo.toFixed(1)}%, ${p90.ci_hi.toFixed(1)}%] · CV ${p90.cv_eff}%.`;

    // Sección "¿En qué rango están las rentas?" (P25, P50, P75 y detalle P99)
    const rr = obs.renta_rango;
    const nacR = state.data.nacional.renta_rango;
    const fmtP = (v) => `$${Math.round(v).toLocaleString("es-MX")}`;
    const SCALE_MAX = 6000;
    const toPct = (v) => Math.max(0, Math.min(100, (v / SCALE_MAX) * 100));

    let rangeVisualHtml = "";
    if (rr && rr.rango_central_ok) {
      const p25v = rr.p25.val;
      const p75v = rr.p75.val;
      const p50ok = rr.p50.status !== "insuficiente";
      const p50v = p50ok ? rr.p50.val : null;
      const leftPct = toPct(p25v);
      const widthPct = Math.max(2, toPct(p75v) - leftPct);
      const medPct = p50ok ? toPct(p50v) : null;

      rangeVisualHtml = `
        <div class="range-axis-wrap">
          <div class="range-track" role="img" aria-label="Rango del 50% central de rentas en ${entObj.nombre}: de ${fmtP(p25v)} (P25) a ${fmtP(p75v)} (P75)${p50ok ? `, mediana ${fmtP(p50v)}` : ""}">
            <div class="range-iqr-bar" style="left:${leftPct.toFixed(1)}%; width:${widthPct.toFixed(1)}%;"></div>
            ${p50ok ? `<div class="range-median-dot" style="left:${medPct.toFixed(1)}%;" title="Mediana (P50): ${fmtP(p50v)}"></div>` : ""}
          </div>
          <div class="range-scale-ticks" aria-hidden="true">
            <span>$0</span><span>$2,000</span><span>$4,000</span><span>$6,000</span>
          </div>
        </div>
        <div class="range-values-row">
          <div class="range-val-cell">
            <span class="range-val-lbl">P25 (${rr.p25.status === "publicable" ? "Pub." : "Caut."})</span>
            <span class="range-val-num">${fmtP(p25v)}</span>
          </div>
          <div class="range-val-cell is-median">
            <span class="range-val-lbl">Mediana (P50)</span>
            <span class="range-val-num">${p50ok ? fmtP(p50v) : "Sin resp."}</span>
          </div>
          <div class="range-val-cell">
            <span class="range-val-lbl">P75 (${rr.p75.status === "publicable" ? "Pub." : "Caut."})</span>
            <span class="range-val-num">${fmtP(p75v)}</span>
          </div>
        </div>
        <p class="range-plain-text">
          Una cuarta parte pagaba <strong>${fmtP(p25v)} o menos</strong>; la <strong>mitad central (50%)</strong> se ubicaba entre
          <strong>${fmtP(p25v)} y ${fmtP(p75v)}</strong> al mes${
            p50ok ? `, con la mitad por debajo y la mitad por arriba de <strong>${fmtP(p50v)}</strong>.` : " (la mediana estatal no tiene respaldo suficiente)."
          }
        </p>
      `;
    } else if (rr) {
      const partsOk = [];
      if (rr.p25.status !== "insuficiente") partsOk.push(`P25: <strong>${fmtP(rr.p25.val)}</strong> (${statusText(rr.p25.status)})`);
      if (rr.p50.status !== "insuficiente") partsOk.push(`Mediana (P50): <strong>${fmtP(rr.p50.val)}</strong> (${statusText(rr.p50.status)})`);
      if (rr.p75.status !== "insuficiente") partsOk.push(`P75: <strong>${fmtP(rr.p75.val)}</strong> (${statusText(rr.p75.status)})`);
      const partsIns = [];
      if (rr.p25.status === "insuficiente") partsIns.push(`P25 (CV ${rr.p25.cv_eff}%)`);
      if (rr.p75.status === "insuficiente") partsIns.push(`P75 (CV ${rr.p75.cv_eff}%)`);

      rangeVisualHtml = `
        <p class="range-plain-text" style="margin-top:0;">
          <span class="badge badge-ins">Rango central incompleto</span><br>
          En ${entObj.nombre} falta precisión suficiente en <strong>${partsIns.join(" y ")}</strong> para dibujar el rango del 50% central completo.
          ${partsOk.length ? `<br>Percentiles estatales con respaldo: ${partsOk.join(" · ")}.` : ""}
          <br><span style="color:var(--ink-soft);">Referencia nacional (2024): 50% central de <strong>${fmtP(nacR.p25.val)} a ${fmtP(nacR.p75.val)}</strong> (mediana ${fmtP(nacR.p50.val)}).</span>
        </p>
      `;
    }

    // Detalle P99: "El 1% de las rentas más altas"
    const p99St = rr ? rr.p99 : null;
    const p99Nac = nacR ? nacR.p99 : null;
    const p99DetailHtml =
      p99St && p99St.status !== "insuficiente"
        ? `<details class="source-details source-details-compact">
             <summary>El 1% de las rentas más altas</summary>
             <div class="source-details-body">
               ${statusBadgeHtml(p99St.status)}<br>
               <strong>${fmtP(p99St.val)} / mes</strong> (IC 95%: [${fmtP(p99St.ci_lo)}, ${fmtP(p99St.ci_hi)}]).
               A partir de este monto se ubica aproximadamente el 1% de las rentas más altas reportadas en 2024.
             </div>
           </details>`
        : `<details class="source-details source-details-compact">
             <summary>El 1% de las rentas más altas</summary>
             <div class="source-details-body">
               <strong>Muestra insuficiente para estimar este extremo</strong> en ${entObj.nombre}
               (${p99St ? `${p99St.n_ge} hogar${p99St.n_ge === 1 ? "" : "es"} en ${p99St.upm_ge} UPM` : "muy pocos casos"} en la parte más alta de la muestra estatal).
               ${
                 p99Nac && p99Nac.status !== "insuficiente"
                   ? `<br><span style="color:var(--ink-muted);"><strong>Referencia nacional (con cautela):</strong> a nivel país el P99 se estima en <strong>${fmtP(p99Nac.val)} / mes</strong> (IC 95%: [${fmtP(p99Nac.ci_lo)}, ${fmtP(p99Nac.ci_hi)}]), respaldado por ${p99Nac.n_ge} hogares en ${p99Nac.upm_ge} UPM (con ${p99Nac.n_ties} empates en el umbral).</span>`
                   : ""
               }
             </div>
           </details>`;

    const rentRangeSectionHtml = `
      <div class="rent-range-box">
        <div class="rent-range-head">
          <h4 class="rent-range-title">¿En qué rango están las rentas?</h4>
          <span class="badge badge-obs">2024 · 50% CENTRAL</span>
        </div>
        <p class="rent-range-sub">
          Rentas reportadas en 2024 por personas que vivían solas en viviendas rentadas con un solo hogar (<code>n = ${m.n_renta}</code>).
        </p>
        ${rangeVisualHtml}
        ${p99DetailHtml}
      </div>
    `;

    const rentQuartilesCiLine = rr
      ? `<li><strong>Rango de rentas (P25 / P75):</strong> P25 ${
          rr.p25.status === "insuficiente" ? `reservado (CV ${rr.p25.cv_eff}%)` : `${fmtP(rr.p25.val)} · IC 95% [${fmtP(rr.p25.ci_lo)}, ${fmtP(rr.p25.ci_hi)}]`
        } · P75 ${
          rr.p75.status === "insuficiente" ? `reservado (CV ${rr.p75.cv_eff}%)` : `${fmtP(rr.p75.val)} · IC 95% [${fmtP(rr.p75.ci_lo)}, ${fmtP(rr.p75.ci_hi)}]`
        }.</li>`
      : "";

    const sensLine =
      obs.carga.status !== "insuficiente" && obs.carga.sens_med != null
        ? `<li><strong>Sensibilidad (ingreso sin alquiler imputado):</strong> ${obs.carga.sens_med.toFixed(1)}% en lugar de ${obs.carga.med.toFixed(1)}%.</li>`
        : "";

    card.innerHTML = `
      <div class="state-card-head">
        <div>
          <span class="badge badge-obs">RENTAS REPORTADAS EN 2024 · ENIGH</span>
          <h3 class="state-card-name">${entObj.nombre}</h3>
        </div>
        <span class="year-chip">2024</span>
      </div>

      <div class="card-hero-metric">
        <div class="kpi-top">
          <span class="kpi-title">${activeMeta.label}</span>
          ${statusBadgeHtml(activeObj.status)}
        </div>
        <div class="hero-metric-val">${heroResult}</div>
        <div class="hero-metric-unit">${activeMeta.unit} · Mediana ponderada · ENIGH 2024</div>
      </div>

      <div class="kpi-stack">
        ${secondaryKpi("carga", "Qué parte del ingreso se iba en renta", (v) => `${v.toFixed(1)}%`, "Mediana del porcentaje del ingreso mensual en dinero.")}
        ${secondaryKpi("renta", "Cuánto pagaban de renta", (v) => `$${Math.round(v).toLocaleString("es-MX")} / mes`, "Renta mensual reportada en pesos.")}
        ${secondaryKpi("saldo", "Cuánto les quedaba después de pagar la renta", (v) => `$${Math.round(v).toLocaleString("es-MX")} / mes`, "Antes de comida, transporte, servicios y otros gastos.")}
      </div>

      ${rentRangeSectionHtml}

      ${p90Html}

      <details class="source-details">
        <summary>Ver de dónde sale la cifra</summary>
        <div class="source-details-body">
          <ul>
            <li><strong>Universo:</strong> hogares de 1 persona que rentaban solos una vivienda completa (1 hogar por vivienda; cobertura ${m.cob_univ_pct}% de los unipersonales en viviendas rentadas).</li>
            <li><strong>Muestra y representación:</strong> <strong>${m.n_main}</strong> hogares entrevistados con ingreso monetario positivo (${m.n_renta} para renta; ${m.n_upm} UPM), que representan <strong>${m.N_hat.toLocaleString("es-MX")}</strong> hogares en ${entObj.nombre}.</li>
            <li><strong>Qué parte del ingreso se iba en renta:</strong> ${fmtCI(obs.carga, (v) => `${v.toFixed(1)}%`)}</li>
            <li><strong>Cuánto pagaban de renta:</strong> ${fmtCI(obs.renta, (v) => `$${Math.round(v).toLocaleString("es-MX")}`)}</li>
            ${rentQuartilesCiLine}
            <li><strong>Cuánto les quedaba después de pagar la renta:</strong> ${fmtCI(obs.saldo, (v) => `$${Math.round(v).toLocaleString("es-MX")}`)}</li>
            <li>${p90CiLine}</li>
            ${sensLine}
          </ul>
          <div class="source-links">
            <a href="./metodologia.html#a-quienes-contamos">¿A quiénes contamos? →</a>
            <a href="./metodologia.html#como-calculamos-estados">Cómo calculamos cada estado →</a>
          </div>
        </div>
      </details>

      <button type="button" class="cta-btn" id="btn-send-comp">
        Comparar ${entObj.nombre} con otro estado →
      </button>
    `;

    document.getElementById("btn-send-comp").addEventListener("click", () => {
      if (typeof state.onSendToComparator === "function") {
        state.onSendToComparator(state.selectedEnt);
      }
    });
  }

  function selectState(entCode) {
    if (!state.byEnt[entCode]) return;
    state.selectedEnt = entCode;
    const sel = document.getElementById("map-state-select");
    if (sel && sel.value !== entCode) sel.value = entCode;
    updateMapColors();
    renderSmallStatesInset();
    renderStateCard();
  }

  function setMetric(metricKey) {
    if (!METRIC_META[metricKey]) return;
    state.metric = metricKey;
    document.querySelectorAll(".metric-tab").forEach((btn) => {
      const active = btn.dataset.metric === metricKey;
      btn.classList.toggle("is-active", active);
      btn.setAttribute("aria-selected", String(active));
    });
    renderLegend();
    updateMapColors();
    renderSmallStatesInset();
    renderStateCard();
  }

  function init({ data, svgData, onSendToComparator }) {
    state.data = data;
    state.svgData = svgData;
    state.onSendToComparator = onSendToComparator;
    data.entidades.forEach((e) => {
      state.byEnt[e.ent] = e;
    });

    const selectEl = document.getElementById("map-state-select");
    selectEl.innerHTML = data.entidades
      .map((e) => `<option value="${e.ent}">${e.nombre} (${e.abrev})</option>`)
      .join("");
    selectEl.value = state.selectedEnt;
    selectEl.addEventListener("change", (ev) => selectState(ev.target.value));

    const tabs = Array.from(document.querySelectorAll(".metric-tab"));
    tabs.forEach((btn, idx) => {
      btn.addEventListener("click", () => setMetric(btn.dataset.metric));
      btn.addEventListener("keydown", (ev) => {
        if (ev.key === "ArrowRight" || ev.key === "ArrowLeft") {
          ev.preventDefault();
          const next = ev.key === "ArrowRight" ? (idx + 1) % tabs.length : (idx - 1 + tabs.length) % tabs.length;
          tabs[next].focus();
          setMetric(tabs[next].dataset.metric);
        }
      });
    });

    buildSvg();
    setMetric("carga");
  }

  return { init, selectState, setMetric };
})();
