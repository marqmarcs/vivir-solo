/* ==========================================================================
   js/comparator.js — Compara dos estados (Rentas reportadas en 2024)
   Par inicial: Querétaro (22) vs. Estado de México (15)
   Segundo ejemplo: Ciudad de México (09) vs. Querétaro (22)
   ========================================================================== */

window.VivirSoloComparator = (function () {
  const METRIC_CFG = {
    renta: {
      obsKey: "renta",
      cKey: "r",
      stepLead: "Paso 1 · Primero mira cuánto pagaban",
      label: "Cuánto pagaban de renta",
      unit: "pesos al mes · ENIGH 2024",
      scaleMax: 6500,
      fmt: (v) => `$${Math.round(v).toLocaleString("es-MX")}`,
      fmtDiff: (v) => `${v >= 0 ? "+" : "−"}$${Math.round(Math.abs(v)).toLocaleString("es-MX")} / mes`,
      nextMetric: "carga",
      nextBtnLabel: "Ahora mira qué parte del ingreso se les iba →"
    },
    carga: {
      obsKey: "carga",
      cKey: "c",
      stepLead: "Paso 2 · Ahora mira qué parte del ingreso se les iba",
      label: "Qué parte del ingreso se iba en renta",
      unit: "% del ingreso mensual en dinero · ENIGH 2024",
      scaleMax: 42,
      fmt: (v) => `${v.toFixed(1)}%`,
      fmtDiff: (v) => `${v >= 0 ? "+" : "−"}${Math.abs(v).toFixed(1)} pp`,
      nextMetric: "renta",
      nextBtnLabel: "Volver a cuánto pagaban de renta →"
    },
    saldo: {
      obsKey: "saldo",
      cKey: "s",
      stepLead: "Paso 3 · Y cuánto les quedaba libre antes de los demás gastos",
      label: "Cuánto les quedaba después de pagar la renta",
      unit: "pesos al mes (antes de otros gastos) · ENIGH 2024",
      scaleMax: 16500,
      fmt: (v) => `$${Math.round(v).toLocaleString("es-MX")}`,
      fmtDiff: (v) => `${v >= 0 ? "+" : "−"}$${Math.round(Math.abs(v)).toLocaleString("es-MX")} / mes`,
      nextMetric: "carga",
      nextBtnLabel: "Ahora mira qué parte del ingreso se les iba →"
    }
  };

  let state = {
    data: null,
    byEnt: {},
    entA: "22", // Querétaro
    entB: "15", // Estado de México
    metric: "renta"
  };

  function getContrast(entA, entB, cKey) {
    if (entA === entB) return null;
    const directKey = `${entA}-${entB}`;
    const revKey = `${entB}-${entA}`;
    if (state.data.contrastes[directKey]) {
      return state.data.contrastes[directKey][cKey] || null;
    }
    if (state.data.contrastes[revKey]) {
      const rev = state.data.contrastes[revKey][cKey];
      if (!rev) return null;
      return { d: -rev.d, lo: -rev.hi, hi: -rev.lo, sig: rev.sig };
    }
    return null;
  }

  function badgeHtml(st) {
    if (st === "publicable") return '<span class="badge badge-pub">Publicable</span>';
    if (st === "cautela") return '<span class="badge badge-cau">Con cautela</span>';
    return '<span class="badge badge-ins">Respaldo insuficiente</span>';
  }

  function findFeaturedPair(a, b) {
    return state.data.pares_destacados.find(
      (p) => (p.ent_a === a && p.ent_b === b) || (p.ent_a === b && p.ent_b === a)
    );
  }

  function renderPresets() {
    const wrap = document.getElementById("comparator-presets");
    wrap.innerHTML = "";
    state.data.pares_destacados.forEach((p) => {
      const btn = document.createElement("button");
      btn.type = "button";
      const isMatch =
        (state.entA === p.ent_a && state.entB === p.ent_b) ||
        (state.entA === p.ent_b && state.entB === p.ent_a);
      btn.className = "chip-btn" + (isMatch ? " is-active" : "");
      btn.textContent = p.titulo;
      btn.addEventListener("click", () => setPair(p.ent_a, p.ent_b));
      wrap.appendChild(btn);
    });
  }

  function renderBarRow(entObj, mCfg, barClass) {
    const o = entObj.observado[mCfg.obsKey];
    if (o.status === "insuficiente") {
      return `
        <div class="comp-bar-row">
          <div class="comp-row-head">
            <span class="comp-row-state">${entObj.nombre} ${badgeHtml("insuficiente")}</span>
            <span class="comp-row-val">Respaldo insuficiente (n = ${entObj.muestra.n_main})</span>
          </div>
          <div class="bar-track" style="background: repeating-linear-gradient(-45deg, #DFDAD0, #DFDAD0 5px, #B9B2A7 5px, #B9B2A7 8px);"></div>
        </div>
      `;
    }

    const pctVal = Math.min(100, Math.max(2, (o.med / mCfg.scaleMax) * 100));
    const pctLo = Math.min(100, Math.max(0, (o.ci_lo / mCfg.scaleMax) * 100));
    const pctHi = Math.min(100, Math.max(pctLo + 1, (o.ci_hi / mCfg.scaleMax) * 100));

    return `
      <div class="comp-bar-row">
        <div class="comp-row-head">
          <span class="comp-row-state">${entObj.nombre} ${badgeHtml(o.status)}</span>
          <span class="comp-row-val">${mCfg.fmt(o.med)} <span style="font-weight:500;color:var(--ink-soft);">[IC 95%: ${mCfg.fmt(o.ci_lo)} – ${mCfg.fmt(o.ci_hi)}]</span></span>
        </div>
        <div class="bar-track" aria-label="${entObj.nombre}: ${mCfg.fmt(o.med)}, intervalo de confianza ${mCfg.fmt(o.ci_lo)} a ${mCfg.fmt(o.ci_hi)}">
          <div class="bar-fill ${barClass}" style="width: ${pctVal.toFixed(1)}%;"></div>
          <div class="bar-ci-whisker" style="left: ${pctLo.toFixed(1)}%; width: ${(pctHi - pctLo).toFixed(1)}%;" title="IC 95%: ${mCfg.fmt(o.ci_lo)} a ${mCfg.fmt(o.ci_hi)}"></div>
        </div>
      </div>
    `;
  }

  function renderVerdict(objA, objB, mCfg) {
    if (objA.ent === objB.ent) {
      return `
        <div class="verdict-box is-ns">
          <div class="verdict-title">Selecciona dos estados distintos</div>
          <p class="verdict-main">Actualmente elegiste ${objA.nombre} en ambos lados.</p>
        </div>
      `;
    }

    const contrast = getContrast(objA.ent, objB.ent, mCfg.cKey);
    if (!contrast) {
      return `
        <div class="verdict-box is-ns">
          <div class="verdict-title">Comparación reservada · Respaldo insuficiente</div>
          <p class="verdict-main">Al menos uno de los dos estados no tiene respaldo suficiente en «${mCfg.label}».</p>
          <p class="verdict-ci">Se reserva la diferencia para evitar conclusiones engañosas.</p>
        </div>
      `;
    }

    const diffTxt = mCfg.fmtDiff(contrast.d);
    const ciTxt = `[${mCfg.fmtDiff(contrast.lo)}, ${mCfg.fmtDiff(contrast.hi)}]`;

    if (contrast.sig) {
      const higher = contrast.d > 0 ? objA.nombre : objB.nombre;
      const lower = contrast.d > 0 ? objB.nombre : objA.nombre;
      let headline = "";
      if (mCfg.obsKey === "renta") {
        headline = `En ${higher} pagaban significativamente más renta en pesos que en ${lower}.`;
      } else if (mCfg.obsKey === "carga") {
        headline = `En ${higher} se iba en renta una parte significativamente mayor del ingreso que en ${lower}.`;
      } else {
        headline = `En ${higher} les quedaba significativamente más dinero después de pagar la renta que en ${lower}.`;
      }
      return `
        <div class="verdict-box is-sig">
          <div class="verdict-title">Resultado de la comparación (intervalo para la diferencia · 500 réplicas)</div>
          <p class="verdict-main">${headline}</p>
          <p class="verdict-ci">Diferencia (${objA.abrev} − ${objB.abrev}): <strong>${diffTxt}</strong> · IC 95%: ${ciTxt} (no incluye 0).</p>
        </div>
      `;
    }

    return `
      <div class="verdict-box is-ns">
        <div class="verdict-title">Resultado de la comparación (intervalo para la diferencia · 500 réplicas)</div>
        <p class="verdict-main">Con esta muestra, la diferencia es incierta.</p>
        <p class="verdict-ci">Diferencia puntual (${objA.abrev} − ${objB.abrev}): <strong>${diffTxt}</strong> · IC 95%: ${ciTxt} (incluye 0).</p>
      </div>
    `;
  }

  function miniCardHtml(entObj) {
    const m = entObj.muestra;
    const obs = entObj.observado;
    const fmtP = (v) => `$${Math.round(v).toLocaleString("es-MX")}`;
    const rTxt = obs.renta.status === "insuficiente" ? "Sin respaldo" : `${fmtP(obs.renta.med)} / mes`;
    const cTxt = obs.carga.status === "insuficiente" ? "Sin respaldo" : `${obs.carga.med.toFixed(1)}%`;
    const sTxt = obs.saldo.status === "insuficiente" ? "Sin respaldo" : `${fmtP(obs.saldo.med)} / mes`;

    return `
      <div class="mini-state-card">
        <h4>
          <span>${entObj.nombre}</span>
          <span class="badge badge-obs">ENIGH 2024</span>
        </h4>
        <div>Cuánto pagaban: <strong>${rTxt}</strong> · Qué parte del ingreso se iba: <strong>${cTxt}</strong> · Cuánto les quedaba*: <strong>${sTxt}</strong></div>
        <details class="source-details source-details-compact">
          <summary>Ver de dónde sale la cifra</summary>
          <div class="source-details-body">
            <strong>Universo:</strong> hogares de 1 persona que rentaban solos una vivienda completa (1 hogar por vivienda).<br>
            <strong>Muestra:</strong> ${m.n_main} hogares entrevistados con ingreso monetario positivo (${m.n_renta} para renta; ${m.n_upm} UPM), que representan <strong>${m.N_hat.toLocaleString("es-MX")}</strong> hogares.<br>
            *Saldo después de pagar la renta, antes de comida, transporte y demás gastos.
          </div>
        </details>
      </div>
    `;
  }

  function render() {
    const objA = state.byEnt[state.entA];
    const objB = state.byEnt[state.entB];
    const mCfg = METRIC_CFG[state.metric];
    const featured = findFeaturedPair(state.entA, state.entB);

    const stage = document.getElementById("comparator-stage");
    stage.innerHTML = `
      <div class="flip-action-row">
        <div>
          <span class="badge badge-obs">${mCfg.stepLead}</span>
          <div style="font-weight:800;margin-top:0.3rem;">${mCfg.label} <span style="font-weight:500;color:var(--ink-soft);">(${mCfg.unit})</span></div>
        </div>
        <button type="button" class="cta-btn" id="btn-flip-comp">${mCfg.nextBtnLabel}</button>
      </div>

      <div class="comp-bars">
        ${renderBarRow(objA, mCfg, "bar-fill-a")}
        ${renderBarRow(objB, mCfg, "bar-fill-b")}
      </div>

      ${renderVerdict(objA, objB, mCfg)}

      ${
        featured
          ? `<div class="editorial-callout">
               <span class="badge badge-user" style="margin-bottom:0.35rem;">Par elegido después de explorar los datos</span><br>
               <strong>${featured.titulo}</strong><br>
               <span style="display:block;margin-top:0.3rem;">${featured.texto}</span>
             </div>`
          : ""
      }

      <div class="comp-cards-twin">
        ${miniCardHtml(objA)}
        ${miniCardHtml(objB)}
      </div>

      <div class="stage-footer-link">
        <a href="./metodologia.html#como-comparamos">¿Cómo calculamos el intervalo de la diferencia entre dos estados? →</a>
      </div>
    `;

    document.getElementById("btn-flip-comp").addEventListener("click", () => {
      setMetric(mCfg.nextMetric);
    });

    renderPresets();
  }

  function setPair(entA, entB) {
    state.entA = entA;
    state.entB = entB;
    document.getElementById("comp-state-a").value = entA;
    document.getElementById("comp-state-b").value = entB;
    render();
  }

  function setMetric(metricKey) {
    if (!METRIC_CFG[metricKey]) return;
    state.metric = metricKey;
    document.querySelectorAll(".q-tab").forEach((btn) => {
      const active = btn.dataset.compMetric === metricKey;
      btn.classList.toggle("is-active", active);
      btn.setAttribute("aria-selected", String(active));
    });
    render();
  }

  function init({ data }) {
    state.data = data;
    data.entidades.forEach((e) => {
      state.byEnt[e.ent] = e;
    });

    const opts = data.entidades
      .map((e) => `<option value="${e.ent}">${e.nombre} (${e.abrev})</option>`)
      .join("");
    const selA = document.getElementById("comp-state-a");
    const selB = document.getElementById("comp-state-b");
    selA.innerHTML = opts;
    selB.innerHTML = opts;
    selA.value = state.entA;
    selB.value = state.entB;

    selA.addEventListener("change", (ev) => {
      state.entA = ev.target.value;
      render();
    });
    selB.addEventListener("change", (ev) => {
      state.entB = ev.target.value;
      render();
    });

    const qTabs = Array.from(document.querySelectorAll(".q-tab"));
    qTabs.forEach((btn, idx) => {
      btn.addEventListener("click", () => setMetric(btn.dataset.compMetric));
      btn.addEventListener("keydown", (ev) => {
        if (ev.key === "ArrowRight" || ev.key === "ArrowLeft") {
          ev.preventDefault();
          const next = ev.key === "ArrowRight" ? (idx + 1) % qTabs.length : (idx - 1 + qTabs.length) % qTabs.length;
          qTabs[next].focus();
          setMetric(qTabs[next].dataset.compMetric);
        }
      });
    });

    render();
  }

  return { init, setPair, setMetric };
})();
