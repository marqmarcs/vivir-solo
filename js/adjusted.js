/* ==========================================================================
   js/adjusted.js — Sección aparte: "¿Y si comparamos perfiles parecidos?"
   Publica SOLO la mediana condicional (Q50) para el perfil 30–44 en >=100k,
   aplicando la regla de soporte conjunto a indicadores y contrastes.
   ========================================================================== */

window.VivirSoloAdjusted = (function () {
  let state = {
    data: null,
    byEnt: {},
    entA: "22",
    entB: "15"
  };

  function getPairObj(entA, entB) {
    if (entA === entB) return null;
    const direct = `${entA}-${entB}`;
    const rev = `${entB}-${entA}`;
    if (state.data.contrastes[direct]) return { raw: state.data.contrastes[direct], sign: 1 };
    if (state.data.contrastes[rev]) return { raw: state.data.contrastes[rev], sign: -1 };
    return null;
  }

  function extractDiff(pairWrap, key) {
    if (!pairWrap || !pairWrap.raw[key]) return null;
    const o = pairWrap.raw[key];
    if (pairWrap.sign === 1) return o;
    return { d: -o.d, lo: -o.hi, hi: -o.lo, sig: o.sig };
  }

  function statusBadge(st) {
    if (st === "publicable") return '<span class="badge badge-pub">Publicable</span>';
    if (st === "cautela") return '<span class="badge badge-cau">Con cautela</span>';
    return '<span class="badge badge-ins">Sin soporte conjunto</span>';
  }

  function fmtSignedPP(v) {
    return `${v >= 0 ? "+" : "−"}${Math.abs(v).toFixed(1)} pp`;
  }

  function renderComparison() {
    const stage = document.getElementById("adj-comparison-stage");
    const objA = state.byEnt[state.entA];
    const objB = state.byEnt[state.entB];

    if (objA.ent === objB.ent) {
      stage.innerHTML = `<p>Selecciona dos entidades distintas para comparar la mediana observada frente a la mediana ajustada (Q50).</p>`;
      return;
    }

    const pairWrap = getPairObj(objA.ent, objB.ent);
    const obsDiff = extractDiff(pairWrap, "c");
    const adjDiff = extractDiff(pairWrap, "q");
    const urDiff = extractDiff(pairWrap, "u");

    const obsA = objA.observado.carga;
    const obsB = objB.observado.carga;
    const adjA = objA.ajustado_q50;
    const adjB = objB.ajustado_q50;

    const obsDiffHtml = !obsDiff
      ? `<em>Comparación observada reservada por respaldo insuficiente en al menos una entidad.</em>`
      : obsDiff.sig
      ? `<strong>Diferencia (${objA.abrev} − ${objB.abrev}): ${fmtSignedPP(obsDiff.d)}</strong> · IC 95%: [${fmtSignedPP(obsDiff.lo)}, ${fmtSignedPP(obsDiff.hi)}] (no incluye 0).`
      : `<strong>Diferencia (${objA.abrev} − ${objB.abrev}): ${fmtSignedPP(obsDiff.d)}</strong> · IC 95%: [${fmtSignedPP(obsDiff.lo)}, ${fmtSignedPP(obsDiff.hi)}].<br><em>Con esta muestra, la diferencia es incierta.</em>`;

    let adjDiffHtml = "";
    if (!adjDiff) {
      const missing = [];
      if (adjA.status === "insuficiente") {
        missing.push(`${objA.nombre} (${adjA.soporte.n_joint} hogares y ${adjA.soporte.upm_joint} UPM en 30–44 × ≥100k)`);
      }
      if (adjB.status === "insuficiente") {
        missing.push(`${objB.nombre} (${adjB.soporte.n_joint} hogares y ${adjB.soporte.upm_joint} UPM en 30–44 × ≥100k)`);
      }
      const urNote = urDiff
        ? `<br><span style="color:var(--slate);"><strong>Prueba alternativa urbano/rural (ámbito urbano ≥2.5k):</strong> diferencia de ${fmtSignedPP(urDiff.d)} (IC 95%: [${fmtSignedPP(urDiff.lo)}, ${fmtSignedPP(urDiff.hi)}]) — ${
            urDiff.sig ? "no incluye cero en ámbito urbano general." : "con esta muestra, la diferencia es incierta."
          }</span>`
        : `<br><span style="color:var(--ink-soft);">Tampoco existe soporte conjunto suficiente en la especificación alternativa urbano/rural.</span>`;

      adjDiffHtml = `<strong>Comparación ajustada en ≥100k no publicada:</strong> falta soporte conjunto en ${missing.join(" y ")} (mínimo exigido: 5 hogares y 5 UPM).${urNote}`;
    } else if (adjDiff.sig) {
      adjDiffHtml = `<strong>Diferencia ajustada (${objA.abrev} − ${objB.abrev}): ${fmtSignedPP(adjDiff.d)}</strong> · IC 95%: [${fmtSignedPP(adjDiff.lo)}, ${fmtSignedPP(adjDiff.hi)}] (no incluye 0 · asociación condicional).`;
    } else {
      adjDiffHtml = `<strong>Diferencia ajustada (${objA.abrev} − ${objB.abrev}): ${fmtSignedPP(adjDiff.d)}</strong> · IC 95%: [${fmtSignedPP(adjDiff.lo)}, ${fmtSignedPP(adjDiff.hi)}].<br><em>Con esta muestra, la diferencia es incierta.</em>`;
    }

    stage.innerHTML = `
      <div class="adj-side-by-side">
        <div class="adj-panel">
          <span class="badge badge-obs">RENTAS REPORTADAS EN 2024 · OBSERVADO</span>
          <h3>Qué parte del ingreso se iba en renta</h3>
          <div class="adj-metric-row">
            <span>${objA.nombre} ${statusBadge(obsA.status)}</span>
            <strong>${obsA.status === "insuficiente" ? "Sin respaldo" : `${obsA.med.toFixed(1)}% [${obsA.ci_lo.toFixed(1)}, ${obsA.ci_hi.toFixed(1)}]`}</strong>
          </div>
          <div class="adj-metric-row">
            <span>${objB.nombre} ${statusBadge(obsB.status)}</span>
            <strong>${obsB.status === "insuficiente" ? "Sin respaldo" : `${obsB.med.toFixed(1)}% [${obsB.ci_lo.toFixed(1)}, ${obsB.ci_hi.toFixed(1)}]`}</strong>
          </div>
          <div class="adj-diff-line">${obsDiffHtml}</div>
        </div>

        <div class="adj-panel adj-panel-model">
          <span class="badge badge-adj">ESTIMACIÓN AJUSTADA · MODELO Q50</span>
          <h3>Mediana ajustada (30–44 años, ≥100k hab.)</h3>
          <div class="adj-metric-row">
            <span>${objA.nombre} ${statusBadge(adjA.status)}</span>
            <strong>${adjA.status === "insuficiente" ? "Sin soporte conjunto" : `${adjA.pred.toFixed(1)}% [${adjA.ci_lo.toFixed(1)}, ${adjA.ci_hi.toFixed(1)}]`}</strong>
          </div>
          <div class="adj-metric-row">
            <span>${objB.nombre} ${statusBadge(adjB.status)}</span>
            <strong>${adjB.status === "insuficiente" ? "Sin soporte conjunto" : `${adjB.pred.toFixed(1)}% [${adjB.ci_lo.toFixed(1)}, ${adjB.ci_hi.toFixed(1)}]`}</strong>
          </div>
          <div class="adj-diff-line">${adjDiffHtml}</div>
        </div>
      </div>

      <div style="font-size:0.83rem;color:var(--ink-muted);">
        <strong>Soporte en el perfil conjunto (30–44 años en localidades ≥100 mil hab.):</strong>
        ${objA.nombre}: <strong>${adjA.soporte.n_joint} hogares / ${adjA.soporte.upm_joint} UPM</strong> (de ${objA.muestra.n_main} totales) ·
        ${objB.nombre}: <strong>${adjB.soporte.n_joint} hogares / ${adjB.soporte.upm_joint} UPM</strong> (de ${objB.muestra.n_main} totales).
        En esta especificación aditiva, el perfil fija el contexto de comparación y la brecha estatal estimada es constante entre perfiles.
        <a href="./metodologia.html#comparacion-ajustada" class="inline-method-link">Leer detalle del modelo →</a>
      </div>
    `;
  }

  function renderSupportTable() {
    const wrap = document.getElementById("adj-support-table-wrap");
    const sorted = [...state.data.entidades].sort((a, b) => {
      const aIns = a.ajustado_q50.status === "insuficiente" ? 1 : 0;
      const bIns = b.ajustado_q50.status === "insuficiente" ? 1 : 0;
      if (aIns !== bIns) return aIns - bIns;
      return (b.ajustado_q50.pred || 0) - (a.ajustado_q50.pred || 0);
    });

    const rows = sorted
      .map((e) => {
        const s = e.ajustado_q50.soporte;
        const a = e.ajustado_q50;
        const obs = e.observado.carga;
        const rowCls = a.status === "insuficiente" ? ' class="row-ins"' : "";
        const obsTxt = obs.status === "insuficiente" ? "—" : `${obs.med.toFixed(1)}%`;
        const adjTxt = a.status === "insuficiente" ? "Sin soporte" : `${a.pred.toFixed(1)}% [${a.ci_lo.toFixed(1)}, ${a.ci_hi.toFixed(1)}]`;
        const urTxt =
          a.status === "insuficiente" && a.fallback_urb.status !== "insuficiente"
            ? `${a.fallback_urb.pred.toFixed(1)}% (${a.fallback_urb.status})`
            : a.status === "insuficiente"
            ? "Sin soporte"
            : "—";

        return `
          <tr${rowCls}>
            <td>${e.nombre}</td>
            <td>${e.muestra.n_main}</td>
            <td>${s.n_100k}</td>
            <td><strong>${s.n_joint}</strong></td>
            <td><strong>${s.upm_joint}</strong></td>
            <td>${obsTxt}</td>
            <td>${adjTxt}</td>
            <td>${a.status}</td>
            <td>${urTxt}</td>
          </tr>
        `;
      })
      .join("");

    wrap.innerHTML = `
      <table class="data-table">
        <thead>
          <tr>
            <th>Entidad</th>
            <th>n total</th>
            <th>n ≥100k</th>
            <th>n (30–44 × ≥100k)</th>
            <th>UPM (30–44 × ≥100k)</th>
            <th>Med. obs.</th>
            <th>Q50 ajustada [IC 95%]</th>
            <th>Semáforo Q50</th>
            <th>Alternativa urbano (si falta 100k+)</th>
          </tr>
        </thead>
        <tbody>${rows}</tbody>
      </table>
    `;
  }

  function init({ data }) {
    state.data = data;
    data.entidades.forEach((e) => {
      state.byEnt[e.ent] = e;
    });

    const opts = data.entidades
      .map((e) => {
        const tag = e.ajustado_q50.status === "insuficiente" ? " [sin soporte 100k+]" : "";
        return `<option value="${e.ent}">${e.nombre} (${e.abrev})${tag}</option>`;
      })
      .join("");

    const selA = document.getElementById("adj-state-a");
    const selB = document.getElementById("adj-state-b");
    selA.innerHTML = opts;
    selB.innerHTML = opts;
    selA.value = state.entA;
    selB.value = state.entB;

    selA.addEventListener("change", (ev) => {
      state.entA = ev.target.value;
      renderComparison();
    });
    selB.addEventListener("change", (ev) => {
      state.entB = ev.target.value;
      renderComparison();
    });

    document.querySelectorAll(".adj-preset-row .chip-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        state.entA = btn.dataset.adjA;
        state.entB = btn.dataset.adjB;
        selA.value = state.entA;
        selB.value = state.entB;
        renderComparison();
      });
    });

    renderComparison();
    renderSupportTable();
  }

  return { init };
})();
