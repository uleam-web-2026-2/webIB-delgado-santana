// Parche minimo para evitar remonte de panel al cambiar de pestaña.
// Ejecutar en la raiz del proyecto PATAFIEL: node aplicar_fix_pestanas.cjs
// No modifica App.svelte ni archivos SQL.
const fs = require('node:fs');
const path = require('node:path');

const archivo = path.join(process.cwd(), 'src', 'PatafielShell.svelte');
if (!fs.existsSync(archivo)) {
  console.error('No se encontro src/PatafielShell.svelte. Ejecuta desde la raiz del proyecto.');
  process.exit(1);
}

const original = fs.readFileSync(archivo, 'utf8');
if (original.includes('PATAFIEL_FIX_PESTANAS_V1')) {
  console.log('El parche ya estaba aplicado. No se modifico nada.');
  process.exit(0);
}

const patron = /(^[ \t]*async function cargarPerfil\(persona:\s*User\s*\|\s*null\)\s*\{\r?\n)([ \t]*)const solicitud = \+\+revision;/m;
const declaracion = /(^[ \t]*let revision = 0;\r?\n)/m;
if (!patron.test(original) || !declaracion.test(original)) {
  console.error('Tu PatafielShell.svelte tiene una version distinta. No se ha modificado nada.');
  console.error('En ese caso, comparte el contenido actual de src/PatafielShell.svelte.');
  process.exit(2);
}

const nuevaDeclaracion = '$1\n  // PATAFIEL_FIX_PESTANAS_V1: recordamos el ID, no el objeto de sesion.\n  let perfilYaSolicitado = false;\n  let idPerfilSolicitado: string | null = null;\n';
let actualizado = original.replace(declaracion, nuevaDeclaracion);
actualizado = actualizado.replace(patron, (_t, apertura, sangria) =>
  apertura +
  sangria + '// Evita repetir la consulta y desmontar el panel con SIGNED_IN/TOKEN_REFRESHED.\n' +
  sangria + 'const idCuenta = persona?.id ?? null;\n' +
  sangria + 'if (perfilYaSolicitado && idPerfilSolicitado === idCuenta) return;\n' +
  sangria + 'perfilYaSolicitado = true;\n' +
  sangria + 'idPerfilSolicitado = idCuenta;\n' +
  sangria + 'const solicitud = ++revision;'
);

if (actualizado === original || !actualizado.includes('const idCuenta = persona?.id ?? null;')) {
  console.error('No se pudo garantizar el cambio. No se modifico nada.');
  process.exit(3);
}
let respaldo = archivo + '.bak-antes-fix-pestanas';
for (let i = 1; fs.existsSync(respaldo); i++) {
  respaldo = archivo + `.bak-antes-fix-pestanas-${i}`;
}
fs.copyFileSync(archivo, respaldo);
fs.writeFileSync(archivo, actualizado, 'utf8');
console.log('Parche aplicado en src/PatafielShell.svelte.');
console.log('Respaldo creado: ' + path.basename(respaldo));
console.log('Prueba Mis perros, cambia de pestaña y regresa: debe conservar la vista.');
