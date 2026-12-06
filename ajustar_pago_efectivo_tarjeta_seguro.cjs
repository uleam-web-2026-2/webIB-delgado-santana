// PATAFIEL Hito 3: integrar la elección del cliente sin borrar la configuración del cuidador.
// Ejecutar SOLO desde la raíz: node ajustar_pago_efectivo_tarjeta_seguro.cjs
// Mantiene intactos Supabase, la pasarela Lit y las preferencias actuales del cuidador.
const fs = require('node:fs');
const path = require('node:path');

const root = process.cwd();
const gitDir = path.join(root, '.git');
const archivo = path.join(root, 'src', 'SolicitudesPatafiel.svelte');
const nuevoComponente = path.join(root, 'src', 'PagoHito3.svelte');

if (!fs.existsSync(gitDir) || !fs.existsSync(archivo) || !fs.existsSync(nuevoComponente)) {
  console.error('ERROR: ejecuta el script desde la carpeta principal webIB-delgado-santana, con el ZIP ya copiado.');
  process.exit(1);
}

const actual = fs.readFileSync(archivo, 'utf8');
let contenido = actual;
const marcadorAnterior = 'PATAFIEL H3: efectivo o tarjeta de prueba';
const panelCuidador = /\{#if rol === 'cuidador' && modo === 'solicitudes'\}\s*(?:<!--[\s\S]*?-->\s*)?<section class="preferencia-panel"[\s\S]*?<\/section>\s*\{\/if\}/g;
const bloqueMetodos = /\{#if s\.modalidad !== null && pago(?: && rol === 'cuidador')?\}\s*<div class="preferencia-tarjeta">[\s\S]*?<\/div>\s*\{\/if\}/g;

function unico(texto, exp, nombre) {
  const matches = [...texto.matchAll(exp)];
  if (matches.length !== 1) throw new Error(`No se identificó un único bloque de ${nombre}. No se ha modificado el archivo.`);
  return matches[0][0];
}

try {
  // Si se ejecutó el ZIP anterior, restaurar SOLO el panel del cuidador desde su copia.
  if (contenido.includes(marcadorAnterior)) {
    const respaldoViejo = path.join(gitDir, 'respaldo-solicitudes-h3-efectivo-tarjeta.svelte');
    if (!fs.existsSync(respaldoViejo)) {
      throw new Error('El ajuste anterior quitó el selector del cuidador y falta su respaldo. No se modificó nada.');
    }
    const original = fs.readFileSync(respaldoViejo, 'utf8');
    const panelOriginal = unico(original, panelCuidador, 'panel del cuidador en el respaldo');
    if (!panelOriginal.includes('preferencia-form') || !panelOriginal.includes('guardarPreferenciaPago')) {
      throw new Error('El respaldo no contiene el formulario del cuidador. No se modificó nada.');
    }
    const panelActual = unico(contenido, panelCuidador, 'panel del cuidador actual');
    contenido = contenido.replace(panelActual, panelOriginal);
  }

  // Esta sección informativa duplicaba opciones en la pantalla del cliente.
  // Se conserva en el cuidador junto con su selector histórico, sin cambiar datos.
  const bannerActual = unico(contenido, bloqueMetodos, 'tarjeta informativa de métodos');
  if (!bannerActual.includes('preferencia-tarjeta')) throw new Error('Bloque de métodos inesperado.');
  const bannerNuevo = bannerActual.replace(
    "{#if s.modalidad !== null && pago}",
    "{#if s.modalidad !== null && pago && rol === 'cuidador'}"
  );
  contenido = contenido.replace(bannerActual, bannerNuevo);

  // El cliente ve efectivo o tarjeta SOLO dentro de PagoHito3.svelte.
  // El botón manual del cuidador especifica que recibió efectivo.
  const viejoBoton = '✓ Confirmar que recibí el pago';
  const nuevoBoton = '✓ Confirmar cobro en efectivo';
  if (contenido.includes(viejoBoton)) contenido = contenido.replace(viejoBoton, nuevoBoton);
  else if (!contenido.includes(nuevoBoton)) throw new Error('No se encontró el botón de confirmación de cobro.');

  const viejoTexto = '¿Confirmas que ya recibiste ${moneda(s.tarifa_propuesta ?? s.total_pagar)} por este servicio?';
  const nuevoTexto = '¿Confirmas que ya recibiste en efectivo ${moneda(s.tarifa_propuesta ?? s.total_pagar)} por este servicio?';
  if (contenido.includes(viejoTexto)) contenido = contenido.replace(viejoTexto, nuevoTexto);
  else if (!contenido.includes(nuevoTexto)) throw new Error('No se encontró el aviso de confirmación.');

  if (!contenido.includes("import PagoHito3 from './PagoHito3.svelte'")) {
    throw new Error('Falta la integración Hito 3 con PagoHito3.svelte. No se modificó nada.');
  }
  if (!contenido.includes('preferencia-form') || !contenido.includes('guardarPreferenciaPago')) {
    throw new Error('El selector del cuidador no está presente. No se modificó nada.');
  }

  const notaAnterior = 'PATAFIEL no procesa transacciones: el cuidador indica los métodos aceptados, ambas personas coordinan el pago y el cuidador confirma el cobro al finalizar.';
  const notaInsegura = 'PATAFIEL no cobra dinero real: el cliente elige efectivo o tarjeta de prueba, y el cuidador confirma el dinero recibido en efectivo al finalizar.';
  const notaNueva = 'El cliente puede elegir efectivo o una tarjeta de prueba al finalizar. La tarjeta es una simulación sin cobro real; el efectivo lo confirma el cuidador una vez recibido.';
  if (contenido.includes(notaAnterior)) contenido = contenido.replace(notaAnterior, notaNueva);
  else if (contenido.includes(notaInsegura)) contenido = contenido.replace(notaInsegura, notaNueva);
  else if (!contenido.includes(notaNueva)) throw new Error('No se encontró la nota final del pago.');

  if (contenido === actual) {
    console.log('La presentación de pago ya está ajustada. No se modificó nada.');
  } else {
    // Copia del archivo anterior dentro de .git (no se incluye en GitHub).
    const backup = path.join(gitDir, 'patafiel-antes-ajuste-efectivo-tarjeta.svelte');
    if (!fs.existsSync(backup)) fs.writeFileSync(backup, actual, 'utf8');
    fs.writeFileSync(archivo, contenido, 'utf8');
    console.log('OK: el cliente elige efectivo o tarjeta; se conserva el selector del cuidador.');
    console.log('OK: no se modificó Supabase ni el módulo de pago Lit.');
  }
} catch (e) {
  console.error('SIN CAMBIOS: ' + (e instanceof Error ? e.message : String(e)));
  process.exitCode = 1;
}
