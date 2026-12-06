<script lang="ts">
  import { onMount } from 'svelte';
  import { supabase } from './lib/supabase';

  type SolicitudResumen = {
    solicitud_id: number;
    rol_actual: 'cliente' | 'cuidador';
    cliente_nombre: string;
    mascota_nombre: string;
    fecha_inicio: string;
    hora_inicio: string | null;
    estado: string;
    modalidad: string | null;
  };

  let { onSolicitudes, onServicios, onHistorial }: {
    onSolicitudes: () => void;
    onServicios: () => void;
    onHistorial: () => void;
  } = $props();

  let solicitudes = $state<SolicitudResumen[]>([]);
  let cargando = $state(true);
  let problema = $state('');
  let conexion = $state<'conectando' | 'en-vivo' | 'desconectado'>('conectando');
  let consultaNumero = 0;

  const abiertas = $derived(solicitudes.filter((s) =>
    s.modalidad !== null && ['pendiente_respuesta', 'precio_propuesto'].includes(s.estado)));
  const enCurso = $derived(solicitudes.find((s) => s.modalidad !== null && s.estado === 'en_progreso') ?? null);
  const programados = $derived(solicitudes.filter((s) => s.modalidad !== null && s.estado === 'confirmada')
    .sort((a, b) => `${a.fecha_inicio}T${a.hora_inicio ?? '00:00'}`.localeCompare(`${b.fecha_inicio}T${b.hora_inicio ?? '00:00'}`)));
  const siguiente = $derived(enCurso ?? programados[0] ?? null);
  const historicos = $derived(solicitudes.filter((s) => s.modalidad !== null &&
    ['completada', 'cancelada', 'rechazada', 'no_realizada'].includes(s.estado)));

  function fechaVisible(fecha: string): string {
    const valor = new Date(`${fecha}T12:00:00`);
    return Number.isNaN(valor.getTime()) ? fecha : new Intl.DateTimeFormat('es-EC', {
      day: 'numeric', month: 'short', year: 'numeric'
    }).format(valor);
  }

  function textoError(error: unknown): string {
    if (error && typeof error === 'object' && 'message' in error && typeof error.message === 'string') return error.message;
    return 'No se pudo consultar tu actividad.';
  }

  async function cargar(silencioso = false): Promise<void> {
    const numero = ++consultaNumero;
    if (!silencioso) cargando = true;
    try {
      const { data, error } = await supabase.rpc('patafiel_listar_solicitudes');
      if (error) throw error;
      if (numero !== consultaNumero) return;
      solicitudes = ((data ?? []) as SolicitudResumen[]).filter((s) => s.rol_actual === 'cuidador');
      problema = '';
    } catch (error) {
      if (numero !== consultaNumero) return;
      console.error('Error consultando actividad del cuidador:', error);
      problema = `No se pudo consultar tu actividad. ${textoError(error)}`;
    } finally {
      if (numero === consultaNumero) cargando = false;
    }
  }

  onMount(() => {
    let montado = true;
    let canal: ReturnType<typeof supabase.channel> | null = null;
    let pendiente: ReturnType<typeof setTimeout> | null = null;
    const recargar = () => {
      if (!montado) return;
      if (pendiente !== null) clearTimeout(pendiente);
      pendiente = setTimeout(() => { pendiente = null; if (montado) void cargar(true); }, 200);
    };

    async function conectar() {
      try {
        const { data: auth, error: falloAuth } = await supabase.auth.getUser();
        if (!montado) return;
        if (falloAuth || !auth.user) throw falloAuth ?? new Error('No hay sesión de cuidador.');
        const { data: cuenta, error: falloCuenta } = await supabase
          .from('usuarios').select('id, rol').eq('auth_id', auth.user.id).single();
        if (!montado) return;
        if (falloCuenta || !cuenta || cuenta.rol !== 'cuidador') {
          throw falloCuenta ?? new Error('No se encontró tu cuenta de cuidador.');
        }
        const { data: perfil, error: falloPerfil } = await supabase
          .from('cuidadores').select('id').eq('usuario_id', cuenta.id).single();
        if (!montado) return;
        if (falloPerfil || !perfil) throw falloPerfil ?? new Error('No se encontró tu perfil de cuidador.');
        const filtro = `cuidador_id=eq.${perfil.id}`;
        canal = supabase.channel(`actividad-cuidador-${cuenta.id}-${Math.random().toString(36).slice(2, 7)}`)
          .on('postgres_changes', {
            event: 'INSERT', schema: 'public', table: 'solicitudes_cuidado', filter: filtro
          }, recargar)
          .on('postgres_changes', {
            event: 'UPDATE', schema: 'public', table: 'solicitudes_cuidado', filter: filtro
          }, recargar)
          .subscribe((estado) => {
            if (!montado) return;
            if (estado === 'SUBSCRIBED') { conexion = 'en-vivo'; recargar(); }
            if (['CHANNEL_ERROR', 'TIMED_OUT', 'CLOSED'].includes(estado)) conexion = 'desconectado';
          });
      } catch (error) {
        console.warn('No se pudo conectar el resumen del cuidador:', error);
        if (montado) conexion = 'desconectado';
      }
    }

    const alVolver = () => { if (document.visibilityState === 'visible') recargar(); };
    document.addEventListener('visibilitychange', alVolver);
    window.addEventListener('focus', recargar);
    void cargar();
    void conectar();

    return () => {
      montado = false;
      consultaNumero++;
      document.removeEventListener('visibilitychange', alVolver);
      window.removeEventListener('focus', recargar);
      if (pendiente !== null) clearTimeout(pendiente);
      if (canal) void supabase.removeChannel(canal);
    };
  });
</script>

<section class="actividad" aria-labelledby="titulo-actividad-cuidador">
  <div class="encabezado">
    <div>
      <p class="eyebrow">TU ACTIVIDAD COMO CUIDADOR</p>
      <h2 id="titulo-actividad-cuidador">Organiza tu jornada</h2>
      <p>Próximos cuidados, peticiones nuevas y servicios anteriores, sin repetir el menú.</p>
    </div>
    <div class="estado-actividad">
      <span class:conectado={conexion === 'en-vivo'} aria-hidden="true">●</span>
      {conexion === 'en-vivo' ? 'Actualización en vivo' : 'Puedes consultar tu actividad'}
    </div>
  </div>

  {#if cargando && solicitudes.length === 0}
    <div class="cargando" role="status">Consultando tu actividad…</div>
  {:else if problema}
    <div class="mensaje-error" role="alert">
      <p>{problema}</p>
      <button type="button" onclick={() => cargar()}>Volver a intentar</button>
    </div>
  {:else}
    <div class="tarjetas">
      <article class="tarjeta proximo">
        <div class="icono" aria-hidden="true">📅</div>
        <p class="rotulo">TU SIGUIENTE COMPROMISO</p>
        <h3>{enCurso ? 'Servicio en curso' : 'Próximo servicio'}</h3>
        {#if siguiente}
          <p class="dato">{siguiente.mascota_nombre}</p>
          <p class="descripcion">Cliente: {siguiente.cliente_nombre} · {fechaVisible(siguiente.fecha_inicio)}{siguiente.hora_inicio ? `, ${siguiente.hora_inicio.slice(0, 5)}` : ''}</p>
          <span class="dato-extra">{enCurso ? 'Cuidado iniciado' : 'Acuerdo confirmado'}</span>
        {:else}
          <p class="descripcion ausencia">No tienes servicios confirmados por ahora.</p>
        {/if}
        {#if siguiente}
          <button type="button" class="link-accion" onclick={onServicios}>Consultar servicio <span aria-hidden="true">→</span></button>
        {/if}
      </article>

      <article class="tarjeta propuestas">
        <div class="icono" aria-hidden="true">✉️</div>
        <p class="rotulo">REQUIEREN TU RESPUESTA</p>
        <h3>Solicitudes por atender</h3>
        <div class="numero">{abiertas.length}</div>
        <p class="descripcion">{abiertas.length === 0 ? 'No tienes peticiones por responder.' : abiertas.length === 1 ? 'Tienes una solicitud o propuesta pendiente.' : 'Tienes varias solicitudes o propuestas pendientes.'}</p>
        {#if abiertas.length > 0}
          <button type="button" class="link-accion" onclick={onSolicitudes}>Revisar solicitudes <span aria-hidden="true">→</span></button>
        {/if}
      </article>

      <article class="tarjeta historial">
        <div class="icono" aria-hidden="true">↶</div>
        <p class="rotulo">TRABAJOS ANTERIORES</p>
        <h3>Mi historial</h3>
        <div class="numero">{historicos.length}</div>
        <p class="descripcion">Cuidados finalizados, cancelados, rechazados o no realizados. Los registros de talleres no se muestran.</p>
        <button type="button" class="link-accion" onclick={onHistorial}>Abrir historial <span aria-hidden="true">→</span></button>
      </article>
    </div>
  {/if}
</section>
<style>
  .actividad { margin-top: 42px; color: #22363a; }
  .encabezado { display: flex; align-items: end; justify-content: space-between; gap: 18px; margin-bottom: 19px; }
  .encabezado h2 { margin: 0 0 8px; font-size: clamp(24px, 2.5vw, 30px); letter-spacing: -.03em; }
  .encabezado p:not(.eyebrow) { margin: 0; font-size: 14px; color: #405558; line-height: 1.6; }
  .eyebrow { color: #195f5c; font-size: 11px; font-weight: 850; letter-spacing: .14em; margin: 0 0 10px; }
  .estado-actividad { font-size: 12px; color: #5b716d; font-weight: 650; white-space: nowrap; }
  .estado-actividad span { margin-right: 4px; color: #8e9f9b; }
  .estado-actividad span.conectado { color: #1b9364; }
  .tarjetas { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 17px; }
  .tarjeta { position: relative; border: 1px solid #c0dece; border-top: 4px solid #237c78; background: #e1f1e8; padding: 22px; border-radius: 18px; min-height: 242px; display: flex; flex-direction: column; }
  .tarjeta.propuestas { background: #fff1dc; border-color: #efd7b2; border-top-color: #dfa75a; }
  .tarjeta.historial { background: #e5f2ef; border-color: #bfdfd8; border-top-color: #438c84; }
  .icono { font-size: 26px; margin-bottom: 13px; line-height: 1; }
  .rotulo { font-size: 10px; color: #1b605a; font-weight: 900; letter-spacing: .13em; margin: 0 0 9px; }
  h3 { font-size: 19px; line-height: 1.25; margin: 0 0 9px; color: #22363a; }
  .dato { font-size: 19px; color: #166760; margin: 2px 0 3px; font-weight: 850; }
  .dato-extra { align-self: flex-start; background: #d0e9dc; border-radius: 7px; color: #1a6058; padding: 5px 9px; font-size: 11px; font-weight: 750; margin: 6px 0 2px; }
  .descripcion { font-size: 13px; line-height: 1.55; margin: 0 0 12px; color: #405558; }
  .ausencia { margin-top: 11px; }
  .numero { color: #1d6e67; font-size: 34px; font-weight: 900; line-height: 1.15; margin: 2px 0 10px; }
  .link-accion { align-self: flex-start; margin-top: auto; padding: 10px 0 0; font-size: 13px; font-weight: 800; color: #135e59; background: none; border: 0; cursor: pointer; text-align: left; }
  .link-accion:hover { text-decoration: underline; }
  .link-accion:focus-visible { outline: 3px solid #dfa75a; outline-offset: 2px; }
  .cargando, .mensaje-error { border: 1px solid #cfe4db; background: white; padding: 24px; border-radius: 16px; color: #405558; }
  .mensaje-error { color: #8b3030; }
  .mensaje-error button { border: 1px solid #e3b8b2; border-radius: 8px; padding: 8px 12px; background: white; cursor: pointer; }
  @media(max-width: 900px) { .tarjetas { grid-template-columns: repeat(2,minmax(0,1fr)); } .encabezado { align-items: flex-start; flex-direction: column; } }
  @media(max-width: 630px) { .tarjetas { grid-template-columns: 1fr; } .tarjeta { min-height: 190px; } .estado-actividad { white-space: normal; } }
</style>
