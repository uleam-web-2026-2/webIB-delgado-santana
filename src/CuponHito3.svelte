<script lang="ts">
  import { onMount } from 'svelte';
  import { recibirCupon } from './cuponHito3';
  let cupon = $state<string | null>(null);
  onMount(() => {
    cupon = recibirCupon()?.codigo ?? null;
    const sincronizar = () => { cupon = recibirCupon()?.codigo ?? null; };
    window.addEventListener('storage', sincronizar);
    window.addEventListener('patafiel-cupon-usado', sincronizar);
    return () => {
      window.removeEventListener('storage', sincronizar);
      window.removeEventListener('patafiel-cupon-usado', sincronizar);
    };
  });
</script>
{#if cupon}
  <p data-cupon={cupon} class="mensaje-cupon" role="status">
    🐾 Cupón de bienvenida <strong>{cupon}</strong>: 10 % de descuento en el pago de prueba.
  </p>
{/if}
<style>
  .mensaje-cupon { margin: 0; padding: 12px 18px; color: #164a3f; background: #e4f6e8;
    border-bottom: 1px solid #b1d9be; text-align: center; font-family: system-ui, sans-serif; }
</style>
