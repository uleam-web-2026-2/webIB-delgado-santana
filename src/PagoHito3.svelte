<script lang="ts">
  import { onMount } from 'svelte';
  import { supabase } from './lib/supabase';
  import { cargarModuloPago } from './moduloPago';
  import { leerCupon, gastarCupon } from './cuponHito3';

  let { solicitudId, monto, onRegistrado, metodoPago = null }: {
    solicitudId: number;
    monto: number;
    onRegistrado?: () => void;
    metodoPago?: 'efectivo' | 'tarjeta' | null;
  } = $props();

  type MetodoPago = '' | 'efectivo' | 'tarjeta';
  let metodo = $state<MetodoPago>(metodoPago ?? '');
  let mostrarTarjeta = $state(false);
  let estadoModulo = $state<'inicial' | 'cargando' | 'listo' | 'no-disponible'>('inicial');
  let aviso = $state('');
  let registrando = $state(false);
  const cupon = leerCupon();

  function seleccionarMetodo(nuevo: MetodoPago) {
    if (registrando) return;
    metodo = nuevo;
    aviso = '';
    // En efectivo NO se carga el microfrontend ni se altera Supabase.
    if (nuevo !== 'tarjeta') mostrarTarjeta = false;
  }

  async function abrirModulo(): Promise<void> {
    if (registrando || estadoModulo === 'cargando') return;
    if (estadoModulo === 'listo') {
      mostrarTarjeta = !mostrarTarjeta;
      return;
    }
    estadoModulo = 'cargando';
    mostrarTarjeta = true;
    aviso = '';
    try {
      await cargarModuloPago();
      estadoModulo = 'listo';
    } catch (error) {
      console.warn('Módulo de pago no disponible:', error);
      estadoModulo = 'no-disponible';
    }
  }

  // Este componente se monta solamente al finalizar un servicio con pago pendiente.
  // Si el cliente ya escogió tarjeta al solicitar, presentamos el formulario
  // automáticamente, sin pedirle que vuelva a escoger el método de pago.
  onMount(() => {
    if (metodoPago === 'tarjeta') void abrirModulo();
  });

  async function alCompletar(evento: Event): Promise<void> {
    if (registrando || metodo !== 'tarjeta') return;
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
      aviso = `Pago de prueba registrado. Referencia ${detalle.referencia}. No se cobró dinero real.`;
      onRegistrado?.();
    } catch (error) {
      console.warn('No se pudo registrar el pago simulado:', error);
      aviso = 'La tarjeta de prueba fue aprobada, pero Supabase no guardó el pago. ' +
        (error instanceof Error ? error.message : 'Comprueba tu sesión.');
    } finally {
      registrando = false;
    }
  }

  function alRechazar(): void {
    aviso = 'Pago de prueba rechazado. La solicitud continúa pendiente de pago.';
  }
</script>

<section class="pago-demo" aria-labelledby={'titulo-pago-' + solicitudId}>
  <div class="cabecera-pago">
    <div>
      <h3 id={'titulo-pago-' + solicitudId}>{metodoPago === 'tarjeta' ? 'Pagar con tarjeta de prueba' : '¿Cómo deseas pagar este servicio?'}</h3>
      <p class="detalle">{metodoPago === 'tarjeta' ? 'Elegiste tarjeta al solicitar el cuidado. El servicio ya terminó y puedes completar aquí la simulación, sin cobros reales.' : 'Esta solicitud se creó antes de configurar un método de pago. Selecciona uno para la demostración.'}</p>
    </div>
    <span class="monto">${Number(monto).toFixed(2)}</span>
  </div>

  {#if metodoPago === null}
  <fieldset class="metodos" disabled={registrando}>
    <legend>Método de pago</legend>
    <label class="opcion" class:seleccionada={metodo === 'efectivo'}>
      <input type="radio" name={'metodo-pago-' + solicitudId} value="efectivo"
        checked={metodo === 'efectivo'} onchange={() => seleccionarMetodo('efectivo')} />
      <span class="icono" aria-hidden="true">💵</span>
      <span class="texto-opcion"><strong>Efectivo</strong><small>Paga directamente al cuidador</small></span>
    </label>
    <label class="opcion" class:seleccionada={metodo === 'tarjeta'}>
      <input type="radio" name={'metodo-pago-' + solicitudId} value="tarjeta"
        checked={metodo === 'tarjeta'} onchange={() => seleccionarMetodo('tarjeta')} />
      <span class="icono" aria-hidden="true">💳</span>
      <span class="texto-opcion"><strong>Tarjeta de prueba</strong><small>Simulación académica, sin cobro real</small></span>
    </label>
  </fieldset>
  {/if}

  {#if metodo === 'efectivo'}
    <div class="informacion" role="status">
      <strong>Pago en efectivo</strong>
      <p>Entrega el dinero directamente al cuidador. Puedes coordinar los detalles por el chat de la solicitud.</p>
      <p><strong>Importante:</strong> el pago seguirá <b>pendiente</b> hasta que el cuidador confirme que recibió el efectivo.</p>
    </div>
  {:else if metodo === 'tarjeta'}
    <div class="informacion">
      <strong>Pago con tarjeta simulada</strong>
      <p>Solo el cliente utiliza este formulario al finalizar el servicio. El pago es académico: no transfiere dinero al cuidador ni admite tarjetas reales.</p>
      {#if !mostrarTarjeta || estadoModulo === 'inicial'}
        <button type="button" class="boton" onclick={() => void abrirModulo()}>Abrir formulario de tarjeta</button>
      {:else if estadoModulo === 'cargando'}
        <p role="status">Cargando módulo de pago independiente…</p>
      {:else if estadoModulo === 'no-disponible'}
        <p role="status">El módulo de tarjeta de prueba no está disponible. El servicio continúa registrado y puedes seguir usando PATAFIEL.</p>
        <button type="button" class="boton secundario" onclick={() => void abrirModulo()}>Reintentar carga</button>
      {:else}
        <button type="button" class="boton secundario" onclick={() => { mostrarTarjeta = false; }}>Ocultar formulario</button>
        <div class="modulo">
          <modulo-pago
            monto={monto}
            pedido={'solicitud-' + solicitudId}
            cupon={cupon?.codigo ?? ''}
            onpago-completado={alCompletar}
            onpago-rechazado={alRechazar}
          ></modulo-pago>
        </div>
      {/if}
    </div>
  {/if}
  {#if aviso}<p role="status" class="aviso">{aviso}</p>{/if}
</section>

<style>
  .pago-demo{margin:14px 0;padding:18px;background:#f6fbf8;border:1px solid #c7dfd0;border-radius:14px;color:#254542;min-width:0;box-sizing:border-box}
  .cabecera-pago{display:flex;justify-content:space-between;align-items:flex-start;gap:16px;flex-wrap:wrap}
  h3{color:#195d56;font-size:17px;margin:0 0 7px}
  .detalle{font-size:12.5px;line-height:1.6;color:#52706b;margin:0 0 13px}
  .monto{color:#1a6860;font-weight:850;font-size:19px;white-space:nowrap}
  .metodos{border:0;margin:0;padding:0;display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:12px;width:100%;min-width:0;box-sizing:border-box}
  legend{font-size:12.5px;font-weight:800;margin:0 0 10px;color:#2f625b}
  .opcion{display:flex;flex-direction:row;align-items:center;justify-content:flex-start;gap:12px;padding:14px 15px;border:1px solid #cbdfd2;border-radius:12px;background:#fff;cursor:pointer;width:100%;height:auto;min-height:78px;min-width:0;box-sizing:border-box;overflow:hidden}
  .opcion.seleccionada{border:2px solid #217c70;background:#eaf7f0;padding:13px 14px}
  .opcion:focus-within{outline:3px solid #90c6b3;outline-offset:2px}
  /* El CSS general de PATAFIEL expande los input; fijamos el radio para que no ocupe toda la tarjeta. */
  .opcion input[type="radio"]{appearance:auto;width:18px;height:18px;min-width:18px;max-width:18px;min-height:18px;max-height:18px;margin:0;padding:0;flex:0 0 18px;accent-color:#217c70;box-sizing:border-box}
  .opcion .icono{display:inline-flex;align-items:center;justify-content:center;font-size:24px;line-height:1;flex:0 0 30px;width:30px}
  .opcion .texto-opcion{display:flex;flex-direction:column;justify-content:center;align-items:flex-start;gap:4px;min-width:0;flex:1 1 auto;overflow-wrap:break-word}
  .opcion .texto-opcion strong{font-size:13.5px;line-height:1.35;display:block;width:100%}
  .opcion .texto-opcion small{font-size:11.5px;line-height:1.5;color:#5c716d;display:block;width:100%}
  .informacion{margin-top:15px;padding:15px;border-radius:11px;border:1px solid #d7e6d9;background:#fff}
  .informacion>strong{color:#195d56}
  .informacion p{margin:9px 0;font-size:12.5px;line-height:1.6}
  .boton{background:#237c78;border:1px solid #237c78;color:#fff;border-radius:9px;font:inherit;font-size:12.5px;font-weight:800;padding:11px 14px;cursor:pointer;margin-top:10px}
  .boton.secundario{background:#fff;color:#195d56;border-color:#b5d8cb}
  .modulo{margin-top:14px;max-width:100%;overflow:visible}
  modulo-pago{display:block;margin-top:12px;max-width:100%}
  .aviso{margin-top:12px;font-size:12.5px;font-weight:650;color:#124d46}
  @media (max-width:700px){.metodos{grid-template-columns:1fr}.pago-demo{padding:13px}.opcion{min-height:68px}}
</style>
