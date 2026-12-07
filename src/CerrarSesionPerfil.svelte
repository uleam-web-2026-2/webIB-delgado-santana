<script lang="ts">
  let {
    onCerrar,
    saliendo = false,
    error = ''
  }: {
    onCerrar: () => void | Promise<void>;
    saliendo?: boolean;
    error?: string;
  } = $props();
</script>

<section class="sesion-perfil" aria-labelledby="sesion-perfil-titulo">
  <div class="texto-sesion">
    <h2 id="sesion-perfil-titulo">Sesión y seguridad</h2>
    <p>Cierra tu sesión cuando termines de utilizar PATAFIEL, especialmente si compartes este dispositivo.</p>
  </div>
  <div class="acciones-sesion">
    <button type="button" class="cerrar-sesion"
      disabled={saliendo}
      onclick={() => void onCerrar()}>
      <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
        <path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/>
        <path d="m16 17 5-5-5-5"/><path d="M21 12H9"/>
      </svg>
      {saliendo ? 'Cerrando sesión…' : 'Cerrar sesión'}
    </button>
    {#if error}<p class="error" role="alert">{error}</p>{/if}
  </div>
</section>

<style>
  .sesion-perfil { margin: 24px 0 18px; padding: 23px 24px; border: 1px solid #cfe3d8; border-radius: 16px; background: #fff; display:flex; align-items:center; justify-content:space-between; gap: 24px; box-shadow:0 4px 14px rgba(20,86,68,.04); }
  h2 { margin:0 0 7px; color:#214c46; font-size:18px; font-weight:800; }
  .texto-sesion p { margin:0; font-size:13.5px; line-height:1.6; color:#5c706c; }
  .acciones-sesion { flex-shrink:0; }
  .cerrar-sesion { display:inline-flex; gap:9px; align-items:center; justify-content:center; padding:11px 17px; background:#fff8f4; color:#8b403b; border:1px solid #ebd4cb; border-radius:11px; font-size:14px; font-weight:750; min-height:44px; cursor:pointer; }
  .cerrar-sesion:hover:not(:disabled) { background:#ffede5; border-color:#e1b7aa; }
  .cerrar-sesion:disabled { opacity:.55; cursor:wait; }
  .cerrar-sesion:focus-visible { outline:3px solid #df9e51; outline-offset:3px; }
  .error { color:#a62929; font-size:13px; margin:9px 0 0; max-width:280px; }
  @media (max-width:650px) { .sesion-perfil { flex-direction:column; align-items:stretch; padding:19px; gap:16px; } .cerrar-sesion,.acciones-sesion { width:100%; } }
</style>
