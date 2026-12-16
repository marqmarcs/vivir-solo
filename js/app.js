/* ==========================================================================
   js/app.js — Orquestador de la portada e interacciones principales
   ========================================================================== */

(function () {
  function fmtMXN(v) {
    return `$${Math.round(v).toLocaleString("es-MX")}`;
  }

  function renderNationalStrip(nac) {
    const strip = document.getElementById("national-strip");
    strip.innerHTML = `
      <div class="nat-card nat-card-accent">
        <div class="nat-label">Qué parte del ingreso se iba en renta (mediana nacional · 2024)</div>
        <div class="nat-value">${nac.carga.med.toFixed(1)}%</div>
        <div class="nat-note">Mitad de la distribución ponderada · P90 nacional: ${nac.p90_carga.val.toFixed(1)}%</div>
        <div class="nat-ci">IC 95%: [${nac.carga.ci_lo.toFixed(1)}%, ${nac.carga.ci_hi.toFixed(1)}%]</div>
      </div>

      <div class="nat-card">
        <div class="nat-label">Cuánto pagaban de renta (mediana nacional · 2024)</div>
        <div class="nat-value">${fmtMXN(nac.renta.med)} / mes</div>
        <div class="nat-note">Renta mensual reportada por personas que vivían solas</div>
        <div class="nat-ci">IC 95%: [${fmtMXN(nac.renta.ci_lo)}, ${fmtMXN(nac.renta.ci_hi)}]</div>
      </div>

      <div class="nat-card">
        <div class="nat-label">Cuánto les quedaba después de pagar la renta (mediana · 2024)</div>
        <div class="nat-value">${fmtMXN(nac.saldo.med)} / mes</div>
        <div class="nat-note">Antes de comida, transporte, servicios y otros gastos</div>
        <div class="nat-ci">IC 95%: [${fmtMXN(nac.saldo.ci_lo)}, ${fmtMXN(nac.saldo.ci_hi)}]</div>
      </div>
    `;
  }

  async function boot() {
    try {
      const [dataRes, svgRes] = await Promise.all([
        fetch("./data/vivir_solo_enigh2024.json"),
        fetch("./data/mexico_estados_svg.json")
      ]);
      if (!dataRes.ok || !svgRes.ok) {
        throw new Error("No se pudieron cargar los archivos JSON en ./data/");
      }
      const [data, svgData] = await Promise.all([dataRes.json(), svgRes.json()]);

      renderNationalStrip(data.nacional);

      window.VivirSoloComparator.init({ data });
      window.VivirSoloMap.init({
        data,
        svgData,
        onSendToComparator: (entCode) => {
          const other = entCode === "15" ? "22" : "15";
          window.VivirSoloComparator.setPair(entCode, other);
          document.getElementById("comparador").scrollIntoView({ behavior: "smooth" });
        }
      });
      window.VivirSoloCalculator.init({ data });
      window.VivirSoloAdjusted.init({ data });
    } catch (err) {
      const main = document.getElementById("contenido-principal");
      main.innerHTML = `
        <div class="container" style="padding:2rem 1rem;">
          <div class="calc-deficit-alert">
            Error al cargar los datos de la aplicación: ${err.message}.
            Si abriste <code>index.html</code> con <code>file://</code>, sírvelo con un servidor local
            (<code>python -m http.server 8080</code>).
          </div>
        </div>
      `;
    }
  }

  document.addEventListener("DOMContentLoaded", boot);
})();
