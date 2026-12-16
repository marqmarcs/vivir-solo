/* ==========================================================================
   js/calculator.js — "Haz tu cuenta" (Tu escenario vs Rentas reportadas 2024)
   ========================================================================== */

window.VivirSoloCalculator = (function () {
  let state = {
    data: null,
    byEnt: {},
    income: 15000,
    rent: 4500,
    ent: "22"
  };

  function fmtMXN(v) {
    return `$${Math.round(v).toLocaleString("es-MX")}`;
  }

  function render() {
    const out = document.getElementById("calc-output");
    const entObj = state.byEnt[state.ent];
    const obsCarga = entObj.observado.carga;
    const obsRenta = entObj.observado.renta;
    const nac = state.data.nacional;

    const inc = Math.max(0, Number(state.income) || 0);
    const rent = Math.max(0, Number(state.rent) || 0);
    const diff = inc - rent;
    const isDeficit = rent > inc;
    const shortfall = Math.max(0, rent - inc);
    const pct = inc > 0 ? (rent / inc) * 100 : null;

    let barHtml = "";
    let deficitAlertHtml = "";
    let kpisHtml = "";

    if (inc <= 0) {
      barHtml = `
        <div class="budget-big-bar" role="img" aria-label="Ingreso mensual en cero; faltan ${fmtMXN(rent)} pesos al mes solo para cubrir la renta">
          <div class="budget-seg-deficit" style="width:100%;">
            <span>SIN INGRESO EN DINERO · FALTAN ${fmtMXN(rent)} SOLO PARA CUBRIR LA RENTA</span>
          </div>
        </div>
      `;
      deficitAlertHtml = `
        <div class="calc-deficit-alert" role="status">
          Con $0 de ingreso mensual en dinero, <strong>faltan ${fmtMXN(rent)} pesos al mes solo para cubrir la renta</strong>,
          sin contar comida, transporte, servicios ni otros gastos.
        </div>
      `;
      kpisHtml = `
        <div class="calc-kpi-card">
          <div class="kpi-title">La renta que estás viendo (Tu escenario)</div>
          <div class="kpi-num">${fmtMXN(rent)} / mes</div>
          <div class="kpi-ci">Escribe un ingreso positivo para calcular el porcentaje.</div>
        </div>
        <div class="calc-kpi-card is-deficit">
          <div class="kpi-title">Pesos que faltan solo para cubrir la renta</div>
          <div class="kpi-num" style="color:var(--carmine);">Faltan ${fmtMXN(rent)}</div>
          <div class="kpi-ci">Antes de comida, transporte y demás gastos.</div>
        </div>
      `;
    } else if (isDeficit) {
      const incShare = Math.max(18, Math.min(82, (inc / rent) * 100));
      const defShare = 100 - incShare;
      barHtml = `
        <div class="budget-big-bar" role="img" aria-label="Tu escenario presenta déficit: la renta absorbe todo tu ingreso (${fmtMXN(inc)}) y faltan ${fmtMXN(shortfall)} pesos al mes solo para cubrir la renta">
          <div class="budget-seg-rent" style="width:${incShare.toFixed(1)}%;">
            <span>100% DE TU INGRESO</span>
            <span>${fmtMXN(inc)}</span>
          </div>
          <div class="budget-seg-deficit" style="width:${defShare.toFixed(1)}%;">
            <span>FALTAN ${fmtMXN(shortfall)}</span>
            <span>(${pct.toFixed(1)}% del ingreso)</span>
          </div>
        </div>
      `;
      deficitAlertHtml = `
        <div class="calc-deficit-alert" role="status">
          <strong>Déficit mensual: faltan ${fmtMXN(shortfall)} pesos solo para cubrir la renta.</strong>
          La renta que estás viendo (${fmtMXN(rent)}) equivale a <strong>${pct.toFixed(1)}%</strong> de tu ingreso mensual en dinero (${fmtMXN(inc)}).
          A eso todavía habría que sumarle comida, transporte, servicios y otros gastos.
        </div>
      `;
      kpisHtml = `
        <div class="calc-kpi-card is-deficit">
          <div class="kpi-title">Qué parte de tu ingreso se iría en renta</div>
          <div class="kpi-num" style="color:var(--carmine);">${pct.toFixed(1)}%</div>
          <div class="kpi-ci">Renta de ${fmtMXN(rent)} sobre ingreso de ${fmtMXN(inc)}.</div>
        </div>
        <div class="calc-kpi-card is-deficit">
          <div class="kpi-title">Faltante solo para cubrir la renta</div>
          <div class="kpi-num" style="color:var(--carmine);">Faltan ${fmtMXN(shortfall)}</div>
          <div class="kpi-ci">Saldo: −${fmtMXN(shortfall)} / mes (aún faltan todos los demás gastos).</div>
        </div>
      `;
    } else {
      const rentW = Math.min(100, Math.max(0, pct));
      const leftW = 100 - rentW;
      barHtml = `
        <div class="budget-big-bar" role="img" aria-label="Tu escenario: ${pct.toFixed(1)}% se va en renta (${fmtMXN(rent)}) y quedan ${fmtMXN(diff)} antes de otros gastos">
          <div class="budget-seg-rent" style="width:${rentW.toFixed(1)}%;">
            ${rentW >= 18 ? `<span>RENTA · ${pct.toFixed(1)}%</span><span>${fmtMXN(rent)}</span>` : ""}
          </div>
          <div class="budget-seg-left" style="width:${leftW.toFixed(1)}%;">
            ${leftW >= 22 ? `<span>QUEDAN · ${leftW.toFixed(1)}%</span><span>${fmtMXN(diff)}</span>` : ""}
          </div>
        </div>
      `;
      kpisHtml = `
        <div class="calc-kpi-card">
          <div class="kpi-title">Qué parte de tu ingreso se iría en renta</div>
          <div class="kpi-num" style="color:var(--carmine);">${pct.toFixed(1)}%</div>
          <div class="kpi-ci">La renta que estás viendo: ${fmtMXN(rent)} / mes.</div>
        </div>
        <div class="calc-kpi-card">
          <div class="kpi-title">Lo que te quedaría después de pagar la renta</div>
          <div class="kpi-num">${fmtMXN(diff)} / mes</div>
          <div class="kpi-ci">${leftW.toFixed(1)}% libre · antes de comida, transporte y demás gastos.</div>
        </div>
      `;
    }

    // Referencia de Rentas reportadas en 2024
    let benchHtml = "";
    if (obsCarga.status === "insuficiente") {
      const diffNac = pct !== null ? pct - nac.carga.med : null;
      benchHtml = `
        <div class="calc-benchmark-box">
          <div class="calc-benchmark-head">
            <span class="badge badge-obs">RENTAS REPORTADAS EN 2024 · REFERENCIA NACIONAL</span>
            <span class="badge badge-ins">Sin cifra estatal con respaldo en ${entObj.nombre}</span>
          </div>
          <p style="margin:0 0 0.35rem;font-size:0.9rem;">
            <strong>Usamos la mediana nacional (${nac.carga.med.toFixed(1)}%)</strong> porque en <strong>${entObj.nombre}</strong>
            falta una cifra estatal con respaldo suficiente (n = ${entObj.muestra.n_main}, ${entObj.muestra.n_upm} UPM).
          </p>
          <p style="margin:0;font-size:0.87rem;color:var(--ink-muted);">
            En 2024, la mediana nacional observada fue <strong>${nac.carga.med.toFixed(1)}%</strong> del ingreso en dinero
            (renta mediana de <strong>${fmtMXN(nac.renta.med)}/mes</strong>).
            ${
              diffNac !== null
                ? `<strong>Tu escenario (${pct.toFixed(1)}%)</strong> queda <strong>${diffNac >= 0 ? "+" : "−"}${Math.abs(diffNac).toFixed(1)} puntos porcentuales</strong> ${diffNac >= 0 ? "por arriba" : "por debajo"} de esa mediana nacional.`
                : ""
            }
          </p>
        </div>
      `;
    } else {
      const diffPp = pct !== null ? pct - obsCarga.med : null;
      const rentaRefTxt =
        obsRenta.status !== "insuficiente"
          ? `Cuánto pagaban de renta (mediana 2024): <strong>${fmtMXN(obsRenta.med)}/mes</strong>.`
          : `La mediana de renta en pesos de ${entObj.nombre} no tiene respaldo suficiente.`;
      const statusBadge =
        obsCarga.status === "publicable"
          ? '<span class="badge badge-pub">Publicable</span>'
          : '<span class="badge badge-cau">Con cautela</span>';

      benchHtml = `
        <div class="calc-benchmark-box">
          <div class="calc-benchmark-head">
            <span class="badge badge-obs">RENTAS REPORTADAS EN 2024 · ${entObj.nombre.toUpperCase()}</span>
            ${statusBadge}
          </div>
          <p style="margin:0 0 0.35rem;font-size:0.89rem;">
            Qué parte del ingreso se iba en renta en <strong>${entObj.nombre}</strong> (mediana 2024):
            <strong>${obsCarga.med.toFixed(1)}%</strong> (IC 95%: [${obsCarga.ci_lo.toFixed(1)}%, ${obsCarga.ci_hi.toFixed(1)}%]).
            ${rentaRefTxt}
          </p>
          ${
            diffPp !== null
              ? `<p style="margin:0;font-size:0.89rem;">
                   <strong>Tu escenario (${pct.toFixed(1)}%)</strong> está
                   <strong>${diffPp >= 0 ? "+" : "−"}${Math.abs(diffPp).toFixed(1)} puntos porcentuales</strong>
                   ${diffPp >= 0 ? "por arriba" : "por debajo"} de la mediana reportada en 2024 en ${entObj.nombre}.
                 </p>`
              : ""
          }
        </div>
      `;
    }

    // Posición de la renta ingresada respecto al rango central (P25–P75) del estado
    const rr = entObj.observado.renta_rango;
    const nacRR = nac.renta_rango;
    let rangePosHtml = "";
    if (rr && rr.rango_central_ok) {
      const p25 = rr.p25.val;
      const p75 = rr.p75.val;
      const p50ok = rr.p50.status !== "insuficiente";
      const p50 = p50ok ? rr.p50.val : null;
      let posLabel = "";
      let posClass = "";
      let posSentence = "";
      if (rent < p25) {
        posLabel = "Por debajo del rango central";
        posClass = "is-below";
        posSentence = `La renta que estás viendo (<strong>${fmtMXN(rent)}</strong>) está <strong>por debajo</strong> del rango central de ${entObj.nombre} (<strong>${fmtMXN(p25)} a ${fmtMXN(p75)}</strong>).`;
      } else if (rent <= p75) {
        posLabel = "Dentro del rango central";
        posClass = "";
        posSentence = `La renta que estás viendo (<strong>${fmtMXN(rent)}</strong>) está <strong>dentro</strong> del rango central (50% central) de ${entObj.nombre} (<strong>${fmtMXN(p25)} a ${fmtMXN(p75)}</strong>).`;
      } else {
        posLabel = "Por encima del rango central";
        posClass = "is-above";
        posSentence = `La renta que estás viendo (<strong>${fmtMXN(rent)}</strong>) está <strong>por encima</strong> del rango central de ${entObj.nombre} (<strong>${fmtMXN(p25)} a ${fmtMXN(p75)}</strong>).`;
      }

      const maxScale = Math.max(6000, p75 * 1.25, rent * 1.1);
      const toPct = (v) => Math.max(0, Math.min(100, (v / maxScale) * 100));
      const lPct = toPct(p25);
      const wPct = Math.max(2, toPct(p75) - lPct);
      const uPct = toPct(rent);
      const mPct = p50ok ? toPct(p50) : null;

      rangePosHtml = `
        <div class="calc-benchmark-box" style="background:var(--paper);">
          <div class="calc-benchmark-head">
            <strong>Posición frente al rango central de rentas en ${entObj.nombre} (2024)</strong>
            <span class="range-pos-badge ${posClass}">${posLabel}</span>
          </div>
          <p style="margin:0 0 0.45rem;font-size:0.88rem;">${posSentence}</p>
          <div class="range-track" role="img" aria-label="Rango central de ${fmtMXN(p25)} a ${fmtMXN(p75)}; tu renta ${fmtMXN(rent)} está ${posLabel.toLowerCase()}">
            <div class="range-iqr-bar" style="left:${lPct.toFixed(1)}%; width:${wPct.toFixed(1)}%;"></div>
            ${p50ok ? `<div class="range-median-dot" style="left:${mPct.toFixed(1)}%;" title="Mediana estatal: ${fmtMXN(p50)}"></div>` : ""}
            <div class="range-user-pin" style="left:${uPct.toFixed(1)}%;" title="La renta que estás viendo: ${fmtMXN(rent)}"></div>
          </div>
          <div class="range-scale-ticks">
            <span>$0</span>
            <span>Rango central 2024: ${fmtMXN(p25)} – ${fmtMXN(p75)}</span>
            <span>${fmtMXN(maxScale)}</span>
          </div>
        </div>
      `;
    } else if (nacRR) {
      const p25n = nacRR.p25.val;
      const p75n = nacRR.p75.val;
      const posNac = rent < p25n ? "por debajo" : rent <= p75n ? "dentro" : "por encima";
      rangePosHtml = `
        <div class="calc-benchmark-box" style="background:var(--paper);">
          <div class="calc-benchmark-head">
            <strong>Rango central de rentas (referencia nacional · 2024)</strong>
            <span class="badge badge-ins">Sin rango central estatal completo en ${entObj.nombre}</span>
          </div>
          <p style="margin:0;font-size:0.87rem;">
            En ${entObj.nombre} falta precisión en P25 o P75 para trazar su rango central completo.
            Como referencia nacional (ENIGH 2024), el 50% central estuvo entre <strong>${fmtMXN(p25n)} y ${fmtMXN(p75n)}</strong> al mes:
            tu renta (<strong>${fmtMXN(rent)}</strong>) queda <strong>${posNac}</strong> de ese rango nacional.
          </p>
        </div>
      `;
    }

    out.innerHTML = `
      <div class="budget-hero-head">
        <span class="badge badge-user">TU ESCENARIO</span>
        <span style="font-family:var(--font-mono);font-size:0.78rem;color:var(--ink-soft);">
          Ingreso en dinero: ${fmtMXN(inc)} · Renta que estás viendo: ${fmtMXN(rent)}
        </span>
      </div>

      ${barHtml}
      ${deficitAlertHtml}
      <div class="calc-kpis">${kpisHtml}</div>
      ${benchHtml}
      ${rangePosHtml}

      <p class="calc-disclaimer">
        <strong>Aclaración:</strong> «Tu escenario» usa el monto que escribiste como supuesto. Las <strong>rentas reportadas en 2024</strong>
        provienen de la ENIGH 2024 y reflejan lo que pagaban personas que ya vivían solas en ese año, no necesariamente precios de anuncios nuevos hoy.
      </p>
    `;
  }

  function init({ data }) {
    state.data = data;
    data.entidades.forEach((e) => {
      state.byEnt[e.ent] = e;
    });

    const sel = document.getElementById("calc-state");
    sel.innerHTML = data.entidades
      .map((e) => `<option value="${e.ent}">${e.nombre} (${e.abrev})</option>`)
      .join("");
    sel.value = state.ent;

    const incEl = document.getElementById("calc-income");
    const rentEl = document.getElementById("calc-rent");

    const sync = () => {
      state.income = parseFloat(incEl.value);
      state.rent = parseFloat(rentEl.value);
      state.ent = sel.value;
      render();
    };

    incEl.addEventListener("input", sync);
    rentEl.addEventListener("input", sync);
    sel.addEventListener("change", sync);
    document.getElementById("calc-form").addEventListener("submit", (ev) => {
      ev.preventDefault();
      sync();
    });

    document.querySelectorAll(".calc-preset-row .chip-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        incEl.value = btn.dataset.inc;
        rentEl.value = btn.dataset.rent;
        sel.value = btn.dataset.ent;
        sync();
      });
    });

    render();
  }

  return { init };
})();
