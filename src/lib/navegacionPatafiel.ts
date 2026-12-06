/**
 * Navegación SPA con fragmentos (#/ruta).
 * Mantiene compatibilidad con Vite estático y con la PWA del taller 13:
 * al cambiar de vista no se solicita un HTML distinto al servidor.
 */
export function prepararRuta<R extends string>(permitidas: readonly R[], predeterminada: R): R {
  const actual = window.location.hash as R;
  if (permitidas.includes(actual)) return actual;
  window.history.replaceState(
    window.history.state,
    '',
    `${window.location.pathname}${window.location.search}${predeterminada}`
  );
  return predeterminada;
}

export function cambiarRuta(ruta: string): void {
  window.location.hash = ruta;
}

export function rutaDeAcceso(): void {
  window.history.replaceState(
    window.history.state,
    '',
    `${window.location.pathname}${window.location.search}#/login`
  );
}
