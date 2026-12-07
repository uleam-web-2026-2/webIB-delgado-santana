/**
 * PATAFIEL Hito 3: escoger el metodo al solicitar, leerlo en ambos roles.
 * Ejecutar desde la raiz del repo: node aplicar_pago_desde_solicitud.cjs
 * Cambios solo en 3 archivos .svelte. Se guardan originales en .git.
 * v3: tolera variaciones de estilos, formato de componentes y archivos CRLF de Windows.
 */
const fs = require('node:fs');
const path = require('node:path');
const root = process.cwd();

function reemplazarUna(texto, desde, hasta, nombre) {
  const p = texto.indexOf(desde);
  if (p < 0) throw Error(`No se encontro el bloque «${nombre}». No se modificaron archivos.`);
  if (texto.indexOf(desde, p + desde.length) >= 0) throw Error(`El bloque «${nombre}» aparece mas de una vez. No se modificaron archivos.`);
  return texto.slice(0, p) + hasta + texto.slice(p + desde.length);
}
function reemplazarRango(texto, inicio, fin, contenido, nombre) {
  const i = texto.indexOf(inicio);
  if (i < 0) throw Error(`No se encontro inicio de «${nombre}». No se modificaron archivos.`);
  const j = texto.indexOf(fin, i + inicio.length);
  if (j < 0) throw Error(`No se encontro final de «${nombre}». No se modificaron archivos.`);
  if (texto.indexOf(inicio, i + inicio.length) >= 0) throw Error(`Inicio repetido «${nombre}». No se modificaron archivos.`);
  const lineaInicio = texto.lastIndexOf('\n', i - 1) + 1;
  const lineaFin = texto.lastIndexOf('\n', j - 1) + 1;
  const antes = texto.slice(lineaInicio, i).trim() === '' ? lineaInicio : i;
  const despues = texto.slice(lineaFin, j).trim() === '' ? lineaFin : j;
  return texto.slice(0, antes) + contenido + texto.slice(despues);
}

function cambiarSolicitud(s) {
  s = reemplazarUna(s,
    "  let indicaciones = $state('');",
    "  let indicaciones = $state('');\n  let metodoPago = $state<'' | 'efectivo' | 'tarjeta'>('');",
    'estado del metodo al solicitar');
  s = reemplazarUna(s,
    "    guardando = true;",
    "    if (!metodoPago) {\n      error = 'Selecciona efectivo o tarjeta de prueba antes de enviar la solicitud.';\n      return;\n    }\n    guardando = true;",
    'validar metodo de pago');
  s = reemplazarUna(s,
    "supabase.rpc('patafiel_crear_solicitud', {",
    "supabase.rpc('patafiel_crear_solicitud_con_pago', {",
    'RPC de creacion con metodo');
  s = reemplazarUna(s,
    "        p_hora_fin: horaFin\n      });",
    "        p_hora_fin: horaFin,\n        p_metodo_pago: metodoPago\n      });",
    'enviar metodo al crear solicitud');
  s = reemplazarUna(s,
    '      <p>El cuidador debe revisarla y proponerte un precio. Todavía no hay una contratación confirmada.</p>',
    '      <p>El cuidador debe revisarla y proponerte un precio. Todavía no hay una contratación confirmada.</p>\n      <p><strong>Método solicitado:</strong> {metodoPago === \'efectivo\' ? \'Efectivo\' : \'Tarjeta de prueba\'}.</p>',
    'mensaje de solicitud enviada');
  s = reemplazarUna(s,
    '<p>El precio se acordará después. No se realiza ningún pago aquí.</p>',
    '<p>El precio se acordará después. Elige ahora cómo pagarás al finalizar el servicio; no se cobra al solicitar.</p>',
    'explicacion del formulario');
  s = reemplazarUna(s,
    '        <label>Indicaciones para el cuidador (opcional)',
    `        <fieldset class="metodo-pago-pedido" aria-describedby="aviso-metodo-solicitud">
          <legend>¿Cómo deseas pagar el servicio?</legend>
          <div class="opciones-metodo-pedido">
            <label class:seleccionado={metodoPago === 'efectivo'}>
              <input type="radio" name="metodo-solicitud" value="efectivo" bind:group={metodoPago} required />
              <span aria-hidden="true">💵</span>
              <span><strong>Efectivo</strong><small>Entrega el dinero al cuidador al finalizar.</small></span>
            </label>
            <label class:seleccionado={metodoPago === 'tarjeta'}>
              <input type="radio" name="metodo-solicitud" value="tarjeta" bind:group={metodoPago} required />
              <span aria-hidden="true">💳</span>
              <span><strong>Tarjeta de prueba</strong><small>Pago simulado, sin cobro real.</small></span>
            </label>
          </div>
          <p id="aviso-metodo-solicitud">El cuidador verá tu elección cuando reciba la solicitud y podrá proponerte un precio o rechazarla.</p>
        </fieldset>
        <label>Indicaciones para el cuidador (opcional)`,
    'tarjetas de metodo en el formulario');
  // Añade los estilos al final: no depende de espacios exactos ni del orden de reglas CSS.
  const cssNuevo = `
  .metodo-pago-pedido{border:1px solid #c6dfd1;border-radius:12px;background:#fff;padding:13px;margin:0;min-width:0}
  .metodo-pago-pedido legend{font-size:13px;color:#195f5c;font-weight:800;padding:0 6px}
  .opciones-metodo-pedido{display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:10px}
  .opciones-metodo-pedido label{display:flex;align-items:center;gap:9px;min-width:0;padding:12px;border:1px solid #c6dfd1;border-radius:10px;cursor:pointer;background:#fff}
  .opciones-metodo-pedido label.seleccionado{border-color:#237c78;background:#e8f3ed}
  .opciones-metodo-pedido label:focus-within{outline:2px solid #237c78;outline-offset:2px}
  .opciones-metodo-pedido input{width:auto;min-width:0;flex-shrink:0;accent-color:#237c78}
  .opciones-metodo-pedido label>span:nth-child(2){font-size:22px}
  .opciones-metodo-pedido label>span:last-child{display:grid;gap:3px;min-width:0}
  .opciones-metodo-pedido small{font-size:11px;font-weight:450;color:#526966;line-height:1.4}
  .metodo-pago-pedido p{margin:10px 0 0;font-size:12px;line-height:1.5;color:#526966;font-weight:450}
  @media(max-width:650px){.opciones-metodo-pedido{grid-template-columns:1fr}}
`;
  s = reemplazarUna(s, '</style>', cssNuevo + '</style>', 'insertar estilos del formulario');
  return s;
}

function cambiarLista(s) {
  s = reemplazarUna(s,
    "  type PreferenciaPago = 'efectivo' | 'transferencia' | 'ambos';",
    "  type PreferenciaPago = 'efectivo' | 'transferencia' | 'ambos';\n  type MetodoPagoElegido = 'efectivo' | 'tarjeta' | null;",
    'tipo de metodo elegido');
  s = reemplazarUna(s,
    "    pago_confirmado_en: string | null;\n  };",
    "    pago_confirmado_en: string | null;\n    metodo_pago_elegido: MetodoPagoElegido;\n  };",
    'tipo del dato de pago');
  s = reemplazarRango(s,
    '  let preferenciaGuardada = $state<PreferenciaPago | null>(null);',
    '  let chatAbiertoId = $state<number | null>(null);',
    '', 'eliminar estados de preferencias del cuidador');
  s = reemplazarRango(s,
    '  function textoPreferenciaPago(valor: PreferenciaPago | null): string {',
    '  function fechaPagoVisible(fecha: string | null): string {',
    '', 'eliminar textos de preferencias antiguas');
  s = reemplazarUna(s,
    "      if (falloPago) throw falloPago;",
    "      if (falloPago) throw falloPago;\n      const { data: metodosPago, error: falloMetodos } = await supabase.rpc('patafiel_listar_metodos_pago');\n      if (falloMetodos) throw falloMetodos;\n      const metodosPorId = new Map<number, MetodoPagoElegido>(((metodosPago ?? []) as { solicitud_id: number; metodo_pago_elegido: MetodoPagoElegido }[])\n        .map((m) => [m.solicitud_id, m.metodo_pago_elegido] as const));",
    'lectura de metodos por solicitud');
  s = reemplazarRango(s,
    '      let preferenciaActual: PreferenciaPago | null = null;',
    '      if (numero !== secuenciaConsulta) return;',
    '', 'lectura vieja de preferencia cuidador');
  s = reemplazarUna(s,
    '        .map((pago) => [pago.solicitud_id, pago]));',
    '        .map((pago) => [pago.solicitud_id, { ...pago, metodo_pago_elegido: metodosPorId.get(pago.solicitud_id) ?? null }]));',
    'unir metodo con el estado de pago');
  s = reemplazarRango(s,
    "      if (rol === 'cuidador') {\n        preferenciaGuardada = preferenciaActual;",
    "      error = '';",
    '', 'quitar lectura de preferencia al renderizar');
  s = reemplazarRango(s,
    '  async function guardarPreferenciaPago(): Promise<void> {',
    '  function confirmarCobro(s: Solicitud): void {',
    '', 'quitar formulario antiguo del cuidador');
  s = reemplazarUna(s,
    "      pagosPorSolicitud[s.solicitud_id]?.estado_pago_servicio !== 'pendiente') return;",
    "      pagosPorSolicitud[s.solicitud_id]?.estado_pago_servicio !== 'pendiente' ||\n      pagosPorSolicitud[s.solicitud_id]?.metodo_pago_elegido === 'tarjeta') return;",
    'no confirmar efectivo sobre solicitud con tarjeta');
  s = reemplazarRango(s,
    "  {#if rol === 'cuidador' && modo === 'solicitudes'}\n    <section class=\"preferencia-panel\"",
    "  {#if modo === 'historial'}",
    '', 'eliminar selector de preferencias del cuidador');
  s = reemplazarRango(s,
    "{#if s.modalidad !== null && pago && rol === 'cuidador'}",
    "{#if s.modalidad !== null && pago && ['confirmada', 'en_progreso', 'completada'].includes(s.estado)}",
    `           {#if s.modalidad !== null && pago}
             <div class="preferencia-tarjeta">
               <strong>💳 Método solicitado por el cliente</strong>
               <span>{pago.metodo_pago_elegido === 'efectivo' ? 'Efectivo' : pago.metodo_pago_elegido === 'tarjeta' ? 'Tarjeta de prueba' : 'Sin método registrado (solicitud anterior)'}</span>
               <small>{pago.metodo_pago_elegido === 'efectivo'
                 ? 'Después de finalizar el servicio, el cuidador confirmará el dinero recibido.'
                 : pago.metodo_pago_elegido === 'tarjeta'
                   ? 'Al finalizar el servicio, el cliente podrá realizar el pago simulado con tarjeta.'
                   : 'Esta solicitud es anterior al nuevo selector de pago.'}</small>
             </div>
           {/if}
`,
    'mostrar metodo al cuidador y cliente');
  // Sustituye el mensaje antiguo, que varía ligeramente entre versiones del proyecto.
  const frasesCobro = [
    'El servicio finalizó y el pago está pendiente. Puedes usar el pago de prueba o coordinar el cobro con el cuidador.',
    'El servicio finalizó; falta que el cuidador confirme el cobro.'
  ];
  const fraseCobro = frasesCobro.find(f => s.includes("? '" + f + "'"));
  if (!fraseCobro) throw Error('No se encontró el mensaje de cobro pendiente. No se modificaron archivos.');
  s = reemplazarUna(s, "? '" + fraseCobro + "'",
    "? pago.metodo_pago_elegido === 'efectivo'\n                     ? 'El pago en efectivo está pendiente de confirmación por el cuidador.'\n                     : pago.metodo_pago_elegido === 'tarjeta'\n                       ? 'El servicio finalizó. El pago con tarjeta de prueba está pendiente.'\n                       : 'El servicio finalizó y el pago está pendiente. Solicitud creada antes del cambio de método.'",
    'mensaje de cobro pendiente');
  s = reemplazarUna(s,
    "{:else if rol === 'cuidador' && s.estado === 'completada'}",
    "{:else if rol === 'cuidador' && s.estado === 'completada' && pago.metodo_pago_elegido !== 'tarjeta'}",
    'ocultar boton de cobro en tarjeta');
  // Acepta plantilla en una o varias líneas. Reemplaza SOLO la condición de la UI del cliente.
  const condicionCliente = /\{#if rol === 'cliente' && s\.modalidad !== null && s\.estado === 'completada' &&\s*pago && pago\.estado_pago_servicio === 'pendiente'/g;
  const matchesCondicion = [...s.matchAll(condicionCliente)];
  if (matchesCondicion.length !== 1) throw Error('No se encontró una única condición de pago del cliente. No se modificaron archivos.');
  s = s.replace(condicionCliente,
    "{#if rol === 'cliente' && s.modalidad !== null && s.estado === 'completada' && pago && pago.estado_pago_servicio === 'pendiente' && pago.metodo_pago_elegido !== 'efectivo'");
  s = reemplazarUna(s,
    '<PagoHito3 solicitudId={s.solicitud_id}',
    '<PagoHito3 solicitudId={s.solicitud_id} metodoPago={pago.metodo_pago_elegido}',
    'pasar metodo acordado al componente Lit');
  return s;
}

function cambiarPago(s) {
  s = reemplazarUna(s,
    '  let { solicitudId, monto, onRegistrado }: {',
    '  let { solicitudId, monto, onRegistrado, metodoPago = null }: {',
    'aceptar metodo desde solicitud');
  s = reemplazarUna(s,
    '    onRegistrado?: () => void;\n  } = $props();',
    "    onRegistrado?: () => void;\n    metodoPago?: 'efectivo' | 'tarjeta' | null;\n  } = $props();",
    'definicion de la propiedad');
  s = reemplazarUna(s,
    "  let metodo = $state<MetodoPago>('');",
    "  let metodo = $state<MetodoPago>(metodoPago ?? '');",
    'inicializar metodo ya acordado');
  s = reemplazarUna(s,
    '      <h3 id={\'titulo-pago-\' + solicitudId}>¿Cómo deseas pagar este servicio?</h3>',
    "      <h3 id={'titulo-pago-' + solicitudId}>{metodoPago === 'tarjeta' ? 'Pagar con tarjeta de prueba' : '¿Cómo deseas pagar este servicio?'}</h3>",
    'titulo de pago');
  s = reemplazarUna(s,
    '      <p class="detalle">Elige una opción. El formulario de tarjeta solo aparece si decides utilizar la simulación.</p>',
    "      <p class=\"detalle\">{metodoPago === 'tarjeta' ? 'Método elegido al solicitar el servicio. No se realiza ningún cobro real.' : 'Solicitud anterior: elige un método para completar el pago.'}</p>",
    'descripcion de pago');
  s = reemplazarUna(s,
    '  <fieldset class="metodos" disabled={registrando}>',
    "  {#if metodoPago === null}\n  <fieldset class=\"metodos\" disabled={registrando}>",
    'no mostrar selector de metodo si ya fue elegido');
  s = reemplazarUna(s,
    '  </fieldset>\n\n  {#if metodo === \'efectivo\'}',
    "  </fieldset>\n  {/if}\n\n  {#if metodo === 'efectivo'}",
    'cerrar bloque legacy');
  s = reemplazarUna(s,
    'El pago con tarjeta no está disponible ahora. Puedes seguir navegando o elegir efectivo.',
    "El pago con tarjeta no está disponible ahora. Puedes seguir navegando y contactar al cuidador.",
    'error de modulo sin cambiar metodo');
  return s;
}

const rutas = [
  ['src/SolicitarCuidado.svelte', cambiarSolicitud],
  ['src/SolicitudesPatafiel.svelte', cambiarLista],
  ['src/PagoHito3.svelte', cambiarPago],
];
try {
  if (!fs.existsSync(path.join(root, '.git'))) throw Error('Abre Git Bash en la carpeta raiz de webIB-delgado-santana.');
  const contenidos = rutas.map(([rel, transformar]) => {
    const ruta = path.join(root, rel);
    if (!fs.existsSync(ruta)) throw Error(`Falta ${rel}. No se modificaron archivos.`);
    const original = fs.readFileSync(ruta, 'utf8');
    if (original.includes('patafiel_crear_solicitud_con_pago')) throw Error(`La actualizacion parece ya aplicada en ${rel}.`);
    // Soporta archivos CRLF de Windows y LF de Linux sin cambiar el formato original.
    const base = original.replace(/\r\n/g, '\n');
    const resultado = transformar(base);
    const nuevo = original.includes('\r\n') ? resultado.replace(/\n/g, '\r\n') : resultado;
    return {ruta, rel, original, nuevo};
  });
  const carpeta = path.join(root, '.git', 'respaldo-patafiel-metodo-solicitud-' + Date.now());
  fs.mkdirSync(carpeta, {recursive:true});
  for (const f of contenidos) fs.writeFileSync(path.join(carpeta, path.basename(f.rel)), f.original, 'utf8');
  try {
    for (const f of contenidos) fs.writeFileSync(f.ruta, f.nuevo, 'utf8');
  } catch (e) {
    for (const f of contenidos) fs.writeFileSync(f.ruta, f.original, 'utf8');
    throw e;
  }
  console.log('✔ Metodo de pago en el formulario Solicitar cuidado.');
  console.log('✔ Metodo visible en solicitudes del cuidador y cliente.');
  console.log('✔ Efectivo sin tarjeta y tarjeta sin selector duplicado en Historial.');
  console.log('✔ Eliminado el selector de preferencia del cuidador (solo interfaz).');
  console.log('✔ Copias de los 3 archivos originales guardadas en:', carpeta);
  console.log('SIGUIENTE: npm run build. Luego ejecutar migracion 23 en Supabase.');
} catch(e) {
  console.error('✖', e.message);
  process.exitCode = 1;
}
