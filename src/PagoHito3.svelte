<script lang="ts">
  import { onMount } from 'svelte';
  import { supabase } from './lib/supabase';
  import { cargarModuloPago } from './moduloPago';
  import { leerCupon, gastarCupon } from './cuponHito3';

  let { solicitudId, monto, onRegistrado }: {
    solicitudId: number;
    monto: number;
    onRegistrado?: () => void;
  } = $props();
  let estado = $state<'cargando' | 'listo' | 'no-disponible'>('cargando');
  let aviso = $state('');
  let registrando = $state(false);
  const cupon = leerCupon();

  onMount(() => {
    void cargarModuloPago().then(() => {
      estado = 'listo';
    }).catch((error) => {
      console.warn('Módulo de pago no disponible:', error);
      estado = 'no-disponible';
    });
  });

  async function alCompletar(evento: Event): Promise<void> {
    if (registrando) return;
    const detalle = (evento as CustomEvent<{
      pedido: string; monto: number; cupon: string | null; referencia: string;
    }>).detail;
    if (!detalle || detalle.pedido !== `solicitud-${solicitudId}`) {
      aviso = 'La referencia del pago no corresponde a esta solicitud.';
      return;
    }
    registrando = true;
    aviso = 'Pago de prueba aprobado. Guardando el resultado en PATAFIEL…';
    try {
      const { error } = await supabase.rpc('patafiel_registrar_pago_simulado', {
        p_solicitud_id: solicitudId,
        p_monto: detalle.monto,
        p_cupon: detalle.cupon ?? '',
        p_referencia: detalle.referencia
      });
      if (error) throw error;
      if (detalle.cupon) {
        gastarCupon();
        window.dispatchEvent(new Event('patafiel-cupon-usado'));
      }
      aviso = `Pago de prueba registrado. Referencia ${detalle.referencia}. No se ha cobrado dinero real.`;
      onRegistrado?.();
    } catch (error) {
      console.warn('No se pudo registrar el pago simulado:', error);
      aviso = 'La tarjeta de prueba se aprobó, pero Supabase no guardó el pago. No se mueve dinero real. ' +
        (error instanceof Error ? error.message : 'Intenta de nuevo con sesión activa.');
    } finally {
      registrando = false;
    }
  }

  function alRechazar(): void {
    aviso = 'Pago de prueba rechazado. La solicitud sigue pendiente de pago.';
  }
</script>
<section class="pago-demo" aria-labelledby={'pago-demo-' + solicitudId}>
  <h3 id={'pago-demo-' + solicitudId}>Pago de prueba · Hito 3</h3>
  <p class="detalle">Se utiliza una tarjeta ficticia para la evaluación académica. No hay cobro bancario real.</p>
  {#if estado === 'cargando'}
    <p role="status">Cargando módulo de pago independiente…</p>
  {:else if estado === 'no-disponible'}
    <p role="status">El pago no está disponible ahora. Puedes seguir navegando y utilizar las demás funciones de PATAFIEL.</p>
  {:else}
    <modulo-pago
      monto={monto}
      pedido={'solicitud-' + solicitudId}
      cupon={cupon?.codigo ?? ''}
      onpago-completado={alCompletar}
      onpago-rechazado={alRechazar}
    ></modulo-pago>
  {/if}
  {#if aviso}<p role="status" class="aviso">{aviso}</p>{/if}
</section>
<style>
  .pago-demo { margin: 12px 0; padding: 16px; background: #f5faf6;
    border: 1px solid #a9dac6; border-radius: 12px; }
  h3 { color: #165b53; margin: 0 0 8px; }
  .detalle { font-size: 13px; color: #3d5d55; }
  .aviso { margin-top: 14px; font-weight: 650; color: #124d46; }
  modulo-pago { margin-top: 12px; }
</style>
