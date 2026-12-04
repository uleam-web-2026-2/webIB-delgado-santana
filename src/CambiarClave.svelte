<script lang="ts">
  import { supabase } from './lib/supabase';
  let { alTerminar }: { alTerminar: () => void } = $props();
  let clave = $state('');
  let repetida = $state('');
  let error = $state('');
  let trabajando = $state(false);
  async function guardar(evento: SubmitEvent) {
    evento.preventDefault();
    error = '';
    if (clave.length < 8 || clave !== repetida) { error = 'Usa 8 caracteres como mínimo y confirma la misma contraseña.'; return; }
    trabajando = true;
    const { error: problema } = await supabase.auth.updateUser({ password: clave });
    if (problema) error = problema.message;
    else alTerminar();
    trabajando = false;
  }
</script>
<main class="contenedor"><form onsubmit={guardar}><div class="marca">🐾 PATAFIEL</div><h1>Elige una contraseña nueva</h1><label for="nueva">Nueva contraseña</label><input id="nueva" type="password" autocomplete="new-password" minlength="8" bind:value={clave} required /><label for="repetida">Repetir contraseña</label><input id="repetida" type="password" autocomplete="new-password" minlength="8" bind:value={repetida} required />{#if error}<p role="alert">{error}</p>{/if}<button disabled={trabajando}>{trabajando ? 'Guardando...' : 'Guardar contraseña'}</button></form></main>
<style>
  :global(body) { margin: 0; font-family: system-ui, sans-serif; background: #f4f8f5; }
  .contenedor { min-height: 100vh; display: grid; place-content: center; padding: 20px; }
  form { display: grid; gap: 13px; padding: 35px; min-width: min(90vw,400px); border-radius: 18px; background: white; border: 1px solid #dfeae3; }
  .marca { color: #237c78; font-weight: 800; }
  h1 { font-size: 25px; margin-bottom: 10px; }
  label { font-size: 13px; font-weight: 700; }
  input { width: 100%; box-sizing: border-box; border: 1px solid #ceddd5; border-radius: 10px; padding: 12px; }
  button { background: #237c78; color: white; padding: 12px; border: 0; border-radius: 9px; cursor: pointer; margin-top: 10px; }
  p { color: #a12424; }
</style>
