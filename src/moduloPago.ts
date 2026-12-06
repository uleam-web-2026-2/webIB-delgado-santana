// Hito 3 · Carga el microfrontend Lit desde OTRO Static Site en Render.
// No se instala Lit en PATAFIEL.
const URL_MODULO: string = import.meta.env.VITE_MODULO_PAGO_URL || '';
const ESPERA_MS = 8000;
let pendiente: Promise<void> | null = null;

export function cargarModuloPago(): Promise<void> {
  if (customElements.get('modulo-pago')) return Promise.resolve();
  if (pendiente) return pendiente;
  pendiente = new Promise<void>((resolver, rechazar) => {
    if (!URL_MODULO || !/^https?:\/\//.test(URL_MODULO)) {
      rechazar(new Error('Falta configurar VITE_MODULO_PAGO_URL'));
      return;
    }
    const script = document.createElement('script');
    script.type = 'module';
    script.src = URL_MODULO;
    let terminado = false;
    const finalizar = (error?: Error) => {
      if (terminado) return;
      terminado = true;
      clearTimeout(reloj);
      if (error) {
        script.remove();
        rechazar(error);
      } else resolver();
    };
    const reloj = window.setTimeout(() => finalizar(new Error('No respondió el módulo de pago')), ESPERA_MS);
    script.onerror = () => finalizar(new Error('No cargó el módulo de pago'));
    customElements.whenDefined('modulo-pago').then(() => finalizar()).catch(() => finalizar(new Error('No pudo registrarse el módulo')));
    document.head.append(script);
  });
  pendiente.catch(() => { pendiente = null; });
  return pendiente;
}
