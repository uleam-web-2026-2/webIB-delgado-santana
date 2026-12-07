// PATAFIEL: integra la validación de edad en el Acceso.svelte existente.
// No busca textos de los formularios ni cambia lógica de Supabase.
const fs = require('node:fs');
const path = require('node:path');

const raiz = process.cwd();
const destino = path.join(raiz, 'src', 'Acceso.svelte');
const componente = path.join(raiz, 'src', 'ValidacionEdadRegistro.svelte');

function abortar(mensaje) {
  console.error('No se aplicaron cambios: ' + mensaje);
  process.exitCode = 1;
}

if (!fs.existsSync(destino) || !fs.existsSync(componente)) {
  abortar('deben existir src/Acceso.svelte y src/ValidacionEdadRegistro.svelte. Ejecuta desde la carpeta principal.');
} else {
  const original = fs.readFileSync(destino, 'utf8');
  const nombre = 'ValidacionEdadRegistro';
  if (original.includes(`import ${nombre}`) && original.includes(`<${nombre}`)) {
    console.log('La validación de edad ya está integrada. No se modificó nada.');
  } else if (original.includes(nombre)) {
    abortar('se encontró una integración parcial anterior; no se sobreescribió el archivo.');
  } else {
    const apertura = /<script\b[^>]*>/i.exec(original);
    if (!apertura) {
      abortar('no se encontró el <script> de Acceso.svelte; no se modificó nada.');
    } else {
      const inicio = apertura.index + apertura[0].length;
      const cierre = original.indexOf('</script>', inicio);
      if (cierre < 0 || original.indexOf('<script', cierre + 9) >= 0) {
        abortar('estructura de scripts inesperada; no se modificó nada.');
      } else {
        const nombreImport = "\n  import ValidacionEdadRegistro from './ValidacionEdadRegistro.svelte';";
        let nuevo = original.slice(0, inicio) + nombreImport + original.slice(inicio);
        const posicionCierre = nuevo.indexOf('</script>', inicio + nombreImport.length);
        nuevo = nuevo.slice(0, posicionCierre + '</script>'.length)
          + '\n\n<ValidacionEdadRegistro />'
          + nuevo.slice(posicionCierre + '</script>'.length);

        const backup = destino + '.bak-antes-edad';
        if (!fs.existsSync(backup)) fs.copyFileSync(destino, backup);
        const temporal = destino + '.tmp-edad';
        fs.writeFileSync(temporal, nuevo, 'utf8');
        fs.renameSync(temporal, destino);
        console.log('OK: validación de 18 a 120 años integrada en src/Acceso.svelte.');
        console.log('Respaldo local: src/Acceso.svelte.bak-antes-edad');
      }
    }
  }
}
