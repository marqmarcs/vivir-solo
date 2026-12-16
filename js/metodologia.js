/* ==========================================================================
   js/metodologia.js — Hidrata tablas verificadas en metodologia.html desde
   ./data/vivir_solo_enigh2024.json para mantener sincronía 100% con R
   ========================================================================== */

(function () {
  async function boot() {
    try {
      const res = await fetch("./data/vivir_solo_enigh2024.json");
      if (!res.ok) throw new Error("No se pudo cargar ./data/vivir_solo_enigh2024.json");
      const data = await res.json();

      // 1. Tabla de flujo de exclusiones
      const flowWrap = document.getElementById("method-flow-table");
      if (flowWrap && Array.isArray(data.flujo_exclusiones)) {
        const rows = data.flujo_exclusiones
          .map((r) => {
            const pctM = r.paso >= 3 ? `${Number(r.pct_muestra_vs_unip_rent).toFixed(2)}%` : "—";
            const pctN = r.paso >= 3 ? `${Number(r.pct_N_vs_unip_rent).toFixed(2)}%` : "—";
            return `
              <tr>
                <td>${r.etapa}</td>
                <td>${Number(r.n_muestra).toLocaleString("es-MX")}</td>
                <td>${Number(r.N_ponderado).toLocaleString("es-MX")}</td>
                <td>${pctM}</td>
                <td>${pctN}</td>
              </tr>
            `;
          })
          .join("");

        flowWrap.innerHTML = `
          <table class="data-table">
            <thead>
              <tr>
                <th>Etapa del filtro</th>
                <th>Entrevistados (n)</th>
                <th>Representados (N̂)</th>
                <th>% n vs. unip. rent.</th>
                <th>% N̂ vs. unip. rent.</th>
              </tr>
            </thead>
            <tbody>${rows}</tbody>
          </table>
        `;
      }

      // 2. Tabla de conciliación del ingreso trimestral ponderado (MDP)
      const recWrap = document.getElementById("method-reconcil-table");
      if (recWrap && data.reconciliacion && data.reconciliacion.suma_ponderada_trim_MDP) {
        const s = data.reconciliacion.suma_ponderada_trim_MDP;
        const tot = s.ing_cor;
        const pct = (v) => `${((v / tot) * 100).toFixed(2)}%`;
        const items = [
          ["Ingreso corriente total (ing_cor)", s.ing_cor, data.reconciliacion.n - 2],
          ["Ingreso corriente monetario (ing_mon_trim)", s.ing_mon_trim, data.reconciliacion.n - 4],
          ["Remuneraciones en especie (remu_espec, G4)", s.remu_espec, data.reconciliacion.n_remu_espec_pos],
          ["Regalos en especie de hogares (transf_hog, G5)", s.transf_hog, data.reconciliacion.n_transf_hog_pos],
          ["Transferencias en especie de instituciones (trans_inst, G6)", s.trans_inst, data.reconciliacion.n_trans_inst_pos],
          ["Autoconsumo efectivo de negocios (noagro + agro)", s.neg_auto_eff, data.reconciliacion.n_noag_auto_eff_pos + data.reconciliacion.n_agro_auto_eff_pos],
          ["Otros montos no monetarios de negocios (noagro)", s.neg_otros_eff, data.reconciliacion.n_noag_otros_eff_pos],
          ["Alquiler imputado (estim_alqu, G7)", s.estim_alqu, data.reconciliacion.n_estim_alqu_pos]
        ];
        const rows = items
          .map(
            ([label, val, nPos], idx) => `
            <tr${idx <= 1 ? ' style="font-weight:700;"' : ""}>
              <td>${label}</td>
              <td>$${Number(val).toLocaleString("es-MX", { minimumFractionDigits: 2, maximumFractionDigits: 2 })} MDP</td>
              <td>${pct(val)}</td>
              <td>${Number(nPos).toLocaleString("es-MX")}</td>
            </tr>
          `
          )
          .join("");

        recWrap.innerHTML = `
          <table class="data-table">
            <thead>
              <tr>
                <th>Componente trimestral (universo n = 1,957)</th>
                <th>Suma ponderada (MDP)</th>
                <th>% de ing_cor</th>
                <th>Hogares con monto &gt; 0</th>
              </tr>
            </thead>
            <tbody>${rows}</tbody>
          </table>
        `;
      }

      // 3. Conteo real del semáforo por indicador
      const semEl = document.getElementById("method-semaforo-counts");
      if (semEl && data.meta && data.meta.cobertura_semaforo) {
        const c = data.meta.cobertura_semaforo;
        const fmtC = (o) => `${o.publicable || 0} publicables, ${o.cautela || 0} con cautela y ${o.insuficiente || 0} sin respaldo`;
        semEl.innerHTML = `
          <strong>Resultado en las 32 entidades:</strong>
          <em>Cuánto pagaban de renta (P50):</em> ${fmtC(c.obs_renta)} ·
          <em>Rango central P25–P75 completo:</em> <strong>${c.obs_renta_rango_central} de 32 entidades</strong> ·
          <em>Qué parte del ingreso se iba en renta:</em> ${fmtC(c.obs_carga)} ·
          <em>Cuánto les quedaba después de pagar la renta:</em> ${fmtC(c.obs_saldo)} ·
          <em>P90 observado de carga:</em> ${fmtC(c.obs_p90)} (14 entidades).
        `;
      }

      // 4. Tabla diagnóstica de P99 (Nacional + top 10 estados por muestra)
      const p99Wrap = document.getElementById("method-p99-table");
      if (p99Wrap && Array.isArray(data.p99_diagnostico_top)) {
        const fmtP = (v) => `$${Math.round(v).toLocaleString("es-MX")}`;
        const rows = data.p99_diagnostico_top
          .map((r) => {
            const isNac = r.ent === "00";
            const cls = isNac ? ' style="font-weight:700;background:#FFFCE2;"' : r.p99_status === "insuficiente" ? ' class="row-ins"' : "";
            const dec =
              r.p99_status === "insuficiente"
                ? "Muestra insuficiente"
                : r.p99_status === "cautela"
                ? "Con cautela ($25,000)"
                : "Publicable";
            return `
              <tr${cls}>
                <td>${r.nombre}</td>
                <td>${r.n}</td>
                <td>${r.n_ge} / ${r.upm_ge}</td>
                <td>${r.n_ties}</td>
                <td>${fmtP(r.rep_min)} – ${fmtP(r.rep_max)}</td>
                <td>${Number(r.cv_rep).toFixed(1)}% / ${Number(r.cv_eff).toFixed(1)}%</td>
                <td>${dec}</td>
              </tr>
            `;
          })
          .join("");

        p99Wrap.innerHTML = `
          <table class="data-table">
            <thead>
              <tr>
                <th>Dominio (Nacional + 10 estados con mayor muestra)</th>
                <th>n renta</th>
                <th>Hogares / UPM ≥ P99</th>
                <th>Empates en P99</th>
                <th>Rango en 500 réplicas</th>
                <th>CV réplicas / eff.</th>
                <th>Publicación P99</th>
              </tr>
            </thead>
            <tbody>${rows}</tbody>
          </table>
        `;
      }
    } catch (err) {
      console.error("Error cargando datos en metodologia.html:", err);
    }
  }

  document.addEventListener("DOMContentLoaded", boot);
})();
