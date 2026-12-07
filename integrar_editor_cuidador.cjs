// PATAFIEL — instalar editor de cuidador conservando el PanelCuidador actual.
// No reemplaza el componente entero ni toca Supabase/Render.
// Uso desde la raiz del proyecto: node integrar_editor_cuidador.cjs
'use strict';
const fs = require('node:fs');
const path = require('node:path');

const raiz = process.cwd();
const panelRuta = path.join(raiz, 'src', 'PanelCuidador.svelte');
const editorRuta = path.join(raiz, 'src', 'EditarPerfilCuidador.svelte');
const paquete = path.join(raiz, 'package.json');
function abortar(mensaje) { console.error('ERROR: ' + mensaje + '\nNo se modifico PanelCuidador.svelte.'); process.exit(1); }
if (!fs.existsSync(paquete) || !fs.existsSync(panelRuta)) abortar('Ejecuta desde webIB-delgado-santana (raiz del proyecto).');
if (!fs.existsSync(editorRuta)) abortar('Falta src/EditarPerfilCuidador.svelte. Copia la carpeta src del ZIP a la raiz del proyecto.');
const original = fs.readFileSync(panelRuta, 'utf8');
const n = original.includes('\r\n') ? '\r\n' : '\n';
let cambio = original;
const importExiste = /import\s+EditarPerfilCuidador\s+from\s+['"]\.\/EditarPerfilCuidador\.svelte['"]\s*;?/.test(cambio);
const componenteExiste = /<EditarPerfilCuidador\b/.test(cambio);
const marca = cambio.match(/\{:else\s+if\s+ruta\s*===\s*['"]#\/cuidador\/perfil['"]\s*\}/);
if (!marca) abortar('No encuentro la pantalla #/cuidador/perfil en PanelCuidador.svelte. No la altero para evitar perder funciones.');
const inicio = cambio.indexOf(marca[0]) + marca[0].length;
const siguiente = cambio.indexOf('{:else if ruta ===', inicio);
const seccion = cambio.slice(inicio, siguiente < 0 ? undefined : siguiente);
if (!/<FotoPerfilCuidador\s*\/>/.test(seccion)) abortar('No encuentro FotoPerfilCuidador dentro de Mi perfil. Tu version es distinta; no arriesgo el panel.');
if (componenteExiste && !seccion.includes('<EditarPerfilCuidador')) abortar('El editor ya aparece en otra parte del panel. Se requiere revisar donde esta antes de moverlo.');

if (!importExiste) {
  const scriptApertura = cambio.match(/<script(?:\s+lang=['"]ts['"])?\s*>/);
  if (!scriptApertura) abortar('No encontre el bloque <script> de PanelCuidador.');
  const insertAt = cambio.indexOf(scriptApertura[0]) + scriptApertura[0].length;
  cambio = cambio.slice(0, insertAt) + n + '  import EditarPerfilCuidador from \'./EditarPerfilCuidador.svelte\';' + cambio.slice(insertAt);
}
if (!componenteExiste) {
  const marcaActual = cambio.match(/\{:else\s+if\s+ruta\s*===\s*['"]#\/cuidador\/perfil['"]\s*\}/);
  const comienzoActual = cambio.indexOf(marcaActual[0]) + marcaActual[0].length;
  const finActual = cambio.indexOf('{:else if ruta ===', comienzoActual);
  const trozo = cambio.slice(comienzoActual, finActual < 0 ? undefined : finActual);
  const foto = /<FotoPerfilCuidador\s*\/>/g;
  const match = foto.exec(trozo);
  if (!match) abortar('El perfil no tiene la etiqueta de foto esperada.');
  const pos = comienzoActual + match.index + match[0].length;
  const campos = ['nombrePerfil', 'ciudad', 'zona', 'experienciaTexto', 'rangos', 'servicios', 'tamanos', 'descripcion'];
  const puedeActualizarVista = campos.every(x => new RegExp('\\b'+x+'\\b').test(cambio.slice(0, cambio.indexOf('</script>'))));
  const componente = puedeActualizarVista
    ? [
      '       <EditarPerfilCuidador {usuario} onGuardado={(datos) => {',
      '         nombrePerfil = datos.nombre;',
      '         ciudad = datos.ciudad;',
      '         zona = datos.zona;',
      "         experienciaTexto = rangos[datos.rango] ?? 'Por completar';",
      '         servicios = [...datos.modalidades];',
      '         tamanos = [...datos.tamanos];',
      '         descripcion = datos.descripcion;',
      '       }} />'
    ].join(n)
    : '       <EditarPerfilCuidador {usuario} />';
  cambio = cambio.slice(0, pos) + n + componente + cambio.slice(pos);
}
if (cambio === original) {
  console.log('El editor ya esta importado y conectado dentro de Mi perfil. No se cambiaron archivos.');
  console.log('Comprueba que src/EditarPerfilCuidador.svelte exista y que el SQL 26 haya sido ejecutado.');
  process.exit(0);
}
const dirResp = path.join(raiz, '.git', 'patafiel-respaldos');
if (!fs.existsSync(path.join(raiz, '.git'))) abortar('No se encontro .git. No se escribira un cambio sin respaldo seguro.');
fs.mkdirSync(dirResp, { recursive: true });
const fecha = new Date().toISOString().replace(/[:.]/g,'-');
const respaldo = path.join(dirResp, 'PanelCuidador-antes-editor-' + fecha + '.svelte');
fs.writeFileSync(respaldo, original, {flag:'wx'});
// Guardar el nuevo archivo de forma atomica; el respaldo permanece en .git.
const temporal = panelRuta + '.temporal';
fs.writeFileSync(temporal, cambio, 'utf8');
fs.renameSync(temporal, panelRuta);
console.log('OK: Editor de perfil conectado SOLO en src/PanelCuidador.svelte.');
console.log('Respaldo del panel anterior: ' + respaldo);
console.log('Se conservaron las solicitudes, fotos, disponibilidad, pagos y navegacion.');
console.log('Ahora ejecuta: npm run build');
