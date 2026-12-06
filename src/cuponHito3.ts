// Cupón de bienvenida de demostración. Se activa con ?ref=instagram antes del hash.
const CLAVE = 'patafiel.hito3.cupon';
export const CODIGO_CUPON = 'BIENVENIDA10';
export type CuponHito3 = { codigo: string; origen: string };

export function leerCupon(): CuponHito3 | null {
  try {
    const dato = localStorage.getItem(CLAVE);
    if (!dato) return null;
    const cupon = JSON.parse(dato) as CuponHito3;
    return cupon?.codigo === CODIGO_CUPON && typeof cupon.origen === 'string' ? cupon : null;
  } catch { return null; }
}
export function recibirCupon(): CuponHito3 | null {
  const ref = new URLSearchParams(location.search).get('ref');
  if (ref?.trim() && !leerCupon()) {
    try { localStorage.setItem(CLAVE, JSON.stringify({ codigo: CODIGO_CUPON, origen: ref.trim() })); } catch { /* sin espacio */ }
  }
  return leerCupon();
}
export function gastarCupon(): void {
  try { localStorage.removeItem(CLAVE); } catch { /* sin espacio */ }
}
