import { LitElement, css, html } from "lit";

// El módulo de pago de prueba de PATAFIEL: un componente web hecho con Lit.
// El contrato con quien lo use (está también en LEEME.md):
//   entran por atributos: monto, pedido, cupon
//   salen por eventos:    pago-completado, pago-rechazado
// La pasarela es SIMULADA: no se conecta a ningún banco ni cobra nada.

// Las dos tarjetas de prueba, iguales para todos los proyectos.
const APROBADA = "4242424242424242";
const RECHAZADA = "4000000000000002";

// Los cupones que conoce el módulo y cuánto descuentan (por ciento).
const CUPONES: Record<string, number> = { BIENVENIDA10: 10 };

type Estado = "listo" | "procesando" | "aprobado" | "rechazado";

// Lo que lleva cada evento en su detail.
export interface PagoCompletado {
  pedido: string;
  monto: number;        // lo que se cobró, ya con el descuento
  cupon: string | null; // el cupón aplicado, si había uno válido
  referencia: string;
}

export interface PagoRechazado {
  pedido: string;
  motivo: string;
}

function dinero(valor: number): string {
  return valor.toLocaleString("es-EC", { style: "currency", currency: "USD" });
}

export class ModuloPago extends LitElement {
  // Los atributos del contrato. Lit los vigila: si el atributo
  // cambia, el componente se vuelve a pintar.
  static properties = {
    monto: { type: Number },
    pedido: { type: String },
    cupon: { type: String },
    // Estado propio: no es un atributo, nadie lo pasa de afuera.
    estado: { state: true },
    errores: { state: true },
    mensaje: { state: true },
  };

  declare monto: number;
  declare pedido: string;
  declare cupon: string;
  declare estado: Estado;
  declare errores: Record<string, string>;
  declare mensaje: string;

  constructor() {
    super();
    this.monto = 0;
    this.pedido = "";
    this.cupon = "";
    this.estado = "listo";
    this.errores = {};
    this.mensaje = "";
  }

  // El cupón se busca en mayúsculas y sin espacios.
  private get cuponValido(): string | null {
    const codigo = (this.cupon ?? "").trim().toUpperCase();
    return codigo in CUPONES ? codigo : null;
  }

  private get descuento(): number {
    const codigo = this.cuponValido;
    if (codigo === null) return 0;
    return Math.round(this.monto * CUPONES[codigo]) / 100;
  }

  private get total(): number {
    return Math.round((this.monto - this.descuento) * 100) / 100;
  }

  // Revisa los tres campos. Devuelve el texto de error de cada uno.
  private revisar(datos: FormData): Record<string, string> {
    const errores: Record<string, string> = {};
    const numero = String(datos.get("numero")).replace(/\s/g, "");
    const vence = String(datos.get("vence")).trim();
    const cvc = String(datos.get("cvc")).trim();
    if (numero === "") {
      errores.numero = "Error: escriba el número de la tarjeta de prueba.";
    } else if (numero !== APROBADA && numero !== RECHAZADA) {
      errores.numero = "Error: use una de las dos tarjetas de prueba. " +
        "Este módulo no acepta tarjetas reales.";
    }
    if (!/^(0[1-9]|1[0-2])\/\d{2}$/.test(vence)) {
      errores.vence = "Error: escriba el mes y el año como MM/AA, " +
        "por ejemplo 12/30.";
    }
    if (!/^\d{3}$/.test(cvc)) {
      errores.cvc = "Error: el código de seguridad son tres números.";
    }
    return errores;
  }

  private async pagar(evento: SubmitEvent): Promise<void> {
    evento.preventDefault();
    const form = evento.currentTarget as HTMLFormElement;
    const datos = new FormData(form);
    this.errores = this.revisar(datos);
    if (Object.keys(this.errores).length > 0) {
      this.mensaje = "No se pagó. Corrija los campos marcados.";
      await this.updateComplete;
      this.renderRoot.querySelector<HTMLElement>('[aria-invalid="true"]')
        ?.focus();
      return;
    }

    // Como una pasarela real: primero «procesando», después la respuesta.
    this.estado = "procesando";
    this.mensaje = "Procesando el pago…";
    await new Promise((listo) => setTimeout(listo, 1500));

    const numero = String(datos.get("numero")).replace(/\s/g, "");
    if (numero === APROBADA) {
      const detalle: PagoCompletado = {
        pedido: this.pedido,
        monto: this.total,
        cupon: this.cuponValido,
        referencia: "SIM-" + Date.now().toString(36).toUpperCase(),
      };
      this.estado = "aprobado";
      this.mensaje = "Pago aprobado: " + dinero(this.total) +
        ". Referencia " + detalle.referencia + ".";
      this.avisar("pago-completado", detalle);
    } else {
      const detalle: PagoRechazado = {
        pedido: this.pedido,
        motivo: "La tarjeta fue rechazada.",
      };
      this.estado = "rechazado";
      this.mensaje = "Pago rechazado: la tarjeta fue rechazada. " +
        "No se cobró nada. Puede intentar con otra tarjeta.";
      this.avisar("pago-rechazado", detalle);
    }
    // El resultado se anuncia (role="status") y el foco va a él.
    await this.updateComplete;
    this.renderRoot.querySelector<HTMLElement>("#resultado")?.focus();
  }

  // Los avisos suben: el módulo no sabe quién escucha ni qué hace.
  // composed: true deja salir el evento de la sombra del componente.
  private avisar(nombre: string, detalle: object): void {
    this.dispatchEvent(new CustomEvent(nombre, {
      detail: detalle, bubbles: true, composed: true,
    }));
  }

  private campo(id: string, etiqueta: string, ayuda: string,
    extra: { inputmode: string; autocomplete: string; maxlength: number }) {
    const error = this.errores[id] ?? "";
    return html`
      <label for=${id}>${etiqueta}</label>
      <input id=${id} name=${id} required
        inputmode=${extra.inputmode} autocomplete=${extra.autocomplete}
        maxlength=${extra.maxlength}
        aria-invalid=${error !== ""}
        aria-describedby=${id + "-ayuda " + id + "-error"}
        ?disabled=${this.estado === "procesando"}>
      <p id=${id + "-ayuda"} class="ayuda">${ayuda}</p>
      <p id=${id + "-error"} class="error">${error}</p>`;
  }

  render() {
    const codigo = this.cuponValido;
    const escrito = (this.cupon ?? "").trim();
    return html`
      <section aria-labelledby="titulo-pago">
        <h2 id="titulo-pago">Pago de prueba</h2>
        <p class="nota">No se cobra dinero real. Use la tarjeta
          4242 4242 4242 4242 (se aprueba) o la 4000 0000 0000 0002
          (se rechaza).</p>

        <dl>
          <dt>Pedido</dt><dd>${this.pedido || "—"}</dd>
          <dt>Monto</dt><dd>${dinero(this.monto)}</dd>
          ${codigo ? html`
            <dt>Cupón ${codigo}</dt><dd>−${dinero(this.descuento)}</dd>` : ""}
          <dt>Total a pagar</dt><dd><strong>${dinero(this.total)}</strong></dd>
        </dl>
        ${escrito !== "" && codigo === null ? html`
          <p>El cupón «${escrito}» no es válido: se cobra el monto
            completo.</p>` : ""}

        ${this.estado === "aprobado" ? "" : html`
          <label for="cupon-ingresado">Cupón de descuento</label>
          <input id="cupon-ingresado" type="text" autocomplete="off"
            .value=${this.cupon ?? ""}
            @change=${(e: Event) => { this.cupon = (e.target as HTMLInputElement).value.trim().toUpperCase(); }}
            ?disabled=${this.estado === "procesando"}
            aria-describedby="ayuda-cupon" />
          <p id="ayuda-cupon" class="ayuda">Para esta demostración: BIENVENIDA10.</p>
          <form novalidate autocomplete="off" @submit=${this.pagar}>
            ${this.campo("numero", "Número de la tarjeta",
              "16 números, con o sin espacios.",
              { inputmode: "numeric", autocomplete: "off", maxlength: 19 })}
            ${this.campo("vence", "Vence (MM/AA)", "Por ejemplo, 12/30.",
              { inputmode: "numeric", autocomplete: "off", maxlength: 5 })}
            ${this.campo("cvc", "Código de seguridad (CVC)",
              "Tres números; en la prueba, cualquiera.",
              { inputmode: "numeric", autocomplete: "off", maxlength: 3 })}
            <button type="submit" ?disabled=${this.estado === "procesando"}>
              ${this.estado === "procesando"
                ? "Procesando…" : "Pagar " + dinero(this.total)}
            </button>
          </form>`}

        <p id="resultado" class=${"resultado " + this.estado}
          role="status" tabindex="-1">${this.mensaje}</p>
      </section>`;
  }

  // Los estilos viven dentro del componente: no chocan con los de la página.
  static styles = css`
    :host { display: block; font: inherit; color: #183d38;
      border: 2px solid #267e73; border-radius: .5rem; padding: 1rem;
      max-width: 28rem; }
    h2 { margin: 0 0 .5rem; font-size: 1.25rem; }
    .nota { background: #fbf5e6; padding: .5rem; border-radius: .3rem; }
    dl { display: grid; grid-template-columns: auto auto; gap: .2rem 1rem; }
    dd { margin: 0; text-align: right; }
    label { display: block; margin-top: .8rem; font-weight: 600; }
    input { display: block; width: 100%; box-sizing: border-box;
      padding: .5rem; font: inherit; }
    [aria-invalid="true"] { border: 2px solid #b3261e; }
    .ayuda { margin: .2rem 0 0; font-size: .9rem; color: #4b5563; }
    .error { margin: .2rem 0 0; color: #b3261e; font-weight: 600; }
    .error:empty, .ayuda:empty { display: none; }
    button { margin-top: 1rem; padding: .7rem 1.2rem; font: inherit; background: #267e73; color: white; border: 0; border-radius: .5rem; cursor: pointer; } button:disabled { opacity: .6; cursor: wait; }
    :focus-visible { outline: 3px solid #267e73; outline-offset: 2px; }
    .resultado { min-height: 1.5rem; font-weight: 600; }
    .resultado.aprobado::before { content: "✓ "; }
    .resultado.rechazado::before { content: "✗ "; }
  `;
}

// Se registra una sola vez, aunque el script se cargue dos veces.
if (!customElements.get("modulo-pago")) {
  customElements.define("modulo-pago", ModuloPago);
}
