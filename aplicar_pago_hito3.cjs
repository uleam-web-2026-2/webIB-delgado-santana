// Aplica una integración mínima del Hito 3 SIN reemplazar archivos completos.
// Ejecutar con: node aplicar_pago_hito3.cjs (en la raíz del repositorio).
const fs = require('node:fs');
const path = require('node:path');
const root = process.cwd();

function leer(rel) {
  const f = path.join(root, rel);
  if (!fs.existsSync(f)) throw new Error(`Falta ${rel}. Ejecuta este script en la raíz de PATAFIEL.`);
  return fs.readFileSync(f, 'utf8');
}
function reemplazarUna(texto, buscar, insertar, archivo) {
  const partes = texto.split(buscar);
  if (partes.length !== 2) throw new Error(`No encontré una coincidencia única en ${archivo}. No se modificó ningún archivo. La versión del proyecto es diferente; envíame el error.`);
  return partes.join(insertar);
}

const rutaSolicitudes = 'src/SolicitudesPatafiel.svelte';
const rutaShell = 'src/PatafielShell.svelte';
const rutaSW = 'public/sw.js';
let solicitudes = leer(rutaSolicitudes);
let shell = leer(rutaShell);
let sw = leer(rutaSW);
let huboCambios = false;

if (!solicitudes.includes("import PagoHito3 from './PagoHito3.svelte'")) {
  solicitudes = reemplazarUna(solicitudes,
    "import ChatPatafiel from './ChatPatafiel.svelte';",
    "import ChatPatafiel from './ChatPatafiel.svelte';\n  import PagoHito3 from './PagoHito3.svelte';",
    rutaSolicitudes);
  const bloque = `          {#if rol === 'cliente' && s.modalidad !== null && s.estado === 'completada' &&
            pago && pago.estado_pago_servicio === 'pendiente' &&
            (s.tarifa_propuesta ?? s.total_pagar ?? 0) > 0}
            <PagoHito3 solicitudId={s.solicitud_id}
              monto={s.tarifa_propuesta ?? s.total_pagar ?? 0}
              onRegistrado={() => { void cargar(); }} />
          {/if}

`;
  // Ajustar avisos: los pagos bancarios siguen siendo manuales; el módulo es simulado.
  solicitudes = solicitudes.replace(
    "? 'El cuidador confirmó que recibió el dinero.'",
    "? 'El pago quedó registrado en PATAFIEL.'");
  solicitudes = solicitudes.replace(
    "? 'El servicio finalizó; falta que el cuidador confirme el cobro.'",
    "? 'El servicio finalizó y el pago está pendiente. Puedes usar el pago de prueba o coordinar el cobro con el cuidador.'");
  solicitudes = solicitudes.replace(
    "? 'Coordinen por chat si pagarán en efectivo o por transferencia. PATAFIEL no procesa el pago.'",
    "? 'Los pagos en efectivo o transferencia se coordinan por chat. El módulo con tarjeta es únicamente una prueba académica.'");
  solicitudes = reemplazarUna(solicitudes,
    '          {#if s.modalidad === null}',
    bloque + '          {#if s.modalidad === null}',
    rutaSolicitudes);
  huboCambios = true;
}

if (!shell.includes("import CuponHito3 from './CuponHito3.svelte'")) {
  shell = reemplazarUna(shell,
    "import CambiarClave from './CambiarClave.svelte';",
    "import CambiarClave from './CambiarClave.svelte';\n  import CuponHito3 from './CuponHito3.svelte';",
    rutaShell);
  shell = reemplazarUna(shell, '</script>', '</script>\n<CuponHito3 />', rutaShell);
  huboCambios = true;
}

if (!sw.includes('url.pathname.includes("modulo-pago")')) {
  const patron = /(\b(?:const|let)\s+url\s*=\s*new URL\([^;\n]+\);)/;
  if (!patron.test(sw)) {
    throw new Error('No encontré la creación de URL en public/sw.js. No se modificó ningún archivo. Envíame ese archivo para adaptar la exclusión del módulo.');
  }
  sw = sw.replace(patron, '$1\n  // Hito 3: el pago NO se guarda en caché.\n  if (url.pathname.includes("modulo-pago")) return;');
  huboCambios = true;
}

// Validamos todos los cambios ANTES de escribir alguno.
if (!huboCambios) {
  console.log('La integración del Hito 3 ya estaba aplicada. No cambié nada.');
} else {
  fs.writeFileSync(path.join(root, rutaSolicitudes), solicitudes);
  fs.writeFileSync(path.join(root, rutaShell), shell);
  fs.writeFileSync(path.join(root, rutaSW), sw);
  console.log('Cambios aplicados a SolicitudesPatafiel.svelte, PatafielShell.svelte y public/sw.js.');
  console.log('El pago de prueba se muestra al cliente solo en servicios completados y pendientes de pago.');
}
