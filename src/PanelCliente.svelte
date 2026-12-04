<script lang="ts">
  import type { User } from '@supabase/supabase-js';
  import { supabase } from './lib/supabase';
  import App from './App.svelte';

  let { usuario }: { usuario: User } = $props();
  let seccion = $state<'inicio' | 'solicitudes'>('inicio');
  let saliendo = $state(false);
  let nombre = $derived(String(usuario.user_metadata?.nombre ?? usuario.email?.split('@')[0] ?? 'Cliente'));

  async function salir() {
    saliendo = true;
    await supabase.auth.signOut();
    saliendo = false;
  }
</script>

<svelte:head><title>PATAFIEL · Panel de cliente</title></svelte:head>
<div class="panel">
  <header class="barra"><div class="marca"><span>🐾</span><strong>PATAFIEL</strong></div><nav aria-label="Menú del cliente"><button class:activo={seccion === 'inicio'} onclick={() => seccion = 'inicio'}>Inicio</button><button class:activo={seccion === 'solicitudes'} onclick={() => seccion = 'solicitudes'}>Mis solicitudes</button></nav><button class="salir" onclick={salir} disabled={saliendo}>Cerrar sesión</button></header>
  {#if seccion === 'inicio'}
    <main class="contenido"><div class="etiqueta">TU ESPACIO · CLIENTE</div><section class="bienvenida"><div><h1>¡Hola, {nombre.split(' ')[0]}! <span aria-hidden="true">🐶</span></h1><p>Todo lo que necesitas para organizar el cuidado de tu perro, en un solo lugar.</p><button class="boton" onclick={() => seccion = 'solicitudes'}>Ver mis solicitudes →</button></div><div class="dibujo" aria-hidden="true">🐾</div></section><h2>¿Qué te gustaría hacer?</h2><div class="tarjetas"><article><div class="icono">📋</div><h3>Mis solicitudes</h3><p>Revisa las solicitudes que ya registraste y consulta sus estados.</p><button onclick={() => seccion = 'solicitudes'}>Abrir solicitudes →</button></article><article><div class="icono">🐕</div><h3>Mis perros</h3><p>Próxima sección: registrar y administrar tus perros.</p><span class="pendiente">Por implementar</span></article><article><div class="icono">🌿</div><h3>Buscar cuidadores</h3><p>Próxima sección: explorar cuidadores activos y enviar solicitudes.</p><span class="pendiente">Por implementar</span></article></div></main>
  {:else}
    <main class="contenido contenido-solicitudes"><button class="volver" onclick={() => seccion = 'inicio'}>← Volver a mi panel</button><p class="nota">Esta sección utiliza la versión técnica de solicitudes de los talleres anteriores. La integraremos al diseño de PATAFIEL más adelante.</p><App /></main>
  {/if}
</div>

<style>
  :global(body) { margin: 0; font-family: Inter, system-ui, sans-serif; background: #f4f8f5; color: #193a38; }
  .panel { min-height: 100vh; }
  .barra { min-height: 78px; background: white; border-bottom: 1px solid #dfeae3; padding: 14px clamp(18px,6vw,90px); display: flex; justify-content: space-between; align-items: center; gap: 16px; flex-wrap: wrap; }
  .marca { display: flex; align-items: center; gap: 9px; color: #237c78; letter-spacing: 1.1px; }
  .marca span { font-size: 26px; }
  nav { display: flex; gap: 12px; }
  nav button, .salir, .volver { border: 0; background: transparent; color: #706979; font-size: 13px; font-weight: 650; cursor: pointer; }
  nav button.activo { color: #237c78; }
  .salir { border: 1px solid #dfeae3; padding: 10px 14px; border-radius: 9px; }
  .contenido { max-width: 1120px; padding: 44px 22px 90px; margin: 0 auto; }
  .etiqueta { font-size: 11px; font-weight: 750; letter-spacing: 1.5px; color: #237c78; }
  .bienvenida { display: flex; align-items: center; justify-content: space-between; margin: 17px 0 44px; border-radius: 22px; padding: 38px 40px; background: linear-gradient(120deg,#237c78,#144d4b); color: white; overflow: hidden; }
  h1 { font-size: clamp(30px,4vw,47px); margin: 0 0 15px; }
  .bienvenida p { max-width: 590px; color: #e4f7ef; line-height: 1.6; }
  .dibujo { font-size: 100px; opacity: .22; padding: 0 30px; }
  .boton { border: 0; border-radius: 10px; padding: 13px 18px; background: white; color: #195f5c; font-weight: 700; margin-top: 13px; cursor: pointer; }
  h2 { font-size: 24px; margin-bottom: 23px; }
  .tarjetas { display: grid; grid-template-columns: repeat(3,1fr); gap: 18px; }
  article { background: white; border: 1px solid #dfeae3; padding: 24px; border-radius: 17px; }
  article .icono { font-size: 31px; }
  article h3 { font-size: 19px; margin: 16px 0 8px; }
  article p { font-size: 14px; color: #71837b; line-height: 1.65; min-height: 65px; }
  article button { background: #e6f3ed; border: 0; color: #195f5c; padding: 12px 14px; border-radius: 9px; font-weight: 650; cursor: pointer; }
  .pendiente { font-size: 12px; color: #637f75; background: #eaf5ee; padding: 8px 12px; border-radius: 20px; }
  .volver { padding: 8px; color: #237c78; }
  .nota { background: #eaf5ee; border-radius: 10px; padding: 15px; font-size: 13px; color: #315d54; }
  .contenido-solicitudes :global(#app) { width: 100%; }
  @media(max-width: 760px) { .tarjetas { grid-template-columns: 1fr; } .bienvenida { padding: 28px; } .dibujo { display: none; } .barra { justify-content: center; } }
</style>
